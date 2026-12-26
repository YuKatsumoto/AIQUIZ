extends Node

## 異常終了の見張り（scripts/autoload/crash_sentinel.gd）：
## ・前回の記録が「動いている」のままなら異常終了。重い場面（起動の準備・試合・結果発表）なら 1 回で、
##   タイトル画面なら 2 回続いたときに、画質を下げる。
## ・落ちた回の記録（godot の記録・固まり記録）を crash_reports/ に残す。古いものは消す。
## ・ふつうに終了したら、次の起動では何もしない。
## あわせて、GPU の種類で決める画質の初期値と、卵の流体の「遅いフレームが続いた数」。
## 保存先は user://test_crash_sentinel/（プレイヤーのファイルには触らない）。
## ./Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/crash_sentinel_bootstrap.gd

const Sentinel := preload("res://scripts/autoload/crash_sentinel.gd")
const EggFluid := preload("res://scripts/world/goal_stand/goal_stand_egg_fluid.gd")
const STORE := "user://test_crash_sentinel"

var checks := 0
var failures: Array[String] = []


func _ready() -> void:
	call_deferred("run")


func _new_sentinel() -> Node:
	var sentinel: Node = Sentinel.new()
	sentinel.state_path = STORE + "/logs/session_state.json"
	sentinel.report_dir = STORE + "/logs/crash_reports"
	sentinel.log_dir = STORE + "/logs"
	return sentinel


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _wipe(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for sub: String in dir.get_directories():
		_wipe(folder.path_join(sub))
	for file_name: String in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(file_name)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))


func run() -> void:
	_wipe(STORE)

	# --- 判定（ファイルを使わない） ---
	_check(not bool(Sentinel.evaluate({}).abnormal), "no record means a first run, not a crash")
	_check(not bool(Sentinel.evaluate({"running": false, "phase": "match", "streak": 3}).abnormal), "a clean exit is not a crash")
	for phase: String in ["boot", "match", "result"]:
		var heavy: Dictionary = Sentinel.evaluate({"running": true, "phase": phase, "streak": 0})
		_check(bool(heavy.abnormal) and bool(heavy.safe_mode) and int(heavy.streak) == 1, "one crash in a heavy scene lowers the quality: " + phase, heavy)
	var menu: Dictionary = Sentinel.evaluate({"running": true, "phase": "menu", "streak": 0})
	_check(bool(menu.abnormal) and not bool(menu.safe_mode), "one crash on the title screen only keeps the record", menu)
	var menu_again: Dictionary = Sentinel.evaluate({"running": true, "phase": "menu", "streak": 1})
	_check(bool(menu_again.safe_mode) and int(menu_again.streak) == 2, "two crashes in a row lower the quality anywhere", menu_again)
	_check(Sentinel.lowered_quality("ultra") == "balanced" and Sentinel.lowered_quality("high") == "balanced",
		"high and ultra drop to balanced (no supersampling, no GPU fluid)")
	_check(Sentinel.lowered_quality("balanced") == "low" and Sentinel.lowered_quality("low") == "low", "below that it steps down and stops at the lowest")
	_check(not EggFluid.DETAIL.has(Sentinel.lowered_quality("ultra")), "the lowered quality has no GPU fluid")
	_check(Sentinel.phase_for(true, "MainMenu", "") == "boot" and Sentinel.phase_for(false, "StartupBoot", "") == "boot", "startup is the boot phase")
	_check(Sentinel.phase_for(false, "MainMenu", "PLAYING") == "menu", "the title screen is the menu phase")
	_check(Sentinel.phase_for(false, "GameWorld", "PLAYING") == "match" and Sentinel.phase_for(false, "GameWorld", "SUDDEN_DEATH") == "match", "a running match is the match phase")
	var result_ok := true
	for state: String in ["GAME_OVER", "RESULT_CEREMONY", "CLEAR"]:
		result_ok = result_ok and Sentinel.phase_for(false, "GameWorld", state) == "result"
	_check(result_ok, "the results are the result phase")
	_check(Sentinel.previous_log_name(PackedStringArray(["godot.log", "godot2026-12-17T09.00.00.log", "godot2026-12-18T18.10.48.log", "hitches.log"]))
		== "godot2026-12-18T18.10.48.log", "the newest rotated log is the previous session's")
	_check(Sentinel.previous_log_name(PackedStringArray(["godot.log"])) == "", "a first run has no previous log")
	_check(Sentinel.notice_text("balanced").contains("標準"), "the notice names the new quality", Sentinel.notice_text("balanced"))

	# --- 起動 1：はじめて。何も下げず、「動いている」と書く ---
	var first := _new_sentinel()
	_check(first.open_session("high") == "high", "a first run keeps its quality")
	var state: Dictionary = Sentinel.read_state(first.state_path)
	_check(bool(state.get("running", false)) and str(state.get("phase", "")) == "boot" and int(state.get("streak", -1)) == 0,
		"the session is marked as running", state)
	# 試合の結果発表まで進んだところで落ちた、ということにする
	first._phase = "result"
	first._write_state(true, "GameWorld", "RESULT_CEREMONY", "high")
	first.free()  # ツリーに入っていないので、終了の印は付かない（＝落ちた）

	# --- 起動 2：前回は結果発表で落ちた。画質を下げ、記録を残す ---
	_write(STORE + "/logs/godot.log", "this session")
	_write(STORE + "/logs/godot2026-12-18T18.10.48.log", "previous session log")
	_write(STORE + "/logs/hitches.log", "{\"hitch\":1}\n")
	var second := _new_sentinel()
	_check(second.open_session("high") == "balanced", "a crash during the results lowers high to balanced")
	_check(second.lowered_from == "high" and second.lowered_to == "balanced" and second._notice_pending, "the player will be told")
	var reports := DirAccess.get_directories_at(second.report_dir)
	_check(reports.size() == 1, "one crash report is kept", reports)
	if reports.size() == 1:
		var folder: String = second.report_dir.path_join(reports[0])
		var summary: Dictionary = Sentinel.read_state(folder.path_join("summary.json"))
		_check(str(summary.get("phase", "")) == "result" and str(summary.get("state", "")) == "RESULT_CEREMONY"
			and str(summary.get("quality_before", "")) == "high" and str(summary.get("quality_after", "")) == "balanced",
			"the report says where it crashed and what changed", summary)
		_check(FileAccess.get_file_as_string(folder.path_join("godot.log")) == "previous session log", "the report holds the crashed session's log")
		_check(FileAccess.get_file_as_string(folder.path_join("hitches.log")) == "{\"hitch\":1}\n", "the report holds the hitch log")
	state = Sentinel.read_state(second.state_path)
	_check(bool(state.get("running", false)) and int(state.get("streak", 0)) == 1, "the streak is carried while this session runs", state)

	# --- ふつうに終了：次の起動では何もしない ---
	add_child(second)
	await get_tree().process_frame
	remove_child(second)  # _exit_tree が終了の印を付ける
	second.free()
	state = Sentinel.read_state(STORE + "/logs/session_state.json")
	_check(not bool(state.get("running", true)) and int(state.get("streak", -1)) == 0, "a clean exit clears the mark and the streak", state)
	var third := _new_sentinel()
	_check(third.open_session("balanced") == "balanced" and not bool(third.verdict.abnormal) and third.lowered_to.is_empty(),
		"after a clean exit nothing is lowered")
	_check(DirAccess.get_directories_at(third.report_dir).size() == 1, "and no new report is written")
	third.free()

	# --- 古い記録は消す ---
	for index: int in range(Sentinel.MAX_REPORTS + 3):
		_write(STORE + "/logs/crash_reports/20260101_00000%d/summary.json" % index, "{}")
	var fourth := _new_sentinel()
	fourth._drop_old_reports()
	var kept := DirAccess.get_directories_at(fourth.report_dir)
	_check(kept.size() == Sentinel.MAX_REPORTS and not kept.has("20260101_000000"), "only the newest reports are kept", kept)
	fourth.free()

	# --- GPU の種類で決める画質の初期値 ---
	_check(GraphicsQuality.desktop_default(RenderingDevice.DEVICE_TYPE_DISCRETE_GPU) == "high", "a discrete GPU starts on high")
	_check(GraphicsQuality.desktop_default(RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU) == "balanced", "an integrated GPU starts on balanced")
	_check(GraphicsQuality.desktop_default(RenderingDevice.DEVICE_TYPE_CPU) == "balanced"
		and GraphicsQuality.desktop_default(RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU) == "balanced", "software and virtual GPUs start on balanced")
	_check(GraphicsQuality.desktop_default(RenderingDevice.DEVICE_TYPE_OTHER) == "high", "an unknown GPU type keeps the old default")
	_check(GameManager.default_graphics_quality() == "high", "headless runs keep the old default (tests)", GameManager.default_graphics_quality())
	_check(not Sentinel.is_supported(), "the sentinel is off in headless runs")
	_check(GameManager.get_node_or_null("CrashSentinel") == null, "and GameManager did not start one")

	# --- 卵の流体：遅いフレームが続いた数 ---
	var streak := 0
	for index: int in range(EggFluid.SLOW_FRAMES):
		streak = EggFluid.slow_streak(streak, 80.0, true)
	_check(streak == EggFluid.SLOW_FRAMES, "slow frames in a row add up", streak)
	_check(EggFluid.slow_streak(streak, 16.0, true) == 0, "one frame in time resets the count")
	_check(EggFluid.slow_streak(5, 300.0, false) == 0, "frames without live fluid do not count")
	_check(not EggFluid.wanted("high", false), "no GPU fluid without a rendering device (headless)")

	_wipe(STORE)
	print("CRASH_SENTINEL " + JSON.stringify({"checks": checks, "failures": failures, "passed": failures.is_empty()}))
	get_tree().quit(0 if failures.is_empty() else 1)


func _check(ok: bool, label: String, detail: Variant = null) -> void:
	checks += 1
	if not ok:
		failures.append(label if detail == null else "%s: %s" % [label, str(detail)])
