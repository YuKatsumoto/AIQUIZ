extends Node

## 異常終了の見張り。GameManager が起動時に子として作る（PC の書き出し版だけ）。
##
## ・起動したら user://logs/session_state.json に「動いている」と書き、場面が変わるたびに書き直し、
##   ふつうに終了するときに「終わった」と書く。次の起動で「動いている」のままなら、前回は落ちた
##   （または固まって強制終了された）と分かる。
## ・前回が落ちていたら、その回の記録（godot の記録・固まり記録）を user://logs/crash_reports/ に写す。
##   記録は起動のたびに古いものから消えていくので、原因を調べる前に無くならないようにする。
## ・落ちたのが重い場面（起動の準備・試合・結果発表）か、2 回続けて落ちていたら、画質を下げて起動する
##   （「高」「最高」→「バランス」で、スーパーサンプリングと卵の流体が切れる。それより下は一段ずつ）。
##   同じ場面で何度も落ちないようにするため。
##   下げたことはタイトル画面で知らせる。設定画面でいつでも戻せる。
## ・結果発表で落ちたときは、画質とは別に「結果発表の安全レベル」（scripts/core/finale_safety.gd）も上がる。
##   そのために、落ちたときのレベルを session_state.json に、結果発表の足あとを crash_reports に残す。
##
## 落ちること自体は防げない場合がある（GPU ドライバーの応答停止からは、エンジンが復帰できない）。

const STATE_PATH := "user://logs/session_state.json"
const REPORT_DIR := "user://logs/crash_reports"
const LOG_DIR := "user://logs"
## 残しておく異常終了の記録の数（古いものから消す）。
const MAX_REPORTS := 5
## 写す記録の大きさの上限（末尾からこのバイト数だけ）。
const MAX_LOG_COPY_BYTES := 1024 * 1024

const PHASE_BOOT := "boot"
const PHASE_MENU := "menu"
const PHASE_MATCH := "match"
const PHASE_RESULT := "result"
## 描画が重い場面。ここで落ちたら、1 回で画質を下げる。
const HEAVY_PHASES: Array[String] = [PHASE_BOOT, PHASE_MATCH, PHASE_RESULT]
## これだけ続けて落ちたら、場面によらず画質を下げる。
const STREAK_FOR_SAFE_MODE := 2
const RESULT_STATES: Array[String] = ["GAME_OVER", "RESULT_CEREMONY", "CLEAR"]

const NOTICE_FONT: Font = preload("res://resources/fonts/NotoSansJP-Medium.otf")
const NOTICE_SECONDS := 12.0

## 調べるとき用に差し替えられる（テストはプレイヤーのファイルに触らない）。
var state_path := STATE_PATH
var report_dir := REPORT_DIR
var log_dir := LOG_DIR

## 前回の終わり方（open_session が入れる）。{abnormal, streak, safe_mode, phase, state}
var verdict := {}
## 前回の session_state.json の中身（open_session が入れる）。
var previous_state := {}
## いまの「結果発表の安全レベル」（FinaleSafety.level）。落ちたときのレベルが次の起動で分かるように書いておく。
var finale_level := 0
## 画質を下げたとき、下げる前と後。下げていなければ空。
var lowered_from := ""
var lowered_to := ""

var _phase := ""
var _streak := 0
var _started := ""
var _notice_pending := false
var _closed := false
var _quality_now := ""


## 見張るのは PC の書き出し版だけ。エディターの実行は停止ボタンで毎回「異常終了」になり、
## スマホは裏に回ったアプリを OS が終わらせるのがふつうなので、どちらも見ない。
static func is_supported() -> bool:
	if DisplayServer.get_name() == "headless" or GraphicsQuality.is_mobile_target():
		return false
	if OS.get_environment("TESTOPIA_CRASH_SENTINEL") == "0":
		# 自動の診断（わざと落ちる条件を試す）では、見張りを止める：画質も安全レベルも変えない。
		return false
	if OS.has_feature("editor"):
		# エディターからの実行で動きを確かめるとき用。
		return OS.get_environment("TESTOPIA_CRASH_SENTINEL") == "1"
	return true


## 前回の記録から、どう終わったかを決める。
static func evaluate(previous: Dictionary) -> Dictionary:
	var abnormal := bool(previous.get("running", false))
	var streak := int(previous.get("streak", 0)) + 1 if abnormal else 0
	var phase := str(previous.get("phase", ""))
	return {
		"abnormal": abnormal,
		"streak": streak,
		"phase": phase,
		"state": str(previous.get("state", "")),
		"safe_mode": abnormal and (phase in HEAVY_PHASES or streak >= STREAK_FOR_SAFE_MODE),
	}


## 落ちたあとに使う画質。「高」「最高」は「バランス」まで下げる（スーパーサンプリングと卵の流体が切れるのは
## 「バランス」から）。それより下は一段ずつ。いちばん下ならそのまま。
static func lowered_quality(quality: String) -> String:
	var index := GraphicsQuality.rank(quality)
	return GraphicsQuality.VALID_QUALITIES[maxi(mini(index - 1, GraphicsQuality.rank(GraphicsQuality.BALANCED)), 0)]


## いまの場面。scene_name は現在のシーンの名前、state は試合の状態。
static func phase_for(loading: bool, scene_name: String, state: String) -> String:
	if loading or scene_name == "StartupBoot":
		return PHASE_BOOT
	if scene_name == "GameWorld":
		return PHASE_RESULT if state in RESULT_STATES else PHASE_MATCH
	return PHASE_MENU


static func read_state(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## 起動のはじめ（画質を描画に渡す前）に呼ぶ。前回の終わり方を調べ、記録を残し、今回の「動いている」を書く。
## 返す値は、今回使う画質（下げる必要がなければ quality のまま）。
func open_session(quality: String) -> String:
	previous_state = read_state(state_path)
	verdict = evaluate(previous_state)
	_streak = int(verdict.streak)
	_started = Time.get_datetime_string_from_system(false, true)
	var use_quality := quality
	if bool(verdict.abnormal):
		if bool(verdict.safe_mode):
			use_quality = lowered_quality(quality)
			if use_quality != quality:
				lowered_from = quality
				lowered_to = use_quality
				_notice_pending = true
		_save_report(previous_state, quality, use_quality)
		print("[CrashSentinel] previous session ended abnormally (phase=%s state=%s streak=%d) quality %s -> %s" % [
			verdict.phase, verdict.state, _streak, quality, use_quality])
	_phase = PHASE_BOOT
	_quality_now = use_quality
	_write_state(true, "", "", use_quality)
	return use_quality


## 今回の「結果発表の安全レベル」を記録に入れる（GameManager が FinaleSafety.start のあとに呼ぶ）。
func note_finale_level(value: int) -> void:
	finale_level = value
	_write_state(true, "", "", _quality_now)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	var scene_name := String(scene.name) if scene != null else ""
	var gs: QuizGameState = QuizManager.game_state if QuizManager != null else null
	var state := String(gs.game_state) if gs != null else ""
	var phase := phase_for(GameManager.startup_loading, scene_name, state)
	if phase != _phase:
		_phase = phase
		_write_state(true, scene_name, state, GameManager.graphics_quality)
	if _notice_pending and phase == PHASE_MENU and scene_name == "MainMenu" and not SceneTransition.is_transitioning():
		_notice_pending = false
		_show_notice()


## ふつうに終了するとき。ここまで来れば「落ちた」ではない。
## ウィンドウを閉じたとき（× ボタン・Alt+F4）は、片付けが始まる前のこの知らせで印を付ける。
## ゲームの中から終了したとき（get_tree().quit()）は、シーンツリーの片付け（_exit_tree）で付ける。
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and get_tree().auto_accept_quit:
		_mark_clean_exit()


func _exit_tree() -> void:
	_mark_clean_exit()


func _mark_clean_exit() -> void:
	if _closed:
		return
	_closed = true
	set_process(false)
	_streak = 0
	_write_state(false, "", "", GameManager.graphics_quality)


func _write_state(running: bool, scene_name: String, state: String, quality: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(state_path.get_base_dir()))
	var file := FileAccess.open(state_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"running": running,
		"streak": _streak,
		"phase": _phase,
		"scene": scene_name,
		"state": state,
		"quality": quality,
		"finale_level": finale_level,
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"gpu": RenderingServer.get_video_adapter_name(),
		"started": _started,
		"updated": Time.get_datetime_string_from_system(false, true),
	}))
	file.close()


## 落ちた回の記録を crash_reports/<日時>/ に写す：まとめ（summary.json）、その回の godot の記録、固まり記録、
## 結果発表の足あと。
func _save_report(previous: Dictionary, quality_before: String, quality_after: String) -> void:
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "").replace("-", "").replace(" ", "_")
	var folder := report_dir.path_join(stamp)
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder)) != OK:
		return
	var summary := previous.duplicate()
	summary["found_at"] = Time.get_datetime_string_from_system(false, true)
	summary["streak"] = _streak
	summary["quality_before"] = quality_before
	summary["quality_after"] = quality_after
	var file := FileAccess.open(folder.path_join("summary.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(summary, "\t"))
		file.close()
	var previous_log := previous_log_name(_file_names(log_dir))
	if not previous_log.is_empty():
		_copy_tail(log_dir.path_join(previous_log), folder.path_join("godot.log"))
	_copy_tail(log_dir.path_join("hitches.log"), folder.path_join("hitches.log"))
	# 結果発表の足あと（FinaleSafety）。落ちたのが結果発表なら、どの合図の直後で止まったかが残っている。
	_copy_tail(log_dir.path_join("finale_trace.log"), folder.path_join("finale_trace.log"))
	_drop_old_reports()


## 前回の起動の記録のファイル名。エンジンは起動のたびに、前の godot.log を日時つきの名前に変える
## （godot2026-12-18T18.10.48.log）。名前の大きいものがいちばん新しい。
static func previous_log_name(names: PackedStringArray) -> String:
	var best := ""
	for file_name: String in names:
		if file_name.begins_with("godot") and file_name.ends_with(".log") and file_name != "godot.log" and file_name > best:
			best = file_name
	return best


static func _file_names(folder: String) -> PackedStringArray:
	var dir := DirAccess.open(folder)
	return dir.get_files() if dir != null else PackedStringArray()


static func _copy_tail(from_path: String, to_path: String) -> void:
	var source := FileAccess.open(from_path, FileAccess.READ)
	if source == null:
		return
	var length := source.get_length()
	source.seek(maxi(0, length - MAX_LOG_COPY_BYTES))
	var bytes := source.get_buffer(mini(length, MAX_LOG_COPY_BYTES))
	source.close()
	var target := FileAccess.open(to_path, FileAccess.WRITE)
	if target != null:
		target.store_buffer(bytes)
		target.close()


func _drop_old_reports() -> void:
	var dir := DirAccess.open(report_dir)
	if dir == null:
		return
	var folders := dir.get_directories()
	folders.sort()
	while folders.size() > MAX_REPORTS:
		var old := report_dir.path_join(folders[0])
		folders.remove_at(0)
		for file_name: String in _file_names(old):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(old.path_join(file_name)))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(old))


## タイトル画面の上のほうに、画質を下げたことを短く出す（入力は受けない。しばらくして消える）。
func _show_notice() -> void:
	var layer := CanvasLayer.new()
	layer.name = "CrashNotice"
	layer.layer = 90
	add_child(layer)
	var anchor := CenterContainer.new()
	anchor.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	anchor.offset_top = 14.0
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(anchor)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.09, 0.14, 0.92)
	box.border_color = Color(0.55, 0.72, 0.92, 0.85)
	box.set_border_width_all(2)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(12.0)
	panel.add_theme_stylebox_override("panel", box)
	anchor.add_child(panel)
	var label := Label.new()
	label.text = notice_text(lowered_to)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", NOTICE_FONT)
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(0.78, 0.88, 1.0))
	panel.add_child(label)
	panel.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(panel, "modulate:a", 1.0, 0.4)
	tween.tween_interval(NOTICE_SECONDS)
	tween.tween_property(panel, "modulate:a", 0.0, 0.6)
	tween.tween_callback(layer.queue_free)


static func notice_text(quality: String) -> String:
	return "前回はゲームが正常に終了しませんでした。\n画質を「%s」に下げて起動しています（設定でいつでも変えられます）。" % GraphicsQuality.display_name(quality)
