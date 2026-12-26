extends Node

## Keeps player 1 alive by steering into the correct door, through simulated key input
## (Input.parse_input_event with KEY_A / KEY_D, the keys GameWorld._process reads with
## Input.is_key_pressed). A raises player_x, D lowers it.
## Door centres: QuizGameState.is_within_door() (tuning.left_door_x / right_door_x for two
## doors, tuning.door4_xs for four); the right door is current_quiz.a.
## After a correct answer the next quiz is already current while the player is still in the
## door, so the steering waits until the player has cleared the previous wall.
## rush (default on): like a player who knows the answer, hold W (run ahead on the conveyor)
## whenever no sideways move is needed. A cadence of ~3 s per wall instead of the planner's
## reading time (~10 s for grade 3), so 40+ walls fit in a few minutes.

const DEADBAND := 0.25
const CLEAR_MARGIN := 0.8
const RESEND_AFTER_FRAMES := 3

var enabled := false
var rush := true
## 0 = always the correct door. N = every Nth wall steer into a wrong door (ocean, sharks, HP loss).
var wrong_every := 0
var wrong_targets := 0
## >= 0: from this wall on, run off the side of the floor into the sea (the shark attack).
var ocean_at := -1
## 2 人目も正しいドアへ動かす（矢印キー。←で player2_x が増え、→で減る）。2 人が同じドアに入れるよう、
## ドアの中心から SIDE_OFFSET だけ左右に分かれて立つ。p2_wrong_wall の壁だけ、2 人目はわざと違うドアへ行く
## （HP が減って、2 人ともゴールしたうえで 1 人目が勝つ）。
var p2_enabled := false
var p2_wrong_wall := -1
const SIDE_OFFSET := 0.6
## 2 人目が脱落して幽霊のサメに乗ったあと、突進（右 Ctrl を長押しして離す）をくり返す。
## 人が遊ぶと必ず出る演出（溜め・突進・当たり・戻りのポータル）を、計測でも出すため。
var p2_ghost_charge := false
var ghost_charges := 0
const GHOST_CHARGE_PERIOD := 3.2
const GHOST_CHARGE_HOLD := 1.3
var _ghost_charge_clock := 0.0
var _right_ctrl := false
var steering_frames := 0
var targets_set := 0
var resends := 0

var _down := {KEY_A: false, KEY_D: false, KEY_W: false, KEY_LEFT: false, KEY_RIGHT: false, KEY_UP: false}
var _mismatch := {KEY_A: 0, KEY_D: 0, KEY_W: 0, KEY_LEFT: 0, KEY_RIGHT: 0, KEY_UP: 0}
var _last_target_wall := -1
var _last_wrong_wall := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func set_enabled(value: bool) -> void:
	enabled = value
	if not value:
		release_all()


func release_all() -> void:
	for key: int in _down.keys():
		_send(key, false)
		_down[key] = false
	_ghost_charge(0.0, false)


func _send(key: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key as Key
	event.physical_keycode = key as Key
	event.pressed = pressed
	Input.parse_input_event(event)


func _set_key(key: int, pressed: bool) -> void:
	if bool(_down[key]) != pressed:
		_down[key] = pressed
		_mismatch[key] = 0
		_send(key, pressed)
		return
	# Re-assert the key if the engine dropped it (e.g. the window lost focus).
	if Input.is_key_pressed(key as Key) != pressed:
		_mismatch[key] = int(_mismatch[key]) + 1
		if int(_mismatch[key]) >= RESEND_AFTER_FRAMES:
			_mismatch[key] = 0
			resends += 1
			_send(key, pressed)
	else:
		_mismatch[key] = 0


static func door_x(gs: QuizGameState, door: int) -> float:
	var t := gs.tuning
	if gs.num_choices == 4:
		return t.door4_xs[clampi(door, 0, t.door4_xs.size() - 1)]
	return t.left_door_x if door == 0 else t.right_door_x


func _process(_delta: float) -> void:
	if not enabled:
		return
	var gs: QuizGameState = QuizManager.game_state
	var playing := gs != null and not get_tree().paused and gs.game_state == Constants.STATE_PLAYING and gs.current_quiz != null
	_steer(gs, 1, playing and gs.p1_alive)
	if p2_enabled:
		_steer(gs, 2, playing and gs.num_players == 2 and gs.p2_alive)
	if p2_ghost_charge:
		_ghost_charge(_delta, playing and gs.num_players == 2 and gs.p1_alive and not gs.p2_alive)


func _ghost_charge(delta: float, active: bool) -> void:
	var hold := false
	if active:
		_ghost_charge_clock += delta
		var t := fmod(_ghost_charge_clock, GHOST_CHARGE_PERIOD)
		hold = t >= GHOST_CHARGE_PERIOD - GHOST_CHARGE_HOLD
	else:
		_ghost_charge_clock = 0.0
	if hold == _right_ctrl:
		return
	_right_ctrl = hold
	if hold:
		ghost_charges += 1
	# GameWorld は「右の」Ctrl だけを 2 人目のジャンプ（幽霊の突進）として読む。
	var event := InputEventKey.new()
	event.keycode = KEY_CTRL
	event.physical_keycode = KEY_CTRL
	event.location = KEY_LOCATION_RIGHT
	event.pressed = hold
	Input.parse_input_event(event)


## player 1 は A / D / W、player 2 は ← / → / ↑。active でなければキーを離す。
func _steer(gs: QuizGameState, player: int, active: bool) -> void:
	var keys: Array = [KEY_A, KEY_D, KEY_W] if player == 1 else [KEY_LEFT, KEY_RIGHT, KEY_UP]
	var want := 0
	if active:
		var t := gs.tuning
		var previous_wall_z := t.wall_start_z + float(gs.current_wall_index - 1) * t.wall_spacing
		var z := gs.player_z if player == 1 else gs.player2_z
		var x := gs.player_x if player == 1 else gs.player2_x
		var cleared := gs.current_wall_index == 0 or z > previous_wall_z + CLEAR_MARGIN
		if cleared:
			var target := gs.current_quiz.a
			if player == 1:
				if _last_target_wall != gs.current_wall_index:
					_last_target_wall = gs.current_wall_index
					targets_set += 1
				if wrong_every > 0 and gs.current_wall_index % wrong_every == wrong_every - 1:
					target = (target + 1) % maxi(gs.num_choices, 2)
					if _last_wrong_wall != gs.current_wall_index:
						_last_wrong_wall = gs.current_wall_index
						wrong_targets += 1
			elif p2_wrong_wall >= 0 and gs.current_wall_index == p2_wrong_wall:
				target = (target + 1) % maxi(gs.num_choices, 2)
			var side := 0.0
			if p2_enabled and gs.num_players == 2:
				side = SIDE_OFFSET if player == 1 else -SIDE_OFFSET
			var err := door_x(gs, target) + side - x
			if player == 1 and ocean_at >= 0 and gs.current_wall_index >= ocean_at:
				err = 100.0
			if err > DEADBAND:
				want = 1
			elif err < -DEADBAND:
				want = -1
	if player == 1 and want != 0:
		steering_frames += 1
	_set_key(int(keys[0]), want == 1)
	_set_key(int(keys[1]), want == -1)
	_set_key(int(keys[2]), active and rush and want == 0)


func report() -> Dictionary:
	return {"rush": rush, "wrong_every": wrong_every, "wrong_targets": wrong_targets, "steering_frames": steering_frames, "targets_set": targets_set, "key_resends": resends,
		"ghost_charges": ghost_charges}
