extends SceneTree

## ママチャリが廃止中のあいだ、選べない・出ない・解放されないことを確かめる。本体は tests/ride_retired_runtime.gd。
## ウィンドウありで流す。
##   Godot --path . --resolution 1280x720 --script tests/ride_retired_bootstrap.gd

func _initialize() -> void:
	call_deferred("boot")


func boot() -> void:
	root.add_child(load("res://tests/ride_retired_runtime.gd").new())
