extends Node

## 固まり記録。GameManager が起動時に子として作る。
## ・1 フレームが HITCH_MS を超えたら、そのとき何が起きていたか（場面・試合の状態・壁の番号・
##   描画の部品（パイプライン）を作った数・増えたノード数）を user://logs/hitches.log に 1 行ずつ書く。
##   提出先などほかの PC で止まったときに、何が原因だったかをあとから確かめるため（製品版でも書く）。
## ・試合中に描画の部品を作ったら、開発中の実行（デバッグビルド）では警告を出す。この PC ではすぐ作れても、
##   新しい PC ではそこで止まる。試合の準備（GameWorld._prepare_world_visuals_under_cover）で描いておくこと。
## ・試合中の FPS も同じファイルに残す。固まり（1 フレームが長い）ではなく、ずっと FPS が低い PC では
##   上の記録が 1 行も出ないため。FPS が目標を大きく下回る区間（"slow"）と、試合ごとのまとめ（"match"）を書く。
##   どちらにも、画質・3D の描画倍率・GPU 時間（ms）を付ける。

const PipelineWatch = preload("res://scripts/core/pipeline_watch.gd")

const HITCH_MS := 100.0
## 試合中の FPS をこの秒数ごとに見る。目標の SLOW_RATIO 未満なら "slow" を 1 行書く（SLOW_LOG_GAP_SEC に 1 回まで）。
const SLOW_WINDOW_SEC := 5.0
const SLOW_RATIO := 0.8
const SLOW_LOG_GAP_SEC := 30.0
const MAX_SLOW_LINES := 40
## 「遅い」と見る目標は多くても 60fps（144Hz の画面で 100fps の PC は遅いと書かない）。
const SLOW_TARGET_MAX_FPS := 60.0
## これより短い試合（すぐ抜けた・テスト）は、まとめを書かない。
const MATCH_SUMMARY_MIN_SEC := 10.0
const LOG_PATH := "user://logs/hitches.log"
const OLD_LOG_PATH := "user://logs/hitches.old.log"
const MAX_LOG_BYTES := 256 * 1024
const MAX_WARNINGS := 30
## 覆いが開いたあとの試合の状態（ここで部品を作ると、プレイ中に止まる）。
const MATCH_STATES: Array[String] = [
	"FLYOVER", "COUNTDOWN", "PLAYING", "CORRECT", "GOAL_RACE", "SUDDEN_DEATH", "GAME_OVER",
	"RESULT_CEREMONY", "CLEAR",
]

## 試合中に作った部品の数（止まりの元になる種類だけ）。テストが読む。
var match_stall_compiles := 0
## 試合中に部品を作ったときの記録（直近 MAX_WARNINGS 件）。テストが読む。
var match_compile_events: Array[Dictionary] = []

var _last_usec := 0
var _last_counts: Array[int] = []
var _last_nodes := 0
var _warnings := 0
var _session_written := false
## 遅い区間の見張り（SLOW_WINDOW_SEC ごと）。
var _window_frames := 0
var _window_ms := 0.0
var _window_worst_ms := 0.0
var _slow_next_usec := 0
var _slow_lines := 0
## いまの試合のまとめ。
var _match_frames := 0
var _match_ms := 0.0
var _match_over := {20: 0, 33: 0, 50: 0, 100: 0}
var _match_context := {}
## 記録の保存先。テストでは別のフォルダに変える。
var log_path := LOG_PATH
var old_log_path := OLD_LOG_PATH
## 調べるとき（計測の --trace_visuals）だけ：部品を作ったフレームで、初めて見えた物・見た目（材質・半透明）が
## 変わった物を記録に付ける。毎フレーム木全体を調べるので重い。
var trace_new_visuals := false:
	set(value):
		trace_new_visuals = value
		if value and not get_tree().node_added.is_connected(_on_node_added):
			get_tree().node_added.connect(_on_node_added)
		if value and not RenderingServer.frame_pre_draw.is_connected(_trace_before_draw):
			RenderingServer.frame_pre_draw.connect(_trace_before_draw)
var _visual_signatures := {}
## trace_new_visuals のとき、前のフレームから木に入った 3D の描画物・光・ビューポート。
var _added_visuals: Array[String] = []
var _added_history: Array = []
## trace_new_visuals のとき、いずれかのカメラに一度でも映った 3D の描画物（id）と、最近のフレームで初めて映った物。
## 描画の部品は「初めて描いた」ときに作るので、木に足した時ではなく、カメラに入った時を見る
## （ワイプの小窓のカメラが、試合のカメラからは見えない物を初めて映す場面など）。
var _seen_in_view := {}
var _first_seen_history: Array = []
## trace_new_visuals のとき、試合中に初めて描いた描き方（この PC では部品が残っていて止まらなくても、
## 新しい PC ではここで部品を作る）。{"state", "wall", "draw"} を古い順に。
var match_first_draws: Array[Dictionary] = []
const MATCH_FIRST_DRAWS_MAX := 400
## 同じく、初めて画面に出た 2D の物（CanvasItem）。
var _seen_canvas := {}
var _canvas_history: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# ほかのノードの処理がすべて終わったあとで測る。
	process_priority = 1 << 30
	_last_usec = Time.get_ticks_usec()
	_last_counts = PipelineWatch.counts()
	_last_nodes = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var dt_ms := float(now - _last_usec) / 1000.0
	_last_usec = now
	var counts := PipelineWatch.counts()
	var compiled := PipelineWatch.delta(_last_counts, counts)
	var stalls := PipelineWatch.delta(_last_counts, counts, true)
	_last_counts = counts
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var nodes_added := nodes - _last_nodes
	_last_nodes = nodes
	var context := _context()
	var changed_visuals: Array[String] = []
	if trace_new_visuals:
		changed_visuals = _changed_visuals()
	if bool(context.in_match) and not stalls.is_empty():
		_note_match_compile(stalls, context, changed_visuals)
	if trace_new_visuals:
		# 部品作りは足した数フレームあとに終わることがあるので、最近 8 フレームぶんを残す。
		_added_history.append(_added_visuals.duplicate())
		if _added_history.size() > 8:
			_added_history.pop_front()
		_added_visuals.clear()
	_track_frame_rate(dt_ms, context, now)
	if dt_ms > HITCH_MS:
		var entry := {
			"at": Time.get_datetime_string_from_system(false, true),
			"frame_ms": snappedf(dt_ms, 0.1),
			"pipelines": compiled,
			"nodes_added": nodes_added,
		}
		entry.merge(context)
		_write(entry)


## 「遅い」と見るときの目標の FPS：画面のリフレッシュレートと FPS上限の小さいほう（多くても SLOW_TARGET_MAX_FPS）。
static func slow_target_fps(refresh_hz: float, max_fps: int) -> float:
	var target := refresh_hz if refresh_hz > 0.0 else SLOW_TARGET_MAX_FPS
	if max_fps > 0:
		target = minf(target, float(max_fps))
	return minf(target, SLOW_TARGET_MAX_FPS)


## 試合中のフレームを数える。ウィンドウが裏にある間は数えない（描画が止まる・遅くなるのはゲームのせいではない）。
func _track_frame_rate(dt_ms: float, context: Dictionary, now_usec: int) -> void:
	var counting := bool(context.in_match) and bool(context.focused)
	if not counting:
		_window_frames = 0
		_window_ms = 0.0
		_window_worst_ms = 0.0
		if not bool(context.in_match):
			_finish_match_summary()
		return
	if _match_frames == 0:
		_match_context = context.duplicate()
	_match_frames += 1
	_match_ms += dt_ms
	for threshold: int in _match_over:
		if dt_ms > float(threshold):
			_match_over[threshold] = int(_match_over[threshold]) + 1
	_window_frames += 1
	_window_ms += dt_ms
	_window_worst_ms = maxf(_window_worst_ms, dt_ms)
	if _window_ms < SLOW_WINDOW_SEC * 1000.0:
		return
	var fps := float(_window_frames) * 1000.0 / _window_ms
	var worst := _window_worst_ms
	_window_frames = 0
	_window_ms = 0.0
	_window_worst_ms = 0.0
	var target := slow_target_fps(DisplayServer.screen_get_refresh_rate(), Engine.max_fps)
	if fps >= target * SLOW_RATIO or now_usec < _slow_next_usec or _slow_lines >= MAX_SLOW_LINES:
		return
	_slow_next_usec = now_usec + int(SLOW_LOG_GAP_SEC * 1000000.0)
	_slow_lines += 1
	var entry := {
		"at": Time.get_datetime_string_from_system(false, true),
		"slow": true,
		"fps": snappedf(fps, 0.1),
		"target_fps": snappedf(target, 0.1),
		"worst_ms": snappedf(worst, 0.1),
		"render": _render_report(),
	}
	entry.merge(context)
	_write(entry)


## 試合が終わった（試合の場面を出た）ときに、その試合の FPS のまとめを 1 行書く。
func _finish_match_summary() -> void:
	if _match_frames == 0:
		return
	var frames := _match_frames
	var total_ms := _match_ms
	var over := _match_over.duplicate()
	var context := _match_context
	_match_frames = 0
	_match_ms = 0.0
	_match_over = {20: 0, 33: 0, 50: 0, 100: 0}
	_match_context = {}
	if total_ms < MATCH_SUMMARY_MIN_SEC * 1000.0:
		return
	var entry := {
		"at": Time.get_datetime_string_from_system(false, true),
		"match": true,
		"seconds": snappedf(total_ms / 1000.0, 0.1),
		"avg_fps": snappedf(float(frames) * 1000.0 / total_ms, 0.1),
		"frames": frames,
		"frames_over_ms": over,
		"render": _render_report(),
		"players": context.get("players", 0),
		"mode": context.get("mode", ""),
	}
	_write(entry)


## いまの画質と、試合の画面の 3D の描画倍率・GPU 時間（GraphicsQuality が測っている値）。
func _render_report() -> Dictionary:
	var report: Dictionary = GraphicsQuality.adaptive_report(get_tree().root)
	report["quality"] = GameManager.graphics_quality
	report["max_fps"] = Engine.max_fps
	return report


func _context() -> Dictionary:
	var scene := get_tree().current_scene
	var scene_name := String(scene.name) if scene != null else ""
	var transition := SceneTransition.is_transitioning() if SceneTransition.has_method("is_transitioning") else false
	var gs: QuizGameState = QuizManager.game_state if QuizManager != null else null
	var state := String(gs.game_state) if gs != null else ""
	# 本物の始まり方（覆いの下の準備）を通った試合だけを見る。準備を飛ばして試合の途中から始めるテストは見ない。
	var prepared: bool = scene != null and scene.get("_world_visual_prepared") == true
	var in_match := scene_name == "GameWorld" and prepared and not transition and state in MATCH_STATES
	return {
		"scene": scene_name,
		"state": state,
		"wall": gs.current_wall_index if gs != null else -1,
		"players": gs.num_players if gs != null else 0,
		"mode": String(gs.mode) if gs != null else "",
		"in_match": in_match,
		"transition": transition,
		"loading": GameManager.startup_loading,
		"paused": get_tree().paused,
		"focused": DisplayServer.window_is_focused(),
	}


func _note_match_compile(stalls: Dictionary, context: Dictionary, changed_visuals: Array[String] = []) -> void:
	var count := 0
	for kind: String in stalls:
		count += int(stalls[kind])
	match_stall_compiles += count
	var event := {"pipelines": stalls, "state": context.state, "wall": context.wall, "mode": context.mode}
	if not changed_visuals.is_empty():
		event["new_visuals"] = changed_visuals.slice(0, 16)
	if trace_new_visuals:
		event["cameras"] = _active_cameras()
		var recent: Array[String] = []
		for frame_added: Array in _added_history:
			for item in frame_added:
				recent.append("(prev) " + str(item))
		recent.append_array(_added_visuals)
		if not recent.is_empty():
			event["added"] = recent.slice(maxi(0, recent.size() - 16), recent.size())
		# 作った数は次のフレームで分かるので、1 つ前のフレームまでに初めて映った物が元。
		var first_seen: Array[String] = []
		for frame_seen: Array in _first_seen_history:
			for item in frame_seen:
				first_seen.append(str(item))
		if not first_seen.is_empty():
			event["first_seen"] = first_seen.slice(maxi(0, first_seen.size() - 40), first_seen.size())
		var canvas_seen: Array[String] = []
		for frame_canvas: Array in _canvas_history:
			for item in frame_canvas:
				canvas_seen.append(str(item))
		if stalls.has("canvas") and not canvas_seen.is_empty():
			event["canvas_first_seen"] = canvas_seen.slice(maxi(0, canvas_seen.size() - 60), canvas_seen.size())
		var gs: QuizGameState = QuizManager.game_state if QuizManager != null else null
		if gs != null and gs.result_presentation_active:
			event["result_elapsed"] = snappedf(gs.result_ceremony_elapsed, 0.01)
	match_compile_events.append(event)
	if match_compile_events.size() > MAX_WARNINGS:
		match_compile_events.pop_front()
	if OS.is_debug_build() and _warnings < MAX_WARNINGS:
		_warnings += 1
		push_warning(
			"[HitchRecorder] 試合中に描画の部品（パイプライン）を作りました。新しい PC ではここで止まります。"
			+ " 試合の準備（GameWorld._prepare_world_visuals_under_cover）で描いておいてください: %s"
			% JSON.stringify(event)
		)


func _on_node_added(node: Node) -> void:
	if _added_visuals.size() >= 64:
		return
	if node is VisualInstance3D:
		_added_visuals.append("%s %s%s" % [_visual_signature(node as VisualInstance3D), str(node.get_path()).trim_prefix("/root/"),
			"" if (node as VisualInstance3D).visible else " (hidden)"])
	elif node is SubViewport or node is WorldEnvironment:
		_added_visuals.append("%s %s" % [node.get_class(), str(node.get_path()).trim_prefix("/root/")])


## いま描いているカメラ（各ビューポートの current）と、その環境で使っている機能。
func _active_cameras() -> Array[String]:
	var out: Array[String] = []
	for node: Node in get_tree().root.find_children("*", "Camera3D", true, false):
		var camera := node as Camera3D
		if not camera.current or not camera.is_inside_tree():
			continue
		var viewport := camera.get_viewport()
		if viewport is SubViewport and (viewport as SubViewport).render_target_update_mode == SubViewport.UPDATE_DISABLED:
			continue
		var env := camera.environment if camera.environment != null else (camera.get_world_3d().environment if camera.get_world_3d() != null else null)
		var features := ""
		if env != null:
			features = "fog%d vfog%d glow%d ssao%d ssr%d ssil%d sdfgi%d" % [
				int(env.fog_enabled), int(env.volumetric_fog_enabled), int(env.glow_enabled), int(env.ssao_enabled),
				int(env.ssr_enabled), int(env.ssil_enabled), int(env.sdfgi_enabled),
			]
		out.append("%s msaa%d %s" % [str(camera.get_path()).trim_prefix("/root/"), viewport.msaa_3d, features])
	return out


## 描いているカメラ（各ビューポートの current。止まっている SubViewport は除く）。
func _drawing_cameras() -> Array[Camera3D]:
	var out: Array[Camera3D] = []
	for node: Node in get_tree().root.find_children("*", "Camera3D", true, false):
		var camera := node as Camera3D
		if not camera.current or not camera.is_inside_tree():
			continue
		var viewport := camera.get_viewport()
		if viewport is SubViewport:
			var mode := (viewport as SubViewport).render_target_update_mode
			if mode == SubViewport.UPDATE_DISABLED:
				continue
			var holder := viewport.get_parent()
			if mode in [SubViewport.UPDATE_WHEN_VISIBLE, SubViewport.UPDATE_WHEN_PARENT_VISIBLE] \
					and holder is CanvasItem and not (holder as CanvasItem).is_visible_in_tree():
				continue
		out.append(camera)
	return out


## 描く直前（そのフレームの _process がすべて終わったあと）に、初めて映る物を控える。
func _trace_before_draw() -> void:
	if not trace_new_visuals or not is_inside_tree():
		return
	var fresh := _newly_in_view()
	_first_seen_history.append(fresh)
	if _first_seen_history.size() > 4:
		_first_seen_history.pop_front()
	if not fresh.is_empty() and match_first_draws.size() < MATCH_FIRST_DRAWS_MAX:
		var context := _context()
		if bool(context.in_match):
			for line: String in fresh:
				match_first_draws.append({"state": context.state, "wall": context.wall, "draw": line})
	_canvas_history.append(_newly_shown_canvas())
	if _canvas_history.size() > 4:
		_canvas_history.pop_front()


## このフレームで、あるカメラが初めて描く「描き方」（trace_new_visuals のときだけ）。
## 描画の部品は、シェーダー・頂点の形式・裏表・描く先（ビューポート）の組み合わせごとに作るので、物ではなく
## その組み合わせで数える：同じ材質の物が何十個あっても 1 行、材質を差し替えた・重ねた・左右を反転した
## ときは新しい 1 行になる。行の最後は、その描き方で最初に映った物。
func _newly_in_view() -> Array[String]:
	var views: Array[Dictionary] = []
	for camera: Camera3D in _drawing_cameras():
		# 描く先の形式（MSAA）が同じビューポートは同じ部品で描けるので、形式ごとに 1 回だけ数える。
		views.append({"frustum": camera.get_frustum(), "mask": camera.cull_mask, "world": camera.get_world_3d(),
			"name": String(camera.name), "target": "msaa%d" % camera.get_viewport().msaa_3d,
			"eye": camera.global_position})
	var fresh: Array[String] = []
	if views.is_empty():
		return fresh
	_shader_key_cache.clear()
	# 影を落とす光：影は、カメラに映っていない物も、光の範囲にあれば影用の部品で描く。
	var shadow_lights: Array[Dictionary] = []
	for node: Node in get_tree().root.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if not light.is_visible_in_tree() or not light.shadow_enabled or light.light_energy <= 0.0:
			continue
		var reach := 0.0
		if light is DirectionalLight3D:
			reach = (light as DirectionalLight3D).directional_shadow_max_distance
		elif light is OmniLight3D:
			reach = (light as OmniLight3D).omni_range
		elif light is SpotLight3D:
			reach = (light as SpotLight3D).spot_range
		shadow_lights.append({"kind": _visual_signature(light), "directional": light is DirectionalLight3D,
			"at": light.global_position, "reach": reach, "mask": light.shadow_caster_mask,
			"world": light.get_world_3d()})
	for node: Node in get_tree().root.find_children("*", "GeometryInstance3D", true, false):
		var geometry := node as GeometryInstance3D
		if not geometry.is_visible_in_tree():
			continue
		# 出していない粒子は何も描かない。出し始めたときに数える。
		if geometry is GPUParticles3D and not (geometry as GPUParticles3D).emitting:
			continue
		if geometry is CPUParticles3D and not (geometry as CPUParticles3D).emitting:
			continue
		var box: AABB = geometry.global_transform * geometry.get_aabb()
		var keys: Array[String] = []
		for view: Dictionary in views:
			if (geometry.layers & int(view.mask)) == 0 or geometry.get_world_3d() != view.world:
				continue
			if not _box_in_frustum(box, view.frustum):
				continue
			# 表示する距離が決まっている物（観客など）は、その距離に入るまで描かれない。
			if not _in_visibility_range(geometry, box, view.eye):
				continue
			if keys.is_empty():
				keys = _draw_keys(geometry)
			for key: String in keys:
				var seen_key := "%s@%s" % [key, view.target]
				if _seen_in_view.has(seen_key):
					continue
				_seen_in_view[seen_key] = true
				fresh.append("<%s> %s ← %s" % [view.name, key, str(geometry.get_path()).trim_prefix("/root/")])
		if geometry.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var center := box.get_center()
		var radius := box.size.length() * 0.5
		for light: Dictionary in shadow_lights:
			if (geometry.layers & int(light.mask)) == 0 or geometry.get_world_3d() != light.world:
				continue
			var in_reach := false
			if bool(light.directional):
				# 太陽の影は、カメラから影の届く距離までの物を描く。
				for view: Dictionary in views:
					if view.world == light.world and center.distance_to(view.eye) <= float(light.reach) + radius:
						in_reach = true
						break
			else:
				in_reach = center.distance_to(light.at) <= float(light.reach) + radius
			if not in_reach:
				continue
			if keys.is_empty():
				keys = _draw_keys(geometry)
			for key: String in keys:
				var seen_key := "shadow %s %s" % [light.kind, key]
				if _seen_in_view.has(seen_key):
					continue
				_seen_in_view[seen_key] = true
				fresh.append("<影 %s> %s ← %s" % [light.kind, key, str(geometry.get_path()).trim_prefix("/root/")])
	return fresh


static func _in_visibility_range(geometry: GeometryInstance3D, box: AABB, eye: Vector3) -> bool:
	if geometry.visibility_range_end <= 0.0 and geometry.visibility_range_begin <= 0.0:
		return true
	var distance := box.get_center().distance_to(eye)
	if geometry.visibility_range_end > 0.0 \
			and distance > geometry.visibility_range_end + geometry.visibility_range_end_margin:
		return false
	return distance >= geometry.visibility_range_begin - geometry.visibility_range_begin_margin


static func _box_in_frustum(box: AABB, frustum: Array[Plane]) -> bool:
	# get_frustum の面は外向き。箱のいちばん内側の角が面の外なら、箱ごと外。
	for plane: Plane in frustum:
		if plane.is_point_over(box.get_support(-plane.normal)):
			return false
	return true


## この物の描き方（面ごと）。部品を分ける条件を並べる：シェーダー、頂点の形式、左右反転、骨つき、影、重ねる材質。
func _draw_keys(geometry: GeometryInstance3D) -> Array[String]:
	var common := "cs%d" % geometry.cast_shadow
	if geometry.global_transform.basis.determinant() < 0.0:
		common += " mirrored"
	# 物ごとの半透明は、不透明の材質でも半透明の順番で描かせる（別の部品になる）。
	if geometry.transparency > 0.0:
		common += " faded"
	if geometry.material_overlay != null:
		common += " overlay[%s]" % _shader_key(geometry.material_overlay)
	var keys: Array[String] = []
	if geometry is MeshInstance3D:
		var mesh_instance := geometry as MeshInstance3D
		if mesh_instance.mesh == null:
			return keys
		if mesh_instance.skin != null or mesh_instance.get_node_or_null(mesh_instance.skeleton) is Skeleton3D:
			common += " skinned"
		if mesh_instance.get_blend_shape_count() > 0:
			common += " blend"
		for surface: int in range(mesh_instance.mesh.get_surface_count()):
			keys.append("%s %s %s" % [_shader_key(mesh_instance.get_active_material(surface)),
				_mesh_format_key(mesh_instance.mesh, surface), common])
	elif geometry is GPUParticles3D:
		var particles := geometry as GPUParticles3D
		for pass_index: int in range(particles.draw_passes):
			var pass_mesh := particles.get_draw_pass_mesh(pass_index)
			if pass_mesh == null:
				continue
			for surface: int in range(pass_mesh.get_surface_count()):
				var material: Material = particles.material_override
				if material == null:
					material = pass_mesh.surface_get_material(surface)
				keys.append("particles%s %s %s %s" % [" trail" if particles.trail_enabled else "", _shader_key(material),
					_mesh_format_key(pass_mesh, surface), common])
	else:
		keys.append("%s %s" % [_visual_signature(geometry), common])
	return keys


## StandardMaterial3D のシェーダーを分ける設定（色や数値は入らない）。この組み合わせが同じ材質は、同じシェーダーを使い回す。
const STANDARD_SHADER_SETTINGS: Array[StringName] = [
	&"transparency", &"shading_mode", &"cull_mode", &"blend_mode", &"depth_draw_mode", &"depth_test", &"no_depth_test",
	&"stencil_mode", &"stencil_flags", &"stencil_compare", &"billboard_mode", &"billboard_keep_scale",
	&"emission_enabled", &"emission_operator", &"emission_on_uv2", &"normal_enabled", &"rim_enabled",
	&"clearcoat_enabled", &"anisotropy_enabled", &"ao_enabled", &"ao_on_uv2", &"heightmap_enabled",
	&"subsurf_scatter_enabled", &"backlight_enabled", &"refraction_enabled", &"detail_enabled",
	&"vertex_color_use_as_albedo", &"vertex_color_is_srgb", &"albedo_texture_force_srgb", &"albedo_texture_msdf",
	&"disable_fog", &"disable_ambient_light", &"disable_receive_shadows", &"fixed_size", &"use_point_size",
	&"use_particle_trails", &"grow", &"proximity_fade_enabled", &"distance_fade_mode", &"uv1_triplanar",
	&"uv2_triplanar", &"uv1_world_triplanar", &"texture_filter", &"texture_repeat", &"diffuse_mode", &"specular_mode",
	&"alpha_antialiasing_mode", &"shadow_to_opacity",
]
var _shader_key_cache := {}


## 材質のシェーダー。# のあとが同じなら同じシェーダーなので、同じ部品で描ける。
func _shader_key(material: Material) -> String:
	if material == null:
		return "none"
	var id := material.get_instance_id()
	if _shader_key_cache.has(id):
		return _shader_key_cache[id]
	var text := ""
	if material is BaseMaterial3D:
		var base := material as BaseMaterial3D
		var settings: Array = []
		for setting: StringName in STANDARD_SHADER_SETTINGS:
			settings.append(base.get(setting))
		text = "std#%04x(t%d sh%d cull%d em%d dd%d dt%d st%d bb%d)" % [
			hash(settings) & 0xffff, base.transparency, base.shading_mode, base.cull_mode,
			int(base.emission_enabled), base.depth_draw_mode, int(base.no_depth_test) + 2 * int(base.depth_test),
			base.stencil_mode, base.billboard_mode,
		]
	elif material is ShaderMaterial:
		var shader := (material as ShaderMaterial).shader
		text = "shader(%s)" % (shader.resource_path.get_file() if shader != null and not shader.resource_path.is_empty()
			else "inline#%04x" % ((hash(shader.code) & 0xffff) if shader != null else 0))
	else:
		text = material.get_class()
	if material.next_pass != null:
		text += "+next[%s]" % _shader_key(material.next_pass)
	_shader_key_cache[id] = text
	return text


static func _mesh_format_key(mesh: Mesh, surface: int) -> String:
	if mesh is ArrayMesh:
		return "fmt%x" % ((mesh as ArrayMesh).surface_get_format(surface) & 0x7ffffff)
	return mesh.get_class()


## このフレームで初めて画面に出た 2D の物（trace_new_visuals のときだけ）。
func _newly_shown_canvas() -> Array[String]:
	var fresh: Array[String] = []
	for node: Node in get_tree().root.find_children("*", "CanvasItem", true, false):
		var item := node as CanvasItem
		var id := item.get_instance_id()
		# 透明（不透明度 0）の物は描かれない。見えるようになったときに数える。
		if _seen_canvas.has(id) or not item.is_visible_in_tree() or not _canvas_item_opaque_enough(item):
			continue
		_seen_canvas[id] = true
		var viewport := item.get_viewport()
		var script := item.get_script() as Script
		fresh.append("%s%s%s <%s> %s" % [item.get_class(),
			" script[%s]" % script.resource_path.get_file() if script != null else "",
			" mat[%s]" % _material_signature(item.material) if item.material != null else "",
			viewport.name if viewport != null else "", str(item.get_path()).trim_prefix("/root/")])
	return fresh


static func _canvas_item_opaque_enough(item: CanvasItem) -> bool:
	if item.self_modulate.a < 0.004:
		return false
	var node: Node = item
	while node is CanvasItem:
		if (node as CanvasItem).modulate.a < 0.004:
			return false
		node = node.get_parent()
	return true


## 前のフレームから、初めて見えた物と見た目の変わった物（trace_new_visuals のときだけ）。
func _changed_visuals() -> Array[String]:
	var current := {}
	var changed: Array[String] = []
	for node: Node in get_tree().root.find_children("*", "VisualInstance3D", true, false):
		var visual := node as VisualInstance3D
		if not visual.is_visible_in_tree():
			continue
		var signature := _visual_signature(visual)
		current[visual.get_instance_id()] = signature
		if _visual_signatures.get(visual.get_instance_id(), "") != signature:
			changed.append("%s %s" % [signature, str(visual.get_path()).trim_prefix("/root/")])
	for node: Node in get_tree().root.find_children("*", "CanvasItem", true, false):
		var item := node as CanvasItem
		if item.material == null or not item.is_visible_in_tree():
			continue
		var signature := "Canvas %s" % _material_signature(item.material)
		current[item.get_instance_id()] = signature
		if _visual_signatures.get(item.get_instance_id(), "") != signature:
			changed.append("%s %s" % [signature, str(item.get_path()).trim_prefix("/root/")])
	_visual_signatures = current
	return changed


func _visual_signature(visual: VisualInstance3D) -> String:
	if visual is Light3D:
		var light := visual as Light3D
		var mode := ""
		if light is OmniLight3D:
			mode = " omni%d" % (light as OmniLight3D).omni_shadow_mode
		elif light is DirectionalLight3D:
			mode = " dir%d" % (light as DirectionalLight3D).directional_shadow_mode
		return "%s[shadow%d%s proj%d]" % [light.get_class(), int(light.shadow_enabled), mode, int(light.light_projector != null)]
	if visual is Label3D:
		var label := visual as Label3D
		return "Label3D[ac%d sh%d ds%d ndt%d fs%d bb%d out%d a%d rp%d tr%.2f]" % [
			label.alpha_cut, int(label.shaded), int(label.double_sided), int(label.no_depth_test), int(label.fixed_size),
			label.billboard, int(label.outline_size > 0), int(label.modulate.a < 0.999), label.render_priority, label.transparency,
		]
	if not visual is GeometryInstance3D:
		return visual.get_class()
	var geometry := visual as GeometryInstance3D
	var material: Material = geometry.material_override
	if material == null and geometry is MeshInstance3D and (geometry as MeshInstance3D).mesh != null 			and (geometry as MeshInstance3D).mesh.get_surface_count() > 0:
		material = (geometry as MeshInstance3D).get_active_material(0)
	if material == null and geometry is GPUParticles3D and (geometry as GPUParticles3D).draw_pass_1 != null 			and (geometry as GPUParticles3D).draw_pass_1.get_surface_count() > 0:
		material = (geometry as GPUParticles3D).draw_pass_1.surface_get_material(0)
	var material_id := material.get_instance_id() if material != null else 0
	var mesh_id := (geometry as MeshInstance3D).mesh.get_instance_id() if geometry is MeshInstance3D and (geometry as MeshInstance3D).mesh != null else 0
	return "%s[%s tr%.2f cs%d m%d g%d]" % [geometry.get_class(), _material_signature(material), geometry.transparency, geometry.cast_shadow, material_id % 100000, mesh_id % 100000]


static func _material_signature(material: Material) -> String:
	if material is StandardMaterial3D or material is ORMMaterial3D:
		var base := material as BaseMaterial3D
		return "std t%d sh%d cull%d em%d bl%d dd%d" % [
			base.transparency, base.shading_mode, base.cull_mode, int(base.emission_enabled), base.blend_mode, base.depth_draw_mode,
		]
	if material is ShaderMaterial:
		var shader := (material as ShaderMaterial).shader
		return "shader %s" % (shader.resource_path.get_file() if shader != null and not shader.resource_path.is_empty() else "inline")
	if material is ParticleProcessMaterial:
		return "particles"
	return material.get_class() if material != null else "none"


func _write(entry: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(log_path.get_base_dir()))
	if FileAccess.file_exists(log_path):
		var size_file := FileAccess.open(log_path, FileAccess.READ)
		if size_file != null and size_file.get_length() > MAX_LOG_BYTES:
			size_file.close()
			if FileAccess.file_exists(old_log_path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(old_log_path))
			DirAccess.rename_absolute(ProjectSettings.globalize_path(log_path), ProjectSettings.globalize_path(old_log_path))
		elif size_file != null:
			size_file.close()
	var file: FileAccess
	if FileAccess.file_exists(log_path):
		file = FileAccess.open(log_path, FileAccess.READ_WRITE)
		if file != null:
			file.seek_end()
	else:
		file = FileAccess.open(log_path, FileAccess.WRITE)
	if file == null:
		return
	if not _session_written:
		_session_written = true
		file.store_line(JSON.stringify({
			"session": Time.get_datetime_string_from_system(false, true),
			"game": ProjectSettings.get_setting("application/config/name", ""),
			"version": ProjectSettings.get_setting("application/config/version", ""),
			"gpu": RenderingServer.get_video_adapter_name(),
			"gpu_api": RenderingServer.get_video_adapter_api_version(),
			# RenderingDevice.DeviceType：1 = 内蔵 GPU、2 = 外付け GPU。
			"gpu_type": RenderingServer.get_video_adapter_type(),
			"cpu": OS.get_processor_name(),
			"quality": GameManager.graphics_quality,
			"quality_chosen": GameManager.graphics_quality_chosen,
			"window": str(DisplayServer.window_get_size()),
			"refresh_hz": snappedf(DisplayServer.screen_get_refresh_rate(), 0.1),
			"max_fps": Engine.max_fps,
		}))
	file.store_line(JSON.stringify(entry))
	file.close()
