extends Node

## 新しい PC で、2 人プレイの 1 人が脱落したときに固まらないことの確認（画面ありで動かす）。
##   ./Godot_v4.7.2-stable_win64_console.exe --path . --script res://tests/fresh_pc_pipeline_duo_runtime_bootstrap.gd
##   （画質を変えるときは、後ろに -- --quality=balanced）
## しくみは tests/fresh_pc_pipeline_runtime.gd（1 人プレイ）と同じ：描画の部品（パイプライン）を作った数は
## この PC でも数えられるので、本物の 2 人の試合を準備させたあと、
##   1. 幽霊のサメの照準の輪と、サメが海から飛び出すときの輪を出す
##   2. 2 人目を操作せずに脱落させ（落下・ラグドール・右下のワイプ画面・魂・サメへの乗り移り）、
##      幽霊のサメで突進をくり返す（溜め・突進・戻りのポータル）
## あいだ、「止まりの元になる部品（canvas・mesh・surface・draw）を 1 つも作らない」ことを確かめる。
## 結果は artifacts/fresh_pc_pipeline/duo_result.json（--out=名前 で変えられる）。

const PipelineWatch = preload("res://scripts/core/pipeline_watch.gd")
const AutoplayScript := preload("res://tests/perf_autoplay.gd")
const OUT := "res://artifacts/fresh_pc_pipeline/"
## 脱落から、乗り移り・照準・突進を何度か見るまで。
const WATCH_SECONDS := 60.0
## 幽霊のサメが照準に入ってから、これだけ見たら終える。
const AIM_SECONDS := 16.0

var _failures: Array[String] = []
var _checks := 0
var _report := {}


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		push_error("FRESH_PC_DUO_TEST " + message)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	run.call_deferred()


func _frames(count: int) -> void:
	for _i: int in range(count):
		await PipelineWatch.draw_frame(self)


## step を動かし、そのあいだに止まりの元になる部品を作ったら失敗にする。
func _expect_no_compile(label: String, step: Callable, settle_seconds: float) -> void:
	var before := PipelineWatch.counts()
	step.call()
	var until := Time.get_ticks_msec() + int(settle_seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await PipelineWatch.draw_frame(self)
	var compiled := PipelineWatch.delta(before, PipelineWatch.counts(), true)
	_report[label] = {"compiled": compiled}
	check(compiled.is_empty(), "%s: 試合中に描画の部品を作った %s" % [label, JSON.stringify(compiled)])


func _arg(name: String, fallback: String) -> String:
	for raw: String in OS.get_cmdline_user_args():
		if raw.begins_with("--%s=" % name):
			return raw.get_slice("=", 1)
	return fallback


func run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	if DisplayServer.get_name() == "headless":
		push_error("FRESH_PC_DUO_TEST needs a window (pipelines are not counted headless)")
		get_tree().quit(2)
		return
	var quality := _arg("quality", "")
	if not quality.is_empty():
		# set_graphics_quality は設定ファイルに保存するので使わない（このテストだけの画質にする）。
		GameManager.graphics_quality = GraphicsQuality.normalize(quality)
		GraphicsQuality.apply_rendering_server(GameManager.graphics_quality)
		GameManager.graphics_quality_changed.emit(GameManager.graphics_quality)
	_report["quality"] = GameManager.graphics_quality
	GameManager.tutorial_prompt_seen_version = GameManager.CURRENT_TUTORIAL_VERSION
	GameManager.practice_intro_seen = true
	var recorder: Node = GameManager.get_node_or_null("HitchRecorder")
	check(recorder != null, "固まり記録が動いている")
	if recorder != null:
		recorder.set("trace_new_visuals", true)
	var gs := QuizManager.game_state
	gs.num_players = 2
	gs.mode = Constants.MODE_TEN
	gs.llm_mode = "OFFLINE"
	QuizManager.provider.llm_mode = "OFFLINE"
	gs.start_game()
	gs.skip_start_helicopter_arrival = true
	await SceneTransition.fade_to_color_and_wait(Color.BLACK, true)
	get_tree().change_scene_to_file("res://scenes/game_world.tscn")
	await get_tree().scene_changed
	var started := Time.get_ticks_msec()
	var world: Node = null
	while Time.get_ticks_msec() - started < 120000:
		await get_tree().process_frame
		world = get_tree().current_scene
		if world != null and world.get("_world_visual_prepared") and not SceneTransition.is_transitioning() \
				and gs.game_state == Constants.STATE_WAITING_START and bool(world.call("_can_trigger_start")):
			break
	check(world != null and world.scene_file_path == "res://scenes/game_world.tscn", "試合の画面に入る")
	if not _failures.is_empty():
		_finish()
		return
	var prep: Dictionary = world.get("_world_visual_prep_report")
	_report["prep"] = {
		"pipelines_settled": prep.get("pipelines_settled"), "render_frames": prep.get("render_frames"),
		"elapsed_msec": prep.get("elapsed_msec"), "duo": prep.get("duo"),
	}
	check(bool(prep.get("pipelines_settled", false)), "試合の準備で描画の部品作りが落ち着いてから覆いを外す")
	gs.trigger_start()
	started = Time.get_ticks_msec()
	while gs.game_state != Constants.STATE_PLAYING and Time.get_ticks_msec() - started < 30000:
		await get_tree().process_frame
	check(gs.game_state == Constants.STATE_PLAYING, "PLAYING になる")
	await _frames(10)
	var recorded_before := int(recorder.get("match_stall_compiles")) if recorder != null else 0
	var events_before: int = (recorder.get("match_compile_events") as Array).size() if recorder != null else 0

	var ride: GhostSharkRideController = world.get("_ghost_shark_ride_controller")
	check(ride != null, "幽霊のサメの係がいる")
	var camera := world.get_viewport().get_camera_3d()
	# 1. 輪だけを、カメラの前に出す。
	var rings: Array[MeshInstance3D] = []
	if ride != null:
		for ring_name: String in ["_aim_ring", "_aim_outer_ring"]:
			var ring := ride.get(ring_name) as MeshInstance3D
			if ring != null:
				rings.append(ring)
	check(rings.size() == 2, "照準の輪が 2 つある")
	await _expect_no_compile("aim_rings", func() -> void:
		for ring: MeshInstance3D in rings:
			ring.global_position = camera.global_transform * Vector3(0.0, -1.5, -8.0)
			ring.visible = true, 0.5)
	for ring: MeshInstance3D in rings:
		ring.visible = false
	var breach_rings: Array[MeshInstance3D] = []
	for node: Node in world.find_children("GhostBreachRing", "MeshInstance3D", true, false):
		breach_rings.append(node as MeshInstance3D)
	check(not breach_rings.is_empty(), "サメの飛び出しの輪がある")
	await _expect_no_compile("breach_ring", func() -> void:
		for ring: MeshInstance3D in breach_rings.slice(0, 1):
			ring.global_position = camera.global_transform * Vector3(0.0, -1.5, -8.0)
			ring.visible = true, 0.5)
	for ring: MeshInstance3D in breach_rings.slice(0, 1):
		ring.visible = false

	# 2. 1 人目だけ正しいドアへ動かす。2 人目は操作しないので脱落して、幽霊のサメに乗る。
	var autoplay := AutoplayScript.new()
	autoplay.name = "DuoAutoplay"
	autoplay.p2_ghost_charge = true
	get_tree().root.add_child(autoplay)
	autoplay.set_enabled(true)
	var timeline: Array = []
	# 何が起きたか（部品を作った時刻と見比べる）：幽霊のサメの段階、ワイプ画面の出入り、2 人目の体力。
	var moments: Array = []
	var wipe := world.get_node_or_null("DeathWipeLayer/DeathWipe") as Control
	var wipe_viewport := wipe.get_node_or_null("SubViewport") as SubViewport if wipe != null else null
	# 調べるとき用：--exp=nowipe で、右下のワイプ画面の 3D を描かせない（原因がワイプ画面かどうかを分ける）。
	var experiment := _arg("exp", "")
	var last_moment := ""
	var phases_seen := {}
	_scan_recorder = recorder
	_scan_camera = camera
	_scan_ride = ride
	_scan_world = world
	_scan_experiment = experiment
	RenderingServer.frame_pre_draw.connect(_scan_before_draw)
	var last := PipelineWatch.counts()
	var watch_started := Time.get_ticks_msec()
	var aim_started := -1
	var phase_names: Array = GhostSharkRideController.Phase.keys()
	while Time.get_ticks_msec() - watch_started < int(WATCH_SECONDS * 1000.0):
		if experiment == "nowipe" and wipe_viewport != null:
			wipe_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		await PipelineWatch.draw_frame(self)
		var now := PipelineWatch.counts()
		var made := PipelineWatch.delta(last, now, true)
		last = now
		var phase_name := str(phase_names[ride.phase]) if ride != null else "?"
		phases_seen[phase_name] = true
		var at := snappedf(float(Time.get_ticks_msec() - watch_started) / 1000.0, 0.01)
		var moment := "%s wipe=%s p2_alive=%s p2_hp=%s" % [
			phase_name, str(wipe != null and wipe.visible), str(gs.p2_alive), str(gs.get("p2_hp")),
		]
		if moment != last_moment:
			last_moment = moment
			moments.append("%.2f %s" % [at, moment])
		if not made.is_empty():
			var around: Array = []
			for lines: Array in _scan_history:
				around.append_array(lines.slice(0, 60))
			timeline.append({
				"at": at, "changed_just_before": around,
				"made": made, "state": gs.game_state, "wall": gs.current_wall_index, "ghost_phase": phase_name,
			})
		if ride != null and ride.phase >= GhostSharkRideController.Phase.AIMING and aim_started < 0:
			aim_started = Time.get_ticks_msec()
		if aim_started >= 0 and Time.get_ticks_msec() - aim_started > int(float(_arg("aim_seconds", str(AIM_SECONDS))) * 1000.0):
			break
		if gs.game_state != Constants.STATE_PLAYING and gs.game_state != Constants.STATE_CORRECT:
			break
	RenderingServer.frame_pre_draw.disconnect(_scan_before_draw)
	autoplay.set_enabled(false)
	autoplay.queue_free()
	_report["elimination"] = {
		"compiled": timeline, "moments": moments, "ghost_phases": phases_seen.keys(), "ghost_charges": autoplay.ghost_charges,
		"p1_alive": gs.p1_alive, "p2_alive": gs.p2_alive, "ended_in": gs.game_state, "wall": gs.current_wall_index,
	}
	check(not gs.p2_alive, "2 人目が脱落した")
	check(phases_seen.has("AIMING"), "幽霊のサメが照準に入った（見た段階 %s）" % [phases_seen.keys()])
	check(phases_seen.has("CHARGING"), "幽霊のサメが突進した（見た段階 %s）" % [phases_seen.keys()])
	check(timeline.is_empty(), "脱落から幽霊のサメの突進まで: 試合中に描画の部品を作った %s" % JSON.stringify(timeline))
	if recorder != null:
		_report["recorder_match_stall_compiles"] = int(recorder.get("match_stall_compiles")) - recorded_before
		var events: Array = recorder.get("match_compile_events")
		_report["recorder_events"] = events.slice(events_before)
		# 試合中に初めて描いた描き方（この PC で部品を作らなくても、準備で描けていない物が分かる）。
		_report["first_draws_in_match"] = recorder.get("match_first_draws")
	_finish()


# --- 調べるとき用：描く直前に、いま描かれる物（試合のカメラに映る・影を落とす）と描き方を物ごとに控えて、
# 前のフレームから変わった物を残す。部品を作ったフレームの直前 4 フレームぶんを結果に書く。
var _scan_recorder: Node = null
var _scan_camera: Camera3D = null
var _scan_prev := {}
var _scan_global := ""
var _scan_history: Array = []


var _scan_ride: Node3D = null
var _scan_world: Node = null
var _scan_experiment := ""


## 調べるとき用：--exp=hide:shark,rider,ride,saw,particles,walls で、その物を描かせない（原因の切り分け）。
func _apply_hide_experiment() -> void:
	if not _scan_experiment.begins_with("hide:") or _scan_world == null:
		return
	var ghost_started: bool = _scan_ride != null and int(_scan_ride.get("phase")) >= GhostSharkRideController.Phase.BEAM_REVEAL
	for target: String in _scan_experiment.trim_prefix("hide:").split(","):
		var nodes: Array = []
		match target:
			"shark":
				if ghost_started:
					nodes.append(_scan_ride.get("_shark"))
			"rider":
				if ghost_started:
					nodes.append(_scan_ride.get("_rider"))
			"ride":
				if ghost_started:
					nodes.append(_scan_ride)
			"saw":
				nodes.append(_scan_world.get_node_or_null("SawChaseController"))
			"walls":
				nodes.append(_scan_world.get_node_or_null("WallContainer"))
			"particles":
				nodes = _scan_world.find_children("*", "GPUParticles3D", true, false)
		for node: Variant in nodes:
			if node is Node3D and is_instance_valid(node):
				(node as Node3D).visible = false


func _scan_before_draw() -> void:
	if _scan_recorder == null or _scan_camera == null or not is_instance_valid(_scan_camera):
		return
	_apply_hide_experiment()
	var lines: Array = []
	var now := {}
	var frustum := _scan_camera.get_frustum()
	var eye := _scan_camera.global_position
	_scan_recorder.set("_shader_key_cache", {})
	for node: Node in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var geometry := node as GeometryInstance3D
		if not geometry.is_visible_in_tree():
			continue
		if geometry is GPUParticles3D and not (geometry as GPUParticles3D).emitting:
			continue
		if geometry is CPUParticles3D and not (geometry as CPUParticles3D).emitting:
			continue
		var box: AABB = geometry.global_transform * geometry.get_aabb()
		var in_view: bool = (geometry.layers & _scan_camera.cull_mask) != 0 \
				and bool(_scan_recorder.call("_box_in_frustum", box, frustum)) \
				and bool(_scan_recorder.call("_in_visibility_range", geometry, box, eye))
		var shadow: bool = geometry.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
				and box.get_center().distance_to(eye) < 150.0
		if not in_view and not shadow:
			continue
		var keys: Array = _scan_recorder.call("_draw_keys", geometry)
		var sig := "%s%s L%x %s" % ["V" if in_view else "", "S" if shadow else "", geometry.layers, " | ".join(keys)]
		var id := geometry.get_instance_id()
		now[id] = sig
		if str(_scan_prev.get(id, "")) != sig:
			lines.append("%s :: %s  =>  %s" % [str(geometry.get_path()).trim_prefix("/root/"), str(_scan_prev.get(id, "(描いていない)")), sig])
	_scan_prev = now
	var global := _scan_global_signature()
	if global != _scan_global:
		lines.push_front("GLOBAL :: %s  =>  %s" % [_scan_global, global])
		_scan_global = global
	_scan_history.append(lines)
	if _scan_history.size() > 4:
		_scan_history.pop_front()


func _scan_global_signature() -> String:
	var viewport := _scan_camera.get_viewport()
	var parts: Array = ["msaa%d ssaa%d taa%s scale%d/%.2f" % [viewport.msaa_3d, viewport.screen_space_aa,
		str(viewport.use_taa), viewport.scaling_3d_mode, viewport.scaling_3d_scale]]
	var env := _scan_camera.environment
	if env == null:
		env = _scan_camera.get_world_3d().environment
	if env != null:
		parts.append("env ssao%s ssil%s ssr%s sdfgi%s glow%s vfog%s fog%s bg%d" % [str(env.ssao_enabled), str(env.ssil_enabled),
			str(env.ssr_enabled), str(env.sdfgi_enabled), str(env.glow_enabled), str(env.volumetric_fog_enabled),
			str(env.fog_enabled), env.background_mode])
	var attributes := _scan_camera.attributes as CameraAttributesPractical
	if attributes != null:
		parts.append("dof far%s near%s" % [str(attributes.dof_blur_far_enabled), str(attributes.dof_blur_near_enabled)])
	var lights: Array = []
	for node: Node in get_tree().root.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light.is_visible_in_tree() and light.light_energy > 0.0:
			lights.append("%s%s" % [light.get_class().left(4), "+shadow" if light.shadow_enabled else ""])
	lights.sort()
	var counted := {}
	for kind: String in lights:
		counted[kind] = int(counted.get(kind, 0)) + 1
	parts.append("lights %s" % str(counted))
	var extras := {}
	for kind: String in ["Decal", "FogVolume", "ReflectionProbe", "VoxelGI", "LightmapGI", "GPUParticlesCollision3D", "GPUParticlesAttractor3D"]:
		var count := 0
		for node: Node in get_tree().root.find_children("*", kind, true, false):
			if (node as Node3D).is_visible_in_tree():
				count += 1
		if count > 0:
			extras[kind] = count
	parts.append("extras %s" % str(extras))
	return " / ".join(parts)


func _finish() -> void:
	var result := {"checks": _checks, "failures": _failures, "report": _report}
	var file := FileAccess.open(OUT + _arg("out", "duo_result") + ".json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(result, "\t"))
	var brief := result.duplicate(true)
	(brief.report as Dictionary).erase("recorder_events")
	(brief.report as Dictionary).erase("first_draws_in_match")
	print("FRESH_PC_DUO_TEST " + JSON.stringify(brief))
	get_tree().quit(0 if _failures.is_empty() else 1)
