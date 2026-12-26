extends SceneTree

## 固まり記録の、試合中の FPS の記録（tests/hitch_recorder_unit.gd）。
## Example: Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/hitch_recorder_bootstrap.gd

func _initialize() -> void:
	call_deferred("boot")

func boot() -> void:
	root.add_child(load("res://tests/hitch_recorder_unit.gd").new())
