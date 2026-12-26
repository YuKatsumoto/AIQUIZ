extends MultiMeshInstance3D

## のこぎりに巻き込まれた扉の破片が、粉々になって飛び散る粒（DoorDebrisCourse が 1 つ持つ）。
## 粒は見た目だけ：物理エンジンは使わず、落下・ベルトでのはね返り・ベルトの流れをここで計算し、まとめて 1 回で描く。

const QualityRules := preload("res://scripts/core/graphics_quality.gd")
const CHIPS_PER_PIECE := 30
const CHIPS_PER_PIECE_MOBILE := 12
const MAX_CHIPS := 480
const MAX_CHIPS_MOBILE := 144
const GRAVITY := 14.0
const BOUNCE := 0.35
const LIFE_MIN := 0.7
const LIFE_MAX := 1.5
## 寿命のうち、縮んで消えるのに使う終わりの割合。
const SHRINK_PART := 0.45

var belt_speed := 0.0
var _position := PackedVector3Array()
var _velocity := PackedVector3Array()
var _size := PackedVector3Array()
var _axis := PackedVector3Array()
var _spin := PackedFloat32Array()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _color := PackedColorArray()
var _next := 0
var _live := 0


func _init() -> void:
	name = "DoorDebrisChips"
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.7
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = material
	var limit := MAX_CHIPS_MOBILE if QualityRules.is_mobile_target() else MAX_CHIPS
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = box
	multimesh.instance_count = limit
	multimesh.visible_instance_count = 0
	# 粒はコース全体のどこにでも出る。
	custom_aabb = AABB(Vector3(-20.0, -14.0, -40.0), Vector3(40.0, 30.0, 120.0))
	for values: Variant in [_position, _velocity, _size, _axis, _spin, _age, _life, _color]:
		values.resize(limit)
	set_process(false)


## 破片の箱（置き方 at・大きさ size）を粒に砕く。throw は刃が粒をはね飛ばす速さ。
func shred(at: Transform3D, size: Vector3, color: Color, throw: Vector3) -> void:
	var count := CHIPS_PER_PIECE_MOBILE if QualityRules.is_mobile_target() else CHIPS_PER_PIECE
	for index: int in range(count):
		# 上限まで出ているときは、いちばん古い粒の場所を使い直す。
		var slot := _next
		_next = (_next + 1) % _position.size()
		_live = maxi(_live, slot + 1)
		var inside := Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5)
		_position[slot] = at * (inside * size)
		_velocity[slot] = throw * randf_range(0.35, 1.0) + Vector3(randf_range(-2.4, 2.4), randf_range(1.0, 5.5), randf_range(-1.6, 2.6))
		# 大きめのかけらは少しで、ほとんどは細かい粉。
		var grain := lerpf(0.045, 0.2, pow(randf(), 2.2))
		_size[slot] = Vector3(randf_range(0.6, 1.3), randf_range(0.4, 1.0), randf_range(0.6, 1.3)) * grain
		_axis[slot] = Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5 + 0.001).normalized()
		_spin[slot] = randf_range(-16.0, 16.0)
		_age[slot] = 0.0
		_life[slot] = randf_range(LIFE_MIN, LIFE_MAX)
		_color[slot] = color.lerp(Color.WHITE, randf() * 0.35).darkened(randf() * 0.2)
	set_process(true)


func clear() -> void:
	_live = 0
	_next = 0
	multimesh.visible_instance_count = 0
	set_process(false)


func _process(delta: float) -> void:
	var drawn := 0
	for slot: int in range(_live):
		var age := _age[slot] + delta
		var life := _life[slot]
		_age[slot] = age
		if age >= life:
			continue
		var velocity := _velocity[slot]
		var at := _position[slot]
		var size := _size[slot]
		velocity.y -= GRAVITY * delta
		at += velocity * delta
		var floor_y := StageConstants.FLOOR_TOP_Y + size.y * 0.5
		if at.y < floor_y and at.z > StageConstants.FLOOR_BACK_Z and absf(at.x) < StageConstants.FLOOR_HALF_WIDTH and velocity.y < 0.0 and at.y > floor_y - 1.0:
			at.y = floor_y
			velocity.y = -velocity.y * BOUNCE if velocity.y < -1.2 else 0.0
			# ベルトに触れたら、ベルトの流れに寄せる。
			velocity.x *= 0.6
			velocity.z = lerpf(velocity.z, -belt_speed, 0.5)
			_spin[slot] *= 0.6
		_velocity[slot] = velocity
		_position[slot] = at
		var left := clampf((life - age) / (life * SHRINK_PART), 0.0, 1.0)
		var turn := Basis(_axis[slot], _spin[slot] * age)
		multimesh.set_instance_transform(drawn, Transform3D(turn * Basis.from_scale(size * maxf(left, 0.01)), at))
		multimesh.set_instance_color(drawn, _color[slot])
		drawn += 1
	multimesh.visible_instance_count = drawn
	if drawn == 0:
		clear()


## 試合開始の覆いの下で一度描いておく（初めて砕けた瞬間に描画の部品を作って止まらないようにする）。
func begin_render_prewarm(camera: Camera3D) -> void:
	multimesh.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * 0.05), camera.global_transform * Vector3(0.0, -0.4, -4.0)))
	multimesh.set_instance_color(0, Color.WHITE)
	multimesh.visible_instance_count = 1


func end_render_prewarm() -> void:
	clear()
