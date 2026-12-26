extends RefCounted

## 結果発表（スコアタワー）の「安全レベル」と、その場面の足あとの記録。
##
## 一部の PC（NVIDIA のノート PC 向け GPU）で、判定（WIN / DRAW）が出たフレームの描画を GPU が処理しきれず、
## 2.5〜5 秒固まってからドライバーが応答をやめ、ゲームごと落ちることがあった
## （「Couldn't wait for Vulkan fence (VkResult error -4)」。エンジンはここから復帰できない）。
## どの演出が引き金かは、その PC でしか確かめられない。そこで、
##
## ・画質の設定とは別に、結果発表で使う GPU の機能を段階で絞る（プレイヤーが画質を「高」に戻しても変わらない）。
##     0  すべて出す
##     1  卵の GPU 流体を使わず、紙吹雪・花火を CPU の粒子で出す（コンピュートシェーダーを使わない）
##     2  1 に加えて、紙吹雪・花火・光の柱・投げ卵・勝者の 3D ポートレートを出さない
## ・レベルは起動のたびに決める。ノート PC 向けの NVIDIA GPU は最初から 1。結果発表で固まって落ちた記録が
##   あれば 1、レベル 1 以上でまた結果発表で落ちたら一段上げる。自動では下げない。
## ・結果発表の間、合図とフレームを user://logs/finale_trace.log に 1 行ずつ書いてすぐ流す。次に落ちたとき、
##   「どの合図の直後のフレームで止まったか」がこのファイルで分かる（CrashSentinel が crash_reports に写す）。
##
## 手で決めたいとき：user://logs/finale_safety.json を {"level": 0, "manual": true} にする。
## 確かめるとき：環境変数 TESTOPIA_FINALE_SAFETY=0|1|2 か、起動の引数 --finale_safety=0|1|2（保存しない）。
## 切り分けるとき（どの演出が引き金かを 1 つずつ外して調べる。これも保存しない）：
##   TESTOPIA_FINALE_SKIP=firework,confetti,…（起動の引数なら --finale_skip=…）  FEATURE_LEVEL の名前を並べる
##     （幽霊まわりの ghost_aura / ghost_glow / ghost_look と投げ縄の lasso は、この指定でだけ外れる）
##   TESTOPIA_FINALE_EARLY=1（--finale_early=1）  判定より前（結果発表の最初）に、花火と紙吹雪を一度描いておく
##   TESTOPIA_FINALE_FIREWORK=spark|paper|glow|ball（--finale_firework=…）  花火の粒の見た目（firework_style を見よ）

const QualityRules = preload("res://scripts/core/graphics_quality.gd")
const PipelineWatch = preload("res://scripts/core/pipeline_watch.gd")

const STATE_PATH := "user://logs/finale_safety.json"
const TRACE_PATH := "user://logs/finale_trace.log"
const HITCH_LOG_PATHS: Array[String] = ["user://logs/hitches.old.log", "user://logs/hitches.log"]

const LEVEL_FULL := 0
const LEVEL_HARDENED := 1
const LEVEL_MINIMAL := 2

## 結果発表でこれ以上止まったフレームが、その起動の最後の記録なら「固まって落ちた」と見る。
const HANG_FRAME_MS := 2000.0
## フレームごとの足あとを書く範囲（判定の時刻からの秒）。
const TRACE_FRAMES_BEFORE := 0.4
const TRACE_FRAMES_AFTER := 2.2

## 演出ごとの、出さなくなるレベル（level がこの値以上なら出さない）。
##   fluid：卵の GPU 流体  gpu_particles：紙吹雪・花火を GPU の粒子で出す（出さないときは CPU の粒子）
##   confetti：大砲の紙吹雪  rain：降る紙吹雪  firework：花火  spot：勝者の光の柱とスポットライト
##   eggs：観客の投げ卵  portrait：看板の勝者の 3D の姿  flash：判定の光（広がる光と画面の白い光）
## 切り分け用の指定（--finale_skip=）でだけ外すもの。レベルでは外さない（LEVEL_NEVER）。
## 2 人とも脱落して終わった試合の結果発表は、2 人とも幽霊で出る。その幽霊まわりを 1 つずつ外して調べる：
##   ghost_aura：幽霊の昇る光の粒（GPU の粒子。試合中の幽霊も含めて、どこにも付けない）
##   ghost_glow：幽霊の淡い灯り  ghost_look：幽霊の半透明の見た目（体はもとの見た目のまま）
##   lasso：両者脱落のときの投げ縄の演出（出さずに、待ち時間のあと結果発表へ進む）
const LEVEL_NEVER := 99
const FEATURE_LEVEL := {
	"fluid": LEVEL_HARDENED, "gpu_particles": LEVEL_HARDENED,
	"confetti": LEVEL_MINIMAL, "rain": LEVEL_MINIMAL, "firework": LEVEL_MINIMAL, "spot": LEVEL_MINIMAL,
	"eggs": LEVEL_MINIMAL, "portrait": LEVEL_MINIMAL, "flash": LEVEL_MINIMAL,
	"ghost_aura": LEVEL_NEVER, "ghost_glow": LEVEL_NEVER, "ghost_look": LEVEL_NEVER, "lasso": LEVEL_NEVER,
}

static var level := LEVEL_FULL
static var reason := ""
## 切り分け用に外した演出（名前 → true）と、判定より前に花火・紙吹雪を描いておく指定。
static var skipped := {}
static var early_effects := false
## 花火の粒の見た目の指定（FIREWORK_STYLES のどれか。空ならレベルで決める）。
static var firework_override := ""
const FIREWORK_STYLES: Array[String] = ["spark", "paper", "glow", "ball"]
## 調べるとき用に差し替えられる（テストはプレイヤーのファイルに触らない）。
static var state_path := STATE_PATH
static var trace_path := TRACE_PATH

static var _trace: FileAccess
static var _trace_open := false
static var _trace_counts: Array[int] = []
static var _trace_scaling := ""


# ------------------------------------------------------------------ どこまで出すか

## その演出を出してよいか（FEATURE_LEVEL の名前）。レベルで決まり、切り分け用に外した演出は出さない。
static func allowed(feature: String) -> bool:
	return level < int(FEATURE_LEVEL.get(feature, LEVEL_MINIMAL)) and not skipped.has(feature)


## 花火の粒の見た目。"spark"：光る小さな球（加算合成。もとの見た目）、"paper"：紙吹雪と同じ紙片
## （紙吹雪と同じメッシュ・材質なので、判定の後に新しい描画の部品を作らない）。
## 別の PC では、最初の花火（spark）を描き始めた直後に GPU が止まって落ちた。レベル 1 以上は paper にする。
## 切り分け用（指定したときだけ）：
##   "glow"：紙片の形のまま、spark と同じ加算合成の材質  "ball"：球の形のまま、紙吹雪と同じ（加算合成でない）材質
static func firework_style() -> String:
	if FIREWORK_STYLES.has(firework_override):
		return firework_override
	return "spark" if level < LEVEL_HARDENED else "paper"


## 卵の GPU 流体（コンピュートシェーダーとレイマーチの面）を使ってよいか。
static func fluid_allowed() -> bool:
	return allowed("fluid")


## 紙吹雪・花火を GPU の粒子（コンピュートシェーダー）で出すか。false なら CPU の粒子。
static func gpu_particles_allowed() -> bool:
	return allowed("gpu_particles")


## 観客が卵を投げるか。
static func eggs_allowed() -> bool:
	return allowed("eggs")


## スコアボードのカットインに、勝者の 3D の姿（別の小さな画面で描く）を出すか。
static func portrait_allowed() -> bool:
	return allowed("portrait")


# ------------------------------------------------------------------ レベルを決める

## ノート PC 向けの NVIDIA GPU（"NVIDIA GeForce RTX 5070 Laptop GPU" など）。
static func risky_adapter(adapter_name: String) -> bool:
	return adapter_name.to_lower().contains("laptop gpu")


## 固まり記録（hitches.log の行）から、「結果発表で固まって落ちた」回数を数える。
## しるし：結果発表のフレームが HANG_FRAME_MS 以上止まり、描画の部品づくりはなく（pipelines が空）、
## それがその起動の最後の行（次が起動の行か、ファイルの終わり）。
## ends_abnormally は、ファイルの最後の起動が異常終了だったか（最後の起動だけは、続きの行が無いことが
## 「落ちた」を意味しないので、これで決める）。
static func count_finale_hangs(lines: PackedStringArray, ends_abnormally: bool) -> int:
	var hangs := 0
	var last := {}
	for line: String in lines:
		var text := line.strip_edges()
		if text.is_empty():
			continue
		var entry := _parse_line(text)
		if entry.is_empty():
			continue
		if entry.has("session"):
			if _is_finale_hang(last):
				hangs += 1
			last = {}
		elif entry.has("frame_ms"):
			last = entry
	if ends_abnormally and _is_finale_hang(last):
		hangs += 1
	return hangs


## 記録の 1 行。落ちた瞬間に書きかけだった行は読めないので、空を返す（エラーは出さない）。
static func _parse_line(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	return json.data


static func _is_finale_hang(entry: Dictionary) -> bool:
	if entry.is_empty() or str(entry.get("state", "")) != "RESULT_CEREMONY":
		return false
	var pipelines: Variant = entry.get("pipelines", {})
	return float(entry.get("frame_ms", 0.0)) >= HANG_FRAME_MS and (not pipelines is Dictionary or (pipelines as Dictionary).is_empty())


## 今回のレベル。stored は保存してある値（無ければ空）、verdict は CrashSentinel.evaluate の結果、
## previous は前回の session_state.json、hangs は count_finale_hangs、adapter は GPU の名前。
static func decide(stored: Dictionary, verdict: Dictionary, previous: Dictionary, hangs: int, adapter: String) -> Dictionary:
	if bool(stored.get("manual", false)):
		return {"level": clampi(int(stored.get("level", LEVEL_FULL)), LEVEL_FULL, LEVEL_MINIMAL), "reason": "manual"}
	var decided := clampi(int(stored.get("level", LEVEL_FULL)), LEVEL_FULL, LEVEL_MINIMAL)
	var why := str(stored.get("reason", ""))
	if decided < LEVEL_HARDENED and risky_adapter(adapter):
		decided = LEVEL_HARDENED
		why = "adapter"
	if decided < LEVEL_HARDENED and hangs > 0:
		decided = LEVEL_HARDENED
		why = "hang_on_record"
	if bool(verdict.get("abnormal", false)) and str(verdict.get("phase", "")) == "result":
		# 落ちたときのレベル。この仕組みより前の版の記録には無い（-1）。
		var was := int(previous.get("finale_level", -1))
		if was >= LEVEL_HARDENED and was + 1 > decided:
			decided = mini(was + 1, LEVEL_MINIMAL)
			why = "crash_at_level_%d" % was
		elif decided < LEVEL_HARDENED:
			decided = LEVEL_HARDENED
			why = "crash_in_result"
	return {"level": decided, "reason": why}


## 確かめるとき用の指定（環境変数か起動の引数）。無ければ -1。
static func override_level() -> int:
	var text := OS.get_environment("TESTOPIA_FINALE_SAFETY")
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--finale_safety="):
			text = argument.get_slice("=", 1)
	return clampi(int(text), LEVEL_FULL, LEVEL_MINIMAL) if text.is_valid_int() else -1


## 環境変数か起動の引数（引数が勝つ）。無ければ空。
static func _switch(env_name: String, argument_name: String) -> String:
	var text := "" if env_name.is_empty() else OS.get_environment(env_name)
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(argument_name + "="):
			text = argument.get_slice("=", 1)
	return text.strip_edges()


## 切り分け用の指定（外す演出・先に描いておく）を読む。
static func read_switches() -> void:
	skipped = {}
	for feature: String in _switch("TESTOPIA_FINALE_SKIP", "--finale_skip").split(",", false):
		if FEATURE_LEVEL.has(feature.strip_edges()):
			skipped[feature.strip_edges()] = true
	early_effects = _switch("TESTOPIA_FINALE_EARLY", "--finale_early") == "1"
	firework_override = _switch("TESTOPIA_FINALE_FIREWORK", "--finale_firework")
	if not skipped.is_empty() or early_effects or not firework_override.is_empty():
		print("[FinaleSafety] diagnosis: skip %s, early %s, firework %s" % [",".join(skipped.keys()), early_effects, firework_override])


## 起動のはじめに一度呼ぶ（GameManager）。use_history が false のとき（エディターの実行・テスト・スマホ）は
## 記録を読まず保存もしない：指定があればそのレベル、無ければ 0。
static func start(verdict: Dictionary = {}, previous: Dictionary = {}, use_history: bool = true) -> void:
	level = LEVEL_FULL
	reason = ""
	if use_history:
		var stored := _read_json(state_path)
		var lines := PackedStringArray()
		for path: String in HITCH_LOG_PATHS:
			if FileAccess.file_exists(path):
				lines.append_array(FileAccess.get_file_as_string(path).split("\n", false))
		var hangs := count_finale_hangs(lines, bool(verdict.get("abnormal", false)))
		var decided := decide(stored, verdict, previous, hangs, RenderingServer.get_video_adapter_name())
		level = int(decided.level)
		reason = str(decided.reason)
		if stored.is_empty() or int(stored.get("level", -1)) != level or str(stored.get("reason", "")) != reason:
			stored["level"] = level
			stored["reason"] = reason
			stored["hangs_on_record"] = hangs
			stored["gpu"] = RenderingServer.get_video_adapter_name()
			stored["version"] = str(ProjectSettings.get_setting("application/config/version", ""))
			stored["updated"] = Time.get_datetime_string_from_system(false, true)
			_write_json(state_path, stored)
		if bool(verdict.get("abnormal", false)) and str(verdict.get("phase", "")) == "result":
			print("[FinaleSafety] last finale trace before the abnormal exit: %s" % last_trace_summary())
	var forced := override_level()
	if forced >= 0:
		level = forced
		reason = "override"
	if level > LEVEL_FULL or forced >= 0:
		print("[FinaleSafety] level %d (%s)" % [level, reason])
	read_switches()


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func _write_json(path: String, data: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data, "\t"))
		file.close()


# ------------------------------------------------------------------ 足あと

## 足あとを書くのは、画面のある PC だけ。
static func trace_supported() -> bool:
	return DisplayServer.get_name() != "headless" and not QualityRules.is_mobile_target()


## 結果発表が始まったとき。前の回の足あとは消して、1 行目に今回の条件を書く。
static func trace_begin(info: Dictionary = {}) -> void:
	trace_end()
	if not trace_supported():
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(trace_path.get_base_dir()))
	_trace = FileAccess.open(trace_path, FileAccess.WRITE)
	if _trace == null:
		return
	_trace_open = true
	var head := {
		"begin": Time.get_datetime_string_from_system(false, true),
		"version": str(ProjectSettings.get_setting("application/config/version", "")),
		"gpu": RenderingServer.get_video_adapter_name(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"level": level,
		"reason": reason,
		"firework": firework_style(),
		"vram_mb": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0),
	}
	var selftest := _switch("", "--finale_selftest")
	if not selftest.is_empty():
		head["selftest"] = selftest
	if not skipped.is_empty():
		head["skip"] = ",".join(skipped.keys())
	if early_effects:
		head["early"] = true
	head.merge(info)
	_trace_counts = PipelineWatch.counts()
	_trace_scaling = _scaling_text()
	head["scaling"] = _trace_scaling
	_write_trace(head)


## 画面（ルートのビューポート）の 3D の描き方："<方式> x<倍率> msaa<段階>"。方式は 0 = bilinear、1 = FSR、2 = FSR2。
## 画質の自動調整（GraphicsQuality）が、GPU が間に合わないときに倍率を下げて FSR に切り替える。
static func _scaling_text() -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return ""
	return "%d x%.2f msaa%d" % [tree.root.scaling_3d_mode, tree.root.scaling_3d_scale, tree.root.msaa_3d]


## 合図（判定・紙吹雪・花火など）を 1 行書く。
static func mark(beat: String, data: Dictionary = {}) -> void:
	if not _trace_open:
		return
	var entry := {"t": Time.get_ticks_msec(), "f": Engine.get_process_frames(), "beat": beat}
	entry.merge(data)
	_write_trace(entry)


## フレームごとの足あと。判定の前後だけ書く（elapsed は結果発表の時計、verdict_time は判定の時刻）。
## 固まるのは描画の終わりなので、最後に書けた行の「次の描画」か「その前の描画」が止まったフレームになる。
## 描画の部品（パイプライン）を作ったフレームは、判定の前後でなくても書く（"pipes"：種類ごとの数。
## specialization は裏で作る最適化版で、新しい見た目が出た直後に作られる）。
static func trace_frame(elapsed: float, verdict_time: float) -> void:
	if not _trace_open:
		return
	var counts := PipelineWatch.counts()
	var grown := PipelineWatch.delta(_trace_counts, counts)
	_trace_counts = counts
	var near_verdict := elapsed >= verdict_time - TRACE_FRAMES_BEFORE and elapsed <= verdict_time + TRACE_FRAMES_AFTER
	var scaling := _scaling_text()
	var rescaled := scaling != _trace_scaling
	_trace_scaling = scaling
	if not near_verdict and grown.is_empty() and not rescaled:
		return
	var entry := {"t": Time.get_ticks_msec(), "f": Engine.get_process_frames(), "e": snappedf(elapsed, 0.001)}
	if not grown.is_empty():
		entry["pipes"] = grown
	# 3D の描画倍率が変わったフレーム（判定の前後でなくても書く）。
	if rescaled:
		entry["scaling"] = scaling
	_write_trace(entry)


static func trace_end() -> void:
	if _trace_open and _trace != null:
		_write_trace({"t": Time.get_ticks_msec(), "f": Engine.get_process_frames(), "beat": "end"})
		_trace.close()
	_trace = null
	_trace_open = false


static func is_tracing() -> bool:
	return _trace_open


static func _write_trace(entry: Dictionary) -> void:
	if _trace == null:
		return
	_trace.store_line(JSON.stringify(entry))
	# プロセスが落ちても残るよう、1 行ごとに OS へ渡す。
	_trace.flush()


## 足あとの終わりのほうを 1 行にまとめる（最後の合図と、最後に書けたフレーム）。
static func last_trace_summary() -> String:
	if not FileAccess.file_exists(trace_path):
		return "(no trace)"
	var last_beat := ""
	var last_frame := ""
	var ended := false
	for line: String in FileAccess.get_file_as_string(trace_path).split("\n", false):
		var entry := _parse_line(line)
		if entry.has("beat"):
			if str(entry.beat) == "end":
				ended = true
			else:
				last_beat = "%s@f%d" % [str(entry.beat), int(entry.get("f", 0))]
		elif entry.has("e"):
			last_frame = "e=%.3f f%d" % [float(entry.e), int(entry.get("f", 0))]
	return "last beat %s, last frame %s, %s" % [last_beat, last_frame, "ended normally" if ended else "cut off"]
