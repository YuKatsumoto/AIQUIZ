extends RigidBody3D

## 試合中に割れた扉の破片 1 個（QuizWall.break_door が作る。メニューのプレビューの破片には使わない）。
## 散ったあとはベルトへ落ち、ベルトの流れに乗って流れ、4 秒ほどで縮んで消える。走っている人が当たると
## はじかれる（人の側は動かない。人の位置は QuizGameState が決め、破片は見た目だけ）。
## ベルトと人の側の当たりと、のこぎりに巻き込まれて粉々になるところは DoorDebrisCourse が受け持つ。

const QualityRules := preload("res://scripts/core/graphics_quality.gd")
const GROUP := &"door_debris"
## 破片だけが使う当たりの層。床（1）・ラグドール（2）・のこぎり用の壁（16）とは混ぜない。
const PIECE_LAYER := 1 << 9
const BELT_LAYER := 1 << 10
const PLAYER_LAYER := 1 << 11

## 割れた瞬間は人が扉の中にいて破片と重なっている。飛び散って離れるまで、人とは当てない。
const PLAYER_HIT_DELAY := 0.25
## 同時に残す数。超えたら古いものから縮んで消える（4 枚分の扉ほど）。
const MAX_PIECES := 80
const MAX_PIECES_MOBILE := 40
## 縮み始めるまでの秒数。1 枚の扉の破片がそろって消えないよう、破片ごとに LIFE_JITTER だけ前後にずらす。
const LIFE_SECONDS := 4.0
const LIFE_JITTER := 0.3
const VANISH_SECONDS := 0.6

var mesh_instance: MeshInstance3D = null
var _age := 0.0
var _life := LIFE_SECONDS + randf_range(-LIFE_JITTER, LIFE_JITTER)
var _vanishing := false


func _init() -> void:
	collision_layer = PIECE_LAYER
	collision_mask = BELT_LAYER
	if not QualityRules.is_mobile_target():
		collision_mask |= PIECE_LAYER
	# 止まっていたベルトが動き出したときに、眠ったまま取り残されないようにする。
	can_sleep = false
	add_to_group(GROUP)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= PLAYER_HIT_DELAY and not _vanishing:
		collision_mask |= PLAYER_LAYER
	if global_position.y < StageConstants.OCEAN_SINK_Y:
		queue_free()
	elif _age >= _life:
		vanish()


## 縮んで消える。
func vanish() -> void:
	if _vanishing:
		return
	_vanishing = true
	remove_from_group(GROUP)
	collision_mask &= ~PLAYER_LAYER
	if not is_instance_valid(mesh_instance):
		queue_free()
		return
	var tween := create_tween()
	tween.tween_property(mesh_instance, "scale", Vector3.ZERO, VANISH_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(queue_free)


static func vanish_all(tree: SceneTree) -> void:
	for piece: Node in tree.get_nodes_in_group(GROUP):
		piece.call("vanish")


## 新しい破片を足したあとに呼ぶ。グループはツリーの順（古い順）に並ぶ。
static func trim(tree: SceneTree) -> void:
	var pieces := tree.get_nodes_in_group(GROUP)
	var limit := MAX_PIECES_MOBILE if QualityRules.is_mobile_target() else MAX_PIECES
	for index: int in range(pieces.size() - limit):
		pieces[index].call("vanish")
