extends Node

## 結果発表の安全レベル（scripts/core/finale_safety.gd）：
## ・固まり記録から「結果発表で固まって落ちた」回を数える（落ちなかった止まりや、ほかの場面は数えない）。
## ・ノート PC 向けの NVIDIA GPU と、落ちた記録のある PC はレベル 1。レベル 1 以上でまた結果発表で
##   落ちたら一段上げる。手で決めた値は変えない。
## ・レベルごとに、流体・GPU の粒子・演出・卵・勝者の姿を出すかどうか。
## ・安全レベルが上がると、紙吹雪・花火は CPU の粒子になり、レベル 2 では出さない。
## ・足あと（finale_trace.log）は 1 行ずつ残り、途中で切れたかどうかが分かる。
## 保存先は user://test_finale_safety/（プレイヤーのファイルには触らない）。
## ./Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/finale_safety_bootstrap.gd

const Safety := preload("res://scripts/core/finale_safety.gd")
const Sentinel := preload("res://scripts/autoload/crash_sentinel.gd")
const EggFluid := preload("res://scripts/world/goal_stand/goal_stand_egg_fluid.gd")
const STORE := "user://test_finale_safety"
const LAPTOP := "NVIDIA GeForce RTX 5070 Laptop GPU"
const DESKTOP := "NVIDIA GeForce RTX 5070"

var checks := 0
var failures: Array[String] = []


func _ready() -> void:
	call_deferred("run")


func _session(version: String) -> String:
	return JSON.stringify({"session": "2026-12-20 18:00:14", "version": version, "gpu": LAPTOP})


func _hitch(state: String, frame_ms: float, pipelines: Dictionary = {}) -> String:
	return JSON.stringify({"at": "2026-12-20 18:07:38", "frame_ms": frame_ms, "state": state, "pipelines": pipelines,
		"nodes_added": 1, "players": 2})


func run() -> void:
	var keep_level: int = Safety.level
	var keep_reason: String = Safety.reason
	var keep_trace: String = Safety.trace_path

	# --- 固まり記録の読み取り ---
	var crashed := PackedStringArray([_session("1.0.6"), _hitch("PLAYING", 140.0), _hitch("RESULT_CEREMONY", 4422.1),
		_session("1.0.6"), _hitch("WAITING_START", 120.0)])
	_check(Safety.count_finale_hangs(crashed, false) == 1, "a long finale frame that ends its session is a hang", Safety.count_finale_hangs(crashed, false))
	var survived := PackedStringArray([_session("1.0.6"), _hitch("RESULT_CEREMONY", 129.6), _hitch("CLEAR", 167.5), _session("1.0.6")])
	_check(Safety.count_finale_hangs(survived, false) == 0, "a short finale hitch is not a hang")
	var went_on := PackedStringArray([_session("1.0.6"), _hitch("RESULT_CEREMONY", 2600.0), _hitch("CLEAR", 110.0), _session("1.0.6")])
	_check(Safety.count_finale_hangs(went_on, false) == 0, "a long frame the game recovered from is not a hang")
	var compiling := PackedStringArray([_session("1.0.3"), _hitch("RESULT_CEREMONY", 2400.0, {"draw": 3}), _session("1.0.5")])
	_check(Safety.count_finale_hangs(compiling, false) == 0, "a long frame that built pipelines is not a hang")
	var other_scene := PackedStringArray([_session("1.0.6"), _hitch("PLAYING", 5000.0), _session("1.0.6")])
	_check(Safety.count_finale_hangs(other_scene, false) == 0, "a hang outside the finale is not counted here")
	var last_session := PackedStringArray([_session("1.0.6"), _hitch("RESULT_CEREMONY", 2616.2)])
	_check(Safety.count_finale_hangs(last_session, true) == 1, "the last session counts when it ended abnormally")
	_check(Safety.count_finale_hangs(last_session, false) == 0, "and does not when it ended cleanly")
	_check(Safety.count_finale_hangs(PackedStringArray(["", "not json", "{}"]), true) == 0, "broken lines are skipped")

	# --- レベルの決め方 ---
	_check(Safety.risky_adapter(LAPTOP) and not Safety.risky_adapter(DESKTOP) and not Safety.risky_adapter("Intel(R) UHD Graphics"),
		"only laptop NVIDIA GPUs are named risky")
	var clean := {"abnormal": false, "phase": "", "streak": 0}
	var crash := {"abnormal": true, "phase": "result", "streak": 1}
	_expect(Safety.decide({}, clean, {}, 0, DESKTOP), 0, "", "a desktop GPU with no record shows everything")
	_expect(Safety.decide({}, clean, {}, 0, LAPTOP), 1, "adapter", "a laptop GPU starts hardened")
	_expect(Safety.decide({}, clean, {}, 3, DESKTOP), 1, "hang_on_record", "hangs on record harden any PC")
	_expect(Safety.decide({}, crash, {"running": true, "phase": "result"}, 0, DESKTOP), 1, "crash_in_result",
		"a crash in the finale (older version: no level on record) hardens")
	_expect(Safety.decide({"level": 1, "reason": "adapter"}, crash, {"finale_level": 1}, 4, LAPTOP), 2, "crash_at_level_1",
		"a crash in the finale at level 1 goes to level 2")
	_expect(Safety.decide({"level": 2, "reason": "crash_at_level_1"}, crash, {"finale_level": 2}, 5, LAPTOP), 2, "crash_at_level_2",
		"level 2 is the last step (the reason says it crashed there too)")
	_expect(Safety.decide({"level": 1, "reason": "adapter"}, {"abnormal": true, "phase": "match", "streak": 1}, {"finale_level": 1}, 0, LAPTOP),
		1, "adapter", "a crash elsewhere does not change the finale level")
	_expect(Safety.decide({"level": 2, "reason": "crash_at_level_1"}, clean, {}, 0, LAPTOP), 2, "crash_at_level_1", "the level never goes down by itself")
	_expect(Safety.decide({"level": 0, "manual": true}, crash, {"finale_level": 1}, 9, LAPTOP), 0, "manual", "a level set by hand stays")

	# --- レベルごとに出す物 ---
	Safety.level = Safety.LEVEL_FULL
	_check(Safety.fluid_allowed() and Safety.gpu_particles_allowed() and Safety.allowed("firework") and Safety.eggs_allowed()
		and Safety.portrait_allowed(), "level 0 shows everything")
	Safety.level = Safety.LEVEL_HARDENED
	_check(not Safety.fluid_allowed() and not Safety.gpu_particles_allowed() and Safety.allowed("firework") and Safety.eggs_allowed()
		and Safety.portrait_allowed(), "level 1 drops the GPU fluid and GPU particles only")
	_check(not EggFluid.wanted("high", false) and not EggFluid.wanted("ultra", false), "no egg fluid at level 1 whatever the quality")
	Safety.level = Safety.LEVEL_MINIMAL
	_check(not Safety.fluid_allowed() and not Safety.allowed("firework") and not Safety.eggs_allowed() and not Safety.portrait_allowed(),
		"level 2 drops the celebration layers")

	# --- 花火の粒の見た目と、切り分け用の指定 ---
	var keep_override: String = Safety.firework_override
	var keep_skipped: Dictionary = Safety.skipped
	Safety.firework_override = ""
	Safety.skipped = {}
	Safety.level = Safety.LEVEL_FULL
	_check(Safety.firework_style() == "spark", "level 0 keeps the spark fireworks", Safety.firework_style())
	Safety.level = Safety.LEVEL_HARDENED
	_check(Safety.firework_style() == "paper", "level 1 draws the fireworks with the confetti pieces", Safety.firework_style())
	var styled := ResultFinaleEffects.new()
	add_child(styled)
	styled.setup("high")
	var paper: Mesh = styled._firework_mesh()
	var confetti: Mesh = styled._confetti_mesh()
	_check(paper is QuadMesh and confetti is QuadMesh, "paper fireworks use the confetti quad", paper)
	var paper_material := (paper as QuadMesh).material as BaseMaterial3D
	var confetti_material := (confetti as QuadMesh).material as BaseMaterial3D
	_check(paper_material != null and confetti_material != null
		and paper_material.transparency == confetti_material.transparency
		and paper_material.blend_mode == confetti_material.blend_mode
		and paper_material.billboard_mode == confetti_material.billboard_mode
		and paper_material.shading_mode == confetti_material.shading_mode
		and paper_material.cull_mode == confetti_material.cull_mode
		and paper_material.depth_draw_mode == confetti_material.depth_draw_mode
		and paper_material.vertex_color_use_as_albedo == confetti_material.vertex_color_use_as_albedo
		and is_equal_approx(paper_material.alpha_scissor_threshold, confetti_material.alpha_scissor_threshold),
		"paper fireworks use the same material settings as the confetti")
	Safety.firework_override = "spark"
	_check(Safety.firework_style() == "spark" and styled._firework_mesh() is SphereMesh, "the firework look can be forced for diagnosis")
	styled.free()
	Safety.firework_override = ""
	Safety.skipped = {"firework": true}
	_check(not Safety.allowed("firework") and Safety.allowed("confetti") and Safety.allowed("spot"), "a skipped effect is off, the others stay")
	Safety.level = Safety.LEVEL_FULL
	_check(not Safety.allowed("firework") and Safety.fluid_allowed(), "skipping works at level 0 too")
	# 幽霊まわりと投げ縄は、レベルでは外れず、指定したときだけ外れる。
	Safety.skipped = {}
	Safety.level = Safety.LEVEL_MINIMAL
	_check(Safety.allowed("ghost_aura") and Safety.allowed("ghost_glow") and Safety.allowed("ghost_look") and Safety.allowed("lasso"),
		"no level removes the ghost look or the lasso")
	Safety.skipped = {"ghost_aura": true}
	var ghost := Node3D.new()
	PlayerController._add_ghost_rider_aura(ghost, 1)
	_check(ghost.find_child("GhostAura", true, false) == null and ghost.find_child("GhostGlow", true, false) != null,
		"a skipped ghost aura is never built, the glow stays")
	ghost.free()
	Safety.skipped = {"ghost_glow": true}
	ghost = Node3D.new()
	PlayerController._add_ghost_rider_aura(ghost, 2)
	_check(ghost.find_child("GhostAura", true, false) is GPUParticles3D and ghost.find_child("GhostGlow", true, false) == null,
		"a skipped ghost glow is never built, the aura stays")
	ghost.free()
	Safety.level = Safety.LEVEL_FULL
	Safety.skipped = keep_skipped
	Safety.firework_override = keep_override

	# --- 紙吹雪・花火：レベル 1 は CPU の粒子、レベル 2 は出さない（合図の記録は残す） ---
	for level: int in [0, 1, 2]:
		Safety.level = level
		var effects := ResultFinaleEffects.new()
		add_child(effects)
		effects.setup("high")
		var muzzle := Node3D.new()
		add_child(muzzle)
		var colors := [Color.RED, Color.WHITE]
		effects.burst_confetti([muzzle] as Array[Node3D], colors, 6.92)
		effects.start_confetti_rain(Vector3(0, 9, 0), 7.0, colors, 7.2)
		effects.start_confetti_rain(Vector3(0, 9, 0), 7.0, colors, 7.3)
		effects.firework(Vector3(0, 8, 0), Color.GOLD, 7.05)
		effects.set_spotlight(Vector3.ZERO, 1.0, Color.GOLD)
		var gpu := effects.find_children("*", "GPUParticles3D", true, false).size()
		var cpu := effects.find_children("*", "CPUParticles3D", true, false).size()
		var beams := effects.find_children("WinnerBeam", "MeshInstance3D", true, false).size()
		var kinds := effects.events.map(func(event: Dictionary) -> String: return str(event.kind))
		_check(kinds == ["confetti_burst", "confetti_rain", "firework"], "level %d records the same cues" % level, kinds)
		match level:
			0:
				_check(gpu == 3 and cpu == 0 and beams == 1 and effects.particle_count() == 3, "level 0 uses GPU particles", [gpu, cpu, beams])
			1:
				_check(gpu == 0 and cpu == 3 and beams == 1 and effects.particle_count() == 3, "level 1 uses CPU particles", [gpu, cpu, beams])
				var rain := effects.find_child("ConfettiRain", true, false) as CPUParticles3D
				var burst := effects.find_child("CannonConfetti", true, false) as CPUParticles3D
				var spark := effects.find_child("Firework", true, false) as CPUParticles3D
				_check(rain != null and rain.emitting and not rain.one_shot and rain.mesh != null
					and rain.emission_shape == CPUParticles3D.EMISSION_SHAPE_BOX, "the CPU confetti rain keeps falling from a box")
				_check(burst != null and burst.one_shot and burst.amount == 70 and is_equal_approx(burst.lifetime, 3.4),
					"the CPU cannon burst has the same count and life")
				_check(spark != null and spark.one_shot and spark.amount == 110 and spark.color_ramp != null and spark.scale_amount_curve != null,
					"the CPU firework fades and shrinks")
			2:
				_check(gpu == 0 and cpu == 0 and beams == 0 and effects.particle_count() == 0, "level 2 shows no particles or beam", [gpu, cpu, beams])
		effects.clear()
		effects.queue_free()
		muzzle.queue_free()

	# --- 足あと ---
	Safety.level = Safety.LEVEL_HARDENED
	Safety.trace_path = STORE + "/finale_trace.log"
	_check(not Safety.trace_supported(), "no trace in headless runs")
	Safety.trace_begin({"winner": 1})
	_check(not Safety.is_tracing(), "so trace_begin does nothing here")
	# 書き込みそのものは、画面がなくても確かめられる。
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STORE))
	Safety._trace = FileAccess.open(Safety.trace_path, FileAccess.WRITE)
	Safety._trace_open = Safety._trace != null
	Safety._trace_scaling = Safety._scaling_text()
	_check(Safety.is_tracing(), "the trace file opens")
	Safety.mark("portrait_ready", {"player": 1})
	Safety.trace_frame(6.0, 6.9)
	Safety.trace_frame(6.6, 6.9)
	Safety.mark("verdict", {"elapsed": 6.905})
	Safety.trace_frame(6.905, 6.9)
	Safety.mark("confetti_burst", {"count": 2})
	Safety.trace_frame(6.922, 6.9)
	# 落ちたときと同じ：閉じずに読む（1 行ごとに流しているので、ここまでがファイルにある）。
	var cut: String = Safety.last_trace_summary()
	_check(cut.contains("confetti_burst") and cut.contains("e=6.922") and cut.ends_with("cut off"), "a trace that stops mid-way reads as cut off", cut)
	var text := FileAccess.get_file_as_string(Safety.trace_path)
	_check(text.count("\n") == 6 and not text.contains("\"e\":6.0,"), "frames far from the verdict are not written", text.count("\n"))
	Safety.trace_frame(9.5, 6.9)
	# 3D の描画倍率が変わったフレームは、判定から遠くても書く。
	Safety._trace_scaling = "1 x0.85 msaa0"
	Safety.trace_frame(9.6, 6.9)
	var rescaled := FileAccess.get_file_as_string(Safety.trace_path)
	_check(rescaled.count("\n") == 7 and rescaled.contains("\"e\":9.6,") and rescaled.contains("\"scaling\":"),
		"a frame where the 3D scaling changed is written", rescaled.count("\n"))
	Safety.trace_end()
	var done: String = Safety.last_trace_summary()
	_check(not Safety.is_tracing() and done.ends_with("ended normally"), "a finished trace reads as ended", done)
	Safety.mark("late")
	_check(FileAccess.get_file_as_string(Safety.trace_path).count("\n") == 8, "nothing is written after the end")

	# --- 見張りが、落ちたときのレベルを記録に残す ---
	var sentinel: Node = Sentinel.new()
	sentinel.state_path = STORE + "/logs/session_state.json"
	sentinel.report_dir = STORE + "/logs/crash_reports"
	sentinel.log_dir = STORE + "/logs"
	sentinel.open_session("high")
	sentinel.note_finale_level(1)
	var written: Dictionary = Sentinel.read_state(sentinel.state_path)
	_check(int(written.get("finale_level", -1)) == 1 and bool(written.get("running", false)) and str(written.get("quality", "")) == "high",
		"the session record carries the finale level", written)
	var again: Node = Sentinel.new()
	again.state_path = sentinel.state_path
	again.report_dir = sentinel.report_dir
	again.log_dir = sentinel.log_dir
	again.open_session("high")
	_check(int(again.previous_state.get("finale_level", -1)) == 1 and bool(again.verdict.abnormal), "and the next start reads it back", again.previous_state)
	sentinel.free()
	again.free()

	# --- 起動のときの流れ：決めて、保存する ---
	var keep_state: String = Safety.state_path
	Safety.state_path = STORE + "/finale_safety.json"
	Safety.start({"abnormal": true, "phase": "result", "streak": 1}, {"running": true, "phase": "result", "finale_level": 1})
	var saved: Dictionary = Safety._read_json(Safety.state_path)
	_check(Safety.level == 2 and Safety.reason == "crash_at_level_1", "a finale crash at level 1 starts the next run at level 2", [Safety.level, Safety.reason])
	_check(int(saved.get("level", -1)) == 2 and str(saved.get("reason", "")) == "crash_at_level_1" and saved.has("updated"),
		"and the level is saved", saved)
	Safety.start({"abnormal": false, "phase": "menu", "streak": 0}, {"running": false, "finale_level": 2})
	_check(Safety.level == 2, "a clean run keeps the saved level", Safety.level)
	FileAccess.open(Safety.state_path, FileAccess.WRITE).store_string(JSON.stringify({"level": 0, "manual": true}))
	Safety.start({"abnormal": true, "phase": "result", "streak": 2}, {"running": true, "phase": "result", "finale_level": 0})
	_check(Safety.level == 0 and Safety.reason == "manual", "a level set by hand is kept on start", [Safety.level, Safety.reason])
	Safety.start({}, {}, false)
	_check(Safety.level == 0 and Safety.reason == "", "runs that do not use the history show everything", [Safety.level, Safety.reason])
	Safety.state_path = keep_state

	Safety.level = keep_level
	Safety.reason = keep_reason
	Safety.trace_path = keep_trace
	_wipe(STORE)

	# 掲示板の LED のシェーダーは、絵を textureLod / textureGrad だけで読む。段ごとの if の内側で texture() を
	# 使っていた版は、結果発表でカメラが寄る途中に GPU を止めて、ゲームごと落ちた（docs/game_update.md）。
	# 描画つきの確認は tests/led_boundary_bootstrap.gd。
	var comment := RegEx.create_from_string("//[^\\n]*")
	var implicit_read := RegEx.create_from_string("\\btexture\\s*\\(")
	for shader_path: String in ["res://shaders/goal_stand_scoreboard_led.gdshader", "res://shaders/aiquiz_menu_led.gdshader"]:
		var code := comment.sub(FileAccess.get_file_as_string(shader_path), "", true)
		_check(code.contains("textureLod(") and implicit_read.search(code) == null,
			"%s never reads a picture with texture()" % shader_path.get_file())
	print("FINALE_SAFETY " + JSON.stringify({"checks": checks, "failures": failures, "passed": failures.is_empty()}))
	get_tree().quit(0 if failures.is_empty() else 1)


func _expect(decided: Dictionary, level: int, reason: String, label: String) -> void:
	_check(int(decided.level) == level and str(decided.reason) == reason, label, decided)


func _wipe(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	for sub: String in dir.get_directories():
		_wipe(folder.path_join(sub))
	for file_name: String in dir.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(folder.path_join(file_name)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(folder))


func _check(ok: bool, label: String, detail: Variant = null) -> void:
	checks += 1
	if not ok:
		failures.append(label if detail == null else "%s: %s" % [label, str(detail)])
