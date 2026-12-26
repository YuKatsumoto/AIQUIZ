extends RigidBody3D
class_name MamachariWreck

## 乗り手が投げ出されたあとのママチャリ。凹んだまま、床の上を転がる。
## 見た目だけ：当たるのは床（レイヤー1）だけで、プレイヤーや壁の判定には関わらない。
## 自転車の見た目（MamachariRig）をそのまま引き取るので、試合中に付いた凹みが残る。

## これだけたつか、遠くへ行ったら片付ける。
const LIFETIME := 16.0
const FAR_BACK := -70.0
const FAR_DOWN := -30.0
## 床に当たって凹む回数の上限と、凹むのに要る速さ（m/s）・間隔（秒）。
const MAX_TUMBLE_HITS := 3
const HIT_SPEED := 2.5
const HIT_INTERVAL := 0.22
## 床に付いているあいだ、コンベアの速さへ寄っていく強さ（m/s²）。
const CONVEYOR_GRIP := 9.0

var rig: MamachariRig
## コンベアが後ろへ流れる速さ（m/s）。PlayerController が毎フレーム入れる。
var conveyor_speed: float = 0.0

var _age: float = 0.0
var _hits: int = 0
var _hit_wait: float = 0.0
## 宙に浮いた車輪の空回り（ラジアン/秒）。だんだん止まる。
var _front_rate: float = 0.0
var _rear_rate: float = 0.0
var _flop: float = 1.0


## rig を引き取って、host（動かない親）の下で転がし始める。velocity・spin は host の座標での初速。
static func launch(p_rig: MamachariRig, host: Node, velocity: Vector3, spin: Vector3, wheel_speed: float) -> MamachariWreck:
	var wreck := MamachariWreck.new()
	wreck.name = "MamachariWreck"
	wreck.rig = p_rig
	var start := p_rig.global_transform.orthonormalized()
	var parent := p_rig.get_parent()
	if parent != null:
		parent.remove_child(p_rig)
	host.add_child(wreck)
	wreck.global_transform = start
	wreck.add_child(p_rig)
	p_rig.transform = Transform3D.IDENTITY
	p_rig.floor_y = NAN
	p_rig.visible = true
	wreck._build_shapes()
	wreck.mass = 18.0
	wreck.gravity_scale = 2.0
	wreck.linear_damp = 0.05
	wreck.angular_damp = 0.35
	wreck.continuous_cd = true
	wreck.collision_layer = 0
	wreck.collision_mask = 1
	wreck.contact_monitor = true
	wreck.max_contacts_reported = 4
	wreck.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	wreck.center_of_mass = Vector3(0.0, 0.62, 0.08)
	var material := PhysicsMaterial.new()
	material.friction = 0.75
	material.bounce = 0.22
	wreck.physics_material_override = material
	wreck.linear_velocity = velocity
	wreck.angular_velocity = spin
	var rate := wheel_speed / MamachariRig.WHEEL_RADIUS
	wreck._front_rate = rate
	wreck._rear_rate = rate
	wreck._flop = 1.0 if spin.y >= 0.0 else -1.0
	wreck.body_entered.connect(wreck._on_body_entered)
	return wreck


func _process(dt: float) -> void:
	_age += dt
	_hit_wait = maxf(0.0, _hit_wait - dt)
	if rig == null or not is_instance_valid(rig):
		queue_free()
		return
	# 車輪は空回りしながら止まり、ハンドルは片側へ切れ込む。
	rig.front_spin = wrapf(rig.front_spin + _front_rate * dt, 0.0, TAU)
	rig.rear_spin = wrapf(rig.rear_spin + _rear_rate * dt, 0.0, TAU)
	_front_rate *= exp(-dt * 0.9)
	_rear_rate *= exp(-dt * 1.6)
	rig.steer = move_toward(rig.steer, _flop * MamachariRig.MAX_STEER, dt * 2.5)
	rig.brake_left = move_toward(rig.brake_left, 0.0, dt * 8.0)
	rig.brake_right = move_toward(rig.brake_right, 0.0, dt * 8.0)
	rig.apply()
	if _age > LIFETIME or global_position.z < FAR_BACK or global_position.y < FAR_DOWN:
		queue_free()


func _physics_process(dt: float) -> void:
	# 床に付いているあいだは、コンベアに運ばれて後ろへ流れる。
	if conveyor_speed > 0.0 and get_contact_count() > 0:
		var velocity := linear_velocity
		velocity.z = move_toward(velocity.z, -conveyor_speed, CONVEYOR_GRIP * dt)
		linear_velocity = velocity
		sleeping = false


func _on_body_entered(_body: Node) -> void:
	if _hits >= MAX_TUMBLE_HITS or _hit_wait > 0.0 or linear_velocity.length() < HIT_SPEED:
		return
	_hits += 1
	_hit_wait = HIT_INTERVAL
	rig.damage.tumble_hit(_hits)


func _build_shapes() -> void:
	var scale_factor := MamachariRig.MODEL_SCALE
	var radius := MamachariRig.WHEEL_RADIUS
	for contact: float in [MamachariRig.FRONT_CONTACT, -MamachariRig.REAR_CONTACT]:
		var wheel := CylinderShape3D.new()
		wheel.radius = radius
		wheel.height = 0.06
		var wheel_node := CollisionShape3D.new()
		wheel_node.shape = wheel
		# 円柱の軸（Y）を、車輪の軸（X）へ向ける。
		wheel_node.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0.0, radius, contact * scale_factor))
		add_child(wheel_node)
	# ハンドル・サドル・かご・ペダル（横に張り出して、倒れたときに床へ当たる所）。
	for box: Array in [
		[Vector3(0.70, 0.06, 0.16), Vector3(0.0, 1.03, 0.20)],
		[Vector3(0.20, 0.08, 0.26), Vector3(0.0, 0.83, -0.27)],
		[Vector3(0.36, 0.24, 0.30), Vector3(0.0, 0.86, 0.64)],
		[Vector3(0.40, 0.05, 0.10), Vector3(0.0, 0.275, 0.0)],
	]:
		var shape := BoxShape3D.new()
		shape.size = (box[0] as Vector3) * scale_factor
		var node := CollisionShape3D.new()
		node.shape = shape
		node.position = (box[1] as Vector3) * scale_factor
		add_child(node)
