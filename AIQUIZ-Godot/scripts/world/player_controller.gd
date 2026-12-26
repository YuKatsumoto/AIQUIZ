extends Node3D
class_name PlayerController

const ToonPresets = preload("res://scripts/cosmetics/character_toon_presets.gd")

## 繝悶Ο繝・け莠ｺ髢薙・繝ｬ繧､繝､繝ｼ (髢｢遽莉倥″髫主ｱ､繝｢繝・Ν)
## Python迚・renderer.py 縺ｮ _draw_player_alive / _draw_player_exploding 縺ｫ逶ｸ蠖・

# Player colors
const P1_BODY := Color(0.95, 0.55, 0.20)
const P1_HEAD := Color(0.95, 0.65, 0.35)
const P1_LIMB := Color(0.85, 0.48, 0.18)

const P2_BODY := Color(0.20, 0.65, 0.90)
const P2_HEAD := Color(0.30, 0.75, 0.95)
const P2_LIMB := Color(0.15, 0.55, 0.80)

var p1_parts := {}
var p2_parts := {}
var p2_container: Node3D
## Sudden death descent: the deck's live runners take over from the finale cast in the middle of
## a shot. Each part starts at the cast's pose (global) and blends into the runner's own animation.
## player_index -> {"pose": {part key -> Transform3D}, "t": seconds, "duration": seconds}
var _pose_handoffs := {}

# --- HFF風アクティブラグドール (Phase2) ---
# 四肢を物理ボディ化し、_animate_skeleton が動かす表示ピボットを目標として
# PDトルクで半追従させる。表示用の四肢メッシュは隠し、物理ボディが見える四肢
# として振る舞う(体幹はキネマのまま=Phase6で物理化予定)。
# 通常走行中のアクティブラグドールは無効。壁衝突死では同じ物理骨格をその瞬間だけ生成し、
# 受動ラグドールとして吹き飛ばす。
const USE_ACTIVE_RAGDOLL := false
const WALL_RAGDOLL_GAME_VELOCITY := Vector3(0.0, 7.0, -11.0)
const WALL_RAGDOLL_PREVIEW_VELOCITY := Vector3(0.0, 6.0, 8.0)
const WALL_RAGDOLL_SIDE_VELOCITY := 2.2
const FLOOD_RAGDOLL_FORWARD_VELOCITY := 9.0
const WALL_RAGDOLL_SPIN := Vector3(5.5, 1.5, 3.3)
const INTRO_LANDED_TORSO_HEIGHT := 1.20
const INTRO_DROP_LINEAR_DAMP := 0.08
const INTRO_DROP_ANGULAR_DAMP := 0.05
const INTRO_DROP_FRICTION := 0.55
const INTRO_DROP_RESTITUTION := 0.08
const INTRO_SETTLE_SPEED := 0.45
const INTRO_SETTLE_HOLD := 0.25
const INTRO_GET_UP_DELAY := 2.00
const INTRO_GET_UP_DURATION := 2.20
const INTRO_LADDER_STAND_DELAY := 0.0
const INTRO_LADDER_STAND_DURATION := 0.20
const INTRO_LADDER_JUMP_MAX_SECONDS := 4.00
const INTRO_LADDER_JUMP_ANGULAR_DAMP := 6.0
const INTRO_LADDER_LAND_LINEAR_DAMP := 10.0
const INTRO_LADDER_LAND_ANGULAR_DAMP := 14.0
const INTRO_LADDER_MAX_SPIN := 5.5
const INTRO_STAND_FOOT_CLEARANCE := 0.02
const INTRO_READY_RUN_POSE_RATIO := 0.32
const INTRO_PICKUP_RUN_SPEED := 8.0
const INTRO_PICKUP_RUN_ANIM_RATE := 1.55
const INTRO_PICKUP_JUMP_DISTANCE := 1.45
const INTRO_SUCTION_CAPTURE_DISTANCE := 1.05
const INTRO_PELVIS_HEIGHT := 0.9
const INTRO_JUMP_START_SECONDS := 0.18
const INTRO_JUMP_LAND_SECONDS := 0.32
const INTRO_LAND_BLEND := 0.35
const INTRO_IDLE_BLEND := 0.15
const INTRO_JUMP_GRAVITY := 9.8
## Letting go of the rope: the overhead grip unwinds into Falling Idle over this
## window instead of popping, and the curled fingers open a little sooner.
const INTRO_LADDER_RELEASE_BLEND_SECONDS := 0.5
const INTRO_LADDER_RELEASE_FINGER_SECONDS := 0.24
const INTRO_FALL_LAND_BLEND_SECONDS := 0.12
const INTRO_CABIN_POSE_KEYS := [
	"pelvis", "spine", "neck", "head_pivot",
	"l_shoulder", "r_shoulder", "l_elbow", "r_elbow",
	"l_wrist", "r_wrist", "l_hip", "r_hip", "l_knee", "r_knee",
	"l_ankle", "r_ankle", "l_toe", "r_toe",
]
const INTRO_FINGER_POSE_KEYS := [
	"l_thumb_prox", "l_thumb_dist", "l_index_prox", "l_index_mid", "l_index_dist",
	"l_middle_prox", "l_middle_mid", "l_middle_dist", "l_ring_prox", "l_ring_mid", "l_ring_dist",
	"l_pinky_prox", "l_pinky_mid", "l_pinky_dist",
	"r_thumb_prox", "r_thumb_dist", "r_index_prox", "r_index_mid", "r_index_dist",
	"r_middle_prox", "r_middle_mid", "r_middle_dist", "r_ring_prox", "r_ring_mid", "r_ring_dist",
	"r_pinky_prox", "r_pinky_mid", "r_pinky_dist",
]
const RagdollBuilderScript = preload("res://scripts/world/ragdoll_builder.gd")
const ActiveRagdollDriverScript = preload("res://scripts/world/active_ragdoll_driver.gd")
const GHOST_RIDER_MOUNT_SCALE: float = 0.62
const GHOST_RIDER_BIND_TRANSFORMS_META := &"ghost_mount_bind_transforms"
const GHOST_RIDER_MOUNT_SCALE_META := &"ghost_mount_scale"
const GHOST_RIDER_MOUNT_TRANSFORM_META := &"ghost_mount_target_transform"
const GHOST_RIDER_BIND_PELVIS_META := &"ghost_rider_bind_pelvis"
const FinaleSafety = preload("res://scripts/core/finale_safety.gd")
const GHOST_SOUL_SHADER := preload("res://assets/ghost_rider/ghost_soul.gdshader")
const GHOST_RIDER_SOLID_SHADER := preload("res://assets/ghost_rider/ghost_rider_solid.gdshader")
const GHOST_RIDER_RIM_P1 := Color(1.0, 0.6, 0.24, 1.0)
const GHOST_RIDER_RIM_P2 := Color(0.34, 0.78, 1.0, 1.0)
## apply_ghost_soul_look の前の見た目 {"override", "shadow"}（remove_ghost_soul_look が戻す）。
const GHOST_ORIGINAL_LOOK_META := &"ghost_original_look"
# 物理駆動に置き換えるため非表示にする表示メッシュのキー
const _RAGDOLL_HIDE_KEYS := [
	"head", "l_upp_arm", "l_low_arm", "r_upp_arm", "r_low_arm",
	"l_thigh", "l_calf", "l_foot", "r_thigh", "r_calf", "r_foot",
	"l_toe_mesh", "r_toe_mesh", "l_hand", "r_hand",
	"lower_torso", "upper_torso",  # Phase6: 体幹も物理体化したため表示メッシュを隠す
]
var _p1_ragdoll: Dictionary = {}
var _p2_ragdoll: Dictionary = {}
## GOSTRIDER の被弾で吹っ飛ぶ間のラグドール（docs/ghost_hit_ragdoll_plan.md 段階 3）。player_index → 状態。
## _p1_ragdoll / _p2_ragdoll（死亡用。生きている間は毎フレーム壊される）とは別に持つ。
var _ghost_hit_ragdolls: Dictionary = {}
## 当たった部位へ足す速さ（m/s。突進の強さで MIN〜MAX、PERFECT は + GHOST_HIT_PERFECT_EXTRA）。部位が先に持っていかれて関節が曲がる。
const GHOST_HIT_CONTACT_EXTRA_MIN := 6.0
const GHOST_HIT_CONTACT_EXTRA_MAX := 10.0
const GHOST_HIT_PERFECT_EXTRA := 1.5
## 胴の回転（rad/s）：当たった高さで前回り / 後ろ回り、横ずれで縦の軸に回る。
const GHOST_HIT_PITCH_SPIN_MIN := 7.0
const GHOST_HIT_PITCH_SPIN_MAX := 12.0
const GHOST_HIT_YAW_SPIN := 8.0
## 飛び出す速さの割合（胴 = 1）。先端ほど遅らせて、手足が引っぱられてしなるようにする（重心の回転は別に足す）。
const GHOST_HIT_LAUNCH_LAG := {
	"torso": 1.0,
	"head": 0.88,
	"l_upp_arm": 0.85, "r_upp_arm": 0.85,
	"l_low_arm": 0.75, "r_low_arm": 0.75,
	"l_hand": 0.68, "r_hand": 0.68,
	"l_thigh": 0.88, "r_thigh": 0.88,
	"l_calf": 0.78, "r_calf": 0.78,
	"l_foot": 0.7, "r_foot": 0.7,
}
## 飛んでいる間、胴の位置をゲームの点へ寄せる硬さ（ActiveRagdollDriver.torso_pos_gain_scale）。
const GHOST_HIT_FLIGHT_TETHER := 0.35
## 転倒で床に着いたあと、胴を（横だけ）ゲームの点へ寄せる硬さ。滑っていく点へ体を引きずる。
const GHOST_HIT_GROUND_TETHER := 0.8
## ゲームの重力（m/s²）。ラグドールの体もこれで落とす（物理の既定 9.8 のままだと、ゲームの点より遅れて落ちる）。
const GHOST_HIT_GRAVITY := 18.0
## 段階 4：戻り方（docs/ghost_hit_ragdoll_plan.md）。どちらの戻り方かと操作ロックは GhostHitContact.recovery_plan が決める。
## 立て直し：当たってから GHOST_HIT_RECOVER_LIMP 秒は脱力して回り、そのあと着地の GHOST_HIT_FEET_DOWN_BEFORE_LAND 秒前までに
## 物理の姿勢から空中の姿勢（Jump_Loop）へ混ぜる（GHOST_HIT_BLEND_MIN〜MAX 秒）。回っている向きのまま回り切る
## （逆へ戻すのは、回り切るのに GHOST_HIT_LONG_TURN_MAX rad より多く要るときだけ）。
const GHOST_HIT_RECOVER_LIMP := 0.25
## 操作ロックが短いときの脱力の最短（ロックの GHOST_HIT_BLEND_MIN 秒前には混ぜ始め、操作が戻るまでに空中の姿勢へそろえる）。
const GHOST_HIT_RECOVER_LIMP_MIN := 0.1
const GHOST_HIT_FEET_DOWN_BEFORE_LAND := 0.15
const GHOST_HIT_BLEND_MIN := 0.15
const GHOST_HIT_BLEND_MAX := 0.35
const GHOST_HIT_LONG_TURN_MAX := 4.4
## 着地：Jump_Land をこの速さで再生する。受け身の転がり（Roll）は GHOST_HIT_ROLL_SECONDS で 1 回。
## 空中の姿勢から着地の動きへは GHOST_HIT_LAND_CROSSFADE 秒で移る。
const GHOST_HIT_LAND_SPEED := 1.4
const GHOST_HIT_ROLL_SECONDS := 0.75
const GHOST_HIT_LAND_CROSSFADE := 0.08
## 体の演出の終わり（立て直しは操作が戻る時刻、転倒は起き上がりが GHOST_HIT_GETUP_DONE_AT 済んだ時刻）から、ふだんの動きへ戻す時間。
const GHOST_HIT_RELEASE_FADE := 0.25
## どの命中も、空中では立て直さず、床に落ちて転がってから起き上がる（空中で姿勢が戻るのは不自然だった。2026-11-06）。
## 体の演出は操作ロック（0.25〜0.48 秒。GhostHitContact）とは別の時計で進め、起き上がる前に自分で動いた・跳んだら切り上げる。
## false にすると段階 4 の「空中で立て直して着地」に戻る（操作ロックが着地より長いときに向いた見せ方）。
const GHOST_HIT_ALWAYS_FALL := true
## 転倒：起き上がり（UAL2 の LayToIdle）の速さ。寝た姿勢へは GHOST_HIT_GETUP_BLEND 秒で混ぜる。
## 着地から GHOST_HIT_GETUP_MIN_AFTER_LAND 秒は必ず転がり、滑る速さが GHOST_HIT_GETUP_SLIDE_SPEED（m/s）を切ったら
## （遅くとも着地から GHOST_HIT_GETUP_MAX_SLIDE 秒で）起き上がる。
const GHOST_HIT_GETUP_CLIP := "LayToIdle"
const GHOST_HIT_GETUP_SPEED := 1.5
const GHOST_HIT_GETUP_DONE_AT := 0.8
const GHOST_HIT_GETUP_BLEND := 0.3
const GHOST_HIT_GETUP_MIN_AFTER_LAND := 0.3
const GHOST_HIT_GETUP_SLIDE_SPEED := 2.5
const GHOST_HIT_GETUP_MAX_SLIDE := 0.9
## 操作が戻ったあと、着地してから自分で動いた（吹き飛ばしの速さを除いて GHOST_HIT_CANCEL_SPEED m/s より速く動いた）・跳んだら、
## 起き上がりを切り上げる：寝ていれば GHOST_HIT_CANCEL_BLEND 秒で起き上がりの途中（進み GHOST_HIT_CANCEL_SKIP）の姿勢へ移し、
## そこから（起き上がりの途中なら、すぐに）GHOST_HIT_CANCEL_FADE 秒でふだんの動きへ。
const GHOST_HIT_CANCEL_SPEED := 1.5
const GHOST_HIT_CANCEL_BLEND := 0.15
const GHOST_HIT_CANCEL_SKIP := 0.45
const GHOST_HIT_CANCEL_FADE := 0.18
## 起き上がりながら前（ゲームの向き）へ向き直る区間（起き上がりの進み 0〜1）。
const GHOST_HIT_GETUP_TURN_FROM := 0.3
const GHOST_HIT_GETUP_TURN_TO := 0.85
## これを過ぎたら必ず外す（吹き飛ばしから）。
const GHOST_HIT_MAX_SECONDS := 4.0
## 被弾の段：ヒットストップ → 脱力（物理）→ 物理の姿勢からアニメの姿勢へ混ぜる → アニメの体（ふだんの体へ戻していく）。
const GHOST_HIT_PHASE_HOLD := 0
const GHOST_HIT_PHASE_LIMP := 1
const GHOST_HIT_PHASE_BLEND := 2
const GHOST_HIT_PHASE_ANIM := 3
## 段階 6：着地の音と砂ぼこり。転倒の転がりの音は着地の音（ドサッ）からこれだけ遅らせる（受け身の前転は少し早く・小さく・高く）。
const GhostHitDustScript = preload("res://scripts/effects/ghost_hit_dust.gd")
const GHOST_HIT_TUMBLE_SFX_DELAY := 0.1
const GHOST_HIT_ROLL_SFX_DELAY := 0.08
const GHOST_HIT_ROLL_SFX_DB := -6.0
const GHOST_HIT_ROLL_SFX_PITCH := 1.18
## 転倒して床を滑っている間、この速さ（m/s）より速ければ、この間隔で体の下に砂ぼこりを残す（起き上がりを始めたらやめる）。
const GHOST_HIT_TRAIL_MIN_SPEED := 1.5
const GHOST_HIT_TRAIL_INTERVAL := 0.06
const GHOST_HIT_LANDING_TIMEOUT := 3.0
## 被弾のアニメを重ねた部品の元の姿勢（次の update_from_state の始めに戻す。後に重ねたものから戻す）。
var _ghost_hit_pose_restore: Array[Dictionary] = []
var _ghost_hit_dust: Node3D = null
## 被弾した人の着地待ち（player_index → {t, airborne, tumble, roll}）。体の演出（_ghost_hit_ragdolls）は操作が戻ると終わるが、
## 着地の音と砂ぼこりはそのあとの着地でも出す。GHOST_HIT_LANDING_TIMEOUT 秒・落水・脱落でやめる。
var _ghost_hit_landing: Dictionary = {}
## 被弾のアニメの姿勢（起き上がりなど）に足す向き（rad）。本編は 0。メニュー背景はランナーを逆向き（PI）に立たせるので、
## 被弾の間は自分で向きを上書きせず、ここに入れる（MenuGhostRideDirector）。
var ghost_hit_facing_yaw: float = 0.0
var _p1_driver: ActiveRagdollDriver = null
var _p2_driver: ActiveRagdollDriver = null

# Arrival ragdolls are deliberately separate from the one-hit death presentation.
# They are short-lived and never participate in alive/dead state restoration.
var _intro_ragdolls: Dictionary = {}
var _intro_hat_restore: Dictionary = {}
var _intro_pending_players: Dictionary = {}
## Menu departure only: procedural player parts are posed against a live rope rung.
var _intro_ladder_grabs: Dictionary = {}
var _intro_pickup_approaches: Dictionary = {}
## Gameplay arrival: visible cabin sit without a ragdoll.
var _intro_cabin_rides: Dictionary = {}
## Gameplay arrival: scripted ladder jump onto the start mark.
var _intro_jumps: Dictionary = {}
var _intro_jump_lands: Dictionary = {}
## Gameplay arrival: UAL Idle_Loop hold after Jump_Land until the course starts.
var _intro_idles: Dictionary = {}
var use_skin_preview_rest_pose: bool = false
## Menu extraction hides the standing runners until the scene leaves.
var _intro_extracted := false
## True once a helicopter arrival has shown the runner. Survives intro cleanup
## so PRELOADING cannot hide the character after landing.
var _intro_revealed := false

# Hat state
var _p1_hat_id: int = 0
var _p2_hat_id: int = 0
var _p1_hat_node: Node3D = null
var _p2_hat_node: Node3D = null
var _p1_toon_preset_id: int = -1
var _p2_toon_preset_id: int = -1
## 体の塗り（PlayerSkin）。適用済みのコンパクト表記を覚えて、変化したときだけ塗り直す。
const SKIN_CODE_UNSET := "<unset>"
var _applied_skin_codes: Dictionary = {1: SKIN_CODE_UNSET, 2: SKIN_CODE_UNSET}
var _applied_skins: Dictionary = {1: {}, 2: {}}

var _p1_exploding: bool = false
var _p2_exploding: bool = false
var _p1_result_exploded: bool = false
## 両者脱落の投げ縄の演出（EliminationLassoDirector）で魂が抜けたあと、倒れた体（破片・ラグドール）を隠すプレイヤー
## （ビット 1 = P1、2 = P2）。結果発表の幽霊（is_result_ghost）と同じ隠し方。
var lasso_hidden_mask := 0
var _p2_result_exploded: bool = false
var _p1_result_explosion_elapsed: float = 0.0
var _p2_result_explosion_elapsed: float = 0.0
var _p1_explosion_bodies: Array[RigidBody3D] = []
var _p2_explosion_bodies: Array[RigidBody3D] = []
## 体が砕けた瞬間の破片の真ん中（グローバル。砕けていなければ INF）。両者脱落の投げ縄の演出で、魂はここ
## （死んだ所）から出てくる（EliminationLassoDirector）。破片はそのあと海まで飛ぶことがあるので、今の位置は使わない。
var _p1_death_point := Vector3.INF
var _p2_death_point := Vector3.INF
## 練習：かまれてから戻されるまでの秒数（P1、P2。爆散の破片の時計）。
var _practice_bite_elapsed := [0.0, 0.0]

const EXPLOSION_DEBRIS_LIFETIME: float = 4.5
const EXPLOSION_SINK_SURFACE_Y: float = StageConstants.OCEAN_SURFACE_Y
const EXPLOSION_KILL_Y: float = -14.0
const EXPLOSION_MIN_COLLISION_SIZE: float = 0.10
const EXPLOSION_IMPULSE_X_MIN: float = 5.5
const EXPLOSION_IMPULSE_X_MAX: float = 15.0
const EXPLOSION_IMPULSE_Y_MIN: float = 9.0
const EXPLOSION_IMPULSE_Y_MAX: float = 20.0
const EXPLOSION_IMPULSE_Z_MIN: float = -9.0
const EXPLOSION_IMPULSE_Z_MAX: float = 9.0
const WALL_EXPLOSION_BACKWARD_Z_MIN: float = 2.4
const WALL_EXPLOSION_BACKWARD_Z_MAX: float = 5.8
const WALL_EXPLOSION_SIDE_SPEED_MIN: float = 2.4
const WALL_EXPLOSION_SIDE_SPEED_MAX: float = 5.2
const WALL_EXPLOSION_UP_SPEED_MIN: float = 4.0
const WALL_EXPLOSION_UP_SPEED_MAX: float = 7.0
const WALL_EXPLOSION_SPIN_MAX: float = 5.5
const EXPLOSION_TORQUE_MIN: float = -22.0
const EXPLOSION_TORQUE_MAX: float = 22.0
const EXPLOSION_PHYSICS_FRICTION: float = 0.62
const EXPLOSION_PHYSICS_BOUNCE: float = 0.32
## 壁激突のあとの爆散（PV と同じ）：破片を体の中心から外へこの速さで飛ばし、爆発の演出を重ねる
const WALL_BURST_SPEED_MIN: float = 18.0
const WALL_BURST_SPEED_MAX: float = 30.0
const WALL_BURST_UP_MIN: float = 5.0
const WALL_BURST_UP_MAX: float = 11.0
const WALL_BURST_CAMERA_SHAKE: float = 1.6
const WALL_BURST_VFX := preload("res://assets/BinbunVFX/impact_explosions/effects/explosion/vfx_explosion_01.tscn")
## 爆発のうち、画面を覆う白い球（Core）・黒い煙の玉（Smoke）・地面の跡（Decal）は使わない
const WALL_BURST_VFX_HIDE := ["Decal", "Core", "Smoke"]
## 爆散の飛び方の乱数（PV は seed を決めて同じ絵にする）
var wall_burst_rng := RandomNumberGenerator.new()
## 爆発の演出（WALL_BURST_VFX）は作り置きして使い回す。毎回作って捨てると、新しい PC では
## 初めて出す瞬間に描画の部品（パイプライン）を作り終えるまで画面が止まり（サメにかまれた瞬間に約 2 秒）、
## 捨てる瞬間にも止まる。試合の準備（begin_death_render_prewarm）で 2 人分を作って一度描いておく。
const WALL_BURST_POOL_SIZE := 2
var _wall_burst_pool: Array[Node3D] = []
## 間違えたときの点滅（_apply_health_pose）で体を半透明にする濃さ。半透明の体は描き方が別なので、
## 試合の準備で同じ濃さの体を一度描いておく（begin_death_render_prewarm）。
const DAMAGE_FLASH_TRANSPARENCY := 0.58

# Animation Rig (P1/P2蜈ｱ騾壹け繝ｩ繧ｹ縺ｧ邂｡逅・
var _p1_rig: AnimationRig = AnimationRig.new("P1")
var _p2_rig: AnimationRig = AnimationRig.new("P2")

## 乗り物（ママチャリ）。{player_index: MamachariRig}。入れ物（自分か Player2）の子で、足もとが原点。
var _ride_rigs: Dictionary = {}
## 乗り方（座る・立ちこぎ・片足をつく・空中）。{player_index: MamachariRide}。降りると捨てる。
var _ride_controls: Dictionary = {}
## 乗っているあいだの、前のフレームの位置。{player_index: {local_z, x, scroll}}
var _ride_motion: Dictionary = {}
## 前のフレームの「のけぞり」の残り時間。増えたら、新しく壁にぶつかったとわかる。{player_index: float}
var _ride_damage_time: Dictionary = {}
## リプレイでベルを鳴らすための、前のフレームのジャンプの合図。{player_index: bool}
var _ride_jump_seen: Dictionary = {}
## 乗り手が投げ出されたあと、転がっている自転車。{player_index: MamachariWreck}
var _ride_wrecks: Dictionary = {}
## 前のフレームの試合の状態（新しい試合が始まったら、自転車を新品に戻す）。
var _ride_last_state: String = ""
## 乗り物に乗ったまま進める状態（それ以外の特殊な場面では降りて、今までどおりの姿になる）。
const RIDE_STATES: Array[String] = [
	Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN,
	Constants.STATE_PLAYING, Constants.STATE_CORRECT, Constants.STATE_GOAL_RACE,
]
## 乗り物と乗り手の向き（入れ物の中での、上向きの軸まわりの回転）。試合は 0（前 = +Z）。
## メニューやカスタマイズのプレビューは前が -Z なので PI を入れる（キャラを後ろ向きにする処理と同じ向き）。
var ride_yaw: float = 0.0
## これより速い動きは位置の飛び（リスポーンなど）とみなして、車輪を回さない（m/s）。
const RIDE_MAX_SPEED := 30.0

var _time: float = 0.0
const BASE_Y: float = -1.2
var _rig_debug_counter: int = 0

# ボブルヘッド（赤ベコ）バネ物理状態
var _p1_bobble: Dictionary = {"active": false, "vel_x": 0.0, "vel_z": 0.0, "angle_x": 0.0, "angle_z": 0.0, "prev_head_y": 0.0, "prev_pos_x": 0.0}
var _p2_bobble: Dictionary = {"active": false, "vel_x": 0.0, "vel_z": 0.0, "angle_x": 0.0, "angle_z": 0.0, "prev_head_y": 0.0, "prev_pos_x": 0.0}

func _ready() -> void:
	p1_parts = _build_player_skeleton(true, self)
	# ラグドール生成は _process で self.position が実プレイヤー位置へ設定された後に
	# 遅延実行する(_ready 時点では原点のため、初フレームのアンカー瞬間移動を回避)。
	var gs = QuizManager.game_state
	_load_mixamo_rig(gs)


## 四肢物理ツリー+駆動器を生成する。
## 物理ボディは「移動するプレイヤーノード」の子にできない(物理が親変換と競合)。
## 静止した親(このコントローラの親)の下に別ツリーで生成し、キネマアンカーを
## pelvis のワールド変換へ毎物理フレーム同期して四肢を追従させる。
func _setup_ragdoll(parts: Dictionary, is_p1: bool) -> Dictionary:
	var host: Node = get_parent()
	if host == null:
		host = self
	var container := Node3D.new()
	container.name = "RagdollLimbsP1" if is_p1 else "RagdollLimbsP2"
	host.add_child(container)

	var limb_col: Color = P1_LIMB if is_p1 else P2_LIMB
	var head_col: Color = P1_HEAD if is_p1 else P2_HEAD
	var body_col: Color = P1_BODY if is_p1 else P2_BODY
	var rag: Dictionary = RagdollBuilderScript.build(container, parts["pelvis"], parts, {
		"debug": false, "limb_color": limb_col, "head_color": head_col, "torso_color": body_col,
		"toon_preset": _p1_toon_preset_id if is_p1 else _p2_toon_preset_id,
		"skin_parts": parts,
	})

	# 物理駆動に置き換える表示メッシュを非表示にする(体幹は表示のまま)
	for key in _RAGDOLL_HIDE_KEYS:
		var n = parts.get(key)
		if n and is_instance_valid(n):
			n.visible = false

	var driver: ActiveRagdollDriver = ActiveRagdollDriverScript.new()
	driver.name = "ActiveRagdollDriverP1" if is_p1 else "ActiveRagdollDriverP2"
	driver.process_physics_priority = 10   # 目標アニメ(_process)の後に駆動
	container.add_child(driver)
	driver.setup(rag, parts, parts["pelvis"])

	return {"rag": rag, "driver": driver, "container": container}


## HFF: 死亡時の脱力。駆動を止め、全身(通常 gravity_scale=0 の体幹を含む)を
## 自重で崩れ落とす。爆発デブリではなくグニャっと崩れる HFF らしい死に方。
func _go_limp(ragdoll: Dictionary) -> void:
	var driver = ragdoll.get("driver")
	if driver and is_instance_valid(driver):
		driver.enabled = false
	var rag: Dictionary = ragdoll.get("rag", {})
	var rag_bodies: Dictionary = rag.get("bodies", {})
	for key in rag_bodies:
		var b = rag_bodies[key]
		if key != "anchor" and b is RigidBody3D and is_instance_valid(b):
			b.gravity_scale = 1.0   # 体幹(0だった)も含め全身を自重落下させる
			b.can_sleep = true       # 崩れて静止したらスリープ(負荷低減)


## 壁へ走り込んだ勢いを保ったまま、全身を後方・上方へ吹き飛ばす。
## 全ボディを同じ初速にそろえ、ジョイント経由でインパルスが重複増幅しないようにする。
func _launch_wall_ragdoll(ragdoll: Dictionary, is_p1: bool, saw_hit := false, flood_hit := false) -> void:
	_go_limp(ragdoll)
	if saw_hit:
		_disable_intro_driver(ragdoll)
		(ragdoll.container as Node3D).process_mode = Node.PROCESS_MODE_PAUSABLE
		var catch_driver := SawCatchRagdoll.new()
		catch_driver.name = "SawCatch"
		(ragdoll.container as Node3D).add_child(catch_driver)
		var carriage := get_parent().get_node_or_null("SawChaseController") as SawChaseController
		if carriage==null:carriage=get_parent().get_node_or_null("MenuSawCarriage") as SawChaseController
		catch_driver.setup(ragdoll.rag, carriage)
		ragdoll["saw_catch"] = catch_driver
		return
	var rag: Dictionary = ragdoll.get("rag", {})
	var rag_bodies: Dictionary = rag.get("bodies", {})
	var torso: RigidBody3D = rag_bodies.get("torso") as RigidBody3D
	var side_sign := 1.0 if (torso != null and torso.global_position.x >= 0.0) else -1.0
	if torso == null or absf(torso.global_position.x) < 0.05:
		side_sign = -1.0 if is_p1 else 1.0
	# メニューは壁が -Z 側から流れてくるため、コース前方が本編と逆向きになる。
	var launch_velocity := (
		WALL_RAGDOLL_PREVIEW_VELOCITY
		if _is_preview_subviewport()
		else WALL_RAGDOLL_GAME_VELOCITY
	)
	launch_velocity.x = WALL_RAGDOLL_SIDE_VELOCITY * side_sign
	if flood_hit:
		# The flood hits from behind (-Z) and carries the body forward.
		launch_velocity.z = FLOOD_RAGDOLL_FORWARD_VELOCITY
	for key: Variant in rag_bodies:
		if str(key) == "anchor":
			continue
		var body: RigidBody3D = rag_bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		if flood_hit:
			# Pressed against the closed floodgate instead of passing through it.
			body.collision_mask |= SawChaseState.WALL_COLLISION_LAYER
		body.sleeping = false
		body.linear_velocity = launch_velocity
		var spin_sign := -1.0 if (str(key).hash() & 1) == 0 else 1.0
		body.angular_velocity = Vector3(
			WALL_RAGDOLL_SPIN.x * spin_sign,
			WALL_RAGDOLL_SPIN.y * side_sign,
			WALL_RAGDOLL_SPIN.z * side_sign * spin_sign
		)
	if flood_hit and torso != null:
		# The current carries the body on, rolls it in the foam and takes it under (docs 6.6).
		var limbs: Array[RigidBody3D] = []
		for key: Variant in rag_bodies:
			if str(key) != "anchor" and rag_bodies[key] is RigidBody3D and is_instance_valid(rag_bodies[key]):
				limbs.append(rag_bodies[key] as RigidBody3D)
		var tumble := FloodTumble.new()
		tumble.name = "FloodTumble"
		(ragdoll.container as Node3D).add_child(tumble)
		tumble.setup(limbs, ragdoll.container as Node3D, torso.global_position.y - 1.0, 1 if is_p1 else 2)
		ragdoll["flood_tumble"] = tumble


## GOSTRIDER の突進が当たった体をラグドールにする（GhostSharkRideController._present_charge_impact。段階 3・4）。
## info：part（当たったラグドールの体）・point（当たった点）・radial・s（横ずれ）・direction（突進の向き）・
## launch_velocity（体が飛び出す速さ。ゲームの吹き飛ばしと同じ）・power・perfect・hold（ヒットストップ）・
## tumble・roll・control_lock（戻り方と操作ロック。GhostHitContact.recovery_plan）。
## ヒットストップの間は当たった瞬間の姿勢のまま止め、そのあと飛ばす。ゲームの点（位置）は今まで通り game_state が持ち、
## 胴はその点へゆるいばねで寄せる（回転は自由）。
## メニュー背景（SubViewport）でも同じ演出を出す（ふだんの常時ラグドールと違い、被弾の間だけの体なので負荷は一時的）。
func begin_ghost_hit_ragdoll(player_index: int, info: Dictionary) -> void:
	if player_index not in [1, 2]:
		return
	var is_p1 := player_index == 1
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	if parts.is_empty() or parts.get("pelvis") == null:
		return
	var state: Dictionary = _ghost_hit_ragdolls.get(player_index, {})
	var ragdoll: Dictionary = state.get("ragdoll", {})
	if ragdoll.is_empty():
		# 起き上がりの途中（アニメの体）でまた当たったときも、今見えている姿勢から作る。
		ragdoll = _setup_ragdoll(parts, is_p1)
		if ragdoll.is_empty():
			return
		_attach_ragdoll_hat(ragdoll, is_p1)
		state["ragdoll"] = ragdoll
		state["pivots"] = _ghost_hit_pivots(ragdoll, parts)
	_ghost_hit_ragdolls[player_index] = state
	# 吹っ飛んでいる途中でまた当たったら、今の姿勢のまま止めて飛ばし直す。
	# 体の演出の転倒（床に落ちて起き上がる）。ゲームの転倒（info.tumble）に加えて、GHOST_HIT_ALWAYS_FALL ならどの命中も。
	var tumble := bool(info.get("tumble", false)) or GHOST_HIT_ALWAYS_FALL
	var roll := bool(info.get("roll", false)) and not tumble
	state["info"] = info
	state["elapsed"] = 0.0
	state["hold"] = maxf(0.0, float(info.get("hold", 0.0)))
	state["phase"] = GHOST_HIT_PHASE_HOLD
	state["landed_at"] = -1.0
	state["tumble"] = tumble
	state["roll"] = roll
	state["lock"] = float(info.get("control_lock", 1.0))
	state["yaw"] = 0.0 if tumble else _ghost_hit_landing_yaw(info, parts, roll)
	state["getup_at"] = -1.0
	state["getup_yaw"] = 0.0
	state["blend"] = {}
	state["tumble_sfx_at"] = -1.0
	state["trail_at"] = 0.0
	# 体の演出の終わり（転倒は起き上がりを始めたときに決める）と、自分で動いたときの切り上げ。
	state["release"] = INF if tumble else float(state.lock)
	state["release_fade"] = GHOST_HIT_RELEASE_FADE
	state["cancel"] = false
	state.erase("prev_xz")
	_ghost_hit_landing[player_index] = {"t": 0.0, "airborne": false, "tumble": tumble, "roll": roll}
	_hide_for_ghost_hit(parts, is_p1)
	var driver := ragdoll.get("driver") as ActiveRagdollDriver
	if driver != null:
		driver.enabled = true
		driver.limb_gain_scale = 0.0
		driver.torso_rot_gain_scale = 0.0
		driver.torso_pos_gain_scale = GHOST_HIT_FLIGHT_TETHER
		# 転倒は縦をゲームの点へ寄せない（着地のあと床に寝る）。立て直しは縦も寄せる（混ぜる先の姿勢と高さがそろう）。
		driver.torso_follow_vertical = not tumble
	for body: RigidBody3D in _ghost_hit_bodies(ragdoll):
		body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		body.freeze = true
	if float(state.hold) <= 0.0:
		_release_ghost_hit_ragdoll(state)


## 被弾のラグドールがある（物理の体が見えている）か。起き上がりのアニメに移ったあとは false。
func has_ghost_hit_ragdoll(player_index: int) -> bool:
	return not (_ghost_hit_ragdolls.get(player_index, {}) as Dictionary).get("ragdoll", {}).is_empty()


## 被弾の段（GHOST_HIT_PHASE_*）。被弾していなければ −1。
func get_ghost_hit_phase(player_index: int) -> int:
	var state: Dictionary = _ghost_hit_ragdolls.get(player_index, {})
	return int(state.get("phase", -1)) if not state.is_empty() else -1


## 被弾のラグドールの体（テスト・計測用）。
func get_ghost_hit_bodies(player_index: int) -> Array[RigidBody3D]:
	return _ghost_hit_bodies((_ghost_hit_ragdolls.get(player_index, {}) as Dictionary).get("ragdoll", {}))


## 被弾を終えて、アニメの体へ戻す。
func end_ghost_hit_ragdoll(player_index: int, restore_visuals: bool = true) -> void:
	var state: Dictionary = _ghost_hit_ragdolls.get(player_index, {})
	if state.is_empty():
		return
	_ghost_hit_ragdolls.erase(player_index)
	var ragdoll: Dictionary = state.get("ragdoll", {})
	if not ragdoll.is_empty():
		_teardown_ragdoll(ragdoll)
	var is_p1 := player_index == 1
	# リグの場面は死亡の分岐では戻さないので、ここで必ず戻す。体と帽子は、死亡のときは死亡の分岐に任せる。
	_set_rig_scenes_visible(is_p1, true)
	if restore_visuals:
		_set_parts_visible(p1_parts if is_p1 else p2_parts, true)
		_set_hat_visible(is_p1, true)


func _hide_for_ghost_hit(parts: Dictionary, is_p1: bool) -> void:
	_set_parts_visible(parts, false)
	_set_rig_scenes_visible(is_p1, false)


func _ghost_hit_bodies(ragdoll: Dictionary) -> Array[RigidBody3D]:
	var list: Array[RigidBody3D] = []
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body != null and is_instance_valid(body):
			list.append(body)
	return list


## 各関節の回転の中心（子の体のローカル）。ラグドールを作った瞬間の、表示の関節の位置から求める。
func _ghost_hit_pivots(ragdoll: Dictionary, parts: Dictionary) -> Dictionary:
	var pivots := {}
	var bodies: Dictionary = (ragdoll.get("rag", {}) as Dictionary).get("bodies", {})
	for spec: Dictionary in RagdollBuilderScript.LIMB_SPECS:
		var body := bodies.get(spec.key) as RigidBody3D
		var joint := parts.get(spec.joint) as Node3D
		if body != null and joint != null:
			pivots[spec.key] = body.global_transform.affine_inverse() * joint.global_position
	return pivots


## ヒットストップが明けたところ：全身を飛び出す速さにし、当たった部位へ衝撃、胴へ回転を入れる。
func _release_ghost_hit_ragdoll(state: Dictionary) -> void:
	state.phase = GHOST_HIT_PHASE_LIMP
	var info: Dictionary = state.info
	var ragdoll: Dictionary = state.ragdoll
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var launch: Vector3 = info.get("launch_velocity", Vector3.ZERO)
	var power := clampf(float(info.get("power", 0.5)), 0.0, 1.0)
	var perfect := bool(info.get("perfect", false))
	var direction: Vector3 = info.get("direction", Vector3.ZERO)
	var flat := Vector3(launch.x, 0.0, launch.z)
	if flat.length_squared() < 0.0001:
		flat = Vector3(direction.x, 0.0, direction.z)
	flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.RIGHT
	if direction.length_squared() < 0.0001:
		direction = flat
	var point: Vector3 = info.get("point", Vector3.ZERO)
	# 全身の回転：重心より上に当たれば上体が先に飛んで後ろ回り、下（脚）なら脚がすくわれて前へ回る。横ずれは縦の軸に回る。
	# 胴だけを回すと、関節でつながった手足の重さに吸われてほとんど回らないので、全身をひとかたまりとして回す
	# （各部位に「重心まわりの回転」の速さを足す）。先端ほど飛び出しを少し遅らせて、手足が引っぱられてしなるようにする。
	var torso := bodies.get("torso") as RigidBody3D
	var center := torso.global_transform * Vector3(0.0, 0.31, 0.0) if torso != null else point
	var height := clampf((point.y - center.y) / 0.45, -1.0, 1.0)
	var pitch_axis := Vector3.UP.cross(flat).normalized()
	var lateral := clampf(float(info.get("s", 0.0)), -1.0, 1.0)
	var spin := (
		pitch_axis * lerpf(GHOST_HIT_PITCH_SPIN_MIN, GHOST_HIT_PITCH_SPIN_MAX, power) * height
		+ Vector3.UP * (-GHOST_HIT_YAW_SPIN * lateral)
	)
	# ゲームの点と同じ重力で落とす（胴も。立て直しは縦のばねで点に寄せ、転倒は重さだけで床へ落ちる）。
	var gravity_scale := GHOST_HIT_GRAVITY / maxf(float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)), 0.1)
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body.freeze = false
		body.sleeping = false
		body.continuous_cd = true
		body.gravity_scale = gravity_scale
		var lag := float(GHOST_HIT_LAUNCH_LAG.get(str(key), 1.0))
		body.linear_velocity = launch * lag + spin.cross(body.global_position - center)
		body.angular_velocity = spin
	# 当たった部位：サメの進む向き（と、サメの軸から外へ少し）に、ほかより速く持っていく。
	var part_body := bodies.get(str(info.get("part", "torso"))) as RigidBody3D
	if part_body == null or not is_instance_valid(part_body):
		part_body = bodies.get("torso") as RigidBody3D
	if part_body != null:
		var radial: Vector3 = info.get("radial", Vector3.ZERO)
		var push := (direction.normalized() + radial * 0.35).normalized()
		var extra := lerpf(GHOST_HIT_CONTACT_EXTRA_MIN, GHOST_HIT_CONTACT_EXTRA_MAX, power) + (GHOST_HIT_PERFECT_EXTRA if perfect else 0.0)
		part_body.apply_impulse(push * part_body.mass * extra, point - part_body.global_position)


## 毎フレーム（update_from_state の生きている分岐から）：ヒットストップ → 脱力して飛ぶ →（立て直し）空中で姿勢を立てて着地 /
## （転倒）床を転がって起き上がる → 操作が戻ったらふだんの動きへ戻す。
func _update_ghost_hit_ragdoll(player_index: int, gs: QuizGameState) -> void:
	var state: Dictionary = _ghost_hit_ragdolls.get(player_index, {})
	if state.is_empty():
		return
	var is_p1 := player_index == 1
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	var rig: AnimationRig = _p1_rig if is_p1 else _p2_rig
	state.elapsed = float(state.elapsed) + get_process_delta_time()
	var phase := int(state.phase)
	if phase == GHOST_HIT_PHASE_HOLD:
		_hide_for_ghost_hit(parts, is_p1)
		if float(state.elapsed) >= float(state.hold):
			_release_ghost_hit_ragdoll(state)
		return
	var t := float(state.elapsed) - float(state.hold)
	var y := gs.player_y if is_p1 else gs.player2_y
	var vy := gs.player_vel_y if is_p1 else gs.player2_vel_y
	var off_stage := y < -0.05
	var on_ground := not off_stage and y <= 0.001 and vy <= 0.0
	if on_ground and float(state.landed_at) < 0.0 and t > 0.05:
		state.landed_at = t
	_update_ghost_hit_effects(player_index, state, parts, gs, t, on_ground)
	var landed_at := float(state.landed_at)
	var lock := float(state.lock)
	var tumble := bool(state.tumble)
	var ext: Vector2 = gs.p1_external_velocity if is_p1 else gs.p2_external_velocity
	_detect_ghost_hit_cancel(state, gs, is_p1, ext, y, landed_at)
	# 体の演出の終わり（release）から GHOST_HIT_RELEASE_FADE（切り上げは GHOST_HIT_CANCEL_FADE）でふだんの動きへ戻す。
	var release := float(state.release)
	if tumble and phase == GHOST_HIT_PHASE_ANIM and bool(state.cancel) and t < release:
		state.release = t
		state.release_fade = GHOST_HIT_CANCEL_FADE
		release = t
	var weight := 1.0 if t < release else 1.0 - smoothstep(release, release + float(state.release_fade), t)
	if t >= GHOST_HIT_MAX_SECONDS or (phase == GHOST_HIT_PHASE_ANIM and (off_stage or weight <= 0.0)):
		end_ghost_hit_ragdoll(player_index)
		return
	if phase == GHOST_HIT_PHASE_LIMP:
		_hide_for_ghost_hit(parts, is_p1)
		var driver := (state.ragdoll as Dictionary).get("driver") as ActiveRagdollDriver
		if driver != null and tumble and landed_at >= 0.0:
			driver.torso_pos_gain_scale = GHOST_HIT_GROUND_TETHER
		if off_stage:
			return  # 海へ落ちていく：脱力のまま（落水・脱落の演出へ渡る）
		if not rig.is_rigged or weight <= 0.0:
			end_ghost_hit_ragdoll(player_index)
			return
		var duration := -1.0
		if tumble:
			if landed_at >= 0.0:
				var getup_seconds := _ghost_hit_getup_seconds(rig)
				var settled := t >= landed_at + GHOST_HIT_GETUP_MIN_AFTER_LAND and (
					ext.length() < GHOST_HIT_GETUP_SLIDE_SPEED or t >= landed_at + GHOST_HIT_GETUP_MAX_SLIDE
				)
				if bool(state.cancel):
					# 寝ている間に動いた：起き上がりの途中の姿勢へすばやく移し、そこからふだんの動きへ。
					duration = GHOST_HIT_CANCEL_BLEND
					state.getup_at = t - GHOST_HIT_CANCEL_SKIP * getup_seconds
					state.release = t + GHOST_HIT_CANCEL_BLEND
					state.release_fade = GHOST_HIT_CANCEL_FADE
				elif settled:
					duration = GHOST_HIT_GETUP_BLEND
					state.getup_at = t
					state.release = t + GHOST_HIT_GETUP_DONE_AT * getup_seconds
		else:
			var time_to_land := 0.0 if landed_at >= 0.0 else _ghost_hit_time_to_land(y, vy)
			# 操作ロックが短い（0.25〜0.48 秒）ので、操作が戻るまでに空中の姿勢へ混ぜ終えるよう、脱力を短くする。
			var limp_end := clampf(lock - GHOST_HIT_BLEND_MIN, GHOST_HIT_RECOVER_LIMP_MIN, GHOST_HIT_RECOVER_LIMP)
			if (
				landed_at >= 0.0
				or t >= limp_end
				or time_to_land <= GHOST_HIT_FEET_DOWN_BEFORE_LAND + GHOST_HIT_BLEND_MIN
			):
				var by_land := time_to_land - GHOST_HIT_FEET_DOWN_BEFORE_LAND
				duration = clampf(minf(by_land, lock - t), GHOST_HIT_BLEND_MIN, GHOST_HIT_BLEND_MAX)
		if duration < 0.0:
			return
		if tumble:
			# 寝ている向き（頭の向き）に起き上がりの姿勢を合わせ、起き上がりながら前へ向き直る。
			_apply_ghost_hit_pose(state, parts, rig, t, 1.0)
			state.getup_yaw = _ghost_hit_getup_yaw(state, parts)
		_apply_ghost_hit_pose(state, parts, rig, t, 1.0)
		_begin_ghost_hit_blend(state, parts, t, duration)
		phase = GHOST_HIT_PHASE_BLEND
	if phase == GHOST_HIT_PHASE_BLEND and off_stage:
		# 起き上がりの途中で床の端から落ちた：物理の脱力に戻して落とす。
		_resume_ghost_hit_limp(state, gs, is_p1)
		return
	if phase == GHOST_HIT_PHASE_BLEND:
		_hide_for_ghost_hit(parts, is_p1)
		_apply_ghost_hit_pose(state, parts, rig, t, 1.0)
		var blend: Dictionary = state.blend
		var u := clampf((t - float(blend.start)) / maxf(float(blend.duration), 0.001), 0.0, 1.0)
		_pose_ghost_hit_blend(state, parts, u)
		if u >= 1.0:
			# 物理の体がアニメの姿勢にそろった：アニメの体へ入れ替える（同じ姿勢なので見た目は変わらない）。
			_teardown_ragdoll(state.ragdoll)
			state.ragdoll = {}
			state.phase = GHOST_HIT_PHASE_ANIM
			_set_rig_scenes_visible(is_p1, true)
			_set_parts_visible(parts, true)
			_set_hat_visible(is_p1, true)
		return
	_apply_ghost_hit_pose(state, parts, rig, t, weight)


## 起き上がりの切り上げ：操作が戻ったあと、着地してから自分で動いた（ゲームの点の動きから吹き飛ばしの速さを除いた分が
## GHOST_HIT_CANCEL_SPEED より速い）・跳んだら state.cancel を立てる。前後は床に対する位置（ベルトの流れを含まない）で測る。
func _detect_ghost_hit_cancel(state: Dictionary, gs: QuizGameState, is_p1: bool, ext: Vector2, y: float, landed_at: float) -> void:
	var xz := Vector2(gs.player_x if is_p1 else gs.player2_x, gs.player_local_z if is_p1 else gs.player2_local_z)
	var dt := get_process_delta_time()
	var previous: Variant = state.get("prev_xz")
	state["prev_xz"] = xz
	if bool(state.cancel) or landed_at < 0.0 or previous == null or dt <= 0.0:
		return
	var locked := (gs.p1_external_control_lock if is_p1 else gs.p2_external_control_lock) > 0.0
	if locked:
		return
	var own := ((xz - (previous as Vector2)) / dt - ext).length()
	if own > GHOST_HIT_CANCEL_SPEED or y > 0.05:
		state.cancel = true


## 被弾した人の着地を待つ（体の演出が先に終わっていても、吹き飛ばされたあとの最初の着地で音と砂ぼこりを出す）。
func _update_ghost_hit_landing(player_index: int, gs: QuizGameState) -> void:
	var pending: Dictionary = _ghost_hit_landing.get(player_index, {})
	if pending.is_empty():
		return
	pending.t = float(pending.t) + get_process_delta_time()
	var is_p1 := player_index == 1
	var alive := gs.p1_alive if is_p1 else gs.p2_alive
	var y := gs.player_y if is_p1 else gs.player2_y
	var vy := gs.player_vel_y if is_p1 else gs.player2_vel_y
	if not alive or y < -0.05 or float(pending.t) > GHOST_HIT_LANDING_TIMEOUT:
		_ghost_hit_landing.erase(player_index)
		return
	if y > 0.05:
		pending.airborne = true
		return
	if bool(pending.airborne) and y <= 0.001 and vy <= 0.0:
		_ghost_hit_landing.erase(player_index)
		_on_ghost_hit_landed(player_index, pending, _ghost_hit_ragdolls.get(player_index, {}), p1_parts if is_p1 else p2_parts, gs)


## 被弾の体が床に着いた（段階 6）：音と砂ぼこり。転倒は「ドサッ」と転がりの音、立て直しは足の着地
## （ふだんのジャンプの着地音に軽いドサッを重ねる。受け身の前転は、体の演出が続いていれば転がりの音を小さく高く足す）。
## 両方の画面の PlayerController がそれぞれ鳴らす（ゲームの jump_land は、被弾の間は game_world が鳴らさない）。
func _on_ghost_hit_landed(player_index: int, pending: Dictionary, state: Dictionary, parts: Dictionary, gs: QuizGameState) -> void:
	var ext: Vector2 = gs.p1_external_velocity if player_index == 1 else gs.p2_external_velocity
	var speed := ext.length()
	var direction := ext / speed if speed > 0.01 else Vector2.ZERO
	var strength := clampf(speed / 9.0, 0.35, 1.4)
	var landed_at := float(state.get("landed_at", -1.0))
	if bool(pending.get("tumble", false)):
		AudioManager.play_sfx(&"ghost_body_land", lerpf(-3.0, 1.0, clampf(speed / 12.0, 0.0, 1.0)))
		if landed_at >= 0.0:
			state.tumble_sfx_at = landed_at + GHOST_HIT_TUMBLE_SFX_DELAY
			state["tumble_sfx_db"] = lerpf(-4.0, 0.0, clampf(speed / 10.0, 0.0, 1.0))
			state["tumble_sfx_pitch"] = 1.0
	else:
		AudioManager.play_sfx(&"jump_land")
		AudioManager.play_sfx(&"ghost_body_land", -9.0, 1.2)
		strength *= 0.65
		if bool(pending.get("roll", false)) and landed_at >= 0.0:
			state.tumble_sfx_at = landed_at + GHOST_HIT_ROLL_SFX_DELAY
			state["tumble_sfx_db"] = GHOST_HIT_ROLL_SFX_DB
			state["tumble_sfx_pitch"] = GHOST_HIT_ROLL_SFX_PITCH
	_ensure_ghost_hit_dust().burst(_ghost_hit_floor_point(state, parts), direction, strength)


## 被弾の着地のあとの音と砂ぼこり：遅らせた転がりの音、転倒で床を滑っている間の跡。
func _update_ghost_hit_effects(
	player_index: int, state: Dictionary, parts: Dictionary, gs: QuizGameState, t: float, on_ground: bool
) -> void:
	if float(state.landed_at) < 0.0:
		return
	var sfx_at := float(state.get("tumble_sfx_at", -1.0))
	if sfx_at >= 0.0 and t >= sfx_at:
		state.tumble_sfx_at = -1.0
		AudioManager.play_sfx(&"ghost_body_tumble", float(state.get("tumble_sfx_db", 0.0)), float(state.get("tumble_sfx_pitch", 1.0)))
	if not bool(state.tumble) or not on_ground or float(state.getup_at) >= 0.0 or t < float(state.get("trail_at", 0.0)):
		return
	var ext: Vector2 = gs.p1_external_velocity if player_index == 1 else gs.p2_external_velocity
	var speed := ext.length()
	if speed < GHOST_HIT_TRAIL_MIN_SPEED:
		return
	state.trail_at = t + GHOST_HIT_TRAIL_INTERVAL
	_ensure_ghost_hit_dust().trail(_ghost_hit_floor_point(state, parts), ext / speed, clampf(speed / 10.0, 0.3, 1.2))


## 被弾の体の下の床の点（ワールド）。物理の体があれば胴、なければアニメの体の骨盤。
func _ghost_hit_floor_point(state: Dictionary, parts: Dictionary) -> Vector3:
	var point := Vector3.ZERO
	var bodies: Dictionary = ((state.get("ragdoll", {}) as Dictionary).get("rag", {}) as Dictionary).get("bodies", {})
	var torso := bodies.get("torso") as RigidBody3D
	var pelvis := parts.get("pelvis") as Node3D
	if torso != null and is_instance_valid(torso):
		point = torso.global_position
	elif pelvis != null and pelvis.is_inside_tree():
		point = pelvis.global_position
	point.y = StageConstants.FLOOR_TOP_Y
	return point


func _ensure_ghost_hit_dust() -> Node3D:
	if _ghost_hit_dust == null or not is_instance_valid(_ghost_hit_dust):
		_ghost_hit_dust = GhostHitDustScript.new()
		_ghost_hit_dust.name = "GhostHitDust"
		add_child(_ghost_hit_dust)
	return _ghost_hit_dust


## 被弾の演出（ヒットストップ〜ふだんの体へ戻すまで）か、そのあとの着地待ちの途中か。game_world はこの間、ふだんのジャンプの着地音を
## 鳴らさない（着地の音はここで鳴らす）。
func is_ghost_hit_active(player_index: int) -> bool:
	return _ghost_hit_ragdolls.has(player_index) or _ghost_hit_landing.has(player_index)


## 被弾の砂ぼこり（テスト用。まだ出ていなければ null）。
func get_ghost_hit_dust() -> Node3D:
	return _ghost_hit_dust


## 混ぜている途中の体を、物理の脱力へ戻す（ゲームの点の速さで動き出す）。
func _resume_ghost_hit_limp(state: Dictionary, gs: QuizGameState, is_p1: bool) -> void:
	var ragdoll: Dictionary = state.ragdoll
	var ext: Vector2 = gs.p1_external_velocity if is_p1 else gs.p2_external_velocity
	var velocity := Vector3(ext.x, gs.player_vel_y if is_p1 else gs.player2_vel_y, ext.y)
	for body: RigidBody3D in _ghost_hit_bodies(ragdoll):
		body.freeze = false
		body.sleeping = false
		body.linear_velocity = velocity
	var driver := ragdoll.get("driver") as ActiveRagdollDriver
	if driver != null:
		driver.enabled = true
		driver.limb_gain_scale = 0.0
		driver.torso_rot_gain_scale = 0.0
		driver.torso_pos_gain_scale = GHOST_HIT_FLIGHT_TETHER
	state.phase = GHOST_HIT_PHASE_LIMP
	state.blend = {}


## 立て直しの着地で向く向き（ゲームの向きからの回転、rad）。Jump_Land は飛ばされてきた側（サメ）を向いて後ろへ滑り、
## 受け身の転がりは滑る向きへ前転する。
func _ghost_hit_landing_yaw(info: Dictionary, parts: Dictionary, roll: bool) -> float:
	var launch: Vector3 = info.get("launch_velocity", Vector3.ZERO)
	var desired := Vector3(launch.x, 0.0, launch.z) * (1.0 if roll else -1.0)
	var pelvis := parts.get("pelvis") as Node3D
	if desired.length_squared() < 0.0001 or pelvis == null or pelvis.get_parent() == null:
		return 0.0
	var root := pelvis.get_parent() as Node3D
	var front := root.global_basis.z if root != null else Vector3.BACK
	front.y = 0.0
	if front.length_squared() < 0.0001:
		return 0.0
	return _signed_yaw(front.normalized(), desired.normalized())


## 水平の向き a から b への、上向きの軸まわりの回転（rad）。
static func _signed_yaw(a: Vector3, b: Vector3) -> float:
	return atan2(a.cross(b).y, a.dot(b))


## 起き上がりの寝た姿勢を、ラグドールが寝ている向き（骨盤から頭への向き）に合わせる回転。
func _ghost_hit_getup_yaw(state: Dictionary, parts: Dictionary) -> float:
	var bodies: Dictionary = ((state.ragdoll as Dictionary).get("rag", {}) as Dictionary).get("bodies", {})
	var torso := bodies.get("torso") as RigidBody3D
	var pelvis := parts.get("pelvis") as Node3D
	if torso == null or pelvis == null:
		return 0.0
	var lying := torso.global_basis.y
	var target := pelvis.global_basis.y
	lying.y = 0.0
	target.y = 0.0
	if lying.length_squared() < 0.09 or target.length_squared() < 0.09:
		return 0.0
	return _signed_yaw(target.normalized(), lying.normalized())


func _ghost_hit_getup_seconds(rig: AnimationRig) -> float:
	var length := rig.get_ual_clip_length(GHOST_HIT_GETUP_CLIP, AnimationRig.SLOT_UAL2) if rig != null else 0.0
	return (length if length > 0.0 else 1.53) / GHOST_HIT_GETUP_SPEED


func _ghost_hit_time_to_land(y: float, vy: float) -> float:
	return (vy + sqrt(maxf(0.0, vy * vy + 2.0 * GHOST_HIT_GRAVITY * maxf(y, 0.0)))) / GHOST_HIT_GRAVITY


## 被弾のアニメの姿勢を部品に重ねる（weight で、ふだんの動きの姿勢と混ぜる）。立て直しは Jump_Loop → 着地（Jump_Land か Roll）、
## 転倒は LayToIdle。向き（yaw）も weight と一緒に戻す。ラグドールの間は、これが物理の体を混ぜる先の姿勢になる。
func _apply_ghost_hit_pose(state: Dictionary, parts: Dictionary, rig: AnimationRig, t: float, weight: float) -> void:
	var pelvis := parts.get("pelvis") as Node3D
	if rig == null or not rig.is_rigged or pelvis == null or weight <= 0.0:
		return
	var base := _ghost_hit_capture_pose(parts)
	_ghost_hit_pose_restore.append_array(base)
	var mixed: Array[Dictionary] = []
	for layer: Dictionary in _ghost_hit_clip_layers(state, rig, t):
		if not rig.seek_ual_clip(str(layer.clip), float(layer.ratio), int(layer.slot)):
			continue
		_apply_skeleton_pose(parts, rig.active_skeleton, rig.active_bone_indices, rig.mirror_x)
		var pose := _ghost_hit_capture_pose(parts)
		if mixed.is_empty():
			mixed = pose
			continue
		var w := float(layer.weight)
		for i in range(mini(mixed.size(), pose.size())):
			mixed[i].transform = (mixed[i].transform as Transform3D).interpolate_with(pose[i].transform, w)
	for i in range(base.size()):
		var node := base[i].node as Node3D
		var target: Transform3D = mixed[i].transform if i < mixed.size() else base[i].transform
		node.transform = (base[i].transform as Transform3D).interpolate_with(target, weight if not mixed.is_empty() else 0.0)
	var yaw := (float(state.getup_yaw) * _ghost_hit_getup_turn(state, rig, t) if bool(state.tumble) else float(state.yaw)) * weight
	if mixed.is_empty():
		yaw = 0.0
	yaw += ghost_hit_facing_yaw
	if absf(yaw) > 0.0001:
		pelvis.global_basis = Basis(Vector3.UP, yaw) * pelvis.global_basis


## 起き上がりの間、寝た向きから前へ向き直る残り（1 = 寝た向きのまま、0 = 前）。
func _ghost_hit_getup_turn(state: Dictionary, rig: AnimationRig, t: float) -> float:
	var getup_at := float(state.getup_at)
	if getup_at < 0.0:
		return 1.0
	var progress := (t - getup_at) / maxf(_ghost_hit_getup_seconds(rig), 0.01)
	return 1.0 - smoothstep(GHOST_HIT_GETUP_TURN_FROM, GHOST_HIT_GETUP_TURN_TO, progress)


## 今の時刻に重ねるクリップ（先頭は全部、2 つ目からは weight で混ぜる）。
func _ghost_hit_clip_layers(state: Dictionary, rig: AnimationRig, t: float) -> Array[Dictionary]:
	var layers: Array[Dictionary] = []
	if bool(state.tumble):
		var getup_at := float(state.getup_at)
		var progress := 0.0 if getup_at < 0.0 else (t - getup_at) / maxf(_ghost_hit_getup_seconds(rig), 0.01)
		layers.append({"clip": GHOST_HIT_GETUP_CLIP, "slot": AnimationRig.SLOT_UAL2, "ratio": clampf(progress, 0.0, 1.0), "weight": 1.0})
		return layers
	var air_length := maxf(rig.get_ual_clip_length(AnimationRig.UAL_JUMP_AIR), 0.1)
	layers.append({"clip": AnimationRig.UAL_JUMP_AIR, "slot": AnimationRig.SLOT_UAL, "ratio": fposmod(t / air_length, 1.0), "weight": 1.0})
	var landed_at := float(state.landed_at)
	if landed_at < 0.0:
		return layers
	var since := t - landed_at
	var cross := smoothstep(0.0, GHOST_HIT_LAND_CROSSFADE, since)
	if bool(state.roll):
		layers.append({"clip": "Roll", "slot": AnimationRig.SLOT_UAL, "ratio": clampf(since / GHOST_HIT_ROLL_SECONDS, 0.0, 1.0), "weight": cross})
	else:
		var land_length := maxf(rig.get_ual_clip_length(AnimationRig.UAL_JUMP_LAND), 0.1)
		layers.append({"clip": AnimationRig.UAL_JUMP_LAND, "slot": AnimationRig.SLOT_UAL, "ratio": clampf(since * GHOST_HIT_LAND_SPEED / land_length, 0.0, 1.0), "weight": cross})
	return layers


func _ghost_hit_capture_pose(parts: Dictionary) -> Array[Dictionary]:
	var pose: Array[Dictionary] = []
	for value: Variant in parts.values():
		if value is Node3D and is_instance_valid(value):
			pose.append({"node": value, "transform": (value as Node3D).transform})
	return pose


func _restore_ghost_hit_pose() -> void:
	for i in range(_ghost_hit_pose_restore.size() - 1, -1, -1):
		var saved: Dictionary = _ghost_hit_pose_restore[i]
		var node: Variant = saved.get("node")
		if is_instance_valid(node):
			(node as Node3D).transform = saved.transform
	_ghost_hit_pose_restore.clear()


## 物理の体をアニメの姿勢へ混ぜ始める：体を止めて（キネマ）、今の姿勢を覚える。胴の回り方は、回っている向きのまま回り切る道を選ぶ。
func _begin_ghost_hit_blend(state: Dictionary, parts: Dictionary, t: float, duration: float) -> void:
	var ragdoll: Dictionary = state.ragdoll
	var bodies: Dictionary = (ragdoll.get("rag", {}) as Dictionary).get("bodies", {})
	var pivots: Dictionary = state.get("pivots", {})
	var torso := bodies.get("torso") as RigidBody3D
	var pelvis := parts.get("pelvis") as Node3D
	var driver := ragdoll.get("driver") as ActiveRagdollDriver
	if driver != null:
		driver.enabled = false
	var target := pelvis.global_transform
	var torso_xf := torso.global_transform if torso != null else target
	var spin := torso.angular_velocity if torso != null else Vector3.ZERO
	var delta := (target.basis.get_rotation_quaternion() * torso_xf.basis.get_rotation_quaternion().inverse()).normalized()
	if delta.w < 0.0:
		delta = -delta
	var angle := 2.0 * acos(clampf(delta.w, -1.0, 1.0))
	var axis := Vector3(delta.x, delta.y, delta.z)
	axis = axis.normalized() if axis.length_squared() > 0.0000001 else Vector3.UP
	var along := spin.dot(axis)
	if not bool(state.tumble) and along < 0.0 and TAU - angle <= GHOST_HIT_LONG_TURN_MAX:
		axis = -axis
		angle = TAU - angle
		along = -along
	var locals := {}
	for spec: Dictionary in RagdollBuilderScript.LIMB_SPECS:
		var body := bodies.get(spec.key) as RigidBody3D
		var parent := bodies.get(spec.parent) as RigidBody3D
		if body == null or parent == null:
			continue
		var pivot: Vector3 = pivots.get(spec.key, Vector3.ZERO)
		locals[spec.key] = {
			"q": (parent.global_basis.get_rotation_quaternion().inverse() * body.global_basis.get_rotation_quaternion()).normalized(),
			"pip": parent.global_transform.affine_inverse() * (body.global_transform * pivot),
		}
	for body: RigidBody3D in _ghost_hit_bodies(ragdoll):
		body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		body.freeze = true
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
	state.phase = GHOST_HIT_PHASE_BLEND
	state.blend = {
		"start": t,
		"duration": duration,
		"offset": torso_xf.origin - target.origin,
		"axis": axis,
		"angle": angle,
		# 始めの回る速さを、物理で回っていた速さにそろえる（エルミート曲線の始めの傾き）。
		"lead": clampf(along * duration / maxf(angle, 0.05), 0.0, 3.0),
		"locals": locals,
	}


## 物理の体を u（0〜1）だけアニメの姿勢へ寄せて置く。胴は覚えた道で回し、手足は親の体からの回転と関節の位置を混ぜて、
## 関節でつながったまま動かす（u = 1 でアニメの部品とぴったり重なる）。
func _pose_ghost_hit_blend(state: Dictionary, parts: Dictionary, u: float) -> void:
	var blend: Dictionary = state.blend
	var bodies: Dictionary = ((state.ragdoll as Dictionary).get("rag", {}) as Dictionary).get("bodies", {})
	var pivots: Dictionary = state.get("pivots", {})
	var pelvis := parts.get("pelvis") as Node3D
	if blend.is_empty() or pelvis == null:
		return
	var target := pelvis.global_transform
	var s := smoothstep(0.0, 1.0, u)
	var p := u * u * (3.0 - 2.0 * u) + float(blend.lead) * u * (1.0 - u) * (1.0 - u)
	var turn := Quaternion(blend.axis as Vector3, float(blend.angle) * (p - 1.0))
	var placed := {
		"torso": Transform3D(
			Basis((turn * target.basis.get_rotation_quaternion()).normalized()),
			target.origin + (blend.offset as Vector3) * (1.0 - s)
		),
	}
	var targets := {"torso": target}
	var torso := bodies.get("torso") as RigidBody3D
	if torso != null:
		torso.global_transform = placed.torso
	for spec: Dictionary in RagdollBuilderScript.LIMB_SPECS:
		var key := str(spec.key)
		var body := bodies.get(key) as RigidBody3D
		var mesh := parts.get(spec.mesh) as Node3D
		var start: Dictionary = (blend.locals as Dictionary).get(key, {})
		if body == null or mesh == null or start.is_empty() or not placed.has(spec.parent):
			continue
		var parent_xf: Transform3D = placed[spec.parent]
		var parent_target: Transform3D = targets[spec.parent]
		var child_target := mesh.global_transform
		targets[key] = child_target
		var pivot: Vector3 = pivots.get(key, Vector3.ZERO)
		var local_target := (parent_target.basis.get_rotation_quaternion().inverse() * child_target.basis.get_rotation_quaternion()).normalized()
		var pip_target := parent_target.affine_inverse() * (child_target * pivot)
		var local := (start.q as Quaternion).slerp(local_target, s)
		var basis := Basis((parent_xf.basis.get_rotation_quaternion() * local).normalized())
		var xf := Transform3D(basis, parent_xf * (start.pip as Vector3).lerp(pip_target, s) - basis * pivot)
		placed[key] = xf
		body.global_transform = xf


## 壁に激突したラグドールの頭へ帽子を付け替える。表示用の体は隠れるので、
## 付け根に残すと帽子だけ消えてしまう。外すときは _teardown_ragdoll が元へ戻す。
func _attach_ragdoll_hat(ragdoll: Dictionary, is_p1: bool) -> void:
	if ragdoll.has("hat_restore"):
		return
	var hat: Node3D = _p1_hat_node if is_p1 else _p2_hat_node
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var head_body := bodies.get("head") as RigidBody3D
	if hat == null or not is_instance_valid(hat) or head_body == null or not is_instance_valid(head_body):
		return
	# 爆散で帽子のメッシュも破片になって隠れるので、戻すときの表示を覚えておく。
	var mesh_visible := {}
	for mesh: MeshInstance3D in HatFactory.get_hat_meshes(hat):
		mesh_visible[mesh] = mesh.visible
	ragdoll["hat_restore"] = {
		"hat": hat,
		"parent": hat.get_parent(),
		"transform": hat.transform,
		"mesh_visible": mesh_visible,
	}
	hat.reparent(head_body, true)
	hat.visible = true


## 帽子を元の付け根へ戻す。帽子そのものを見せるかは呼び出し側が決める。
func _restore_ragdoll_hat(ragdoll: Dictionary) -> void:
	var restore: Dictionary = ragdoll.get("hat_restore", {})
	ragdoll.erase("hat_restore")
	var hat_ref: Variant = restore.get("hat")
	if not is_instance_valid(hat_ref):
		return
	var hat := hat_ref as Node3D
	var original_parent: Variant = restore.get("parent")
	if is_instance_valid(original_parent):
		hat.reparent(original_parent as Node, false)
		hat.transform = restore.get("transform", Transform3D.IDENTITY)
	var mesh_visible: Dictionary = restore.get("mesh_visible", {})
	for mesh: Variant in mesh_visible:
		if is_instance_valid(mesh):
			(mesh as MeshInstance3D).visible = bool(mesh_visible[mesh])


## ラグドールツリーを破棄する(別親に置いているため明示的に解放)。
func _teardown_ragdoll(ragdoll: Dictionary) -> void:
	_restore_ragdoll_hat(ragdoll)
	if ragdoll.has("container"):
		var c = ragdoll["container"]
		if is_instance_valid(c):
			c.queue_free()


## Creates the short-lived arrival ragdoll at the helicopter release transform.
## The real player stays at its authoritative gameplay transform, but is hidden
## until complete_intro_drops() restores it.
func prepare_intro_arrival(player_count: int) -> void:
	_intro_extracted = false
	_intro_revealed = false
	_intro_idles.clear()
	_intro_pending_players.clear()
	var count := clampi(player_count, 1, 2)
	for player_index: int in range(1, count + 1):
		_intro_pending_players[player_index] = true
		var is_p1 := player_index == 1
		var parts: Dictionary = p1_parts if is_p1 else p2_parts
		_set_parts_visible(parts, false)
		_set_hat_visible(is_p1, false)
		_set_rig_scenes_visible(is_p1, false)


## Builds the actual drop ragdoll inside the aircraft in a compact crouch.  Every
## body and joint is held in aircraft-local space until begin_intro_drop() releases
## this same instance, so the passenger never swaps to a separate prop.
func begin_intro_cabin_wait(player_index: int, cabin_transform: Transform3D) -> bool:
	if player_index not in [1, 2] or _intro_ragdolls.has(player_index):
		return false
	var is_p1 := player_index == 1
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	var root: Node3D = self if is_p1 else p2_container
	var pelvis := parts.get("pelvis") as Node3D
	if root == null or pelvis == null or not is_instance_valid(root) or not is_instance_valid(pelvis):
		return false

	var original_root_transform := root.global_transform
	var original_pose := _capture_intro_pose(parts)
	_apply_intro_cabin_crouch_pose(parts)
	var pelvis_from_root := root.global_transform.affine_inverse() * pelvis.global_transform
	root.global_transform = cabin_transform * pelvis_from_root.affine_inverse()
	var ragdoll := _setup_ragdoll(parts, is_p1)
	root.global_transform = original_root_transform
	_restore_intro_pose(parts, original_pose)
	if ragdoll.is_empty():
		return false

	_disable_intro_driver(ragdoll)
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var joints: Dictionary = rag.get("joints", {})
	_arrange_intro_cabin_head(rag, cabin_transform)
	var body_local_transforms := {}
	var joint_local_transforms := {}
	var collision_layers := {}
	var collision_masks := {}
	for key: Variant in bodies:
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body_local_transforms[key] = cabin_transform.affine_inverse() * body.global_transform
		collision_layers[key] = body.collision_layer
		collision_masks[key] = body.collision_mask
		body.freeze = true
		body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		body.gravity_scale = 0.0
		body.collision_layer = 0
		body.collision_mask = 0
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
	for key: Variant in joints:
		var joint := joints[key] as Joint3D
		if joint != null and is_instance_valid(joint):
			joint_local_transforms[key] = cabin_transform.affine_inverse() * joint.global_transform

	_attach_intro_hat(player_index, ragdoll, is_p1)
	_set_parts_visible(parts, false)
	_set_rig_scenes_visible(is_p1, false)
	_intro_pending_players.erase(player_index)
	ragdoll["cabin_wait"] = {
		"active": true,
		"body_local_transforms": body_local_transforms,
		"joint_local_transforms": joint_local_transforms,
		"collision_layers": collision_layers,
		"collision_masks": collision_masks,
		"last_transform": cabin_transform,
	}
	_intro_ragdolls[player_index] = ragdoll
	return true


func _arrange_intro_cabin_head(rag: Dictionary, cabin_transform: Transform3D) -> void:
	# From below, an upright crouch collapses into the underside of the torso. Pull
	# the real simulated parts toward the hatch by a small, keyed depth so the head,
	# folded arms and knees read as one crouched passenger. Nothing here is a prop:
	# these same bodies and joints are unfrozen at the authored release beat.
	var bodies: Dictionary = rag.get("bodies", {})
	var joints: Dictionary = rag.get("joints", {})
	for body_key: Variant in bodies:
		if str(body_key) == "anchor":
			continue
		var body := bodies[body_key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		var local_transform := cabin_transform.affine_inverse() * body.global_transform
		var key := str(body_key)
		local_transform.origin.y = (
			0.35 if key == "torso"
			else -0.10 if key == "head" or key.ends_with("hand") or key.ends_with("foot")
			else -0.05
		)
		body.global_transform = cabin_transform * local_transform
	for joint_key: Variant in joints:
		var joint := joints[joint_key] as Joint3D
		if joint == null or not is_instance_valid(joint):
			continue
		var local_transform := cabin_transform.affine_inverse() * joint.global_transform
		local_transform.origin.y = -0.02
		joint.global_transform = cabin_transform * local_transform
	var head := bodies.get("head") as RigidBody3D
	if head != null and is_instance_valid(head):
		var head_transform := head.global_transform
		# Let the crouched passenger peek down through the opening. The head remains
		# attached to the same neck joint and is only 12 cm past the exterior skin.
		head_transform.origin = cabin_transform * Vector3(0.0, -0.22, 0.0)
		head.global_transform = head_transform
		_add_intro_cabin_face(head, cabin_transform)
	var neck_joint := joints.get("head") as Joint3D
	if neck_joint != null and is_instance_valid(neck_joint):
		var neck_transform := neck_joint.global_transform
		neck_transform.origin = cabin_transform * Vector3(0.0, -0.05, 0.04)
		neck_joint.global_transform = neck_transform


func _add_intro_cabin_face(head: RigidBody3D, cabin_transform: Transform3D) -> void:
	if head.get_node_or_null("CabinFaceDetails") != null:
		return
	var face := Node3D.new()
	face.name = "CabinFaceDetails"
	head.add_child(face)
	face.global_transform = Transform3D(
		cabin_transform.basis.orthonormalized(),
		head.global_position - cabin_transform.basis.y.normalized() * 0.225
	)
	var face_material := StandardMaterial3D.new()
	face_material.albedo_color = Color(0.025, 0.045, 0.075)
	face_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for eye_x: float in [-0.075, 0.075]:
		var eye := MeshInstance3D.new()
		var eye_mesh := BoxMesh.new()
		eye_mesh.size = Vector3(0.055, 0.018, 0.055)
		eye.mesh = eye_mesh
		eye.material_override = face_material
		eye.position = Vector3(eye_x, 0.0, 0.045)
		face.add_child(eye)
	var mouth := MeshInstance3D.new()
	var mouth_mesh := BoxMesh.new()
	mouth_mesh.size = Vector3(0.12, 0.018, 0.026)
	mouth.mesh = mouth_mesh
	mouth.material_override = face_material
	mouth.position = Vector3(0.0, 0.0, -0.055)
	face.add_child(mouth)


func update_intro_cabin_wait(player_index: int, cabin_transform: Transform3D) -> bool:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	var cabin_wait: Dictionary = ragdoll.get("cabin_wait", {})
	if ragdoll.is_empty() or not bool(cabin_wait.get("active", false)):
		return false
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var joints: Dictionary = rag.get("joints", {})
	var body_local_transforms: Dictionary = cabin_wait.get("body_local_transforms", {})
	for key: Variant in body_local_transforms:
		var body := bodies.get(key) as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body.global_transform = cabin_transform * body_local_transforms[key]
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
	var joint_local_transforms: Dictionary = cabin_wait.get("joint_local_transforms", {})
	for key: Variant in joint_local_transforms:
		var joint := joints.get(key) as Joint3D
		if joint != null and is_instance_valid(joint):
			joint.global_transform = cabin_transform * joint_local_transforms[key]
	cabin_wait["last_transform"] = cabin_transform
	ragdoll["cabin_wait"] = cabin_wait
	_intro_ragdolls[player_index] = ragdoll
	return true


func begin_intro_drop(
	player_index: int,
	release_transform: Transform3D,
	inherited_velocity: Vector3 = Vector3.ZERO
) -> bool:
	if player_index not in [1, 2]:
		return false
	if _intro_ragdolls.has(player_index):
		return _release_intro_cabin_wait(player_index, inherited_velocity)
	var is_p1 := player_index == 1
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	var root: Node3D = self if is_p1 else p2_container
	var pelvis := parts.get("pelvis") as Node3D
	if root == null or pelvis == null or not is_instance_valid(root) or not is_instance_valid(pelvis):
		return false

	# Build at the release point without changing the authoritative runner transform.
	var original_root_transform := root.global_transform
	var pelvis_from_root := root.global_transform.affine_inverse() * pelvis.global_transform
	root.global_transform = release_transform * pelvis_from_root.affine_inverse()
	var ragdoll := _setup_ragdoll(parts, is_p1)
	root.global_transform = original_root_transform
	if ragdoll.is_empty():
		return false

	_configure_intro_drop_ragdoll(ragdoll, inherited_velocity)
	_attach_intro_hat(player_index, ragdoll, is_p1)

	_set_parts_visible(parts, false)
	_set_rig_scenes_visible(is_p1, false)
	_intro_pending_players.erase(player_index)
	ragdoll["drop"] = {
		"was_airborne": false,
		"floor_contacted": false,
		"settled": false,
		"settle_hold": 0.0,
		"peak_downward_speed": 0.0,
	}
	_intro_ragdolls[player_index] = ragdoll
	return true


func _release_intro_cabin_wait(player_index: int, inherited_velocity: Vector3) -> bool:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	var cabin_wait: Dictionary = ragdoll.get("cabin_wait", {})
	if ragdoll.is_empty() or not bool(cabin_wait.get("active", false)):
		return false
	cabin_wait["active"] = false
	ragdoll["cabin_wait"] = cabin_wait
	_configure_intro_drop_ragdoll(ragdoll, inherited_velocity, cabin_wait)
	ragdoll["drop"] = {
		"was_airborne": false,
		"floor_contacted": false,
		"settled": false,
		"settle_hold": 0.0,
		"peak_downward_speed": 0.0,
	}
	_intro_ragdolls[player_index] = ragdoll
	return true


func _configure_intro_drop_ragdoll(
	ragdoll: Dictionary,
	inherited_velocity: Vector3,
	cabin_wait: Dictionary = {}
) -> void:
	_go_limp(ragdoll)
	_disable_intro_driver(ragdoll)
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var collision_layers: Dictionary = cabin_wait.get("collision_layers", {})
	var collision_masks: Dictionary = cabin_wait.get("collision_masks", {})
	var intro_anchor := bodies.get("anchor") as RigidBody3D
	if intro_anchor != null and is_instance_valid(intro_anchor):
		intro_anchor.freeze = true
		intro_anchor.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var intro_physics_material := PhysicsMaterial.new()
	intro_physics_material.friction = INTRO_DROP_FRICTION
	intro_physics_material.bounce = INTRO_DROP_RESTITUTION
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body.freeze = false
		body.sleeping = false
		body.gravity_scale = 1.0
		body.collision_layer = int(collision_layers.get(key, 2))
		body.collision_mask = int(collision_masks.get(key, 1))
		body.continuous_cd = true
		body.contact_monitor = true
		body.max_contacts_reported = 8
		body.physics_material_override = intro_physics_material
		body.linear_damp = INTRO_DROP_LINEAR_DAMP
		body.angular_damp = INTRO_DROP_ANGULAR_DAMP
		# Same world velocity on every body: the ragdoll was at rest in the aircraft.
		body.linear_velocity = inherited_velocity
		body.angular_velocity = Vector3.ZERO


func _disable_intro_driver(ragdoll: Dictionary) -> void:
	var intro_driver: ActiveRagdollDriver = ragdoll.get("driver") as ActiveRagdollDriver
	if intro_driver != null and is_instance_valid(intro_driver):
		intro_driver.enabled = false
		intro_driver.set_physics_process(false)


func _attach_intro_hat(player_index: int, ragdoll: Dictionary, is_p1: bool) -> void:
	if _intro_hat_restore.has(player_index):
		return
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var hat: Node3D = _p1_hat_node if is_p1 else _p2_hat_node
	var head_body := bodies.get("head") as RigidBody3D
	if hat == null or not is_instance_valid(hat) or head_body == null:
		return
	_intro_hat_restore[player_index] = {
		"hat": hat,
		"parent": hat.get_parent(),
		"transform": hat.transform,
		"visible": hat.visible,
	}
	hat.reparent(head_body, true)
	hat.visible = true


func _capture_intro_pose(parts: Dictionary) -> Dictionary:
	var pose := {}
	for key: String in INTRO_CABIN_POSE_KEYS:
		var node := parts.get(key) as Node3D
		if node != null and is_instance_valid(node):
			pose[key] = node.transform
	return pose


func _restore_intro_pose(parts: Dictionary, pose: Dictionary) -> void:
	for key: Variant in pose:
		var node := parts.get(key) as Node3D
		if node != null and is_instance_valid(node):
			node.transform = pose[key]


func _apply_intro_cabin_sit_pose(parts: Dictionary) -> void:
	for key: String in INTRO_CABIN_POSE_KEYS:
		var node := parts.get(key) as Node3D
		if node != null and is_instance_valid(node):
			node.rotation = Vector3.ZERO
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis != null:
		pelvis.position = Vector3(0.0, BASE_Y + 0.55, 0.0)
	var spine := parts.get("spine") as Node3D
	if spine != null:
		spine.rotation.x = deg_to_rad(12.0)
	var neck := parts.get("neck") as Node3D
	if neck != null:
		neck.rotation.x = deg_to_rad(-6.0)
	for prefix: String in ["l_", "r_"]:
		var shoulder := parts.get(prefix + "shoulder") as Node3D
		var elbow := parts.get(prefix + "elbow") as Node3D
		var wrist := parts.get(prefix + "wrist") as Node3D
		var hip := parts.get(prefix + "hip") as Node3D
		var knee := parts.get(prefix + "knee") as Node3D
		var ankle := parts.get(prefix + "ankle") as Node3D
		if shoulder != null:
			shoulder.rotation.x = deg_to_rad(-22.0)
		if elbow != null:
			elbow.rotation.x = deg_to_rad(-48.0)
		if wrist != null:
			wrist.rotation.x = deg_to_rad(10.0)
		if hip != null:
			hip.rotation.x = deg_to_rad(-82.0)
		if knee != null:
			knee.rotation.x = deg_to_rad(86.0)
		if ankle != null:
			ankle.rotation.x = deg_to_rad(-8.0)


func _apply_intro_cabin_crouch_pose(parts: Dictionary) -> void:
	for key: String in INTRO_CABIN_POSE_KEYS:
		var node := parts.get(key) as Node3D
		if node != null and is_instance_valid(node):
			node.rotation = Vector3.ZERO
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis != null:
		pelvis.position = Vector3(0.0, BASE_Y + 0.9, 0.0)
	var spine := parts.get("spine") as Node3D
	if spine != null:
		spine.rotation.x = deg_to_rad(65.0)
	var neck := parts.get("neck") as Node3D
	if neck != null:
		neck.rotation.x = deg_to_rad(-45.0)
	var head := parts.get("head_pivot") as Node3D
	if head != null:
		head.rotation.x = deg_to_rad(-8.0)
	for prefix: String in ["l_", "r_"]:
		var shoulder := parts.get(prefix + "shoulder") as Node3D
		var elbow := parts.get(prefix + "elbow") as Node3D
		var wrist := parts.get(prefix + "wrist") as Node3D
		var hip := parts.get(prefix + "hip") as Node3D
		var knee := parts.get(prefix + "knee") as Node3D
		var ankle := parts.get(prefix + "ankle") as Node3D
		if shoulder != null:
			shoulder.rotation.x = deg_to_rad(-48.0)
		if elbow != null:
			elbow.rotation.x = deg_to_rad(-92.0)
		if wrist != null:
			wrist.rotation.x = deg_to_rad(18.0)
		if hip != null:
			hip.rotation.x = deg_to_rad(-115.0)
		if knee != null:
			knee.rotation.x = deg_to_rad(150.0)
		if ankle != null:
			ankle.rotation.x = deg_to_rad(-35.0)


## Keeps the landed body physically limp, then interpolates to the standing
## pose only when the authored get-up motion actually begins.
func begin_intro_get_up(
	player_index: int,
	landing_target: Vector3,
	style: String = ""
) -> bool:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	if ragdoll.is_empty():
		return false
	var existing_recovery: Dictionary = ragdoll.get("recovery", {})
	if bool(existing_recovery.get("active", false)):
		return true

	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var torso := bodies.get("torso") as RigidBody3D
	if torso == null or not is_instance_valid(torso):
		return false

	var is_clean := style == "clean"
	if is_clean:
		_calm_intro_ragdoll(
			ragdoll,
			INTRO_LADDER_LAND_LINEAR_DAMP,
			INTRO_LADDER_LAND_ANGULAR_DAMP,
			true
		)
		_intro_ragdolls[player_index] = ragdoll
		_restore_intro_runner_visuals(player_index)
		var did_land := _begin_intro_jump_land(player_index)
		ragdoll["recovery"] = {
			"active": true,
			"complete": not did_land,
			"style": style,
			"settle_elapsed": 0.0,
			"delay": 0.0,
			"standing_started": true,
			"standing_elapsed": 0.0 if did_land else 1.0,
			"duration": INTRO_LADDER_STAND_DURATION,
			"landing_target": landing_target,
			"starts": {},
			"targets": {},
		}
		_intro_ragdolls[player_index] = ragdoll
		return true

	# Menu limp get-up stays on the ragdoll. Extra damping lets the heap settle
	# before the authored creepy interpolation takes over.
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body.freeze = false
		body.gravity_scale = 1.0
		body.linear_damp = maxf(body.linear_damp, 1.35)
		body.angular_damp = maxf(body.angular_damp, 1.65)

	ragdoll["recovery"] = {
		"active": true,
		"complete": false,
		"style": style,
		"settle_elapsed": 0.0,
		"delay": INTRO_GET_UP_DELAY,
		"standing_started": false,
		"standing_elapsed": 0.0,
		"duration": INTRO_GET_UP_DURATION,
		"landing_target": landing_target,
		"starts": {},
		"targets": {},
	}
	_intro_ragdolls[player_index] = ragdoll
	return true


func _restore_intro_runner_visuals(player_index: int) -> void:
	var is_p1 := player_index == 1
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	if _intro_hat_restore.has(player_index):
		var restore: Dictionary = _intro_hat_restore[player_index]
		var hat := restore.get("hat") as Node3D
		var original_parent := restore.get("parent") as Node
		if hat != null and is_instance_valid(hat) and original_parent != null and is_instance_valid(original_parent):
			hat.reparent(original_parent, false)
			hat.transform = restore.get("transform", Transform3D.IDENTITY)
			hat.visible = bool(restore.get("visible", true))
		_intro_hat_restore.erase(player_index)
	_set_parts_visible(parts, true)
	_set_hat_visible(is_p1, true)
	_set_rig_scenes_visible(is_p1, false)
	_intro_revealed = true
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	var container := ragdoll.get("container") as Node3D
	if container != null and is_instance_valid(container):
		container.visible = false


func _snap_intro_ready_stance(player_index: int, landing: Vector3) -> void:
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	if parts.is_empty():
		return
	var is_p1 := player_index == 1
	# Mixamo global-basis copy leaves hang-IK leftovers looking like a crumpled
	# heap. Reset every authored joint to the planted run silhouette instead.
	_animate_skeleton(parts, 0.0, 0.0, true, 0.0, not is_p1, 0)
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis != null and is_instance_valid(pelvis):
		pelvis.global_position = landing


func _begin_intro_jump_land(player_index: int) -> bool:
	var jump: Dictionary = _intro_jumps.get(player_index, {})
	if jump.is_empty():
		return false
	var from_pos: Vector3 = jump.get("landing", Vector3.ZERO)
	var to_pos: Vector3 = jump.get("stand_landing", from_pos)
	var rig := _p1_rig if player_index == 1 else _p2_rig
	if rig.resolve_ual_clip(AnimationRig.UAL_JUMP_LAND).is_empty():
		if not _begin_intro_idle(player_index, to_pos):
			_snap_intro_ready_stance(player_index, to_pos)
		return false
	var land_len := maxf(rig.get_ual_clip_length(AnimationRig.UAL_JUMP_LAND), 0.35)
	var from_yaw := _intro_contact_yaw(player_index, 0.0)
	var fall_pose: Dictionary = {}
	if bool(jump.get("animated_fall", false)):
		var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
		fall_pose = _capture_intro_pose(parts)
		from_yaw = float(jump.get("facing_yaw", from_yaw))
	_intro_jump_lands[player_index] = {
		"elapsed": 0.0,
		"length": land_len,
		"from_yaw": from_yaw,
		"from": from_pos,
		"to": to_pos,
		"position": from_pos,
		"current_yaw": from_yaw,
		"fall_pose": fall_pose,
	}
	rig.play_ual_clip(AnimationRig.UAL_JUMP_LAND, true)
	_apply_intro_jump_land_pose(player_index, from_pos, from_yaw, 0.0)
	jump["clip"] = AnimationRig.UAL_JUMP_LAND
	_intro_jumps[player_index] = jump
	return true


func _intro_contact_yaw(player_index: int, facing_yaw: float) -> float:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var torso := bodies.get("torso") as RigidBody3D
	if torso == null or not is_instance_valid(torso):
		return facing_yaw
	var forward := -torso.global_basis.z
	forward.y = 0.0
	if forward.length_squared() <= 0.01:
		return facing_yaw
	forward = forward.normalized()
	return atan2(-forward.x, -forward.z)


func _apply_intro_jump_land_pose(
	player_index: int,
	world_position: Vector3,
	facing_yaw: float,
	ratio: float
) -> void:
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var rig := _p1_rig if player_index == 1 else _p2_rig
	var played := rig.seek_ual_clip(AnimationRig.UAL_JUMP_LAND, ratio)
	if played and rig.active_skeleton != null:
		_apply_skeleton_pose(
			parts,
			rig.active_skeleton,
			rig.active_bone_indices,
			rig.mirror_x
		)
	else:
		var idle_played := rig.seek_ual_clip(AnimationRig.UAL_IDLE, 0.0)
		if idle_played and rig.active_skeleton != null:
			_apply_skeleton_pose(
				parts,
				rig.active_skeleton,
				rig.active_bone_indices,
				rig.mirror_x
			)
		else:
			_animate_skeleton(parts, 0.0, 0.0, false, 0.0, player_index != 1, 0)
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return
	var anim_basis := pelvis.basis
	var posed_y := pelvis.global_position.y
	pelvis.global_position = Vector3(world_position.x, posed_y, world_position.z)
	pelvis.basis = Basis(Vector3.UP, facing_yaw) * anim_basis
	var land: Dictionary = _intro_jump_lands.get(player_index, {})
	_blend_intro_fall_pose(parts, land.get("fall_pose", {}), smoothstep(
		0.0, INTRO_FALL_LAND_BLEND_SECONDS, ratio * float(land.get("length", 0.0))
	))
	_plant_intro_feet_on_floor(parts)


func _plant_intro_feet_on_floor(parts: Dictionary) -> void:
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return
	var lowest := _lowest_intro_foot_mesh_y(parts)
	if not is_finite(lowest):
		return
	var desired := StageConstants.FLOOR_TOP_Y + INTRO_STAND_FOOT_CLEARANCE
	pelvis.global_position.y += desired - lowest


func _lowest_intro_mesh_y(parts: Dictionary, keys: Array[String]) -> float:
	var lowest := INF
	for key: String in keys:
		var mesh_instance := parts.get(key) as MeshInstance3D
		if mesh_instance == null or not is_instance_valid(mesh_instance):
			continue
		var aabb := mesh_instance.get_aabb()
		var xf := mesh_instance.global_transform
		for corner_index: int in range(8):
			lowest = minf(lowest, (xf * aabb.get_endpoint(corner_index)).y)
	return lowest


func _lowest_intro_foot_mesh_y(parts: Dictionary) -> float:
	return _lowest_intro_mesh_y(
		parts,
		["l_foot", "r_foot", "l_toe_mesh", "r_toe_mesh", "l_calf", "r_calf"]
	)


func _update_intro_jump_land(player_index: int, delta: float) -> bool:
	if not _intro_jump_lands.has(player_index):
		return true
	var land: Dictionary = _intro_jump_lands[player_index]
	var elapsed := float(land.get("elapsed", 0.0)) + delta
	var length := maxf(float(land.get("length", 0.5)), 0.2)
	var land_t := clampf(elapsed / length, 0.0, 1.0)
	var from_yaw := float(land.get("from_yaw", 0.0))
	var current_yaw := lerp_angle(from_yaw, 0.0, smoothstep(0.0, 1.0, land_t))
	var from_pos: Vector3 = land.get("from", Vector3.ZERO)
	var to_pos: Vector3 = land.get("to", from_pos)
	var land_pos := from_pos.lerp(to_pos, smoothstep(0.0, 1.0, land_t))
	_apply_intro_jump_land_pose(player_index, land_pos, current_yaw, land_t)
	if land_t >= 1.0:
		if not _begin_intro_idle(player_index, to_pos):
			_snap_intro_ready_stance(player_index, to_pos)
		_intro_jump_lands.erase(player_index)
		return true
	land["elapsed"] = elapsed
	land["current_yaw"] = current_yaw
	land["position"] = land_pos
	_intro_jump_lands[player_index] = land
	if _intro_jumps.has(player_index):
		var jump: Dictionary = _intro_jumps[player_index]
		jump["position"] = land_pos
		_intro_jumps[player_index] = jump
	return false


func _begin_intro_idle(player_index: int, landing: Vector3, facing_yaw: float = 0.0) -> bool:
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	if parts.is_empty():
		return false
	var rig := _p1_rig if player_index == 1 else _p2_rig
	if rig.resolve_ual_clip(AnimationRig.UAL_IDLE).is_empty():
		return false
	var already_idle := _intro_idles.has(player_index)
	_intro_idles[player_index] = {
		"position": landing,
		"facing_yaw": facing_yaw,
	}
	_intro_revealed = true
	if _intro_jumps.has(player_index):
		var jump: Dictionary = _intro_jumps[player_index]
		jump["clip"] = AnimationRig.UAL_IDLE
		jump["position"] = landing
		_intro_jumps[player_index] = jump
	var is_p1 := player_index == 1
	_set_parts_visible(parts, true)
	_set_hat_visible(is_p1, true)
	_set_rig_scenes_visible(is_p1, false)
	_apply_intro_idle_pose(player_index, not already_idle)
	return true


func _apply_intro_idle_pose(player_index: int, restart: bool) -> void:
	var idle: Dictionary = _intro_idles.get(player_index, {})
	if idle.is_empty():
		return
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var rig := _p1_rig if player_index == 1 else _p2_rig
	var world_position: Vector3 = idle.get("position", Vector3.ZERO)
	var facing_yaw := float(idle.get("facing_yaw", 0.0))
	var played := false
	if restart:
		played = rig.play_ual_clip(
			AnimationRig.UAL_IDLE,
			true,
			AnimationRig.SLOT_UAL,
			INTRO_IDLE_BLEND
		)
		if played and rig.active_skeleton != null:
			_apply_skeleton_pose(
				parts,
				rig.active_skeleton,
				rig.active_bone_indices,
				rig.mirror_x
			)
	else:
		played = _apply_intro_ual_pose(player_index, AnimationRig.UAL_IDLE, -1.0)
	if not played:
		_animate_skeleton(parts, 0.0, 0.0, false, 0.0, player_index != 1, 0)
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return
	var anim_basis := pelvis.basis
	var posed_y := pelvis.global_position.y
	pelvis.global_position = Vector3(world_position.x, posed_y, world_position.z)
	pelvis.basis = Basis(Vector3.UP, facing_yaw) * anim_basis
	_plant_intro_feet_on_floor(parts)


func _update_intro_idles(_delta: float) -> void:
	for player_index: Variant in _intro_idles.keys():
		_apply_intro_idle_pose(int(player_index), false)


func _apply_intro_ready_run_pose(player_index: int, parts: Dictionary, elapsed: float = 0.0) -> void:
	if parts.is_empty():
		return
	var is_p1 := player_index == 1
	var rig := _p1_rig if is_p1 else _p2_rig
	if rig.is_rigged and rig.play_slot(AnimationRig.SLOT_RUN, true):
		var run_player := rig.aps[AnimationRig.SLOT_RUN] as AnimationPlayer
		var run_animation_name := String(rig.anim_names[AnimationRig.SLOT_RUN])
		if run_player != null and not run_animation_name.is_empty():
			var run_animation := run_player.get_animation(run_animation_name)
			if run_animation != null:
				run_player.seek(
					fposmod(run_animation.length * INTRO_READY_RUN_POSE_RATIO + elapsed * INTRO_PICKUP_RUN_ANIM_RATE, run_animation.length),
					true,
					true
				)
		_apply_skeleton_pose(
			parts,
			rig.active_skeleton,
			rig.active_bone_indices,
			rig.mirror_x
		)
		return
	var fallback_phase := (-0.85 if is_p1 else 0.85) + elapsed * 8.0 * INTRO_PICKUP_RUN_ANIM_RATE
	_animate_skeleton(parts, 0.0, 0.0, true, fallback_phase, not is_p1, 0)


func _capture_intro_ragdoll_transforms(ragdoll: Dictionary) -> Dictionary:
	var captured: Dictionary = {}
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		captured[key] = body.global_transform
	return captured


func _calm_intro_ragdoll(
	ragdoll: Dictionary,
	linear_damp: float,
	angular_damp: float,
	freeze_bodies: bool
) -> void:
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	if freeze_bodies:
		_disconnect_intro_joints(ragdoll)
		for key: Variant in bodies:
			if str(key) == "anchor":
				continue
			var freeze_body := bodies[key] as RigidBody3D
			if freeze_body == null or not is_instance_valid(freeze_body):
				continue
			freeze_body.freeze = true
			freeze_body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.linear_damp = linear_damp
		body.angular_damp = angular_damp
		body.gravity_scale = 0.0 if freeze_bodies else 1.0
		var material := body.physics_material_override
		if material != null:
			var landed_material := material.duplicate() as PhysicsMaterial
			if landed_material != null:
				landed_material.bounce = 0.0
				landed_material.friction = 1.0
				body.physics_material_override = landed_material
		if freeze_bodies:
			body.sleeping = true
		else:
			body.freeze = false
			body.sleeping = false


func _disconnect_intro_joints(ragdoll: Dictionary) -> void:
	var rag: Dictionary = ragdoll.get("rag", {})
	var joints: Dictionary = rag.get("joints", {})
	for key: Variant in joints:
		var joint := joints[key] as Joint3D
		if joint == null or not is_instance_valid(joint):
			continue
		joint.node_a = NodePath()
		joint.node_b = NodePath()


func _dampen_intro_landing_impact(ragdoll: Dictionary) -> void:
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body.angular_velocity = Vector3.ZERO
		body.linear_velocity *= 0.22
		body.linear_damp = maxf(body.linear_damp, 4.5)
		body.angular_damp = maxf(body.angular_damp, 10.0)
		var material := body.physics_material_override
		if material != null:
			var landed_material := material.duplicate() as PhysicsMaterial
			if landed_material != null:
				landed_material.bounce = 0.0
				landed_material.friction = 1.0
				body.physics_material_override = landed_material


func _limit_intro_ragdoll_spin(ragdoll: Dictionary, max_spin: float) -> void:
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		if body.angular_velocity.length() > max_spin:
			body.angular_velocity = body.angular_velocity.limit_length(max_spin)


func _start_intro_get_up_motion(
	player_index: int,
	ragdoll: Dictionary,
	recovery: Dictionary
) -> bool:
	var is_p1 := player_index == 1
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var torso := bodies.get("torso") as RigidBody3D
	if pelvis == null or torso == null or not is_instance_valid(pelvis) or not is_instance_valid(torso):
		return false

	var landing_target: Vector3 = recovery.get("landing_target", torso.global_position)
	_snap_intro_ready_stance(
		player_index,
		Vector3(
			landing_target.x,
			landing_target.y + INTRO_PELVIS_HEIGHT,
			landing_target.z
		)
	)
	var target_offset := Vector3(
		landing_target.x - pelvis.global_position.x,
		0.0,
		landing_target.z - pelvis.global_position.z
	)
	var starts: Dictionary = recovery.get("starts", {})
	var targets: Dictionary = {}
	var keep_starts := not starts.is_empty()
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		var target_node := pelvis if str(key) == "torso" else parts.get(str(key)) as Node3D
		if target_node == null or not is_instance_valid(target_node):
			return false
		if not keep_starts:
			starts[key] = body.global_transform
		var target_transform := target_node.global_transform
		target_transform.origin += target_offset
		targets[key] = target_transform
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.gravity_scale = 0.0
		body.sleeping = true
		body.collision_layer = 0
		body.collision_mask = 0
		if str(recovery.get("style", "")) == "clean":
			body.freeze = true
			body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC

	if starts.is_empty() or targets.is_empty():
		return false
	recovery["starts"] = starts
	recovery["targets"] = targets
	recovery["standing_started"] = true
	recovery["standing_elapsed"] = 0.0
	return true


func _intro_creepy_body_progress(body_key: String, progress: float) -> float:
	match body_key:
		"torso":
			return smoothstep(0.08, 0.78, progress)
		"head":
			# Keep the head limp, then make it catch up in one late snap.
			return smoothstep(0.54, 0.71, progress)
		"l_thigh", "r_thigh":
			return smoothstep(0.16, 0.76, progress)
		"l_calf", "r_calf":
			return smoothstep(0.24, 0.83, progress)
		"l_foot", "r_foot":
			return smoothstep(0.12, 0.68, progress)
		"l_upp_arm", "r_upp_arm":
			return smoothstep(0.30, 0.86, progress)
		"l_low_arm", "r_low_arm":
			return smoothstep(0.42, 0.93, progress)
		"l_hand", "r_hand":
			return smoothstep(0.55, 0.98, progress)
	return smoothstep(0.20, 0.90, progress)


func _intro_creepy_body_transform(
	body_key: String,
	start_transform: Transform3D,
	target_transform: Transform3D,
	progress: float,
	player_index: int
) -> Transform3D:
	var body_progress := _intro_creepy_body_progress(body_key, progress)
	var result := start_transform.interpolate_with(target_transform, body_progress)
	var player_side := -1.0 if player_index == 1 else 1.0
	var limb_side := -1.0 if body_key.begins_with("l_") else 1.0

	# A short involuntary tremor breaks the dead-still hold before the body rises.
	var twitch_envelope := 1.0 - smoothstep(0.0, 0.22, progress)
	var twitch := sin(progress * TAU * 7.0) * twitch_envelope
	var twitch_amount := 0.045 if body_key == "torso" else 0.085
	result.basis = Basis(Vector3.FORWARD, twitch * twitch_amount * limb_side) * result.basis

	if body_key == "torso":
		# The chest arches up first while turning slightly away from the camera.
		var arch_time := clampf((progress - 0.08) / 0.72, 0.0, 1.0)
		var arch := sin(arch_time * PI)
		result.origin += Vector3.UP * (0.34 * arch)
		result.basis = Basis(Vector3.UP, player_side * 0.30 * arch) * result.basis
		result.basis = Basis(Vector3.RIGHT, -0.22 * arch) * result.basis
	elif body_key == "head":
		# The head remains behind the torso, overshoots, then locks forward.
		var snap_time := clampf((progress - 0.53) / 0.34, 0.0, 1.0)
		var snap_arc := sin(snap_time * PI)
		result.origin += Vector3.UP * (0.12 * snap_arc)
		result.basis = Basis(Vector3.UP, player_side * 0.58 * snap_arc) * result.basis
		result.basis = Basis(Vector3.FORWARD, player_side * 0.24 * snap_arc) * result.basis
	elif body_key.contains("arm") or body_key.contains("hand"):
		# Arms hang after the torso, then reel inward with uneven spasms.
		var arm_time := clampf((progress - 0.28) / 0.70, 0.0, 1.0)
		var arm_arc := sin(arm_time * PI)
		var arm_spasm := sin(arm_time * TAU * 2.0) * (1.0 - arm_time)
		result.origin += Vector3.UP * (0.10 * arm_arc)
		result.basis = Basis(
			Vector3.FORWARD,
			limb_side * (0.32 * arm_arc + 0.12 * arm_spasm)
		) * result.basis
	elif body_key.contains("thigh") or body_key.contains("calf"):
		# Legs plant asymmetrically before the upper body finishes straightening.
		var leg_time := clampf((progress - 0.12) / 0.72, 0.0, 1.0)
		var leg_arc := sin(leg_time * PI)
		result.basis = Basis(Vector3.FORWARD, limb_side * 0.16 * leg_arc) * result.basis

	return result


func _update_intro_drop_physics(delta: float) -> void:
	for player_index: Variant in _intro_ragdolls.keys():
		var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
		var recovery: Dictionary = ragdoll.get("recovery", {})
		if bool(recovery.get("active", false)):
			continue
		var drop: Dictionary = ragdoll.get("drop", {})
		if drop.is_empty():
			continue
		var rag: Dictionary = ragdoll.get("rag", {})
		var bodies: Dictionary = rag.get("bodies", {})
		var torso := bodies.get("torso") as RigidBody3D
		if torso == null or not is_instance_valid(torso):
			continue

		var maximum_body_speed := 0.0
		var contacting_floor := false
		for key: Variant in bodies:
			if str(key) == "anchor":
				continue
			var body := bodies[key] as RigidBody3D
			if body == null or not is_instance_valid(body):
				continue
			maximum_body_speed = maxf(maximum_body_speed, body.linear_velocity.length())
			if not body.freeze and body.contact_monitor and body.get_contact_count() > 0:
				contacting_floor = true

		var downward_speed := maxf(-torso.linear_velocity.y, 0.0)
		drop["peak_downward_speed"] = maxf(
			float(drop.get("peak_downward_speed", 0.0)),
			downward_speed
		)
		var height_above_floor := torso.global_position.y - StageConstants.FLOOR_TOP_Y
		if height_above_floor > INTRO_LANDED_TORSO_HEIGHT or downward_speed > 1.0:
			drop["was_airborne"] = true
		var near_floor := height_above_floor <= INTRO_LANDED_TORSO_HEIGHT + 0.35
		if bool(drop.get("was_airborne", false)):
			if contacting_floor or (near_floor and downward_speed < 2.0):
				drop["floor_contacted"] = true
		if bool(drop.get("floor_contacted", false)) and not bool(drop.get("impact_calmed", false)):
			if _intro_jumps.has(player_index):
				var jump_state: Dictionary = _intro_jumps[player_index]
				var impact: Vector3 = jump_state.get("landing", torso.global_position)
				impact.x = torso.global_position.x
				impact.z = torso.global_position.z
				jump_state["landing"] = impact
				if begin_intro_get_up(
					int(player_index),
					jump_state.get("ground", Vector3.ZERO),
					"clean"
				):
					jump_state["stand_started"] = true
					jump_state["floor_contacted"] = true
					_intro_jumps[player_index] = jump_state
			else:
				_dampen_intro_landing_impact(ragdoll)
			drop["impact_calmed"] = true
		if height_above_floor > INTRO_LANDED_TORSO_HEIGHT + 1.25:
			drop["settled"] = false
			drop["settle_hold"] = 0.0

		var holding_still := (
			bool(drop.get("floor_contacted", false))
			and near_floor
			and maximum_body_speed <= INTRO_SETTLE_SPEED
		)
		if holding_still:
			drop["settle_hold"] = float(drop.get("settle_hold", 0.0)) + delta
		else:
			drop["settle_hold"] = 0.0
		if (
			not bool(drop.get("settled", false))
			and float(drop.get("settle_hold", 0.0)) >= INTRO_SETTLE_HOLD
		):
			drop["settled"] = true
		ragdoll["drop"] = drop
		_intro_ragdolls[player_index] = ragdoll


func _update_intro_get_ups(delta: float) -> void:
	_update_intro_drop_physics(delta)
	for player_index: Variant in _intro_ragdolls.keys():
		var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
		var recovery: Dictionary = ragdoll.get("recovery", {})
		if not bool(recovery.get("active", false)) or bool(recovery.get("complete", false)):
			continue
		if not bool(recovery.get("standing_started", false)):
			var settle_elapsed := float(recovery.get("settle_elapsed", 0.0)) + delta
			recovery["settle_elapsed"] = settle_elapsed
			var hold_starts: Dictionary = recovery.get("starts", {})
			var hold_rag: Dictionary = ragdoll.get("rag", {})
			var hold_bodies: Dictionary = hold_rag.get("bodies", {})
			for key: Variant in hold_starts:
				var hold_body := hold_bodies.get(key) as RigidBody3D
				if hold_body == null or not is_instance_valid(hold_body):
					continue
				hold_body.linear_velocity = Vector3.ZERO
				hold_body.angular_velocity = Vector3.ZERO
				hold_body.global_transform = hold_starts[key]
			var delay := maxf(float(recovery.get("delay", INTRO_GET_UP_DELAY)), 0.0)
			if settle_elapsed >= delay:
				if str(recovery.get("style", "")) == "clean":
					var landing_target: Vector3 = recovery.get("landing_target", Vector3.ZERO)
					_snap_intro_ready_stance(
						int(player_index),
						Vector3(
							landing_target.x,
							landing_target.y + INTRO_PELVIS_HEIGHT,
							landing_target.z
						)
					)
					_restore_intro_runner_visuals(int(player_index))
					recovery["standing_started"] = true
					recovery["complete"] = true
					ragdoll["recovery"] = recovery
					_intro_ragdolls[player_index] = ragdoll
					continue
				if not _start_intro_get_up_motion(int(player_index), ragdoll, recovery):
					continue
			ragdoll["recovery"] = recovery
			_intro_ragdolls[player_index] = ragdoll
			continue

		if str(recovery.get("style", "")) == "clean":
			if _update_intro_jump_land(int(player_index), delta):
				recovery["complete"] = true
			ragdoll["recovery"] = recovery
			_intro_ragdolls[player_index] = ragdoll
			continue

		var elapsed := float(recovery.get("standing_elapsed", 0.0)) + delta
		var duration := maxf(float(recovery.get("duration", INTRO_GET_UP_DURATION)), 0.01)
		var progress := clampf(elapsed / duration, 0.0, 1.0)
		var starts: Dictionary = recovery.get("starts", {})
		var targets: Dictionary = recovery.get("targets", {})
		var rag: Dictionary = ragdoll.get("rag", {})
		var bodies: Dictionary = rag.get("bodies", {})
		for key: Variant in starts:
			var body := bodies.get(key) as RigidBody3D
			if body == null or not is_instance_valid(body) or not targets.has(key):
				continue
			var start_transform: Transform3D = starts[key]
			var target_transform: Transform3D = targets[key]
			if str(recovery.get("style", "")) == "clean":
				body.global_transform = start_transform.interpolate_with(
					target_transform,
					smoothstep(0.0, 1.0, progress)
				)
			else:
				body.global_transform = _intro_creepy_body_transform(
					str(key),
					start_transform,
					target_transform,
					progress,
					int(player_index)
				)

		recovery["standing_elapsed"] = elapsed
		if progress >= 1.0:
			recovery["complete"] = true
			for key: Variant in targets:
				var body := bodies.get(key) as RigidBody3D
				if body != null and is_instance_valid(body):
					body.global_transform = targets[key]
		ragdoll["recovery"] = recovery
		_intro_ragdolls[player_index] = ragdoll


## Returns physics evidence used by HelicopterArrivalDirector and runtime probes.
func get_intro_drop_state(player_index: int) -> Dictionary:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	if ragdoll.is_empty():
		return {"active": false}
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var torso := bodies.get("torso") as RigidBody3D
	if torso == null or not is_instance_valid(torso):
		return {"active": true, "physics_valid": false}
	var recovery: Dictionary = ragdoll.get("recovery", {})
	var drop: Dictionary = ragdoll.get("drop", {})
	var cabin_wait: Dictionary = ragdoll.get("cabin_wait", {})
	var container := ragdoll.get("container") as Node3D
	var all_bodies_frozen := true
	var maximum_body_speed := 0.0
	var maximum_angular_speed := 0.0
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		all_bodies_frozen = all_bodies_frozen and (
			body.freeze or is_zero_approx(body.gravity_scale)
		)
		var body_speed := 0.0 if body.freeze else body.linear_velocity.length()
		var body_spin := 0.0 if body.freeze else body.angular_velocity.length()
		maximum_body_speed = maxf(maximum_body_speed, body_speed)
		maximum_angular_speed = maxf(maximum_angular_speed, body_spin)
	var recovery_duration := maxf(
		float(recovery.get("duration", INTRO_GET_UP_DURATION)),
		0.01
	)
	var floor_contacted := bool(drop.get("floor_contacted", false))
	return {
		"active": true,
		"physics_valid": true,
		"cabin_waiting": bool(cabin_wait.get("active", false)),
		"container_instance_id": container.get_instance_id() if container != null else 0,
		"position": torso.global_position,
		"linear_velocity": torso.linear_velocity,
		"speed": torso.linear_velocity.length(),
		"maximum_body_speed": maximum_body_speed,
		"maximum_angular_speed": maximum_angular_speed,
		"all_bodies_frozen": all_bodies_frozen,
		"sleeping": torso.sleeping,
		"was_airborne": bool(drop.get("was_airborne", false)),
		"floor_contacted": floor_contacted,
		"landed": floor_contacted or bool(recovery.get("active", false)),
		"settled": bool(drop.get("settled", false)) or bool(recovery.get("active", false)),
		"peak_downward_speed": float(drop.get("peak_downward_speed", 0.0)),
		"recovering": bool(recovery.get("active", false)),
		"settle_elapsed": float(recovery.get("settle_elapsed", 0.0)),
		"get_up_delay": float(recovery.get("delay", INTRO_GET_UP_DELAY)),
		"standing_started": bool(recovery.get("standing_started", false)),
		"recovery_progress": clampf(
			float(recovery.get("standing_elapsed", 0.0)) / recovery_duration,
			0.0,
			1.0
		),
		"recovery_complete": bool(recovery.get("complete", false)),
	}


func has_intro_drops() -> bool:
	return not _intro_ragdolls.is_empty()


func has_intro_arrival() -> bool:
	return (
		_intro_extracted
		or not _intro_pending_players.is_empty()
		or not _intro_ladder_grabs.is_empty()
		or not _intro_pickup_approaches.is_empty()
		or not _intro_cabin_rides.is_empty()
		or not _intro_jumps.is_empty()
		or not _intro_jump_lands.is_empty()
		or not _intro_idles.is_empty()
		or has_intro_drops()
	)


func has_intro_revealed() -> bool:
	return _intro_revealed or has_intro_arrival()


## リトライなどヘリ降下を省略する開始で、ベルト上のランナーをすぐ見せる。
func reveal_without_intro_arrival() -> void:
	_intro_revealed = true


## Sits the visible procedural runner inside the helicopter without creating a
## ragdoll. The passenger is shown from the moment the aircraft appears.
func begin_intro_cabin_ride(player_index: int, cabin_transform: Transform3D) -> bool:
	if player_index not in [1, 2]:
		return false
	if _intro_cabin_rides.has(player_index):
		return update_intro_cabin_ride(player_index, cabin_transform, true)
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return false
	_intro_cabin_rides[player_index] = {
		"visible": true,
		"clip": AnimationRig.UAL_CABIN_IDLE,
	}
	_intro_pending_players.erase(player_index)
	_intro_revealed = true
	return update_intro_cabin_ride(player_index, cabin_transform, true)


func update_intro_cabin_ride(
	player_index: int,
	cabin_transform: Transform3D,
	should_show: bool
) -> bool:
	if not _intro_cabin_rides.has(player_index):
		return false
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return false
	_apply_intro_cabin_sit_pose(parts)
	pelvis.global_transform = cabin_transform
	var state: Dictionary = _intro_cabin_rides[player_index]
	state["visible"] = should_show
	_intro_cabin_rides[player_index] = state
	_set_parts_visible(parts, should_show)
	_set_hat_visible(player_index == 1, should_show)
	_set_rig_scenes_visible(player_index == 1, false)
	return true


## Blend the actual hanging body into the cabin without replacing or hiding it.
func begin_intro_cabin_boarding(player_index: int, cabin_transform: Transform3D) -> bool:
	if player_index not in [1, 2]:
		return false
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null:
		return false
	var pose: Dictionary = {}
	for key: String in INTRO_CABIN_POSE_KEYS:
		var joint := parts.get(key) as Node3D
		if joint != null:
			pose[key] = joint.quaternion
	_intro_cabin_rides[player_index] = {
		"visible": true,
		"boarding_start": cabin_transform.affine_inverse() * pelvis.global_transform,
		"boarding_pose": pose,
	}
	_intro_ladder_grabs.erase(player_index)
	return true


func update_intro_cabin_boarding(
	player_index: int, cabin_transform: Transform3D, progress: float
) -> bool:
	if not _intro_cabin_rides.has(player_index):
		return false
	var state: Dictionary = _intro_cabin_rides[player_index]
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null:
		return false
	var blend := smoothstep(0.0, 1.0, clampf(progress, 0.0, 1.0))
	var pose: Dictionary = state.get("boarding_pose", {})
	_apply_intro_cabin_sit_pose(parts)
	for key: String in pose:
		var joint := parts.get(key) as Node3D
		if joint != null and joint != pelvis:
			var from: Quaternion = pose[key]
			joint.quaternion = from.slerp(joint.quaternion, blend)
	var relative: Transform3D = state.get("boarding_start", Transform3D.IDENTITY)
	pelvis.global_transform = cabin_transform * relative.interpolate_with(Transform3D.IDENTITY, blend)
	_set_parts_visible(parts, true)
	_set_hat_visible(player_index == 1, true)
	_set_rig_scenes_visible(player_index == 1, false)
	return true


func begin_intro_ladder_hang(player_index: int) -> bool:
	if _intro_cabin_rides.has(player_index):
		_intro_cabin_rides.erase(player_index)
	return begin_intro_ladder_grab(player_index)


func update_intro_ladder_hang(
	player_index: int,
	grip_data: Dictionary,
	reach_progress: float,
	swing_angle: float,
	delta: float
) -> bool:
	if not update_intro_ladder_grab(player_index, grip_data, reach_progress, delta):
		return false
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return false
	var inward: Vector3 = grip_data.get("inward", Vector3.ZERO)
	if inward.length_squared() <= 0.0001:
		inward = -Vector3(grip_data.get("forward", Vector3.FORWARD))
		inward.y = 0.0
	if inward.length_squared() <= 0.0001:
		inward = Vector3.RIGHT
	else:
		inward = inward.normalized()
	var axis := Vector3.UP.cross(inward)
	if axis.length_squared() <= 0.0001:
		axis = Vector3.FORWARD
	else:
		axis = axis.normalized()
	if absf(swing_angle) > 0.0001:
		var grip_center: Vector3 = grip_data.get("center", pelvis.global_position)
		var offset := pelvis.global_position - grip_center
		pelvis.global_position = grip_center + offset.rotated(axis, swing_angle)
		pelvis.global_basis = Basis(axis, swing_angle) * pelvis.global_basis
		_apply_intro_ladder_swing_legs(parts, swing_angle)
		var horizontal: Vector3 = grip_data.get("horizontal", Vector3.RIGHT)
		var forward: Vector3 = grip_data.get("forward", Vector3.FORWARD)
		var left_target: Vector3 = grip_data.get("left_hand", grip_center - horizontal * 0.42)
		var right_target: Vector3 = grip_data.get("right_hand", grip_center + horizontal * 0.42)
		_solve_intro_ladder_arm(parts, true, left_target, horizontal, forward, 1.0)
		_solve_intro_ladder_arm(parts, false, right_target, horizontal, forward, 1.0)
	var grab_state: Dictionary = _intro_ladder_grabs.get(player_index, {})
	var previous_position: Vector3 = grab_state.get("character_position", pelvis.global_position)
	if delta > 0.0001:
		grab_state["swing_velocity"] = (pelvis.global_position - previous_position) / delta
	grab_state["swing_angle"] = swing_angle
	grab_state["character_position"] = pelvis.global_position
	_intro_ladder_grabs[player_index] = grab_state
	return true


func _apply_intro_ladder_swing_legs(parts: Dictionary, swing_angle: float) -> void:
	var kick := sin(swing_angle) * 0.42
	for side_data: Array in [["l_", 1.0], ["r_", -0.72]]:
		var prefix: String = side_data[0]
		var kick_scale: float = side_data[1]
		var hip := parts.get(prefix + "hip") as Node3D
		var knee := parts.get(prefix + "knee") as Node3D
		if hip != null:
			hip.rotation.x += kick * kick_scale
		if knee != null:
			knee.rotation.x += -kick * 0.55 * kick_scale


func begin_intro_ladder_jump(
	player_index: int,
	launch_velocity: Vector3,
	ground_target: Vector3,
	flight_duration: float,
	stand_target: Vector3 = Vector3.INF
) -> bool:
	if player_index not in [1, 2]:
		return false
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return false
	var origin := pelvis.global_position
	var release_transform := pelvis.global_transform
	var release_pose := _capture_intro_pose(parts)
	var release_fingers := {}
	for key: String in INTRO_FINGER_POSE_KEYS:
		var finger := parts.get(key) as Node3D
		if finger != null and is_instance_valid(finger):
			release_fingers[key] = finger.quaternion
	var landing := Vector3(
		ground_target.x,
		ground_target.y + INTRO_PELVIS_HEIGHT,
		ground_target.z
	)
	var stand_ground := stand_target if stand_target.is_finite() else ground_target
	var stand_landing := Vector3(
		stand_ground.x,
		stand_ground.y + INTRO_PELVIS_HEIGHT,
		stand_ground.z
	)
	var duration := maxf(flight_duration, 0.08)
	_intro_ladder_grabs.erase(player_index)
	_intro_cabin_rides.erase(player_index)
	if not begin_intro_drop(player_index, release_transform, launch_velocity):
		return false
	_prepare_ladder_jump_ragdoll(player_index)
	_intro_jumps[player_index] = {
		"origin": origin,
		"landing": landing,
		"ground": stand_ground,
		"stand_landing": stand_landing,
		"velocity": launch_velocity,
		"duration": duration,
		"elapsed": 0.0,
		"landed": false,
		"floor_contacted": false,
		"stand_started": false,
		"physical": true,
		"clip": "physical_ragdoll",
		"used_clips": [],
		"source_ready": true,
		"position": origin,
		"release_pose": release_pose,
		"release_fingers": release_fingers,
		"facing_yaw": atan2(release_transform.basis.z.x, release_transform.basis.z.z),
		"animated_fall": false,
	}
	_apply_intro_falling_idle(player_index, _intro_jumps[player_index], origin)
	return true


## Keep the existing ragdoll trajectory and floor contacts authoritative; only
## its visible counterpart changes pose. Hats follow the animated head.
func _apply_intro_falling_idle(player_index: int, state: Dictionary, position_on_path: Vector3) -> void:
	var rig := _p1_rig if player_index == 1 else _p2_rig
	var elapsed := float(state.get("elapsed", 0.0))
	if not rig.seek_falling_idle(elapsed):
		return
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	_apply_skeleton_pose(parts, rig.active_skeleton, rig.active_bone_indices, rig.mirror_x)
	var pelvis := parts.get("pelvis") as Node3D
	pelvis.global_basis = Basis(Vector3.UP, float(state.get("facing_yaw", 0.0))) * pelvis.global_basis
	_blend_intro_ladder_release(
		parts,
		state.get("release_pose", {}),
		state.get("release_fingers", {}),
		elapsed
	)
	# Ignore FBX root translation: the physical torso owns the complete flight path.
	pelvis.global_position = position_on_path
	if not bool(state.get("animated_fall", false)):
		_restore_intro_runner_visuals(player_index)
		state["animated_fall"] = true
		state["clip"] = "Falling Idle"
		state["used_clips"] = ["Falling Idle"]


func _blend_intro_fall_pose(parts: Dictionary, from_pose: Dictionary, weight: float) -> void:
	for key: String in INTRO_CABIN_POSE_KEYS:
		var part := parts.get(key) as Node3D
		if part == null or not from_pose.has(key):
			continue
		var from: Transform3D = from_pose[key]
		# Root position belongs to the flight path / existing foot planting.
		# 骨の basis は拡大を含むことがあり、Basis.slerp() はそれを四元数にできずエラーを出すので、回転と拡大を分けて補間する。
		var blended := from.basis.get_rotation_quaternion().slerp(part.basis.get_rotation_quaternion(), weight)
		var blended_scale := from.basis.get_scale().lerp(part.basis.get_scale(), weight)
		part.basis = Basis(blended).scaled_local(blended_scale)


## The hang IK and the Mixamo clip disagree by up to ~170 degrees per arm, most of
## it roll around the bone. A plain slerp swings the arm through the torso, so the
## bone direction (swing) and its roll (twist) unwind separately from the grip.
func _blend_intro_ladder_release(
	parts: Dictionary,
	from_pose: Dictionary,
	from_fingers: Dictionary,
	elapsed: float
) -> void:
	var weight := smoothstep(0.0, INTRO_LADDER_RELEASE_BLEND_SECONDS, elapsed)
	if weight < 1.0:
		for key: String in INTRO_CABIN_POSE_KEYS:
			var part := parts.get(key) as Node3D
			if part == null or not from_pose.has(key):
				continue
			var from: Quaternion = (from_pose[key] as Transform3D).basis.get_rotation_quaternion()
			var scale := part.basis.get_scale()
			var blended := _swing_twist_slerp(from, part.quaternion, weight)
			part.basis = Basis(blended).scaled_local(scale)
	var finger_weight := smoothstep(0.0, INTRO_LADDER_RELEASE_FINGER_SECONDS, elapsed)
	if finger_weight < 1.0:
		for key: String in from_fingers:
			var finger := parts.get(key) as Node3D
			if finger != null:
				var finger_scale := finger.basis.get_scale()
				var opened := (from_fingers[key] as Quaternion).slerp(finger.quaternion, finger_weight)
				finger.basis = Basis(opened).scaled_local(finger_scale)


## Interpolates from -> to with the bone axis (local Y) direction and the roll
## around it advancing on separate shortest arcs.
func _swing_twist_slerp(from: Quaternion, to: Quaternion, weight: float) -> Quaternion:
	var delta := (from.inverse() * to).normalized()
	if delta.w < 0.0:
		delta = -delta
	var twist := Quaternion(0.0, delta.y, 0.0, delta.w)
	if twist.length_squared() <= 0.000001:
		return from.slerp(to, weight)
	twist = twist.normalized()
	var swing := (delta * twist.inverse()).normalized()
	if swing.w < 0.0:
		swing = -swing
	var partial := Quaternion.IDENTITY.slerp(swing, weight) * Quaternion.IDENTITY.slerp(twist, weight)
	return (from * partial).normalized()


func _prepare_ladder_jump_ragdoll(player_index: int) -> void:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body.linear_damp = 0.0
		body.angular_damp = INTRO_LADDER_JUMP_ANGULAR_DAMP
		body.gravity_scale = 1.0
		body.continuous_cd = true
		var material := body.physics_material_override
		if material != null:
			var jump_material := material.duplicate() as PhysicsMaterial
			if jump_material != null:
				jump_material.bounce = 0.0
				jump_material.friction = 0.95
				body.physics_material_override = jump_material


func update_intro_ladder_jump(player_index: int, delta: float) -> Dictionary:
	if not _intro_jumps.has(player_index):
		return {"active": false, "landed": false, "progress": 0.0, "physical": true}
	var state: Dictionary = _intro_jumps[player_index]
	var elapsed := float(state.get("elapsed", 0.0)) + delta
	state["elapsed"] = elapsed
	var duration := maxf(float(state.get("duration", 0.7)), 0.08)
	var drop := get_intro_drop_state(player_index)
	if not bool(drop.get("active", false)) or not bool(drop.get("physics_valid", false)):
		_intro_jumps[player_index] = state
		return {
			"active": false,
			"landed": false,
			"progress": 0.0,
			"physical": true,
		}
	var torso_position: Vector3 = drop.get("position", state.get("position", Vector3.ZERO))
	state["position"] = torso_position
	if not bool(drop.get("floor_contacted", false)):
		_apply_intro_falling_idle(player_index, state, torso_position)
		_limit_intro_ragdoll_spin(
			_intro_ragdolls.get(player_index, {}),
			INTRO_LADDER_MAX_SPIN
		)
	if torso_position.y < StageConstants.FLOOR_TOP_Y - 2.5:
		_intro_jumps[player_index] = state
		return {
			"active": false,
			"landed": false,
			"progress": 0.0,
			"physical": true,
			"position": torso_position,
		}
	if elapsed > INTRO_LADDER_JUMP_MAX_SECONDS and not bool(state.get("landed", false)) and not bool(state.get("floor_contacted", false)):
		_intro_jumps[player_index] = state
		return {
			"active": false,
			"landed": false,
			"progress": 1.0,
			"physical": true,
			"position": torso_position,
		}
	if bool(drop.get("floor_contacted", false)):
		state["floor_contacted"] = true
		if not bool(state.get("stand_started", false)):
			var impact: Vector3 = state.get("landing", Vector3.ZERO)
			impact.x = torso_position.x
			impact.z = torso_position.z
			state["landing"] = impact
			if begin_intro_get_up(player_index, state.get("ground", Vector3.ZERO), "clean"):
				state["stand_started"] = true
			else:
				_intro_jumps[player_index] = state
				return {
					"active": false,
					"landed": false,
					"progress": 0.0,
					"physical": true,
					"position": torso_position,
				}
	if bool(state.get("stand_started", false)):
		var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
		var pelvis := parts.get("pelvis") as Node3D
		if pelvis != null and is_instance_valid(pelvis):
			state["position"] = pelvis.global_position
	if bool(drop.get("recovery_complete", false)):
		state["landed"] = true
	_intro_jumps[player_index] = state
	var land: Dictionary = _intro_jump_lands.get(player_index, {})
	var idle: Dictionary = _intro_idles.get(player_index, {})
	var land_phase := (
		"jump_land" if not land.is_empty()
		else ("idle" if not idle.is_empty() else "")
	)
	return {
		"active": true,
		"landed": bool(state.get("landed", false)),
		"floor_contacted": bool(state.get("floor_contacted", false)),
		"physical": true,
		"progress": clampf(elapsed / duration, 0.0, 1.0),
		"position": state.get("position", torso_position),
		"clip": String(state.get("clip", "physical_ragdoll")),
		"land_phase": land_phase,
		"facing_yaw": float(land.get("current_yaw", idle.get("facing_yaw", 0.0))),
	}


func complete_intro_ladder_landing(player_index: int, _gs: QuizGameState = null) -> bool:
	if not _intro_jumps.has(player_index) and not _intro_idles.has(player_index):
		return true
	var landing: Vector3 = Vector3.ZERO
	if _intro_jumps.has(player_index):
		var jump: Dictionary = _intro_jumps[player_index]
		landing = jump.get("stand_landing", jump.get("landing", Vector3.ZERO))
	else:
		var idle: Dictionary = _intro_idles[player_index]
		landing = idle.get("position", Vector3.ZERO)
	if not _begin_intro_idle(player_index, landing):
		_snap_intro_ready_stance(player_index, landing)
	_intro_jump_lands.erase(player_index)
	_intro_pending_players.erase(player_index)
	return true


func get_intro_jump_state(player_index: int) -> Dictionary:
	if not _intro_jumps.has(player_index) and not _intro_idles.has(player_index):
		return {"active": false}
	var state: Dictionary = _intro_jumps.get(player_index, {})
	var idle: Dictionary = _intro_idles.get(player_index, {})
	var land: Dictionary = _intro_jump_lands.get(player_index, {})
	var land_phase := (
		"jump_land" if not land.is_empty()
		else ("idle" if not idle.is_empty() else "")
	)
	var clip_name := String(state.get("clip", "physical_ragdoll"))
	if land_phase == "idle":
		clip_name = AnimationRig.UAL_IDLE
	var idle_position: Vector3 = idle.get("position", Vector3.ZERO)
	return {
		"active": true,
		"physical": true,
		"progress": clampf(
			float(state.get("elapsed", 0.0)) / maxf(float(state.get("duration", 0.7)), 0.08),
			0.0,
			1.0
		),
		"landed": bool(state.get("landed", false)) or land_phase == "idle",
		"floor_contacted": bool(state.get("floor_contacted", false)) or land_phase == "idle",
		"clip": clip_name,
		"used_clips": state.get("used_clips", []),
		"animated_fall": bool(state.get("animated_fall", false)),
		"position": state.get("position", idle_position),
		"origin": state.get("origin", Vector3.ZERO),
		"landing": state.get("landing", idle_position),
		"velocity": state.get("velocity", Vector3.ZERO),
		"source_ready": bool(state.get("source_ready", false)),
		"land_phase": land_phase,
		"facing_yaw": float(land.get("current_yaw", idle.get("facing_yaw", 0.0))),
		"stand_landing": state.get("stand_landing", state.get("landing", idle_position)),
	}


func _apply_intro_ual_pose(player_index: int, clip_name: String, ratio: float) -> bool:
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var rig := _p1_rig if player_index == 1 else _p2_rig
	var played := false
	if ratio < 0.0:
		played = rig.play_ual_clip(clip_name, false)
	else:
		played = rig.seek_ual_clip(clip_name, ratio)
	if not played or rig.active_skeleton == null:
		return false
	_apply_skeleton_pose(
		parts,
		rig.active_skeleton,
		rig.active_bone_indices,
		rig.mirror_x
	)
	return true


func cancel_intro_arrival() -> void:
	_intro_cabin_rides.clear()
	_intro_jumps.clear()
	_intro_jump_lands.clear()
	_intro_idles.clear()


func prewarm_intro_ladder_clips(player_count: int) -> void:
	var count := clampi(player_count, 1, 2)
	var clips: Array[String] = [
		AnimationRig.UAL_CABIN_IDLE,
		AnimationRig.UAL_INTERACT,
		AnimationRig.UAL_JUMP_START,
		AnimationRig.UAL_JUMP_AIR,
		AnimationRig.UAL_JUMP_LAND,
		AnimationRig.UAL_IDLE,
	]
	for player_index: int in range(1, count + 1):
		var is_p1 := player_index == 1
		var parts: Dictionary = p1_parts if is_p1 else p2_parts
		var rig := _p1_rig if is_p1 else _p2_rig
		rig.seek_falling_idle(0.0)
		for clip_name: String in clips:
			rig.seek_ual_clip(clip_name, 0.0)
		if rig.active_skeleton != null:
			_apply_skeleton_pose(
				parts,
				rig.active_skeleton,
				rig.active_bone_indices,
				rig.mirror_x
			)
		var should_show := not _intro_pending_players.has(player_index)
		_set_parts_visible(parts, should_show)
		_set_hat_visible(is_p1, should_show)
		_set_rig_scenes_visible(is_p1, false)


## Use the same waiting loop as quiz preparation without taking movement ownership.
func apply_waiting_pose(player_count: int, facing_yaw: float = 0.0) -> void:
	for player_index: int in range(1, clampi(player_count, 1, 2) + 1):
		var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
		if parts.is_empty():
			continue
		if not _apply_intro_ual_pose(player_index, AnimationRig.UAL_IDLE, -1.0):
			_animate_skeleton(parts, 0.0, 0.0, false, 0.0, player_index == 2, 0)
		# Rotate the complete sampled pose; replacing its Euler yaw loses the
		# authored hip turn and a one-off menu rotation is overwritten next frame.
		var pelvis := parts.get("pelvis") as Node3D
		if pelvis != null:
			pelvis.basis = Basis(Vector3.UP, facing_yaw) * pelvis.basis
		_plant_intro_feet_on_floor(parts)
		_set_rig_scenes_visible(player_index == 1, false)


## Keep the quiz-preparation idle moving until the helicopter is ready for pickup.
func prepare_intro_pickup_pose(player_count: int, facing_yaw: float = 0.0) -> void:
	var count := clampi(player_count, 1, 2)
	for player_index: int in range(1, count + 1):
		var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
		if parts.is_empty():
			continue
		var rig := _p1_rig if player_index == 1 else _p2_rig
		rig.reset_thriller_sequence()
		var pelvis := parts.get("pelvis") as Node3D
		_begin_intro_idle(player_index, pelvis.global_position, facing_yaw)


## Move the existing avatar across the floor while playing its normal run cycle.
## The destination is the authored hover point, not an instantaneous rung snap.
func update_intro_pickup_approach(player_index: int, ground_target: Vector3, delta: float) -> bool:
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return false
	if not _intro_pickup_approaches.has(player_index):
		_intro_idles.erase(player_index)
		var destination := Vector3(ground_target.x, pelvis.global_position.y, ground_target.z)
		var run_direction := (destination - pelvis.global_position).normalized()
		var total_distance := pelvis.global_position.distance_to(destination)
		var jump_distance := minf(INTRO_PICKUP_JUMP_DISTANCE, total_distance * 0.40)
		destination -= run_direction * jump_distance
		var distance := pelvis.global_position.distance_to(destination)
		var run_duration := maxf(0.38, distance / (INTRO_PICKUP_RUN_SPEED * 0.875))
		_intro_pickup_approaches[player_index] = {
			"start_transform": pelvis.global_transform,
			"start_pose": _capture_intro_pose(parts),
			"target": destination,
			"distance": distance,
			"duration": run_duration,
			"takeoff_velocity": run_direction * distance / (run_duration * 0.875),
			"jump_distance": jump_distance,
			"elapsed": 0.0,
			"progress": 0.0,
		}
		_set_parts_visible(parts, true)
		_set_rig_scenes_visible(player_index == 1, false)
	var state: Dictionary = _intro_pickup_approaches[player_index]
	var elapsed := float(state["elapsed"])
	var duration := float(state["duration"])
	var progress := clampf(elapsed / duration, 0.0, 1.0)
	var start: Transform3D = state["start_transform"]
	var target: Vector3 = state["target"]
	_apply_intro_ready_run_pose(player_index, parts, minf(elapsed, duration))
	var running_pose := _capture_intro_pose(parts)
	# Keep the last stride moving into takeoff; do not settle into an idle pose.
	var enter := smoothstep(0.0, 0.12, elapsed)
	var start_pose: Dictionary = state["start_pose"]
	for key: String in INTRO_CABIN_POSE_KEYS:
		var part := parts.get(key) as Node3D
		if part != null and running_pose.has(key) and start_pose.has(key):
			var running: Transform3D = running_pose[key]
			var original: Transform3D = start_pose[key]
			part.transform = original.interpolate_with(running, enter)
	var direction := target - start.origin
	var facing := start.basis
	if direction.length_squared() > 0.001:
		# The avatar's face points along local +Z.
		facing = Basis(Vector3.UP, atan2(direction.x, direction.z))
	var turn := smoothstep(0.0, 0.22, elapsed)
	# Accelerate over the first quarter, then maintain the takeoff speed.
	var travel := progress * progress / (2.0 * 0.25 * 0.875) if progress < 0.25 else (progress - 0.125) / 0.875
	pelvis.global_transform = Transform3D(
		Basis(start.basis.get_rotation_quaternion().slerp(facing.get_rotation_quaternion(), turn)),
		start.origin.lerp(target, travel)
	)
	state["elapsed"] = elapsed + maxf(delta, 0.0)
	state["progress"] = progress
	state["character_position"] = pelvis.global_position
	return progress >= 1.0


func get_intro_pickup_approach_state(player_index: int) -> Dictionary:
	if not _intro_pickup_approaches.has(player_index):
		return {"active": false}
	var state: Dictionary = _intro_pickup_approaches[player_index]
	return {
		"active": true,
		"progress": state["progress"],
		"distance": state["distance"],
		"duration": state["duration"],
		"takeoff_velocity": state["takeoff_velocity"],
		"jump_distance": state["jump_distance"],
		"character_position": state.get("character_position", Vector3.ZERO),
	}


## Starts the CC0 reach motion without replacing the visible character with a
## ragdoll. The final hand positions are solved against the actual physics rung.
func begin_intro_ladder_grab(player_index: int, jump_duration: float = 0.62) -> bool:
	if player_index not in [1, 2]:
		return false
	if _intro_ladder_grabs.has(player_index):
		return true
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	var rig := _p1_rig if player_index == 1 else _p2_rig
	if pelvis == null or not is_instance_valid(pelvis):
		return false
	var source_ready := rig.play_slot(AnimationRig.SLOT_LADDER_GRAB, true)
	var approach: Dictionary = _intro_pickup_approaches.get(player_index, {})
	_intro_ladder_grabs[player_index] = {
		"start_transform": pelvis.global_transform,
		"start_pose": _capture_intro_pose(parts),
		"progress": 0.0,
		"max_hand_error": INF,
		"source_animation": "Interact" if source_ready else "procedural_fallback",
		"source_ready": source_ready,
		"running_jump": not approach.is_empty(),
		"jump_duration": jump_duration,
		"takeoff_velocity": approach.get("takeoff_velocity", Vector3.ZERO),
	}
	_set_parts_visible(parts, true)
	_set_hat_visible(player_index == 1, true)
	_set_rig_scenes_visible(player_index == 1, false)
	return true


## Drives the torso onto a moving rung, then analytically places both arms so
## the wrists stay locked to the wood while the rope continues simulating.
func update_intro_ladder_grab(
	player_index: int,
	grip_data: Dictionary,
	progress: float,
	_delta: float
) -> bool:
	if not _intro_ladder_grabs.has(player_index) or not bool(grip_data.get("valid", false)):
		return false
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return false
	var state: Dictionary = _intro_ladder_grabs[player_index]
	var rig := _p1_rig if player_index == 1 else _p2_rig
	var grab_progress := clampf(progress, 0.0, 1.0)
	if bool(state.get("source_ready", false)):
		var ap := rig.aps[AnimationRig.SLOT_LADDER_GRAB] as AnimationPlayer
		var anim_name := String(rig.anim_names[AnimationRig.SLOT_LADDER_GRAB])
		if ap != null and not anim_name.is_empty():
			var animation := ap.get_animation(anim_name)
			if animation != null:
				# Use the anticipation and reach portion of the downloaded Interact clip;
				# the final contact is held while analytical IK follows the physical rung.
				var source_ratio := lerpf(0.06, 0.70, smoothstep(0.0, 0.82, grab_progress))
				ap.seek(animation.length * source_ratio, true, true)
				_apply_skeleton_pose(
					parts,
					rig.active_skeleton,
					rig.active_bone_indices,
					rig.mirror_x
				)
	else:
		_apply_intro_ready_run_pose(player_index, parts)

	# Start at the actual final walking pose, including the first frame of reach.
	var start_pose: Dictionary = state.get("start_pose", {})
	var pose_blend := smoothstep(0.0, 0.25, grab_progress)
	for key: String in INTRO_CABIN_POSE_KEYS:
		var part := parts.get(key) as Node3D
		if part != null and start_pose.has(key):
			var original: Transform3D = start_pose[key]
			part.transform = original.interpolate_with(part.transform, pose_blend)

	if bool(state.get("running_jump", false)):
		# Carry a bent leading knee and trailing leg through the rising jump.
		var tuck := sin(grab_progress * PI) * (1.0 - smoothstep(0.64, 0.92, grab_progress))
		for leg: Array in [["l_", -42.0, -68.0], ["r_", 18.0, -42.0]]:
			var hip := parts.get(str(leg[0]) + "hip") as Node3D
			var knee := parts.get(str(leg[0]) + "knee") as Node3D
			if hip != null:
				hip.rotation.x = lerpf(hip.rotation.x, deg_to_rad(float(leg[1])), tuck)
			if knee != null:
				knee.rotation.x = lerpf(knee.rotation.x, deg_to_rad(float(leg[2])), tuck)

	# Secondary spine/neck motion must precede the hand solve; changing the
	# spine after IK moves both shoulders and pulls the wrists off the rung.
	_apply_intro_ladder_secondary_pose(parts, grab_progress, Vector3.FORWARD)
	var rung_center: Vector3 = grip_data.get("center", pelvis.global_position + Vector3.UP)
	var horizontal: Vector3 = grip_data.get("horizontal", Vector3.RIGHT)
	var forward: Vector3 = grip_data.get("forward", Vector3.FORWARD)
	if horizontal.length_squared() <= 0.0001:
		horizontal = Vector3.RIGHT
	if forward.length_squared() <= 0.0001:
		forward = Vector3.FORWARD
	horizontal = horizontal.normalized()
	forward = forward.normalized()
	var target_basis := _intro_ladder_body_basis(horizontal, forward)
	var target_origin := rung_center + Vector3.DOWN * 1.18 - forward * 0.12
	var start_transform: Transform3D = state.get("start_transform", pelvis.global_transform)
	var cabin_descent := grip_data.has("carrier_transform") and not bool(state.get("running_jump", false))
	if cabin_descent:
		var carrier: Transform3D = grip_data["carrier_transform"]
		if not state.has("cabin_start_relative"):
			state["cabin_start_relative"] = carrier.affine_inverse() * start_transform
		start_transform = carrier * Transform3D(state["cabin_start_relative"])
	var travel := smoothstep(0.0, 1.0, grab_progress)
	var target_transform := Transform3D(target_basis, target_origin)
	var posed_transform := start_transform.interpolate_with(target_transform, travel)
	# A compact upward hop gives the reach physical intention; it settles exactly
	# onto the rung before the helicopter loads the ladder.
	if not cabin_descent:
		posed_transform.origin += Vector3.UP * sin(grab_progress * PI) * 0.34
	pelvis.global_transform = posed_transform
	# Imported skeleton proportions differ from the procedural avatar. Re-anchor
	# from the *rendered* shoulder midpoint so both 40 cm arms can truly reach the
	# rung instead of merely pointing at it from an unreachable torso position.
	var left_shoulder := parts.get("l_shoulder") as Node3D
	var right_shoulder := parts.get("r_shoulder") as Node3D
	if left_shoulder != null and right_shoulder != null:
		var shoulder_midpoint := (left_shoulder.global_position + right_shoulder.global_position) * 0.5
		var desired_shoulder_midpoint := rung_center + Vector3.DOWN * 0.30 - forward * 0.12
		if bool(state.get("running_jump", false)):
			# Use the rendered shoulders to resolve the endpoint, then carry the
			# run velocity into a forward jump with no stop or positional snap.
			var shoulder_offset := pelvis.global_basis.inverse() * (shoulder_midpoint - pelvis.global_position)
			var landing := desired_shoulder_midpoint - target_basis * shoulder_offset
			var tangent: Vector3 = state.get("takeoff_velocity", Vector3.ZERO) * float(state["jump_duration"])
			var horizontal_distance := Vector2(landing.x - start_transform.origin.x, landing.z - start_transform.origin.z).length()
			tangent = tangent.limit_length(horizontal_distance * 2.4)
			var t := grab_progress
			var jump_origin := start_transform.origin * (2.0*t*t*t - 3.0*t*t + 1.0) + tangent * (t*t*t - 2.0*t*t + t) + landing * (-2.0*t*t*t + 3.0*t*t)
			jump_origin.y = lerpf(start_transform.origin.y, landing.y, t) + 4.0*t*(1.0-t)*0.62
			pelvis.global_position = jump_origin
		elif cabin_descent:
			var shoulder_offset := pelvis.global_basis.inverse() * (shoulder_midpoint - pelvis.global_position)
			var landing := desired_shoulder_midpoint - target_basis * shoulder_offset
			pelvis.global_position = start_transform.origin.lerp(landing, travel)
		else:
			pelvis.global_position += (desired_shoulder_midpoint - shoulder_midpoint) * travel

	var left_target: Vector3 = grip_data.get("left_hand", rung_center - horizontal * 0.42)
	var right_target: Vector3 = grip_data.get("right_hand", rung_center + horizontal * 0.42)
	var ik_weight := smoothstep(0.34, 0.82, grab_progress)
	_solve_intro_ladder_arm(parts, true, left_target, horizontal, forward, ik_weight)
	_solve_intro_ladder_arm(parts, false, right_target, horizontal, forward, ik_weight)

	var left_wrist := parts.get("l_wrist") as Node3D
	var right_wrist := parts.get("r_wrist") as Node3D
	var left_error := left_wrist.global_position.distance_to(left_target) if left_wrist != null else INF
	var right_error := right_wrist.global_position.distance_to(right_target) if right_wrist != null else INF
	state["progress"] = grab_progress
	state["max_hand_error"] = maxf(left_error, right_error)
	state["rung_position"] = rung_center
	state["character_position"] = pelvis.global_position
	var cheer := float(state.get("cheer", 0.0))
	if cheer > 0.001:
		_apply_intro_ladder_cheer(parts, state, cheer, horizontal)
	_intro_ladder_grabs[player_index] = state
	return true


## Menu pickup (HelicopterArrivalDirector): 0..1 of a one-handed wave with happy leg kicks
## while the aircraft hauls the passenger off the deck. 0 holds on with both hands.
func set_intro_ladder_cheer(player_index: int, amount: float) -> void:
	if _intro_ladder_grabs.has(player_index):
		var state: Dictionary = _intro_ladder_grabs[player_index]
		state["cheer"] = clampf(amount, 0.0, 1.0)


## Lets go with the hand nearer the camera (so the wave reads) and kicks the legs. Runs after
## the grip solve: the other hand stays locked to the rung.
func _apply_intro_ladder_cheer(parts: Dictionary, state: Dictionary, cheer: float, horizontal: Vector3) -> void:
	var left_shoulder := parts.get("l_shoulder") as Node3D
	var right_shoulder := parts.get("r_shoulder") as Node3D
	if left_shoulder == null or right_shoulder == null:
		return
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if not state.has("cheer_left"):
		var use_left := true
		if camera != null:
			var eye := camera.global_position
			use_left = eye.distance_squared_to(left_shoulder.global_position) <= eye.distance_squared_to(right_shoulder.global_position)
		state["cheer_left"] = use_left
	var is_left := bool(state["cheer_left"])
	var prefix := "l_" if is_left else "r_"
	var shoulder := left_shoulder if is_left else right_shoulder
	var other_shoulder := right_shoulder if is_left else left_shoulder
	var elbow := parts.get(prefix + "elbow") as Node3D
	var wrist := parts.get(prefix + "wrist") as Node3D
	if elbow != null and wrist != null:
		var outward := shoulder.global_position - other_shoulder.global_position
		outward.y = 0.0
		outward = outward.normalized() if outward.length_squared() > 0.0001 else horizontal
		var toward_camera := Vector3.ZERO
		if camera != null:
			toward_camera = camera.global_position - shoulder.global_position
			toward_camera.y = 0.0
			toward_camera = toward_camera.normalized() if toward_camera.length_squared() > 0.0001 else Vector3.ZERO
		var wave := sin(_time * 11.0 + (0.0 if is_left else 1.3))
		var upper := (outward * 0.78 + Vector3.UP * 0.58 + toward_camera * 0.22).normalized()
		var lower := (Vector3.UP * 0.92 + outward * (0.18 + 0.48 * wave) + toward_camera * 0.12).normalized()
		shoulder.global_basis = Basis(shoulder.global_basis.get_rotation_quaternion().slerp(_basis_with_negative_y(upper, horizontal).get_rotation_quaternion(), cheer))
		elbow.global_basis = Basis(elbow.global_basis.get_rotation_quaternion().slerp(_basis_with_negative_y(lower, horizontal).get_rotation_quaternion(), cheer))
		wrist.global_basis = Basis(wrist.global_basis.get_rotation_quaternion().slerp(_basis_with_negative_y(lower, horizontal).get_rotation_quaternion(), cheer))
		# An open, waving hand instead of the rung grip.
		for finger_name: String in ["index", "middle", "ring", "pinky"]:
			for segment: String in ["prox", "mid", "dist"]:
				var finger := parts.get(prefix + finger_name + "_" + segment) as Node3D
				if finger != null:
					finger.rotation.x = lerpf(finger.rotation.x, 0.0, cheer)
	for leg: Array in [["l_", 0.0], ["r_", PI]]:
		var phase := _time * 8.5 + float(leg[1])
		var hip := parts.get(str(leg[0]) + "hip") as Node3D
		var knee := parts.get(str(leg[0]) + "knee") as Node3D
		if hip != null:
			hip.rotation.x += sin(phase) * 0.42 * cheer
		if knee != null:
			knee.rotation.x += (sin(phase + 0.9) * 0.38 - 0.22) * cheer


func get_intro_ladder_grab_state(player_index: int) -> Dictionary:
	if not _intro_ladder_grabs.has(player_index):
		return {"active": false}
	var state: Dictionary = _intro_ladder_grabs[player_index]
	return {
		"active": true,
		"progress": float(state.get("progress", 0.0)),
		"max_hand_error": float(state.get("max_hand_error", INF)),
		"source_animation": String(state.get("source_animation", "")),
		"source_ready": bool(state.get("source_ready", false)),
		"rung_position": state.get("rung_position", Vector3.ZERO),
		"character_position": state.get("character_position", Vector3.ZERO),
	}


func _intro_ladder_body_basis(horizontal: Vector3, forward: Vector3) -> Basis:
	var right := horizontal.normalized()
	var back := -forward.normalized()
	var up := back.cross(right)
	if up.length_squared() <= 0.0001:
		up = Vector3.UP
	else:
		up = up.normalized()
	back = right.cross(up).normalized()
	return Basis(right, up, back).orthonormalized()


func _solve_intro_ladder_arm(
	parts: Dictionary,
	is_left: bool,
	target: Vector3,
	horizontal: Vector3,
	forward: Vector3,
	weight: float
) -> void:
	var prefix := "l_" if is_left else "r_"
	var shoulder := parts.get(prefix + "shoulder") as Node3D
	var elbow := parts.get(prefix + "elbow") as Node3D
	var wrist := parts.get(prefix + "wrist") as Node3D
	if shoulder == null or elbow == null or wrist == null:
		return
	var shoulder_position := shoulder.global_position
	var reach := target - shoulder_position
	var distance := clampf(reach.length(), 0.08, 0.785)
	var direction := reach.normalized() if reach.length_squared() > 0.0001 else Vector3.UP
	var half_distance := distance * 0.5
	var bend_height := sqrt(maxf(0.40 * 0.40 - half_distance * half_distance, 0.0))
	var bend_hint := forward + Vector3.DOWN * 0.18
	bend_hint -= direction * bend_hint.dot(direction)
	if bend_hint.length_squared() <= 0.0001:
		bend_hint = horizontal
	bend_hint = bend_hint.normalized()
	var solved_elbow := shoulder_position + direction * half_distance + bend_hint * bend_height
	var upper_direction := (solved_elbow - shoulder_position).normalized()
	var lower_direction := (target - solved_elbow).normalized()
	var shoulder_basis := _basis_with_negative_y(upper_direction, horizontal)
	shoulder.global_basis = Basis(shoulder.global_basis.get_rotation_quaternion().slerp(shoulder_basis.get_rotation_quaternion(), weight))
	var elbow_basis := _basis_with_negative_y(lower_direction, horizontal)
	elbow.global_basis = Basis(elbow.global_basis.get_rotation_quaternion().slerp(elbow_basis.get_rotation_quaternion(), weight))
	var hand_basis := _basis_with_negative_y(-forward, horizontal)
	wrist.global_basis = Basis(wrist.global_basis.get_rotation_quaternion().slerp(hand_basis.get_rotation_quaternion(), weight))


func _basis_with_negative_y(direction: Vector3, reference_x: Vector3) -> Basis:
	var y_axis := -direction.normalized()
	var x_axis := reference_x - y_axis * reference_x.dot(y_axis)
	if x_axis.length_squared() <= 0.0001:
		x_axis = y_axis.cross(Vector3.FORWARD)
	if x_axis.length_squared() <= 0.0001:
		x_axis = Vector3.RIGHT
	x_axis = x_axis.normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	x_axis = y_axis.cross(z_axis).normalized()
	return Basis(x_axis, y_axis, z_axis).orthonormalized()


func _apply_intro_ladder_secondary_pose(parts: Dictionary, progress: float, _forward: Vector3) -> void:
	var contact := smoothstep(0.48, 0.90, progress)
	var sway := sin(_time * 3.1) * 0.11 * contact
	var spine := parts.get("spine") as Node3D
	var neck := parts.get("neck") as Node3D
	if spine != null:
		spine.rotation.x = lerpf(spine.rotation.x, deg_to_rad(-12.0) + sway, contact)
	if neck != null:
		neck.rotation.x = lerpf(neck.rotation.x, deg_to_rad(9.0), contact)
	for side_data: Array in [["l_", -1.0], ["r_", 1.0]]:
		var prefix: String = side_data[0]
		var side: float = side_data[1]
		var hip := parts.get(prefix + "hip") as Node3D
		var knee := parts.get(prefix + "knee") as Node3D
		var ankle := parts.get(prefix + "ankle") as Node3D
		if hip != null:
			hip.rotation = hip.rotation.lerp(Vector3(deg_to_rad(18.0), 0.0, side * 0.11 + sway), contact)
		if knee != null:
			knee.rotation.x = lerpf(knee.rotation.x, deg_to_rad(-34.0), contact)
		if ankle != null:
			ankle.rotation.x = lerpf(ankle.rotation.x, deg_to_rad(14.0), contact)
		for finger_name: String in ["index", "middle", "ring", "pinky"]:
			for segment: String in ["prox", "mid", "dist"]:
				var finger := parts.get(prefix + finger_name + "_" + segment) as Node3D
				if finger != null:
					finger.rotation.x = lerpf(finger.rotation.x, deg_to_rad(-72.0), contact)
		var thumb := parts.get(prefix + "thumb_dist") as Node3D
		if thumb != null:
			thumb.rotation.x = lerpf(thumb.rotation.x, deg_to_rad(-48.0), contact)


## Turns the visible menu runner into the same fully physical ragdoll used by
## the helicopter drop, but starts it at the runner's current pelvis pose.
func begin_intro_suction(player_index: int) -> bool:
	if player_index not in [1, 2]:
		return false
	if _intro_ragdolls.has(player_index):
		return true
	var is_p1 := player_index == 1
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null or not is_instance_valid(pelvis):
		return false
	return begin_intro_drop(player_index, pelvis.global_transform, Vector3.ZERO)


## Pulls the complete jointed body toward the helicopter hatch.  Every body
## remains simulated, so the limbs trail and tumble instead of becoming a
## rigid kinematic bundle during the pickup.
func update_intro_suction(
	player_index: int,
	target_position: Vector3,
	progress: float,
	delta: float
) -> bool:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	if ragdoll.is_empty():
		return false
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var torso := bodies.get("torso") as RigidBody3D
	if torso == null or not is_instance_valid(torso):
		return false

	var pickup_progress := clampf(progress, 0.0, 1.0)
	var to_target := target_position - torso.global_position
	# The first beat gently unweights the character, the middle carries the
	# body, and the final beat brakes into the hatch.  A single ever-increasing
	# speed made the old pickup read as a launch rather than suction.
	var capture_brake := smoothstep(0.78, 1.0, pickup_progress)
	var maximum_speed := lerpf(3.2, 13.5, smoothstep(0.0, 0.72, pickup_progress))
	maximum_speed *= lerpf(1.0, 0.62, capture_brake)
	var desired_velocity := to_target * lerpf(3.2, 7.6, pickup_progress)
	if desired_velocity.length() > maximum_speed:
		desired_velocity = desired_velocity.normalized() * maximum_speed
	var blend_weight := clampf(delta * lerpf(3.2, 8.5, pickup_progress), 0.0, 1.0)
	var swirl_phase := _time * 4.6 + float(player_index) * 1.7
	var swirl := Vector3(cos(swirl_phase), 0.18, sin(swirl_phase)) * (
		0.40 * sin(pickup_progress * PI)
	)

	for key: Variant in bodies:
		if str(key) == "anchor":
			continue
		var body := bodies[key] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		body.freeze = false
		body.sleeping = false
		body.gravity_scale = lerpf(0.82, 0.0, smoothstep(0.0, 0.48, pickup_progress))
		body.linear_damp = lerpf(0.55, 3.4, pickup_progress)
		body.angular_damp = lerpf(0.55, 2.2, pickup_progress)
		body.collision_layer = 0
		body.collision_mask = 1 if pickup_progress < 0.16 else 0
		var is_torso := str(key) == "torso"
		var swirl_scale := 0.35 if is_torso else 1.0
		var follow_weight := blend_weight if is_torso else blend_weight * lerpf(
			0.52,
			0.92,
			pickup_progress
		)
		body.linear_velocity = body.linear_velocity.lerp(
			desired_velocity + swirl * swirl_scale,
			follow_weight
		)
		body.angular_velocity = body.angular_velocity.lerp(
			Vector3(
				sin(swirl_phase + float(str(key).hash() % 7)) * 1.35,
				cos(swirl_phase * 0.73) * 0.95,
				(-1.0 if player_index == 1 else 1.0) * 1.20,
			) * (1.0 - pickup_progress * 0.72),
			follow_weight * 0.48
		)
	return true


func get_intro_suction_state(player_index: int, target_position: Vector3) -> Dictionary:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	var rag: Dictionary = ragdoll.get("rag", {})
	var bodies: Dictionary = rag.get("bodies", {})
	var torso := bodies.get("torso") as RigidBody3D
	if torso == null or not is_instance_valid(torso):
		return {"active": false, "distance": INF, "capturable": false}
	var distance := torso.global_position.distance_to(target_position)
	return {
		"active": true,
		"distance": distance,
		"capturable": distance <= INTRO_SUCTION_CAPTURE_DISTANCE,
	}


func set_intro_ragdoll_visible(player_index: int, should_show: bool) -> void:
	var ragdoll: Dictionary = _intro_ragdolls.get(player_index, {})
	var container := ragdoll.get("container") as Node3D
	if container != null and is_instance_valid(container):
		container.visible = should_show


## Successful menu extraction deliberately leaves the authoritative runners
## hidden for the few frames before the black transition takes over.
func complete_intro_extraction() -> void:
	_cleanup_intro_drops(false)
	_intro_extracted = true


## Builds and immediately releases the same physics trees while the transition
## cover is opaque, so first-use shapes, joints, meshes, and toon materials are warm.
func prewarm_intro_drop_ragdolls(player_count: int) -> void:
	if has_intro_drops():
		return
	var count := clampi(player_count, 1, 2)
	for player_index: int in range(1, count + 1):
		var is_p1 := player_index == 1
		var parts: Dictionary = p1_parts if is_p1 else p2_parts
		if parts.is_empty() or parts.get("pelvis") == null:
			continue
		var ragdoll := _setup_ragdoll(parts, is_p1)
		_teardown_ragdoll(ragdoll)
		var should_show := not _intro_pending_players.has(player_index)
		_set_parts_visible(parts, should_show)
		_set_hat_visible(is_p1, should_show)
		_set_rig_scenes_visible(is_p1, should_show)


## Restores hats before freeing their temporary ragdoll parents, then snaps the
## hidden presentation bodies back to the authoritative game-state positions.
func complete_intro_drops(gs: QuizGameState) -> void:
	_cleanup_intro_drops(true)
	if gs != null:
		update_from_state(gs)


func cancel_intro_drops() -> void:
	cancel_intro_arrival()
	_cleanup_intro_drops(true)


func _cleanup_intro_drops(restore_visuals: bool = true) -> void:
	_intro_pending_players.clear()
	_intro_cabin_rides.clear()
	_intro_jumps.clear()
	_intro_jump_lands.clear()
	_intro_idles.clear()
	if not _intro_ladder_grabs.is_empty():
		_p1_rig.stop_all()
		_p2_rig.stop_all()
	_intro_ladder_grabs.clear()
	_intro_pickup_approaches.clear()
	for player_index: Variant in _intro_hat_restore.keys():
		var restore: Dictionary = _intro_hat_restore[player_index]
		var hat := restore.get("hat") as Node3D
		var original_parent := restore.get("parent") as Node
		if hat != null and is_instance_valid(hat) and original_parent != null and is_instance_valid(original_parent):
			hat.reparent(original_parent, false)
			hat.transform = restore.get("transform", Transform3D.IDENTITY)
			hat.visible = bool(restore.get("visible", true)) if restore_visuals else false
	_intro_hat_restore.clear()

	for ragdoll: Dictionary in _intro_ragdolls.values():
		_teardown_ragdoll(ragdoll)
	_intro_ragdolls.clear()
	_set_parts_visible(p1_parts, restore_visuals)
	_set_hat_visible(true, restore_visuals)
	_set_rig_scenes_visible(true, restore_visuals)
	if not p2_parts.is_empty():
		_set_parts_visible(p2_parts, restore_visuals)
		_set_hat_visible(false, restore_visuals)
		_set_rig_scenes_visible(false, restore_visuals)
	if restore_visuals:
		_intro_extracted = false


func _set_hat_visible(is_p1: bool, should_show: bool) -> void:
	var hat: Node3D = _p1_hat_node if is_p1 else _p2_hat_node
	if hat != null and is_instance_valid(hat):
		hat.visible = should_show


## Keep the caught physical body through staged separation and debris cleanup.
## 巻き込みが終わって体がばらける瞬間に、壁激突と同じ爆発・揺れ・四肢爆散を重ねる。
func _update_saw_death(is_p1: bool, timer: float, gs: QuizGameState) -> void:
	var parts := p1_parts if is_p1 else p2_parts
	var ragdoll := _p1_ragdoll if is_p1 else _p2_ragdoll
	var exploding := _p1_exploding if is_p1 else _p2_exploding
	if not exploding:
		if ragdoll.is_empty():
			ragdoll = _setup_ragdoll(parts, is_p1)
			_launch_wall_ragdoll(ragdoll, is_p1, true)
			if is_p1: _p1_ragdoll = ragdoll
			else: _p2_ragdoll = ragdoll
		var catch_driver := ragdoll.get("saw_catch") as SawCatchRagdoll
		if catch_driver != null and catch_driver.finished:
			AudioManager.play_sfx(&"body_burst", -5.0)
			_clear_explosion_bodies(is_p1)
			var debris: Array[RigidBody3D] = []
			for key: String in ragdoll.rag.bodies:
				if key == "anchor": continue
				var body := ragdoll.rag.bodies[key] as RigidBody3D
				# Retain the exact physical transforms, shapes and current velocities.
				body.reparent(_get_explosion_spawn_root(), true)
				body.process_mode = Node.PROCESS_MODE_PAUSABLE
				body.set_meta("player_death_shard", true)
				body.set_meta("preview_death_shard_p1", is_p1)
				debris.append(body)
			_teardown_ragdoll(ragdoll)
			if is_p1:
				_p1_ragdoll = {}
				_p1_driver = null
				_p1_exploding = true
				_p1_explosion_bodies = debris
			else:
				_p2_ragdoll = {}
				_p2_driver = null
				_p2_exploding = true
				_p2_explosion_bodies = debris
			_remember_death_point(is_p1, debris)
			_play_wall_burst(is_p1, gs)
	_set_parts_visible(parts, false)
	_set_hat_visible(is_p1, false)
	_hide_rig_scenes(is_p1)
	_update_explosion(is_p1, maxf(0.0, timer - SawChaseState.CUT_SCATTER_DELAY))


## 吹き飛んだラグドールの現在姿勢をそのまま四肢分散の開始位置へ引き継ぐ。
func _init_wall_ragdoll_explosion(ragdoll: Dictionary, fallback_parts: Dictionary, is_p1: bool) -> void:
	var saw_hit := false
	for body: Variant in ragdoll.get("rag", {}).get("bodies", {}).values():
		if body is RigidBody3D and body.collision_mask & SawChaseState.WALL_COLLISION_LAYER:
			saw_hit = true
	var ragdoll_meshes: Array[MeshInstance3D] = []
	var container: Node = ragdoll.get("container") as Node
	if container != null and is_instance_valid(container):
		for node: Node in container.find_children("*", "MeshInstance3D", true, false):
			var mesh := node as MeshInstance3D
			if mesh != null and mesh.visible:
				ragdoll_meshes.append(mesh)

	if ragdoll_meshes.is_empty():
		_init_explosion(fallback_parts, is_p1, true)
	else:
		_init_explosion({"meshes": ragdoll_meshes}, is_p1, true)
	if saw_hit:
		for piece: RigidBody3D in (_p1_explosion_bodies if is_p1 else _p2_explosion_bodies):
			piece.collision_mask |= SawChaseState.WALL_COLLISION_LAYER
	_teardown_ragdoll(ragdoll)


## 壁激突のあとの爆散を PV と同じ大きさにする：入れた破片の速さを体の中心から外へ強く飛ぶ速さに書き直し、
## 爆発の演出（閃光・火花）・強い揺れ・爆発音を重ねる。メニューのプレビューも同じ。
func _play_wall_burst(is_p1: bool, gs: QuizGameState) -> void:
	var bodies := _p1_explosion_bodies if is_p1 else _p2_explosion_bodies
	if bodies.is_empty():
		return
	var center := Vector3.ZERO
	for piece: RigidBody3D in bodies:
		center += piece.global_position
	center /= bodies.size()
	var rng := wall_burst_rng
	for piece: RigidBody3D in bodies:
		var out := piece.global_position - center
		out.y = 0.0
		if out.length() < 0.05:
			out = Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))
		var dir := (out.normalized() + Vector3(rng.randf_range(-0.35, 0.35), 0.0, rng.randf_range(-0.35, 0.35))).normalized()
		piece.linear_velocity = dir * rng.randf_range(WALL_BURST_SPEED_MIN, WALL_BURST_SPEED_MAX) \
			+ Vector3.UP * rng.randf_range(WALL_BURST_UP_MIN, WALL_BURST_UP_MAX)
		piece.angular_velocity = Vector3(rng.randf_range(-24.0, 24.0), rng.randf_range(-10.0, 10.0), rng.randf_range(-24.0, 24.0))
		piece.gravity_scale = 1.6
		piece.linear_damp = 0.02
	var fx := _acquire_wall_burst_fx()
	var serial := _fire_wall_burst_fx(fx, center + Vector3(0.0, 0.3, 0.0))
	get_tree().create_timer(EXPLOSION_DEBRIS_LIFETIME).timeout.connect(_release_wall_burst_fx.bind(fx, serial))
	if gs != null:
		gs.camera_shake = maxf(gs.camera_shake, WALL_BURST_CAMERA_SHAKE)
	AudioManager.play_sfx(&"barrier_explosion")


## 作り置きの爆発の演出を 1 つ借りる（使っていない物がなければ足す）。爆散の破片と同じ所（_get_explosion_spawn_root）に置く。
func _acquire_wall_burst_fx() -> Node3D:
	var root := _get_explosion_spawn_root()
	for fx: Node3D in _wall_burst_pool:
		if is_instance_valid(fx) and fx.get_parent() == root and not bool(fx.get_meta("burst_in_use", false)):
			return fx
	return _new_wall_burst_fx(root)


## 試合の準備で、爆発の演出を作り置きしておく（2 人同時に爆散しても足りる数）。
func _ensure_wall_burst_pool() -> void:
	_wall_burst_pool = _wall_burst_pool.filter(func(fx: Node3D) -> bool: return is_instance_valid(fx))
	var root := _get_explosion_spawn_root()
	var ready_count := 0
	for fx: Node3D in _wall_burst_pool:
		if fx.get_parent() == root:
			ready_count += 1
	while ready_count < WALL_BURST_POOL_SIZE:
		_new_wall_burst_fx(root)
		ready_count += 1


func _new_wall_burst_fx(root: Node) -> Node3D:
	var fx := WALL_BURST_VFX.instantiate() as Node3D
	fx.name = "WallBurstVfx%d" % _wall_burst_pool.size()
	fx.set("autoplay", false)
	fx.visible = false
	root.add_child(fx)
	for node_name: String in WALL_BURST_VFX_HIDE:
		var node := fx.get_node_or_null(node_name) as Node3D
		if node != null:
			node.visible = false
	for child in fx.get_children():
		if child is GPUParticles3D:
			(child as GPUParticles3D).emitting = false
	_wall_burst_pool.append(fx)
	return fx


## 爆発の演出を position で鳴らす。返す番号は、片付けるときに「その回の物か」を確かめるのに使う。
func _fire_wall_burst_fx(fx: Node3D, position_at: Vector3) -> int:
	var serial := int(fx.get_meta("burst_serial", 0)) + 1
	fx.set_meta("burst_serial", serial)
	fx.set_meta("burst_in_use", true)
	fx.global_position = position_at
	fx.visible = true
	for child in fx.get_children():
		if child is GPUParticles3D:
			(child as GPUParticles3D).restart()
	var anim := fx.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anim != null:
		anim.stop()
		anim.play("oneshot" if anim.has_animation("oneshot") else "main")
	return serial


## 爆発の演出をしまう（捨てずに隠して、次に使う）。そのあとでもう一度使われていたら何もしない。
func _release_wall_burst_fx(fx: Node3D, serial: int) -> void:
	if not is_instance_valid(fx) or int(fx.get_meta("burst_serial", 0)) != serial:
		return
	fx.visible = false
	fx.set_meta("burst_in_use", false)
	var anim := fx.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if anim != null:
		anim.stop()
	for child in fx.get_children():
		if child is GPUParticles3D:
			(child as GPUParticles3D).emitting = false


## 頭のてっぺん（帽子の付け根）のワールド座標。アニメーションの姿勢に追従する。
## オンライン対戦で自分のキャラの頭上に出す矢印の基準点。
func get_head_top_position(player_index: int) -> Vector3:
	var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
	var mount := parts.get("hat_mount") as Node3D
	if mount != null and is_instance_valid(mount) and mount.is_inside_tree():
		return mount.global_position
	var root: Node3D = self if player_index == 1 else p2_container
	if root == null or not is_instance_valid(root):
		root = self
	return root.global_position + Vector3(0.0, BASE_Y + 2.0, 0.0)


## 死亡演出で現在見えている身体の中心を返す。
## 壁ラグドール中は胴体、四肢分散後は全破片の重心を優先する。
## 体が砕けて、死んだ所が決まったか。
func has_death_point(is_p1: bool) -> bool:
	return (_p1_death_point if is_p1 else _p2_death_point).is_finite()


## 死んだ所（グローバル）：体が砕けた瞬間の所。砕けていなければ、今の倒れた体の所。
func get_death_origin_position(is_p1: bool) -> Vector3:
	var point := _p1_death_point if is_p1 else _p2_death_point
	if point.is_finite():
		return point
	return get_death_presentation_position(is_p1)


func get_death_presentation_position(is_p1: bool) -> Vector3:
	var ragdoll: Dictionary = _p1_ragdoll if is_p1 else _p2_ragdoll
	var rag: Dictionary = ragdoll.get("rag", {})
	var rag_bodies: Dictionary = rag.get("bodies", {})
	var torso := rag_bodies.get("torso") as RigidBody3D
	if torso != null and is_instance_valid(torso):
		return torso.global_position

	var explosion_bodies := _p1_explosion_bodies if is_p1 else _p2_explosion_bodies
	var center := Vector3.ZERO
	var body_count := 0
	for body: RigidBody3D in explosion_bodies:
		if body != null and is_instance_valid(body):
			center += body.global_position
			body_count += 1
	if body_count > 0:
		return center / float(body_count)

	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis != null and is_instance_valid(pelvis):
		return pelvis.global_position
	if not is_p1 and p2_container != null and is_instance_valid(p2_container):
		return p2_container.global_position
	return global_position


func has_player_death_exploded(player_index: int) -> bool:
	if player_index == 1:
		return _p1_exploding
	if player_index == 2:
		return _p2_exploding
	return false


func play_result_explosion(player_index: int) -> void:
	var is_p1 := player_index == 1
	if not is_p1 and player_index != 2:
		return
	if (is_p1 and _p1_result_exploded) or (not is_p1 and _p2_result_exploded):
		return
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	if parts.is_empty():
		return
	if is_p1:
		_p1_result_exploded = true
		_p1_result_explosion_elapsed = 0.0
		_p1_exploding = true
	else:
		_p2_result_exploded = true
		_p2_result_explosion_elapsed = 0.0
		_p2_exploding = true
	_init_explosion(parts, is_p1, true)
	_set_parts_visible(parts, false)
	_set_hat_visible(is_p1, false)
	_set_rig_scenes_visible(is_p1, false)


## A dead finalist appears on the podium as a ghost, so its body leaves the
## stage. Ragdoll limbs and debris live under GameWorld, not under this node.
func _hide_result_ghost_body(is_p1: bool) -> void:
	var ragdoll: Dictionary = _p1_ragdoll if is_p1 else _p2_ragdoll
	if not ragdoll.is_empty():
		_teardown_ragdoll(ragdoll)
		if is_p1:
			_p1_ragdoll = {}
			_p1_driver = null
		else:
			_p2_ragdoll = {}
			_p2_driver = null
	if not (_p1_explosion_bodies if is_p1 else _p2_explosion_bodies).is_empty():
		_clear_explosion_bodies(is_p1)
	if is_p1:
		_p1_exploding = true
	else:
		_p2_exploding = true
	_set_parts_visible(p1_parts if is_p1 else p2_parts, false)
	_set_hat_visible(is_p1, false)
	_set_rig_scenes_visible(is_p1, false)


## Gives a finale stand-in (or any blockman) the translucent ghost look.
func apply_ghost_look(root: Node3D, player_index: int) -> void:
	apply_ghost_soul_look(root, player_index)


## 幽霊の姿（どの場面でも GOSTRIDER の魂と同じ）：部品ごとに魂のシェーダー（半透明・プレイヤー色の縁光り・
## 上へ流れるゆらぎ）と、昇る光の粒・淡い灯り。表彰台の代役やサドンデスの空のゲートの幽霊もこれを使う。
static func apply_ghost_soul_look(root: Node3D, player_index: int) -> void:
	if root == null or not is_instance_valid(root):
		return
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		# 元の見た目（remove_ghost_soul_look で戻す）。幽霊のシェーダーのときは覚え直さない。
		if not is_ghost_soul_look(mesh_instance) and not _is_ghost_solid_look(mesh_instance):
			mesh_instance.set_meta(GHOST_ORIGINAL_LOOK_META, {
				"override": mesh_instance.material_override, "shadow": mesh_instance.cast_shadow})
		if not mesh_instance.has_meta(&"ghost_soul_material"):
			_prepare_ghost_rider_materials(mesh_instance, player_index)
		mesh_instance.material_override = mesh_instance.get_meta(&"ghost_soul_material")
	var aura := root.find_child("GhostAura", true, false) as GPUParticles3D
	var glow := root.find_child("GhostGlow", true, false) as Light3D
	if aura == null and glow == null:
		_add_ghost_rider_aura(root, player_index)
		return
	if aura != null:
		aura.visible = true
		aura.emitting = true
	if glow != null:
		glow.visible = true


## 幽霊の姿をやめて、apply_ghost_soul_look の前の見た目へ戻す（サドンデスへ行くときに体が戻る。
## docs/sudden_death_v2/ghost_revive.md）。昇る光の粒と淡い灯りも消す。
static func remove_ghost_soul_look(root: Node3D) -> void:
	if root == null or not is_instance_valid(root):
		return
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		restore_ghost_soul_mesh(node as MeshInstance3D)
	var aura := root.find_child("GhostAura", true, false) as GPUParticles3D
	if aura != null:
		aura.emitting = false
		aura.visible = false
	var glow := root.find_child("GhostGlow", true, false) as Light3D
	if glow != null:
		glow.visible = false


## 部品 1 つだけ元の見た目へ戻す（幽霊の体へ部位が 1 つずつはまるとき）。幽霊の姿でなければ何もしない。
static func restore_ghost_soul_mesh(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance == null or not mesh_instance.has_meta(GHOST_ORIGINAL_LOOK_META):
		return
	if not is_ghost_soul_look(mesh_instance) and not _is_ghost_solid_look(mesh_instance):
		return
	var original: Dictionary = mesh_instance.get_meta(GHOST_ORIGINAL_LOOK_META)
	mesh_instance.material_override = original.get("override") as Material
	mesh_instance.cast_shadow = int(original.get("shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_ON))


static func _is_ghost_solid_look(mesh_instance: MeshInstance3D) -> bool:
	return (
		mesh_instance != null
		and mesh_instance.has_meta(&"ghost_solid_material")
		and mesh_instance.material_override == mesh_instance.get_meta(&"ghost_solid_material")
	)


## 幽霊の姿（apply_ghost_soul_look・GOSTRIDER の魂）になっている部品か。
static func is_ghost_soul_look(mesh_instance: MeshInstance3D) -> bool:
	return (
		mesh_instance != null
		and mesh_instance.has_meta(&"ghost_soul_material")
		and mesh_instance.material_override == mesh_instance.get_meta(&"ghost_soul_material")
	)


## 練習（docs/new_tutorial/phase4_design.md 2.3）：その人の死んだ見た目（爆散の破片・ラグドール・隠した体と帽子・
## 投げ縄で隠した印・結果の爆散・姿勢の受け渡し）を全部消し、次のフレームから普通に立って見えるようにする。
## ゲームの状態は変えない（game_state.practice_revive などのあとに、ゲーム画面が呼ぶ）。
func practice_reset_player(player_index: int) -> void:
	var is_p1 := player_index == 1
	if not is_p1 and player_index != 2:
		return
	var parts: Dictionary = p1_parts if is_p1 else p2_parts
	var exploded := (
		(_p1_exploding or _p1_result_exploded or not _p1_explosion_bodies.is_empty()) if is_p1
		else (_p2_exploding or _p2_result_exploded or not _p2_explosion_bodies.is_empty())
	)
	_pose_handoffs.erase(player_index)
	lasso_hidden_mask &= ~(1 if is_p1 else 2)
	_practice_bite_elapsed[player_index - 1] = 0.0
	if is_p1:
		_p1_exploding = false
		_p1_result_exploded = false
		_p1_result_explosion_elapsed = 0.0
		_teardown_ragdoll(_p1_ragdoll)
		_p1_ragdoll = {}
		_p1_driver = null
	else:
		_p2_exploding = false
		_p2_result_exploded = false
		_p2_result_explosion_elapsed = 0.0
		_teardown_ragdoll(_p2_ragdoll)
		_p2_ragdoll = {}
		_p2_driver = null
	_clear_explosion_bodies(is_p1)
	if parts.is_empty():
		return
	# 爆散で隠した帽子のメッシュは戻らないので、帽子を作り直す（壁のラグドールは _teardown_ragdoll が戻す）。
	var hat_id := _p1_hat_id if is_p1 else _p2_hat_id
	if exploded and hat_id != HatData.HAT_NONE:
		_set_hat_for_parts(parts, hat_id, is_p1)
	_set_parts_visible(parts, true)
	_set_hat_visible(is_p1, true)
	_set_rig_scenes_visible(is_p1, true)


## 練習（MatchRules.Ocean.REPORT_AFTER_BITE）でかまれた人は、戻されるまで爆散したまま見せる（本編のサメのアウトと同じ見た目）。
func _hold_practice_bite(is_p1: bool, gs: QuizGameState) -> void:
	var player_index := 1 if is_p1 else 2
	begin_ocean_shark_explosion(player_index, gs)
	_set_parts_visible(p1_parts if is_p1 else p2_parts, false)
	_set_hat_visible(is_p1, false)
	_practice_bite_elapsed[player_index - 1] += get_process_delta_time()
	if not (_p1_explosion_bodies if is_p1 else _p2_explosion_bodies).is_empty():
		_update_explosion(is_p1, _practice_bite_elapsed[player_index - 1], true)


func reset_result_presentation() -> void:
	lasso_hidden_mask = 0
	var p1_was_exploded := _p1_result_exploded or _p1_exploding or not _p1_explosion_bodies.is_empty()
	var p2_was_exploded := _p2_result_exploded or _p2_exploding or not _p2_explosion_bodies.is_empty()
	_p1_result_exploded = false
	_p2_result_exploded = false
	_p1_result_explosion_elapsed = 0.0
	_p2_result_explosion_elapsed = 0.0
	_p1_exploding = false
	_p2_exploding = false
	_clear_explosion_bodies(true)
	_clear_explosion_bodies(false)
	_set_parts_visible(p1_parts, true)
	if p1_was_exploded:
		_rebuild_hat_after_explosion(true)
	_set_hat_visible(true, true)
	_set_rig_scenes_visible(true, true)
	if not p2_parts.is_empty():
		_set_parts_visible(p2_parts, true)
		if p2_was_exploded:
			_rebuild_hat_after_explosion(false)
		_set_hat_visible(false, true)
		_set_rig_scenes_visible(false, true)


## 爆散（_init_explosion）で隠した帽子のメッシュは _set_hat_visible では戻らないので、帽子を作り直す
## （practice_reset_player と同じ）。サメに食べられた・海で沈んだ・結果発表で爆散したあとに生き返ったとき。
## メッシュを一律に表示へ戻すと、帽子によってはもとから隠しているメッシュまで見えてしまうので作り直す。
func _rebuild_hat_after_explosion(is_p1: bool) -> void:
	var parts := p1_parts if is_p1 else p2_parts
	var hat_id := _p1_hat_id if is_p1 else _p2_hat_id
	if parts.is_empty() or hat_id == HatData.HAT_NONE:
		return
	_set_hat_for_parts(parts, hat_id, is_p1)


func _exit_tree() -> void:
	# 爆発デブリは get_parent() 配下(別ツリー)に生成されるため、明示解放しないと
	# このノード破棄時に孤児として残存リークする。
	_clear_explosion_bodies(true)
	_clear_explosion_bodies(false)
	cancel_intro_drops()
	_teardown_ragdoll(_p1_ragdoll)
	_teardown_ragdoll(_p2_ragdoll)
	# 被弾のラグドールも別ツリー（メニュー背景は、復活のたびにこのノードだけを作り直す）。
	# 帽子は体ごと消えるので、付け根へは戻さない（ツリーを出る途中の付け替えを避ける）。
	for state: Dictionary in _ghost_hit_ragdolls.values():
		var container: Variant = (state.get("ragdoll", {}) as Dictionary).get("container")
		if is_instance_valid(container):
			(container as Node).queue_free()
	_ghost_hit_ragdolls.clear()


func _load_mixamo_rig(gs: QuizGameState) -> void:
	var loader := Callable(self, "_load_fbx_scene")
	var p1_slots: Array[int] = [1, 2, 3]
	var p2_slots: Array[int] = [1, 2, 3]
	if gs:
		p1_slots = gs.p1_emote_slots
		p2_slots = gs.p2_emote_slots
	_apply_emote_rig_slots(p1_slots, p2_slots, loader)


func reload_emote_rigs(p1_slots: Array[int], p2_slots: Array[int]) -> void:
	_clear_rig_scene_nodes()
	_p1_rig = AnimationRig.new("P1")
	_p2_rig = AnimationRig.new("P2")
	_apply_emote_rig_slots(p1_slots, p2_slots, Callable(self, "_load_fbx_scene"))


func _is_emote_locked(gs: QuizGameState, is_p2: bool) -> bool:
	return gs.p2_emote_lock_timer > 0.0 if is_p2 else gs.p1_emote_lock_timer > 0.0


func start_thriller_sequence(is_p2: bool) -> void:
	var rig := _p2_rig if is_p2 else _p1_rig
	rig.start_thriller_sequence()


func reset_thriller_sequence(is_p2: bool) -> void:
	var rig := _p2_rig if is_p2 else _p1_rig
	rig.reset_thriller_sequence()


func get_loaded_emote_ids(is_p2: bool) -> Array[int]:
	var rig := _p2_rig if is_p2 else _p1_rig
	return rig.loaded_emotes.duplicate()


func ensure_emote_playback(is_p2: bool, emote_id: int) -> void:
	var rig := _p2_rig if is_p2 else _p1_rig
	if not rig.is_rigged:
		return
	var norm := EmoteData.normalize_emote_id(emote_id)
	if EmoteData.is_thriller_emote(norm):
		if not rig.is_thriller_locked():
			rig.start_thriller_sequence()
		return
	var idx := rig.loaded_emotes.find(norm)
	if idx < 0 or idx >= AnimationRig.EMOTE_RIG_SLOTS.size():
		return
	rig.play_slot(AnimationRig.EMOTE_RIG_SLOTS[idx], true)


func _clear_rig_scene_nodes() -> void:
	for child in get_children():
		var n := str(child.name)
		if n.begins_with("P1") or n.begins_with("P2"):
			# 先に外してから解放する。queue_free だけだとフレームの終わりまで残り、すぐ後に作る同じ名前の
			# 新しいリグが「@Node3D@…」の仮名になって、次の読み直しで見つけられず解放されずにたまっていく。
			remove_child(child)
			child.queue_free()


func _apply_p1_rig_animation_fallback(gs: QuizGameState, is_active: bool, walk_phase: float, speed_ratio: float) -> void:
	var emote_lock := _is_emote_locked(gs, false)
	if emote_lock and gs.p1_emote > 0:
		if _p1_rig.select_animation(
			gs.player_y, false, gs.p1_emote, false, is_active, false, true
		):
			_apply_skeleton_pose(p1_parts, _p1_rig.active_skeleton, _p1_rig.active_bone_indices, _p1_rig.mirror_x)
		else:
			_animate_emote(p1_parts, gs.p1_emote, false)
		return
	if (gs.player_y > 0.01 or gs.p1_jump_trigger) and not (emote_lock and gs.p1_emote > 0):
		_animate_skeleton(p1_parts, gs.player_y, gs.player_vel_y, is_active, walk_phase, false, 0)
		return
	if _p1_rig.select_animation(
		gs.player_y, gs.p1_jump_trigger, gs.p1_emote if emote_lock else 0,
		gs.p1_moving_back, is_active, _p1_rig.is_jump_playing(), emote_lock
	):
		_apply_skeleton_pose(p1_parts, _p1_rig.active_skeleton, _p1_rig.active_bone_indices, _p1_rig.mirror_x)
		var run_ap := _p1_rig.aps[AnimationRig.SLOT_RUN] as AnimationPlayer
		if run_ap and run_ap.is_playing():
			run_ap.speed_scale = clampf(speed_ratio * gs.p1_run_anim_speed_mult, 0.3, 6.0)
	else:
		_animate_skeleton(p1_parts, gs.player_y, gs.player_vel_y, is_active, walk_phase, false, 0)


func _apply_p2_rig_animation_fallback(gs: QuizGameState, is_active: bool, walk_phase: float, speed_ratio: float) -> void:
	var emote_lock := _is_emote_locked(gs, true)
	if emote_lock and gs.p2_emote > 0:
		if _p2_rig.select_animation(
			gs.player2_y, false, gs.p2_emote, false, is_active, false, true
		):
			_apply_skeleton_pose(p2_parts, _p2_rig.active_skeleton, _p2_rig.active_bone_indices, _p2_rig.mirror_x)
		else:
			_animate_emote(p2_parts, gs.p2_emote, true)
		return
	if (gs.player2_y > 0.01 or gs.p2_jump_trigger) and not (emote_lock and gs.p2_emote > 0):
		_animate_skeleton(p2_parts, gs.player2_y, gs.player2_vel_y, is_active, walk_phase * 1.1, true, 0)
		return
	if _p2_rig.select_animation(
		gs.player2_y, gs.p2_jump_trigger, gs.p2_emote if emote_lock else 0,
		gs.p2_moving_back, is_active, _p2_rig.is_jump_playing(), emote_lock
	):
		_apply_skeleton_pose(p2_parts, _p2_rig.active_skeleton, _p2_rig.active_bone_indices, _p2_rig.mirror_x)
		var run_ap := _p2_rig.aps[AnimationRig.SLOT_RUN] as AnimationPlayer
		if run_ap and run_ap.is_playing():
			run_ap.speed_scale = clampf(speed_ratio * gs.p2_run_anim_speed_mult, 0.3, 6.0)
	else:
		_animate_skeleton(p2_parts, gs.player2_y, gs.player2_vel_y, is_active, walk_phase * 1.1, true, 0)


func _apply_emote_rig_slots(p1_slots: Array[int], p2_slots: Array[int], loader: Callable) -> void:
	_p1_rig.load_all(self, loader, p1_slots)
	_p2_rig.load_all(self, loader, p2_slots)
	if _p1_rig.is_rigged or _p2_rig.is_rigged:
		print("[RIG] Rig mode ENABLED for active players")
	else:
		print("[RIG] No FBX loaded - procedural mode")

func _load_fbx_scene(path: String, node_name: String) -> Variant:
	"""FBX繝輔ぃ繧､繝ｫ繧堤峡遶九す繝ｼ繝ｳ縺ｨ縺励※隱ｭ縺ｿ霎ｼ縺ｿ縲√せ繧ｱ繝ｫ繝医Φ繝ｻAP繝ｻ鬪ｨ繧､繝ｳ繝・ャ繧ｯ繧ｹ繧定ｿ斐☆"""
	if not ResourceLoader.exists(path):
		print("[RIG] File not found: ", path)
		return null
	var scene = load(path) as PackedScene
	if not scene:
		print("[RIG] Failed to load: ", path)
		return null
	
	var node = scene.instantiate()
	node.name = node_name
	add_child(node)
	
	# Skeleton3D 繧呈爾縺・
	var skeleton: Skeleton3D = null
	for child in node.find_children("*", "Skeleton3D", true, false):
		skeleton = child as Skeleton3D
		break
	if not skeleton:
		print("[RIG] No Skeleton3D in: ", path)
		node.queue_free()
		return null
	
	print("[RIG] [", node_name, "] Skeleton found, bones: ", skeleton.get_bone_count())
	
	# 繝｡繝・す繝･繧帝撼陦ｨ遉ｺ
	for child in node.find_children("*", "MeshInstance3D", true, false):
		child.hide()
	
	# AnimationPlayer 繧呈爾縺・
	var ap: AnimationPlayer = null
	for child in node.find_children("*", "AnimationPlayer", true, false):
		ap = child as AnimationPlayer
		break
	if not ap:
		print("[RIG] No AnimationPlayer in: ", path)
		node.queue_free()
		return null
	
	# Dedicated ladder rigs select the authored CC0 Interact clip. Other rigs keep
	# the established Mixamo/highest-track selection contract.
	var preferred_animation := ""
	if node_name.ends_with("LadderGrabRig"):
		preferred_animation = "Interact"
	elif node_name.ends_with("Ual2Rig"):
		preferred_animation = "Slide_Start"
	var anim_name := ""
	var max_tracks := -1
	for lib_name in ap.get_animation_library_list():
		var lib = ap.get_animation_library(lib_name)
		for a_name in lib.get_animation_list():
			var full: String = ("%s/%s" % [lib_name, a_name]) if not String(lib_name).is_empty() else String(a_name)
			var anim = lib.get_animation(a_name)
			var tracks_count = anim.get_track_count()
			if preferred_animation.is_empty() or String(a_name) == preferred_animation:
				print("[RIG]   [", node_name, "] Anim: ", full, " (tracks: ", tracks_count, ", len: ", anim.length, ")")
			
			if not preferred_animation.is_empty() and String(a_name) == preferred_animation:
				anim_name = full
				max_tracks = 10000
			elif max_tracks < 10000 and "mixamo_com" in a_name:
				anim_name = full
				max_tracks = 9999 # 蠑ｷ蛻ｶ逧・↓譛蜆ｪ蜈・
			elif max_tracks < 9999 and tracks_count > max_tracks:
				max_tracks = tracks_count
				if anim_name == "" or not ("mixamo_com" in anim_name):
					anim_name = full
					
	if anim_name != "":
		var anim = ap.get_animation(anim_name)
		if anim:
			var duplicated_anim = anim.duplicate()
			duplicated_anim.loop_mode = Animation.LOOP_LINEAR
			
			var split_idx = anim_name.find("/")
			var lib_name = ""
			var real_anim_name = anim_name
			if split_idx != -1:
				lib_name = anim_name.substr(0, split_idx)
				real_anim_name = anim_name.substr(split_idx + 1)
			
			var lib = ap.get_animation_library(lib_name)
			if lib:
				lib.add_animation(real_anim_name, duplicated_anim)
				print("[RIG]   [", node_name, "] Duplicated animation and set loop_mode: ", anim_name)
	
	# 鬪ｨ繧､繝ｳ繝・ャ繧ｯ繧ｹ繧偵く繝｣繝・す繝･
	var bone_indices := {}
	var candidates: Dictionary = {
		"hips": ["Hips", "mixamorig:Hips", "mixamorig_Hips", "pelvis"],
		"spine": ["Spine1", "mixamorig:Spine1", "Spine", "mixamorig:Spine", "mixamorig_Spine1", "mixamorig_Spine", "spine_02", "spine_01"],
		"neck": ["Neck", "mixamorig:Neck", "mixamorig_Neck", "neck_01"],
		"head": ["Head", "mixamorig:Head", "mixamorig_Head"],
		"l_upper_arm": ["LeftUpperArm", "mixamorig:LeftArm", "mixamorig_LeftArm", "upperarm_l"],
		"l_lower_arm": ["LeftLowerArm", "mixamorig:LeftForeArm", "mixamorig_LeftForeArm", "lowerarm_l"],
		"l_hand": ["LeftHand", "mixamorig:LeftHand", "mixamorig_LeftHand", "hand_l"],
		"r_upper_arm": ["RightUpperArm", "mixamorig:RightArm", "mixamorig_RightArm", "upperarm_r"],
		"r_lower_arm": ["RightLowerArm", "mixamorig:RightForeArm", "mixamorig_RightForeArm", "lowerarm_r"],
		"r_hand": ["RightHand", "mixamorig:RightHand", "mixamorig_RightHand", "hand_r"],
		"l_upper_leg": ["LeftUpperLeg", "mixamorig:LeftUpLeg", "mixamorig_LeftUpLeg", "thigh_l"],
		"l_lower_leg": ["LeftLowerLeg", "mixamorig:LeftLeg", "mixamorig_LeftLeg", "calf_l"],
		"l_foot": ["LeftFoot", "mixamorig:LeftFoot", "mixamorig_LeftFoot", "foot_l"],
		"l_toe": ["LeftToeBase", "mixamorig:LeftToeBase", "mixamorig_LeftToeBase", "ball_l"],
		"r_upper_leg": ["RightUpperLeg", "mixamorig:RightUpLeg", "mixamorig_RightUpLeg", "thigh_r"],
		"r_lower_leg": ["RightLowerLeg", "mixamorig:RightLeg", "mixamorig_RightLeg", "calf_r"],
		"r_foot": ["RightFoot", "mixamorig:RightFoot", "mixamorig_RightFoot", "foot_r"],
		"r_toe": ["RightToeBase", "mixamorig:RightToeBase", "mixamorig_RightToeBase", "ball_r"],
		
		# Fingers (Left)
		"l_thumb_prox": ["LeftThumbMetacarpal", "mixamorig:LeftHandThumb1", "mixamorig_LeftHandThumb1", "LeftHandThumb1", "thumb_01_l"],
		"l_thumb_dist": ["LeftThumbProximal", "mixamorig:LeftHandThumb2", "mixamorig_LeftHandThumb2", "LeftHandThumb2", "thumb_02_l"],
		"l_index_prox": ["LeftIndexProximal", "mixamorig:LeftHandIndex1", "mixamorig_LeftHandIndex1", "LeftHandIndex1", "index_01_l"],
		"l_index_mid": ["LeftIndexIntermediate", "mixamorig:LeftHandIndex2", "mixamorig_LeftHandIndex2", "LeftHandIndex2", "index_02_l"],
		"l_index_dist": ["LeftIndexDistal", "mixamorig:LeftHandIndex3", "mixamorig_LeftHandIndex3", "LeftHandIndex3", "index_03_l"],
		"l_middle_prox": ["LeftMiddleProximal", "mixamorig:LeftHandMiddle1", "mixamorig_LeftHandMiddle1", "LeftHandMiddle1", "middle_01_l"],
		"l_middle_mid": ["LeftMiddleIntermediate", "mixamorig:LeftHandMiddle2", "mixamorig_LeftHandMiddle2", "LeftHandMiddle2", "middle_02_l"],
		"l_middle_dist": ["LeftMiddleDistal", "mixamorig:LeftHandMiddle3", "mixamorig_LeftHandMiddle3", "LeftHandMiddle3", "middle_03_l"],
		"l_ring_prox": ["LeftRingProximal", "mixamorig:LeftHandRing1", "mixamorig_LeftHandRing1", "LeftHandRing1", "ring_01_l"],
		"l_ring_mid": ["LeftRingIntermediate", "mixamorig:LeftHandRing2", "mixamorig_LeftHandRing2", "LeftHandRing2", "ring_02_l"],
		"l_ring_dist": ["LeftRingDistal", "mixamorig:LeftHandRing3", "mixamorig_LeftHandRing3", "LeftHandRing3", "ring_03_l"],
		"l_pinky_prox": ["LeftLittleProximal", "mixamorig:LeftHandPinky1", "mixamorig_LeftHandPinky1", "LeftHandPinky1", "pinky_01_l"],
		"l_pinky_mid": ["LeftLittleIntermediate", "mixamorig:LeftHandPinky2", "mixamorig_LeftHandPinky2", "LeftHandPinky2", "pinky_02_l"],
		"l_pinky_dist": ["LeftLittleDistal", "mixamorig:LeftHandPinky3", "mixamorig_LeftHandPinky3", "LeftHandPinky3", "pinky_03_l"],
		
		# Fingers (Right)
		"r_thumb_prox": ["RightThumbMetacarpal", "mixamorig:RightHandThumb1", "mixamorig_RightHandThumb1", "RightHandThumb1", "thumb_01_r"],
		"r_thumb_dist": ["RightThumbProximal", "mixamorig:RightHandThumb2", "mixamorig_RightHandThumb2", "RightHandThumb2", "thumb_02_r"],
		"r_index_prox": ["RightIndexProximal", "mixamorig:RightHandIndex1", "mixamorig_RightHandIndex1", "RightHandIndex1", "index_01_r"],
		"r_index_mid": ["RightIndexIntermediate", "mixamorig:RightHandIndex2", "mixamorig_RightHandIndex2", "RightHandIndex2", "index_02_r"],
		"r_index_dist": ["RightIndexDistal", "mixamorig:RightHandIndex3", "mixamorig_RightHandIndex3", "RightHandIndex3", "index_03_r"],
		"r_middle_prox": ["RightMiddleProximal", "mixamorig:RightHandMiddle1", "mixamorig_RightHandMiddle1", "RightHandMiddle1", "middle_01_r"],
		"r_middle_mid": ["RightMiddleIntermediate", "mixamorig:RightHandMiddle2", "mixamorig_RightHandMiddle2", "RightHandMiddle2", "middle_02_r"],
		"r_middle_dist": ["RightMiddleDistal", "mixamorig:RightHandMiddle3", "mixamorig_RightHandMiddle3", "RightHandMiddle3", "middle_03_r"],
		"r_ring_prox": ["RightRingProximal", "mixamorig:RightHandRing1", "mixamorig_RightHandRing1", "RightHandRing1", "ring_01_r"],
		"r_ring_mid": ["RightRingIntermediate", "mixamorig:RightHandRing2", "mixamorig_RightHandRing2", "RightHandRing2", "ring_02_r"],
		"r_ring_dist": ["RightRingDistal", "mixamorig:RightHandRing3", "mixamorig_RightHandRing3", "RightHandRing3", "ring_03_r"],
		"r_pinky_prox": ["RightLittleProximal", "mixamorig:RightHandPinky1", "mixamorig_RightHandPinky1", "RightHandPinky1", "pinky_01_r"],
		"r_pinky_mid": ["RightLittleIntermediate", "mixamorig:RightHandPinky2", "mixamorig_RightHandPinky2", "RightHandPinky2", "pinky_02_r"],
		"r_pinky_dist": ["RightLittleDistal", "mixamorig:RightHandPinky3", "mixamorig_RightHandPinky3", "RightHandPinky3", "pinky_03_r"]
	}
	for key in candidates.keys():
		for cand in candidates[key]:
			var idx = skeleton.find_bone(cand)
			if idx != -1:
				bone_indices[key] = idx
				break
		if bone_indices.has(key):
			continue
		# Mixamo can number its namespace (for example mixamorig7_Hips).
		# Match the stable bone-name suffix so separately exported FBX clips retarget correctly.
		for cand in candidates[key]:
			var suffix: String = String(cand).replace("mixamorig:", "").replace("mixamorig_", "")
			for bone_idx: int in range(skeleton.get_bone_count()):
				var bone_name: String = skeleton.get_bone_name(bone_idx)
				if bone_name == suffix or bone_name.ends_with(":" + suffix) or bone_name.ends_with("_" + suffix):
					bone_indices[key] = bone_idx
					break
			if bone_indices.has(key):
				break
	print("[RIG]   [", node_name, "] Mapped ", bone_indices.size(), "/", candidates.size(), " bones")
	
	return {
		"node": node,
		"skeleton": skeleton,
		"anim_player": ap,
		"bone_indices": bone_indices,
		"anim_name": anim_name
	}

func _import_anim_fbx(path: String, lib_name: String) -> String:
	return ""

# 髫主ｱ､讒矩縺ｮ讒狗ｯ・
func _build_player_skeleton(is_p1: bool, parent_node: Node3D) -> Dictionary:
	var body_col: Color = P1_BODY if is_p1 else P2_BODY
	var head_col: Color = P1_HEAD if is_p1 else P2_HEAD
	var limb_col: Color = P1_LIMB if is_p1 else P2_LIMB

	var parts := {}

	# Pelvis (Root for all animations)
	var pelvis = Node3D.new()
	pelvis.name = "Pelvis"
	pelvis.position = Vector3(0, BASE_Y + 0.9, 0)
	parent_node.add_child(pelvis)
	parts["pelvis"] = pelvis

	# Lower Torso (hip/belly area)
	# むね（upper_torso）と重なる部分の面が同じ奥行きにならないよう、5mm だけ細く・薄くする
	# （むねとこしを違う色にしたとき、重なりがちらついて縞に見えるのを防ぐ）。
	var lower_torso = _create_box(Vector3(0.375, 0.22, 0.215), body_col)
	lower_torso.position = Vector3(0, 0.15, 0)
	pelvis.add_child(lower_torso)
	parts["lower_torso"] = lower_torso

	# Spine pivot (between lower and upper torso) 窶・enables upper body twist
	var spine = Node3D.new()
	spine.name = "Spine"
	spine.position = Vector3(0, 0.30, 0)
	pelvis.add_child(spine)
	parts["spine"] = spine

	# Upper Torso (chest) 窶・child of spine
	var upper_torso = _create_box(Vector3(0.38, 0.26, 0.22), body_col)
	upper_torso.position = Vector3(0, 0.18, 0)
	spine.add_child(upper_torso)
	parts["upper_torso"] = upper_torso

	# Neck pivot 窶・child of spine
	var neck = Node3D.new()
	neck.name = "Neck"
	neck.position = Vector3(0, 0.42, 0)
	spine.add_child(neck)
	parts["neck"] = neck

	# Head pivot 窶・child of neck
	var head_pivot = Node3D.new()
	head_pivot.position = Vector3(0, 0.03, 0)
	neck.add_child(head_pivot)
	parts["head_pivot"] = head_pivot

	var head = _create_box(Vector3(0.22, 0.22, 0.22), head_col)
	head.position = Vector3(0, 0.22, 0)
	head_pivot.add_child(head)
	parts["head"] = head

	# Hat mount point (top of head)
	var hat_mount = Node3D.new()
	hat_mount.name = "HatMount"
	hat_mount.position = Vector3(0, 0.44, 0)
	head_pivot.add_child(hat_mount)
	parts["hat_mount"] = hat_mount

	# --- Left Arm (child of spine for upper body twist) ---
	var l_shoulder = Node3D.new()
	l_shoulder.position = Vector3(-0.52, 0.35, 0)
	spine.add_child(l_shoulder)
	parts["l_shoulder"] = l_shoulder

	var l_upp_arm = _create_box(Vector3(0.12, 0.26, 0.12), limb_col)
	l_upp_arm.position = Vector3(0, -0.20, 0)
	l_shoulder.add_child(l_upp_arm)
	parts["l_upp_arm"] = l_upp_arm

	var l_elbow = Node3D.new()
	l_elbow.position = Vector3(0, -0.40, 0)
	l_shoulder.add_child(l_elbow)
	parts["l_elbow"] = l_elbow

	var l_low_arm = _create_box(Vector3(0.12, 0.26, 0.12), limb_col)
	l_low_arm.position = Vector3(0, -0.20, 0)
	l_elbow.add_child(l_low_arm)
	parts["l_low_arm"] = l_low_arm

	# Left Wrist + Hand
	var l_wrist = Node3D.new()
	l_wrist.position = Vector3(0, -0.40, 0)
	l_elbow.add_child(l_wrist)
	parts["l_wrist"] = l_wrist

	var l_hand_data = _create_detailed_hand(limb_col, true, parts, "l_")
	var l_hand = l_hand_data["root"]
	l_wrist.add_child(l_hand)
	parts["l_hand"] = l_hand

	# --- Right Arm (child of spine) ---
	var r_shoulder = Node3D.new()
	r_shoulder.position = Vector3(0.52, 0.35, 0)
	spine.add_child(r_shoulder)
	parts["r_shoulder"] = r_shoulder

	var r_upp_arm = _create_box(Vector3(0.12, 0.26, 0.12), limb_col)
	r_upp_arm.position = Vector3(0, -0.20, 0)
	r_shoulder.add_child(r_upp_arm)
	parts["r_upp_arm"] = r_upp_arm

	var r_elbow = Node3D.new()
	r_elbow.position = Vector3(0, -0.40, 0)
	r_shoulder.add_child(r_elbow)
	parts["r_elbow"] = r_elbow

	var r_low_arm = _create_box(Vector3(0.12, 0.26, 0.12), limb_col)
	r_low_arm.position = Vector3(0, -0.20, 0)
	r_elbow.add_child(r_low_arm)
	parts["r_low_arm"] = r_low_arm

	# Right Wrist + Hand
	var r_wrist = Node3D.new()
	r_wrist.position = Vector3(0, -0.40, 0)
	r_elbow.add_child(r_wrist)
	parts["r_wrist"] = r_wrist

	var r_hand_data = _create_detailed_hand(limb_col, false, parts, "r_")
	var r_hand = r_hand_data["root"]
	r_wrist.add_child(r_hand)
	parts["r_hand"] = r_hand

	# --- Left Leg ---
	var l_hip = Node3D.new()
	l_hip.position = Vector3(-0.22, 0.0, 0)
	pelvis.add_child(l_hip)
	parts["l_hip"] = l_hip

	var l_thigh = _create_box(Vector3(0.18, 0.285, 0.18), limb_col)
	l_thigh.position = Vector3(0, -0.225, 0)
	l_hip.add_child(l_thigh)
	parts["l_thigh"] = l_thigh

	var l_knee = Node3D.new()
	l_knee.position = Vector3(0, -0.45, 0)
	l_hip.add_child(l_knee)
	parts["l_knee"] = l_knee

	var l_calf = _create_box(Vector3(0.16, 0.285, 0.16), limb_col)
	l_calf.position = Vector3(0, -0.225, 0)
	l_knee.add_child(l_calf)
	parts["l_calf"] = l_calf

	# Left Ankle + Foot + Toe
	var l_ankle = Node3D.new()
	l_ankle.position = Vector3(0, -0.45, 0)
	l_knee.add_child(l_ankle)
	parts["l_ankle"] = l_ankle

	var l_foot = _create_box(Vector3(0.14, 0.06, 0.22), limb_col)
	l_foot.position = Vector3(0, -0.06, 0.05)
	l_ankle.add_child(l_foot)
	parts["l_foot"] = l_foot

	var l_toe = Node3D.new()
	l_toe.position = Vector3(0, -0.06, 0.22)
	l_ankle.add_child(l_toe)
	parts["l_toe"] = l_toe

	var l_toe_mesh = _create_box(Vector3(0.12, 0.04, 0.08), limb_col)
	l_toe_mesh.position = Vector3(0, -0.02, 0.04)
	l_toe.add_child(l_toe_mesh)
	parts["l_toe_mesh"] = l_toe_mesh

	# --- Right Leg ---
	var r_hip = Node3D.new()
	r_hip.position = Vector3(0.22, 0.0, 0)
	pelvis.add_child(r_hip)
	parts["r_hip"] = r_hip

	var r_thigh = _create_box(Vector3(0.18, 0.285, 0.18), limb_col)
	r_thigh.position = Vector3(0, -0.225, 0)
	r_hip.add_child(r_thigh)
	parts["r_thigh"] = r_thigh

	var r_knee = Node3D.new()
	r_knee.position = Vector3(0, -0.45, 0)
	r_hip.add_child(r_knee)
	parts["r_knee"] = r_knee

	var r_calf = _create_box(Vector3(0.16, 0.285, 0.16), limb_col)
	r_calf.position = Vector3(0, -0.225, 0)
	r_knee.add_child(r_calf)
	parts["r_calf"] = r_calf

	# Right Ankle + Foot + Toe
	var r_ankle = Node3D.new()
	r_ankle.position = Vector3(0, -0.45, 0)
	r_knee.add_child(r_ankle)
	parts["r_ankle"] = r_ankle

	var r_foot = _create_box(Vector3(0.14, 0.06, 0.22), limb_col)
	r_foot.position = Vector3(0, -0.06, 0.05)
	r_ankle.add_child(r_foot)
	parts["r_foot"] = r_foot

	var r_toe = Node3D.new()
	r_toe.position = Vector3(0, -0.06, 0.22)
	r_ankle.add_child(r_toe)
	parts["r_toe"] = r_toe

	var r_toe_mesh = _create_box(Vector3(0.12, 0.04, 0.08), limb_col)
	r_toe_mesh.position = Vector3(0, -0.02, 0.04)
	r_toe.add_child(r_toe_mesh)
	parts["r_toe_mesh"] = r_toe_mesh

	# Add all meshes to a list for easy vis clipping / explosion
	var m_list: Array[MeshInstance3D] = [
		lower_torso, upper_torso, head,
		l_upp_arm, l_low_arm,
		r_upp_arm, r_low_arm,
		l_thigh, l_calf, l_foot, l_toe_mesh,
		r_thigh, r_calf, r_foot, r_toe_mesh
	]
	
	for m in l_hand_data["meshes"]:
		m_list.append(m)
	for m in r_hand_data["meshes"]:
		m_list.append(m)
		
	parts["meshes"] = m_list
	parts["hat_meshes"] = []  # Populated when hat is set
	# 各メッシュのパーツを覚え、スロットの標準色で塗っておく。
	PlayerSkinRig.prepare_parts(parts)
	PlayerSkinRig.apply(parts, {}, 1 if is_p1 else 2)

	return parts

func _create_box(half_extents: Vector3, color: Color) -> MeshInstance3D:
	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = half_extents * 2.0
	mesh_inst.mesh = box

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.7
	mat.metallic = 0.1
	mesh_inst.material_override = mat
	ToonPresets.remember_base_color(mesh_inst, color)

	return mesh_inst

var _run_phase: float = 0.0

func _process(dt: float) -> void:
	_time += dt
	_update_intro_get_ups(dt)
	_update_intro_idles(dt)
	var gs = QuizManager.game_state
	var speed: float = gs._active_wall_speed if gs else 3.5
	var mult := 1.0
	# オンラインでは自分のキーが相手の走りまで速めないよう、キーボードを直接見ない。
	if Input.is_key_pressed(KEY_W) and not (gs and gs.net_online):
		mult = 2.0
	_run_phase += dt * 8.0 * (speed / 3.5) * mult


## 黒画面中にプレイヤー表示モデルと選択中の帽子を実体化する。
## ゲーム状態やアニメーションは進めず、初回表示時の生成負荷だけを前倒しする。
func prepare_for_loading(gs: QuizGameState) -> void:
	_restore_health_pose()
	if gs == null:
		return
	_sync_player_model_count(gs)
	set_hat(1, gs.p1_hat)
	set_toon_preset(1, ToonPresets.resolve_player_preset(gs, 1))
	if gs.num_players >= 2:
		set_hat(2, gs.p2_hat)
		set_toon_preset(2, ToonPresets.resolve_player_preset(gs, 2))
	_sync_skins_from_state(gs)
	# 乗り物のモデルも黒画面のうちに作っておく（試合中に初めて出すと、そのフレームが重くなる）。
	# 凹ませる部品の写しも、ここで作る。
	if not gs.net_online:
		if RideData.active(gs.p1_ride) == RideData.RIDE_MAMACHARI:
			_prepare_ride_rig(1)
		if gs.num_players >= 2 and RideData.active(gs.p2_ride) == RideData.RIDE_MAMACHARI:
			_prepare_ride_rig(2)
	if not has_intro_arrival():
		return
	var count := 2 if gs.num_players >= 2 else 1
	for player_index: int in range(1, count + 1):
		var is_p1 := player_index == 1
		var parts: Dictionary = p1_parts if is_p1 else p2_parts
		_set_parts_visible(parts, false)
		_set_hat_visible(is_p1, false)
		_set_rig_scenes_visible(is_p1, false)


func _sync_player_model_count(gs: QuizGameState) -> void:
	# Ensure P2 is created if needed
	if gs.num_players >= 2 and p2_container == null:
		p2_container = Node3D.new()
		p2_container.name = "Player2"
		add_child(p2_container)
		p2_parts = _build_player_skeleton(false, p2_container)
		_p2_toon_preset_id = -1
		_applied_skin_codes[2] = SKIN_CODE_UNSET
		# P2ラグドールは p2_container.position 確定後に遅延生成する
	if gs.num_players < 2 and p2_container != null:
		# 爆発デブリは別親(get_parent())に在り container 解放では消えないので明示解放。
		# _p2_exploding を残すと再エントリ時に二度目の爆発が初期化されない不具合になる。
		_p2_exploding = false
		_clear_explosion_bodies(false)
		_teardown_ragdoll(_p2_ragdoll)
		_p2_ragdoll = {}
		_p2_driver = null
		p2_container.queue_free()
		p2_container = null
		p2_parts.clear()
		_p2_toon_preset_id = -1
		_applied_skin_codes[2] = SKIN_CODE_UNSET


var _health_pose_restore: Array[Dictionary] = []
var _health_mesh_restore: Array[Dictionary] = []
const WALL_RECOIL_CLIP := "Hit_Chest"
## 弾かれて下がるあいだの足。UAL1 の小走りを逆に回して後ずさりにする。
const WALL_RECOIL_STEP_CLIP := "Jog_Fwd_Loop"
## 後ずさりの1周期（2歩）で下がる距離。足の運びをノックバックの距離に合わせる。
## 走りの歩幅より狭くして、たたらを踏む小刻みな歩数にする。
const WALL_RECOIL_STEP_STRIDE := 1.0
## Hit_Chest を流す時間（秒）。被ダメージ時間はたたらを踏むぶん長いので、のけぞりはこの速さで終える。
const WALL_RECOIL_HIT_TIME := 0.6
const WALL_RECOIL_LEG_PARTS: Array[String] = [
	"l_hip", "l_knee", "l_ankle", "l_toe", "r_hip", "r_knee", "r_ankle", "r_toe",
]
## Hit_Chest に重ねるのけぞりの量（度）。胸が反り、首と頭が遅れてさらに反って弓なりになる。
const WALL_RECOIL_ARCH_SPINE := 34.0
const WALL_RECOIL_ARCH_NECK := 14.0
const WALL_RECOIL_ARCH_HEAD := 18.0
## 弾かれた勢いで投げ出される二の腕の向き。上・体の外側（x は肩のある側へ反転）・少し前。
const WALL_RECOIL_ARM_DIRECTION := Vector3(0.55, 0.75, 0.35)
## たたらを踏むあいだ、バランスを取って横へ広げる二の腕の向き。
const WALL_RECOIL_BALANCE_ARM_DIRECTION := Vector3(0.85, -0.1, 0.35)
## たたらを踏むあいだの上体：後ろへ残る傾き、1歩ごとの前後の揺れ、左右の重心移動（度）。
const WALL_RECOIL_STAGGER_LEAN := 12.0
const WALL_RECOIL_STAGGER_WOBBLE := 7.0
const WALL_RECOIL_STAGGER_SWAY := 6.0
## 弾かれた瞬間に体が浮く高さ（m）と、そのあいだ前へ投げ出す脚の角度（度）。
const WALL_RECOIL_HOP_HEIGHT := 0.13
const WALL_RECOIL_HOP_THIGH := 28.0
const WALL_RECOIL_HOP_KNEE := 40.0

func _restore_health_pose() -> void:
	# Overlays may stack, so undo them newest first.
	for i in range(_health_pose_restore.size() - 1, -1, -1):
		var saved: Dictionary = _health_pose_restore[i]
		if is_instance_valid(saved.node):
			saved.node.transform = saved.transform
	_health_pose_restore.clear()
	for saved: Dictionary in _health_mesh_restore:
		if is_instance_valid(saved.node):
			saved.node.transparency = saved.transparency
	_health_mesh_restore.clear()

func _apply_health_pose(gs: QuizGameState, parts: Dictionary, player_index: int) -> void:
	var alive := gs.p1_alive if player_index == 1 else gs.p2_alive
	var remaining := gs.get_damage_time(player_index)
	var falling := gs.p1_fall_committed or gs.p1_waiting_for_shark if player_index == 1 else gs.p2_fall_committed or gs.p2_waiting_for_shark
	if not gs.uses_hp() or not alive or falling or gs.game_state not in [Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE]:
		return
	if remaining <= 0.0:
		return
	var rig := _p1_rig if player_index == 1 else _p2_rig
	var elapsed := QuizGameState.DAMAGE_FLASH_DURATION - remaining
	_apply_wall_recoil(parts, rig, elapsed)
	var fade := DAMAGE_FLASH_TRANSPARENCY if int(elapsed / 0.075) % 2 == 0 else 0.0
	for mesh: MeshInstance3D in parts.get("meshes", []):
		if not is_instance_valid(mesh):
			continue
		_health_mesh_restore.append({"node": mesh, "transparency": mesh.transparency})
		mesh.transparency = maxf(mesh.transparency, fade)

## Restore this overlay before the next base pose, including interruption/death.
func _capture_health_base(parts: Dictionary) -> Array[Dictionary]:
	var base_pose: Array[Dictionary] = []
	for value: Variant in parts.values():
		if value is Node3D:
			base_pose.append({"node": value, "transform": value.transform})
	_health_pose_restore.append_array(base_pose)
	return base_pose

func _apply_wall_recoil(parts: Dictionary, rig: AnimationRig, elapsed: float) -> void:
	var base_pose := _capture_health_base(parts)
	# The body itself is knocked back by QuizGameState (_knock_back_from_wall); this
	# only poses it. Everything is a function of the damage time, so replays and
	# online guests rebuild the same pose from the synchronized state.
	var duration := QuizGameState.DAMAGE_FLASH_DURATION
	# Half the pose lands on the impact frame itself, so the stride the run had
	# swung forward never shows against the door.
	var weight := smoothstep(-0.03, 0.03, elapsed) * (1.0 - smoothstep(duration - 0.2, duration, elapsed))
	# Legs: the jog run backwards, its phase driven by the distance slid so the feet
	# step back with the body instead of running in place. They take over on the
	# impact frame itself: any of the run's forward stride left there reaches the door.
	# They keep stepping until the stagger has slowed to a stop.
	var legs := {}
	var stop := _wall_knockback_stop_time()
	var leg_weight := 1.0 - smoothstep(stop - 0.25, stop, elapsed)
	# Start half a cycle in: of the phases measured by tests/wall_recoil_runtime.gd
	# this keeps the feet nearest the hips on the impact frame, right at the door.
	var step_ratio := 1.0 - fposmod(_wall_knockback_distance(elapsed) / WALL_RECOIL_STEP_STRIDE + 0.5, 1.0)
	if leg_weight > 0.0 and rig.seek_ual_clip(WALL_RECOIL_STEP_CLIP, step_ratio, AnimationRig.SLOT_UAL):
		_apply_skeleton_pose(parts, rig.active_skeleton, rig.active_bone_indices, rig.mirror_x)
		for key: String in WALL_RECOIL_LEG_PARTS:
			var leg := parts.get(key) as Node3D
			if leg != null:
				legs[leg] = leg.global_basis.get_rotation_quaternion()
	if rig.seek_ual_clip(WALL_RECOIL_CLIP, minf(elapsed / WALL_RECOIL_HIT_TIME, 1.0), AnimationRig.SLOT_UAL):
		_apply_skeleton_pose(parts, rig.active_skeleton, rig.active_bone_indices, rig.mirror_x)
		# World-space leg angles (hips before knees): the struck pelvis leans back, and
		# legs kept local to it would swing the feet forward into the door.
		for leg: Node3D in legs:
			var current := leg.global_basis.get_rotation_quaternion()
			leg.global_basis = Basis(current.slerp(legs[leg], leg_weight))
		for saved: Dictionary in base_pose:
			var node: Node3D = saved.node
			var blend := maxf(weight, leg_weight) if legs.has(node) else weight
			node.transform = (saved.transform as Transform3D).interpolate_with(node.transform, blend)
	else:
		var spine := parts.get("spine") as Node3D
		if spine != null:
			spine.global_basis = Basis(Vector3.RIGHT, deg_to_rad(-26.0) * weight) * spine.global_basis
	_apply_wall_recoil_arch(parts, elapsed)

## Hit_Chest alone is only a small flinch. On top of it the body is thrown back off
## the door: the chest arches back and the head whips after it, the arms fly up, and
## the blow lifts the feet for a moment so the slide reads as a blast, not a jog.
## Then it totters back a few steps, rocking with each one, arms out for balance.
## Each curve is back to zero before the overlay fades out at the end of the damage time.
func _apply_wall_recoil_arch(parts: Dictionary, elapsed: float) -> void:
	var arch := _recoil_pulse(elapsed, 0.01, 0.12, 0.26, 0.52)
	# The head trails the chest by a few frames and overshoots before settling.
	var whip := _recoil_pulse(elapsed, 0.05, 0.16, 0.28, 0.55)
	var snap := _recoil_pulse(elapsed, 0.11, 0.17, 0.18, 0.27)
	# Stagger: phase in steps (one cycle is two steps), so the rocking keeps time with the feet.
	var stop := _wall_knockback_stop_time()
	var stagger := _recoil_pulse(elapsed, 0.3, 0.45, stop - 0.35, stop)
	var step := _wall_knockback_distance(elapsed) / WALL_RECOIL_STEP_STRIDE
	var rock := WALL_RECOIL_STAGGER_LEAN + WALL_RECOIL_STAGGER_WOBBLE * sin(step * TAU * 2.0)
	_lean_back(parts.get("spine"), WALL_RECOIL_ARCH_SPINE * arch + rock * stagger)
	var spine := parts.get("spine") as Node3D
	if spine != null and stagger > 0.0:
		spine.global_basis = Basis(Vector3.FORWARD, deg_to_rad(WALL_RECOIL_STAGGER_SWAY * stagger * sin(step * TAU))) * spine.global_basis
	_lean_back(parts.get("neck"), WALL_RECOIL_ARCH_NECK * whip)
	_lean_back(parts.get("head_pivot"), WALL_RECOIL_ARCH_HEAD * (whip + 0.4 * snap))
	# Arms: flung up and out by the blow, then held out and flapping to catch the balance.
	var arms_up := _recoil_pulse(elapsed, 0.04, 0.17, 0.3, 0.5)
	var balance := _recoil_pulse(elapsed, 0.3, 0.45, stop - 0.3, stop)
	var arms := maxf(arms_up, balance)
	for side: String in ["l", "r"]:
		var shoulder := parts.get(side + "_shoulder") as Node3D
		var elbow := parts.get(side + "_elbow") as Node3D
		if arms <= 0.0 or spine == null or shoulder == null or elbow == null:
			continue
		var outward := signf(shoulder.global_position.x - spine.global_position.x)
		var current := (elbow.global_position - shoulder.global_position).normalized()
		var target := (WALL_RECOIL_ARM_DIRECTION * arms_up + WALL_RECOIL_BALANCE_ARM_DIRECTION * balance) * Vector3(outward, 1.0, 1.0)
		target.y += 0.5 * balance * sin(step * TAU * 2.0 + (0.0 if outward > 0.0 else PI))
		var swing := Quaternion.IDENTITY.slerp(Quaternion(current, target.normalized()), arms)
		shoulder.global_basis = Basis(swing) * shoulder.global_basis
	# Feet off the floor: the hips rise on a short arc while the legs swing forward
	# loose (only once the body has left the door, so the feet never reach it).
	var hop := clampf((elapsed - 0.03) / 0.24, 0.0, 1.0)
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis != null:
		pelvis.position.y += WALL_RECOIL_HOP_HEIGHT * 4.0 * hop * (1.0 - hop)
	var kick := _recoil_pulse(elapsed, 0.06, 0.16, 0.2, 0.3)
	for side: String in ["l", "r"]:
		_lean_back(parts.get(side + "_hip"), WALL_RECOIL_HOP_THIGH * kick)
		_lean_back(parts.get(side + "_knee"), -WALL_RECOIL_HOP_KNEE * kick)

## Rotates a joint backwards about world X: the part above it tips back, below it swings forward.
static func _lean_back(node: Node3D, degrees: float) -> void:
	if node != null and not is_zero_approx(degrees):
		node.global_basis = Basis(Vector3.RIGHT, deg_to_rad(-degrees)) * node.global_basis

## 0 before `rise_start`, 1 from `rise_end` to `fall_start`, back to 0 at `fall_end`.
static func _recoil_pulse(t: float, rise_start: float, rise_end: float, fall_start: float, fall_end: float) -> float:
	return smoothstep(rise_start, rise_end, t) * (1.0 - smoothstep(fall_start, fall_end, t))

## How far the wall knockback has carried the body after `elapsed` seconds: the fast
## blast down to the stagger speed, then the slow stagger (QuizGameState.external_impulse_deceleration).
static func _wall_knockback_distance(elapsed: float) -> float:
	var speed := QuizGameState.WALL_HIT_KNOCKBACK_SPEED
	var tail := QuizGameState.WALL_HIT_STAGGER_SPEED
	var decel := QuizGameState.EXTERNAL_IMPULSE_DECELERATION
	var stagger_decel := QuizGameState.WALL_HIT_STAGGER_DECELERATION
	var blast := clampf(elapsed, 0.0, (speed - tail) / decel)
	var t := clampf(elapsed - blast, 0.0, tail / stagger_decel)
	return speed * blast - 0.5 * decel * blast * blast + tail * t - 0.5 * stagger_decel * t * t

## When the full wall knockback comes to rest.
static func _wall_knockback_stop_time() -> float:
	return ((QuizGameState.WALL_HIT_KNOCKBACK_SPEED - QuizGameState.WALL_HIT_STAGGER_SPEED) / QuizGameState.EXTERNAL_IMPULSE_DECELERATION
		+ QuizGameState.WALL_HIT_STAGGER_SPEED / QuizGameState.WALL_HIT_STAGGER_DECELERATION)

var _push_pose_restore: Array[Dictionary] = []

func _restore_push_pose() -> void:
	for saved: Dictionary in _push_pose_restore:
		if is_instance_valid(saved.node):
			saved.node.transform = saved.transform
	_push_pose_restore.clear()

## Add contact/recoil after the base animation so dances keep playing under the lean.
func _apply_push_pose(parts: Dictionary, pose: Dictionary) -> void:
	if pose.is_empty() or not pose.get("active", false):
		return
	for key: String in ["pelvis", "spine", "l_shoulder", "r_shoulder", "l_elbow", "r_elbow"]:
		var node: Node3D = parts.get(key)
		if node != null:
			_push_pose_restore.append({"node": node, "transform": node.transform})
	var spine: Node3D = parts.get("spine")
	if spine != null:
		spine.global_basis = Basis(Vector3.FORWARD, deg_to_rad(float(pose.lean))) * spine.global_basis
	var weight: float = pose.brace if pose.grounded else 0.0
	var pelvis: Node3D = parts.get("pelvis")
	if pelvis != null:
		pelvis.position.y -= float(pose.get("hip_drop", 0.035 * weight))
	var shoulder_drive: float = pose.get("shoulder", 0.0)
	for side: String in ["l", "r"]:
		var shoulder: Node3D = parts.get(side + "_shoulder")
		var elbow: Node3D = parts.get(side + "_elbow")
		if shoulder != null:
			shoulder.rotation.x *= 1.0 - 0.7 * weight
			shoulder.rotation.z += deg_to_rad(6.0 if side == "l" else -6.0) * weight
			# World-space shoulder drive mirrors correctly even when the rig turns.
			shoulder.global_position += Vector3(float(pose.direction) * 0.075 * shoulder_drive, 0.025 * absf(shoulder_drive), 0.0)
		if elbow != null:
			elbow.rotation.x += deg_to_rad(-12.0) * weight
			elbow.rotation.x += deg_to_rad(-8.0) * absf(shoulder_drive)

func update_from_state(gs: QuizGameState) -> void:
	_restore_health_pose()
	_restore_ghost_hit_pose()
	_restore_push_pose()
	_p1_rig.use_rest_pose = use_skin_preview_rest_pose
	_p2_rig.use_rest_pose = use_skin_preview_rest_pose
	if has_intro_arrival():
		_hide_rides()
		return
	var push1: Dictionary = gs.get_local_push_pose(1)
	var push2: Dictionary = gs.get_local_push_pose(2) if gs.num_players >= 2 else {}
	var pz: float = gs.player_z
	var walk_phase: float = _run_phase
	var mult := 1.0
	if Input.is_key_pressed(KEY_W) and not gs.net_online:
		mult = 2.0
	var speed_ratio: float = clampf((gs._active_wall_speed / 3.5) * mult, 0.3, 6.0)

	_sync_player_model_count(gs)
	_sync_skins_from_state(gs)
	var desired_p1_toon := ToonPresets.resolve_player_preset(gs, 1)
	if desired_p1_toon != _p1_toon_preset_id:
		set_toon_preset(1, desired_p1_toon)
	if gs.num_players >= 2:
		var desired_p2_toon := ToonPresets.resolve_player_preset(gs, 2)
		if desired_p2_toon != _p2_toon_preset_id:
			set_toon_preset(2, desired_p2_toon)

	# --- Player 1 ---
	# The sudden death elevator deck carries the avatars (presentation only).
	position = Vector3(gs.player_x, gs.player_y + gs.sudden_death_lift.x, gs.player_local_z)
	rotation.y = 0.0
	# The 1P avatar stays visible because normal solo play now uses a third-person camera.
	var p1_visual_hidden: bool = false

	# P1ラグドールは位置確定後の初回に生成(アンカー瞬間移動を回避)。
	# メニュープレビュー(SubViewport)では不要な物理負荷になるので生成しない
	# (表示メッシュも隠さないため、プレビューはブロック四肢のまま正しく描画される)。
	if USE_ACTIVE_RAGDOLL and not p1_visual_hidden and not _is_preview_subviewport() and _p1_ragdoll.is_empty() and not p1_parts.is_empty() and not gs.is_result_ghost(1) and (lasso_hidden_mask & 1) == 0:
		_p1_ragdoll = _setup_ragdoll(p1_parts, true)
		_p1_driver = _p1_ragdoll.get("driver")

	if _ghost_hit_ragdolls.has(1) and (
		not gs.p1_alive or gs.p1_waiting_for_shark or gs.is_practice_bitten(1) or gs.is_result_ghost(1)
	):
		end_ghost_hit_ragdoll(1, false)
	if gs.p1_alive and gs.is_practice_bitten(1):
		_hold_practice_bite(true, gs)
	elif gs.p1_alive:
		if not _p1_result_exploded and (
			_p1_exploding or not _p1_explosion_bodies.is_empty() or not _p1_ragdoll.is_empty()
		):
			var p1_was_exploded := _p1_exploding or not _p1_explosion_bodies.is_empty()
			_p1_exploding = false
			_clear_explosion_bodies(true)
			_set_rig_scenes_visible(true, true)
			if p1_was_exploded:
				_rebuild_hat_after_explosion(true)
			_set_hat_visible(true, true)
			# 脱力崩壊したラグドールを破棄→次フレームで直立状態に再生成(復活)
			if not _p1_ragdoll.is_empty():
				_teardown_ragdoll(_p1_ragdoll)
				_p1_ragdoll = {}
				_p1_driver = null
		_set_parts_visible(p1_parts, not p1_visual_hidden)
		if p1_visual_hidden:
			pass
		elif _apply_result_locomotion(gs, 1, p1_parts, _p1_rig):
			pass
		elif gs.p1_waiting_for_shark:
			var p1_float_pose_applied: bool = false
			if _p1_rig.is_rigged and _p1_rig.play_slot(AnimationRig.SLOT_TREADING_WATER):
				p1_float_pose_applied = true
				_apply_skeleton_pose(
					p1_parts,
					_p1_rig.active_skeleton,
					_p1_rig.active_bone_indices,
					_p1_rig.mirror_x
				)
			if not p1_float_pose_applied:
				_animate_struggle(p1_parts, gs.p1_ocean_float_time)
		elif not _p1_rig.is_rigged:
			var p1_is_playing := gs.game_state in [Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE] or gs.is_sudden_death_runner_active(1) or (
				gs.game_state == Constants.STATE_RESULT_CEREMONY
				and gs.result_ceremony_phase == QuizGameState.ResultCeremonyPhase.WALK
			)
			_animate_skeleton(p1_parts, gs.player_y, gs.player_vel_y, p1_is_playing, walk_phase, false, gs.p1_emote)
		else:
			var is_active := gs.game_state in [Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE] or gs.is_sudden_death_runner_active(1) or (
				gs.game_state == Constants.STATE_RESULT_CEREMONY
				and gs.result_ceremony_phase == QuizGameState.ResultCeremonyPhase.WALK
			)
			var p1_emote_lock := _is_emote_locked(gs, false)
			var apply_rig := _p1_rig.select_animation(
				gs.player_y, gs.p1_jump_trigger, gs.p1_emote,
				gs.p1_moving_back, is_active, _p1_rig.is_jump_playing(), p1_emote_lock)
			
			if apply_rig:
				_apply_skeleton_pose(p1_parts, _p1_rig.active_skeleton, _p1_rig.active_bone_indices, _p1_rig.mirror_x)
				var run_ap := _p1_rig.aps[AnimationRig.SLOT_RUN] as AnimationPlayer
				if run_ap and run_ap.is_playing():
					run_ap.speed_scale = clampf(
						speed_ratio * gs.p1_run_anim_speed_mult,
						0.3,
						6.0
					)
			elif p1_emote_lock and gs.p1_emote > 0:
				if _p1_rig.select_animation(
					gs.player_y, false, gs.p1_emote, false, is_active, false, true
				):
					_apply_skeleton_pose(p1_parts, _p1_rig.active_skeleton, _p1_rig.active_bone_indices, _p1_rig.mirror_x)
				elif not _p1_rig.is_rigged:
					_animate_emote(p1_parts, gs.p1_emote, false)
			else:
				_apply_p1_rig_animation_fallback(gs, is_active, walk_phase, speed_ratio)
			# FBXリグモードでもボブルヘッドを更新
			_update_bobblehead(p1_parts, false, is_active, walk_phase)
		_apply_push_pose(p1_parts, push1)
		if _ghost_hit_ragdolls.has(1):
			_update_ghost_hit_ragdoll(1, gs)
		if _ghost_hit_landing.has(1):
			_update_ghost_hit_landing(1, gs)
		if _p1_result_exploded:
			_p1_result_explosion_elapsed += get_process_delta_time()
			_set_parts_visible(p1_parts, false)
			_set_hat_visible(true, false)
			_set_rig_scenes_visible(true, false)
			_update_explosion(true, _p1_result_explosion_elapsed)
	elif gs.is_result_ghost(1) or (lasso_hidden_mask & 1) != 0:
		_hide_result_ghost_body(true)
	elif gs.game_over_timer > 0:
		if gs.p1_shark_killed:
			begin_ocean_shark_explosion(1, gs)
			_set_parts_visible(p1_parts, false)
			if not _p1_explosion_bodies.is_empty():
				_update_explosion(
					true,
					gs.game_over_timer,
					true,
					gs.is_coop_mode(),
					-global_position.x
				)
		elif gs.p1_saw_killed:
			_update_saw_death(true, gs.game_over_timer, gs)
		elif gs.p1_wall_impact:
			# A body swept up by the sudden death flood stays whole and limp.
			var scatter_delay := INF if gs.is_flood_caught(1) else QuizGameState.WALL_RAGDOLL_DURATION
			if gs.game_over_timer < scatter_delay:
				if _p1_ragdoll.is_empty():
					_p1_ragdoll = _setup_ragdoll(p1_parts, true)
					_p1_driver = _p1_ragdoll.get("driver")
					_launch_wall_ragdoll(_p1_ragdoll, true, gs.p1_saw_killed, gs.is_flood_caught(1))
					_attach_ragdoll_hat(_p1_ragdoll, true)
			elif not _p1_exploding:
				_p1_exploding = true
				_init_wall_ragdoll_explosion(_p1_ragdoll, p1_parts, true)
				_play_wall_burst(true, gs)
				_p1_ragdoll = {}
				_p1_driver = null
			# 吹き飛んでいる間は帽子が頭に付いている。爆散したら帽子も破片になる。
			_set_hat_visible(true, _p1_ragdoll.has("hat_restore"))
			_set_parts_visible(p1_parts, false)
			if not _p1_explosion_bodies.is_empty():
				_update_explosion(true, gs.game_over_timer - scatter_delay)
		elif gs.game_over_timer < 2.0:
			_set_parts_visible(p1_parts, true)
			var apply_rig := false
			if _p1_rig.is_rigged and _p1_rig.play_slot(AnimationRig.SLOT_DROWNING):
				apply_rig = true
				_apply_skeleton_pose(p1_parts, _p1_rig.active_skeleton, _p1_rig.active_bone_indices, _p1_rig.mirror_x)
			
			if not apply_rig:
				# FBX縺後↑縺・√∪縺溘・繝槭げ繝樔ｻ･螟悶・豁ｻ蝗逕ｨ
				if gs.player_y < -1.0:
					_animate_skeleton(p1_parts, gs.player_y, gs.player_vel_y, false, walk_phase, false, 0)
				else:
					_animate_struggle(p1_parts, gs.game_over_timer)
		else:
			if not _p1_exploding and gs.player_y > StageConstants.OCEAN_ENTRY_Y:
				_p1_exploding = true
				# HFF: 死亡時は脱力崩壊。駆動を止め全身を重力で崩す。ラグドール非生成時
				# (プレビュー等)のみ従来の爆発にフォールバック。復活時にラグドールを
				# 破棄し再生成して直立復帰する(下の alive 分岐)。
				if USE_ACTIVE_RAGDOLL and not _p1_ragdoll.is_empty():
					_go_limp(_p1_ragdoll)
				else:
					_init_explosion(p1_parts, true)
			_set_parts_visible(p1_parts, false)
			if not _p1_explosion_bodies.is_empty():
				var sink_debris: bool = gs.player_y <= StageConstants.OCEAN_ENTRY_Y
				_update_explosion(true, gs.game_over_timer - 2.0, sink_debris, gs.is_coop_mode(), -global_position.x)
	else:
		_set_parts_visible(p1_parts, false)

	# --- Player 2 ---
	if gs.num_players >= 2 and p2_container:
		p2_container.position = Vector3(gs.player2_x - gs.player_x,
			(gs.player2_y + gs.sudden_death_lift.y) - (gs.player_y + gs.sudden_death_lift.x),
			gs.player2_local_z - gs.player_local_z)

		# P2ラグドールは位置確定後の初回に生成(アンカー瞬間移動を回避)。
		# プレビュー(SubViewport)では生成しない(P1と同様)。
		if USE_ACTIVE_RAGDOLL and not _is_preview_subviewport() and _p2_ragdoll.is_empty() and not p2_parts.is_empty() and not gs.is_result_ghost(2) and (lasso_hidden_mask & 2) == 0:
			_p2_ragdoll = _setup_ragdoll(p2_parts, false)
			_p2_driver = _p2_ragdoll.get("driver")

		if _ghost_hit_ragdolls.has(2) and (
			not gs.p2_alive or gs.p2_waiting_for_shark or gs.is_practice_bitten(2) or gs.is_result_ghost(2)
		):
			end_ghost_hit_ragdoll(2, false)
		if gs.p2_alive and gs.is_practice_bitten(2):
			_hold_practice_bite(false, gs)
		elif gs.p2_alive:
			if not _p2_result_exploded and (
				_p2_exploding or not _p2_explosion_bodies.is_empty() or not _p2_ragdoll.is_empty()
			):
				var p2_was_exploded := _p2_exploding or not _p2_explosion_bodies.is_empty()
				_p2_exploding = false
				_clear_explosion_bodies(false)
				_set_rig_scenes_visible(false, true)
				if p2_was_exploded:
					_rebuild_hat_after_explosion(false)
				_set_hat_visible(false, true)
				# 脱力崩壊したラグドールを破棄→次フレームで直立状態に再生成(復活)
				if not _p2_ragdoll.is_empty():
					_teardown_ragdoll(_p2_ragdoll)
					_p2_ragdoll = {}
					_p2_driver = null
			_set_parts_visible(p2_parts, true)
			if _apply_result_locomotion(gs, 2, p2_parts, _p2_rig):
				pass
			elif gs.p2_waiting_for_shark:
				var p2_float_pose_applied: bool = false
				if _p2_rig.is_rigged and _p2_rig.play_slot(AnimationRig.SLOT_TREADING_WATER):
					p2_float_pose_applied = true
					_apply_skeleton_pose(
						p2_parts,
						_p2_rig.active_skeleton,
						_p2_rig.active_bone_indices,
						_p2_rig.mirror_x
					)
				if not p2_float_pose_applied:
					_animate_struggle(p2_parts, gs.p2_ocean_float_time)
			elif not _p2_rig.is_rigged:
				var p2_is_playing := gs.game_state in [Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE] or gs.is_sudden_death_runner_active(2) or (
					gs.game_state == Constants.STATE_RESULT_CEREMONY
					and gs.result_ceremony_phase == QuizGameState.ResultCeremonyPhase.WALK
				)
				_animate_skeleton(p2_parts, gs.player2_y, gs.player2_vel_y, p2_is_playing, walk_phase * 1.1, true, gs.p2_emote)
			else:
				var is_active := gs.game_state in [Constants.STATE_PLAYING, Constants.STATE_GOAL_RACE] or gs.is_sudden_death_runner_active(2) or (
					gs.game_state == Constants.STATE_RESULT_CEREMONY
					and gs.result_ceremony_phase == QuizGameState.ResultCeremonyPhase.WALK
				)
				var p2_emote_lock := _is_emote_locked(gs, true)
				var apply_rig := _p2_rig.select_animation(
					gs.player2_y, gs.p2_jump_trigger, gs.p2_emote,
					gs.p2_moving_back, is_active, _p2_rig.is_jump_playing(), p2_emote_lock)
				
				if apply_rig:
					_apply_skeleton_pose(p2_parts, _p2_rig.active_skeleton, _p2_rig.active_bone_indices, _p2_rig.mirror_x)
					var run_ap := _p2_rig.aps[AnimationRig.SLOT_RUN] as AnimationPlayer
					if run_ap and run_ap.is_playing():
						run_ap.speed_scale = clampf(
							speed_ratio * gs.p2_run_anim_speed_mult,
							0.3,
							6.0
						)
				elif p2_emote_lock and gs.p2_emote > 0:
					if _p2_rig.select_animation(
						gs.player2_y, false, gs.p2_emote, false, is_active, false, true
					):
						_apply_skeleton_pose(p2_parts, _p2_rig.active_skeleton, _p2_rig.active_bone_indices, _p2_rig.mirror_x)
					elif not _p2_rig.is_rigged:
						_animate_emote(p2_parts, gs.p2_emote, true)
				else:
					_apply_p2_rig_animation_fallback(gs, is_active, walk_phase, speed_ratio)
				# FBXリグモードでもボブルヘッドを更新
				_update_bobblehead(p2_parts, true, is_active, walk_phase * 1.1)
			_apply_push_pose(p2_parts, push2)
			if _ghost_hit_ragdolls.has(2):
				_update_ghost_hit_ragdoll(2, gs)
			if _ghost_hit_landing.has(2):
				_update_ghost_hit_landing(2, gs)
			if _p2_result_exploded:
				_p2_result_explosion_elapsed += get_process_delta_time()
				_set_parts_visible(p2_parts, false)
				_set_hat_visible(false, false)
				_set_rig_scenes_visible(false, false)
				_update_explosion(false, _p2_result_explosion_elapsed)
		elif gs.is_result_ghost(2) or (lasso_hidden_mask & 2) != 0:
			_hide_result_ghost_body(false)
		elif gs.player2_game_over_timer > 0:
			if gs.p2_shark_killed:
				begin_ocean_shark_explosion(2, gs)
				_set_parts_visible(p2_parts, false)
				if not _p2_explosion_bodies.is_empty():
					_update_explosion(
						false,
						gs.player2_game_over_timer,
						true,
						gs.is_coop_mode(),
						-global_position.x
					)
			elif gs.p2_saw_killed:
				_update_saw_death(false, gs.player2_game_over_timer, gs)
			elif gs.p2_wall_impact:
				var scatter_delay := INF if gs.is_flood_caught(2) else QuizGameState.WALL_RAGDOLL_DURATION
				if gs.player2_game_over_timer < scatter_delay:
					if _p2_ragdoll.is_empty():
						_p2_ragdoll = _setup_ragdoll(p2_parts, false)
						_p2_driver = _p2_ragdoll.get("driver")
						_launch_wall_ragdoll(_p2_ragdoll, false, gs.p2_saw_killed, gs.is_flood_caught(2))
						_attach_ragdoll_hat(_p2_ragdoll, false)
				elif not _p2_exploding:
					_p2_exploding = true
					_init_wall_ragdoll_explosion(_p2_ragdoll, p2_parts, false)
					_play_wall_burst(false, gs)
					_p2_ragdoll = {}
					_p2_driver = null
				_set_hat_visible(false, _p2_ragdoll.has("hat_restore"))
				_set_parts_visible(p2_parts, false)
				if not _p2_explosion_bodies.is_empty():
					_update_explosion(false, gs.player2_game_over_timer - scatter_delay)
			elif gs.player2_game_over_timer < 2.0:
				_set_parts_visible(p2_parts, true)
				var apply_rig := false
				if _p2_rig.is_rigged and _p2_rig.play_slot(AnimationRig.SLOT_DROWNING):
					apply_rig = true
					_apply_skeleton_pose(p2_parts, _p2_rig.active_skeleton, _p2_rig.active_bone_indices, _p2_rig.mirror_x)
					
				if not apply_rig:
					if gs.player2_y < -1.0:
						_animate_skeleton(p2_parts, gs.player2_y, gs.player2_vel_y, false, walk_phase * 1.1, true, 0)
					else:
						_animate_struggle(p2_parts, gs.player2_game_over_timer)
			else:
				if not _p2_exploding and gs.player2_y > StageConstants.OCEAN_ENTRY_Y:
					_p2_exploding = true
					# HFF: 死亡時は脱力崩壊(P1と同様)。復活時に破棄→再生成で直立復帰。
					if USE_ACTIVE_RAGDOLL and not _p2_ragdoll.is_empty():
						_go_limp(_p2_ragdoll)
					else:
						_init_explosion(p2_parts, false)
				_set_parts_visible(p2_parts, false)
				if not _p2_explosion_bodies.is_empty():
					var sink_debris: bool = gs.player2_y <= StageConstants.OCEAN_ENTRY_Y
					_update_explosion(false, gs.player2_game_over_timer - 2.0, sink_debris, gs.is_coop_mode(), -global_position.x)
		else:
			_set_parts_visible(p2_parts, false)

	_apply_health_pose(gs, p1_parts, 1)
	if gs.num_players >= 2:
		_apply_health_pose(gs, p2_parts, 2)
	_apply_result_camera_facing(gs)
	_apply_sudden_death_facing(gs)
	_apply_pose_handoffs()
	# 乗り物は最後に重ねる（通常のアニメが書いた関節を、乗った姿勢で書き直す）。
	_update_rides(gs)

	# The solo player root must remain visible for the third-person camera.
	# Individual meshes still control death/explosion visibility above.
	if gs.num_players == 1:
		visible = true


# ---------------------------------------------------------------------------
# 乗り物（ママチャリ）
# ---------------------------------------------------------------------------

## その人が、いま乗り物に乗った姿で出るか。見た目だけで、当たり判定や速さは変えない。
func _ride_is_mounted(gs: QuizGameState, player_index: int) -> bool:
	var is_p1 := player_index == 1
	if RideData.active(gs.p1_ride if is_p1 else gs.p2_ride) != RideData.RIDE_MAMACHARI:
		return false
	# オンライン対戦は、乗り物の番号をまだ送っていない。
	if gs.net_online or not (gs.game_state in RIDE_STATES):
		return false
	if not (gs.p1_alive if is_p1 else gs.p2_alive):
		return false
	# 海（サメ待ち・かまれた）・練習でのこぎりに捕まった
	if (gs.p1_waiting_for_shark if is_p1 else gs.p2_waiting_for_shark) or gs.is_practice_bitten(player_index):
		return false
	if gs.is_practice_saw_caught(player_index):
		return false
	# ゴールして観客席の前で待っている・リザルトの演出が始まっている
	if gs.result_presentation_active or (gs.game_state == Constants.STATE_GOAL_RACE and gs.has_player_reached_goal(player_index)):
		return false
	# 脱落してゴーストになった・投げ縄で消えている
	if gs.is_result_ghost(player_index) or (lasso_hidden_mask & (1 if is_p1 else 2)) != 0:
		return false
	# ゴーストの体当たりで転がっている・起き上がっている・ヘリやゴンドラから降りる途中
	if _ghost_hit_ragdolls.has(player_index) or _ghost_hit_landing.has(player_index) or has_pose_handoff(player_index):
		return false
	if _intro_cabin_rides.has(player_index):
		return false
	if (_p1_result_exploded if is_p1 else _p2_result_exploded):
		return false
	# エモートのあいだと、コースから落ちたあとは降りる。
	if (gs.p1_emote if is_p1 else gs.p2_emote) > 0:
		return false
	return (gs.player_y if is_p1 else gs.player2_y) > -0.5


## 乗っていた自転車を、消さずに転がす場面か。壁・のこぎりで脱落したときと、コースから落ちたとき。
func _ride_wreck_reason(gs: QuizGameState, player_index: int) -> StringName:
	var is_p1 := player_index == 1
	if RideData.active(gs.p1_ride if is_p1 else gs.p2_ride) != RideData.RIDE_MAMACHARI:
		return &""
	if gs.net_online or not (gs.game_state in RIDE_STATES or gs.game_state == Constants.STATE_GAME_OVER):
		return &""
	if _is_preview_subviewport():
		return &""
	var alive := gs.p1_alive if is_p1 else gs.p2_alive
	if not alive:
		if (gs.p1_wall_impact if is_p1 else gs.p2_wall_impact) or (gs.p1_saw_killed if is_p1 else gs.p2_saw_killed):
			return &"crash"
		return &""
	if (gs.p1_waiting_for_shark if is_p1 else gs.p2_waiting_for_shark) or gs.is_practice_bitten(player_index):
		return &""
	if (gs.player_y if is_p1 else gs.player2_y) <= -0.5:
		return &"fall"
	return &""


func _ride_rig(player_index: int) -> MamachariRig:
	var rig := _ride_rigs.get(player_index) as MamachariRig
	if rig != null and not is_instance_valid(rig):
		_ride_rigs.erase(player_index)
		return null
	return rig


## 乗り物のモデルを用意する（見えない状態で作る）。入れ物がまだ無ければ何もしない。
func _ensure_ride_rig(player_index: int) -> MamachariRig:
	var rig := _ride_rig(player_index)
	if rig != null:
		return rig
	var container: Node3D = self if player_index == 1 else p2_container
	if container == null:
		return null
	rig = MamachariRig.new()
	rig.position = Vector3(0.0, BASE_Y, 0.0)
	rig.visible = false
	container.add_child(rig)
	_ride_rigs[player_index] = rig
	return rig


## 試合の準備：モデルと、凹ませる部品の写しを作っておく。
func _prepare_ride_rig(player_index: int) -> void:
	var rig := _ensure_ride_rig(player_index)
	if rig != null and not _is_preview_subviewport():
		rig.damage.prepare()


func _hide_rides() -> void:
	for player_index: int in [1, 2]:
		_dismount_ride(player_index)


func _dismount_ride(player_index: int) -> void:
	var rig := _ride_rig(player_index)
	if rig != null and rig.visible:
		rig.visible = false
		MamachariRider.release_hands(p1_parts if player_index == 1 else p2_parts)
	_ride_motion.erase(player_index)
	_ride_controls.erase(player_index)
	_ride_damage_time.erase(player_index)


## 乗っている自転車のベルを鳴らす（その人のジャンプのキーが押されたとき）。鳴らしたら true。
func ring_ride_bell(player_index: int) -> bool:
	var ride := _ride_controls.get(player_index) as MamachariRide
	var rig := _ride_rig(player_index)
	if ride == null or rig == null or not rig.visible:
		return false
	ride.ring_bell()
	# 2人のベルは、少し音の高さを変える。
	AudioManager.play_sfx(&"bike_bell", 0.0, 1.0 if player_index == 1 else 1.07)
	return true


## 転がっている自転車を片付ける。
func clear_ride_wrecks() -> void:
	for player_index: int in _ride_wrecks.keys():
		# 片付いたあとの自転車（遠くへ流れた・海へ落ちた）は、もう無い。
		if is_instance_valid(_ride_wrecks[player_index]):
			(_ride_wrecks[player_index] as MamachariWreck).queue_free()
	_ride_wrecks.clear()


func _update_rides(gs: QuizGameState) -> void:
	var dt := get_process_delta_time()
	# 新しい試合が始まったら、自転車を新品に戻す（凹みは1試合のあいだだけ積み重なる）。
	var fresh_states: Array[String] = [Constants.STATE_WAITING_START, Constants.STATE_FLYOVER, Constants.STATE_COUNTDOWN]
	if gs.game_state != _ride_last_state:
		if gs.game_state in fresh_states and not (_ride_last_state in RIDE_STATES):
			clear_ride_wrecks()
			for player_index: int in [1, 2]:
				var old_rig := _ride_rig(player_index)
				if old_rig != null:
					old_rig.repair()
		_ride_last_state = gs.game_state
	for player_index: int in _ride_wrecks.keys():
		if not is_instance_valid(_ride_wrecks[player_index]):
			_ride_wrecks.erase(player_index)
			continue
		var wreck := _ride_wrecks[player_index] as MamachariWreck
		wreck.conveyor_speed = gs._active_wall_speed if gs.game_state == Constants.STATE_PLAYING else 0.0
	for player_index: int in [1, 2]:
		var is_p1 := player_index == 1
		var parts: Dictionary = p1_parts if is_p1 else p2_parts
		var container: Node3D = self if is_p1 else p2_container
		if container == null or parts.is_empty() or not _ride_is_mounted(gs, player_index):
			var mounted_rig := _ride_rig(player_index)
			if mounted_rig != null and mounted_rig.visible and _ride_controls.has(player_index):
				var reason := _ride_wreck_reason(gs, player_index)
				if reason != &"":
					_wreck_ride(gs, player_index, reason)
					continue
			_dismount_ride(player_index)
			continue
		var rig := _ensure_ride_rig(player_index)
		if rig == null:
			continue
		rig.visible = true
		var ride := _ride_controls.get(player_index) as MamachariRide
		if ride == null or ride.rig != rig:
			ride = MamachariRide.new(rig)
			_ride_controls[player_index] = ride
		_drive_ride(gs, player_index, ride, dt)
		MamachariRider.apply(parts, rig, container, ride.pose())


## 進み具合を乗り方（MamachariRide）へ渡して、自転車を動かす。
func _drive_ride(gs: QuizGameState, player_index: int, ride: MamachariRide, dt: float) -> void:
	var is_p1 := player_index == 1
	var local_z := gs.player_local_z if is_p1 else gs.player2_local_z
	var side := gs.player_x if is_p1 else gs.player2_x
	var height := gs.player_y if is_p1 else gs.player2_y
	var rise := gs.player_vel_y if is_p1 else gs.player2_vel_y
	var moving_back := gs.p1_moving_back if is_p1 else gs.p2_moving_back
	var motion: Dictionary = _ride_motion.get(player_index, {})
	# 画面の中での動き（コンベアに対してではなく、カメラに対して）。前へ押すと正になる。
	var push_speed := 0.0
	var side_speed := 0.0
	var scroll_speed := 0.0
	if not motion.is_empty() and dt > 0.0:
		push_speed = (local_z - float(motion.local_z)) / dt
		side_speed = (side - float(motion.x)) / dt
		scroll_speed = (gs.world_scroll_z - float(motion.scroll)) / dt
		if absf(push_speed) > RIDE_MAX_SPEED or absf(side_speed) > RIDE_MAX_SPEED or absf(scroll_speed) > RIDE_MAX_SPEED:
			push_speed = 0.0
			side_speed = 0.0
			scroll_speed = 0.0
	_ride_motion[player_index] = {"local_z": local_z, "x": side, "scroll": gs.world_scroll_z}
	# コンベアが流れているあいだは、その速さで地面が後ろへ動く。
	# 状態を止めて描く画面（メニューやカスタマイズのプレビュー）では流れが測れないので、壁の速さを使う。
	var conveyor_stopped := gs.practice_rules != null and is_zero_approx(gs.practice_rules.world_speed)
	if is_zero_approx(scroll_speed) and gs.game_state == Constants.STATE_PLAYING and not gs.is_replay and not conveyor_stopped:
		scroll_speed = gs._active_wall_speed
	var ground_speed := push_speed + scroll_speed
	ride.yaw = ride_yaw
	ride.base_position = Vector3(0.0, BASE_Y, 0.0)
	var rig := ride.rig
	# 壁にぶつかった（不正解でハートが減った）：自転車が凹み、乗り手が前へ投げ出されてのけぞる。
	var remaining := gs.get_damage_time(player_index) if gs.uses_hp() else 0.0
	if remaining > float(_ride_damage_time.get(player_index, 0.0)) + 0.2:
		ride.begin_hit(MamachariDamage._signed(rig.damage.wall_hits * 5 + player_index))
		if not _is_preview_subviewport():
			rig.damage.wall_hit(_ride_wall_normal(rig))
	_ride_damage_time[player_index] = remaining
	ride.hit_elapsed = QuizGameState.DAMAGE_FLASH_DURATION - remaining if remaining > 0.0 else -1.0
	# リプレイでは、記録されたジャンプに合わせてベルを鳴らす（試合ではキーを押した瞬間に GameWorld が鳴らす）。
	var jumped := gs.p1_jump_trigger if is_p1 else gs.p2_jump_trigger
	if gs.is_replay and jumped and not bool(_ride_jump_seen.get(player_index, false)):
		ring_ride_bell(player_index)
	_ride_jump_seen[player_index] = jumped
	# 向きを反転しているプレビューでは、左右も反転する。
	ride.update(dt, ground_speed, push_speed, side_speed * cos(ride_yaw), rise, height <= 0.02, moving_back)
	if ride.fall_started:
		AudioManager.play_sfx(&"bike_skid")
	if ride.fall_impact and not _is_preview_subviewport():
		rig.damage.side_scrape(ride.fall_side < 0.0)


## 車体から見た、壁のある向き（モデルの座標）。車体が斜めを向いていれば、先に当たる角が変わる。
func _ride_wall_normal(rig: MamachariRig) -> Vector3:
	return rig.transform.basis.orthonormalized().inverse() * (Basis(Vector3.UP, ride_yaw) * Vector3.BACK)


## 乗り手が投げ出された：自転車を入れ物から外して、凹んだまま転がす。
func _wreck_ride(gs: QuizGameState, player_index: int, reason: StringName) -> void:
	var is_p1 := player_index == 1
	var rig := _ride_rig(player_index)
	var host := get_parent()
	if rig == null or host == null:
		_dismount_ride(player_index)
		return
	var motion: Dictionary = _ride_motion.get(player_index, {})
	var ride := _ride_controls.get(player_index) as MamachariRide
	var roll_speed := gs._active_wall_speed if gs.game_state == Constants.STATE_PLAYING else 0.0
	var side_sign := -1.0 if is_p1 else 1.0
	if absf(rig.global_position.x) > 0.3:
		side_sign = signf(rig.global_position.x)
	var velocity := Vector3.ZERO
	var spin := Vector3.ZERO
	if reason == &"crash":
		# 壁にぶつかって、はね返されて宙を舞う。最後の一撃のぶんも凹ませる。
		rig.damage.wall_hit(_ride_wall_normal(rig), 1.4)
		velocity = Vector3(1.6 * side_sign, 5.2, -6.5)
		spin = Vector3(5.5, 1.8 * side_sign, 2.4 * side_sign)
	else:
		# コースから落ちた：そのときの勢いのまま落ちていく。
		var dt := maxf(get_process_delta_time(), 0.001)
		var side_now := gs.player_x if is_p1 else gs.player2_x
		var side_speed := (side_now - float(motion.get("x", side_now))) / dt
		velocity = Vector3(clampf(side_speed, -9.0, 9.0), minf(gs.player_vel_y if is_p1 else gs.player2_vel_y, 0.0), 0.0)
		spin = Vector3(0.6, 0.4 * side_sign, -1.8 * signf(side_speed) if absf(side_speed) > 0.5 else 1.2 * side_sign)
	if ride != null:
		ride.hit_elapsed = -1.0
	MamachariRider.release_hands(p1_parts if is_p1 else p2_parts)
	if _ride_wrecks.has(player_index) and is_instance_valid(_ride_wrecks[player_index]):
		(_ride_wrecks[player_index] as MamachariWreck).queue_free()
	_ride_wrecks[player_index] = MamachariWreck.launch(rig, host, velocity, spin, roll_speed)
	_ride_rigs.erase(player_index)
	_ride_motion.erase(player_index)
	_ride_controls.erase(player_index)
	_ride_damage_time.erase(player_index)


## Start [param player_index]'s parts at [param pose] (part key -> global Transform3D, the same
## keys as the skeleton builder's) and blend them into the live animation over [param duration] s.
func begin_pose_handoff(player_index: int, pose: Dictionary, duration: float) -> void:
	if pose.is_empty():
		_pose_handoffs.erase(player_index)
		return
	_pose_handoffs[player_index] = {"pose": pose, "t": 0.0, "duration": maxf(duration, 0.01)}


func has_pose_handoff(player_index: int) -> bool:
	return _pose_handoffs.has(player_index)


func _apply_pose_handoffs() -> void:
	if _pose_handoffs.is_empty():
		return
	var dt := get_process_delta_time()
	for player_index: int in _pose_handoffs.keys():
		var handoff: Dictionary = _pose_handoffs[player_index]
		# The first frame shows the cast's pose exactly.
		var weight := smoothstep(0.0, 1.0, float(handoff.t) / float(handoff.duration))
		handoff.t = float(handoff.t) + dt
		var parts: Dictionary = p1_parts if player_index == 1 else p2_parts
		var pose: Dictionary = handoff.pose
		var target := {}
		for key: Variant in parts:
			if parts[key] is Node3D and pose.has(key):
				target[key] = (parts[key] as Node3D).global_transform
		# Hierarchy order: parents are written before their children read them.
		for key: Variant in target:
			var start: Transform3D = pose[key]
			var finish: Transform3D = target[key]
			if start.basis.determinant() * finish.basis.determinant() < 0.0:
				start.basis.x = -start.basis.x
			(parts[key] as Node3D).global_transform = start.interpolate_with(finish, weight)
		if weight >= 1.0:
			_pose_handoffs.erase(player_index)


func _apply_result_locomotion(gs: QuizGameState, player_index: int, parts: Dictionary, rig: AnimationRig) -> bool:
	var walking := gs.result_presentation_active and gs.result_ceremony_phase in [
		QuizGameState.ResultCeremonyPhase.ASSEMBLE, QuizGameState.ResultCeremonyPhase.WALK]
	var waiting := gs.game_state == Constants.STATE_GOAL_RACE and gs.has_player_reached_goal(player_index)
	var height := gs.player_y if player_index == 1 else gs.player2_y
	if not walking and not (waiting and height <= 0.0):
		return false
	var clip := "Walk_Loop" if walking else AnimationRig.UAL_IDLE
	if not rig.is_rigged or not rig.play_ual_clip(clip):
		_animate_skeleton(parts, 0.0, 0.0, walking, _run_phase * 0.45, player_index == 2, 0)
		return true
	var ap := rig.aps[AnimationRig.SLOT_UAL] as AnimationPlayer
	if ap != null:
		ap.speed_scale = 1.0
	_apply_skeleton_pose(parts, rig.active_skeleton, rig.active_bone_indices, rig.mirror_x)
	return true


## Underground both turn round on their lift towers toward the duel camera (presentation only), the same
## way the finale turns them to its lens: about the pelvis.
func _apply_sudden_death_facing(gs: QuizGameState) -> void:
	if gs.game_state != Constants.STATE_SUDDEN_DEATH or is_zero_approx(gs.sudden_death_facing):
		return
	for parts: Dictionary in [p1_parts, p2_parts]:
		var pelvis := parts.get("pelvis") as Node3D
		if pelvis != null:
			pelvis.rotation.y = wrapf(pelvis.rotation.y + gs.sudden_death_facing, -PI, PI)


func _apply_result_camera_facing(gs: QuizGameState) -> void:
	if not (
		gs.result_presentation_active
		and gs.game_state in [Constants.STATE_RESULT_CEREMONY, Constants.STATE_CLEAR]
		and gs.result_ceremony_phase >= QuizGameState.ResultCeremonyPhase.SCORE_ROLL
	):
		return
	var p1_pelvis := p1_parts.get("pelvis") as Node3D
	if p1_pelvis != null:
		p1_pelvis.rotation.y = wrapf(p1_pelvis.rotation.y + PI, -PI, PI)
	var p2_pelvis := p2_parts.get("pelvis") as Node3D
	if p2_pelvis != null:
		p2_pelvis.rotation.y = wrapf(p2_pelvis.rotation.y + PI, -PI, PI)

func _set_parts_visible(parts: Dictionary, vis: bool) -> void:
	if not parts or not parts.has("meshes"): return
	# ラグドール有効時は、物理体に置換した表示メッシュ(_RAGDOLL_HIDE_KEYS)を
	# 表示要求時も隠したままにする。これをしないと毎フレームの再表示で表示メッシュ
	# (=目標ゴースト)が物理体と二重に描画され、揺れた瞬間に分離して見える。
	var hidden := {}
	if vis and USE_ACTIVE_RAGDOLL:
		var rag_active: bool = (not _p1_ragdoll.is_empty()) if parts == p1_parts else (not _p2_ragdoll.is_empty())
		if rag_active:
			for k in _RAGDOLL_HIDE_KEYS:
				var n = parts.get(k)
				if n: hidden[n] = true
	# Hands are Node3D roots containing several MeshInstance3D children. Restoring
	# only the child meshes leaves the hidden parent in place after a ragdoll ends.
	for key: String in _RAGDOLL_HIDE_KEYS:
		var part_root := parts.get(key) as Node3D
		if part_root != null and not part_root is MeshInstance3D:
			part_root.visible = vis and not hidden.has(part_root)
	for mesh: MeshInstance3D in parts["meshes"]:
		if mesh: mesh.visible = vis and not hidden.has(mesh)



func _animate_skeleton(parts: Dictionary, py: float, vy: float, is_playing: bool, phase: float, is_p2: bool, emote: int = 0) -> void:
	var pelvis: Node3D = parts["pelvis"]
	var spine_node: Node3D = parts["spine"]
	var neck_node: Node3D = parts["neck"]
	var head: Node3D = parts["head_pivot"]
	var l_shoulder: Node3D = parts["l_shoulder"]
	var r_shoulder: Node3D = parts["r_shoulder"]
	var l_elbow: Node3D = parts["l_elbow"]
	var r_elbow: Node3D = parts["r_elbow"]
	var l_wrist: Node3D = parts["l_wrist"]
	var r_wrist: Node3D = parts["r_wrist"]
	var l_hip: Node3D = parts["l_hip"]
	var r_hip: Node3D = parts["r_hip"]
	var l_knee: Node3D = parts["l_knee"]
	var r_knee: Node3D = parts["r_knee"]
	var l_ankle: Node3D = parts["l_ankle"]
	var r_ankle: Node3D = parts["r_ankle"]
	var l_toe: Node3D = parts["l_toe"]
	var r_toe: Node3D = parts["r_toe"]

	# Base resets 窶・all joints
	pelvis.position = Vector3(0, BASE_Y + 0.9, 0)
	pelvis.rotation = Vector3.ZERO
	spine_node.rotation = Vector3.ZERO
	neck_node.rotation = Vector3.ZERO
	head.rotation = Vector3.ZERO
	l_shoulder.rotation = Vector3.ZERO
	r_shoulder.rotation = Vector3.ZERO
	l_elbow.rotation = Vector3.ZERO
	r_elbow.rotation = Vector3.ZERO
	l_wrist.rotation = Vector3.ZERO
	r_wrist.rotation = Vector3.ZERO
	l_hip.rotation = Vector3.ZERO
	r_hip.rotation = Vector3.ZERO
	l_knee.rotation = Vector3.ZERO
	r_knee.rotation = Vector3.ZERO
	l_ankle.rotation = Vector3.ZERO
	r_ankle.rotation = Vector3.ZERO
	l_toe.rotation = Vector3.ZERO
	r_toe.rotation = Vector3.ZERO
	
	if py < -1.0:
		# Flail 窶・falling into the ocean
		var flail := sin(_time * 25.0) * PI * 0.4
		l_hip.rotation.x = flail
		r_hip.rotation.x = -flail
		l_shoulder.rotation.x = PI + flail
		r_shoulder.rotation.x = PI - flail
		l_wrist.rotation.x = sin(_time * 30.0) * 0.6
		r_wrist.rotation.x = -sin(_time * 30.0) * 0.6
		l_ankle.rotation.x = -PI / 6.0
		r_ankle.rotation.x = -PI / 6.0
		spine_node.rotation.z = sin(_time * 12.0) * 0.2
		var ang_speed = 5.0 if not is_p2 else 6.0
		pelvis.rotation.y = _time * ang_speed
	elif py > 0.01:
		# Jump
		spine_node.rotation.x = -0.08  # slight backward lean in air
		if vy > 0.0:
			l_hip.rotation.x = -PI / 4.0
			l_knee.rotation.x = PI / 4.0
			r_hip.rotation.x = 0.0
			r_knee.rotation.x = PI / 8.0
			l_shoulder.rotation.x = PI / 1.5
			r_shoulder.rotation.x = PI / 1.5
			l_elbow.rotation.x = -PI / 4.0
			r_elbow.rotation.x = -PI / 4.0
			# Toes point down during ascent
			l_ankle.rotation.x = -PI / 5.0
			r_ankle.rotation.x = -PI / 5.0
			l_toe.rotation.x = -PI / 8.0
			r_toe.rotation.x = -PI / 8.0
		else:
			l_hip.rotation.x = 0.0
			l_knee.rotation.x = 0.0
			r_hip.rotation.x = 0.0
			r_knee.rotation.x = 0.0
			l_shoulder.rotation.x = PI / 3.0
			r_shoulder.rotation.x = PI / 3.0
			l_elbow.rotation.x = -PI / 6.0
			r_elbow.rotation.x = -PI / 6.0
			# Ankles flex for landing
			l_ankle.rotation.x = PI / 8.0
			r_ankle.rotation.x = PI / 8.0
	else:
		if is_playing and emote > 0:
			_animate_emote(parts, emote, is_p2)
		else:
			# Run/Stand
			var swing: float = 0.0
			var bob: float = 0.0
			if is_playing:
				swing = sin(phase)
				bob = abs(cos(phase)) * 0.15 # Bobbing
			pelvis.position.y = BASE_Y + 0.9 + bob
			pelvis.rotation.x = 0.15 # Forward lean
			
			# Spine: subtle counter-twist to hips for natural run
			spine_node.rotation.y = swing * 0.08
			spine_node.rotation.x = -0.05  # slight upright correction
			
			# Neck: counter the spine twist to keep head stable
			neck_node.rotation.y = -swing * 0.05
			neck_node.rotation.x = 0.03
			
			head.rotation.x = -0.1 # Keep head looking up
			
			# Hips
			l_hip.rotation.x = swing * 0.6
			r_hip.rotation.x = -swing * 0.6
			
			# Knees (bend when leg is going backward -> positive swing)
			l_knee.rotation.x = clampf(-swing * 0.8, 0.0, PI/2.0)
			r_knee.rotation.x = clampf(swing * 0.8, 0.0, PI/2.0)
			
			# Ankles: flex with step cycle
			l_ankle.rotation.x = swing * 0.15
			r_ankle.rotation.x = -swing * 0.15
			
			# Toes: push-off during running
			if is_playing:
				l_toe.rotation.x = clampf(swing * 0.3, -PI/8.0, PI/8.0)
				r_toe.rotation.x = clampf(-swing * 0.3, -PI/8.0, PI/8.0)
			
			# Shoulders
			l_shoulder.rotation.x = -swing * 0.7
			r_shoulder.rotation.x = swing * 0.7
			
			# Elbows
			l_elbow.rotation.x = -PI/4.0 + clampf(-swing * 0.2, -PI/8.0, 0.0)
			r_elbow.rotation.x = -PI/4.0 + clampf(swing * 0.2, -PI/8.0, 0.0)
			
			# Wrists: natural follow-through swing
			if is_playing:
				l_wrist.rotation.x = sin(phase + 0.4) * 0.15
				r_wrist.rotation.x = sin(phase + 0.4 + PI) * 0.15
		
		# Hat sway animation
		_update_bobblehead(parts, is_p2, is_playing, phase)

func _update_bobblehead(parts: Dictionary, is_p2: bool, is_playing: bool, phase: float) -> void:
	"""帽子のボブルヘッド/スウェイアニメーション更新（_animate_skeletonとFBXリグの両方から呼ばれる）"""
	if not parts.has("hat_mount") or parts["hat_mount"] == null:
		return
	var hat_m: Node3D = parts["hat_mount"]
	var bobble: Dictionary = _p1_bobble if not is_p2 else _p2_bobble
	var hat_id := _p2_hat_id if is_p2 else _p1_hat_id
	if hat_id == HatData.HAT_BOUSI or HatFactory.has_chin_strap(hat_id):
		# キリンは分離した頭部だけが追従する。帽体・脚・胴体・首は揺らさない。
		# アゴ紐付きの帽子は頭に固定する（揺らすと紐が顔から浮く）。
		hat_m.rotation = Vector3.ZERO
		return
	
	if bobble["active"]:
		# 赤ベコモード: バネ物理で首を揺らす
		var spring_k: float = 18.0
		var damping: float = 3.5
		var max_angle: float = 0.4
		var delta: float = get_process_delta_time()
		
		var head_pivot: Node3D = parts.get("head_pivot", null)
		var force_x: float = 0.0
		var force_z: float = 0.0
		
		if head_pivot:
			var current_head_rot: float = head_pivot.rotation.x
			var head_delta: float = current_head_rot - float(bobble["prev_head_y"])
			bobble["prev_head_y"] = current_head_rot
			force_x += head_delta * 8.0
		
		if is_playing:
			force_x += sin(phase * 2.0) * 0.8
			force_z += cos(phase * 1.3) * 0.5
		
		var accel_x: float = -spring_k * float(bobble["angle_x"]) - damping * float(bobble["vel_x"]) + force_x * 6.0
		var accel_z: float = -spring_k * float(bobble["angle_z"]) - damping * float(bobble["vel_z"]) + force_z * 6.0
		bobble["vel_x"] = float(bobble["vel_x"]) + accel_x * delta
		bobble["vel_z"] = float(bobble["vel_z"]) + accel_z * delta
		bobble["angle_x"] = float(bobble["angle_x"]) + float(bobble["vel_x"]) * delta
		bobble["angle_z"] = float(bobble["angle_z"]) + float(bobble["vel_z"]) * delta
		
		bobble["angle_x"] = clampf(float(bobble["angle_x"]), -max_angle, max_angle)
		bobble["angle_z"] = clampf(float(bobble["angle_z"]), -max_angle, max_angle)
		
		hat_m.rotation.x = float(bobble["angle_x"])
		hat_m.rotation.z = float(bobble["angle_z"])
	elif is_playing:
		var hat_sway_x := sin(phase + 0.3) * 0.06
		var hat_sway_z := sin(phase * 0.7 + 0.5) * 0.04
		hat_m.rotation.x = hat_sway_x
		hat_m.rotation.z = hat_sway_z
	else:
		if not bobble["active"]:
			hat_m.rotation = Vector3.ZERO

func _animate_struggle(parts: Dictionary, timer: float) -> void:
	var pelvis: Node3D = parts["pelvis"]
	var spine_node: Node3D = parts["spine"]
	var neck_node: Node3D = parts["neck"]
	var l_shoulder: Node3D = parts["l_shoulder"]
	var r_shoulder: Node3D = parts["r_shoulder"]
	var l_elbow: Node3D = parts["l_elbow"]
	var r_elbow: Node3D = parts["r_elbow"]
	var l_wrist: Node3D = parts["l_wrist"]
	var r_wrist: Node3D = parts["r_wrist"]
	var l_hip: Node3D = parts["l_hip"]
	var r_hip: Node3D = parts["r_hip"]
	var l_knee: Node3D = parts["l_knee"]
	var r_knee: Node3D = parts["r_knee"]
	var l_ankle: Node3D = parts["l_ankle"]
	var r_ankle: Node3D = parts["r_ankle"]

	var decay: float = 1.0 - (timer / 2.0)
	var fast: float = sin(_time * 18.0) * decay
	var slow: float = sin(_time * 7.0) * decay
	
	pelvis.position = Vector3(0, BASE_Y + 0.9, 0)
	pelvis.rotation = Vector3(0, sin(_time * 4.0) * decay * 0.3, slow * 0.25)
	
	# Spine writhes in agony
	spine_node.rotation.z = sin(_time * 10.0) * decay * 0.3
	spine_node.rotation.x = cos(_time * 8.0) * decay * 0.15
	
	# Neck thrashes
	neck_node.rotation.x = sin(_time * 14.0) * decay * 0.25
	neck_node.rotation.z = cos(_time * 11.0) * decay * 0.2
	
	l_shoulder.rotation.x = -PI * 0.8 + fast * PI * 0.5
	r_shoulder.rotation.x = -PI * 0.8 - fast * PI * 0.5
	l_shoulder.rotation.z = slow * 0.4
	r_shoulder.rotation.z = -slow * 0.4
	
	l_elbow.rotation.x = -0.2
	r_elbow.rotation.x = -0.2
	
	# Wrists flail desperately
	l_wrist.rotation.x = sin(_time * 22.0) * decay * 0.5
	r_wrist.rotation.x = -sin(_time * 22.0) * decay * 0.5
	
	l_hip.rotation.x = fast * 0.6
	r_hip.rotation.x = -fast * 0.6
	l_knee.rotation.x = 0.5
	r_knee.rotation.x = 0.5
	
	# Ankles tense up
	l_ankle.rotation.x = -PI / 6.0 * decay
	r_ankle.rotation.x = -PI / 6.0 * decay

func _create_detailed_hand(color: Color, is_left: bool, parts: Dictionary, prefix: String) -> Dictionary:
	var hand_root = Node3D.new()
	var meshes: Array = []

	# Palm
	var palm = _create_box(Vector3(0.09, 0.10, 0.05), color)
	palm.position = Vector3(0, -0.10, 0)
	hand_root.add_child(palm)
	meshes.append(palm)

	# Thumb - 2 segments
	var thumb_root = Node3D.new()
	var thumb_x = 0.10 if is_left else -0.10
	thumb_root.position = Vector3(thumb_x, -0.05, 0.04)
	thumb_root.rotation = Vector3(deg_to_rad(-20), deg_to_rad(45 if is_left else -45), deg_to_rad(30 if is_left else -30))
	hand_root.add_child(thumb_root)
	parts[prefix + "thumb_prox"] = thumb_root

	var thumb_prox = _create_box(Vector3(0.025, 0.04, 0.03), color)
	thumb_prox.position = Vector3(0, -0.04, 0)
	thumb_root.add_child(thumb_prox)
	meshes.append(thumb_prox)

	var thumb_joint = Node3D.new()
	thumb_joint.position = Vector3(0, -0.08, 0)
	thumb_joint.rotation = Vector3(deg_to_rad(-15), 0, 0)
	thumb_root.add_child(thumb_joint)
	parts[prefix + "thumb_dist"] = thumb_joint

	var thumb_dist = _create_box(Vector3(0.025, 0.035, 0.03), color)
	thumb_dist.position = Vector3(0, -0.035, 0)
	thumb_joint.add_child(thumb_dist)
	meshes.append(thumb_dist)

	# Fingers - 3 segments
	var finger_lengths = [0.08, 0.09, 0.085, 0.065]
	var finger_widths = 0.022
	var finger_depths = 0.025

	var finger_names = ["index", "middle", "ring", "pinky"]

	for i in range(4):
		var fname = finger_names[i]
		var base_length = finger_lengths[i]

		var finger_root = Node3D.new()
		var offset_x = (0.066 - (i * 0.044)) if is_left else (-0.066 + (i * 0.044))
		finger_root.position = Vector3(offset_x, -0.20, 0.0)

		var spread_angle = deg_to_rad((1.5 - i) * 5)
		if not is_left:
			spread_angle = -spread_angle
		finger_root.rotation = Vector3(deg_to_rad(-5), 0, spread_angle)
		hand_root.add_child(finger_root)
		parts[prefix + fname + "_prox"] = finger_root

		# Proximal
		var prox_len = base_length * 0.4
		var prox = _create_box(Vector3(finger_widths, prox_len, finger_depths), color)
		prox.position = Vector3(0, -prox_len, 0)
		finger_root.add_child(prox)
		meshes.append(prox)

		var joint1 = Node3D.new()
		joint1.position = Vector3(0, -prox_len * 2, 0)
		joint1.rotation = Vector3(deg_to_rad(-10), 0, 0)
		finger_root.add_child(joint1)
		parts[prefix + fname + "_mid"] = joint1

		# Middle
		var mid_len = base_length * 0.35
		var mid = _create_box(Vector3(finger_widths, mid_len, finger_depths), color)
		mid.position = Vector3(0, -mid_len, 0)
		joint1.add_child(mid)
		meshes.append(mid)

		var joint2 = Node3D.new()
		joint2.position = Vector3(0, -mid_len * 2, 0)
		joint2.rotation = Vector3(deg_to_rad(-10), 0, 0)
		joint1.add_child(joint2)
		parts[prefix + fname + "_dist"] = joint2

		# Distal
		var dist_len = base_length * 0.25
		var dist = _create_box(Vector3(finger_widths, dist_len, finger_depths), color)
		dist.position = Vector3(0, -dist_len, 0)
		joint2.add_child(dist)
		meshes.append(dist)

	return {"root": hand_root, "meshes": meshes}

func _get_explosion_spawn_root() -> Node:
	var parent := get_parent()
	return parent if parent else self


func _is_preview_subviewport() -> bool:
	return get_viewport() is SubViewport


func _set_rig_scenes_visible(is_p1: bool, vis: bool) -> void:
	var prefix := "P1" if is_p1 else "P2"
	for child in get_children():
		if str(child.name).begins_with(prefix):
			child.visible = vis


func _clear_explosion_bodies(is_p1: bool) -> void:
	var bodies := _p1_explosion_bodies if is_p1 else _p2_explosion_bodies
	for body in bodies:
		if is_instance_valid(body):
			body.queue_free()
	bodies.clear()
	if is_p1:
		_p1_death_point = Vector3.INF
	else:
		_p2_death_point = Vector3.INF


## 砕けた瞬間の破片の真ん中を、死んだ所として覚える。
func _remember_death_point(is_p1: bool, bodies: Array[RigidBody3D]) -> void:
	var center := Vector3.ZERO
	var count := 0
	for body: RigidBody3D in bodies:
		if body != null and is_instance_valid(body) and body.is_inside_tree():
			center += body.global_position
			count += 1
	if count == 0:
		return
	if is_p1:
		_p1_death_point = center / float(count)
	else:
		_p2_death_point = center / float(count)


## 破片の当たり判定の大きさ。visual_scale は画面で見えていた（ワールドの）scale。
func _mesh_box_size(mesh_inst: MeshInstance3D, visual_scale: Vector3) -> Vector3:
	var size := Vector3(0.18, 0.18, 0.18)
	var box := mesh_inst.mesh as BoxMesh
	if box:
		size = box.size * visual_scale.abs()
	elif mesh_inst.mesh:
		size = mesh_inst.mesh.get_aabb().size * visual_scale.abs()
	return size.max(Vector3.ONE * EXPLOSION_MIN_COLLISION_SIZE)


## Called in the shark contact signal, so the visible body breaks apart in
## that same frame even when the world already updated the player this tick.
## 食われた体は壁激突と同じ爆発・揺れ・四肢爆散で砕く。
func begin_ocean_shark_explosion(player_index: int, gs: QuizGameState = null) -> void:
	var is_p1 := player_index == 1
	if (_p1_exploding if is_p1 else _p2_exploding):
		return
	var parts := p1_parts if is_p1 else p2_parts
	if parts.is_empty():
		return
	if is_p1:
		_p1_exploding = true
	else:
		_p2_exploding = true
	AudioManager.play_sfx(&"shark_bite")
	_init_explosion(parts, is_p1, false, -5.0)
	_play_wall_burst(is_p1, gs)
	_set_parts_visible(parts, false)


func _init_explosion(parts: Dictionary, is_p1: bool, force_non_forward: bool = false, sound_trim_db: float = 0.0) -> void:
	if not parts or not parts.has("meshes"):
		return
	_hide_rig_scenes(is_p1)
	_clear_explosion_bodies(is_p1)

	var all_meshes: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in parts["meshes"]:
		all_meshes.append(mesh)
	if parts.has("hat_meshes"):
		for hat_mesh: MeshInstance3D in parts["hat_meshes"]:
			all_meshes.append(hat_mesh)

	var spawn_root := _get_explosion_spawn_root()
	var is_preview := _is_preview_subviewport()
	var bodies: Array[RigidBody3D] = []

	for mesh: MeshInstance3D in all_meshes:
		if not is_instance_valid(mesh):
			continue
		mesh.visible = false

		var gt := mesh.global_transform
		var gx := gt.origin.x - global_position.x
		var sx := 1.0 if gx >= 0.0 else -1.0

		var piece := _create_explosion_piece(mesh, is_p1)

		spawn_root.add_child(piece)
		# 剛体の scale は物理側で捨てられるので、見た目の大きさは子の visual に持たせる。
		piece.global_transform = gt.orthonormalized()

		var impulse_z := randf_range(EXPLOSION_IMPULSE_Z_MIN, EXPLOSION_IMPULSE_Z_MAX)
		if force_non_forward:
			# メニューは前方=-Z、本編は前方=+Z。どちらも必ず逆側へ分散させる。
			var backward_z_sign := 1.0 if is_preview else -1.0
			impulse_z = backward_z_sign * randf_range(
				WALL_EXPLOSION_BACKWARD_Z_MIN,
				WALL_EXPLOSION_BACKWARD_Z_MAX
			)
		var impulse := Vector3(
			sx * randf_range(EXPLOSION_IMPULSE_X_MIN, EXPLOSION_IMPULSE_X_MAX),
			randf_range(EXPLOSION_IMPULSE_Y_MIN, EXPLOSION_IMPULSE_Y_MAX),
			impulse_z
		)
		# X/Z 回転を強めにして着地後も転がりやすくする
		var torque := Vector3(
			randf_range(EXPLOSION_TORQUE_MIN, EXPLOSION_TORQUE_MAX),
			randf_range(EXPLOSION_TORQUE_MIN * 0.35, EXPLOSION_TORQUE_MAX * 0.35),
			randf_range(EXPLOSION_TORQUE_MIN, EXPLOSION_TORQUE_MAX)
		)
		if is_preview:
			piece.mass = randf_range(0.35, 0.65)
			piece.gravity_scale = 2.3
			piece.linear_damp = 0.06
			piece.angular_damp = 0.05

		if force_non_forward:
			# 壁衝突は質量に左右されない控えめな速度指定にし、画面外へ消えにくくする。
			piece.linear_velocity = Vector3(
				sx * randf_range(WALL_EXPLOSION_SIDE_SPEED_MIN, WALL_EXPLOSION_SIDE_SPEED_MAX),
				randf_range(WALL_EXPLOSION_UP_SPEED_MIN, WALL_EXPLOSION_UP_SPEED_MAX),
				impulse_z
			)
			piece.angular_velocity = Vector3(
				randf_range(-WALL_EXPLOSION_SPIN_MAX, WALL_EXPLOSION_SPIN_MAX),
				randf_range(-WALL_EXPLOSION_SPIN_MAX * 0.35, WALL_EXPLOSION_SPIN_MAX * 0.35),
				randf_range(-WALL_EXPLOSION_SPIN_MAX, WALL_EXPLOSION_SPIN_MAX)
			)
		else:
			if is_preview:
				impulse *= 1.45
				torque *= 1.35
			piece.apply_central_impulse(impulse)
			piece.apply_torque_impulse(torque)
			# 初速の回転を与えて床での転がりを強調
			piece.angular_velocity = Vector3(
				randf_range(-14.0, 14.0),
				randf_range(-4.0, 4.0),
				randf_range(-14.0, 14.0)
			)
		bodies.append(piece)

	if is_p1:
		_p1_explosion_bodies = bodies
	else:
		_p2_explosion_bodies = bodies
	_remember_death_point(is_p1, bodies)
	if not bodies.is_empty():
		AudioManager.play_sfx(&"body_burst", sound_trim_db)


## Shared by the real death path and covered first-use rendering.
func _create_explosion_piece(mesh: MeshInstance3D, is_p1: bool) -> RigidBody3D:
	var piece := RigidBody3D.new()
	piece.mass = randf_range(0.22, 0.45)
	piece.gravity_scale = 2.0
	piece.linear_damp = 0.05
	piece.angular_damp = 0.06
	piece.continuous_cd = true
	piece.collision_layer = 0
	piece.collision_mask = 1
	var phys_mat := PhysicsMaterial.new()
	phys_mat.friction = EXPLOSION_PHYSICS_FRICTION
	phys_mat.bounce = EXPLOSION_PHYSICS_BOUNCE
	piece.physics_material_override = phys_mat
	piece.set_meta("player_death_shard", true)
	piece.set_meta("preview_death_shard_p1", is_p1)
	# 帽子は GLB の親ノードで縮めてあるので、ローカルの scale ではなく
	# 画面で見えていた大きさ（ワールドの scale）を破片に引き継ぐ。
	var visual_scale := mesh.global_transform.basis.get_scale() if mesh.is_inside_tree() else mesh.scale
	piece.set_meta("base_scale", visual_scale)
	piece.set_meta("groove_offset", randf_range(-0.42, 0.42))

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = _mesh_box_size(mesh, visual_scale)
	col.shape = shape
	# 帽子のメッシュは原点が中心とは限らないので、当たり判定を見た目の中心へ寄せる。
	if mesh.mesh and not (mesh.mesh is BoxMesh):
		col.position = mesh.mesh.get_aabb().get_center() * visual_scale
	piece.add_child(col)

	var visual := MeshInstance3D.new()
	if mesh.mesh:
		visual.mesh = mesh.mesh
	if mesh.material_override:
		visual.material_override = mesh.material_override
	visual.scale = visual_scale
	piece.add_child(visual)
	return piece


## 2 人プレイで脱落したときのラグドール（手足がばらける）と、乗り移るゴースト（半透明・不透明）と
## その演出。どれも試合中に初めて出るので、試合の準備でカメラの前に一度出して描く。holder を捨てるとき片付く。
func begin_duo_render_prewarm(camera: Camera3D, holder: Node3D) -> int:
	var drawn := 0
	var ragdolls: Array[Dictionary] = []
	var limb_visibility: Array[Dictionary] = []
	for is_p1: bool in [true, false]:
		var parts: Dictionary = p1_parts if is_p1 else p2_parts
		if parts.is_empty() or not parts.has("pelvis"):
			continue
		# _setup_ragdoll は本物の手足を隠すので、片付けるときに元の見え方へ戻す。
		var shown := {}
		for key: String in _RAGDOLL_HIDE_KEYS:
			var limb := parts.get(key) as Node3D
			if limb != null and is_instance_valid(limb):
				shown[limb] = limb.visible
		var ragdoll := _setup_ragdoll(parts, is_p1)
		ragdolls.append(ragdoll)
		limb_visibility.append(shown)
		var container := ragdoll.container as Node3D
		container.process_mode = Node.PROCESS_MODE_DISABLED
		for body: Variant in (ragdoll.rag.bodies as Dictionary).values():
			if body is RigidBody3D:
				(body as RigidBody3D).freeze = true
			if body is CollisionObject3D:
				(body as CollisionObject3D).collision_layer = 0
				(body as CollisionObject3D).collision_mask = 0
		var pelvis := parts["pelvis"] as Node3D
		container.global_position += camera.global_transform * Vector3(-2.4 if is_p1 else 2.4, -1.2, -8.0) - pelvis.global_position
		drawn += 1
	# 片付けは holder を捨てるときにまとめて 1 回（同じ関数を 2 回つなぐと 2 回目がつながらない）。
	holder.tree_exiting.connect(_end_duo_render_prewarm.bind(ragdolls, limb_visibility), CONNECT_ONE_SHOT)
	for player_index: int in [1, 2]:
		var ghost := create_ghost_rider_visual(player_index)
		holder.add_child(ghost)
		ghost.global_position = camera.global_transform * Vector3(-1.2 if player_index == 1 else 1.2, -0.8, -6.5)
		var solid := create_ghost_rider_visual(player_index)
		holder.add_child(solid)
		solid.global_position = camera.global_transform * Vector3(-1.2 if player_index == 1 else 1.2, 0.6, -6.5)
		make_ghost_rider_opaque(solid)
		drawn += 2
	var presenter := GhostRiderPresentation.new()
	presenter.player_controller = self
	holder.add_child(presenter)
	var rider := holder.get_child(holder.get_child_count() - 2) as Node3D
	presenter.begin(rider, 2, 0.6, 0.0)
	presenter.play_awaken(camera.global_transform * Vector3(0.0, 0.0, -6.0), Vector3.BACK)
	presenter.play_mount_impact(camera.global_transform * Vector3(0.6, -0.4, -6.0), Vector3.UP)
	for _step: int in range(3):
		presenter.update_effects(1.0 / 60.0, true)
	# 魂の尾は動いたぶんしか形ができない。update_effects のあとに置く（update_effects は尾を作り直す）。
	presenter.show_trail_for_prewarm(
		camera.global_transform * Vector3(-0.6, 0.4, -6.0), camera.global_transform * Vector3(0.6, 1.0, -6.0)
	)
	return drawn


func _end_duo_render_prewarm(ragdolls: Array[Dictionary], limb_visibility: Array[Dictionary]) -> void:
	for ragdoll: Dictionary in ragdolls:
		_teardown_ragdoll(ragdoll)
	for shown: Dictionary in limb_visibility:
		for limb: Variant in shown:
			if is_instance_valid(limb):
				(limb as Node3D).visible = bool(shown[limb])


## Render the exact death mesh/material combinations without killing a player,
## hiding the live rig, emitting signals, or enabling any physics collisions.
func begin_death_render_prewarm(camera: Camera3D) -> Node3D:
	var holder := Node3D.new()
	holder.name = "DeathPiecesPrewarm"
	camera.add_child(holder)
	for player_index: int in range(2):
		var parts: Dictionary = p1_parts if player_index == 0 else p2_parts
		var meshes: Array = parts.get("meshes", []).duplicate()
		meshes.append_array(parts.get("hat_meshes", []))
		for index: int in range(meshes.size()):
			var mesh := meshes[index] as MeshInstance3D
			if not is_instance_valid(mesh):
				continue
			var piece := _create_explosion_piece(mesh, player_index == 0)
			piece.freeze = true
			piece.collision_mask = 0
			holder.add_child(piece)
			piece.position = Vector3(
				(index % 8 - 4) * 0.35,
				floorf(float(index) / 8.0) * 0.4 - 0.5,
				-5.0 - player_index
			)
		# 間違えたときの点滅（_apply_health_pose）で半透明になった体。体の部品と同じメッシュ・材質で描く。
		var body_meshes: Array = parts.get("meshes", [])
		for index: int in range(body_meshes.size()):
			var mesh := body_meshes[index] as MeshInstance3D
			if not is_instance_valid(mesh) or mesh.mesh == null:
				continue
			var flash := MeshInstance3D.new()
			flash.name = "DamageFlashPrewarm%d_%d" % [player_index, index]
			flash.mesh = mesh.mesh
			flash.material_override = mesh.material_override
			flash.transparency = DAMAGE_FLASH_TRANSPARENCY
			flash.scale = mesh.scale
			holder.add_child(flash)
			flash.position = Vector3(
				(index % 8 - 4) * 0.35,
				floorf(float(index) / 8.0) * 0.4 + 0.9,
				-5.5 - player_index
			)
	# サメにかまれたとき・壁に激突したときの爆発の演出（作り置きの物を、カメラの前で一度鳴らす）。
	# 準備の覆いを外すとき（holder を捨てるとき）にしまう。
	_ensure_wall_burst_pool()
	if not _wall_burst_pool.is_empty():
		var fx := _wall_burst_pool[0]
		var serial := _fire_wall_burst_fx(fx, camera.global_transform * Vector3(0.0, -0.4, -7.0))
		holder.tree_exiting.connect(_release_wall_burst_fx.bind(fx, serial), CONNECT_ONE_SHOT)
	return holder


func _hide_rig_scenes(is_p1: bool) -> void:
	_set_rig_scenes_visible(is_p1, false)


func _update_explosion(
		is_p1: bool,
		timer: float,
		sink_debris: bool = false,
		fall_to_groove: bool = false,
		groove_local_x: float = 0.0) -> void:
	var bodies := _p1_explosion_bodies if is_p1 else _p2_explosion_bodies
	var should_sink := sink_debris or fall_to_groove
	var i := bodies.size() - 1
	while i >= 0:
		var body := bodies[i]
		if not is_instance_valid(body):
			bodies.remove_at(i)
			i -= 1
			continue

		if timer >= EXPLOSION_DEBRIS_LIFETIME or body.global_position.y <= EXPLOSION_KILL_Y:
			body.queue_free()
			bodies.remove_at(i)
			i -= 1
			continue

		if fall_to_groove and timer < 1.8:
			var target_x := groove_local_x + float(body.get_meta("groove_offset", 0.0))
			var dx := target_x - body.global_position.x
			body.apply_central_force(Vector3(dx * 12.0, 0.0, 0.0))

		if should_sink and body.global_position.y < EXPLOSION_SINK_SURFACE_Y:
			var depth := EXPLOSION_SINK_SURFACE_Y - body.global_position.y
			var bscale: Vector3 = body.get_meta("base_scale", Vector3.ONE)
			var shrink := maxf(0.0, 1.0 - depth * 0.1)
			for child in body.get_children():
				if child is MeshInstance3D:
					(child as MeshInstance3D).scale = bscale * shrink

		i -= 1


# ============================================================
# High-Quality Procedural Emotes
# ============================================================
# Each emote uses layered oscillations, secondary motion
# (follow-through on elbows/knees), weight-shifting, and
# distinct personality to feel alive and expressive.
# ============================================================

func _animate_emote(parts: Dictionary, emote: int, is_p2: bool = false) -> void:
	var norm := EmoteData.normalize_emote_id(emote)
	if norm == EmoteData.EMOTE_NONE:
		return
	var t := _time
	match norm:
		EmoteData.EMOTE_GANGNAM:
			_emote_floss(t * 0.82, parts)
		EmoteData.EMOTE_SLIDE_HIP_HOP:
			_emote_floss(t * 1.18, parts)
		EmoteData.EMOTE_MOONWALK:
			_emote_side_groove(t * 0.9, parts, -1.0)
		EmoteData.EMOTE_FLAIR:
			_emote_arm_wave(t * 1.25, parts, 1.15)
		EmoteData.EMOTE_HIP_HOP, EmoteData.EMOTE_HIP_HOP_1:
			_emote_side_groove(t * 1.05, parts, 1.0)
		EmoteData.EMOTE_SILLY:
			_emote_arm_wave(t * 1.35, parts, 0.75)
		EmoteData.EMOTE_SWING:
			_emote_side_groove(t * 0.75, parts, -0.85)
		EmoteData.EMOTE_THRILLER:
			_emote_arm_wave(t * 0.95, parts, 1.35)
		EmoteData.EMOTE_YMCA:
			_emote_arm_wave(t * 1.1, parts, 1.0)
		EmoteData.EMOTE_HOUSE:
			_emote_floss(t * 1.4, parts)
		EmoteData.EMOTE_HEAD_SPINNING:
			_emote_side_groove(t * 1.55, parts, 1.25)
		EmoteData.EMOTE_RUNNING_MAN:
			_emote_floss(t * 1.25, parts)
		EmoteData.EMOTE_HOKEY_POKEY:
			_emote_arm_wave(t * 1.05, parts, 0.95)
		EmoteData.EMOTE_WAVE_HIP_HOP:
			_emote_arm_wave(t * 1.2, parts, 1.1)
		_:
			_emote_floss(t, parts)


# --- Emote 1: Floss Dance ---
# Arms swing in counter-rotation to hips. Snappy, rhythmic.
func _emote_floss(t: float, parts: Dictionary) -> void:
	var pelvis: Node3D = parts["pelvis"]
	var spine_node: Node3D = parts["spine"]
	var neck_node: Node3D = parts["neck"]
	var head: Node3D = parts["head_pivot"]
	var l_shoulder: Node3D = parts["l_shoulder"]
	var r_shoulder: Node3D = parts["r_shoulder"]
	var l_elbow: Node3D = parts["l_elbow"]
	var r_elbow: Node3D = parts["r_elbow"]
	var l_wrist: Node3D = parts["l_wrist"]
	var r_wrist: Node3D = parts["r_wrist"]
	var l_hip: Node3D = parts["l_hip"]
	var r_hip: Node3D = parts["r_hip"]
	var l_knee: Node3D = parts["l_knee"]
	var r_knee: Node3D = parts["r_knee"]
	var l_ankle: Node3D = parts["l_ankle"]
	var r_ankle: Node3D = parts["r_ankle"]

	var bpm_phase := t * 10.0
	var sharp := sin(bpm_phase)
	sharp = sign(sharp) * pow(abs(sharp), 0.6)

	pelvis.position.y = BASE_Y + 0.9
	var hip_bounce: float = abs(sin(bpm_phase * 2.0)) * 0.08
	pelvis.position.y += hip_bounce
	pelvis.rotation.y = sharp * 0.45
	pelvis.rotation.z = sin(bpm_phase) * 0.06

	# Spine counter-twist for emphasis
	spine_node.rotation.y = -sharp * 0.15
	spine_node.rotation.z = sin(bpm_phase + 0.5) * 0.04

	# Neck follows head lag
	neck_node.rotation.y = sharp * 0.08

	head.rotation.y = -sharp * 0.15
	head.rotation.x = sin(bpm_phase * 2.0) * 0.05

	var arm_swing := -sharp
	l_shoulder.rotation.x = 0.0
	l_shoulder.rotation.z = arm_swing * 0.9 + 0.1
	l_elbow.rotation.x = -0.15
	l_elbow.rotation.z = arm_swing * 0.3
	l_wrist.rotation.z = arm_swing * 0.2  # wrist follow-through

	r_shoulder.rotation.x = 0.0
	r_shoulder.rotation.z = arm_swing * 0.9 - 0.1
	r_elbow.rotation.x = -0.15
	r_elbow.rotation.z = arm_swing * 0.3
	r_wrist.rotation.z = arm_swing * 0.2

	# Legs: small alternating weight shift
	var leg_phase := sin(bpm_phase + PI / 4.0)
	l_hip.rotation.x = leg_phase * 0.15
	l_knee.rotation.x = abs(leg_phase) * 0.2
	r_hip.rotation.x = -leg_phase * 0.15
	r_knee.rotation.x = abs(-leg_phase) * 0.2


func _emote_side_groove(t: float, parts: Dictionary, sway_sign: float) -> void:
	var pelvis: Node3D = parts["pelvis"]
	var spine_node: Node3D = parts["spine"]
	var head: Node3D = parts["head_pivot"]
	var l_shoulder: Node3D = parts["l_shoulder"]
	var r_shoulder: Node3D = parts["r_shoulder"]
	var l_hip: Node3D = parts["l_hip"]
	var r_hip: Node3D = parts["r_hip"]
	var phase := t * 7.5
	var sway := sin(phase) * 0.55 * sway_sign
	pelvis.position.y = BASE_Y + 0.9 + abs(sin(phase * 2.0)) * 0.1
	pelvis.rotation.y = sway
	spine_node.rotation.y = -sway * 0.35
	head.rotation.y = sway * 0.2
	l_shoulder.rotation.z = sway * 0.55
	r_shoulder.rotation.z = -sway * 0.55
	l_hip.rotation.x = sin(phase + 0.4) * 0.22
	r_hip.rotation.x = -sin(phase + 0.4) * 0.22


func _emote_arm_wave(t: float, parts: Dictionary, amp: float) -> void:
	var pelvis: Node3D = parts["pelvis"]
	var spine_node: Node3D = parts["spine"]
	var head: Node3D = parts["head_pivot"]
	var l_shoulder: Node3D = parts["l_shoulder"]
	var r_shoulder: Node3D = parts["r_shoulder"]
	var l_elbow: Node3D = parts["l_elbow"]
	var r_elbow: Node3D = parts["r_elbow"]
	var phase := t * 6.0
	var wave := sin(phase) * amp
	pelvis.position.y = BASE_Y + 0.9 + abs(cos(phase)) * 0.07
	pelvis.rotation.y = sin(phase * 0.5) * 0.25
	spine_node.rotation.x = -0.06
	head.rotation.x = sin(phase * 2.0) * 0.08
	l_shoulder.rotation.x = -0.4 + wave * 0.35
	r_shoulder.rotation.x = -0.4 - wave * 0.35
	l_elbow.rotation.x = -0.55 + abs(wave) * 0.25
	r_elbow.rotation.x = -0.55 + abs(wave) * 0.25


# --- Emote 2: Kazotsky Kick (Squat Dance) ---
# Alternating deep squats with leg kicks. High energy.
func _emote_kazotsky(t: float, parts: Dictionary) -> void:
	var pelvis: Node3D = parts["pelvis"]
	var spine_node: Node3D = parts["spine"]
	var neck_node: Node3D = parts["neck"]
	var head: Node3D = parts["head_pivot"]



# ============================================================
# Rigged Animation Support (Mixamo / FBX)
# ============================================================

## space_root を渡すと、骨の向きをその親（ゴーストの乗り手など）の向きと大きさの中で当てる。
## 渡さないときは従来どおりワールドの向きとして当てる（向きを変えない走者用）。
func _apply_skeleton_pose(
	parts: Dictionary,
	skeleton: Skeleton3D,
	bone_indices: Dictionary,
	mirror_x: bool = false,
	space_root: Node3D = null
) -> void:
	"""豈弱ヵ繝ｬ繝ｼ繝 Skeleton3D 縺ｮ鬪ｨ蠎ｧ讓吶ｒ隱ｭ縺ｿ蜿悶ｊ縲√ヶ繝ｭ繝・け縺ｮ繝斐・繝・ヨ縺ｫ驕ｩ逕ｨ縺吶ｋ"""
	if not skeleton or bone_indices.is_empty():
		return
	
	var pelvis: Node3D = parts.get("pelvis")
	if not pelvis:
		return
	var root_basis := (
		space_root.global_basis
		if space_root != null and is_instance_valid(space_root) and space_root.is_inside_tree()
		else Basis.IDENTITY
	)

	var mirror_matrix = Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
	
	# Hips・医・繝ｫ繝薙せ・峨・菴咲ｽｮ縺ｨ蝗櫁ｻ｢繧帝←逕ｨ
	if bone_indices.has("hips"):
		var bone_xform = skeleton.get_bone_global_pose(bone_indices["hips"])
		
		# 蜑埼€ｲ繝ｻ蠕碁€€縺ｮ繝ｫ繝ｼ繝医Δ繝ｼ繧ｷ繝ｧ繝ｳ繧堤┌蜉ｹ蛹悶＠縲〆霆ｸ・井ｸ贋ｸ九・謠ｺ繧鯉ｼ峨・縺ｿ驕ｩ逕ｨ
		pelvis.position = Vector3(
			0.0,
			BASE_Y + bone_xform.origin.y,
			0.0
		)
		
		var new_pelvis_basis = bone_xform.basis.orthonormalized()
		if mirror_x:
			new_pelvis_basis = mirror_matrix * new_pelvis_basis * mirror_matrix
		pelvis.quaternion = Quaternion(new_pelvis_basis)
	
	# 莉･髯阪・蜷・Κ菴阪・縲√げ繝ｭ繝ｼ繝舌Ν蟋ｿ蜍｢(Skeleton3D蜀・・繧ｰ繝ｭ繝ｼ繝舌Ν)繧偵◎縺ｮ縺ｾ縺ｾ莉｣蜈･縺吶ｋ縲・
	var apply_bone = func(part_name: String, bone_key: String, flip: bool = false):
		var node: Node3D = parts.get(part_name)
		if node and bone_indices.has(bone_key):
			var gl_pose = skeleton.get_bone_global_pose(bone_indices[bone_key])
			var new_basis = gl_pose.basis.orthonormalized()
			
			if mirror_x:
				# X霆ｸ縺ｮ蜍輔″繧帝升蜒丞喧・郁｡悟・蠑・1繧堤ｶｭ謖√＠縺､縺､蟾ｦ蜿ｳ縺ｮ蜍輔″繧貞渚霆｢・・
				new_basis = mirror_matrix * new_basis * mirror_matrix
				
			if flip:
				# X霆ｸ蜻ｨ繧翫↓180蠎ｦ蝗櫁ｻ｢縺励€・Y譁ｹ蜷代′鬪ｨ縺ｮ+Y譁ｹ蜷代→荳€閾ｴ縺吶ｋ繧医≧縺ｫ縺吶ｋ
				new_basis = new_basis * Basis(Vector3.RIGHT, PI)
			# 親の大きさ込みで掛けると、部品のローカルには回転だけが残る（0.62 倍の乗り手でも手足が膨らまない）。
			node.global_basis = root_basis * new_basis
	
	# 閭碁ｪｨ繝ｻ鬥厄ｼ・Y譁ｹ蜷代↓讒狗ｯ峨＆繧後※縺・ｋ縺ｮ縺ｧ繝輔Μ繝・・荳崎ｦ・ｼ・
	apply_bone.call("spine", "spine", false)
	apply_bone.call("neck", "neck", false)
	
	# 鬆ｭ・磯ｭ繝悶Ο繝・け縺ｯ+Y譁ｹ蜷代↓菴懊ｉ繧後※縺・ｋ縺ｮ縺ｧ繝輔Μ繝・・荳崎ｦ・ｼ・
	apply_bone.call("head_pivot", "head", false)
	
	# 蟾ｦ閻輔・蜿ｳ閻包ｼ亥・縺ｦ-Y譁ｹ蜷代↓莨ｸ縺ｳ縺ｦ菴懊ｉ繧後※縺・ｋ縺ｮ縺ｧ繝輔Μ繝・・蠢・ｦ・ｼ・
	apply_bone.call("l_shoulder", "l_upper_arm", true)
	apply_bone.call("l_elbow", "l_lower_arm", true)
	apply_bone.call("l_wrist", "l_hand", true)
	
	apply_bone.call("r_shoulder", "r_upper_arm", true)
	apply_bone.call("r_elbow", "r_lower_arm", true)
	apply_bone.call("r_wrist", "r_hand", true)
	
	# 蟾ｦ閼壹・蜿ｳ閼夲ｼ医ヵ繝ｪ繝・・蠢・ｦ・ｼ・
	apply_bone.call("l_hip", "l_upper_leg", true)
	apply_bone.call("l_knee", "l_lower_leg", true)
	apply_bone.call("l_ankle", "l_foot", true)
	apply_bone.call("l_toe", "l_toe", true)
	
	apply_bone.call("r_hip", "r_upper_leg", true)
	apply_bone.call("r_knee", "r_lower_leg", true)
	apply_bone.call("r_ankle", "r_foot", true)
	apply_bone.call("r_toe", "r_toe", true)
	
	# Fingers (left)
	apply_bone.call("l_thumb_prox", "l_thumb_prox", true)
	apply_bone.call("l_thumb_dist", "l_thumb_dist", true)
	apply_bone.call("l_index_prox", "l_index_prox", true)
	apply_bone.call("l_index_mid", "l_index_mid", true)
	apply_bone.call("l_index_dist", "l_index_dist", true)
	apply_bone.call("l_middle_prox", "l_middle_prox", true)
	apply_bone.call("l_middle_mid", "l_middle_mid", true)
	apply_bone.call("l_middle_dist", "l_middle_dist", true)
	apply_bone.call("l_ring_prox", "l_ring_prox", true)
	apply_bone.call("l_ring_mid", "l_ring_mid", true)
	apply_bone.call("l_ring_dist", "l_ring_dist", true)
	apply_bone.call("l_pinky_prox", "l_pinky_prox", true)
	apply_bone.call("l_pinky_mid", "l_pinky_mid", true)
	apply_bone.call("l_pinky_dist", "l_pinky_dist", true)
	
	# Fingers (right)
	apply_bone.call("r_thumb_prox", "r_thumb_prox", true)
	apply_bone.call("r_thumb_dist", "r_thumb_dist", true)
	apply_bone.call("r_index_prox", "r_index_prox", true)
	apply_bone.call("r_index_mid", "r_index_mid", true)
	apply_bone.call("r_index_dist", "r_index_dist", true)
	apply_bone.call("r_middle_prox", "r_middle_prox", true)
	apply_bone.call("r_middle_mid", "r_middle_mid", true)
	apply_bone.call("r_middle_dist", "r_middle_dist", true)
	apply_bone.call("r_ring_prox", "r_ring_prox", true)
	apply_bone.call("r_ring_mid", "r_ring_mid", true)
	apply_bone.call("r_ring_dist", "r_ring_dist", true)
	apply_bone.call("r_pinky_prox", "r_pinky_prox", true)
	apply_bone.call("r_pinky_mid", "r_pinky_mid", true)
	apply_bone.call("r_pinky_dist", "r_pinky_dist", true)

func bind_to_skeleton(player_id: int, skeleton: Skeleton3D) -> void:
	"""蠕梧婿莠呈鋤諤ｧ縺ｮ縺溘ａ縺ｮ繝繝溘・髢｢謨ｰ - 螳滄圀縺ｮ蜃ｦ逅・・_apply_skeleton_pose縺ｧ豈弱ヵ繝ｬ繝ｼ繝陦後≧"""
	pass


func create_ghost_rider_visual(player_index: int) -> Node3D:
	var rider := Node3D.new()
	rider.name = "GhostRiderP%d" % player_index
	var parts := _build_player_skeleton(player_index == 1, rider)
	PlayerSkinRig.apply(parts, _applied_skins.get(player_index, {}), player_index)
	rider.set_meta("ghost_mount_parts", parts)
	var bind_transforms: Dictionary = {}
	for part_name: Variant in parts:
		var part_variant: Variant = parts[part_name]
		if part_variant is Node3D:
			var part := part_variant as Node3D
			bind_transforms[part_name] = part.transform
	rider.set_meta(GHOST_RIDER_BIND_TRANSFORMS_META, bind_transforms)
	var pelvis_part := parts.get("pelvis") as Node3D
	rider.set_meta(GHOST_RIDER_BIND_PELVIS_META, pelvis_part.position if pelvis_part != null else Vector3.ZERO)
	GhostRiderPerformance.remember_rest(parts)
	var mounted_transform := Transform3D(
		Basis.from_scale(Vector3.ONE * GHOST_RIDER_MOUNT_SCALE),
		Vector3.ZERO
	)
	rider.set_meta(GHOST_RIDER_MOUNT_SCALE_META, GHOST_RIDER_MOUNT_SCALE)
	rider.set_meta(GHOST_RIDER_MOUNT_TRANSFORM_META, mounted_transform)
	rider.transform = mounted_transform
	apply_ghost_rider_mounted_pose(rider)

	var hat_id := _p1_hat_id if player_index == 1 else _p2_hat_id
	if hat_id != HatData.HAT_NONE:
		var hat_node := HatFactory.create_hat(hat_id)
		if hat_node:
			parts["hat_mount"].add_child(hat_node)
			parts["hat_meshes"] = HatFactory.get_hat_meshes(hat_node)

	var ghost_meshes: Array[MeshInstance3D] = []
	for body_mesh: MeshInstance3D in parts["meshes"]:
		ghost_meshes.append(body_mesh)
	for hat_mesh: MeshInstance3D in parts["hat_meshes"]:
		ghost_meshes.append(hat_mesh)
	for mesh_instance in ghost_meshes:
		_apply_ghost_material(mesh_instance)
		_prepare_ghost_rider_materials(mesh_instance, player_index)
	_add_ghost_rider_aura(rider, player_index)
	return rider


## GOSTRIDER の乗り手の部品ごとに、魂（半透明・縁光り）と騎乗中（不透明・縁光り）のシェーダーを用意し、魂で始める。
## 標準の幽霊マテリアル（_apply_ghost_material）は、ポータルの Stencil を通る間の差し替え用に残す。
static func _prepare_ghost_rider_materials(mesh_instance: MeshInstance3D, player_index: int) -> void:
	if mesh_instance == null:
		return
	var source: Material = mesh_instance.material_override
	if source == null and mesh_instance.mesh != null and mesh_instance.mesh.get_surface_count() > 0:
		source = mesh_instance.mesh.surface_get_material(0)
	var standard := source as StandardMaterial3D
	var base := standard.albedo_color if standard != null else Color(0.9, 0.9, 0.9)
	base.a = 1.0
	var rim := GHOST_RIDER_RIM_P1 if player_index == 1 else GHOST_RIDER_RIM_P2
	var soul := ShaderMaterial.new()
	# 切り分け用（--finale_skip=ghost_look）：指定したときだけ、半透明の魂のシェーダーを使わず、
	# 騎乗中と同じ不透明のシェーダーで描く（部品の入れ替えのしくみは変えない）。
	soul.shader = GHOST_SOUL_SHADER if FinaleSafety.allowed("ghost_look") else GHOST_RIDER_SOLID_SHADER
	soul.set_shader_parameter("albedo", base)
	soul.set_shader_parameter("rim_color", rim)
	var solid := ShaderMaterial.new()
	solid.shader = GHOST_RIDER_SOLID_SHADER
	solid.set_shader_parameter("albedo", base)
	solid.set_shader_parameter("rim_color", rim)
	mesh_instance.set_meta(&"ghost_standard_material", standard)
	mesh_instance.set_meta(&"ghost_soul_material", soul)
	mesh_instance.set_meta(&"ghost_solid_material", solid)
	mesh_instance.material_override = soul
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## 乗り手の全部の幽霊シェーダーに同じ値を入れる（目覚め・着座の白い光など）。
func set_ghost_rider_shader_parameter(rider: Node3D, parameter: StringName, value: Variant) -> void:
	if rider == null or not is_instance_valid(rider):
		return
	for node: Node in rider.find_children("*", "MeshInstance3D", true, false):
		for key: StringName in [&"ghost_soul_material", &"ghost_solid_material"]:
			var material := node.get_meta(key, null) as ShaderMaterial
			if material != null:
				material.set_shader_parameter(parameter, value)


## ポータルを通る間（サメの Stencil の差し替えは StandardMaterial3D を前提にしている）は標準の不透明マテリアルにする。
func set_ghost_rider_portal_safe(rider: Node3D, enabled: bool) -> void:
	if rider == null or not is_instance_valid(rider):
		return
	for node: Node in rider.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or not mesh_instance.has_meta(&"ghost_solid_material"):
			continue
		if enabled:
			var standard := mesh_instance.get_meta(&"ghost_standard_material", null) as StandardMaterial3D
			if standard == null:
				continue
			var opaque := standard.duplicate() as StandardMaterial3D
			opaque.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			opaque.albedo_color.a = 1.0
			opaque.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
			mesh_instance.material_override = opaque
		else:
			mesh_instance.material_override = mesh_instance.get_meta(&"ghost_solid_material")


func apply_ghost_rider_mounted_pose(
	rider: Node3D,
	blend_weight: float = 1.0,
	preserve_upper_body: bool = false
) -> bool:
	if rider == null or not is_instance_valid(rider):
		return false
	var parts_variant: Variant = rider.get_meta("ghost_mount_parts", {})
	if not (parts_variant is Dictionary):
		return false
	var parts: Dictionary = parts_variant
	var weight := clampf(blend_weight, 0.0, 1.0)
	var bind_transforms_variant: Variant = rider.get_meta(
		GHOST_RIDER_BIND_TRANSFORMS_META,
		{}
	)
	if bind_transforms_variant is Dictionary:
		var bind_transforms: Dictionary = bind_transforms_variant
		var lower_body_parts := {
			"pelvis": true,
			"l_hip": true,
			"r_hip": true,
			"l_knee": true,
			"r_knee": true,
			"l_ankle": true,
			"r_ankle": true,
			"l_toe": true,
			"r_toe": true,
		}
		for part_name: Variant in bind_transforms:
			if preserve_upper_body and not lower_body_parts.has(part_name):
				continue
			var part := parts.get(part_name) as Node3D
			var bind_transform_variant: Variant = bind_transforms[part_name]
			if part != null and bind_transform_variant is Transform3D:
				part.transform = part.transform.interpolate_with(
					bind_transform_variant as Transform3D,
					weight
				)
	var pelvis := parts.get("pelvis") as Node3D
	if pelvis == null:
		return false
	# Put the bottom of the torso directly onto the fitted saddle seat.  The
	# former positive Y target left the rider visibly floating above the shark.
	pelvis.position = pelvis.position.lerp(Vector3(0.0, -0.25, 0.02), weight)
	_blend_ghost_rider_part_rotation(pelvis, Vector3.ZERO, weight)

	var lower_body_targets: Dictionary = {
		"l_hip": Vector3(62.0, 0.0, -24.0),
		"r_hip": Vector3(62.0, 0.0, 24.0),
		"l_knee": Vector3(-92.0, 0.0, 0.0),
		"r_knee": Vector3(-92.0, 0.0, 0.0),
		"l_ankle": Vector3(34.0, 0.0, 0.0),
		"r_ankle": Vector3(34.0, 0.0, 0.0),
		"l_toe": Vector3.ZERO,
		"r_toe": Vector3.ZERO,
	}
	for part_name: String in lower_body_targets:
		_blend_ghost_rider_part_rotation(
			parts.get(part_name) as Node3D,
			lower_body_targets[part_name],
			weight
		)

	if not preserve_upper_body:
		var upper_body_targets: Dictionary = {
			"spine": Vector3(-18.0, 0.0, 0.0),
			"neck": Vector3(14.0, 0.0, 0.0),
			"head_pivot": Vector3.ZERO,
			# These asymmetric targets follow the two animated grip centers rather
			# than mirroring around the shark's undeformed bind pose.
			"l_shoulder": Vector3(62.0, 0.0, 39.0),
			"r_shoulder": Vector3(83.0, 0.0, -36.0),
			"l_elbow": Vector3(-65.0, 0.0, -6.0),
			"r_elbow": Vector3(-86.0, 0.0, -12.0),
			"l_wrist": Vector3(0.0, 0.0, -8.0),
			"r_wrist": Vector3(0.0, 0.0, 8.0),
		}
		for part_name: String in upper_body_targets:
			_blend_ghost_rider_part_rotation(
				parts.get(part_name) as Node3D,
				upper_body_targets[part_name],
				weight
			)
	return true


func make_ghost_rider_opaque(rider: Node3D) -> void:
	if rider == null or not is_instance_valid(rider):
		return
	for node: Node in rider.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null:
			continue
		if mesh_instance.has_meta(&"ghost_solid_material"):
			mesh_instance.material_override = mesh_instance.get_meta(&"ghost_solid_material")
			continue
		var material := mesh_instance.material_override as StandardMaterial3D
		if material == null:
			continue
		material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		var opaque_color := material.albedo_color
		opaque_color.a = 1.0
		material.albedo_color = opaque_color
		material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
	# Soul motes look like the rider is still translucent after contact.
	var aura := rider.find_child("GhostAura", true, false) as GPUParticles3D
	if aura != null:
		aura.emitting = false
		aura.visible = false


func make_ghost_rider_translucent(rider: Node3D) -> void:
	if rider == null or not is_instance_valid(rider):
		return
	for node: Node in rider.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null:
			continue
		if mesh_instance.has_meta(&"ghost_soul_material"):
			mesh_instance.material_override = mesh_instance.get_meta(&"ghost_soul_material")
			continue
		_apply_ghost_material(mesh_instance)
	var aura := rider.find_child("GhostAura", true, false) as GPUParticles3D
	if aura != null:
		aura.visible = true
		aura.emitting = true


func apply_ghost_rider_result_pose(
	rider: Node3D,
	player_index: int,
	moving: bool,
	time_seconds: float,
	air_height: float = 0.0,
	vertical_speed: float = 0.0
) -> bool:
	if rider == null or not is_instance_valid(rider):
		return false
	var parts_variant: Variant = rider.get_meta("ghost_mount_parts", {})
	if not (parts_variant is Dictionary):
		return false
	var parts: Dictionary = parts_variant
	var bind_transforms_variant: Variant = rider.get_meta(GHOST_RIDER_BIND_TRANSFORMS_META, {})
	if bind_transforms_variant is Dictionary:
		for part_name: Variant in bind_transforms_variant:
			var part := parts.get(part_name) as Node3D
			var bind_transform_variant: Variant = bind_transforms_variant[part_name]
			if part != null and bind_transform_variant is Transform3D:
				part.transform = bind_transform_variant as Transform3D
	_animate_skeleton(
		parts,
		air_height,
		vertical_speed,
		moving,
		time_seconds * 5.5,
		player_index == 2,
		0
	)
	return true


func _blend_ghost_rider_part_rotation(
	part: Node3D,
	target_degrees: Vector3,
	weight: float
) -> void:
	if part == null:
		return
	var target_quaternion := Quaternion(
		Basis.from_euler(Vector3(
			deg_to_rad(target_degrees.x),
			deg_to_rad(target_degrees.y),
			deg_to_rad(target_degrees.z)
		))
	)
	part.quaternion = part.quaternion.slerp(target_quaternion, weight)


func apply_ghost_rider_mount_hold_pose(rider: Node3D) -> bool:
	# 乗っているときの基本の姿勢は、鞍に IK で合わせた演技（GhostRiderPerformance の idle の頭）。
	var hold := GhostRiderPerformance.sample(GhostRiderPerformance.CLIP_IDLE, 0.0)
	if not hold.is_empty():
		return apply_ghost_rider_performance_pose(rider, hold)
	return apply_ghost_rider_mounted_pose(rider)


## GOSTRIDER の演技（GhostRiderPerformance.sample の姿勢）を乗り手の部品へ当てる。only_bones でその骨だけ。
func apply_ghost_rider_performance_pose(rider: Node3D, pose: Dictionary, only_bones: Array = []) -> bool:
	if rider == null or not is_instance_valid(rider) or pose.is_empty():
		return false
	var parts_variant: Variant = rider.get_meta("ghost_mount_parts", {})
	if not (parts_variant is Dictionary):
		return false
	var bind_pelvis: Vector3 = rider.get_meta(GHOST_RIDER_BIND_PELVIS_META, Vector3(0.0, BASE_Y + 0.9, 0.0))
	GhostRiderPerformance.apply_pose(parts_variant, pose, bind_pelvis, only_bones)
	return true


func apply_ghost_rider_emote_pose(
	rider: Node3D,
	player_index: int,
	emote_id: int
) -> bool:
	if rider == null or not is_instance_valid(rider) or emote_id <= 0:
		return false
	var parts_variant: Variant = rider.get_meta("ghost_mount_parts", {})
	if not (parts_variant is Dictionary):
		return false
	var parts: Dictionary = parts_variant
	var is_p2 := player_index == 2
	var rig := _p2_rig if is_p2 else _p1_rig
	var normalized_emote := EmoteData.normalize_emote_id(emote_id)
	if rig.is_rigged and rig.select_animation(
		0.0,
		false,
		normalized_emote,
		false,
		true,
		false,
		true
	):
		_apply_skeleton_pose(
			parts,
			rig.active_skeleton,
			rig.active_bone_indices,
			rig.mirror_x,
			rider
		)
		return true
	_animate_emote(parts, normalized_emote, is_p2)
	return true


func stop_ghost_rider_emote(rider: Node3D, player_index: int) -> void:
	var rig := _p2_rig if player_index == 2 else _p1_rig
	rig.reset_thriller_sequence()
	rig.stop_all()
	if rider != null and is_instance_valid(rider):
		apply_ghost_rider_mount_hold_pose(rider)


func _apply_ghost_material(mesh_instance: MeshInstance3D) -> void:
	if not mesh_instance:
		return
	var source_material: Material = mesh_instance.material_override
	if source_material == null and mesh_instance.mesh and mesh_instance.mesh.get_surface_count() > 0:
		source_material = mesh_instance.mesh.surface_get_material(0)
	var material := StandardMaterial3D.new()
	if source_material is StandardMaterial3D:
		material = source_material.duplicate()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color.a = 0.62
	material.emission_enabled = true
	material.emission = Color(material.albedo_color.r, material.albedo_color.g, material.albedo_color.b, 1.0)
	material.emission_energy_multiplier = 1.75
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _add_ghost_rider_aura(rider: Node3D, player_index: int) -> void:
	var aura_color := (
		Color(1.0, 0.48, 0.16, 0.74)
		if player_index == 1
		else Color(0.18, 0.68, 1.0, 0.74)
	)
	# 切り分け用（--finale_skip=ghost_aura / ghost_glow）：指定したときだけ、昇る光の粒・淡い灯りを付けない。
	# 付けないときは、粒子のノードも材質も作らない（GPU に何も渡さない）。
	if FinaleSafety.allowed("ghost_aura"):
		var aura := GPUParticles3D.new()
		aura.name = "GhostAura"
		aura.position = Vector3(0.0, 1.0, 0.0)
		aura.amount = 18
		aura.lifetime = 0.85
		aura.randomness = 0.42
		aura.visibility_aabb = AABB(Vector3(-1.2, -1.2, -1.2), Vector3(2.4, 3.0, 2.4))
		var process_material := ParticleProcessMaterial.new()
		process_material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		process_material.emission_sphere_radius = 0.55
		process_material.direction = Vector3.UP
		process_material.spread = 32.0
		process_material.initial_velocity_min = 0.18
		process_material.initial_velocity_max = 0.55
		process_material.gravity = Vector3(0.0, 0.35, 0.0)
		process_material.scale_min = 0.55
		process_material.scale_max = 1.25
		aura.process_material = process_material
		var mote_mesh := SphereMesh.new()
		mote_mesh.radius = 0.028
		mote_mesh.height = 0.075
		# Default spheres are 4096 triangles per particle; 12x6 reads the same at droplet size.
		mote_mesh.radial_segments = 12
		mote_mesh.rings = 6
		var mote_material := StandardMaterial3D.new()
		mote_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mote_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mote_material.albedo_color = aura_color
		mote_material.emission_enabled = true
		mote_material.emission = Color(aura_color.r, aura_color.g, aura_color.b, 1.0)
		mote_material.emission_energy_multiplier = 1.8
		mote_mesh.material = mote_material
		aura.draw_pass_1 = mote_mesh
		rider.add_child(aura)
	if FinaleSafety.allowed("ghost_glow"):
		var glow := OmniLight3D.new()
		glow.name = "GhostGlow"
		glow.position = Vector3(0.0, 1.0, 0.0)
		glow.light_color = Color(aura_color.r, aura_color.g, aura_color.b, 1.0)
		glow.light_energy = 0.45
		glow.omni_range = 3.2
		glow.shadow_enabled = false
		rider.add_child(glow)

# ============================================================
# Hat Management
# ============================================================

func set_toon_preset(player_id: int, preset_id: int) -> void:
	# キャラクター用シェーダー選択は廃止済み。見た目は PlayerSkin が持つので ID だけ覚える。
	var normalized := ToonPresets.normalize(preset_id)
	if player_id == 1:
		_p1_toon_preset_id = normalized
	elif player_id == 2 and not p2_parts.is_empty():
		_p2_toon_preset_id = normalized


# ============================================================
# Skin (body colors)
# ============================================================

## skin は PlayerSkin 形式（{} はスロットの標準色）。
func set_skin(player_id: int, skin: Dictionary) -> void:
	var parts := p1_parts if player_id == 1 else p2_parts
	if parts.is_empty():
		return
	PlayerSkinRig.apply(parts, skin, player_id)
	_applied_skins[player_id] = skin.duplicate(true)
	_applied_skin_codes[player_id] = PlayerSkin.to_code(skin, player_id)


func get_applied_skin(player_id: int) -> Dictionary:
	return _applied_skins.get(player_id, {})


## ゲーム状態の見た目（ローカル2人対戦なら あたまは標準色）に合わせる。変わったときだけ塗る。
func _sync_skins_from_state(gs: QuizGameState) -> void:
	if gs == null:
		return
	var key_p1 := gs.get_display_skin_key(1)
	if key_p1 != _applied_skin_codes[1]:
		set_skin(1, gs.get_display_skin(1))
		_applied_skin_codes[1] = key_p1
	if gs.num_players >= 2 and not p2_parts.is_empty():
		var key_p2 := gs.get_display_skin_key(2)
		if key_p2 != _applied_skin_codes[2]:
			set_skin(2, gs.get_display_skin(2))
			_applied_skin_codes[2] = key_p2


## スキン編集プレビュー用: 画面上のレイが当たったパーツ ID（なければ &""）。
func pick_skin_part(player_id: int, ray_origin: Vector3, ray_dir: Vector3) -> StringName:
	var parts := p1_parts if player_id == 1 else p2_parts
	return PlayerSkinRig.pick(parts, ray_origin, ray_dir)


func set_skin_highlight_map(player_id: int, amounts: Dictionary) -> void:
	var parts := p1_parts if player_id == 1 else p2_parts
	PlayerSkinRig.set_highlight_map(parts, amounts)


## スキン編集プレビュー用: 選んだパーツの輪郭を光らせる（&"" で消す）。
func set_skin_outline(player_id: int, part_id: StringName) -> void:
	var parts := p1_parts if player_id == 1 else p2_parts
	PlayerSkinRig.set_outline(parts, part_id)


## スキン編集プレビュー用: パーツ（ALL は全身）のワールド座標の範囲。カメラを寄せるのに使う。
func skin_part_world_aabb(player_id: int, part_id: StringName) -> AABB:
	var parts := p1_parts if player_id == 1 else p2_parts
	return PlayerSkinRig.part_world_aabb(parts, part_id)


func set_hat(player_id: int, hat_id: int) -> void:
	"""Set a hat for the specified player (1 or 2)."""
	if player_id == 1:
		if _p1_hat_id == hat_id and (
			hat_id == HatData.HAT_NONE or is_instance_valid(_p1_hat_node)
		):
			return
		_set_hat_for_parts(p1_parts, hat_id, true)
	elif player_id == 2 and p2_parts and p2_parts.has("hat_mount"):
		if _p2_hat_id == hat_id and (
			hat_id == HatData.HAT_NONE or is_instance_valid(_p2_hat_node)
		):
			return
		_set_hat_for_parts(p2_parts, hat_id, false)

func _set_hat_for_parts(parts: Dictionary, hat_id: int, is_p1: bool) -> void:
	if not parts or not parts.has("hat_mount"):
		return
	
	var mount: Node3D = parts["hat_mount"]
	
	# Remove existing hat
	var old_hat := _p1_hat_node if is_p1 else _p2_hat_node
	if old_hat and is_instance_valid(old_hat):
		old_hat.queue_free()
	
	# Clear hat mesh references
	parts["hat_meshes"] = []
	
	if is_p1:
		_p1_hat_id = hat_id
		_p1_hat_node = null
	else:
		_p2_hat_id = hat_id
		_p2_hat_node = null
	
	if hat_id == HatData.HAT_NONE:
		return
	
	# Create new hat
	var hat_node := HatFactory.create_hat(hat_id)
	if hat_node == null:
		return
	
	mount.add_child(hat_node)
	
	# Collect hat meshes for explosion
	var hat_meshes := HatFactory.get_hat_meshes(hat_node)
	parts["hat_meshes"] = hat_meshes
	
	# ボブルヘッドフラグを設定
	var bobble: Dictionary = _p1_bobble if is_p1 else _p2_bobble
	bobble["active"] = HatFactory.is_bobblehead(hat_id)
	bobble["vel_x"] = 0.0
	bobble["vel_z"] = 0.0
	bobble["angle_x"] = 0.0
	bobble["angle_z"] = 0.0
	
	if is_p1:
		_p1_hat_node = hat_node
	else:
		_p2_hat_node = hat_node
