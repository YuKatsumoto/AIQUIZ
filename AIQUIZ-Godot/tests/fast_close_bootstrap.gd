extends SceneTree

## ウィンドウを閉じたあとの見張り（GameManager._begin_fast_close）。
## 後片付けが終わらない PC のまねをして（メインスレッドを 20 秒止める）、上限の時間でプロセスが止まるかを見る。
## このテストは「止められる」のが正しい終わり方：FAST_CLOSE armed のあと、約 1.5 秒でプロセスが消え、
## FAST_CLOSE NOT_KILLED は出ない。画面つきで実行する（--headless では仕組みを使わない）。
## Example: Godot_v4.7.2-stable_win64_console.exe --path . --script res://tests/fast_close_bootstrap.gd


func _initialize() -> void:
	call_deferred("boot")


func boot() -> void:
	var game_manager := root.get_node("GameManager")
	await process_frame
	await process_frame
	game_manager.set("close_deadline_sec", 1.5)
	var before := DisplayServer.window_get_mode()
	game_manager.call("_begin_fast_close")
	await process_frame
	print("FAST_CLOSE armed supported=%s mode_before=%d mode_after=%d minimized=%s" % [
		game_manager.call("fast_close_supported"), before, DisplayServer.window_get_mode(),
		DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED])
	OS.delay_msec(20000)
	print("FAST_CLOSE NOT_KILLED")
	quit(1)
