extends Node

## ゴールの掲示板の LED の面を、「絵の細かさの段」の境目をゆっくり通しながら描く（描画つき。headless では動かない）。
##
## 2 人プレイの結果発表で、勝者にカメラが寄る途中に GPU が数秒止まって落ちる現象の引き金がここだった：
## LED のシェーダー（shaders/goal_stand_scoreboard_led.gdshader）が、掲示板の絵（SubViewport）とその縮小版
## 7 枚を、ピクセルごとの if で選んで読んでいた。0 段目と 1 段目の境目が掲示板の上に乗ったフレームで、
## NVIDIA の GPU（RTX 5070、ドライバー 621.x）が止まり、Windows がドライバーを作り直してゲームが落ちた。
## 大きいウィンドウ（縦 1300 ピクセル以上）で、焼き込みの「勝者へ寄る」カメラのときだけ、この境目を越えていた。
##
## この試験は、カメラを掲示板へ近づけて、段を LOD_FROM から LOD_TO までゆっくり動かす。最後まで描ければ合格。
## 止まると、プロセスごと落ちる（"Couldn't wait for Vulkan fence"）ので、最後に出た行の段が、止まった場所。
##
## Run: Godot --path . --script tests/led_boundary_bootstrap.gd [-- 指定…]
##   --lod_from=1.6 --lod_to=0.0   通す段の範囲（1.0 が 0 段目と 1 段目の境目）
##   --frames=240                  かけるフレーム数
##   --hold=<段>                   動かさずに、この段のまま描く
##   --shader=<res:// か絶対パス>   LED のシェーダーを差し替えて試す
##   --msaa=0|2|4 --smaa=0|1       ルートの画面のアンチエイリアス（既定は 4 と 1：画質「高」と同じ）
##   --out=<ファイル>               進み具合を 1 行ずつ書く（落ちたときに、どこまで進んだかが残る）
##   --shot=<ファイル.png>          最後のフレームの画面を保存する（シェーダーを変える前後の見た目を比べる）

const BOARD_WIDTH_PX := 1400.0

var stand: GoalStand
var state: QuizGameState
var camera: Camera3D
var _out: FileAccess


func _ready() -> void:
	call_deferred("run")


func _argument(name: String, fallback: String) -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(name + "="):
			return argument.trim_prefix(name + "=")
	return fallback


func _say(text: String) -> void:
	print("LED_BOUNDARY " + text)
	if _out != null:
		_out.store_line(text)
		_out.flush()


func run() -> void:
	var out_path := _argument("--out", "")
	if not out_path.is_empty():
		_out = FileAccess.open(out_path, FileAccess.WRITE)
	var root := get_tree().root
	var msaa := int(_argument("--msaa", "4"))
	root.msaa_3d = Viewport.MSAA_4X if msaa >= 4 else (Viewport.MSAA_2X if msaa >= 2 else Viewport.MSAA_DISABLED)
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if _argument("--smaa", "1") == "1" else Viewport.SCREEN_SPACE_AA_DISABLED
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.55, 0.72, 0.9)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.8, 0.85, 0.9)
	environment.environment.ssao_enabled = _argument("--ssao", "1") == "1"
	environment.environment.glow_enabled = _argument("--glow", "1") == "1"
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 30.0, 0.0)
	add_child(sun)
	stand = GoalStand.new()
	add_child(stand)
	stand.setup("balanced")
	state = QuizGameState.new()
	state.num_players = 2
	state.mode = Constants.MODE_TEN
	state.game_state = Constants.STATE_WAITING_START
	for mask in [1, 2, 0, 1, 1, 2]:
		state.record_question_winner(state.question_winners.size(), mask)
	camera = Camera3D.new()
	camera.fov = 34.0
	add_child(camera)
	camera.make_current()
	var material := stand.get("_led_material") as ShaderMaterial
	var shader_path := _argument("--shader", "")
	if not shader_path.is_empty() and material != null:
		var replacement := Shader.new()
		replacement.code = FileAccess.get_file_as_string(shader_path)
		material.shader = replacement
	var frame: Dictionary = stand.screen_frame()
	if frame.is_empty() or material == null:
		_say("FAILED the stand has no LED face")
		get_tree().quit(1)
		return
	var center: Vector3 = frame["center"]
	var facing := (stand.global_transform.basis * Vector3(0.0, 0.0, 1.0)).normalized()
	var side := facing.cross(Vector3.UP).normalized()
	var texels_per_meter := BOARD_WIDTH_PX / float(frame["width"])
	var frames := int(_argument("--frames", "240"))
	var lod_from := float(_argument("--lod_from", "1.6"))
	var lod_to := float(_argument("--lod_to", "0.0"))
	var hold := _argument("--hold", "")
	if not hold.is_empty():
		lod_from = float(hold)
		lod_to = float(hold)
	_say("START window %s msaa %d shader %s lod %.2f -> %.2f over %d frames" % [
		str(root.size), msaa, "(project)" if shader_path.is_empty() else shader_path.get_file(), lod_from, lod_to, frames])
	for warm in range(20):
		_place(center, facing, side, texels_per_meter, 3.5)
		stand.update_stand(1.0 / 60.0, state, null, camera)
		await get_tree().process_frame
	for index in range(frames):
		var lod := lerpf(lod_from, lod_to, float(index) / float(maxi(1, frames - 1)))
		_place(center, facing, side, texels_per_meter, lod)
		stand.update_stand(1.0 / 60.0, state, null, camera)
		if index % 4 == 0:
			_say("frame %d lod %.3f distance %.2f" % [index, lod, camera.global_position.distance_to(center)])
		await RenderingServer.frame_post_draw
	# 止まった GPU は、数フレーム後に「待てなかった」として表に出る。少し描き続けてから合格とする。
	for cool in range(30):
		await RenderingServer.frame_post_draw
	var shot := _argument("--shot", "")
	if not shot.is_empty():
		root.get_texture().get_image().save_png(shot)
	_say("PASSED")
	get_tree().quit(0)


## 掲示板の中心で、画面 1 ピクセルが掲示板の絵 2^lod ピクセルにあたる距離にカメラを置く（結果発表と同じく、
## 掲示板を正面より少し横・下から見る）。
func _place(center: Vector3, facing: Vector3, side: Vector3, texels_per_meter: float, lod: float) -> void:
	var height := float(get_tree().root.size.y)
	var pixels_per_meter := texels_per_meter / pow(2.0, lod)
	var distance := height / (2.0 * pixels_per_meter * tan(deg_to_rad(camera.fov) * 0.5))
	camera.global_position = center + facing * distance + side * 1.9 + Vector3(0.0, -1.6, 0.0)
	camera.look_at(center + Vector3(0.0, -1.2, 0.0), Vector3.UP)
