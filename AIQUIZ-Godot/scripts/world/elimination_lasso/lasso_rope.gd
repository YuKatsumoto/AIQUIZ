class_name LassoRope
extends Node3D

## 投げ縄の縄（両者脱落のあと、雲に乗ったハテナがプレイヤーの魂をゴールへ運ぶ演出。EliminationLassoDirector）。
##
## 縄は 1 本：左手の束 → 右手 → 幹 → 結び目（ホンダ。縄の端に作った小さな目）をくぐる → 輪をひと回り → 端が結び目に留まる。
## 計算は粒の列（Verlet）2 本：手から結び目までの「幹」と、結び目から始まって結び目へ戻る「輪」。演出は毎フレーム、
## 手の位置と向き・幹と輪の長さ・輪の目標の形（と、どれだけ従わせるか）・結び目の固定・当たり（魂のカプセルと床）・風を
## 渡して simulate() を呼ぶ。
##
## 本物の縄らしく動かすしくみ：
##   - 腰（曲げにくさ）：隣り合う 3 粒をまっすぐへ寄せる。短い縄ほど硬く、長い縄ほどしなやか（_bend_factor）。
##     余った長さはギザギザに折れず、大きな波になる。
##   - 結び目のつながり：幹は結び目をくぐって、そのまま輪の片側へなめらかに続く。輪のもう片側（縄の端）は、
##     結び目に角度を付けて留まる。だから輪は「ρ」の形になる（_bend_honda。輪の粒 0 は折れ目）。
##   - 輪の形の保ち方：目標の形を、今の輪にいちばんよく重なる位置と向きへ置き直して、そこへ寄せる（形だけを保ち、
##     飛ぶ・回る勢いは変えない）。loop_guide を上げるほど、目標の位置と向きにも従う。寄せるときに速さは足さず、
##     速さは別に目標の速さへ寄せる（loop_damping）ので、ばねのように震えずに、遅れて付いていき、行き過ぎて戻る。
##   - 伸びない：どの粒も、手（幹）と結び目（輪）から縄をたどった長さより遠くへは行かない（_limit_stretch）。
##     手が速く動いても、縄はゴムのように伸びずに、引かれて付いていく。
##   - 張り：引かれて張った幹は、手と結び目を結ぶまっすぐな線へばねのように引かれる（stem_tension）。たるんだ幹が
##     張る瞬間に、行き過ぎてびんと震えてから止まる。
##   - 風：空気の抵抗は、風に対する速さに掛かる。速く飛ぶあいだ、縄は後ろへふくらんで、はためく（wind・flutter）。
##
## 描き方は、手から端までを 1 本のなめらかな曲線（Catmull-Rom）でつないだ管（lasso_rope.gdshader の三つよりの縄）。
## より目の模様は縄の端から測るので、手から縄を送り出しても、輪を締めて縄が結び目をくぐっても、模様は縄に付いたまま。
## 左手の束（コイル）と、束から右手までのたるみ、結び目も描く。座標はすべて親（演出の根 = GameWorld のローカル）の空間。

const ROPE_SHADER := preload("res://assets/characters/aiquiz_mascot/lasso_rope.gdshader")
const STEM_COUNT := 40
const LOOP_COUNT := 56
const SUBSTEPS := 4
const ITERATIONS := 6
## 小刻みの長さの基準（60 fps のときの小刻み）。寄せる割合（loop_stiffness など）は、この長さの小刻み 1 回あたりの値。
## フレームが長いときは、同じ時間で同じだけ寄るように直して使う。
const REF_STEP := 1.0 / 240.0
## 腰：粒の間がこの長さのときの曲げにくさ（1 回の繰り返しで、折れ目をまっすぐへ戻す割合）と、その上限・下限。
## 粒の間が短い（縄が短い）ほど硬い。
const BEND_REF := 0.06
const BEND_BASE := 0.3
const BEND_MAX := 0.5
const BEND_MIN := 0.07
## 縄が伸びてよい割合（縄をたどった長さに掛ける。これより遠くへは行かない）
const STRETCH_LIMIT := 1.03
## 手が縄の出る向きを決める長さ（握った所からこの長さまで、手の向きに沿う）
const HAND_CLAMP_LENGTH := 0.12
## 左手の束とたるみの管の細かさ
const SLACK_SEGMENTS := 10
const COIL_RINGS := 72

enum LoopMode { FREE, SHAPED, BOUND }

var rope_radius := 0.034
var sides := 12
var subdivisions := 3
var gravity := Vector3(0.0, -9.8, 0.0)
## 幹の始まり（右手）。simulate() の小刻みのあいだに、前の値から今の値へ動かす。
var hand := Vector3.ZERO
## 握った手から縄が出る向きと、それに沿わせる強さ（0 なら幹の始まりは自由に曲がる）。
var hand_dir := Vector3.ZERO
var hand_clamp := 0.0
var stem_length := 0.5
## 幹の張り：幹の粒を、手と結び目を結ぶまっすぐな線へ引く強さ（小刻み 1 回あたり。0 なら張らない）。ばねのように
## 引くので、たるんだ幹が張るときに行き過ぎて震える。stem_tension_damping はその震えを収める強さ。
var stem_tension := 0.0
var stem_tension_damping := 0.06
var loop_length := 2.0
var loop_mode := LoopMode.FREE
## 輪の目標の形（SHAPED・BOUND）。粒 0 が結び目。
var loop_targets := PackedVector3Array()
## 小刻み 1 回ごとに輪の粒を目標へ寄せる割合（0〜1。SHAPED・BOUND）。
var loop_stiffness := 0.0
## 目標の位置と向きに従う割合（0 = 形だけ保って自由に飛ぶ、1 = 目標の所へ）。
var loop_guide := 1.0
## 小刻み 1 回ごとに、輪の粒の速さを目標の速さへ寄せる割合（0〜1）。
var loop_damping := 0.0
## 目標のない輪（FREE）が、丸い形を保つ強さ（縄の腰。0 ならくたっと垂れる）。
var loop_body := 0.08
var honda_pinned := false
var honda_target := Vector3.ZERO
## 空気の抵抗（1 秒あたりに、風に対する速さが減る割合）。
var stem_drag := 0.8
var loop_drag := 1.2
## 風（親の空間の速さ）と、はためきの強さ（風の強さがゆらぐ割合）。
var wind := Vector3.ZERO
var flutter := 0.0
## 腰の強さに掛ける数
var bend := 1.0
var floor_y := -INF
## 当たり：[a: Vector3, b: Vector3, r: float] の配列（線分のまわりの半径 r に入らない）。
var capsules: Array = []
## 左手の束（コイル）と、束から右手までのたるみ。
var coil_visible := true
var coil_transform := Transform3D.IDENTITY
var coil_radius := 0.15
## 束の巻き数（縄を送り出すと減り、たぐり寄せると増える）
var coil_turns := 3.0
var slack_sag := 0.22
## たるみを体の前へふくらませる向きと量（ハテナの前）
var slack_bulge := Vector3.ZERO

## 当たりのうち、いま輪に届く所にあるもの（_select_capsules）
var _near_capsules: Array = []
var _stem := PackedVector3Array()
var _stem_prev := PackedVector3Array()
var _loop := PackedVector3Array()
var _loop_prev := PackedVector3Array()
var _hand_prev := Vector3.ZERO
var _honda_prev := Vector3.ZERO
var _was_pinned := false
var _time := 0.0
var _step_prev := 0.0
## 輪の目標：前のフレームの目標（小刻みのあいだをつなぐ）、今の小刻みの元の形、寄せる先、前の小刻みの寄せる先
var _targets_prev := PackedVector3Array()
var _targets_valid := false
var _ref := PackedVector3Array()
var _goal := PackedVector3Array()
var _goal_prev := PackedVector3Array()
var _goal_valid := false
## 今の輪に目標の形を重ねる回転（前の値から少しずつ求める）と、回転を求め直す回数
var _fit := Quaternion.IDENTITY
var _fit_boost := 0
## FREE の丸い形（FREE になった時の輪の平面に置く）
var _was_free := false
var _started := false
var _rest_center := Vector3.ZERO
var _rest_e1 := Vector3.RIGHT
var _rest_e2 := Vector3.BACK
var _unit_cos := PackedFloat32Array()
var _unit_sin := PackedFloat32Array()
var _mesh := ArrayMesh.new()
var _mesh_instance: MeshInstance3D
var _knot: MeshInstance3D
var _material: ShaderMaterial
var _ring_cos := PackedFloat32Array()
var _ring_sin := PackedFloat32Array()
var _twist_pitch := 0.17
var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _tangents := PackedFloat32Array()
var _uvs := PackedVector2Array()
var _indices := PackedInt32Array()
var _with_coil := false
var _topology_ready := false
var _main_rings := 0
var _path := PackedVector3Array()
var _side_path := PackedVector3Array()
var _order := PackedVector3Array()
## 管の始まりの枠（前のフレームから引き継いで、模様が急に回らないようにする）：縄・たるみ・束
var _frame_start: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]


func setup(radius: float, quality: String) -> void:
	rope_radius = radius
	var low := not GraphicsQuality.is_at_least(GraphicsQuality.normalize(quality), GraphicsQuality.BALANCED)
	sides = 8 if low else 12
	subdivisions = 2 if low else 3
	_twist_pitch = radius * 5.0
	_material = ShaderMaterial.new()
	_material.shader = ROPE_SHADER
	_material.set_shader_parameter("rope_radius", radius)
	_material.set_shader_parameter("twist_pitch", _twist_pitch)
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "LassoRopeMesh"
	_mesh_instance.mesh = _mesh
	_mesh_instance.material_override = _material
	_mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_mesh_instance)
	# 結び目（ホンダ）：縄の端に作った小さな目のふくらみ
	var knot_mesh := CapsuleMesh.new()
	knot_mesh.radius = radius * 1.8
	knot_mesh.height = radius * 6.5
	knot_mesh.radial_segments = 12
	knot_mesh.rings = 4
	var knot_material := StandardMaterial3D.new()
	knot_material.albedo_color = Color(0.72, 0.56, 0.34)
	knot_material.roughness = 0.9
	_knot = MeshInstance3D.new()
	_knot.name = "LassoHonda"
	_knot.mesh = knot_mesh
	_knot.material_override = knot_material
	add_child(_knot)
	_ring_cos.resize(sides + 1)
	_ring_sin.resize(sides + 1)
	for j in range(sides + 1):
		var angle := TAU * float(j) / float(sides)
		_ring_cos[j] = cos(angle)
		_ring_sin[j] = sin(angle)
	_unit_cos.resize(LOOP_COUNT)
	_unit_sin.resize(LOOP_COUNT)
	for i in range(LOOP_COUNT):
		var angle := TAU * float(i) / float(LOOP_COUNT)
		_unit_cos[i] = cos(angle)
		_unit_sin[i] = sin(angle)
	_stem.resize(STEM_COUNT)
	_stem_prev.resize(STEM_COUNT)
	_loop.resize(LOOP_COUNT)
	_loop_prev.resize(LOOP_COUNT)
	loop_targets.resize(LOOP_COUNT)
	_targets_prev.resize(LOOP_COUNT)
	_ref.resize(LOOP_COUNT)
	_goal.resize(LOOP_COUNT)
	_goal_prev.resize(LOOP_COUNT)
	_order.resize(LOOP_COUNT + 1)
	_topology_ready = false


## 手から垂れた小さな輪の形で始める（雲が飛んでくるあいだ）。
func reset_hanging(hand_position: Vector3, side: Vector3, loop_radius: float, stem: float) -> void:
	hand = hand_position
	_hand_prev = hand_position
	stem_length = stem
	loop_length = TAU * loop_radius
	var down := Vector3.DOWN
	for i in range(STEM_COUNT):
		var p := hand_position + down * stem * float(i) / float(STEM_COUNT - 1)
		_stem[i] = p
		_stem_prev[i] = p
	var honda := _stem[STEM_COUNT - 1]
	var center := honda + down * loop_radius
	var across := side.normalized() if side.length_squared() > 0.0001 else Vector3.RIGHT
	for i in range(LOOP_COUNT):
		var angle := TAU * float(i) / float(LOOP_COUNT)
		var p := center + (-down * cos(angle) + across * sin(angle)) * loop_radius
		_loop[i] = p
		_loop_prev[i] = p
		loop_targets[i] = p
	_targets_valid = false
	_goal_valid = false
	_was_pinned = false
	_started = false
	_step_prev = 0.0


func get_honda() -> Vector3:
	return _loop[0]


func get_loop_point(index: int) -> Vector3:
	return _loop[posmod(index, LOOP_COUNT)]


func get_loop_center() -> Vector3:
	var sum := Vector3.ZERO
	for p in _loop:
		sum += p
	return sum / float(LOOP_COUNT)


func get_stem_point(index: int) -> Vector3:
	return _stem[clampi(index, 0, STEM_COUNT - 1)]


## 幹の今の長さ（粒をたどった長さ。張っていれば手から結び目までの距離に近い）。
func get_stem_span() -> float:
	var total := 0.0
	for i in range(1, STEM_COUNT):
		total += _stem[i].distance_to(_stem[i - 1])
	return total


## 輪の粒をたどった長さ（確かめ用。loop_length に近いほど、縄が伸び縮みしていない）。
func get_loop_span() -> float:
	var total := 0.0
	for i in range(LOOP_COUNT):
		total += _loop[i].distance_to(_loop[(i + 1) % LOOP_COUNT])
	return total


## 折れ曲がりのきつさ（確かめ用）：隣り合う 3 粒の折れ角（度）のいちばん大きい値。[幹, 輪]
## 縄がわざと曲がる所は除く：握った手のそば（手の向きに沿って出る）と、結び目のそばの margin 粒（輪が「ρ」の形に留まる）。
func get_max_kink_deg(margin := 3) -> Vector2:
	var rest := maxf(stem_length, 0.05) / float(STEM_COUNT - 1)
	var first := 1 + clampi(int(HAND_CLAMP_LENGTH * 1.5 / rest), 1, 8)
	var stem_kink := 0.0
	for i in range(first, STEM_COUNT - 1 - margin):
		stem_kink = maxf(stem_kink, _kink(_stem[i - 1], _stem[i], _stem[i + 1]))
	var loop_kink := 0.0
	for i in range(1 + margin, LOOP_COUNT - margin):
		loop_kink = maxf(loop_kink, _kink(_loop[i - 1], _loop[i], _loop[(i + 1) % LOOP_COUNT]))
	return Vector2(stem_kink, loop_kink)


static func _kink(a: Vector3, b: Vector3, c: Vector3) -> float:
	var u := b - a
	var v := c - b
	if u.length_squared() < 1e-10 or v.length_squared() < 1e-10:
		return 0.0
	return rad_to_deg(u.angle_to(v))


## 輪の粒を一度に動かす（雲や束が大きく動いたときに、輪だけ遅れて伸びないように）。
func shift_loop(offset: Vector3) -> void:
	for i in range(LOOP_COUNT):
		_loop[i] += offset
		_loop_prev[i] += offset
	_goal_valid = false


## 目標の折れ線の長さ（粒をたどった長さ）。演出が輪の長さを目標の形に合わせるときに使う。
static func perimeter(points: PackedVector3Array) -> float:
	var n := points.size()
	var total := 0.0
	for i in range(n):
		total += points[i].distance_to(points[(i + 1) % n])
	return total


func simulate(delta: float) -> void:
	var dt := clampf(delta, 0.0, 1.0 / 20.0)
	var free := loop_mode == LoopMode.FREE
	if free:
		if not _was_free or not _started:
			_capture_rest()
		_targets_valid = false
	elif _was_free or not _started or not _targets_valid or _targets_jumped():
		# 目標が新しくなった：前の目標から動かさず、重ねる回転を求め直す
		_copy_targets()
		_fit = Quaternion.IDENTITY
		_fit_boost = 10
		_goal_valid = false
	_was_free = free
	_started = true
	if not _was_pinned:
		_honda_prev = _loop[0]
	if dt <= 0.0:
		_hand_prev = hand
		if not free:
			_copy_targets()
		_honda_prev = honda_target if honda_pinned else _loop[0]
		_was_pinned = honda_pinned
		return
	_time += dt
	_select_capsules()
	var h := dt / float(SUBSTEPS)
	# フレームの長さが変わっても同じ動きになるように：粒の進み（前の位置との差）は、前のフレームの小刻みの長さとの
	# 比で直す。寄せる割合・減らす割合は、基準の小刻みあたりの値から、今の小刻みあたりの値へ直す
	if _step_prev > 0.0 and absf(h - _step_prev) > 1e-7:
		_rescale_steps(clampf(h / _step_prev, 0.25, 4.0))
	_step_prev = h
	var pace := h / REF_STEP
	var stem_rest := maxf(stem_length, 0.05) / float(STEM_COUNT - 1)
	var loop_rest := maxf(loop_length, 0.1) / float(LOOP_COUNT)
	var stem_bend := _bend_factor(stem_rest)
	var loop_bend := _bend_factor(loop_rest)
	var stem_damp := maxf(0.0, 1.0 - stem_drag * h)
	var loop_damp := maxf(0.0, 1.0 - loop_drag * h)
	var g := gravity * h * h
	var alpha := 1.0 - pow(1.0 - clampf(loop_body if free else loop_stiffness, 0.0, 1.0), pace)
	var guide := 0.0 if free else clampf(loop_guide, 0.0, 1.0)
	var damping := 1.0 - pow(1.0 - clampf(loop_damping, 0.0, 1.0), pace)
	# 形だけ保つときは、目標の形を縄の長さに合わせる（目標の位置にも従うほど、目標の大きさのまま）
	var shape_scale := 1.0
	if free:
		var radius := loop_length / TAU
		for i in range(LOOP_COUNT):
			_ref[i] = _rest_center + (_rest_e1 * _unit_cos[i] + _rest_e2 * _unit_sin[i]) * radius
	elif guide < 0.999 and alpha > 0.0:
		var around := perimeter(loop_targets)
		if around > 1e-4:
			shape_scale = lerpf(loop_length / around, 1.0, guide)
	var blowing := wind.length_squared() > 0.01
	var clamp_dir := hand_dir.normalized() if hand_clamp > 0.0 and hand_dir.length_squared() > 1e-8 else Vector3.ZERO
	var tension := minf(clampf(stem_tension, 0.0, 1.0) * pace * pace, 0.5)
	var settle := 1.0 - pow(1.0 - clampf(stem_tension_damping, 0.0, 1.0), pace)
	var hand_step := (hand - _hand_prev) / float(SUBSTEPS)
	var honda_step := (honda_target - _honda_prev) / float(SUBSTEPS)
	for step in range(SUBSTEPS):
		var f := float(step + 1) / float(SUBSTEPS)
		var hand_now := _hand_prev.lerp(hand, f)
		var honda_now := _honda_prev.lerp(honda_target, f)
		_integrate(h, g, stem_damp, loop_damp, blowing)
		if alpha > 0.0:
			_relax_to_goal(f, alpha, guide, damping, free, shape_scale)
		if tension > 0.0:
			if honda_pinned:
				_tense_stem(hand_now, honda_now, hand_step, honda_step, tension, settle)
			else:
				_tense_stem(hand_now, _loop[0], hand_step, _loop[0] - _loop_prev[0], tension, settle)
		for _iteration in range(ITERATIONS):
			_stem[0] = hand_now
			_solve_stem(stem_rest)
			_solve_loop(loop_rest)
			_join_honda(honda_now)
			_bend_stem(stem_bend)
			_bend_loop(loop_bend)
			_bend_honda(maxf(stem_bend, loop_bend), stem_rest, loop_rest)
			_join_honda(honda_now)
			_stem[0] = hand_now
			if clamp_dir != Vector3.ZERO:
				_clamp_to_hand(hand_now, clamp_dir, stem_rest)
		_collide()
		_stem[0] = hand_now
		if honda_pinned:
			_stem[STEM_COUNT - 1] = honda_now
			_loop[0] = honda_now
		_limit_stretch(hand_now, stem_rest, loop_rest)
	_hand_prev = hand
	_honda_prev = honda_target if honda_pinned else _loop[0]
	_was_pinned = honda_pinned
	if not free:
		_copy_targets()


## 小刻みの長さが変わったとき、粒の進み（前の位置との差）を同じ速さになるように直す。
func _rescale_steps(ratio: float) -> void:
	for i in range(STEM_COUNT):
		_stem_prev[i] = _stem[i] - (_stem[i] - _stem_prev[i]) * ratio
	for i in range(LOOP_COUNT):
		_loop_prev[i] = _loop[i] - (_loop[i] - _loop_prev[i]) * ratio


func _copy_targets() -> void:
	for i in range(LOOP_COUNT):
		_targets_prev[i] = loop_targets[i]
	_targets_valid = true


## 目標が 1 フレームで大きく飛んだか（場面が変わって、目標を置き直した）。
func _targets_jumped() -> bool:
	for i in [0, LOOP_COUNT / 4, LOOP_COUNT / 2, LOOP_COUNT * 3 / 4]:
		if _targets_prev[i].distance_squared_to(loop_targets[i]) > 2.25:
			return true
	return false


## 短い縄ほど硬く、長い縄ほどしなやか。
func _bend_factor(rest: float) -> float:
	if bend <= 0.0:
		return 0.0
	return clampf(BEND_BASE * BEND_REF * BEND_REF / maxf(rest * rest, 1e-6), BEND_MIN, BEND_MAX) * minf(bend, 1.0)


func _integrate(h: float, g: Vector3, stem_damp: float, loop_damp: float, blowing: bool) -> void:
	if not blowing:
		for i in range(STEM_COUNT):
			var p := _stem[i]
			var v := (p - _stem_prev[i]) * stem_damp
			_stem_prev[i] = p
			_stem[i] = p + v + g
		for i in range(LOOP_COUNT):
			var p := _loop[i]
			var v := (p - _loop_prev[i]) * loop_damp
			_loop_prev[i] = p
			_loop[i] = p + v + g
		return
	# 風：空気の抵抗は、風に対する速さに掛かる。風の強さを縄に沿ってゆらして、はためかせる
	var air := wind * h
	var phase := _time * 21.0
	for i in range(STEM_COUNT):
		var p := _stem[i]
		var gust := air * (1.0 + flutter * sin(phase - float(i) * 0.6)) if flutter > 0.0 else air
		var v := (p - _stem_prev[i] - gust) * stem_damp + gust
		_stem_prev[i] = p
		_stem[i] = p + v + g
	for i in range(LOOP_COUNT):
		var p := _loop[i]
		var v := (p - _loop_prev[i] - air) * loop_damp + air
		_loop_prev[i] = p
		_loop[i] = p + v + g


## 幹の張り：幹の粒を、手と結び目を結ぶまっすぐな線の上の、等間隔の所へばねのように引く（速さが足されるので、
## 行き過ぎて震える）。線の動き（手と結び目の動き）に対する速さは少しずつ減らして、震えを収める。
## 幹が手から結び目までの距離より長い（たるんでいる）あいだは引かない：たるんだ縄を線へ寄せると、余った長さが
## ギザギザに折れる。たるみが 2 % を切るにつれて効き始める。
func _tense_stem(from: Vector3, to: Vector3, from_step: Vector3, to_step: Vector3, k: float, settle: float) -> void:
	var span := from.distance_to(to)
	if span < 1e-4:
		return
	var taut := clampf(1.0 - (stem_length / span - 1.0) / 0.02, 0.0, 1.0)
	if taut <= 0.0:
		return
	var pull := k * taut
	var calm := settle * taut
	var last := STEM_COUNT - 1
	var inv := 1.0 / float(last)
	for i in range(1, last):
		var s := float(i) * inv
		var p := _stem[i]
		var relative := p - _stem_prev[i] - from_step.lerp(to_step, s)
		_stem[i] = p + (from.lerp(to, s) - p) * pull
		_stem_prev[i] += relative * calm


## 輪に届く所にある当たりだけを選ぶ（1 フレームに 1 回。輪を丸ごと包む球と比べる。離れている当たりは調べない）。
func _select_capsules() -> void:
	_near_capsules.clear()
	if capsules.is_empty():
		return
	var center := get_loop_center()
	var radius2 := 0.0
	for p in _loop:
		radius2 = maxf(radius2, center.distance_squared_to(p))
	# このフレームのうちに輪と当たりが動く分のゆとり
	var radius := sqrt(radius2) + 0.6
	for capsule: Array in capsules:
		var a: Vector3 = capsule[0]
		var b: Vector3 = capsule[1]
		var reach := radius + float(capsule[2]) + a.distance_to(b) * 0.5
		if center.distance_squared_to((a + b) * 0.5) <= reach * reach:
			_near_capsules.append(capsule)


## 輪を目標へ寄せる。guide が 1 より小さければ、目標の形を今の輪にいちばんよく重なる位置と向きへ置き直してから
## 寄せる（形は保つが、輪の飛ぶ・回る勢いは変えない）。寄せるときに速さは足さない（前の位置も一緒に動かす）。
func _relax_to_goal(f: float, alpha: float, guide: float, damping: float, free: bool, shape_scale: float) -> void:
	var count := LOOP_COUNT
	if not free:
		for i in range(count):
			_ref[i] = _targets_prev[i].lerp(loop_targets[i], f)
	if guide >= 0.999:
		for i in range(count):
			_goal[i] = _ref[i]
	else:
		var ref_center := Vector3.ZERO
		var now_center := Vector3.ZERO
		for i in range(count):
			ref_center += _ref[i]
			now_center += _loop[i]
		ref_center /= float(count)
		now_center /= float(count)
		var a0 := Vector3.ZERO
		var a1 := Vector3.ZERO
		var a2 := Vector3.ZERO
		for i in range(count):
			var q := _ref[i] - ref_center
			var p := _loop[i] - now_center
			a0 += p * q.x
			a1 += p * q.y
			a2 += p * q.z
		_fit = _extract_rotation(a0, a1, a2, _fit, 2 + _fit_boost)
		_fit_boost = 0
		var center := now_center
		var turn := _fit
		if guide > 0.0:
			center = now_center.lerp(ref_center, guide)
			turn = _fit.slerp(Quaternion.IDENTITY, guide)
		var basis := Basis(turn).scaled_local(Vector3.ONE * shape_scale)
		for i in range(count):
			_goal[i] = center + basis * (_ref[i] - ref_center)
	var track := _goal_valid and damping > 0.0
	for i in range(count):
		var p := _loop[i]
		var goal := _goal[i]
		var v := p - _loop_prev[i]
		if track:
			v += (goal - _goal_prev[i] - v) * damping
		var moved := p + (goal - p) * alpha
		_loop[i] = moved
		_loop_prev[i] = moved - v
		_goal_prev[i] = goal
	_goal_valid = true


## 回転だけを取り出す（Müller ほか 2016）：p ≒ R·q となる回転を、前の値から少しずつ求める。a0〜a2 は Σ p·qᵀ の列。
static func _extract_rotation(a0: Vector3, a1: Vector3, a2: Vector3, start: Quaternion, iterations: int) -> Quaternion:
	var q := start
	for _i in range(iterations):
		var r := Basis(q)
		var omega := r.x.cross(a0) + r.y.cross(a1) + r.z.cross(a2)
		omega /= absf(r.x.dot(a0) + r.y.dot(a1) + r.z.dot(a2)) + 1e-9
		var angle := omega.length()
		if angle < 1e-9:
			break
		q = (Quaternion(omega / angle, minf(angle, PI)) * q).normalized()
	return q


## FREE の丸い形を、今の輪の平面に置く（輪の向きと、結び目の位置を引き継ぐ）。
func _capture_rest() -> void:
	var center := get_loop_center()
	var area := Vector3.ZERO
	for i in range(LOOP_COUNT):
		area += (_loop[i] - center).cross(_loop[(i + 1) % LOOP_COUNT] - center)
	var normal := area.normalized() if area.length_squared() > 1e-8 else Vector3.UP
	var e1 := _loop[0] - center
	e1 -= normal * e1.dot(normal)
	if e1.length_squared() < 1e-8:
		e1 = normal.cross(Vector3.RIGHT)
		if e1.length_squared() < 1e-6:
			e1 = normal.cross(Vector3.FORWARD)
	_rest_center = center
	_rest_e1 = e1.normalized()
	_rest_e2 = normal.cross(_rest_e1)
	_fit = Quaternion.IDENTITY
	_fit_boost = 4
	_goal_valid = false


func _solve_stem(rest: float) -> void:
	var last := STEM_COUNT - 1
	for i in range(last):
		var a := _stem[i]
		var b := _stem[i + 1]
		var d := b - a
		var length := d.length()
		if length < 1e-6:
			continue
		var correction := d * ((length - rest) / length)
		if i == 0:
			if not (last == 1 and honda_pinned):
				_stem[1] = b - correction
		elif i + 1 == last and honda_pinned:
			_stem[i] = a + correction
		else:
			_stem[i] = a + correction * 0.5
			_stem[i + 1] = b - correction * 0.5


func _solve_loop(rest: float) -> void:
	for i in range(LOOP_COUNT):
		var j := (i + 1) % LOOP_COUNT
		var a := _loop[i]
		var b := _loop[j]
		var d := b - a
		var length := d.length()
		if length < 1e-6:
			continue
		var correction := d * ((length - rest) / length)
		if honda_pinned and i == 0:
			_loop[j] = b - correction
		elif honda_pinned and j == 0:
			_loop[i] = a + correction
		else:
			_loop[i] = a + correction * 0.5
			_loop[j] = b - correction * 0.5


func _join_honda(pin: Vector3) -> void:
	var last := STEM_COUNT - 1
	if honda_pinned:
		_stem[last] = pin
		_loop[0] = pin
		return
	# 結び目は輪の側がやや重い（輪の粒の方が動きにくい）
	var joined := _stem[last].lerp(_loop[0], 0.6)
	_stem[last] = joined
	_loop[0] = joined


## 幹の腰：折れ目（b）を両隣のまん中へ寄せ、両隣を逆へ動かす（勢いを変えない）。手（粒 0）は動かさない。
func _bend_stem(k: float) -> void:
	if k <= 0.0:
		return
	var last := STEM_COUNT - 1
	var gain := k * (2.0 / 3.0)
	for i in range(1, last):
		var a := _stem[i - 1]
		var b := _stem[i]
		var c := _stem[i + 1]
		var correction := ((a + c) * 0.5 - b) * gain
		_stem[i] = b + correction
		if i > 1:
			_stem[i - 1] = a - correction * 0.5
		if i + 1 < last or not honda_pinned:
			_stem[i + 1] = c - correction * 0.5


## 輪の腰。粒 0（結び目）は折れ目なので、そこをはさむ 3 粒はまっすぐへ寄せない（縄の端が結び目に留まる所）。
func _bend_loop(k: float) -> void:
	if k <= 0.0:
		return
	var gain := k * (2.0 / 3.0)
	for i in range(1, LOOP_COUNT):
		var j := (i + 1) % LOOP_COUNT
		var a := _loop[i - 1]
		var b := _loop[i]
		var c := _loop[j]
		var correction := ((a + c) * 0.5 - b) * gain
		_loop[i] = b + correction
		if i > 1 or not honda_pinned:
			_loop[i - 1] = a - correction * 0.5
		if j != 0 or not honda_pinned:
			_loop[j] = c - correction * 0.5


## 結び目のつながり：幹は結び目をくぐって、輪の粒 1 の側へなめらかに続く（幹の終わり・結び目・輪の粒 1 を一直線へ）。
func _bend_honda(k: float, stem_rest: float, loop_rest: float) -> void:
	if k <= 0.0:
		return
	var last := STEM_COUNT - 1
	var t := stem_rest / (stem_rest + loop_rest)
	var a := _stem[last - 1]
	var b := _loop[0]
	var c := _loop[1]
	var gain := k / (1.0 + (1.0 - t) * (1.0 - t) + t * t)
	var correction := (a.lerp(c, t) - b) * gain
	if not honda_pinned:
		_loop[0] = b + correction
		_stem[last] = _loop[0]
	_stem[last - 1] = a - correction * (1.0 - t)
	_loop[1] = c - correction * t


## 握った手から出る縄は、手の向きに沿って出る（握った所から HAND_CLAMP_LENGTH まで）。
func _clamp_to_hand(hand_now: Vector3, direction: Vector3, rest: float) -> void:
	var count := clampi(int(HAND_CLAMP_LENGTH / maxf(rest, 1e-4)), 1, 6)
	var last := STEM_COUNT - 1
	for i in range(1, count + 1):
		if i >= last:
			break
		var along := float(i) * rest
		var weight := hand_clamp * clampf(1.0 - (along - rest) / HAND_CLAMP_LENGTH, 0.25, 1.0)
		_stem[i] = _stem[i].lerp(hand_now + direction * along, weight)


## 縄は伸びない：幹の粒は手から、輪の粒は結び目から、縄をたどった長さより遠くへは行かない。粒の間の長さをそろえる
## 計算だけでは、手が速く動くと追いつけずにゴムのように伸びるので、たどった長さで引き止める。
func _limit_stretch(hand_now: Vector3, stem_rest: float, loop_rest: float) -> void:
	if not honda_pinned:
		for i in range(1, STEM_COUNT):
			var reach := float(i) * stem_rest * STRETCH_LIMIT
			var d := _stem[i] - hand_now
			var dist2 := d.length_squared()
			if dist2 > reach * reach:
				_stem[i] = hand_now + d * (reach / sqrt(dist2))
		_loop[0] = _stem[STEM_COUNT - 1]
	var honda := _loop[0]
	for i in range(1, LOOP_COUNT):
		var reach := float(mini(i, LOOP_COUNT - i)) * loop_rest * STRETCH_LIMIT
		var d := _loop[i] - honda
		var dist2 := d.length_squared()
		if dist2 > reach * reach:
			_loop[i] = honda + d * (reach / sqrt(dist2))


func _collide() -> void:
	var min_y := floor_y + rope_radius
	for capsule: Array in _near_capsules:
		var a: Vector3 = capsule[0]
		var b: Vector3 = capsule[1]
		var reach: float = float(capsule[2]) + rope_radius
		var ab := b - a
		var ab_len2 := maxf(ab.length_squared(), 1e-6)
		for i in range(LOOP_COUNT):
			var p := _loop[i]
			var t := clampf((p - a).dot(ab) / ab_len2, 0.0, 1.0)
			var c := a + ab * t
			var d := p - c
			var dist := d.length()
			if dist < reach and dist > 1e-5:
				_loop[i] = c + d * (reach / dist)
	if is_finite(min_y):
		for i in range(STEM_COUNT):
			if _stem[i].y < min_y:
				_stem[i].y = min_y
				# 床をこする摩擦
				_stem_prev[i] = _stem_prev[i].lerp(Vector3(_stem[i].x, _stem_prev[i].y, _stem[i].z), 0.4)
		for i in range(LOOP_COUNT):
			if _loop[i].y < min_y:
				_loop[i].y = min_y
				_loop_prev[i] = _loop_prev[i].lerp(Vector3(_loop[i].x, _loop_prev[i].y, _loop[i].z), 0.4)


# ------------------------------------------------------------------ drawing

## 管の輪切りの数は変わらない（縄 = 幹 + 輪、たるみ、束）ので、三角形のつなぎ方は一度だけ作る。
func _build_topology() -> void:
	_with_coil = coil_visible
	_topology_ready = true
	_main_rings = (STEM_COUNT - 1) * subdivisions + LOOP_COUNT * subdivisions + 1
	var tubes: Array[int] = [_main_rings]
	if _with_coil:
		tubes.append(SLACK_SEGMENTS + 1)
		tubes.append(COIL_RINGS)
	var stride := sides + 1
	var rings := 0
	for count: int in tubes:
		rings += count
	var total := rings * stride
	_verts.resize(total)
	_normals.resize(total)
	_tangents.resize(total * 4)
	_uvs.resize(total)
	_indices.clear()
	var base := 0
	for count: int in tubes:
		for i in range(count - 1):
			var row := base + i * stride
			var next := row + stride
			for j in range(sides):
				_indices.append(row + j)
				_indices.append(next + j)
				_indices.append(row + j + 1)
				_indices.append(row + j + 1)
				_indices.append(next + j)
				_indices.append(next + j + 1)
		base += count * stride
	_path.resize(_main_rings)


func rebuild_mesh() -> void:
	if not _topology_ready or _with_coil != coil_visible:
		_build_topology()
	_build_main_path()
	var total := 0.0
	for i in range(1, _main_rings):
		total += _path[i].distance_to(_path[i - 1])
	# より目の模様は縄の端（結び目に留まる所）から測る
	_fill_tube(_path, 0, total, -1.0, 0)
	if _with_coil:
		_build_slack_path()
		var slack := _fill_tube(_side_path, _main_rings, total, 1.0, 1)
		_build_coil_path()
		_fill_tube(_side_path, _main_rings + SLACK_SEGMENTS + 1, total + slack, 1.0, 2)
	_mesh.clear_surfaces()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TANGENT] = _tangents
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_INDEX] = _indices
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# 結び目：縄の端（輪の最後の粒から結び目へ）の向きに沿わせる
	var along := _loop[0] - _loop[LOOP_COUNT - 1]
	if along.length_squared() > 1e-8:
		var y := along.normalized()
		var x := y.cross(Vector3.UP)
		if x.length_squared() < 1e-6:
			x = y.cross(Vector3.RIGHT)
		x = x.normalized()
		_knot.transform = Transform3D(Basis(x, y, x.cross(y)), _loop[0])


## 手 → 幹 → 結び目 → 輪をひと回り → 結び目（縄の端）の 1 本の曲線。幹と輪では粒の間が違うので、結び目の前後は
## それぞれの粒の間に合わせた仮の点を置いて、なめらかにつなぐ。
func _build_main_path() -> void:
	var last := STEM_COUNT - 1
	var honda := _loop[0]
	var stem_step := maxf(_stem[last].distance_to(_stem[last - 1]), 1e-4)
	var loop_step := maxf(_loop[1].distance_to(honda), 1e-4)
	var onward := _loop[1] - honda
	onward = onward.normalized() if onward.length_squared() > 1e-10 else Vector3.DOWN
	var arriving := honda - _stem[last - 1]
	arriving = arriving.normalized() if arriving.length_squared() > 1e-10 else onward
	var before_hand := _stem[0] * 2.0 - _stem[1]
	if hand_clamp > 0.0 and hand_dir.length_squared() > 1e-8:
		before_hand = _stem[0] - hand_dir.normalized() * maxf(_stem[1].distance_to(_stem[0]), 1e-4)
	var write := _smooth_into(_stem, STEM_COUNT, before_hand, honda + onward * stem_step, 0)
	for i in range(LOOP_COUNT):
		_order[i] = _loop[i]
	_order[LOOP_COUNT] = honda
	write = _smooth_into(_order, LOOP_COUNT + 1, honda - arriving * loop_step, honda * 2.0 - _loop[LOOP_COUNT - 1], write)
	_path[write] = honda


## 折れ線 points（count 個）を Catmull-Rom でなめらかにして、_path の write 番目から書く（最後の点は書かない）。
func _smooth_into(points: PackedVector3Array, count: int, before: Vector3, after: Vector3, write: int) -> int:
	var inv := 1.0 / float(subdivisions)
	for i in range(count - 1):
		var p0 := points[i - 1] if i > 0 else before
		var p1 := points[i]
		var p2 := points[i + 1]
		var p3 := points[i + 2] if i + 2 < count else after
		_path[write] = p1
		write += 1
		var m1 := (p2 - p0) * 0.5
		var m2 := (p3 - p1) * 0.5
		for s in range(1, subdivisions):
			var t := float(s) * inv
			var t2 := t * t
			var t3 := t2 * t
			_path[write] = p1 * (2.0 * t3 - 3.0 * t2 + 1.0) + m1 * (t3 - 2.0 * t2 + t) + p2 * (-2.0 * t3 + 3.0 * t2) + m2 * (t3 - t2)
			write += 1
	return write


## 管を作る：path の点ごとに輪切りを置く。ring_base 番目の輪切りから書き、模様の位置は u0 + u_sign × 長さ。
## 始まりの枠は前のフレームから引き継ぐ（slot）。たどった長さを返す。
func _fill_tube(path: PackedVector3Array, ring_base: int, u0: float, u_sign: float, slot: int) -> float:
	var n := path.size()
	var stride := sides + 1
	var inv_sides := 1.0 / float(sides)
	var r := rope_radius
	var along := 0.0
	var tangent := Vector3.FORWARD
	var frame := _frame_start[slot]
	var vertex := ring_base * stride
	for i in range(n):
		var d := path[mini(i + 1, n - 1)] - path[maxi(i - 1, 0)]
		var t := d.normalized() if d.length_squared() > 1e-12 else tangent
		if i == 0:
			# 前のフレームの枠を今の向きに合わせる（管がフレームごとに回らない）
			frame -= t * frame.dot(t)
			if frame.length_squared() < 1e-6:
				frame = t.cross(Vector3.UP)
				if frame.length_squared() < 1e-6:
					frame = t.cross(Vector3.RIGHT)
			frame = frame.normalized()
			_frame_start[slot] = frame
		else:
			frame = _transport(frame, tangent, t)
			along += path[i].distance_to(path[i - 1])
		tangent = t
		var b := t.cross(frame)
		var center := path[i]
		var u := u0 + u_sign * along
		var k := vertex * 4
		for j in range(stride):
			var dir := frame * _ring_cos[j] + b * _ring_sin[j]
			_verts[vertex] = center + dir * r
			_normals[vertex] = dir
			_tangents[k] = t.x
			_tangents[k + 1] = t.y
			_tangents[k + 2] = t.z
			_tangents[k + 3] = -1.0
			_uvs[vertex] = Vector2(u, float(j) * inv_sides)
			vertex += 1
			k += 4
	return along


static func _transport(frame: Vector3, from_tangent: Vector3, to_tangent: Vector3) -> Vector3:
	var axis := from_tangent.cross(to_tangent)
	var result := frame
	if axis.length_squared() > 1e-12:
		var angle := acos(clampf(from_tangent.dot(to_tangent), -1.0, 1.0))
		result = frame.rotated(axis.normalized(), angle)
	result = result - to_tangent * result.dot(to_tangent)
	return result.normalized() if result.length_squared() > 1e-12 else frame


## 右手から左手の束までのたるみ（2 次ベジェ）。
func _build_slack_path() -> void:
	var start := hand
	var finish := coil_transform.origin
	var span := start.distance_to(finish)
	var control := (start + finish) * 0.5 + Vector3.DOWN * (slack_sag + span * 0.25) + slack_bulge
	_side_path.resize(SLACK_SEGMENTS + 1)
	for i in range(SLACK_SEGMENTS + 1):
		var t := float(i) / float(SLACK_SEGMENTS)
		var a := start.lerp(control, t)
		var b := control.lerp(finish, t)
		_side_path[i] = a.lerp(b, t)


## 左手に掛けた束：握った所（上）から下へ垂れた輪を、少しずつ大きく・ずらしながら coil_turns 回巻く。
func _build_coil_path() -> void:
	var basis := coil_transform.basis
	var origin := coil_transform.origin
	var turns := clampf(coil_turns, 0.6, 5.0)
	var spread := rope_radius * 1.6
	_side_path.resize(COIL_RINGS)
	for i in range(COIL_RINGS):
		var turn := turns * float(i) / float(COIL_RINGS - 1)
		var angle := TAU * turn
		var radius := coil_radius * (1.0 + 0.07 * turn)
		var tilt := deg_to_rad(-9.0 + 9.0 * turn)
		var local := Vector3(sin(angle) * radius * 0.92, -radius + cos(angle) * radius, 0.0)
		local = local.rotated(Vector3.UP, tilt) + Vector3(0.0, 0.0, (turn - turns * 0.5) * spread)
		_side_path[i] = origin + basis * local
