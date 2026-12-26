extends Node

## ママチャリが廃止中（RideData.retired）のあいだ、選べない・出ない・解放されないことを確かめる。
## 解放済みで、ママチャリを選んだ記録が残っているPCを想定する（いちばん出てしまいやすい場合）。
##   → 記録を読んでも「なし」になる ／ 条件に届いても解放されない ／ カスタマイズの「スキン」に欄が出ない
## 解放の記録とスキンの保存先はテスト用に差し替え、終わったら元に戻す。ウィンドウありで流す：
##   Godot --path . --resolution 1280x720 --script tests/ride_retired_bootstrap.gd
## 撮った画像は artifacts/secret_ride_ui/。

const OUT := "res://artifacts/secret_ride_ui/"
const SETTINGS := "user://ride_retired_settings.json"
const SKINS := "user://ride_retired_skins.json"
const UNLOCKS := "user://ride_retired_unlocks.json"
const MAIN_MENU := "res://ui/main_menu.tscn"
const SIZE := Vector2i(1280, 720)

var gs: QuizGameState
var _saved := {}
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("run")


func run() -> void:
	get_tree().root.size = SIZE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	gs = QuizManager.game_state
	_saved = {"path": GameManager.settings_path, "skin_path": PlayerSkinStore.path, "unlock_path": UnlockStore.path,
		"llm": QuizManager.provider.llm_mode}
	GameManager.settings_path = SETTINGS
	PlayerSkinStore.flush()
	PlayerSkinStore.path = SKINS
	UnlockStore.path = UNLOCKS
	var ride := RideData.RIDE_MAMACHARI
	_check(RideData.is_retired(ride), "the ride is marked retired")

	# 解放済みで、2人ともママチャリを選んだ記録を作る。
	_write(UNLOCKS, {"version": 1, "unlocked": {"mamachari": {"at": 1, "seen": true}}})
	_write(SKINS, {"version": 1, "players": {"1": {"ride": ride}, "2": {"ride": ride}}})
	UnlockStore.load_from_disk()
	PlayerSkinStore.load_from_disk()
	PlayerSkinStore.apply_to_state(gs)
	_check(UnlockStore.is_unlocked(UnlockStore.MAMACHARI), "the test profile has it unlocked")
	_check(not RideData.is_selectable(ride), "an unlocked profile cannot select it")
	_check(gs.p1_ride == RideData.RIDE_NONE and gs.p2_ride == RideData.RIDE_NONE, "a saved choice is read as none")
	PlayerSkinStore.set_ride(1, ride)
	_check(PlayerSkinStore.get_ride(1) == RideData.RIDE_NONE, "the store refuses the retired ride")
	_check(RideData.active(ride) == RideData.RIDE_NONE, "a match (or a replay that recorded it) shows no ride")

	# 条件に届いても解放されない。
	UnlockStore.reset_memory()
	_check(UnlockStore.report_endless_progress(Constants.MODE_ENDLESS, "難しい", 99).is_empty()
		and not UnlockStore.is_unlocked(UnlockStore.MAMACHARI), "reaching the condition does not unlock it")

	# カスタマイズの「スキン」に、シークレットの欄が出ない。
	GameManager.practice_intro_seen = true
	QuizManager.set_meta("title_logo_intro_seen", true)
	QuizManager.set_meta("saw_dock_menu_seen", true)
	QuizManager.provider.set_llm_mode("OFFLINE")
	gs.num_players = 1
	PracticeSession.return_to_select = false
	PracticeSession.resume_in_menu = {}
	PracticeSession.launch_next = ""
	get_tree().change_scene_to_file(MAIN_MENU)
	var ready := await _wait(func() -> bool:
		var scene := get_tree().current_scene
		return scene != null and scene.scene_file_path == MAIN_MENU and scene.has_method(&"practice_customize") \
			and scene.is_node_ready() and not SceneTransition.is_transitioning(), 25000)
	if not ready:
		_failures.append("the main menu did not open")
		_finish()
		return
	await _seconds(4.0)
	var menu := get_tree().current_scene as Control
	menu.call(&"practice_menu_show_config")
	await _seconds(1.2)
	menu.call(&"practice_open_customize")
	await _wait(func() -> bool: return bool(menu.call(&"practice_customize_ready")), 6000)
	await _seconds(1.5)
	var customize := menu.call(&"practice_customize") as Control
	var tab := customize.call(&"practice_coach_target", &"tab_skin") as BaseButton
	if tab != null:
		tab.pressed.emit()
	await _seconds(1.6)
	_check(customize.find_child("SecretRideButton", true, false) == null, "the secret button is gone")
	_check(customize.find_child("SecretRideHint", true, false) == null, "the secret hint is gone")
	var bikes := 0
	for node: Node in get_tree().root.find_children("MamachariRig*", "Node3D", true, false):
		bikes += 1
	_check(bikes == 0, "no bike is created")
	await _shot("6_retired_skin_tab")
	_finish()


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)


func _write(user_path: String, data: Dictionary) -> void:
	var file := FileAccess.open(user_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _shot(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.get_size() != SIZE:
		image.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
	image.save_png(ProjectSettings.globalize_path(OUT + label + ".png"))


func _wait(condition: Callable, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return bool(condition.call())


func _seconds(duration: float) -> void:
	await get_tree().create_timer(duration, true).timeout


func _finish() -> void:
	GameManager.settings_path = str(_saved.path)
	PlayerSkinStore.path = str(_saved.skin_path)
	UnlockStore.path = str(_saved.unlock_path)
	UnlockStore.load_from_disk()
	PlayerSkinStore.load_into(gs)
	QuizManager.provider.set_llm_mode(str(_saved.llm))
	for user_path: String in [SETTINGS, SKINS, UNLOCKS]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(user_path))
	print("RIDE_RETIRED " + JSON.stringify({"passed": _failures.is_empty(), "failures": _failures}))
	get_tree().quit(0 if _failures.is_empty() else 1)
