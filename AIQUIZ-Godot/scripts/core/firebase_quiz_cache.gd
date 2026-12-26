extends Node
class_name FirebaseQuizCache

## Firebase shared quiz bank client.
##
## Network access always goes through the authenticated Cloud Run proxy. A fully
## downloaded snapshot is persisted under user:// and remains available when the
## next launch has no network connection. Candidate/evaluation writes use a
## durable, content-keyed outbox so gameplay never waits for Firebase.

signal cache_updated(total_count: int)

# Godot decoded the old NUL hash separators as U+FFFD. Keep the same
# separator so existing cache keys and evaluation IDs remain compatible.
const HASH_SEPARATOR: String = "\uFFFD"
const CACHE_VERSION: int = 1
const CACHE_PATH: String = "user://firebase_quiz_cache_v1.json"
const CACHE_TEMP_PATH: String = "user://firebase_quiz_cache_v1.tmp"
const CACHE_BACKUP_PATH: String = "user://firebase_quiz_cache_v1.bak"
const OUTBOX_PATH: String = "user://firebase_quiz_outbox_v1.json"
const OUTBOX_TEMP_PATH: String = "user://firebase_quiz_outbox_v1.tmp"
const OUTBOX_BACKUP_PATH: String = "user://firebase_quiz_outbox_v1.bak"
const PAGE_SIZE: int = 500
const MAX_SYNC_PAGES: int = 100
const MAX_CANDIDATE_BATCH: int = 50
const MAX_EVALUATION_BATCH: int = 25
const INITIAL_RETRY_SECONDS: float = 5.0
const MAX_RETRY_SECONDS: float = 300.0
## /quiz-bank/changes の返り値の版
const CHANGES_VERSION: int = 2
## 差分が無くても、起点がこれだけ進んだら保存し直す（次回の差分を小さく保つ）
const RESAVE_AFTER_MS: int = 6 * 3600 * 1000
## 試合中は同期・送信を始めず、この間隔で試合の終わりを待つ。取り込み（解析・保存・
## 出題プールの差し替え）は数百 ms 止まるので、試合の舞台の外（タイトル画面など）でまとめて行う。
## 試合が終わった瞬間に始めると、結果発表の演出の最中に止まる（はじめて起動した PC は全件を取り込むので長い）。
const MATCH_WAIT_SECONDS: float = 1.0
## 保存を書き直すとき、1 フレームに使ってよい時間。全件（約 12 MB）を一度に文字にすると数百 ms 止まる。
const SAVE_SLICE_USEC: int = 3000

## 保存先。テストは差し替える（プレイヤーのファイルに触らない）。
var cache_path: String = CACHE_PATH
var cache_temp_path: String = CACHE_TEMP_PATH
var cache_backup_path: String = CACHE_BACKUP_PATH

var _cache_items: Array[Dictionary] = []
var _cache_revision: int = 0
## 差分同期（/quiz-bank/changes）の起点（サーバー時刻 ms）。0 なら次は全件を取る
var _sync_since_ms: int = 0
var _candidate_outbox: Dictionary = {}
var _evaluation_outbox: Dictionary = {}
var _syncing: bool = false
var _flushing: bool = false
var _retry_seconds: float = INITIAL_RETRY_SECONDS
var _retry_timer: Timer


func _ready() -> void:
	_load_cache()
	_load_outbox()
	_retry_timer = Timer.new()
	_retry_timer.name = "QuizBankRetryTimer"
	_retry_timer.one_shot = true
	_retry_timer.timeout.connect(_on_retry_timeout)
	add_child(_retry_timer)
	call_deferred("_start_background_work")


func _start_background_work() -> void:
	sync_now()
	flush_outbox()


## 中の辞書は共有なので書き換えないこと（受け取る QuizProvider.set_external_items が複製する）。
func get_all_items() -> Array[Dictionary]:
	return _cache_items.duplicate()


func get_cached_count() -> int:
	return _cache_items.size()


func get_cache_revision() -> int:
	return _cache_revision


func queue_candidates(quizzes: Array[QuizItem], subject: String, grade: int,
		difficulty: String) -> void:
	var changed := false
	for quiz: QuizItem in quizzes:
		if quiz == null or not _is_online_source(quiz.src):
			continue
		var payload := _quiz_payload(quiz, subject, grade, difficulty)
		if not _is_valid_payload(payload):
			continue
		_candidate_outbox[_local_question_key(payload)] = payload
		changed = true
	if changed:
		_save_outbox()
		flush_outbox()


func queue_evaluation(quiz: QuizItem, good: bool, subject: String, grade: int,
		difficulty: String, reason: String = "") -> void:
	if quiz == null:
		return
	var payload := _quiz_payload(quiz, subject, grade, difficulty)
	if not _is_valid_payload(payload):
		return
	payload["good"] = good
	payload["reason"] = reason.left(500)
	var event_seed := HASH_SEPARATOR.join([
		_local_question_key(payload), str(good), str(int(Time.get_unix_time_from_system()))
	])
	var event_id := _sha256_hex(event_seed)
	payload["event_id"] = event_id
	_evaluation_outbox[event_id] = payload
	_save_outbox()
	flush_outbox()


func sync_now() -> void:
	if _syncing or ApiStatusAutoload.get_proxy_url().is_empty():
		return
	# 取り込みが終わるまで（保存は数フレームに分けて書く）、次の同期を始めない
	_syncing = true
	await _sync()
	_syncing = false


func _sync() -> void:
	# 試合中・結果発表中に頼まれた同期は、試合の舞台を出てから取りに行く
	await _wait_for_quiet_moment()
	# 手元に保存があり、前回同期した時刻を覚えていれば、その後の差分だけを取る
	if _sync_since_ms > 0 and not _cache_items.is_empty():
		var changes: Dictionary = await _download_changes(_sync_since_ms)
		if changes.get("ok", false):
			# 取りに行く間に試合が始まったら、取り込みは試合のあとにする
			await _wait_for_quiet_moment()
			await _apply_changes(changes)
			return
		if int(changes.get("code", 0)) != 404:
			_schedule_retry()
			return
		# /changes が無い古いプロキシ: 全件で取り直す
	var snapshot: Dictionary = await _download_snapshot()
	if not snapshot.get("ok", false):
		_schedule_retry()
		return
	await _wait_for_quiet_moment()

	# 検査と複製は、ページを受け取ったとき（_download_snapshot）に済んでいる
	var items: Array[Dictionary] = []
	items.assign(snapshot.get("items", []))
	var revision := int(snapshot.get("revision", 0))
	var sync_since := int(snapshot.get("sync_since", 0))
	if not await _save_cache(items, revision, sync_since):
		push_warning("[FirebaseQuizCache] Snapshot was valid but could not be persisted")
		_schedule_retry()
		return

	_cache_items = items
	_cache_revision = revision
	_sync_since_ms = sync_since
	_retry_seconds = INITIAL_RETRY_SECONDS
	print("[FirebaseQuizCache] Synced %d reusable quizzes (revision=%d)" % [
		_cache_items.size(), _cache_revision
	])
	cache_updated.emit(_cache_items.size())


func flush_outbox() -> void:
	if _flushing or ApiStatusAutoload.get_proxy_url().is_empty():
		return
	if _candidate_outbox.is_empty() and _evaluation_outbox.is_empty():
		return
	_flushing = true
	# 試合中に積んだ候補・評価は保存だけしておき、試合が終わってからまとめて送る
	await _wait_for_match_end()
	var all_ok := true

	while not _candidate_outbox.is_empty():
		var keys: Array = _candidate_outbox.keys().slice(0, MAX_CANDIDATE_BATCH)
		var items: Array = []
		for key: Variant in keys:
			items.append(_candidate_outbox[key])
		var response: Dictionary = await _request_json(
			HTTPClient.METHOD_POST,
			ApiStatusAutoload.get_proxy_url().trim_suffix("/") + "/quiz-bank/candidates",
			{"items": items}
		)
		if not response.get("ok", false):
			all_ok = false
			break
		for key: Variant in keys:
			_candidate_outbox.erase(key)
		_save_outbox()

	if all_ok:
		while not _evaluation_outbox.is_empty():
			var keys: Array = _evaluation_outbox.keys().slice(0, MAX_EVALUATION_BATCH)
			var evaluations: Array = []
			for key: Variant in keys:
				evaluations.append(_evaluation_outbox[key])
			var response: Dictionary = await _request_json(
				HTTPClient.METHOD_POST,
				ApiStatusAutoload.get_proxy_url().trim_suffix("/") + "/quiz-bank/evaluations",
				{"evaluations": evaluations}
			)
			if not response.get("ok", false):
				all_ok = false
				break
			for key: Variant in keys:
				_evaluation_outbox.erase(key)
			_save_outbox()

	_flushing = false
	if all_ok:
		_retry_seconds = INITIAL_RETRY_SECONDS
		# A successful evaluation can change the shared reusable set. Refresh without
		# blocking the caller so this device sees the newly approved item as well.
		if not _evaluation_outbox.is_empty():
			_schedule_retry()
		elif not _syncing:
			sync_now()
	else:
		_schedule_retry()


## 前回の同期より後に入った・変わった問題と、消えた問題の ID（/quiz-bank/changes）。
## {ok, items, removed, sync_since}。失敗は {ok: false, code}（404 は /changes が無い古いプロキシ）。
func _download_changes(since: int) -> Dictionary:
	var items: Array[Dictionary] = []
	var removed: Array[String] = []
	var page_since := since
	var after_key := ""
	for _page: int in range(MAX_SYNC_PAGES):
		var url := ApiStatusAutoload.get_proxy_url().trim_suffix("/") \
			+ "/quiz-bank/changes?since=%d&limit=%d" % [page_since, PAGE_SIZE]
		if not after_key.is_empty():
			url += "&after_key=" + after_key.uri_encode()
		var response: Dictionary = await _request_json(HTTPClient.METHOD_GET, url, {})
		if not response.get("ok", false):
			return {"ok": false, "code": int(response.get("code", 0))}
		# 受け取る間に試合が始まったら、ページの検査（と次のページ）は試合のあとにする
		await _wait_for_quiet_moment()
		var data: Dictionary = response.get("data")
		if int(data.get("version", 0)) != CHANGES_VERSION:
			return {"ok": false, "code": 0}
		for raw: Variant in data.get("items", []):
			# 1 件おかしくても全体は止めない（その問題だけ取り込まない）
			if raw is Dictionary and _is_valid_cache_item(raw):
				items.append((raw as Dictionary).duplicate(true))
		for removed_id: Variant in data.get("removed", []):
			removed.append(str(removed_id))
		var next: Variant = data.get("next")
		if next is Dictionary:
			page_since = int(next.get("since", page_since))
			after_key = str(next.get("after_key", ""))
			continue
		return {"ok": true, "items": items, "removed": removed,
			"sync_since": int(data.get("sync_since", since))}
	push_warning("[FirebaseQuizCache] Changes exceeded %d pages" % MAX_SYNC_PAGES)
	return {"ok": false, "code": 0}


## 差分を手元の保存に当てる。何も変わらなければ、時刻が大きく進んだときだけ保存し直す。
func _apply_changes(changes: Dictionary) -> void:
	var by_key := {}
	for item: Dictionary in _cache_items:
		by_key[_cache_item_key(item)] = item
	var removed_count := 0
	for removed_id: String in changes.get("removed", []):
		if by_key.erase(removed_id):
			removed_count += 1
	var updated_count := 0
	for raw: Dictionary in changes.get("items", []):
		var item := raw.duplicate(true)
		item["src"] = "OFFLINE_FIREBASE"
		var key := _cache_item_key(item)
		# 時刻のゆとりで取り直した、中身の同じ問題は数えない
		if by_key.has(key) and JSON.stringify(by_key[key]) == JSON.stringify(item):
			continue
		by_key[key] = item
		updated_count += 1
	var sync_since := int(changes.get("sync_since", _sync_since_ms))
	var changed := updated_count > 0 or removed_count > 0
	_retry_seconds = INITIAL_RETRY_SECONDS
	print("[FirebaseQuizCache] Delta sync: %d updated, %d removed (total %d)" % [
		updated_count, removed_count, by_key.size()])
	if not changed and sync_since - _sync_since_ms < RESAVE_AFTER_MS:
		_sync_since_ms = sync_since
		return
	var merged: Array[Dictionary] = []
	for item: Variant in by_key.values():
		merged.append(item)
	if not await _save_cache(merged, _cache_revision, sync_since):
		push_warning("[FirebaseQuizCache] Delta sync could not be persisted")
		_schedule_retry()
		return
	_cache_items = merged
	_sync_since_ms = sync_since
	if changed:
		cache_updated.emit(_cache_items.size())


func _cache_item_key(item: Dictionary) -> String:
	var id := str(item.get("id", ""))
	return id if not id.is_empty() else _local_question_key(item)


func _download_snapshot() -> Dictionary:
	for _attempt: int in range(2):
		var collected: Array[Dictionary] = []
		var cursor := ""
		var revision := 0
		var sync_since := 0
		var restart := false
		var skipped := 0
		for _page: int in range(MAX_SYNC_PAGES):
			var url := ApiStatusAutoload.get_proxy_url().trim_suffix("/") \
				+ "/quiz-bank/snapshot?limit=%d" % PAGE_SIZE
			if not cursor.is_empty():
				url += "&cursor=" + cursor.uri_encode()
			if revision > 0:
				url += "&revision=%d" % revision
			var response: Dictionary = await _request_json(HTTPClient.METHOD_GET, url, {})
			if int(response.get("code", 0)) == 409:
				restart = true
				break
			if not response.get("ok", false):
				return {"ok": false}
			# 受け取る間に試合が始まったら、ページの検査（と次のページ）は試合のあとにする
			await _wait_for_quiet_moment()
			var data: Variant = response.get("data")
			if not data is Dictionary or int(data.get("version", 0)) != CACHE_VERSION:
				return {"ok": false}
			var page_revision := int(data.get("revision", 0))
			if revision == 0:
				revision = page_revision
				# 全件を取り始めた時刻（ゆとり込み）。次回からはここより後の差分だけを取る
				sync_since = int(data.get("sync_since", 0))
			elif revision != page_revision:
				restart = true
				break
			var raw_items: Variant = data.get("items", [])
			if not raw_items is Array:
				return {"ok": false}
			for raw: Variant in raw_items:
				# 1 件おかしくても全体は止めない（その問題だけ取り込まない。差分の _download_changes と同じ）。
				# 全体を失敗にすると、はじめて起動した PC（必ずここを通る）で共有バンクが一度も入らず、
				# 再試行がずっと続く（手元の判定、たとえば学年外の漢字はサーバーにはない）。
				if not raw is Dictionary or not _is_valid_cache_item(raw):
					skipped += 1
					continue
				var item: Dictionary = (raw as Dictionary).duplicate(true)
				item["src"] = "OFFLINE_FIREBASE"
				collected.append(item)
			cursor = str(data.get("next_cursor", ""))
			if cursor.is_empty():
				if skipped > 0:
					print("[FirebaseQuizCache] Snapshot: skipped %d items that fail the local checks" % skipped)
				return {"ok": true, "revision": revision, "items": collected, "sync_since": sync_since}
		if not restart:
			push_warning("[FirebaseQuizCache] Snapshot exceeded %d pages" % MAX_SYNC_PAGES)
			return {"ok": false}
	return {"ok": false}


func _request_json(method: int, url: String, payload: Dictionary) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 15.0
	# 接続・TLS・受信をメインスレッドから外す（Web はスレッドを使えない）
	http.use_threads = not OS.has_feature("web")
	add_child(http)
	var body := "" if method == HTTPClient.METHOD_GET else JSON.stringify(payload)
	var err := http.request(url, ApiStatusAutoload.get_proxy_headers(), method, body)
	if err != OK:
		http.queue_free()
		return {"ok": false, "code": 0}
	var completed: Array = await http.request_completed
	http.queue_free()
	var result := int(completed[0])
	var response_code := int(completed[1])
	var response_body: PackedByteArray = completed[3]
	var data: Variant = null
	if not response_body.is_empty():
		data = JSON.parse_string(response_body.get_string_from_utf8())
	return {
		"ok": result == HTTPRequest.RESULT_SUCCESS \
			and response_code >= 200 and response_code < 300 \
			and data is Dictionary,
		"code": response_code,
		"data": data,
	}


func _quiz_payload(quiz: QuizItem, subject: String, grade: int,
		difficulty: String) -> Dictionary:
	return {
		"q": quiz.q,
		"c": Array(quiz.c),
		"a": quiz.a,
		"e": quiz.e.left(600),
		"subject": subject,
		"grade": grade,
		"difficulty": difficulty,
		"src": quiz.src,
		"genre": quiz.genre.left(80),
		"estimated_seconds": quiz.estimated_seconds,
	}


func _is_valid_payload(item: Dictionary) -> bool:
	if not _is_valid_cache_item(item):
		return false
	return not str(item.get("src", "")).strip_edges().is_empty()


func _is_valid_cache_item(item: Dictionary) -> bool:
	var q := str(item.get("q", "")).strip_edges()
	var choices: Variant = item.get("c", [])
	var answer := int(item.get("a", -1))
	var subject := str(item.get("subject", ""))
	var grade := int(item.get("grade", 0))
	var difficulty := str(item.get("difficulty", ""))
	if q.is_empty() or q.length() > 60 or q.contains("�"):
		return false
	if not choices is Array or (choices.size() != 2 and choices.size() != 4):
		return false
	if answer < 0 or answer >= choices.size():
		return false
	if subject not in ["国語", "算数", "理科", "社会", "英語"] or grade < 1 or grade > 6:
		return false
	if difficulty not in ["簡単", "普通", "難しい"]:
		return false
	var seen: Dictionary = {}
	var choice_texts := PackedStringArray()
	for choice: Variant in choices:
		var text := str(choice).strip_edges()
		if text.is_empty() or text.length() > 20 or text.contains("�"):
			return false
		var normalized := _normalize_text(text)
		if seen.has(normalized):
			return false
		seen[normalized] = true
		choice_texts.append(text)
	# 学年外の漢字を使った問題は、受け取らず送りもしない
	return KanjiGrade.over_grade_in_quiz(q, choice_texts, grade).is_empty()


func _is_online_source(source: String) -> bool:
	return ClaudeRequest.is_online_source(source)


func _local_question_key(payload: Dictionary) -> String:
	return _sha256_hex(HASH_SEPARATOR.join([
		str(payload.get("subject", "")),
		str(int(payload.get("grade", 0))),
		_normalize_text(str(payload.get("q", ""))),
	]))


func _normalize_text(text: String) -> String:
	var normalized := text.strip_edges().to_lower()
	for whitespace: String in [" ", "　", "\t", "\r", "\n"]:
		normalized = normalized.replace(whitespace, "")
	return normalized


func _sha256_hex(text: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(text.to_utf8_buffer())
	return context.finish().hex_encode()


func _load_cache() -> void:
	var data := _read_json_dictionary(cache_path)
	if data.is_empty():
		data = _read_json_dictionary(cache_backup_path)
	if data.is_empty() or int(data.get("version", 0)) != CACHE_VERSION:
		return
	var raw_items: Variant = data.get("items", [])
	if not raw_items is Array:
		return
	var loaded: Array[Dictionary] = []
	for raw: Variant in raw_items:
		if raw is Dictionary and _is_valid_cache_item(raw):
			var item: Dictionary = (raw as Dictionary).duplicate(true)
			item["src"] = "OFFLINE_FIREBASE"
			loaded.append(item)
	_cache_items = loaded
	_cache_revision = int(data.get("revision", 0))
	_sync_since_ms = int(data.get("sync_since", 0))
	print("[FirebaseQuizCache] Loaded %d cached quizzes (revision=%d)" % [
		_cache_items.size(), _cache_revision
	])


func _load_outbox() -> void:
	var data := _read_json_dictionary(OUTBOX_PATH)
	if data.is_empty():
		data = _read_json_dictionary(OUTBOX_BACKUP_PATH)
	var candidates: Variant = data.get("candidates", {})
	var evaluations: Variant = data.get("evaluations", {})
	if candidates is Dictionary:
		_candidate_outbox = (candidates as Dictionary).duplicate(true)
	if evaluations is Dictionary:
		_evaluation_outbox = (evaluations as Dictionary).duplicate(true)


func _save_outbox() -> void:
	if not _write_json_atomically(
		OUTBOX_PATH, OUTBOX_TEMP_PATH, OUTBOX_BACKUP_PATH,
		{
			"version": CACHE_VERSION,
			"candidates": _candidate_outbox,
			"evaluations": _evaluation_outbox,
		}
	):
		push_warning("[FirebaseQuizCache] Could not persist upload outbox")


## 手元の保存（全件）を書き直す。問題を 1 件ずつ文字にして、1 フレームに SAVE_SLICE_USEC だけ書く。
## 書いている途中で試合が始まったら、試合の舞台を出るまで待ってから続ける。items は書き終わるまで変えないこと。
func _save_cache(items: Array[Dictionary], revision: int, sync_since: int = 0) -> bool:
	var file := FileAccess.open(cache_temp_path, FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string("{\"version\":%d,\"revision\":%d,\"sync_since\":%d,\"items\":[" % [
		CACHE_VERSION, revision, sync_since])
	var slice_started := Time.get_ticks_usec()
	for index: int in range(items.size()):
		ok = file.store_string(("," if index > 0 else "") + JSON.stringify(items[index])) and ok
		if is_inside_tree() and Time.get_ticks_usec() - slice_started > SAVE_SLICE_USEC:
			await get_tree().process_frame
			await _wait_for_quiet_moment()
			slice_started = Time.get_ticks_usec()
	ok = file.store_string("]}") and ok
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	if not ok:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cache_temp_path))
		return false
	return _commit_temp_file(cache_path, cache_temp_path, cache_backup_path)


func _write_json_atomically(target_path: String, temp_path: String,
		backup_path: String, data: Dictionary) -> bool:
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return false
	# 字下げなしで書き、書けたかは大きさで確かめる（数 MB を読み直して解析し直さない）
	var bytes := JSON.stringify(data).to_utf8_buffer()
	file.store_buffer(bytes)
	file.flush()
	var written := file.get_length()
	file.close()
	if bytes.is_empty() or written != bytes.size():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp_path))
		return false
	return _commit_temp_file(target_path, temp_path, backup_path)


## 書き終えた一時ファイルを、本物のファイルと置き換える（置き換えに失敗したら、前のファイルを戻す）。
func _commit_temp_file(target_path: String, temp_path: String, backup_path: String) -> bool:
	var target := ProjectSettings.globalize_path(target_path)
	var temp := ProjectSettings.globalize_path(temp_path)
	var backup := ProjectSettings.globalize_path(backup_path)
	if FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(backup)
	if FileAccess.file_exists(target_path):
		if DirAccess.rename_absolute(target, backup) != OK:
			DirAccess.remove_absolute(temp)
			return false
	var rename_err := DirAccess.rename_absolute(temp, target)
	if rename_err != OK:
		if FileAccess.file_exists(backup_path):
			DirAccess.rename_absolute(backup, target)
		return false
	if FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(backup)
	return true


func _read_json_dictionary(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return data if data is Dictionary else {}


## 試合が終わるまで待つ（試合中でなければすぐ戻る）。
func _wait_for_match_end() -> void:
	while is_inside_tree() and BufferedQuizProvider.is_match_in_progress():
		await get_tree().create_timer(MATCH_WAIT_SECONDS).timeout


## 取り込み（ページの検査・保存・出題プールの差し替え）をしてよいときまで待つ。
func _wait_for_quiet_moment() -> void:
	while is_inside_tree() and not is_quiet_moment():
		await get_tree().create_timer(MATCH_WAIT_SECONDS).timeout


## 止まっても目立たないときか：試合の舞台（GameWorld）の外にいて、場面の切り替えも終わっている。
## 試合が終わったあとの結果発表・結果画面も舞台の中なので、ここでは false。
func is_quiet_moment() -> bool:
	if BufferedQuizProvider.is_match_in_progress() or SceneTransition.is_transitioning():
		return false
	var scene := get_tree().current_scene
	return scene == null or scene.name != &"GameWorld"


func _schedule_retry() -> void:
	if _retry_timer == null or not _retry_timer.is_stopped():
		return
	_retry_timer.start(_retry_seconds)
	_retry_seconds = minf(MAX_RETRY_SECONDS, _retry_seconds * 2.0)


func _on_retry_timeout() -> void:
	flush_outbox()
	sync_now()
