extends Node

## ママチャリ（シークレットの乗り物）に乗った姿を、本番の試合の画面で確かめる。
##   乗る → コンベアの速さで車輪とクランクが回る → 足がペダル・手がグリップに付いたまま
##   → 横へ動くと、逆へ切ってから車体が倒れて向きが変わる → 前へ押すと立ちこぎ、やめると空走
##   → 跳ぶと前輪が上がり、着地で沈む → 止まると左足をつく → 動き出すと立ちこぎでこぎ出す
##   → 後ろへは足で蹴って下がる → 壁にぶつかると凹んで、のけぞる（3回ぶん積み重なる）
##   → 切り返しすぎると滑って倒れる（位置は変わらない） → ジャンプのキーでベル
##   → エモートなどでは降りる → リプレイでも乗る → 次の試合で新品に戻る → 脱落で投げ出され、自転車が転がる
## 解放の記録とスキンの保存先はテスト用に差し替え、終わったら元に戻す。ウィンドウありで流す：
##   Godot --path . --resolution 1280x720 --script tests/mamachari_ride_bootstrap.gd --fixed-fps 60
## 撮った画像は artifacts/mamachari_ride/。
##
## 本番の res://scenes/game_world.tscn を tests/hp_unit.gd の fixture(1, ENDLESS) で PLAYING のまま組み、
## _replay_mode=true で状態を止める（endless_horizon_runtime.gd と同じ組み方）。状態はテストが手で動かす。

const OUT := "res://artifacts/mamachari_ride/"
const SIZE := Vector2i(1280, 720)
const UNLOCKS := "user://mamachari_ride_unlocks.json"
const SKINS := "user://mamachari_ride_skins.json"
const SETTINGS := "user://mamachari_ride_settings.json"

var _failures: Array[String] = []
var _saved := {}
var gs: QuizGameState
var world: Node
var player: PlayerController


func _ready() -> void:
	call_deferred("run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error(message)


func run() -> void:
	# ママチャリは廃止中（RideData.retired）。このテストのあいだだけ戻して、作ったものが動くことを確かめる。
	RideData.retired = []
	get_tree().root.size = SIZE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	AudioServer.set_bus_mute(0, true)
	_saved = {"settings": GameManager.settings_path, "unlocks": UnlockStore.path, "skins": PlayerSkinStore.path,
		"state": QuizManager.game_state, "analytics": QuizManager.player_analytics}
	GameManager.settings_path = SETTINGS
	UnlockStore.path = UNLOCKS
	PlayerSkinStore.path = SKINS
	UnlockStore.reset_memory()
	PlayerSkinStore.reset_memory()
	QuizManager.player_analytics = null

	var helper: Node = load("res://tests/hp_unit.gd").new()
	gs = helper.fixture(1, Constants.MODE_ENDLESS)
	gs.current_index = 3
	gs.current_wall_index = 3
	gs.load_current_quiz()
	gs.skip_start_helicopter_arrival = true
	QuizManager.game_state = gs
	world = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	world.set("_replay_mode", true)
	player = world.get_node("Player") as PlayerController
	player.prepare_for_loading(gs)
	gs.game_state = Constants.STATE_FLYOVER
	gs.flyover_total_walls = 25
	await _frames(90)
	gs.game_state = Constants.STATE_PLAYING
	gs.world_scroll_z = 100.0
	gs.player_z = 100.0
	gs.player_x = 0.0
	gs.player_y = 0.0
	gs.player_vel_y = 0.0
	await _frames(30)

	# 乗り物なし：自転車は作られない
	_check(_rig() == null, "no ride selected: no bike is created")
	await _shot("0_on_foot")

	# 未解放のままでは選べない
	PlayerSkinStore.set_ride(1, RideData.RIDE_MAMACHARI)
	PlayerSkinStore.apply_to_state(gs)
	_check(gs.p1_ride == RideData.RIDE_NONE, "a locked ride cannot be selected")

	# 解放して乗る
	UnlockStore.unlock(UnlockStore.MAMACHARI)
	PlayerSkinStore.set_ride(1, RideData.RIDE_MAMACHARI)
	PlayerSkinStore.apply_to_state(gs)
	_check(gs.p1_ride == RideData.RIDE_MAMACHARI, "the unlocked ride is selected")
	await _frames(20)
	var rig := _rig()
	_check(rig != null and rig.visible, "the bike appears when the ride is selected")
	if rig == null:
		_finish()
		return
	_check(is_equal_approx(rig.global_position.y, player.global_position.y + PlayerController.BASE_Y), "the bike stands on the floor")

	# コンベアの速さで車輪とクランクが回る
	var wheel_before := rig.wheel_angle
	var crank_before := rig.crank_angle
	await _frames(12)
	var wheel_turn := wrapf(rig.wheel_angle - wheel_before, 0.0, TAU)
	var crank_turn := wrapf(rig.crank_angle - crank_before, 0.0, TAU)
	var expected := gs._active_wall_speed * (12.0 / 60.0) / MamachariRig.WHEEL_RADIUS
	_check(absf(wheel_turn - expected) < 0.1 * expected + 0.02, "wheels roll at the conveyor speed (%.3f vs %.3f rad)" % [wheel_turn, expected])
	_check(absf(crank_turn - wheel_turn / MamachariRig.GEAR_RATIO) < 0.02, "the crank turns at the gear ratio")
	_check(rig.stand < 0.01, "the stand stays up while riding")
	var ride := _ride()
	_check(ride != null and ride.standing < 0.01 and ride.foot_down < 0.01, "plain riding is seated pedalling")

	# 1回転のあいだ、足はペダルに・手はグリップに付いたまま
	var worst_foot := 0.0
	var worst_hand := 0.0
	var knee_low := INF
	var knee_high := -INF
	for i: int in range(150):
		await get_tree().process_frame
		for prefix: String in ["l_", "r_"]:
			var right := prefix == "l_"
			var side := -1.0 if right else 1.0
			var ankle := player.p1_parts[prefix + "ankle"] as Node3D
			var pedal := player.to_global(rig.pedal_position(right))
			var want_ankle := pedal + Vector3(side * MamachariRider.FOOT_SIDE - (pedal.x - rig.global_position.x), 0.0, 0.0) + _ankle_offset(MamachariRider.FOOT_PITCH_SEATED)
			worst_foot = maxf(worst_foot, ankle.global_position.distance_to(want_ankle))
			var wrist := player.p1_parts[prefix + "wrist"] as Node3D
			var grip := player.to_global(rig.grip_position(right))
			worst_hand = maxf(worst_hand, absf(wrist.global_position.distance_to(grip) - _wrist_offset(rig)))
			var knee := player.p1_parts[prefix + "knee"] as Node3D
			knee_low = minf(knee_low, knee.global_position.y)
			knee_high = maxf(knee_high, knee.global_position.y)
	# こぐたびに車体が 1 度ほど左右へ振れるので、まっすぐ立った車体で測った位置から少しずれる。
	_check(worst_foot < 0.035, "feet stay on the pedals through a full turn (worst %.3f m)" % worst_foot)
	_check(worst_hand < 0.02, "hands stay on the grips (worst %.3f m)" % worst_hand)
	_check(knee_high - knee_low > 0.2, "the knees move up and down while pedalling")
	var pelvis := player.p1_parts["pelvis"] as Node3D
	var seat := player.to_global(rig.seat_position())
	_check(absf(pelvis.global_position.y - seat.y - MamachariRider.HIP_ABOVE_SEAT) < 0.01, "the hips sit on the saddle")
	await _shot("1_riding")

	# 横へ動く：まず逆へ切ってから車体が倒れ、進む向きへ向く（+X = 乗り手の左）
	var counter := 0.0
	var roll_left := 0.0
	var steer_left := 0.0
	var steer_before := rig.steer
	for i: int in range(30):
		gs.player_x += 7.6 / 60.0
		await get_tree().process_frame
		if i < 8:
			counter = minf(counter, rig.steer - steer_before)
		roll_left = minf(roll_left, rig.rotation.z)
		steer_left = maxf(steer_left, rig.steer)
		if i == 2:
			await _shot_from("2a_countersteer", Vector3(0.0, 1.6, 3.6), Vector3(0.0, -0.2, 0.3))
			await get_tree().process_frame
		if i == 10:
			await _shot("2_turn_in_left")
			await _shot_from("2b_turn_in_left_front", Vector3(-0.6, 0.5, 4.4), Vector3(0.0, -0.3, 0.0))
			await get_tree().process_frame
	_check(counter < -deg_to_rad(1.0), "the bars first flick right before a left turn (%.1f deg)" % rad_to_deg(counter))
	_check(roll_left < -deg_to_rad(15.0), "the bike leans into the turn (%.1f deg)" % rad_to_deg(roll_left))
	_check(steer_left > deg_to_rad(4.0), "then the bars steer left (%.1f deg)" % rad_to_deg(steer_left))
	_check(ride.heading > deg_to_rad(30.0) and rig.rotation.y > deg_to_rad(30.0), "the bike points where it is going (%.1f deg)" % rad_to_deg(ride.heading))
	for i: int in range(30):
		gs.player_x -= 7.6 / 60.0
		await get_tree().process_frame
	_check(ride.fall_time < 0.0, "one change of direction does not slide the tyres")
	await _frames(90)
	_check(absf(rig.steer) < deg_to_rad(5.0) and absf(ride.heading) < deg_to_rad(3.0), "the bike runs straight again when the sideways motion stops")

	# 前へ押す：立ちこぎ（腰が浮いて前へ出て、車体が左右に振れる）
	var seated_pelvis := pelvis.global_position
	var sway_left := 0.0
	var sway_right := 0.0
	var worst_reach := 0.0
	for i: int in range(150):
		gs.player_z += 1.5 / 60.0
		await get_tree().process_frame
		sway_left = minf(sway_left, rig.rotation.z)
		sway_right = maxf(sway_right, rig.rotation.z)
		if i >= 30:
			for prefix: String in ["l_", "r_"]:
				var hip := player.p1_parts[prefix + "hip"] as Node3D
				var ankle := player.p1_parts[prefix + "ankle"] as Node3D
				worst_reach = maxf(worst_reach, hip.global_position.distance_to(ankle.global_position))
				var pedal := player.to_global(rig.pedal_position(prefix == "l_"))
				_check(absf(ankle.global_position.distance_to(pedal) - _ankle_offset(MamachariRider.FOOT_PITCH_STANDING).length()) < 0.16, "feet stay over the pedals while standing")
	_check(ride.standing > 0.99, "pushing forward stands up on the pedals")
	_check(pelvis.global_position.y > seated_pelvis.y + 0.03, "the hips rise off the saddle (%.3f -> %.3f)" % [seated_pelvis.y, pelvis.global_position.y])
	_check(pelvis.global_position.z - player.global_position.z > seated_pelvis.z - (player.global_position.z - 1.5 * 150.0 / 60.0) + 0.2, "the hips move forward over the pedals")
	_check(sway_left < -deg_to_rad(4.0) and sway_right > deg_to_rad(4.0), "the bike rocks side to side while standing")
	_check(worst_reach <= MamachariRider.THIGH + MamachariRider.CALF, "the legs are never over-stretched while standing (%.3f m)" % worst_reach)
	await _shot("3_standing")
	await _frames(40)
	_check(ride.standing < 0.01, "sitting down again when the push stops")
	# 前へ押すのをやめた直後は、こがずに空走する（ペダルは水平で止まり、車輪は回り続ける）
	_check(ride.coast > 0.9, "easing off coasts for a moment")
	_check(absf(angle_difference(rig.crank_angle, 0.0)) < 0.05 or absf(angle_difference(rig.crank_angle, PI)) < 0.05, "the pedals are level while coasting")
	await _shot_from("3b_coasting", Vector3(-3.2, 0.2, 0.8), Vector3(0.0, -0.3, 0.2))
	await _frames(60)
	_check(ride.coast < 0.01, "pedalling resumes after the coast")

	# 跳ぶ：上がるあいだは前輪が上がり、ペダルを水平にそろえて立つ。着地で沈んで、すぐ戻る
	gs.player_y = 0.8
	gs.player_vel_y = 6.0
	await _frames(20)
	_check(rig.rotation.x < -0.05, "the front wheel lifts while rising")
	_check(ride.air > 0.99, "airborne")
	_check(absf(angle_difference(rig.crank_angle, 0.0)) < 0.02 or absf(angle_difference(rig.crank_angle, PI)) < 0.02, "the pedals are level in the air")
	await _shot("4_jump")
	gs.player_vel_y = -6.0
	await _frames(3)
	gs.player_y = 0.0
	gs.player_vel_y = 0.0
	await _frames(2)
	_check(ride.land > 0.3, "landing compresses the bike and rider")
	_check(rig.position.y < PlayerController.BASE_Y - 0.003, "the bike sinks a little on landing")
	await _frames(60)
	_check(ride.land < 0.02 and absf(rig.rotation.x) < 0.001, "the bike is level and settled after landing")

	# 止まる：ブレーキを握り、サドルの前へ降りて左足をつく。右のペダルはこぎ出しの位置
	gs.game_state = Constants.STATE_COUNTDOWN
	await _frames(90)
	_check(rig.visible and ride.foot_down > 0.99, "stopping puts a foot down")
	_check(rig.stand < 0.01, "the kickstand stays up (the rider holds the bike)")
	_check(rig.brake_left > 0.99 and rig.brake_right > 0.99, "the brakes are held when stopped")
	_check(rig.rotation.z < -deg_to_rad(5.0), "the bike leans toward the planted foot")
	var floor_y := player.global_position.y + PlayerController.BASE_Y
	var left_ankle := player.p1_parts["r_ankle"] as Node3D
	_check(absf(left_ankle.global_position.y - floor_y - MamachariRider.GROUND_ANKLE_HEIGHT) < 0.01, "the left sole rests on the floor")
	_check(left_ankle.global_position.x - player.global_position.x > 0.35, "the planted foot is out to the rider's left")
	var right_ankle := player.p1_parts["l_ankle"] as Node3D
	var right_pedal := player.to_global(rig.pedal_position(true))
	_check(absf(right_ankle.global_position.distance_to(right_pedal) - _ankle_offset(MamachariRider.FOOT_PITCH_SEATED).length()) < 0.16, "the right foot stays on its pedal")
	_check(absf(angle_difference(rig.crank_angle, MamachariRide.READY_CRANK)) < 0.02, "the right pedal is brought round to the push-off position")
	_check(rig.steer > deg_to_rad(6.0), "the front wheel flops toward the lean (%.1f deg)" % rad_to_deg(rig.steer))
	var wheel_stopped := rig.wheel_angle
	await _frames(10)
	_check(is_equal_approx(rig.wheel_angle, wheel_stopped), "the wheels do not turn when stopped")
	await _shot("5_stopped_foot_down")

	# 動き出す：足をペダルへ戻して、立ちこぎでこぎ出す
	gs.game_state = Constants.STATE_PLAYING
	await _frames(12)
	await _shot("6_push_off")
	await _frames(18)
	_check(ride.standing > 0.9, "pushing off from a stop is done standing")
	await _frames(150)
	_check(ride.foot_down < 0.01 and ride.standing < 0.01, "the rider sits and pedals once up to speed")
	_check(absf(rig.rotation.z) < deg_to_rad(3.0), "the bike stands upright again")

	# 後ろへは、こげない：サドルの前へ降りて、両足で地面を蹴って下がる
	var floor_level := player.global_position.y + PlayerController.BASE_Y
	var wheel_back := rig.wheel_angle
	var lowest := {"l_": INF, "r_": INF}
	var highest := {"l_": -INF, "r_": -INF}
	gs.p1_moving_back = true
	for i: int in range(40):
		gs.player_z -= 7.6 / 60.0
		await get_tree().process_frame
		if i >= 15:
			for prefix: String in ["l_", "r_"]:
				var ankle_y := (player.p1_parts[prefix + "ankle"] as Node3D).global_position.y - floor_level
				lowest[prefix] = minf(lowest[prefix], ankle_y)
				highest[prefix] = maxf(highest[prefix], ankle_y)
		if i == 30:
			await _shot_from("7_backing_with_feet", Vector3(-3.3, 0.3, 1.6), Vector3(0.0, -0.3, 0.1))
			await get_tree().process_frame
	_check(ride.backing > 0.99, "moving backwards is done with the feet")
	for prefix: String in ["l_", "r_"]:
		_check(absf(float(lowest[prefix]) - MamachariRider.GROUND_ANKLE_HEIGHT) < 0.02, "both soles reach the floor while backing (%s %.3f)" % [prefix, lowest[prefix]])
		_check(float(highest[prefix]) > MamachariRider.GROUND_ANKLE_HEIGHT + 0.04, "the feet step while backing (%s %.3f)" % [prefix, highest[prefix]])
	_check(angle_difference(wheel_back, rig.wheel_angle) < 0.0 or rig.wheel_angle != wheel_back, "the wheels roll backwards")
	_check(rig.brake_left < 0.01, "the brakes are off while pushing back")
	gs.p1_moving_back = false
	for i: int in range(40):
		gs.player_z += 7.6 / 60.0
		await get_tree().process_frame
	await _frames(120)

	# 壁にぶつかる（不正解でハートが減る）：後輪が浮いて前へ投げ出され、のけぞって足で下がる。自転車は凹む
	_check(gs.uses_hp(), "the test match uses hearts")
	var pitch_peak := await _wall_hit(rig, "8_wall_hit")
	_check(pitch_peak > deg_to_rad(8.0), "the impact lifts the rear wheel (%.1f deg)" % rad_to_deg(pitch_peak))
	_check(rig.damage.wall_hits == 1, "one hit is counted")
	rig.damage.flush()
	var basket_once := rig.damage.max_displacement(&"Basket")
	var basket_mean_once := rig.damage.mean_displacement(&"Basket")
	var fender_once := rig.damage.max_displacement(&"FenderFront")
	_check(basket_once > 0.02, "the basket is dented where it met the wall (%.3f m)" % basket_once)
	_check(fender_once > 0.01, "the front mudguard is dented (%.3f m)" % fender_once)
	_check(rig.damage.fork_bend > 0.0 and rig.damage.front_buckle > 0.3 and absf(rig.damage.bar_skew) > 0.0, "the fork bends, the rim buckles and the bars are knocked askew")
	var front_wheel := rig.part(&"FrontWheel") as MeshInstance3D
	var buckle_index := front_wheel.find_blend_shape_by_name(MamachariRig.BUCKLE_SHAPE) if front_wheel != null else -1
	_check(buckle_index >= 0 and front_wheel.get_blend_shape_value(buckle_index) > 0.3, "the buckled rim shape is applied to the front wheel")
	await _frames(60)
	_check(absf(rig.rotation.x) < deg_to_rad(1.0) and ride.backing < 0.01, "the bike settles and rides on")
	await _shot_from("9_dented_once", Vector3(1.3, 0.25, 2.3), Vector3(0.0, -0.2, 0.75))
	await _wall_hit(rig, "")
	await _frames(40)
	await _wall_hit(rig, "")
	await _frames(60)
	rig.damage.flush()
	_check(rig.damage.wall_hits == 3, "hits pile up over the match")
	_check(rig.damage.mean_displacement(&"Basket") > basket_mean_once * 1.8, "each hit crushes more of the basket (%.4f -> %.4f m on average)" % [basket_mean_once, rig.damage.mean_displacement(&"Basket")])
	_check(is_equal_approx(rig.damage.front_buckle, 1.0), "three hits buckle the front rim fully")
	await _frames(5)
	await _shot_from("10_dented_three_times", Vector3(1.3, 0.25, 2.3), Vector3(0.0, -0.2, 0.75))
	await _shot_from("10b_dented_side", Vector3(-2.2, -0.1, 1.1), Vector3(0.0, -0.4, 0.6))
	await _shot_from("10c_dented_top", Vector3(0.5, 1.5, 1.9), Vector3(0.0, -0.1, 0.85))

	# 切り返しすぎる：タイヤが滑って車体が倒れ、内側の足をついて立て直す。位置は変えない（見た目だけ）
	var fell := false
	var fall_roll := 0.0
	var fall_shot := false
	var direction := 1.0
	gs.player_x = -1.9
	await _frames(3)
	for swing: int in range(6):
		for i: int in range(30):
			gs.player_x += direction * 7.6 / 60.0
			await get_tree().process_frame
			fell = fell or ride.fall_time >= 0.0
			fall_roll = maxf(fall_roll, absf(rig.rotation.z))
			# 倒れているあいだも、プレイヤーの位置は試合の状態のまま（見た目だけ）。
			_check(absf(player.global_position.x - gs.player_x) < 0.001, "the fall never moves the player")
			if ride.fall_time > 0.3 and not fall_shot:
				fall_shot = true
				await _shot_from("11_over_turn_fall", Vector3(1.2 * ride.fall_side, 0.4, 3.4), Vector3(0.0, -0.5, 0.0))
				# 撮ったあとはフレームの途中なので、次のフレームの頭まで待ってから続ける。
				await get_tree().process_frame
		direction = -direction
	_check(fell, "swerving back and forth slides the tyres")
	_check(fall_roll > deg_to_rad(40.0), "the bike goes down on its side (%.1f deg)" % rad_to_deg(fall_roll))
	_check(rig.damage.falls >= 1, "the fall scrapes the bike")
	gs.player_x = 0.0
	await _frames(160)
	_check(ride.fall_time < 0.0 and absf(rig.rotation.z) < deg_to_rad(3.0), "the rider picks the bike up and rides on")
	_check(gs.p1_alive and gs.p1_hp == QuizGameState.MAX_HP, "the fall costs nothing")

	# ベル：ジャンプのキーを押した瞬間に1回鳴る（押しっぱなしでは鳴り続けない）
	var rings: Array = []
	var on_sfx := func(cue: StringName) -> void:
		if cue == &"bike_bell":
			rings.append(cue)
	AudioManager.sfx_played.connect(on_sfx)
	world.set("_replay_mode", false)
	world.call("_ring_ride_bells", true, false, false)
	world.call("_ring_ride_bells", true, false, false)
	world.set("_replay_mode", true)
	_check(rings.size() == 1, "pressing the jump key rings the bell once (%d)" % rings.size())
	var bell_peak := 0.0
	for i: int in range(24):
		await get_tree().process_frame
		bell_peak = maxf(bell_peak, rig.bell)
		if i == 3:
			await _shot_from("12_bell", Vector3(0.85, 0.75, 1.25), Vector3(0.27, 0.14, 0.42))
	_check(bell_peak > 0.9, "the bell lever is flicked")
	world.set("_replay_mode", false)
	world.call("_ring_ride_bells", false, false, false)
	world.call("_ring_ride_bells", true, false, false)
	world.set("_replay_mode", true)
	_check(rings.size() == 2, "pressing again rings again")
	gs.p1_emote = 18
	await _frames(3)
	_check(not player.ring_ride_bell(1), "no bell when off the bike")
	gs.p1_emote = 0
	AudioManager.sfx_played.disconnect(on_sfx)
	await _frames(20)

	# 特殊な場面では降りる（エモート・サメ待ち・リザルト・オンライン）
	gs.p1_emote = 18
	await _frames(5)
	_check(not rig.visible, "an emote gets off the bike")
	await _shot("13_emote_on_foot")
	gs.p1_emote = 0
	await _frames(5)
	_check(rig.visible, "the bike comes back after the emote")
	gs.p1_waiting_for_shark = true
	await _frames(5)
	_check(not rig.visible, "no bike in the sea")
	gs.p1_waiting_for_shark = false
	gs.game_state = Constants.STATE_RESULT_CEREMONY
	await _frames(5)
	_check(not rig.visible, "the result ceremony is on foot")
	gs.game_state = Constants.STATE_SUDDEN_DEATH
	await _frames(5)
	_check(not rig.visible, "sudden death (parachute) is on foot")
	gs.game_state = Constants.STATE_PLAYING
	gs.net_online = true
	await _frames(5)
	_check(not rig.visible, "online matches do not show the ride yet")
	gs.net_online = false
	await _frames(5)
	_check(rig.visible and rig.damage.wall_hits == 3, "getting back on keeps the dents of this match")

	# リプレイ：乗り物の番号を記録して、リプレイでも乗る
	var recorder := ReplayRecorder.new()
	recorder.start_recording(gs)
	_check(int(recorder.meta.get("p1_ride", -1)) == RideData.RIDE_MAMACHARI, "the replay records the ride")
	gs.is_replay = true
	await _frames(5)
	_check(rig.visible, "the ride is shown in replays")
	gs.is_replay = false

	# 次の試合：新品に戻る
	gs.game_state = Constants.STATE_GAME_OVER
	await _frames(3)
	gs.game_state = Constants.STATE_COUNTDOWN
	await _frames(5)
	_check(rig.damage.wall_hits == 0 and rig.damage.falls == 0, "a new match starts with a clean bike")
	_check(is_zero_approx(rig.damage.max_displacement(&"Basket")) and is_zero_approx(rig.damage.fork_bend), "the dents are gone")
	_check(buckle_index >= 0 and is_zero_approx(front_wheel.get_blend_shape_value(buckle_index)), "the rim is true again")
	gs.game_state = Constants.STATE_PLAYING
	await _frames(40)
	await _shot_from("14_new_match_clean", Vector3(1.3, 0.25, 2.3), Vector3(0.0, -0.2, 0.75))

	# 乗り物を外す
	gs.p1_ride = RideData.RIDE_NONE
	await _frames(5)
	_check(not rig.visible, "taking the ride off hides the bike")
	gs.p1_ride = RideData.RIDE_MAMACHARI
	await _frames(20)

	# 脱落：乗り手は投げ出され、自転車は凹んだまま転がる
	await _wall_hit(rig, "")
	await _frames(70)
	var before_crash := rig.global_position
	gs._set_player_hp(1, 0)
	gs.p1_alive = false
	gs.p1_wall_impact = true
	gs.game_over_timer = 0.001
	await _frames(2)
	var wreck := _wreck()
	_check(wreck != null, "the bike is thrown clear when the rider is knocked out")
	_check(_rig() == null, "the bike is no longer attached to the player")
	if wreck != null:
		_check(wreck.rig == rig and rig.visible, "the thrown bike is the same bike")
		_check(rig.damage.wall_hits == 2, "the fatal crash adds its own damage (%d)" % rig.damage.wall_hits)
		await _frames(12)
		await _shot_from("15_thrown", Vector3(3.2, 0.6, 3.6), Vector3(0.0, 0.2, -1.2))
		_check(wreck.global_position.distance_to(before_crash) > 0.5, "the bike flies off")
		await _frames(140)
		_check(is_instance_valid(wreck) and wreck.global_position.y > floor_level - 0.3, "the bike comes to rest on the floor (%.2f)" % (wreck.global_position.y - floor_level))
		_check(absf(wreck.global_basis.y.y) < 0.75, "the bike ends up lying on its side")
		_check(rig.damage.falls >= 1, "tumbling adds more dents")
		await _shot_from("16_wreck_at_rest", wreck.global_position - player.global_position + Vector3(1.8, 1.3, 2.4), wreck.global_position - player.global_position + Vector3(0.0, 0.3, 0.0))
	_finish()


## 壁にぶつかった状態を作る（のけぞりの時間を進めながら、後ろへ流す）。後輪が浮いた角度の最大を返す。
func _wall_hit(rig: MamachariRig, shot: String) -> float:
	var peak := 0.0
	var duration := QuizGameState.DAMAGE_FLASH_DURATION
	var frames := int(duration * 60.0)
	for i: int in range(frames):
		var elapsed := float(i) / 60.0
		gs.p1_damage_time = maxf(0.0, duration - elapsed)
		# はね返されて後ろへ流れ、だんだん止まる（QuizGameState のノックバックと同じ向き）
		gs.player_z -= (3.5 + 6.0 * maxf(0.0, 1.0 - elapsed / 0.6)) / 60.0 if elapsed < 0.7 else 0.0
		await get_tree().process_frame
		peak = maxf(peak, rig.rotation.x)
		if shot != "" and i == 5:
			await _shot(shot + "_impact")
			await _shot_from(shot + "_impact_side", Vector3(-3.4, 0.2, 0.6), Vector3(0.0, -0.3, 0.3))
		if shot != "" and i == 20:
			await _shot_from(shot + "_recoil_side", Vector3(-3.4, 0.2, 0.6), Vector3(0.0, -0.3, 0.3))
		if shot != "" and i == 34:
			await _shot_from(shot + "_stagger_side", Vector3(-3.4, 0.2, 0.6), Vector3(0.0, -0.3, 0.3))
	gs.p1_damage_time = 0.0
	# 下がったぶんを戻す（1フレームで大きく動いた位置は、車輪を回さない）。
	gs.player_z = gs.world_scroll_z
	return peak


func _wreck() -> MamachariWreck:
	for child: Node in world.get_children():
		if child is MamachariWreck:
			return child as MamachariWreck
	return null


## プレイヤーのそばに置いた別のカメラから撮る（試合のカメラは乗り手の後ろなので、自転車が隠れる）。
## offset・look は、プレイヤーの位置からのずれ。
func _shot_from(label: String, offset: Vector3, look: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var previous := get_viewport().get_camera_3d()
	var camera := Camera3D.new()
	camera.fov = 42.0
	world.add_child(camera)
	camera.global_position = player.global_position + offset
	camera.look_at(player.global_position + look, Vector3.UP)
	camera.make_current()
	await _shot(label)
	if previous != null and is_instance_valid(previous):
		previous.make_current()
	camera.queue_free()


func _rig() -> MamachariRig:
	for child: Node in player.get_children():
		if child is MamachariRig:
			return child as MamachariRig
	return null


func _ride() -> MamachariRide:
	return (player.get("_ride_controls") as Dictionary).get(1) as MamachariRide


## 足首がペダルの軸から離れているはずの位置（母指球がペダルの上。かかとを pitch_deg 上げたとき）。
func _ankle_offset(pitch_deg: float) -> Vector3:
	var pitch := deg_to_rad(pitch_deg)
	return Vector3(
		0.0,
		MamachariRider.ANKLE_ABOVE_PEDAL * cos(pitch) + MamachariRider.ANKLE_BEHIND_PEDAL * sin(pitch),
		-(MamachariRider.ANKLE_BEHIND_PEDAL * cos(pitch) - MamachariRider.ANKLE_ABOVE_PEDAL * sin(pitch)),
	)


## 手首がグリップの中心から離れているはずの距離（上と外へずらしてある）。
func _wrist_offset(rig: MamachariRig) -> float:
	return Vector2(MamachariRider.WRIST_ABOVE_GRIP, rig.grip_radius() + MamachariRider.WRIST_OUTSIDE_GRIP).length()


func _frames(count: int) -> void:
	for i: int in range(count):
		await get_tree().process_frame


func _shot(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.get_size() != SIZE:
		image.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
	image.save_png(ProjectSettings.globalize_path(OUT + label + ".png"))


func _finish() -> void:
	QuizManager.game_state = _saved.state
	QuizManager.player_analytics = _saved.analytics
	GameManager.settings_path = str(_saved.settings)
	UnlockStore.path = str(_saved.unlocks)
	PlayerSkinStore.path = str(_saved.skins)
	UnlockStore.load_from_disk()
	PlayerSkinStore.load_from_disk()
	for user_path: String in [UNLOCKS, SKINS, SETTINGS]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(user_path))
	print("MAMACHARI_RIDE " + JSON.stringify({"passed": _failures.is_empty(), "failures": _failures}))
	get_tree().quit(0 if _failures.is_empty() else 1)
