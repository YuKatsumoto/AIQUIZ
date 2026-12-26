extends Node

## 共有バンク（FirebaseQuizCache）の取り込み：
## ・試合の舞台（GameWorld）にいる間は「取り込んでよいとき」ではない（結果発表の最中に止めない）。
## ・保存は 1 件ずつ文字にして数フレームに分けて書き、まとめて書いたときと同じ中身になる。
## ・全件の取り込み（はじめて起動した PC）は、検査をやり直さずに保存・公開まで進む。
## 通信はしない。保存先は user://test_firebase_cache_save/（プレイヤーのファイルには触らない）。
## ./Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/firebase_cache_save_bootstrap.gd

const STORE := "user://test_firebase_cache_save"

class FakeCache extends FirebaseQuizCache:
	var pages: Array = []
	## 本物の読み込み・同期（通信）は始めない。
	func _ready() -> void:
		pass
	func _request_json(_method: int, _url: String, _payload: Dictionary) -> Dictionary:
		return {"ok": true, "code": 200, "data": pages.pop_front()}

var checks := 0
var failures: Array[String] = []


func _ready() -> void:
	call_deferred("run")


func _new_cache() -> FakeCache:
	var cache := FakeCache.new()
	cache.cache_path = STORE + "/cache.json"
	cache.cache_temp_path = STORE + "/cache.tmp"
	cache.cache_backup_path = STORE + "/cache.bak"
	return cache


func _item(index: int) -> Dictionary:
	return {"id": "q%d" % index, "q": "%d + 1 は いくつ？" % index, "c": [str(index + 1), str(index + 2)], "a": 0,
		"subject": "算数", "grade": 1, "difficulty": "普通", "src": "OFFLINE_FIREBASE"}


func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STORE))
	for leftover: String in ["cache.json", "cache.tmp", "cache.bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(STORE + "/" + leftover))

	# --- 取り込んでよいとき ---
	var cache := _new_cache()
	add_child(cache)
	var tree := get_tree()
	var real_scene := tree.current_scene
	_check(cache.is_quiet_moment(), "outside the game world is a quiet moment")
	var stage := Node.new()
	stage.name = "GameWorld"
	tree.root.add_child(stage)
	tree.current_scene = stage
	_check(not cache.is_quiet_moment(), "inside the game world (results included) is not a quiet moment")
	tree.current_scene = real_scene
	stage.free()
	_check(cache.is_quiet_moment(), "back outside the game world it is quiet again")

	# --- 保存を数フレームに分けて書く ---
	var items: Array[Dictionary] = []
	for index: int in range(6000):
		items.append(_item(index))
	var frame_before := Engine.get_process_frames()
	var saved: bool = await cache._save_cache(items, 7, 1765000000123)
	var frames_used := Engine.get_process_frames() - frame_before
	_check(saved, "the cache is saved")
	_check(frames_used >= 2, "the save is spread over several frames", frames_used)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cache.cache_path))
	var expected := {"version": FirebaseQuizCache.CACHE_VERSION, "revision": 7, "sync_since": 1765000000123, "items": items}
	_check(parsed is Dictionary and JSON.stringify(parsed) == JSON.stringify(JSON.parse_string(JSON.stringify(expected))),
		"the sliced file holds the same data as one written at once")
	_check(not FileAccess.file_exists(cache.cache_temp_path) and not FileAccess.file_exists(cache.cache_backup_path),
		"no temporary or backup file is left")
	var reader := _new_cache()
	reader._load_cache()
	_check(reader.get_cached_count() == 6000 and reader.get_cache_revision() == 7, "the saved file loads back",
		[reader.get_cached_count(), reader.get_cache_revision()])
	reader.free()

	# --- はじめて起動した PC：全件を取り込んで保存・公開する ---
	var good_a := {"id": "a", "q": "3 + 4 は いくつ？", "c": ["7", "8"], "a": 0, "subject": "算数", "grade": 1, "difficulty": "普通"}
	var good_b := {"id": "b", "q": "5 + 1 は いくつ？", "c": ["6", "9"], "a": 0, "subject": "算数", "grade": 1, "difficulty": "普通"}
	var bad := {"id": "c", "q": "", "c": ["1", "2"], "a": 0, "subject": "算数", "grade": 1, "difficulty": "普通"}
	cache.pages = [
		{"version": FirebaseQuizCache.CACHE_VERSION, "revision": 9, "sync_since": 200, "items": [good_a, bad], "next_cursor": "p2"},
		{"version": FirebaseQuizCache.CACHE_VERSION, "revision": 9, "items": [good_b], "next_cursor": ""},
	]
	var announced: Array[int] = []
	cache.cache_updated.connect(func(total: int) -> void: announced.append(total))
	await cache._sync()
	var published := cache.get_all_items()
	_check(published.size() == 2 and cache.get_cache_revision() == 9, "the snapshot is published", [published.size(), cache.get_cache_revision()])
	_check(announced == [2], "listeners hear about it once", announced)
	var tagged := true
	for item: Dictionary in published:
		tagged = tagged and str(item.get("src", "")) == "OFFLINE_FIREBASE"
	_check(tagged, "snapshot items are tagged as the shared bank")
	var on_disk: Variant = JSON.parse_string(FileAccess.get_file_as_string(cache.cache_path))
	_check(on_disk is Dictionary and (on_disk.get("items", []) as Array).size() == 2 and int(on_disk.get("sync_since", 0)) == 200,
		"the snapshot is on disk with its sync point")

	# --- 次の起動：差分だけを当てる ---
	var changed_b := good_b.duplicate(true)
	changed_b["c"] = ["6", "7"]
	cache.pages = [{"version": FirebaseQuizCache.CHANGES_VERSION, "items": [changed_b], "removed": ["a"], "sync_since": 300}]
	await cache._sync()
	published = cache.get_all_items()
	_check(published.size() == 1 and str(published[0].get("id", "")) == "b" and published[0].get("c") == ["6", "7"],
		"the delta updates one item and removes another", published)
	on_disk = JSON.parse_string(FileAccess.get_file_as_string(cache.cache_path))
	_check(on_disk is Dictionary and (on_disk.get("items", []) as Array).size() == 1 and int(on_disk.get("sync_since", 0)) == 300,
		"the delta is on disk with the new sync point")

	cache.free()
	for leftover: String in ["cache.json", "cache.tmp", "cache.bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(STORE + "/" + leftover))
	print("FIREBASE_CACHE_SAVE " + JSON.stringify({"checks": checks, "failures": failures, "passed": failures.is_empty()}))
	get_tree().quit(0 if failures.is_empty() else 1)


func _check(ok: bool, label: String, detail: Variant = null) -> void:
	checks += 1
	if not ok:
		failures.append(label if detail == null else "%s: %s" % [label, str(detail)])
