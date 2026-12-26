extends SceneTree

## ママチャリの動き方（MamachariRide）を、画面なしで数値だけ確かめる。
##   Godot --headless --path . --script res://tests/mamachari_motion_bootstrap.gd


func _initialize() -> void:
	var test: Node = load("res://tests/mamachari_motion_unit.gd").new()
	root.add_child(test)
	var failures: Array = test.run()
	print("MAMACHARI_MOTION " + JSON.stringify({"passed": failures.is_empty(), "failures": failures}))
	quit(0 if failures.is_empty() else 1)
