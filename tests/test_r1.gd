extends SceneTree
## R1 单元测试：棋盘状态 + 回合状态机 + 部署。
## 运行：godot --headless --path <项目根> --script res://tests/test_r1.gd

const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const Deployment = preload("res://src/core/deployment.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_test_unit_instance()
	_test_battle_state()
	_test_turn_manager()
	_test_turn_manager_bleed()
	_test_turn_manager_charge()
	_test_turn_manager_duration()
	_test_deployment()
	_test_deploy_slots()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


# ---------------------------------------------------------------- 单位实例

func _test_unit_instance() -> void:
	_section = "unit_instance"

	var inst := UnitInstance.new(1, "mechanical_dragon_lord", 0, Vector2i(0, 0))
	_eq(inst.hp, 5, "机械龙王初始生命")
	_eq(inst.charges, 0, "初始充能为 0")
	_eq(inst.base_move(), 2, "机械龙王移速")
	_eq(inst.base_attack(), 4, "机械龙王攻击")
	_ok(inst.is_alive(), "满血存活")
	_ok(inst.is_boss(), "机械龙王是主将")
	_eq(inst.race(), "dragon", "种族")

	# 状态增删
	inst.add_status(UnitInstance.STATUS_BLEED, -1)
	_ok(inst.has_status(UnitInstance.STATUS_BLEED), "流血状态已挂上")
	inst.remove_status(UnitInstance.STATUS_BLEED)
	_ok(not inst.has_status(UnitInstance.STATUS_BLEED), "流血状态已移除")

	# 建筑 / 生命单位
	var portal := UnitInstance.new(2, "space_portal", 0, Vector2i(1, 0))
	_ok(portal.is_building(), "空间传送门是建筑")
	_ok(not portal.is_living(), "建筑不是生命单位")


# ---------------------------------------------------------------- 棋盘状态

func _test_battle_state() -> void:
	_section = "battle_state"

	var st := BattleState.new(12345)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	_eq(st.players.size(), 2, "两名玩家")

	var boss_id := st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	_eq(st.players[0]["boss_id"], boss_id, "主将 id 记录到玩家")
	_ok(st.has_unit_at(Vector2i(0, 5)), "主将占位")
	_eq(st.get_unit_at(Vector2i(0, 5)).unit_id, "mechanical_dragon_lord", "按坐标取单位")

	# 移动单位（更新占位）
	var soldier_id := st.spawn_unit("sword_armor_dragon", 0, Vector2i(1, 1))
	st.move_unit(soldier_id, Vector2i(2, 1))
	_ok(not st.has_unit_at(Vector2i(1, 1)), "原格已清空")
	_ok(st.has_unit_at(Vector2i(2, 1)), "新格已占用")

	# 移除单位
	st.remove_unit(soldier_id)
	_ok(not st.has_unit_at(Vector2i(2, 1)), "移除后格子清空")
	_ok(not st.units.has(soldier_id), "移除后实例删除")

	# 主将存活 / 判负
	_ok(st.is_boss_alive(0), "龙族主将存活")
	_ok(st.loser() == -1, "尚无胜负")
	st.remove_unit(boss_id)
	_ok(not st.is_boss_alive(0), "主将已移除")
	_eq(st.loser(), 0, "龙族主将死 → 龙族判负")


# ---------------------------------------------------------------- 回合状态机

func _test_turn_manager() -> void:
	_section = "turn_manager"

	var st := BattleState.new(99)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))

	var tm := TurnManager.new(st)
	tm.begin_turn()
	_eq(st.phase, BattleState.Phase.ACTION, "开始回合后进入行动阶段")
	_eq(tm.current_action_points(), 3, "每回合 3 个行动点")

	# 行动点消耗
	_ok(tm.spend_action_point(), "消耗行动点成功")
	_eq(tm.current_action_points(), 2, "剩 2 行动点")
	tm.spend_action_point()
	tm.spend_action_point()
	_ok(not tm.spend_action_point(), "3 点耗尽后不能再消耗")

	# 结束行动 → 充能 → 结算 → 下一位玩家
	tm.end_action()
	_eq(st.current_player, 1, "回合推进到玩家 1")
	_eq(st.turn_number, 2, "已进入第 2 回合")


func _test_turn_manager_bleed() -> void:
	_section = "turn_manager_bleed"

	var st := BattleState.new(1)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))

	# 给精灵女王挂流血，让她在准备阶段掉血
	var queen: UnitInstance = st.get_unit_at(Vector2i(0, -5))
	queen.add_status(UnitInstance.STATUS_BLEED, -1)

	var tm := TurnManager.new(st)
	tm.begin_turn()          # 玩家0 准备（无流血）
	_eq(queen.hp, 4, "玩家0回合，女王未掉血")
	tm.end_action()          # → 玩家1 准备（女王有流血）
	_eq(queen.hp, 3, "女王准备阶段流血 ❤-1")


func _test_turn_manager_charge() -> void:
	_section = "turn_manager_charge"

	var st := BattleState.new(2)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))

	# 玩家0 的一个单位站上中央晶石格
	var soldier_id := st.spawn_unit("sword_armor_dragon", 0, Vector2i.ZERO)
	var soldier: UnitInstance = st.units[soldier_id]
	_eq(soldier.charges, 0, "初始无充能")

	var tm := TurnManager.new(st)
	tm.begin_turn()
	tm.end_action()  # 玩家0 回合结束，站中央晶石 → +1○
	_eq(soldier.charges, 1, "回合结束站中央晶石 +1○")

	# 充能上限 3
	soldier.charges = 3
	tm.end_action()  # 玩家1 回合（玩家1 无单位站中央）
	tm.end_action()  # 回到玩家0，再站中央 +1
	_eq(soldier.charges, 3, "充能上限 3，不溢出")


func _test_turn_manager_duration() -> void:
	_section = "turn_manager_duration"

	var st := BattleState.new(3)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))

	# 女王（玩家1）挂 2 回合晕眩；时长只在「所有者回合」结算时递减
	var queen: UnitInstance = st.get_unit_at(Vector2i(0, -5))
	queen.add_status(UnitInstance.STATUS_STUN, 2)

	var tm := TurnManager.new(st)
	tm.begin_turn()          # 玩家0
	tm.end_action()          # 玩家0 结算（女王非玩家0，不递减）→ 玩家1
	_ok(queen.has_status(UnitInstance.STATUS_STUN), "玩家0回合结束，女王晕眩未递减")
	tm.end_action()          # 玩家1 结算（女王 2→1）→ 玩家0
	_ok(queen.has_status(UnitInstance.STATUS_STUN), "女王第1次结算后剩1回合")
	tm.end_action()          # 玩家0（跳过女王）→ 玩家1
	tm.end_action()          # 玩家1 结算（女王 1→0 移除）→ 玩家0
	_ok(not queen.has_status(UnitInstance.STATUS_STUN), "女王第2次结算后到期移除")


# ---------------------------------------------------------------- 部署

func _test_deployment() -> void:
	_section = "deployment"

	# 范围调整后每族只有 6 个可部署单位，标准局「6 选 6」= 固定阵容
	var dragon_deployable: Array = UnitData.deployable(UnitData.RACE_DRAGON)
	_eq(dragon_deployable.size(), 6, "龙族可部署 6 个")

	# 固定阵容就是全部可部署单位
	var selection: Array = Deployment.default_lineup(UnitData.RACE_DRAGON)
	_eq(selection.size(), 6, "默认阵容 6 个")
	var r: Dictionary = Deployment.validate(selection, UnitData.RACE_DRAGON)
	_ok(r["valid"], "固定阵容应合法（错误：%s）" % str(r["errors"]))

	# 默认阵容自带四色（否则默认开局就非法）
	var colors := {}
	for id in selection:
		colors[UnitData.UNITS[id]["color"]] = true
	for needed in [UnitData.DieColor.RED, UnitData.DieColor.YELLOW,
			UnitData.DieColor.BLUE, UnitData.DieColor.GREEN]:
		_ok(colors.has(needed), "默认阵容含 %s" % Deployment._color_name(needed))

	# 默认阵容按 id 排序，顺序稳定
	var sorted_copy: Array = selection.duplicate()
	sorted_copy.sort()
	_eq(selection, sorted_copy, "默认阵容按 id 排序（确定性）")

	# 缺色：凑 6 个但不含绿
	var missing_green: Array = []
	for id in dragon_deployable:
		if UnitData.UNITS[id]["color"] != UnitData.DieColor.GREEN:
			missing_green.append(id)
	while missing_green.size() < 6:
		missing_green.append("self_destruct_raptor")
	var r2: Dictionary = Deployment.validate(missing_green, UnitData.RACE_DRAGON)
	_ok(not r2["valid"], "缺绿色应不合法")

	# 数量错误
	var r3: Dictionary = Deployment.validate(selection.slice(0, 4), UnitData.RACE_DRAGON, 6)
	_ok(not r3["valid"], "只有 4 个却按 6 校验应不合法")
	# 快速模式仍然要含四色：直接取红绿黄蓝各一个
	var quick_pick: Array = []
	var got_colors := {}
	for id in dragon_deployable:
		var c: int = UnitData.UNITS[id]["color"]
		if not got_colors.has(c):
			got_colors[c] = true
			quick_pick.append(id)
	var r3b: Dictionary = Deployment.validate(quick_pick, UnitData.RACE_DRAGON, 4)
	_ok(r3b["valid"], "四色各一个按快速模式校验合法（错误：%s）" % str(r3b["errors"]))

	# 含召唤物
	var with_summon := selection.duplicate()
	with_summon[0] = "self_destruct_raptor"  # 召唤物
	var r4: Dictionary = Deployment.validate(with_summon, UnitData.RACE_DRAGON)
	_ok(not r4["valid"], "含召唤物应不合法")

	# 含主将
	var with_boss := selection.duplicate()
	with_boss[0] = "mechanical_dragon_lord"
	var r5: Dictionary = Deployment.validate(with_boss, UnitData.RACE_DRAGON)
	_ok(not r5["valid"], "含主将应不合法")

	# 含扩展包单位
	var with_exp := selection.duplicate()
	with_exp[0] = "fearless_brute_dragon"
	var r6: Dictionary = Deployment.validate(with_exp, UnitData.RACE_DRAGON)
	_ok(not r6["valid"], "含扩展包单位应不合法")


# ---------------------------------------------------------------- 部署位（PPT 第 4 页还原）

func _test_deploy_slots() -> void:
	_section = "deploy_slots"

	var p0: Array = Deployment.deploy_slots(2, 0)
	var p1: Array = Deployment.deploy_slots(2, 1)
	_eq(p0.size(), 6, "2 人局每人 6 个可选位")
	_eq(p1.size(), 6, "2 人局每人 6 个可选位（玩家 1）")

	# 全部在最外环上
	var all_rim := true
	for c in p0 + p1:
		if HexGrid.distance(c, Vector2i.ZERO) != HexGrid.BOARD_RADIUS:
			all_rim = false
	_ok(all_rim, "所有可选位都在最外环（距中心 5 格）")

	# 不与主将位重叠，且互不重复
	var seen := {}
	var clash := false
	for c in p0 + p1:
		if seen.has(c):
			clash = true
		seen[c] = true
	for i in 2:
		if seen.has(Deployment.boss_position(2, i)):
			clash = true
	_ok(not clash, "可选位互不重复，也不占用主将位")

	# 玩家 1 的六格是玩家 0 的点对称
	var mirrored := true
	for c in p0:
		if not p1.has(-c):
			mirrored = false
	_ok(mirrored, "玩家 1 的可选位是玩家 0 关于中心的点对称")

	# 主将位
	_eq(Deployment.boss_position(2, 0), Vector2i(0, 5), "玩家 0 主将在 (0,5)")
	_eq(Deployment.boss_position(2, 1), Vector2i(0, -5), "玩家 1 主将在 (0,-5)")

	# 查询接口
	_ok(Deployment.is_valid_slot(2, 0, Vector2i(1, 4)), "(1,4) 是玩家 0 的可选位")
	_ok(not Deployment.is_valid_slot(2, 0, HexGrid.CENTER), "中央格不是可选位")
	_ok(not Deployment.is_valid_slot(2, 0, Vector2i(0, 5)), "主将位不是可选位")
	_ok(not Deployment.is_valid_slot(2, 0, Vector2i(1, -4)), "对手的可选位不是自己的")

	# 3 人 / 4 人尚未还原
	_eq(Deployment.deploy_slots(3, 0).size(), 0, "3 人布局尚未还原")
	_eq(Deployment.deploy_slots(4, 0).size(), 0, "4 人布局尚未还原")
	_eq(Deployment.boss_position(3, 0), Deployment.INVALID_CELL, "3 人局主将位未定义")

	# 摆放校验
	var ok6: Array = p0.duplicate()
	_ok(Deployment.validate_placement(ok6, 2, 0)["valid"], "6 个合法位 → 通过")
	var ok4: Array = p0.slice(0, 4)
	_ok(Deployment.validate_placement(ok4, 2, 0, 4)["valid"], "快速游戏 4 个合法位 → 通过")
	_ok(not Deployment.validate_placement(ok4, 2, 0, 6)["valid"], "4 个按 6 校验 → 不合法")

	var bad_cell: Array = ok6.duplicate()
	bad_cell[0] = HexGrid.CENTER
	_ok(not Deployment.validate_placement(bad_cell, 2, 0)["valid"], "中央格 → 不合法")

	var dup: Array = ok6.duplicate()
	dup[1] = dup[0]
	_ok(not Deployment.validate_placement(dup, 2, 0)["valid"], "重复占格 → 不合法")

	var wrong_owner: Array = p1.duplicate()
	_ok(not Deployment.validate_placement(wrong_owner, 2, 0)["valid"], "拿对手的位子摆 → 不合法")

	_ok(not Deployment.validate_placement(["x"], 2, 0, 1)["valid"], "坐标类型非法 → 不合法")


# ---------------------------------------------------------------- 汇总

func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("R1 全部通过：%d 项断言" % _pass)
	else:
		print("R1 失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
