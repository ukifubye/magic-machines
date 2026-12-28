extends SceneTree
## 新手教程冒烟测试（重构版）：中央「开始训练」大按钮 → 首次操作右侧规则说明 → AI 放水 → 跳过回标题。
## 无头运行：godot --headless --path . --script res://tests/test_tutorial.gd

const MainScene = preload("res://scenes/main.tscn")
const ViewModel = preload("res://src/render/view_model.gd")
const BattleAI = preload("res://src/ai/battle_ai.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run()


func _ok(name: String, cond: bool) -> void:
	if cond:
		_pass += 1
		print("  ✅ ", name)
	else:
		_fail += 1
		print("  ❌ ", name)


## 取玩家（owner 0）的任意一个单位 id。
func _player_unit(main) -> int:
	var st = main._game.state
	for uid in st.units:
		if st.units[uid].owner == 0:
			return uid
	return -1


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	# ── 启动教程
	main._start_tutorial()
	await process_frame
	await process_frame
	_ok("教程已激活", main._tut_active)
	_ok("等待点「开始训练」", main._tut_waiting_start)
	_ok("第一关", main._tut_stage == 1)
	_ok("直接进入战斗（跳过布阵）", main._phase == "battle")
	_ok("模式 = tutorial", main._game_mode == "tutorial")
	_ok("教程固定机械龙族", main._my_race == "dragon")
	_ok("小棋盘 r=2", HexGrid.board_radius == 2)
	_ok("中央「开始训练」大按钮可见", main._tut_start_backdrop != null and main._tut_start_backdrop.visible)
	_ok("教程阵容 3v3（共 6 单位）", main._game.state.units.size() == 6)
	# 教程专属：女王残血 1 点（反馈「围殴五回合不掉血」→ 不给 1/6 黑骰长尾；只改教程局）
	var tut_queen_hp := -1
	var tut_queen_id := -1
	for uid in main._game.state.units:
		if main._game.state.units[uid].unit_id == "elf_queen":
			tut_queen_hp = int(main._game.state.units[uid].hp)
			tut_queen_id = int(uid)
	_ok("教程女王残血 1 点生命", tut_queen_hp == 1)
	# ⑤ 悬停任意单位 → 底部状态栏实时显示该单位（右侧卡牌同时也显示）；移开收起
	main._set_hover_unit("elf_queen", tut_queen_id)
	_ok("悬停单位 → 底部状态栏实时显示", main._sel_card.visible and main._sel_name.text != "")
	main._set_hover_unit("", -1)
	_ok("移开悬停 → 底部状态栏收起", not main._sel_card.visible)
	_ok("设置面板「显示单位状态」开关默认开", main._unit_status_toggle != null and main._show_unit_status)

	# ── 点「开始训练」前：所有操作锁定
	_ok("开始前锁定 move", not main._tut_allow("move"))
	_ok("开始前锁定 attack", not main._tut_allow("attack"))
	_ok("开始前锁定 end_turn", not main._tut_allow("end_turn"))
	_ok("第一关锁定技能", not main._tut_allow("skill"))

	# ── 视角：龙方（玩家0）主将在北侧 (0,2)，相机 yaw=0 从龙身后看向精灵
	var boss_north := false
	for uid in main._game.state.units:
		var u = main._game.state.units[uid]
		if u.is_boss() and u.owner == 0 and u.position == Vector2i(0, 2):
			boss_north = true
	_ok("龙方主将在北侧（视角从龙身后）", boss_north)

	# ── 点「开始训练」→ 解锁操作，收起按钮
	main._tut_on_start()
	await process_frame
	_ok("点开始后不再等待", not main._tut_waiting_start)
	_ok("开始后按钮收起", not main._tut_start_backdrop.visible)
	_ok("开始后允许 move", main._tut_allow("move"))
	_ok("开始后允许 attack", main._tut_allow("attack"))
	_ok("开始后允许 end_turn", main._tut_allow("end_turn"))

	# ── 首次移动 → 右侧弹「移动」规则说明（带「了解」按钮）
	var pid: int = _player_unit(main)
	_ok("找到玩家单位", pid >= 0)
	var vm: Dictionary = ViewModel.selection(main._game, pid)
	var move_cells: Array = vm.get("move_cells", [])
	_ok("玩家单位有可移动格", not move_cells.is_empty())
	if not move_cells.is_empty():
		main._select(pid)
		main._submit({"type": "move", "actor": pid, "to": [int(move_cells[0][0]), int(move_cells[0][1])]})
		await process_frame
		_ok("首次移动后弹出规则说明", main._tut_rule_panel != null and main._tut_rule_panel.visible)
		_ok("移动说明已标记", main._tut_explained.get("move", false))
		_ok("说明标题 = 移动", main._tut_rule_title.text == "移动")
		main._tut_on_understood()
		_ok("点「了解」后说明消失", not main._tut_rule_panel.visible)
		main._tut_explain("move")
		_ok("同类操作不再重复说明", not main._tut_rule_panel.visible)

	# ── 首次攻击 → 弹「攻击与掷骰」说明
	main._tut_explain("attack")
	_ok("首次攻击后弹出说明", main._tut_rule_panel.visible)
	_ok("攻击说明标题", main._tut_rule_title.text == "攻击与掷骰")
	main._tut_on_understood()

	# ── 第二关：解锁技能（首次技能才弹说明）
	main._tut_start_stage2()
	await process_frame
	_ok("进入第二关", main._tut_stage == 2)
	_ok("第二关解锁技能", main._tut_allow("skill"))
	main._tut_explain("skill")
	_ok("首次技能后弹出说明", main._tut_rule_panel.visible)
	_ok("技能说明标题", main._tut_rule_title.text == "技能")
	main._tut_on_understood()
	_ok("点「了解」后技能说明消失", not main._tut_rule_panel.visible)

	# ── 放水规则：allow_attack=false 时 AI 不返回 attack 动作（照常移动/放技能）
	var a_noatk: Dictionary = BattleAI.next_action(main._game, -1, false)
	_ok("放水(禁攻击)不返回 attack 动作", str(a_noatk.get("type", "")) != "attack")

	# ── 跳过教程 → 回标题 + 恢复标准棋盘
	main._tut_skip_now()
	await process_frame
	_ok("跳过后教程结束", not main._tut_active)
	_ok("跳过后恢复标准棋盘 r=5", HexGrid.board_radius == 5)
	_ok("跳过后回标题", main._phase == "title")

	main.queue_free()
	print("\n%d 通过 / %d 失败" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
