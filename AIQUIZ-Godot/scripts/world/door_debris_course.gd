extends Node3D

## 扉の破片（door_debris_piece.gd）が当たる相手：走っている 2 人の体と、流れるベルト。GameWorld が 1 つ持つ。
## どちらも破片だけの層にあるので、ラグドール・爆散・ほかの演出の物理は変わらない。
## のこぎり（2 人のとき後ろから追ってくる刃）に巻き込まれた破片は、ここで粉々にする（door_debris_chips.gd）。

signal piece_shredded(piece: RigidBody3D)

const Piece := preload("res://scripts/world/door_debris_piece.gd")
const Chips := preload("res://scripts/world/door_debris_chips.gd")

## 人の当たり（足元からの縦カプセル）。見た目の胴と脚に合わせる。
const BODY_RADIUS := 0.42
const BODY_HEIGHT := QuizGameState.PLAYER_BODY_HEIGHT
## 試合は描画フレームで進み、物理は 60Hz で進む。ずれで速度が跳ねないよう、目標へなめらかに寄せる割合。
const FOLLOW := 0.6
## これより離れたら（復帰・やり直し）、体を引きずらずにそこへ置き直す。
const TELEPORT_DISTANCE := 2.0
const MAX_BELT_SPEED := 40.0
const BELT_SMOOTHING := 0.25
## 刃の高さ（台車の床から）。これより上を飛んでいる破片は、刃の上を通り過ぎる。
const BLADE_HEIGHT := 0.4
## 刃が破片へ食い込んでから砕く深さと、刃が粒をはね飛ばす速さ（m/s）。
const BITE_DEPTH := 0.1
const THROW_SPEED := 6.0

var _state: QuizGameState = null
var _stage: Node3D = null
var _bodies: Array[AnimatableBody3D] = []
var _shapes: Array[CollisionShape3D] = []
var _last_scroll := 0.0
var _belt_speed := 0.0
var _chips: Chips = null


func setup(state: QuizGameState, stage: Node3D) -> void:
	_state = state
	_stage = stage
	_last_scroll = state.world_scroll_z
	_chips = Chips.new()
	add_child(_chips)
	var capsule := CapsuleShape3D.new()
	capsule.radius = BODY_RADIUS
	capsule.height = BODY_HEIGHT
	# 破片が体の前に引っかかって止まらず、横へ滑って抜けていくようにする。
	var slippery := PhysicsMaterial.new()
	slippery.friction = 0.05
	slippery.bounce = 0.2
	for index: int in range(2):
		var body := AnimatableBody3D.new()
		body.name = "PlayerBody%d" % (index + 1)
		body.sync_to_physics = false
		body.collision_layer = Piece.PLAYER_LAYER
		body.collision_mask = 0
		body.physics_material_override = slippery
		var shape := CollisionShape3D.new()
		shape.shape = capsule
		shape.disabled = true
		body.add_child(shape)
		add_child(body)
		_bodies.append(body)
		_shapes.append(shape)


func _physics_process(delta: float) -> void:
	if _state == null:
		return
	_update_belt(delta)
	for index: int in range(2):
		_update_body(index)
	_update_saw()


## ベルトの速さは、実際に流れた量（world_scroll_z）から出す。練習の速さ・オンラインの補正・停止にもそのまま合う。
func _update_belt(delta: float) -> void:
	var moved := _state.world_scroll_z - _last_scroll
	_last_scroll = _state.world_scroll_z
	var speed := moved / delta
	if speed < 0.0 or speed > MAX_BELT_SPEED:
		speed = 0.0  # やり直しなどで位置が飛んだ
	_belt_speed = lerpf(_belt_speed, speed, BELT_SMOOTHING)
	_stage.call("set_debris_belt_speed", _belt_speed)
	_chips.belt_speed = _belt_speed


## 回っている刃に触れた破片を砕く。刃の位置と半径は、人が捕まる判定（SawChaseState）と同じもの。
func _update_saw() -> void:
	if not _state.is_saw_visible() or _state.saw.stop_speed_ratio() < 0.2:
		return
	var saw_z: float = _state.saw.local_z
	for piece: RigidBody3D in get_tree().get_nodes_in_group(Piece.GROUP):
		var at := piece.global_position
		if at.z > saw_z + 4.0 or at.z < saw_z - SawChaseState.BLADE_RADIUS:
			continue
		var mesh := piece.get(&"mesh_instance") as MeshInstance3D
		if not is_instance_valid(mesh):
			continue
		var size := (mesh.mesh as BoxMesh).size
		# 破片の箱を、いまの向きのまま囲む大きさ（半分）。
		var basis_now := piece.global_basis
		var reach := (basis_now.x.abs() * size.x + basis_now.y.abs() * size.y + basis_now.z.abs() * size.z) * 0.5
		if at.y - reach.y > StageConstants.FLOOR_TOP_Y + BLADE_HEIGHT or at.y < StageConstants.FLOOR_TOP_Y - 0.5:
			continue
		var blade := clampi(roundi(at.x / SawChaseState.BLADE_PITCH + 3.5), 0, 7)
		var center := Vector2((blade - 3.5) * SawChaseState.BLADE_PITCH, saw_z)
		var flat := Vector2(at.x, at.z)
		var nearest := center.clamp(flat - Vector2(reach.x, reach.z), flat + Vector2(reach.x, reach.z))
		if nearest.distance_to(center) > SawChaseState.BLADE_RADIUS - BITE_DEPTH:
			continue
		var out := (flat - center).normalized()
		# 刃は上から見て時計回り。回る向き（接線）と外向きの間へ飛ばす。
		var throw := Vector3(out.x - out.y, 0.0, out.y + out.x) * THROW_SPEED * 0.7
		_chips.shred(piece.global_transform, size, (mesh.material_override as StandardMaterial3D).albedo_color, throw)
		piece_shredded.emit(piece)
		piece.remove_from_group(Piece.GROUP)
		piece.queue_free()


func begin_render_prewarm(camera: Camera3D) -> void:
	_chips.begin_render_prewarm(camera)


func end_render_prewarm() -> void:
	_chips.end_render_prewarm()


func _update_body(index: int) -> void:
	var first := index == 0
	var shape := _shapes[index]
	var solid := _is_solid(first)
	if not solid:
		if not shape.disabled:
			shape.disabled = true
		return
	var body := _bodies[index]
	var target := Vector3(
		_state.player_x if first else _state.player2_x,
		StageConstants.FLOOR_TOP_Y + BODY_HEIGHT * 0.5 + (_state.player_y if first else _state.player2_y),
		_state.player_local_z if first else _state.player2_local_z
	)
	if shape.disabled or body.position.distance_to(target) > TELEPORT_DISTANCE:
		body.position = target
		body.reset_physics_interpolation()
		shape.disabled = false
	else:
		body.position = body.position.lerp(target, FOLLOW)


func _is_solid(first: bool) -> bool:
	if not _state.game_state in [Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE]:
		return false
	if first:
		return _state.p1_alive and not _state.p1_fall_committed and not _state.p1_waiting_for_shark
	return _state.num_players >= 2 and _state.p2_alive and not _state.p2_fall_committed and not _state.p2_waiting_for_shark
