extends Node

## デスクトップのタイトル画面（メインメニューのモード選択）で Esc を押すと「ゲームを終了しますか？」が出て、
## もう一度 Esc か「やめない」で閉じること、出ているあいだは他のキーが下のメニューへ届かないこと、
## 設定の手順・設定パネル・上に重ねる画面では出ないことを確かめる。「終了する」は押さない。
## 設定は書き換えない（保存先をテスト用に替え、最後に戻す）。
## 起動役は tests/title_escape_quit_bootstrap.gd。

const MobileUi = preload("res://scripts/core/mobile_ui.gd")
const MAIN_MENU := "res://ui/main_menu.tscn"
const OUT := "res://artifacts/title_escape_quit"
const SETTINGS := "user://title_escape_quit_settings.json"

var _checks := 0
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("run")


func run() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var saved_settings_path: String = GameManager.settings_path
	GameManager.settings_path = SETTINGS
	# メニューの最初の演出（ロゴとのこぎりの船）は見たことにする。
	QuizManager.set_meta("title_logo_intro_seen", true)
	QuizManager.set_meta("saw_dock_menu_seen", true)
	get_tree().change_scene_to_file(MAIN_MENU)
	var ready := await _wait_until(func() -> bool:
		return _menu() != null and not SceneTransition.is_transitioning() and not bool(_menu().get("_menu_exit_in_progress")), 20.0)
	_check(ready, "The main menu opens")
	if ready:
		await _seconds(1.5)
		await _exercise()
	GameManager.settings_path = saved_settings_path
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	print("TITLE_ESCAPE_QUIT " + JSON.stringify({"passed": _failures.is_empty(), "checks": _checks, "failures": _failures}))
	get_tree().quit(0 if _failures.is_empty() else 1)


func _exercise() -> void:
	var menu := _menu()
	_check(not MobileUi.is_touch_ui(), "The test runs as desktop (no mobile target)")

	# 初回の案内（チュートリアルのコース選択）が出ていたら、その上では終了の確認を出さない。
	var selector: Control = menu.get("_tutorial_selector")
	if selector != null and selector.visible:
		await _tap(KEY_ESCAPE)
		_check(not _quit_open(), "Esc over the tutorial course selector does not open the quit dialog")
		selector.emit_signal("dismissed")
		selector.call("hide_selector")
		await _seconds(0.6)
	_check(not bool(menu.call("_menu_overlay_open")), "Nothing covers the title screen")
	_check(menu.game_state.menu_step == Constants.MENU_STEP_MODE, "The menu is at the mode step (title)")

	# Esc で出る。
	await _tap(KEY_ESCAPE)
	_check(_quit_open(), "Esc on the title screen opens the quit dialog")
	var texts := _dialog_button_texts()
	_check(texts.has("終了する") and texts.has("やめない"), "The dialog has 終了する and やめない (%s)" % str(texts))
	await _shot("title_quit_dialog")

	# 出ているあいだの Enter / Space は下のメニューへ届かない（ゲームも始まらない・終了もしない）。
	await _tap(KEY_ENTER)
	await _tap(KEY_SPACE)
	_check(_quit_open(), "Enter and Space leave the quit dialog open")
	_check(_menu() != null and menu.game_state.menu_step == Constants.MENU_STEP_MODE and not SceneTransition.is_transitioning(),
		"Keys do not reach the menu under the dialog")

	# もう一度 Esc で閉じる。
	await _tap(KEY_ESCAPE)
	_check(not _quit_open(), "A second Esc closes the quit dialog")
	await _shot("title_after_close")

	# 「やめない」で閉じる。
	await _tap(KEY_ESCAPE)
	_check(_quit_open(), "Esc opens the quit dialog again")
	(MobileLifecycle.get("_quit_cancel") as Button).pressed.emit()
	await _seconds(0.2)
	_check(not _quit_open(), "やめない closes the quit dialog")

	# 設定の手順では出さない（これまでどおり何もしない）。
	menu.game_state.select_mode_and_continue(Constants.MODE_TEN)
	await _seconds(1.0)
	_check(menu.game_state.menu_step == Constants.MENU_STEP_CONFIG, "The menu moved to the config step")
	await _tap(KEY_ESCAPE)
	_check(not _quit_open(), "Esc at the config step does not open the quit dialog")
	_check(menu.game_state.menu_step == Constants.MENU_STEP_CONFIG, "Esc at the config step stays there")
	menu.game_state.back_to_mode_select()
	await _seconds(1.0)

	# 設定パネルが開いているときは出さない。
	menu.call("practice_open_settings")
	await _seconds(0.8)
	_check(bool(menu.call("practice_settings_open")), "The settings panel opened")
	await _tap(KEY_ESCAPE)
	_check(not _quit_open(), "Esc with the settings panel open does not open the quit dialog")
	menu.call("practice_close_settings")
	await _seconds(0.8)

	# タイトルへ戻ったら、また出る。
	if not bool(menu.call("practice_settings_open")):
		await _tap(KEY_ESCAPE)
		_check(_quit_open(), "Back at the title screen, Esc opens the quit dialog again")
		MobileLifecycle.close_quit_confirm()


func _quit_open() -> bool:
	return MobileLifecycle.is_quit_confirm_open()


func _dialog_button_texts() -> Array[String]:
	var texts: Array[String] = []
	var layer: Node = MobileLifecycle.get("_quit_layer")
	if layer != null:
		for node: Node in layer.find_children("*", "Button", true, false):
			texts.append((node as Button).text)
	return texts


func _tap(code: int) -> void:
	_send_key(code, true)
	await _seconds(0.1)
	_send_key(code, false)
	await _seconds(0.3)


func _send_key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func _menu() -> Node:
	var scene := get_tree().current_scene
	return scene if scene != null and scene.name == "MainMenu" else null


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT).path_join(label + ".png"))


func _seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _wait_until(condition: Callable, timeout: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
		push_error(description)
