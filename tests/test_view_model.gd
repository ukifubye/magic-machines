extends SceneTree
## T3 表现层视图模型：把 core 状态翻译成「画什么」的纯函数。
## 这一层必须可在无头模式下测试，且不做任何规则判定。
## 运行：godot --headless --path . --script res://tests/test_view_model.gd

const Game = preload("res://src/core/game.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const Skills = preload("res://src/core/skills.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const ViewModel = preload("res://src/render/view_model.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_pieces()
	_hud()
	_selection_overview()
	_skill_inputs()
	_pierce_dirs()
	_spent_flag()
	_status_icons()
	_deploy_piece()
	_purity()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


# ---------------------------------------------------------------- 夹具

func _picks(race: String, n: int) -> Array:
	var out: Array = []
	var colors := {}
	for id in UnitData.deployable(race):
		var c: int = UnitData.UNITS[id]["color"]
		if not colors.has(c):
			colors[c] = true
			out.append(id)
	for id in UnitData.deployable(race):
		if out.size() >= n:
			break
		if not out.has(id):
			out.append(id)
	return out.slice(0, n)


func _side(race: String, p: int, n: int = 6) -> Dictionary:
	var slots: Array = []
	for cell in Deployment.deploy_slots(2, p).slice(0, n):
		slots.append([cell.x, cell.y])
	return {"race": race, "picks": _picks(race, n), "slots": slots}


## 开一局，并把中间摆成一个「双方贴脸」的可交互局面。
func _mk(seed_value: int = 7):
	var sides := [_side(UnitData.RACE_DRAGON, 0), _side(UnitData.RACE_ELF, 1)]
	sides[0]["slots"] = [[1, 4], [2, 3], [3, 2], [-1, 5], [-2, 5], [-3, 5]]
	sides[1]["slots"] = [[-1, -4], [-2, -3], [-3, -2], [1, -5], [2, -5], [3, -5]]
	var r: Dictionary = Game.start(seed_value, sides)
	return r["game"]


func _unit_of(game, unit_id: String, owner: int) -> int:
	for u in game.state.units.values():
		if u.unit_id == unit_id and u.owner == owner:
			return u.id
	return -1


## 把某个单位搬到指定格（测试摆位用，绕过规则是允许的——这不是规则测试）。
func _place(game, unit_id: int, cell: Vector2i) -> void:
	var st: BattleState = game.state
	var occ: UnitInstance = st.get_unit_at(cell)
	if occ != null:
		st.remove_unit(occ.id)
	st.move_unit(unit_id, cell)


# ---------------------------------------------------------------- 棋子

func _pieces() -> void:
	_section = "pieces"
	var g = _mk()
	var ps: Array = ViewModel.pieces(g)
	_eq(ps.size(), g.state.units.size(), "棋子数量与单位数量一致")
	# 顺序按 id 升序，保证渲染稳定
	var last := -1
	var ordered := true
	for p in ps:
		if p["id"] <= last:
			ordered = false
		last = p["id"]
	_ok(ordered, "棋子按 id 升序输出")

	var first: Dictionary = ps[0]
	_ok(first.has("pos") and first["pos"] is Array and first["pos"].size() == 2, "坐标是 [q, r] 数组")
	_ok(first.has("color"), "带阵营颜色")
	_ok(first.has("hp_text") and str(first["hp_text"]).contains("/"), "带血量文案")
	_ok(first.has("charges_text"), "带充能文案")

	# 阵营颜色不同
	var c0: Color = ViewModel.owner_color(0)
	var c1: Color = ViewModel.owner_color(1)
	_ok(c0 != c1, "两个阵营颜色不同")

	# 主将标记
	var boss_id: int = g.state.players[0]["boss_id"]
	var boss_piece := {}
	for p in ps:
		if p["id"] == boss_id:
			boss_piece = p
	_ok(not boss_piece.is_empty(), "找到主将棋子")
	_ok(boss_piece["is_boss"], "主将带 is_boss 标记")
	_eq(boss_piece["max_hp"], UnitData.get_unit("mechanical_dragon_lord")["hp"], "主将最大生命取自卡面")


func _hud() -> void:
	_section = "hud"
	var g = _mk()
	var h: Dictionary = ViewModel.hud(g)
	_eq(h["current_player"], 0, "当前玩家 0")
	_eq(h["ap"], 3, "开局 3 AP")
	_eq(h["turn"], 1, "第 1 回合")
	_ok(not h["game_over"], "未结束")
	_ok(str(h["text"]).contains("玩家 1"), "文案标出玩家 1（下标+1）")
	_ok(h["can_end_turn"], "行动阶段可以结束回合")

	# 结束回合后 HUD 跟着变
	g.apply({"seq": g.state.next_seq, "player": 0, "type": "end_turn"})
	var h2: Dictionary = ViewModel.hud(g)
	_eq(h2["current_player"], 1, "换人后 HUD 当前玩家为 1")
	_eq(h2["ap"], 3, "新玩家拿到满 AP")
	_eq(h2["turn"], 2, "回合数递增")


func _selection_overview() -> void:
	_section = "selection"
	var g = _mk()
	var trex_id := _unit_of(g, "vibranium_t_rex", 0)
	_ok(trex_id > 0, "找到振金霸王龙")
	# 放到场上中央附近，保证有可走的格
	_place(g, trex_id, Vector2i(0, 1))
	# 霸王龙的技能都要 1○，初始 0○ 时本来就没有可用技能——先给足充能再看列表
	g.state.units[trex_id].charges = 2
	var sel: Dictionary = ViewModel.selection(g, trex_id)
	_eq(sel["unit_id"], trex_id, "选中 id")
	_ok(sel["move_cells"].size() > 0, "有可走格")
	_ok(sel["move_cells"][0] is Array, "可走格是 [q, r] 数组")
	_ok(sel["skills"].size() > 0, "有可用技能列表")

	# 未选中 / 非法 id
	_eq(ViewModel.selection(g, -1), {}, "无选中返回空字典")
	_eq(ViewModel.selection(g, 9999), {}, "不存在的单位返回空字典")

	# 敌方单位不可选（不是当前玩家）
	var enemy_id := _unit_of(g, "elf_prince", 1)
	var sel_enemy: Dictionary = ViewModel.selection(g, enemy_id)
	_eq(sel_enemy["move_cells"].size(), 0, "非当前玩家的单位没有可走格")
	_eq(sel_enemy["skills"].size(), 0, "非当前玩家的单位没有可用技能")

	# 打过的单位不能重复攻击
	var target_id := _unit_of(g, "elf_prince", 1)
	_place(g, target_id, Vector2i(1, 1))
	var sel2: Dictionary = ViewModel.selection(g, trex_id)
	_ok(sel2["attack_cells"].size() > 0, "相邻敌方进入可打列表")
	_ok(sel2["attack_targets"].has(Vector2i(1, 1)), "可打目标按坐标索引")


func _skill_inputs() -> void:
	_section = "skill_inputs"
	# 每个已实现的技能都要在 SKILL_INPUT 里有条目
	var missing: Array = []
	for sid in Skills.SKILLS:
		if not ViewModel.SKILL_INPUT.has(sid):
			missing.append(sid)
	_eq(missing, [], "所有技能都声明了输入类型")

	# 取值合法
	var legal := ["none", "ally", "enemy", "dest", "dir", "dir2", "amount", "from_to", "positions"]
	var bad: Array = []
	for sid in ViewModel.SKILL_INPUT:
		if not legal.has(ViewModel.SKILL_INPUT[sid]):
			bad.append(sid)
	_eq(bad, [], "输入类型都在约定集合内")

	# 几个关键技能的输入方式
	_eq(ViewModel.SKILL_INPUT["raptor_explode"], "none", "自爆直接发动")
	_eq(ViewModel.SKILL_INPUT["lord_laser"], "enemy", "引导激光点敌方目标")
	_eq(ViewModel.SKILL_INPUT["trex_trample"], "dest", "践踏点落点")
	_eq(ViewModel.SKILL_INPUT["factory_produce"], "positions", "生产先选数量再选落点")

	# selection 里带出的技能项要完整
	var g = _mk()
	var trex_id := _unit_of(g, "vibranium_t_rex", 0)
	g.state.units[trex_id].charges = 2
	var sel: Dictionary = ViewModel.selection(g, trex_id)
	var s0: Dictionary = sel["skills"][0]
	_ok(s0.has("id") and s0.has("name") and s0.has("cost") and s0.has("input"), "技能项字段完整")
	_ok(int(s0["cost"]) >= 0, "充能费用非负")


func _pierce_dirs() -> void:
	_section = "pierce_dirs"
	var g = _mk()
	var ptero_id := _unit_of(g, "wind_pterosaur", 0)
	_ok(ptero_id > 0, "找到风神翼龙")
	_place(g, ptero_id, Vector2i(0, 1))
	var target_id := _unit_of(g, "elf_prince", 1)
	_place(g, target_id, Vector2i(2, 1))
	var sel: Dictionary = ViewModel.selection(g, ptero_id)
	_ok(sel["pierce_dirs"].size() > 0, "贯穿单位给出可用方向")
	var found := false
	for d in sel["pierce_dirs"]:
		if Vector2i(int(d[0]), int(d[1])) == Vector2i(1, 0):
			found = true
	_ok(found, "朝目标的方向在列表里")

	# 非贯穿单位没有这个字段内容
	var trex_id := _unit_of(g, "vibranium_t_rex", 0)
	_place(g, trex_id, Vector2i(-1, 1))
	var sel2: Dictionary = ViewModel.selection(g, trex_id)
	_eq(sel2["pierce_dirs"].size(), 0, "非贯穿单位不给方向")


func _spent_flag() -> void:
	_section = "spent"
	var g = _mk()
	var u_id := _unit_of(g, "sword_armor_dragon", 0)
	_ok(u_id > 0, "找到剑甲龙")
	var p: Dictionary = ViewModel.piece_of(g.state.units[u_id])
	_ok(not p["spent"], "未行动的棋子不是 spent")
	g.state.units[u_id].has_moved = true
	g.state.units[u_id].has_attacked = true
	p = ViewModel.piece_of(g.state.units[u_id])
	_ok(not p["spent"], "只做了一部分行动仍不算 spent")
	g.state.units[u_id].has_used_skill = true
	p = ViewModel.piece_of(g.state.units[u_id])
	_ok(p["spent"], "三种行动都用过才算 spent")


func _status_icons() -> void:
	_section = "status_icons"
	var g = _mk()
	var u_id := _unit_of(g, "sword_armor_dragon", 0)
	_ok(u_id > 0, "找到剑甲龙")
	var u: UnitInstance = g.state.units[u_id]
	u.add_status(UnitInstance.STATUS_POISON, -1)
	u.add_status(UnitInstance.STATUS_STUN, 1)
	u.add_status(UnitInstance.STATUS_GUARD, 2)   # 没有图标的也要能渲染
	var p: Dictionary = ViewModel.piece_of(u)
	_eq(p["statuses"].size(), 3, "三个状态都列出来")
	_ok(p["status_icons"].has("poison.png"), "中毒映射到 poison.png")
	_ok(p["status_icons"].has("stunned.png"), "晕眩映射到 stunned.png")
	_eq(p["status_icons"].size(), 2, "没有图的状态不产出图标")
	# 顺序稳定
	_eq(p["status_icons"], ["poison.png", "stunned.png"], "图标顺序按状态名排序稳定")


## 视图模型必须是纯的：同一状态调两次结果相同，且不改状态。
func _deploy_piece() -> void:
	_section = "deploy_piece"
	var uid: String = Deployment.default_lineup(UnitData.RACE_DRAGON)[0]
	var data: Dictionary = UnitData.get_unit(uid)
	var p: Dictionary = ViewModel.deploy_piece(uid, Vector2i(2, 3), 0)
	_ok(p["unit_id"] == uid, "保留 unit_id")
	_eq(p["name"], str(data["name"]), "名字来自 UnitData")
	_eq(p["pos"], [2, 3], "坐标按数组过线")
	_eq(p["owner"], 0, "归属正确")
	_eq(p["hp"], int(data["hp"]), "血量取单位数据")
	_eq(p["max_hp"], int(data["hp"]), "满血上限")
	_ok(not p["is_boss"], "普通单位不是主将")
	_eq(p["color"], ViewModel.owner_color(0), "颜色按阵营")
	_eq(p["charges_text"], "···", "初始无充能")
	# 主将预览：is_boss 要置位，否则渲染不出金色名字
	var boss := ""
	for id in UnitData.bosses():
		if UnitData.get_unit(id).get("race") == UnitData.RACE_DRAGON:
			boss = id
			break
	_ok(boss != "", "找到机械龙族主将")
	_ok(ViewModel.deploy_piece(boss, Vector2i(0, 5), 0)["is_boss"], "主将预览标记 is_boss")


func _purity() -> void:
	_section = "purity"
	var g = _mk()
	var before: Dictionary = g.snapshot()
	var a: Array = ViewModel.pieces(g)
	var b: Array = ViewModel.pieces(g)
	_eq(a, b, "两次渲染结果相同")
	ViewModel.hud(g)
	ViewModel.selection(g, _unit_of(g, "vibranium_t_rex", 0))
	_ok(_deep_eq(before, g.snapshot()), "渲染不修改对局状态")
	# 也不消耗 RNG
	var st: BattleState = g.state
	var rng_before: int = st.rng.state
	ViewModel.pieces(g)
	_eq(st.rng.state, rng_before, "渲染不消耗 RNG")


func _deep_eq(a, b) -> bool:
	if typeof(a) != typeof(b):
		return false
	match typeof(a):
		TYPE_DICTIONARY:
			if a.size() != b.size():
				return false
			for k in a:
				if not b.has(k) or not _deep_eq(a[k], b[k]):
					return false
			return true
		TYPE_ARRAY:
			if a.size() != b.size():
				return false
			for i in a.size():
				if not _deep_eq(a[i], b[i]):
					return false
			return true
		_:
			return a == b


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("视图模型全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
