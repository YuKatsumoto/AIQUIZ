extends SceneTree

## 結果発表の安全レベルと足あとの記録（tests/finale_safety_unit.gd）。
## Example: Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/finale_safety_bootstrap.gd

func _initialize() -> void:
	call_deferred("boot")

func boot() -> void:
	root.add_child(load("res://tests/finale_safety_unit.gd").new())
