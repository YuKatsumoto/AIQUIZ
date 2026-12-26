extends SceneTree

## デスクトップのタイトル画面で Esc を押すと「ゲームを終了しますか？」が出ることの実機の確かめ。
## 本体は tests/title_escape_quit_runtime.gd（--script で読んだスクリプトは自動読み込みの名前が
## 見えないので、自動読み込みができてから読む）。ウィンドウありで流す。
##   Godot --path . --script res://tests/title_escape_quit_bootstrap.gd
## 撮った画面は artifacts/title_escape_quit/。


func _initialize() -> void:
	call_deferred("boot")


func boot() -> void:
	root.add_child(load("res://tests/title_escape_quit_runtime.gd").new())
