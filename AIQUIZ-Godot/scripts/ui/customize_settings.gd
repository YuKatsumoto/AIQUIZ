extends Control
signal request_close

enum Section {
	WALL_SPEED,
	SKIN,
	EMOTE,
}

const WALL_SCENE: PackedScene = preload("res://scenes/quiz_wall.tscn")
const CONVEYOR_FLOOR_SHADER: Shader = preload("res://shaders/conveyor_belt_floor.gdshader")
const StageMaterialsScript = preload("res://scripts/world/stage_materials.gd")
const PLAYER_CONTROLLER_SCRIPT: Script = preload("res://scripts/world/player_controller.gd")
const CustomizePreviewCameraSettingsScript = preload(
	"res://scripts/ui/customize_preview_camera_settings.gd"
)
const EmoteDancer2DScript = preload("res://scripts/ui/emote_dancer_2d.gd")
const ThinkingGaugeSliderScript: Script = preload("res://scripts/ui/thinking_gauge_slider.gd")
const ToonPresets = preload("res://scripts/cosmetics/character_toon_presets.gd")
const MobileUi = preload("res://scripts/core/mobile_ui.gd")
const MobileMenu = preload("res://scripts/ui/mobile/mobile_menu.gd")
const PreviewTouchGestures = preload("res://scripts/ui/mobile/preview_touch_gestures.gd")
## スマホ：エモートの一覧は 4 列（行を減らして 720 の高さに近づける）、そのぶんパネルを広げる。
const TOUCH_EMOTE_GRID_COLUMNS := 4
const TOUCH_SETTINGS_PANEL_EMOTE_WIDTH: float = 780.0
## スマホ：1 本指ドラッグの回転の速さ（度 / 論理 px。右ドラッグの 0.3 と同じ手ざわり）。
const TOUCH_ORBIT_DEG_PER_PX: float = 0.3
const WALL_SPACING := 30.0
## 左レーンP1（壁速度プレビューと同じオフセット）／右レーンP2は対称配置
const PREVIEW_PLAYER_P1_X: float = -3.5
const PREVIEW_PLAYER_P2_X: float = 3.5
## スキンプレビュー：大きな鶏スキンまで全体が収まるよう、runner の反対側（-Z）から引いて正面を見る
const SKIN_PREVIEW_CAM_DIST_Z: float = 4.8
const SKIN_PREVIEW_CAM_Y: float = 1.3
const SKIN_PREVIEW_CAM_LOOK_Y: float = 0.68
## 右上UIパネルとの重なりを避ける: look_at のまま画面内フレームだけ左寄せ（レンズシフト）
const SKIN_PREVIEW_CAM_H_OFFSET: float = 0.30
## エモートタブ: look_at のまま画面内フレームだけ左寄せ（レンズシフト、大きいほどキャラが左）
const EMOTE_PREVIEW_CAM_H_OFFSET: float = 1.25
const SKIN_PREVIEW_FOV: float = 34.0
## スキンタブで乗り物（ママチャリ）に乗っているときのカメラ：向き（度。180 = 真後ろ）・見下ろし・距離・注視点の高さ。
const SKIN_RIDE_CAM_YAW: float = 128.0
const SKIN_RIDE_CAM_PITCH: float = 12.0
const SKIN_RIDE_CAM_DISTANCE: float = 6.5
const SKIN_RIDE_CAM_LOOK_Y: float = 0.15
const SKIN_RIDE_CAM_TARGET_SHIFT := Vector3(-0.55, 0.0, -0.8)
## true で縦方向(ピッチ)ドラッグとホイールズームも有効化。false なら横回転のみ(既定)。
const SKIN_PREVIEW_ALLOW_VERTICAL_ORBIT: bool = true
## 通常時のプレビューカメラ追従（エモート操作の反応）
const CAM_PREVIEW_SMOOTH_RATE: float = 9.0
## タブ切替直後のみ。大きいほど素早く目的姿勢へ収束（通常 CAM_PREVIEW_SMOOTH_RATE より低めで差を残す）
const CAM_TAB_TRANSITION_SMOOTH_RATE: float = 4.6
const PREVIEW_DOOR_HALF_DEPTH_Z: float = 0.30
const PREVIEW_BLUE_DOOR_INDEX: int = 0
const PREVIEW_RED_DOOR_INDEX: int = 1
const AUTO_WALL_SPEED: float = GameTuning.WALL_SPEED_AUTO_DEFAULT
## 壁速度のモードの色（ラベル・数字・ボタン。自動のバーとつまみは thinking_gauge_slider.gd）。
const WALL_AUTO_COLOR := Color(0.4, 0.75, 1.0)
const WALL_MANUAL_COLOR := Color(1.0, 0.7, 0.3)
const WALL_RESET_TEXT_AUTO := "自動で調整中"
const WALL_RESET_TEXT_MANUAL := "自動モードに戻す"
## エモートタブ時にベルト表示速度が 0 に近づく時間感（小さいほど早く減速）
const BELT_VISUAL_RAMP_TAU_SEC: float = 1.25
## game_world の「次の問題を準備中」壁合体プレビューに合わせたパラメータ
const PREVIEW_MERGE_SLIDE_START_X: float = 150.0
const PREVIEW_MERGE_INTERVAL_SEC: float = 0.15
const PREVIEW_MERGE_SLIDE_DURATION: float = 0.125
const PREVIEW_MERGE_FLASH_DURATION: float = 0.175
const PREVIEW_DEBRIS_LIFETIME_SEC: float = 5.0
## プレビュー破片：カメラに近づいたら縮小し、十分小さくなったら削除（wall_speed_settings と同系）
const PREVIEW_DEBRIS_FADE_START_DIST: float = 7.5
const PREVIEW_DEBRIS_KILL_DIST: float = 2.0
const PREVIEW_DEBRIS_SCALE_FLOOR: float = 0.02
const PREVIEW_DEBRIS_Y_KILL: float = -14.0

const FLOOR_HALF_WIDTH: float = 12.0
const FLOOR_TOP_Y: float = -1.2
## エモートカメラ（emote_select と同じオービット）、床より下にレンズが入らないよう Y をクランプ
const EMOTE_CAM_MIN_WORLD_Y: float = FLOOR_TOP_Y + 0.72
## エモートタブ初期オービット距離（大きいほど引いた画角）
const EMOTE_CAM_DEFAULT_DISTANCE: float = 5.2
const FLOOR_RAIL_HEIGHT: float = 0.26
const FLOOR_RAIL_WIDTH: float = 0.16
const FLOOR_RAIL_INSET: float = 0.06
const CONVEYOR_BELT_BASE_COLOR := Color(0.40, 0.41, 0.42, 1.0)
const CONVEYOR_BELT_STRIPE_COLOR := Color(0.34, 0.345, 0.35, 1.0)
const CONVEYOR_BELT_SIDE_COLOR := Color(0.33, 0.34, 0.35, 1.0)
const CONVEYOR_ROLLER_RADIUS: float = 0.48
const CONVEYOR_ROLLER_LENGTH: float = 23.4
const CONVEYOR_RETURN_BELT_THICKNESS: float = 0.10
const CONVEYOR_SIDE_FRAME_WIDTH: float = 0.24
const CONVEYOR_SIDE_FRAME_HEIGHT: float = 1.05
## スキンタブ：帽子切替（頭ローカル X）。画面外まで離し、入り／出りで重ならない
const HAT_SLIDE_OFFSCREEN_X: float = 2.85
const HAT_SLIDE_DURATION: float = 0.24
const HAT_SLIDE_ENTER_EASE_POW: float = 2.25
const HAT_SLIDE_EXIT_EASE_POW: float = 0.72
const HAT_SLIDE_ENTER_DELAY_FRAC: float = 0.12
const HAT_SLIDE_INCOMING_Z: float = 0.035
## 帽子メッシュ幅の余白（マウント原点から画面端までの距離に加算）
const HAT_SLIDE_MESH_MARGIN: float = 0.50
## ビューポート端を越えてからさらに押し出す距離（完全に画面外へ消す）
const HAT_SLIDE_EXIT_OVERSHOOT: float = 0.35
const HAT_SLIDE_SCREEN_EDGE_X_FRAC: float = 0.985
const HAT_SLIDE_SCREEN_PAD_PX: float = 10.0

var _sub_viewport: SubViewport
var _preview_camera: Camera3D
var _preview_world_env: WorldEnvironment
var _skin_front_spot: SpotLight3D
var _preview_floor_material: ShaderMaterial
var _conveyor_roller_front_material: ShaderMaterial
var _conveyor_return_material: ShaderMaterial
var _preview_weather_cycle: WeatherCycle
var _preview_walls: Array[Node3D] = []
var _merge_left_sils: Array[MeshInstance3D] = []
var _merge_right_sils: Array[MeshInstance3D] = []
var _merge_anims: Array[Dictionary] = []
var _merge_started: Array[bool] = []
var _merge_timer: float = 0.0
var _preview_scroll_z: float = 0.0

var _preview_player: Node3D
var _preview_gs: QuizGameState
## プレビューのキャラに読み込んだ踊り（[P1 の枠, P2 の枠]）。枠が変わったら壁速度タブで読み直す。
var _preview_rig_slots: Array = []
var _preview_speed: float = AUTO_WALL_SPEED
## プレビュー上のコンベア／壁の実際の移動速度（エモートタブではゆっくり 0 に落とす）
var _belt_visual_speed: float = AUTO_WALL_SPEED
var _active_section: Section = Section.WALL_SPEED
var _editing_player: int = 1

var _emote_preview_holder: Node3D
## P1／P2 レーンごとの FBX＋ブロック人形プレビュー
var _emote_lane_previews: Array[Dictionary] = []
var _emote_preview_time: float = 0.0

const SLOT_KEYS_P1 := ["1", "2", "3"]
const SLOT_KEYS_P2 := ["8", "9", "0"]
const SETTINGS_PANEL_DEFAULT_WIDTH: float = 520.0
const SETTINGS_PANEL_EMOTE_WIDTH: float = 620.0

var _section_buttons: Dictionary = {}
var _settings_panel: PanelContainer
var _section_title: Label
var _wall_panel: VBoxContainer
var _skin_panel: VBoxContainer
var _emote_panel: VBoxContainer
var _back_button: Button
var _back_separator: HSeparator
var _body_scroll: ScrollContainer

var _mode_label: Label
var _speed_value_label: Label
var _speed_slider: HSlider
var _wall_reset_button: Button
## 自動モードのあいだ、ボタンの文字の左で回るしるし。
var _wall_auto_spinner: AutoModeSpinner
## いま表示している壁速度のモード（-1 = まだ出していない、0 = 手動、1 = 自動）。切り替わった瞬間だけ弾ませる。
var _wall_mode_shown: int = -1
var _wall_mode_pop_tween: Tween

var _skin_player_label: Label
var _skin_player_btn_p1: Button
var _skin_player_btn_p2: Button
var _hat_name_label: Label
var _hat_prev_button: Button
var _hat_next_button: Button
## シークレットの乗り物（ママチャリ）。解放前は「？？？」で、押すと解放の条件が出る。
var _secret_ride_button: Button
var _secret_hint_label: Label
var _secret_hint_shown: bool = false
var _hat_slide_active: bool = false
var _hat_slide_t: float = 0.0
var _hat_slide_dir: int = 0
var _hat_slide_player_id: int = 1
var _hat_slide_target_id: int = 0
var _hat_slide_old: Node3D = null
var _hat_slide_new: Node3D = null
var _hat_slide_offscreen_dist: float = HAT_SLIDE_OFFSCREEN_X

var _emote_player_btn_p1: Button
var _emote_player_btn_p2: Button
var _emote_dancer: EmoteDancer2D
var _emote_browse_desc_label: Label
var _emote_slot_btns: Array[Button] = []
var _active_assign_slot_idx: int = 0
var _emote_grid: GridContainer
var _selected_grid_btn: Button = null
var _grid_card_by_id: Dictionary = {}
var _emote_grid_btns: Array[Button] = []
var _browsing_emote_id: int = 0

var _preview_svc: SubViewportContainer
## 左プレビュー上でエモート操作を取る（全面 UI の背後にある SubViewport には届かないため）
var _preview_input_catcher: Control
## エモートタブ用オービット（emote_select.gd と同じ操作・係数）
var _emote_cam_yaw: float = 0.0
var _emote_cam_pitch: float = -8.0
var _emote_cam_distance: float = EMOTE_CAM_DEFAULT_DISTANCE
## レーン原点＋中ドラッグオフセット。実際の注視点はルートモーション分を足す
var _emote_cam_target: Vector3 = Vector3(PREVIEW_PLAYER_P1_X, 0.2, 0.0)
var _emote_cam_dragging: bool = false
var _emote_cam_panning: bool = false
## スキンタブ用オービット（右ドラッグで回転、ホイールでズーム。パンは無し）
var _skin_cam_yaw: float = 0.0
var _skin_cam_pitch: float = 0.0
var _skin_cam_distance: float = 2.8
var _skin_cam_target: Vector3 = Vector3(PREVIEW_PLAYER_P1_X, SKIN_PREVIEW_CAM_LOOK_Y, 0.0)
var _skin_cam_dragging: bool = false
## タブ切替直後は CAM_TAB_TRANSITION_SMOOTH_RATE で寄せ、収束したら通常レートに戻す
var _preview_cam_tab_transition_active: bool = false
var _back_to_menu_in_progress: bool = false
var embedded_mode: bool = false
## スマホ：プレビューの 1 本指の回転と 2 本指のピンチ。
var _gestures := PreviewTouchGestures.new()
## スマホ：壁速度タブでエモートを試すボタン（キーの 1・2・3 / Space の代わり）。
var _touch_emote_row: HBoxContainer = null
## 埋め込み時に共有する MenuWallBackgroundPreview（メニュー背景の単一ワールド）
var _menu_preview: MenuWallBackgroundPreview = null
## 埋め込み時にカスタマイズ専用キャラ等を載せる共有ビューポート内のルート
var _cust_world_root: Node3D = null
## 埋め込みオーバーレイが開いている間だけ 3D を駆動する
var _is_open: bool = false
var _wall_speed_cam_settings: Dictionary = {}

func _ready() -> void:
	var game_state := QuizManager.game_state
	if game_state.tuning.wall_speed_override > 0.0:
		_preview_speed = clampf(
			game_state.tuning.wall_speed_override,
			GameTuning.WALL_SPEED_SLIDER_MIN,
			GameTuning.WALL_SPEED_SLIDER_MAX
		)
		game_state.tuning.wall_speed_override = _preview_speed
	_belt_visual_speed = _preview_speed

	_build_ui()
	_browsing_emote_id = game_state.p1_emote_slots[0] if game_state.p1_emote_slots.size() > 0 else EmoteData.EMOTE_NONE
	_refresh_all_labels()
	if embedded_mode:
		# 3D は setup_embedded() で共有ワールドに構築。セクションは開いたときに設定する
		return
	_build_3d_preview()
	_set_section(Section.WALL_SPEED)
	if not _apply_transition_start_camera_pose():
		_snap_preview_camera_to_current_section()
	SceneTransition.reveal_current()


func _apply_transition_start_camera_pose() -> bool:
	if not _preview_camera:
		return false
	var pose: Dictionary = SceneTransition.consume_start_camera_pose()
	if pose.is_empty():
		return false
	var eye_v: Variant = pose.get("eye", null)
	var look_v: Variant = pose.get("look", null)
	if not (eye_v is Vector3) or not (look_v is Vector3):
		return false
	var eye: Vector3 = eye_v
	var look: Vector3 = look_v
	if eye.distance_to(look) < 0.05:
		return false
	_preview_camera.position = eye
	_preview_camera.quaternion = _camera_quat_look_at(eye, look)
	_preview_camera.fov = 66.0
	_preview_camera.h_offset = 0.0
	_preview_camera.v_offset = 0.0
	_preview_cam_tab_transition_active = true
	return true

func _process(dt: float) -> void:
	if embedded_mode and not _is_open:
		return
	_update_wall_auto_beat()
	var belt_target := 0.0 if _active_section == Section.EMOTE else _preview_speed
	var alpha := 1.0 - exp(-dt / BELT_VISUAL_RAMP_TAU_SEC)
	_belt_visual_speed = lerpf(_belt_visual_speed, belt_target, alpha)
	if absf(_belt_visual_speed - belt_target) < 0.003:
		_belt_visual_speed = belt_target

	var move_dist := _belt_visual_speed * dt
	_preview_scroll_z += move_dist

	if _preview_floor_material:
		_preview_floor_material.set_shader_parameter("scroll_z", _preview_scroll_z)
	if _conveyor_roller_front_material:
		_conveyor_roller_front_material.set_shader_parameter("scroll_z", _preview_scroll_z)
	if _conveyor_return_material:
		_conveyor_return_material.set_shader_parameter("scroll_z", _preview_scroll_z)

	for i in range(_preview_walls.size() - 1, -1, -1):
		var wall := _preview_walls[i]
		if not is_instance_valid(wall):
			_remove_preview_merge_slots_at(i)
			_preview_walls.remove_at(i)
			continue

		wall.position.z += move_dist

		var door_leading_z: float = wall.position.z + PREVIEW_DOOR_HALF_DEPTH_Z
		var p1_z: float = _preview_gs.player_local_z if _preview_gs else 0.0
		var p2_z: float = _preview_gs.player2_local_z if _preview_gs else p1_z
		var crossed_row := (
			MenuWallBackgroundPreview.wall_front_touches_player(door_leading_z, p1_z)
			or MenuWallBackgroundPreview.wall_front_touches_player(door_leading_z, p2_z)
		)
		if (
			wall.visible
			and crossed_row
			and not wall.get_meta("preview_doors_broken", false)
		):
			if wall.has_method("break_door"):
				wall.break_door(PREVIEW_BLUE_DOOR_INDEX)
				wall.break_door(PREVIEW_RED_DOOR_INDEX)
			wall.set_meta("preview_doors_broken", true)

		if wall.position.z >= 8.0:
			_drop_wall_into_ocean(wall)
			wall.queue_free()
			_remove_preview_merge_slots_at(i)
			_preview_walls.remove_at(i)

	_process_preview_wall_merge(dt)

	var furthest_z := 8.0
	for wall in _preview_walls:
		if is_instance_valid(wall) and wall.position.z < furthest_z:
			furthest_z = wall.position.z
	if _active_section == Section.WALL_SPEED and furthest_z > 8.0 - WALL_SPACING * 2.5:
		_spawn_preview_wall(furthest_z - WALL_SPACING)

	if _preview_player and _preview_gs:
		if _active_section == Section.WALL_SPEED:
			_poll_preview_emote_inputs()
		_preview_gs._active_wall_speed = _belt_visual_speed
		_preview_player.use_skin_preview_rest_pose = _active_section == Section.SKIN
		# プレビューは前が -Z（キャラも下で後ろ向きにしている）。乗り物も同じ向きにする。
		_preview_player.ride_yaw = PI
		_preview_player.update_from_state(_preview_gs)
		_preview_player.visible = _active_section != Section.EMOTE
		_force_preview_player_facing_away()

	_update_preview_debris_near_camera()

	if _active_section == Section.EMOTE:
		_emote_preview_time += dt
		for entry in _emote_lane_previews:
			var br: Node3D = entry.get("block_root", null)
			if br == null or not is_instance_valid(br):
				continue
			br.rotation.y = 0.0
			var ap: AnimationPlayer = entry.get("ap", null)
			var skel: Skeleton3D = entry.get("skel", null)
			var parts: Dictionary = entry.get("parts", {})
			var bones: Dictionary = entry.get("bones", {})
			var rm: Dictionary = entry.get("rm", {})
			var lx_lane: float = float(entry.get("lane_x", 0.0))
			if (
				ap
				and ap.is_playing()
				and skel
				and not parts.is_empty()
			):
				EmoteBlockmanPreview.apply_skeleton_pose(
					parts,
					skel,
					bones,
					true,
					br,
					rm,
					lx_lane,
				)

	if _preview_camera:
		_apply_preview_camera_smoothing(dt)

	if _active_section == Section.SKIN:
		_update_skin_preview_lighting()

	_process_hat_slide(dt)


func _build_ui() -> void:
	if not embedded_mode:
		# 単体起動時のみ自前の 3D ビューポートを作る。
		# 埋め込み時はメニュー背景の共有ワールドをそのまま使う（背面が透ける）。
		var svc := SubViewportContainer.new()
		svc.set_anchors_preset(Control.PRESET_FULL_RECT)
		svc.stretch = true
		add_child(svc)
		_preview_svc = svc

		_sub_viewport = SubViewport.new()
		_sub_viewport.size = Vector2i(1280, 720)
		_sub_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
		_sub_viewport.transparent_bg = false
		GraphicsQuality.apply_text_viewport(_sub_viewport, GameManager.graphics_quality)
		svc.add_child(_sub_viewport)

	var margin_container := MarginContainer.new()
	margin_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin_container.add_theme_constant_override("margin_right", 40)
	margin_container.add_theme_constant_override("margin_top", 40)
	margin_container.add_theme_constant_override("margin_bottom", 40)
	margin_container.add_theme_constant_override("margin_left", 40)
	add_child(margin_container)

	var h_split := HBoxContainer.new()
	h_split.alignment = BoxContainer.ALIGNMENT_BEGIN
	h_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin_container.add_child(h_split)

	var spacer_left := Control.new()
	spacer_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer_left.size_flags_stretch_ratio = 1.15
	spacer_left.mouse_filter = Control.MOUSE_FILTER_STOP
	spacer_left.gui_input.connect(_on_emote_preview_gui_input)
	_preview_input_catcher = spacer_left
	h_split.add_child(spacer_left)

	_settings_panel = PanelContainer.new()
	_settings_panel.custom_minimum_size = Vector2(SETTINGS_PANEL_DEFAULT_WIDTH, 480)
	_settings_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_settings_panel.clip_contents = true
	var settings_style := StyleBoxFlat.new()
	settings_style.bg_color = Color(0.05, 0.08, 0.12, 0.86)
	settings_style.set_border_width_all(2)
	settings_style.border_color = Color(0.3, 0.4, 0.6, 0.5)
	settings_style.set_corner_radius_all(24)
	settings_style.content_margin_left = 28.0
	settings_style.content_margin_right = 28.0
	settings_style.content_margin_top = 24.0
	settings_style.content_margin_bottom = 24.0
	_settings_panel.add_theme_stylebox_override("panel", settings_style)
	h_split.add_child(_settings_panel)

	var outer_vbox := VBoxContainer.new()
	outer_vbox.add_theme_constant_override("separation", 12)
	outer_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_panel.add_child(outer_vbox)

	_section_title = Label.new()
	_section_title.text = "統合設定"
	_section_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_section_title.add_theme_font_size_override("font_size", 30)
	_section_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.25))
	outer_vbox.add_child(_section_title)

	var section_row := HBoxContainer.new()
	section_row.add_theme_constant_override("separation", 10)
	outer_vbox.add_child(section_row)

	_section_buttons[Section.WALL_SPEED] = _make_section_button("壁速度", section_row, Section.WALL_SPEED)
	_section_buttons[Section.SKIN] = _make_section_button("スキン", section_row, Section.SKIN)
	_section_buttons[Section.EMOTE] = _make_section_button("エモート", section_row, Section.EMOTE)

	outer_vbox.add_child(HSeparator.new())

	_body_scroll = ScrollContainer.new()
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer_vbox.add_child(_body_scroll)

	var body_vbox := VBoxContainer.new()
	body_vbox.add_theme_constant_override("separation", 12)
	body_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.add_child(body_vbox)

	_wall_panel = VBoxContainer.new()
	_wall_panel.add_theme_constant_override("separation", 10)
	body_vbox.add_child(_wall_panel)
	_build_wall_panel()

	_skin_panel = VBoxContainer.new()
	_skin_panel.add_theme_constant_override("separation", 10)
	body_vbox.add_child(_skin_panel)
	_build_skin_panel()

	_emote_panel = VBoxContainer.new()
	_emote_panel.add_theme_constant_override("separation", 8)
	body_vbox.add_child(_emote_panel)
	_build_emote_panel()

	_back_separator = HSeparator.new()
	outer_vbox.add_child(_back_separator)
	_back_button = _metal_button("✓ 決定して戻る", true)
	_back_button.custom_minimum_size = Vector2(0, 52)
	_back_button.add_theme_font_size_override("font_size", 20)
	_back_button.pressed.connect(_on_back_pressed)
	outer_vbox.add_child(_back_button)

	_refresh_skin_player_button_styles()
	_apply_touch_layout()
	_configure_emote_focus_navigation()


## スマホ（タッチだけ）：押す部品を指の大きさに、小さい文字を読める大きさに。キーの案内（1・2・3）は
## 押せるボタンに置きかえる。デスクトップでは何もしない。
func _apply_touch_layout() -> void:
	if not MobileUi.is_touch_ui():
		return
	for button: Button in _section_buttons.values():
		MobileUi.ensure_touch_size(button, true)
	for button: Button in [_skin_player_btn_p1, _skin_player_btn_p2, _emote_player_btn_p1, _emote_player_btn_p2, _wall_reset_button]:
		MobileUi.ensure_touch_size(button, true)
	for button: Button in [_hat_prev_button, _hat_next_button, _secret_ride_button, _back_button]:
		if button:
			MobileUi.ensure_touch_size(button)
	for button: Button in _emote_slot_btns:
		MobileUi.ensure_touch_size(button)
		# 「1」「2」「3」のキーの絵は出さない（タップで選び、選ぶと左のプレビューで踊る）
		var key_chip := button.find_child("KeyLabel", true, false) as CanvasItem
		if key_chip:
			key_chip.visible = false
		var name_label := button.find_child("NameLabel", true, false) as Label
		if name_label:
			name_label.add_theme_font_size_override("font_size", MobileUi.font(11))
	if _emote_grid:
		_emote_grid.columns = TOUCH_EMOTE_GRID_COLUMNS
	for card: Button in _emote_grid_btns:
		MobileUi.ensure_touch_size(card, true)
		# 一覧の上でも指でたどって動かせるよう、ドラッグはスクロールへ渡す
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		var card_name := card.find_child("NameLabel", true, false) as Label
		if card_name:
			card_name.add_theme_font_size_override("font_size", MobileUi.font(12))
	_mode_label.add_theme_font_size_override("font_size", MobileUi.font(16))
	_speed_slider.custom_minimum_size.y = maxf(_speed_slider.custom_minimum_size.y, MobileUi.MIN_TOUCH_SIZE_COMPACT)
	_build_touch_emote_row()
	if _body_scroll:
		# 指で一覧をたどれるよう、スクロールバーも太くする
		_body_scroll.get_v_scroll_bar().custom_minimum_size.x = 16.0


## スマホ：壁速度タブで、キーの 1・2・3（エモート）と Space（とめる）の代わりに押すボタン。
func _build_touch_emote_row() -> void:
	if _touch_emote_row != null:
		return
	var caption := Label.new()
	caption.text = "エモートを ためす"
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", MobileUi.font(14))
	caption.add_theme_color_override("font_color", Color(0.70, 0.76, 0.86))
	_wall_panel.add_child(caption)
	_touch_emote_row = HBoxContainer.new()
	_touch_emote_row.name = "TouchEmoteRow"
	_touch_emote_row.add_theme_constant_override("separation", 8)
	_wall_panel.add_child(_touch_emote_row)
	for slot: int in range(3):
		var button := _metal_button("エモート %d" % (slot + 1))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", MobileUi.font(16))
		button.pressed.connect(_play_touch_preview_emote.bind(slot))
		MobileUi.ensure_touch_size(button)
		_touch_emote_row.add_child(button)
	var stop := _metal_button("とめる")
	stop.add_theme_font_size_override("font_size", MobileUi.font(16))
	stop.pressed.connect(_stop_preview_wall_speed_emotes)
	MobileUi.ensure_touch_size(stop)
	_touch_emote_row.add_child(stop)


## スマホ：壁速度タブのプレビューで、プレイヤー１のスロット slot のエモートを踊らせる（キーの 1・2・3 と同じ）。
func _play_touch_preview_emote(slot: int) -> void:
	if not _preview_gs or _active_section != Section.WALL_SPEED:
		return
	var slots: Array = QuizManager.game_state.p1_emote_slots
	if slot >= slots.size() or int(slots[slot]) <= 0:
		return
	if _preview_gs.p1_alive and _preview_gs.player_vel_y == 0.0:
		_preview_gs.p1_emote = int(slots[slot])


## スマホの「もどる」（Android の戻るジェスチャー。MobileLifecycle が Esc として流す）：決定して戻る と同じ。
## デスクトップの Esc の動きは変えない。
func _unhandled_input(event: InputEvent) -> void:
	if not MobileUi.is_touch_ui() or not MobileMenu.is_back_event(event):
		return
	if not is_visible_in_tree() or (embedded_mode and not _is_open) or _back_to_menu_in_progress:
		return
	get_viewport().set_input_as_handled()
	_on_back_pressed()


## メニュー画面と同じ金属プレートのボタン（MenuMetalButton）。
func _metal_button(text: String, featured: bool = false) -> MenuMetalButton:
	var btn := MenuMetalButton.new()
	btn.compact = true
	btn.featured = featured
	btn.text = text
	btn.add_theme_font_size_override("font_size", 17)
	return btn


## プレイヤー１・２の切り替え。ランプと選択中の線をプレイヤーの色にする。
func _player_button(text: String, player_color: Color) -> MenuMetalButton:
	var btn := _metal_button(text)
	btn.accent = player_color
	return btn


## メニューの教科・学年の ◀ ▶ と同じボルト留めの板。
func _arrow_button(text: String) -> MenuMetalButton:
	var btn := _metal_button(text)
	btn.arrow_button = true
	btn.add_theme_font_size_override("font_size", 20)
	return btn


func _make_section_button(label: String, parent: Node, section: Section) -> Button:
	var btn := _metal_button(label)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 42)
	btn.pressed.connect(func() -> void: _set_section(section))
	parent.add_child(btn)
	return btn


func _set_focus_target(source: Control, property_name: StringName, target: Control) -> void:
	if source and target:
		source.set(property_name, source.get_path_to(target))


func _configure_emote_focus_navigation() -> void:
	var grid_count := _emote_grid_btns.size()
	if (
		not _emote_player_btn_p1
		or not _emote_player_btn_p2
		or _emote_slot_btns.size() != 3
		or grid_count <= 0
		or not _back_button
	):
		return

	var tab_order: Array[Control] = [
		_emote_player_btn_p1,
		_emote_player_btn_p2,
	]
	tab_order.append_array(_emote_slot_btns)
	tab_order.append_array(_emote_grid_btns)
	tab_order.append(_back_button)
	for i in range(tab_order.size()):
		_set_focus_target(tab_order[i], &"focus_previous", tab_order[(i - 1 + tab_order.size()) % tab_order.size()])
		_set_focus_target(tab_order[i], &"focus_next", tab_order[(i + 1) % tab_order.size()])

	_set_focus_target(_emote_player_btn_p1, &"focus_neighbor_left", _emote_player_btn_p2)
	_set_focus_target(_emote_player_btn_p1, &"focus_neighbor_right", _emote_player_btn_p2)
	_set_focus_target(_emote_player_btn_p1, &"focus_neighbor_down", _emote_slot_btns[0])
	_set_focus_target(_emote_player_btn_p2, &"focus_neighbor_left", _emote_player_btn_p1)
	_set_focus_target(_emote_player_btn_p2, &"focus_neighbor_right", _emote_player_btn_p1)
	_set_focus_target(_emote_player_btn_p2, &"focus_neighbor_down", _emote_slot_btns[2])

	for i in range(3):
		var slot_btn := _emote_slot_btns[i]
		_set_focus_target(slot_btn, &"focus_neighbor_left", _emote_slot_btns[(i + 2) % 3])
		_set_focus_target(slot_btn, &"focus_neighbor_right", _emote_slot_btns[(i + 1) % 3])
		_set_focus_target(slot_btn, &"focus_neighbor_up", _emote_player_btn_p1 if i < 2 else _emote_player_btn_p2)
		var slot_down_idx := mini(i, grid_count - 1)
		_set_focus_target(slot_btn, &"focus_neighbor_down", _emote_grid_btns[slot_down_idx])

	var last_row := floori(float(grid_count - 1) / 3.0)
	for i in range(grid_count):
		var card := _emote_grid_btns[i]
		var row := floori(float(i) / 3.0)
		var column := i % 3
		var row_start := row * 3
		var row_len := mini(3, grid_count - row_start)
		_set_focus_target(card, &"focus_neighbor_left", _emote_grid_btns[row_start + (column - 1 + row_len) % row_len])
		_set_focus_target(card, &"focus_neighbor_right", _emote_grid_btns[row_start + (column + 1) % row_len])
		_set_focus_target(card, &"focus_neighbor_up", _emote_grid_btns[i - 3] if row > 0 else _emote_slot_btns[mini(column, 2)])
		_set_focus_target(card, &"focus_neighbor_down", _emote_grid_btns[i + 3] if row < last_row and (i + 3) < grid_count else _back_button)

	_set_focus_target(_back_button, &"focus_neighbor_up", _emote_grid_btns[grid_count - 1])
	_set_focus_target(_back_button, &"focus_neighbor_down", _emote_player_btn_p1)


func _configure_skin_focus_navigation() -> void:
	if (
		not _skin_player_btn_p1
		or not _skin_player_btn_p2
		or not _hat_prev_button
		or not _hat_next_button
		or not _back_button
	):
		return
	var tab_order: Array[Control] = [
		_skin_player_btn_p1,
		_skin_player_btn_p2,
		_hat_prev_button,
		_hat_next_button,
	]
	if _secret_ride_button:
		tab_order.append(_secret_ride_button)
	tab_order.append(_back_button)
	for index: int in range(tab_order.size()):
		_set_focus_target(tab_order[index], &"focus_previous", tab_order[(index - 1 + tab_order.size()) % tab_order.size()])
		_set_focus_target(tab_order[index], &"focus_next", tab_order[(index + 1) % tab_order.size()])

	_set_focus_target(_skin_player_btn_p1, &"focus_neighbor_left", _skin_player_btn_p2)
	_set_focus_target(_skin_player_btn_p1, &"focus_neighbor_right", _skin_player_btn_p2)
	_set_focus_target(_skin_player_btn_p1, &"focus_neighbor_down", _hat_prev_button)
	_set_focus_target(_skin_player_btn_p2, &"focus_neighbor_left", _skin_player_btn_p1)
	_set_focus_target(_skin_player_btn_p2, &"focus_neighbor_right", _skin_player_btn_p1)
	_set_focus_target(_skin_player_btn_p2, &"focus_neighbor_down", _hat_next_button)
	_set_focus_target(_hat_prev_button, &"focus_neighbor_up", _skin_player_btn_p1)
	_set_focus_target(_hat_prev_button, &"focus_neighbor_down", _back_button)
	_set_focus_target(_hat_next_button, &"focus_neighbor_up", _skin_player_btn_p2)
	_set_focus_target(_hat_next_button, &"focus_neighbor_down", _back_button)
	_set_focus_target(_back_button, &"focus_neighbor_up", _hat_prev_button)
	_set_focus_target(_back_button, &"focus_neighbor_down", _skin_player_btn_p1)
	if _secret_ride_button:
		# 帽子の行と「決定して戻る」のあいだに、シークレットのボタンをはさむ。
		_set_focus_target(_hat_prev_button, &"focus_neighbor_down", _secret_ride_button)
		_set_focus_target(_hat_next_button, &"focus_neighbor_down", _secret_ride_button)
		_set_focus_target(_secret_ride_button, &"focus_neighbor_up", _hat_prev_button)
		_set_focus_target(_secret_ride_button, &"focus_neighbor_down", _back_button)
		_set_focus_target(_back_button, &"focus_neighbor_up", _secret_ride_button)


func _build_wall_panel() -> void:
	_mode_label = Label.new()
	_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mode_label.add_theme_font_size_override("font_size", 16)
	_wall_panel.add_child(_mode_label)

	_speed_value_label = Label.new()
	_speed_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speed_value_label.add_theme_font_size_override("font_size", 42)
	_wall_panel.add_child(_speed_value_label)

	_speed_slider = ThinkingGaugeSliderScript.new() as HSlider
	_speed_slider.name = "WallSpeedThinkingGauge"
	_speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed_slider.min_value = GameTuning.WALL_SPEED_SLIDER_MIN
	_speed_slider.max_value = GameTuning.WALL_SPEED_SLIDER_MAX
	_speed_slider.step = 0.1
	_speed_slider.value_changed.connect(_on_speed_changed)
	_wall_panel.add_child(_speed_slider)

	var reset_button := _metal_button(WALL_RESET_TEXT_MANUAL)
	# ランプと選択中の線を自動モードの青にする（自動のあいだ点いたままになる）。
	reset_button.accent = WALL_AUTO_COLOR
	_wall_reset_button = reset_button
	_wall_reset_button.custom_minimum_size.y = 44.0
	_wall_reset_button.pressed.connect(_on_reset_pressed)
	_wall_panel.add_child(_wall_reset_button)

	_wall_auto_spinner = AutoModeSpinner.new()
	_wall_auto_spinner.color = WALL_AUTO_COLOR
	_wall_auto_spinner.visible = false
	_wall_reset_button.add_child(_wall_auto_spinner)
	_wall_auto_spinner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _build_skin_panel() -> void:
	_skin_player_label = Label.new()
	_skin_player_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skin_player_label.add_theme_font_size_override("font_size", 20)
	_skin_panel.add_child(_skin_player_label)

	var player_row := HBoxContainer.new()
	player_row.add_theme_constant_override("separation", 8)
	_skin_panel.add_child(player_row)

	_skin_player_btn_p1 = _player_button("プレイヤー１", PlayerController.P1_BODY)
	_skin_player_btn_p1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skin_player_btn_p1.custom_minimum_size = Vector2(0, 44)
	_skin_player_btn_p1.pressed.connect(func() -> void: _set_skin_editing_player(1))
	player_row.add_child(_skin_player_btn_p1)

	_skin_player_btn_p2 = _player_button("プレイヤー２", PlayerController.P2_BODY)
	_skin_player_btn_p2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skin_player_btn_p2.custom_minimum_size = Vector2(0, 44)
	_skin_player_btn_p2.pressed.connect(func() -> void: _set_skin_editing_player(2))
	player_row.add_child(_skin_player_btn_p2)

	var hat_row := HBoxContainer.new()
	hat_row.add_theme_constant_override("separation", 8)
	_skin_panel.add_child(hat_row)

	_hat_prev_button = _arrow_button("◀")
	_hat_prev_button.custom_minimum_size = Vector2(56.0, 46.0)
	_hat_prev_button.pressed.connect(_on_hat_prev)
	hat_row.add_child(_hat_prev_button)

	_hat_name_label = Label.new()
	_hat_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hat_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hat_name_label.add_theme_font_size_override("font_size", 18)
	hat_row.add_child(_hat_name_label)

	_hat_next_button = _arrow_button("▶")
	_hat_next_button.custom_minimum_size = Vector2(56.0, 46.0)
	_hat_next_button.pressed.connect(_on_hat_next)
	hat_row.add_child(_hat_next_button)

	# 乗り物が廃止中のあいだは、「シークレット」の欄そのものを出さない。
	if RideData.is_retired(RideData.RIDE_MAMACHARI):
		return

	_skin_panel.add_child(HSeparator.new())

	var secret_caption := Label.new()
	secret_caption.text = "シークレット"
	secret_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	secret_caption.add_theme_font_size_override("font_size", 15)
	secret_caption.add_theme_color_override("font_color", Color(1.0, 0.88, 0.25, 0.85))
	_skin_panel.add_child(secret_caption)

	_secret_ride_button = _metal_button("")
	_secret_ride_button.name = "SecretRideButton"
	_secret_ride_button.custom_minimum_size = Vector2(0, 46)
	_secret_ride_button.pressed.connect(_on_secret_ride_pressed)
	_skin_panel.add_child(_secret_ride_button)

	_secret_hint_label = Label.new()
	_secret_hint_label.name = "SecretRideHint"
	_secret_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_secret_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_secret_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_secret_hint_label.add_theme_font_size_override("font_size", 14)
	_secret_hint_label.add_theme_color_override("font_color", Color(0.70, 0.76, 0.86))
	# 2行ぶんを空けておく（条件を出したときにパネルの高さが変わらないように）。
	_secret_hint_label.custom_minimum_size = Vector2(0, 46)
	_skin_panel.add_child(_secret_hint_label)


func _get_current_ride() -> int:
	var gs := QuizManager.game_state
	return gs.p1_ride if _editing_player == 1 else gs.p2_ride


func _set_current_ride(ride_id: int) -> void:
	PlayerSkinStore.set_ride(_editing_player, ride_id)
	# 保存側が通した値（未解放なら「なし」）をゲームの状態にも入れる。
	var stored := PlayerSkinStore.get_ride(_editing_player)
	var gs := QuizManager.game_state
	if _editing_player == 1:
		gs.p1_ride = stored
	else:
		gs.p2_ride = stored


## 解放前：解放の条件を出す。解放後：乗る／降りるを切り替える。
func _on_secret_ride_pressed() -> void:
	var ride := RideData.RIDE_MAMACHARI
	if not RideData.is_unlocked(ride):
		_secret_hint_shown = true
		_refresh_secret_ride()
		return
	UnlockStore.mark_seen(RideData.unlock_id(ride))
	_set_current_ride(RideData.RIDE_NONE if _get_current_ride() == ride else ride)
	_refresh_secret_ride()
	if _active_section == Section.SKIN:
		# 乗る・降りるに合わせて、カメラを引く・寄せる。
		_reset_skin_orbit_default()


## プレビューのキャラにも、選んだ乗り物を映す（プレビューは別の QuizGameState を見ている）。
func _sync_preview_ride() -> void:
	if _preview_gs == null:
		return
	var gs := QuizManager.game_state
	_preview_gs.p1_ride = gs.p1_ride
	_preview_gs.p2_ride = gs.p2_ride


func _refresh_secret_ride() -> void:
	_sync_preview_ride()
	if not _secret_ride_button or not _secret_hint_label:
		return
	var ride := RideData.RIDE_MAMACHARI
	var unlock_id := RideData.unlock_id(ride)
	var button := _secret_ride_button as MenuMetalButton
	if not RideData.is_unlocked(ride):
		button.text = "🔒 ？？？"
		button.chosen = false
		_secret_hint_label.text = (
			# 「、」のあとで行を分ける（2行に収め、言葉の途中で折り返さない）。
			"解放の条件：%s" % UnlockStore.hint(unlock_id).replace("、", "、\n")
			if _secret_hint_shown
			else "押すと、解放の条件が見られます"
		)
		return
	var riding := _get_current_ride() == ride
	button.text = "🚲 %s%s" % [RideData.ride_name(ride), "　NEW!" if UnlockStore.is_unseen(unlock_id) else ""]
	button.chosen = riding
	_secret_hint_label.text = (
		"乗っています（もう一度押すと降ります）"
		if riding
		else "押すと、%sに乗ります" % RideData.ride_name(ride)
	)

func _build_emote_panel() -> void:
	var player_row := HBoxContainer.new()
	player_row.add_theme_constant_override("separation", 8)
	_emote_panel.add_child(player_row)

	_emote_player_btn_p1 = _player_button("プレイヤー１", PlayerController.P1_BODY)
	_emote_player_btn_p1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_emote_player_btn_p1.custom_minimum_size = Vector2(0, 40)
	_emote_player_btn_p1.focus_mode = Control.FOCUS_ALL
	_emote_player_btn_p1.pressed.connect(func() -> void: _set_emote_editing_player(1))
	player_row.add_child(_emote_player_btn_p1)

	_emote_player_btn_p2 = _player_button("プレイヤー２", PlayerController.P2_BODY)
	_emote_player_btn_p2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_emote_player_btn_p2.custom_minimum_size = Vector2(0, 40)
	_emote_player_btn_p2.focus_mode = Control.FOCUS_ALL
	_emote_player_btn_p2.pressed.connect(func() -> void: _set_emote_editing_player(2))
	player_row.add_child(_emote_player_btn_p2)

	var slot_row := HBoxContainer.new()
	slot_row.add_theme_constant_override("separation", 6)
	slot_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_emote_panel.add_child(slot_row)

	_emote_slot_btns.clear()
	for i in range(3):
		var slot_btn := _metal_button("")
		slot_btn.custom_minimum_size = Vector2(0, 78)
		slot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_btn.focus_mode = Control.FOCUS_ALL
		slot_btn.clip_contents = false
		slot_btn.set_meta("slot_idx", i)
		var slot_idx := i
		slot_btn.pressed.connect(func() -> void: _set_active_assign_slot(slot_idx))

		var slot_vbox := VBoxContainer.new()
		slot_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
		# 左のランプ（MenuMetalButton）に名前がかからないよう、左右を同じだけあける
		slot_vbox.offset_left = 20.0
		slot_vbox.offset_top = 2.0
		slot_vbox.offset_right = -20.0
		slot_vbox.offset_bottom = -2.0
		slot_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		slot_vbox.add_theme_constant_override("separation", 2)
		slot_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot_btn.add_child(slot_vbox)

		var key_lbl := KeycapChip.create("1", PlayerController.P1_BODY, KeycapChip.SizeClass.SMALL)
		key_lbl.name = "KeyLabel"
		slot_vbox.add_child(key_lbl)

		var name_lbl := Label.new()
		name_lbl.name = "NameLabel"
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.clip_text = true
		name_lbl.add_theme_font_size_override("font_size", 11)
		name_lbl.add_theme_color_override("font_color", Color(0.88, 0.91, 0.97))
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot_vbox.add_child(name_lbl)

		slot_row.add_child(slot_btn)
		_emote_slot_btns.append(slot_btn)

	_emote_panel.add_child(HSeparator.new())

	_emote_grid = GridContainer.new()
	_emote_grid.columns = 3
	_emote_grid.add_theme_constant_override("h_separation", 6)
	_emote_grid.add_theme_constant_override("v_separation", 6)
	_emote_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_emote_panel.add_child(_emote_grid)

	_grid_card_by_id.clear()
	_emote_grid_btns.clear()
	var emote_list := EmoteData.get_emote_list()
	for entry in emote_list:
		var eid: int = entry["id"]
		var ename: String = entry["name"]

		var card := _metal_button("")
		card.custom_minimum_size = Vector2(0, 40)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.focus_mode = Control.FOCUS_ALL
		card.set_meta("emote_id", eid)

		var card_row := HBoxContainer.new()
		card_row.set_anchors_preset(Control.PRESET_FULL_RECT)
		card_row.offset_left = 22.0
		card_row.offset_right = -8.0
		card_row.add_theme_constant_override("separation", 4)
		card_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(card_row)

		var card_name := Label.new()
		card_name.name = "NameLabel"
		card_name.text = ename
		card_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		card_name.clip_text = true
		card_name.add_theme_font_size_override("font_size", 12)
		card_name.add_theme_color_override("font_color", Color(0.86, 0.89, 0.96))
		card_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_row.add_child(card_name)

		var key_badge_row := HBoxContainer.new()
		key_badge_row.name = "KeyBadgeRow"
		key_badge_row.alignment = BoxContainer.ALIGNMENT_END
		key_badge_row.add_theme_constant_override("separation", 3)
		key_badge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_row.add_child(key_badge_row)

		for badge_idx in range(3):
			var key_badge := KeycapChip.create("1", PlayerController.P1_BODY, KeycapChip.SizeClass.TINY)
			key_badge.name = "KeyBadge%d" % badge_idx
			key_badge.visible = false
			key_badge_row.add_child(key_badge)

		card.pressed.connect(_on_grid_emote_selected.bind(eid, card))
		_emote_grid.add_child(card)
		_grid_card_by_id[eid] = card
		_emote_grid_btns.append(card)


func _build_3d_preview() -> void:
	var env := Environment.new()
	StageEnvironment.configure_stage_environment(env)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	GraphicsQuality.apply_environment(env, GameManager.graphics_quality)
	_preview_world_env = WorldEnvironment.new()
	_preview_world_env.environment = env
	_sub_viewport.add_child(_preview_world_env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, -20, 0)
	light.light_energy = 0.8
	light.shadow_enabled = GraphicsQuality.preview_shadow_enabled(GameManager.graphics_quality)
	_sub_viewport.add_child(light)
	_preview_weather_cycle = StageEnvironment.attach_weather_cycle(
		_sub_viewport,
		env,
		light,
		"CustomizeWeatherCycle"
	)

	_skin_front_spot = SpotLight3D.new()
	_skin_front_spot.name = "SkinFrontSpot"
	_skin_front_spot.visible = false
	_skin_front_spot.light_color = Color(1.0, 0.98, 0.94)
	_skin_front_spot.light_energy = 1.05
	_skin_front_spot.shadow_enabled = false
	_skin_front_spot.spot_range = 14.0
	_skin_front_spot.spot_angle = 58.0
	_skin_front_spot.spot_angle_attenuation = 0.55
	_sub_viewport.add_child(_skin_front_spot)

	_preview_camera = Camera3D.new()
	_sub_viewport.add_child(_preview_camera)

	var floor := MeshInstance3D.new()
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(24.0, 16.0, 144.0)
	floor.mesh = floor_mesh
	_preview_floor_material = ShaderMaterial.new()
	_preview_floor_material.shader = CONVEYOR_FLOOR_SHADER
	_preview_floor_material.set_shader_parameter("scroll_z", 0.0)
	_preview_floor_material.set_shader_parameter("scroll_sign", -1.0)
	StageMaterialsScript.belt_detail(_preview_floor_material, GameManager.graphics_quality)
	floor.material_override = _preview_floor_material
	floor.position = Vector3(0, -9.2, -64.0)
	_sub_viewport.add_child(floor)

	var ocean_mesh: MeshInstance3D = StageEnvironment.create_ocean_surface()
	_sub_viewport.add_child(ocean_mesh)

	_setup_conveyor_extras()

	var start_z := 8.0 - WALL_SPACING * 2
	for i in range(3):
		_spawn_preview_wall(start_z + i * WALL_SPACING)

	_preview_gs = QuizGameState.new()
	_preview_gs.game_state = Constants.STATE_PLAYING
	_preview_gs.num_players = 2
	_preview_gs.p1_alive = true
	_preview_gs.p2_alive = true
	_preview_gs.player_x = PREVIEW_PLAYER_P1_X
	_preview_gs.player_y = 0.0
	_preview_gs.player_z = 0.0
	_preview_gs.player2_x = PREVIEW_PLAYER_P2_X
	_preview_gs.player2_y = 0.0
	_preview_gs.player2_z = 0.0
	_preview_gs.world_scroll_z = 0.0
	_preview_gs._active_wall_speed = _belt_visual_speed

	_preview_player = Node3D.new()
	_preview_player.set_script(PLAYER_CONTROLLER_SCRIPT)
	_sub_viewport.add_child(_preview_player)

	var gm := QuizManager.game_state
	if _preview_player.has_method("set_hat"):
		_preview_player.set_hat(1, gm.p1_hat)
		_preview_player.set_hat(2, gm.p2_hat)
	_sync_preview_toon_presets()

	_emote_preview_holder = Node3D.new()
	_emote_preview_holder.name = "EmotePreviewHolder"
	_emote_preview_holder.visible = false
	_sub_viewport.add_child(_emote_preview_holder)


func _set_section(section: Section) -> void:
	var prev_section := _active_section
	if prev_section == Section.SKIN and section != Section.SKIN:
		_finish_hat_slide_immediate()
	if prev_section == Section.WALL_SPEED and section != Section.WALL_SPEED:
		_stop_preview_wall_speed_emotes()
	if section == Section.WALL_SPEED and prev_section != Section.WALL_SPEED:
		_reload_preview_emote_rigs_if_changed()
	_active_section = section
	if prev_section != section:
		_preview_cam_tab_transition_active = true
	_wall_panel.visible = section == Section.WALL_SPEED
	_skin_panel.visible = section == Section.SKIN
	_emote_panel.visible = section == Section.EMOTE

	var target_height := 640.0
	var target_width := SETTINGS_PANEL_EMOTE_WIDTH if section == Section.EMOTE else SETTINGS_PANEL_DEFAULT_WIDTH
	if MobileUi.is_touch_ui() and section == Section.EMOTE:
		target_width = TOUCH_SETTINGS_PANEL_EMOTE_WIDTH
	match section:
		Section.WALL_SPEED:
			target_height = 480.0
		Section.SKIN:
			target_height = 560.0
		Section.EMOTE:
			target_height = 640.0

	if is_inside_tree():
		var tween = create_tween().set_parallel(true)
		tween.tween_property(_settings_panel, "custom_minimum_size:y", target_height, 0.22)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tween.tween_property(_settings_panel, "custom_minimum_size:x", target_width, 0.22)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	else:
		_settings_panel.custom_minimum_size = Vector2(target_width, target_height)

	_refresh_section_button_states()
	if _body_scroll:
		_body_scroll.scroll_vertical = 0
		_body_scroll.vertical_scroll_mode = (
			ScrollContainer.SCROLL_MODE_DISABLED
			if (section == Section.EMOTE or section == Section.SKIN) and not MobileUi.is_touch_ui()
			else ScrollContainer.SCROLL_MODE_AUTO
		)
	_gestures.reset()

	if _preview_input_catcher:
		_preview_input_catcher.mouse_filter = (
			Control.MOUSE_FILTER_STOP
			if section == Section.EMOTE or section == Section.SKIN
			else Control.MOUSE_FILTER_IGNORE
		)

	if embedded_mode and _menu_preview:
		# 壁速度タブのみ共有ワールドの流れる壁を見せ、スキン／エモートは隠して近接プレビュー
		if section == Section.WALL_SPEED:
			_menu_preview.set_customize_walls_hidden(false)
			_menu_preview.set_belt_speed(_preview_speed)
		else:
			_menu_preview.set_customize_walls_hidden(true)
			_menu_preview.set_belt_speed(0.0)

	match section:
		Section.WALL_SPEED:
			if _preview_gs:
				_preview_gs.game_state = Constants.STATE_PLAYING
			_set_skin_preview_lighting_active(false)
			_section_title.visible = true
			_section_title.text = "壁速度設定"
			_cleanup_emote_preview()
			_preview_player.visible = true
			if _preview_walls.is_empty():
				_replenish_preview_walls_after_emote()
		Section.SKIN:
			if _preview_gs:
				_preview_gs.game_state = Constants.STATE_COUNTDOWN
			_configure_skin_focus_navigation()
			_set_skin_preview_lighting_active(true)
			_update_skin_preview_lighting()
			_section_title.visible = true
			_section_title.text = "スキン設定"
			_explode_preview_walls_for_emote()
			_cleanup_emote_preview()
			_preview_player.visible = true
			_sync_preview_hat()
			_sync_preview_toon_presets()
			_reset_skin_orbit_default()
		Section.EMOTE:
			_configure_emote_focus_navigation()
			_set_skin_preview_lighting_active(false)
			_explode_preview_walls_for_emote()
			_section_title.visible = true
			_section_title.text = "エモート設定"
			if _emote_preview_holder:
				_emote_preview_holder.visible = true
			_reset_emote_orbit_default()
			_preview_player.visible = false
			_active_assign_slot_idx = 0
			_sync_emote_selection_state(true)


func _refresh_section_button_states() -> void:
	# 開いているタブは押せないまま、ランプと下の線で「選択中」に見せる（MenuMetalButton.chosen）
	for key in _section_buttons.keys():
		var btn: MenuMetalButton = _section_buttons[key]
		var is_active: bool = key == _active_section
		btn.disabled = is_active
		btn.chosen = is_active


func _preview_editing_lane_x() -> float:
	return PREVIEW_PLAYER_P1_X if _editing_player == 1 else PREVIEW_PLAYER_P2_X


func _update_skin_preview_lighting() -> void:
	if not _skin_front_spot:
		return
	_skin_front_spot.visible = true
	var tx := _preview_editing_lane_x()
	var look_tgt := Vector3(tx, SKIN_PREVIEW_CAM_LOOK_Y, 0.0)
	var cam_pos := Vector3(
		tx,
		SKIN_PREVIEW_CAM_Y,
		-SKIN_PREVIEW_CAM_DIST_Z * 0.75,
	)
	_skin_front_spot.global_position = cam_pos
	_skin_front_spot.look_at(look_tgt, Vector3.UP)
	if _preview_world_env and _preview_world_env.environment:
		_preview_world_env.environment.ambient_light_energy = 1.18
		_preview_world_env.environment.ambient_light_color = Color(0.38, 0.40, 0.44)


func _set_skin_preview_lighting_active(active: bool) -> void:
	if _skin_front_spot:
		_skin_front_spot.visible = active
	if _preview_world_env and _preview_world_env.environment:
		_preview_world_env.environment.ambient_light_energy = 1.18 if active else 1.0
		_preview_world_env.environment.ambient_light_color = (
			Color(0.38, 0.40, 0.44) if active else Color(0.30, 0.32, 0.35)
		)


func _snap_preview_camera_to_current_section() -> void:
	if not _preview_camera:
		return
	var d := _get_desired_preview_camera()
	_preview_camera.position = d.pos
	_preview_camera.quaternion = d.quat
	_preview_camera.fov = d.fov
	_preview_camera.h_offset = d.get("h_offset", 0.0)
	_preview_camera.v_offset = d.get("v_offset", 0.0)


func _get_wall_speed_camera_settings() -> Dictionary:
	if _wall_speed_cam_settings.is_empty():
		reload_wall_speed_camera_settings()
	return _wall_speed_cam_settings


func reload_wall_speed_camera_settings() -> void:
	_wall_speed_cam_settings = CustomizePreviewCameraSettingsScript.load_settings()
	if _active_section == Section.WALL_SPEED and _is_open:
		_preview_cam_tab_transition_active = true


func _editing_emote_block_root() -> Node3D:
	var idx := _editing_player - 1
	if idx < 0 or idx >= _emote_lane_previews.size():
		return null
	var br: Node3D = _emote_lane_previews[idx].get("block_root", null)
	if br != null and is_instance_valid(br):
		return br
	return null


## オービット注視点。ルートモーションの XZ に追従し、中ドラッグの相対オフセットは維持する。
func _emote_camera_look_at() -> Vector3:
	var look := _emote_cam_target
	var br := _editing_emote_block_root()
	if br:
		look.x += br.position.x - _preview_editing_lane_x()
		look.z += br.position.z
	return look


func _get_desired_preview_camera() -> Dictionary:
	match _active_section:
		Section.WALL_SPEED:
			var s := _get_wall_speed_camera_settings()
			var rot: Vector3 = s["rotation_degrees"]
			var qw := Quaternion.from_euler(
				Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z)),
			)
			return {
				"pos": s["position"],
				"quat": qw,
				"fov": float(s["fov"]),
				"h_offset": float(s["h_offset"]),
				"v_offset": float(s.get("v_offset", 0.0)),
			}
		Section.SKIN:
			var yaw_rad_sk := deg_to_rad(_skin_cam_yaw)
			var pitch_rad_sk := deg_to_rad(clampf(_skin_cam_pitch, -80.0, 80.0))
			var offset_sk := Vector3(
				_skin_cam_distance * cos(pitch_rad_sk) * sin(yaw_rad_sk),
				_skin_cam_distance * sin(pitch_rad_sk),
				_skin_cam_distance * cos(pitch_rad_sk) * cos(yaw_rad_sk)
			)
			var cam_pos_skin := _skin_cam_target + offset_sk
			cam_pos_skin.y = maxf(cam_pos_skin.y, EMOTE_CAM_MIN_WORLD_Y)
			var qs := _camera_quat_look_at(cam_pos_skin, _skin_cam_target)
			return {
				"pos": cam_pos_skin,
				"quat": qs,
				"fov": SKIN_PREVIEW_FOV,
				"h_offset": SKIN_PREVIEW_CAM_H_OFFSET,
				"v_offset": 0.0,
			}
		Section.EMOTE:
			var look := _emote_camera_look_at()
			var yaw_rad := deg_to_rad(_emote_cam_yaw)
			var pitch_rad := deg_to_rad(clampf(_emote_cam_pitch, -80.0, 80.0))
			var offset := Vector3(
				_emote_cam_distance * cos(pitch_rad) * sin(yaw_rad),
				_emote_cam_distance * sin(pitch_rad),
				_emote_cam_distance * cos(pitch_rad) * cos(yaw_rad)
			)
			var cam_pos := look + offset
			cam_pos.y = maxf(cam_pos.y, EMOTE_CAM_MIN_WORLD_Y)
			var qe := _camera_quat_look_at(cam_pos, look)
			return {
				"pos": cam_pos,
				"quat": qe,
				"fov": 40.0,
				"h_offset": EMOTE_PREVIEW_CAM_H_OFFSET,
				"v_offset": 0.0,
			}
	return {
		"pos": Vector3.ZERO,
		"quat": Quaternion.IDENTITY,
		"fov": 60.0,
		"h_offset": 0.0,
		"v_offset": 0.0,
	}


func _camera_quat_look_at(origin: Vector3, look_target: Vector3) -> Quaternion:
	var dir: Vector3 = origin.direction_to(look_target)
	if dir.length_squared() < 1e-8:
		return Quaternion.IDENTITY
	var up: Vector3 = Vector3.UP
	if absf(dir.dot(up)) > 0.998:
		up = Vector3.RIGHT
	var z_axis: Vector3 = -dir
	var x_axis: Vector3 = up.cross(z_axis)
	if x_axis.length_squared() < 1e-8:
		x_axis = Vector3.FORWARD.cross(z_axis)
	x_axis = x_axis.normalized()
	var y_axis: Vector3 = z_axis.cross(x_axis).normalized()
	var b := Basis(x_axis, y_axis, z_axis)
	return b.get_rotation_quaternion()


func _apply_preview_camera_smoothing(dt: float) -> void:
	if not _preview_camera:
		return
	var d := _get_desired_preview_camera()
	var rate := (
		CAM_TAB_TRANSITION_SMOOTH_RATE
		if _preview_cam_tab_transition_active
		else CAM_PREVIEW_SMOOTH_RATE
	)
	var k: float = 1.0 - exp(-rate * dt)
	_preview_camera.position = _preview_camera.position.lerp(d.pos, k)
	_preview_camera.quaternion = _preview_camera.quaternion.slerp(d.quat, k)
	_preview_camera.fov = lerpf(_preview_camera.fov, d.fov, k)
	var h_tgt: float = d.get("h_offset", 0.0)
	var v_tgt: float = d.get("v_offset", 0.0)
	_preview_camera.h_offset = lerpf(_preview_camera.h_offset, h_tgt, k)
	_preview_camera.v_offset = lerpf(_preview_camera.v_offset, v_tgt, k)
	if _preview_cam_tab_transition_active and _preview_camera_close_to_desired(d):
		_preview_cam_tab_transition_active = false

func _preview_camera_close_to_desired(d: Dictionary) -> bool:
	var pos: Vector3 = d.pos
	var quat: Quaternion = d.quat
	var fov: float = d.fov
	var h_tgt: float = d.get("h_offset", 0.0)
	var v_tgt: float = d.get("v_offset", 0.0)
	if _preview_camera.position.distance_to(pos) > 0.06:
		return false
	if absf(_preview_camera.fov - fov) > 0.25:
		return false
	if absf(_preview_camera.h_offset - h_tgt) > 0.02:
		return false
	if absf(_preview_camera.v_offset - v_tgt) > 0.02:
		return false
	return _preview_camera.quaternion.angle_to(quat) < 0.02


func _reset_emote_orbit_default() -> void:
	_emote_cam_yaw = 0.0
	_emote_cam_pitch = -8.0
	_emote_cam_distance = EMOTE_CAM_DEFAULT_DISTANCE
	var tx_em := _preview_editing_lane_x()
	_emote_cam_target = Vector3(tx_em, 0.2, 0.0)
	_emote_cam_dragging = false
	_emote_cam_panning = false


func _sync_emote_orbit_lane_x() -> void:
	_emote_cam_target.x = _preview_editing_lane_x()


## スキンタブの既定カメラ姿勢(_get_desired_preview_camera の旧固定値)から
## 距離・yaw・pitch を逆算し、ドラッグ開始時に見た目が変わらないようにする。
func _reset_skin_orbit_default() -> void:
	var tx_sk := _preview_editing_lane_x()
	_skin_cam_target = Vector3(tx_sk, SKIN_PREVIEW_CAM_LOOK_Y, 0.0)
	var cam_base_sk := Vector3(tx_sk, SKIN_PREVIEW_CAM_Y, -SKIN_PREVIEW_CAM_DIST_Z)
	var offset_sk := cam_base_sk - _skin_cam_target
	_skin_cam_distance = offset_sk.length()
	_skin_cam_pitch = rad_to_deg(asin(clampf(offset_sk.y / maxf(_skin_cam_distance, 0.001), -1.0, 1.0)))
	_skin_cam_yaw = rad_to_deg(atan2(offset_sk.x, offset_sk.z))
	_skin_cam_dragging = false
	if _get_current_ride() != RideData.RIDE_NONE:
		# 乗り物に乗っているときは、ななめ前へ引いて自転車の全体（チェーンケースの側）を見せる。
		_skin_cam_yaw = SKIN_RIDE_CAM_YAW
		_skin_cam_pitch = SKIN_RIDE_CAM_PITCH
		_skin_cam_distance = SKIN_RIDE_CAM_DISTANCE
		# 注視点を画面の右へずらして、自転車を設定パネルの左に収める。
		_skin_cam_target = Vector3(tx_sk, SKIN_RIDE_CAM_LOOK_Y, 0.0) + SKIN_RIDE_CAM_TARGET_SHIFT


func _sync_skin_orbit_lane_x() -> void:
	_skin_cam_target.x = _preview_editing_lane_x()


func _on_emote_preview_gui_input(event: InputEvent) -> void:
	var is_skin := _active_section == Section.SKIN
	if _active_section != Section.EMOTE and not is_skin:
		return
	if MobileUi.is_touch_ui() and _apply_touch_orbit(event, is_skin):
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and is_skin:
			_skin_cam_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_emote_cam_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and not is_skin:
			_emote_cam_panning = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed and (not is_skin or SKIN_PREVIEW_ALLOW_VERTICAL_ORBIT):
			if is_skin:
				_skin_cam_distance = maxf(1.4, _skin_cam_distance - 0.25)
			else:
				_emote_cam_distance = maxf(1.5, _emote_cam_distance - 0.3)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed and (not is_skin or SKIN_PREVIEW_ALLOW_VERTICAL_ORBIT):
			if is_skin:
				_skin_cam_distance = minf(6.5, _skin_cam_distance + 0.25)
			else:
				_emote_cam_distance = minf(12.0, _emote_cam_distance + 0.3)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if is_skin:
			# 既定は横回転のみ。SKIN_PREVIEW_ALLOW_VERTICAL_ORBIT を true にすると
			# 縦方向(ピッチ)も一緒にドラッグで動かせるようになる。
			if _skin_cam_dragging:
				_skin_cam_yaw -= mm.relative.x * 0.3
				if SKIN_PREVIEW_ALLOW_VERTICAL_ORBIT:
					_skin_cam_pitch -= mm.relative.y * 0.3
					_skin_cam_pitch = clampf(_skin_cam_pitch, -80.0, 80.0)
		elif _emote_cam_dragging:
			_emote_cam_yaw -= mm.relative.x * 0.3
			_emote_cam_pitch -= mm.relative.y * 0.3
			_emote_cam_pitch = clampf(_emote_cam_pitch, -80.0, 80.0)
		elif _emote_cam_panning:
			var yaw_rad_pan := deg_to_rad(_emote_cam_yaw)
			var right_pan := Vector3(cos(yaw_rad_pan), 0, -sin(yaw_rad_pan))
			_emote_cam_target += right_pan * mm.relative.x * -0.005
			_emote_cam_target.y += mm.relative.y * 0.005


## スマホ：1 本指のドラッグで回し（右ドラッグと同じ）、2 本指のピンチで寄る・離れる（ホイールと同じ範囲）。
## 指の入力を使ったら true。
func _apply_touch_orbit(event: InputEvent, is_skin: bool) -> bool:
	var gesture := _gestures.feed(event)
	if not bool(gesture.handled):
		return false
	var turn: Vector2 = gesture.rotate * TOUCH_ORBIT_DEG_PER_PX
	var zoom: float = gesture.zoom
	if is_skin:
		_skin_cam_yaw -= turn.x
		if SKIN_PREVIEW_ALLOW_VERTICAL_ORBIT:
			_skin_cam_pitch = clampf(_skin_cam_pitch - turn.y, -80.0, 80.0)
		if not is_equal_approx(zoom, 1.0) and zoom > 0.0:
			_skin_cam_distance = clampf(_skin_cam_distance / zoom, 1.4, 6.5)
	else:
		_emote_cam_yaw -= turn.x
		_emote_cam_pitch = clampf(_emote_cam_pitch - turn.y, -80.0, 80.0)
		if not is_equal_approx(zoom, 1.0) and zoom > 0.0:
			_emote_cam_distance = clampf(_emote_cam_distance / zoom, 1.5, 12.0)
	accept_event()
	return true


func _refresh_all_labels() -> void:
	var gs := QuizManager.game_state
	# 自動に戻したあとは、つまみをその場に残す（最初の表示と、手動のときだけ速さに合わせる）。
	if _wall_mode_shown == -1 or not _is_wall_auto_mode():
		_speed_slider.set_value_no_signal(_preview_speed)
	_update_mode_label()
	_update_speed_value()
	_skin_player_label.text = "対象プレイヤー: P%d" % _editing_player
	_hat_name_label.text = HatData.get_hat_name(_get_current_hat())
	_refresh_secret_ride()
	_update_emote_panel_ui()
	_refresh_skin_player_button_styles()
	_refresh_emote_player_button_styles()

	if gs and _preview_player and _preview_player.has_method("set_hat") and not _hat_slide_active:
		_sync_preview_hat()
	_sync_preview_toon_presets()

## 『自動で調整中』のボタンに重ねる飾り：文字の左の矢印つきの輪、ランプのにじみ、下線の光。
## ボタンの子に全面で置く（入力は受けない）。動きはバーの明滅と同じ拍（set_beat で毎フレーム渡す）。
class AutoModeSpinner extends Control:
	const RADIUS: float = 7.0
	const GAP_TO_TEXT: float = 10.0
	const ARC_SPAN: float = PI * 0.72
	## ひと拍のうち、輪が回っている割合。半回転して止まる（矢印は 2 本なので、半回転で元の形に戻る）。
	const TURN_FRACTION: float = 0.6
	## MenuMetalButton（compact）のランプの位置と、選択中の線の位置。
	const LAMP_X: float = 12.0
	const LINE_INSET_X: float = 10.0
	const LINE_FROM_BOTTOM: float = 3.0

	var color := Color.WHITE
	var _phase: float = 0.0
	var _pulse: float = 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	## phase：明滅の位相（0〜1）。pulse：明滅の強さ（0〜1）。
	func set_beat(phase: float, pulse: float) -> void:
		_phase = phase
		_pulse = pulse
		queue_redraw()

	func _draw() -> void:
		var button := get_parent() as Button
		if button == null:
			return
		var lamp := Vector2(LAMP_X, size.y * 0.5)
		draw_circle(lamp, 5.0 + 3.0 * _pulse, Color(color, 0.10 + 0.22 * _pulse), true, -1.0, true)
		var line_y := size.y - LINE_FROM_BOTTOM
		draw_line(
			Vector2(LINE_INSET_X, line_y),
			Vector2(size.x - LINE_INSET_X, line_y),
			Color(color.lightened(0.45), 0.7 * _pulse),
			2.0,
			true
		)
		var angle := -PI * 0.25 + PI * smoothstep(0.0, TURN_FRACTION, _phase)
		# ボタンの文字は余白の内側で中央ぞろえ。その左どなりに置く。
		var text_width := button.get_theme_font(&"font").get_string_size(
			button.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, button.get_theme_font_size(&"font_size")
		).x
		var box := button.get_theme_stylebox(&"normal")
		var text_center_x := (box.get_margin(SIDE_LEFT) + size.x - box.get_margin(SIDE_RIGHT)) * 0.5
		var center := Vector2(text_center_x - text_width * 0.5 - GAP_TO_TEXT - RADIUS, size.y * 0.5)
		for half: int in range(2):
			var start := angle + PI * float(half)
			var tip_angle := start + ARC_SPAN
			draw_arc(center, RADIUS, start, tip_angle, 16, color, 2.0, true)
			# 弧の先に矢印の頭を付けて、回る向きがわかるようにする。
			var tip := center + Vector2.from_angle(tip_angle) * RADIUS
			var forward := Vector2.from_angle(tip_angle + PI * 0.5)
			var outward := Vector2.from_angle(tip_angle)
			draw_colored_polygon(
				PackedVector2Array([tip + forward * 4.5, tip + outward * 3.2, tip - outward * 3.2]),
				color
			)


func _is_wall_auto_mode() -> bool:
	return QuizManager.game_state.tuning.wall_speed_override <= 0.0


## 自動／手動の見た目をそろえて切り替える：ラベル、バーとつまみ、『自動モードに戻す』ボタン。
func _update_mode_label() -> void:
	var is_auto := _is_wall_auto_mode()
	_mode_label.text = "自動モード" if is_auto else "手動モード"
	_mode_label.add_theme_color_override("font_color", WALL_AUTO_COLOR if is_auto else WALL_MANUAL_COLOR)
	_speed_slider.set(&"auto_mode", is_auto)

	# 自動のあいだは押しても何も変わらないので、ボタンは「いま自動」の表示にして押せなくする。
	if is_auto and _wall_reset_button.has_focus():
		_speed_slider.grab_focus()
	_wall_reset_button.text = WALL_RESET_TEXT_AUTO if is_auto else WALL_RESET_TEXT_MANUAL
	_wall_reset_button.disabled = is_auto
	_wall_reset_button.set(&"chosen", is_auto)
	_wall_reset_button.mouse_default_cursor_shape = (
		Control.CURSOR_ARROW if is_auto else Control.CURSOR_POINTING_HAND
	)
	_wall_auto_spinner.visible = is_auto
	if not is_auto:
		_speed_value_label.self_modulate = Color.WHITE

	var mode_now := 1 if is_auto else 0
	if _wall_mode_shown != -1 and _wall_mode_shown != mode_now:
		_play_wall_mode_pop()
	_wall_mode_shown = mode_now


## 自動モードのあいだ、「AUTO」の文字とボタンの飾りを、バーの明滅と同じ拍で動かす。
func _update_wall_auto_beat() -> void:
	if _wall_mode_shown != 1 or not _wall_panel.is_visible_in_tree():
		return
	var pulse: float = _speed_slider.call(&"auto_pulse")
	_speed_value_label.self_modulate = Color(1.0, 1.0, 1.0, lerpf(0.68, 1.0, pulse))
	_wall_auto_spinner.set_beat(_speed_slider.call(&"auto_phase"), pulse)


## モードが切り替わった瞬間、ラベルと数字を軽く弾ませる。
func _play_wall_mode_pop() -> void:
	if _wall_mode_pop_tween != null and _wall_mode_pop_tween.is_valid():
		_wall_mode_pop_tween.kill()
	_wall_mode_pop_tween = create_tween().set_parallel(true)
	for label: Label in [_mode_label, _speed_value_label]:
		label.pivot_offset = label.size * 0.5
		label.scale = Vector2(1.22, 1.22)
		_wall_mode_pop_tween.tween_property(label, "scale", Vector2.ONE, 0.32).set_trans(
			Tween.TRANS_BACK
		).set_ease(Tween.EASE_OUT)


func _update_speed_value() -> void:
	if _is_wall_auto_mode():
		# 自動の速さは問題ごとに変わるので、数字は出さずに「AUTO」とし、色もモードの青にする。
		_speed_value_label.text = "AUTO"
		_speed_value_label.add_theme_color_override("font_color", WALL_AUTO_COLOR)
		return
	_speed_value_label.text = "%.1f" % _preview_speed
	var span: float = GameTuning.WALL_SPEED_SLIDER_MAX - GameTuning.WALL_SPEED_SLIDER_MIN
	var t: float = (_preview_speed - GameTuning.WALL_SPEED_SLIDER_MIN) / span
	var col := Color(0.3, 1.0, 0.5).lerp(Color(1.0, 0.3, 0.2), t)
	_speed_value_label.add_theme_color_override("font_color", col)

func _on_speed_changed(value: float) -> void:
	_preview_speed = value
	if _active_section != Section.EMOTE:
		_belt_visual_speed = value
	if embedded_mode and _menu_preview and _active_section == Section.WALL_SPEED:
		_menu_preview.set_belt_speed(value)
	QuizManager.game_state.tuning.wall_speed_override = value
	_update_mode_label()
	_update_speed_value()

func _on_reset_pressed() -> void:
	QuizManager.game_state.tuning.wall_speed_override = 0.0
	_preview_speed = AUTO_WALL_SPEED
	if _active_section != Section.EMOTE:
		_belt_visual_speed = _preview_speed
	# つまみとバーは動かさない（自動のあいだ、バーの位置は速さを表さない）。
	if embedded_mode and _menu_preview and _active_section == Section.WALL_SPEED:
		_menu_preview.set_belt_speed(_preview_speed)
	_update_mode_label()
	_update_speed_value()

func _set_skin_editing_player(which: int) -> void:
	if which != 1 and which != 2:
		return
	if _editing_player == which:
		return
	_finish_hat_slide_immediate()
	_editing_player = which
	_refresh_all_labels()
	if _active_section == Section.SKIN:
		_update_skin_preview_lighting()
		# 人によって乗り物の有無が違うので、その人に合ったカメラへ戻す。
		_reset_skin_orbit_default()

func _refresh_skin_player_button_styles() -> void:
	if not _skin_player_btn_p1 or not _skin_player_btn_p2:
		return
	(_skin_player_btn_p1 as MenuMetalButton).chosen = _editing_player == 1
	(_skin_player_btn_p2 as MenuMetalButton).chosen = _editing_player == 2


func _refresh_emote_player_button_styles() -> void:
	if not _emote_player_btn_p1 or not _emote_player_btn_p2:
		return
	(_emote_player_btn_p1 as MenuMetalButton).chosen = _editing_player == 1
	(_emote_player_btn_p2 as MenuMetalButton).chosen = _editing_player == 2

func _on_hat_prev() -> void:
	if _hat_slide_active:
		return
	var next_hat := HatData.step_hat(_get_current_hat(), -1)
	_apply_hat_change_animated(next_hat, -1)

func _on_hat_next() -> void:
	if _hat_slide_active:
		return
	var next_hat := HatData.step_hat(_get_current_hat(), 1)
	_apply_hat_change_animated(next_hat, 1)

func _emote_catalog_entry(emote_id: int) -> Dictionary:
	var id := EmoteData.normalize_emote_id(emote_id)
	for entry in EmoteData.get_emote_list():
		if int(entry["id"]) == id:
			return entry
	return {"id": EmoteData.EMOTE_NONE, "name": "なし", "icon": "—", "desc": ""}


func _editing_player_emote_slots() -> Array[int]:
	var gs := QuizManager.game_state
	return gs.p1_emote_slots if _editing_player == 1 else gs.p2_emote_slots


func _active_slot_emote_id() -> int:
	var slots := _editing_player_emote_slots()
	if _active_assign_slot_idx < 0 or _active_assign_slot_idx >= slots.size():
		return EmoteData.EMOTE_NONE
	return EmoteData.normalize_emote_id(int(slots[_active_assign_slot_idx]))


func _sync_emote_selection_state(refresh_preview: bool) -> void:
	_active_assign_slot_idx = clampi(_active_assign_slot_idx, 0, 2)
	_browsing_emote_id = _active_slot_emote_id()
	_update_emote_panel_ui()
	if refresh_preview and _active_section == Section.EMOTE:
		_refresh_emote_lane_previews()


func _set_emote_editing_player(which: int) -> void:
	if which != 1 and which != 2:
		return
	if _editing_player == which:
		return
	_editing_player = which
	_active_assign_slot_idx = 0
	_refresh_all_labels()
	if _active_section != Section.EMOTE:
		return
	_sync_emote_orbit_lane_x()
	_sync_emote_selection_state(true)


func _set_active_assign_slot(idx: int) -> void:
	if idx < 0 or idx > 2:
		return
	_active_assign_slot_idx = idx
	_sync_emote_selection_state(true)


func _update_emote_browse_detail() -> void:
	var active_id := _active_slot_emote_id()
	if _emote_browse_desc_label:
		_emote_browse_desc_label.text = EmoteData.get_emote_desc(active_id)
	if _emote_dancer:
		_emote_dancer.set_emote(active_id, _editing_player == 1)


func _refresh_emote_grid_cards() -> void:
	if not _emote_grid:
		return
	var slots := _editing_player_emote_slots()
	var keys := SLOT_KEYS_P1 if _editing_player == 1 else SLOT_KEYS_P2
	var accent := PlayerController.P1_BODY if _editing_player == 1 else PlayerController.P2_BODY
	var active_id := _active_slot_emote_id()
	_selected_grid_btn = null

	for card in _emote_grid_btns:
		var emote_id := EmoteData.normalize_emote_id(int(card.get_meta("emote_id", EmoteData.EMOTE_NONE)))
		var assigned_keys: PackedStringArray = []
		for slot_idx in range(mini(slots.size(), 3)):
			if EmoteData.normalize_emote_id(int(slots[slot_idx])) == emote_id:
				assigned_keys.append(keys[slot_idx])

		var is_active := emote_id == active_id
		var metal_card := card as MenuMetalButton
		metal_card.accent = accent
		metal_card.chosen = is_active

		var card_row := card.get_child(0) as HBoxContainer
		if card_row:
			var name_label := card_row.get_node_or_null("NameLabel") as Label
			var key_badge_row := card_row.get_node_or_null("KeyBadgeRow") as HBoxContainer
			if name_label:
				name_label.add_theme_color_override(
					"font_color",
					Color.WHITE if is_active else Color(0.86, 0.89, 0.96),
				)
			if key_badge_row:
				for badge_idx in range(3):
					var key_badge := key_badge_row.get_node_or_null("KeyBadge%d" % badge_idx) as KeycapChip
					if not key_badge:
						continue
					key_badge.visible = badge_idx < assigned_keys.size()
					if key_badge.visible:
						key_badge.configure(assigned_keys[badge_idx], accent, KeycapChip.SizeClass.TINY)
		if is_active:
			_selected_grid_btn = card


func _update_emote_panel_ui() -> void:
	if not _emote_player_btn_p1:
		return
	_refresh_emote_player_button_styles()
	_update_emote_browse_detail()

	var slots := _editing_player_emote_slots()
	var keys := SLOT_KEYS_P1 if _editing_player == 1 else SLOT_KEYS_P2
	var accent := PlayerController.P1_BODY if _editing_player == 1 else PlayerController.P2_BODY

	for i in range(_emote_slot_btns.size()):
		var slot_btn := _emote_slot_btns[i] as MenuMetalButton
		slot_btn.accent = accent
		slot_btn.chosen = i == _active_assign_slot_idx

		var emote_id := EmoteData.normalize_emote_id(
			int(slots[i]) if i < slots.size() else EmoteData.EMOTE_NONE
		)
		var entry := _emote_catalog_entry(emote_id)
		var slot_vbox := slot_btn.get_child(0) as VBoxContainer
		if slot_vbox:
			var key_label := slot_vbox.get_node_or_null("KeyLabel") as KeycapChip
			var name_label := slot_vbox.get_node_or_null("NameLabel") as Label
			if key_label:
				key_label.configure(keys[i], accent, KeycapChip.SizeClass.SMALL)
			if name_label:
				name_label.text = str(entry.get("name", "なし"))

	_refresh_emote_grid_cards()


func _highlight_grid_card_for_emote(emote_id: int) -> void:
	_browsing_emote_id = EmoteData.normalize_emote_id(emote_id)
	_refresh_emote_grid_cards()


## エモートタブで枠を変えたあと、壁速度タブで「1」などを押して試したとき、新しい踊りで踊るように読み直す。
## プレビューのキャラは開いたときの枠の踊りだけを読み込んでいて、読んでいない踊りは走る動きに戻ってしまう。
func _reload_preview_emote_rigs_if_changed() -> void:
	if _preview_player == null or not _preview_player.has_method("reload_emote_rigs"):
		return
	var gm := QuizManager.game_state
	var key := [gm.p1_emote_slots.duplicate(), gm.p2_emote_slots.duplicate()]
	if key == _preview_rig_slots:
		return
	_preview_rig_slots = key
	_preview_player.reload_emote_rigs(gm.p1_emote_slots, gm.p2_emote_slots)


func _on_grid_emote_selected(emote_id: int, _card: Button) -> void:
	_browsing_emote_id = EmoteData.normalize_emote_id(emote_id)
	var game_state := QuizManager.game_state
	var slots := _editing_player_emote_slots().duplicate()
	if _active_assign_slot_idx < 0 or _active_assign_slot_idx >= slots.size():
		return
	slots[_active_assign_slot_idx] = _browsing_emote_id
	if _editing_player == 1:
		game_state.p1_emote_slots = slots
	else:
		game_state.p2_emote_slots = slots

	_update_emote_panel_ui()
	if _active_section == Section.EMOTE:
		_refresh_emote_lane_previews()

func _lane_preview_emote_id_for_player(is_p1_lane: bool, gs: QuizGameState) -> int:
	## 編集中レーンのみグリッドの閲覧中 ID。もう一方はそのプレイヤーのスロット0をそのまま表示。
	if is_p1_lane:
		if _editing_player == 1:
			return EmoteData.normalize_emote_id(_browsing_emote_id)
		var sid := gs.p1_emote_slots[0] if gs.p1_emote_slots.size() > 0 else EmoteData.EMOTE_NONE
		return EmoteData.normalize_emote_id(sid)
	if _editing_player == 2:
		return EmoteData.normalize_emote_id(_browsing_emote_id)
	var sid2 := gs.p2_emote_slots[0] if gs.p2_emote_slots.size() > 0 else EmoteData.EMOTE_NONE
	return EmoteData.normalize_emote_id(sid2)

func _pick_best_emote_animation(ap: AnimationPlayer) -> String:
	return EmoteBlockmanPreview.pick_best_emote_animation(ap)


func _spawn_lane_emote_preview(
	emote_id: int,
	lane_x: float,
	is_p1: bool,
	hat_id: int,
	toon_preset: int,
) -> Dictionary:
	var entry: Dictionary = {}
	entry.rm = {"ready": false, "origin": Vector3.ZERO}
	entry.lane_x = lane_x
	entry.fbx = null
	entry.ap = null
	entry.skel = null
	entry.bones = {}

	var block_root := Node3D.new()
	entry.block_root = block_root
	block_root.position = Vector3(lane_x, 0.0, 0.0)
	_emote_preview_holder.add_child(block_root)
	entry.parts = EmoteBlockmanPreview.build_player_skeleton(is_p1, block_root, hat_id, toon_preset)

	emote_id = EmoteData.normalize_emote_id(emote_id)
	entry.preview_emote_id = emote_id
	if emote_id == EmoteData.EMOTE_NONE:
		block_root.rotation.y = 0.0
		return entry

	if EmoteData.is_thriller_emote(emote_id):
		EmoteBlockmanPreview.setup_thriller_sequence_preview(
			entry,
			_sub_viewport,
			lane_x,
			Callable(self, "_pick_best_emote_animation"),
		)
		block_root.rotation.y = 0.0
		return entry

	var fbx_path := EmoteData.get_emote_fbx(emote_id)
	if fbx_path.is_empty() or not ResourceLoader.exists(fbx_path):
		return entry
	var scene := load(fbx_path) as PackedScene
	if not scene:
		return entry

	var node := scene.instantiate() as Node3D
	entry.fbx = node
	node.position = Vector3(lane_x, 0.0, 0.0)
	_sub_viewport.add_child(node)

	for child in node.find_children("*", "MeshInstance3D", true, false):
		child.hide()

	entry.skel = null
	for child in node.find_children("*", "Skeleton3D", true, false):
		entry.skel = child as Skeleton3D
		break

	if entry.skel:
		entry.bones = EmoteBlockmanPreview.map_mixamo_bones(entry.skel)

	entry.ap = null
	for child in node.find_children("*", "AnimationPlayer", true, false):
		entry.ap = child as AnimationPlayer
		break

	if entry.ap:
		var best_name := _pick_best_emote_animation(entry.ap)
		if best_name != "":
			var best_anim: Animation = entry.ap.get_animation(best_name)
			if best_anim:
				best_anim.loop_mode = Animation.LOOP_LINEAR
			entry.ap.play(best_name)
			var anim_played: Animation = entry.ap.get_animation(best_name)
			if anim_played and anim_played.length > 0.05:
				entry.ap.advance(randf() * anim_played.length)

	block_root.rotation.y = 0.0
	return entry


func _cleanup_emote_lane_previews() -> void:
	for entry in _emote_lane_previews:
		if entry.get("is_thriller_sequence", false):
			EmoteBlockmanPreview.free_thriller_sequence(entry)
		var fbx: Node3D = entry.get("fbx", null)
		if fbx != null and is_instance_valid(fbx):
			fbx.queue_free()
		var br: Node3D = entry.get("block_root", null)
		if br != null and is_instance_valid(br):
			br.queue_free()
	_emote_lane_previews.clear()


func _refresh_emote_lane_previews() -> void:
	if _active_section != Section.EMOTE:
		return
	if not _emote_preview_holder:
		return

	_cleanup_emote_lane_previews()
	var gm := QuizManager.game_state
	var lane_infos: Array[Dictionary] = [
		{"lane_x": PREVIEW_PLAYER_P1_X, "is_p1": true, "hat": gm.p1_hat},
		{"lane_x": PREVIEW_PLAYER_P2_X, "is_p1": false, "hat": gm.p2_hat},
	]

	for lane_info in lane_infos:
		var lx: float = float(lane_info["lane_x"])
		var lane_p1: bool = bool(lane_info["is_p1"])
		var hid: int = int(lane_info["hat"])
		var eid := _lane_preview_emote_id_for_player(lane_p1, gm)
		var e := _spawn_lane_emote_preview(eid, lx, lane_p1, hid, ToonPresets.STANDARD)
		_emote_lane_previews.append(e)


func _cleanup_emote_preview() -> void:
	_cleanup_emote_lane_previews()
	if _emote_preview_holder:
		_emote_preview_holder.visible = false

func _sync_preview_hat() -> void:
	if not _preview_player or not _preview_player.has_method("set_hat"):
		return
	var gs := QuizManager.game_state
	_preview_player.set_hat(1, gs.p1_hat)
	_preview_player.set_hat(2, gs.p2_hat)


func _sync_preview_hat_for_player(player_id: int) -> void:
	if not _preview_player or not _preview_player.has_method("set_hat"):
		return
	var gs := QuizManager.game_state
	var hat_id := gs.p1_hat if player_id == 1 else gs.p2_hat
	_preview_player.set_hat(player_id, hat_id)


func _sync_preview_toon_presets() -> void:
	if _preview_gs:
		_preview_gs.p1_toon_preset = ToonPresets.STANDARD
		_preview_gs.p2_toon_preset = ToonPresets.STANDARD
	if _preview_player and _preview_player.has_method("set_toon_preset"):
		_preview_player.set_toon_preset(1, ToonPresets.STANDARD)
		_preview_player.set_toon_preset(2, ToonPresets.STANDARD)


func _apply_hat_change_animated(new_hat_id: int, direction: int) -> void:
	_set_current_hat(new_hat_id)
	_hat_name_label.text = HatData.get_hat_name(new_hat_id)
	if _active_section != Section.SKIN:
		_sync_preview_hat_for_player(_editing_player)
		return
	_start_hat_slide_preview(_editing_player, new_hat_id, direction)


func _start_hat_slide_preview(player_id: int, new_hat_id: int, direction: int) -> void:
	_finish_hat_slide_immediate()
	var pc := _preview_player as PlayerController
	if pc == null:
		_sync_preview_hat_for_player(player_id)
		return

	var is_p1 := player_id == 1
	var parts: Dictionary = pc.p1_parts if is_p1 else pc.p2_parts
	if not parts.has("hat_mount"):
		_sync_preview_hat_for_player(player_id)
		return
	var mount: Node3D = parts["hat_mount"]
	_update_hat_slide_screen_bounds(mount)

	var old_node: Node3D = pc._p1_hat_node if is_p1 else pc._p2_hat_node
	if is_p1:
		pc._p1_hat_node = null
	else:
		pc._p2_hat_node = null
	parts["hat_meshes"] = []

	var new_node: Node3D = null
	if new_hat_id != HatData.HAT_NONE:
		new_node = HatFactory.create_hat(new_hat_id)
		if new_node:
			mount.add_child(new_node)
			new_node.position = Vector3(
				float(direction) * _hat_slide_offscreen_dist,
				0.0,
				HAT_SLIDE_INCOMING_Z,
			)

	if old_node and is_instance_valid(old_node):
		old_node.position = Vector3.ZERO
		_set_hat_slide_node_visible(old_node, true)

	if new_node and is_instance_valid(new_node):
		_set_hat_slide_node_visible(new_node, true)

	if old_node == null and new_node == null:
		_sync_preview_hat_for_player(player_id)
		return

	_hat_slide_active = true
	_hat_slide_t = 0.0
	_hat_slide_dir = direction
	_hat_slide_player_id = player_id
	_hat_slide_target_id = new_hat_id
	_hat_slide_old = old_node
	_hat_slide_new = new_node


func _hat_slide_enter_weight(u: float) -> float:
	# 画面外から勢いよく飛び込み、装着位置で減速
	return 1.0 - pow(1.0 - u, HAT_SLIDE_ENTER_EASE_POW)


func _hat_slide_exit_weight(u: float) -> float:
	# 前半で素早く画面外へ（入りより先に抜ける）
	return pow(u, HAT_SLIDE_EXIT_EASE_POW)


func _update_hat_slide_screen_bounds(mount: Node3D) -> void:
	_hat_slide_offscreen_dist = _compute_hat_slide_offscreen_x(mount)


func _compute_hat_slide_offscreen_x(mount: Node3D) -> float:
	if mount == null or not _preview_camera or not _sub_viewport:
		return HAT_SLIDE_OFFSCREEN_X
	var vp_size := _sub_viewport.size
	if vp_size.x < 16 or vp_size.y < 16:
		return HAT_SLIDE_OFFSCREEN_X
	var screen_y := float(vp_size.y) * 0.32
	var pad := HAT_SLIDE_SCREEN_PAD_PX
	var left_x := _hat_slide_local_x_at_screen(mount, pad, screen_y)
	var right_x := _hat_slide_local_x_at_screen(
		mount,
		float(vp_size.x) * HAT_SLIDE_SCREEN_EDGE_X_FRAC,
		screen_y,
	)
	var edge := maxf(left_x, right_x)
	if edge < 0.01:
		return HAT_SLIDE_OFFSCREEN_X
	return edge + HAT_SLIDE_MESH_MARGIN + HAT_SLIDE_EXIT_OVERSHOOT


func _hat_slide_local_x_at_screen(mount: Node3D, screen_x: float, screen_y: float) -> float:
	var cam := _preview_camera
	var ray_o := cam.project_ray_origin(Vector2(screen_x, screen_y))
	var ray_d := cam.project_ray_normal(Vector2(screen_x, screen_y))
	var plane_n := -cam.global_transform.basis.z.normalized()
	var denom := plane_n.dot(ray_d)
	if absf(denom) < 1e-6:
		return 0.0
	var t := plane_n.dot(mount.global_position - ray_o) / denom
	if t <= 0.0:
		return 0.0
	var hit := ray_o + ray_d * t
	return absf(mount.to_local(hit).x)


func _set_hat_slide_node_visible(node: Node3D, visible: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.visible = visible


func _process_hat_slide(dt: float) -> void:
	if not _hat_slide_active:
		return
	_hat_slide_t += dt
	var u := clampf(_hat_slide_t / HAT_SLIDE_DURATION, 0.0, 1.0)
	var enter_u := clampf(
		(u - HAT_SLIDE_ENTER_DELAY_FRAC) / (1.0 - HAT_SLIDE_ENTER_DELAY_FRAC),
		0.0,
		1.0,
	)
	var enter_w := _hat_slide_enter_weight(enter_u)
	var exit_w := _hat_slide_exit_weight(u)
	var off := _hat_slide_offscreen_dist
	var dir_f := float(_hat_slide_dir)
	var enter_x := lerpf(dir_f * off, 0.0, enter_w)
	var exit_x := lerpf(0.0, -dir_f * off, exit_w)
	if _hat_slide_old and is_instance_valid(_hat_slide_old):
		_hat_slide_old.position.x = exit_x
	if _hat_slide_new and is_instance_valid(_hat_slide_new):
		_hat_slide_new.position.x = enter_x
		_hat_slide_new.position.z = lerpf(HAT_SLIDE_INCOMING_Z, 0.0, enter_w)
	if u >= 1.0:
		_finish_hat_slide()


func _finish_hat_slide() -> void:
	if not _hat_slide_active:
		return
	if _hat_slide_old and is_instance_valid(_hat_slide_old):
		_hat_slide_old.queue_free()
	if _hat_slide_new and is_instance_valid(_hat_slide_new):
		_hat_slide_new.queue_free()
	var player_id := _hat_slide_player_id
	var hat_id := _hat_slide_target_id
	_hat_slide_active = false
	_hat_slide_old = null
	_hat_slide_new = null
	_hat_slide_t = 0.0
	if _preview_player and _preview_player.has_method("set_hat"):
		_preview_player.set_hat(player_id, hat_id)


func _finish_hat_slide_immediate() -> void:
	if not _hat_slide_active:
		return
	if _hat_slide_old and is_instance_valid(_hat_slide_old):
		_hat_slide_old.queue_free()
	if _hat_slide_new and is_instance_valid(_hat_slide_new):
		_hat_slide_new.queue_free()
	var player_id := _hat_slide_player_id
	_hat_slide_active = false
	_hat_slide_old = null
	_hat_slide_new = null
	_hat_slide_t = 0.0
	_sync_preview_hat_for_player(player_id)

func _get_current_hat() -> int:
	var gs := QuizManager.game_state
	return gs.p1_hat if _editing_player == 1 else gs.p2_hat

func _set_current_hat(hat_id: int) -> void:
	var gs := QuizManager.game_state
	if _editing_player == 1:
		gs.p1_hat = hat_id
	else:
		gs.p2_hat = hat_id
	PlayerSkinStore.set_hat(_editing_player, hat_id)

func _on_back_pressed() -> void:
	if _back_to_menu_in_progress:
		return
	PlayerSkinStore.flush()
	if embedded_mode:
		request_close.emit()
		return
	_back_to_menu_in_progress = true
	_stop_preview_wall_speed_emotes()
	_hold_customize_frame_before_scene_change()
	get_tree().change_scene_to_file("res://ui/main_menu.tscn")


func _prepare_embedded_close() -> void:
	_back_to_menu_in_progress = true
	_stop_preview_wall_speed_emotes()
	PlayerSkinStore.flush()
	_is_open = false
	_finish_hat_slide_immediate()
	_cleanup_emote_preview()
	if _cust_world_root:
		_cust_world_root.visible = false
	if _menu_preview:
		_menu_preview.exit_customize_mode()


## メニュー起動時に一度だけ呼ばれ、共有ワールドへカスタマイズ用キャラ等を事前構築する。
## 開くたびの生成ヒッチを避けるため、ここで重い PlayerController を作っておく。
func setup_embedded(menu_preview: MenuWallBackgroundPreview) -> void:
	_menu_preview = menu_preview
	if _menu_preview:
		_sub_viewport = _menu_preview.get_shared_viewport()
		_preview_camera = _menu_preview.get_camera()
	reload_wall_speed_camera_settings()
	_build_embedded_world()


func _build_embedded_world() -> void:
	if not _sub_viewport or _cust_world_root:
		return
	_cust_world_root = Node3D.new()
	_cust_world_root.name = "CustomizePreviewRoot"
	_cust_world_root.visible = false
	_sub_viewport.add_child(_cust_world_root)

	_skin_front_spot = SpotLight3D.new()
	_skin_front_spot.name = "SkinFrontSpot"
	_skin_front_spot.visible = false
	_skin_front_spot.light_color = Color(1.0, 0.98, 0.94)
	_skin_front_spot.light_energy = 1.05
	_skin_front_spot.shadow_enabled = false
	_skin_front_spot.spot_range = 14.0
	_skin_front_spot.spot_angle = 58.0
	_skin_front_spot.spot_angle_attenuation = 0.55
	_cust_world_root.add_child(_skin_front_spot)

	_preview_gs = QuizGameState.new()
	_preview_gs.game_state = Constants.STATE_PLAYING
	_preview_gs.num_players = 2
	_preview_gs.p1_alive = true
	_preview_gs.p2_alive = true
	_preview_gs.player_x = PREVIEW_PLAYER_P1_X
	_preview_gs.player_y = 0.0
	_preview_gs.player_z = 0.0
	_preview_gs.player2_x = PREVIEW_PLAYER_P2_X
	_preview_gs.player2_y = 0.0
	_preview_gs.player2_z = 0.0
	_preview_gs.world_scroll_z = 0.0
	_preview_gs._active_wall_speed = _belt_visual_speed

	_preview_player = Node3D.new()
	_preview_player.set_script(PLAYER_CONTROLLER_SCRIPT)
	_cust_world_root.add_child(_preview_player)

	var gm := QuizManager.game_state
	_preview_rig_slots = [gm.p1_emote_slots.duplicate(), gm.p2_emote_slots.duplicate()]
	# P2 の体を先に作っておく。作る前に帽子を付けると何もせずに終わり、最初に開いたとき P2 が帽子なしで出る。
	if _preview_player.has_method("_sync_player_model_count"):
		_preview_player.call("_sync_player_model_count", _preview_gs)
	if _preview_player.has_method("set_hat"):
		_preview_player.set_hat(1, gm.p1_hat)
		_preview_player.set_hat(2, gm.p2_hat)
	_sync_preview_toon_presets()

	_emote_preview_holder = Node3D.new()
	_emote_preview_holder.name = "EmotePreviewHolder"
	_emote_preview_holder.visible = false
	_cust_world_root.add_child(_emote_preview_holder)


func prepare_embedded_open() -> void:
	_back_to_menu_in_progress = false
	if embedded_mode:
		_is_open = true
		if _cust_world_root:
			_cust_world_root.visible = true
		if _menu_preview:
			_menu_preview.enter_customize_mode()
		_editing_player = 1
		_preview_cam_tab_transition_active = true
		_refresh_all_labels()
		_set_section(Section.WALL_SPEED)
		return


func _hold_customize_frame_before_scene_change() -> void:
	if not _sub_viewport:
		SceneTransition.hold_color()
		return
	var viewport_texture: ViewportTexture = _sub_viewport.get_texture()
	if not viewport_texture:
		SceneTransition.hold_color()
		return
	var frame_image: Image = viewport_texture.get_image()
	if frame_image.is_empty():
		SceneTransition.hold_color()
		return
	SceneTransition.hold_image_texture(ImageTexture.create_from_image(frame_image))

func _read_emote_keys_pressed(slots_p1: Array, slots_p2: Array, num_players: int) -> Vector2i:
	var emote_p1 := 0
	var emote_p2 := 0
	if Input.is_key_pressed(KEY_1) and slots_p1.size() > 0:
		emote_p1 = int(slots_p1[0])
	elif Input.is_key_pressed(KEY_2) and slots_p1.size() > 1:
		emote_p1 = int(slots_p1[1])
	elif Input.is_key_pressed(KEY_3) and slots_p1.size() > 2:
		emote_p1 = int(slots_p1[2])
	if num_players >= 2:
		if (Input.is_key_pressed(KEY_8) or Input.is_key_pressed(KEY_KP_7)) and slots_p2.size() > 0:
			emote_p2 = int(slots_p2[0])
		elif (Input.is_key_pressed(KEY_9) or Input.is_key_pressed(KEY_KP_8)) and slots_p2.size() > 1:
			emote_p2 = int(slots_p2[1])
		elif (Input.is_key_pressed(KEY_0) or Input.is_key_pressed(KEY_KP_9)) and slots_p2.size() > 2:
			emote_p2 = int(slots_p2[2])
	return Vector2i(emote_p1, emote_p2)


func _stop_preview_wall_speed_emotes() -> void:
	if not _preview_gs:
		return
	_preview_gs.p1_emote = 0
	_preview_gs.p2_emote = 0
	var pc := _preview_player as PlayerController
	if pc:
		pc._p1_rig.stop_all()
		pc._p2_rig.stop_all()
	if _preview_player and _preview_player.has_method("update_from_state"):
		_preview_player.update_from_state(_preview_gs)


func _poll_preview_emote_inputs() -> void:
	if not _preview_gs:
		return
	var gm := QuizManager.game_state
	var pressed := _read_emote_keys_pressed(
		gm.p1_emote_slots,
		gm.p2_emote_slots,
		_preview_gs.num_players,
	)
	if Input.is_key_pressed(KEY_SPACE):
		_stop_preview_wall_speed_emotes()
		return
	if pressed.x > 0 and _preview_gs.p1_alive and _preview_gs.player_vel_y == 0.0:
		_preview_gs.p1_emote = pressed.x
	if pressed.y > 0 and _preview_gs.p2_alive and _preview_gs.player2_vel_y == 0.0:
		_preview_gs.p2_emote = pressed.y


func _force_preview_player_facing_away() -> void:
	var pc := _preview_player as PlayerController
	if not pc:
		return
	if pc.p1_parts.has("pelvis"):
		var pelvis := pc.p1_parts["pelvis"] as Node3D
		if pelvis:
			pelvis.rotation.y = PI
	if pc.p2_parts.has("pelvis"):
		var p2_pelvis := pc.p2_parts["pelvis"] as Node3D
		if p2_pelvis:
			p2_pelvis.rotation.y = PI

func _update_preview_debris_near_camera() -> void:
	if embedded_mode:
		# 共有ワールドの破片はメニュー側が管理する
		return
	if not _sub_viewport or not _preview_camera:
		return
	for child in _sub_viewport.get_children():
		if child is RigidBody3D:
			var body := child as RigidBody3D
			if body.get_meta("preview_door_shard", false):
				var d_far := body.global_position.distance_to(_preview_camera.global_position)
				if d_far > 48.0 or body.global_position.y < PREVIEW_DEBRIS_Y_KILL:
					body.queue_free()
				continue
			if body.global_position.y < PREVIEW_DEBRIS_Y_KILL:
				body.queue_free()
				continue
			var dist := body.global_position.distance_to(_preview_camera.global_position)
			if dist <= PREVIEW_DEBRIS_FADE_START_DIST:
				var t := clampf(
					(dist - PREVIEW_DEBRIS_KILL_DIST) / maxf(0.001, PREVIEW_DEBRIS_FADE_START_DIST - PREVIEW_DEBRIS_KILL_DIST),
					0.0,
					1.0,
				)
				var visual_scale: float = maxf(PREVIEW_DEBRIS_SCALE_FLOOR, t)
				for mesh_child in body.get_children():
					if mesh_child is MeshInstance3D:
						(mesh_child as MeshInstance3D).scale = Vector3.ONE * visual_scale
			if dist <= PREVIEW_DEBRIS_KILL_DIST:
				body.queue_free()


func _schedule_preview_debris_free(body: RigidBody3D, lifetime_sec: float) -> void:
	if not body:
		return
	get_tree().create_timer(lifetime_sec).timeout.connect(func() -> void:
		if is_instance_valid(body):
			body.queue_free()
	)


func _create_preview_merge_silhouette() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(8.0, 5.5, 0.4)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.35, 0.5, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = mat
	mi.mesh = box
	mi.visible = false
	return mi


func _remove_preview_merge_slots_at(idx: int) -> void:
	if idx < _merge_anims.size():
		_merge_anims.remove_at(idx)
	if idx < _merge_started.size():
		_merge_started.remove_at(idx)
	if idx < _merge_left_sils.size():
		_merge_left_sils.remove_at(idx)
	if idx < _merge_right_sils.size():
		_merge_right_sils.remove_at(idx)


func _process_preview_wall_merge(dt: float) -> void:
	if embedded_mode:
		return
	if _active_section == Section.EMOTE or _active_section == Section.SKIN:
		return
	var total: int = _preview_walls.size()
	if total == 0:
		return

	var all_started := true
	for ms in _merge_started:
		if not ms:
			all_started = false
			break
	if not all_started:
		_merge_timer += dt
		while _merge_timer >= PREVIEW_MERGE_INTERVAL_SEC:
			var found_next := false
			for search_i in range(total):
				if search_i >= _merge_started.size():
					break
				if not _merge_started[search_i]:
					_merge_started[search_i] = true
					if search_i < _merge_anims.size():
						_merge_anims[search_i]["phase"] = 1
						_merge_anims[search_i]["started"] = true
						_merge_anims[search_i]["timer"] = 0.0
					if search_i < _merge_left_sils.size():
						_merge_left_sils[search_i].visible = true
						_merge_right_sils[search_i].visible = true
					found_next = true
					break
			if not found_next:
				break
			_merge_timer -= PREVIEW_MERGE_INTERVAL_SEC

	for i in range(_merge_anims.size()):
		if i >= _preview_walls.size():
			continue
		var wall: Node3D = _preview_walls[i]
		if not is_instance_valid(wall):
			continue
		var anim: Dictionary = _merge_anims[i]
		if not anim.get("started", false):
			continue

		var phase: int = int(anim.get("phase", 0))
		var t_val: float = float(anim.get("timer", 0.0))
		t_val += dt
		anim["timer"] = t_val

		if phase == 1:
			var prog: float = clampf(t_val / PREVIEW_MERGE_SLIDE_DURATION, 0.0, 1.0)
			var eased: float = 1.0 - pow(1.0 - prog, 5.0)
			var x_offset: float = PREVIEW_MERGE_SLIDE_START_X * (1.0 - eased)
			if i < _merge_left_sils.size():
				_merge_left_sils[i].position.x = -x_offset
				_merge_right_sils[i].position.x = x_offset

			if prog >= 1.0:
				anim["phase"] = 2
				anim["timer"] = 0.0
				if i < _merge_left_sils.size():
					_merge_left_sils[i].visible = false
					_merge_right_sils[i].visible = false
				wall.visible = true
				wall.scale = Vector3(1.15, 1.15, 1.15)
				_spawn_preview_merge_sparks_on_wall(wall)

		elif phase == 2:
			var prog2: float = clampf(t_val / PREVIEW_MERGE_FLASH_DURATION, 0.0, 1.0)
			var eased2: float = 1.0 - pow(1.0 - prog2, 2.0)
			var sc: float = lerpf(1.15, 1.0, eased2)
			wall.scale = Vector3(sc, sc, sc)
			if prog2 >= 1.0:
				anim["phase"] = 3
				wall.scale = Vector3.ONE


## 合体火花・フラッシュを壁ノードに親付けする（SubViewport 内で global_position がずれるのを避ける）
func _spawn_preview_merge_sparks_on_wall(wall: Node3D) -> void:
	if not wall or not is_instance_valid(wall):
		return
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1.0))
	curve.add_point(Vector2(1.0, 0.0))

	var sparks := CPUParticles3D.new()
	sparks.amount = GraphicsQuality.particle_amount(55, GameManager.graphics_quality)
	sparks.lifetime = 0.75
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.randomness = 1.0
	sparks.local_coords = false
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	sparks.emission_box_extents = Vector3(0.5, 2.0, 0.5)
	sparks.direction = Vector3(0.0, 1.0, 0.0)
	sparks.spread = 180.0
	sparks.initial_velocity_min = 7.0
	sparks.initial_velocity_max = 18.0
	sparks.gravity = Vector3(0, -25.0, 0)
	sparks.damping_min = 5.0
	sparks.damping_max = 10.0
	sparks.scale_amount_min = 1.0
	sparks.scale_amount_max = 2.2
	sparks.scale_amount_curve = curve

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(1.5, 1.0, 0.6, 1.0)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	var mesh := QuadMesh.new()
	mesh.material = mat
	sparks.mesh = mesh
	wall.add_child(sparks)
	sparks.position = Vector3(0.0, 2.5, 0.0)
	sparks.emitting = true

	var flash := CPUParticles3D.new()
	flash.amount = GraphicsQuality.particle_amount(1, GameManager.graphics_quality)
	flash.lifetime = 0.22
	flash.one_shot = true
	flash.gravity = Vector3.ZERO
	flash.local_coords = false
	flash.scale_amount_min = 7.0
	flash.scale_amount_max = 7.0
	flash.scale_amount_curve = curve
	var mat_flash := StandardMaterial3D.new()
	mat_flash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_flash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_flash.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat_flash.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat_flash.albedo_color = Color(1.2, 1.0, 0.8, 0.75)
	mat_flash.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	var mesh_flash := QuadMesh.new()
	mesh_flash.material = mat_flash
	flash.mesh = mesh_flash
	wall.add_child(flash)
	flash.position = Vector3(0.0, 2.5, 0.0)
	flash.emitting = true

	var tw_s := create_tween()
	tw_s.tween_callback(func() -> void:
		if is_instance_valid(sparks):
			sparks.queue_free()
	).set_delay(2.4)
	var tw_f := create_tween()
	tw_f.tween_callback(func() -> void:
		if is_instance_valid(flash):
			flash.queue_free()
	).set_delay(1.9)


func _replenish_preview_walls_after_emote() -> void:
	if embedded_mode:
		return
	_merge_timer = 0.0
	var start_z := 8.0 - WALL_SPACING * 2
	for idx in range(3):
		_spawn_preview_wall(start_z + float(idx) * WALL_SPACING)


func _explode_preview_walls_for_emote() -> void:
	if embedded_mode:
		return
	for i in range(_preview_walls.size() - 1, -1, -1):
		var w: Node3D = _preview_walls[i]
		if is_instance_valid(w):
			_preview_spawn_wall_debris_pieces(w)
			w.queue_free()
	_preview_walls.clear()
	_merge_left_sils.clear()
	_merge_right_sils.clear()
	_merge_anims.clear()
	_merge_started.clear()
	_merge_timer = 0.0


## スキン／エモートタブへ入ったときの強い散り方（崖到達時の壁破砕は quiz_wall.gd の shatter_wall に統一）。
func _preview_spawn_wall_debris_pieces(wall: Node3D) -> void:
	if not wall or not is_instance_valid(wall):
		return
	var mesh_nodes: Array[MeshInstance3D] = []
	for n in wall.find_children("*", "MeshInstance3D", true, false):
		mesh_nodes.append(n as MeshInstance3D)

	for src_mesh in mesh_nodes:
		if not src_mesh.visible:
			continue
		var box_mesh := src_mesh.mesh as BoxMesh
		if not box_mesh:
			continue
		var piece := RigidBody3D.new()
		piece.mass = 1.55
		piece.gravity_scale = 0.76
		piece.linear_damp = 0.018
		piece.angular_damp = 0.045
		piece.collision_layer = 0
		piece.collision_mask = 0
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box_mesh.size
		col.shape = shape
		piece.add_child(col)
		var mesh_inst := MeshInstance3D.new()
		var mesh_copy := BoxMesh.new()
		mesh_copy.size = box_mesh.size
		mesh_inst.mesh = mesh_copy
		if src_mesh.material_override:
			mesh_inst.material_override = src_mesh.material_override.duplicate()
		elif box_mesh.material:
			mesh_inst.material_override = box_mesh.material.duplicate()
		piece.add_child(mesh_inst)
		_sub_viewport.add_child(piece)
		piece.global_transform = src_mesh.global_transform
		piece.apply_central_impulse(
			Vector3(randf_range(-92.0, 92.0), randf_range(62.0, 158.0), randf_range(-62.0, 188.0))
		)
		piece.apply_torque_impulse(
			Vector3(randf_range(-138.0, 138.0), randf_range(-138.0, 138.0), randf_range(-138.0, 138.0))
		)
		_schedule_preview_debris_free(piece, PREVIEW_DEBRIS_LIFETIME_SEC)


func _spawn_preview_wall(z_pos: float) -> void:
	if embedded_mode:
		return
	var dummy_quiz := QuizItem.new()
	dummy_quiz.q = "プレビュー"
	dummy_quiz.c = ["A", "B"]
	var wall: Node3D = WALL_SCENE.instantiate()
	wall.position.z = z_pos
	wall.visible = false
	wall.scale = Vector3.ONE
	_sub_viewport.add_child(wall)
	if wall.has_method("set_quiz"):
		wall.set_quiz(dummy_quiz, 2)

	var sil_l := _create_preview_merge_silhouette()
	wall.add_child(sil_l)
	sil_l.position = Vector3(-PREVIEW_MERGE_SLIDE_START_X, 2.75, 0)
	sil_l.visible = false

	var sil_r := _create_preview_merge_silhouette()
	wall.add_child(sil_r)
	sil_r.position = Vector3(PREVIEW_MERGE_SLIDE_START_X, 2.75, 0)
	sil_r.visible = false

	_preview_walls.append(wall)
	_merge_left_sils.append(sil_l)
	_merge_right_sils.append(sil_r)
	_merge_anims.append({"phase": 0, "timer": 0.0, "started": false})
	_merge_started.append(false)

func _drop_wall_into_ocean(wall: Node3D) -> void:
	if not wall or not is_instance_valid(wall):
		return
	# 壁は position.z 増加方向(奥→手前=カメラ側)へ進むため、+Z がキャラクターから
	# 遠ざかる向き(手前へ抜けていく方向)。既存の break_door 演出と同じ向き。
	if wall.has_method("shatter_wall"):
		wall.shatter_wall(1.0)

func _setup_conveyor_extras() -> void:
	var floor_length := 144.0
	var floor_center_z := -64.0
	var half_len := floor_length * 0.5
	var front_z := floor_center_z + half_len
	var top_front_contact_z := floor_center_z + half_len
	var roller_center_y := FLOOR_TOP_Y - CONVEYOR_ROLLER_RADIUS

	var floor_body := StaticBody3D.new()
	var floor_col := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(24.0, 0.5, floor_length)
	floor_col.shape = floor_shape
	floor_body.add_child(floor_col)
	floor_body.position = Vector3(0, FLOOR_TOP_Y - 0.25, floor_center_z)
	_sub_viewport.add_child(floor_body)

	var roller_mesh := CylinderMesh.new()
	roller_mesh.top_radius = CONVEYOR_ROLLER_RADIUS
	roller_mesh.bottom_radius = CONVEYOR_ROLLER_RADIUS
	roller_mesh.height = CONVEYOR_ROLLER_LENGTH
	roller_mesh.radial_segments = 64
	_conveyor_roller_front_material = ShaderMaterial.new()
	_conveyor_roller_front_material.shader = CONVEYOR_FLOOR_SHADER
	_conveyor_roller_front_material.set_shader_parameter("scroll_z", 0.0)
	_conveyor_roller_front_material.set_shader_parameter("scroll_sign", -1.0)
	_conveyor_roller_front_material.set_shader_parameter("roller_mode", 1.0)
	_conveyor_roller_front_material.set_shader_parameter("roller_radius", CONVEYOR_ROLLER_RADIUS)
	_conveyor_roller_front_material.set_shader_parameter("roller_contact_z", top_front_contact_z)
	_conveyor_roller_front_material.set_shader_parameter("roller_arc_sign", 1.0)
	_conveyor_roller_front_material.set_shader_parameter("base_color", CONVEYOR_BELT_BASE_COLOR)
	_conveyor_roller_front_material.set_shader_parameter("stripe_color", CONVEYOR_BELT_STRIPE_COLOR)
	_conveyor_roller_front_material.set_shader_parameter("side_color", CONVEYOR_BELT_SIDE_COLOR)
	StageMaterialsScript.belt_detail(_conveyor_roller_front_material, GameManager.graphics_quality)
	var roller_front := MeshInstance3D.new()
	roller_front.mesh = roller_mesh
	roller_front.material_override = _conveyor_roller_front_material
	roller_front.rotation = Vector3(0.0, 0.0, PI * 0.5)
	roller_front.position = Vector3(0.0, roller_center_y, front_z)
	_sub_viewport.add_child(roller_front)

	var return_mesh := BoxMesh.new()
	return_mesh.size = Vector3(CONVEYOR_ROLLER_LENGTH, CONVEYOR_RETURN_BELT_THICKNESS, 8.0)
	var return_belt := MeshInstance3D.new()
	return_belt.mesh = return_mesh
	_conveyor_return_material = ShaderMaterial.new()
	_conveyor_return_material.shader = CONVEYOR_FLOOR_SHADER
	_conveyor_return_material.set_shader_parameter("scroll_z", 0.0)
	_conveyor_return_material.set_shader_parameter("scroll_sign", 1.0)
	_conveyor_return_material.set_shader_parameter("base_color", CONVEYOR_BELT_BASE_COLOR)
	_conveyor_return_material.set_shader_parameter("stripe_color", CONVEYOR_BELT_STRIPE_COLOR)
	_conveyor_return_material.set_shader_parameter("side_color", CONVEYOR_BELT_SIDE_COLOR)
	StageMaterialsScript.belt_detail(_conveyor_return_material, GameManager.graphics_quality)
	return_belt.material_override = _conveyor_return_material
	return_belt.position = Vector3(0.0, roller_center_y - CONVEYOR_ROLLER_RADIUS, front_z - 4.0)
	_sub_viewport.add_child(return_belt)

	var rails := preload("res://scripts/world/conveyor_rails.gd").new()
	rails.name = "ConveyorRunningRails"
	_sub_viewport.add_child(rails)
	rails.build(floor_center_z, floor_length, FLOOR_TOP_Y)

## 練習（コース⑤）の画面のコーチが光らせる部品（docs/new_tutorial/phase8_design.md 1.2）。なければ null。
##   タブ：&"tab_wall"・&"tab_skin"・&"tab_emote"　スキン：&"skin_players"（プレイヤー１・２）・&"skin_hat"（◀ 名前 ▶）・
##   &"preview"（左のプレビュー。右ドラッグ・ホイール）　エモート：&"emote_slots"（枠 1・2・3）・&"emote_slot1"・&"emote_grid"（踊りの一覧）
##   壁速度：&"wall_mode"（自動／手動の表示）・&"wall_slider"・&"wall_reset"（自動モードに戻す）　&"done"（✓ 決定して戻る）
func practice_coach_target(id: StringName) -> Control:
	match id:
		&"tab_wall":
			return _section_buttons.get(Section.WALL_SPEED) as Control
		&"tab_skin":
			return _section_buttons.get(Section.SKIN) as Control
		&"tab_emote":
			return _section_buttons.get(Section.EMOTE) as Control
		&"skin_players":
			return _skin_player_btn_p1.get_parent() as Control if _skin_player_btn_p1 else null
		&"skin_hat":
			return _hat_prev_button.get_parent() as Control if _hat_prev_button else null
		&"preview":
			return _preview_input_catcher
		&"emote_slots":
			return _emote_slot_btns[0].get_parent() as Control if not _emote_slot_btns.is_empty() else null
		&"emote_slot1":
			return _emote_slot_btns[0] if not _emote_slot_btns.is_empty() else null
		&"emote_grid":
			return _emote_grid
		&"wall_mode":
			return _mode_label
		&"wall_slider":
			return _speed_slider
		&"wall_reset":
			return _wall_reset_button
		&"done":
			return _back_button
	return null


## いま開いているタブ（&"wall"・&"skin"・&"emote"）。練習の案内が待つ。
func practice_section() -> StringName:
	match _active_section:
		Section.SKIN:
			return &"skin"
		Section.EMOTE:
			return &"emote"
	return &"wall"


## 壁の速さを戻す（練習の 5-4 で、試したあと元の設定へ）。override が 0 以下なら『自動モードに戻す』と同じ、正ならその速さの手動。
func practice_set_wall_speed(override: float) -> void:
	if override <= 0.0:
		_on_reset_pressed()
		return
	var value := clampf(override, GameTuning.WALL_SPEED_SLIDER_MIN, GameTuning.WALL_SPEED_SLIDER_MAX)
	_speed_slider.set_value_no_signal(value)
	_on_speed_changed(value)
