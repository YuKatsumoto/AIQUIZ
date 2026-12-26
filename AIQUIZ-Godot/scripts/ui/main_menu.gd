extends Control

const TutorialCourseSelectorScript := preload("res://scripts/ui/tutorial_course_selector.gd")
const TutorialKeyboardIntroScript := preload("res://scripts/ui/tutorial_keyboard_intro.gd")
const MenuMetalButtonScript := preload("res://scripts/ui/menu_metal_button.gd")
const TutorialCompletionCardScript := preload("res://scripts/ui/tutorial_completion_card.gd")
const MobileUi = preload("res://scripts/core/mobile_ui.gd")
const MobileMenu = preload("res://scripts/ui/mobile/mobile_menu.gd")

## メインメニュー画面 (STAGE A: 最低限のUI)
## Python版 hud.py のメニュー部分に相当

@onready var title_label: Label = $VBoxContainer/TitleRow/TitleLabel
@onready var background_overlay: ColorRect = $Background
@onready var menu_vbox: VBoxContainer = $VBoxContainer
@onready var live_background: SubViewportContainer = $LiveBackground
@onready var live_viewport: SubViewport = $LiveBackground/LiveViewport
@onready var live_camera: Camera3D = $LiveBackground/LiveViewport/LiveCamera
@onready var announcement_label: RichTextLabel = %AnnouncementLabel
@onready var mode_container: VBoxContainer = $VBoxContainer/ModeContainer
@onready var config_container: VBoxContainer = $VBoxContainer/ConfigContainer
@onready var config_conveyor: MenuConfigConveyor = %MenuConfigConveyor
@onready var start_button: Button = $VBoxContainer/ConfigContainer/ConfigBtnRow/StartButton
@onready var status_label: Label = $VBoxContainer/StatusLabel
@onready var prev_grade_btn: Button = %PrevGradeBtn
@onready var current_grade_label: Label = %CurrentGradeLabel
@onready var next_grade_btn: Button = %NextGradeBtn
@onready var prev_subject_btn: Button = %PrevSubjectBtn
@onready var next_subject_btn: Button = %NextSubjectBtn
@onready var current_subject_label: Label = %CurrentSubjectLabel
@onready var prev_diff_btn: Button = %PrevDiffBtn
@onready var current_diff_label: Label = %CurrentDiffLabel
@onready var next_diff_btn: Button = %NextDiffBtn
@onready var players_btn: Button = %PlayersToggleBtn
@onready var customize_btn: Button = %CustomizeBtn

@onready var settings_panel: Panel = $SettingsPanel
@onready var settings_btn: Button = %SettingsBtn
## 設定の「接続状態」の行（キー → {dot: Label, msg: Label}）。_layout_settings_panel で作る。
var _api_rows: Dictionary = {}
var _offline_count_label: Label = null
var _recheck_btn: Button = null
@onready var vol_slider: HSlider = $SettingsPanel/VBox/VolBox/VolSlider
var bgm_vol_slider: HSlider = null
# speed_slider は廃止（壁速度は難易度から自動決定）
@onready var res_option: OptionButton = %ResOption
var graphics_quality_option: OptionButton = null
## 設定の「FPS上限」行（項目 ID = Engine.max_fps の値。0 = 制限なし）。
var max_fps_option: OptionButton = null
## Settings row "サドンデス（2P 10問の引き分け）": オン / オフ (item ids below).
var sudden_death_option: OptionButton = null
const SUDDEN_DEATH_ON := 0
const SUDDEN_DEATH_OFF := 1
## 設定パネルの幅・行ラベルの幅・文字の大きさ（全部の行でそろえる）
const SETTINGS_PANEL_WIDTH := 760.0
const SETTINGS_LABEL_WIDTH := 300.0
## スマホの設定パネル（左右 2 列）の幅と、行の見出しの幅。
const TOUCH_SETTINGS_PANEL_WIDTH := 1160.0
const TOUCH_SETTINGS_LABEL_WIDTH := 210.0
const SETTINGS_FONT_SIZE := 18
const SETTINGS_SECTION_COLOR := Color(1.0, 0.88, 0.25)
const SETTINGS_MUTED_COLOR := Color(0.62, 0.68, 0.78)
const API_DOT_OK := Color(0.35, 0.9, 0.45)
const API_DOT_FAIL := Color(1.0, 0.4, 0.4)
const API_DOT_CHECKING := Color(1.0, 0.85, 0.3)

var game_state: QuizGameState
var _tutorial_row: HBoxContainer = null
var _tutorial_main_btn: Button = null
## 練習（新チュートリアル。scripts/practice/）のコース選択と初回の案内。いまのメニューからは開かない（チュートリアルは旧版の
## コース選択。新版から使うのは、実践コースのあとのカスタマイズ紹介 _practice_customize_guide だけ）
var _practice_select: PracticeCourseSelect = null
var _practice_intro: PracticeIntroPrompt = null
var _online_btn: Button = null
var _tutorial_selector: Control = null
var _tutorial_keyboard_intro: Control = null
## メニューの上のレッスン（コース②の 2-6 とクリア。scripts/practice/menu/practice_menu_guide.gd）。動いている間だけ入る
var _practice_menu_guide: PracticeMenuGuide = null
## メニューの上のコース⑤（カスタマイズ。scripts/practice/menu/practice_customize_guide.gd）。動いている間だけ入る
var _practice_customize_guide: PracticeCustomizeGuide = null
## メニューが出てから、コース選択（戻ってきたとき）や初回の案内を出すまでの秒数
const PRACTICE_OPEN_DELAY := 0.45

const SHOW_COOP_MODE := false
const GAME_WORLD_SCENE: PackedScene = preload("res://scenes/game_world.tscn")
const CUSTOMIZE_SETTINGS_SCENE: PackedScene = preload("res://ui/customize_settings.tscn")
const MenuWallBackgroundPreviewScene := preload("res://scripts/ui/menu_wall_background_preview.gd")
## タイトルのロゴの画像（TitleLogoIntro が作れないときだけ使う。tools/logo_editor/render_logo_png.gd が作る）
const TITLE_LOGO: Texture2D = preload("res://assets/ui/branding/testopia_logo.png")
const TITLE_LOGO_HEIGHT := 56.0
## 起動して最初のメニューだけ、タイトルの登場演出を見せる（QuizManager のメタで覚える）
const TITLE_LOGO_INTRO_SEEN_META := "title_logo_intro_seen"

# --- 推移アニメーション設定 ---
const ANIM_SLIDE_OFFSET := 56.0
const ANIM_FADE_DURATION := 0.32
const ANIM_STAGGER := 0.055
const MENU_EXIT_DURATION := 0.34
const MENU_EXIT_OFFSET_X := -520.0
const MENU_HELICOPTER_EXIT_TIMEOUT_SEC := 12.0
## スマホの背景 3D（LiveViewport）の描画の高さの上限（物理 px）。
const MOBILE_LIVE_VIEW_MAX_HEIGHT := 1080.0

var _prev_menu_step: String = ""
var _entrance_done: bool = false
var _menu_wall_preview: Node = null
var _menu_exit_in_progress: bool = false
var _menu_exit_targets: Array[Control] = []
var _embedded_customize: Control = null
var _embedded_customize_open: bool = false
var _pending_customize_tutorial_on_ready: bool = false
var _embedded_customize_close_pending: bool = false
var _tutorial_completion_card: Control = null
var _customize_tutorial_completion_showing: bool = false
var _tutorial_completion_previous_mouse_mode: int = Input.MOUSE_MODE_VISIBLE
var _tutorial_completion_mouse_mode_saved: bool = false
var _heli_skip_hint: Control = null
## タイトルのロゴ（2D のベルトコンベアの上の TESTOPIA。作れないときは null で、画像のロゴのまま）
var _title_logo_intro: TitleLogoIntro = null
## 起動して最初のメニューで、登場演出を流すか（流したら覚える）
var _title_logo_play_pending: bool = false
var _heli_departure_skippable: bool = false
var _heli_departure_skip_requested: bool = false

## ステップインジケータの各ピル {sb: StyleBoxFlat, lbl: Label}
var _step_pills: Array[Dictionary] = []
var _step_indicator_bright_sky: bool = false
## スマホ：演出中に届いたセーフエリアの変化を、演出が終わってから当てる。
var _safe_area_dirty: bool = false

func _ready() -> void:
	GraphicsQuality.reset_window_3d_quality(get_viewport())
	# ゲーム開始ボタンだけ、通常のクリック音ではなく決定音（ui_start）を鳴らす。
	start_button.set_meta(AudioManager.UI_SOUND_META, &"ui_start")
	# メニュー画面では UI 以外の効果音（チェンソー、ヘリ、壁、爆散など）を鳴らさない。
	AudioManager.set_menu_sfx_muted(self, true)
	game_state = QuizManager.game_state
	# リプレイは保存時の見た目でゲーム状態を上書きするので、メニューでは保存済みの自分の見た目へ戻す。
	if not game_state.has_net_cosmetics():
		PlayerSkinStore.apply_to_state(game_state)
	_pending_customize_tutorial_on_ready = game_state.has_pending_solo_customize_tour()
	_hide_coop_mode_if_disabled()
	game_state.game_state = Constants.STATE_MENU
	# 戻るボタン等からの遷移時に状態を保持するため、menu_stepの強制リセットを削除
	settings_panel.visible = false
	_setup_live_background()
	_setup_helicopter_skip_hint()
	_enhance_title()
	_apply_menu_text_shadows()
	_apply_title_logo()
	_setup_step_indicator()
	_setup_menu_exit_targets()
	_setup_title_logo_intro()
	_setup_embedded_customize()
	_reset_menu_visual_state()

	_setup_audio_settings()

	res_option.item_selected.connect(_on_resolution_selected)
	res_option.add_item("1280x720 (HD)", 0)
	res_option.add_item("1920x1080 (FHD)", 1)
	res_option.add_item("2560x1440 (WQHD)", 2)
	res_option.add_item("3840x2160 (4K)", 3)
	res_option.add_item("フルスクリーン", 4)

	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		res_option.select(4)
	else:
		var w = DisplayServer.window_get_size().x
		if w >= 3840:
			res_option.select(3)
		elif w >= 2560:
			res_option.select(2)
		elif w >= 1920:
			res_option.select(1)
		else:
			res_option.select(0)

	_setup_graphics_quality_option()
	GameManager.graphics_quality_changed.connect(_on_graphics_quality_changed)
	_setup_max_fps_option()
	_layout_settings_panel()
	ApiStatusAutoload.check_completed.connect(_update_api_status_text)
	ApiStatusAutoload.status_changed.connect(_update_api_status_text)
	
	LiveConfigManager.config_updated.connect(_on_live_config_updated)
	_on_live_config_updated()

	_ensure_tutorial_button()
	_ensure_tutorial_selector()
	_style_all_buttons()
	_apply_touch_layout()
	prev_grade_btn.pressed.connect(_on_prev_grade_pressed)
	next_grade_btn.pressed.connect(_on_next_grade_pressed)
	prev_subject_btn.pressed.connect(_on_prev_subject_pressed)
	next_subject_btn.pressed.connect(_on_next_subject_pressed)
	prev_diff_btn.pressed.connect(_on_prev_diff_pressed)
	next_diff_btn.pressed.connect(_on_next_diff_pressed)
	if QuizManager.firebase_quiz_cache != null:
		# プロバイダー側が共有キャッシュを取り込んだ後に数え直す
		QuizManager.firebase_quiz_cache.cache_updated.connect(
			func(_total: int) -> void: _update_stock_counter.call_deferred())

	_update_ui()
	# The boot cover stays up through the menu's first real rendered frames.
	# Delay entrance/tutorial actions until preparation has actually finished.
	if GameManager.startup_loading:
		await GameManager.startup_finished
	AudioManager.set_music_context(AudioManager.MUSIC_CONTEXT_MENU)
	SceneTransition.reveal_current()
	_play_initial_entrance()
	_start_title_logo_intro()
	if (
		not PracticeSession.launch_next.is_empty()
		or not PracticeSession.resume_in_menu.is_empty()
		or PracticeSession.return_to_select
	):
		# 練習のコースから戻ってきたら、その続き（つぎのコース・②の 2-6）を初回の案内より先に進める
		_open_practice_after_entrance()
	elif _pending_customize_tutorial_on_ready:
		# 実践コースのあとのカスタマイズ紹介は、メニューの上の画像カード（PracticeCustomizeGuide）で行う。
		_begin_pending_customize_tutorial()
	elif GameManager.should_show_tutorial_on_start():
		call_deferred("_start_first_run_tutorial")

func _setup_live_background() -> void:
	if not live_background or not live_viewport:
		return
	live_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	live_background.stretch = true
	live_viewport.own_world_3d = true
	live_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	_spawn_menu_wall_preview()
	if live_camera:
		live_camera.current = false
	# モニター/ウィンドウの実解像度に合わせて背景の描画解像度を自動最適化する。
	# 固定解像度のままだと大画面で引き伸ばされてボケるため、実サイズに追従させる。
	_update_live_viewport_quality()
	get_window().size_changed.connect(_update_live_viewport_quality)


## スマホ（タッチだけ）の配置：押す部品を指の大きさに、右下の設定ボタンと演出の案内をセーフエリアの内側へ。
## デスクトップでは何もしない。
func _apply_touch_layout() -> void:
	if not MobileUi.is_touch_ui():
		return
	# 設定の行（出題・人数・カスタマイズ）と戻る・スタート、モード選択の小さいボタン
	for button: Button in [players_btn, customize_btn, start_button, get_node_or_null("%BackBtn") as Button,
			_tutorial_main_btn, _online_btn, settings_btn]:
		MobileUi.ensure_touch_size(button)
	# 教科・学年・難易度の ◀ ▶：ベルトの行の高さ（52）を大きく崩さないよう、小さいほうの基準（56）
	for button: Button in [prev_grade_btn, next_grade_btn, prev_subject_btn, next_subject_btn, prev_diff_btn, next_diff_btn]:
		MobileUi.ensure_touch_size(button, true)
		button.add_theme_font_size_override("font_size", MobileUi.font(24))
		var lane := button.get_parent().get_parent() as Control
		if lane != null and lane.get_parent() is VBoxContainer:
			lane.custom_minimum_size.y = maxf(lane.custom_minimum_size.y, MobileUi.MIN_TOUCH_SIZE_COMPACT)
	settings_btn.add_theme_font_size_override("font_size", MobileUi.font(16))
	if status_label:
		status_label.add_theme_font_size_override("font_size", MobileUi.font(14))
	_apply_safe_area()
	MobileMenu.connect_safe_area(_apply_safe_area)


## 右下の設定ボタン・ヘリのスキップ案内を、パンチホールと角丸の内側へ（SafeArea.changed でも呼ぶ）。
func _apply_safe_area() -> void:
	if not MobileUi.is_touch_ui():
		return
	if _menu_exit_in_progress:
		# 退場・カスタマイズの出入りの Tween と位置を取り合わないよう、終わってから当てる（_process）
		_safe_area_dirty = true
		return
	_safe_area_dirty = false
	settings_btn.offset_right = -16.0 - MobileMenu.safe_inset(&"right")
	settings_btn.offset_bottom = -16.0 - MobileMenu.safe_inset(&"bottom")
	settings_btn.offset_left = settings_btn.offset_right - maxf(settings_btn.get_combined_minimum_size().x, 159.0)
	settings_btn.offset_top = settings_btn.offset_bottom - maxf(settings_btn.get_combined_minimum_size().y, 39.0)
	if settings_btn.has_meta("base_position"):
		settings_btn.set_meta("base_position", settings_btn.position)
		settings_btn.set_meta("base_parent_size", settings_btn.get_parent_area_size())
	if _heli_skip_hint != null:
		_heli_skip_hint.offset_right = -24.0 - MobileMenu.safe_inset(&"right")
		_heli_skip_hint.offset_bottom = -20.0 - MobileMenu.safe_inset(&"bottom")
	if menu_vbox:
		# 左端のメニュー列（offset_left 88）はホールより内側だが、念のため左の余白を足す
		menu_vbox.offset_left = 88.0 + maxf(0.0, MobileMenu.safe_inset(&"left") - 40.0)
		menu_vbox.offset_right = 760.0 + maxf(0.0, MobileMenu.safe_inset(&"left") - 40.0)
		if menu_vbox.has_meta("base_position"):
			menu_vbox.set_meta("base_position", menu_vbox.position)
			menu_vbox.set_meta("base_parent_size", menu_vbox.get_parent_area_size())


func _setup_helicopter_skip_hint() -> void:
	if _heli_skip_hint != null:
		return
	var panel := PanelContainer.new()
	panel.name = "HelicopterSkipHint"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false
	panel.z_index = 40
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = 0.0
	panel.offset_top = 0.0
	panel.offset_right = -24.0
	panel.offset_bottom = -20.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.07, 0.12, 0.72)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(8)
	style.content_margin_left = 12
	style.content_margin_right = 12
	panel.add_theme_stylebox_override("panel", style)
	if MobileUi.is_touch_ui():
		_build_touch_skip_hint(panel, style)
		return
	var row := KeyHintRow.new()
	row.name = "HintRow"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.add_theme_constant_override("separation", 8)
	row.add_spec("Space", KeycapChip.DEFAULT_ACCENT, KeycapChip.SizeClass.NORMAL)
	row.add_text(
		"to skip" if game_state != null and game_state.use_english_ui else "でスキップ",
		Color(0.94, 0.96, 1.0, 1.0),
		18,
		true
	)
	panel.add_child(row)
	add_child(panel)
	panel.reset_size()
	_heli_skip_hint = panel


## スマホ：Space の案内の代わりに、押せる「タップでスキップ」の札（画面のどこをタップしても飛ばせる）。
func _build_touch_skip_hint(panel: PanelContainer, style: StyleBoxFlat) -> void:
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	style.set_content_margin_all(14)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.border_color = Color(1.0, 0.88, 0.25, 0.85)
	style.set_border_width_all(2)
	var label := Label.new()
	label.name = "HintLabel"
	label.text = "タップでスキップ ▶▶"
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", MobileUi.font(18))
	label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0, 1.0))
	panel.add_child(label)
	MobileUi.ensure_touch_size(panel)
	panel.gui_input.connect(func(event: InputEvent) -> void:
		if _is_touch_press(event):
			accept_event()
			_skip_menu_helicopter_departure())
	add_child(panel)
	panel.reset_size()
	_heli_skip_hint = panel


func _is_touch_press(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		return (event as InputEventScreenTouch).pressed
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		return button.pressed and button.button_index == MOUSE_BUTTON_LEFT
	return false


func _set_helicopter_skip_hint_visible(visible_now: bool) -> void:
	_heli_departure_skippable = visible_now
	if _heli_skip_hint != null:
		_heli_skip_hint.visible = visible_now
		if visible_now:
			_heli_skip_hint.reset_size()


func _is_space_skip_event(event: InputEvent) -> bool:
	var key := event as InputEventKey
	return (
		key != null
		and key.pressed
		and not key.echo
		and key.keycode == KEY_SPACE
	)


func _skip_menu_helicopter_departure() -> void:
	if not _heli_departure_skippable:
		return
	# Start covering now, but keep the live departure running beneath the wipe.
	_heli_departure_skip_requested = true
	_set_helicopter_skip_hint_visible(false)


func _input(event: InputEvent) -> void:
	if _title_logo_intro != null and _title_logo_intro.is_running() and _is_title_logo_skip_event(event):
		# 押したものはそのまま届ける（ボタンも効く）。演出は早送りで終わらせる
		_title_logo_intro.fast_forward()
	if not _heli_departure_skippable:
		return
	if not _is_space_skip_event(event) and not (MobileUi.is_touch_ui() and event is InputEventScreenTouch and _is_touch_press(event)):
		return
	_skip_menu_helicopter_departure()
	get_viewport().set_input_as_handled()


## 実際のウィンドウ/モニター解像度に応じて LiveViewport の描画解像度とスーパーサンプリング倍率を決める。
## 本プロジェクトの stretch mode (canvas_items, 基準1280x720) では Control のサイズは常に論理座標のままで、
## ウィンドウを最大化しても SubViewportContainer は論理サイズ(≒1280x720)しか持たない。
## そのため stretch=true の SubViewport は論理解像度でしか描画されず、高解像度モニタでは
## 物理ピクセルまで引き伸ばされてボケていた（2D UIはcanvas_itemsが自動で物理解像度描画するためボケない）。
## 対策として、コンテナを物理ピクセルサイズへ広げてから逆スケールで論理サイズに縮めて表示することで、
## SubViewport を常にモニタの実ピクセル解像度で描画させる。リサイズ/最大化/解像度変更のたびに再計算される。
func _update_live_viewport_quality() -> void:
	if not live_background or not live_viewport:
		return
	var logical: Vector2 = get_viewport().get_visible_rect().size
	if logical.x <= 0.0 or logical.y <= 0.0:
		return
	# canvas_items stretch の拡大率。物理解像度 = 論理解像度 × 拡大率
	var stretch_scale: Vector2 = get_window().get_final_transform().get_scale()
	var target: Vector2 = logical * stretch_scale

	# 背景はあくまで演出用途のため、過大な負荷を避けるための上限（デスクトップは4K相当まで実解像度）
	if MobileUi.is_touch_ui():
		# スマホは高さで上限を決める（横長 21:9 でも幅で削ると論理解像度より粗くなる）。重さは 3D の描画倍率に任せる
		if target.y > MOBILE_LIVE_VIEW_MAX_HEIGHT:
			target *= MOBILE_LIVE_VIEW_MAX_HEIGHT / target.y
	elif target.x > 3840.0:
		target *= 3840.0 / target.x
	target.x = maxf(target.x, 640.0)
	target.y = maxf(target.y, 360.0)

	live_background.stretch_shrink = 1
	live_background.set_anchors_preset(Control.PRESET_TOP_LEFT)
	live_background.position = Vector2.ZERO
	live_background.size = target
	live_background.scale = logical / target

	# 物理解像度で描画できている時はスーパーサンプリングを控えめに、低解像度時は強めに掛ける
	# 壁のLabel3Dを含むため、常にネイティブ解像度を維持する。
	GraphicsQuality.apply_text_viewport(live_viewport, GameManager.graphics_quality, true)

func _sync_menu_wall_preview_players() -> void:
	if not _menu_wall_preview or not _menu_wall_preview.has_method("sync_menu_player_count"):
		return
	var count := 2 if game_state.num_players == 2 else 1
	_menu_wall_preview.call("sync_menu_player_count", count)


func _spawn_menu_wall_preview() -> void:
	if _menu_wall_preview or not live_viewport:
		return
	_menu_wall_preview = MenuWallBackgroundPreviewScene.new()
	live_viewport.add_child(_menu_wall_preview)
	_sync_menu_wall_preview_players()

## ④ タイトル強化: アクセントバーを追加
func _enhance_title() -> void:
	if not menu_vbox or not is_instance_valid(title_label):
		return
	var title_row := title_label.get_parent() as Control
	if not title_row:
		return
	var insert_idx := title_row.get_index() + 1

	var accent := ColorRect.new()
	accent.name = "TitleAccentBar"
	accent.color = Color(1.0, 0.88, 0.25)
	accent.custom_minimum_size = Vector2(96, 4)
	accent.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	menu_vbox.add_child(accent)
	menu_vbox.move_child(accent, insert_idx)

## タイトルの「AIQUIZ」の文字を、ゲームのロゴの画像に置き換える（ロゴは tools/logo_editor で編集する）。
## 文字のラベルは隠して残す（影やアクセントバーの位置の基準のまま）
func _apply_title_logo() -> void:
	if not is_instance_valid(title_label) or title_label.get_parent().has_node("TitleLogo"):
		return
	var height := TITLE_LOGO_HEIGHT
	var logo_size := Vector2(height * TITLE_LOGO.get_width() / TITLE_LOGO.get_height(), height)
	var holder := Control.new()
	holder.name = "TitleLogo"
	holder.custom_minimum_size = logo_size
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# 背景の 3D に負けないよう、文字のときと同じく右下へ影を落とす
	for layer in [[Vector2(3, 3), Color(0, 0, 0, 0.75)], [Vector2.ZERO, Color.WHITE]]:
		var rect := TextureRect.new()
		rect.texture = TITLE_LOGO
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.position = layer[0]
		rect.size = logo_size
		rect.modulate = layer[1]
		holder.add_child(rect)
	var row := title_label.get_parent()
	row.add_child(holder)
	row.move_child(holder, title_label.get_index())
	title_label.visible = false

## タイトルのロゴ（scripts/ui/title_logo/title_logo_intro.gd）：ベルトコンベアの上の TESTOPIA。
## 画像のロゴと黄色い線（TitleAccentBar。並びのために残す）は隠す（ベルトが黄色い線の代わり）。
## 起動して最初のメニューだけ登場演出を流し（_start_title_logo_intro）、2 回目からは最後の姿をそのまま出す。
## 大きさと見た目（ベルトの上の立体の文字）は、メニューのどの手順でも同じ。
func _setup_title_logo_intro() -> void:
	var holder := _title_logo_holder()
	if holder == null:
		return
	var intro := TitleLogoIntro.new()
	if not intro.setup(holder.custom_minimum_size):
		intro.free()
		return
	_title_logo_intro = intro
	for child: Node in holder.get_children():
		if child is TextureRect:
			(child as CanvasItem).visible = false
	holder.add_child(intro)
	var accent := menu_vbox.get_node_or_null("TitleAccentBar") as CanvasItem
	if accent != null:
		accent.self_modulate.a = 0.0
	_title_logo_play_pending = not QuizManager.has_meta(TITLE_LOGO_INTRO_SEEN_META)
	if not _title_logo_play_pending:
		intro.show_final()


func _start_title_logo_intro() -> void:
	if _title_logo_intro == null or not _title_logo_play_pending:
		return
	_title_logo_play_pending = false
	QuizManager.set_meta(TITLE_LOGO_INTRO_SEEN_META, true)
	_title_logo_intro.start()


func _title_logo_holder() -> Control:
	if not is_instance_valid(title_label):
		return null
	return title_label.get_parent().get_node_or_null("TitleLogo") as Control


func _is_title_logo_skip_event(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key := event as InputEventKey
		return key.pressed and not key.echo and not (OS.has_feature("editor") and key.keycode in [KEY_PAGEUP, KEY_PAGEDOWN, KEY_END])
	if event is InputEventMouseButton:
		return (event as InputEventMouseButton).pressed
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	if event is InputEventScreenTouch:
		return (event as InputEventScreenTouch).pressed
	return false

## ③ 文字影: 背景に負けないようメニュー内ラベルへ影を付ける
func _apply_menu_text_shadows() -> void:
	if not menu_vbox:
		return
	for lbl in _get_all_labels(menu_vbox):
		_apply_label_shadow(lbl, false)
	_apply_label_shadow(title_label, true)

func _apply_label_shadow(lbl: Label, strong: bool) -> void:
	if not lbl:
		return
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85 if strong else 0.7))
	lbl.add_theme_constant_override("shadow_offset_x", 2 if strong else 1)
	lbl.add_theme_constant_override("shadow_offset_y", 2 if strong else 1)
	if strong:
		lbl.add_theme_constant_override("shadow_outline_size", 1)

func _get_all_labels(node: Node) -> Array[Label]:
	var labels: Array[Label] = []
	if node is Label:
		labels.append(node)
	for child in node.get_children():
		labels.append_array(_get_all_labels(child))
	return labels

## ⑥ ステップ表示: 「手順 1/3」テキストを3つのピル(モード→設定→スタート)に置き換える
func _setup_step_indicator() -> void:
	if not menu_vbox or not status_label:
		return
	var row := HBoxContainer.new()
	row.name = "StepIndicator"
	row.add_theme_constant_override("separation", 8)

	var steps := [["1", "モード"], ["2", "設定"], ["3", "スタート"]]
	_step_pills.clear()
	for s in steps:
		var pill := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.10)
		sb.set_corner_radius_all(11)
		sb.content_margin_left = 12.0
		sb.content_margin_right = 12.0
		sb.content_margin_top = 4.0
		sb.content_margin_bottom = 4.0
		pill.add_theme_stylebox_override("panel", sb)

		var lbl := Label.new()
		lbl.text = "%s %s" % [s[0], s[1]]
		lbl.add_theme_font_size_override("font_size", MobileUi.font(12))
		lbl.add_theme_color_override("font_color", Color(0.70, 0.76, 0.86))
		pill.add_child(lbl)

		row.add_child(pill)
		_step_pills.append({"sb": sb, "lbl": lbl})

	menu_vbox.add_child(row)
	menu_vbox.move_child(row, status_label.get_index())

func _process(_delta: float) -> void:
	if _safe_area_dirty and not _menu_exit_in_progress:
		_apply_safe_area()
	var bright_sky := WeatherCycle.is_bright_sky()
	if bright_sky == _step_indicator_bright_sky:
		return
	_update_step_indicator()


func _update_step_indicator() -> void:
	if _step_pills.is_empty() or not game_state:
		return
	var active := 1 if game_state.menu_step == Constants.MENU_STEP_CONFIG else 0
	var bright_sky := WeatherCycle.is_bright_sky()
	_step_indicator_bright_sky = bright_sky
	for i in range(_step_pills.size()):
		var sb: StyleBoxFlat = _step_pills[i]["sb"]
		var lbl: Label = _step_pills[i]["lbl"]
		if i == active:
			sb.bg_color = Color(0.18, 0.43, 0.75, 0.95)
			sb.set_border_width_all(0)
			lbl.add_theme_color_override("font_color", Color(1, 1, 1))
			lbl.add_theme_constant_override("outline_size", 0)
		elif i < active:
			sb.bg_color = Color(0.18, 0.43, 0.75, 0.40)
			sb.set_border_width_all(0)
			lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 1.0))
			lbl.add_theme_constant_override("outline_size", 0)
		elif bright_sky:
			sb.bg_color = Color(0.10, 0.18, 0.34, 0.88)
			sb.border_color = Color(0.20, 0.34, 0.55, 1.0)
			sb.set_border_width_all(2)
			lbl.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
			lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.05, 0.12, 0.78))
			lbl.add_theme_constant_override("outline_size", 4)
		else:
			sb.bg_color = Color(1, 1, 1, 0.10)
			sb.set_border_width_all(0)
			lbl.add_theme_color_override("font_color", Color(0.70, 0.76, 0.86))
			lbl.add_theme_constant_override("outline_size", 0)

## ② メニュー本体を半透明パネルで囲う（VBoxの背後に敷き、_processで追従）
func _setup_menu_exit_targets() -> void:
	_menu_exit_targets = []
	if menu_vbox:
		_menu_exit_targets.append(menu_vbox)
	if settings_btn:
		_menu_exit_targets.append(settings_btn)
	if background_overlay:
		_menu_exit_targets.append(background_overlay)
	for target in _menu_exit_targets:
		if not target.has_meta("base_position"):
			target.set_meta("base_position", target.position)
		target.set_meta("base_parent_size", target.get_parent_area_size())
	if not get_viewport().size_changed.is_connected(_on_menu_viewport_resized):
		get_viewport().size_changed.connect(_on_menu_viewport_resized)


## ウィンドウの大きさが変わったら、覚えている元の位置（base_position）も、アンカーの分だけ動かす。
## 右下の「設定」ボタンは右端が基準なので、動かさないと、最大化・フルスクリーン・解像度の変更のあとに
## カスタマイズを開いて閉じたとき、古い位置へ戻って画面の外にはみ出す。開いている最中に変わっても正しく戻る。
func _on_menu_viewport_resized() -> void:
	# レイアウトが新しい大きさになってから測る
	_shift_menu_exit_bases.call_deferred()


func _shift_menu_exit_bases() -> void:
	for target in _menu_exit_targets:
		if not is_instance_valid(target) or not target.has_meta("base_position"):
			continue
		var old_size: Vector2 = target.get_meta("base_parent_size", target.get_parent_area_size())
		var new_size := target.get_parent_area_size()
		if old_size == new_size:
			continue
		var base: Vector2 = target.get_meta("base_position")
		var shift := Vector2(target.anchor_left * (new_size.x - old_size.x), target.anchor_top * (new_size.y - old_size.y))
		target.set_meta("base_position", base + shift)
		target.set_meta("base_parent_size", new_size)

func _reset_menu_visual_state() -> void:
	_menu_exit_in_progress = false
	_set_all_buttons_disabled(false)
	for target in _menu_exit_targets:
		var base_pos: Variant = target.get_meta("base_position", target.position)
		target.position = base_pos
		target.modulate.a = 1.0
		target.visible = true


func _setup_embedded_customize() -> void:
	if _embedded_customize or not CUSTOMIZE_SETTINGS_SCENE:
		return
	var overlay := CUSTOMIZE_SETTINGS_SCENE.instantiate() as Control
	if not overlay:
		return
	if overlay.has_method("set"):
		overlay.set("embedded_mode", true)
	overlay.visible = false
	overlay.modulate.a = 0.0
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if overlay.has_signal("request_close"):
		overlay.connect("request_close", Callable(self, "_on_embedded_customize_close_requested"))
	add_child(overlay)
	_embedded_customize = overlay
	# 共有3Dワールド（メニュー背景）へカスタマイズ用キャラ等を事前構築し、開閉時のヒッチを防ぐ
	if _menu_wall_preview and overlay.has_method("setup_embedded"):
		overlay.call("setup_embedded", _menu_wall_preview)


func _open_embedded_customize() -> void:
	if _embedded_customize_open or _menu_exit_in_progress or not _embedded_customize:
		return
	_embedded_customize_open = true
	_menu_exit_in_progress = true
	_set_all_buttons_disabled(true)
	settings_panel.visible = false
	# 先に一括で操作可能へ戻してから開く（開く処理が付けた「選択中タブ」の無効表示を消さないため）。
	_set_buttons_disabled_in(_embedded_customize, false)
	if _embedded_customize.has_method("prepare_embedded_open"):
		_embedded_customize.call("prepare_embedded_open")
	_embedded_customize.visible = true
	_embedded_customize.mouse_filter = Control.MOUSE_FILTER_STOP
	_embedded_customize.modulate.a = 0.0

	var tw := create_tween()
	tw.set_parallel(true)
	tw.set_ease(Tween.EASE_IN_OUT)
	tw.set_trans(Tween.TRANS_CUBIC)
	for target in _menu_exit_targets:
		if not target:
			continue
		var base_pos: Variant = target.get_meta("base_position", target.position)
		tw.tween_property(target, "position:x", base_pos.x + MENU_EXIT_OFFSET_X, MENU_EXIT_DURATION)
		tw.tween_property(target, "modulate:a", 0.0, MENU_EXIT_DURATION * 0.9)
	tw.tween_property(_embedded_customize, "modulate:a", 1.0, MENU_EXIT_DURATION)
	tw.chain().tween_callback(func() -> void:
		_menu_exit_in_progress = false
	)


## 実践コース（1P・ローカル2P）のあとのカスタマイズ紹介。メニューが出てから、メニューの上に画像カードで紹介する
## （新しいチュートリアルのコース⑤、scripts/practice/menu/practice_customize_guide.gd）。案内を終えたら完了カードを出して、
## コースを完了にする（_on_customize_tutorial_completed）。
func _begin_pending_customize_tutorial() -> void:
	if not game_state.has_pending_solo_customize_tour() or not _embedded_customize:
		game_state.abort_solo_customize_tour()
		return
	await _wait_scene_revealed()
	if not is_inside_tree():
		return
	await get_tree().create_timer(PRACTICE_OPEN_DELAY).timeout
	if not is_inside_tree():
		return
	if _menu_exit_in_progress or _practice_customize_guide != null or not game_state.has_pending_solo_customize_tour():
		game_state.abort_solo_customize_tour()
		return
	_practice_customize_guide = PracticeCustomizeGuide.new()
	_practice_customize_guide.name = "PracticeCustomizeGuide"
	add_child(_practice_customize_guide)
	_practice_customize_guide.finished.connect(func() -> void:
		_practice_customize_guide = null
		_on_customize_tutorial_completed()
	)
	_practice_customize_guide.setup(self, {"course": PracticeCustomizeGuide.COURSE_ID, "step": "", "first_run": false, "from_tutorial": true})


func _on_customize_tutorial_completed() -> void:
	if _customize_tutorial_completion_showing:
		return
	_customize_tutorial_completion_showing = true
	_tutorial_completion_previous_mouse_mode = Input.get_mouse_mode()
	_tutorial_completion_mouse_mode_saved = true
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	var card := TutorialCompletionCardScript.new() as Control
	card.name = "SoloTutorialCompletionCard"
	add_child(card)
	_tutorial_completion_card = card
	card.tree_exited.connect(func() -> void:
		if _tutorial_completion_card == card:
			_tutorial_completion_card = null
	)
	card.connect(
		"hold_completed",
		Callable(self, "_on_customize_tutorial_completion_hold_finished"),
		CONNECT_ONE_SHOT,
	)
	var is_duo := game_state.get_pending_customize_tour_course() == GameManager.TUTORIAL_COURSE_LOCAL_2P
	card.call("present", {
		"step": "2 / 2  TUTORIAL COMPLETE",
		"title": "ローカル2Pチュートリアル完了" if is_duo else "1Pチュートリアル完了",
		"body": (
			"2人プレイの準備はOK\n本番で遊んでみよう"
			if is_duo
			else "これで準備はOK\n本番で遊んでみよう"
		),
		"progress": "✓ ステージ実践　　✓ カスタマイズ",
		"footer": "まもなくメニューへ戻る",
		"duration": 3.8,
	})


func _on_customize_tutorial_completion_hold_finished() -> void:
	if not _customize_tutorial_completion_showing:
		return
	if not game_state.has_pending_solo_customize_tour():
		_dismiss_customize_tutorial_completion_card()
		return
	# 完了カードを十分に見せた後で初めて保存する。閉じる処理より先に
	# pending を解除し、通常の close が中断扱いにしないようにする。
	game_state.complete_solo_customize_tour()
	_on_embedded_customize_close_requested()
	while _menu_exit_in_progress and is_inside_tree():
		await get_tree().process_frame
	if not is_inside_tree():
		return
	_dismiss_customize_tutorial_completion_card()


func _dismiss_customize_tutorial_completion_card() -> void:
	_customize_tutorial_completion_showing = false
	if _tutorial_completion_card and is_instance_valid(_tutorial_completion_card):
		_tutorial_completion_card.call("dismiss")
	_restore_tutorial_completion_mouse_mode()


func _restore_tutorial_completion_mouse_mode() -> void:
	if not _tutorial_completion_mouse_mode_saved:
		return
	Input.set_mouse_mode(_tutorial_completion_previous_mouse_mode)
	_tutorial_completion_mouse_mode_saved = false


func _on_embedded_customize_close_requested() -> void:
	if not _embedded_customize_open or not _embedded_customize:
		return
	# 開くアニメーション直後の Esc / 戻る操作も失わない。
	# 入口 Tween と3Dプレビューの初期化が終わるまで1本の待機処理にまとめる。
	if _menu_exit_in_progress:
		if not _embedded_customize_close_pending:
			_embedded_customize_close_pending = true
			call_deferred("_wait_for_embedded_customize_open_then_close")
		return
	_embedded_customize_close_pending = false
	if _embedded_customize.has_method("_prepare_embedded_close"):
		_embedded_customize.call("_prepare_embedded_close")
	_menu_exit_in_progress = true
	_embedded_customize_open = false

	var tw := create_tween()
	tw.set_parallel(true)
	tw.set_ease(Tween.EASE_IN_OUT)
	tw.set_trans(Tween.TRANS_CUBIC)
	for target in _menu_exit_targets:
		if not target:
			continue
		var base_pos: Variant = target.get_meta("base_position", target.position)
		tw.tween_property(target, "position:x", base_pos.x, MENU_EXIT_DURATION)
		tw.tween_property(target, "modulate:a", 1.0, MENU_EXIT_DURATION * 0.9)
	tw.tween_property(_embedded_customize, "modulate:a", 0.0, MENU_EXIT_DURATION * 0.9)
	tw.chain().tween_callback(func() -> void:
		_embedded_customize.visible = false
		_embedded_customize.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_set_all_buttons_disabled(false)
		_menu_exit_in_progress = false
		_update_ui()
	)


func _wait_for_embedded_customize_open_then_close() -> void:
	while _menu_exit_in_progress:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	_embedded_customize_close_pending = false
	_on_embedded_customize_close_requested()


func _set_buttons_disabled_in(node: Node, disabled: bool) -> void:
	if node is Button:
		(node as Button).disabled = disabled
	for child in node.get_children():
		_set_buttons_disabled_in(child, disabled)

func _play_exit_and_change_scene(
	path: String,
	start_standard_round: bool = false,
	tutorial_course: String = ""
) -> void:
	if _menu_exit_in_progress:
		return
	_menu_exit_in_progress = true
	_set_all_buttons_disabled(true)
	settings_panel.visible = false
	if start_standard_round and path.ends_with("game_world.tscn"):
		await _play_start_ui_departure()
		if is_inside_tree():
			_begin_scene_change_after_helicopter(path, start_standard_round, tutorial_course)
		return
	var tw := create_tween().set_parallel(true)
	tw.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
	for target in _menu_exit_targets:
		if not target:
			continue
		var base_pos: Variant = target.get_meta("base_position", target.position)
		tw.tween_property(target, "position:x", base_pos.x + MENU_EXIT_OFFSET_X, MENU_EXIT_DURATION)
		tw.tween_property(target, "modulate:a", 0.0, MENU_EXIT_DURATION * 0.9)
	_begin_scene_change(path, start_standard_round, tutorial_course)


func _play_start_ui_departure() -> void:
	var row := menu_vbox.get_node_or_null("StepIndicator") as HBoxContainer
	var cover := Control.new()
	cover.name = "StartStepCover"
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.clip_contents = true
	add_child(cover)
	if row != null and row.get_child_count() == 3:
		var first := row.get_child(0) as Control
		var last := row.get_child(2) as Control
		var bounds := first.get_global_rect().merge(last.get_global_rect()).grow(2.0)
		cover.position = bounds.position - global_position
		cover.size = bounds.size
	else:
		cover.position = menu_vbox.position
		cover.size = Vector2(240.0, 32.0)
	var half_width := cover.size.x * 0.5
	var shutters: Array[Panel] = []
	for side: int in range(2):
		var shutter := Panel.new()
		shutter.name = "LeftShutter" if side == 0 else "RightShutter"
		shutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shutter.size = Vector2(half_width + 1.0, cover.size.y)
		shutter.position.x = -half_width - 1.0 if side == 0 else cover.size.x
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#203b56")
		style.border_color = Color("#8de2e9")
		style.set_border_width_all(2)
		style.corner_radius_top_left = 12 if side == 0 else 0
		style.corner_radius_bottom_left = 12 if side == 0 else 0
		style.corner_radius_top_right = 12 if side == 1 else 0
		style.corner_radius_bottom_right = 12 if side == 1 else 0
		style.border_width_right = 0 if side == 0 else 2
		style.border_width_left = 2 if side == 0 else 0
		shutter.add_theme_stylebox_override("panel", style)
		cover.add_child(shutter)
		shutters.append(shutter)
	var go := Label.new()
	go.name = "LetsGo"
	go.text = "LETS'GO"
	go.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	go.mouse_filter = Control.MOUSE_FILTER_IGNORE
	go.add_theme_font_size_override("font_size", 19)
	go.add_theme_color_override("font_color", Color("#fff29f"))
	cover.add_child(go)
	go.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	go.visible = false
	cover.set_meta("phase", "covering")
	var close := create_tween().set_parallel(true)
	close.tween_property(shutters[0], "position:x", 0.0, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	close.tween_property(shutters[1], "position:x", half_width, 0.14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await close.finished
	if row != null:
		row.modulate.a = 0.0
	cover.set_meta("phase", "blinking")
	go.visible = true
	var blink := create_tween()
	for pulse: int in range(2):
		blink.tween_property(go, "modulate:a", 0.15, 0.05)
		blink.tween_property(go, "modulate:a", 1.0, 0.05)
	await blink.finished
	cover.set_meta("phase", "lowering")
	var drop := create_tween().set_parallel(true)
	var travel_y := get_viewport_rect().size.y + 80.0
	for target: Control in _menu_exit_targets:
		if not is_instance_valid(target):
			continue
		drop.tween_property(target, "position:y", target.position.y + travel_y, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	drop.tween_property(cover, "position:y", cover.position.y + travel_y, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await drop.finished
	cover.queue_free()


func _begin_scene_change_after_helicopter(
	path: String,
	start_standard_round: bool,
	tutorial_course: String
) -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var departure_started := false
	_heli_departure_skip_requested = false
	if _menu_wall_preview and _menu_wall_preview.has_method("begin_game_start_departure"):
		departure_started = bool(_menu_wall_preview.call(
			"begin_game_start_departure",
			2 if game_state.num_players == 2 else 1
		))
	if departure_started:
		_set_helicopter_skip_hint_visible(true)
		var deadline_msec := Time.get_ticks_msec() + int(
			MENU_HELICOPTER_EXIT_TIMEOUT_SEC * 1000.0
		)
		var space_was_down := Input.is_physical_key_pressed(KEY_SPACE)
		while (
			is_inside_tree()
			and _menu_wall_preview
			and not _heli_departure_skip_requested
			and bool(_menu_wall_preview.call("is_game_start_departure_active"))
			and not bool(_menu_wall_preview.call("is_ready_for_scene_cover"))
			and Time.get_ticks_msec() < deadline_msec
		):
			var space_down := Input.is_physical_key_pressed(KEY_SPACE)
			if space_down and not space_was_down:
				_skip_menu_helicopter_departure()
				break
			space_was_down = space_down
			await get_tree().process_frame
		if (
			is_inside_tree()
			and _menu_wall_preview
			and not _heli_departure_skip_requested
			and bool(_menu_wall_preview.call("is_game_start_departure_active"))
			and not bool(_menu_wall_preview.call("is_ready_for_scene_cover"))
		):
			push_warning("Menu helicopter departure timed out; continuing scene transition")
			_menu_wall_preview.call("cancel_game_start_departure")
		_set_helicopter_skip_hint_visible(false)
	if is_inside_tree():
		await _begin_scene_change(path, start_standard_round, tutorial_course)


## 現在画面を完全に黒で覆ってから、同期的な問題準備を実行する。
## 重いオフライン問題処理をワイプの途中に重ねず、黒画面の裏へ隠す。
func _begin_scene_change(
	path: String,
	start_standard_round: bool = false,
	tutorial_course: String = ""
) -> void:
	await get_tree().process_frame
	var show_loading_character: bool = path.ends_with("game_world.tscn")
	var wipe_style := (
		SceneTransition.WipeStyle.DATA if path == OnlineMenu.SCENE_PATH
		else SceneTransition.WipeStyle.CIRCLE
	)
	await SceneTransition.fade_to_color_and_wait(Color.BLACK, show_loading_character, wipe_style)
	if not is_inside_tree():
		return
	if _heli_departure_skip_requested:
		_heli_departure_skip_requested = false
		if _menu_wall_preview != null and _menu_wall_preview.has_method("skip_game_start_departure"):
			_menu_wall_preview.call("skip_game_start_departure")
	if not tutorial_course.is_empty():
		game_state.start_tutorial(tutorial_course)
	elif start_standard_round:
		# The settings value goes to the state here only, so tests that set it on the
		# state directly keep theirs.
		game_state.sudden_death_enabled = GameManager.sudden_death_enabled
		game_state.start_game_under_transition()
	if path.ends_with("game_world.tscn"):
		get_tree().change_scene_to_packed(GAME_WORLD_SCENE)
	else:
		get_tree().change_scene_to_file(path)

func _set_all_buttons_disabled(disabled: bool) -> void:
	for btn: Button in _get_all_buttons(self):
		btn.disabled = disabled


func _exit_tree() -> void:
	AudioManager.set_menu_sfx_muted(self, false)
	_restore_tutorial_completion_mouse_mode()
	# カスタマイズ紹介の途中でメニューを離れたら、紹介は終わったことにしない（次にメニューへ来ても出さない）。
	if _practice_customize_guide != null and game_state != null and game_state.has_pending_solo_customize_tour():
		game_state.abort_solo_customize_tour()


func _notification(what: int) -> void:
	if what != NOTIFICATION_VISIBILITY_CHANGED or not live_viewport:
		return
	live_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE if visible else SubViewport.UPDATE_DISABLED

func _on_live_config_updated() -> void:
	if LiveConfigManager.is_active and not LiveConfigManager.announcement.is_empty():
		announcement_label.text = "%s" % LiveConfigManager.announcement
		announcement_label.visible = true
	else:
		announcement_label.visible = false

func _style_all_buttons() -> void:
	"""全ボタンにダークテーマのスタイルを動的に適用"""
	# 通常ボタンのスタイル
	var normal_style := StyleBoxFlat.new()
	normal_style.bg_color = Color(0.14, 0.16, 0.22)
	normal_style.border_color = Color(0.28, 0.32, 0.42)
	normal_style.set_border_width_all(1)
	normal_style.set_corner_radius_all(10)
	normal_style.content_margin_left = 16.0
	normal_style.content_margin_right = 16.0
	normal_style.content_margin_top = 8.0
	normal_style.content_margin_bottom = 8.0

	var hover_style := StyleBoxFlat.new()
	hover_style.bg_color = Color(0.18, 0.20, 0.28)
	hover_style.border_color = Color(0.4, 0.5, 0.7)
	hover_style.set_border_width_all(1)
	hover_style.set_corner_radius_all(10)
	hover_style.content_margin_left = 16.0
	hover_style.content_margin_right = 16.0
	hover_style.content_margin_top = 8.0
	hover_style.content_margin_bottom = 8.0

	var pressed_style := StyleBoxFlat.new()
	pressed_style.bg_color = Color(0.10, 0.12, 0.18)
	pressed_style.border_color = Color(0.35, 0.45, 0.65)
	pressed_style.set_border_width_all(1)
	pressed_style.set_corner_radius_all(10)
	pressed_style.content_margin_left = 16.0
	pressed_style.content_margin_right = 16.0
	pressed_style.content_margin_top = 8.0
	pressed_style.content_margin_bottom = 8.0

	# 全ボタンを再帰的に取得してスタイル適用
	var all_buttons := _get_all_buttons(self)
	for btn: Button in all_buttons:
		if btn is MenuMetalButton:
			continue
		# Dedicated tutorial views own all states, including their focus colors.
		# Keep the traversal itself intact: transition locking also uses it.
		if _tutorial_keyboard_intro and _tutorial_keyboard_intro.is_ancestor_of(btn):
			continue
		btn.add_theme_stylebox_override("normal", normal_style.duplicate())
		btn.add_theme_stylebox_override("hover", hover_style.duplicate())
		btn.add_theme_stylebox_override("pressed", pressed_style.duplicate())
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		btn.add_theme_color_override("font_color", Color(0.82, 0.85, 0.92))
		btn.add_theme_color_override("font_hover_color", Color(0.95, 0.97, 1.0))

	if start_button is MenuMetalButton:
		return

	# スタートボタンにアクセントカラー
	var start_normal := StyleBoxFlat.new()
	start_normal.bg_color = Color(0.15, 0.35, 0.65)
	start_normal.border_color = Color(0.3, 0.55, 0.9)
	start_normal.set_border_width_all(2)
	start_normal.set_corner_radius_all(12)
	start_normal.content_margin_left = 20.0
	start_normal.content_margin_right = 20.0
	start_normal.content_margin_top = 10.0
	start_normal.content_margin_bottom = 10.0

	var start_hover := start_normal.duplicate()
	start_hover.bg_color = Color(0.2, 0.42, 0.75)
	start_hover.border_color = Color(0.4, 0.65, 1.0)

	start_button.add_theme_stylebox_override("normal", start_normal)
	start_button.add_theme_stylebox_override("hover", start_hover)
	start_button.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	start_button.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))

func _get_all_buttons(node: Node) -> Array[Button]:
	var buttons: Array[Button] = []
	if node is Button:
		buttons.append(node)
	for child in node.get_children():
		buttons.append_array(_get_all_buttons(child))
	return buttons


func _ensure_tutorial_button() -> void:
	if _tutorial_main_btn:
		return
	_tutorial_row = HBoxContainer.new()
	_tutorial_row.name = "TutorialRow"
	_tutorial_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	# 上の ModeButtons と同じ間隔にして、オンライン対戦をエンドレスの真下にそろえる。
	_tutorial_row.add_theme_constant_override("separation", 20)
	mode_container.add_child(_tutorial_row)

	# 初回起動時と同じコース選択オーバーレイを開く
	_tutorial_main_btn = MenuMetalButtonScript.new()
	(_tutorial_main_btn as MenuMetalButton).compact = true
	_tutorial_main_btn.name = "TutorialMainBtn"
	_tutorial_main_btn.custom_minimum_size = Vector2(260, 52)
	_tutorial_main_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_tutorial_main_btn.add_theme_font_size_override("font_size", 18)
	_tutorial_main_btn.pressed.connect(_on_tutorial_pressed)
	_tutorial_row.add_child(_tutorial_main_btn)

	# オンライン対戦は設定画面を通らず、専用のオンラインメニュー画面へ直接進む。
	_online_btn = MenuMetalButtonScript.new()
	(_online_btn as MenuMetalButton).compact = true
	(_online_btn as MenuMetalButton).accent = OnlineMenuStyle.ACCENT_ONLINE
	_online_btn.name = "OnlineVersusBtn"
	_online_btn.text = "オンライン対戦"
	_online_btn.custom_minimum_size = Vector2(260, 52)
	_online_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_online_btn.add_theme_font_size_override("font_size", 18)
	_online_btn.pressed.connect(_on_online_pressed)
	_tutorial_row.add_child(_online_btn)


func _ensure_tutorial_selector() -> void:
	if _tutorial_selector:
		return
	_tutorial_selector = TutorialCourseSelectorScript.new() as Control
	_tutorial_selector.name = "TutorialCourseSelector"
	add_child(_tutorial_selector)
	_tutorial_selector.connect("course_selected", _on_tutorial_course_selected)
	_tutorial_selector.connect("dismissed", _on_tutorial_selector_dismissed)
	_tutorial_keyboard_intro = TutorialKeyboardIntroScript.new()
	_tutorial_keyboard_intro.name = "TutorialKeyboardIntro"
	add_child(_tutorial_keyboard_intro)
	# ローカル2Pの説明の3Dの机のモニターに、この背景のステージを映す。
	if live_viewport:
		_tutorial_keyboard_intro.call("set_monitor_texture", live_viewport.get_texture())
	_tutorial_keyboard_intro.connect("completed", _on_tutorial_keyboard_completed)
	_tutorial_keyboard_intro.connect("cancelled", _show_tutorial_selector)


func _show_tutorial_selector() -> void:
	if _tutorial_selector:
		_tutorial_selector.call("show_selector")


## コースを選んだだけでは「見た」扱いにしない。途中で抜けたときに初回プロンプトが
## 二度と出なくなるため、既読化はクリア時（mark_tutorial_course_completed）か
## 明示的な×（_on_tutorial_selector_dismissed）に任せる。
func _on_tutorial_course_selected(course: String) -> void:
	_start_tutorial_game(course)


func _on_tutorial_selector_dismissed() -> void:
	GameManager.dismiss_tutorial()


## 練習のコース選択と初回の案内（docs/new_tutorial/foundation_design.md 9章）。メニューの上に重ねる。
func _setup_practice_panels() -> void:
	if _practice_select != null:
		return
	_practice_select = PracticeCourseSelect.new()
	_practice_select.name = "PracticeCourseSelect"
	_practice_select.z_index = 60
	add_child(_practice_select)
	_practice_select.course_chosen.connect(_on_practice_course_chosen)
	_practice_intro = PracticeIntroPrompt.new()
	_practice_intro.name = "PracticeIntroPrompt"
	_practice_intro.z_index = 60
	add_child(_practice_intro)
	_practice_intro.accepted.connect(_on_practice_intro_accepted)


## コースを最後まで遊んで戻ってきたらコース選択を、初めての起動なら初回の案内を、メニューが出たあとに出す。
## クリアカードの［つぎの コースへ］（PracticeSession.launch_next）ならそのコースをすぐ始め、
## コースの続きがメニューの上にあるとき（PracticeSession.resume_in_menu。②の 2-6）はメニューの上のレッスンを始める。
func _open_practice_after_entrance() -> void:
	if not PracticeSession.launch_next.is_empty():
		var next_id := PracticeSession.launch_next
		PracticeSession.launch_next = ""
		PracticeSession.resume_in_menu = {}
		PracticeSession.return_to_select = false
		await _wait_scene_revealed()
		if is_inside_tree() and not _menu_exit_in_progress:
			# 初回の案内から続けているときは、次のコースもそのまま（②のクリアで［ほんばんを はじめる］を選んでおく）
			PracticeSession.launch(self, next_id, false, PracticeSession.from_first_run)
		return
	if not PracticeSession.resume_in_menu.is_empty():
		var resume: Dictionary = PracticeSession.resume_in_menu.duplicate(true)
		PracticeSession.resume_in_menu = {}
		PracticeSession.return_to_select = false
		await _wait_scene_revealed()
		if not is_inside_tree():
			return
		await get_tree().create_timer(PRACTICE_OPEN_DELAY).timeout
		if is_inside_tree() and not _menu_exit_in_progress:
			_start_practice_menu_guide(resume)
		return
	if PracticeSession.return_to_select:
		PracticeSession.return_to_select = false
		await get_tree().create_timer(PRACTICE_OPEN_DELAY).timeout
		if _can_open_practice_panel():
			_practice_select.open()
		return
	if GameManager.practice_intro_seen:
		return
	# 起動して最初のメニューは、タイトルの登場演出が終わってから
	while is_inside_tree() and _title_logo_intro != null and _title_logo_intro.is_running():
		await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().create_timer(PRACTICE_OPEN_DELAY).timeout
	# ほかの画面へ進んでいたら、今回は出さない（まだ見ていないので、次にメニューへ来たときに出す）
	if _can_open_practice_panel() and not GameManager.practice_intro_seen:
		_practice_intro.open()


## 画面の切り替え（ワイプ）が開き終わるまで待つ。
func _wait_scene_revealed() -> void:
	while is_inside_tree() and SceneTransition.is_transitioning():
		await get_tree().process_frame


## メニューの上のレッスンを始める（②の 2-6 と、⑤）。
func _start_practice_menu_guide(resume: Dictionary) -> void:
	if _practice_menu_guide != null or _practice_customize_guide != null:
		return
	var course := str(resume.get("course", ""))
	if course == PracticeCustomizeGuide.COURSE_ID:
		if _practice_select != null and _practice_select.is_open():
			_practice_select.close()
		_practice_customize_guide = PracticeCustomizeGuide.new()
		_practice_customize_guide.name = "PracticeCustomizeGuide"
		add_child(_practice_customize_guide)
		_practice_customize_guide.finished.connect(func() -> void: _practice_customize_guide = null)
		_practice_customize_guide.setup(self, resume)
		return
	if course != PracticeMenuGuide.COURSE_ID or str(resume.get("step", "")) != PracticeMenuGuide.STEP_ID:
		push_warning("MainMenu: no menu lesson for %s" % [resume])
		return
	if _practice_select != null and _practice_select.is_open():
		_practice_select.close()
	_practice_menu_guide = PracticeMenuGuide.new()
	_practice_menu_guide.name = "PracticeMenuGuide"
	add_child(_practice_menu_guide)
	_practice_menu_guide.finished.connect(func(_started: bool) -> void: _practice_menu_guide = null)
	_practice_menu_guide.setup(self, resume)


## メニューの上で遊ぶコース（⑤。PracticeCatalog の scene がメインメニュー）を、画面を移らずに始める（PracticeSession.launch から）。
func practice_start_here(course_id: String, first_run := false) -> void:
	if _menu_exit_in_progress:
		return
	_start_practice_menu_guide({"course": course_id, "step": "", "first_run": first_run})


## いま動いているメニューの上のレッスン（なければ null）
func practice_menu_guide() -> PracticeMenuGuide:
	return _practice_menu_guide


## いま動いているメニューの上のコース⑤（なければ null）
func practice_customize_guide() -> PracticeCustomizeGuide:
	return _practice_customize_guide


## 画面のコーチ（PracticeCoach）が光らせる本物の部品（docs/new_tutorial/phase5_design.md 5.2）。なければ null。
##   モード選択：&"mode_ten"（10問チャレンジ）・&"mode_endless"・&"mode_online"・&"mode_practice"（チュートリアル）
##   設定：&"subject"（教科の ◀ ▶ と文字）・&"grade"・&"difficulty"・&"players"・&"customize"・
##   &"start"（ゲーム開始）・&"back"（戻る）、右下の &"settings"（設定 / API状態）
##   設定パネル（コース⑤。docs/new_tutorial/phase8_design.md 1.2）：&"set_bgm"・&"set_sfx"・&"set_resolution"・&"set_fps"・
##   &"set_quality"・&"set_sudden"（出ていなければ null）・&"set_connection"（接続状態）・&"set_back"（戻る）
##   カスタマイズの画面の部品は、カスタマイズの画面（practice_customize）の practice_coach_target。
func practice_coach_target(id: StringName) -> Control:
	var settings_row: String = {&"set_bgm": "BgmVolBox", &"set_sfx": "VolBox", &"set_resolution": "ResolutionBox",
		&"set_fps": "MaxFpsBox", &"set_quality": "GraphicsQualityBox", &"set_sudden": "SuddenDeathBox",
		&"set_connection": "ApiBox", &"set_back": "ButtonRow/SettingsBackBtn"}.get(id, "")
	if not settings_row.is_empty():
		var row := settings_panel.get_node_or_null("VBox/" + settings_row) as Control
		if row == null and MobileUi.is_touch_ui():
			# スマホでは行を左右 2 列（VBox/TouchColumns/...）へ移している
			row = settings_panel.find_child(settings_row.get_file(), true, false) as Control
		return row
	match id:
		&"mode_ten":
			return get_node_or_null("%TenQuestionsBtn") as Control
		&"mode_endless":
			return get_node_or_null("%EndlessBtn") as Control
		&"mode_online":
			return _online_btn
		&"mode_practice":
			return _tutorial_main_btn
		&"subject":
			return get_node_or_null("%SubjectCarousel") as Control
		&"grade":
			return get_node_or_null("%GradeCarousel") as Control
		&"difficulty":
			return get_node_or_null("%DiffCarousel") as Control
		&"players":
			return players_btn
		&"customize":
			return customize_btn
		&"start":
			return start_button
		&"back":
			return get_node_or_null("%BackBtn") as Control
		&"settings":
			return settings_btn
	return null


## メニューの上のレッスンのハテナを置く 3D の背景（LiveViewport の世界）と、そのカメラ・のこぎり（操縦席）。
func practice_menu_world() -> Node:
	return live_viewport


func practice_menu_camera() -> Camera3D:
	if _menu_wall_preview != null and _menu_wall_preview.has_method("get_camera"):
		return _menu_wall_preview.call("get_camera") as Camera3D
	return live_camera


func practice_menu_saw() -> SawChaseController:
	if live_viewport == null:
		return null
	for child: Node in live_viewport.get_children():
		if child is SawChaseController:
			return child as SawChaseController
	return null


## 背景の画面の座標（LiveViewport の画素）→ メニューの画面の座標。LiveBackground は実の解像度で描いて縮めている。
func practice_menu_to_screen(point: Vector2) -> Vector2:
	return live_background.get_global_transform_with_canvas() * point


## メニューの画面の座標 → 背景の画面の座標（LiveViewport の画素）
func practice_menu_from_screen(point: Vector2) -> Vector2:
	return live_background.get_global_transform_with_canvas().affine_inverse() * point


## モード選択へ戻す（メニューの上のレッスンを設定の画面から始めるとき）。
func practice_menu_show_mode() -> void:
	if game_state.menu_step != Constants.MENU_STEP_MODE:
		_on_back_pressed()


## 設定の画面にする（『10問チャレンジ』を押したのと同じ）。
func practice_menu_show_config() -> void:
	if game_state.menu_step != Constants.MENU_STEP_CONFIG:
		_on_ten_questions_pressed()


## 『ゲーム開始』を押したのと同じ（本物の出発の演出から本番）。出発が始まったら true。
func practice_menu_start_game() -> bool:
	_on_start_pressed()
	return _menu_exit_in_progress


## カスタマイズの画面（メニューに埋め込んだもの。なければ null）と、その開け閉め（コース⑤。phase8_design.md 1.2）。
func practice_customize() -> Control:
	return _embedded_customize


func practice_customize_open() -> bool:
	return _embedded_customize_open


## 開ききって（入場の動きが終わって）押せる
func practice_customize_ready() -> bool:
	return _embedded_customize_open and not _menu_exit_in_progress


## カスタマイズを閉じきって、メニューのボタンが戻っている（閉じる動きの最中でない）
func practice_menu_idle() -> bool:
	return not _embedded_customize_open and not _menu_exit_in_progress


## 『カスタマイズ』を押したのと同じ（とばしたときに練習が開く。設定の画面にしてから呼ぶ）
func practice_open_customize() -> void:
	if not _embedded_customize_open:
		_open_embedded_customize()


## 『✓ 決定して戻る』を押したのと同じ（とばしたときに練習が閉じる）
func practice_close_customize() -> void:
	if _embedded_customize_open:
		_on_embedded_customize_close_requested()


## 設定パネル（設定 / API状態）が開いているか・開く・閉じる
func practice_settings_open() -> bool:
	return settings_panel.visible


func practice_open_settings() -> void:
	if not settings_panel.visible:
		_on_settings_btn_pressed()


func practice_close_settings() -> void:
	if settings_panel.visible:
		_on_settings_back_btn_pressed()


## スマホの「もどる」（Android の戻るジェスチャー。MobileLifecycle が Esc として流す）。
## 開いているものを 1 つ閉じ、設定の手順ならモード選択へ、トップで何も開いていなければ終了の確認を出す。
## 上に重ねる画面（チュートリアルの選択・操作紹介・カスタマイズ・練習のパネル）は自分で Esc を受ける。
## デスクトップの Esc は、トップで何も開いていないときに終了の確認を出すだけ（_handle_desktop_escape）。
func _unhandled_input(event: InputEvent) -> void:
	if not MobileMenu.is_back_event(event):
		return
	if not MobileUi.is_touch_ui():
		_handle_desktop_escape()
		return
	get_viewport().set_input_as_handled()
	if _menu_exit_in_progress or SceneTransition.is_transitioning():
		return
	if _title_logo_intro != null and _title_logo_intro.is_running():
		# ロゴの演出中の「もどる」は早送りだけ（_input で済んでいる）。終了の確認は出さない
		return
	if settings_panel.visible:
		_on_settings_back_btn_pressed()
		return
	var intro_open := _tutorial_keyboard_intro != null and _tutorial_keyboard_intro.visible
	if _tutorial_selector != null and _tutorial_selector.visible and not intro_open:
		# コース選択の × と同じ（初回の案内も「見た」にする）
		_tutorial_selector.emit_signal("dismissed")
		_tutorial_selector.call("hide_selector")
		return
	if _menu_overlay_open():
		return
	if game_state != null and game_state.menu_step == Constants.MENU_STEP_CONFIG:
		_on_back_pressed()
		return
	MobileMenu.request_quit_confirm()


## デスクトップの Esc：タイトル（モード選択）で何も開いていないときだけ「ゲームを終了しますか？」を出す。
## 設定パネル・設定の手順・上に重ねる画面・ロゴの演出中・画面の切り替え中は、これまでどおり何もしない。
## 出ているあいだの Esc（閉じる）とキーの受け止めは MobileLifecycle._input がする。
func _handle_desktop_escape() -> void:
	if _menu_exit_in_progress or SceneTransition.is_transitioning():
		return
	if _title_logo_intro != null and _title_logo_intro.is_running():
		return
	if settings_panel.visible or _menu_overlay_open():
		return
	if game_state == null or game_state.menu_step != Constants.MENU_STEP_MODE:
		return
	get_viewport().set_input_as_handled()
	MobileMenu.request_quit_confirm()


## メニューの上に何か重なっているか（そのときトップの「もどる」で終了の確認を出さない）。
func _menu_overlay_open() -> bool:
	if _embedded_customize_open or _customize_tutorial_completion_showing:
		return true
	if _practice_menu_guide != null or _practice_customize_guide != null:
		return true
	if _practice_select != null and _practice_select.is_open():
		return true
	if _practice_intro != null and _practice_intro.is_open():
		return true
	for overlay: Control in [_tutorial_selector, _tutorial_keyboard_intro]:
		if overlay != null and overlay.visible:
			return true
	return false


func _can_open_practice_panel() -> bool:
	return (
		is_inside_tree()
		and _practice_select != null
		and _practice_menu_guide == null
		and _practice_customize_guide == null
		and not _menu_exit_in_progress
		and not _embedded_customize_open
		and not settings_panel.visible
		and game_state.menu_step == Constants.MENU_STEP_MODE
		and not _practice_select.is_open()
		and not _practice_intro.is_open()
	)


func _on_practice_pressed() -> void:
	if _menu_exit_in_progress or _practice_select == null:
		return
	_practice_select.open()


func _on_practice_course_chosen(course_id: String) -> void:
	PracticeSession.launch(self, course_id)


func _on_practice_intro_accepted() -> void:
	PracticeSession.launch(self, "c1", false, true)


const GAME_SCENE := "res://scenes/game_world.tscn"

func _go_to_game(
	start_standard_round: bool = false,
	tutorial_course: String = ""
) -> void:
	if _menu_exit_in_progress:
		return
	_play_exit_and_change_scene(GAME_SCENE, start_standard_round, tutorial_course)


func _start_tutorial_game(course: String = GameManager.TUTORIAL_COURSE_SOLO) -> void:
	if _menu_exit_in_progress:
		return
	_tutorial_keyboard_intro.call("show_intro", course)


func _on_tutorial_keyboard_completed(course: String) -> void:
	# ローカル2Pの説明の3Dの机は、カメラがモニターへ寄り終えた画面を渡してくる。それを覆いにして本編へ入る。
	var cover: Texture2D = _tutorial_keyboard_intro.call("take_start_cover")
	if cover != null:
		_go_to_game_through_monitor(course, cover)
		return
	_go_to_game(false, course)


## モニターの映像だけになった画面を静止画の覆いにして、その下で本編を準備する。メニューが滑って消える動きや、
## 丸い幕・LOADING は出さない。本編が準備できたら、いつもの reveal_current() で覆いから本編へ溶け込む。
func _go_to_game_through_monitor(course: String, cover: Texture2D) -> void:
	if _menu_exit_in_progress:
		return
	_menu_exit_in_progress = true
	_set_all_buttons_disabled(true)
	settings_panel.visible = false
	SceneTransition.hold_image_texture(cover)
	# 覆いを1フレーム描いてから、重い問題の準備とシーンの切り替えをする（_begin_scene_change と同じ順）。
	await get_tree().process_frame
	if not is_inside_tree():
		return
	game_state.start_tutorial(course)
	get_tree().change_scene_to_packed(GAME_WORLD_SCENE)

func _start_first_run_tutorial() -> void:
	_show_tutorial_selector()


func _update_ui() -> void:
	if not game_state:
		return

	_hide_coop_mode_if_disabled()
	game_state.refresh_status_text()
	status_label.text = game_state.status_text
	# メニュー中はステップピルが「手順N/3」を兼ねるので重複テキストを消す
	if game_state.game_state == Constants.STATE_MENU:
		status_label.text = ""
	_update_step_indicator()
	if _tutorial_main_btn:
		_tutorial_main_btn.text = "チュートリアル"

	var step_changed := game_state.menu_step != _prev_menu_step
	if game_state.menu_step == Constants.MENU_STEP_MODE:
		mode_container.visible = true
		config_container.visible = false
		if step_changed and _entrance_done:
			_play_entrance(mode_container, false)
	elif game_state.menu_step == Constants.MENU_STEP_CONFIG:
		mode_container.visible = false
		config_container.visible = true
		if step_changed and _entrance_done:
			_play_entrance(config_container, true)

		_update_grade_carousel()
		_update_diff_carousel()
		_update_subject_carousel()
		var p_text: String
		if game_state.num_players == 1:
			p_text = "1人プレイ"
		elif game_state.mode == Constants.MODE_COOP:
			p_text = "2人協力"
		else:
			p_text = "2人プレイ"
		players_btn.text = p_text
		_update_stock_counter()

		if customize_btn:
			customize_btn.visible = true
			customize_btn.text = "カスタマイズ"

	_sync_menu_wall_preview_players()

	_prev_menu_step = game_state.menu_step

func _on_ten_questions_pressed() -> void:
	game_state.select_mode_and_continue(Constants.MODE_TEN)
	_update_ui()

func _on_endless_pressed() -> void:
	game_state.select_mode_and_continue(Constants.MODE_ENDLESS)
	_update_ui()


func _on_back_pressed() -> void:
	game_state.back_to_mode_select()
	_update_ui()

## オンライン対戦はモード選択の専用ボタンへ移したので、ここは 1人 / 2人（ローカル）だけを回す。
func _on_players_toggle_pressed() -> void:
	if not SHOW_COOP_MODE:
		if game_state.mode == Constants.MODE_COOP:
			game_state.mode = Constants.MODE_TEN
		game_state.num_players = 2 if game_state.num_players == 1 else 1
		_update_ui()
		return

	# 1人 → 2人(ローカル) → 2人協力 のサイクル
	if game_state.num_players == 1:
		game_state.num_players = 2
		if game_state.mode == Constants.MODE_COOP:
			game_state.mode = Constants.MODE_TEN
	elif game_state.mode != Constants.MODE_COOP:
		game_state.mode = Constants.MODE_COOP
	else:
		game_state.num_players = 1
		game_state.mode = Constants.MODE_TEN
	_update_ui()

func _on_customize_pressed() -> void:
	_open_embedded_customize()

func _on_tutorial_pressed() -> void:
	_show_tutorial_selector()


func _on_online_pressed() -> void:
	if _menu_exit_in_progress:
		return
	_play_exit_and_change_scene(OnlineMenu.SCENE_PATH)

func _on_prev_grade_pressed() -> void:
	_request_config_shift(&"grade", -1)

func _on_next_grade_pressed() -> void:
	_request_config_shift(&"grade", 1)

func _on_prev_diff_pressed() -> void:
	_request_config_shift(&"difficulty", -1)

func _on_next_diff_pressed() -> void:
	_request_config_shift(&"difficulty", 1)

func _on_prev_subject_pressed() -> void:
	_request_config_shift(&"subject", -1)

func _on_next_subject_pressed() -> void:
	_request_config_shift(&"subject", 1)


func _request_config_shift(row_key: StringName, direction: int) -> void:
	var commit: Callable = Callable(self, "_commit_config_shift").bind(row_key, direction)
	if config_conveyor != null:
		config_conveyor.request_shift(row_key, direction, commit)
		return
	_commit_config_shift(row_key, direction)


func _commit_config_shift(row_key: StringName, direction: int) -> void:
	match row_key:
		&"subject":
			game_state.cycle_subject(direction)
		&"grade":
			game_state.update_grade(direction)
		&"difficulty":
			game_state.cycle_difficulty(direction)
	_update_ui()

## 問題バンクだけで出題するとき（AI 生成を使えない設定）だけ、選択中の教科×学年×難易度で
## 出題できる問題数をコンベア右上に出す。
func _update_stock_counter() -> void:
	if config_conveyor == null or game_state == null:
		return
	var provider := QuizManager.provider as BufferedQuizProvider
	if provider == null or not provider.uses_bank_only():
		config_conveyor.set_stock_count(-1)
		return
	config_conveyor.set_stock_count(provider.offline_count_for(
		game_state.subject, game_state.grade, game_state.difficulty, game_state.mode))

func _update_grade_carousel() -> void:
	current_grade_label.text = "%d年生" % game_state.grade
	_style_config_value_label(current_grade_label, Color("#f3f7fa"))

func _update_diff_carousel() -> void:
	current_diff_label.text = "%s" % game_state.difficulty
	_style_config_value_label(current_diff_label, Color("#f3f7fa"))

func _update_subject_carousel() -> void:
	var colors := {
		"算数": {"icon": "算数", "color": Color(0.15, 0.40, 0.80)},
		"理科": {"icon": "理科", "color": Color(0.15, 0.70, 0.35)},
		"国語": {"icon": "国語", "color": Color(0.85, 0.25, 0.30)},
		"社会": {"icon": "社会", "color": Color(0.85, 0.60, 0.15)},
		"英語": {"icon": "英語", "color": Color(0.50, 0.28, 0.78)},
	}
	var sub := game_state.subject
	if not colors.has(sub):
		sub = "算数"
	var info: Dictionary = colors[sub]
	current_subject_label.text = info["icon"]
	_style_config_value_label(current_subject_label, (info["color"] as Color).lightened(0.34))


func _style_config_value_label(label: Label, color: Color) -> void:
	label.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 0)
	label.add_theme_constant_override("shadow_outline_size", 0)
	label.add_theme_constant_override("outline_size", 0)
	if config_conveyor != null:
		config_conveyor.refresh_value_style()



func _on_start_pressed() -> void:
	if _menu_exit_in_progress:
		return
	if config_conveyor != null and config_conveyor.is_moving():
		return

	_hide_coop_mode_if_disabled()
	if game_state.mode == Constants.MODE_COOP:
		game_state.num_players = 2
	_go_to_game(true)

func _hide_coop_mode_if_disabled() -> void:
	if SHOW_COOP_MODE or not game_state:
		return
	if game_state.mode == Constants.MODE_COOP:
		game_state.mode = Constants.MODE_TEN
		if game_state.num_players < 2:
			game_state.num_players = 2

# --- Settings ---

func _on_settings_btn_pressed() -> void:
	_show_panel_animated(settings_panel)
	_on_recheck_btn_pressed()

func _on_settings_back_btn_pressed() -> void:
	_hide_panel_animated(settings_panel)

func _on_recheck_btn_pressed() -> void:
	ApiStatusAutoload.run_connectivity_check()
	_update_api_status_text()

func _on_open_dashboard_pressed() -> void:
	# Opens the locally running Next.js dashboard in the default browser
	OS.shell_open("http://localhost:3000")

func _update_api_status_text() -> void:
	var gateway_msg: String = ApiStatusAutoload.proxy_msg
	if not ApiStatusAutoload.proxy_configured:
		gateway_msg = "PROXY_URL 未設定"
	var firebase_msg: String = ApiStatusAutoload.firebase_msg
	if not ApiStatusAutoload.firebase_configured:
		firebase_msg = "DB URL 未設定"
	_set_api_row("internet", ApiStatusAutoload.internet_ok, ApiStatusAutoload.internet_msg)
	_set_api_row("gateway", ApiStatusAutoload.proxy_status, gateway_msg)
	_set_api_row("firebase", ApiStatusAutoload.firebase_status, firebase_msg)
	if _offline_count_label:
		_offline_count_label.text = "問題バンク: %d問" % ApiStatusAutoload.offline_count
	if _recheck_btn:
		_recheck_btn.disabled = ApiStatusAutoload.checking
		_recheck_btn.text = "チェック中…" if ApiStatusAutoload.checking else "再チェック"


func _set_api_row(key: String, status: Variant, message: String) -> void:
	var row: Dictionary = _api_rows.get(key, {})
	if row.is_empty():
		return
	var color := API_DOT_CHECKING
	if status != null:
		color = API_DOT_OK if bool(status) else API_DOT_FAIL
	(row.dot as Label).add_theme_color_override("font_color", color)
	(row.msg as Label).text = message
	(row.msg as Label).add_theme_color_override("font_color", color)


## 設定パネルを「接続状態 / サウンド / 画面 / ゲーム」の区切りで並べ直す。
## 行はシーンとコードで作ったものを使い回し、ラベルの幅と文字の大きさを全部そろえる。
## VBox は中身の高さに合わせて上下へ伸ばす（固定 400px からはみ出してタイトルに重なっていた）。
func _layout_settings_panel() -> void:
	var vbox: VBoxContainer = $SettingsPanel/VBox
	vbox.anchor_top = 0.5
	vbox.anchor_bottom = 0.5
	vbox.offset_left = -SETTINGS_PANEL_WIDTH * 0.5
	vbox.offset_right = SETTINGS_PANEL_WIDTH * 0.5
	vbox.offset_top = 0.0
	vbox.offset_bottom = 0.0
	vbox.grow_vertical = Control.GROW_DIRECTION_BOTH
	vbox.add_theme_constant_override("separation", 10)

	var title := $SettingsPanel/Title as Label
	title.reparent(vbox, false)

	# 接続状態：● 名前 状態 の 3 列。右に再チェック。
	var old_label := vbox.get_node("ApiStatusLabel")
	vbox.remove_child(old_label)
	old_label.queue_free()
	var api_box := HBoxContainer.new()
	api_box.name = "ApiBox"
	api_box.add_theme_constant_override("separation", 16)
	var api_col := VBoxContainer.new()
	api_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	api_col.add_theme_constant_override("separation", 4)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	for entry: Array in [["internet", "インターネット"], ["gateway", "AIゲートウェイ"], ["firebase", "Firebase"]]:
		var dot := _settings_label("●")
		var name_label := _settings_label(entry[1])
		name_label.custom_minimum_size.x = 150.0
		var msg := _settings_label("未チェック")
		grid.add_child(dot)
		grid.add_child(name_label)
		grid.add_child(msg)
		_api_rows[entry[0]] = {"dot": dot, "msg": msg}
	api_col.add_child(grid)
	_offline_count_label = _settings_label("")
	_offline_count_label.add_theme_font_size_override("font_size", MobileUi.font(15))
	_offline_count_label.add_theme_color_override("font_color", SETTINGS_MUTED_COLOR)
	api_col.add_child(_offline_count_label)
	api_box.add_child(api_col)
	_recheck_btn = vbox.get_node("RecheckBtn") as Button
	_recheck_btn.reparent(api_box, false)
	_recheck_btn.custom_minimum_size = Vector2(150.0, 45.0)
	_recheck_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vbox.add_child(api_box)

	# 下のボタンは横に並べる
	var button_row := HBoxContainer.new()
	button_row.name = "ButtonRow"
	button_row.add_theme_constant_override("separation", 16)
	for btn_name: String in ["OpenDashboardBtn", "SettingsBackBtn"]:
		var btn := vbox.get_node(btn_name) as Button
		btn.reparent(button_row, false)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var dashboard_btn := button_row.get_node("OpenDashboardBtn") as Button
	dashboard_btn.text = "管理ダッシュボードを開く"
	# 開発 PC の localhost のダッシュボードなので、エディタから動かしたときだけ出す（書き出した製品版では出さない）
	dashboard_btn.visible = OS.has_feature("editor")
	vbox.add_child(button_row)

	var order: Array[Control] = [title, _settings_section("接続状態"), api_box,
		_settings_section("サウンド"), vbox.get_node("BgmVolBox"), vbox.get_node("VolBox"),
		_settings_section("画面"), vbox.get_node("ResolutionBox"), vbox.get_node("MaxFpsBox"),
		vbox.get_node("GraphicsQualityBox")]
	var sudden_row := vbox.get_node_or_null("SuddenDeathBox") as Control
	if sudden_row:
		order.append_array([_settings_section("ゲーム"), sudden_row])
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 12.0
	order.append_array([spacer, button_row])
	for i: int in range(order.size()):
		if order[i].get_parent() == null:
			vbox.add_child(order[i])
		vbox.move_child(order[i], i)

	for row_name: String in ["BgmVolBox", "VolBox", "ResolutionBox", "MaxFpsBox", "GraphicsQualityBox", "SuddenDeathBox"]:
		var row := vbox.get_node_or_null(row_name) as HBoxContainer
		if row:
			_style_settings_row(row)
	if MobileUi.is_touch_ui():
		_apply_touch_settings_layout(vbox, order)
	_update_api_status_text()


## スマホ：PC 用の行（解像度・フルスクリーン、開発 PC の管理ダッシュボード）を隠し、「操作」の行
## （しんどう・ボタンの大きさ）を足して、左右 2 列に並べる（指の大きさの行でも 720 の高さに収める）。
## order は _layout_settings_panel の並び：[見出し, 接続状態, ApiBox, サウンド, BGM, 効果音, 画面, 解像度, FPS, 画質,
## (ゲーム, サドンデス), すき間, ボタンの行]。
func _apply_touch_settings_layout(vbox: VBoxContainer, order: Array[Control]) -> void:
	var resolution_row := vbox.get_node_or_null("ResolutionBox") as Control
	if resolution_row:
		resolution_row.visible = false
	var button_row := order[order.size() - 1]
	var dashboard := button_row.get_node_or_null("OpenDashboardBtn") as Control
	if dashboard:
		dashboard.visible = false
	var haptics_row := _touch_option_row("HapticsBox", "しんどう（バイブ）", "HapticsOption")
	MobileMenu.setup_haptics_option(haptics_row.get_node("HapticsOption") as OptionButton)
	var scale_row := _touch_option_row("TouchScaleBox", "ボタンの大きさ", "TouchScaleOption")
	MobileMenu.setup_touch_scale_option(scale_row.get_node("TouchScaleOption") as OptionButton)

	var columns := HBoxContainer.new()
	columns.name = "TouchColumns"
	columns.add_theme_constant_override("separation", 40)
	var left := VBoxContainer.new()
	var right := VBoxContainer.new()
	for column: VBoxContainer in [left, right]:
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override("separation", 10)
		columns.add_child(column)
	# 左：接続状態・サウンド（・ゲーム）、右：画面・操作
	var left_items: Array[Control] = [order[1], order[2], order[3], order[4], order[5]]
	var right_items: Array[Control] = [order[6], order[7], order[8], order[9]]
	if order.size() > 12:
		left_items.append_array([order[10], order[11]])
	right_items.append_array([_settings_section("操作"), haptics_row, scale_row])
	for item: Control in left_items:
		_move_to_column(item, left)
	for item: Control in right_items:
		_move_to_column(item, right)
	vbox.add_child(columns)
	vbox.move_child(columns, 1)
	vbox.offset_left = -TOUCH_SETTINGS_PANEL_WIDTH * 0.5
	vbox.offset_right = TOUCH_SETTINGS_PANEL_WIDTH * 0.5
	for row: HBoxContainer in [haptics_row, scale_row]:
		_style_settings_row(row)
	for column: VBoxContainer in [left, right]:
		for item: Node in column.get_children():
			var label := item.get_node_or_null("Label") as Label
			if label:
				label.custom_minimum_size.x = TOUCH_SETTINGS_LABEL_WIDTH
	MobileMenu.grow_touch_targets(settings_panel)


func _touch_option_row(row_name: String, title: String, option_name: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = row_name
	var label := Label.new()
	label.name = "Label"
	label.text = title
	row.add_child(label)
	var option := OptionButton.new()
	MenuMetalButton.adopt(option)
	option.name = option_name
	row.add_child(option)
	return row


func _move_to_column(item: Control, column: VBoxContainer) -> void:
	if item.get_parent() != null:
		item.get_parent().remove_child(item)
	column.add_child(item)


func _settings_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", MobileUi.font(SETTINGS_FONT_SIZE))
	return label


## 区切りの見出し（金色の小さな文字と下線）
func _settings_section(text: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var label := _settings_label(text)
	label.add_theme_font_size_override("font_size", MobileUi.font(15))
	label.add_theme_color_override("font_color", SETTINGS_SECTION_COLOR)
	box.add_child(label)
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1.0
	line.color = Color(SETTINGS_SECTION_COLOR, 0.35)
	box.add_child(line)
	return box


## 行（ラベル + 操作）の見た目をそろえる。スライダーには右に % を出す。
func _style_settings_row(row: HBoxContainer) -> void:
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_theme_constant_override("separation", 12)
	var label := row.get_node_or_null("Label") as Label
	if label:
		label.text = label.text.trim_suffix(":")
		label.custom_minimum_size.x = SETTINGS_LABEL_WIDTH
		label.add_theme_font_size_override("font_size", MobileUi.font(SETTINGS_FONT_SIZE))
	for child: Node in row.get_children():
		if child == label or not (child is Control):
			continue
		var control := child as Control
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		control.custom_minimum_size.x = 0.0
		control.add_theme_font_size_override("font_size", MobileUi.font(SETTINGS_FONT_SIZE))
		if control is HSlider:
			var slider := control as HSlider
			var value_label := _settings_label("")
			value_label.name = "ValueLabel"
			value_label.custom_minimum_size.x = 60.0
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(value_label)
			var show_value := func(value: float) -> void:
				value_label.text = "%d%%" % roundi(value * 100.0)
			show_value.call(slider.value)
			slider.value_changed.connect(show_value)


func _on_vol_slider_changed(value: float) -> void:
	game_state.set_sfx_volume(value)

func _on_bgm_vol_slider_changed(value: float) -> void:
	game_state.set_bgm_volume(value)

func _setup_audio_settings() -> void:
	game_state.sfx_volume = AudioManager.sfx_volume
	game_state.bgm_volume = AudioManager.bgm_volume
	# ポーズ画面と BGM のスライダーと同じ 0.05 刻み。シーンの 0.1 刻みのままだと、メニューを開くたびに
	# ポーズ画面で選んだ 5% や 35% が丸められ、その値で保存されてしまう。表示の反映では保存しない。
	vol_slider.step = 0.05
	vol_slider.set_value_no_signal(AudioManager.sfx_volume)

	var sfx_row := $SettingsPanel/VBox/VolBox as HBoxContainer
	var sfx_label := sfx_row.get_node_or_null("Label") as Label
	if sfx_label:
		sfx_label.text = "効果音量:"

	var settings_vbox := $SettingsPanel/VBox as VBoxContainer
	var existing_slider := settings_vbox.get_node_or_null("BgmVolBox/BgmVolSlider") as HSlider
	if existing_slider:
		bgm_vol_slider = existing_slider
		bgm_vol_slider.value = AudioManager.bgm_volume
		return

	var bgm_row := HBoxContainer.new()
	bgm_row.name = "BgmVolBox"
	bgm_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var bgm_label := Label.new()
	bgm_label.name = "Label"
	bgm_label.text = "BGM音量:"
	bgm_row.add_child(bgm_label)
	bgm_vol_slider = HSlider.new()
	bgm_vol_slider.name = "BgmVolSlider"
	bgm_vol_slider.custom_minimum_size = Vector2(250.0, 0.0)
	bgm_vol_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bgm_vol_slider.max_value = 1.0
	bgm_vol_slider.step = 0.05
	bgm_vol_slider.value = AudioManager.bgm_volume
	bgm_vol_slider.value_changed.connect(_on_bgm_vol_slider_changed)
	bgm_row.add_child(bgm_vol_slider)
	settings_vbox.add_child(bgm_row)
	settings_vbox.move_child(bgm_row, sfx_row.get_index())

# _on_speed_slider_changed は廃止（壁速度は難易度から自動決定）


func _setup_graphics_quality_option() -> void:
	var settings_vbox: VBoxContainer = $SettingsPanel/VBox
	var resolution_row: HBoxContainer = $SettingsPanel/VBox/ResolutionBox
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "GraphicsQualityBox"
	row.add_theme_constant_override("separation", 12)
	var label: Label = Label.new()
	label.name = "Label"
	label.text = "画質"
	label.custom_minimum_size = Vector2(120.0, 0.0)
	label.add_theme_font_size_override("font_size", 18)
	var option: OptionButton = OptionButton.new()
	MenuMetalButton.adopt(option)
	option.name = "GraphicsQualityOption"
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.add_theme_font_size_override("font_size", 18)
	# 軽量 / 標準 / 高画質 / 最高画質（項目番号 = GraphicsQuality.rank）。
	# スマホの最高画質は高画質と同じ扱いになるので出さない（最後の項目なので番号はずれない）
	for index: int in range(GraphicsQuality.VALID_QUALITIES.size()):
		if MobileMenu.hide_ultra_quality() and GraphicsQuality.VALID_QUALITIES[index] == GraphicsQuality.ULTRA:
			continue
		option.add_item(GraphicsQuality.display_name(GraphicsQuality.VALID_QUALITIES[index]), index)
	option.select(mini(GraphicsQuality.rank(GameManager.graphics_quality), option.item_count - 1))
	option.item_selected.connect(_on_graphics_quality_selected)
	row.add_child(label)
	row.add_child(option)
	settings_vbox.add_child(row)
	settings_vbox.move_child(row, resolution_row.get_index() + 1)
	graphics_quality_option = option
	# サドンデスは廃止中なので行を出さない（保存した選択はそのまま残す）
	if QuizGameState.sudden_death_available:
		_setup_sudden_death_option(row)


## 「FPS上限」（既定 60）。解像度の行のすぐ下、画質の行と同じ見た目で置く。
func _setup_max_fps_option() -> void:
	var settings_vbox: VBoxContainer = $SettingsPanel/VBox
	var resolution_row: HBoxContainer = $SettingsPanel/VBox/ResolutionBox
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "MaxFpsBox"
	row.add_theme_constant_override("separation", 12)
	var label: Label = Label.new()
	label.name = "Label"
	label.text = "FPS上限"
	label.custom_minimum_size = Vector2(120.0, 0.0)
	label.add_theme_font_size_override("font_size", 18)
	var option: OptionButton = OptionButton.new()
	MenuMetalButton.adopt(option)
	option.name = "MaxFpsOption"
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.add_theme_font_size_override("font_size", 18)
	# スマホは 30 / 60 / 120（GameManager.available_max_fps_choices）
	for fps: int in MobileMenu.max_fps_choices():
		option.add_item("制限なし" if fps == 0 else "%d FPS" % fps, fps)
	MobileMenu.select_fps_item(option, GameManager.max_fps)
	option.item_selected.connect(_on_max_fps_selected)
	row.add_child(label)
	row.add_child(option)
	settings_vbox.add_child(row)
	settings_vbox.move_child(row, resolution_row.get_index() + 1)
	max_fps_option = option


func _on_max_fps_selected(index: int) -> void:
	GameManager.set_max_fps(max_fps_option.get_item_id(index))


## ローカル2P「10問」の引き分けをサドンデスで決着させるか（既定オフ）。
## 画質の行のすぐ下に、同じ見た目の行で置く。
func _setup_sudden_death_option(after_row: Control) -> void:
	var settings_vbox: VBoxContainer = $SettingsPanel/VBox
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "SuddenDeathBox"
	row.add_theme_constant_override("separation", 12)
	var label: Label = Label.new()
	label.name = "Label"
	label.text = "サドンデス（2P 10問の引き分け）"
	label.custom_minimum_size = Vector2(120.0, 0.0)
	label.add_theme_font_size_override("font_size", 18)
	var option: OptionButton = OptionButton.new()
	MenuMetalButton.adopt(option)
	option.name = "SuddenDeathOption"
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.add_theme_font_size_override("font_size", 18)
	option.add_item("オン", SUDDEN_DEATH_ON)
	option.add_item("オフ", SUDDEN_DEATH_OFF)
	option.select(option.get_item_index(SUDDEN_DEATH_ON if GameManager.sudden_death_enabled else SUDDEN_DEATH_OFF))
	option.item_selected.connect(_on_sudden_death_selected)
	row.add_child(label)
	row.add_child(option)
	settings_vbox.add_child(row)
	settings_vbox.move_child(row, after_row.get_index() + 1)
	sudden_death_option = option


func _on_sudden_death_selected(index: int) -> void:
	GameManager.set_sudden_death_enabled(sudden_death_option.get_item_id(index) == SUDDEN_DEATH_ON)


func _on_graphics_quality_selected(index: int) -> void:
	var quality: String = GraphicsQuality.BALANCED
	if index >= 0 and index < GraphicsQuality.VALID_QUALITIES.size():
		quality = GraphicsQuality.VALID_QUALITIES[index]
	# 見た目は _on_graphics_quality_changed が当てる（GameManager.graphics_quality_changed）。
	GameManager.set_graphics_quality(quality)


## 画質が変わったとき：設定での選択と、重い PC で自動で下げたとき（PerformanceGovernor）。
func _on_graphics_quality_changed(quality: String) -> void:
	GraphicsQuality.apply_text_viewport(live_viewport, quality, true)
	if _menu_wall_preview and _menu_wall_preview.has_method("apply_graphics_quality"):
		_menu_wall_preview.call("apply_graphics_quality")
	if graphics_quality_option != null:
		var item := graphics_quality_option.get_item_index(GraphicsQuality.rank(quality))
		if item >= 0 and graphics_quality_option.selected != item:
			graphics_quality_option.select(item)


func _on_resolution_selected(index: int) -> void:
	if index == 4:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		match index:
			0:
				DisplayServer.window_set_size(Vector2i(1280, 720))
			1:
				DisplayServer.window_set_size(Vector2i(1920, 1080))
			2:
				DisplayServer.window_set_size(Vector2i(2560, 1440))
			3:
				DisplayServer.window_set_size(Vector2i(3840, 2160))

		# タスクバーを除いた所にタイトルバーごと収める（収まらなければ最大化）
		GameManager.place_window_on_screen()



func _show_panel_animated(panel: Control, duration: float = 0.3) -> void:
	panel.visible = true
	panel.modulate.a = 1.0
	panel.scale = Vector2.ONE

func _hide_panel_animated(panel: Control, duration: float = 0.25) -> void:
	panel.visible = false

# --- 入場 / ステップ切替アニメーション ---

func _play_initial_entrance() -> void:
	## メニュー表示時に全体を左からスライド＋段階的フェードインさせる
	_entrance_done = true
	_play_entrance($VBoxContainer, true)

func _play_entrance(container: Control, from_left: bool = true, skip: Array = []) -> void:
	## container の表示中の子要素を、方向付きスライド＋段階フェードで順番に出現させる（skip の子は動かさない）
	if not container or not is_inside_tree():
		return
	# コンテナのレイアウト確定を待ってから各子の定位置を取得する
	await get_tree().process_frame
	if not is_instance_valid(container):
		return
	var dir := -1.0 if from_left else 1.0
	var idx := 0
	for child in container.get_children():
		if not (child is Control):
			continue
		var ci := child as Control
		if not ci.visible or skip.has(ci):
			continue
		var target_x: float = ci.position.x
		ci.modulate.a = 0.0
		ci.position.x = target_x + dir * ANIM_SLIDE_OFFSET
		var delay: float = idx * ANIM_STAGGER
		var tw := create_tween()
		tw.set_parallel(true)
		tw.set_ease(Tween.EASE_OUT)
		tw.set_trans(Tween.TRANS_CUBIC)
		tw.tween_property(ci, "modulate:a", 1.0, ANIM_FADE_DURATION).set_delay(delay)
		tw.tween_property(ci, "position:x", target_x, ANIM_FADE_DURATION).set_delay(delay)
		idx += 1
