extends Node

## ママチャリの動き方（scripts/world/mamachari/mamachari_ride.gd）の数値テスト。
## 試合の画面は使わず、速さと横の動きを直接入れて、車体の向き・傾き・ハンドル・滑りを確かめる。
## 何を現実に合わせたかは docs/mamachari_motion.md。

const DT := 1.0 / 60.0
## 試合の値：コンベアの速さ（最初の壁）と、横・前後へ動く速さ（GameTuning.player_speed）。
const WALL_SPEED := 3.5
const PLAYER_SPEED := 7.6

var _failures: Array = []
var _holder: Node3D


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error(message)


func _new_ride() -> MamachariRide:
	if _holder != null:
		_holder.free()
	_holder = Node3D.new()
	add_child(_holder)
	var rig := MamachariRig.new()
	_holder.add_child(rig)
	return MamachariRide.new(rig)


## frames フレームのあいだ同じ動きを入れて、そのあいだの値の幅を返す。
func _drive(ride: MamachariRide, frames: int, ground: float, push: float, side: float, braking: bool = false) -> Dictionary:
	var stats := {"steer_min": INF, "steer_max": -INF, "lean_min": INF, "lean_max": -INF, "heading_min": INF, "heading_max": -INF,
		"slip_max": 0.0, "fell": false, "roll_max": 0.0, "pitch_max": -INF, "pitch_min": INF, "impact": false}
	for i: int in range(frames):
		ride.update(DT, ground, push, side, 0.0, true, braking)
		stats.steer_min = minf(stats.steer_min, ride.steer)
		stats.steer_max = maxf(stats.steer_max, ride.steer)
		stats.lean_min = minf(stats.lean_min, ride.lean)
		stats.lean_max = maxf(stats.lean_max, ride.lean)
		stats.heading_min = minf(stats.heading_min, ride.heading)
		stats.heading_max = maxf(stats.heading_max, ride.heading)
		stats.slip_max = maxf(stats.slip_max, ride.slip)
		stats.fell = stats.fell or ride.fall_time >= 0.0
		stats.impact = stats.impact or ride.fall_impact
		stats.roll_max = maxf(stats.roll_max, absf(ride.rig.rotation.z))
		stats.pitch_max = maxf(stats.pitch_max, ride.rig.rotation.x)
		stats.pitch_min = minf(stats.pitch_min, ride.rig.rotation.x)
	return stats


func run() -> Array:
	# ママチャリは廃止中（RideData.retired）。このテストのあいだだけ戻して、作ったものが動くことを確かめる。
	RideData.retired = []
	_test_turn()
	_test_low_speed()
	_test_pedalling()
	_test_braking()
	_test_backing()
	_test_slip()
	_test_hit()
	_test_bell()
	if _holder != null:
		_holder.free()
	return _failures


## 曲がる：まず逆へ切ってから倒れ、倒れてから向きが変わる。斜めにまっすぐ進むあいだは起きる。
func _test_turn() -> void:
	var ride := _new_ride()
	_drive(ride, 120, WALL_SPEED, 0.0, 0.0)
	_check(absf(ride.steer) < deg_to_rad(5.0) and absf(ride.heading) < deg_to_rad(3.0), "straight riding keeps the bars and heading near centre")
	# 左へ動きはじめた最初の数フレーム
	var first := _drive(ride, 4, WALL_SPEED, 0.0, PLAYER_SPEED)
	_check(first.steer_min < -deg_to_rad(2.0), "the bars first flick away from the turn (countersteer %.1f deg)" % rad_to_deg(first.steer_min))
	_check(ride.lean > 0.0 and ride.heading < deg_to_rad(8.0), "the bike leans before the heading has changed much")
	var turn := _drive(ride, 50, WALL_SPEED, 0.0, PLAYER_SPEED)
	_check(turn.lean_max > deg_to_rad(20.0) and turn.lean_max <= MamachariRide.LEAN_MAX + deg_to_rad(3.0), "the bike leans into the turn (%.1f deg)" % rad_to_deg(turn.lean_max))
	_check(turn.steer_max > deg_to_rad(4.0), "the bars then steer into the turn (%.1f deg)" % rad_to_deg(turn.steer_max))
	_check(ride.heading > deg_to_rad(38.0), "the bike ends up pointing where it is going (%.1f deg)" % rad_to_deg(ride.heading))
	_check(absf(ride.lean) < deg_to_rad(5.0), "going straight on the diagonal, the bike is upright again (%.1f deg)" % rad_to_deg(ride.lean))
	_check(ride.fall_time < 0.0, "one swerve does not slide the tyres")
	# 横の動きをやめる：反対へ倒して、まっすぐに戻る
	var back := _drive(ride, 90, WALL_SPEED, 0.0, 0.0)
	_check(back.lean_min < -deg_to_rad(15.0), "straightening leans the other way (%.1f deg)" % rad_to_deg(back.lean_min))
	_check(absf(ride.heading) < deg_to_rad(3.0) and absf(ride.steer) < deg_to_rad(5.0), "the bike runs straight again")
	# 車体の傾きは、乗り手の体にも伝わる
	_drive(ride, 12, WALL_SPEED, 0.0, -PLAYER_SPEED)
	var pose := ride.pose()
	var body: Basis = pose.body_basis
	_check(body.y.x < -0.1, "the rider leans with the bike into a right turn")
	print("TURN ", {"counter": rad_to_deg(first.steer_min), "lean": rad_to_deg(turn.lean_max), "steer": rad_to_deg(turn.steer_max), "slip": turn.slip_max})


## 遅いほど、ハンドルを大きく切ってふらつく。
func _test_low_speed() -> void:
	var slow_ride := _new_ride()
	_drive(slow_ride, 90, 1.2, 0.0, 0.0)
	var slow := _drive(slow_ride, 240, 1.2, 0.0, 0.0)
	var fast_ride := _new_ride()
	_drive(fast_ride, 90, 6.0, 0.0, 0.0)
	var fast := _drive(fast_ride, 240, 6.0, 0.0, 0.0)
	var slow_range: float = slow.steer_max - slow.steer_min
	var fast_range: float = fast.steer_max - fast.steer_min
	_check(slow_range > deg_to_rad(8.0), "at walking pace the bars swing to keep balance (%.1f deg)" % rad_to_deg(slow_range))
	_check(slow_range > fast_range * 3.0, "the bars move much less at speed (%.1f vs %.1f deg)" % [rad_to_deg(slow_range), rad_to_deg(fast_range)])
	_check(not slow.fell and not fast.fell, "wobbling never slides the tyres")
	print("WOBBLE ", {"slow": rad_to_deg(slow_range), "fast": rad_to_deg(fast_range)})


## こぎ出しは立ちこぎ。前へ押すのをやめると、ペダルを止めて空走する。
func _test_pedalling() -> void:
	var ride := _new_ride()
	_drive(ride, 60, 0.0, 0.0, 0.0)
	_check(ride.foot_down > 0.99, "standing still puts a foot down")
	_check(ride.rig.steer > deg_to_rad(6.0), "the front wheel flops toward the lean when stopped (%.1f deg)" % rad_to_deg(ride.rig.steer))
	_drive(ride, 30, WALL_SPEED, 0.0, 0.0)
	_check(ride.standing > 0.9, "pushing off from a stop is done standing on the pedals")
	_drive(ride, 150, WALL_SPEED, 0.0, 0.0)
	_check(ride.standing < 0.01 and ride.coast < 0.01, "then the rider sits and pedals")
	_drive(ride, 40, WALL_SPEED + 4.0, 4.0, 0.0)
	_check(ride.standing > 0.99, "pushing ahead stands up")
	_drive(ride, 20, WALL_SPEED, 0.0, 0.0)
	_check(ride.coast > 0.9, "easing off coasts")
	var crank := ride.rig.crank_angle
	var wheel := ride.rig.wheel_angle
	_drive(ride, 10, WALL_SPEED, 0.0, 0.0)
	_check(is_equal_approx(ride.rig.crank_angle, crank), "the cranks stay still while coasting")
	_check(absf(angle_difference(crank, 0.0)) < 0.05 or absf(angle_difference(crank, PI)) < 0.05, "the pedals are held level while coasting")
	_check(not is_equal_approx(ride.rig.wheel_angle, wheel), "the wheels keep turning while coasting")
	_drive(ride, 90, WALL_SPEED, 0.0, 0.0)
	_check(ride.coast < 0.01, "pedalling resumes after the coast")


## ブレーキ：レバーを握り、前へつんのめる。放すと戻る。
func _test_braking() -> void:
	var ride := _new_ride()
	_drive(ride, 120, WALL_SPEED, 0.0, 0.0)
	var brake := _drive(ride, 30, 1.5, -2.0, 0.0, true)
	_check(ride.rig.brake_left > 0.99 and ride.rig.brake_right > 0.99, "both brake levers are squeezed")
	_check(brake.pitch_max > MamachariRide.BRAKE_DIVE * 0.9, "braking dips the front (%.2f deg)" % rad_to_deg(brake.pitch_max))
	_check(ride.rig.position.y > 0.0, "the dip pivots on the front wheel (the rear rises)")
	_check(ride.coast > 0.9, "no pedalling while braking")
	var release := _drive(ride, 60, WALL_SPEED, 0.0, 0.0)
	_check(release.pitch_min < 0.0, "releasing the brake rocks back past level")
	_check(ride.rig.brake_left < 0.01, "the levers are released")


## 後ろへは、こげない。サドルの前へ降りて、両足で蹴って下がる。
func _test_backing() -> void:
	var ride := _new_ride()
	_drive(ride, 60, 0.0, 0.0, 0.0)
	var crank := ride.rig.crank_angle
	var wheel := ride.rig.wheel_angle
	var left_lift := 0.0
	var right_lift := 0.0
	var left_planted := false
	var right_planted := false
	for i: int in range(120):
		ride.update(DT, -3.0, -3.0, 0.0, 0.0, true, true)
		var pose := ride.pose()
		left_lift = maxf(left_lift, float(pose.lift_left))
		right_lift = maxf(right_lift, float(pose.lift_right))
		if i > 30:
			left_planted = left_planted or (float(pose.ground_left) > 0.99 and is_zero_approx(float(pose.lift_left)))
			right_planted = right_planted or (float(pose.ground_right) > 0.99 and is_zero_approx(float(pose.lift_right)))
	_check(ride.backing > 0.99 and ride.foot_down < 0.01, "moving backwards is done with the feet")
	_check(left_planted and right_planted, "both feet reach the ground")
	_check(left_lift > 0.05 and right_lift > 0.05, "the feet step, one after the other")
	_check(angle_difference(wheel, ride.rig.wheel_angle) != 0.0 and ride.rig.brake_left < 0.01, "the wheels roll back with the brakes off")
	var turned := absf(angle_difference(crank, ride.rig.crank_angle))
	_check(turned < PI * 0.6 and (absf(angle_difference(ride.rig.crank_angle, 0.0)) < 0.05 or absf(angle_difference(ride.rig.crank_angle, PI)) < 0.05), "the cranks are not driven backwards (freewheel)")
	_check(float(ride.pose().look_back) > 0.9, "the rider looks back")
	_drive(ride, 90, 0.0, 0.0, 0.0)
	_check(ride.backing < 0.01 and ride.foot_down > 0.99, "stopping rests on the left foot again")


## 切り返しすぎると、タイヤが滑って倒れる。1回曲がる・曲がり続ける・1回切り返す では倒れない。
func _test_slip() -> void:
	var report := {}
	for speed: float in [0.0, WALL_SPEED, 6.0, 9.0]:
		# 曲がり続ける
		var ride := _new_ride()
		_drive(ride, 120, speed, 0.0, 0.0)
		var hold := _drive(ride, 150, speed, 0.0, PLAYER_SPEED)
		_check(not hold.fell, "holding a turn at %.1f m/s does not fall" % speed)
		# 1回だけ切り返す
		ride = _new_ride()
		_drive(ride, 120, speed, 0.0, 0.0)
		_drive(ride, 30, speed, 0.0, PLAYER_SPEED)
		var once := _drive(ride, 60, speed, 0.0, -PLAYER_SPEED)
		if speed > 0.0:
			_check(not once.fell, "a single change of direction at %.1f m/s does not fall (slip %.2f)" % [speed, once.slip_max])
		else:
			# コンベアが止まっているとき（カウントダウン中）に真横へ走って真逆へ切り返すのは、その場での U ターン。
			_check(once.fell, "a full-speed U-turn on the spot slides the tyres")
		# 何度も切り返す（0.3 秒ごと）
		ride = _new_ride()
		_drive(ride, 120, speed, 0.0, 0.0)
		var zigzag := {"fell": false, "slip_max": 0.0, "roll_max": 0.0, "impact": false}
		var side := 1.0
		for i: int in range(8):
			var part := _drive(ride, 18, speed, 0.0, PLAYER_SPEED * side)
			zigzag.fell = zigzag.fell or part.fell
			zigzag.impact = zigzag.impact or part.impact
			zigzag.slip_max = maxf(zigzag.slip_max, part.slip_max)
			zigzag.roll_max = maxf(zigzag.roll_max, part.roll_max)
			side = -side
		_check(zigzag.fell, "swerving back and forth at %.1f m/s slides the tyres (slip %.2f)" % [speed, zigzag.slip_max])
		_check(zigzag.roll_max > deg_to_rad(40.0), "the bike goes down on its side (%.1f deg)" % rad_to_deg(zigzag.roll_max))
		_check(zigzag.impact, "the fall reports the moment the bike hits the ground")
		var after := _drive(ride, 150, maxf(speed, WALL_SPEED), 0.0, 0.0)
		_check(ride.fall_time < 0.0 and absf(ride.rig.rotation.z) < deg_to_rad(3.0), "the rider picks the bike back up")
		report[speed] = {"hold": hold.slip_max, "once": once.slip_max, "zigzag": zigzag.slip_max, "after": after.fell}
	# 倒れているあいだ：内側の足をつき、腰を落とす
	var ride := _new_ride()
	_drive(ride, 120, WALL_SPEED, 0.0, 0.0)
	var side := 1.0
	for i: int in range(12):
		_drive(ride, 18, WALL_SPEED, 0.0, PLAYER_SPEED * side)
		if ride.fall_time >= 0.0:
			break
		side = -side
	_drive(ride, 20, WALL_SPEED, 0.0, 0.0)
	var pose := ride.pose()
	var inner := float(pose.ground_left) if ride.fall_side > 0.0 else float(pose.ground_right)
	var outer := float(pose.ground_right) if ride.fall_side > 0.0 else float(pose.ground_left)
	_check(inner > 0.9 and outer < 0.1, "the inside foot goes down to catch the fall")
	_check(float(pose.straddle) > 0.9 and float(pose.hip_drop) > 0.05, "the rider comes off the saddle and crouches")
	print("SLIP ", report)


## 壁にぶつかる：後輪が浮いて前へ投げ出され、のけぞってから足で下がる。
func _test_hit() -> void:
	var ride := _new_ride()
	_drive(ride, 120, WALL_SPEED, 0.0, 0.0)
	ride.begin_hit(1.0)
	var pitch := 0.0
	var lurch := 0.0
	var recoil := 0.0
	var steer := 0.0
	var elapsed := 0.0
	while elapsed < 0.95:
		ride.hit_elapsed = elapsed
		# はね返されて後ろへ流れる（QuizGameState のノックバックと同じ向き）
		ride.update(DT, -4.0 * maxf(0.0, 1.0 - elapsed), -7.5 * maxf(0.0, 1.0 - elapsed), 0.0, 0.0, true, false)
		var pose := ride.pose()
		pitch = maxf(pitch, ride.rig.rotation.x)
		lurch = maxf(lurch, float(pose.lurch))
		recoil = maxf(recoil, float(pose.recoil))
		steer = maxf(steer, absf(ride.rig.steer))
		elapsed += DT
	_check(pitch > deg_to_rad(9.0), "the impact lifts the rear wheel (%.1f deg)" % rad_to_deg(pitch))
	_check(lurch > 0.9 and recoil > 0.9, "the rider is thrown forward, then arches back")
	_check(steer > deg_to_rad(10.0), "the bars are wrenched aside (%.1f deg)" % rad_to_deg(steer))
	_check(ride.fall_time < 0.0, "the impact itself is not a slide")
	ride.hit_elapsed = -1.0
	_drive(ride, 120, WALL_SPEED, 0.0, 0.0)
	_check(absf(ride.rig.rotation.x) < deg_to_rad(0.5) and ride.backing < 0.01, "the bike settles and rides on")


## ベル：レバーを2回弾く。
func _test_bell() -> void:
	var ride := _new_ride()
	_drive(ride, 30, WALL_SPEED, 0.0, 0.0)
	_check(is_zero_approx(ride.rig.bell), "the bell lever rests")
	ride.ring_bell()
	var peaks := 0
	var rising := false
	var last := 0.0
	for i: int in range(40):
		ride.update(DT, WALL_SPEED, 0.0, 0.0, 0.0, true, false)
		if ride.rig.bell > last:
			rising = true
		elif rising and last > 0.8:
			peaks += 1
			rising = false
		last = ride.rig.bell
	_check(peaks == 2, "the lever is flicked twice (%d)" % peaks)
	_check(is_zero_approx(ride.rig.bell), "the lever springs back")
	_check(float(ride.pose().thumb) < 0.01, "the thumb returns to the grip")
