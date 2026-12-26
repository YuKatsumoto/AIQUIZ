class_name ResultFinaleHud
extends Control

## Score Tower Finale HUD, played back from After Effects.
## hud_motion.json (assets/result_finale/source/sample_hud.jsx) carries every HUD_*
## precomp as native shapes/text plus 60 fps samples of each animated layer. Each AE
## layer becomes one Control whose local space equals the AE layer space:
## position = AE position - anchor, pivot = anchor. Numbers, player colours and
## localized captions are filled in here; timing and layout stay AE's.

const HUD_PATH := "res://assets/result_finale/hud_motion.json"
const FONT: Font = preload("res://resources/fonts/NotoSansJP-Bold.otf")
const Motion = preload("res://scripts/world/result_finale/result_finale_motion.gd")
const MobileUi = preload("res://scripts/core/mobile_ui.gd")
const TouchHud = preload("res://scripts/ui/touch_hud/touch_hud.gd")
const FinaleSafety = preload("res://scripts/core/finale_safety.gd")
const CANVAS := Vector2(1280, 720)
const FPS := 60.0
const FX_FPS := 30.0
const P_COLORS := [Color(0.95, 0.55, 0.20), Color(0.20, 0.65, 0.90)]
const GOLD := Color(1.0, 0.824, 0.29)
const INK := Color(0.043, 0.071, 0.125)
const PALE := Color(0.961, 0.969, 1.0)
const LOCK_POP := 0.24
const HP_BONUS_LAYERS := ["HpBonusChip", "HpBonusText", "HpBonusRing"]
const HP_BONUS_FALLBACK_TIME := 3.92
## 練習のスコアタワー（MatchRules.finish_with_goal）で出さない、判定のあとのボタン。
const PRACTICE_HIDDEN_LAYERS := ["BtnRetry", "BtnRetryText", "BtnHistory", "BtnHistoryText", "BtnMenu", "BtnMenuText"]
static var _hp_bonus_time := -1.0
const TEXT_JA := {
	"TitleText": "スコアタワー", "RuleText": "正解数 × (残りHP+0.5) で勝負！",
	"RuleTextGhost": "生存: 正解×(HP+0.5)／脱落: 正解数",
	"CaptionCorrect": "正解", "CaptionHp": "残りHP", "CaptionOut": "脱落", "CaptionTotal": "合計",
	"StatsFinished": "10問完走   •   プレイ時間 %.1f 秒", "StatsEliminated": "全員脱落   •   プレイ時間 %.1f 秒",
	"VerdictSubWin": "おめでとう！", "VerdictSubDraw": "いい勝負！",
	"BtnRetryText": "もう一度", "BtnHistoryText": "履歴", "BtnMenuText": "メニュー",
	"NoteTitle": "得点の計算",
	"NoteFormula": "正解数 ×（残りハート＋0.5）",
	"NoteGhost": "脱落した人は 正解数 だけ",
	"NoteFooter": "合計が大きい方の勝ち\nEnter・Space・右Ctrl で勝敗発表へ",
}
const TEXT_EN := {
	"TitleText": "SCORE TOWER", "RuleText": "CORRECT × (HP LEFT + 0.5)",
	"RuleTextGhost": "ALIVE: × (HP+0.5) / OUT: CORRECT",
	"CaptionCorrect": "CORRECT", "CaptionHp": "HP LEFT", "CaptionOut": "OUT", "CaptionTotal": "TOTAL",
	"StatsFinished": "10 questions finished   •   %.1f sec", "StatsEliminated": "Everyone was eliminated   •   %.1f sec",
	"VerdictSubWin": "CONGRATULATIONS!", "VerdictSubDraw": "WHAT A MATCH!",
	"BtnRetryText": "Play again", "BtnHistoryText": "History", "BtnMenuText": "Menu",
	"NoteTitle": "HOW THE SCORE WORKS",
	"NoteFormula": "CORRECT × (HEARTS + 0.5)",
	"NoteGhost": "Eliminated: CORRECT only",
	"NoteFooter": "Higher total wins\nEnter / Space / Right Ctrl: verdict",
}
## スマホでは得点説明の「キーで勝敗発表へ」をタップの案内に差し替える。
const NOTE_FOOTER_TOUCH := {
	"ja": "合計が大きい方の勝ち\nタップで勝敗発表へ",
	"en": "Higher total wins\nTap: verdict",
}
## 2Pチュートリアルの得点説明パネル（キャンバス座標）。タイトル（y 106 まで）の下で、
## タワーに立つ2人（左右）の間の列に収め、審判と下部の得点カード（y 512-688）にも掛けない。
const NOTE_RECT := Rect2(475, 140, 330, 236)


class AeLayer extends Control:
	var record: Dictionary
	var shape: Dictionary = {}
	var text_spec: Dictionary = {}
	var text := ""
	var fill_color: Color = Color.WHITE
	var mirror_x := false
	var extra_scale := 1.0
	var highlight := 0.0
	## 角丸の矩形を上から下へこの色の順でぬる（勝者の P1/P2 バッジ＝キャラの頭・胴・足）。空なら fill_color。
	var fill_gradient: Array[Color] = []
	## 文字のふち（AE に stroke がない文字へ足す。0 ならなし）
	var outline_size := 0
	var outline_color := Color.BLACK
	var font_variation: FontVariation
	## When set, text is right-aligned to this x (layer space) instead of AE's
	## justification, so a counting number keeps its last digit in place.
	var right_edge := NAN

	func configure(value: Dictionary, base_font: Font, mirror: bool) -> void:
		record = value
		name = str(value.name)
		mirror_x = mirror
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		if value.get("shape") is Dictionary:
			shape = value.shape
			if shape.has("fill"):
				fill_color = _color(shape.fill, float(shape.get("fillOpacity", 100.0)) / 100.0)
		if value.get("text") is Dictionary:
			text_spec = value.text
			text = str(text_spec.string)
			fill_color = _color(text_spec.fill, 1.0)
			font_variation = FontVariation.new()
			font_variation.base_font = base_font
			font_variation.spacing_glyph = int(round(float(text_spec.tracking) / 1000.0 * float(text_spec.size)))

	static func _color(values: Array, alpha: float) -> Color:
		return Color(float(values[0]), float(values[1]), float(values[2]), alpha)

	func sample(key: String, frame: float) -> Variant:
		var track: Variant = (record.tracks as Dictionary).get(key)
		var base: Variant = record.base[key]
		if not track is Dictionary:
			return _as_value(base)
		var values: Array = track.values
		var f := clampf(frame - float(track.start), 0.0, float(values.size() - 1))
		var index := int(f)
		var a: Variant = _as_value(values[index])
		var b: Variant = _as_value(values[mini(index + 1, values.size() - 1)])
		if a is Vector2:
			return (a as Vector2).lerp(b, f - float(index))
		return lerpf(float(a), float(b), f - float(index))

	static func _as_value(value: Variant) -> Variant:
		if value is Array:
			return Vector2(float(value[0]), float(value[1]))
		return float(value)

	func apply(frame: float) -> void:
		var anchor: Vector2 = sample("anchor", frame)
		var pos: Vector2 = sample("position", frame)
		var rot: float = sample("rotation", frame)
		if mirror_x:
			pos.x = CANVAS.x - pos.x
			rot = -rot
		pivot_offset = anchor
		position = pos - anchor
		scale = (sample("scale", frame) as Vector2) / 100.0 * extra_scale
		rotation = deg_to_rad(rot)
		modulate.a = clampf(float(sample("opacity", frame)) / 100.0, 0.0, 1.0)
		if not shape.is_empty() or not text_spec.is_empty():
			queue_redraw()

	func _draw() -> void:
		if not shape.is_empty():
			var size_value := Vector2(float(shape.size[0]), float(shape.size[1]))
			var stroke_width := float(shape.get("strokeWidth", 0.0))
			if shape.kind == "ellipse":
				if shape.has("fill"):
					draw_circle(Vector2.ZERO, size_value.x * 0.5, fill_color, true, -1.0, true)
				if shape.has("stroke"):
					draw_arc(Vector2.ZERO, size_value.x * 0.5, 0.0, TAU, 64, _color(shape.stroke, 1.0), stroke_width, true)
			else:
				# AE strokes straddle the path; grow the box by half the stroke.
				var grow := stroke_width * 0.5
				var rect := Rect2(-size_value * 0.5 - Vector2.ONE * grow, size_value + Vector2.ONE * grow * 2.0)
				var box := StyleBoxFlat.new()
				box.bg_color = fill_color if shape.has("fill") else Color.TRANSPARENT
				box.set_corner_radius_all(int(minf(float(shape.get("radius", 0.0)) + grow, minf(rect.size.x, rect.size.y) * 0.5)))
				box.anti_aliasing = true
				if shape.has("fill") and not fill_gradient.is_empty():
					PlayerBadgePaint.fill_rounded_gradient(self, rect, float(box.corner_radius_top_left), fill_gradient)
					box.draw_center = false
				if shape.has("stroke"):
					box.border_color = _color(shape.stroke, 1.0)
					box.set_border_width_all(int(round(stroke_width)))
				draw_style_box(box, rect)
				if highlight > 0.001:
					var ring := StyleBoxFlat.new()
					ring.bg_color = Color.TRANSPARENT
					ring.border_color = Color(GOLD, highlight)
					ring.set_border_width_all(3)
					ring.set_corner_radius_all(int(minf(float(shape.get("radius", 0.0)) + 6.0, (rect.size.y + 12.0) * 0.5)))
					draw_style_box(ring, rect.grow(6.0))
		if not text_spec.is_empty() and not text.is_empty():
			var font_size := int(round(float(text_spec.size)))
			var width := 4000.0
			var alignment := HORIZONTAL_ALIGNMENT_CENTER
			var origin := Vector2(-width * 0.5, 0.0)
			if not is_nan(right_edge):
				alignment = HORIZONTAL_ALIGNMENT_RIGHT
				origin.x = right_edge - width
			elif text_spec.justification == "left":
				alignment = HORIZONTAL_ALIGNMENT_LEFT
				origin.x = 0.0
			elif text_spec.justification == "right":
				alignment = HORIZONTAL_ALIGNMENT_RIGHT
				origin.x = -width
			if text_spec.has("stroke"):
				draw_string_outline(font_variation, origin, text, alignment, width, font_size,
					int(round(float(text_spec.strokeWidth))), _color(text_spec.stroke, 1.0))
			elif outline_size > 0:
				draw_string_outline(font_variation, origin, text, alignment, width, font_size, outline_size, outline_color)
			draw_string(font_variation, origin, text, alignment, width, font_size, fill_color)


class FxSprite extends Control:
	var frames: Array[Texture2D] = []
	var index := -1
	var tint := Color.WHITE
	var draw_scale := 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var additive := CanvasItemMaterial.new()
		additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		material = additive

	func show_frame(value: int) -> void:
		var clamped := value if value >= 0 and value < frames.size() else -1
		if clamped != index:
			index = clamped
			queue_redraw()

	func _draw() -> void:
		if index < 0:
			return
		var texture := frames[index]
		var extent := texture.get_size() * draw_scale
		draw_texture_rect(texture, Rect2(-extent * 0.5, extent), false, tint)


var game_state: QuizGameState
var _retry_action: Callable
var _history_action: Callable
var _menu_action: Callable
var _suppressed := false
var _focused := false
var _was_active := false
var _interactive_elapsed := 0.0
var _data: Dictionary = {}
var _canvas: Control
var _root: Control
var _layers: Array[AeLayer] = []
var _named: Dictionary = {}
var _built_winner := -2
var _burst: FxSprite
var _burst_centre := Vector2(640, 196)
var _lock_rings: Array[FxSprite] = []
var _flash: ColorRect
var _buttons: Array[Button] = []
var _stats: Label
var _burst_frames: Array[Texture2D] = []
var _lock_frames: Array[Texture2D] = []
var _note: PanelContainer
var _note_lines: Array[Label] = []
var _note_footer: Label
var _note_elapsed := 0.0
## スマホ：得点説明が出ている間、画面のどこをタップしても勝敗発表へ進める透明なボタン。
var _note_tap: Button


func setup(state: QuizGameState, retry_action: Callable, history_action: Callable, menu_action: Callable) -> void:
	game_state = state
	_retry_action = retry_action
	_history_action = history_action
	_menu_action = menu_action
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(HUD_PATH))
	_data = parsed if parsed is Dictionary else {}
	_burst_frames = _load_frames("burst", 24)
	_lock_frames = _load_frames("lock_ring", 15)
	_canvas = Control.new()
	_canvas.name = "CeremonyCanvas"
	_canvas.size = CANVAS
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	visible = false


## 試合開始の覆いの下で、光の輪の描き方（加算合成の 2D）を一度描くための層を作る。
## 加算合成の 2D は、結果発表で得点が決まったときの光の輪が初めてで、描いておかないと、その瞬間に
## 描画の部品を作って、新しい PC ではそこで止まる。呼んだ側が木に足して、描いたあと捨てる。
static func make_render_prewarm_layer() -> CanvasLayer:
	var path := "res://assets/result_finale/fx/lock_ring/lock_ring_07.png"
	if not ResourceLoader.exists(path):
		return null
	var layer := CanvasLayer.new()
	layer.name = "ResultFxPrewarm"
	var sprite := FxSprite.new()
	var frames: Array[Texture2D] = [load(path) as Texture2D]
	sprite.frames = frames
	sprite.draw_scale = 0.05
	sprite.tint = Color(1.0, 1.0, 1.0, 0.05)
	sprite.position = Vector2(16.0, 16.0)
	layer.add_child(sprite)
	sprite.show_frame(0)
	return layer


func _load_frames(folder: String, count: int) -> Array[Texture2D]:
	var frames: Array[Texture2D] = []
	for index in range(count):
		var path := "res://assets/result_finale/fx/%s/%s_%02d.png" % [folder, folder, index]
		if ResourceLoader.exists(path):
			frames.append(load(path) as Texture2D)
	return frames


## The sudden death owns the screen from the scoreboard's "SUDDEN DEATH!" until the
## verdict replays after the return (no 2D text over the board; SuddenDeathHud draws underground).
func _hidden_by_sudden_death() -> bool:
	if game_state.result_return_hold:
		return true
	return game_state.sudden_death_pending and game_state.result_ceremony_elapsed >= GoalStandScoreboard.SUDDEN_DEATH_CUTIN


func _is_practice() -> bool:
	return game_state != null and game_state.practice_rules != null


func set_suppressed(suppressed: bool) -> void:
	_suppressed = suppressed
	if suppressed:
		visible = false
		_focused = false


func _text(key: String) -> String:
	var table: Dictionary = TEXT_EN if game_state.use_english_ui else TEXT_JA
	return str(table.get(key, ""))


func _build(winner: int) -> void:
	if is_instance_valid(_root):
		_root.queue_free()
	_layers.clear()
	_named.clear()
	_buttons.clear()
	_lock_rings.clear()
	_built_winner = winner
	_root = Control.new()
	_root.name = "FinaleHud"
	_root.size = CANVAS
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(_root)
	var master_name := "FINALE_HUD_Draw" if winner == 0 else "FINALE_HUD_Win"
	var comps: Dictionary = _data.get("comps", {})
	if not comps.has(master_name):
		return
	var mirror := winner == 2
	var master_nodes := {}
	for record: Dictionary in comps[master_name].layers:
		if record.name == "BurstPreview":
			# AE previews the rendered burst here; Godot plays the PNG frames at the same spot.
			var centre: Array = record.base.position
			_burst_centre = Vector2(float(centre[0]), float(centre[1]))
			continue
		if not bool(record.get("enabled", true)):
			continue
		if record.name == "Verdict":
			_burst = FxSprite.new()
			_burst.name = "VerdictBurst"
			_burst.frames = _burst_frames
			_burst.draw_scale = 1.7
			_burst.tint = Color(GOLD, 0.95)
			_root.add_child(_burst)
		var source := str(record.get("source", ""))
		if winner == 2 and source == "HUD_CardP1":
			source = "HUD_CardP2"
		elif winner == 2 and source == "HUD_CardP2":
			source = "HUD_CardP1"
		var layer := _make_layer(record, mirror and record.parent == null, "")
		var parent_name: Variant = record.get("parent")
		var holder: Control = master_nodes[parent_name] if parent_name != null and master_nodes.has(parent_name) else _root
		holder.add_child(layer)
		master_nodes[record.name] = layer
		if source != "" and comps.has(source):
			_add_precomp_children(layer, comps[source], record.name)
	for index in range(2):
		var ring := FxSprite.new()
		ring.name = "LockRingP%d" % (index + 1)
		ring.frames = _lock_frames
		ring.draw_scale = 1.1
		ring.tint = Color(P_COLORS[index], 1.0)
		_root.add_child(ring)
		_lock_rings.append(ring)
	_flash = ColorRect.new()
	_flash.name = "VerdictFlash"
	_flash.color = Color(1, 1, 1, 0)
	_flash.size = CANVAS
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_flash)
	_stats = Label.new()
	_stats.name = "Stats"
	_stats.position = Vector2(48, 692)
	_stats.size = Vector2(520, 24)
	_stats.add_theme_font_override("font", FONT)
	_stats.add_theme_font_size_override("font_size", MobileUi.font(14))
	_stats.add_theme_color_override("font_color", PALE)
	_stats.add_theme_color_override("font_outline_color", INK)
	_stats.add_theme_constant_override("outline_size", 4)
	_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_stats)
	_configure_content(winner)


func _make_layer(record: Dictionary, mirror: bool, prefix: String) -> AeLayer:
	var layer := AeLayer.new()
	layer.configure(record, FONT, mirror)
	_layers.append(layer)
	_named[prefix + str(record.name)] = layer
	return layer


func _add_precomp_children(holder: Control, comp: Dictionary, prefix: String) -> void:
	var local_nodes := {}
	for record: Dictionary in comp.layers:
		var layer := _make_layer(record, false, prefix + "/")
		var parent_name: Variant = record.get("parent")
		(local_nodes[parent_name] if parent_name != null and local_nodes.has(parent_name) else holder).add_child(layer)
		local_nodes[record.name] = layer
		if record.name in ["BtnRetry", "BtnHistory", "BtnMenu"]:
			_add_button(layer, str(record.name))


func _add_button(layer: AeLayer, button_name: String) -> void:
	var button := Button.new()
	button.name = button_name
	button.flat = true
	# スマホはフォーカスを持たせない（流し込んだ Enter/Space で押されないように）。
	button.focus_mode = Control.FOCUS_NONE if MobileUi.is_touch_ui() else Control.FOCUS_ALL
	var empty := StyleBoxEmpty.new()
	for style in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		button.add_theme_stylebox_override(style, empty)
	var size_value := Vector2(float(layer.shape.size[0]), float(layer.shape.size[1]))
	if MobileUi.is_touch_ui():
		# 見た目（AE の札）はそのまま、押せる範囲だけ指の大きさまで広げる。
		size_value = Vector2(maxf(size_value.x, MobileUi.MIN_TOUCH_SIZE * 2.0), maxf(size_value.y, MobileUi.MIN_TOUCH_SIZE))
	button.position = -size_value * 0.5
	button.size = size_value
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var action: Callable = _retry_action if button_name == "BtnRetry" else (_history_action if button_name == "BtnHistory" else _menu_action)
	button.pressed.connect(action)
	button.visible = false
	layer.add_child(button)
	_buttons.append(button)


func _configure_content(winner: int) -> void:
	for key: String in _named:
		var layer := _named[key] as AeLayer
		var short := key.get_slice("/", key.get_slice_count("/") - 1)
		if short == "RuleText" and game_state.result_ghost_mask != 0:
			layer.text = _text("RuleTextGhost")
		elif short in ["TitleText", "RuleText", "CaptionCorrect", "CaptionHp", "CaptionTotal", "BtnRetryText", "BtnHistoryText", "BtnMenuText"]:
			layer.text = _text(short)
		elif short == "VerdictSub":
			layer.text = _text("VerdictSubDraw" if winner == 0 else "VerdictSubWin")
		if game_state.net_online:
			# オンラインは同じ相手ともう一度は始められない（結果画面と同じ）。メニューはオンラインメニューへ戻る。
			if short in ["BtnRetry", "BtnRetryText"]:
				layer.visible = false
			elif short == "BtnMenuText":
				layer.text = "ONLINE MENU" if game_state.use_english_ui else "オンラインメニューへ"
		if _is_practice() and short in PRACTICE_HIDDEN_LAYERS:
			# 練習（docs/new_tutorial/phase6_design.md 2.5）：判定のあとのボタンは出さない（監督がクリアへ進む）。
			layer.visible = false
	if winner > 0:
		# 勝者のバッジは、そのキャラの 頭・胴・足 の色の縦グラデーション
		var badge_colors := PlayerBadgePaint.colors_for(game_state, winner)
		var chip := _named.get("Verdict/PlayerChip") as AeLayer
		if chip != null:
			chip.fill_color = Color(P_COLORS[winner - 1], 1.0)
			chip.fill_gradient = badge_colors
		var chip_text := _named.get("Verdict/PlayerChipText") as AeLayer
		if chip_text != null:
			chip_text.text = "P%d" % winner
			chip_text.fill_color = PlayerBadgePaint.ink_for(badge_colors)
			chip_text.outline_size = 6 if chip_text.fill_color != INK else 0
			chip_text.outline_color = INK
	# An eliminated finalist scores its correct answers only: no HP factor.
	for player_index in [1, 2]:
		if game_state.is_result_ghost(player_index):
			var caption := _named.get(_card_prefix(player_index) + "/CaptionHp") as AeLayer
			if caption != null:
				caption.text = _text("CaptionOut")


## Master layer names for each player's card ("CardP1" is the winner role).
func _card_prefix(player_index: int) -> String:
	if _built_winner == 2:
		return "CardP1" if player_index == 2 else "CardP2"
	return "CardP%d" % player_index


func update_overlay(delta: float) -> void:
	var active := game_state != null and game_state.result_presentation_active and game_state.game_state in [Constants.STATE_RESULT_CEREMONY, Constants.STATE_CLEAR]
	visible = active and not _suppressed and not _hidden_by_sudden_death()
	if not active:
		_was_active = false
		_focused = false
		_interactive_elapsed = 0.0
		_update_tutorial_note(0.0)
		return
	if not _was_active or _built_winner != game_state.result_winner:
		_build(game_state.result_winner)
	_was_active = true
	var viewport_size := get_viewport_rect().size
	size = viewport_size
	var fit := minf(viewport_size.x / CANVAS.x, viewport_size.y / CANVAS.y)
	_canvas.scale = Vector2.ONE * fit
	_canvas.position = (viewport_size - CANVAS * fit) * 0.5
	if _flash != null and MobileUi.is_touch_ui() and fit > 0.0:
		# 21:9 では中央のキャンバスの外（左右）も光らせる。_root はキャンバスの原点にある。
		_flash.position = -_canvas.position / fit
		_flash.size = viewport_size / fit
	var interactive := game_state.result_ceremony_phase == QuizGameState.ResultCeremonyPhase.INTERACTIVE
	_interactive_elapsed = _interactive_elapsed + maxf(0.0, delta) if interactive else 0.0
	var time := game_state.result_ceremony_elapsed + _interactive_elapsed
	_update_numbers(time)
	var frame := time * FPS
	for layer: AeLayer in _layers:
		layer.apply(frame)
	_update_fx(time)
	_update_tutorial_note(delta)
	for button: Button in _buttons:
		var layer := button.get_parent() as AeLayer
		button.visible = interactive and layer.visible
		layer.highlight = 1.0 if interactive and (button.has_focus() or button.is_hovered()) else 0.0
	_stats.visible = interactive and not _is_practice()
	if interactive and not _is_practice():
		_stats.modulate.a = smoothstep(0.1, 0.5, _interactive_elapsed)
		_stats.text = _text("StatsEliminated" if game_state.result_from_elimination else "StatsFinished") % game_state.play_time
		if not _focused and not _suppressed and not MobileUi.is_touch_ui():
			for button: Button in _buttons:
				if button.visible:
					button.grab_focus()
					_focused = true
					break


## 2Pチュートリアル: スコアタワーの得点が出そろって止まっている間だけ、計算方法と
## 2人の実際の計算式を出す。勝敗はまだ伏せたまま。
func _update_tutorial_note(delta: float) -> void:
	var show := (
		game_state != null
		and visible
		and game_state.has_method("is_tutorial_score_pause_active")
		and game_state.is_tutorial_score_pause_active()
	)
	if not show:
		_note_elapsed = 0.0
		if _note != null:
			_note.visible = false
		if _note_tap != null:
			_note_tap.visible = false
		return
	if _note == null:
		_build_tutorial_note()
	_note_elapsed += maxf(0.0, delta)
	_note.visible = true
	_note.modulate.a = smoothstep(0.0, 0.25, _note_elapsed)
	_note_lines[0].text = _text("NoteTitle")
	_note_lines[1].text = _text("NoteFormula")
	_note_lines[2].text = _text("NoteGhost")
	_note_lines[2].visible = game_state.result_ghost_mask != 0
	for player_index in [1, 2]:
		_note_lines[2 + player_index].text = game_state.get_result_formula_text(player_index)
	_note_footer.text = _text("NoteFooter")
	if MobileUi.is_touch_ui():
		_note_footer.text = NOTE_FOOTER_TOUCH["en" if game_state.use_english_ui else "ja"]
		_ensure_note_tap()
		_note_tap.visible = game_state.can_resume_tutorial_score_pause()
	# 再開を受け付ける前は薄く、受け付けたら点滅させてキーを促す。
	_note_footer.modulate.a = (
		0.75 + 0.25 * sin(_note_elapsed * 5.0)
		if game_state.can_resume_tutorial_score_pause()
		else 0.4
	)


func _build_tutorial_note() -> void:
	_note = PanelContainer.new()
	_note.name = "TutorialScoreNote"
	_note.position = NOTE_RECT.position
	_note.custom_minimum_size = NOTE_RECT.size
	_note.size = NOTE_RECT.size
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(INK, 0.86)
	box.border_color = Color(GOLD, 0.9)
	box.set_border_width_all(3)
	box.set_corner_radius_all(18)
	box.content_margin_left = 14.0
	box.content_margin_right = 14.0
	box.content_margin_top = 12.0
	box.content_margin_bottom = 12.0
	_note.add_theme_stylebox_override("panel", box)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 4)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note.add_child(column)
	# タイトル・式・脱落の補足・P1・P2 の順。
	var specs := [[22, GOLD], [19, PALE], [14, PALE], [24, P_COLORS[0]], [24, P_COLORS[1]]]
	_note_lines.clear()
	for spec: Array in specs:
		var label := _make_note_label(int(spec[0]), spec[1])
		column.add_child(label)
		_note_lines.append(label)
	_note_footer = _make_note_label(14, PALE)
	column.add_child(_note_footer)
	# 演出の HUD（_root）は勝者ごとに作り直すので、パネルはキャンバス直下に置く。
	_canvas.add_child(_note)


## スマホ：得点説明の間だけ画面全体を覆う透明なボタン。キーの Enter・Space・右Ctrl と同じく勝敗発表へ進める。
func _ensure_note_tap() -> void:
	if _note_tap != null:
		return
	_note_tap = TouchHud.make_tap_catcher()
	_note_tap.name = "TutorialScoreNoteTap"
	_note_tap.visible = false
	_note_tap.pressed.connect(func() -> void:
		if game_state != null and game_state.can_resume_tutorial_score_pause():
			game_state.resume_tutorial_score_pause()
	)
	add_child(_note_tap)


func _make_note_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 英語など長い文はパネルの幅で折り返す。
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = NOTE_RECT.size.x - 28.0
	label.add_theme_font_override("font", FONT)
	# スマホでは小さい補足（脱落・案内）だけ読める大きさへ。パネルの幅は変えない。
	label.add_theme_font_size_override("font_size", MobileUi.font(font_size) if font_size <= 16 else font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", INK)
	label.add_theme_constant_override("outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _totals() -> Array[int]:
	return [game_state.result_p1_score, game_state.result_p2_score]


func _update_numbers(time: float) -> void:
	var totals := _totals()
	var max_total := maxi(totals[0], totals[1])
	# One number format for the whole count so the digits never jump: when any
	# total has a half both counters tick in halves with one decimal ("12.0",
	# "12.5"); otherwise they tick in whole points.
	var decimal := (totals[0] & 1) == 1 or (totals[1] & 1) == 1
	var unit_shift := 0 if decimal else 1
	for player_index in [1, 2]:
		var prefix := _card_prefix(player_index)
		var correct := game_state.result_p1_correct_count if player_index == 1 else game_state.result_p2_correct_count
		var hp := game_state.result_p1_hp if player_index == 1 else game_state.result_p2_hp
		var total: int = totals[player_index - 1]
		var correct_layer := _named.get(prefix + "/CorrectValue") as AeLayer
		var hp_layer := _named.get(prefix + "/HpValue") as AeLayer
		var total_layer := _named.get(prefix + "/TotalValue") as AeLayer
		if correct_layer != null:
			correct_layer.text = str(correct)
		var ghost := game_state.is_result_ghost(player_index)
		if hp_layer != null:
			# The AE "+0.5" chip merges into the HP value; a ghost has no HP factor.
			if ghost:
				hp_layer.text = "—"
			elif time >= hp_bonus_time():
				hp_layer.text = QuizGameState.format_result_hp_factor(hp)
			else:
				hp_layer.text = str(hp)
		for bonus_layer in HP_BONUS_LAYERS:
			var layer := _named.get(prefix + "/" + bonus_layer) as AeLayer
			if layer != null:
				layer.visible = not ghost
		if total_layer != null:
			var shown := total if time >= Motion.VERDICT else (
				Motion.display_count(total >> unit_shift, max_total >> unit_shift, time) << unit_shift
			)
			total_layer.text = QuizGameState.format_result_points(shown, decimal)
			# Centre the final value where AE placed it and pin its right edge there.
			var final_text := QuizGameState.format_result_points(total, decimal)
			var font_size := int(round(float(total_layer.text_spec.size)))
			total_layer.right_edge = total_layer.font_variation.get_string_size(final_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * 0.5
			var lock := Motion.lock_time(total, max_total)
			var u := clampf((time - lock) / LOCK_POP, 0.0, 1.0)
			# AE sized the slot for two digits; a four-character total ("28.0") runs
			# into "=". The fit follows the final value, so it never changes mid-count.
			var fit := 0.82 if final_text.length() >= 4 else 1.0
			total_layer.extra_scale = (1.0 + (0.3 * sin(u * PI) if time >= lock else 0.0)) * fit


## Ceremony second at which the survival bonus chip lands on the HP value: the
## last opacity key of HpBonusText in After Effects (hud_motion.json).
static func hp_bonus_time() -> float:
	if _hp_bonus_time < 0.0:
		_hp_bonus_time = HP_BONUS_FALLBACK_TIME
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(HUD_PATH))
		var comps: Variant = parsed.get("comps") if parsed is Dictionary else null
		var card: Variant = comps.get("HUD_CardP1") if comps is Dictionary else null
		if card is Dictionary:
			for record: Dictionary in card.layers:
				var track: Variant = (record.tracks as Dictionary).get("opacity")
				if record.name == "HpBonusText" and track is Dictionary:
					_hp_bonus_time = (float(track.start) + float((track.values as Array).size() - 1)) / FPS
	return _hp_bonus_time


func _update_fx(time: float) -> void:
	var totals := _totals()
	var max_total := maxi(totals[0], totals[1])
	for index in range(_lock_rings.size()):
		var ring := _lock_rings[index]
		var lock := Motion.lock_time(totals[index], max_total)
		var total_layer := _named.get(_card_prefix(index + 1) + "/TotalValue") as AeLayer
		if total_layer != null:
			var local := _root.get_global_transform().affine_inverse() * total_layer.get_global_transform()
			ring.position = local * total_layer.pivot_offset
			ring.scale = Vector2.ONE * local.get_scale().x
		ring.show_frame(int(floor((time - lock) * FX_FPS)) if time >= lock else -1)
	# 結果発表の安全レベル 2（FinaleSafety）：判定の光（広がる光と、画面全体の白い光）を出さない。
	var verdict_light := FinaleSafety.allowed("flash")
	if _burst != null:
		_burst.position = _burst_centre
		_burst.show_frame(int(floor((time - Motion.VERDICT) * FX_FPS)) if time >= Motion.VERDICT and verdict_light else -1)
	if _flash != null:
		var u := time - Motion.VERDICT
		_flash.color.a = 0.0 if u < 0.0 or not verdict_light else 0.42 * (1.0 - smoothstep(0.0, 0.28, u))


func get_debug_snapshot() -> Dictionary:
	var totals: Array[String] = []
	for player_index in [1, 2]:
		var total_layer := _named.get(_card_prefix(player_index) + "/TotalValue") as AeLayer
		totals.append(total_layer.text if total_layer != null else "")
	var verdict := _named.get("Verdict") as AeLayer
	var word := _named.get("Verdict/VerdictWord") as AeLayer
	var cards := {}
	for player_index in [1, 2]:
		var card := _named.get(_card_prefix(player_index)) as AeLayer
		if card != null:
			cards[player_index] = {"rect": card.get_global_rect(), "opacity": card.modulate.a, "scale": card.scale.x}
	return {"motion_loaded": not _data.is_empty(), "layers": _layers.size(), "winner_built": _built_winner,
		"actions_visible": _buttons.any(func(button: Button) -> bool: return button.visible),
		"buttons": _buttons.map(func(button: Button): return button.name),
		"totals": totals, "verdict": word.text if word != null else "",
		"verdict_visible": verdict != null and verdict.modulate.a > 0.5,
		"verdict_rect": verdict.get_global_rect() if verdict != null else Rect2(),
		"cards": cards, "burst_frame": _burst.index if _burst != null else -1,
		"lock_frames": _lock_rings.map(func(ring: FxSprite): return ring.index),
		"canvas_rect": _canvas.get_global_rect(),
		"tutorial_note_visible": _note != null and _note.visible,
		"tutorial_note_rect": _note.get_global_rect() if _note != null else Rect2(),
		"tutorial_note_lines": _note_lines.map(func(label: Label): return label.text)}
