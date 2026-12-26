extends SceneTree

## 共有バンクの取り込みを試合の舞台の外で行い、保存を数フレームに分けて書く（tests/firebase_cache_save_unit.gd）。
## Example: Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/firebase_cache_save_bootstrap.gd

func _initialize() -> void:
	call_deferred("boot")

func boot() -> void:
	root.add_child(load("res://tests/firebase_cache_save_unit.gd").new())
