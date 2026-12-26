extends RefCounted
class_name MamachariRide

## ママチャリの「乗り方」。進む速さ・横へ動く速さ・地面に付いているかを受け取り、自転車（MamachariRig）を動かす。
## 乗り手の姿勢は pose() の値を MamachariRider.apply に渡して作る。見た目だけで、判定や速さには関わらない。
##
## 実際の自転車の動き方に合わせてある（docs/mamachari_motion.md）：
##   ・曲がるときは、まず車体を倒してから向きが変わる。倒し始めには、ハンドルが一瞬だけ逆へ切れる（逆操舵）。
##     ハンドルの切れ角 = 軸距 ÷ 速さ² ×（曲がるための横向きの力 − 車体を倒す加速）で、両方がここから出る。
##   ・速さが落ちるほど、同じふらつきを直すのに大きくハンドルを切る（低速のふらつき）。
##   ・こぎ出しは立ちこぎで車体を大きく振り、こぐのをやめるとペダルを水平にして空走する。
##   ・ブレーキで前へつんのめり、放すと戻る。止まると左足をつき、前輪が倒した側へ切れ込む。
##   ・後ろへは、こげない（フリーホイール）。サドルの前へ降りて、両足で地面を蹴って下がる。
##   ・急に切り返しすぎると、タイヤが横へ滑って車体が倒れ、内側の足をついて立て直す（見た目だけ）。

## 画面の中で前へ進む速さ（m/s）がこれを超えたら「前へ押している」とみなして立ちこぎにする。
const STAND_PUSH_SPEED := 0.6
## 地面に対する速さ（m/s）がこれ未満で STOP_DELAY 秒たったら、止まったとみなして片足をつく。
const STOP_SPEED := 0.25
const STOP_DELAY := 0.15
## 後ろへこれより速く動いたら、足で蹴って下がる。
const BACK_SPEED := 0.35
## 止まっているあいだのクランクの位置：右のペダルが前ななめ上（2時）。こぎ出しやすい位置へ逆回しで戻す。
const READY_CRANK := deg_to_rad(330.0)
const READY_CRANK_SPEED := 5.0
const LEVEL_CRANK_SPEED := 7.0
## 立ちこぎで車体を左右に振る角度と、止まって足をついたときに車体を左へ倒す角度。
const SWAY_MAX := deg_to_rad(8.0)
const FOOT_DOWN_LEAN := deg_to_rad(7.0)
## 着地で沈む量（タイヤのつぶれぶん。m）。
const LAND_SINK := 0.015

## 曲がり方 ---------------------------------------------------------------
## 進む向きへ車体が向く、いちばん大きい角度。ふつうの速さのときと、ほぼ止まっているとき。
const HEADING_MAX := deg_to_rad(46.0)
const HEADING_MAX_SLOW := deg_to_rad(68.0)
## 向きのずれを、どれだけ強く直そうとするか（1/秒）。
const HEADING_GAIN := 5.0
## 曲がる力の強さ。本物（9.8）の3倍。ゲームの横移動は一瞬で向きが変わるので、本物どおりでは車体が付いていけない。
const TURN_GRAVITY := 9.8 * 3.0
## 車体を倒せる限界と、倒れる動きの速さ・収まり方。
const LEAN_MAX := deg_to_rad(36.0)
const LEAN_FREQUENCY := 14.0
const LEAN_DAMPING := 0.85
## これより遅いときは、この速さとして計算する（止まりかけで値が飛ばないように）。
const TURN_SPEED_FLOOR := 2.5
## ハンドルの切れ角の見せ方（曲がるぶん・逆操舵のぶん）と、逆操舵の上限。
const STEER_GAIN := 0.6
const COUNTERSTEER_GAIN := 0.12
const COUNTERSTEER_MAX := deg_to_rad(14.0)
const STEER_FOLLOW := 22.0
## 軸距（ゲームの中の大きさ）。
const WHEELBASE := MamachariRig.WHEELBASE * MamachariRig.MODEL_SCALE
## 低速のふらつき：これより遅いと出はじめ、遅いほど大きい。
const WOBBLE_SPEED := 4.5
const WOBBLE_LEAN := deg_to_rad(3.2)
## 座ってこぐとき、ペダルをふむたびに車体がわずかに振れる。
const PEDAL_LEAN := deg_to_rad(1.0)
## 止まって足をついたとき、前輪が倒した側へ切れ込む角度。
const FLOP_STEER := deg_to_rad(11.0)

## 滑って転ぶ ---------------------------------------------------------------
## タイヤが出せる横向きの力を超えたぶんを、向きのずれ（ラジアン）としてためる。これを超えると滑って倒れる。
## 時間がたつと戻る。1回曲がる・1回切り返すだけでは超えず、続けて切り返すと超える（tests/mamachari_motion_unit.gd）。
const SLIP_FALL := 2.55
## 1回の切り返しで数える向きのずれの上限（ほぼ止まった所からの真横への切り返しを、数えすぎない）。
const SLIP_ERROR_MAX := 1.6
const SLIP_RECOVERY := 0.5
const FALL_DURATION := 1.35
const FALL_COOLDOWN := 2.0
const FALL_LEAN := deg_to_rad(54.0)
const FALL_YAW := deg_to_rad(24.0)
## 倒れた車体が地面に当たる時刻（転び始めから。秒）。
const FALL_IMPACT_TIME := 0.24

## 前後の荷重 ---------------------------------------------------------------
## ブレーキで前が沈む角度、こぎ出しで後ろが沈む角度。ばねで行き過ぎてから戻る。
const BRAKE_DIVE := deg_to_rad(2.2)
const LAUNCH_SQUAT := deg_to_rad(1.2)
const PITCH_FREQUENCY := 13.0
const PITCH_DAMPING := 0.45
## こぎ出してから、立ちこぎで加速する時間（秒）。
const LAUNCH_TIME := 1.1
## 前へ押すのをやめてから、こがずに空走する時間（秒）。
const COAST_TIME := 0.9

## 壁にぶつかったとき ---------------------------------------------------------
## 後輪が浮く角度、ハンドルが取られる角度、車体が横を向く角度。
const HIT_PITCH := deg_to_rad(13.0)
const HIT_STEER := deg_to_rad(20.0)
const HIT_YAW := deg_to_rad(9.0)

## 足で蹴って下がる ----------------------------------------------------------
## 1歩で下がる距離（遅いとき〜速いとき）と、足を置く横の位置・前後の幅・持ち上げる高さ。
const BACK_STRIDE_SLOW := 0.6
const BACK_STRIDE_FAST := 1.7
const BACK_FOOT_SIDE := 0.40
const BACK_FOOT_REACH := 0.21
const BACK_FOOT_LIFT := 0.09
const BACK_HIP_DROP := 0.07
## 滑って倒れたときに足をつく位置（横・前）と、腰を下げる量。
const FALL_FOOT := Vector2(0.80, 0.12)
const FALL_HIP_DROP := 0.09
## 止まって左足をつく位置（横・前）。
const STOP_FOOT := Vector2(0.47, 0.10)
const STOP_FOOT_LIFT := 0.10

## ベル：親指で2回弾く（チリン・チリン）。1回ぶんの長さと、2回目が始まる時刻（秒）。
const BELL_FLICK := 0.16
const BELL_SECOND := 0.21

var rig: MamachariRig
## 自転車と乗り手の向き（入れ物の中での、上向きの軸まわりの回転）。
var yaw: float = 0.0
## 自転車の原点（床の高さ。入れ物の座標）。
var base_position: Vector3 = Vector3.ZERO
## 壁にぶつかってからの時間（秒。ぶつかっていなければ負）。毎フレーム、update の前に入れる。
var hit_elapsed: float = -1.0

var steer: float = 0.0
## 進む向きへ車体が向いた角度（正 = 乗り手の左）と、車体の傾き（正 = 左へ倒す）。
var heading: float = 0.0
var lean: float = 0.0
## 立ちこぎ・片足をつく・空中・足で蹴って下がる・空走・ブレーキ の度合い（0〜1。なめらかに変わる）。
var standing: float = 0.0
var foot_down: float = 0.0
var air: float = 0.0
var backing: float = 0.0
var coast: float = 0.0
var brake: float = 0.0
## 着地の沈み（着地した瞬間に上がり、すぐ戻る。0〜1）。
var land: float = 0.0
## タイヤの滑りのたまり（向きのずれ。ラジアン）。SLIP_FALL を超えると倒れる。
var slip: float = 0.0
## 滑って倒れてからの時間（秒。倒れていなければ負）と、倒れた側（+1 = 左、-1 = 右）。
var fall_time: float = -1.0
var fall_side: float = 1.0
## このフレームに起きたこと（update のたびに下ろす）：滑って倒れ始めた／倒れた車体が地面に当たった。
var fall_started: bool = false
var fall_impact: bool = false

var _time: float = 0.0
var _stopped_time: float = 0.0
var _was_grounded: bool = true
var _last_rise: float = 0.0
var _lean_rate: float = 0.0
var _lean_accel: float = 0.0
var _pitch: float = 0.0
var _pitch_rate: float = 0.0
var _air_pitch: float = 0.0
var _launch: float = 0.0
var _coast_time: float = 0.0
var _last_push: float = 0.0
var _fall_cooldown: float = 0.0
var _step_phase: float = 0.0
var _back_speed: float = 0.0
var _hit_side: float = 1.0
var _bell_time: float = -1.0


func _init(p_rig: MamachariRig) -> void:
	rig = p_rig


## ベルを鳴らす（レバーを2回弾く動き）。
func ring_bell() -> void:
	_bell_time = 0.0


## 壁にぶつかった瞬間に呼ぶ。side はハンドルが取られる向き（+1 = 左）。
func begin_hit(side: float) -> void:
	_hit_side = 1.0 if side >= 0.0 else -1.0
	slip = 0.0
	fall_time = -1.0
	_launch = 0.0
	_coast_time = 0.0


## 1フレーム進める。
##   ground_speed：地面に対して前へ進む速さ（m/s）   push_speed：画面の中で前へ進む速さ（前へ押している強さ）
##   side_speed：乗り手から見て左へ動く速さ          rise：上向きの速さ          grounded：地面に付いているか
##   braking：後ろへ下がろうとしている（ブレーキ）
func update(dt: float, ground_speed: float, push_speed: float, side_speed: float, rise: float, grounded: bool, braking: bool) -> void:
	dt = clampf(dt, 0.0, 0.1)
	_time += dt
	fall_started = false
	fall_impact = false
	var hit := hit_elapsed >= 0.0
	var total_speed := Vector2(ground_speed, side_speed).length()

	# --- いまの乗り方を決める -------------------------------------------------
	var moving := total_speed >= STOP_SPEED
	var was_stopped := _stopped_time > STOP_DELAY
	_stopped_time = 0.0 if (moving or not grounded) else _stopped_time + dt
	var falling := fall_time >= 0.0
	var want_back := grounded and ground_speed < -BACK_SPEED and not falling
	var want_down := grounded and _stopped_time > STOP_DELAY and not falling
	if grounded and was_stopped and moving and ground_speed > 0.5:
		_launch = LAUNCH_TIME
	_launch = maxf(0.0, _launch - dt)
	if push_speed < _last_push - 1.5 and ground_speed > 1.0 and grounded:
		_coast_time = COAST_TIME
	if push_speed > STAND_PUSH_SPEED or not grounded or want_down or want_back:
		_coast_time = 0.0
	_coast_time = maxf(0.0, _coast_time - dt)
	_last_push = push_speed
	var braking_now := grounded and braking and ground_speed > 0.5 and not hit
	var upright := grounded and not want_down and not want_back and not falling and not hit
	var want_stand := upright and not braking and ground_speed > 0.5 and (push_speed > STAND_PUSH_SPEED or _launch > 0.0)
	var want_coast := upright and not want_stand and (_coast_time > 0.0 or braking_now)

	foot_down = move_toward(foot_down, 1.0 if want_down else 0.0, dt * (3.5 if want_down else 2.5))
	standing = move_toward(standing, 1.0 if want_stand else 0.0, dt * (4.0 if want_stand else 3.0))
	backing = move_toward(backing, 1.0 if want_back else 0.0, dt * (6.0 if want_back else 3.5))
	coast = move_toward(coast, 1.0 if want_coast else 0.0, dt * 5.0)
	brake = move_toward(brake, 1.0 if braking_now else 0.0, dt * 8.0)
	air = move_toward(air, 0.0 if grounded else 1.0, dt * (8.0 if grounded else 10.0))
	land *= exp(-dt * 7.0)
	if grounded and not _was_grounded:
		land = clampf(-_last_rise * 0.11, 0.0, 1.0)
	_was_grounded = grounded
	_last_rise = rise

	# --- 向きと傾き -----------------------------------------------------------
	var target := _heading_target(ground_speed, side_speed, total_speed, grounded, want_down)
	var turning := upright and total_speed > 0.6
	_update_slip(dt, total_speed, target, turning)
	_update_fall(dt, target)
	falling = fall_time >= 0.0
	var speed := maxf(total_speed, TURN_SPEED_FLOOR)
	var lean_want := 0.0
	if turning and not falling:
		lean_want = clampf(atan(speed * HEADING_GAIN * (target - heading) / TURN_GRAVITY), -LEAN_MAX, LEAN_MAX)
		# 低速のふらつきと、ペダルをふむたびの小さな振れ（こぐ周期で左右へ）。
		var slow := 1.0 - smoothstep(1.0, WOBBLE_SPEED, total_speed)
		var wobble := maxf(slow, _launch / LAUNCH_TIME * 0.7)
		lean_want += WOBBLE_LEAN * wobble * (0.6 * sin(_time * 5.3) + 0.4 * sin(_time * 8.9 + 1.3))
		if coast < 0.5 and standing < 0.5:
			lean_want -= PEDAL_LEAN * cos(rig.crank_angle)
	# 傾きは、ばねのように遅れて付いていく（細かく刻んで計算する）。
	var steps := maxi(1, ceili(dt * 120.0))
	var step := dt / float(steps)
	for _i: int in range(steps):
		_lean_accel = LEAN_FREQUENCY * LEAN_FREQUENCY * (lean_want - lean) - 2.0 * LEAN_DAMPING * LEAN_FREQUENCY * _lean_rate
		_lean_rate += _lean_accel * step
		lean += _lean_rate * step
		# 倒れているぶんだけ、向きが変わる（倒れないと曲がれない）。
		if turning and not falling:
			heading += TURN_GRAVITY * tan(lean) / speed * step
	if not turning or falling:
		# 止まっている・下がっている・倒れているあいだは、ゆっくり向きを合わせる。
		heading = move_toward(heading, target, dt * (2.5 if (want_back or falling) else 1.4))
	heading = clampf(heading, -HEADING_MAX_SLOW, HEADING_MAX_SLOW)

	# --- 車輪とクランク --------------------------------------------------------
	# 車輪は、車体の向いている向きへ進んだぶんだけ回る。
	var along := ground_speed * cos(heading) + side_speed * sin(heading)
	var distance := along * dt
	_back_speed = -along if want_back else 0.0
	if backing > 0.0:
		var stride := lerpf(BACK_STRIDE_SLOW, BACK_STRIDE_FAST, clampf(absf(along) / 7.0, 0.0, 1.0))
		_step_phase = fposmod(_step_phase + absf(distance) / stride, 1.0)
	if not grounded or want_coast or want_back or falling or hit:
		# 空中・空走・下がる：ペダルを水平にそろえる（フリーホイールなので、こがなくても車輪は回る）。
		rig.advance(distance, false)
		var level := 0.0 if absf(angle_difference(rig.crank_angle, 0.0)) <= PI * 0.5 else PI
		rig.crank_angle = wrapf(rig.crank_angle + clampf(angle_difference(rig.crank_angle, level), -LEVEL_CRANK_SPEED * dt, LEVEL_CRANK_SPEED * dt), 0.0, TAU)
	elif want_down or foot_down > 0.5:
		# 止まる：こぎ出しの位置までペダルを逆回しで戻す。
		rig.advance(distance, false)
		var ahead := wrapf(rig.crank_angle - READY_CRANK, 0.0, TAU)
		rig.crank_angle = wrapf(rig.crank_angle - minf(ahead, READY_CRANK_SPEED * dt), 0.0, TAU)
	else:
		rig.advance(distance, along > 0.4)

	# --- ハンドル --------------------------------------------------------------
	# 切れ角 = 曲がるぶん（軸距 × 向きの変わる速さ ÷ 速さ）＋ 逆操舵（車体を倒す加速の逆向き）。
	var steer_target := 0.0
	if turning and not falling:
		var yaw_rate := TURN_GRAVITY * tan(lean) / speed
		steer_target = atan(WHEELBASE * yaw_rate / speed) * STEER_GAIN
		steer_target += clampf(-COUNTERSTEER_GAIN * _lean_accel / (speed * speed), -COUNTERSTEER_MAX, COUNTERSTEER_MAX)
	# 止まって倒すと、前輪は倒した側（左）へ切れ込む。
	steer_target += FLOP_STEER * smoothstep(0.0, 1.0, foot_down)
	if backing > 0.0 and not hit:
		# 下がるときはハンドルが落ち着かない（キャスターが逆向きに働く）。
		steer_target += deg_to_rad(5.0) * backing * sin(_step_phase * TAU)
	if falling:
		# 滑った前輪は、倒れた側へ切れ込む。
		steer_target = fall_side * deg_to_rad(22.0) * _fall_amount()
	if hit:
		steer_target += _hit_side * HIT_STEER * _pulse(hit_elapsed, 0.0, 0.05, 0.14, 0.55)
	steer_target = clampf(steer_target, -MamachariRig.MAX_STEER, MamachariRig.MAX_STEER)
	steer = lerpf(steer, steer_target, 1.0 - exp(-dt * STEER_FOLLOW))
	rig.steer = steer
	rig.stand = 0.0
	var squeeze := 1.0 if ((braking_now or want_down) and not want_back) else 0.0
	rig.brake_left = move_toward(rig.brake_left, squeeze, dt * 8.0)
	rig.brake_right = move_toward(rig.brake_right, squeeze, dt * 8.0)
	rig.saddle_sag = clampf(land * 1.3, 0.0, 1.0) * (1.0 - maxf(standing, air))
	_update_bell(dt)

	# --- 前後の傾き ------------------------------------------------------------
	# ブレーキで前へ、こぎ出しで後ろへ。ばねで行き過ぎてから戻る。
	var pitch_want := BRAKE_DIVE * brake - LAUNCH_SQUAT * (_launch / LAUNCH_TIME)
	if not grounded:
		pitch_want = 0.0
	_pitch_rate += (PITCH_FREQUENCY * PITCH_FREQUENCY * (pitch_want - _pitch) - 2.0 * PITCH_DAMPING * PITCH_FREQUENCY * _pitch_rate) * dt
	_pitch += _pitch_rate * dt
	# 跳んでいるあいだは、上がるときに前輪が上がり、下りるときに前が下がる。
	_air_pitch = 0.0 if grounded else clampf(-rise * 0.035, -0.28, 0.2)
	if not grounded:
		_pitch = 0.0
		_pitch_rate = 0.0

	_place_rig()
	rig.apply()


## 乗り手の姿勢を作るための値（MamachariRider.apply の pose）。
func pose() -> Dictionary:
	var fall := _fall_amount()
	var stop := smoothstep(0.0, 1.0, foot_down)
	var hit := hit_elapsed >= 0.0
	# 体の傾き：曲がるときは車体と一緒に倒れる。立ちこぎの振りには付いていかず、止まったとき・倒れたときは少しだけ。
	var body_roll := -lean + _stop_lean() * 0.35 - fall_side * FALL_LEAN * fall * 0.28
	var left_fall := fall if fall_side > 0.0 else 0.0
	var right_fall := fall if fall_side < 0.0 else 0.0
	var step_left := _back_step(0.0)
	var step_right := _back_step(0.5)
	var left_pos := STOP_FOOT.lerp(Vector2(BACK_FOOT_SIDE, step_left.x), backing).lerp(FALL_FOOT, left_fall)
	var right_pos := Vector2(BACK_FOOT_SIDE, step_right.x).lerp(FALL_FOOT, right_fall)
	var left_ground := maxf(maxf(foot_down, backing), left_fall)
	var right_ground := maxf(backing, right_fall)
	return {
		"body_basis": Basis.from_euler(Vector3(_ground_pitch() + _air_pitch, yaw + heading + _extra_yaw(), body_roll)),
		"standing": standing,
		"foot_down": foot_down,
		"air": air,
		"land": land,
		# サドルの前へ降りて立つ度合いと、腰を寄せる側（+1 = 左）・下げる量。
		"straddle": maxf(maxf(foot_down, backing), fall),
		"straddle_side": clampf(stop * (1.0 - backing) + fall_side * fall, -1.0, 1.0),
		"hip_drop": maxf(BACK_HIP_DROP * backing, FALL_HIP_DROP * fall),
		# 地面につく足：度合い・位置（横, 前）・持ち上げる高さ。
		"ground_left": left_ground,
		"ground_right": right_ground,
		"ground_left_pos": left_pos,
		"ground_right_pos": right_pos,
		"lift_left": STOP_FOOT_LIFT * sin(PI * foot_down) * (1.0 - backing) + step_left.y * backing,
		"lift_right": step_right.y * backing,
		# 空走（ペダルを止めて力を抜く）・ブレーキで腕をつっぱる・こぐたびの上体の揺れ。
		"coast": coast,
		"brace": brake,
		"rock": sin(rig.crank_angle) * (1.0 - coast) * (1.0 - air),
		# 壁にぶつかった：前へ投げ出される → のけぞる。
		"lurch": _pulse(hit_elapsed, 0.0, 0.07, 0.15, 0.36) if hit else 0.0,
		"recoil": _pulse(hit_elapsed, 0.2, 0.36, 0.5, 0.9) if hit else 0.0,
		# 下がるときは、後ろをふり返る。
		"look_back": backing * (0.0 if hit else 1.0) * clampf(_back_speed / 1.5, 0.0, 1.0),
		# ベルを弾く親指。
		"thumb": rig.bell,
	}


## 進む向きへ車体を向けたい角度。
func _heading_target(ground_speed: float, side_speed: float, total_speed: float, grounded: bool, stopped: bool) -> float:
	if not grounded:
		return heading
	if stopped or total_speed < 0.6:
		return 0.0
	if ground_speed < -BACK_SPEED:
		# 下がるときは後輪が先に行くので、横へ動くぶんだけ、前を逆へ振る。
		return clampf(-atan2(side_speed, -ground_speed) * 0.5, -deg_to_rad(25.0), deg_to_rad(25.0))
	var slow := 1.0 - smoothstep(0.8, 3.0, maxf(ground_speed, 0.0))
	var limit := lerpf(HEADING_MAX, HEADING_MAX_SLOW, slow)
	return clampf(atan2(side_speed, maxf(ground_speed, 0.0)), -limit, limit)


## タイヤの滑り：曲がるのに要る横向きの力が、タイヤの出せる力を超えたぶんをためる。
func _update_slip(dt: float, total_speed: float, target: float, turning: bool) -> void:
	_fall_cooldown = maxf(0.0, _fall_cooldown - dt)
	slip *= exp(-dt * SLIP_RECOVERY)
	# 倒れているあいだと、立て直した直後は数えない。
	if not turning or fall_time >= 0.0 or _fall_cooldown > 0.0:
		return
	var demand := total_speed * HEADING_GAIN * minf(absf(target - heading), SLIP_ERROR_MAX)
	var grip := TURN_GRAVITY * tan(LEAN_MAX)
	var excess := maxf(0.0, demand - grip)
	slip += excess / maxf(total_speed, TURN_SPEED_FLOOR) * dt
	# 倒れるのは、いままさに無理な曲がり方をしているときだけ。
	if slip > SLIP_FALL and excess > 0.0:
		fall_time = 0.0
		fall_side = 1.0 if target >= heading else -1.0
		fall_started = true
		slip = 0.0


func _update_fall(dt: float, _target: float) -> void:
	if fall_time < 0.0:
		return
	var before := fall_time
	fall_time += dt
	if before < FALL_IMPACT_TIME and fall_time >= FALL_IMPACT_TIME:
		fall_impact = true
	# 倒れているあいだは、ふつうの傾きの計算を止める。
	lean = move_toward(lean, 0.0, dt * 3.0)
	_lean_rate = 0.0
	_lean_accel = 0.0
	if fall_time >= FALL_DURATION:
		fall_time = -1.0
		_fall_cooldown = FALL_COOLDOWN


## 倒れている度合い（0 = 立っている、1 = 倒れきった）。倒れて、地面で少しはね、引き起こす。
func _fall_amount() -> float:
	if fall_time < 0.0:
		return 0.0
	var down := smoothstep(0.0, FALL_IMPACT_TIME, fall_time) * (1.0 - smoothstep(0.62, FALL_DURATION - 0.1, fall_time))
	var bounce := 0.07 * sin(clampf((fall_time - FALL_IMPACT_TIME) / 0.22, 0.0, 1.0) * PI)
	return clampf(down - bounce, 0.0, 1.0)


func _extra_yaw() -> float:
	var extra := fall_side * FALL_YAW * _fall_amount()
	if hit_elapsed >= 0.0:
		extra += _hit_side * HIT_YAW * _pulse(hit_elapsed, 0.0, 0.08, 0.3, 0.8)
	return extra


## 地面に付いているあいだの前後の傾き（正 = 前が下がる）。
func _ground_pitch() -> float:
	var pitch := _pitch
	if hit_elapsed >= 0.0:
		pitch += HIT_PITCH * _pulse(hit_elapsed, 0.0, 0.07, 0.13, 0.4)
	return pitch


## 立ちこぎの振り：右足でふみ込むあいだ（右のペダルが前）は左へ、左足のときは右へ倒す。こぎ出しは大きく振る。
func _sway() -> float:
	return -SWAY_MAX * (1.0 + 0.35 * _launch / LAUNCH_TIME) * standing * cos(rig.crank_angle)


## 止まって左足をつくときの傾き（乗り手の左 = +X へ）。
func _stop_lean() -> float:
	return -FOOT_DOWN_LEAN * smoothstep(0.0, 1.0, foot_down)


## 自転車を置く。前が下がるときは前輪の接地点、上がるときは後輪の接地点を中心に傾ける。
func _place_rig() -> void:
	var ground_pitch := _ground_pitch()
	var roll := -lean + _sway() + _stop_lean() - fall_side * FALL_LEAN * _fall_amount()
	var turn := yaw + heading + _extra_yaw()
	rig.rotation = Vector3(ground_pitch + _air_pitch, turn, roll)
	var contact := MamachariRig.FRONT_CONTACT if ground_pitch >= 0.0 else -MamachariRig.REAR_CONTACT
	var pivot := Vector3(0.0, 0.0, contact * MamachariRig.MODEL_SCALE)
	var offset := Basis(Vector3.UP, turn) * (pivot - Basis(Vector3.RIGHT, ground_pitch) * pivot)
	rig.position = base_position + offset + Vector3.DOWN * (LAND_SINK * land)
	rig.floor_y = base_position.y


## 足で蹴って下がるときの、足の位置（x = 前後。m）と持ち上げる高さ（y）。offset は左右の足の位相のずれ。
## 地面についた足はその場に残るので、下がる車体から見ると前へ流れる。離したら、後ろへ運んでまた置く。
func _back_step(offset: float) -> Vector2:
	var phase := fposmod(_step_phase + offset, 1.0)
	if phase < 0.6:
		return Vector2(lerpf(-BACK_FOOT_REACH, BACK_FOOT_REACH, phase / 0.6), 0.0)
	var swing := (phase - 0.6) / 0.4
	return Vector2(lerpf(BACK_FOOT_REACH, -BACK_FOOT_REACH, smoothstep(0.0, 1.0, swing)), BACK_FOOT_LIFT * sin(PI * swing))


func _update_bell(dt: float) -> void:
	if _bell_time < 0.0:
		rig.bell = move_toward(rig.bell, 0.0, dt * 12.0)
		return
	_bell_time += dt
	var first := sin(clampf(_bell_time / BELL_FLICK, 0.0, 1.0) * PI)
	var second := sin(clampf((_bell_time - BELL_SECOND) / BELL_FLICK, 0.0, 1.0) * PI)
	rig.bell = maxf(first, second)
	if _bell_time > BELL_SECOND + BELL_FLICK:
		_bell_time = -1.0


## rise_start より前は 0、rise_end〜fall_start は 1、fall_end で 0 に戻る。
static func _pulse(t: float, rise_start: float, rise_end: float, fall_start: float, fall_end: float) -> float:
	return smoothstep(rise_start, rise_end, t) * (1.0 - smoothstep(fall_start, fall_end, t))
