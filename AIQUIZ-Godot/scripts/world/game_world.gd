extends Node3D

const DoorDebrisPiece := preload("res://scripts/world/door_debris_piece.gd")
const GhostSharkRideControllerScript = preload("res://scripts/world/ghost_shark_ride_controller.gd")
const PipelineWatch = preload("res://scripts/core/pipeline_watch.gd")
const FinaleSafety = preload("res://scripts/core/finale_safety.gd")
const ResultCeremonyDirectorScript = preload("res://scripts/world/result_ceremony_director.gd")
const TutorialPresentationDirectorScript = preload("res://scripts/world/tutorial_presentation_director.gd")
const DuoTutorialGuidesScript = preload("res://scripts/world/duo_tutorial_guides.gd")
const SoloTutorialGuidesScript = preload("res://scripts/world/solo_tutorial_guides.gd")
const CountdownKeyHintsScript = preload("res://scripts/world/countdown_key_hints.gd")
const HelicopterArrivalDirectorScript = preload("res://scripts/world/helicopter_arrival_director.gd")
const GrandstandCrowdScript = preload("res://scripts/world/grandstand_crowd.gd")
const AiquizStadiumMaterials = preload("res://scripts/world/aiquiz_stadium/aiquiz_stadium_materials.gd")
const AIQUIZ_GOAL_GATE_SCENE: PackedScene = preload("res://assets/aiquiz_stadium/aiquiz_stadium_goal_gate.glb")
const QualityRules = preload("res://scripts/core/graphics_quality.gd")
const MobileUi = preload("res://scripts/core/mobile_ui.gd")
const Haptics = preload("res://scripts/core/haptics.gd")
## スマホ：アプリが裏から戻った最初のフレームなどの長い dt を、シミュレーションへ渡す前にこれで切る
## （壁・ノコギリ・サメが一気に進まないように）。オンラインはロックステップの時計を変えないので切らない。
const MOBILE_MAX_FRAME_DT := 0.1

## 3Dゲームワールド管理
## Python版 renderer.py の _draw_world + main_3d.py の入力処理に相当

@onready var camera_controller: Node3D = $CameraController
@onready var player_node: Node3D = $Player
@onready var wall_container: Node3D = $WallContainer
@onready var particle_spawner: Node3D = $ParticleSpawner
@onready var stage_env: StageEnvironment = $StageEnvironment as StageEnvironment

## 共有ステージ（床・コンベア・海・環境・照明）。メニュープレビューと同一の StageEnvironment。

var game_state: QuizGameState
var _net_state: NetGameState = null
var _net_overlay: NetOverlay = null
const ONLINE_START_TIMEOUT := 12.0
## オンライン：中央の線が開く時刻を両方でそろえる（ゲストの ready loaded → ホストの evt reveal）。来なければ自分だけ開く
const ONLINE_REVEAL_SYNC_TIMEOUT := 4.0
## オンラインのホスト：覆いが開ききるのを待って問題生成を始める。開ききらなくてもこの秒数で始める
const ONLINE_QUIZ_START_TIMEOUT := 6.0
const ONLINE_REVEAL_LEAD_MS := 250.0
## オンラインのゲスト：2 人とも脱落したあと、暗転の下でホストの結果発表（result_begin）を待つ長さ。
const ELIMINATION_RESULT_WAIT_MS := 6000
var _online_start_wait := 0.0
var _online_ready_sent := false
var quiz_wall_scene: PackedScene

# Track previous flash values for particle spawning
var _prev_correct_flash: float = 0.0
var _prev_wrong_flash: float = 0.0
var _prev_go_timer: float = 0.0
var _fireworks_launched: bool = false
var _prev_p2_go_timer: float = 0.0
var _prev_player_y: float = 0.0
var _prev_p2_y: float = 0.0
# Wall-hit sound edges. These read state that online snapshots also carry, so
# clients hear the same hits as the host.
var _sfx_prev_damage: Array[float] = [0.0, 0.0]
var _sfx_prev_wall_impact: Array[bool] = [false, false]
var _sfx_prev_score: Array[int] = [0, 0]
var _sfx_airborne: Array[bool] = [false, false]
## Height above the track that counts as being in the air (a jump), for the landing sound.
const SFX_AIRBORNE_HEIGHT := 0.25
var _ocean_attack_sharks: Dictionary = {}
var _ghost_shark_ride_controller: Node3D = null
var _result_ceremony_director: Node3D = null
var _elimination_transition_running := false
var _tutorial_presentation_director: Node = null
var _tutorial_world_guides: Node3D = null
## 10問の両者脱落のあと、雲に乗ったハテナが投げ縄で 2 人の魂をゴールへ運ぶ演出（暗転の代わり）。エンドレスは使わない
## （暗転して結果発表アリーナへ。_uses_elimination_lasso）。
var _elimination_lasso: EliminationLassoDirector = null
## 投げ縄の演出がコースを流しているあいだ（2 人を運ぶ雲の下を、出ていた壁が流れる）：壁は後ろの端で砕かずに消える
## （結果発表が始まるまで）。
var _elimination_flyover := false
## コースを流し始めたときの world_scroll_z（チップソーを、流した分だけ後ろへ下げる）
var _elimination_flyover_from := 0.0
## エンドレスの両者脱落の結果発表を行う海上の専用アリーナ（ResultArena、assets/result_arena）。暗転のあいだに
## 舞台の中心へ出してコースを隠し、次の試合の始まりで片付ける。10問はコースの先のゴール観客席で結果発表する。
var _result_arena: ResultArena = null
## サドンデスの地下（_set_surface_visible）で地上を隠しているか。アリーナの出し入れと重ねて決める。
var _surface_shown := true
## 本編のカウントダウン中に頭上へうっすら出す操作キー（リプレイでは作らない）。
var _countdown_key_hints: Node3D = null
var _helicopter_arrival_director: Node = null
var _tutorial_customize_handoff_in_progress: bool = false
var _active_walls: Array[Node3D] = []
## 表示する範囲の1枚先に、隠したまま先に組んでおいた壁（範囲に入ったら見せて _active_walls へ移す）。
## _active_walls には入れないので、壁を読むほかの処理（カメラ・演出・判定）には出てこない。
var _prebuilt_walls: Array[Node3D] = []
var _retired_wall_indices: Dictionary = {}
## 壁の切り替え（正解・通過・次の問題の読み込み）が起きたフレーム。このフレームでは壁を作らない（壁が1枚もないときを除く）。
var _wall_switch_frame: int = -1
## 壁の字の先描き（QuizWall.queue_wall_glyphs）と組版の先取り（prepare_wall_text_layout）を済ませた問題。
var _wall_glyph_quiz_ids: Dictionary = {}
var _wall_layout_quiz_ids: Dictionary = {}
var _wall_glyph_base_queued: bool = false
var _question_framing_wall: Node3D = null
var _display_question_quiz: QuizItem = null
var _display_question_source: String = ""
var _display_question_text: String = ""
const MERGE_EFFECT_POOL_SIZE := 6
const MERGE_SPARK_BASE_AMOUNT := 40
var _merge_effect_pool: Array[Dictionary] = []
var _flyover_walls: Array[Node3D] = []
var _flyover_active: bool = false
var _hats_applied: bool = false
# ── プリロード中の3D構築アニメーション ──
var _pw_walls: Array[Node3D] = []       # 上空から着地する完成壁
var _pw_anims: Array[Dictionary] = []   # 落下・着地アニメ状態
var _pw_count: int = 0                  # 生成済み壁数
var _pw_configured_count: int = 0       # 問題文まで設定済みの壁数
var _pw_drop_started: Array[bool] = []  # 各壁の落下開始フラグ
var _pw_drop_timer: float = 0.0         # 壁間のディレイタイマー
var _goal_line_node: Node3D = null
var _goal_stand: GoalStand = null
var _goal_waiting_referee: Node3D = null
var _goal_waiting_animation: AnimationPlayer = null
# ── スタートバリア壁（カウントダウン終了まで問題を隠す） ──
var _start_barrier: Node3D = null
var _barrier_exploded: bool = false
var _barrier_dropping: bool = false
var _barrier_drop_timer: float = 0.0
var _barrier_spawned_for_session: bool = false  # 1ゲームに1回だけ
var _countdown_beep_number: int = 0  # 最後に電子音を鳴らしたカウントダウンの数字（0 = カウントダウン外）
var _crowd_goal_mask: int = 0  # 観客がゴールの歓声をあげ終えたプレイヤー（goal_reached_mask と同じビット）
## 観客の合図（カウントダウン・スタート・失敗・HP・ノコギリやサメ・ウェーブ・応援・勝者のダンス）。
## ゴール観客席と左右のスタンドが毎フレーム読む（docs/crowd_extras.md）。
var _crowd_cues := CrowdCues.new()
## 左右のスタンドの客の気分（見どころ・応援の手応え）。客の出入りを決める（docs/crowd_sim.md）。
var _crowd_mood := CrowdMood.new()
var _crowd_shark_mask: int = 0
const MAX_VISIBLE_WALLS := preload("res://scripts/core/game_state.gd").MAX_VISIBLE_WALLS
const QuizWallScript = preload("res://scripts/world/quiz_wall.gd")
## 壁の字の先描きに使う1フレームの時間（マイクロ秒）。黒い覆いの下、開始前（準備・待機・空撮・カウントダウン）、プレイ中。
const WALL_GLYPH_PRIME_COVER_USEC := 8000
const WALL_GLYPH_PRIME_PREP_USEC := 4000
const WALL_GLYPH_PRIME_PLAY_USEC := 1500
## 供給元の待ち行列から先描きする問題の数と、済ませた問題の記録の上限。
const WALL_GLYPH_BUFFER_LOOKAHEAD := 6
const WALL_TEXT_PREP_MEMORY := 512
const PREVIEW_WALLS_PER_FRAME := 1
const COVER_PREVIEW_WALLS_PER_FRAME := 2
const PREVIEW_WALL_CONFIGS_PER_FRAME := 1
const ONLINE_PREVIEW_WALL_PREWARM_FRAMES := 4
const PREVIEW_WALL_DROP_START_Y := 46.0
const PREVIEW_WALL_DROP_INTERVAL := 0.16
const PREVIEW_WALL_DROP_DURATION := 0.28
const PREVIEW_WALL_SETTLE_DURATION := 0.14
const OFFLINE_TRANSITION_PREP_TIMEOUT_MSEC := 20000
const OFFLINE_QUIZ_WAIT_TIMEOUT_MSEC := 60000
const OFFLINE_TRANSITION_SETTLE_FRAMES := 1
const WORLD_VISUAL_PREP_MIN_MSEC := 800
const WORLD_VISUAL_PREP_RENDER_FRAMES := 2
## 部品作りが落ち着くまで待つ上限（60fps で約 10 秒）。これを超えたら、止まるよりはと覆いを外す。
const WORLD_VISUAL_PREP_SETTLE_MAX_FRAMES := 600

var pause_menu: CanvasLayer = null
var _world_visual_prep_started_msec: int = 0
var _world_visual_prepared: bool = false
var _world_visual_prep_report: Dictionary = {}
var _pw_render_prewarmed: bool = false
var _wall_prewarm_root: Node3D = null
var _barrier_prebuilt: bool = false
var _countdown_rumble_active: bool = false  # カウントダウン壁の振動音（countdown_rumble）が鳴っている間
var _barrier_landing_dust: CPUParticles3D = null

# ── リプレイ記録 ──
var _recorder: ReplayRecorder = null
var _replay_mode: bool = false
## Match record and highlight clips for the LED programme on the goal stand scoreboard (MatchReel).
var _match_reel: MatchReel = null
## 練習の台本を進める監督（docs/new_tutorial/foundation_design.md 7章）。まだ作られていないこともあるので、
## スクリプトがあるときだけ読み込む。
const PRACTICE_DIRECTOR_PATH := "res://scripts/practice/practice_director.gd"
## 練習のモードのときだけ入る（PracticeDirector）。ほかのモードでは null。
var practice_director: Node = null
## 練習：ポーズ画面を開いた・閉じた（_toggle_pause。『タイトルに戻る』でメニューへ行くときは出さない）。
signal practice_pause_changed(paused: bool)
## 練習：リザルトのカードで &"rated"（「◯ 良い」「× 悪い」）・&"history_opened"・&"history_closed"（HUD から中継）。
signal practice_result_action(action: StringName)
## 練習のオンラインの見せ方（game_state.is_practice_online_look。コース④の 4-6）：Esc の「たいせんを やめますか？」を開いた・閉じた。
signal practice_quit_confirm_changed(open: bool)
## 画面のコーチが光らせる部品の名前（practice_coach_target）。result_ と history_ は HUD が返す。
## quit_ は練習のオンラインの見せ方の「たいせんを やめますか？」（［つづける］・［やめる］）。
const PRACTICE_COACH_TARGETS: Array[StringName] = [
	&"pause_panel", &"pause_bgm", &"pause_sfx", &"pause_resume", &"pause_skip", &"pause_title",
	&"result_card", &"result_score", &"result_stats", &"result_explain", &"result_rate",
	&"result_history", &"result_retry", &"result_menu", &"history_back",
	&"quit_continue", &"quit_leave",
]
## 練習のオンラインの見せ方で出す、本番と同じ「たいせんを やめますか？」（通信はしない）。ほかのときは null。
var _practice_net_overlay: NetOverlay = null
## ポーズ画面の部品（コーチが光らせる）。
var _pause_column: Control = null
var _pause_bgm_group: Control = null
var _pause_sfx_group: Control = null
var _pause_resume_button: Control = null
var _pause_skip_button: Control = null
var _pause_title_button: Control = null
## 本番と同じ始まり方（WAITING_START → 空撮 → カウントダウン）を通った練習の回。その回の壁は空から落とさない
## （開始の前の壁は本番どおり _update_preview_walls が落とし、カウントダウンの間にバリアの後ろへそのまま出る）。
var _practice_real_start_round := -1
## 壁を作った練習の回（QuizGameState.practice_round_serial）。回が変わったら壁を作り直す。
var _practice_round_seen := -1
## 壁の見た目を合わせた問題の差し替え（QuizGameState.practice_quizzes_serial）。変わったら選択肢の数とボスを作り直す。
var _practice_quizzes_seen := -1
## 練習で空から落ちている壁の印（壁のメタ。{"timer", "phase"}。phase 1 = 落ちる、2 = 着地の揺れ戻し）。
const PRACTICE_DROP_META := &"practice_drop"
## 練習の壁の着地の揺れ（本番の空撮より小さく）：揺れ = 距離に反比例、上限 PRACTICE_WALL_SHAKE_MAX。
const PRACTICE_WALL_SHAKE_DISTANCE := 9.0
const PRACTICE_WALL_SHAKE_MAX := 0.45
## 練習の壁の着地の土ぼこり（壁ごとに1つ使う。何枚か続けて着地しても前のを消さない）。
const PRACTICE_WALL_DUST_POOL := 3
var _practice_wall_dust: Array[CPUParticles3D] = []
var _practice_wall_dust_cursor := 0
## 練習の実演のサメ（practice_shark_approach）。ほかのプレイヤーの番号と重ならない 0 番で襲う（かみつく前に止める）。
const PRACTICE_SHARK_PLAYER := 0
## 遠いときの速さ、近いときの速さ（m/s）と、近いとみなす距離（着く点から。本編の CHARGE_DISTANCE と同じ）。
const PRACTICE_SHARK_FAST_SPEED := 28.0
const PRACTICE_SHARK_NEAR_SPEED := 9.0
const PRACTICE_SHARK_NEAR_DISTANCE := 24.0
## かみつきの始まり（bite_distance + 速さ × 0.4 秒）より、これだけ手前で止める。
const PRACTICE_SHARK_HOLD_MARGIN := 3.0
## これより遠いサメは、着く点の先の水の中から出す（遠くの回遊から来ると間に合わない）。床と観客席の間の海を
## まっすぐ泳いで来るように、横（x）にはずらさず前（+z）の深い所から出す（横から来ると観客席の柱に隠れる）。
const PRACTICE_SHARK_START_OFFSET := Vector3(0.0, -3.0, 26.0)
const PRACTICE_SHARK_TELEPORT_DISTANCE := 6.0
## うろうろする輪の大きさ・速さと、止まるときの加速度。
const PRACTICE_SHARK_LOITER_RADIUS := Vector2(1.8, 2.6)
const PRACTICE_SHARK_LOITER_SPEED := 1.4
const PRACTICE_SHARK_LOITER_ACCELERATION := 22.0
var _practice_shark: SharkSwimmer = null
## 練習：審判のハテナを隠している（practice_set_goal_referee_hidden）。
var _practice_referee_hidden := false
## 0 = なし、1 = 近づく、2 = その場でうろうろ
var _practice_shark_phase := 0
var _practice_shark_saved: Dictionary = {}
var _saw_controller: Node3D
## Local 2P sudden death: helicopters and a game (docs/sudden_death_v2/). The underground
## director (SuddenDeathDirector, docs/sudden_death_underground.md) is kept but no longer used.
var _sudden_death_director: HeliSuddenDeathDirector = null
var _push_key_events: Array[Dictionary] = []
## Underground buzzer duel: this frame's key presses {"player", "kind" ("buzz" / "answer"), "key", "usec"}.
var _sudden_death_keys: Array[Dictionary] = []
## Answer keys underground: P1 A/W/S/D, P2 arrows (QuizGameState.SUDDEN_DEATH_KEY_*).
const SUDDEN_DEATH_ANSWER_KEYS := {
	KEY_A: [1, QuizGameState.SUDDEN_DEATH_KEY_LEFT], KEY_W: [1, QuizGameState.SUDDEN_DEATH_KEY_UP],
	KEY_S: [1, QuizGameState.SUDDEN_DEATH_KEY_DOWN], KEY_D: [1, QuizGameState.SUDDEN_DEATH_KEY_RIGHT],
	KEY_LEFT: [2, QuizGameState.SUDDEN_DEATH_KEY_LEFT], KEY_UP: [2, QuizGameState.SUDDEN_DEATH_KEY_UP],
	KEY_DOWN: [2, QuizGameState.SUDDEN_DEATH_KEY_DOWN], KEY_RIGHT: [2, QuizGameState.SUDDEN_DEATH_KEY_RIGHT],
}
var _push_resync := true
var _push_focus_lost := false
var _push_active_last := false
## P2のジャンプ／ゴーストシャークのチャージは右Ctrl専用。Godotのキー状態は左右を区別しないため、
## キーイベントのlocationで右Ctrlの押下を追跡する。
var _right_ctrl_down := false
## 振動（Haptics）の切り替わりを見る前のフレームの生死（P1, P2）。
var _haptic_prev_alive: Array[bool] = [true, true]
## 最後に HIT を返した時刻（ミリ秒。P1, P2）。壁の激突と、その直後の脱落で2回震えないように。
var _haptic_hit_msec: Array[int] = [-100000, -100000]
## 壁の激突から脱落までの間（この間の2回目の HIT は出さない）。
const HAPTIC_HIT_MERGE_MSEC := 600

## 前のフレームに押されていたジャンプのキー（[P1, P2]）。押した瞬間だけベルを鳴らす。
var _bell_jump_held: Array[bool] = [false, false]


## ジャンプのキーが押された瞬間に、その人のママチャリのベルを鳴らす。乗っていなければ何もしない。
## オンラインのゲストは自分がスロット 2 なので、自分のキーは 2 人目のベルになる。
func _ring_ride_bells(jump_p1: bool, jump_p2: bool, guest: bool) -> void:
	var pc := player_node as PlayerController
	if pc != null and not _replay_mode:
		if jump_p1 and not _bell_jump_held[0]:
			pc.ring_ride_bell(2 if guest else 1)
		if jump_p2 and not _bell_jump_held[1]:
			pc.ring_ride_bell(2)
	_bell_jump_held[0] = jump_p1
	_bell_jump_held[1] = jump_p2


func _is_right_ctrl_pressed() -> bool:
	return _right_ctrl_down and Input.is_key_pressed(KEY_CTRL)

## 得点説明を閉じるキー。P1のジャンプ（Space）とP2のジャンプ（右Ctrlのみ）、Enter。
static func _is_tutorial_score_resume_key(event: InputEventKey) -> bool:
	var key: int = event.keycode if event.keycode != 0 else event.physical_keycode
	if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		return true
	return (
		(event.keycode == KEY_CTRL or event.physical_keycode == KEY_CTRL)
		and event.location == KEY_LOCATION_RIGHT
	)

func _push_key_masks() -> Array:
	if _net_state != null and _net_state.is_online:
		# オンライン: 自分は WASD/矢印の合成、相手はコマンドで届いた押下状態。
		var masks := [0, 0]
		masks[game_state.local_slot - 1] = _online_push_mask()
		masks[game_state.remote_slot() - 1] = _net_state.remote_push_mask
		return masks
	# 練習の CPU（practice_p2_cpu）は、P2 の矢印の代わりに CPU の押しているキー。
	var p2_mask: int = game_state.practice_cpu_push_mask() if game_state.practice_cpu_active() else \
		(1 if Input.is_key_pressed(KEY_LEFT) else 0) | (2 if Input.is_key_pressed(KEY_RIGHT) else 0)
	if game_state.is_practice_online_look():
		# 練習のオンラインの見せ方：自分（P1）は WASD と矢印の合成（オンラインと同じ）
		return [_online_push_mask(), p2_mask]
	return [(1 if Input.is_key_pressed(KEY_A) else 0) | (2 if Input.is_key_pressed(KEY_D) else 0), p2_mask]


func _online_push_mask() -> int:
	return (1 if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) else 0) 		| (2 if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) else 0)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and (event.keycode == KEY_CTRL or event.physical_keycode == KEY_CTRL) 			and event.location == KEY_LOCATION_RIGHT:
		_right_ctrl_down = event.pressed
	if not event is InputEventKey or event.echo or game_state == null:
		return
	if game_state.is_tutorial_score_pause_active():
		# 2Pチュートリアルの得点説明。Enter／Space／右Ctrlで勝敗発表へ進む。
		# 最短表示時間の前に押されたキーも飲み込み、ほかの操作へ流さない。
		if event.pressed and _is_tutorial_score_resume_key(event as InputEventKey):
			game_state.resume_tutorial_score_pause()
			get_viewport().set_input_as_handled()
		return
	# サドンデスの水上機の乗り込み・降下・ラウンドの間の迎えは Space で飛ばせる（docs/sudden_death_v2/c130_float.md 第6章）。
	if (
		event.pressed
		and (event as InputEventKey).keycode == KEY_SPACE
		and not get_tree().paused
		and _sudden_death_director != null
		and _sudden_death_director.skip_presentation()
	):
		get_viewport().set_input_as_handled()
		return
	if game_state.game_state == Constants.STATE_SUDDEN_DEATH:
		_record_sudden_death_key(event as InputEventKey)
		return
	if get_tree().paused or _push_focus_lost or not game_state.uses_local_push():
		return
	var key: int = event.keycode if event.keycode != 0 else event.physical_keycode
	var mapping := {KEY_A: [1, 1], KEY_D: [1, -1], KEY_LEFT: [2, 1], KEY_RIGHT: [2, -1]}
	if _net_state != null and _net_state.is_online:
		# オンラインは WASD と矢印のどちらでも自分（local_slot）を動かすので、押し合いも同じ。
		var me := game_state.local_slot
		mapping = {KEY_A: [me, 1], KEY_LEFT: [me, 1], KEY_D: [me, -1], KEY_RIGHT: [me, -1]}
	elif game_state.practice_cpu_active():
		# 練習の CPU：P2 の押し合いのキーは game_state が CPU の入力から渡す（矢印は使わない）。
		mapping = {KEY_A: [1, 1], KEY_D: [1, -1]}
		if game_state.is_practice_online_look():
			# 練習のオンラインの見せ方：矢印でも自分（P1）が押す（オンラインと同じ）
			mapping = {KEY_A: [1, 1], KEY_LEFT: [1, 1], KEY_D: [1, -1], KEY_RIGHT: [1, -1]}
	if mapping.has(key):
		_push_key_events.append({"player": mapping[key][0], "direction": mapping[key][1],
			"pressed": event.pressed, "usec": Time.get_ticks_usec()})

## The buzzer duel underground: P1 buzzes with Space and answers with A/W/S/D, P2 with right Ctrl and the
## arrows. Only presses count (held keys never repeat), each with the moment it came in.
func _record_sudden_death_key(event: InputEventKey) -> void:
	if not event.pressed or get_tree().paused:
		return
	var key: int = event.keycode if event.keycode != 0 else event.physical_keycode
	var entry := {}
	if key == KEY_SPACE:
		entry = {"player": 1, "kind": "buzz", "key": -1}
	elif key == KEY_CTRL and event.location == KEY_LOCATION_RIGHT:
		entry = {"player": 2, "kind": "buzz", "key": -1}
	elif SUDDEN_DEATH_ANSWER_KEYS.has(key):
		var mapping: Array = SUDDEN_DEATH_ANSWER_KEYS[key]
		entry = {"player": mapping[0], "kind": "answer", "key": mapping[1]}
	if not entry.is_empty():
		entry["usec"] = Time.get_ticks_usec()
		_sudden_death_keys.append(entry)


func _feed_sudden_death_input(dt: float) -> void:
	if game_state.game_state != Constants.STATE_SUDDEN_DEATH:
		_sudden_death_keys.clear()
		return
	var frame_start := Time.get_ticks_usec() - int(dt * 1000000.0)
	for entry: Dictionary in _sudden_death_keys:
		var offset := clampf(float(int(entry.usec) - frame_start) / 1000000.0, 0.0, dt)
		game_state.submit_sudden_death_key(int(entry.player), str(entry.kind), int(entry.key), offset)
	_sudden_death_keys.clear()
	# スカイゲート（docs/sudden_death_v2/skygate_build_plan.md 4.5）：空中で動く向き（押しっぱなし。x＝右、y＝前）。
	game_state.set_sudden_death_move(1, _held_move(KEY_W, KEY_A, KEY_S, KEY_D))
	game_state.set_sudden_death_move(2, _held_move(KEY_UP, KEY_LEFT, KEY_DOWN, KEY_RIGHT))


func _held_move(up: Key, left: Key, down: Key, right: Key) -> Vector2:
	if _push_focus_lost:
		return Vector2.ZERO
	var x := (1.0 if Input.is_key_pressed(right) else 0.0) - (1.0 if Input.is_key_pressed(left) else 0.0)
	var y := (1.0 if Input.is_key_pressed(up) else 0.0) - (1.0 if Input.is_key_pressed(down) else 0.0)
	return Vector2(x, y).limit_length(1.0)


func _clear_push_input() -> void:
	_push_key_events.clear()
	_push_resync = true
	if game_state != null:
		game_state.suspend_local_push(_push_key_masks())

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_right_ctrl_down = false
	if _net_state != null and _net_state.is_online:
		# オンラインは相手の押し合いを止められないので、自分のキーを離したことにするだけ。
		if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
			_push_key_events.clear()
			for direction in [1, -1]:
				_push_key_events.append({"player": game_state.local_slot, "direction": direction,
					"pressed": false, "usec": Time.get_ticks_usec()})
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_push_focus_lost = true
		_clear_push_input()
		if _sudden_death_director != null:
			_sudden_death_director.on_interrupted()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_push_focus_lost = false
		_clear_push_input()

## 観客の大歓声：誰かがゴールラインを越えた瞬間（2人用は1人ずつ）。goal_reached_mask は
## オンラインでも同期されるので、ゲストにも同じ瞬間に聞こえる。
func _update_crowd_reactions() -> void:
	var mask := game_state.goal_reached_mask
	if mask & ~_crowd_goal_mask:
		AudioManager.play_sfx(&"crowd_goal_cheer")
	_crowd_goal_mask = mask


func _exit_tree() -> void:
	# タッチ操作は試合の外では出さない（押したままのキーも離す）。
	TouchControls.detach_game_world(self)
	# どの経路でゲーム画面を出ても、プレイ曲と観客の声は残さない。
	_stop_countdown_rumble()
	AudioManager.set_music_track(AudioManager.MUSIC_TRACK_MENU)
	AudioManager.set_crowd_ambience(AudioManager.CROWD_NONE)
	if game_state != null:
		game_state.local_push.reset()
		game_state.saw_transport_enabled = false
	# どの経路でゲーム画面を出ても、試合の接続は閉じる（終わっていれば相手に影響しない）。
	if NetworkManager.is_in_match():
		NetworkManager.leave_match()
	if game_state != null and game_state.net_online:
		game_state.reset_net_view()

func _feed_push_input(dt: float) -> void:
	game_state.local_push_transport_enabled = not _replay_mode
	var active: bool = game_state.uses_local_push()
	if active and not _push_active_last:
		_push_resync = true
	_push_active_last = active
	if _push_resync or _push_focus_lost or not game_state.uses_local_push() or game_state.is_tutorial_presentation_locked():
		game_state.suspend_local_push(_push_key_masks())
		_push_key_events.clear()
		_push_resync = false
		return
	var frame_start := Time.get_ticks_usec() - int(dt * 1000000.0)
	for event: Dictionary in _push_key_events:
		var offset := clampf(float(int(event.usec) - frame_start) / 1000000.0, 0.0, dt)
		game_state.submit_local_push_key(event.player, event.direction, event.pressed, offset)
	_push_key_events.clear()

func _on_local_push_event(event: Dictionary) -> void:
	if event.kind in ["contact", "hit", "clash"]:
		particle_spawner.spawn_local_push(event)
	# A push that lands, or both pushing at once (docs/sound_effects.md).
	if event.kind in ["hit", "clash"]:
		AudioManager.play_sfx(&"push_kick")
		if not _replay_mode:
			Haptics.pulse(Haptics.BUMP)

## 壁の延長線上のワールドボーダーでプレイヤーを押し戻した瞬間に光らせる。
func _on_world_border_pushed(_player_index: int) -> void:
	WallWorldBorder.pulse()

func _on_window_size_changed() -> void:
	GraphicsQuality.apply_text_viewport(get_viewport(), GameManager.graphics_quality)

func _ready() -> void:
	_world_visual_prep_started_msec = Time.get_ticks_msec()
	game_state = QuizManager.game_state
	AudioManager.set_music_context(AudioManager.MUSIC_CONTEXT_GAMEPLAY)
	# ヘリで着いたときから、メニューの曲を止めてスタジアムの観客のざわめきだけにする。
	AudioManager.set_music_track(AudioManager.MUSIC_TRACK_NONE, 0.8)
	AudioManager.set_crowd_ambience(AudioManager.CROWD_MURMUR)
	# 前の試合が重すぎたときに決めた画質は、ステージを組む前のここで当てる（試合の途中では変えない）。
	var governor: Node = GameManager.get_node_or_null("PerformanceGovernor")
	if governor != null:
		governor.call("flush_pending")
	GraphicsQuality.apply_text_viewport(get_viewport(), GameManager.graphics_quality)
	# 最高画質の超解像倍率はウィンドウ解像度から決まるため、リサイズに追従する。
	get_window().size_changed.connect(_on_window_size_changed)
	quiz_wall_scene = preload("res://scenes/quiz_wall.tscn")

	# リプレイモードチェック
	_replay_mode = get_meta("replay_mode", false)

	# Listen for game state signals
	game_state.state_changed.connect(_on_state_changed)
	game_state.quiz_loaded.connect(_on_quiz_loaded)
	game_state.correct_answer.connect(_on_correct)
	# 試合をまたいで残る game_state へは、このシーンと一緒に外れるよう自分のメソッドでつなぐ（ラムダは残り続ける）。
	game_state.world_border_pushed.connect(_on_world_border_pushed)
	game_state.question_completed.connect(_on_question_completed)
	game_state.player_entered_ocean.connect(_on_player_entered_ocean)
	game_state.health_changed.connect(_on_crowd_health_changed)
	game_state.player_caught_by_saw.connect(_on_crowd_saw_catch)
	game_state.question_winner_decided.connect(_on_crowd_question_decided)
	# 練習だけが出す合図（本編では出ない）。
	game_state.practice_player_reset.connect(_on_practice_player_reset)
	game_state.practice_wall_drop_requested.connect(_on_practice_wall_drop_requested)
	game_state.practice_ghost_requested.connect(_on_practice_ghost_requested)
	game_state.practice_ghost_skip_requested.connect(practice_skip_ghost_intro)
	# 勝者のダンスを観客が一緒に踊れるよう、両プレイヤーのエモートを先に焼いておく。
	GrandstandCrowdScript.prepare_dances(game_state.get_result_winner_emote(1), game_state.get_result_winner_emote(2))

	# リプレイ記録を開始（通常モードのみ）
	# TODO: 一旦リプレイ機能を封印するため無効化
	if not _replay_mode:
		pass
		#_recorder = ReplayRecorder.new()
		#_recorder.start_recording(game_state)

	# Setup network sync layer
	_net_state = NetGameState.new()
	add_child(_net_state)
	_net_state.setup(game_state)
	if _net_state.is_online:
		_net_overlay = NetOverlay.new()
		add_child(_net_overlay)
		_net_overlay.setup(_net_state)
		_net_overlay.quit_requested.connect(_leave_online_match)
		_net_state.shark_impact.connect(_play_shark_impact)
	elif game_state.is_practice_online_look():
		# 練習のオンラインの見せ方：Esc で本番と同じ「たいせんを やめますか？」（ゲームは止めない。［やめる］は押せない）
		_practice_net_overlay = NetOverlay.new()
		_practice_net_overlay.name = "PracticeNetOverlay"
		add_child(_practice_net_overlay)
		_practice_net_overlay.setup_practice()
		_practice_net_overlay.confirm_changed.connect(func(open: bool) -> void: practice_quit_confirm_changed.emit(open))
	# ゴール掲示板の LED 番組（ハイライトと戦績）のための記録。テストのハーネス（スクリプトの
	# SceneTree）は保存先を差し替えたときだけ記録し、プレイヤーの戦績に書かない。
	var harness := get_tree().get_script() != null and MatchHistory.path_override.is_empty()
	# 練習は戦績にもハイライトにも入れない。
	if not _replay_mode and not harness and not _is_practice() and game_state.mode != Constants.MODE_TUTORIAL:
		_match_reel = MatchReel.new()
		add_child(_match_reel)
		_match_reel.setup(game_state, GameManager.graphics_quality, _net_state.is_online, NetworkManager.is_host)
	game_state.local_push_transport_enabled = not _replay_mode
	# のこぎりはオンラインでもホストが動かし、スナップショットで同期する（脱落ルールをオフラインと揃える）。
	game_state.saw_transport_enabled = not _replay_mode
	# 2人の10問の結果発表（スコアタワー）はオンラインでも出す。ゲストはホストの result_begin から同じものを再生する。
	game_state.result_ceremony_enabled = not _replay_mode
	if not _replay_mode:
		game_state.saw.enabled = game_state.uses_saw_chase()
	_saw_controller = preload("res://scripts/world/saw_chase_controller.gd").new()
	_saw_controller.name = "SawChaseController"
	add_child(_saw_controller)
	if game_state.is_duo_tutorial() and not _replay_mode:
		# 2Pチュートリアルはのこぎり体験から刃を出すので、台車を先に読み込んで隠しておく。
		_saw_controller.preload_model()
	game_state.local_push.reset()
	game_state.local_push_event.connect(_on_local_push_event)
	# Every local game mode and online match shares this one director and the same
	# helicopter. Online, each screen plays its own arrival after the synced reveal and
	# the start waits until both players have landed (_update_online_start). Replays keep
	# their own presentation. Retry skips the drop so players spawn on the belt immediately.
	# 練習もヘリで着かず、最初から床の上に立つ（リトライと同じ扱い）。
	var skip_helicopter_arrival := game_state.consume_skip_start_helicopter_arrival() or _is_practice()
	var chair_arriving := SeatLaunchPresentation.consume_handoff(game_state, _net_state.is_online, skip_helicopter_arrival)
	if game_state.uses_saw_chase() and not _replay_mode:
		_saw_controller.configure_entrance(false, not skip_helicopter_arrival)
		if chair_arriving: _saw_controller.prepare_operator_arrival()
		camera_controller.saw_dock_framing = _saw_controller.dock.framing_weight()
	if not _replay_mode and not skip_helicopter_arrival:
		_helicopter_arrival_director = HelicopterArrivalDirectorScript.new()
		_helicopter_arrival_director.name = "HelicopterArrivalDirector"
		add_child(_helicopter_arrival_director)
		_helicopter_arrival_director.setup(
			game_state,
			player_node as PlayerController,
			camera_controller
		)
	elif skip_helicopter_arrival:
		var skip_pc := player_node as PlayerController
		if skip_pc != null:
			skip_pc.reveal_without_intro_arrival()

	# Setup shared stage (environment / lighting / floor / conveyor / ocean)
	var stage_config: Dictionary = stage_env.gameplay_build_config()
	# 左右のスタンドの客は経営シムのように出入りする（docs/crowd_sim.md）。練習では動かさない（_update_crowd）。
	stage_config["crowd_sim"] = true
	stage_env.build(stage_config)
	var door_debris: Node3D = preload("res://scripts/world/door_debris_course.gd").new()
	door_debris.name = "DoorDebrisCourse"
	add_child(door_debris)
	door_debris.setup(game_state, stage_env)
	_setup_ocean_shark_signals()
	_ghost_shark_ride_controller = GhostSharkRideControllerScript.new()
	_ghost_shark_ride_controller.name = "GhostSharkRideController"
	add_child(_ghost_shark_ride_controller)
	_ghost_shark_ride_controller.setup(
		game_state,
		stage_env,
		player_node as PlayerController,
		camera_controller,
		particle_spawner
	)
	if _net_state.is_online:
		# オンライン：乗り手の画面が照準・突進・命中を決め、相手の画面はなぞる（吹き飛ばしはホスト）。
		_ghost_shark_ride_controller.configure_network(game_state.local_slot, NetworkManager.is_host)
		_net_state.ghost_received.connect(_ghost_shark_ride_controller.apply_net_incoming)
	if _match_reel != null:
		_match_reel.watch_ghost_rides(_ghost_shark_ride_controller)
	_ghost_shark_ride_controller.aim_used.connect(_on_tutorial_ghost_aim_used)
	_ghost_shark_ride_controller.charge_resolved.connect(_on_tutorial_ghost_charge_resolved)
	if not game_state.tutorial_ghost_practice_ready.is_connected(_on_tutorial_ghost_practice_ready):
		game_state.tutorial_ghost_practice_ready.connect(_on_tutorial_ghost_practice_ready)
	_result_ceremony_director =ResultCeremonyDirectorScript.new()
	_result_ceremony_director.name = "ResultCeremonyDirector"
	add_child(_result_ceremony_director)
	_result_ceremony_director.setup(
		game_state,
		player_node as PlayerController,
		camera_controller,
		_ghost_shark_ride_controller as GhostSharkRideController
	)
	if not _replay_mode:
		_elimination_lasso = EliminationLassoDirector.new()
		add_child(_elimination_lasso)
		_elimination_lasso.setup(game_state, self, player_node as PlayerController, camera_controller)
		(_result_ceremony_director as ResultCeremonyDirector).soul_source = _elimination_lasso
		# 生き残りが海に落ちて両者脱落が決まったとき、サメに乗った幽霊を片付けずに投げ縄を待たせる
		_ghost_shark_ride_controller.set("lasso_hold_check", func() -> bool:
			return _uses_elimination_lasso() and game_state.uses_local_result_ceremony()
		)
	_sudden_death_director = HeliSuddenDeathDirector.new()
	add_child(_sudden_death_director)
	_sudden_death_director.setup(game_state, camera_controller, _result_ceremony_director as ResultCeremonyDirector,
		player_node as PlayerController, stage_env, _set_surface_visible)
	game_state.sudden_death_transition_requested.connect(_sudden_death_director.on_transition_requested)
	game_state.sudden_death_event.connect(_sudden_death_director.on_event)
	game_state.tutorial_presentation_requested.connect(_on_tutorial_presentation_requested)
	game_state.tutorial_customize_handoff_requested.connect(_on_tutorial_customize_handoff_requested)
	_tutorial_presentation_director = TutorialPresentationDirectorScript.new()
	_tutorial_presentation_director.name = "TutorialPresentationDirector"
	add_child(_tutorial_presentation_director)
	_tutorial_presentation_director.setup(game_state, camera_controller)
	# 1Pと2Pではガイドの見せ方が別物なので、コースごとに実装を切り替える。
	if game_state.is_duo_tutorial():
		_tutorial_world_guides = DuoTutorialGuidesScript.new()
		_tutorial_world_guides.name = "DuoTutorialGuides"
	else:
		_tutorial_world_guides = SoloTutorialGuidesScript.new()
		_tutorial_world_guides.name = "SoloTutorialGuides"
	add_child(_tutorial_world_guides)
	_tutorial_world_guides.setup(game_state)
	if not _replay_mode and not game_state.is_solo_tutorial() and not game_state.is_duo_tutorial():
		_countdown_key_hints = CountdownKeyHintsScript.new()
		_countdown_key_hints.name = "CountdownKeyHints"
		add_child(_countdown_key_hints)
		# オンライン（と練習のオンラインの見せ方）は自分のキーだけ
		var online_keys := _net_state.is_online or game_state.is_practice_online_look()
		_countdown_key_hints.setup(game_state, game_state.local_slot if online_keys else 0)
	_warm_merge_effect_pool()

	# Pause menu setup
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_pause_menu()
	# スマホのタッチ操作（TouchControls）：touch_context() を毎フレーム読んで出すものを決める。リプレイでは出さない。
	if not _replay_mode:
		TouchControls.attach_game_world(self)
	if _is_practice():
		var gameplay_hud := get_node_or_null("GameplayHUD")
		if gameplay_hud != null and gameplay_hud.has_signal("practice_result_action"):
			gameplay_hud.connect("practice_result_action", func(action: StringName) -> void: practice_result_action.emit(action))
		if game_state.num_players >= 2 and not _replay_mode:
			# 2人の練習（コース③）は途中でのこぎりを出すので、出たときに止まらないよう覆いの下で読み込んでおく。
			_saw_controller.preload_model()
		_setup_practice_director()
	call_deferred("_reveal_after_transition")


## 練習のモード（メニューのコース選択から入る。ルールは game_state.practice_rules）。
func _is_practice() -> bool:
	return game_state != null and game_state.mode == Constants.MODE_PRACTICE


## 練習で、GAME OVER と CLEAR を本番どおりの画面で見せるルール（MatchRules.real_result_screens）。
func _practice_real_results() -> bool:
	return _is_practice() and game_state.practice_rules != null and game_state.practice_rules.real_result_screens


## 練習の監督（PracticeDirector）を作って子にし、setup で台本を始めてもらう（start_practice_round は監督が呼ぶ）。
## 監督のスクリプトが無い・読み込めないときは、止まったコンベアの上に立つだけの練習で始める
## （ポーズ画面の「タイトルに戻る」でメニューへ戻れる）。
func _setup_practice_director() -> void:
	var director_script: Script = null
	if ResourceLoader.exists(PRACTICE_DIRECTOR_PATH):
		director_script = load(PRACTICE_DIRECTOR_PATH) as Script
	if director_script != null and director_script.can_instantiate():
		practice_director = director_script.new() as Node
	if practice_director == null:
		push_warning("PracticeDirector is not available (%s); starting an empty practice round" % PRACTICE_DIRECTOR_PATH)
		var rules := MatchRules.new()
		rules.world_speed = 0.0
		game_state.start_practice_round([], game_state.num_players, rules)
		return
	practice_director.name = "PracticeDirector"
	# ゲーム画面は PROCESS_MODE_ALWAYS なので、監督はポーズ中に止める（ポーズ中も動かす表示は、監督の側で ALWAYS にする）。
	practice_director.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(practice_director)
	if practice_director.has_method("setup"):
		practice_director.setup(game_state, self, camera_controller, player_node, stage_env)
	else:
		push_warning("PracticeDirector has no setup()")


# ---------- 練習の道具（docs/new_tutorial/phase4_design.md 2.2〜2.6。監督が d.world から呼ぶ） ----------

## その番号（current_wall_index と同じ数え方）の壁のノード。なければ null。
## 壁は問題を入れた次のフレームに作られ、回のやり直し（start_practice_round）で作り直される。
func practice_wall_node(wall_index: int) -> Node3D:
	for wall: Node3D in _active_walls:
		if is_instance_valid(wall) and not wall.is_queued_for_deletion() and int(wall.get_meta("wall_index", -1)) == wall_index:
			return wall
	return null


## クリア：本番のクリアの花火と観客の歓声。
func practice_celebrate() -> void:
	if particle_spawner.has_method("spawn_fireworks"):
		particle_spawner.spawn_fireworks(Vector3(0.0, 0.0, game_state.player_local_z + 18.0))
	AudioManager.play_sfx(&"crowd_goal_cheer")
	_crowd_cues.on_celebrate()


## クリア：観客のウェーブを起こす（ウェーブの途中なら何もしない）。
func practice_crowd_wave() -> void:
	_crowd_cues.start_wave()


## 遊ぶときのカメラのまま、point（ゲーム画面の座標）のほうへ seconds かけてなめらかに向ける（少し右を向く程度）。
func practice_camera_look(point: Vector3, seconds: float) -> void:
	if camera_controller != null and camera_controller.has_method("practice_look"):
		camera_controller.practice_look(point, seconds)


## 遊ぶときのカメラから、目 eye・注視点 target（ゲーム画面の座標。カメラそのものの位置で、床の上面は y = −1.2）へ
## seconds かけてなめらかに移り、そこで止まる。海に落ちた所など、いつもの目の高さから床の土台に隠れる所を映す。
## practice_camera_release で、いつものカメラへなめらかに戻る。
func practice_camera_frame(eye: Vector3, target: Vector3, seconds: float) -> void:
	if camera_controller != null and camera_controller.has_method("practice_frame"):
		camera_controller.practice_frame(eye, target, seconds)


## practice_camera_look の向きと practice_camera_frame の画を、seconds かけていつもの遊ぶときのカメラへ戻す。
func practice_camera_release(seconds: float) -> void:
	if camera_controller != null and camera_controller.has_method("practice_release"):
		camera_controller.practice_release(seconds)


## 少し高い所から舞台全体を見せ、seconds かけてプレイヤーの後ろ（いつもの位置）へ下りる。
func practice_camera_intro(seconds := 2.0) -> void:
	if camera_controller != null and camera_controller.has_method("practice_intro"):
		camera_controller.practice_intro(seconds)


## 海に落ちたときの水しぶき（本編の spawn_ocean_splash）と音。高さは海面にそろえる。近くの観客が息をのむ。
func practice_splash(point: Vector3) -> void:
	var at := Vector3(point.x, StageConstants.OCEAN_SURFACE_Y, point.z)
	if particle_spawner.has_method("spawn_ocean_splash"):
		particle_spawner.spawn_ocean_splash(at)
	AudioManager.play_sfx(&"sg_float_splash")
	_crowd_cues.on_shock(at.z)


## ハートの登場（1-5）：ハートがポンと出て光り、そのあと1つずつ順に光る（約2秒）。
## ハートが出ている間（game_state.uses_hp()）だけ見える。1人のときの表示だけ（2人のカードは今は光らない）。
func practice_hearts_intro(player_index := 1) -> void:
	var gameplay_hud := get_node_or_null("GameplayHUD")
	if gameplay_hud != null and gameplay_hud.has_method("practice_hearts_intro"):
		gameplay_hud.practice_hearts_intro(player_index)


# ---------- 練習の道具：2人対戦（docs/new_tutorial/phase6_design.md 2章。監督が d.world から呼ぶ） ----------

## game_state.practice_make_ghost と同じ（ゲーム画面から呼んでもよい）。
func practice_make_ghost(player_index: int, skip_intro := false) -> void:
	game_state.practice_make_ghost(player_index, skip_intro)


## いま出ているゴーストシャークの脱落〜光の柱の演出を飛ばし、サメに乗って海から上がるところへ進める。
## 飛ばしたら true（演出の途中でなければ false）。game_state.practice_skip_ghost_intro からも来る。
func practice_skip_ghost_intro() -> bool:
	if _ghost_shark_ride_controller == null or not _is_practice():
		return false
	var rider: int = _ghost_shark_ride_controller.dead_player_index
	if not _ghost_shark_ride_controller.practice_skip_intro():
		return false
	# 脱落を映していた右下の小窓も閉じる（飛ばしたあとは本画面でサメが上がってくる）。
	var death_wipe := get_node_or_null("DeathWipeLayer/DeathWipe")
	if death_wipe != null and death_wipe.has_method("practice_reset"):
		death_wipe.practice_reset(rider)
	return true


## game_state.practice_make_ghost：アウトにした人を、本番の脱落の演出からゴーストシャークに乗せる。
func _on_practice_ghost_requested(player_index: int, skip_intro: bool) -> void:
	if _ghost_shark_ride_controller == null:
		return
	if not _ghost_shark_ride_controller.begin_for_dead_player(player_index):
		push_warning("practice_make_ghost: the ghost ride for P%d did not start (ghost_ride_enabled and the other player standing?)" % player_index)
		return
	if skip_intro:
		practice_skip_ghost_intro()


## のこぎりの操縦席のハテナの頭の上（ゲーム画面の座標。吹き出しの付け根や、案内役のハテナが雲で移る先）。
## のこぎりが見えていなければ Vector3.INF。
func practice_saw_operator_point() -> Vector3:
	if _saw_controller == null or not _saw_controller.visible or _saw_controller.operator_seat == null:
		return Vector3.INF
	var bounds: AABB = _saw_controller.operator_seat_bounds()
	if bounds.size == Vector3.ZERO:
		return Vector3.INF
	return to_local(bounds.get_center() + Vector3(0.0, bounds.size.y * 0.5, 0.0))


## のこぎりの操縦席のハテナを隠す・出す（案内役のハテナが雲で席へ移る・席から出るとき。見た目だけ）。
func practice_set_saw_operator_hidden(hidden: bool) -> void:
	if _saw_controller != null:
		_saw_controller.set_operator_hidden(hidden)


## 審判のハテナの頭の上（ゲーム画面の座標）：ゴールの後ろで待つ審判、スコアタワーの演出の間は演出の審判。
## いなければ（MatchRules.finish_with_goal でない・ゴールが出ていない）Vector3.INF。
func practice_goal_referee_point() -> Vector3:
	var referee: Node3D = null
	if game_state.result_presentation_active and _result_ceremony_director != null:
		var finale_stage: ResultFinaleStage = (_result_ceremony_director as ResultCeremonyDirector).stage()
		referee = finale_stage.referee_node() if finale_stage != null else null
	if referee == null and is_instance_valid(_goal_waiting_referee):
		referee = _goal_waiting_referee
	if referee == null:
		return Vector3.INF
	var body := referee.find_child(MascotDresser.BODY_NAME, true, false) as MeshInstance3D
	if body == null:
		return to_local(referee.global_position + Vector3.UP * 2.2)
	var bounds := body.global_transform * body.get_aabb()
	return to_local(bounds.get_center() + Vector3(0.0, bounds.size.y * 0.5, 0.0))


## 審判のハテナ（ゴールで待つ審判とスコアタワーの演出の審判）を隠す・出す（案内役のハテナが雲で審判の所へ移るとき。見た目だけ）。
func practice_set_goal_referee_hidden(hidden: bool) -> void:
	var was_hidden := _practice_referee_hidden
	_practice_referee_hidden = hidden
	if was_hidden and not hidden:
		_set_finale_referee_visible(true)
	_apply_practice_referee_hidden()


## 隠しているあいだ、毎フレーム隠し直す（スコアタワーの舞台は演出の始めに審判ごと作り直す）。待つ審判は _update_goal_line が見る。
func _apply_practice_referee_hidden() -> void:
	if not _practice_referee_hidden:
		return
	if is_instance_valid(_goal_waiting_referee):
		_goal_waiting_referee.visible = false
	_set_finale_referee_visible(false)


func _set_finale_referee_visible(shown: bool) -> void:
	if _result_ceremony_director == null:
		return
	var finale_stage: ResultFinaleStage = (_result_ceremony_director as ResultCeremonyDirector).stage()
	var referee := finale_stage.referee_node() if finale_stage != null else null
	if referee != null:
		referee.visible = shown


## 下のカード（2人のとき）を一度光らせる（例：P2 が参加した）。player_index は 1・2。
func practice_card_shine(player_index: int) -> void:
	var health := get_node_or_null("GameplayHUD/PlayerHealthHUD")
	if health != null and health.has_method("practice_card_shine"):
		health.practice_card_shine(player_index)


## 画面のコーチが光らせる本物の部品（docs/new_tutorial/phase5_design.md 3.4）。なければ null。
## ポーズ画面の部品はゲーム画面ができたときからあり（ポーズ中だけ見える）、リザルトのカードの部品はカードが出てから
## （practice_result_card_visible）。カードの中身は、解説が届く・CLEAR と GAME OVER が変わるなど中身が変わったときだけ
## 作り直す（そのとき前の部品は消えるので、もう一度呼ぶ）。
func practice_coach_target(id: StringName) -> Control:
	var target: Control = null
	match id:
		&"pause_panel":
			target = _pause_column
		&"pause_bgm":
			target = _pause_bgm_group
		&"pause_sfx":
			target = _pause_sfx_group
		&"pause_resume":
			target = _pause_resume_button
		&"pause_skip":
			target = _pause_skip_button
		&"pause_title":
			target = _pause_title_button
		&"quit_continue":
			target = _practice_net_overlay.continue_button() if _practice_net_overlay != null and _practice_net_overlay.is_confirm_open() else null
		&"quit_leave":
			target = _practice_net_overlay.quit_button() if _practice_net_overlay != null and _practice_net_overlay.is_confirm_open() else null
		_:
			if id not in PRACTICE_COACH_TARGETS:
				push_warning("practice_coach_target: unknown id %s" % id)
				return null
			var gameplay_hud := get_node_or_null("GameplayHUD")
			if gameplay_hud != null and gameplay_hud.has_method("practice_coach_target"):
				target = gameplay_hud.practice_coach_target(id)
	if target == null or not is_instance_valid(target) or target.is_queued_for_deletion() or not target.is_inside_tree():
		return null
	return target


## 本番と同じ始まり方（WAITING_START）で、開始の前の壁とバリアが着地し、Enter で始められるか（台本の「壁がそろう」）。
func practice_start_ready() -> bool:
	return _is_practice() and _can_trigger_start()


## 練習のオンラインの見せ方で、「たいせんを やめますか？」が出ているか。
func practice_quit_confirm_open() -> bool:
	return _practice_net_overlay != null and _practice_net_overlay.is_confirm_open()


## リザルトのカード（CLEAR・GAME OVER）が出ているか。GAME OVER は死ぬ演出のあと約4秒でフェードして出る（出しきったら true）。
## 問題履歴を開いている間は false。
func practice_result_card_visible() -> bool:
	var gameplay_hud := get_node_or_null("GameplayHUD")
	return gameplay_hud != null and gameplay_hud.has_method("practice_result_card_visible") \
		and bool(gameplay_hud.practice_result_card_visible())


## 実演：海のサメを1匹、target（海面の点）へ向かって泳がせる。ひれが見える。かみつかない（近くまで来たら、その場で
## うろうろする）。返り値はそのサメ（いなければ null）。practice_shark_cancel で海の中へ帰す。
## 遠くを泳いでいるサメは、着く点の少し外の水の中から出す。本当に海に落ちた人を襲いに行ったら、そちらに任せて手を離す。
func practice_shark_approach(target: Vector3) -> Node3D:
	practice_shark_cancel()
	if stage_env == null:
		return null
	var side := signf(target.x)
	var chosen: SharkSwimmer = null
	var best_score := INF
	for shark: SharkSwimmer in stage_env.get_ocean_sharks():
		if not shark.is_available_for_ocean_attack():
			continue
		var score := shark.position.distance_to(target)
		if not is_zero_approx(side) and signf(shark.position.x) != side:
			score += 10000.0
		if score < best_score:
			best_score = score
			chosen = shark
	if chosen == null:
		push_warning("practice_shark_approach: no shark is free")
		return null
	_practice_shark_saved = {
		"attack_speed": chosen.attack_speed, "orbit_radius": chosen.orbit_radius,
		"swim_speed": chosen.swim_speed, "ambient_acceleration": chosen.ambient_acceleration,
	}
	var start := Vector3(
		target.x + PRACTICE_SHARK_START_OFFSET.x,
		StageConstants.OCEAN_SURFACE_Y + PRACTICE_SHARK_START_OFFSET.y,
		target.z + PRACTICE_SHARK_START_OFFSET.z)
	if chosen.position.distance_to(start) > PRACTICE_SHARK_TELEPORT_DISTANCE:
		chosen.position = start
	chosen.attack_speed = PRACTICE_SHARK_FAST_SPEED
	if not chosen.begin_attack(PRACTICE_SHARK_PLAYER, target, stage_env.get_floor_center_z(), stage_env.get_floor_length()):
		_restore_practice_shark(chosen)
		return null
	_practice_shark = chosen
	_practice_shark_phase = 1
	return chosen


## 実演のサメを海の中へ帰す（もぐって、いつもの回遊へ戻る）。サメがいなければ何もしない。
func practice_shark_cancel() -> void:
	var shark := _practice_shark
	var managed := _practice_shark_phase != 0
	_practice_shark = null
	_practice_shark_phase = 0
	if shark == null or not is_instance_valid(shark) or not managed:
		return
	if shark.is_attacking and shark.get_attack_player_index() == PRACTICE_SHARK_PLAYER:
		shark.cancel_attack()
	_restore_practice_shark(shark)
	if not shark.is_attacking:
		shark.retire_after_result_dismount()


## 実演のサメ：かみつきの手前で止めて、その場でうろうろさせる。
func _update_practice_shark() -> void:
	var shark := _practice_shark
	if shark == null or not is_instance_valid(shark):
		_practice_shark = null
		_practice_shark_phase = 0
		return
	if _practice_shark_phase == 2:
		if shark.is_attacking:
			# 本当に海に落ちた人を襲いに行った：泳ぎ方を戻して、そちらに任せる。
			_restore_practice_shark(shark)
			_practice_shark = null
			_practice_shark_phase = 0
		return
	if not shark.is_attacking or shark.get_attack_player_index() != PRACTICE_SHARK_PLAYER:
		_hold_practice_shark(shark)
		return
	var route := shark.get_attack_route()
	var final_point: Vector3 = route[route.size() - 1] if not route.is_empty() else shark.position
	var distance := shark.position.distance_to(final_point)
	# 遠いうちは速く、近くでは遅く（かみつきの始まりの距離も速さで決まるので、止める位置も近くなる）。
	shark.attack_speed = PRACTICE_SHARK_FAST_SPEED if distance > PRACTICE_SHARK_NEAR_DISTANCE else PRACTICE_SHARK_NEAR_SPEED
	var bite_start := shark.bite_distance + shark.attack_speed * SharkSwimmer.BITE_LUNGE_DURATION
	if distance <= bite_start + PRACTICE_SHARK_HOLD_MARGIN or shark.get_attack_phase() == SharkSwimmer.AttackPhase.BITE:
		_hold_practice_shark(shark)


func _hold_practice_shark(shark: SharkSwimmer) -> void:
	var saved_speed := float(_practice_shark_saved.get("swim_speed", 1.0))
	shark.orbit_radius = PRACTICE_SHARK_LOITER_RADIUS
	shark.swim_speed = PRACTICE_SHARK_LOITER_SPEED * (signf(saved_speed) if not is_zero_approx(saved_speed) else 1.0)
	shark.ambient_acceleration = PRACTICE_SHARK_LOITER_ACCELERATION
	shark.attack_speed = float(_practice_shark_saved.get("attack_speed", shark.attack_speed))
	# 襲うのをやめると、いまの位置のまわりの小さな輪を回り始める。
	if shark.is_attacking and shark.get_attack_player_index() == PRACTICE_SHARK_PLAYER:
		shark.cancel_attack()
	_practice_shark_phase = 2


func _restore_practice_shark(shark: SharkSwimmer) -> void:
	for key: String in _practice_shark_saved:
		shark.set(key, _practice_shark_saved[key])
	_practice_shark_saved = {}


## 練習：その壁を空から落とす（本番の空撮の壁と同じ落ち方・音・火花と土ぼこり。揺れは小さめ）。
## delay 秒待ってから落ち始める。落ちている間は game_state が当たり判定から外し、着地で practice_wall_landed を出す。
func _begin_practice_wall_drop(wall: Node3D, delay: float) -> void:
	wall.set_meta(PRACTICE_DROP_META, {"timer": -maxf(delay, 0.0), "phase": 1})
	wall.position.y = PREVIEW_WALL_DROP_START_Y
	wall.scale = Vector3.ONE
	game_state.notify_practice_wall_dropping(int(wall.get_meta("wall_index", -1)))


func _advance_practice_wall_drop(wall: Node3D, dt: float) -> void:
	var drop: Dictionary = wall.get_meta(PRACTICE_DROP_META)
	var elapsed := float(drop.get("timer", 0.0)) + dt
	drop["timer"] = elapsed
	if int(drop.get("phase", 1)) == 1:
		var fall := clampf(elapsed / PREVIEW_WALL_DROP_DURATION, 0.0, 1.0)
		wall.position.y = lerpf(PREVIEW_WALL_DROP_START_Y, 0.0, fall * fall)
		if fall >= 1.0:
			drop["phase"] = 2
			drop["timer"] = 0.0
			wall.position.y = 0.0
			wall.scale = Vector3(1.16, 0.78, 1.16)
			_land_practice_wall(wall)
		return
	# 重い壁が一度つぶれて戻る（本番の空撮の壁と同じ）。
	var settle := clampf(elapsed / PREVIEW_WALL_SETTLE_DURATION, 0.0, 1.0)
	var eased := 1.0 - pow(1.0 - settle, 3.0)
	wall.position.y = sin(settle * PI) * 0.12 * (1.0 - settle)
	wall.scale = Vector3(lerpf(1.16, 1.0, eased), lerpf(0.78, 1.0, eased), lerpf(1.16, 1.0, eased))
	if settle >= 1.0:
		wall.position.y = 0.0
		wall.scale = Vector3.ONE
		wall.remove_meta(PRACTICE_DROP_META)


func _land_practice_wall(wall: Node3D) -> void:
	_spawn_merge_sparks(wall.global_position)
	_spawn_practice_wall_dust(wall.global_position)
	var camera := camera_controller.get_node_or_null("Camera3D") as Camera3D
	var distance := wall.global_position.distance_to(camera.global_position) if camera != null else 20.0
	var shake := clampf(PRACTICE_WALL_SHAKE_DISTANCE / maxf(1.0, distance), 0.12, PRACTICE_WALL_SHAKE_MAX)
	game_state.camera_shake = maxf(game_state.camera_shake, shake)
	AudioManager.play_sfx(&"wall_land", linear_to_db(clampf(shake / PRACTICE_WALL_SHAKE_MAX, 0.4, 1.0)))
	game_state.notify_practice_wall_landed(int(wall.get_meta("wall_index", -1)))


## 壁の足もとの土ぼこり（スタートバリアの着地と同じ見た目を、壁の幅で）。
func _spawn_practice_wall_dust(foot: Vector3) -> void:
	if _practice_wall_dust.is_empty():
		for dust_index: int in range(PRACTICE_WALL_DUST_POOL):
			var dust := CPUParticles3D.new()
			dust.name = "PracticeWallDust%d" % dust_index
			dust.emitting = false
			dust.amount = GraphicsQuality.particle_amount(48, GameManager.graphics_quality)
			dust.lifetime = 0.9
			dust.one_shot = true
			dust.explosiveness = 1.0
			dust.randomness = 1.0
			dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			dust.emission_box_extents = Vector3(StageConstants.QUIZ_WALL_HALF_WIDTH, 0.3, 0.6)
			dust.spread = 180.0
			dust.initial_velocity_min = 2.5
			dust.initial_velocity_max = 7.0
			dust.gravity = Vector3(0, -3.0, 0)
			dust.scale_amount_min = 0.3
			dust.scale_amount_max = 0.9
			dust.color = Color(0.5, 0.5, 0.6, 0.5)
			var material := StandardMaterial3D.new()
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.albedo_color = Color(0.6, 0.6, 0.7, 0.4)
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			material.billboard_keep_scale = true
			var quad := QuadMesh.new()
			quad.material = material
			dust.mesh = quad
			wall_container.add_child(dust)
			_practice_wall_dust.append(dust)
	var dust := _practice_wall_dust[_practice_wall_dust_cursor]
	_practice_wall_dust_cursor = (_practice_wall_dust_cursor + 1) % _practice_wall_dust.size()
	if not is_instance_valid(dust):
		return
	dust.global_position = foot + Vector3(0.0, StageConstants.FLOOR_TOP_Y + 0.25, -0.6)
	dust.restart()
	dust.emitting = true


## 練習の問題の差し替え（set_practice_quizzes）のあと、まだ通っていない壁の選択肢の数（2・4）とボスの見た目を作り直す。
## いまの壁の問題文と選択肢は _update_wall_labels が毎フレーム入れる。
func _refresh_practice_wall_looks() -> void:
	for wall: Node3D in _active_walls:
		if not is_instance_valid(wall) or not wall.has_meta("wall_index"):
			continue
		var idx := int(wall.get_meta("wall_index"))
		var retiring := wall.has_method("is_retiring_after_pass") and bool(wall.call("is_retiring_after_pass"))
		if idx < game_state.current_wall_index or retiring:
			continue
		if idx != game_state.current_wall_index and wall.has_method("set_quiz"):
			wall.set_quiz(null, game_state.num_choices_for_index(idx))
		if wall.has_method("set_is_boss"):
			wall.set_is_boss(game_state.is_boss_index(idx))


## practice_drop_current_wall：いまの壁を空から落とし直す（まだ作っていない壁は、_update_walls が作るときに落とす）。
func _on_practice_wall_drop_requested(wall_index: int) -> void:
	var wall := practice_wall_node(wall_index)
	if wall != null:
		_begin_practice_wall_drop(wall, 0.0)


## 練習のやり直し・生き返り（game_state.practice_player_reset）：その人の死んだ見た目を全部戻す。
## 次のフレームから普通に立って見える（体の破片・ラグドール・サメの襲撃・サメの画面の光・カメラの死の演出）。
func _on_practice_player_reset(player_index: int) -> void:
	var attack_variant: Variant = _ocean_attack_sharks.get(player_index)
	var attack_shark := attack_variant as SharkSwimmer
	if attack_shark != null and is_instance_valid(attack_shark):
		attack_shark.cancel_attack()
	_ocean_attack_sharks.erase(player_index)
	if _ghost_shark_ride_controller != null and bool(get_ghost_shark_presentation(player_index).get("active", false)):
		# ゴーストから戻す：サメは海へもぐって泳ぎに戻り、乗り手・照準・メーターも片づく。
		_ghost_shark_ride_controller.practice_end_ride()
	# スコアタワーの演出のあとで回をやり直したら、演出の舞台と結果の見た目（隠した体・幽霊）も片づける。
	if _result_ceremony_director != null and not game_state.result_presentation_active:
		var finale_stage: ResultFinaleStage = (_result_ceremony_director as ResultCeremonyDirector).stage()
		if finale_stage != null and finale_stage.is_built():
			_result_ceremony_director.force_cleanup()
	if camera_controller != null and camera_controller.has_method("practice_clear_death"):
		camera_controller.practice_clear_death()
	var gameplay_hud := get_node_or_null("GameplayHUD")
	if gameplay_hud != null and gameplay_hud.has_method("practice_clear_flashes"):
		gameplay_hud.practice_clear_flashes()
	var death_wipe := get_node_or_null("DeathWipeLayer/DeathWipe")
	if death_wipe != null and death_wipe.has_method("practice_reset"):
		death_wipe.practice_reset(player_index)
	var controller := player_node as PlayerController
	if controller != null:
		controller.practice_reset_player(player_index)

func _setup_ocean_shark_signals() -> void:
	if stage_env == null:
		return
	for shark: SharkSwimmer in stage_env.get_ocean_sharks():
		var callback: Callable = _on_shark_attack_reached.bind(shark)
		if not shark.attack_reached.is_connected(callback):
			shark.attack_reached.connect(callback)


func _on_player_entered_ocean(player_index: int, local_position: Vector3) -> void:
	if particle_spawner.has_method("spawn_ocean_splash"):
		particle_spawner.spawn_ocean_splash(local_position)
	_start_ocean_shark_attack(player_index, local_position)
	# 観客：落ちたプレイヤーのファンは頭を抱え、近くの席は息をのむ。
	_crowd_cues.on_miss(player_index)
	_crowd_cues.on_shock(local_position.z)
	_crowd_mood.on_out(player_index)


func _on_crowd_health_changed(player_index: int, previous_hp: int, hp: int) -> void:
	if hp < previous_hp and hp > 0:
		_crowd_cues.on_hurt(player_index)
		_crowd_mood.on_hurt(player_index)


func _on_crowd_saw_catch(player_index: int) -> void:
	_crowd_cues.on_miss(player_index)
	_crowd_mood.on_out(player_index)
	_crowd_cues.on_shock(game_state.player_local_z if player_index == 1 else game_state.player2_local_z)


## 違う扉を選んだプレイヤー（判定された中で正解の側にいない人）。
func _on_crowd_question_decided(_question_index: int, winner_mask: int) -> void:
	var wrong := game_state.get_question_evaluated_mask() & ~winner_mask
	for player_index: int in [1, 2]:
		if wrong & (1 << (player_index - 1)):
			_crowd_cues.on_miss(player_index)
			_crowd_mood.on_miss(player_index)
		elif winner_mask & (1 << (player_index - 1)):
			_crowd_mood.on_correct(player_index)


## 観客の合図を進め、ゴール観客席と左右のスタンド（座席の観客とマスコット）へ渡す。
func _update_crowd(dt: float) -> void:
	var camera := camera_controller.get_node_or_null("Camera3D") as Camera3D
	var stands := stage_env.get_node_or_null("Grandstands") as Node3D if is_instance_valid(stage_env) else null
	if stands != null:
		_crowd_cues.course_z = stands.global_position.z
	if is_instance_valid(_goal_stand):
		_crowd_cues.goal_course = _goal_stand.global_position.z - _crowd_cues.course_z
	# サメに食べられた瞬間も、近くの席が息をのむ。
	var sharks := (1 if game_state.p1_shark_killed else 0) | (2 if game_state.p2_shark_killed else 0)
	for player_index: int in [1, 2]:
		var bit := 1 << (player_index - 1)
		if sharks & bit and not _crowd_shark_mask & bit:
			_crowd_cues.on_shock(game_state.player_local_z if player_index == 1 else game_state.player2_local_z)
	_crowd_shark_mask = sharks
	_crowd_cues.update(dt, game_state, _goal_stand.side_crowd_reaction() if is_instance_valid(_goal_stand) else {},
		_result_ceremony_director)
	if is_instance_valid(_goal_stand):
		# The scoreboard plays the programme (highlights, records) once the match is saved.
		_goal_stand.update_stand(dt, game_state, _result_ceremony_director, camera,
			_match_reel == null or _match_reel.is_ready(), _crowd_cues)
	GrandstandCrowdScript.follow_cues(_crowd_cues)
	if _is_practice():
		_hide_stand_mascots()
	else:
		GrandstandCrowdScript.update_mascots(_crowd_cues, dt, camera)
		# 客の出入り：来る・売店へ行く・帰る。カメラに映るブロックの客だけが歩く。
		_crowd_mood.update(dt, game_state, _crowd_cues)
		GrandstandCrowdScript.update_sim(_crowd_mood, dt, camera)


## 練習のときは客席のハテナ（StandMascot）を隠す。舞台に立つ案内役のハテナと2人いるように見えないように。
## 客席は床の長さに合わせて後から伸び、マスコットもそのとき置かれるので、毎フレーム見る。
func _hide_stand_mascots() -> void:
	for crowd: Variant in GrandstandCrowdScript._crowds:
		if is_instance_valid(crowd) and is_instance_valid(crowd.mascot):
			crowd.mascot.visible = false
	if is_instance_valid(_goal_stand) and is_instance_valid(_goal_stand.mascot):
		_goal_stand.mascot.visible = false


func _start_ocean_shark_attack(player_index: int, target_position: Vector3) -> void:
	if stage_env == null:
		return
	var assigned_variant: Variant = _ocean_attack_sharks.get(player_index)
	var assigned_shark: SharkSwimmer = assigned_variant as SharkSwimmer
	if assigned_shark != null and is_instance_valid(assigned_shark):
		assigned_shark.set_attack_target(target_position)
		return

	var selected_shark: SharkSwimmer = null
	var best_score: float = INF
	var target_side: float = 0.0
	if absf(target_position.x) >= StageConstants.FLOOR_HALF_WIDTH:
		target_side = signf(target_position.x)
	for shark: SharkSwimmer in stage_env.get_ocean_sharks():
		if not shark.is_available_for_ocean_attack():
			continue
		var shark_side: float = signf(shark.position.x)
		var opposite_side_penalty: float = (
			10000.0
			if not is_zero_approx(target_side) and shark_side != target_side
			else 0.0
		)
		var score: float = opposite_side_penalty + shark.position.distance_to(target_position)
		if score < best_score:
			best_score = score
			selected_shark = shark

	if selected_shark == null:
		push_warning("No available shark for ocean attack on P%d" % player_index)
		return
	if selected_shark.begin_attack(
		player_index,
		target_position,
		stage_env.get_floor_center_z(),
		stage_env.get_floor_length()
	):
		_ocean_attack_sharks[player_index] = selected_shark


func get_ocean_attack_shark_position(player_index: int) -> Variant:
	var shark_variant: Variant = _ocean_attack_sharks.get(player_index)
	var shark: SharkSwimmer = shark_variant as SharkSwimmer
	if shark != null and is_instance_valid(shark):
		return shark.global_position
	if _ghost_shark_ride_controller != null:
		var presentation: Dictionary = (
			_ghost_shark_ride_controller.get_presentation_state(player_index)
		)
		if bool(presentation.get("active", false)):
			return presentation.get("focus", null)
	return null


## いま出ている壁の選択肢と問題文が映っている画面上の範囲（ゲームHUDが頭上の名前を薄くする判定に使う）。
func get_choice_screen_rects(camera: Camera3D) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for wall: Node3D in _active_walls:
		if is_instance_valid(wall) and wall.is_visible_in_tree() and wall.has_method("get_choice_screen_rects"):
			rects.append_array(wall.call("get_choice_screen_rects", camera))
	return rects


func is_problem_wall_occluding_segment(
	segment_start: Vector3,
	segment_end: Vector3
) -> bool:
	for wall: Node3D in _active_walls:
		if not is_instance_valid(wall) or not wall.is_visible_in_tree():
			continue
		if (
			wall.has_method("is_retiring_after_pass")
			and bool(wall.call("is_retiring_after_pass"))
		):
			continue
		if wall.has_method("is_solid_frame_occluding_segment"):
			if bool(wall.call(
				"is_solid_frame_occluding_segment",
				segment_start,
				segment_end
			)):
				return true
			continue
		for child: Node in wall.get_children():
			var mesh_instance := child as MeshInstance3D
			if (
				mesh_instance == null
				or mesh_instance.mesh == null
				or not mesh_instance.is_visible_in_tree()
			):
				continue
			var inverse_transform := mesh_instance.global_transform.affine_inverse()
			var local_start := inverse_transform * segment_start
			var local_end := inverse_transform * segment_end
			if mesh_instance.get_aabb().intersects_segment(local_start, local_end) != null:
				return true
	return false


func get_ocean_attack_shark_intensity(player_index: int) -> float:
	var shark_variant: Variant = _ocean_attack_sharks.get(player_index)
	var shark: SharkSwimmer = shark_variant as SharkSwimmer
	if shark != null and is_instance_valid(shark):
		return shark.get_attack_intensity()
	if _ghost_shark_ride_controller != null:
		var presentation: Dictionary = (
			_ghost_shark_ride_controller.get_presentation_state(player_index)
		)
		if bool(presentation.get("active", false)):
			var duration := maxf(float(presentation.get("duration", 4.0)), 0.001)
			return clampf(float(presentation.get("elapsed", 0.0)) / duration, 0.0, 1.0)
	return 0.0


func get_ghost_shark_presentation(player_index: int) -> Dictionary:
	if _ghost_shark_ride_controller == null:
		return {"active": false}
	return _ghost_shark_ride_controller.get_presentation_state(player_index)


func is_ghost_shark_control_active(player_index: int) -> bool:
	if _ghost_shark_ride_controller == null:
		return false
	return _ghost_shark_ride_controller.is_control_active_for_player(player_index)


func is_ghost_charge_tutorial_active() -> bool:
	return (
		_ghost_shark_ride_controller != null
		and _ghost_shark_ride_controller.is_charge_tutorial_active()
	)


## タスクが揃っても、ここでは次へ進めない。体当たりで海へ落ちた標的がサメに食べられるところまで見せてから、
## game_state が tutorial_ghost_practice_ready を出す（_on_tutorial_ghost_practice_ready）。
func _on_tutorial_ghost_aim_used(player_index: int) -> void:
	if game_state:
		game_state.register_tutorial_ghost_aim(player_index)


func _on_tutorial_ghost_charge_resolved(player_index: int, hit: bool, power: float) -> void:
	if game_state:
		game_state.register_tutorial_ghost_charge(player_index, hit, power)


func _on_tutorial_ghost_practice_ready() -> void:
	call_deferred("_finish_tutorial_ghost_practice")


func _finish_tutorial_ghost_practice() -> void:
	if _ghost_shark_ride_controller:
		_ghost_shark_ride_controller.force_cleanup()
	if game_state:
		game_state.finish_tutorial_ghost_step()


func _on_tutorial_presentation_requested(presentation_id: String, context: Dictionary) -> void:
	if presentation_id == "solo_stage_complete":
		var stage_hud: Node = get_node_or_null("GameplayHUD")
		if stage_hud != null and stage_hud.has_method("show_solo_stage_tutorial_complete"):
			stage_hud.call(
				"show_solo_stage_tutorial_complete",
				float(context.get("duration", 3.2)),
			)
		return
	if presentation_id != "duo_stage_complete":
		return
	# 2Pコースの締めは完了カードに花火と紙吹雪を重ねて祝う。
	var celebration_z := (
		game_state.goal_z - game_state.world_scroll_z
		if game_state.goal_z > 0.0
		else 36.0
	)
	if particle_spawner.has_method("spawn_fireworks"):
		particle_spawner.spawn_fireworks(Vector3(0.0, 0.0, celebration_z))
	var gameplay_hud: Node = get_node_or_null("GameplayHUD")
	if gameplay_hud == null:
		return
	if gameplay_hud.has_method("show_duo_stage_tutorial_complete"):
		gameplay_hud.call(
			"show_duo_stage_tutorial_complete",
			float(context.get("duration", 3.2)),
		)
	if gameplay_hud.has_method("play_tutorial_completion_celebration"):
		gameplay_hud.call("play_tutorial_completion_celebration")


func _on_tutorial_customize_handoff_requested() -> void:
	if _tutorial_customize_handoff_in_progress:
		return
	_tutorial_customize_handoff_in_progress = true
	call_deferred("_change_to_customize_tutorial_menu")


func _change_to_customize_tutorial_menu() -> void:
	await get_tree().process_frame
	await SceneTransition.fade_to_color_and_wait(Color.BLACK)
	get_tree().change_scene_to_file("res://ui/main_menu.tscn")


func has_player_death_exploded(player_index: int) -> bool:
	if player_node == null or not player_node.has_method("has_player_death_exploded"):
		return false
	return bool(player_node.call("has_player_death_exploded", player_index))


func _update_ocean_shark_attacks() -> void:
	var player_count: int = maxi(1, game_state.num_players)
	for player_index: int in range(1, player_count + 1):
		# 練習でかまれたあと（REPORT_AFTER_BITE）は、戻されるまで次のサメを出さない。
		if game_state.is_player_waiting_for_shark(player_index) and not game_state.is_practice_bitten(player_index):
			var target_position: Vector3 = game_state.get_ocean_player_local_position(player_index)
			if not _ocean_attack_sharks.has(player_index):
				_start_ocean_shark_attack(player_index, target_position)
			var shark_variant: Variant = _ocean_attack_sharks.get(player_index)
			var shark: SharkSwimmer = shark_variant as SharkSwimmer
			if shark != null and is_instance_valid(shark):
				# Refresh the target every frame so the bite stays locked to the player.
				shark.set_attack_target(target_position)
		elif _ocean_attack_sharks.has(player_index):
			var stale_variant: Variant = _ocean_attack_sharks.get(player_index)
			var stale_shark: SharkSwimmer = stale_variant as SharkSwimmer
			if stale_shark != null and is_instance_valid(stale_shark):
				stale_shark.cancel_attack()
			_ocean_attack_sharks.erase(player_index)


func _on_shark_attack_reached(player_index: int, shark: SharkSwimmer) -> void:
	var is_remote_client: bool = (
		_net_state != null
		and _net_state.is_online
		and not NetworkManager.is_host
	)
	if is_remote_client:
		return

	var assigned_variant: Variant = _ocean_attack_sharks.get(player_index)
	var assigned_shark: SharkSwimmer = assigned_variant as SharkSwimmer
	if assigned_shark != shark or not game_state.is_player_waiting_for_shark(player_index):
		return
	_ocean_attack_sharks.erase(player_index)
	if _ghost_shark_ride_controller:
		_ghost_shark_ride_controller.remember_ocean_death_shark(player_index, shark)

	var attack_position: Vector3 = (
		Vector3(game_state.player_x, game_state.player_y, game_state.player_local_z)
		if player_index == 1
		else Vector3(game_state.player2_x, game_state.player2_y, game_state.player2_local_z)
	)
	var attack_forward: Vector3 = -shark.global_basis.z
	if _net_state != null and _net_state.is_online:
		_net_state.send_shark_impact(player_index, attack_position, attack_forward)
	_play_shark_impact(player_index, attack_position, attack_forward)
	game_state.complete_ocean_shark_attack(player_index)


## サメの噛みつき演出。ホストは判定と同時に、オンラインのゲストはホストのイベントで再生する。
func _play_shark_impact(player_index: int, attack_position: Vector3, attack_forward: Vector3) -> void:
	if _net_state != null and _net_state.is_guest():
		var stale_variant: Variant = _ocean_attack_sharks.get(player_index)
		var stale_shark: SharkSwimmer = stale_variant as SharkSwimmer
		if stale_shark != null and is_instance_valid(stale_shark):
			stale_shark.cancel_attack()
		_ocean_attack_sharks.erase(player_index)
	if particle_spawner.has_method("spawn_shark_impact"):
		particle_spawner.spawn_shark_impact(attack_position, attack_forward)
	if camera_controller != null and camera_controller.has_method("trigger_ocean_attack_impact"):
		camera_controller.trigger_ocean_attack_impact()
	if game_state.num_players < 2:
		var gameplay_hud: Node = get_node_or_null("GameplayHUD")
		if gameplay_hud != null and gameplay_hud.has_method("play_shark_impact_flash"):
			gameplay_hud.play_shark_impact_flash()
	else:
		var death_wipe: Node = get_node_or_null("DeathWipeLayer/DeathWipe")
		if death_wipe != null and death_wipe.has_method("play_shark_impact_flash"):
			death_wipe.play_shark_impact_flash(player_index)
	if player_node is PlayerController:
		player_node.begin_ocean_shark_explosion(player_index, game_state)


## 重い表示系は黒画面内で予熱する。オンラインでヘリ投入が有効なときは準備画面を先に開示し、
## 問題ロードと投入演出を並列化する。オフラインは10問とステージ構築が完了してから開示する。
## オンラインのホストは、VS の覆いが開ききってから問題生成を始める（GameState.start_game(true)）。
func _reveal_after_transition() -> void:
	if not SceneTransition.is_transitioning():
		game_state.begin_deferred_quiz_generation()
		return
	await _prepare_world_visuals_under_cover()
	if not is_inside_tree():
		return
	if _is_practice():
		# 練習は問題の生成を待たない（台本の問題だけを使う）。表示の予熱が済んだらすぐ開く。
		# 予熱で組んだ空のプレビュー壁は、始まり方が本番と同じ（WAITING_START）ときだけ使う。
		if game_state.game_state not in [Constants.STATE_PRELOADING, Constants.STATE_WAITING_START]:
			_clear_preview_walls()
		SceneTransition.reveal_current()
		return
	var online := _net_state != null and _net_state.is_online
	# Online helicopter arrival may own the visible preparation window so quiz
	# generation continues behind it. Offline 10-question rounds must keep the
	# black cover until every quiz and the world load are finished; wall drops
	# still wait for the reveal wipe to complete. Online never waits for quizzes
	# here: the host only starts generating once the screen has opened.
	var parallel_arrival_active := is_start_presentation_locked()
	if _uses_offline_quiz_source() and not online:
		await _wait_for_offline_transition_ready()
	elif parallel_arrival_active:
		print("[GameWorld] Quiz preparation and helicopter arrival are running in parallel")
	if online and is_inside_tree():
		await _sync_online_reveal()
	if is_inside_tree():
		SceneTransition.reveal_current()
		await _begin_deferred_quiz_generation_after_reveal()


## ゴール観客席（10 問のゴールと、2 人エンドレスの両者脱落の結果発表アリーナ）：観客・掲示板と、観客が投げる卵、
## 体や床で割れた中身（白身・黄身・したたり・糸・筋）。どれも試合の終わりに初めて出て、新しい PC では 1 回に
## 1〜2 秒止まっていた。覆いの下で、カメラの前に一時的な観客席と体を置き、体と床に 1 個ずつ卵を当てて描く。
## 観客席は大きいので、起動してから 1 回だけ（描き方の部品は、シェーダーが残るあいだ使い回される）。
static var _goal_stand_prewarmed := false
static var _goal_stand_prewarm_spectators := 0

func _begin_goal_stand_render_prewarm(camera: Camera3D) -> Dictionary:
	if _goal_stand_prewarmed or camera == null or not is_instance_valid(camera):
		return {}
	if not (game_state.mode == Constants.MODE_TEN or (game_state.mode == Constants.MODE_ENDLESS and game_state.num_players >= 2)):
		return {}
	_goal_stand_prewarmed = true
	var stand := GoalStand.new()
	stand.setup(GameManager.graphics_quality)
	stand.name = "GoalStandPrewarm"
	camera.add_child(stand)
	stand.position = Vector3(0.0, -10.0, -60.0)
	# 観客は試合中に少しずつ席に着くので、予熱用の席には役ごとに 1 人ずつ座らせて描く。
	var spectators_drawn := stand.spawn_render_prewarm_sample(camera)
	var body_root := Node3D.new()
	body_root.name = "EggTargetPrewarm"
	camera.add_child(body_root)
	body_root.position = Vector3(1.4, -0.9, -5.5)
	var parts := EmoteBlockmanPreview.build_player_skeleton(true, body_root, game_state.p1_hat, 0, game_state.get_display_skin(1))
	var target := parts.get("lower_torso") as Node3D
	var from := camera.global_transform * Vector3(-1.0, 0.6, -3.0)
	if target != null and stand.eggs != null:
		stand.eggs.launch(from, target.global_position, 0.12, target, false)
		stand.eggs.launch(from, camera.global_transform * Vector3(-1.6, -1.5, -6.0), 0.12, null, true)
		if stand.eggs.contents != null:
			stand.eggs.contents.begin_render_prewarm(camera)
	_goal_stand_prewarm_spectators = spectators_drawn
	return {"stand": stand, "body": body_root}


func _drive_goal_stand_render_prewarm(delta: float, prewarm: Dictionary, camera: Camera3D) -> void:
	var stand := prewarm.get("stand") as GoalStand
	if stand != null and is_instance_valid(stand) and stand.eggs != null:
		stand.eggs.update(delta, camera)


## 画面遷移の覆い（ワイプ、オンラインは稲妻で割れて開く VS）が開ききってから問題生成を始める。
## 開く演出を問題生成の処理で止めないため。メニューからの開始・リトライ・オンラインのホストで共通。
## 覆いが閉じたまま残っても始められるよう、ONLINE_QUIZ_START_TIMEOUT 秒で待つのをやめる。
func _begin_deferred_quiz_generation_after_reveal() -> void:
	if not game_state.quiz_generation_deferred:
		return
	var deadline := Time.get_ticks_msec() + int(ONLINE_QUIZ_START_TIMEOUT * 1000.0)
	while SceneTransition.is_transitioning() and Time.get_ticks_msec() < deadline and is_inside_tree():
		await get_tree().process_frame
	if is_inside_tree():
		print("[GameWorld] Screen opened; starting quiz generation")
		game_state.begin_deferred_quiz_generation()


## オンライン：両方の画面の準備がそろってから、同じ時刻に覆いを開く（docs/online_match_staging/spec.md 12）。
## ゲストは ready {phase: loaded} を送って evt reveal を待ち、ホストはゲストの loaded を待って 250 ms 先の時刻を送る。
## どちらも 4 秒たったら待つのをやめて、自分の準備ができしだい開く。
func _sync_online_reveal() -> void:
	var deadline := Time.get_ticks_msec() + int(ONLINE_REVEAL_SYNC_TIMEOUT * 1000.0)
	if _net_state.is_guest():
		NetworkManager.send("ready", {"phase": "loaded"})
		while _net_state.reveal_at_ms < 0.0 and Time.get_ticks_msec() < deadline and is_inside_tree():
			await get_tree().process_frame
	else:
		while not _net_state.guest_loaded and Time.get_ticks_msec() < deadline and is_inside_tree():
			await get_tree().process_frame
		if _net_state.guest_loaded:
			_net_state.reveal_at_ms = NetworkManager.server_time_ms() + ONLINE_REVEAL_LEAD_MS
			NetworkManager.send("evt", {"event": "reveal", "at": _net_state.reveal_at_ms})
	if _net_state.reveal_at_ms > 0.0:
		var latest := Time.get_ticks_msec() + 1000
		while NetworkManager.server_time_ms() < _net_state.reveal_at_ms and Time.get_ticks_msec() < latest and is_inside_tree():
			await get_tree().process_frame


## 問題生成やプレビュー壁の状態機械には触れず、表示系だけを黒画面中に準備する。
## 試合中に出るもの（壁・扉の破片・死亡演出・半透明の点滅体・爆発・粒子・サメの水柱など）を実際のステージと
## カメラで描き、描画の部品（パイプライン）を作り終えるまで待ってから覆いを外す。新しい PC では、ここで作らずに
## 試合中に初めて出すと、作り終えるまで画面が止まる（間違えたとき約 1 秒・サメにかまれたとき約 2 秒）。
func _prepare_world_visuals_under_cover() -> void:
	var player_controller := player_node as PlayerController
	if player_controller != null:
		player_controller.prepare_for_loading(game_state)
	var helicopter_prewarm_report: Dictionary = {}
	if _helicopter_arrival_director != null:
		helicopter_prewarm_report = _helicopter_arrival_director.begin_render_prewarm()
	var portal_prewarm_report: Dictionary = {}
	var prewarm_camera := camera_controller.get_node_or_null("Camera3D") as Camera3D
	if _ghost_shark_ride_controller != null:
		portal_prewarm_report = (
			_ghost_shark_ride_controller.begin_return_portal_render_prewarm(prewarm_camera)
		)
	var result_prewarm_report: Dictionary = {}
	var result_fx_layer: CanvasLayer = null
	if _result_ceremony_director != null:
		result_prewarm_report = _result_ceremony_director.begin_render_prewarm(prewarm_camera)
		if not bool(result_prewarm_report.get("skipped", false)):
			# 結果発表の 2D の光の輪（加算合成）。
			result_fx_layer = ResultFinaleHud.make_render_prewarm_layer()
			if result_fx_layer != null:
				add_child(result_fx_layer)
	# The sudden death shaft is small: built and drawn once with the match (docs 5.5).
	var sudden_death_prewarm_report: Dictionary = _sudden_death_director.begin_render_prewarm(prewarm_camera)
	var wall_prewarm_report: Dictionary = _begin_preview_wall_render_prewarm(prewarm_camera)
	var death_pieces: Node3D = player_controller.begin_death_render_prewarm(prewarm_camera)
	if game_state.num_players >= 2:
		player_controller.begin_duo_render_prewarm(prewarm_camera, death_pieces)
		# 脱落した人がサメに乗るときの光の柱の素材（複製が重いので、覆いの下で先に作る。2 回目からは作らない）。
		SharkSwimmer.prewarm_localized_ghost_mount_beams()
	if _uses_elimination_lasso():
		_elimination_lasso.begin_render_prewarm(prewarm_camera)
	var death_wipe: Node = get_node_or_null("DeathWipeLayer/DeathWipe")
	if death_wipe != null:
		death_wipe.begin_render_prewarm(get_viewport().world_3d, prewarm_camera)
	var particle_prewarm_count := 0
	if particle_spawner != null and particle_spawner.has_method("begin_render_prewarm"):
		particle_prewarm_count = int(particle_spawner.call("begin_render_prewarm", prewarm_camera))
	# のこぎりの台車の火花（走り出すまで出ない）。
	var saw_sparks: GPUParticles3D = null
	if game_state.uses_saw_chase() and not _replay_mode:
		saw_sparks = SawWheelSparks.make_render_prewarm_emitter(prewarm_camera)
		particle_prewarm_count += 1 if saw_sparks != null else 0
	# のこぎりに巻き込まれた扉の破片の粒（door_debris_chips.gd）。
	var door_debris := get_node_or_null("DoorDebrisCourse")
	if door_debris != null:
		door_debris.call("begin_render_prewarm", prewarm_camera)
	var key_hints_prewarmed := false
	if _countdown_key_hints != null:
		key_hints_prewarmed = bool(_countdown_key_hints.call("begin_render_prewarm"))
	# ゴール観客席と、観客が投げる卵（起動してから 1 回だけ）。
	var stand_prewarm: Dictionary = _begin_goal_stand_render_prewarm(prewarm_camera)
	# ゴール観客席の掲示板で勝った人を映す小さな画面（結果発表で初めて映す）。
	var portrait_prewarm: Array[SubViewport] = []
	for player_index: int in range(1, mini(game_state.num_players, 2) + 1):
		var portrait: Dictionary = GoalStandScoreboard.build_portrait(
			self, player_index, game_state.p1_hat if player_index == 1 else game_state.p2_hat,
			game_state.get_display_skin(player_index))
		var portrait_viewport := portrait.viewport as SubViewport
		portrait_viewport.name = "PortraitPrewarmP%d" % player_index
		portrait_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		portrait_prewarm.append(portrait_viewport)

	var pipeline_compilations_before: int = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW
	)
	for _render_frame: int in range(WORLD_VISUAL_PREP_RENDER_FRAMES):
		if DisplayServer.get_name() == "headless":
			await get_tree().process_frame
		else:
			await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
	# 決まったフレーム数では足りない（新しい PC では裏で作る部品が数秒かかる）。作る数が増えなくなるまで描き続ける。
	# 観客席の卵は、割れてからしたたり・筋が出るまで少しかかるので、最低でもその分（約 2.5 秒）は描き続ける。
	var settle: Dictionary = await PipelineWatch.wait_until_settled(self, WORLD_VISUAL_PREP_SETTLE_MAX_FRAMES, 3,
		_drive_goal_stand_render_prewarm.bind(stand_prewarm, prewarm_camera), 150 if not stand_prewarm.is_empty() else 0)
	if not is_inside_tree():
		return
	# 試し描きした物を捨てる前に、描いた材質を持ち続ける（捨てると描き方ごと消えて、試合中に作り直す）。
	var kept_materials := PipelineWatch.keep_materials(self)
	var stand_report := {}
	var stand_node := stand_prewarm.get("stand") as GoalStand
	if stand_node != null and is_instance_valid(stand_node) and stand_node.eggs != null:
		stand_report = {"hits": stand_node.eggs.hits, "misses": stand_node.eggs.misses, "active": stand_node.eggs.active_counts()}
	if particle_spawner != null and particle_spawner.has_method("end_render_prewarm"):
		particle_spawner.call("end_render_prewarm")
	if saw_sparks != null and is_instance_valid(saw_sparks):
		saw_sparks.queue_free()
	if door_debris != null and is_instance_valid(door_debris):
		door_debris.call("end_render_prewarm")
	if _countdown_key_hints != null:
		_countdown_key_hints.call("end_render_prewarm")
	for portrait_viewport: SubViewport in portrait_prewarm:
		portrait_viewport.queue_free()
	for prewarm_node: Variant in stand_prewarm.values():
		if prewarm_node is Node and is_instance_valid(prewarm_node):
			(prewarm_node as Node).queue_free()
	if death_wipe != null:
		death_wipe.end_render_prewarm()
	if _elimination_lasso != null:
		_elimination_lasso.end_render_prewarm()
	death_pieces.queue_free()
	_end_preview_wall_render_prewarm()
	if _ghost_shark_ride_controller != null:
		_ghost_shark_ride_controller.end_return_portal_render_prewarm()
	if _result_ceremony_director != null:
		_result_ceremony_director.end_render_prewarm()
	if result_fx_layer != null and is_instance_valid(result_fx_layer):
		result_fx_layer.queue_free()
	_sudden_death_director.end_render_prewarm()
	if _helicopter_arrival_director != null:
		_helicopter_arrival_director.end_render_prewarm()
	# queue_freeした予熱ノードを、開示前に確実にツリーから取り除く。
	await get_tree().process_frame
	if not is_inside_tree():
		return

	# オフラインは10問・壁の完了待ちがあるので、800msの下限パッドは重ねない。
	if not _uses_offline_quiz_source():
		var minimum_end_msec: int = _world_visual_prep_started_msec + WORLD_VISUAL_PREP_MIN_MSEC
		while is_inside_tree() and Time.get_ticks_msec() < minimum_end_msec:
			await get_tree().process_frame
		if not is_inside_tree():
			return

	_world_visual_prep_report = _collect_world_visual_prep_report(player_controller)
	_world_visual_prep_report["elapsed_msec"] = (
		Time.get_ticks_msec() - _world_visual_prep_started_msec
	)
	_world_visual_prep_report["render_frames"] = WORLD_VISUAL_PREP_RENDER_FRAMES + int(settle.get("frames", 0))
	_world_visual_prep_report["pipelines_settled"] = bool(settle.get("settled", false))
	_world_visual_prep_report["particle_prewarm"] = particle_prewarm_count
	_world_visual_prep_report["key_hints_prewarm"] = key_hints_prewarmed
	_world_visual_prep_report["kept_materials"] = kept_materials
	stand_report["spectators"] = _goal_stand_prewarm_spectators
	_world_visual_prep_report["goal_stand_prewarm"] = stand_report
	_world_visual_prep_report["ghost_portal_prewarm"] = portal_prewarm_report
	_world_visual_prep_report["result_ceremony_prewarm"] = result_prewarm_report
	_world_visual_prep_report["sudden_death_prewarm"] = sudden_death_prewarm_report
	_world_visual_prep_report["helicopter_arrival_prewarm"] = helicopter_prewarm_report
	_world_visual_prep_report["preview_wall_prewarm"] = wall_prewarm_report
	_world_visual_prep_report["death_effects_prewarmed"] = true
	if not bool(portal_prewarm_report.get("ready", false)):
		_world_visual_prep_report["ready"] = false
		var missing_variant: Variant = _world_visual_prep_report.get("missing", [])
		if missing_variant is Array:
			var missing_components: Array = missing_variant
			missing_components.append("ghost_portal")
	if not bool(result_prewarm_report.get("ready", false)):
		_world_visual_prep_report["ready"] = false
		var result_missing_variant: Variant = _world_visual_prep_report.get("missing", [])
		if result_missing_variant is Array:
			var result_missing_components: Array = result_missing_variant
			result_missing_components.append("result_ceremony")
	if not bool(wall_prewarm_report.get("ready", false)):
		_world_visual_prep_report["ready"] = false
		var wall_missing_variant: Variant = _world_visual_prep_report.get("missing", [])
		if wall_missing_variant is Array:
			var wall_missing_components: Array = wall_missing_variant
			wall_missing_components.append("preview_walls")
	_world_visual_prep_report["draw_pipeline_compilations"] = max(
		0,
		RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW
		) - pipeline_compilations_before
	)
	_world_visual_prepared = true
	if not bool(_world_visual_prep_report.get("ready", false)):
		push_warning(
			"World visual preparation completed with missing components: %s"
			% str(_world_visual_prep_report.get("missing", []))
		)
	print("[GameWorld] World visuals prepared under black cover: %s" % str(_world_visual_prep_report))


func _collect_world_visual_prep_report(player_controller: PlayerController) -> Dictionary:
	var grandstand_count: int = stage_env.get_grandstand_count() if stage_env else 0
	var shark_count: int = stage_env.get_ocean_sharks().size() if stage_env else 0
	var stage_ready: bool = (
		stage_env != null
		and stage_env.floor_mesh != null
		and stage_env.environment_node != null
		and stage_env.directional_light != null
		and stage_env.weather_cycle != null
		and stage_env.has_ocean_surface()
		and grandstand_count == 2
		and shark_count > 0
	)
	var player_ready: bool = (
		player_controller != null
		and not player_controller.p1_parts.is_empty()
		and (
			game_state.num_players < 2
			or (
				player_controller.p2_container != null
				and not player_controller.p2_parts.is_empty()
			)
		)
	)
	var splash_pool_variant: Variant = particle_spawner.get("ocean_splash_pool")
	var vfx_ready: bool = (
		particle_spawner.get("correct_particles") != null
		and particle_spawner.get("explosion_particles") != null
		and splash_pool_variant is Array
		and splash_pool_variant.size() >= 2
		and _merge_effect_pool.size() >= MERGE_EFFECT_POOL_SIZE
	)
	var ui_ready: bool = get_node_or_null("GameplayHUD") != null and pause_menu != null
	var missing: Array[String] = []
	if not stage_ready:
		missing.append("stage")
	if not player_ready:
		missing.append("players")
	if not vfx_ready:
		missing.append("vfx")
	if not ui_ready:
		missing.append("ui")
	return {
		"ready": missing.is_empty(),
		"missing": missing,
		"grandstands": grandstand_count,
		"sharks": shark_count,
		"players": game_state.num_players,
		"merge_effects": _merge_effect_pool.size(),
		"preview_walls": _pw_count,
		"preview_wall_prewarmed": _pw_render_prewarmed,
		"barrier_prebuilt": _barrier_prebuilt,
		"ui_ready": ui_ready,
	}


func _uses_offline_quiz_source() -> bool:
	var buffered_provider := QuizManager.provider as BufferedQuizProvider
	return buffered_provider != null and buffered_provider.uses_bank_only()


func _should_defer_ten_wall_drop_until_reveal() -> bool:
	return (
		_uses_offline_quiz_source()
		and game_state != null
		and game_state._is_fixed_count_mode()
	)


func _are_offline_quizzes_ready() -> bool:
	if game_state == null:
		return false
	if game_state._is_fixed_count_mode():
		if game_state.quiz_list.size() < game_state.target_count:
			return false
		for quiz_index: int in range(game_state.target_count):
			var quiz: QuizItem = game_state.quiz_list[quiz_index]
			if quiz == null or quiz.q.strip_edges().is_empty():
				return false
		return true
	return game_state.quiz_list.size() >= 1


func _wait_for_offline_transition_ready() -> void:
	var quiz_deadline_msec: int = Time.get_ticks_msec() + OFFLINE_QUIZ_WAIT_TIMEOUT_MSEC
	var prep_deadline_msec: int = -1
	var preparation_timed_out: bool = false
	while is_inside_tree() and not _is_offline_transition_prepared():
		# 黒画面待ち中も壁を組み立てる。_process だけに頼ると
		# 10枚目が残ったままタイムアウトすることがある。
		_update_preview_walls(get_process_delta_time())
		if _is_offline_transition_prepared():
			break
		var quizzes_ready: bool = _are_offline_quizzes_ready()
		var now_msec: int = Time.get_ticks_msec()
		if not quizzes_ready:
			if now_msec >= quiz_deadline_msec:
				preparation_timed_out = true
				push_warning(
					"Offline quiz wait timed out after %.1f seconds (state=%s, quizzes=%d/%d)"
					% [
						float(OFFLINE_QUIZ_WAIT_TIMEOUT_MSEC) / 1000.0,
						str(game_state.game_state) if game_state else "none",
						game_state.quiz_list.size() if game_state else 0,
						game_state.target_count if game_state else 0,
					]
				)
				break
		else:
			# 壁組み立ての時計は、10問が揃ってからだけ進める。
			if prep_deadline_msec < 0:
				prep_deadline_msec = now_msec + OFFLINE_TRANSITION_PREP_TIMEOUT_MSEC
			elif now_msec >= prep_deadline_msec:
				preparation_timed_out = true
				push_warning(
					"Offline transition preparation timed out after %.1f seconds (state=%s, walls=%d/%d, visual=%s, defer=%s)"
					% [
						float(OFFLINE_TRANSITION_PREP_TIMEOUT_MSEC) / 1000.0,
						str(game_state.game_state),
						_pw_count,
						game_state.target_count,
						str(_world_visual_prepared),
						str(_should_defer_ten_wall_drop_until_reveal()),
					]
				)
				break
		await get_tree().process_frame
	if not is_inside_tree():
		return
	for _settle_index: int in range(OFFLINE_TRANSITION_SETTLE_FRAMES):
		if DisplayServer.get_name() == "headless":
			await get_tree().process_frame
		else:
			await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
	if not preparation_timed_out:
		print(
			"[GameWorld] Offline transition prepared under black cover: state=%s quizzes=%d walls=%d wall_drop_deferred=%s elapsed_msec=%d"
			% [
				str(game_state.game_state),
				game_state.quiz_list.size(),
				_pw_count,
				str(_should_defer_ten_wall_drop_until_reveal()),
				Time.get_ticks_msec() - _world_visual_prep_started_msec,
			]
		)


func _is_offline_transition_prepared() -> bool:
	if game_state == null or game_state.game_state != Constants.STATE_WAITING_START:
		return false
	if not _are_offline_quizzes_ready():
		return false
	var expected_wall_count: int
	if game_state._is_fixed_count_mode():
		expected_wall_count = game_state.target_count
	else:
		expected_wall_count = maxi(30, game_state.quiz_list.size())
	if _pw_count < expected_wall_count or _pw_anims.size() < expected_wall_count:
		return false
	# 10問チャレンジは問題文設定までを黒画面内で済ませ、壁の落下演出は
	# 開示ワイプが完全に終わってから見せる。ほかのモードは従来どおり
	# バリアまで完成してから開示する。
	if _should_defer_ten_wall_drop_until_reveal():
		return true
	for wall_index: int in range(expected_wall_count):
		if int(_pw_anims[wall_index].get("phase", 0)) < 3:
			return false
	return (
		_barrier_spawned_for_session
		and not _barrier_dropping
		and _start_barrier != null
		and is_instance_valid(_start_barrier)
	)

func _process(dt: float) -> void:
	if not game_state or get_tree().paused:
		return
	_update_crowd_reactions()

	# --- Online mode: client skips game logic, only sends input ---
	var _is_online: bool = _net_state and _net_state.is_online
	var _is_client: bool = _is_online and _net_state.is_guest()
	if not _is_online and QualityRules.is_mobile_target():
		dt = minf(dt, MOBILE_MAX_FRAME_DT)

	# Gather input
	var axis_p1 := Vector2.ZERO
	var axis_p2 := Vector2.ZERO
	var jump_p1 := false
	var jump_p2 := false
	var emote_p1 := 0
	var emote_p2 := 0
	# 押されているエモートキーのビット（チュートリアルの「3つすべて再生」の判定とサドンデスの勝者のダンスへ渡す）。
	var emote_keys_p1 := 0
	var emote_keys_p2 := 0
	if game_state.game_state in [Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE, Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN, Constants.STATE_SUDDEN_DEATH]:
		# --- ローカル入力収集 (P1 or クライアントの自分) ---
		# P1 エモート: キー1,2,3 → スロットからエモートIDを取得
		emote_keys_p1 = _emote_key_mask(1)
		emote_p1 = _emote_for_keys(game_state.p1_emote_slots, emote_keys_p1)
		
		# Player 1: W/A/S/D
		if Input.is_key_pressed(KEY_D): axis_p1.x -= 1.0
		if Input.is_key_pressed(KEY_A): axis_p1.x += 1.0
		if Input.is_key_pressed(KEY_W): axis_p1.y += 1.0
		if Input.is_key_pressed(KEY_S): axis_p1.y -= 1.0
		jump_p1 = Input.is_key_pressed(KEY_SPACE)

		# --- オンライン: 自分の操作は WASD と矢印キーのどちらでも。相手の入力はネット経由 ---
		if _is_online:
			if Input.is_key_pressed(KEY_RIGHT): axis_p1.x -= 1.0
			if Input.is_key_pressed(KEY_LEFT): axis_p1.x += 1.0
			if Input.is_key_pressed(KEY_UP): axis_p1.y += 1.0
			if Input.is_key_pressed(KEY_DOWN): axis_p1.y -= 1.0
			axis_p1 = axis_p1.limit_length(1.0)
			if _is_client:
				# ゲストの自分はスロット 2。エモートは自分（スロット 2）の枠から選ぶ。
				emote_p1 = _online_local_emote(game_state.p2_emote_slots)
			emote_keys_p1 = 0
		# --- ローカル2P ---
		elif game_state.num_players >= 2:
			# P2 エモート: キー8,9,0（テンキー7,8,9）→ スロットからエモートIDを取得
			emote_keys_p2 = _emote_key_mask(2)
			emote_p2 = _emote_for_keys(game_state.p2_emote_slots, emote_keys_p2)
			
			# 2P: Arrow keys for P2
			if Input.is_key_pressed(KEY_RIGHT): axis_p2.x -= 1.0
			if Input.is_key_pressed(KEY_LEFT): axis_p2.x += 1.0
			if Input.is_key_pressed(KEY_UP): axis_p2.y += 1.0
			if Input.is_key_pressed(KEY_DOWN): axis_p2.y -= 1.0
			jump_p2 = _is_right_ctrl_pressed()
			if game_state.is_practice_online_look():
				# 練習のオンラインの見せ方：自分（P1）は矢印キーでも動く（オンラインと同じ。P2 は下で CPU の入力になる）
				if Input.is_key_pressed(KEY_RIGHT): axis_p1.x -= 1.0
				if Input.is_key_pressed(KEY_LEFT): axis_p1.x += 1.0
				if Input.is_key_pressed(KEY_UP): axis_p1.y += 1.0
				if Input.is_key_pressed(KEY_DOWN): axis_p1.y -= 1.0
		else:
			# 1P: Arrow keys also work for P1
			if Input.is_key_pressed(KEY_RIGHT): axis_p1.x -= 1.0
			if Input.is_key_pressed(KEY_LEFT): axis_p1.x += 1.0
			if Input.is_key_pressed(KEY_UP): axis_p1.y += 1.0
			if Input.is_key_pressed(KEY_DOWN): axis_p1.y -= 1.0

		axis_p1 = axis_p1.normalized()
		if game_state.num_players >= 2:
			axis_p2 = axis_p2.normalized()
	if game_state.is_tutorial_presentation_locked():
		axis_p1 = Vector2.ZERO
		axis_p2 = Vector2.ZERO
		jump_p1 = false
		jump_p2 = false
		emote_p1 = 0
		emote_p2 = 0
		emote_keys_p1 = 0
		emote_keys_p2 = 0
	game_state.set_tutorial_emote_keys(
		0 if _replay_mode else emote_keys_p1,
		0 if _replay_mode else emote_keys_p2
	)
	# 練習の CPU（practice_p2_cpu）：P2 のキーボードの代わりに CPU の入力を、移動・ジャンプ・エモートと
	# ゴーストの照準・ためへ渡す（押し合いのキーは game_state が CPU の入力から渡す）。
	if game_state.practice_cpu_active() and not _is_online:
		var cpu := game_state.practice_cpu_frame_input()
		axis_p2 = cpu.axis
		jump_p2 = bool(cpu.jump)
		emote_p2 = int(cpu.emote)
		emote_keys_p2 = int(cpu.emote_keys)

	# ママチャリに乗っている人は、ジャンプのキーを押した瞬間にベルも鳴る（ジャンプはそのまま）。
	_ring_ride_bells(jump_p1, jump_p2, _is_client)

	# 1P uses a fixed third-person view, so gameplay never captures the mouse.
	if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	# Update game state (host or offline only — client receives snapshots)
	game_state.result_ceremony_enabled = not _replay_mode
	if _is_client:
		# ゲスト: 判定はホスト。自分の入力をコマンドにして送り、予測と補間で描く。
		var push_events: Array = _push_key_events.duplicate()
		_push_key_events.clear()
		_net_state.guest_frame(dt, axis_p1, jump_p1, emote_p1, push_events, _online_push_mask())
	elif _is_online and not _replay_mode:
		# ホスト: 1/60 秒の固定ティックで進め、ゲストのコマンドを 1 ティック 1 個ずつ使う。
		# 押し合いキーは自分の分をフレーム内の時刻どおりティックへ振り分け、ゲストの分は
		# コマンドに載った時刻で、それぞれのティックの直前に渡す。
		var steps := _net_state.host_begin_frame(dt)
		var local_push := _host_online_push_events(dt, steps)
		for step in range(steps):
			var remote := _net_state.host_pop_command()
			if game_state.uses_local_push() and not _push_focus_lost:
				for event: Array in local_push[step]:
					game_state.submit_local_push_key(game_state.local_slot, event[0], event[1], event[2])
				for event: Array in remote.push:
					game_state.submit_local_push_key(game_state.remote_slot(), event[0], event[1], event[2])
			game_state.update(NetGameState.TICK, axis_p1, remote.axis, jump_p1, remote.jump, emote_p1, remote.emote)
			_net_state.host_after_tick()
	elif not _replay_mode:
		_feed_push_input(dt)
		_feed_sudden_death_input(dt)
		game_state.update(dt, axis_p1, axis_p2, jump_p1, jump_p2, emote_p1, emote_p2)
	if game_state.game_state == Constants.STATE_SUDDEN_DEATH:
		# 勝者のダンス（docs/sudden_death_v2/parachute.md 6.6）：本編と同じエモートのキーを監督へ渡す。
		_sudden_death_director.set_emote_keys(emote_keys_p1, emote_keys_p2)
		_process_sudden_death(dt)
		return
	if _ghost_shark_ride_controller:
		if _is_client:
			# ゲストの自分の入力（axis_p1 などに集めている）は、スロット 2 の乗り手として渡す。
			_ghost_shark_ride_controller.update_ghost_ride(
				dt, Vector2.ZERO, axis_p1, false, jump_p1, 0, emote_p1, _is_online, _replay_mode
			)
		else:
			_ghost_shark_ride_controller.update_ghost_ride(
				dt,
				axis_p1,
				axis_p2,
				jump_p1,
				jump_p2,
				emote_p1,
				emote_p2,
				_is_online,
				_replay_mode
			)
		if _is_online:
			_net_state.queue_ghost(_ghost_shark_ride_controller.take_net_outgoing())
	# リプレイ記録
	if _recorder and _recorder.is_recording:
		_recorder.capture(game_state)

		# 記録の終了判定（ゲームオーバーやクリア演出が終わるまで記録を続ける）
		if game_state.game_state in [Constants.STATE_GAME_OVER, Constants.STATE_CLEAR]:
			# 1Pと2P両方のタイマーを確認
			var go_timer: float = game_state.game_over_timer
			if game_state.num_players >= 2:
				go_timer = maxf(game_state.game_over_timer, game_state.player2_game_over_timer)
			if go_timer >= 4.0:
				_recorder.stop_recording(game_state)
				QuizManager.set_meta("last_replay", _recorder)
				print("[ReplayRecorder] Recording stopped: %d frames, %.1fs" % [_recorder.frame_count, _recorder.get_duration()])

	# Network sync (snapshot send for host)
	if _net_state:
		_net_state.process_network(dt)
		if _is_online:
			_update_online_start()

	_update_ocean_shark_attacks()
	if _practice_shark_phase != 0:
		_update_practice_shark()

	# Update visuals
	_update_floor_conveyor()
	_update_floor()
	var players_landed: bool = _helicopter_arrival_director == null or _helicopter_arrival_director.have_players_touched_down()
	var entrance_running: bool = _helicopter_arrival_director == null or _helicopter_arrival_director.has_started_arrival() or not _helicopter_arrival_director.is_start_locked()
	# Natural helicopter completion must not truncate the now-stationary lift cycle.
	# Explicit gameplay/arrival skips still place the saw immediately.
	var arrival_skipped: bool = (
		(_saw_controller.dock != null and _saw_controller.dock.elapsed == 0.0)
		or game_state.game_state in [Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN, Constants.STATE_PLAYING]
	)
	if _helicopter_arrival_director != null and not _helicopter_arrival_director.is_start_locked() and arrival_skipped:
		_saw_controller.finish_entrance()
	_saw_controller.update_visual(game_state, dt, players_landed, entrance_running)
	if _elimination_flyover and _saw_controller.visible:
		# チップソーはプレイヤー基準の位置にあるので、コースと一緒に後ろへ流し、床の後ろの端を越えたら隠す。
		_saw_controller.position.z -= game_state.world_scroll_z - _elimination_flyover_from
		if _saw_controller.position.z < StageConstants.FLOOR_BACK_Z - 3.0:
			_saw_controller.visible = false
	if _elimination_flyover and is_instance_valid(stage_env):
		# 左右の客席もコースと一緒に後ろへ流す（止まっていると、ゴールへ飛んでいるように見えない）。結果発表のあいだは
		# 流し終えた所のまま、次の試合の始まりで元へ戻す
		stage_env.set_grandstand_shift(_elimination_flyover_from - game_state.world_scroll_z)
	if is_instance_valid(_result_arena):
		# アリーナにはチップソーは出さない（update_visual が毎フレーム見せ直すので、そのあとで隠す）
		_saw_controller.visible = false
	_update_flyover()
	# The sudden death director runs first: it moves the deck, the finale stage drop
	# and the runners' lift, and sets this frame's lens.
	_sudden_death_director.process_frame(dt)
	_update_player(dt)
	if _result_ceremony_director:
		_result_ceremony_director.update_result_ceremony(dt)
	_update_walls()
	_update_goal_line()
	# The goal stand, the side stands and their mascots follow the crowd's cues.
	_update_crowd(dt)
	_update_preview_walls(dt)
	if _tutorial_presentation_director:
		_tutorial_presentation_director.update(dt)
	if _tutorial_world_guides:
		_tutorial_world_guides.update(dt)
	if _countdown_key_hints:
		_countdown_key_hints.update(dt)
	_update_wall_question()
	if _elimination_lasso != null and _elimination_lasso.is_active():
		_elimination_lasso.update(dt)
		if _elimination_lasso.wants_ceremony():
			_start_elimination_lasso_ceremony()
	_prepare_upcoming_wall_text()
	_update_camera(dt)
	_check_particles()
	_update_wall_hit_sfx()
	_update_start_barrier()
	if _guest_match_abandoned():
		# ホストが結果発表の前に抜けた（不戦勝のダイアログが出ている）。ホストの最後のスナップショットの
		# 「両者脱落の結果待ち」が残ったままなので、暗転と投げ縄をくり返し始めないようにする。
		pass
	elif (
		game_state.is_elimination_result_ready()
		and not _elimination_transition_running
		and not (_uses_elimination_lasso() and _ghost_rider_returning_for_lasso())
	):
		_run_elimination_result_transition()
	elif _elimination_lasso_can_start_now() and not _elimination_transition_running:
		# 投げ縄の演出は待たない：2 人とも死んだ瞬間（体が砕けた瞬間）に魂が抜け出し、すぐハテナが回収に来る
		_run_elimination_result_transition()
	elif _uses_result_arena() and not is_instance_valid(_result_arena) and not _elimination_transition_running:
		# エンドレス：暗転を通らずに両者脱落の結果発表が始まったとき（オンラインのゲストなど）も、会場はアリーナ
		_enter_result_arena()

	# Handle R key for restart (ESC is handled in _unhandled_input)
	# 練習の負けはメニューへ戻さない（監督がやり直す。メニューへはポーズ画面から）。
	if game_state.game_state in [Constants.STATE_GAME_OVER, Constants.STATE_CLEAR] and not _is_practice():
		if (
			Input.is_key_pressed(KEY_R)
			and game_state.is_wall_death_sequence_complete()
			and not game_state.is_elimination_result_pending()
		):
			_return_to_main_menu_from_result()


## Both players are out. Ten questions: Hatena flies in on her cloud, lassoes both souls
## and carries them to the finish line (EliminationLassoDirector), then the verdict
## ceremony opens with both ghosts at the goal stand. Endless (or without the lasso rig):
## once the deaths have played out, wipe the screen and open the verdict ceremony; endless
## holds it in the result arena out at sea (ResultArena).
func _run_elimination_result_transition() -> void:
	if _uses_elimination_lasso() and not _elimination_lasso.is_active() and _elimination_lasso.begin():
		_elimination_transition_running = true
		_elimination_lasso_wait_started = -1
		return
	if SceneTransition.is_transitioning():
		return
	_elimination_transition_running = true
	await SceneTransition.fade_to_color_and_wait(Color.BLACK)
	if is_inside_tree() and _net_state != null and _net_state.is_guest():
		# オンラインのゲスト：結果発表はホストが始めて result_begin で届く。覆ったまま待つ。
		var deadline := Time.get_ticks_msec() + ELIMINATION_RESULT_WAIT_MS
		while is_inside_tree() and not game_state.result_presentation_active and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
	elif is_inside_tree():
		game_state.begin_elimination_result_ceremony()
	if is_inside_tree() and _uses_result_arena():
		# 覆っているうちにアリーナを出して観客を並べ終える（重いのは暗転の下で済ませる）
		_enter_result_arena()
	# Let walls retire, ghosts spawn, the goal stand (or the arena's crowd) and the finale camera settle.
	for _frame in range(3):
		if is_inside_tree():
			await get_tree().process_frame
	if is_inside_tree():
		SceneTransition.reveal_current()
	_elimination_transition_running = false


var _elimination_lasso_wait_started := -1


## 両者脱落の投げ縄を使う試合か：10問（ローカル・オンライン）だけ。エンドレスは暗転して結果発表アリーナへ。
func _uses_elimination_lasso() -> bool:
	return (
		_elimination_lasso != null
		and game_state.mode != Constants.MODE_ENDLESS
		and _elimination_lasso.can_play()
		# 切り分け用（--finale_skip=lasso）：指定したときだけ、投げ縄を出さずに結果発表へ進む（エンドレスと同じ道）。
		and FinaleSafety.allowed("lasso")
	)


## 両者脱落の投げ縄を、結果発表の待ち時間（RESULT_ELIMINATION_HOLD）を待たずに始めてよいか：2 人とも死んだ所が決まった
## （体が砕けた。先に脱落した人がサメに乗ったまま待っているなら、その人は決まっている）。
## オンラインのゲストで、結果発表が始まる前に試合が終わった（ホストが抜けた・切れた）か。
func _guest_match_abandoned() -> bool:
	return _net_state != null and _net_state.is_online and not _net_state.is_host \
		and _net_state.finished and not _net_state.result_decided


func _elimination_lasso_can_start_now() -> bool:
	if not _uses_elimination_lasso() or _elimination_lasso.is_active() or not game_state.is_elimination_result_pending():
		return false
	if game_state.result_presentation_active:
		return false
	var pc := player_node as PlayerController
	if pc == null:
		return false
	if _ghost_rider_returning_for_lasso():
		return false
	var rider := 0
	if _ghost_shark_ride_controller != null and bool(_ghost_shark_ride_controller.call("is_holding_for_lasso")):
		rider = int(_ghost_shark_ride_controller.get("dead_player_index"))
	for player_index: int in [1, 2]:
		if player_index != rider and not pc.has_death_point(player_index == 1):
			return false
	return true


## 先に脱落してサメに乗っている幽霊を投げ縄のために待たせると決めたが、まだ突進や戻りのポータルの途中で、待つ所へ
## 戻ってきていない（投げ縄は戻ってくるのを待って始める。戻れなければ乗り手の監督が片付けて待ちは終わる）。
func _ghost_rider_returning_for_lasso() -> bool:
	return (
		_ghost_shark_ride_controller != null
		and bool(_ghost_shark_ride_controller.call("is_holding_for_lasso"))
		and not bool(_ghost_shark_ride_controller.call("is_lasso_hold_ready"))
	)


## 投げ縄の演出で 2 人がレーンに降りた：結果発表を始めて、カメラと魂を結果発表へ渡す。
## オンラインのゲストはホストの result_begin を待つ（魂はレーンで待ち、届かなければ暗転と同じ時間で打ち切る）。
func _start_elimination_lasso_ceremony() -> void:
	var started := game_state.result_presentation_active
	if _net_state != null and _net_state.is_guest():
		if not started:
			if _elimination_lasso_wait_started < 0:
				_elimination_lasso_wait_started = Time.get_ticks_msec()
			if Time.get_ticks_msec() - _elimination_lasso_wait_started < ELIMINATION_RESULT_WAIT_MS:
				return
	elif not started:
		started = game_state.begin_elimination_result_ceremony()
	_elimination_lasso.on_ceremony_started()
	_elimination_transition_running = false
	if started and _result_ceremony_director != null:
		# 結果発表の舞台と幽霊（運ばれてきた魂）を、カメラが渡るこのフレームのうちに用意する。
		_result_ceremony_director.update_result_ceremony(0.0)


## 投げ縄の演出がコースを流し始めるときに呼ぶ（EliminationLassoDirector）。
func set_elimination_flyover(active: bool) -> void:
	_elimination_flyover = active
	_elimination_flyover_from = game_state.world_scroll_z


## 結果発表アリーナを使っているか：エンドレスの両者脱落の結果発表だけ（10問はコースの先のゴール観客席）。
func _uses_result_arena() -> bool:
	return (
		game_state.mode == Constants.MODE_ENDLESS
		and game_state.result_presentation_active
		and game_state.result_from_elimination
	)


## エンドレスの両者脱落の結果発表：舞台の中心に海上のアリーナ（ResultArena）を出し、コース（床・左右の客席・サメ・
## ゴール・壁）を隠す。観客の応援・卵・LED の掲示板はアリーナの正面スタンド（アリーナの建物で組んだ GoalStand）が受け持つ。
func _enter_result_arena() -> void:
	if is_instance_valid(_result_arena):
		return
	_result_arena = ResultArena.new()
	add_child(_result_arena)
	_result_arena.setup(GameManager.graphics_quality, stage_env)
	_result_arena.position = ResultCeremonyDirector.podium_center(game_state)
	if is_instance_valid(_goal_stand):
		_goal_stand.queue_free()
	_goal_stand = _result_arena.stand
	_free_goal_line()
	_result_arena.fill_crowd()
	_apply_result_arena_visibility()


## 次の試合の始まり：アリーナを片付けてコースを戻す（ゴールの門とゴール観客席は _update_goal_line が作り直す）。
func _exit_result_arena() -> void:
	if not is_instance_valid(_result_arena):
		return
	if _goal_stand == _result_arena.stand:
		_goal_stand = null
	_result_arena.queue_free()
	_result_arena = null
	_apply_result_arena_visibility()


## 結果発表アリーナが出ているあいだはコース（床・左右の客席・サメ・壁）を隠し、アリーナは地上と一緒に見せる
## （サドンデスの地下では地上ごと隠れる。_set_surface_visible）。
func _apply_result_arena_visibility() -> void:
	var arena := is_instance_valid(_result_arena)
	if is_instance_valid(stage_env):
		stage_env.set_course_visible(not arena)
	if is_instance_valid(wall_container):
		wall_container.visible = _surface_shown and not arena
	if arena:
		_result_arena.visible = _surface_shown


## Underground only the director (shaft, cistern, HUD), the runners, the result
## director (which clears the surface podium) and the camera update; the surface
## waits as it was. No screen cover: the director cuts between shots instead.
func _process_sudden_death(dt: float) -> void:
	_sudden_death_director.process_frame(dt)
	_update_player(dt)
	if _result_ceremony_director:
		_result_ceremony_director.update_result_ceremony(dt)
	_update_camera(dt)


func _set_surface_visible(surface_visible: bool) -> void:
	_surface_shown = surface_visible
	for node: Node3D in [stage_env, _goal_line_node, _goal_stand, _saw_controller, wall_container, _start_barrier]:
		if is_instance_valid(node):
			node.visible = surface_visible
	_apply_result_arena_visibility()


## Debug builds: F9 ends a local 2P ten-question round as a draw at the goal.
## Shift+F9 / Ctrl+F9 / Ctrl+Shift+F9: P1 / P2 / both stand on the podium as ghosts (ghost_mask 1 / 2 / 3).
func _debug_force_draw_finish(ghost_mask := 0) -> void:
	if (
		SceneTransition.is_transitioning()
		or not game_state.uses_local_result_ceremony()
		or game_state.mode == Constants.MODE_TUTORIAL
	):
		return
	if game_state.game_state not in [Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE]:
		return
	await SceneTransition.fade_to_color_and_wait(Color.BLACK)
	if not is_inside_tree():
		return
	game_state.debug_force_draw_finish(ghost_mask)
	if ghost_mask != 0 and _ghost_shark_ride_controller:
		# The ghosts are already on the podium: no ride starts for the deaths the debug draw just made.
		_ghost_shark_ride_controller.force_cleanup()
	for _frame in range(3):
		await get_tree().process_frame
	if is_inside_tree():
		SceneTransition.reveal_current()


## キーボード操作でもボタンと同様、リザルトを覆ってから状態をリセットする。
func _return_to_main_menu_from_result() -> void:
	if SceneTransition.is_transitioning():
		return
	var online := game_state.net_online
	var wipe_style := SceneTransition.WipeStyle.DATA if online else SceneTransition.WipeStyle.CIRCLE
	await SceneTransition.fade_to_color_and_wait(Color.BLACK, false, wipe_style)
	if not is_inside_tree():
		return
	if online:
		OnlineMenu.return_from_match(get_tree())
		return
	game_state.reset_to_menu()
	get_tree().change_scene_to_file("res://ui/main_menu.tscn")

## 開始してよい状態か（Enter での開始と同じ条件: 開始演出と壁の構築が終わり、カウントダウン壁が着地済み）。
func _can_trigger_start() -> bool:
	return (
		game_state.game_state == Constants.STATE_WAITING_START
		and not is_start_presentation_locked()
		and not is_preload_construction_locked()
		and _barrier_spawned_for_session
		and not _barrier_dropping
	)


## オンラインの開始合わせ。ゲストは準備ができたら ready を送り、ホストは両者そろうか
## 待ちすぎたら開始する。どちらも Enter は使わない。
func _update_online_start() -> void:
	if game_state.game_state != Constants.STATE_WAITING_START:
		_online_start_wait = 0.0
		_online_ready_sent = false
		return
	_online_start_wait += get_process_delta_time()
	if not _can_trigger_start() or _net_state.paused:
		return
	if _net_state.is_guest():
		if not _online_ready_sent:
			_online_ready_sent = true
			NetworkManager.send("ready")
	elif _net_state.guest_ready or _online_start_wait >= ONLINE_START_TIMEOUT:
		_net_state.guest_ready = false
		game_state.trigger_start()


## ホスト（オンライン）: この描画フレームの自分の押し合いキーを、回すティックへ振り分ける。
## 返り値は steps 個の配列で、各要素は [direction, pressed, offset] の並び。
func _host_online_push_events(dt: float, steps: int) -> Array:
	game_state.local_push_transport_enabled = true
	var active: bool = game_state.uses_local_push()
	if active and not _push_active_last:
		_push_resync = true
	_push_active_last = active
	var buckets: Array = []
	for i in range(steps):
		buckets.append([])
	if _push_resync or not active or game_state.is_tutorial_presentation_locked():
		if steps > 0:
			game_state.suspend_local_push(_push_key_masks())
			_push_resync = false
		_push_key_events.clear()
		return buckets
	if steps <= 0:
		if _net_state.paused:
			_push_key_events.clear()  # 一時停止中の押下は再開後に持ち込まない
		return buckets  # 次のフレームへ持ち越す
	var frame_start := Time.get_ticks_usec() - int(dt * 1000000.0)
	for event: Dictionary in _push_key_events:
		var fraction := clampf(float(int(event.usec) - frame_start) / maxf(dt * 1000000.0, 1.0), 0.0, 0.9999)
		var slot := fraction * steps
		var index := mini(int(slot), steps - 1)
		buckets[index].append([int(event.direction), bool(event.pressed), (slot - index) * NetGameState.TICK])
	_push_key_events.clear()
	return buckets


## 押されているエモートキーのビット。bit0 = 1枠目（P1: 1、P2: 8 / テンキー7）、
## bit1 = 2枠目（2 / 9 / テンキー8）、bit2 = 3枠目（3 / 0 / テンキー9）。
func _emote_key_mask(player_index: int) -> int:
	var mask := 0
	if player_index == 1:
		if Input.is_key_pressed(KEY_1): mask |= 1
		if Input.is_key_pressed(KEY_2): mask |= 2
		if Input.is_key_pressed(KEY_3): mask |= 4
	else:
		if Input.is_key_pressed(KEY_8) or Input.is_key_pressed(KEY_KP_7): mask |= 1
		if Input.is_key_pressed(KEY_9) or Input.is_key_pressed(KEY_KP_8): mask |= 2
		if Input.is_key_pressed(KEY_0) or Input.is_key_pressed(KEY_KP_9): mask |= 4
	return mask


## 押されているキーのうち最も若い枠のエモートID（同時押しは 1 → 2 → 3 の順で優先）。
static func _emote_for_keys(slots: Array[int], mask: int) -> int:
	for slot: int in range(mini(slots.size(), 3)):
		if mask & (1 << slot):
			return slots[slot]
	return 0


## オンライン: 自分のエモートキー（1/2/3）を、自分のスロットのエモート枠から選ぶ。
func _online_local_emote(slots: Array[int]) -> int:
	if Input.is_key_pressed(KEY_1) and slots.size() > 0: return slots[0]
	if Input.is_key_pressed(KEY_2) and slots.size() > 1: return slots[1]
	if Input.is_key_pressed(KEY_3) and slots.size() > 2: return slots[2]
	return 0


## オンライン対戦を抜けてオンラインメニューへ戻る（試合中なら相手の不戦勝になる）。
func _leave_online_match() -> void:
	if SceneTransition.is_transitioning():
		return
	NetworkManager.leave_match()
	await SceneTransition.fade_to_color_and_wait(Color.BLACK, false, SceneTransition.WipeStyle.DATA)
	if not is_inside_tree():
		return
	OnlineMenu.return_from_match(get_tree())


func _update_floor_conveyor() -> void:
	if stage_env:
		stage_env.set_scroll_z(game_state.world_scroll_z)


func _unhandled_input(event: InputEvent) -> void:
	# 完了カードの演出中はEnterスキップを受け付けない。カードを見せ切ってから
	# リザルトへ送るので、ここで先に進まれると祝いの演出が飛ぶ。
	if (
		game_state
		and game_state.get_tutorial_step_id() in ["stage_complete", "duo_complete"]
		and game_state.is_tutorial_presentation_locked()
	):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.keycode == KEY_ESCAPE and event.is_pressed() and not event.is_echo():
		if _net_overlay != null:
			# オンラインは時間を止められないので、ポーズではなく「やめる？」を出す。
			_net_overlay.toggle_quit_confirm()
			return
		if _practice_net_overlay != null:
			# 練習のオンラインの見せ方：本番のオンラインと同じく、ポーズではなく「やめる？」を出す（ゲームは止めない）。
			# 試合が終わって結果のカードが出たあとは出さない。
			if game_state and game_state.game_state in [
				Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN,
				Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE,
			]:
				_practice_net_overlay.toggle_quit_confirm()
			return
		if get_tree().paused and pause_menu != null and pause_menu.visible:
			# 開いているポーズは、試合の状態に関係なく Esc で閉じられる（ポーズ中に状態が変わっても閉じ込めない）。
			_toggle_pause()
		elif game_state and game_state.game_state in [
			Constants.STATE_WAITING_START, Constants.STATE_COUNTDOWN,
			Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE, Constants.STATE_SUDDEN_DEATH,
		]:
			_toggle_pause()
		elif game_state and _is_practice() and game_state.game_state == Constants.STATE_GAME_OVER:
			# 練習の負けの演出の間も、ポーズ画面（レッスンをとばす・タイトルに戻る）を開ける。
			_toggle_pause()
		return
	if (
		event is InputEventKey
		and event.keycode == KEY_F9
		and event.is_pressed()
		and not event.is_echo()
		and OS.has_feature("editor")
	):
		var key_event := event as InputEventKey
		_debug_force_draw_finish((1 if key_event.shift_pressed else 0) | (2 if key_event.ctrl_pressed else 0))
		get_viewport().set_input_as_handled()
		return
	if (
		event is InputEventKey
		and event.is_pressed()
		and not event.is_echo()
		and _ghost_shark_ride_controller
		and _ghost_shark_ride_controller.dismiss_charge_tutorial()
	):
		get_viewport().set_input_as_handled()
		return
	if (
		event is InputEventKey
		and event.keycode in [KEY_ENTER, KEY_KP_ENTER]
		and event.is_pressed()
		and not event.is_echo()
		and _tutorial_presentation_director
		and _tutorial_presentation_director.is_active()
	):
		_tutorial_presentation_director.skip()
		get_viewport().set_input_as_handled()
		return
	# サドンデスのルールカードはEnterで閉じ、そこから流入とカウントダウンが始まる。
	if (
		event is InputEventKey
		and event.keycode in [KEY_ENTER, KEY_KP_ENTER]
		and event.is_pressed()
		and not event.is_echo()
		and _sudden_death_director
		and _sudden_death_director.confirm_rules()
	):
		get_viewport().set_input_as_handled()
		return

	if (
		event is InputEventKey
		and event.keycode in [KEY_ENTER, KEY_KP_ENTER]
		and event.is_pressed()
		and not event.is_echo()
	):
		if game_state and game_state.game_state == Constants.STATE_WAITING_START:
			if _net_state != null and _net_state.is_online:
				# オンラインは両者の準備がそろったら自動で始まる（Enter では始めない）。
				return
			if game_state.is_practice_online_look():
				# 練習のオンラインの見せ方も Enter では始めない（台本の言葉のあとで監督が始める）。
				return
			if is_start_presentation_locked():
				get_viewport().set_input_as_handled()
				return
			if is_preload_construction_locked():
				get_viewport().set_input_as_handled()
				return
			# カウントダウン壁が出現し終わるまで開始トリガーをブロック
			# （チュートリアルも本編と同じフライオーバー→カウントダウン開始）
			if not _barrier_spawned_for_session or _barrier_dropping:
				return
			if game_state.has_method("trigger_start"):
				game_state.trigger_start()

func _update_floor() -> void:
	if not stage_env:
		return
	var floor_front: float = game_state.get_floor_front_z()
	var floor_back: float = game_state.FLOOR_BACK_Z
	var floor_length: float = floor_front - floor_back
	var floor_center_z: float = (floor_front + floor_back) / 2.0
	stage_env.set_floor_geometry(floor_center_z, floor_length)
	# エンドレスはコースに終わりがないので、地平線まで続いて見せる（ゴールは出さない。2人の結果発表は結果発表アリーナ）。
	var endless_horizon: bool = game_state.mode == Constants.MODE_ENDLESS
	stage_env.set_floor_runout(StageConstants.COURSE_HORIZON_RUNOUT if endless_horizon else 0.0)


func _local_result_goal_z() -> float:
	return game_state.get_local_result_goal_z()


func _update_player(_dt: float) -> void:
	var pc := player_node as PlayerController
	if pc != null and pc.has_intro_arrival():
		# The original meshes are hidden inside PlayerController; keeping the root
		# active preserves hats/rig ownership while sibling ragdoll bodies simulate.
		# Pending players stay hidden until their own helicopter drop begins.
		player_node.visible = true
		return
	var hide_for_loading := (
		game_state.game_state in [
			Constants.STATE_PRELOADING,
		]
		and (pc == null or not pc.has_intro_revealed())
	)
	if game_state.game_state == Constants.STATE_MENU or hide_for_loading:
		player_node.visible = false
		_hats_applied = false
		return

	player_node.visible = true
	pc = player_node as PlayerController
	if pc:
		pc.update_from_state(game_state)

		# Apply the runner hats/cosmetics.
		if not _hats_applied:
			pc.set_hat(1, game_state.p1_hat)
			if game_state.num_players >= 2 and pc.p2_container != null:
				pc.set_hat(2, game_state.p2_hat)
			_hats_applied = true


func is_start_presentation_locked() -> bool:
	if _saw_controller != null and _saw_controller.operator_arriving(): return true
	return (
		_helicopter_arrival_director != null
		and is_instance_valid(_helicopter_arrival_director)
		and _helicopter_arrival_director.is_start_locked()
	)


func is_preload_construction_locked() -> bool:
	return false


func _update_flyover() -> void:
	if game_state.game_state == Constants.STATE_FLYOVER:
		if not _flyover_active:
			# フライオーバー開始: プレビュー壁をクリーンアップして正位置で新規生成
			_flyover_active = true
			_clear_preview_walls()
			if _flyover_walls.is_empty():
				var t := game_state.tuning
				var flyover_saw_collisions := _wall_saw_collisions_enabled()
				for i: int in range(game_state.flyover_total_walls):
					var wz: float = t.wall_start_z + i * t.wall_spacing
					var flyover_choices: int = game_state.num_choices_for_index(i)
					var wall_node: Node3D = quiz_wall_scene.instantiate()
					wall_node.set_meta("wall_index", i)
					wall_node.position = Vector3(0, 0, wz)
					# _ready で最初から正しい数の扉を組む（2択で組んでから4択に作り直さない）。
					wall_node.set("initial_num_choices", flyover_choices)
					wall_node.set("saw_collision_enabled", flyover_saw_collisions)
					wall_container.add_child(wall_node)
					_flyover_walls.append(wall_node)
					if i < game_state.quiz_list.size() and wall_node.has_method("set_quiz"):
						wall_node.set_quiz(game_state.quiz_list[i], flyover_choices)
					elif wall_node.has_method("set_quiz"):
						wall_node.set_quiz(null, flyover_choices)
					if wall_node.has_method("set_is_boss"):
						wall_node.set_is_boss(game_state.is_boss_index(i))
			# 全壁を可視化
			for w: Node3D in _flyover_walls:
				w.visible = true
	elif _flyover_active:
		# フライオーバー終了: 壁をクリーンアップ
		_flyover_active = false
		_clear_flyover_walls()

func _clear_flyover_walls() -> void:
	for wall: Node3D in _flyover_walls:
		if is_instance_valid(wall):
			wall.queue_free()
	_flyover_walls.clear()

func _update_walls() -> void:
	if _is_practice() and _practice_round_seen != game_state.practice_round_serial:
		# 練習は同じ画面で回をやり直す（start_practice_round）。前の回の壁は、退場の記録ごと片づけて作り直す
		# （本編は回の間にメニューや準備の状態を通るので、下の非表示で片づく）。
		_practice_round_seen = game_state.practice_round_serial
		_practice_quizzes_seen = game_state.practice_quizzes_serial
		for wall: Node3D in _active_walls:
			wall.queue_free()
		_active_walls.clear()
		_retired_wall_indices.clear()
		# 前の回の実演のサメも海へ帰す。
		practice_shark_cancel()
	# プリロード中・ゴールレース中・クリア後・メニュー・フライオーバー中は通常壁を全て非表示
	if game_state.game_state in [
		Constants.STATE_MENU,
		Constants.STATE_FLYOVER,
		Constants.STATE_GOAL_RACE,
		Constants.STATE_RESULT_CEREMONY,
		Constants.STATE_CLEAR,
		Constants.STATE_PRELOADING,
		Constants.STATE_WAITING_START,
	]:
		for wall: Node3D in _active_walls:
			wall.queue_free()
		_active_walls.clear()
		for wall: Node3D in _prebuilt_walls:
			wall.queue_free()
		_prebuilt_walls.clear()
		_retired_wall_indices.clear()
		WallWorldBorder.hide_all()
		return

	# 操作練習ステップでは問題文のない空白ドアが前方に立たないよう、壁ごと出さない。
	if game_state.are_tutorial_walls_hidden():
		for wall: Node3D in _active_walls:
			wall.queue_free()
		_active_walls.clear()
		WallWorldBorder.hide_all()
		return

	var t := game_state.tuning

	# 通過済み壁は、正解直後ではなくプレイヤーが実際に壁を抜けてから退場させる。
	# 2Pでは生存している両者の通過を待つため、先行プレイヤーの画面だけで壁が早く消えない。
	for wall: Node3D in _active_walls:
		if not is_instance_valid(wall) or not wall.has_meta("wall_index"):
			continue
		var wall_index: int = wall.get_meta("wall_index") as int
		var already_retiring: bool = (
			wall.has_method("is_retiring_after_pass")
			and bool(wall.call("is_retiring_after_pass"))
		)
		var p1_has_passed: bool = (
			not game_state.p1_alive
			or game_state.player_local_z > wall.position.z + 0.45
		)
		var p2_has_passed: bool = (
			game_state.num_players < 2
			or not game_state.p2_alive
			or game_state.player2_local_z > wall.position.z + 0.45
		)
		var all_active_players_have_passed: bool = (
			wall_index < game_state.current_wall_index
			and p1_has_passed
			and p2_has_passed
		)
		if all_active_players_have_passed and not already_retiring and wall.has_method("retire_after_player_pass"):
			_retired_wall_indices[wall_index] = true
			wall.call("retire_after_player_pass", 0.28)

	var needed_indices: Array[int] = []
	# Keep walls behind that haven't reached the cliff yet
	var start_idx := maxi(0, game_state.current_wall_index - 3)
	# 表示対象から十分に外れた番号は、エンドレスモードで増え続けないよう記録を破棄する。
	for retired_key: Variant in _retired_wall_indices.keys():
		if int(retired_key) < start_idx:
			_retired_wall_indices.erase(retired_key)
	# 固定問数モードでは target_count 以降の壁を生成しない
	var max_wall_idx: int = -1
	if game_state.mode == Constants.MODE_TEN or game_state.mode == Constants.MODE_TUTORIAL:
		max_wall_idx = (
			game_state.get_tutorial_wall_count() - 1
			if game_state.mode == Constants.MODE_TUTORIAL
			else game_state.target_count - 1
		)
	# エンドレスの2人の結果発表：両者脱落の時点で置いたゴールの先には壁を出さない。
	if game_state.mode == Constants.MODE_ENDLESS and game_state.endless_result_wall_count > 0:
		max_wall_idx = game_state.endless_result_wall_count - 1
	# 練習も、台本が用意した問題の数だけ壁を出す（問題が空なら1枚も出さない）。
	var practice_walls := _is_practice()
	if practice_walls:
		max_wall_idx = game_state.target_count - 1
	for i: int in range(MAX_VISIBLE_WALLS + 3):
		var idx: int = start_idx + i
		# 固定問数モードでは target_count 以降の壁をスキップ
		if (max_wall_idx >= 0 or practice_walls) and idx > max_wall_idx:
			continue
		var wz: float = t.wall_start_z + idx * t.wall_spacing
		var local_z: float = wz - game_state.world_scroll_z
		if local_z > game_state.FLOOR_BACK_Z:
			needed_indices.append(idx)
	# 壁の切り替え（正解・次の問題の読み込み）と同じフレームに壁を作らないよう、表示する範囲の1枚先を
	# 隠したまま先に組んでおき、範囲が進んだら見せるだけにする（練習とチュートリアルは従来どおり）。
	var use_prebuild := _uses_wall_prebuild()
	var prebuild_idx := -1
	if use_prebuild:
		prebuild_idx = start_idx + MAX_VISIBLE_WALLS + 3
		if max_wall_idx >= 0 and prebuild_idx > max_wall_idx:
			prebuild_idx = -1

	# Remove walls no longer needed
	var to_remove: Array[Node3D] = []
	for wall: Node3D in _active_walls:
		var retirement_finished: bool = (
			wall.has_method("is_retirement_finished")
			and bool(wall.call("is_retirement_finished"))
		)
		if not wall.has_meta("wall_index") or wall.get_meta("wall_index") not in needed_indices or retirement_finished:
			to_remove.append(wall)
	for wall: Node3D in to_remove:
		_active_walls.erase(wall)
		var idx: int = wall.get_meta("wall_index") as int
		var wz: float = t.wall_start_z + idx * t.wall_spacing
		var local_z: float = wz - game_state.world_scroll_z
		if local_z <= game_state.FLOOR_BACK_Z + 0.1 and not _elimination_flyover:
			if wall.has_method("shatter_wall"):
				wall.shatter_wall()
		wall.queue_free()

	# 先に組んでおいた壁は、表示する範囲に入ったら見せて通常の壁に加える。範囲にも先組みの番号にもないものは捨てる。
	for wall: Node3D in _prebuilt_walls.duplicate():
		var prebuilt_index: int = int(wall.get_meta("wall_index", -1))
		if prebuilt_index in needed_indices:
			_prebuilt_walls.erase(wall)
			wall.visible = true
			_active_walls.append(wall)
		elif prebuilt_index != prebuild_idx:
			_prebuilt_walls.erase(wall)
			wall.queue_free()

	# Add walls that are missing
	var existing_indices: Array[int] = []
	for wall: Node3D in _active_walls:
		if wall.has_meta("wall_index"):
			existing_indices.append(wall.get_meta("wall_index") as int)
	# 壁を全部作り直すフレーム（途中補充から PLAYING に戻ったときなど）は、壁が消えないよう従来どおりその場で作る。
	var on_switch_frame := (
		use_prebuild
		and Engine.get_process_frames() == _wall_switch_frame
		and not existing_indices.is_empty()
	)

	# 練習で同じフレームに作った壁は、近いものから少しずつずらして落とす。
	# 本番の始まり方（WAITING_START → 空撮 → カウントダウン）を通った回は、開始の前の壁がもう落ちて着地しているので、
	# 本番と同じくカウントダウンの間にバリアの後ろへそのまま出す（二重に落とさない）。
	var practice_drop := (
		practice_walls
		and _pw_walls.is_empty()
		and _practice_real_start_round != game_state.practice_round_serial
	)
	var practice_drop_delay := 0.0
	var built_this_frame := false
	for idx: int in needed_indices:
		if idx not in existing_indices and not _retired_wall_indices.has(idx):
			if on_switch_frame:
				# 先組みが間に合わなかった壁も、切り替えのフレームは避けて次のフレームで作る。
				continue
			var wall_node := _create_course_wall(idx, false)
			built_this_frame = true
			if practice_drop:
				_begin_practice_wall_drop(wall_node, practice_drop_delay)
				practice_drop_delay += PREVIEW_WALL_DROP_INTERVAL
	# 先組みは1フレームに1枚まで。ほかの壁を作ったフレームと切り替えのフレームでは作らない。
	if (
		prebuild_idx >= 0
		and not on_switch_frame
		and not built_this_frame
		and _prebuilt_walls.is_empty()
		and prebuild_idx not in existing_indices
		and not _retired_wall_indices.has(prebuild_idx)
	):
		_create_course_wall(prebuild_idx, true)

	if practice_walls and _practice_quizzes_seen != game_state.practice_quizzes_serial:
		_practice_quizzes_seen = game_state.practice_quizzes_serial
		_refresh_practice_wall_looks()

		# Also MUST update positions of existing walls because they slide!
	var drop_dt := get_process_delta_time()
	var saw_collisions := _wall_saw_collisions_enabled()
	for wall: Node3D in _active_walls:
		if wall.has_meta("wall_index"):
			var idx: int = wall.get_meta("wall_index") as int
			var wz: float = t.wall_start_z + idx * t.wall_spacing
			wall.position.z = wz - game_state.world_scroll_z
			if wall.has_meta(PRACTICE_DROP_META):
				_advance_practice_wall_drop(wall, drop_dt)
			# のこぎりで飛んだ体用の当たりは、のこぎりの死がある試合（とそのリプレイ）だけ作る。
			wall.set(&"saw_collision_enabled", saw_collisions)

			# Setup door labels if this is the current wall
			if idx == game_state.current_wall_index and game_state.current_quiz:
				_update_wall_labels(wall)
			if wall.has_method("set_world_border_active"):
				wall.call("set_world_border_active", idx == game_state.current_wall_index)
			if use_prebuild and not on_switch_frame and idx == game_state.current_wall_index + 1 and wall.has_method("prepare_world_border"):
				wall.call("prepare_world_border")
	_update_wall_world_border()


## 通常の壁を1枚作って _active_walls に加える。prebuilt は先組み（隠したまま _prebuilt_walls に置き、
## 表示する範囲に入ったら _update_walls が見せて _active_walls へ移す）。
func _create_course_wall(idx: int, prebuilt: bool) -> Node3D:
	var t := game_state.tuning
	var wz: float = t.wall_start_z + idx * t.wall_spacing
	var wall_choices: int = game_state.num_choices_for_index(idx)
	var wall_node: Node3D = quiz_wall_scene.instantiate()
	wall_node.set_meta("wall_index", idx)
	wall_node.position = Vector3(0, 0, wz - game_state.world_scroll_z)
	# _ready で最初から正しい数の扉を組む（2択で組んでから4択に作り直さない）。
	wall_node.set("initial_num_choices", wall_choices)
	wall_node.set("saw_collision_enabled", _wall_saw_collisions_enabled())
	if prebuilt:
		wall_node.visible = false
	if _is_practice() and "keep_question_lines" in wall_node:
		# 練習の問題文は台本で行を決めてある（分かち書き・1行14文字まで）。行の途中で折り返さない。
		wall_node.set("keep_question_lines", true)
	wall_container.add_child(wall_node)
	if prebuilt:
		_prebuilt_walls.append(wall_node)
	else:
		_active_walls.append(wall_node)

	if wall_node.has_method("set_quiz"):
		wall_node.set_quiz(null, wall_choices)
	if wall_node.has_method("set_is_boss"):
		wall_node.set_is_boss(game_state.is_boss_index(idx))
	return wall_node


## 壁の先組みを使うか。練習とチュートリアルは壁の出し方を台本が決めるので、従来どおりその場で作る。
func _uses_wall_prebuild() -> bool:
	return not _is_practice() and game_state.mode != Constants.MODE_TUTORIAL


## のこぎりで飛んだ体が当たる壁の当たりを作るか（リプレイものこぎりの死を再生するので作る）。
func _wall_saw_collisions_enabled() -> bool:
	return game_state.uses_saw_chase() or (game_state.is_replay and game_state.num_players >= 2)


## 壁の延長線上のワールドボーダーに、プレイヤーの位置を渡す（近くだけ浮かび上がる）。
func _update_wall_world_border() -> void:
	var far := WallWorldBorder.FAR_AWAY
	var p1 := far
	var p2 := far
	if game_state.p1_alive and not game_state.p1_waiting_for_shark:
		p1 = wall_container.to_global(
			Vector3(game_state.player_x, game_state.player_y, game_state.player_local_z))
	if game_state.num_players >= 2 and game_state.p2_alive and not game_state.p2_waiting_for_shark:
		p2 = wall_container.to_global(
			Vector3(game_state.player2_x, game_state.player2_y, game_state.player2_local_z))
	WallWorldBorder.update_players(p1, p2, get_process_delta_time())

func _update_wall_labels(wall_node: Node3D) -> void:
	if game_state.current_quiz != null:
		wall_node.set_meta("hp_answer", game_state.current_quiz.a)
	if wall_node.has_method("set_quiz"):
		wall_node.set_quiz(game_state.current_quiz, game_state.num_choices)


func _update_wall_question() -> void:
	_question_framing_wall = null
	var show_question := game_state.game_state == Constants.STATE_PLAYING and game_state.current_quiz != null
	if game_state.mode == Constants.MODE_TUTORIAL:
		show_question = show_question and game_state.tutorial_flow != null and game_state.tutorial_flow.is_quiz_step() and not game_state.is_tutorial_presentation_locked()
	if show_question:
		var quiz := game_state.current_quiz
		var source := quiz.q
		if game_state.is_coop_mode() and quiz.has_coop_data():
			source += "\n%s / %s" % [quiz.coop_p1_label, quiz.coop_p2_label]
		if quiz != _display_question_quiz or source != _display_question_source:
			_display_question_quiz = quiz
			_display_question_source = source
			_display_question_text = _wall_question_text(quiz)
	for wall: Node3D in _active_walls:
		if not is_instance_valid(wall):
			continue
		if show_question and int(wall.get_meta("wall_index", -1)) == game_state.current_wall_index:
			wall.set_gameplay_question(_display_question_text, true)
			# 練習で空から落ちている途中の壁には、カメラを向けない（着地してから問題文に合わせる）。
			if not wall.has_meta(PRACTICE_DROP_META):
				_question_framing_wall = wall
		else:
			wall.set_gameplay_question_visible(false)


## 壁に出す問題文。
func _wall_question_text(quiz: QuizItem) -> String:
	# 練習の問題は台本の手書き（分かち書きの空白と2行の改行）なので、整形せずにそのまま出す。
	var text := quiz.q if _is_practice() else FractionFormatter.format_question(quiz.q)
	if game_state.is_coop_mode() and quiz.has_coop_data():
		text += "\n%s / %s" % [quiz.coop_p1_label, quiz.coop_p2_label]
	return text


## 壁の文字の下ごしらえ：これから出す問題文・選択肢の字を壁の MSDF フォントへ先に描き、組版も先に済ませておく。
## 新しい漢字の MSDF 生成と組版を、壁の切り替えのフレームに重ねないため。切り替えのフレームでは何もしない。
func _prepare_upcoming_wall_text() -> void:
	if Engine.get_process_frames() == _wall_switch_frame:
		return
	var budget := _wall_glyph_prime_budget_usec()
	if budget <= 0:
		return
	_queue_upcoming_wall_glyphs()
	var playing := game_state.game_state == Constants.STATE_PLAYING
	if not _wall_glyph_base_queued and not playing:
		# 問題の字を先に、続けて試合前にかな・英数字をまとめて描いておく。
		_wall_glyph_base_queued = true
		QuizWallScript.queue_wall_glyph_base_set()
	# プレイ中は問題の字だけを描く（かな・英数字の残りは次の試合前に回す）。
	if QuizWallScript.prime_queued_wall_glyphs(budget, playing):
		_prepare_upcoming_wall_layout()


func _wall_glyph_prime_budget_usec() -> int:
	var state := game_state.game_state
	if state == Constants.STATE_PLAYING:
		return WALL_GLYPH_PRIME_PLAY_USEC
	if state in [Constants.STATE_PRELOADING, Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN]:
		return WALL_GLYPH_PRIME_COVER_USEC if SceneTransition.is_transitioning() else WALL_GLYPH_PRIME_PREP_USEC
	return 0


## 問題の待ち行列と、供給元の待ち行列の先頭（エンドレスで次に引き出される問題。読むだけで変えない）の字を先描きに回す。
func _queue_upcoming_wall_glyphs() -> void:
	for quiz: QuizItem in game_state.quiz_list:
		_queue_quiz_wall_glyphs(quiz)
	var pending: Variant = QuizManager.provider.get("buffer") if QuizManager.provider != null else null
	if pending is Array:
		var pending_quizzes: Array = pending
		for i: int in range(mini(pending_quizzes.size(), WALL_GLYPH_BUFFER_LOOKAHEAD)):
			var item: Variant = pending_quizzes[i]
			if item is QuizItem:
				_queue_quiz_wall_glyphs(item as QuizItem)


func _queue_quiz_wall_glyphs(quiz: QuizItem) -> void:
	if quiz == null:
		return
	var quiz_id := quiz.get_instance_id()
	if _wall_glyph_quiz_ids.has(quiz_id):
		return
	if _wall_glyph_quiz_ids.size() >= WALL_TEXT_PREP_MEMORY:
		_wall_glyph_quiz_ids.clear()
	_wall_glyph_quiz_ids[quiz_id] = true
	QuizWallScript.queue_wall_glyphs(_wall_question_text(quiz), true)
	for choice: String in quiz.c:
		QuizWallScript.queue_wall_glyphs(FractionFormatter.format_choice(choice), true)


## いまの問題とその次の2問の組版（問題文の幅・選択肢の改行と文字サイズ）を、1フレームに1問ずつ先に済ませる。
## 選択肢の数は、その問題が壁に入るときに _update_wall_labels が渡す数（game_state.num_choices）に合わせる。
func _prepare_upcoming_wall_layout() -> void:
	var fixed_count := game_state._is_fixed_count_mode()
	var first := game_state.current_index if fixed_count else 0
	for list_index: int in range(first, mini(game_state.quiz_list.size(), first + 3)):
		var quiz := game_state.quiz_list[list_index]
		if not _mark_wall_layout_quiz(quiz):
			continue
		var num_choices := game_state.num_choices_for_index(list_index if fixed_count else game_state.current_index)
		_prepare_wall_layout(_wall_question_text(quiz), quiz.c, num_choices)
		return
	if fixed_count:
		return
	# エンドレスは待ち行列が空になったフレーム（正解の切り替え）で供給元の先頭から補充するので、
	# 3問に足りないぶんは供給元の待ち行列の先頭も先に組む（読むだけで変えない）。
	var pending: Variant = QuizManager.provider.get("buffer") if QuizManager.provider != null else null
	if not pending is Array:
		return
	var pending_quizzes: Array = pending
	var pending_choices := game_state.num_choices
	for i: int in range(mini(pending_quizzes.size(), 3 - game_state.quiz_list.size())):
		var item: Variant = pending_quizzes[i]
		if not item is QuizItem or not _mark_wall_layout_quiz(item as QuizItem):
			continue
		var quiz := item as QuizItem
		var question := _wall_question_text(quiz)
		if quiz.c.size() == pending_choices:
			_prepare_wall_layout(question, quiz.c, pending_choices)
		elif pending_choices == 2 and quiz.a >= 0 and quiz.a < quiz.c.size():
			# 払い出すときに正解と誤答1つへ絞られる（QuizProvider.prepare_choice_count）。どの誤答でも当たるよう組ごとに組む。
			for wrong: int in range(quiz.c.size()):
				if wrong != quiz.a:
					_prepare_wall_layout(question, PackedStringArray([quiz.c[quiz.a], quiz.c[wrong]]), pending_choices)
		else:
			# 4択へ広げる選択肢は払い出すときに決まるので、問題文だけ組んでおく。
			_prepare_wall_layout(question, PackedStringArray(), pending_choices)
		return


## 組版の先取りをまだ済ませていない問題なら記録して true。
func _mark_wall_layout_quiz(quiz: QuizItem) -> bool:
	if quiz == null:
		return false
	var quiz_id := quiz.get_instance_id()
	if _wall_layout_quiz_ids.has(quiz_id):
		return false
	if _wall_layout_quiz_ids.size() >= WALL_TEXT_PREP_MEMORY:
		_wall_layout_quiz_ids.clear()
	_wall_layout_quiz_ids[quiz_id] = true
	return true


## choices は問題の元の選択肢（扉に出すように整形してから組む）。
func _prepare_wall_layout(question: String, choices: PackedStringArray, num_choices: int) -> void:
	var door_texts := PackedStringArray()
	for i: int in range(num_choices):
		door_texts.append(FractionFormatter.format_choice(choices[i]) if i < choices.size() else "")
	QuizWallScript.prepare_wall_text_layout(question, door_texts, num_choices, _is_practice())

func _update_goal_line() -> void:
	# Challenge flyovers may preview the finish. Tutorials reveal the goal only
	# after the dedicated final step begins, so hazard instructions stay clear.
	# 練習の MatchRules.finish_with_goal も、本番の2人の10問と同じく最後の壁の後ろにゴールとスタンドを出す。
	var challenge_goal_visible := (
		game_state.num_players >= 2
		and (game_state.mode == Constants.MODE_TEN or game_state.practice_finishes_with_goal())
		and (
			# Kept through the elimination hold: the finale opens right here.
			game_state.is_elimination_result_pending()
			or game_state.game_state in [
				Constants.STATE_PRELOADING,
				Constants.STATE_COUNTDOWN,
				Constants.STATE_GOAL_RACE,
				Constants.STATE_RESULT_CEREMONY,
				Constants.STATE_FLYOVER,
				Constants.STATE_PLAYING,
				Constants.STATE_CLEAR,
				Constants.STATE_WAITING_START,
			]
		)
	)
	var tutorial_goal_visible := (
		game_state.mode == Constants.MODE_TUTORIAL
		and game_state.game_state in [
			Constants.STATE_GOAL_RACE,
			Constants.STATE_RESULT_CEREMONY,
			Constants.STATE_CLEAR,
		]
	)
	# エンドレスの2人はゴールを出さない：終わるのは両者脱落だけで、結果発表は結果発表アリーナ（ResultArena）。
	var should_show := challenge_goal_visible or tutorial_goal_visible

	if is_instance_valid(_result_arena):
		# 両者脱落の結果発表はアリーナ：コースのゴールの門は出さず、観客と掲示板はアリーナの正面スタンド（_goal_stand）
		_free_goal_line()
		return
	if not should_show:
		_free_goal_line()
		if is_instance_valid(_goal_stand):
			_goal_stand.queue_free()
		_goal_stand = null
		if is_instance_valid(stage_env):
			stage_env.set_grandstand_end_limit(INF)
		return

	# Calculate goal Z position
	var t := game_state.tuning
	var g_z: float
	if game_state.goal_z > 0.0:
		g_z = game_state.goal_z
	else:
		g_z = t.wall_start_z + game_state.target_count * t.wall_spacing + 15.0

	# Create goal line if not exists
	if not _goal_line_node or not is_instance_valid(_goal_line_node):
		_goal_line_node = Node3D.new()
		_goal_line_node.name = "GoalLine"
		add_child(_goal_line_node)

		# --- Goal gate: AIQUIZ STADIUM's truss gate with the GOAL board ---
		# 床のトップ面は Y = -9.2 + 8.0 = -1.2 なので、それに合わせて配置
		const FLOOR_TOP_Y: float = -1.2
		const GOAL_STRIPE_WIDTH: float = 0.5
		var goal_width: float = StageConstants.FLOOR_WIDTH
		# 柱はベルトの外端（±12.0）の内側、梁の下 5.0m。GOAL の文字は看板の画像（表裏とも読める向き）。
		var gate := AIQUIZ_GOAL_GATE_SCENE.instantiate() as Node3D
		gate.name = "StadiumGoalGate"
		gate.position = Vector3(0.0, FLOOR_TOP_Y, 0.0)
		AiquizStadiumMaterials.apply(gate)
		_goal_line_node.add_child(gate)

		# Ground line (checkerboard-style stripe — 床面に接着)
		var stripe_count: int = int(goal_width / GOAL_STRIPE_WIDTH)
		for i: int in range(stripe_count):
			var stripe := _create_goal_box(Vector3(GOAL_STRIPE_WIDTH, 0.05, 1.0),
				Color.WHITE if i % 2 == 0 else Color(0.15, 0.15, 0.15))
			stripe.position = Vector3(-goal_width * 0.5 + GOAL_STRIPE_WIDTH * 0.5 + i * GOAL_STRIPE_WIDTH, FLOOR_TOP_Y + 0.03, 0)
			_goal_line_node.add_child(stripe)

	if game_state.uses_local_result_ceremony() and not is_instance_valid(_goal_waiting_referee):
		# The finale referee waits behind the finishing marks with his checkered flag.
		# Same scene and placement as the ceremony stage, so the hand-over is seamless.
		var waiting_rig := ResultFinaleReferee.create(_goal_line_node, "GoalWaitingReferee")
		_goal_waiting_referee = waiting_rig.root
		_goal_waiting_animation = waiting_rig.animation
		_goal_waiting_referee.position = Vector3(0.0, -1.2, QuizGameState.RESULT_WALK_FINISH_OFFSET)
		_goal_waiting_referee.rotation.y = PI

	# Update position relative to world scroll
	if game_state.game_state == Constants.STATE_FLYOVER:
		_goal_line_node.position = Vector3(0, 0, g_z)
	else:
		_goal_line_node.position = Vector3(0, 0, g_z - game_state.world_scroll_z)
	# The finish grandstand stands in the sea just past the end of the conveyor.
	if not is_instance_valid(_goal_stand):
		_goal_stand = GoalStand.new()
		add_child(_goal_stand)
		_goal_stand.setup(GameManager.graphics_quality)
	_goal_stand.position = _goal_line_node.position + Vector3(0.0, StageConstants.FLOOR_TOP_Y, GoalStand.GOAL_OFFSET)
	# 左右の客席は、ゴール観客席のモニターを 1 ブロック越えたところで終える（そこまで伸ばし、奥へは出さない）。
	if is_instance_valid(stage_env):
		stage_env.set_grandstand_end_limit(_goal_stand.global_position.z + _goal_stand.monitor_z_offset()
			+ stage_env.grandstand_block_length())
	if is_instance_valid(_goal_waiting_referee):
		_goal_waiting_referee.visible = game_state.uses_local_result_ceremony() and not game_state.result_presentation_active
		if _goal_waiting_referee.visible:
			ResultFinaleReferee.pose_idle(_goal_waiting_animation, float(Time.get_ticks_msec()) / 1000.0)
	# The gate would pass in front of the finale camera while the players walk to
	# the tower pads. Only the gate hides; the conveyor and stadium stay put.
	_goal_line_node.visible = not (
		game_state.result_presentation_active
		and game_state.result_ceremony_elapsed >= QuizGameState.RESULT_ASSEMBLE_DURATION
	)
	# 練習：案内役のハテナが審判の所へ移るまで、審判のハテナを隠しておける（practice_set_goal_referee_hidden）。
	_apply_practice_referee_hidden()

## ゴールの門（とゴールで待つ審判）を片付ける。
func _free_goal_line() -> void:
	if _goal_line_node and is_instance_valid(_goal_line_node):
		_goal_line_node.queue_free()
		_goal_line_node = null
		_goal_waiting_referee = null
		_goal_waiting_animation = null


func _create_goal_box(box_size: Vector3, color: Color) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = box_size
	mesh_inst.mesh = box
	# 塗装鋼板の質感（壁と同じ）。色ごとに1枚を共有し、縞48本ぶんの材質を作らない。
	mesh_inst.material_override = preload("res://scripts/world/wall_materials.gd").goal_stripe(color)
	return mesh_inst

func _update_camera(dt: float) -> void:
	if not camera_controller or not camera_controller.has_method("update_camera"):
		return
	camera_controller.saw_dock_framing = _saw_controller.dock.framing_weight() if _saw_controller != null and _saw_controller.dock != null else 0.0
	var question_points := PackedVector3Array()
	var base_scale_question_points := PackedVector3Array()
	if is_instance_valid(_question_framing_wall):
		question_points = _question_framing_wall.get_gameplay_framing_points()
		base_scale_question_points = _question_framing_wall.get_gameplay_framing_points(true)
	camera_controller.set_question_framing_points(question_points, base_scale_question_points)
	if stage_env != null:
		# サメ襲撃カメラを観客席の手前に収める(席の前面から3.2m手前)。
		camera_controller.ocean_attack_max_eye_x = minf(stage_env.get_grandstand_front_x() - 3.2, 40.0)
	var death_player := 0
	var death_focus := Vector3.ZERO
	var death_exploded := false
	var controller := player_node as PlayerController
	if (
		controller != null
		and game_state.num_players >= 2
		and game_state.game_state == Constants.STATE_GAME_OVER
		and not game_state.p1_alive
		and not game_state.p2_alive
	):
		var last_player := 2 if game_state.player2_game_over_timer < game_state.game_over_timer else 1
		var has_physical_death := (
			(game_state.p1_wall_impact or game_state.p1_saw_killed) if last_player == 1
			else (game_state.p2_wall_impact or game_state.p2_saw_killed)
		)
		if has_physical_death:
			death_player = last_player
			death_focus = controller.get_death_presentation_position(last_player == 1)
			death_exploded = controller.has_player_death_exploded(last_player)
	camera_controller.set_final_death_focus(death_player, death_focus, death_exploded)
	# 2Pで片方だけが壁・のこぎりで脱落したら、生存者のカメラへ移る前に体の爆散まで映す。
	var first_death_player := 0
	var first_death_focus := Vector3.ZERO
	var first_death_exploded := false
	if (
		controller != null
		and game_state.num_players >= 2
		and game_state.game_state in [
			Constants.STATE_PLAYING,
			Constants.STATE_CORRECT,
			Constants.STATE_GOAL_RACE,
		]
		and game_state.p1_alive != game_state.p2_alive
	):
		var dead_player := 2 if game_state.p1_alive else 1
		var physical_death := (
			(game_state.p1_wall_impact or game_state.p1_saw_killed) if dead_player == 1
			else (game_state.p2_wall_impact or game_state.p2_saw_killed)
		)
		if physical_death and not game_state.is_flood_caught(dead_player):
			first_death_player = dead_player
			first_death_focus = controller.get_death_presentation_position(dead_player == 1)
			first_death_exploded = controller.has_player_death_exploded(dead_player)
	camera_controller.set_first_death_focus(first_death_player, first_death_focus, first_death_exploded)

	var focus_shark: SharkSwimmer = null
	var focus_player_index: int = 0
	var player_count: int = maxi(1, game_state.num_players)
	for player_index: int in range(1, player_count + 1):
		if not game_state.is_player_waiting_for_shark(player_index):
			continue
		var shark_variant: Variant = _ocean_attack_sharks.get(player_index)
		var shark: SharkSwimmer = shark_variant as SharkSwimmer
		if shark != null and is_instance_valid(shark):
			focus_shark = shark
			focus_player_index = player_index
			break

	if focus_shark != null:
		camera_controller.set_ocean_attack_focus(
			focus_shark.position,
			focus_shark.get_attack_intensity(),
			focus_player_index
		)
	else:
		# 練習でかまれたあと（REPORT_AFTER_BITE）も、戻されるまでかまれた所を見せ続ける。
		var keep_dead_shark_focus: bool = game_state.is_practice_bitten(1) or game_state.is_practice_bitten(2) or game_state.get_tutorial_ghost_eaten_player() > 0 or (
			game_state.game_state == Constants.STATE_GAME_OVER
			and (
				(
					game_state.num_players < 2
					and game_state.p1_shark_killed
					and not game_state.p1_alive
				)
				or (
					game_state.num_players >= 2
					and not game_state.p1_alive
					and not game_state.p2_alive
					and (game_state.p1_shark_killed or game_state.p2_shark_killed)
				)
			)
		)
		camera_controller.clear_ocean_attack_focus(keep_dead_shark_focus)
	camera_controller.update_camera(game_state, dt)
	_update_wall_text_scale()


## 2Pでカメラが後ろへ離れたら、壁の問題文と選択肢を拡大表示へ切り替えて読みやすさを保つ。
## 拡大するかどうかは現在の問題の壁で決め、奥にある壁も同じ状態に連動させる。
func _update_wall_text_scale() -> void:
	var enlarged := false
	for wall: Node3D in _active_walls:
		if is_instance_valid(wall) and wall.has_method("is_text_enlarged") \
				and int(wall.get_meta("wall_index", -1)) == game_state.current_wall_index:
			enlarged = camera_controller.should_enlarge_wall_text(wall.global_position, wall.is_text_enlarged())
			break
	for wall: Node3D in _active_walls:
		if is_instance_valid(wall) and wall.has_method("set_text_enlarged"):
			wall.set_text_enlarged(enlarged)

func _check_particles() -> void:
	# Correct particle spawn
	if game_state.correct_flash > 0.8 and _prev_correct_flash <= 0.8:
		if particle_spawner.has_method("spawn_correct"):
			particle_spawner.spawn_correct(
				Vector3(game_state.player_x, game_state.player_y, game_state.player_local_z))
	_prev_correct_flash = game_state.correct_flash

	# Ocean entry splash (position crossing keeps replay/network visuals deterministic)
	if (
		game_state.game_over_timer > 0.0
		and game_state.player_y <= StageConstants.OCEAN_ENTRY_Y
		and _prev_player_y > StageConstants.OCEAN_ENTRY_Y
	):
		if particle_spawner.has_method("spawn_ocean_splash"):
			particle_spawner.spawn_ocean_splash(Vector3(
				game_state.player_x,
				StageConstants.OCEAN_SURFACE_Y,
				game_state.player_local_z
			))
	if (
		game_state.player2_game_over_timer > 0.0
		and game_state.player2_y <= StageConstants.OCEAN_ENTRY_Y
		and _prev_p2_y > StageConstants.OCEAN_ENTRY_Y
	):
		if particle_spawner.has_method("spawn_ocean_splash"):
			particle_spawner.spawn_ocean_splash(Vector3(
				game_state.player2_x,
				StageConstants.OCEAN_SURFACE_Y,
				game_state.player2_local_z
			))

	# Explosion particle spawn (P1: non-ocean deaths only)
	if (
		game_state.game_over_timer >= 2.0
		and _prev_go_timer < 2.0
		and game_state.player_y > StageConstants.OCEAN_ENTRY_Y
	):
		if particle_spawner.has_method("spawn_explosion"):
			particle_spawner.spawn_explosion(_get_player_death_effect_position(
				1,
				Vector3(game_state.player_x, game_state.player_y, game_state.player_local_z)
			))
	_prev_go_timer = game_state.game_over_timer
	
	# Explosion particle spawn (P2: non-ocean deaths only)
	if (
		game_state.player2_game_over_timer >= 2.0
		and _prev_p2_go_timer < 2.0
		and game_state.player2_y > StageConstants.OCEAN_ENTRY_Y
	):
		if particle_spawner.has_method("spawn_explosion"):
			particle_spawner.spawn_explosion(_get_player_death_effect_position(
				2,
				Vector3(game_state.player2_x, game_state.player2_y, game_state.player2_local_z)
			))
	_prev_p2_go_timer = game_state.player2_game_over_timer
	_prev_player_y = game_state.player_y
	_prev_p2_y = game_state.player2_y

	# Fireworks on CLEAR state (花火演出)
	if (
		game_state.game_state == Constants.STATE_CLEAR
		and not game_state.result_presentation_active
		and not _fireworks_launched
	):
		_fireworks_launched = true
		if particle_spawner.has_method("spawn_fireworks"):
			# ゴールライン位置から花火を打ち上げ
			var fw_z: float = game_state.goal_z - game_state.world_scroll_z if game_state.goal_z > 0 else 50.0
			particle_spawner.spawn_fireworks(Vector3(0, 0, fw_z))


## Wall-hit sounds read from synced state: a bonk when a wrong door costs a
## heart, a crash when the hit knocks the player out.
## Door and body sounds (docs/sound_effects.md), read from values the online snapshot also
## carries, so a guest hears them at the same moments as the host.
func _update_wall_hit_sfx() -> void:
	var racing := game_state.game_state in [Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE]
	var on_field := racing or game_state.game_state in [Constants.STATE_PRELOADING, Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN]
	for index in range(2):
		var player: int = index + 1
		if player == 2 and game_state.num_players < 2:
			continue
		# Wrong door: the player hits the wall (a heart lost) under the quiz buzzer.
		var damage: float = game_state.get_damage_time(player)
		if damage > _sfx_prev_damage[index] + 0.25 and damage >= QuizGameState.DAMAGE_FLASH_DURATION * 0.8:
			AudioManager.play_sfx(&"bonk")
			AudioManager.play_sfx(&"door_wrong")
			_haptic_hit(player)
		_sfx_prev_damage[index] = damage

		# The fatal crash (last heart, or the wall between doors) is a wrong answer too.
		var wall_impact: bool = game_state.p1_wall_impact if player == 1 else game_state.p2_wall_impact
		if wall_impact and not _sfx_prev_wall_impact[index]:
			AudioManager.play_sfx(&"wall_crash", 0.0, 0.85)
			AudioManager.play_sfx(&"door_wrong")
			_haptic_hit(player)
		_sfx_prev_wall_impact[index] = wall_impact

		# Correct door: each point a player scores is a door they ran through.
		var points: int = game_state.score if player == 1 else game_state.player2_score
		if racing and points > _sfx_prev_score[index]:
			AudioManager.play_sfx(&"door_correct")
			if _haptic_player(player):
				Haptics.pulse(Haptics.SUCCESS)
		_sfx_prev_score[index] = points

		# Landing from a jump (or from the helicopter drop) while on the course.
		var alive: bool = game_state.p1_alive if player == 1 else game_state.p2_alive
		# Drop-out (ocean, saw, last heart) during the race: one buzz for the player who fell.
		if racing and _haptic_prev_alive[index] and not alive:
			_haptic_hit(player, true)
		_haptic_prev_alive[index] = alive
		var height: float = game_state.player_y if player == 1 else game_state.player2_y
		# ゴーストの突進で吹き飛んだ間は、PlayerController が着地の音（ドサッ・転がり）を鳴らす。
		var ghost_hit_landing: bool = player_node is PlayerController and player_node.is_ghost_hit_active(player)
		if not (on_field and alive) or ghost_hit_landing or (player_node is PlayerController and player_node.has_intro_arrival()):
			_sfx_airborne[index] = false
		elif height > SFX_AIRBORNE_HEIGHT:
			_sfx_airborne[index] = true
		elif _sfx_airborne[index] and height <= 0.001:
			_sfx_airborne[index] = false
			AudioManager.play_sfx(&"jump_land")


func _get_player_death_effect_position(player_index: int, fallback: Vector3) -> Vector3:
	var controller := player_node as PlayerController
	if controller == null:
		return fallback
	return controller.get_death_presentation_position(player_index == 1)


func _finish_intro_arrival_for_gameplay() -> void:
	var pc := player_node as PlayerController
	if pc != null and pc.has_intro_arrival():
		pc.complete_intro_drops(game_state)


func _on_state_changed(new_state: String) -> void:
	if _match_reel != null:
		_match_reel.notify_state(new_state)
	if (
		_helicopter_arrival_director != null
		and _helicopter_arrival_director.is_start_locked()
		and new_state not in [Constants.STATE_PRELOADING, Constants.STATE_WAITING_START]
	):
		_helicopter_arrival_director.cancel()
	if new_state in [Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN, Constants.STATE_PLAYING]:
		_finish_intro_arrival_for_gameplay()
	if new_state in [Constants.STATE_CLEAR, Constants.STATE_GAME_OVER, Constants.STATE_MENU]:
		# 10問の両者脱落で投げ縄が始まるなら、サメに乗った幽霊は乗ったまま待たせる（投げ縄が乗ったまま縄を掛ける）
		var keep_rider_for_lasso: bool = (
			new_state == Constants.STATE_GAME_OVER
			and _uses_elimination_lasso()
			and game_state.uses_local_result_ceremony()
			and not game_state.p1_alive
			and not game_state.p2_alive
			and _ghost_shark_ride_controller != null
			and _ghost_shark_ride_controller.hold_for_elimination_lasso()
		)
		if _ghost_shark_ride_controller and not keep_rider_for_lasso:
			_ghost_shark_ride_controller.force_cleanup()
		# 練習のオンラインの見せ方：試合が終わったら「やめる？」は閉じる（結果のカードを出す）
		if _practice_net_overlay != null:
			_practice_net_overlay.close_confirm()
	if not new_state in [Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE]:
		# 結果発表・やり直しなどに扉の破片を残さない。
		DoorDebrisPiece.vanish_all(get_tree())
	if new_state != Constants.STATE_GAME_OVER:
		_elimination_flyover = false
	if new_state in [Constants.STATE_MENU, Constants.STATE_PRELOADING, Constants.STATE_WAITING_START]:
		if is_instance_valid(stage_env):
			stage_env.set_grandstand_shift(0.0)
		if _elimination_lasso != null:
			_elimination_lasso.force_cleanup()
			_elimination_transition_running = false
		# 次の試合は元のコースで：結果発表アリーナを片付ける
		_exit_result_arena()
	if _is_practice() and new_state == Constants.STATE_GAME_OVER and not _practice_real_results():
		# 練習の負け（docs/new_tutorial/phase4_design.md 2.4）：曲も観客の声も切り替えない。監督がすぐやり直す。
		# 本番どおりの画面（MatchRules.real_result_screens）のときは、下で本番と同じく切り替える。
		return
	if _is_practice() and new_state == Constants.STATE_WAITING_START:
		# この回は本番と同じ始まり方：カウントダウンで出す壁は落とさない（_update_walls）。
		_practice_real_start_round = game_state.practice_round_serial
	if new_state == Constants.STATE_SUDDEN_DEATH:
		AudioManager.set_music_context(AudioManager.MUSIC_CONTEXT_SUDDEN_DEATH)
	elif new_state in [
		Constants.STATE_RESULT_CEREMONY,
		Constants.STATE_CLEAR,
		Constants.STATE_GAME_OVER,
	]:
		AudioManager.set_music_context(AudioManager.MUSIC_CONTEXT_RESULT)
	elif new_state == Constants.STATE_MENU:
		AudioManager.set_music_context(AudioManager.MUSIC_CONTEXT_MENU)
	else:
		AudioManager.set_music_context(AudioManager.MUSIC_CONTEXT_GAMEPLAY)
	# BGM の曲（docs/bgm_renewal.md）: ゲーム画面に入ってからスタートまでは曲なし（観客の声だけ）、
	# 壁が割れたらプレイ曲を頭から流し、クリア画面と2人用のスコアタワーの判定の後は結果の曲、
	# ゲームオーバーは専用曲ができるまで曲なし（メニュー曲には戻さない）。
	# エンドレスの途中の問題補充（PRELOADING）などでは曲を変えない。
	# サドンデスの曲は監督（8.6 秒の「SUDDEN DEATH!」で導入曲）とスカイゲート（GO で本戦曲、勝者の着地で結果の曲）が選ぶ。
	if new_state in [Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE]:
		AudioManager.set_music_track(AudioManager.MUSIC_TRACK_PLAY)
	elif new_state == Constants.STATE_CLEAR:
		AudioManager.set_music_track(AudioManager.MUSIC_TRACK_RESULT)
	elif new_state == Constants.STATE_RESULT_CEREMONY and (game_state.sudden_death_winner > 0 or game_state.sudden_death_aborted):
		# サドンデスから決着演出へ戻った（勝者の帰還・打ち切り）：判定はもう出ているので、結果の曲を流したまま続ける。
		AudioManager.set_music_track(AudioManager.MUSIC_TRACK_RESULT)
	elif new_state in [Constants.STATE_RESULT_CEREMONY, Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN]:
		# スタート前と、2人用のスコアタワーの判定まで（結果の曲は ResultCeremonyDirector が判定で始める）は
		# 曲を止めて、観客のざわめきだけにする。
		AudioManager.set_music_track(AudioManager.MUSIC_TRACK_NONE)
	elif new_state == Constants.STATE_GAME_OVER:
		# 死んでゲームオーバーになったら、プレイ曲を静かに止める（メニュー曲には戻さない）。
		# ゲームオーバー画面の曲（bgm_gameover）ができたらここで流す。
		AudioManager.set_music_track(AudioManager.MUSIC_TRACK_NONE, 1.0)
	elif new_state == Constants.STATE_SUDDEN_DEATH:
		# ふつうは 8.6 秒から導入曲が流れている（そのまま）。監督を通らずに入ったときもここで始める。
		AudioManager.set_music_track(AudioManager.MUSIC_TRACK_SUDDEN_DEATH_INTRO)
	elif new_state == Constants.STATE_MENU:
		AudioManager.set_music_track(AudioManager.MUSIC_TRACK_MENU)
	# 観客の声（docs/sound_effects.md）: スタート前と判定までのスコアタワーはざわめき、壁が割れたら歓声、ほかは無音。
	# ゴールの大歓声は _update_crowd_reactions()、2人用の判定の歓声は ResultCeremonyDirector。
	if new_state in [Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE]:
		AudioManager.set_crowd_ambience(AudioManager.CROWD_RACE)
	elif new_state in [Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN, Constants.STATE_RESULT_CEREMONY]:
		AudioManager.set_crowd_ambience(AudioManager.CROWD_MURMUR)
	elif new_state in [
		Constants.STATE_MENU,
		Constants.STATE_CLEAR,
		Constants.STATE_GAME_OVER,
		Constants.STATE_SUDDEN_DEATH,
	]:
		AudioManager.set_crowd_ambience(AudioManager.CROWD_NONE)
	if new_state == Constants.STATE_CLEAR:
		# 1人用はゴールでそのままクリアになる（2人用のゴールは goal_reached_mask で鳴らす。
		# 同じ瞬間に重なっても min_interval で1回になる）。
		AudioManager.play_sfx(&"crowd_goal_cheer")
	if new_state == Constants.STATE_CLEAR:
		_fireworks_launched = false
	elif new_state == Constants.STATE_PLAYING:
		_fireworks_launched = false
		_clear_preview_walls()
		# カウントダウン終了 → バリア壁を爆散！
		# 練習でカウントダウンを通らずに始めたとき（バリアが落ちていない）は、GO の音も爆散もない。
		if not _barrier_exploded and (_barrier_spawned_for_session or not _is_practice()):
			AudioManager.play_sfx(&"countdown_go")
			if not _replay_mode:
				Haptics.pulse(Haptics.COUNTDOWN)
			_explode_start_barrier()
	elif new_state == Constants.STATE_MENU:
		_fireworks_launched = false
		if _result_ceremony_director:
			_result_ceremony_director.force_cleanup()
		_clear_preview_walls()
		_remove_start_barrier()
		_barrier_spawned_for_session = false
	elif new_state == Constants.STATE_PRELOADING:
		if _result_ceremony_director:
			_result_ceremony_director.force_cleanup()
	elif new_state == Constants.STATE_WAITING_START:
		_clear_flyover_walls()
		if _is_practice() and (_barrier_spawned_for_session or _barrier_exploded):
			# 練習は同じ画面で本番の始まり方をもう一度することがあるので、プレビュー壁とバリアを最初からにする。
			_clear_preview_walls()
			_remove_start_barrier()
			_barrier_spawned_for_session = false
			_barrier_exploded = false
		# バリアはプレビュー壁完了後に自動スポーンするので、ここでは何もしない
	elif new_state == Constants.STATE_COUNTDOWN:
		# チュートリアル等でプレビュー壁がない場合のフォールバック
		if not _barrier_spawned_for_session:
			_begin_barrier_drop()

func _on_quiz_loaded(quiz: QuizItem) -> void:
	_wall_switch_frame = Engine.get_process_frames()
	# Update labels on the current wall
	for wall: Node3D in _active_walls:
		if wall.has_meta("wall_index") and wall.get_meta("wall_index") == game_state.current_wall_index:
			_update_wall_labels(wall)
			

func _on_correct() -> void:
	_wall_switch_frame = Engine.get_process_frames()
	if game_state.uses_hp():
		return  # HP rounds retire the explicitly completed wall on every peer.
	if game_state.current_quiz:
		var answer_idx: int = game_state.current_quiz.a
		for wall: Node3D in _active_walls:
			if wall.has_meta("wall_index") and wall.get_meta("wall_index") == game_state.current_wall_index:
				_retired_wall_indices[game_state.current_wall_index] = true
				if wall.has_method("break_door"):
					wall.break_door(answer_idx)
				# 正解扉が壊れた瞬間から壁全体も退場させる。
				# プレイヤーが完全に通過してから消すと、破砕演出との間に
				# 壁だけが残って見えるため、同じタイミングで短くフェードする。
				if wall.has_method("retire_after_player_pass"):
					wall.retire_after_player_pass(0.28)

func _on_question_completed(wall_index: int, correct: bool) -> void:
	_wall_switch_frame = Engine.get_process_frames()
	if _retired_wall_indices.has(wall_index):
		return
	for wall: Node3D in _active_walls:
		if wall.get_meta("wall_index", -1) == wall_index:
			_retired_wall_indices[wall_index] = true
			if correct and wall.has_method("break_door"):
				wall.break_door(int(wall.get_meta("hp_answer", 0)))
			if wall.has_method("retire_after_player_pass"):
				wall.retire_after_player_pass(0.28)

func _build_pause_menu() -> void:
	pause_menu = CanvasLayer.new()
	pause_menu.layer = 100
	pause_menu.visible = false
	add_child(pause_menu)
	
	var bg = ColorRect.new()
	bg.color = Color(0, 0, 0, 0.75)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_menu.add_child(bg)
	
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_menu.add_child(center)
	
	# スマホはボタンが 80 の高さになるので、間を詰めて 720 の高さに収める（練習はボタンが1つ多い）。
	var pause_gap := 14 if MobileUi.is_touch_ui() else 24
	var vbox = VBoxContainer.new()
	vbox.name = "PauseColumn"
	vbox.add_theme_constant_override("separation", pause_gap)
	center.add_child(vbox)
	_pause_column = vbox

	var title = Label.new()
	title.text = "PAUSE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	vbox.add_child(title)

	# --- BGM Volume ---
	# 見出しとスライダーをひとまとめにする（画面のコーチが見出しごと光らせる）。間は列と同じ 24 なので並びは変わらない。
	var bgm_group := VBoxContainer.new()
	bgm_group.name = "PauseBgmGroup"
	bgm_group.add_theme_constant_override("separation", pause_gap)
	vbox.add_child(bgm_group)
	_pause_bgm_group = bgm_group
	var bgm_label = Label.new()
	bgm_label.text = "BGM Volume"
	bgm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bgm_group.add_child(bgm_label)

	var bgm_slider = HSlider.new()
	bgm_slider.min_value = 0.0
	bgm_slider.max_value = 1.0
	bgm_slider.step = 0.05
	bgm_slider.value = AudioManager.bgm_volume
	bgm_slider.custom_minimum_size = Vector2(400, 40)
	MobileUi.ensure_touch_size(bgm_slider, true)
	bgm_slider.value_changed.connect(func(val: float):
		game_state.set_bgm_volume(val)
	)
	bgm_group.add_child(bgm_slider)

	# --- SFX Volume ---
	var sfx_group := VBoxContainer.new()
	sfx_group.name = "PauseSfxGroup"
	sfx_group.add_theme_constant_override("separation", pause_gap)
	vbox.add_child(sfx_group)
	_pause_sfx_group = sfx_group
	var sfx_label = Label.new()
	sfx_label.text = "SFX Volume"
	sfx_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sfx_group.add_child(sfx_label)

	var sfx_slider = HSlider.new()
	sfx_slider.min_value = 0.0
	sfx_slider.max_value = 1.0
	sfx_slider.step = 0.05
	sfx_slider.value = AudioManager.sfx_volume
	sfx_slider.custom_minimum_size = Vector2(400, 40)
	MobileUi.ensure_touch_size(sfx_slider, true)
	sfx_slider.value_changed.connect(func(val: float):
		game_state.set_sfx_volume(val)
	)
	sfx_group.add_child(sfx_slider)

	# --- Buttons ---
	# ボタンはメニュー画面と同じ金属プレート（MenuMetalButton）。戻るのが主なので「ゲームに戻る」を金色にする。
	var btn_resume := MenuMetalButton.new()
	btn_resume.compact = true
	btn_resume.featured = true
	btn_resume.name = "PauseResumeButton"
	_pause_resume_button = btn_resume
	btn_resume.text = "ゲームに戻る"
	btn_resume.add_theme_font_size_override("font_size", MobileUi.font(28))
	btn_resume.custom_minimum_size = Vector2(0, 60)
	MobileUi.ensure_touch_size(btn_resume)
	btn_resume.pressed.connect(func(): _toggle_pause())
	vbox.add_child(btn_resume)

	if _is_practice():
		# 練習だけ：いまのレッスンを飛ばして次へ（監督が進め、ポーズは解く）。
		var btn_skip := MenuMetalButton.new()
		btn_skip.compact = true
		btn_skip.name = "PracticeSkipButton"
		btn_skip.text = "このレッスンをスキップ"
		btn_skip.add_theme_font_size_override("font_size", MobileUi.font(28))
		btn_skip.custom_minimum_size = Vector2(0, 60)
		MobileUi.ensure_touch_size(btn_skip)
		btn_skip.pressed.connect(func():
			if SceneTransition.is_transitioning():
				return
			if is_instance_valid(practice_director) and practice_director.has_method("skip_step"):
				practice_director.skip_step()
			if get_tree().paused:
				_toggle_pause()
		)
		vbox.add_child(btn_skip)
		_pause_skip_button = btn_skip

	var btn_title := MenuMetalButton.new()
	btn_title.compact = true
	btn_title.name = "PauseTitleButton"
	_pause_title_button = btn_title
	btn_title.text = "タイトルに戻る"
	btn_title.add_theme_font_size_override("font_size", MobileUi.font(28))
	btn_title.custom_minimum_size = Vector2(0, 60)
	MobileUi.ensure_touch_size(btn_title)
	btn_title.pressed.connect(func():
		if SceneTransition.is_transitioning():
			return
		get_tree().paused = false
		AudioManager.set_music_paused(false)
		AudioManager.set_music_context(AudioManager.MUSIC_CONTEXT_MENU)
		if is_instance_valid(practice_director) and practice_director.has_method("quit_course"):
			# 練習はコースをやめる（スタンプなし）。reset_to_menu とメニューへの移動は監督がする。
			practice_director.quit_course()
			return
		game_state.reset_to_menu()
		SceneTransition.change_scene("res://ui/main_menu.tscn")
	)
	vbox.add_child(btn_title)

func _toggle_pause() -> void:
	if not pause_menu:
		return
	var new_paused = !get_tree().paused
	_clear_push_input()
	if new_paused and _sudden_death_director != null:
		# 新サドンデスの種目の最中なら、種目のルールにやり直しを任せる（SuddenDeathGame.interrupt）。
		_sudden_death_director.on_interrupted()
	get_tree().paused = new_paused
	AudioManager.set_music_paused(new_paused)
	pause_menu.visible = new_paused
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if _is_practice():
		practice_pause_changed.emit(new_paused)


# ============================================================
# スマホ（タッチ操作・アプリのライフサイクル）
# ============================================================

## 試合の操作を出す状態（_process が入力を集める状態と、その間の CORRECT。出したり消したりでちらつかないように）。
const TOUCH_CONTROL_STATES: Array[String] = [
	Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN,
	Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE, Constants.STATE_SUDDEN_DEATH,
]
## Esc でポーズを開ける状態（_unhandled_input の Esc の分岐と同じ）。
const TOUCH_PAUSE_STATES: Array[String] = [
	Constants.STATE_WAITING_START, Constants.STATE_COUNTDOWN,
	Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE, Constants.STATE_SUDDEN_DEATH,
]
## 練習のオンラインの見せ方で Esc の「やめる？」を出す状態。
const TOUCH_PRACTICE_QUIT_STATES: Array[String] = [
	Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN,
	Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE,
]


## タッチ操作レイヤー（TouchControls）が毎フレーム読む、いまの試合の様子（読むだけで何も変えない）。
## local_players：この画面で操作する人数（オンライン・練習の CPU 戦・オンラインの見せ方は 1）。
## confirm：Enter を送るボタンの文字（"" なら出さない）。skip：Space で演出を飛ばせる（サドンデスの監督）。
## sd_answer_keys：サドンデスで答えのボタンを出すときの、左から順の選択肢のキー（QuizGameState.SUDDEN_DEATH_KEY_*）。
func touch_context() -> Dictionary:
	if game_state == null or not is_inside_tree():
		return {}
	var online: bool = _net_state != null and _net_state.is_online
	var state: String = game_state.game_state
	var local_players := 1
	if (
		not online
		and game_state.num_players >= 2
		and not game_state.practice_cpu_active()
		and not game_state.is_practice_online_look()
	):
		local_players = 2
	var mode := "solo"
	if online:
		mode = "online"
	elif _is_practice():
		mode = "practice"
	elif local_players >= 2:
		mode = "duo"
	var overlay_open := (
		(_net_overlay != null and _net_overlay.is_confirm_open())
		or (_practice_net_overlay != null and _practice_net_overlay.is_confirm_open())
	)
	var can_pause := false
	if _net_overlay != null:
		can_pause = true
	elif _practice_net_overlay != null:
		can_pause = state in TOUCH_PRACTICE_QUIT_STATES
	else:
		can_pause = state in TOUCH_PAUSE_STATES or (_is_practice() and state == Constants.STATE_GAME_OVER)
	var sudden_death := state == Constants.STATE_SUDDEN_DEATH
	var rules_card_open := _touch_rules_card_open()
	# カードや台詞で操作が止まっている間（ルールカード・溜め撃ちの説明・得点説明・練習の相手選び・練習の台詞）。
	# 移動のボタンを隠して、下の層のタップでとじる仕組み（各カードの「タップでとじる」など）へ指を通す。
	var modal: bool = (
		rules_card_open
		or game_state.is_tutorial_score_pause_active()
		or (_ghost_shark_ride_controller != null and _ghost_shark_ride_controller.is_charge_tutorial_active())
		or (game_state.practice_rules != null and game_state.practice_rules.input_locked)
		or _touch_practice_card_open()
	)
	var answer_keys: Array = []
	if sudden_death and game_state.sudden_death_kind != "sky_gate" and game_state.sudden_death_game != null:
		# スカイゲートはスティックだけで遊ぶ（答えとアクションのキーは使わない）。ほかの種目は答えのボタンを出す。
		var choices := game_state.sudden_death_game.current_choices()
		answer_keys = (QuizGameState.SUDDEN_DEATH_CHOICE_KEYS.get(choices, []) as Array).duplicate()
	var ghost: Array[bool] = [false, false]
	var eliminated: Array[bool] = [not game_state.p1_alive, not game_state.p2_alive]
	if _ghost_shark_ride_controller != null:
		var first_seat := game_state.local_slot if online else 1
		ghost[0] = _ghost_shark_ride_controller.is_control_active_for_player(first_seat)
		ghost[1] = local_players >= 2 and _ghost_shark_ride_controller.is_control_active_for_player(2)
	return {
		"mode": mode,
		"local_players": local_players,
		"num_players": game_state.num_players,
		"state": state,
		"paused": get_tree().paused,
		"controls": state in TOUCH_CONTROL_STATES,
		"can_pause": can_pause,
		"can_start": _touch_can_start(online),
		"confirm": _touch_confirm_label(online),
		"skip": sudden_death and _sudden_death_director != null and _sudden_death_director.can_skip(),
		"rules_card_open": rules_card_open,
		"modal": modal,
		"sudden_death": sudden_death,
		"sudden_death_kind": game_state.sudden_death_kind if sudden_death else "",
		"sd_answer_keys": answer_keys,
		"results": state in [Constants.STATE_RESULT_CEREMONY, Constants.STATE_CLEAR, Constants.STATE_GAME_OVER],
		"overlay_open": overlay_open,
		"eliminated": eliminated,
		"ghost": ghost,
	}


## Enter で始められる（オンラインと練習のオンラインの見せ方は自動・監督が始めるので出さない）。
func _touch_can_start(online: bool) -> bool:
	return not online and not game_state.is_practice_online_look() and _can_trigger_start()


## Enter が効く場面のボタンの文字（_input と _unhandled_input の Enter の分岐、練習の監督の台詞送りと同じ順）。
func _touch_confirm_label(online: bool) -> String:
	if game_state.is_tutorial_score_pause_active():
		return "つぎへ"
	if _tutorial_presentation_director != null and _tutorial_presentation_director.is_active():
		return "スキップ"
	if _ghost_shark_ride_controller != null and _ghost_shark_ride_controller.is_charge_tutorial_active():
		return "OK"
	if _touch_rules_card_open():
		return "OK"
	if is_instance_valid(practice_director):
		if practice_director.get("allow_ghost_skip") == true:
			return "スキップ"
		var rules: Variant = practice_director.get("rules")
		if practice_director.get("_say") != null and rules is Object and (rules as Object).get("input_locked") == true:
			return "つぎへ"
	if _touch_can_start(online):
		return "スタート"
	return ""


## サドンデスのルールカードが出ている（Enter で閉じる）。監督が is_rules_card_waiting() を持っていればそれに従い、
## なければ種目の見せ方の _phase が "rules" の間。
func _touch_rules_card_open() -> bool:
	if _sudden_death_director == null or game_state.game_state != Constants.STATE_SUDDEN_DEATH:
		return false
	var director: Object = _sudden_death_director
	if director.has_method("is_rules_card_waiting"):
		return bool(director.call("is_rules_card_waiting"))
	var presenter: Variant = director.get("_presenter")
	if not (presenter is Object) or not is_instance_valid(presenter):
		return false
	return str((presenter as Object).get("_phase")) == "rules"


## 練習の相手選びのカード（コース③の PracticePickCard。監督の子）が開いている。カードに自分の「P2 参加」ボタンがある。
func _touch_practice_card_open() -> bool:
	if not is_instance_valid(practice_director):
		return false
	var card := practice_director.get_node_or_null("PracticePickCard")
	return card != null and card.has_method("is_open") and bool(card.call("is_open"))


## スマホでアプリが裏へ回った・カバー画面へ移った（MobileLifecycle / TouchControls）：オフラインの試合なら
## ふつうのポーズ画面を開く。オンライン（と練習のオンラインの見せ方）は時間を止められないので何もしない。
func pause_for_background() -> void:
	if game_state == null or _replay_mode or pause_menu == null or not is_inside_tree() or get_tree().paused:
		return
	if (_net_state != null and _net_state.is_online) or _practice_net_overlay != null:
		return
	if SceneTransition.is_transitioning():
		return
	if game_state.game_state in TOUCH_PAUSE_STATES:
		_toggle_pause()


## 振動を返すプレイヤー：この画面で操作している人だけ（オンラインは自分のスロット、練習の CPU は除く）。
func _haptic_player(player: int) -> bool:
	if _replay_mode:
		return false
	if _net_state != null and _net_state.is_online:
		return player == game_state.local_slot
	if game_state.practice_cpu_active() or game_state.is_practice_online_look():
		# 練習の CPU 戦・オンラインの見せ方：P2 は CPU（この画面の人は P1 だけ）。
		return player == 1
	return player <= game_state.num_players


## ダメージ・激突・脱落の HIT。[param merge] は、直前（HAPTIC_HIT_MERGE_MSEC 以内）に同じ人へ返していれば出さない。
func _haptic_hit(player: int, merge: bool = false) -> void:
	if not _haptic_player(player):
		return
	var index := clampi(player - 1, 0, 1)
	var now := Time.get_ticks_msec()
	if merge and now - _haptic_hit_msec[index] < HAPTIC_HIT_MERGE_MSEC:
		return
	_haptic_hit_msec[index] = now
	Haptics.pulse(Haptics.HIT)


# ============================================================
# プリロード中の3D構築アニメーション
# 完成したクイズ壁が上空から1枚ずつ落下 → 着地衝撃エフェクト
# ============================================================

func _try_build_preview_walls(max_to_build: int) -> void:
	if game_state == null or max_to_build <= 0 or quiz_wall_scene == null:
		return
	var t := game_state.tuning
	var quiz_count: int = game_state.quiz_list.size()
	var is_endless: bool = not game_state._is_fixed_count_mode()
	var total_expected: int = maxi(30 if is_endless else game_state.target_count, quiz_count)
	var walls_to_build: int = mini(max_to_build, total_expected - _pw_count)
	for _build_index: int in range(walls_to_build):
		var visual_idx: int = _pw_count if is_endless else (total_expected - 1 - _pw_count)
		var wz: float = t.wall_start_z + visual_idx * t.wall_spacing
		var preview_choices: int = game_state.num_choices_for_index(visual_idx)
		var wall_final: Node3D = quiz_wall_scene.instantiate()
		wall_final.set_meta("wall_index", visual_idx)
		wall_final.position = Vector3(0, PREVIEW_WALL_DROP_START_Y, wz)
		wall_final.visible = false
		# _ready で最初から正しい数の扉を組む（2択で組んでから4択に作り直さない）。
		wall_final.set("initial_num_choices", preview_choices)
		wall_final.set("saw_collision_enabled", _wall_saw_collisions_enabled())
		wall_container.add_child(wall_final)
		_pw_walls.append(wall_final)

		if (
			is_endless
			and _pw_count < game_state.quiz_list.size()
			and wall_final.has_method("set_quiz")
		):
			wall_final.set_quiz(game_state.quiz_list[_pw_count], preview_choices)
		elif wall_final.has_method("set_quiz"):
			wall_final.set_quiz(null, preview_choices)
		if wall_final.has_method("set_is_boss"):
			wall_final.set_is_boss(game_state.is_boss_index(visual_idx))

		_pw_anims.append({
			"phase": 3 if is_endless else 0,
			"timer": 0.0,
			"started": is_endless,
			"configured": is_endless,
			"ready_frame": Engine.get_process_frames(),
		})
		_pw_drop_started.append(is_endless)

		if is_endless:
			wall_final.visible = true
			wall_final.position.y = 0.0
			wall_final.scale = Vector3.ONE

		_pw_count += 1


func _ensure_fixed_count_preview_walls_built() -> void:
	if game_state == null or not game_state._is_fixed_count_mode():
		return
	var remaining: int = game_state.target_count - _pw_count
	if remaining > 0:
		_try_build_preview_walls(remaining)


func _make_prewarm_quiz(num_choices: int) -> QuizItem:
	var choices := PackedStringArray(["正解", "不正解"])
	if num_choices == 4:
		choices = PackedStringArray(["あいうえお", "漢字分数", "カタカナ", "正解不正解"])
	return QuizItem.create(
		"あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんアイウエオ漢字分数",
		choices,
		0,
		"予熱",
		"PREWARM"
	)


func _begin_preview_wall_render_prewarm(prewarm_camera: Camera3D) -> Dictionary:
	var report := {
		"ready": false,
		"walls": 0,
		"dummies": 0,
		"barrier": false,
		"merge_effects": 0,
	}
	_ensure_fixed_count_preview_walls_built()
	_ensure_start_barrier_built()
	_ensure_barrier_landing_dust()

	_wall_prewarm_root = Node3D.new()
	_wall_prewarm_root.name = "PreviewWallRenderPrewarm"
	if prewarm_camera != null and is_instance_valid(prewarm_camera):
		prewarm_camera.add_child(_wall_prewarm_root)
	else:
		add_child(_wall_prewarm_root)

	var dummy_two: Node3D = quiz_wall_scene.instantiate() as Node3D
	if dummy_two != null:
		dummy_two.name = "PrewarmWallTwoChoice"
		_wall_prewarm_root.add_child(dummy_two)
		dummy_two.position = Vector3(-1.8, 0.0, -6.0)
		dummy_two.visible = true
		var prewarm_quiz := _make_prewarm_quiz(2)
		if dummy_two.has_method("set_quiz"):
			dummy_two.set_quiz(prewarm_quiz, 2)
		# 問題文の背景パネル・扉の破片・ワールドボーダーも、最初の壁の切り替えでシェーダーを作らないよう一緒に描く。
		if dummy_two.has_method("set_gameplay_question"):
			dummy_two.set_gameplay_question(prewarm_quiz.q, true)
		if dummy_two.has_method("prewarm_pass_effects"):
			dummy_two.prewarm_pass_effects()
		if dummy_two.has_method("prewarm_retirement_fade"):
			dummy_two.prewarm_retirement_fade()
		report["dummies"] = int(report["dummies"]) + 1

	var dummy_boss: Node3D = quiz_wall_scene.instantiate() as Node3D
	if dummy_boss != null:
		dummy_boss.name = "PrewarmWallBossFour"
		_wall_prewarm_root.add_child(dummy_boss)
		dummy_boss.position = Vector3(1.8, 0.0, -6.0)
		dummy_boss.visible = true
		if dummy_boss.has_method("set_quiz"):
			dummy_boss.set_quiz(_make_prewarm_quiz(4), 4)
		if dummy_boss.has_method("set_is_boss"):
			dummy_boss.set_is_boss(true)
		report["dummies"] = int(report["dummies"]) + 1

	for wall_index: int in range(_pw_walls.size()):
		if wall_index < _pw_drop_started.size() and _pw_drop_started[wall_index]:
			continue
		var wall: Node3D = _pw_walls[wall_index]
		if wall == null or not is_instance_valid(wall):
			continue
		wall.position.y = 0.0
		wall.scale = Vector3.ONE
		wall.visible = true
		report["walls"] = int(report["walls"]) + 1

	if _start_barrier != null and is_instance_valid(_start_barrier):
		var barrier_parent: Node = _start_barrier.get_parent()
		if barrier_parent != _wall_prewarm_root:
			_start_barrier.reparent(_wall_prewarm_root, false)
		_start_barrier.position = Vector3(0.0, 0.0, -8.5)
		_start_barrier.visible = true
		var countdown_label := _start_barrier.get_node_or_null("QuestionLabel") as Label3D
		if countdown_label != null:
			countdown_label.text = "5"
		var steam_l := _start_barrier.get_node_or_null("SteamL") as CPUParticles3D
		var steam_r := _start_barrier.get_node_or_null("SteamR") as CPUParticles3D
		if steam_l != null:
			steam_l.emitting = true
		if steam_r != null:
			steam_r.emitting = true
		report["barrier"] = true

	var spark_origin := Vector3(0.0, 1.5, -5.0)
	if prewarm_camera != null and is_instance_valid(prewarm_camera):
		spark_origin = prewarm_camera.global_position - prewarm_camera.global_transform.basis.z * 5.0
	_spawn_merge_sparks(spark_origin)
	report["merge_effects"] = 1
	if _barrier_landing_dust != null and is_instance_valid(_barrier_landing_dust):
		_barrier_landing_dust.global_position = spark_origin + Vector3(0.0, -1.0, 0.0)
		_barrier_landing_dust.restart()
		_barrier_landing_dust.emitting = true

	report["ready"] = (
		int(report["dummies"]) >= 2
		and bool(report["barrier"])
		and (
			game_state == null
			or not game_state._is_fixed_count_mode()
			or int(report["walls"]) >= game_state.target_count
		)
	)
	return report


func _end_preview_wall_render_prewarm() -> void:
	for wall_index: int in range(_pw_walls.size()):
		if wall_index < _pw_drop_started.size() and _pw_drop_started[wall_index]:
			continue
		var wall: Node3D = _pw_walls[wall_index]
		if wall == null or not is_instance_valid(wall):
			continue
		wall.visible = false
		wall.position.y = PREVIEW_WALL_DROP_START_Y
		wall.scale = Vector3.ONE

	for effect: Dictionary in _merge_effect_pool:
		var pooled_sparks: CPUParticles3D = effect.get("sparks") as CPUParticles3D
		var pooled_flash: CPUParticles3D = effect.get("flash") as CPUParticles3D
		if pooled_sparks != null and is_instance_valid(pooled_sparks):
			pooled_sparks.emitting = false
		if pooled_flash != null and is_instance_valid(pooled_flash):
			pooled_flash.emitting = false

	if _barrier_landing_dust != null and is_instance_valid(_barrier_landing_dust):
		_barrier_landing_dust.emitting = false

	if _start_barrier != null and is_instance_valid(_start_barrier):
		var countdown_label := _start_barrier.get_node_or_null("QuestionLabel") as Label3D
		if countdown_label != null:
			countdown_label.text = ""
		var steam_l := _start_barrier.get_node_or_null("SteamL") as CPUParticles3D
		var steam_r := _start_barrier.get_node_or_null("SteamR") as CPUParticles3D
		if steam_l != null:
			steam_l.emitting = false
		if steam_r != null:
			steam_r.emitting = false
		if _start_barrier.get_parent() != wall_container:
			_start_barrier.reparent(wall_container, false)
		var barrier_z: float = game_state.tuning.wall_start_z - 7.0 if game_state else -7.0
		# Endless previews can finish and drop this wall before render prewarm.
		# Restore its live state instead of hiding an already-spawned barrier.
		var barrier_y := BARRIER_DROP_HEIGHT
		if _barrier_spawned_for_session:
			var drop_progress := clampf(_barrier_drop_timer / BARRIER_DROP_DURATION, 0.0, 1.0)
			barrier_y = lerpf(BARRIER_DROP_HEIGHT, 0.0, drop_progress * drop_progress) if _barrier_dropping else 0.0
		_start_barrier.position = Vector3(0.0, barrier_y, barrier_z)
		_start_barrier.visible = _barrier_spawned_for_session and not _barrier_exploded

	if _wall_prewarm_root != null and is_instance_valid(_wall_prewarm_root):
		_wall_prewarm_root.queue_free()
	_wall_prewarm_root = null
	_pw_render_prewarmed = true


func _update_preview_walls(dt: float) -> void:
	if game_state.game_state not in [Constants.STATE_PRELOADING, Constants.STATE_WAITING_START]:
		return

	var quiz_count: int = game_state.quiz_list.size()

	# ── 壁の生成（クイズ到着に同期、奥から手前へ配置）──
	# 到着N番目のクイズ → 位置 (total - 1 - N) に壁を生成
	# これにより最初のクイズが最奥、最後のクイズが最手前に出現
	var is_endless: bool = not game_state._is_fixed_count_mode()
	# 固定問数モードはオンライン問題の到着前から空の壁を分散構築する。
	# 問題到着、壁生成、初回表示、着地VFXを別フレーム帯へ分けることで、
	# 到着ごとのメインスレッド負荷が着地の瞬間へ集中しないようにする。

	# 10枚分のインスタンス化と問題文セットを同フレームに集中させない。
	# 準備画面の裏で1枚ずつ分散し、落下演出の開始前に滑らかに組み立てる。
	# 黒画面中はスピナーが止まらない程度に2枚/フレームへ上げ、待ちを短縮する。
	var walls_per_frame: int = PREVIEW_WALLS_PER_FRAME
	if (
		_should_defer_ten_wall_drop_until_reveal()
		and SceneTransition.is_transitioning()
	):
		walls_per_frame = COVER_PREVIEW_WALLS_PER_FRAME
	_try_build_preview_walls(walls_per_frame)

	# 問題テキストの整形・Label3D更新も壁生成とは別フレームにする。
	# オンラインではこの後さらに数フレーム置いてから落下を開始する。
	var configs_remaining := PREVIEW_WALL_CONFIGS_PER_FRAME
	while (
		not is_endless
		and configs_remaining > 0
		and _pw_configured_count < quiz_count
		and _pw_configured_count < _pw_walls.size()
	):
		var config_index := _pw_configured_count
		var configured_wall: Node3D = _pw_walls[config_index]
		var configured_visual_index := int(configured_wall.get_meta("wall_index", config_index))
		var configured_choices := game_state.num_choices_for_index(configured_visual_index)
		var configured_quiz: QuizItem = game_state.quiz_list[config_index]
		if _is_practice() and configured_visual_index >= 0 and configured_visual_index < quiz_count:
			# 練習の問題は始めからそろっているので、どの壁にもその番号の問題の選択肢を出す（ボス壁は4つ）。
			configured_quiz = game_state.quiz_list[configured_visual_index]
		if configured_wall.has_method("set_quiz"):
			configured_wall.set_quiz(configured_quiz, configured_choices)
		_pw_anims[config_index]["configured"] = true
		_pw_anims[config_index]["ready_frame"] = (
			Engine.get_process_frames()
			+ (0 if _uses_offline_quiz_source() else ONLINE_PREVIEW_WALL_PREWARM_FRAMES)
		)
		_pw_configured_count += 1
		configs_remaining -= 1

	# ── 落下アニメーション順次開始 ──
	# オフライン固定枚数モードでは、全壁の構築完了後に演出を開始する。
	# 壁生成・ラベル初期化と着地演出を同じフレーム帯に重ねない。
	var is_offline: bool = _uses_offline_quiz_source()
	var total_walls: int = _pw_anims.size()
	var wall_set_ready: bool = is_endless or not is_offline or (
		quiz_count >= game_state.target_count
		and _pw_count >= game_state.target_count
	)
	# オフライン10問は開示アニメーションが完了するまで、構築済みの壁を
	# 上空・非表示のまま待機させる。開示完了後のフレームから落下を始める。
	if _should_defer_ten_wall_drop_until_reveal() and SceneTransition.is_transitioning():
		wall_set_ready = false
	if _wall_prewarm_root != null and is_instance_valid(_wall_prewarm_root):
		wall_set_ready = false
	if total_walls > 0 and wall_set_ready:
		var all_started: bool = true
		for drop_started: bool in _pw_drop_started:
			if not drop_started:
				all_started = false
				break
		if not all_started:
			# 到着待ち中に溜まった時間で複数枚を同一フレーム開始しない。
			_pw_drop_timer = minf(
				_pw_drop_timer + dt,
				PREVIEW_WALL_DROP_INTERVAL
			)
			while _pw_drop_timer >= PREVIEW_WALL_DROP_INTERVAL:
				# 配列順（0=最奥）でまだ開始していない壁を探す
				var found_next: bool = false
				for search_i: int in range(total_walls):
					if not _pw_drop_started[search_i]:
						var candidate: Dictionary = _pw_anims[search_i]
						if not bool(candidate.get("configured", false)):
							continue
						if Engine.get_process_frames() < int(candidate.get("ready_frame", 0)):
							continue
						_pw_drop_started[search_i] = true
						_pw_anims[search_i]["phase"] = 1
						_pw_anims[search_i]["started"] = true
						if search_i < _pw_walls.size():
							_pw_walls[search_i].position.y = PREVIEW_WALL_DROP_START_Y
							_pw_walls[search_i].scale = Vector3.ONE
							_pw_walls[search_i].visible = true
						found_next = true
						break
				if not found_next:
					break
				_pw_drop_timer -= PREVIEW_WALL_DROP_INTERVAL

	# アニメーション更新
	for i: int in range(_pw_anims.size()):
		var anim: Dictionary = _pw_anims[i]
		if not anim["started"] or i >= _pw_walls.size():
			continue

		var phase: int = anim["phase"]
		var t_val: float = anim["timer"]
		t_val += dt
		anim["timer"] = t_val

		if phase == 1:
			var p: float = clampf(t_val / PREVIEW_WALL_DROP_DURATION, 0.0, 1.0)
			# 画面上端から一気に突っ込み、地面直前でさらに加速する。
			var eased: float = p * p
			_pw_walls[i].position.y = lerpf(PREVIEW_WALL_DROP_START_Y, 0.0, eased)

			if p >= 1.0:
				anim["phase"] = 2
				anim["timer"] = 0.0
				_pw_walls[i].position.y = 0.0
				_pw_walls[i].scale = Vector3(1.16, 0.78, 1.16)
				_spawn_merge_sparks(_pw_walls[i].global_position)
				
				# カメラに近い壁ほど着地の重さを少し強く見せる。
				var dist_z: float = absf(
					_pw_walls[i].global_position.z - camera_controller.global_position.z
				)
				var shake_power: float = clampf(44.0 / maxf(1.0, dist_z), 0.25, 1.45)
				game_state.camera_shake = maxf(game_state.camera_shake, shake_power)
				# 壁がコンベアに着地した音。カメラに近い壁ほど大きい（揺れと同じ割合）。
				AudioManager.play_sfx(&"wall_land", linear_to_db(clampf(shake_power / 1.45, 0.4, 1.0)))

		elif phase == 2:
			var p: float = clampf(t_val / PREVIEW_WALL_SETTLE_DURATION, 0.0, 1.0)
			var eased: float = 1.0 - pow(1.0 - p, 3.0)
			# 軽く跳ねるより、重い壁が一度潰れて戻る印象を優先。
			_pw_walls[i].position.y = sin(p * PI) * 0.12 * (1.0 - p)
			_pw_walls[i].scale = Vector3(
				lerpf(1.16, 1.0, eased),
				lerpf(0.78, 1.0, eased),
				lerpf(1.16, 1.0, eased)
			)
			if p >= 1.0:
				anim["phase"] = 3
				_pw_walls[i].position.y = 0.0
				_pw_walls[i].scale = Vector3.ONE

	# ── 全壁のアニメ完了を検出 → バリア壁を落下開始 ──
	# 問題の読み込み（PRELOADING）が終わるまでは落とさない。エンドレスは最初の壁がすぐに出そろうので、待たないと
	# 「AIが問題をつくっています」の表示のうちにカウントダウンの壁が落ちてしまう。
	var required_walls: int = 1 if is_endless else game_state.target_count

	if (
		_pw_anims.size() >= required_walls
		and not _barrier_spawned_for_session
		and game_state.game_state != Constants.STATE_PRELOADING
	):
		var all_done := true
		for anim: Dictionary in _pw_anims:
			if anim.get("phase", 0) < 3:
				all_done = false
				break
		if all_done:
			_begin_barrier_drop()


## 壁着地時の火花パーティクルを予熱する。
func _warm_merge_effect_pool() -> void:
	for effect_index: int in range(MERGE_EFFECT_POOL_SIZE):
		_merge_effect_pool.append(_create_merge_effect(effect_index))


func _create_merge_effect(effect_index: int) -> Dictionary:
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1.0))
	curve.add_point(Vector2(1.0, 0.0))

	var sparks := CPUParticles3D.new()
	sparks.name = "MergeSparksPool%d" % effect_index
	sparks.emitting = false
	sparks.amount = GraphicsQuality.particle_amount(MERGE_SPARK_BASE_AMOUNT, GameManager.graphics_quality)
	sparks.lifetime = 0.8
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.randomness = 1.0
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	sparks.emission_box_extents = Vector3(0.5, 2.0, 0.5)
	sparks.direction = Vector3(0.0, 1.0, 0.0)
	sparks.spread = 180.0
	sparks.initial_velocity_min = 8.0
	sparks.initial_velocity_max = 20.0
	sparks.gravity = Vector3(0, -25.0, 0)
	sparks.damping_min = 5.0
	sparks.damping_max = 10.0
	sparks.scale_amount_min = 1.0
	sparks.scale_amount_max = 2.5
	sparks.scale_amount_curve = curve

	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spark_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	spark_mat.albedo_color = Color(1.5, 1.0, 0.6, 1.0)
	spark_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	spark_mat.billboard_keep_scale = true
	var spark_mesh := QuadMesh.new()
	spark_mesh.material = spark_mat
	sparks.mesh = spark_mesh
	wall_container.add_child(sparks)

	var flash := CPUParticles3D.new()
	flash.name = "MergeFlashPool%d" % effect_index
	flash.emitting = false
	flash.amount = GraphicsQuality.particle_amount(1, GameManager.graphics_quality)
	flash.lifetime = 0.25
	flash.one_shot = true
	flash.gravity = Vector3.ZERO
	flash.scale_amount_min = 8.0
	flash.scale_amount_max = 8.0
	flash.scale_amount_curve = curve
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	flash_mat.albedo_color = Color(1.2, 1.0, 0.8, 0.8)
	flash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	var flash_mesh := QuadMesh.new()
	flash_mesh.material = flash_mat
	flash.mesh = flash_mesh
	wall_container.add_child(flash)

	return {"sparks": sparks, "flash": flash}


func _spawn_merge_sparks(pos: Vector3) -> void:
	for effect: Dictionary in _merge_effect_pool:
		var pooled_sparks: CPUParticles3D = effect.get("sparks") as CPUParticles3D
		var pooled_flash: CPUParticles3D = effect.get("flash") as CPUParticles3D
		if pooled_sparks and pooled_flash and not pooled_sparks.emitting:
			pooled_sparks.global_position = pos + Vector3(0, 2.5, 0)
			pooled_flash.global_position = pos + Vector3(0, 2.5, 0)
			pooled_sparks.restart()
			pooled_flash.restart()
			pooled_sparks.emitting = true
			pooled_flash.emitting = true
			return



func _clear_preview_walls() -> void:
	if _wall_prewarm_root != null and is_instance_valid(_wall_prewarm_root):
		_end_preview_wall_render_prewarm()
	for wall: Node3D in _pw_walls:
		if is_instance_valid(wall): wall.queue_free()
	_pw_walls.clear()
	_pw_anims.clear()
	_pw_count = 0
	_pw_configured_count = 0
	_pw_drop_started.clear()
	_pw_drop_timer = 0.0

# ============================================================
# スタートバリア壁（プレビュー壁完了後に上からズドンと落下）
# ============================================================

const BARRIER_SIZE := Vector3(32.0, 24.0, 1.8)
const BARRIER_COLOR := Color(0.12, 0.16, 0.28)
const BARRIER_DROP_HEIGHT := 40.0
const BARRIER_DROP_DURATION := 0.45

func _ensure_start_barrier_built() -> void:
	if _start_barrier != null and is_instance_valid(_start_barrier):
		_barrier_prebuilt = true
		return
	_build_start_barrier_node()
	_barrier_prebuilt = _start_barrier != null and is_instance_valid(_start_barrier)


func _ensure_barrier_landing_dust() -> void:
	if _barrier_landing_dust != null and is_instance_valid(_barrier_landing_dust):
		return
	var dust := CPUParticles3D.new()
	dust.name = "BarrierLandingDust"
	dust.emitting = false
	dust.amount = GraphicsQuality.particle_amount(80, GameManager.graphics_quality)
	dust.lifetime = 1.0
	dust.one_shot = true
	dust.explosiveness = 1.0
	dust.randomness = 1.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(16.0, 0.5, 1.0)
	dust.spread = 180.0
	dust.initial_velocity_min = 5.0
	dust.initial_velocity_max = 15.0
	dust.gravity = Vector3(0, -3.0, 0)
	dust.scale_amount_min = 0.3
	dust.scale_amount_max = 1.0
	dust.color = Color(0.5, 0.5, 0.6, 0.5)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.albedo_color = Color(0.6, 0.6, 0.7, 0.4)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dm.billboard_keep_scale = true
	var dq := QuadMesh.new()
	dq.material = dm
	dust.mesh = dq
	wall_container.add_child(dust)
	_barrier_landing_dust = dust


func _begin_barrier_drop() -> void:
	if _barrier_spawned_for_session:
		return
	_barrier_spawned_for_session = true
	_barrier_exploded = false
	_ensure_start_barrier_built()
	if _start_barrier == null or not is_instance_valid(_start_barrier):
		return
	if _start_barrier.get_parent() != wall_container:
		_start_barrier.reparent(wall_container, false)
	var barrier_z: float = game_state.tuning.wall_start_z - 7.0
	_start_barrier.position = Vector3(0, BARRIER_DROP_HEIGHT, barrier_z)
	_start_barrier.visible = true
	_barrier_dropping = true
	_barrier_drop_timer = 0.0


func _build_start_barrier_node() -> void:
	var barrier_z: float = game_state.tuning.wall_start_z - 7.0 if game_state else -7.0
	_start_barrier = Node3D.new()
	_start_barrier.name = "StartBarrier"
	_start_barrier.position = Vector3(0, BARRIER_DROP_HEIGHT, barrier_z)
	_start_barrier.visible = false
	# 壁メッシュ
	var mi := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = BARRIER_SIZE
	mi.mesh = bx
	# 塗装鋼板パネル（壁と同じテクスチャを2倍の区画で。上端を継ぎ目に合わせる）。
	var mt: StandardMaterial3D = preload("res://scripts/world/wall_materials.gd").panel(
		BARRIER_COLOR, "", 0, 2.0, 0.45, 0.25, BARRIER_SIZE.y * 0.5)
	mt.emission_enabled = true
	mt.emission = Color(0.08, 0.12, 0.25)
	mt.emission_energy_multiplier = 0.4
	mi.material_override = mt
	_start_barrier.add_child(mi)
	# カウントダウン用ラベル
	var ql := Label3D.new()
	ql.name = "QuestionLabel"
	ql.text = ""
	ql.font_size = 450 if game_state.num_players == 1 else 800
	ql.pixel_size = 0.012
	ql.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	ql.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ql.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ql.modulate = Color(1.0, 0.9, 0.3, 0.9)
	ql.outline_modulate = Color(0.02, 0.02, 0.08, 1.0)
	ql.outline_size = 40
	var label_y: float = 2.5 if game_state.num_players == 1 else 5.0
	ql.position = Vector3(0, label_y, -1.0)
	ql.rotation.y = PI
	var font := load("res://resources/fonts/NotoSansJP-Regular.otf")
	if font: ql.font = font
	_start_barrier.add_child(ql)
	# 待機パーティクル
	var sp := CPUParticles3D.new()
	sp.amount = GraphicsQuality.particle_amount(50, GameManager.graphics_quality)
	sp.lifetime = 1.2
	sp.randomness = 1.0
	sp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	sp.emission_box_extents = Vector3(16.0, 12.0, 0.3)
	sp.direction = Vector3(0, 1, 0)
	sp.spread = 70.0
	sp.initial_velocity_min = 1.5
	sp.initial_velocity_max = 4.0
	sp.gravity = Vector3(0, -3.0, 0)
	sp.scale_amount_min = 0.06
	sp.scale_amount_max = 0.18
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.albedo_color = Color(0.35, 0.55, 1.0)
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.billboard_keep_scale = true
	var sq := QuadMesh.new()
	sq.material = sm
	sp.mesh = sq
	_start_barrier.add_child(sp)

	# スチーム用マテリアル
	var steam_mat := StandardMaterial3D.new()
	steam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	steam_mat.albedo_color = Color(0.9, 0.9, 0.95, 0.25)
	steam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	steam_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	steam_mat.billboard_keep_scale = true
	var steam_quad := QuadMesh.new()
	steam_quad.material = steam_mat

	# 左から右へ噴き出す蒸気
	var steam_l := CPUParticles3D.new()
	steam_l.name = "SteamL"
	steam_l.emitting = false
	steam_l.amount = GraphicsQuality.particle_amount(120, GameManager.graphics_quality)
	steam_l.lifetime = 1.5
	steam_l.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	steam_l.emission_box_extents = Vector3(0.5, 10.0, 1.0)
	steam_l.direction = Vector3(1, 0, 0)
	steam_l.spread = 15.0
	steam_l.gravity = Vector3(0, -1.0, 0)
	steam_l.initial_velocity_min = 5.0
	steam_l.initial_velocity_max = 8.0
	steam_l.scale_amount_min = 2.0
	steam_l.scale_amount_max = 4.5
	steam_l.mesh = steam_quad
	steam_l.position = Vector3(-16.0, 10.0, 0)
	_start_barrier.add_child(steam_l)

	# 右から左へ噴き出す蒸気
	var steam_r := CPUParticles3D.new()
	steam_r.name = "SteamR"
	steam_r.emitting = false
	steam_r.amount = GraphicsQuality.particle_amount(120, GameManager.graphics_quality)
	steam_r.lifetime = 1.5
	steam_r.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	steam_r.emission_box_extents = Vector3(0.5, 10.0, 1.0)
	steam_r.direction = Vector3(-1, 0, 0)
	steam_r.spread = 15.0
	steam_r.gravity = Vector3(0, -1.0, 0)
	steam_r.initial_velocity_min = 5.0
	steam_r.initial_velocity_max = 8.0
	steam_r.scale_amount_min = 2.0
	steam_r.scale_amount_max = 4.5
	steam_r.mesh = steam_quad
	steam_r.position = Vector3(16.0, 10.0, 0)
	_start_barrier.add_child(steam_r)
	wall_container.add_child(_start_barrier)

func _update_start_barrier() -> void:
	if _wall_prewarm_root != null and is_instance_valid(_wall_prewarm_root):
		return
	if _barrier_dropping and _start_barrier and is_instance_valid(_start_barrier):
		_barrier_drop_timer += get_process_delta_time()
		var p: float = clampf(_barrier_drop_timer / BARRIER_DROP_DURATION, 0.0, 1.0)
		var eased: float = p * p  # 加速落下
		_start_barrier.position.y = lerpf(BARRIER_DROP_HEIGHT, 0.0, eased)
		if p >= 1.0:
			_barrier_dropping = false
			_start_barrier.position.y = 0.0
			game_state.camera_shake = 1.2
			_spawn_landing_impact(_start_barrier.global_position)
			AudioManager.play_sfx(&"barrier_land")
		return
		
	if _start_barrier and is_instance_valid(_start_barrier):
		var ql := _start_barrier.get_node_or_null("QuestionLabel") as Label3D
		if ql:
			if game_state.game_state == Constants.STATE_COUNTDOWN:
				var remain := int(ceil(game_state.countdown_timer))
				ql.text = str(remain) if remain > 0 else ""
				# 数字が変わった瞬間に電子音（GO の音は壁が割れるときに _on_state_changed で鳴らす）。
				# オンラインのゲストも同期された countdown_timer で同じ数字を表示するので、同じ瞬間に鳴る。
				if remain != _countdown_beep_number:
					_countdown_beep_number = remain
					if remain > 0:
						AudioManager.play_sfx(&"countdown_beep")

				# 壁が振動しているあいだのゴゴゴ音（振動と一緒に大きくなり、壁が割れるときに止める）。
				if not _countdown_rumble_active:
					_countdown_rumble_active = true
					AudioManager.play_sfx(&"countdown_rumble")

				var progress := 1.0 - clampf(game_state.countdown_timer / QuizGameState.COUNTDOWN_SECONDS, 0.0, 1.0)
				
				# 1. 壁の振動演出
				# base position is x=0, y=0. apply non-linear random offset based on progress.
				var shake_intensity = lerpf(0.0, 0.6, pow(progress, 4.0))
				_start_barrier.position.x = randf_range(-shake_intensity, shake_intensity)
				_start_barrier.position.y = randf_range(-shake_intensity, shake_intensity)
				
				# 2. 横から噴き出す蒸気演出
				var steam_l := _start_barrier.get_node_or_null("SteamL") as CPUParticles3D
				if steam_l:
					steam_l.emitting = true
					steam_l.initial_velocity_max = lerpf(8.0, 35.0, progress)
					steam_l.scale_amount_max = lerpf(2.0, 6.0, progress)
					
				var steam_r := _start_barrier.get_node_or_null("SteamR") as CPUParticles3D
				if steam_r:
					steam_r.emitting = true
					steam_r.initial_velocity_max = lerpf(8.0, 35.0, progress)
					steam_r.scale_amount_max = lerpf(2.0, 6.0, progress)
					
			else:
				ql.text = ""
				_countdown_beep_number = 0
				_stop_countdown_rumble()
				if (
					_barrier_spawned_for_session
					and not _barrier_dropping
					and game_state.game_state != Constants.STATE_WAITING_START
				):
					_start_barrier.position.x = 0
					_start_barrier.position.y = 0
				
		if game_state.game_state not in [Constants.STATE_COUNTDOWN, Constants.STATE_FLYOVER, Constants.STATE_WAITING_START, Constants.STATE_PRELOADING]:
			if _barrier_exploded:
				_remove_start_barrier()

func _spawn_landing_impact(pos: Vector3) -> void:
	_ensure_barrier_landing_dust()
	if _barrier_landing_dust == null or not is_instance_valid(_barrier_landing_dust):
		return
	_barrier_landing_dust.global_position = pos + Vector3(0, -BARRIER_SIZE.y * 0.5, 0)
	_barrier_landing_dust.restart()
	_barrier_landing_dust.emitting = true

func _stop_countdown_rumble() -> void:
	if _countdown_rumble_active:
		_countdown_rumble_active = false
		AudioManager.stop_sfx(&"countdown_rumble")


func _explode_start_barrier() -> void:
	_barrier_exploded = true
	_stop_countdown_rumble()
	if not _start_barrier or not is_instance_valid(_start_barrier):
		return
	AudioManager.play_sfx(&"barrier_explosion")
	var bpos: Vector3 = _start_barrier.global_position
	_start_barrier.visible = false
	game_state.camera_shake = 0.7
	var cx_n := 12
	var cy_n := 10
	var cs := Vector3(BARRIER_SIZE.x / cx_n, BARRIER_SIZE.y / cy_n, BARRIER_SIZE.z)
	var shared_box := BoxMesh.new()
	shared_box.size = cs * 0.8
	for cx: int in range(cx_n):
		for cy: int in range(cy_n):
			var chunk := RigidBody3D.new()
			chunk.mass = 0.4
			chunk.gravity_scale = 2.5
			chunk.collision_layer = 0
			chunk.collision_mask = 0
			var cmi := MeshInstance3D.new()
			cmi.mesh = shared_box
			var m := StandardMaterial3D.new()
			m.albedo_color = BARRIER_COLOR.lerp(Color(0.4, 0.5, 0.9), randf() * 0.4)
			m.roughness = 0.5
			m.metallic = 0.1
			if randf() > 0.5:
				m.emission_enabled = true
				m.emission = Color(0.2, 0.35, 0.8) * 0.6
				m.emission_energy_multiplier = 0.5
			cmi.material_override = m
			chunk.add_child(cmi)
			var ox: float = (cx - (cx_n - 1) * 0.5) * cs.x + randf_range(-0.5, 0.5)
			var oy: float = (cy - (cy_n - 1) * 0.5) * cs.y + randf_range(-0.5, 0.5)
			get_tree().current_scene.add_child(chunk)
			chunk.global_position = bpos + Vector3(ox, oy, 0)
			# キャラの爆散と同じような散り方（左右に分かれて上に跳ねる）
			var sx := 1.0 if ox >= 0 else -1.0
			var vel := Vector3(
				sx * randf_range(3.0, 10.0),
				randf_range(6.0, 15.0),
				randf_range(-5.0, 5.0)
			)
			chunk.linear_velocity = vel
			chunk.angular_velocity = Vector3(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0), randf_range(-10.0, 10.0))
			var t := Timer.new()
			t.wait_time = randf_range(2.5, 4.0)
			t.one_shot = true
			t.autostart = true
			chunk.add_child(t)
			t.timeout.connect(chunk.queue_free)
	
	game_state.camera_shake = 1.5
	_spawn_mega_explosion(bpos)
	
	var ct := Timer.new()
	ct.wait_time = 0.3
	ct.one_shot = true
	ct.autostart = true
	add_child(ct)
	ct.timeout.connect(_remove_start_barrier)

func _spawn_mega_explosion(pos: Vector3) -> void:
	var sr := get_tree().current_scene
	var flash := CPUParticles3D.new()
	flash.amount = GraphicsQuality.particle_amount(200, GameManager.graphics_quality)
	flash.lifetime = 0.6
	flash.one_shot = true
	flash.explosiveness = 1.0
	flash.randomness = 1.0
	flash.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	flash.emission_sphere_radius = 5.0
	flash.spread = 180.0
	flash.initial_velocity_min = 15.0
	flash.initial_velocity_max = 45.0
	flash.gravity = Vector3(0, -5.0, 0)
	flash.scale_amount_min = 0.3
	flash.scale_amount_max = 1.2
	flash.color = Color(0.8, 0.85, 1.0)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = Color(0.9, 0.92, 1.0)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.billboard_keep_scale = true
	var fq := QuadMesh.new()
	fq.material = fm
	flash.mesh = fq
	flash.position = pos
	flash.emitting = true
	sr.add_child(flash)
	var sparks := CPUParticles3D.new()
	sparks.amount = GraphicsQuality.particle_amount(250, GameManager.graphics_quality)
	sparks.lifetime = 1.5
	sparks.one_shot = true
	sparks.explosiveness = 0.98
	sparks.randomness = 1.0
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 4.0
	sparks.spread = 180.0
	sparks.initial_velocity_min = 10.0
	sparks.initial_velocity_max = 35.0
	sparks.gravity = Vector3(0, -15.0, 0)
	sparks.scale_amount_min = 0.04
	sparks.scale_amount_max = 0.2
	sparks.color = Color(1.0, 0.75, 0.15)
	var spm := StandardMaterial3D.new()
	spm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spm.albedo_color = Color(1.0, 0.85, 0.2)
	spm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	spm.billboard_keep_scale = true
	var spq := QuadMesh.new()
	spq.material = spm
	sparks.mesh = spq
	sparks.position = pos
	sparks.emitting = true
	sr.add_child(sparks)
	var smoke := CPUParticles3D.new()
	smoke.amount = GraphicsQuality.particle_amount(60, GameManager.graphics_quality)
	smoke.lifetime = 2.0
	smoke.one_shot = true
	smoke.explosiveness = 0.9
	smoke.randomness = 1.0
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	smoke.emission_sphere_radius = 6.0
	smoke.spread = 180.0
	smoke.initial_velocity_min = 3.0
	smoke.initial_velocity_max = 12.0
	smoke.gravity = Vector3(0, 2.0, 0)
	smoke.scale_amount_min = 0.8
	smoke.scale_amount_max = 2.5
	smoke.color = Color(0.4, 0.42, 0.5, 0.6)
	var smm := StandardMaterial3D.new()
	smm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smm.albedo_color = Color(0.5, 0.52, 0.6, 0.5)
	smm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smm.billboard_keep_scale = true
	var smq := QuadMesh.new()
	smq.material = smm
	smoke.mesh = smq
	smoke.position = pos
	smoke.emitting = true
	sr.add_child(smoke)
	var cleanup := Timer.new()
	cleanup.wait_time = 4.0
	cleanup.one_shot = true
	cleanup.autostart = true
	flash.add_child(cleanup)
	cleanup.timeout.connect(func():
		if is_instance_valid(flash): flash.queue_free()
		if is_instance_valid(sparks): sparks.queue_free()
		if is_instance_valid(smoke): smoke.queue_free()
	)

func _remove_start_barrier() -> void:
	if _start_barrier and is_instance_valid(_start_barrier):
		_start_barrier.queue_free()
		_start_barrier = null
	_barrier_prebuilt = false
