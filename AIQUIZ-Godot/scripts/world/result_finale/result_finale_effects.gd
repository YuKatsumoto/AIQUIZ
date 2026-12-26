class_name ResultFinaleEffects
extends Node3D

## World-space celebration layers for the Score Tower Finale: cannon confetti,
## falling confetti, fireworks and the winner's spotlight beam.
## Lives outside the (possibly mirrored) stage so particles never inherit a reflection.
##
## 結果発表の安全レベル（scripts/core/finale_safety.gd）で出し方が変わる：
## ・0：GPU の粒子（GPUParticles3D。粒の動きをコンピュートシェーダーで計算する）。
## ・1：同じ見た目を CPU の粒子（CPUParticles3D）で出す。GPU では描くだけになる。
## ・2：紙吹雪・花火・光の柱を出さない（合図の記録 events だけ残す）。

const GOLD := Color(1.0, 0.82, 0.29)
const WHITE := Color(1.0, 1.0, 1.0)
const PINK := Color(1.0, 0.45, 0.72)
const MINT := Color(0.45, 1.0, 0.78)
const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.9, 0.6, 1.0);
uniform float strength = 0.0;
void fragment() {
	float along = clamp(UV.y, 0.0, 1.0);
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.6);
	ALBEDO = tint.rgb;
	ALPHA = strength * edge * mix(0.35, 1.0, along) * tint.a;
}
"""

const PipelineWatchScript = preload("res://scripts/core/pipeline_watch.gd")
const FinaleSafety = preload("res://scripts/core/finale_safety.gd")
## 勝者のスポットライトの光の柱のシェーダー（コードで作るので書き出しの焼き込みに入らない。"beam_shader"）と、
## 試合の準備で一度描いた材質（"keep"）。捨てると描き方（シェーダー）も消え、結果発表で作り直すことになるので
## 持ち続ける（ゲームを終えるときに PipelineWatch.release_all が空にする）。
static var _cache := {}

var events: Array[Dictionary] = []
var _quality := GraphicsQuality.BALANCED
var _nodes: Array[Node] = []
var _confetti_rain: GeometryInstance3D
var _spot: SpotLight3D
var _beam: MeshInstance3D
var _beam_material: ShaderMaterial
## 降る紙吹雪の合図を出したか（安全レベル 2 では粒子を作らないので、粒子の有無では分からない）。
var _rain_started := false


func setup(quality: String) -> void:
	_quality = GraphicsQuality.normalize(quality)


func _ratio() -> float:
	return 0.45 if _quality == GraphicsQuality.LOW else (1.0 if GraphicsQuality.is_at_least(_quality, GraphicsQuality.HIGH) else 0.75)


func _track(node: Node) -> Node:
	add_child(node)
	_nodes.append(node)
	return node


func _flat_material(additive: bool, billboard: int) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.billboard_mode = billboard
	material.billboard_keep_scale = true
	if additive:
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	else:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.alpha_scissor_threshold = 0.5
	return material


func _palette(colors: Array) -> GradientTexture1D:
	var texture := GradientTexture1D.new()
	texture.gradient = _palette_gradient(colors)
	return texture


func _palette_gradient(colors: Array) -> Gradient:
	var gradient := Gradient.new()
	var offsets := PackedFloat32Array()
	var values := PackedColorArray()
	for index in range(colors.size()):
		# Two stops per colour make a stepped ramp: each particle picks one colour.
		offsets.append(float(index) / colors.size())
		values.append(colors[index])
		offsets.append((float(index) + 0.999) / colors.size())
		values.append(colors[index])
	gradient.offsets = offsets
	gradient.colors = values
	return gradient


func _confetti_process(speed: Vector2, spread: float, gravity: float) -> ParticleProcessMaterial:
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = spread
	process.initial_velocity_min = speed.x
	process.initial_velocity_max = speed.y
	process.gravity = Vector3(0.0, gravity, 0.0)
	process.damping_min = 1.2
	process.damping_max = 2.6
	process.angle_min = -180.0
	process.angle_max = 180.0
	process.angular_velocity_min = -420.0
	process.angular_velocity_max = 420.0
	process.scale_min = 0.7
	process.scale_max = 1.35
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 1.4
	process.turbulence_noise_scale = 2.2
	process.turbulence_influence_min = 0.05
	process.turbulence_influence_max = 0.16
	return process


func _confetti_mesh() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.075, 0.13)
	quad.material = _flat_material(false, BaseMaterial3D.BILLBOARD_PARTICLES)
	return quad


## _confetti_process と同じ動きの CPU の粒子（乱流はない。そのぶん向きと速さのばらつきで散らす）。
func _cpu_confetti(speed: Vector2, spread: float, gravity: float, colors: Array) -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.direction = Vector3.UP
	particles.spread = spread
	particles.initial_velocity_min = speed.x
	particles.initial_velocity_max = speed.y
	particles.gravity = Vector3(0.0, gravity, 0.0)
	particles.damping_min = 1.2
	particles.damping_max = 2.6
	particles.angle_min = -180.0
	particles.angle_max = 180.0
	particles.angular_velocity_min = -420.0
	particles.angular_velocity_max = 420.0
	particles.scale_amount_min = 0.7
	particles.scale_amount_max = 1.35
	particles.color_initial_ramp = _palette_gradient(colors)
	particles.mesh = _confetti_mesh()
	return particles


## One-shot bursts from the platform cannons (muzzle +Y is the barrel).
func burst_confetti(muzzles: Array[Node3D], colors: Array, time: float) -> void:
	events.append({"kind": "confetti_burst", "time": time, "count": muzzles.size()})
	FinaleSafety.mark("confetti_burst", {"count": muzzles.size()})
	if not FinaleSafety.allowed("confetti"):
		return
	for muzzle: Node3D in muzzles:
		if not is_instance_valid(muzzle):
			continue
		if not FinaleSafety.gpu_particles_allowed():
			var cpu := _track(_cpu_confetti(Vector2(6.5, 10.5), 16.0, -5.5, colors)) as CPUParticles3D
			cpu.name = "CannonConfetti"
			cpu.global_transform = Transform3D(muzzle.global_basis.orthonormalized(), muzzle.global_position)
			cpu.amount = int(70 * _ratio())
			cpu.lifetime = 3.4
			cpu.one_shot = true
			cpu.explosiveness = 0.94
			cpu.randomness = 0.4
			cpu.visibility_aabb = AABB(Vector3(-8, -8, -8), Vector3(16, 16, 16))
			cpu.emitting = true
			cpu.restart()
			continue
		var particles := _track(GPUParticles3D.new()) as GPUParticles3D
		particles.name = "CannonConfetti"
		particles.global_transform = Transform3D(muzzle.global_basis.orthonormalized(), muzzle.global_position)
		particles.amount = int(70 * _ratio())
		particles.lifetime = 3.4
		particles.one_shot = true
		particles.explosiveness = 0.94
		particles.randomness = 0.4
		particles.visibility_aabb = AABB(Vector3(-8, -8, -8), Vector3(16, 16, 16))
		var process := _confetti_process(Vector2(6.5, 10.5), 16.0, -5.5)
		process.color_initial_ramp = _palette(colors)
		particles.process_material = process
		particles.draw_pass_1 = _confetti_mesh()
		particles.emitting = true
		particles.restart()


## Slowest drift speed of the rain (gravity 1.6 over the strongest damping 0.9).
const RAIN_MIN_FALL_SPEED := 1.8

## A gentle curtain of confetti over the winner that keeps falling. fall_distance is
## the drop from the emitter to the floor: the lifetime is sized so even the slowest
## piece lands on the floor instead of vanishing mid-air.
func start_confetti_rain(centre: Vector3, width: float, colors: Array, time: float, fall_distance := 9.0) -> void:
	if is_instance_valid(_confetti_rain) or _rain_started:
		return
	_rain_started = true
	events.append({"kind": "confetti_rain", "time": time})
	FinaleSafety.mark("confetti_rain")
	if not FinaleSafety.allowed("rain"):
		return
	var lifetime := maxf(5.0, fall_distance / RAIN_MIN_FALL_SPEED + 1.5)
	var rain_aabb := AABB(Vector3(-10, -(fall_distance + 3.0), -6), Vector3(20, fall_distance + 7.0, 12))
	if not FinaleSafety.gpu_particles_allowed():
		var cpu := _track(_cpu_confetti(Vector2(0.2, 1.0), 180.0, -1.6, colors)) as CPUParticles3D
		cpu.name = "ConfettiRain"
		cpu.global_position = centre
		cpu.amount = int(170 * _ratio() * lifetime / 5.0)
		cpu.lifetime = lifetime
		cpu.preprocess = 0.0
		cpu.visibility_aabb = rain_aabb
		cpu.direction = Vector3.DOWN
		cpu.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		cpu.emission_box_extents = Vector3(width * 0.5, 0.3, 2.6)
		cpu.damping_min = 0.4
		cpu.damping_max = 0.9
		cpu.emitting = true
		_confetti_rain = cpu
		return
	var rain := _track(GPUParticles3D.new()) as GPUParticles3D
	_confetti_rain = rain
	rain.name = "ConfettiRain"
	rain.global_position = centre
	# Same density as the 5 s curtain, however long the pieces stay alive.
	rain.amount = int(170 * _ratio() * lifetime / 5.0)
	rain.lifetime = lifetime
	rain.preprocess = 0.0
	rain.visibility_aabb = rain_aabb
	var process := _confetti_process(Vector2(0.2, 1.0), 180.0, -1.6)
	process.direction = Vector3.DOWN
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(width * 0.5, 0.3, 2.6)
	process.damping_min = 0.4
	process.damping_max = 0.9
	process.color_initial_ramp = _palette(colors)
	rain.process_material = process
	rain.draw_pass_1 = _confetti_mesh()
	rain.emitting = true


## 花火の粒。もとの見た目は、加算合成で光る小さな球（spark）。
## paper は紙吹雪と同じ紙片：メッシュの形式も材質も紙吹雪と同じなので、紙吹雪を描いた後なら
## 新しい描画の部品（パイプライン）を作らずに描ける（FinaleSafety.firework_style を見よ）。
## glow（紙片の形・加算合成）と ball（球の形・加算合成でない）は、形と材質のどちらが効くかを調べるためのもの。
func _firework_mesh() -> Mesh:
	var style := FinaleSafety.firework_style()
	if style == "paper" or style == "glow":
		var paper := _confetti_mesh()
		paper.size = Vector2(0.15, 0.15)
		if style == "glow":
			paper.material = _flat_material(true, BaseMaterial3D.BILLBOARD_PARTICLES)
		return paper
	var spark := SphereMesh.new()
	spark.radius = 0.07
	spark.height = 0.14
	spark.radial_segments = 6
	spark.rings = 3
	spark.material = _flat_material(style != "ball", BaseMaterial3D.BILLBOARD_DISABLED)
	return spark


func firework(position_value: Vector3, color: Color, time: float) -> void:
	events.append({"kind": "firework", "time": time})
	FinaleSafety.mark("firework")
	if not FinaleSafety.allowed("firework"):
		return
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 1), Color(color, 0.95), Color(color, 0.0)])
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.25))
	var spark := _firework_mesh()
	if not FinaleSafety.gpu_particles_allowed():
		var cpu := _track(CPUParticles3D.new()) as CPUParticles3D
		cpu.name = "Firework"
		cpu.global_position = position_value
		cpu.amount = int(110 * _ratio())
		cpu.lifetime = 1.7
		cpu.one_shot = true
		cpu.explosiveness = 1.0
		cpu.visibility_aabb = AABB(Vector3(-9, -9, -9), Vector3(18, 18, 18))
		cpu.direction = Vector3.UP
		cpu.spread = 180.0
		cpu.initial_velocity_min = 5.0
		cpu.initial_velocity_max = 7.5
		cpu.gravity = Vector3(0, -2.4, 0)
		cpu.damping_min = 2.0
		cpu.damping_max = 3.2
		cpu.scale_amount_min = 0.6
		cpu.scale_amount_max = 1.2
		cpu.color_ramp = fade
		cpu.scale_amount_curve = shrink
		cpu.mesh = spark
		cpu.emitting = true
		cpu.restart()
		return
	var particles := _track(GPUParticles3D.new()) as GPUParticles3D
	particles.name = "Firework"
	particles.global_position = position_value
	particles.amount = int(110 * _ratio())
	particles.lifetime = 1.7
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.visibility_aabb = AABB(Vector3(-9, -9, -9), Vector3(18, 18, 18))
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3.UP
	process.spread = 180.0
	process.initial_velocity_min = 5.0
	process.initial_velocity_max = 7.5
	process.gravity = Vector3(0, -2.4, 0)
	process.damping_min = 2.0
	process.damping_max = 3.2
	process.scale_min = 0.6
	process.scale_max = 1.2
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	var shrink_texture := CurveTexture.new()
	shrink_texture.curve = shrink
	process.scale_curve = shrink_texture
	particles.process_material = process
	particles.draw_pass_1 = spark
	particles.emitting = true
	particles.restart()


## Spotlight and soft volumetric beam dropping onto the winner's platform.
func set_spotlight(target: Vector3, amount: float, color: Color) -> void:
	if not FinaleSafety.allowed("spot"):
		return
	if not is_instance_valid(_spot):
		FinaleSafety.mark("spotlight")
		_spot = _track(SpotLight3D.new()) as SpotLight3D
		_spot.name = "WinnerSpot"
		_spot.spot_angle = 17.0
		_spot.spot_range = 16.0
		_spot.spot_attenuation = 0.6
		_spot.shadow_enabled = false
		_spot.light_specular = 0.6
		_beam = _track(MeshInstance3D.new()) as MeshInstance3D
		_beam.name = "WinnerBeam"
		var cone := CylinderMesh.new()
		cone.top_radius = 0.18
		cone.bottom_radius = 1.25
		cone.height = 1.0
		cone.radial_segments = 32
		cone.cap_top = false
		cone.cap_bottom = false
		_beam.mesh = cone
		_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beam_material = ShaderMaterial.new()
		if not _cache.has("beam_shader"):
			var shader := Shader.new()
			shader.code = BEAM_SHADER
			_cache["beam_shader"] = shader
			PipelineWatchScript.register_cache(_cache)
		_beam_material.shader = _cache["beam_shader"]
		_beam.material_override = _beam_material
	var source := target + Vector3(0.0, 7.5, 0.0)
	_spot.global_position = source
	_spot.look_at(target, Vector3.FORWARD)
	_spot.light_color = color
	_spot.light_energy = 4.5 * amount
	_spot.visible = amount > 0.001
	# Beam from above the camera frame down to the platform top.
	var length := source.distance_to(target)
	_beam.global_transform = Transform3D(Basis().scaled(Vector3(1.0, length, 1.0)), (source + target) * 0.5)
	_beam_material.set_shader_parameter("tint", Color(color, 1.0))
	_beam_material.set_shader_parameter("strength", 0.12 * amount)
	_beam.visible = amount > 0.001


## 試合の準備（GameWorld._prepare_world_visuals_under_cover の覆いの下）で、紙吹雪（大砲・降る紙吹雪）・
## 花火・勝者のスポットライトをカメラの前で一度描く。どれも結果発表で初めて出るので、新しい PC では
## そこで描画の部品を作り、1 回に 1〜2 秒止まっていた。end_render_prewarm で片付ける。
func begin_render_prewarm(camera: Camera3D) -> int:
	if camera == null or not is_instance_valid(camera) or not camera.is_inside_tree():
		return 0
	var front := camera.global_transform
	var muzzle := Node3D.new()
	muzzle.name = "PrewarmMuzzle"
	_track(muzzle)
	muzzle.global_transform = Transform3D(front.basis, front * Vector3(-1.6, -0.6, -7.0))
	var colors := [GOLD, WHITE, PINK, MINT]
	burst_confetti([muzzle] as Array[Node3D], colors, 0.0)
	start_confetti_rain(front * Vector3(1.6, 1.2, -8.0), 2.0, colors, 0.0, 2.0)
	firework(front * Vector3(0.0, 0.6, -8.0), GOLD, 0.0)
	set_spotlight(front * Vector3(0.6, -1.2, -8.0), 1.0, GOLD)
	var keep: Array = _cache.get_or_add("keep", [])
	PipelineWatchScript.register_cache(_cache)
	for node: Node in _nodes:
		if node is GPUParticles3D:
			var particles := node as GPUParticles3D
			keep.append(particles.process_material)
			keep.append(particles.draw_pass_1)
		elif node is CPUParticles3D:
			keep.append((node as CPUParticles3D).mesh)
		elif node is MeshInstance3D and (node as MeshInstance3D).material_override != null:
			keep.append((node as MeshInstance3D).material_override)
	return particle_count()


func end_render_prewarm() -> void:
	clear()


func clear() -> void:
	for node: Node in _nodes:
		if is_instance_valid(node):
			node.queue_free()
	_nodes.clear()
	_confetti_rain = null
	_rain_started = false
	_spot = null
	_beam = null
	_beam_material = null
	events.clear()


func particle_count() -> int:
	var count := 0
	for node: Node in _nodes:
		if is_instance_valid(node) and (node is GPUParticles3D or node is CPUParticles3D):
			count += 1
	return count
