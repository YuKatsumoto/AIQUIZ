extends Node

## 固まり記録（scripts/autoload/hitch_recorder.gd）の、試合中の FPS の記録：
## ・FPS が目標の 8 割を下回る区間が 5 秒続いたら "slow" を 1 行書く（30 秒に 1 回まで）。
## ・ウィンドウが裏にある間のフレームは数えない。
## ・試合の場面を出たら、その試合のまとめ（"match"）を 1 行書く。10 秒より短い試合は書かない。
## 保存先は user://test_hitch_recorder/（プレイヤーの記録には触らない）。
## ./Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/hitch_recorder_bootstrap.gd

const Recorder := preload("res://scripts/autoload/hitch_recorder.gd")
const STORE := "user://test_hitch_recorder"
const LOG := STORE + "/hitches.log"

var checks := 0
var failures: Array[String] = []
var _clock_usec := 1000000


func _ready() -> void:
	call_deferred("run")


func _context(in_match: bool, focused := true) -> Dictionary:
	return {
		"scene": "GameWorld" if in_match else "MainMenu",
		"state": "PLAYING" if in_match else "MENU",
		"wall": 3,
		"players": 2,
		"mode": "TEN_QUESTIONS",
		"in_match": in_match,
		"transition": false,
		"loading": false,
		"paused": false,
		"focused": focused,
	}


## frame_ms のフレームを seconds 秒ぶん流す。
func _feed(recorder: Node, frame_ms: float, seconds: float, in_match := true, focused := true) -> void:
	var context := _context(in_match, focused)
	var frames := int(round(seconds * 1000.0 / frame_ms))
	for i in frames:
		_clock_usec += int(frame_ms * 1000.0)
		recorder.call("_track_frame_rate", frame_ms, context, _clock_usec)


## 数えかけの 5 秒の区間を捨てる（ウィンドウが裏に回ったフレームを 1 つ流す）。試合は続いたまま。
func _restart_window(recorder: Node) -> void:
	_clock_usec += 16000
	recorder.call("_track_frame_rate", 16.0, _context(true, false), _clock_usec)


func _lines(kind: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not FileAccess.file_exists(LOG):
		return out
	for line: String in FileAccess.get_file_as_string(LOG).split("\n", false):
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary and (parsed as Dictionary).get(kind, false) == true:
			out.append(parsed)
	return out


func _wipe(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for file_name: String in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(file_name)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))


func run() -> void:
	_wipe(STORE)
	var saved_max_fps := Engine.max_fps
	Engine.max_fps = 0

	_check(is_equal_approx(Recorder.slow_target_fps(60.0, 0), 60.0), "60 Hz screen aims at 60")
	_check(is_equal_approx(Recorder.slow_target_fps(144.0, 0), 60.0), "a fast screen still aims at 60")
	_check(is_equal_approx(Recorder.slow_target_fps(144.0, 30), 30.0), "the FPS cap lowers the aim")
	_check(is_equal_approx(Recorder.slow_target_fps(50.0, 0), 50.0), "a 50 Hz screen aims at 50")
	_check(is_equal_approx(Recorder.slow_target_fps(-1.0, 0), 60.0), "unknown refresh rate aims at 60")

	var recorder: Node = Recorder.new()
	recorder.log_path = LOG
	recorder.old_log_path = STORE + "/hitches.old.log"
	add_child(recorder)
	# フレームは手で流す（本物の _process は、いまの場面＝試合の外として数えてしまう）。
	recorder.set_process(false)

	# 60fps で 12 秒：遅い区間は無い。
	_feed(recorder, 1000.0 / 60.0, 12.0)
	_check(_lines("slow").is_empty(), "a match at 60 fps writes no slow line", _lines("slow").size())

	# 40fps（60 の 8 割 = 48 を下回る）で 6 秒：1 行。
	_restart_window(recorder)
	_feed(recorder, 25.0, 6.0)
	var slow := _lines("slow")
	_check(slow.size() == 1, "five slow seconds write one line", slow.size())
	if slow.size() == 1:
		_check(absf(float(slow[0].get("fps", 0.0)) - 40.0) < 1.5, "the line has the frame rate", slow[0].get("fps"))
		_check(is_equal_approx(float(slow[0].get("target_fps", 0.0)), 60.0), "the line has the aim", slow[0].get("target_fps"))
		_check(slow[0].get("render") is Dictionary and (slow[0]["render"] as Dictionary).has("quality"), "the line has the quality", slow[0].get("render"))
		_check(String(slow[0].get("state", "")) == "PLAYING" and int(slow[0].get("players", 0)) == 2, "the line has the match context")

	# そのまま遅くても、30 秒たつまでは次の行を書かない。
	_feed(recorder, 25.0, 15.0)
	_check(_lines("slow").size() == 1, "no second line within the gap", _lines("slow").size())
	_feed(recorder, 25.0, 20.0)
	_check(_lines("slow").size() == 2, "a second line after the gap", _lines("slow").size())

	# ウィンドウが裏にある間のフレームは数えない（その前の区間も捨てる）。
	_clock_usec += 40 * 1000000
	_restart_window(recorder)
	_feed(recorder, 25.0, 3.0)
	_feed(recorder, 500.0, 4.0, true, false)
	_feed(recorder, 1000.0 / 60.0, 5.5)
	_check(_lines("slow").size() == 2, "frames in the background do not count", _lines("slow").size())

	# 試合を出たら、まとめを 1 行。
	_check(_lines("match").is_empty(), "no summary while the match goes on")
	_feed(recorder, 1000.0 / 60.0, 0.1, false)
	var summaries := _lines("match")
	_check(summaries.size() == 1, "leaving the match writes one summary", summaries.size())
	if summaries.size() == 1:
		var summary := summaries[0]
		_check(float(summary.get("seconds", 0.0)) > 60.0, "the summary has the length", summary.get("seconds"))
		var avg := float(summary.get("avg_fps", 0.0))
		_check(avg > 40.0 and avg < 60.0, "the summary has the average frame rate", avg)
		var over: Dictionary = summary.get("frames_over_ms", {})
		_check(int(over.get("20", 0)) > 1000 and int(over.get("33", -1)) == 0, "the summary counts long frames", over)
		_check(int(summary.get("players", 0)) == 2 and String(summary.get("mode", "")) == "TEN_QUESTIONS", "the summary has the match context")

	# 短い試合（10 秒未満）は書かない。次の試合は 0 から数える。
	_feed(recorder, 1000.0 / 60.0, 4.0)
	_feed(recorder, 1000.0 / 60.0, 0.1, false)
	_check(_lines("match").size() == 1, "a short match writes no summary", _lines("match").size())
	_feed(recorder, 1000.0 / 60.0, 11.0)
	_feed(recorder, 1000.0 / 60.0, 0.1, false)
	summaries = _lines("match")
	_check(summaries.size() == 2, "the next match gets its own summary", summaries.size())
	if summaries.size() == 2:
		_check(absf(float(summaries[1].get("seconds", 0.0)) - 11.0) < 0.5, "the next summary starts from zero", summaries[1].get("seconds"))
		_check(absf(float(summaries[1].get("avg_fps", 0.0)) - 60.0) < 1.0, "the next summary has its own frame rate", summaries[1].get("avg_fps"))

	Engine.max_fps = saved_max_fps
	recorder.queue_free()
	_wipe(STORE)
	print("HITCH_RECORDER " + JSON.stringify({"checks": checks, "failures": failures, "passed": failures.is_empty()}))
	get_tree().quit(0 if failures.is_empty() else 1)


func _check(ok: bool, label: String, detail: Variant = null) -> void:
	checks += 1
	if not ok:
		failures.append(label if detail == null else "%s: %s" % [label, str(detail)])
