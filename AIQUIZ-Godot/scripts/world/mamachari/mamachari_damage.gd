extends RefCounted
class_name MamachariDamage

## ママチャリの「こわれ方」。壁にぶつかる・転ぶたびに積み重なり、reset() で新品に戻る。見た目だけ。
##
## 2種類の変形を重ねる：
##   1. その場の凹み：かご・泥よけ・チェーンケースの頂点を、当たった面（平らな壁や床）へ押しつぶす。
##      当たったときの車体の向きで、どこが先に当たるかが変わるので、凹む場所も変わる。
##   2. 用意した変形：前輪のリムのゆがみ（シェイプキー Buckle。回るたびにぶれる）、フォークの曲がり、
##      ハンドルのずれ、かご・泥よけの傾き。値は MamachariRig が部品へ反映する。
##
## メッシュは取り込んだもの（全部の自転車で共有）を書き換えず、凹ませる部品だけ、この自転車用の写しを作る。
## 頂点の計算は重いので、1フレームに1部品ずつ進める（process()）。

## 凹ませる部品（モデルの部品の名前）。
const DENT_PARTS: Array[StringName] = [&"Basket", &"FenderFront", &"FenderRear", &"ChainCase"]

## 1回ぶつけたときの量。
const FORK_BEND_PER_HIT := deg_to_rad(2.4)
const FORK_BEND_MAX := deg_to_rad(7.0)
const BUCKLE_PER_HIT := 0.34
const BAR_SKEW_PER_HIT := deg_to_rad(4.5)
const BAR_SKEW_MAX := deg_to_rad(13.0)
const BASKET_TILT_PER_HIT := deg_to_rad(3.5)
const BASKET_TILT_MAX := deg_to_rad(11.0)
const FENDER_TILT_PER_HIT := deg_to_rad(2.5)
const FENDER_TILT_MAX := deg_to_rad(7.0)
## 押しつぶす深さ（モデルの実寸。m）。かごは針金なので深く、板金の部品は浅い。
const BASKET_CRUSH := 0.050
const FENDER_CRUSH := 0.034
const CHAIN_CASE_CRUSH := 0.012
const SIDE_CRUSH := 0.022
## つぶした面のなめらかさ（この幅で、押された所と押されていない所がつながる。m）。
const CRUSH_SOFTNESS := 0.012
## 当たった所は、まわりよりさらに深く、おわん形に凹む。深さの倍率と、凹みの広さ（m）。
const DENT_BOWL := 1.3
const BASKET_BOWL_RADIUS := 0.11
const SHEET_BOWL_RADIUS := 0.055
## まっすぐぶつけても、毎回少し違う角から当たる（度）。
const HIT_YAW_SPREAD := 16.0
const HIT_PITCH_SPREAD := 9.0

var rig: MamachariRig
## ぶつけた回数（壁）と、転んだ・転がった回数。
var wall_hits: int = 0
var falls: int = 0

## 用意した変形の量（MamachariRig.apply が読む）。
var fork_bend: float = 0.0
var bar_skew: float = 0.0
var front_buckle: float = 0.0
var rear_buckle: float = 0.0
var basket_tilt: Vector3 = Vector3.ZERO
var fender_tilt: Vector3 = Vector3.ZERO

## 部品ごとの写し。{部品: {node, mesh, original, surfaces:[{arrays, rest_verts, rest_normals, groups, group_count}]}}
var _entries: Dictionary = {}
## まだ計算していない凹み。[{part, normal(モデルの座標), depth, seed, crumple}]
var _queue: Array[Dictionary] = []
var _noise := FastNoiseLite.new()


func _init(p_rig: MamachariRig) -> void:
	rig = p_rig
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE


func is_damaged() -> bool:
	return wall_hits > 0 or falls > 0


func has_pending() -> bool:
	return not _queue.is_empty()


## 凹ませる部品の写しを先に作っておく（初めてぶつけたフレームを重くしない）。
func prepare() -> void:
	for part: StringName in DENT_PARTS:
		_entry(part)


## 壁に正面からぶつけた。normal は、車体から見た「壁のある向き」（モデルの座標。ふつうは前 +Z）。
## 車体が斜めを向いていれば、先に当たる角が凹む。
func wall_hit(normal: Vector3, strength: float = 1.0) -> void:
	wall_hits += 1
	var side := _signed(wall_hits * 7 + 3)
	fork_bend = minf(fork_bend + FORK_BEND_PER_HIT * strength, FORK_BEND_MAX)
	front_buckle = minf(front_buckle + BUCKLE_PER_HIT * strength, 1.0)
	bar_skew = clampf(bar_skew + BAR_SKEW_PER_HIT * strength * side, -BAR_SKEW_MAX, BAR_SKEW_MAX)
	basket_tilt = Vector3(
		clampf(basket_tilt.x + BASKET_TILT_PER_HIT * strength * 0.8, -BASKET_TILT_MAX, BASKET_TILT_MAX),
		clampf(basket_tilt.y + BASKET_TILT_PER_HIT * strength * 0.5 * side, -BASKET_TILT_MAX, BASKET_TILT_MAX),
		clampf(basket_tilt.z + BASKET_TILT_PER_HIT * strength * _signed(wall_hits * 13 + 1), -BASKET_TILT_MAX, BASKET_TILT_MAX),
	)
	fender_tilt = Vector3(
		clampf(fender_tilt.x + FENDER_TILT_PER_HIT * strength * 0.5, -FENDER_TILT_MAX, FENDER_TILT_MAX),
		clampf(fender_tilt.y + FENDER_TILT_PER_HIT * strength * side, -FENDER_TILT_MAX, FENDER_TILT_MAX),
		fender_tilt.z,
	)
	# 毎回、少し違う角から当たる（回数から決まる向き。乱数は使わない）。
	var skewed := Basis(Vector3.UP, deg_to_rad(HIT_YAW_SPREAD) * _spread(wall_hits * 3 + 1)) 		* Basis(Vector3.RIGHT, deg_to_rad(HIT_PITCH_SPREAD) * _spread(wall_hits * 5 + 2)) * normal
	_queue.append({"part": &"Basket", "normal": skewed, "depth": BASKET_CRUSH * strength, "seed": wall_hits * 31, "crumple": 0.55, "frequency": 13.0, "bowl": BASKET_BOWL_RADIUS})
	_queue.append({"part": &"FenderFront", "normal": skewed, "depth": FENDER_CRUSH * strength, "seed": wall_hits * 31 + 7, "crumple": 0.4, "frequency": 22.0, "bowl": SHEET_BOWL_RADIUS})


## 横倒しで地面にこすった。right = 乗り手の右（チェーンケースの側）。
func side_scrape(right: bool, strength: float = 1.0) -> void:
	falls += 1
	var normal := Vector3(-1.0 if right else 1.0, -0.25, 0.0).normalized()
	if right:
		_queue.append({"part": &"ChainCase", "normal": normal, "depth": CHAIN_CASE_CRUSH * strength, "seed": falls * 17 + 5, "crumple": 0.6, "frequency": 16.0})
	_queue.append({"part": &"Basket", "normal": normal, "depth": SIDE_CRUSH * strength, "seed": falls * 17 + 9, "crumple": 0.4, "frequency": 14.0, "bowl": BASKET_BOWL_RADIUS})
	_queue.append({"part": &"FenderRear", "normal": Vector3(normal.x, 0.35, -0.2).normalized(), "depth": SIDE_CRUSH * 0.6 * strength, "seed": falls * 17 + 11, "crumple": 0.4, "frequency": 20.0})
	basket_tilt.z = clampf(basket_tilt.z + BASKET_TILT_PER_HIT * strength * (1.0 if right else -1.0), -BASKET_TILT_MAX, BASKET_TILT_MAX)


## 投げ出されて転がった。あちこちが地面に当たる（index ごとに違う向き）。
func tumble_hit(index: int, strength: float = 1.0) -> void:
	falls += 1
	var direction := Vector3(_signed(index * 5 + 1), 0.6 * _signed(index * 3 + 2), 0.7 * _signed(index * 11 + 4)).normalized()
	rear_buckle = minf(rear_buckle + 0.3 * strength, 1.0)
	front_buckle = minf(front_buckle + 0.2 * strength, 1.0)
	bar_skew = clampf(bar_skew + BAR_SKEW_PER_HIT * strength * _signed(index * 7 + 6), -BAR_SKEW_MAX, BAR_SKEW_MAX)
	_queue.append({"part": &"Basket", "normal": direction, "depth": BASKET_CRUSH * 0.8 * strength, "seed": 900 + index * 13, "crumple": 0.5, "frequency": 14.0, "bowl": BASKET_BOWL_RADIUS})
	_queue.append({"part": &"FenderRear", "normal": Vector3(direction.x, absf(direction.y), -absf(direction.z)).normalized(), "depth": FENDER_CRUSH * strength, "seed": 950 + index * 13, "crumple": 0.4, "frequency": 20.0})
	if direction.x < 0.0:
		_queue.append({"part": &"ChainCase", "normal": Vector3(-1.0, 0.0, 0.0), "depth": CHAIN_CASE_CRUSH * strength, "seed": 970 + index * 13, "crumple": 0.6, "frequency": 16.0})


## たまっている凹みを1つ計算する。計算したら true。
func process() -> bool:
	if _queue.is_empty():
		return false
	var job: Dictionary = _queue.pop_front()
	_crush(job.part, job.normal, float(job.depth), int(job.seed), float(job.crumple), float(job.frequency),
		float(job.get("bowl", SHEET_BOWL_RADIUS)))
	return true


## たまっている凹みを全部計算する（テストや、画面に出る前の準備で使う）。
func flush() -> void:
	while process():
		pass


## 新品に戻す。
func reset() -> void:
	_queue.clear()
	wall_hits = 0
	falls = 0
	fork_bend = 0.0
	bar_skew = 0.0
	front_buckle = 0.0
	rear_buckle = 0.0
	basket_tilt = Vector3.ZERO
	fender_tilt = Vector3.ZERO
	for part: StringName in _entries:
		var entry: Dictionary = _entries[part]
		var changed := false
		for surface: Dictionary in entry.surfaces:
			if bool(surface.get("dirty", false)):
				surface.arrays[Mesh.ARRAY_VERTEX] = (surface.rest_verts as PackedVector3Array).duplicate()
				surface.arrays[Mesh.ARRAY_NORMAL] = (surface.rest_normals as PackedVector3Array).duplicate()
				surface.dirty = false
				changed = true
		if changed:
			_commit(entry)


## いちばん深く動いた頂点の、元の位置からの距離（モデルの実寸。m）。テストと確認用。
func max_displacement(part: StringName) -> float:
	var entry: Dictionary = _entries.get(part, {})
	var worst := 0.0
	for surface: Dictionary in entry.get("surfaces", []):
		var verts: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		var rest: PackedVector3Array = surface.rest_verts
		for index: int in range(verts.size()):
			worst = maxf(worst, verts[index].distance_squared_to(rest[index]))
	return sqrt(worst)


## 頂点が元の位置から動いた距離の平均（モデルの実寸。m）。凹みが広がるほど大きい。
func mean_displacement(part: StringName) -> float:
	var entry: Dictionary = _entries.get(part, {})
	var total := 0.0
	var count := 0
	for surface: Dictionary in entry.get("surfaces", []):
		var verts: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		var rest: PackedVector3Array = surface.rest_verts
		for index: int in range(verts.size()):
			total += verts[index].distance_to(rest[index])
		count += verts.size()
	return total / float(maxi(count, 1))


static func _signed(value: int) -> float:
	# 回数から決まる ±1（リプレイでも同じこわれ方になるように、乱数は使わない）。
	return 1.0 if (hash(value) & 1) == 0 else -1.0


## 回数から決まる -1〜1 の値。
static func _spread(value: int) -> float:
	return float(hash(value * 7919 + 13) % 2001) / 1000.0 - 1.0


func _entry(part: StringName) -> Dictionary:
	if _entries.has(part):
		return _entries[part]
	var node := rig.part(part) as MeshInstance3D
	if node == null or not (node.mesh is ArrayMesh):
		_entries[part] = {}
		return {}
	var original := node.mesh as ArrayMesh
	var mesh := ArrayMesh.new()
	var surfaces: Array[Dictionary] = []
	for surface_index: int in range(original.get_surface_count()):
		var arrays := original.surface_get_arrays(surface_index)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		# 同じ位置・同じ向きの頂点は、凹んだあとも同じ法線を使う（なめらかな面のつながりを保つ）。
		var groups := PackedInt32Array()
		groups.resize(verts.size())
		var lookup := {}
		for index: int in range(verts.size()):
			var key := Vector3i((verts[index] * 20000.0).round()) * 4 + Vector3i((normals[index] * 1.49).round())
			var group: int = lookup.get(key, -1)
			if group < 0:
				group = lookup.size()
				lookup[key] = group
			groups[index] = group
		surfaces.append({
			"arrays": arrays,
			"rest_verts": verts.duplicate(),
			"rest_normals": normals.duplicate(),
			"groups": groups,
			"group_count": lookup.size(),
			"material": original.surface_get_material(surface_index),
			"dirty": false,
		})
	var entry := {"node": node, "mesh": mesh, "original": original, "surfaces": surfaces}
	_entries[part] = entry
	_commit(entry)
	node.mesh = mesh
	return entry


func _commit(entry: Dictionary) -> void:
	var mesh: ArrayMesh = entry.mesh
	mesh.clear_surfaces()
	for surface: Dictionary in entry.surfaces:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, surface.material)


## 部品を、normal の向きにある平らな面へ depth だけ押しつぶす。
## 面は少し波打たせて（crumple）、機械で切ったような真っ平らにはしない。
func _crush(part: StringName, normal_model: Vector3, depth: float, noise_seed: int, crumple: float, frequency: float, bowl_radius: float) -> void:
	var entry := _entry(part)
	if entry.is_empty() or depth <= 0.0:
		return
	var normal := (rig.part_basis_in_model(part).inverse() * normal_model).normalized()
	var top := -INF
	for surface: Dictionary in entry.surfaces:
		var verts: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		for vertex: Vector3 in verts:
			top = maxf(top, normal.dot(vertex))
	var plane := top - depth
	# 最初に当たる所（いちばん出ている頂点のあたり）を中心に、おわん形に深く凹ませる。
	var contact := Vector3.ZERO
	var contact_count := 0
	for surface: Dictionary in entry.surfaces:
		var verts: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		for vertex: Vector3 in verts:
			if normal.dot(vertex) > top - depth * 0.35:
				contact += vertex
				contact_count += 1
	contact = contact / float(maxi(contact_count, 1))
	var bowl_depth := depth * DENT_BOWL
	var bowl_scale := 1.0 / (bowl_radius * bowl_radius)
	_noise.seed = noise_seed
	_noise.frequency = frequency
	var amplitude := depth * crumple
	var softness_squared := CRUSH_SOFTNESS * CRUSH_SOFTNESS
	# 面に沿って少しずれる向き（押された板や針金が、横へ逃げる）。
	var slide := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
	for surface: Dictionary in entry.surfaces:
		var verts: PackedVector3Array = surface.arrays[Mesh.ARRAY_VERTEX]
		var moved := false
		for index: int in range(verts.size()):
			var vertex := verts[index]
			var over := normal.dot(vertex) - plane
			if over < -0.05:
				continue
			var wave := _noise.get_noise_3dv(vertex)
			var away := vertex - contact
			away -= normal * normal.dot(away)
			over += bowl_depth * exp(-away.length_squared() * bowl_scale) - amplitude * wave
			var push := 0.5 * (over + sqrt(over * over + softness_squared)) - 0.5 * CRUSH_SOFTNESS
			if push <= 0.0003:
				continue
			verts[index] = vertex - normal * push + slide * (push * 0.25 * wave)
			moved = true
		if moved:
			surface.arrays[Mesh.ARRAY_VERTEX] = verts
			surface.arrays[Mesh.ARRAY_NORMAL] = _recomputed_normals(surface, verts)
			surface.dirty = true
	_commit(entry)


## 三角形から法線を作り直す。元の法線が同じだった頂点どうし（groups）でならす。
func _recomputed_normals(surface: Dictionary, verts: PackedVector3Array) -> PackedVector3Array:
	var groups: PackedInt32Array = surface.groups
	var sums := PackedVector3Array()
	sums.resize(int(surface.group_count))
	var indices: PackedInt32Array = surface.arrays[Mesh.ARRAY_INDEX] if surface.arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var count := indices.size() if not indices.is_empty() else verts.size()
	for offset: int in range(0, count - 2, 3):
		var a := indices[offset] if not indices.is_empty() else offset
		var b := indices[offset + 1] if not indices.is_empty() else offset + 1
		var c := indices[offset + 2] if not indices.is_empty() else offset + 2
		# Godot の三角形は時計回りが表。
		var face := (verts[c] - verts[a]).cross(verts[b] - verts[a])
		sums[groups[a]] += face
		sums[groups[b]] += face
		sums[groups[c]] += face
	var rest: PackedVector3Array = surface.rest_normals
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for index: int in range(verts.size()):
		var sum := sums[groups[index]]
		normals[index] = sum.normalized() if sum.length_squared() > 1e-16 else rest[index]
	return normals
