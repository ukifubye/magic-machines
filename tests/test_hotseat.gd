extends SceneTree
## 热座模式冒烟：两轮选种族 + 两阶段布阵 + 战斗双方可操作 + 黑白底座区分。
## 无头运行：godot --headless --path . --script res://tests/test_hotseat.gd

const MainScene = preload("res://scenes/main.tscn")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  ✗ ", msg)


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	# ── 热座开局：玩家1 龙、玩家2 精灵
	main._start_from_title("dragon", "elf", "hotseat")
	await process_frame
	_ok(main._game_mode == "hotseat", "game_mode = hotseat")
	_ok(main._enemy_race() == "elf", "玩家2 种族 = 精灵")
	_ok(main._ai_enabled == false, "热座关闭 AI 托管")
	_ok(main._deploy_seat == 0, "布阵从玩家1 开始")

	# ── 玩家1 布阵（摆满 6 个）→ 切玩家2
	_place_all(main)
	_ok(main._deploy_assign.size() == 6, "玩家1 摆满 6 个")
	main._begin_battle()
	await process_frame
	_ok(main._deploy_seat == 1, "玩家1 摆完 → 切换到玩家2 布阵")
	_ok(main._phase == "deploy", "仍在布阵阶段")
	_ok(main._deploy_assign.size() == 6, "玩家2 默认布局已摆满 6 个")

	# ── 玩家2 布阵 → 开战
	_place_all(main)
	main._begin_battle()
	await process_frame
	_ok(main._phase == "battle", "进入战斗阶段")
	_ok(main._game != null, "对局已创建")

	if main._game == null:
		_report()
		return

	# ── 双方单位 + 黑白底座（玩家1 黑、玩家2 白）
	var owner0 := 0
	var owner1 := 0
	var p0_black := true
	var p1_white := true
	for uid in main._pieces:
		var piece: Node3D = main._pieces[uid]
		var u = main._game.state.units.get(uid)
		if u == null:
			continue
		var base = piece.get_node_or_null("Base")
		var albedo := Color.WHITE
		if base != null and base.material_override != null:
			albedo = (base.material_override as StandardMaterial3D).albedo_color
		if u.owner == 0:
			owner0 += 1
			if albedo.get_luminance() > 0.5:
				p0_black = false
		else:
			owner1 += 1
			if albedo.get_luminance() < 0.5:
				p1_white = false
	_ok(owner0 > 0 and owner1 > 0, "双方都有单位（owner0=%d, owner1=%d）" % [owner0, owner1])
	_ok(p0_black, "玩家1 底座 = 黑色")
	_ok(p1_white, "玩家2 底座 = 白色")

	# ── 同种族热座（玩家1 龙、玩家2 龙）不崩
	var main2 = MainScene.instantiate()
	root.add_child(main2)
	await process_frame
	main2._start_from_title("dragon", "dragon", "hotseat")
	_place_all(main2)
	main2._begin_battle()
	_place_all(main2)
	main2._begin_battle()
	_ok(main2._phase == "battle" and main2._game != null, "同种族热座也能开局")
	main2.queue_free()

	_report()
	quit(0 if _fail == 0 else 1)


func _place_all(main) -> void:
	main._on_custom_deploy()   # 先清空默认布局，进入手动摆位流程
	for i in main._deploy_picks.size():
		main._on_bench_unit(main._deploy_picks[i])
		main._on_deploy_cell(main._deploy_slots[i])


func _report() -> void:
	print("热座冒烟：通过 %d / 失败 %d" % [_pass, _fail])
