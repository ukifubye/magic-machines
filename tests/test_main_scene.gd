extends SceneTree
## T3 表现层冒烟测试：真实实例化 scenes/main.tscn，验证
##   ① 场景能加载并进入布阵阶段；② 摆位真的作用到 Game.start 的落位上；
##   ③ 点选/移动/攻击/结束回合走的都是 Game.apply，且不改核心状态之外的东西。
## 无头运行：godot --headless --path . --script res://tests/test_main_scene.gd

const MainScene = preload("res://scenes/main.tscn")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	# 让 _ready 跑完
	await process_frame
	await process_frame
	# 标题画面 → 模拟点击「开始游戏」进入布阵阶段
	main._start_from_title()
	await process_frame

	# ── ① 布阵阶段
	_ok(main._phase == "deploy", "启动后进入布阵阶段")
	_ok(main._game == null, "布阵阶段还没有对局")
	_ok(main._deploy_picks.size() == 6, "固定阵容 6 个单位")
	_ok(main._deploy_slots.size() == 6, "拥有 6 个部署位")
	_ok(main._deploy_assign.is_empty(), "初始没有落位")
	_ok(main._start_button.disabled, "未摆满时「开始战斗」禁用")
	_ok(main._deploy_pieces.size() == 1, "棋盘上只有主将预览")
	_ok(main._deploy_selected == main._deploy_picks[0], "默认选中最前面的未落位单位")

	# ── ② 落位 / 拿起 / 取回
	var first_slot: Vector2i = main._deploy_slots[0]
	var first_uid: String = main._deploy_picks[0]
	main._on_bench_unit(first_uid)
	main._on_deploy_cell(first_slot)
	_ok(main._deploy_assign.get(first_uid) == first_slot, "点板凳 + 点格子 = 落位")
	_ok(main._deploy_assign.size() == 1, "只落位了一个")

	main._on_deploy_cell(first_slot)
	_ok(main._deploy_selected == first_uid, "点已占格 = 拿起那个单位")
	_ok(main._deploy_assign.size() == 1, "拿起不会改变落位")

	main._on_deploy_cell(first_slot)
	_ok(main._deploy_assign.is_empty(), "对同一格再点一次 = 取回板凳")

	main._on_bench_unit(first_uid)
	main._on_deploy_cell(first_slot)
	_ok(main._deploy_assign.size() == 1, "重新放回原位")

	# ── ③ 摆满六个
	for i in main._deploy_picks.size():
		var uid: String = main._deploy_picks[i]
		main._on_bench_unit(uid)
		main._on_deploy_cell(main._deploy_slots[i])
	_ok(main._deploy_assign.size() == 6, "六个单位全部落位")
	_ok(main._deploy_selected == "", "摆满后没有待落位单位")
	_ok(not main._start_button.disabled, "摆满后「开始战斗」可用")
	_ok(main._deploy_pieces.size() == 7, "棋盘上 6 个单位 + 主将预览")

	# ── ④ 开战
	main._begin_battle()
	main._ai_enabled = false          # 先关掉 AI 托管，让下面的断言可预期
	_ok(main._phase == "battle", "开始战斗后进入战斗阶段")
	_ok(main._game != null, "场景已开局")
	_ok(main._deploy_pieces.is_empty(), "布阵预览已清理")
	_ok(not main._bench_panel.visible, "布阵面板已隐藏")
	_ok(main._start_button.visible == false, "「开始战斗」按钮已隐藏")
	_ok(main._tiles[main._deploy_slots[0]].material_override == main._mat_default,
		"布阵阶段的格子高亮在开战后清掉")
	if main._game == null:
		_report()
		return

	# 落位按玩家选择生效
	var chosen := {}
	for cell in main._deploy_slots:
		chosen[cell] = true
	var placed_ok := true
	var mine := 0
	for u in main._game.state.units.values():
		if u.owner == 0 and not u.is_boss():
			mine += 1
			if not chosen.has(u.position):
				placed_ok = false
	_ok(mine == 6, "玩家 0 上了 6 个非主将单位")
	_ok(placed_ok, "落位按玩家选择的格子生效")

	# ① 棋子节点数与核心单位数一致
	var expected: int = main._game.state.units.size()
	_ok(main._pieces.size() == expected,
		"棋子节点数 %d == 核心单位数 %d" % [main._pieces.size(), expected])

	# 每个单位的棋子在棋盘上都有对应位置
	var all_placed := true
	for u in main._game.state.units.values():
		if not main._pieces.has(u.id):
			all_placed = false
	_ok(all_placed, "每个单位都有棋子节点")

	# ② 选中当前玩家的单位 → 高亮集合非空
	var my_id := -1
	for u in main._game.state.units.values():
		if u.owner == 0 and not u.is_boss():
			my_id = u.id
			break
	main._select(my_id)
	_ok(main._selected == my_id, "选中成功")
	_ok(main._selection_cache.has("move_cells"), "生成可走格缓存")

	# ③ 走一步：直接调 _submit（等价于点格子）
	var moves: Array = main._selection_cache.get("move_cells", [])
	if moves.size() > 0:
		var before_pos = main._game.state.units[my_id].position
		var dest = Vector2i(int(moves[0][0]), int(moves[0][1]))
		main._submit({"type": "move", "actor": my_id, "to": [dest.x, dest.y]})
		_ok(main._game.state.units[my_id].position == dest, "移动真的生效")
		_ok(main._game.state.units[my_id].position != before_pos, "位置确实变了")
		_ok(main._pieces.size() == main._game.state.units.size(), "移动后棋子数仍一致")

	# ④ 结束回合
	var old_player: int = main._game.state.current_player
	main._on_end_turn()
	_ok(main._game.state.current_player != old_player, "结束回合后换人")
	_ok(main._hud_label.text.contains("玩家"), "HUD 文案已刷新")

	# ④b AI 托管：轮到玩家 1，让 AI 打完这一回合再交还
	main._ai_enabled = true
	main._ai_step_delay = 0.0
	_ok(main._game.state.current_player == 1, "此刻轮到 AI")
	var seq_before: int = main._game.state.next_seq
	await main._run_ai_turn()
	_ok(not main._ai_running, "AI 回合在有限步内结束")
	_ok(main._game.state.next_seq > seq_before, "AI 至少执行了一条动作")
	_ok(main._game.state.game_over or main._game.state.current_player == 0,
		"AI 打完回到玩家 0")

	# ⑤ 非法动作不会改状态
	var sanity: Dictionary = main._game.snapshot()
	var bad: Dictionary = main._game.apply({"seq": 999, "player": 0, "type": "pass"})
	_ok(not bad["ok"], "非法序号被拒")
	_ok(main._game.snapshot() == sanity, "被拒的动作不改状态")

	# ⑤b 结束回合按钮 → AI 自动接管，跑完再交还
	main._on_end_turn()
	var spins := 0
	while main._ai_running and spins < 600:
		spins += 1
		await process_frame
	_ok(not main._ai_running, "AI 托管在有限帧内收尾")
	_ok(main._game.state.game_over or main._game.state.current_player == 0,
		"AI 托管后回到玩家 0")

	# ⑥ 重开 → 回到布阵阶段（不是直接开打）
	main._start_new_game()
	_ok(main._phase == "deploy", "重开一局回到布阵阶段")
	_ok(main._game == null, "重开后旧对局已丢弃")
	_ok(main._deploy_assign.is_empty(), "重开后落位清空")

	main.queue_free()
	await process_frame
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append(msg)


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("表现层冒烟全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
