extends "res://tests/perf_bootstrap_base.gd"

## 扉の破片の確認：1 人の試合を自動で走らせ（計測ハーネスの perf_runtime）、破片の動きを door_debris_observer が記録する。
## Run: Godot --path . --script res://tests/door_debris_bootstrap.gd -- --walls=5 --start=direct --shot_dir=<絶対パス>


func _measure() -> String:
	return "endless"


func _boot() -> void:
	super._boot()
	var observer: Node = (load("res://tests/door_debris_observer.gd") as Script).new()
	observer.set("shot_dir", String(_args.get("shot_dir", "")))
	observer.set("saw_cam", String(_args.get("saw_cam", "0")) == "1")
	root.add_child(observer)
