extends Node3D

## パーティクルエフェクト管理
## Python版 renderer.py の _spawn_correct / _spawn_explosion に相当
## Godot の GPUParticles3D を使用

var correct_particles: GPUParticles3D
var explosion_particles: GPUParticles3D
var ocean_splash_pool: Array[GPUParticles3D] = []
var _ocean_splash_cursor: int = 0
var local_push_effects: Node3D
## サメにかまれたときの水柱と広がる輪は作り置きして使い回す。毎回作って捨てると、新しい PC では
## 初めて出す瞬間に描画の部品（パイプライン）を作るまで止まり、捨てる瞬間（約 2.4 秒後）にも止まる。
var _shark_impact_pool: Array[Dictionary] = []
var _shark_impact_cursor: int = 0
const SHARK_RING_START_SCALE := Vector3(0.48, 0.18, 0.48)

func spawn_local_push(event: Dictionary) -> void:
	local_push_effects.spawn(event)

func _ready() -> void:
	local_push_effects = preload("res://scripts/effects/local_push_effects.gd").new()
	local_push_effects.name = "LocalPushEffects"
	add_child(local_push_effects)
	_create_correct_particles()
	_create_explosion_particles()
	for i: int in range(2):
		_create_ocean_splash_particles()
	# 2 人と、ゴーストライダーのサメの体当たりが重なっても足りる数。
	for i: int in range(3):
		_create_shark_impact_set(i)

func _create_correct_particles() -> void:
	correct_particles = GPUParticles3D.new()
	correct_particles.name = "CorrectParticles"
	correct_particles.emitting = false
	correct_particles.one_shot = true
	correct_particles.amount = GraphicsQuality.particle_amount(100, GameManager.graphics_quality)
	correct_particles.lifetime = 2.0
	correct_particles.explosiveness = 1.0
	correct_particles.visibility_aabb = AABB(Vector3(-15, -5, -15), Vector3(30, 20, 30))

	var mat := ParticleProcessMaterial.new()
	mat.direction = Vector3(0, 1, 0)
	mat.spread = 80.0
	mat.initial_velocity_min = 8.0
	mat.initial_velocity_max = 18.0
	mat.gravity = Vector3(0, -6.0, 0)
	mat.scale_min = 0.15
	mat.scale_max = 0.35
	# Gold/Green colors
	mat.color = Color(1.0, 0.9, 0.2)
	var color_ramp := Gradient.new()
	color_ramp.add_point(0.0, Color(1.0, 0.9, 0.2, 1.0))   # Gold
	color_ramp.add_point(0.3, Color(0.2, 1.0, 0.5, 1.0))   # Green
	color_ramp.add_point(0.6, Color(0.3, 0.8, 1.0, 1.0))   # Cyan
	color_ramp.add_point(1.0, Color(1.0, 1.0, 1.0, 0.0))   # Fade out
	var tex := GradientTexture1D.new()
	tex.gradient = color_ramp
	mat.color_ramp = tex

	correct_particles.process_material = mat

	# Mesh (small cube)
	var box := BoxMesh.new()
	box.size = Vector3(0.15, 0.15, 0.15)
	correct_particles.draw_pass_1 = box

	add_child(correct_particles)

func _create_explosion_particles() -> void:
	explosion_particles = GPUParticles3D.new()
	explosion_particles.name = "ExplosionParticles"
	explosion_particles.emitting = false
	explosion_particles.one_shot = true
	explosion_particles.amount = GraphicsQuality.particle_amount(250, GameManager.graphics_quality)
	explosion_particles.lifetime = 2.5
	explosion_particles.explosiveness = 1.0
	explosion_particles.visibility_aabb = AABB(Vector3(-20, -5, -20), Vector3(40, 25, 40))

	var mat := ParticleProcessMaterial.new()
	mat.direction = Vector3(0, 1, 0)
	mat.spread = 180.0
	mat.initial_velocity_min = 10.0
	mat.initial_velocity_max = 30.0
	mat.gravity = Vector3(0, -6.0, 0)
	mat.scale_min = 0.2
	mat.scale_max = 0.8
	# Fiery red/orange
	var color_ramp := Gradient.new()
	color_ramp.add_point(0.0, Color(1.0, 0.8, 0.2, 1.0))   # Bright orange
	color_ramp.add_point(0.3, Color(1.0, 0.3, 0.0, 1.0))   # Red
	color_ramp.add_point(0.7, Color(0.8, 0.1, 0.0, 0.8))   # Dark red
	color_ramp.add_point(1.0, Color(0.3, 0.05, 0.0, 0.0))  # Fade out
	var tex := GradientTexture1D.new()
	tex.gradient = color_ramp
	mat.color_ramp = tex

	# Emission (cube emitter area)
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	mat.emission_box_extents = Vector3(1.0, 0.5, 1.0)

	explosion_particles.process_material = mat

	# Mesh (small cube)
	var box := BoxMesh.new()
	box.size = Vector3(0.2, 0.2, 0.2)
	var box_mat := StandardMaterial3D.new()
	box_mat.albedo_color = Color.WHITE
	box_mat.emission_enabled = true
	box_mat.emission = Color(1.0, 0.5, 0.1)
	box_mat.emission_energy_multiplier = 2.0
	box.material = box_mat
	explosion_particles.draw_pass_1 = box

	add_child(explosion_particles)

func spawn_correct(pos: Vector3) -> void:
	correct_particles.global_position = pos + Vector3(0, 1.0, 0)
	correct_particles.visible = true
	correct_particles.restart()
	correct_particles.emitting = true

func spawn_explosion(pos: Vector3) -> void:
	# 呼び出し側から実際の身体中心が渡されるため、固定オフセットを足さない。
	explosion_particles.global_position = pos
	explosion_particles.visible = true
	explosion_particles.restart()
	explosion_particles.emitting = true

func _create_ocean_splash_particles() -> void:
	var splash: GPUParticles3D = GPUParticles3D.new()
	splash.name = "OceanSplash"
	splash.emitting = false
	splash.one_shot = true
	splash.amount = GraphicsQuality.particle_amount(96, GameManager.graphics_quality)
	splash.lifetime = 1.35
	splash.explosiveness = 0.96
	splash.randomness = 0.35
	splash.local_coords = false
	splash.visibility_aabb = AABB(Vector3(-6.0, -2.0, -6.0), Vector3(12.0, 12.0, 12.0))

	var mat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	mat.direction = Vector3.UP
	mat.spread = 66.0
	mat.initial_velocity_min = 4.5
	mat.initial_velocity_max = 11.0
	mat.gravity = Vector3(0.0, -13.0, 0.0)
	mat.damping_min = 0.4
	mat.damping_max = 1.2
	mat.scale_min = 0.08
	mat.scale_max = 0.28
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mat.emission_sphere_radius = 0.85

	var color_ramp: Gradient = Gradient.new()
	color_ramp.set_color(0, Color(0.82, 0.98, 1.0, 1.0))
	color_ramp.set_color(1, Color(0.05, 0.42, 0.72, 0.0))
	color_ramp.add_point(0.28, Color(0.28, 0.78, 0.95, 0.92))
	var color_tex: GradientTexture1D = GradientTexture1D.new()
	color_tex.gradient = color_ramp
	mat.color_ramp = color_tex
	splash.process_material = mat

	var droplet_mesh: SphereMesh = SphereMesh.new()
	droplet_mesh.radius = 0.055
	droplet_mesh.height = 0.22
	# Default spheres are 4096 triangles per particle; 12x6 reads the same at droplet size.
	droplet_mesh.radial_segments = 12
	droplet_mesh.rings = 6
	var droplet_mat: StandardMaterial3D = StandardMaterial3D.new()
	droplet_mat.albedo_color = Color(0.55, 0.9, 1.0, 0.88)
	droplet_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	droplet_mat.vertex_color_use_as_albedo = true
	droplet_mat.roughness = 0.16
	droplet_mesh.material = droplet_mat
	splash.draw_pass_1 = droplet_mesh

	add_child(splash)
	ocean_splash_pool.append(splash)


func spawn_ocean_splash(pos: Vector3) -> void:
	if ocean_splash_pool.is_empty():
		return
	var splash: GPUParticles3D = ocean_splash_pool[_ocean_splash_cursor]
	_ocean_splash_cursor = (_ocean_splash_cursor + 1) % ocean_splash_pool.size()
	splash.global_position = pos
	splash.visible = true
	splash.restart()
	splash.emitting = true


func spawn_shark_impact(pos: Vector3, attack_forward: Vector3 = Vector3.FORWARD) -> void:
	if _shark_impact_pool.is_empty():
		return
	var impact: Dictionary = _shark_impact_pool[_shark_impact_cursor]
	_shark_impact_cursor = (_shark_impact_cursor + 1) % _shark_impact_pool.size()
	var column: GPUParticles3D = impact.column
	var horizontal_forward: Vector3 = Vector3(attack_forward.x, 0.0, attack_forward.z)
	if horizontal_forward.length_squared() > 0.001:
		column.rotation.y = atan2(horizontal_forward.x, horizontal_forward.z)
	column.global_position = Vector3(pos.x, StageConstants.OCEAN_SURFACE_Y, pos.z)
	column.visible = true
	column.restart()
	column.emitting = true

	var shock_ring: MeshInstance3D = impact.ring
	shock_ring.global_position = Vector3(pos.x, StageConstants.OCEAN_SURFACE_Y + 0.06, pos.z)
	_play_shark_ring(impact)


## 輪を小さく不透明な形から広げて消す。前の回の動きが残っていれば止めてから始める。
func _play_shark_ring(impact: Dictionary) -> void:
	var shock_ring: MeshInstance3D = impact.ring
	var previous: Tween = impact.get("tween")
	if previous != null and previous.is_valid():
		previous.kill()
	shock_ring.scale = SHARK_RING_START_SCALE
	shock_ring.transparency = 0.0
	shock_ring.visible = true
	var ring_tween: Tween = create_tween()
	ring_tween.set_parallel(true)
	ring_tween.tween_property(shock_ring, "scale", Vector3(5.4, 0.18, 5.4), 0.52).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	ring_tween.tween_property(shock_ring, "transparency", 1.0, 0.52).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	ring_tween.finished.connect(shock_ring.hide)
	impact["tween"] = ring_tween


func _create_shark_impact_set(index: int) -> void:
	var column: GPUParticles3D = _create_shark_water_column()
	column.name = "SharkImpactColumn%d" % index
	add_child(column)
	var shock_ring: MeshInstance3D = _create_shark_shock_ring()
	shock_ring.name = "SharkImpactRing%d" % index
	shock_ring.visible = false
	add_child(shock_ring)
	_shark_impact_pool.append({"column": column, "ring": shock_ring, "tween": null})


## 試合の準備（覆いの下）で、試合中に初めて出る粒子の演出をカメラの前で一度描く（GameWorld._prepare_world_visuals_under_cover）。
## 正解の光・爆発・水しぶき・サメの水柱と輪（輪は半透明にしながら消すので、半透明の途中の形も描く）。
## end_render_prewarm で元に戻す。
func begin_render_prewarm(camera: Camera3D) -> int:
	if camera == null or not is_instance_valid(camera) or not camera.is_inside_tree():
		return 0
	var drawn := 0
	var origin: Transform3D = camera.global_transform
	var spots: Array[GPUParticles3D] = [correct_particles, explosion_particles]
	spots.append_array(ocean_splash_pool)
	for impact: Dictionary in _shark_impact_pool:
		spots.append(impact.column)
	for index: int in range(spots.size()):
		var particles := spots[index]
		if particles == null or not is_instance_valid(particles):
			continue
		particles.global_position = origin * Vector3(-3.0 + index * 1.2, -0.5, -9.0)
		particles.visible = true
		particles.restart()
		particles.emitting = true
		drawn += 1
	for index: int in range(_shark_impact_pool.size()):
		var ring: MeshInstance3D = _shark_impact_pool[index].ring
		ring.global_position = origin * Vector3(-1.5 + index * 3.0, 0.6, -9.0)
		ring.scale = SHARK_RING_START_SCALE * 3.0
		ring.transparency = 0.0 if index == 0 else 0.5
		ring.visible = true
		drawn += 1
	if local_push_effects != null and local_push_effects.has_method("begin_render_prewarm"):
		drawn += int(local_push_effects.call("begin_render_prewarm", camera))
	return drawn


## begin_render_prewarm で出した粒子を消し、輪をしまう。粒子は次に使うときに restart で出し直す。
func end_render_prewarm() -> void:
	var spots: Array[GPUParticles3D] = [correct_particles, explosion_particles]
	spots.append_array(ocean_splash_pool)
	for impact: Dictionary in _shark_impact_pool:
		spots.append(impact.column)
	for particles: GPUParticles3D in spots:
		if particles == null or not is_instance_valid(particles):
			continue
		particles.emitting = false
		# one_shot の粒子は止めても飛んでいる分が残るので、次に restart するまで隠しておく。
		particles.visible = false
	for impact: Dictionary in _shark_impact_pool:
		var ring: MeshInstance3D = impact.ring
		ring.visible = false
		ring.transparency = 0.0
		ring.scale = SHARK_RING_START_SCALE
	if local_push_effects != null and local_push_effects.has_method("end_render_prewarm"):
		local_push_effects.call("end_render_prewarm")


func _create_shark_water_column() -> GPUParticles3D:
	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.emitting = false
	particles.one_shot = true
	particles.amount = GraphicsQuality.particle_amount(190, GameManager.graphics_quality)
	particles.lifetime = 1.25
	particles.explosiveness = 0.96
	particles.randomness = 0.38
	particles.local_coords = false
	particles.visibility_aabb = AABB(Vector3(-9.0, -3.0, -9.0), Vector3(18.0, 20.0, 18.0))

	var process_material: ParticleProcessMaterial = ParticleProcessMaterial.new()
	process_material.direction = Vector3.UP
	process_material.spread = 62.0
	process_material.initial_velocity_min = 7.5
	process_material.initial_velocity_max = 17.0
	process_material.gravity = Vector3(0.0, -18.0, 0.0)
	process_material.damping_min = 0.35
	process_material.damping_max = 1.4
	process_material.scale_min = 0.10
	process_material.scale_max = 0.42
	process_material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process_material.emission_box_extents = Vector3(1.45, 0.20, 1.45)
	var color_ramp: Gradient = Gradient.new()
	color_ramp.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	color_ramp.add_point(0.24, Color(0.62, 0.92, 1.0, 0.98))
	color_ramp.set_color(1, Color(0.04, 0.36, 0.68, 0.0))
	var color_texture: GradientTexture1D = GradientTexture1D.new()
	color_texture.gradient = color_ramp
	process_material.color_ramp = color_texture
	particles.process_material = process_material

	var droplet_mesh: SphereMesh = SphereMesh.new()
	droplet_mesh.radius = 0.075
	droplet_mesh.height = 0.32
	droplet_mesh.radial_segments = 12
	droplet_mesh.rings = 6
	var droplet_material: StandardMaterial3D = StandardMaterial3D.new()
	droplet_material.albedo_color = Color(0.78, 0.96, 1.0, 0.92)
	droplet_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	droplet_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	droplet_mesh.material = droplet_material
	particles.draw_pass_1 = droplet_mesh
	return particles


func _create_shark_shock_ring() -> MeshInstance3D:
	var ring_instance: MeshInstance3D = MeshInstance3D.new()
	var ring_mesh: TorusMesh = TorusMesh.new()
	ring_mesh.inner_radius = 0.92
	ring_mesh.outer_radius = 1.08
	ring_mesh.rings = 48
	ring_mesh.ring_segments = 8
	var ring_material: StandardMaterial3D = StandardMaterial3D.new()
	ring_material.albedo_color = Color(0.78, 0.96, 1.0, 0.92)
	ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.emission_enabled = true
	ring_material.emission = Color(0.36, 0.82, 1.0)
	ring_material.emission_energy_multiplier = 1.35
	ring_mesh.material = ring_material
	ring_instance.mesh = ring_mesh
	ring_instance.scale = Vector3(0.48, 0.18, 0.48)
	return ring_instance


# ---------- Fireworks ----------

const FIREWORK_COLORS: Array[Color] = [
	Color(1.0, 0.2, 0.2),   # Red
	Color(0.2, 0.5, 1.0),   # Blue
	Color(1.0, 0.85, 0.1),  # Gold
	Color(0.1, 1.0, 0.4),   # Green
	Color(0.8, 0.2, 1.0),   # Purple
	Color(1.0, 0.5, 0.0),   # Orange
	Color(0.0, 1.0, 0.9),   # Cyan
]

func spawn_fireworks(center_pos: Vector3) -> void:
	## 複数の花火を時間差で打ち上げる
	var num_fireworks: int = 7
	for i: int in range(num_fireworks):
		var delay: float = i * 0.45 + randf() * 0.2
		var offset := Vector3(
			randf_range(-8.0, 8.0),
			0.0,
			randf_range(-3.0, 5.0)
		)
		var color: Color = FIREWORK_COLORS[i % FIREWORK_COLORS.size()]
		# 色をランダムに少しずらして個性を出す
		color = color.lightened(randf_range(-0.1, 0.15))
		var height: float = randf_range(8.0, 14.0)
		_schedule_firework(center_pos + offset, color, delay, height)

func _schedule_firework(pos: Vector3, color: Color, delay: float, height: float) -> void:
	## 指定遅延後に花火を打ち上げる
	var timer := get_tree().create_timer(delay)
	timer.timeout.connect(func(): _launch_single_firework(pos, color, height))

func _launch_single_firework(pos: Vector3, color: Color, height: float) -> void:
	## 1発の花火: 上昇シェル → 爆発バースト

	# --- Phase 1: 打ち上げトレイル (上昇する光の筋) ---
	var trail := GPUParticles3D.new()
	trail.emitting = false
	trail.one_shot = true
	trail.amount = GraphicsQuality.particle_amount(30, GameManager.graphics_quality)
	trail.lifetime = 0.8
	trail.explosiveness = 0.9

	var trail_mat := ParticleProcessMaterial.new()
	trail_mat.direction = Vector3(0, 1, 0)
	trail_mat.spread = 5.0
	trail_mat.initial_velocity_min = height * 1.2
	trail_mat.initial_velocity_max = height * 1.5
	trail_mat.gravity = Vector3(0, -4.0, 0)
	trail_mat.scale_min = 0.08
	trail_mat.scale_max = 0.15
	trail_mat.damping_min = 2.0
	trail_mat.damping_max = 4.0

	var trail_gradient := Gradient.new()
	trail_gradient.add_point(0.0, Color(1.0, 0.95, 0.7, 1.0))
	trail_gradient.add_point(0.5, color.lightened(0.3))
	trail_gradient.add_point(1.0, Color(1.0, 1.0, 1.0, 0.0))
	var trail_tex := GradientTexture1D.new()
	trail_tex.gradient = trail_gradient
	trail_mat.color_ramp = trail_tex

	trail.process_material = trail_mat
	var trail_mesh := SphereMesh.new()
	trail_mesh.radius = 0.06
	trail_mesh.height = 0.12
	trail_mesh.radial_segments = 12
	trail_mesh.rings = 6
	var trail_mesh_mat := StandardMaterial3D.new()
	trail_mesh_mat.albedo_color = Color.WHITE
	trail_mesh_mat.emission_enabled = true
	trail_mesh_mat.emission = color.lightened(0.5)
	trail_mesh_mat.emission_energy_multiplier = 3.0
	trail_mesh.material = trail_mesh_mat
	trail.draw_pass_1 = trail_mesh

	trail.visibility_aabb = AABB(Vector3(-5, -2, -5), Vector3(10, 20, 10))
	add_child(trail)
	trail.global_position = pos
	trail.restart()
	trail.emitting = true

	# --- Phase 2: 爆発バースト (遅延して打ち上げ先で爆発) ---
	var burst_delay: float = 0.6
	var burst_timer := get_tree().create_timer(burst_delay)
	burst_timer.timeout.connect(func(): _spawn_firework_burst(pos + Vector3(0, height, 0), color))

	# トレイルのクリーンアップ
	get_tree().create_timer(3.0).timeout.connect(trail.queue_free)

func _spawn_firework_burst(pos: Vector3, color: Color) -> void:
	## 花火の爆発パーティクル
	var burst := GPUParticles3D.new()
	burst.emitting = false
	burst.one_shot = true
	burst.amount = GraphicsQuality.particle_amount(200, GameManager.graphics_quality)
	burst.lifetime = 2.5
	burst.explosiveness = 1.0

	var burst_mat := ParticleProcessMaterial.new()
	burst_mat.direction = Vector3(0, 0, 0)
	burst_mat.spread = 180.0
	burst_mat.initial_velocity_min = 6.0
	burst_mat.initial_velocity_max = 14.0
	burst_mat.gravity = Vector3(0, -3.5, 0)
	burst_mat.scale_min = 0.08
	burst_mat.scale_max = 0.25
	burst_mat.damping_min = 1.0
	burst_mat.damping_max = 3.0

	# 色のグラデーション: メインカラー → 白熱 → フェードアウト
	var burst_gradient := Gradient.new()
	burst_gradient.add_point(0.0, Color(1.0, 1.0, 1.0, 1.0))   # 白熱の瞬間
	burst_gradient.add_point(0.15, color)                         # メインカラー
	burst_gradient.add_point(0.5, color.darkened(0.2))            # やや暗く
	burst_gradient.add_point(0.8, color.darkened(0.5))            # さらに暗く
	burst_gradient.add_point(1.0, Color(0.1, 0.05, 0.0, 0.0))   # フェードアウト
	var burst_tex := GradientTexture1D.new()
	burst_tex.gradient = burst_gradient
	burst_mat.color_ramp = burst_tex

	# Scale curve: 小さく始まり→膨張→縮小
	var scale_curve := CurveTexture.new()
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.5))
	curve.add_point(Vector2(0.15, 1.0))
	curve.add_point(Vector2(0.5, 0.7))
	curve.add_point(Vector2(1.0, 0.0))
	scale_curve.curve = curve
	burst_mat.scale_curve = scale_curve

	burst.process_material = burst_mat

	# Mesh: 小さな球体（光の粒）
	var sphere := SphereMesh.new()
	sphere.radius = 0.08
	sphere.height = 0.16
	sphere.radial_segments = 12
	sphere.rings = 6
	var sphere_mat := StandardMaterial3D.new()
	sphere_mat.albedo_color = color
	sphere_mat.emission_enabled = true
	sphere_mat.emission = color
	sphere_mat.emission_energy_multiplier = 4.0
	sphere_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sphere.material = sphere_mat
	burst.draw_pass_1 = sphere

	burst.visibility_aabb = AABB(Vector3(-20, -15, -20), Vector3(40, 30, 40))
	add_child(burst)
	burst.global_position = pos
	burst.restart()
	burst.emitting = true

	# クリーンアップ
	get_tree().create_timer(4.0).timeout.connect(burst.queue_free)
