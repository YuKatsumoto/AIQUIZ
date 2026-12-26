extends Node

## 2人プレイで、2人ともママチャリ（シークレットの乗り物）に乗ったときを、本番の試合の画面で確かめる。
##   2人とも乗る → それぞれのジャンプのキーで、その人のベルだけが鳴る
##   → 2人目が壁にぶつかると、2人目の自転車だけが凹む
##   → 2人目が脱落すると、2人目の自転車だけが転がり、1人目は乗り続ける
## 解放の記録とスキンの保存先はテスト用に差し替え、終わったら元に戻す。ウィンドウありで流す：
##   Godot --path . --resolution 1280x720 --script tests/mamachari_duo_bootstrap.gd --fixed-fps 60
## 組み方は tests/mamachari_ride_runtime.gd と同じ（状態はテストが手で動かす）。

const OUT := "res://artifacts/mamachari_ride/"
const SIZE := Vector2i(1280, 720)
const UNLOCKS := "user://mamachari_duo_unlocks.json"
const SKINS := "user://mamachari_duo_skins.json"
const SETTINGS := "user://mamachari_duo_settings.json"

var _failures: Array[String] = []
var _saved := {}
var gs: QuizGameState
var world: Node
var player: PlayerController


func _ready() -> void:
	call_deferred("run")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
		push_error(message)


func run() -> void:
	# ママチャリは廃止中（RideData.retired）。このテストのあいだだけ戻して、作ったものが動くことを確かめる。
	RideData.retired = []
	get_tree().root.size = SIZE
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	AudioServer.set_bus_mute(0, true)
	_saved = {"settings": GameManager.settings_path, "unlocks": UnlockStore.path, "skins": PlayerSkinStore.path,
		"state": QuizManager.game_state, "analytics": QuizManager.player_analytics}
	GameManager.settings_path = SETTINGS
	UnlockStore.path = UNLOCKS
	PlayerSkinStore.path = SKINS
	UnlockStore.reset_memory()
	PlayerSkinStore.reset_memory()
	QuizManager.player_analytics = null

	var helper: Node = load("res://tests/hp_unit.gd").new()
	gs = helper.fixture(2, Constants.MODE_ENDLESS)
	gs.current_index = 3
	gs.current_wall_index = 3
	gs.load_current_quiz()
	gs.skip_start_helicopter_arrival = true
	UnlockStore.unlock(UnlockStore.MAMACHARI)
	PlayerSkinStore.set_ride(1, RideData.RIDE_MAMACHARI)
	PlayerSkinStore.set_ride(2, RideData.RIDE_MAMACHARI)
	PlayerSkinStore.apply_to_state(gs)
	_check(gs.p1_ride == RideData.RIDE_MAMACHARI and gs.p2_ride == RideData.RIDE_MAMACHARI, "both players select the ride")
	QuizManager.game_state = gs
	world = (load("res://scenes/game_world.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	world.set("_replay_mode", true)
	player = world.get_node("Player") as PlayerController
	player.prepare_for_loading(gs)
	gs.game_state = Constants.STATE_FLYOVER
	gs.flyover_total_walls = 25
	await _frames(90)
	gs.game_state = Constants.STATE_PLAYING
	gs.world_scroll_z = 100.0
	gs.player_z = 100.0
	gs.player2_z = 100.0
	gs.player_x = 2.0
	gs.player2_x = -2.0
	gs.player_y = 0.0
	gs.player2_y = 0.0
	await _frames(60)

	var rig1 := _rig(1)
	var rig2 := _rig(2)
	_check(rig1 != null and rig1.visible and rig2 != null and rig2.visible, "both bikes appear")
	if rig1 == null or rig2 == null:
		_finish()
		return
	_check(rig1 != rig2 and rig2.get_parent() == player.p2_container, "each player has their own bike")
	_check(absf(rig2.global_position.x - (-2.0)) < 0.05 and absf(rig1.global_position.x - 2.0) < 0.05, "each bike is under its rider")
	await _shot("20_duo_riding")

	# ベル：それぞれのジャンプのキーで、その人のベルだけ
	var rings: Array = []
	var on_sfx := func(cue: StringName) -> void:
		if cue == &"bike_bell":
			rings.append(cue)
	AudioManager.sfx_played.connect(on_sfx)
	world.set("_replay_mode", false)
	world.call("_ring_ride_bells", false, true, false)
	world.set("_replay_mode", true)
	var bell1 := 0.0
	var bell2 := 0.0
	for i: int in range(10):
		await get_tree().process_frame
		bell1 = maxf(bell1, rig1.bell)
		bell2 = maxf(bell2, rig2.bell)
	_check(rings.size() == 1 and bell2 > 0.9 and is_zero_approx(bell1), "player 2's jump key rings only player 2's bell")
	await _frames(30)
	world.set("_replay_mode", false)
	world.call("_ring_ride_bells", false, false, false)
	world.call("_ring_ride_bells", true, false, false)
	world.set("_replay_mode", true)
	bell1 = 0.0
	bell2 = 0.0
	for i: int in range(10):
		await get_tree().process_frame
		bell1 = maxf(bell1, rig1.bell)
		bell2 = maxf(bell2, rig2.bell)
	_check(bell1 > 0.9 and is_zero_approx(bell2), "player 1's jump key rings only player 1's bell")
	AudioManager.sfx_played.disconnect(on_sfx)
	await _frames(30)

	# 2人目が壁にぶつかる：2人目の自転車だけが凹む
	var duration := QuizGameState.DAMAGE_FLASH_DURATION
	for i: int in range(int(duration * 60.0)):
		gs.p2_damage_time = maxf(0.0, duration - float(i) / 60.0)
		await get_tree().process_frame
	gs.p2_damage_time = 0.0
	rig2.damage.flush()
	_check(rig2.damage.wall_hits == 1 and rig1.damage.wall_hits == 0, "only the bike that hit the wall is dented")
	_check(rig2.damage.max_displacement(&"Basket") > 0.02 and is_zero_approx(rig1.damage.max_displacement(&"Basket")), "the other bike's basket is untouched")
	_check(rig1.part(&"Basket") != null and (rig1.part(&"Basket") as MeshInstance3D).mesh != (rig2.part(&"Basket") as MeshInstance3D).mesh, "the two bikes do not share a dented mesh")
	await _frames(60)

	# 2人目が脱落：2人目の自転車だけが転がり、1人目は乗り続ける
	gs._set_player_hp(2, 0)
	gs.p2_alive = false
	gs.p2_wall_impact = true
	gs.player2_game_over_timer = 0.001
	await _frames(14)
	var wrecks: Array[MamachariWreck] = []
	for child: Node in world.get_children():
		if child is MamachariWreck:
			wrecks.append(child as MamachariWreck)
	_check(wrecks.size() == 1 and wrecks[0].rig == rig2, "only player 2's bike is thrown clear")
	_check(_rig(1) == rig1 and rig1.visible, "player 1 keeps riding")
	await _shot("21_duo_p2_thrown")
	_finish()


func _rig(player_index: int) -> MamachariRig:
	var container: Node = player if player_index == 1 else player.p2_container
	if container == null:
		return null
	for child: Node in container.get_children():
		if child is MamachariRig:
			return child as MamachariRig
	return null


func _frames(count: int) -> void:
	for i: int in range(count):
		await get_tree().process_frame


func _shot(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.get_size() != SIZE:
		image.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
	image.save_png(ProjectSettings.globalize_path(OUT + label + ".png"))


func _finish() -> void:
	QuizManager.game_state = _saved.state
	QuizManager.player_analytics = _saved.analytics
	GameManager.settings_path = str(_saved.settings)
	UnlockStore.path = str(_saved.unlocks)
	PlayerSkinStore.path = str(_saved.skins)
	UnlockStore.load_from_disk()
	PlayerSkinStore.load_from_disk()
	for user_path: String in [UNLOCKS, SKINS, SETTINGS]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(user_path))
	print("MAMACHARI_DUO " + JSON.stringify({"passed": _failures.is_empty(), "failures": _failures}))
	get_tree().quit(0 if _failures.is_empty() else 1)
