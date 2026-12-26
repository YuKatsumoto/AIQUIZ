extends Node

## door_debris_bootstrap.gd が足す記録係。扉の破片が (1) ベルトの速さで手前へ流れ
## (2) 人に当たってはじかれ (3) 4 秒ほどで縮んで消え (4) のこぎりに触れると粉々になるかを数え、試合が終わったら 1 行で出す。

const Piece := preload("res://scripts/world/door_debris_piece.gd")
const SHOT_EVERY := 0.5
const MAX_SHOTS := 40

var shot_dir := ""
## true なら、のこぎりを斜め前から映す確認用のカメラで撮る（本番のカメラには、近づいたときしか映らない）。
var saw_cam := false
var _view: SubViewport = null
var _seen := {}
var _ride_error: Array[float] = []
var _hits := 0
## 落ち着いたはずの破片（2.5 秒以上）の、いちばん上を向いた面の傾き（度）・回転の速さ・いちばん低い角の床からの高さ。
var _tilt: Array[float] = []
var _spin: Array[float] = []
var _gap: Array[float] = []
var _max_count := 0
var _fell_back := 0
var _fell_side := 0
var _crossed_wall := 0
var _nudged := {}
var _time := 0.0
var _shot_clock := 0.0
var _shots := 0
var _last_scroll := 0.0
var _belt := 0.0
var _started := false
var _after := 0.0
var _reported := false
## のこぎりに砕かれた破片の年齢と、時間で縮み始めた破片の年齢・そのときののこぎりまでの距離（m）。
var _shredded: Array[float] = []
var _expired: Array[float] = []
var _to_saw: Array[float] = []
var _course: Node = null


func _physics_process(delta: float) -> void:
	var gs: QuizGameState = QuizManager.game_state
	if gs == null or _reported:
		return
	if not gs.game_state in [Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE]:
		if _started:
			_after += delta
			if _after >= 1.0:
				# 試合が終わって 1 秒：残っている破片（縮んで消える途中も含む）は 0 のはず。
				var left := get_tree().root.find_children("*", "RigidBody3D", true, false).filter(
					func(body: Node) -> bool: return body.get_script() == Piece)
				print("DOOR_DEBRIS_END state=%s left=%d" % [gs.game_state, left.size()])
				_report()
		return
	_started = true
	_time += delta
	_belt = lerpf(_belt, maxf(gs.world_scroll_z - _last_scroll, 0.0) / delta, 0.05)
	_last_scroll = gs.world_scroll_z
	if _course == null:
		_course = get_tree().root.find_child("DoorDebrisCourse", true, false)
		_course.connect(&"piece_shredded", _on_shredded)
	if saw_cam:
		if _view == null:
			_view = SubViewport.new()
			_view.size = Vector2i(960, 540)
			_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			_view.world_3d = get_viewport().find_world_3d()
			_view.add_child(Camera3D.new())
			add_child(_view)
		var eye := Vector3(-2.0, StageConstants.FLOOR_TOP_Y + 4.0, gs.saw.local_z + 8.5)
		(_view.get_child(0) as Camera3D).look_at_from_position(eye, Vector3(-0.5, StageConstants.FLOOR_TOP_Y + 0.3, gs.saw.local_z + 1.0))
	var pieces := get_tree().get_nodes_in_group(Piece.GROUP)
	var alive := {}
	for piece: Node in pieces:
		alive[piece.get_instance_id()] = true
	for id: int in _seen:
		var gone: Dictionary = _seen[id]
		if not alive.has(id) and not gone.has("done"):
			gone["done"] = true
			_expired.append(gone["age"])
			_to_saw.append(gone["behind"])
	_max_count = maxi(_max_count, pieces.size())
	var body := Vector3(gs.player_x, StageConstants.FLOOR_TOP_Y + 0.95 + gs.player_y, gs.player_local_z)
	var next_wall := gs.tuning.wall_start_z + gs.current_wall_index * gs.tuning.wall_spacing - gs.world_scroll_z
	for piece: RigidBody3D in pieces:
		var id := piece.get_instance_id()
		var p := piece.global_position
		var row: Dictionary = _seen.get_or_add(id, {"touch": false, "back": false, "side": false, "crossed": false, "v": Vector3.ZERO})
		var near := Vector2(p.x - body.x, p.z - body.z).length() < 1.05 and p.y < 0.8
		if gs.num_players >= 2 and gs.p2_alive:
			near = near or Vector2(p.x - gs.player2_x, p.z - gs.player2_local_z).length() < 1.05 and p.y < 0.8
		var age := float(piece.get("_age"))
		if age > 0.4 and near and not row["touch"] and (piece.linear_velocity - (row["v"] as Vector3)).length() > 0.8:
			row["touch"] = true
			_hits += 1
		row["v"] = piece.linear_velocity
		if not row["crossed"] and p.z > next_wall:
			row["crossed"] = true
			_crossed_wall += 1
		if not row.has("pass") and p.z < gs.saw.local_z:
			row["pass"] = "x=%.2f y=%.2f age=%.2f" % [p.x, p.y - StageConstants.FLOOR_TOP_Y, age]
		row["age"] = age
		row["behind"] = p.z - gs.saw.local_z
		if age > 2.5 and not near and p.y > StageConstants.FLOOR_TOP_Y and p.y < 0.2 and p.z > StageConstants.FLOOR_BACK_Z + 1.0:
			_ride_error.append(absf(piece.linear_velocity.z + _belt))
			var b := piece.global_basis
			var up := maxf(absf(b.x.y), maxf(absf(b.y.y), absf(b.z.y)))
			_tilt.append(rad_to_deg(acos(clampf(up, 0.0, 1.0))))
			_spin.append(piece.angular_velocity.length())
			var half: Vector3 = ((piece.get_child(0) as CollisionShape3D).shape as BoxShape3D).size * 0.5
			_gap.append(p.y - (absf(b.x.y) * half.x + absf(b.y.y) * half.y + absf(b.z.y) * half.z) - StageConstants.FLOOR_TOP_Y)
		if p.y < StageConstants.FLOOR_TOP_Y - 1.5 and not row["back"] and not row["side"]:
			if absf(p.x) > StageConstants.FLOOR_HALF_WIDTH:
				row["side"] = true
				_fell_side += 1
			else:
				row["back"] = true
				_fell_back += 1
				print("DOOR_DEBRIS_PASSED age=%.2f at=%s saw_z=%.2f state=%s visible=%s path=%s" % [age, p, gs.saw.local_z, gs.game_state, gs.is_saw_visible(), row.get("pass", "")])
	_shot_clock += delta
	if not pieces.is_empty() and _shot_clock >= SHOT_EVERY and _shots < MAX_SHOTS and not shot_dir.is_empty():
		_shot_clock = 0.0
		_shots += 1
		_save(_shots)


func _on_shredded(piece: RigidBody3D) -> void:
	_shredded.append(float(piece.get("_age")))
	if _seen.has(piece.get_instance_id()):
		_seen[piece.get_instance_id()]["done"] = true
	if _shredded.size() % 4 == 1 and _shots < MAX_SHOTS and not shot_dir.is_empty():
		_shots += 1
		var number := _shots
		await get_tree().create_timer(0.12).timeout
		_save(number, "shred")


func _save(number: int, label: String = "debris") -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(shot_dir)
	var image := (_view if _view != null else get_viewport()).get_texture().get_image()
	image.save_jpg(shot_dir.path_join("%s_%02d.jpg" % [label, number]), 0.85)


func _exit_tree() -> void:
	_report()


func _rank(values: Array[float], at: float) -> float:
	values.sort()
	return values[int((values.size() - 1) * at)] if not values.is_empty() else -1.0


func _report() -> void:
	if _reported or not _started:
		return
	_reported = true
	var median := _rank(_ride_error, 0.5)
	var p90 := _rank(_ride_error, 0.9)
	print("DOOR_DEBRIS pieces=%d max_at_once=%d belt=%.2f ride_error_median=%.3f p90=%.3f player_hits=%d fell_back=%d fell_side=%d crossed_next_wall=%d" % [
		_seen.size(), _max_count, _belt, median, p90, _hits, _fell_back, _fell_side, _crossed_wall])
	print("DOOR_DEBRIS_LIFE shredded=%d age p10=%.2f p50=%.2f p90=%.2f / expired=%d age min=%.2f p50=%.2f max=%.2f to_saw_m p10=%.1f p50=%.1f p90=%.1f" % [
		_shredded.size(), _rank(_shredded, 0.1), _rank(_shredded, 0.5), _rank(_shredded, 0.9),
		_expired.size(), _rank(_expired, 0.0), _rank(_expired, 0.5), _rank(_expired, 1.0), _rank(_to_saw, 0.1), _rank(_to_saw, 0.5), _rank(_to_saw, 0.9)])
	print("DOOR_DEBRIS_REST tilt_deg p50=%.1f p90=%.1f spin p50=%.2f p90=%.2f gap p10=%.3f p50=%.3f p90=%.3f engine=%s frame_ms=%.1f physics_ms=%.2f" % [
		_rank(_tilt, 0.5), _rank(_tilt, 0.9), _rank(_spin, 0.5), _rank(_spin, 0.9), _rank(_gap, 0.1), _rank(_gap, 0.5), _rank(_gap, 0.9),
		str(ProjectSettings.get_setting("physics/3d/physics_engine")), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
