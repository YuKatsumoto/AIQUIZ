extends SceneTree

## 卵の的（結果発表の審判）のカプセルの表（GoalStandEggBody.BAKED_CAPSULE_RADII）が、いまのモデルと合っているか。
## 試合中はメッシュを GPU から読み戻さずにこの表を使う（読み戻しで数秒止まり、GPU が応答を失って落ちる PC が
## あった）。モデルを変えて表が古くなったら、ここが違いを知らせ、測り直した値（BAKECAP の行）を出す。
## メッシュを読むので、画面つきで実行する（--headless では測れない）。
## Example: Godot_v4.7.2-stable_win64_console.exe --path . --script res://tests/goal_stand_egg_capsules_bootstrap.gd

## autoload（QuizManager など）ができてから読む（preload だと、それより前に読んでコンパイルに失敗する）。
const BODY_PATH := "res://scripts/world/goal_stand/goal_stand_egg_body.gd"
const REFEREE_PATH := "res://scripts/world/result_finale/result_finale_referee.gd"
## 表と測った値の違いをここまで許す（m）。
const TOLERANCE := 0.0005


func _initialize() -> void:
	call_deferred("boot")


func boot() -> void:
	var Body: GDScript = load(BODY_PATH)
	var Referee: GDScript = load(REFEREE_PATH)
	var failures: Array[String] = []
	var parent := Node3D.new()
	root.add_child(parent)
	var made: Dictionary = Referee.call("create", parent, "FinaleReferee")
	await process_frame
	var rig := (made.root as Node3D).find_child("RIG_Referee", true, false) as Node3D
	var found := rig.find_children("*", "Skeleton3D", true, false) if rig != null else []
	var skeleton := found[0] as Skeleton3D if not found.is_empty() else null
	var checks := 0
	if skeleton == null:
		failures.append("referee skeleton not found")
	else:
		var measured: Array = Body.call("measure_capsules_from_mesh", skeleton)
		var started := Time.get_ticks_usec()
		var baked: Array = Body.call("_fit_capsules", skeleton)
		var baked_ms := float(Time.get_ticks_usec() - started) / 1000.0
		for capsule: Dictionary in measured:
			print("BAKECAP \"%s\": %.6f," % [capsule.name, capsule.radius])
		checks += 1
		if measured.is_empty():
			failures.append("nothing measured (run with a window, not --headless)")
		checks += 1
		if measured.size() != baked.size():
			failures.append("capsule count: measured %d, table %d" % [measured.size(), baked.size()])
		for index: int in range(mini(measured.size(), baked.size())):
			var want: Dictionary = measured[index]
			var got: Dictionary = baked[index]
			checks += 1
			if int(want.bone) != int(got.bone) or String(want.name) != String(got.name):
				failures.append("bone %d: measured %s, table %s" % [index, want.name, got.name])
				continue
			if absf(float(want.radius) - float(got.radius)) > TOLERANCE:
				failures.append("%s radius: measured %.6f, table %.6f" % [want.name, want.radius, got.radius])
			if absf(float(want.length) - float(got.length)) > TOLERANCE:
				failures.append("%s length: measured %.6f, table %.6f" % [want.name, want.length, got.length])
		# 表から作るのは一瞬（メッシュを読まない）。
		checks += 1
		if baked_ms > 2.0:
			failures.append("table lookup took %.2f ms" % baked_ms)
		# 卵の当たり判定が、表から作ったカプセルで審判に当たる。
		var proxies: RefCounted = Body.call("from_target", rig)
		checks += 1
		if int(proxies.get("shapes").size()) != baked.size():
			failures.append("from_target shapes %d, expected %d" % [proxies.get("shapes").size(), baked.size()])
	print("GOAL_STAND_EGG_CAPSULES ", JSON.stringify({"checks": checks, "failures": failures, "passed": failures.is_empty()}))
	quit(0 if failures.is_empty() else 1)
