extends SceneTree

## 2人プレイで、2人ともママチャリに乗った姿を本番の試合の画面で確かめる。本体は tests/mamachari_duo_runtime.gd。
## ウィンドウありで流す。
##   Godot --path . --resolution 1280x720 --script tests/mamachari_duo_bootstrap.gd --fixed-fps 60
## 撮った画像は artifacts/mamachari_ride/。

func _initialize() -> void:
	call_deferred("boot")


func boot() -> void:
	root.add_child(load("res://tests/mamachari_duo_runtime.gd").new())
