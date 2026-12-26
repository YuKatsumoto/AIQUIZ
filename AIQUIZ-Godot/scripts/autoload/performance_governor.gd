extends Node

## 重すぎる画質の見張り。GameManager が起動時に子として作る（PC だけ）。
##
## 3D の描画倍率は GraphicsQuality が GPU に合わせて下げる（60fps を守れる倍率まで。下限は半分）。
## 下限まで下げても GPU が間に合わない PC（古い GPU・内蔵 GPU）は、画質そのもの（影・MSAA・SSAO・グロー）が
## 重すぎる。その状態が続いたら、ここで画質を一段下げて保存する。
##
## ・メニューでは、その場で下げる（メニューは画質の切り替えに対応している）。
## ・試合中は下げない。MSAA が変わると材質の描画の部品をすべて作り直し、新しい PC ではそこで何秒も止まる。
##   次の試合の読み込み（GameWorld._ready）か、メニューに戻ったときに当てる。
## ・プレイヤーが設定画面で画質を選んだあとは下げない（GameManager.graphics_quality_chosen）。
##   3D の描画倍率だけは、そのあとも GPU に合わせて動く。
## ・下げたことはメニューの右上で知らせる。設定画面でいつでも戻せる。

## 下限の倍率でも GPU が間に合わない状態がこれだけ続いたら、画質を一段下げる（秒）。
const FLOOR_OVER_SEC := 3.0

const NOTICE_FONT: Font = preload("res://resources/fonts/NotoSansJP-Medium.otf")
const NOTICE_SECONDS := 10.0

## 試合中に決めた、次に使う画質。空なら無し。
var pending_quality := ""
## 起動してから自動で下げた、最初の画質と最後の画質。下げていなければ空。テストと記録が読む。
var lowered_from := ""
var lowered_to := ""

var _notice_pending := false
var _notice_layer: CanvasLayer = null


## 見張るのは PC だけ。スマホは描画倍率の追従だけで、画質は変えない（発熱で一時的に重くなるため）。
static func is_supported() -> bool:
	return DisplayServer.get_name() != "headless" and not GraphicsQuality.is_mobile_target()


## いまの画質から一段下。いちばん下なら空。
static func lower_tier(quality: String) -> String:
	var index := GraphicsQuality.rank(quality)
	return GraphicsQuality.VALID_QUALITIES[index - 1] if index > 0 else ""


## 画質を一段下げるか。chosen はプレイヤーが設定画面で画質を選んだか、over_sec は下限の倍率でも GPU が
## 間に合わない状態が続いている秒数（GraphicsQuality.desktop_floor_over_sec）。
static func should_lower(chosen: bool, quality: String, over_sec: float) -> bool:
	return not chosen and over_sec >= FLOOR_OVER_SEC and not lower_tier(quality).is_empty()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	var scene_name := String(scene.name) if scene != null else ""
	var menu_idle := scene_name == "MainMenu" and _menu_idle(scene)
	if menu_idle and not pending_quality.is_empty():
		flush_pending()
	if menu_idle and _notice_pending:
		_notice_pending = false
		_show_notice()
	if not pending_quality.is_empty() or GameManager.graphics_quality_chosen:
		return
	var viewport: Viewport = null
	if scene_name == "GameWorld":
		viewport = get_tree().root
	elif menu_idle:
		viewport = scene.get("live_viewport") as Viewport
	if viewport == null:
		return
	if not should_lower(false, GameManager.graphics_quality, GraphicsQuality.desktop_floor_over_sec(viewport)):
		return
	pending_quality = lower_tier(GameManager.graphics_quality)
	print("[PerformanceGovernor] %s is too heavy for this GPU (%s in %s): next quality %s" % [
		GameManager.graphics_quality, JSON.stringify(GraphicsQuality.adaptive_report(viewport)), scene_name, pending_quality])
	if menu_idle:
		flush_pending()


## 決めてあった画質を当てて保存する。メニューが落ち着いているときと、試合の読み込みの最初（GameWorld._ready）に呼ぶ。
func flush_pending() -> void:
	if pending_quality.is_empty():
		return
	var quality := pending_quality
	pending_quality = ""
	if GameManager.graphics_quality_chosen or GraphicsQuality.rank(quality) >= GraphicsQuality.rank(GameManager.graphics_quality):
		return
	if lowered_from.is_empty():
		lowered_from = GameManager.graphics_quality
	lowered_to = quality
	_notice_pending = true
	print("[PerformanceGovernor] quality %s -> %s" % [GameManager.graphics_quality, quality])
	GameManager.set_graphics_quality(quality, false)


## メニューが画質を切り替えられる状態か（起動の準備・場面の切り替え・メニューを出る演出の間は待つ）。
func _menu_idle(menu: Node) -> bool:
	return (
		not GameManager.startup_loading
		and not SceneTransition.is_transitioning()
		and menu.get("_menu_exit_in_progress") != true
	)


## メニューの右上に、画質を下げたことを短く出す（入力は受けない。しばらくして消える）。
## 続けてもう一段下がったら、出ている知らせを新しい画質で出し直す。
func _show_notice() -> void:
	if _notice_layer != null and is_instance_valid(_notice_layer):
		_notice_layer.queue_free()
	var layer := CanvasLayer.new()
	layer.name = "PerformanceNotice"
	layer.layer = 90
	add_child(layer)
	_notice_layer = layer
	# 右上に出す（上の中央は、タイトルのロゴに重なる）。
	var anchor := MarginContainer.new()
	anchor.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	anchor.add_theme_constant_override("margin_top", 18)
	anchor.add_theme_constant_override("margin_right", 24)
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(anchor)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.09, 0.14, 0.92)
	box.border_color = Color(0.55, 0.72, 0.92, 0.85)
	box.set_border_width_all(2)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(12.0)
	panel.add_theme_stylebox_override("panel", box)
	anchor.add_child(panel)
	var label := Label.new()
	label.text = notice_text(lowered_to)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", NOTICE_FONT)
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(0.78, 0.88, 1.0))
	panel.add_child(label)
	panel.modulate.a = 0.0
	var tween := layer.create_tween()
	tween.tween_property(panel, "modulate:a", 1.0, 0.4)
	tween.tween_interval(NOTICE_SECONDS)
	tween.tween_property(panel, "modulate:a", 0.0, 0.6)
	tween.tween_callback(layer.queue_free)


static func notice_text(quality: String) -> String:
	return "この PC では動きが重くなるため、画質を「%s」に下げました。\n（設定でいつでも変えられます）" % GraphicsQuality.display_name(quality)
