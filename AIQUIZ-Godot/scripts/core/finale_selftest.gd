extends Node

## 結果発表の自己診断。別の PC で「どの条件なら結果発表が最後まで動くか」を、人が遊ばずに確かめる。
## 起動の引数（-- の後ろ）に --finale_selftest=<名前> があるときだけ、GameManager がこのノードを足す：
##   メニューが出るのを待つ → 2 人プレイ・10 問モードで試合を始める → 筋書きどおりに 2 人を動かす →
##   結果発表が終わったらゲームを終える（終了コード 0）。
## 筋書き（--selftest_scenario=）：
##   goal（指定なし）：1 人目は正解のドアへ動かし、2 人目は動かさない。1 人目がゴールして結果発表になる。
##   both_out[:<P1>,<P2>]：2 人とも脱落して終わる（投げ縄の演出 → 2 人とも幽霊で結果発表）。その人が、
##     何枚目の壁（0 始まり）からわざと不正解のドアへ行くかを並べる。指定なしは 3,0：2 人目が先にハートを
##     3 つ失って脱落し、1 人目は 3 問正解してから同じように脱落する（1 人目の勝ち）。
## ウィンドウ（--selftest_window=）：max（最大化）／full（全画面）／<幅>x<高さ>。指定なしは起動時のまま。
## 描画倍率の自動調整（--selftest_budget_ms=）：1 フレームに GPU が使ってよい時間。大きな値（1000 など）に
##   すると、自動調整は倍率を下げなくなる（GraphicsQuality.adaptive_budget_override_ms）。
## 切り分け（--selftest_probe=、コンマ区切り）：結果発表のあいだだけ、描画の設定や場面の一部を変える。
##   lod_coarse／lod_fine（メッシュの細かさの切り替えを粗いほうへ／いつもいちばん細かく）、msaa0、no_smaa、
##   no_ssao、no_glow、no_shadow、unshaded、hide:<ノード名。* が使える>、dump（場面の一覧をログに書く）、
##   edge:<横縦比>（その横縦比の画面でだけ視野に入るもの＝16:9 では映らないものを、判定の前後で書き出す）、
##   led_far（ゴールの掲示板の LED のシェーダーに、掲示板のいちばん細かい絵を読ませない）、
##   led_info（掲示板までの距離と、LED のシェーダーが選ぶ絵の細かさを、判定の前後で書き出す）、
##   led_copy（LED のシェーダーに、掲示板の SubViewport そのものではなく、同じ大きさの写しを読ませる）、
##   led_touch（LED の材質の明るさを、毎フレーム同じ値で設定し直す＝描き方は変えず、材質の更新だけ起こす）、
##   led_near（結果発表の最初から、LED のシェーダーにいちばん細かい絵を読ませる）、
##   led_pin:<段>[@<秒>]（結果発表の <秒> から、掲示板の中心での「絵の細かさの段」を <段> に保つ。
##   1.0 なら、0 段目と 1 段目の境目が掲示板の上に乗り続ける。ウィンドウの大きさに関係なく境目を作れる）、
##   led_old（掲示板の LED を、1.0.9 までの描き方に戻す。対照実験用：境目で GPU が止まって落ちるのが正しい結果）。
## 途中で進まなくなったら、どこで止まったかを書いて終了コード 3 で終える。固まって落ちたときは OS が
## プロセスを止めるので、呼び出した側（tools/release/finale_diag/run_diag.ps1）が終了コードと足あと
## （user://logs/finale_trace.log）から見分ける。
## 試す条件は scripts/core/finale_safety.gd の指定で変える
## （--finale_safety= / --finale_skip= / --finale_early= / --finale_firework=）。
##
## 守ること：
##   - プレイヤーの設定は書き換えない（設定の保存先を user://logs/selftest_settings.json に向ける）
##   - 通信しない（通信先を閉じたポートへ向け、問題はオフラインの問題バンクから出す）
##   - 異常終了の見張り（CrashSentinel）は動かさない：わざと落ちる条件を試すので、画質も安全レベルも変えさせない
##   - 試合が書く記録（戦績など）は、呼び出した側が始める前に写しを取り、終わったら戻す
## 進み具合は user://logs/selftest_status.json に書く。起動（読み込み画面）のどの段階にいるかも書き、
## 段階が STARTUP_STALL_SECONDS のあいだ進まなければ、そこで打ち切る（呼び出した側が 1 回だけやり直す）。
## 途中で終えて調べるとき：--selftest_stop=menu（メニューで終える）／playing（試合が始まって 12 秒で終える）／
## ceremony:<秒>（結果発表が始まってその秒数で終える）。終了のしかたの不具合を切り分けるためのもの。

const FinaleSafety = preload("res://scripts/core/finale_safety.gd")
const QualityRules = preload("res://scripts/core/graphics_quality.gd")

## 1.0.9 までの、ゴールの掲示板の LED のシェーダー（shaders/goal_stand_scoreboard_led.gdshader の古い版）。
## 絵の細かさの段を、ピクセルごとの if で選んで texture() で読む。0 段目と 1 段目の境目が掲示板に乗ると、
## NVIDIA の GPU が止まってゲームが落ちた。--selftest_probe=led_old のときだけ使う（別の PC で、原因が同じかを
## 確かめる対照実験）。ふだんのゲームでは使わない。
const OLD_LED_SHADER := """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform sampler2D board : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip1 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip2 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip3 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip4 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip5 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip6 : source_color, filter_linear, repeat_disable;
uniform sampler2D board_mip7 : source_color, filter_linear, repeat_disable;
uniform vec2 board_size = vec2(1400.0, 600.0);
uniform vec2 leds = vec2(448.0, 192.0);
uniform vec2 module_leds = vec2(32.0, 32.0);
uniform float energy = 2.2;
uniform float black_level = 0.012;
uniform float dot_radius = 0.36;

vec3 board_level(int level, vec2 uv) {
	if (level <= 0) {
		return texture(board, uv).rgb;
	} else if (level == 1) {
		return texture(board_mip1, uv).rgb;
	} else if (level == 2) {
		return texture(board_mip2, uv).rgb;
	} else if (level == 3) {
		return texture(board_mip3, uv).rgb;
	} else if (level == 4) {
		return texture(board_mip4, uv).rgb;
	} else if (level == 5) {
		return texture(board_mip5, uv).rgb;
	} else if (level == 6) {
		return texture(board_mip6, uv).rgb;
	}
	return texture(board_mip7, uv).rgb;
}

vec3 filtered_board(vec2 uv, vec2 du, vec2 dv) {
	float footprint = max(length(du * board_size), length(dv * board_size));
	float lod = clamp(log2(max(footprint, 1e-4)), 0.0, 7.0);
	int level = int(floor(lod));
	vec3 a = board_level(level, uv);
	vec3 b = board_level(min(level + 1, 7), uv);
	return mix(a, b, fract(lod));
}

void fragment() {
	vec2 du = dFdx(UV);
	vec2 dv = dFdy(UV);
	vec2 grid = UV * leds;
	vec2 cell = floor(grid);
	vec2 local = fract(grid);

	vec2 fw = fwidth(grid);
	float led_fw = max(max(fw.x, fw.y), 1e-4);
	float px = 1.0 / led_fw;
	float resolve = smoothstep(3.0, 6.0, px);
	vec3 smooth_color = filtered_board(UV, du, dv);
	vec3 color = smooth_color;
	float mask = 1.0;
	if (resolve > 0.0) {
		vec3 led_color = texture(board, (cell + 0.5) / leds).rgb;
		float coverage = 3.14159 * dot_radius * dot_radius;
		float d = length(local - 0.5);
		float edge = max(0.06, led_fw);
		float dots = (1.0 - smoothstep(dot_radius - edge, dot_radius + edge, d)) / coverage;

		vec2 m = fract(grid / module_leds) * module_leds;
		vec2 to_edge = min(m, module_leds - m);
		float seam_dist = min(to_edge.x, to_edge.y);
		float seam = 1.0 - smoothstep(0.2, 0.2 + max(led_fw, 0.05), seam_dist);
		mask = mix(1.0, dots * (1.0 - seam * 0.85), resolve);
		color = mix(smooth_color, led_color, resolve);
	}

	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float angle = mix(0.55, 1.0, smoothstep(0.1, 0.8, facing));
	ALBEDO = vec3(black_level);
	ROUGHNESS = 0.28;
	SPECULAR = 0.45;
	METALLIC = 0.0;
	EMISSION = color * mask * energy * angle;
}
"""

const STATUS_PATH := "user://logs/selftest_status.json"
const SETTINGS_PATH := "user://logs/selftest_settings.json"
const PLAYER_SETTINGS_PATH := "user://settings.json"
const MENU_PATH := "res://ui/main_menu.tscn"
const BLOCKED := {
	"PROXY_URL": "http://127.0.0.1:9",
	"FIREBASE_DB_URL": "http://127.0.0.1:9",
	"RELAY_SERVER_URL": "ws://127.0.0.1:9",
}
## 終了コード：0＝結果発表が最後まで動いた、3＝途中で進まなくなった（固まって落ちたのではない）。
const EXIT_OK := 0
const EXIT_STUCK := 3
## これ以上かかったら、どこにいても打ち切る。
const WATCHDOG_SECONDS := 900.0
const DEADBAND := 0.25
const CLEAR_MARGIN := 0.8
const RESEND_AFTER_FRAMES := 3
## 横のキーを押しているのに、これだけの時間 x が変わらなければ、いったん離して押し直す。
const REPRESS_AFTER_MSEC := 300
const STILL_EPSILON := 0.002
const KEYS: Array[int] = [KEY_A, KEY_D, KEY_W, KEY_LEFT, KEY_RIGHT, KEY_UP]
## その人の [x が増える向き、x が減る向き、前へ走る] のキー。
const PLAYER_KEYS := {1: [KEY_A, KEY_D, KEY_W], 2: [KEY_LEFT, KEY_RIGHT, KEY_UP]}
## _wrong_from の値：いつも正解のドアへ行く／動かさない。
const ALWAYS_RIGHT := 1 << 20
const NOT_STEERED := -1
## 正解する人が、わざと外す相手の後ろをついて行く間隔（m）。離れすぎると、後ろから追うのこぎりに捕まる。
const FOLLOW_GAP := 1.6
const STARTUP_SCRIPT := "res://scripts/ui/startup_loading.gd"
## 読み込み画面の段階（文言と進み具合）がこの秒数変わらなければ、止まったと見る。
const STARTUP_STALL_SECONDS := 150.0
const STARTUP_LIMIT_SECONDS := 420.0

var _label := ""
var _phase := "boot"
var _started_ms := 0
var _steering := false
var _finished := false
var _gs: Variant = null
var _down := {}
var _mismatch := {}
var _walls_seen := 0
var _scenario := "goal"
## その人が、何枚目の壁（0 始まり）からわざと不正解のドアへ行くか。
var _wrong_from := {1: ALWAYS_RIGHT, 2: NOT_STEERED}
## 試合の経過（ハートが減った・脱落した）。終わりに selftest_status.json へ書く。
var _match_log: Array[String] = []
var _seen_hp := {1: -1, 2: -1}
## 動けないときの見張り：その人が最後に動いた（か、ねらいが変わった）時刻・そのときの x とねらい。
var _moved_ms := {1: 0, 2: 0}
var _moved_x := {1: 0.0, 2: 0.0}
var _moved_want := {1: 0, 2: 0}
## 押し直した回数と、道をゆずった回数。_yield_wall は、その人が道をゆずっている壁。
var _represses := 0
var _yields := 0
var _yield_wall := {1: -1, 2: -1}
var _seen_alive := {1: true, 2: true}
## 切り分け（--selftest_probe=）。結果発表のあいだ、毎フレームかけ直す（画質の設定が上書きしても戻す）。
var _probes: PackedStringArray = []
var _probe_once := {}
var _probe_frames := 0


# ------------------------------------------------------------------ 起動のときの準備（GameManager が呼ぶ）

## 自己診断で起動されたか。その回の名前（結果の見出しになる）。普通の起動では空。
static func label() -> String:
	var text := _argument("--finale_selftest", "")
	return text


static func _argument(argument_name: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(argument_name + "="):
			var text := argument.get_slice("=", 1).strip_edges()
			return text if not text.is_empty() else fallback
	return fallback


## プレイヤーの設定の写しで遊ぶ（画質は決まった値で固定。チュートリアルの案内は出さない）。
## GameManager が設定を読む前に呼ぶ。
static func prepare_settings(game_manager: Node) -> void:
	var settings := {}
	if FileAccess.file_exists(PLAYER_SETTINGS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLAYER_SETTINGS_PATH))
		if parsed is Dictionary:
			settings = parsed
	settings["graphics_quality"] = _argument("--selftest_quality", "high")
	settings["graphics_quality_chosen"] = true
	var constants: Dictionary = (game_manager.get_script() as Script).get_script_constant_map()
	settings["tutorial_prompt_seen_version"] = maxi(int(settings.get("tutorial_prompt_seen_version", 0)), int(constants.get("CURRENT_TUTORIAL_VERSION", 0)))
	settings["practice_intro_seen"] = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SETTINGS_PATH.get_base_dir()))
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(settings, "  "))
		file.close()
	game_manager.set("settings_path", SETTINGS_PATH)


## 通信先を閉じたポートへ向ける。GameManager が .env を読んだ後に呼ぶ。
static func block_network() -> void:
	for key: String in BLOCKED.keys():
		OS.set_environment(key, String(BLOCKED[key]))


# ------------------------------------------------------------------ 進める

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = label()
	_started_ms = Time.get_ticks_msec()
	for key: int in KEYS:
		_down[key] = false
		_mismatch[key] = 0
	_read_scenario()
	_apply_window()
	_probes = _argument("--selftest_probe", "").split(",", false)
	var budget := _argument("--selftest_budget_ms", "")
	if budget.is_valid_float() and budget.to_float() > 0.0:
		QualityRules.adaptive_budget_override_ms = budget.to_float()
	print("[FinaleSelftest] %s started (scenario %s, wrong from %s / %s)" % [_label, _scenario, _wrong_from[1], _wrong_from[2]])
	_status("boot")
	call_deferred("_run")


func _run() -> void:
	var game_manager := get_node("/root/GameManager")
	var quiz_manager := get_node("/root/QuizManager")
	var transition := get_node("/root/SceneTransition")
	var stuck := await _wait_for_menu(game_manager, transition)
	if not stuck.is_empty():
		_finish(stuck, EXIT_STUCK)
		return
	_status("menu")
	await _wait_seconds(3.0)
	var stop := _argument("--selftest_stop", "")
	if stop == "menu":
		_finish("ok", EXIT_OK)
		return

	# 2 人プレイ・10 問モード・オフラインの問題で始める。
	var gs: Variant = quiz_manager.get("game_state")
	_gs = gs
	var menu := get_tree().current_scene
	gs.mode = Constants.MODE_TEN
	gs.num_players = 2
	var provider: Variant = quiz_manager.get("provider")
	if provider != null and provider.has_method("set_llm_mode"):
		provider.set_llm_mode("OFFLINE")
	gs.llm_mode = "OFFLINE"
	gs.menu_step = Constants.MENU_STEP_CONFIG
	if menu.has_method("_update_ui"):
		menu.call("_update_ui")
	await _wait_until(func() -> bool:
		if not is_instance_valid(menu):
			return true
		var conveyor: Variant = menu.get("config_conveyor")
		var moving: bool = conveyor != null and is_instance_valid(conveyor) and bool(conveyor.call("is_moving"))
		return not bool(menu.get("_menu_exit_in_progress")) and not moving, 15.0)
	if not is_instance_valid(menu) or not menu.has_method("_on_start_pressed"):
		_finish("menu_gone", EXIT_STUCK)
		return
	menu.call("_on_start_pressed")
	_status("loading_match")
	if not await _wait_until(func() -> bool: return _world() != null, 120.0):
		_finish("world_not_loaded", EXIT_STUCK)
		return
	if not await _wait_until(func() -> bool:
			var world := _world()
			return world != null and str(gs.game_state) == Constants.STATE_WAITING_START and bool(world.call("_can_trigger_start")), 300.0):
		_finish("never_ready_to_start (state %s)" % str(gs.game_state), EXIT_STUCK)
		return
	_status("waiting_start")
	var started := false
	for attempt in range(6):
		await _press_key(KEY_ENTER)
		if await _wait_until(func() -> bool:
				return str(gs.game_state) in [Constants.STATE_COUNTDOWN, Constants.STATE_FLYOVER, Constants.STATE_PLAYING], 3.0):
			started = true
			break
	if not started:
		gs.trigger_start()
	if not await _wait_until(func() -> bool: return str(gs.game_state) == Constants.STATE_PLAYING, 90.0):
		_finish("never_playing (state %s)" % str(gs.game_state), EXIT_STUCK)
		return
	_status("playing")
	_steering = true
	if stop == "playing":
		await _wait_seconds(12.0)
		_finish("ok", EXIT_OK)
		return

	# 結果発表が始まるまで。2 人プレイは、脱落でもゴールでも結果発表になる。
	var reached := await _wait_until(func() -> bool: return str(gs.game_state) == Constants.STATE_RESULT_CEREMONY, 480.0)
	_steering = false
	_release_all()
	if not reached:
		_finish("no_ceremony (state %s, wall %d)" % [str(gs.game_state), int(gs.current_wall_index)], EXIT_STUCK)
		return
	_walls_seen = int(gs.current_wall_index)
	_status("ceremony")
	if stop.begins_with("ceremony:"):
		await _wait_seconds(maxf(0.0, stop.get_slice(":", 1).to_float()))
		_finish("ok", EXIT_OK)
		return
	if not await _wait_until(func() -> bool:
			return str(gs.game_state) in [Constants.STATE_CLEAR, Constants.STATE_GAME_OVER] and not bool(gs.is_elimination_result_pending()), 90.0):
		_finish("ceremony_did_not_end (state %s)" % str(gs.game_state), EXIT_STUCK)
		return
	_status("after_ceremony")
	await _wait_seconds(5.0)
	_finish("ok", EXIT_OK)


func _process(_delta: float) -> void:
	if _finished:
		return
	if float(Time.get_ticks_msec() - _started_ms) / 1000.0 > WATCHDOG_SECONDS:
		_finish("watchdog (phase %s)" % _phase, EXIT_STUCK)
		return
	if _phase == "ceremony" and not _probes.is_empty():
		_apply_probes()
	if not _steering or _gs == null:
		return
	var gs: Variant = _gs
	var playing: bool = not get_tree().paused and str(gs.game_state) == Constants.STATE_PLAYING and gs.current_quiz != null
	for player_index: int in [1, 2]:
		_steer(gs, player_index, playing)
		_note_player(gs, player_index)


## その人を、今の壁で行かせたいドアへ動かす（1 つ目のキーで x が増え、2 つ目で減る。動かなくてよいときは
## 3 つ目のキーで前へ走る）。
func _steer(gs: Variant, player_index: int, playing: bool) -> void:
	var keys: Array = PLAYER_KEYS[player_index]
	var from_wall := int(_wrong_from[player_index])
	var active: bool = playing and from_wall != NOT_STEERED and _alive(gs, player_index)
	var want := 0
	var forward := active
	var wrong := false
	var partner := 3 - player_index
	var wall_index := int(gs.current_wall_index)
	var x := float(gs.player_x) if player_index == 1 else float(gs.player2_x)
	if active:
		var tuning: Variant = gs.tuning
		var z := float(gs.player_z) if player_index == 1 else float(gs.player2_z)
		var previous_wall_z := float(tuning.wall_start_z) + float(wall_index - 1) * float(tuning.wall_spacing)
		# 正解すると、まだ前のドアの中にいるうちに次の問題へ切り替わる。前の壁を抜けるまでは動かさない。
		if wall_index == 0 or z > previous_wall_z + CLEAR_MARGIN:
			wrong = wall_index >= from_wall
			if int(_yield_wall[player_index]) == wall_index:
				# 道をゆずっている壁：横にも前にも動かない（正解のドアへ行く相手に、押されるままになる）。
				forward = false
			else:
				var error := _door_x(gs, _target_door(gs, x, wrong)) - x
				if error > DEADBAND:
					want = 1
				elif error < -DEADBAND:
					want = -1
				# 先に誰かが正解すると、その問題はそこで終わり、相手はハートを失わない。正解する人は、
				# わざと外す相手がこの壁で判定されるまで、相手の少し後ろをついて行く（相手が先に壁に当たる）。
				# 相手が道をゆずっている壁では待たない（相手は前へ走らない）。
				forward = want == 0
				if forward and not wrong and int(_yield_wall[partner]) != wall_index \
						and _partner_still_to_miss(gs, player_index, wall_index):
					var partner_z := float(gs.player2_z) if player_index == 1 else float(gs.player_z)
					forward = z < partner_z - FOLLOW_GAP
	# 横のキーを押しているのに、横へ動いていないとき。
	var now_ms := Time.get_ticks_msec()
	if want == 0 or want != int(_moved_want[player_index]) or absf(x - float(_moved_x[player_index])) > STILL_EPSILON:
		_moved_ms[player_index] = now_ms
		_moved_x[player_index] = x
		_moved_want[player_index] = want
	elif now_ms - int(_moved_ms[player_index]) >= REPRESS_AFTER_MSEC:
		_moved_ms[player_index] = now_ms
		var stamp := float(now_ms - _started_ms) / 1000.0
		if wrong and _partner_goes_right(gs, player_index, wall_index):
			# 2 人は体が触れ合う位置から始まる。正解のドアへ行く相手と向かい合って押し合うと、どちらも動けない
			# （押し合いの引き分け）。わざと外す側が、この壁では道をゆずる。
			_yield_wall[player_index] = wall_index
			_yields += 1
			_log_match("%.1fs wall %d: P%d gave way to P%d (x %.2f)" % [stamp, wall_index, player_index, partner, x])
			want = 0
			forward = false
		else:
			# ゲームは、ダメージで動けないあいだなどに押された横のキーを捨てる。押しっぱなしでは伝わらないので、
			# 人がやるように、いったん離して押し直す（次のフレームで押す）。
			_represses += 1
			if _represses <= 12:
				_log_match("%.1fs wall %d: P%d was not moving (x %.2f): pressed the key again" % [stamp, wall_index, player_index, x])
			var stuck: int = keys[0] if want == 1 else keys[1]
			_send(stuck, false)
			_down[stuck] = false
			return
	_set_key(keys[0], want == 1)
	_set_key(keys[1], want == -1)
	_set_key(keys[2], forward)


func _log_match(line: String) -> void:
	_match_log.append(line)
	print("[FinaleSelftest] %s" % line)


## ハートが減った・脱落したときに、経過を 1 行残す。
func _note_player(gs: Variant, player_index: int) -> void:
	var hp := int(gs.get_player_hp(player_index))
	var alive := _alive(gs, player_index)
	if hp == int(_seen_hp[player_index]) and alive == bool(_seen_alive[player_index]):
		return
	var first := int(_seen_hp[player_index]) < 0
	_seen_hp[player_index] = hp
	_seen_alive[player_index] = alive
	if first:
		return
	var saw: bool = bool(gs.p1_saw_killed) if player_index == 1 else bool(gs.p2_saw_killed)
	var line := "%.1fs wall %d: P%d hp %d%s, score %d:%d" % [
		float(Time.get_ticks_msec() - _started_ms) / 1000.0, int(gs.current_wall_index), player_index, hp,
		"" if alive else (" OUT (saw)" if saw else " OUT"), int(gs.score), int(gs.player2_score)]
	_log_match(line)


func _alive(gs: Variant, player_index: int) -> bool:
	return bool(gs.p1_alive) if player_index == 1 else bool(gs.p2_alive)


## 相手が、この壁で正解のドアへ行くか（動かしていて、生きていて、まだ外す番ではない）。
func _partner_goes_right(gs: Variant, player_index: int, wall_index: int) -> bool:
	var partner := 3 - player_index
	var from_wall := int(_wrong_from[partner])
	return from_wall != NOT_STEERED and wall_index < from_wall and _alive(gs, partner)


## 相手が、この壁でわざと外す番で、まだ判定されていないか。
func _partner_still_to_miss(gs: Variant, player_index: int, wall_index: int) -> bool:
	var partner := 3 - player_index
	var from_wall := int(_wrong_from[partner])
	if from_wall == NOT_STEERED or wall_index < from_wall or not _alive(gs, partner):
		return false
	var judged: bool = int(gs.get("_hp_evaluated_wall")) == wall_index \
		and (int(gs.get_question_evaluated_mask()) & (1 << (partner - 1))) != 0
	return not judged


## 行かせたいドア。正解のドアか、いまの位置にいちばん近い不正解のドア。
func _target_door(gs: Variant, x: float, wrong: bool) -> int:
	var answer := int(gs.current_quiz.a)
	if not wrong:
		return answer
	var best := answer
	var best_distance := INF
	for door: int in range(int(gs.num_choices)):
		if door == answer:
			continue
		var distance := absf(_door_x(gs, door) - x)
		if distance < best_distance:
			best = door
			best_distance = distance
	return best


func _door_x(gs: Variant, door: int) -> float:
	var tuning: Variant = gs.tuning
	if int(gs.num_choices) == 4:
		var xs: Variant = tuning.door4_xs
		return float(xs[clampi(door, 0, xs.size() - 1)])
	return float(tuning.left_door_x) if door == 0 else float(tuning.right_door_x)


func _world() -> Node:
	var scene := get_tree().current_scene
	return scene if scene != null and scene.name == "GameWorld" else null


# ------------------------------------------------------------------ 切り分け（--selftest_probe=）

func _apply_probes() -> void:
	var root := get_tree().root
	var world := _world()
	if world == null:
		return
	_probe_frames += 1
	var environments: Array[Environment] = []
	if root.world_3d != null and root.world_3d.environment != null:
		environments.append(root.world_3d.environment)
	var camera := root.get_camera_3d()
	if camera != null and camera.environment != null:
		environments.append(camera.environment)
	for probe: String in _probes:
		if probe.begins_with("led_pin:"):
			var pin := probe.trim_prefix("led_pin:").split("@")
			var pin_from := float(pin[1]) if pin.size() > 1 else 0.0
			if _gs != null and float(_gs.result_ceremony_elapsed) >= pin_from:
				_pin_led(world, float(pin[0]), probe)
		match probe:
			"led_old":
				var old_material := _led_material(world)
				if old_material != null and not _probe_once.has(probe):
					_probe_once[probe] = true
					var old_shader := Shader.new()
					old_shader.code = OLD_LED_SHADER
					old_material.shader = old_shader
					print("[FinaleSelftest] led_old: the LED face uses the shader of 1.0.9 and earlier from now on")
			"lod_coarse":
				root.mesh_lod_threshold = 8.0
			"lod_fine":
				root.mesh_lod_threshold = 0.0
			"msaa0":
				root.msaa_3d = Viewport.MSAA_DISABLED
			"no_smaa":
				root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			"unshaded":
				root.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
			"no_ssao":
				for environment: Environment in environments:
					environment.ssao_enabled = false
			"no_glow":
				for environment: Environment in environments:
					environment.glow_enabled = false
			"no_shadow":
				if _probe_frames % 6 == 1:
					for light: Node in world.find_children("*", "Light3D", true, false):
						(light as Light3D).shadow_enabled = false
			"led_far":
				var far_material := _led_material(world)
				if far_material != null:
					far_material.set_shader_parameter("board_size", Vector2(2800.0, 1200.0))
			"led_touch":
				var touch_material := _led_material(world)
				if touch_material != null:
					touch_material.set_shader_parameter("energy", touch_material.get_shader_parameter("energy"))
			"led_near":
				var near_material := _led_material(world)
				if near_material != null and not _probe_once.has(probe):
					_probe_once[probe] = true
					near_material.set_shader_parameter("board_size", Vector2(700.0, 300.0))
					print("[FinaleSelftest] led_near: the LED face reads the finest board picture from now on")
			"led_copy":
				var copy_material := _led_material(world)
				if copy_material != null and not _probe_once.has(probe):
					_probe_once[probe] = true
					var board := world.find_child("ScoreboardViewport", true, false) as SubViewport
					if board != null:
						var copy := SubViewport.new()
						copy.name = "ProbeBoardCopy"
						copy.size = board.size
						copy.disable_3d = true
						copy.transparent_bg = false
						copy.render_target_update_mode = SubViewport.UPDATE_ALWAYS
						board.get_parent().add_child(copy)
						var rect := TextureRect.new()
						rect.texture = board.get_texture()
						rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
						rect.stretch_mode = TextureRect.STRETCH_SCALE
						rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
						rect.size = Vector2(board.size)
						copy.add_child(rect)
						copy_material.set_shader_parameter("board", copy.get_texture())
						print("[FinaleSelftest] led_copy: the LED face now reads a copy of the board (%s)" % str(board.size))
			"led_info":
				if _gs != null:
					var now := float(_gs.result_ceremony_elapsed)
					for moment: float in [0.5, 6.0, 6.9, 7.0, 7.05, 7.1, 7.15, 7.2, 7.5, 9.0]:
						var key := "led@%.2f" % moment
						if now >= moment and not _probe_once.has(key):
							_probe_once[key] = true
							_led_info(world, now)
			"dump":
				if not _probe_once.has(probe) and _gs != null and float(_gs.result_ceremony_elapsed) >= 6.0:
					_probe_once[probe] = true
					_dump_scene(world)
			_:
				if probe.begins_with("edge:") and _gs != null:
					var elapsed := float(_gs.result_ceremony_elapsed)
					for moment: float in [6.8, 7.0, 7.1, 7.2, 7.5]:
						var key := "%s@%.1f" % [probe, moment]
						if elapsed >= moment and not _probe_once.has(key):
							_probe_once[key] = true
							_dump_edge(world, probe.trim_prefix("edge:").to_float(), moment)
				if probe.begins_with("hide:") and _probe_frames % 6 == 1:
					for node: Node in world.find_children(probe.trim_prefix("hide:"), "", true, false):
						if node is Node3D:
							(node as Node3D).visible = false
						elif node is CanvasItem:
							(node as CanvasItem).visible = false


## 場面の一覧（世界の直下と、その 1 つ下）：名前・種類・見えているか・中の形・粒子・灯りの数。
func _dump_scene(world: Node) -> void:
	var root := get_tree().root
	print("[FinaleSelftest] dump: viewport lod %.2f msaa %d aa %d scale %.2f mode %d debug %d" % [
		root.mesh_lod_threshold, root.msaa_3d, root.screen_space_aa, root.scaling_3d_scale, root.scaling_3d_mode, root.debug_draw])
	var camera := root.get_camera_3d()
	if camera != null:
		print("[FinaleSelftest] dump: camera %s fov %.1f near %.3f far %.1f" % [str(camera.global_position), camera.fov, camera.near, camera.far])
	for child: Node in world.get_children():
		print("[FinaleSelftest] dump: %s" % _dump_line(child))
		if child.get_child_count() <= 40:
			for inner: Node in child.get_children():
				print("[FinaleSelftest] dump:     %s" % _dump_line(inner))


func _led_material(world: Node) -> ShaderMaterial:
	var stand := world.find_child("GoalStand", true, false)
	return stand.get("_led_material") as ShaderMaterial if stand != null else null


## 掲示板の中心で、LED のシェーダーが選ぶ「絵の細かさの段」が lod になるように、board_size を毎フレーム合わせる。
func _pin_led(world: Node, lod: float, probe: String) -> void:
	var stand := world.find_child("GoalStand", true, false)
	var camera := get_tree().root.get_camera_3d()
	var material := _led_material(world)
	if stand == null or camera == null or material == null or not stand.has_method("screen_frame"):
		return
	var frame: Dictionary = stand.call("screen_frame")
	if frame.is_empty():
		return
	var depth := (camera.global_transform.affine_inverse() * (frame["center"] as Vector3)).z * -1.0
	var pixels_per_meter := float(get_tree().root.size.y) / (2.0 * maxf(depth, 0.01) * tan(deg_to_rad(camera.fov) * 0.5))
	var footprint := (1400.0 / float(frame["width"])) / pixels_per_meter
	var width := 1400.0 * pow(2.0, lod) / maxf(footprint, 0.0001)
	material.set_shader_parameter("board_size", Vector2(width, width * 600.0 / 1400.0))
	if not _probe_once.has(probe):
		_probe_once[probe] = true
		print("[FinaleSelftest] %s: from %.3f s the board centre is held at level %.2f (board_size x %.1f)" % [
			probe, float(_gs.result_ceremony_elapsed), lod, width])


## 掲示板の LED の面までの距離と、画面 1 ピクセルあたりの掲示板の絵のピクセル数（2 を下回ると、LED の
## シェーダーがいちばん細かい絵＝掲示板の SubViewport そのものを読み始める）。
func _led_info(world: Node, elapsed: float) -> void:
	var stand := world.find_child("GoalStand", true, false)
	var camera := get_tree().root.get_camera_3d()
	if stand == null or camera == null or not stand.has_method("screen_frame"):
		return
	var frame: Dictionary = stand.call("screen_frame")
	if frame.is_empty():
		return
	var center: Vector3 = frame["center"]
	var depth := (camera.global_transform.affine_inverse() * center).z * -1.0
	var window_height := float(get_tree().root.size.y)
	var pixels_per_meter := window_height / (2.0 * maxf(depth, 0.01) * tan(deg_to_rad(camera.fov) * 0.5))
	var texels_per_meter := 1400.0 / float(frame["width"])
	print("[FinaleSelftest] led %.3f: center %s depth %.2f fov %.2f height %d px/m %.1f footprint %.3f px/led %.2f in_view %s" % [
		elapsed, str(center.snappedf(0.01)), depth, camera.fov, int(window_height), pixels_per_meter,
		texels_per_meter / pixels_per_meter, pixels_per_meter * float(frame["width"]) / 448.0,
		str(camera.is_position_in_frustum(center))])


## 16:9 の視野には入らず、横縦比 wide_aspect の視野には入るもの（画面の左右の端に映るもの）。
func _dump_edge(world: Node, wide_aspect: float, moment: float) -> void:
	var camera := get_tree().root.get_camera_3d()
	if camera == null or wide_aspect <= 0.0:
		return
	var narrow := _frustum(camera, 16.0 / 9.0)
	var wide := _frustum(camera, wide_aspect)
	var listed := 0
	for node: Node in world.find_children("*", "VisualInstance3D", true, false):
		var instance := node as VisualInstance3D
		if not instance.is_visible_in_tree():
			continue
		var box := instance.global_transform * instance.get_aabb()
		if box.size.length() <= 0.0001 or box.size.length() > 2000.0:
			continue
		if _box_in(wide, box) and not _box_in(narrow, box):
			listed += 1
			if listed <= 60:
				print("[FinaleSelftest] edge %.1f: %s (%s) at %s size %s path %s" % [
					moment, node.name, node.get_class(), str(box.get_center().snappedf(0.1)), str(box.size.snappedf(0.1)),
					str(world.get_path_to(node)).right(110)])
	print("[FinaleSelftest] edge %.1f: %d instances only inside aspect %.3f; camera %s fov %.1f" % [
		moment, listed, wide_aspect, str(camera.global_position.snappedf(0.01)), camera.fov])


func _frustum(camera: Camera3D, aspect: float) -> Array[Plane]:
	var projection := Projection.create_perspective(camera.fov, aspect, camera.near, camera.far)
	var planes: Array[Plane] = []
	for index in range(6):
		planes.append(camera.global_transform * projection.get_projection_plane(index))
	return planes


## 視錐台の平面は外向き。箱の 8 つの角がどれか 1 枚の外側に全部あれば、映らない。
func _box_in(planes: Array[Plane], box: AABB) -> bool:
	for plane: Plane in planes:
		var outside := 0
		for corner in range(8):
			if plane.is_point_over(box.get_endpoint(corner)):
				outside += 1
		if outside == 8:
			return false
	return true


func _dump_line(node: Node) -> String:
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	var shown := 0
	var triangles := 0
	for mesh_node: Node in meshes:
		var instance := mesh_node as MeshInstance3D
		if instance.is_visible_in_tree() and instance.mesh != null:
			shown += 1
			for surface in range(instance.mesh.get_surface_count()):
				var arrays_length: int = instance.mesh.surface_get_array_index_len(surface) if instance.mesh is ArrayMesh else 0
				triangles += arrays_length / 3
	var visible_text := ""
	if node is Node3D:
		visible_text = " vis" if (node as Node3D).is_visible_in_tree() else " HIDDEN"
		if (node as Node3D).is_visible_in_tree():
			visible_text += " at %s" % str((node as Node3D).global_position.snappedf(0.1))
	return "%s (%s)%s meshes %d/%d tris %d multimesh %d particles %d lights %d viewports %d" % [
		node.name, node.get_class(), visible_text, shown, meshes.size(), triangles,
		node.find_children("*", "MultiMeshInstance3D", true, false).size(),
		node.find_children("*", "GPUParticles3D", true, false).size() + node.find_children("*", "CPUParticles3D", true, false).size(),
		node.find_children("*", "Light3D", true, false).size(),
		node.find_children("*", "SubViewport", true, false).size()]


# ------------------------------------------------------------------ 筋書き・ウィンドウ・起動の段階

func _read_scenario() -> void:
	var text := _argument("--selftest_scenario", "goal")
	if text.get_slice(":", 0) != "both_out":
		return
	_scenario = "both_out"
	_wrong_from = {1: 3, 2: 0}
	if text.contains(":"):
		var walls := text.get_slice(":", 1).split(",", false)
		for index: int in range(mini(walls.size(), 2)):
			if walls[index].strip_edges().is_valid_int():
				_wrong_from[index + 1] = maxi(0, int(walls[index]))


## ふだん遊ぶときのウィンドウの大きさで試す（起動時は、いつも画面に収まる大きさのふつうのウィンドウ）。
func _apply_window() -> void:
	var spec := _argument("--selftest_window", "").to_lower()
	if spec.is_empty() or DisplayServer.get_name() == "headless":
		return
	if spec == "max":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
	elif spec == "full":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif spec.contains("x"):
		var size := Vector2i(int(spec.get_slice("x", 0)), int(spec.get_slice("x", 1)))
		if size.x >= 640 and size.y >= 360:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_size(size)
			var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
			DisplayServer.window_set_position(usable.position + (usable.size - size) / 2)


func _startup_node() -> Node:
	for child: Node in get_tree().root.get_children():
		var attached := child.get_script() as Script
		if attached != null and attached.resource_path == STARTUP_SCRIPT:
			return child
	return null


## 読み込み画面のいまの段階（文言と進み具合）。読み込み画面が無ければ、いまの場面の名前。
func _startup_stage() -> String:
	var startup := _startup_node()
	if startup == null:
		var scene := get_tree().current_scene
		return "scene %s" % (scene.scene_file_path.get_file() if scene != null else "none")
	if bool(startup.get("_update_prompt_open")):
		return "update_prompt"
	var stage := str(startup.get("_stage"))
	return "%s %d%%" % [stage if not stage.is_empty() else "(before the first stage)", int(float(startup.get("_stage_progress")))]


## 止まったときに添える、描画とウィンドウの様子（描画が止まると、読み込み画面は次の段階へ進めない）。
func _startup_detail(stage: String, drawn_at_change: int, seconds: float) -> String:
	return "%s; no change for %d s; frames drawn +%d; can_draw %s; window mode %d; focused %s; menu load status %d" % [
		stage, int(seconds), Engine.get_frames_drawn() - drawn_at_change, DisplayServer.window_can_draw(),
		DisplayServer.window_get_mode(), DisplayServer.window_is_focused(),
		ResourceLoader.load_threaded_get_status(MENU_PATH)]


## メニューが出るまで待つ。出たら空、出なければ止まった理由を返す。
func _wait_for_menu(game_manager: Node, transition: Node) -> String:
	var began := Time.get_ticks_msec()
	var changed := began
	var drawn_at_change := Engine.get_frames_drawn()
	var last_stage := ""
	while not _finished:
		var scene := get_tree().current_scene
		if (scene != null and scene.scene_file_path == MENU_PATH
				and not bool(game_manager.get("startup_loading")) and not bool(transition.call("is_transitioning"))):
			return ""
		var now := Time.get_ticks_msec()
		var stage := _startup_stage()
		if stage != last_stage:
			last_stage = stage
			changed = now
			drawn_at_change = Engine.get_frames_drawn()
			_status("boot", {"startup": stage}, false)
		var startup := _startup_node()
		if startup != null and bool(startup.get("_update_prompt_open")):
			return "update_prompt_open"
		if startup != null and bool(startup.get("_failed")):
			return "startup_failed (%s)" % stage
		var quiet := float(now - changed) / 1000.0
		if quiet > STARTUP_STALL_SECONDS:
			return "startup_stalled (%s)" % _startup_detail(stage, drawn_at_change, quiet)
		if float(now - began) / 1000.0 > STARTUP_LIMIT_SECONDS:
			return "menu_not_ready (%s)" % _startup_detail(stage, drawn_at_change, quiet)
		await get_tree().process_frame
	return "finished"


# ------------------------------------------------------------------ 入力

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
	# ウィンドウが前面でなくなると、エンジンが押しているキーを離す。押し直す。
	if Input.is_key_pressed(key as Key) != pressed:
		_mismatch[key] = int(_mismatch[key]) + 1
		if int(_mismatch[key]) >= RESEND_AFTER_FRAMES:
			_mismatch[key] = 0
			_send(key, pressed)
	else:
		_mismatch[key] = 0


func _release_all() -> void:
	for key: int in KEYS:
		_send(key, false)
		_down[key] = false


func _press_key(key: Key) -> void:
	_send(key, true)
	await get_tree().process_frame
	await get_tree().process_frame
	_send(key, false)
	await get_tree().process_frame


# ------------------------------------------------------------------ 待つ・記録する・終える

func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_seconds * 1000.0)
	while not bool(condition.call()):
		if _finished or Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true


func _wait_seconds(seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline and not _finished:
		await get_tree().process_frame


func _status(phase: String, extra: Dictionary = {}, announce: bool = true) -> void:
	_phase = phase
	var entry := {
		"label": _label,
		"phase": phase,
		"seconds": snappedf(float(Time.get_ticks_msec() - _started_ms) / 1000.0, 0.1),
		"at": Time.get_datetime_string_from_system(false, true),
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"gpu": RenderingServer.get_video_adapter_name(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"arguments": " ".join(OS.get_cmdline_user_args()),
		"scenario": _scenario,
		"window": str(DisplayServer.window_get_size()),
		"window_mode": DisplayServer.window_get_mode(),
		"can_draw": DisplayServer.window_can_draw(),
	}
	if _gs != null:
		entry["state"] = str(_gs.game_state)
		entry["wall"] = int(_gs.current_wall_index)
		entry["hp"] = [int(_gs.get_player_hp(1)), int(_gs.get_player_hp(2))]
		entry["ghosts"] = int(_gs.result_ghost_mask)
		entry["from_elimination"] = bool(_gs.result_from_elimination)
	entry.merge(extra, true)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STATUS_PATH.get_base_dir()))
	var file := FileAccess.open(STATUS_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(entry))
		file.flush()
		file.close()
	if announce:
		print("[FinaleSelftest] %s: %s" % [_label, phase])


func _finish(result: String, code: int) -> void:
	if _finished:
		return
	_finished = true
	_steering = false
	_release_all()
	_status("done", {"result": result, "exit_code": code, "ceremony_wall": _walls_seen, "match": _match_log, "represses": _represses, "yields": _yields})
	# 足あとを閉じる（最後の行が "end" なら、結果発表の途中で落ちたのではない）。
	FinaleSafety.mark("selftest_done", {"result": result})
	FinaleSafety.trace_end()
	print("[FinaleSelftest] %s finished: %s" % [_label, result])
	get_tree().quit(code)
