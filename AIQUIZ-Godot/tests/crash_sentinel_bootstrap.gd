extends SceneTree

## 異常終了の見張りと、GPU の種類で決める画質の初期値（tests/crash_sentinel_unit.gd）。
## Example: Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/crash_sentinel_bootstrap.gd

func _initialize() -> void:
	call_deferred("boot")

func boot() -> void:
	root.add_child(load("res://tests/crash_sentinel_unit.gd").new())
