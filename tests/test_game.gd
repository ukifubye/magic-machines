extends SceneTree
## T2 开局装配层：Game.start / apply / snapshot / from_json 的验收。
## 设计说明见 docs/handoff.md §三；部署规则见 docs/deployment.md。
## 运行：godot --headless --path . --script res://tests/test_game.gd
##
## 这一层只做装配，不掺规则：校验走 Deployment，动作一律转给 ActionLayer。

const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const Game = preload("res://src/core/game.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_start_basics()
	_placement_matches()
	_reject_bad_inputs()
	_action_loop()
	_quick_mode()
	_snapshot_roundtrip()
	_restore_midgame()
	_determinism()
	_play_to_game_over()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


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


# ---------------------------------------------------------------- 构造合法输入

## 选出合法的一手牌：先凑齐红黄蓝绿，再补满到 count。
func _picks(race: String, count: int = 6) -> Array:
	var out: Array = []
	var colors := {}
	for id in UnitData.deployable(race):
		var c: int = UnitData.UNITS[id]["color"]
		if not colors.has(c):
			colors[c] = true
			out.append(id)
	for id in UnitData.deployable(race):
		if out.size() >= count:
			break
		if not out.has(id):
			out.append(id)
	return out.slice(0, count)


## 某玩家前 count 个部署位，转成线上格式 [q, r]。
func _slots(player_index: int, count: int = 6) -> Array:
	var out: Array = []
	for cell in Deployment.deploy_slots(2, player_index).slice(0, count):
		out.append([cell.x, cell.y])
	return out


func _side(race: String, player_index: int, count: int = 6) -> Dictionary:
	return {"race": race, "picks": _picks(race, count), "slots": _slots(player_index, count)}


func _two_sides(count: int = 6) -> Array:
	return [_side(UnitData.RACE_DRAGON, 0, count), _side(UnitData.RACE_ELF, 1, count)]


# ---------------------------------------------------------------- 开局

func _start_basics() -> void:
	_section = "start"
	var r: Dictionary = Game.start(2024, _two_sides())
	_ok(r["ok"], "合法开局成功（错误：%s）" % str(r.get("error", "")))
	if not r["ok"]:
		return
	var g = r["game"]
	_ok(g != null, "返回 Game 实例")
	var st: BattleState = g.state
	_ok(st != null, "state 已装配")
	_eq(st.players.size(), 2, "两名玩家")
	_eq(st.current_player, 0, "起始玩家是 0")
	_eq(st.phase, BattleState.Phase.ACTION, "开局即进入行动阶段")
	_eq(st.turn_number, 1, "已经是第 1 回合")
	_eq(g.tm.current_action_points(), 3, "起始玩家 3 个行动点")
	_eq(st.next_seq, 1, "动作序号从 1 开始")
	_ok(not st.game_over, "开局未结束")
	_ok(st.all_bosses_deployed(), "双方主将都已部署")
	_eq(st.units.size(), 14, "2 主将 + 双方各 6 个单位 = 14")


func _placement_matches() -> void:
	_section = "placement"
	var sides := _two_sides()
	var g = Game.start(2024, sides)["game"]
	var st: BattleState = g.state

	# 主将坐在固定顶点
	var boss0 := st.get_unit_at(Deployment.BOSS_POSITIONS_2P[0])
	var boss1 := st.get_unit_at(Deployment.BOSS_POSITIONS_2P[1])
	_ok(boss0 != null and boss0.owner == 0 and boss0.is_boss(), "玩家 0 主将在 (0,5)")
	_ok(boss1 != null and boss1.owner == 1 and boss1.is_boss(), "玩家 1 主将在 (0,-5)")

	# 每个普通单位都落在申报的格子上，且卡牌一致
	for p in 2:
		var expected: Array = sides[p]["slots"]
		var picks: Array = sides[p]["picks"]
		for k in expected.size():
			var cell := Vector2i(int(expected[k][0]), int(expected[k][1]))
			var u: UnitInstance = st.get_unit_at(cell)
			_ok(u != null, "玩家 %d 第 %d 格有单位" % [p, k])
			if u != null:
				_eq(u.unit_id, picks[k], "玩家 %d 第 %d 格的卡牌" % [p, k])
				_eq(u.owner, p, "玩家 %d 第 %d 格的归属" % [p, k])
			_ok(Deployment.is_valid_slot(2, p, cell), "玩家 %d 第 %d 格是合法部署位" % [p, k])

	# 占位表与单位一一对应
	_eq(st.occupancy.size(), st.units.size(), "占位表没有多余/遗漏")
	for u in st.units.values():
		_eq(st.occupancy.get(u.position, -1), u.id, "单位 %d 的占位一致" % u.id)


# ---------------------------------------------------------------- 拒绝非法输入

func _reject_bad_inputs() -> void:
	_section = "reject"

	# 玩家数
	_ok(not Game.start(1, [])["ok"], "0 名玩家被拒")
	_ok(not Game.start(1, [_side(UnitData.RACE_DRAGON, 0)])["ok"], "1 名玩家被拒")
	_ok(not Game.start(1, _two_sides() + [_side(UnitData.RACE_DRAGON, 0)])["ok"], "3 名玩家被拒")
	_ok(Game.start(1, [])["game"] == null, "失败时不返回半成品 Game")

	# 选卡
	var missing_color: Array = _two_sides()
	missing_color[0]["picks"] = ["wind_pterosaur", "wind_pterosaur"]
	_ok(not Game.start(1, missing_color)["ok"], "选卡数量不对被拒")

	var wrong_race: Array = _two_sides()
	wrong_race[0]["picks"] = _picks(UnitData.RACE_ELF)
	_ok(not Game.start(1, wrong_race)["ok"], "异族选卡被拒")

	var no_boss: Array = _two_sides()
	no_boss[1]["picks"][0] = "elf_queen"
	_ok(not Game.start(1, no_boss)["ok"], "选卡里混入主将被拒")

	var with_summon: Array = _two_sides()
	with_summon[0]["picks"][0] = "self_destruct_raptor"
	_ok(not Game.start(1, with_summon)["ok"], "选卡里混入召唤物被拒")

	# 落位
	var bad_slot: Array = _two_sides()
	bad_slot[0]["slots"][0] = [0, 0]                     # 中央晶石不是部署位
	_ok(not Game.start(1, bad_slot)["ok"], "非法部署位被拒")

	var dup_slot: Array = _two_sides()
	dup_slot[0]["slots"][1] = dup_slot[0]["slots"][0]
	_ok(not Game.start(1, dup_slot)["ok"], "同格重复放置被拒")

	var short_slots: Array = _two_sides()
	short_slots[0]["slots"] = short_slots[0]["slots"].slice(0, 5)
	_ok(not Game.start(1, short_slots)["ok"], "落位数量与选卡不符被拒")

	var enemy_slot: Array = _two_sides()
	enemy_slot[0]["slots"][0] = _slots(1, 6)[0]          # 用了对手的部署位
	_ok(not Game.start(1, enemy_slot)["ok"], "占对手部署位被拒")

	var bad_type: Array = _two_sides()
	bad_type[0]["slots"][0] = "x"
	_ok(not Game.start(1, bad_type)["ok"], "坐标类型错误被拒")

	# 失败原因可显示
	var r: Dictionary = Game.start(1, [])
	_ok(str(r["error"]).length() > 0, "失败时给出可显示的错误原因")


# ---------------------------------------------------------------- 动作循环

## 装配出来的对局要能直接跑：移动 → 攻击 → 结束回合 → 换人。
func _action_loop() -> void:
	_section = "action_loop"
	var sides := _two_sides()
	# 把两边的单位摆近一点，保证第一回合就能打起来
	sides[0]["slots"] = [[1, 4], [2, 3], [3, 2], [-1, 5], [-2, 5], [-3, 5]]
	sides[1]["slots"] = [[-1, -4], [-2, -3], [-3, -2], [1, -5], [2, -5], [3, -5]]
	var r: Dictionary = Game.start(99, sides)
	_ok(r["ok"], "开局成功")
	if not r["ok"]:
		return
	var g = r["game"]
	var st: BattleState = g.state

	# 取玩家 0 的一个单位，随便走一格
	var my_id := -1
	for u in st.units.values():
		if u.owner == 0 and not u.is_boss():
			my_id = u.id
			break
	_ok(my_id > 0, "找到玩家 0 的普通单位")
	var mover: UnitInstance = st.units[my_id]
	var dest = null
	for c in HexGrid.neighbours(mover.position):
		if HexGrid.is_in_radius(c) and not st.has_unit_at(c):
			dest = c
			break
	_ok(dest != null, "找到一个相邻空位")
	if dest == null:
		return
	var mv: Dictionary = g.apply({"seq": st.next_seq, "player": 0, "type": "move",
		"actor": my_id, "to": [dest.x, dest.y]})
	_ok(mv["ok"], "动作层直接可用：移动成功（错误：%s）" % mv["error"])
	_eq(g.tm.current_action_points(), 2, "移动后剩 2 AP")
	_eq(st.next_seq, 2, "序号推进")

	# 结束回合 → 换到玩家 1，并且进入玩家 1 的行动阶段
	var et: Dictionary = g.apply({"seq": st.next_seq, "player": 0, "type": "end_turn"})
	_ok(et["ok"], "结束回合成功")
	_eq(st.current_player, 1, "轮到玩家 1")
	_eq(st.phase, BattleState.Phase.ACTION, "玩家 1 已进入行动阶段")
	_eq(g.tm.current_action_points(), 3, "玩家 1 拿到 3 AP")
	_eq(st.turn_number, 2, "回合数递增")


func _quick_mode() -> void:
	_section = "quick"
	var sides := [_side(UnitData.RACE_DRAGON, 0, 4), _side(UnitData.RACE_ELF, 1, 4)]
	var r: Dictionary = Game.start(5, sides, true)
	_ok(r["ok"], "快速模式（4 选）开局成功（错误：%s）" % str(r.get("error", "")))
	if r["ok"]:
		_eq(r["game"].state.units.size(), 10, "2 主将 + 双方各 4 个单位")
	# 快速模式选 6 个应被拒
	var six := [_side(UnitData.RACE_DRAGON, 0, 6), _side(UnitData.RACE_ELF, 1, 6)]
	_ok(not Game.start(5, six, true)["ok"], "快速模式传 6 个被拒")


# ---------------------------------------------------------------- 快照

func _snapshot_roundtrip() -> void:
	_section = "snapshot"
	var g = Game.start(321, _two_sides())["game"]
	var snap: Dictionary = g.snapshot()
	_ok(not snap.is_empty(), "snapshot 非空")
	_eq(snap.get("version", -1), BattleState.SERIALIZE_VERSION, "快照带版本号")

	var back = Game.from_snapshot(snap)
	_ok(back != null, "从快照恢复成功")
	if back == null:
		return
	_ok(_deep_eq(g.snapshot(), back.snapshot()), "恢复后快照完全一致")
	_eq(back.tm.current_action_points(), g.tm.current_action_points(), "恢复后 AP 一致")
	_eq(back.state.current_player, g.state.current_player, "恢复后当前玩家一致")

	# 恢复出来的对局要继续能接动作
	var st: BattleState = back.state
	var r: Dictionary = back.apply({"seq": st.next_seq, "player": 0, "type": "pass"})
	_ok(r["ok"], "恢复后的对局可以继续接受动作（错误：%s）" % r["error"])

	# JSON 文本往返
	var js: String = g.to_json()
	var back2 = Game.from_json(js)
	_ok(back2 != null, "从 JSON 文本恢复成功")
	if back2 != null:
		_ok(_deep_eq(g.snapshot(), back2.snapshot()), "JSON 往返后快照一致")
	# 坏输入不崩
	_ok(Game.from_json("{oops") == null, "坏 JSON 返回 null")
	_ok(Game.from_snapshot({}) == null, "空快照返回 null")


func _restore_midgame() -> void:
	_section = "restore_midgame"
	var g = Game.start(4321, _two_sides())["game"]
	var st: BattleState = g.state
	# 播几条动作
	for act in [
		{"seq": 1, "player": 0, "type": "pass"},
		{"seq": 2, "player": 0, "type": "end_turn"},
		{"seq": 3, "player": 1, "type": "pass"},
	]:
		g.apply(act)
	var snap: Dictionary = g.snapshot()
	var actions := [
		{"seq": 4, "player": 1, "type": "end_turn"},
		{"seq": 5, "player": 0, "type": "pass"},
	]
	for act in actions:
		g.apply(act)

	# 从快照恢复后重播同样的剩余动作，落点必须一致
	var back = Game.from_snapshot(snap)
	for act in actions:
		var r: Dictionary = back.apply(act)
		_ok(r["ok"], "恢复后重播 %s 成功（错误：%s）" % [act["type"], r["error"]])
	_ok(_deep_eq(g.snapshot(), back.snapshot()), "快照续推与在线推演结果一致")


func _determinism() -> void:
	_section = "determinism"
	var a = Game.start(777, _two_sides())["game"]
	var b = Game.start(777, _two_sides())["game"]
	_ok(_deep_eq(a.snapshot(), b.snapshot()), "同种子同输入开出的局完全一致")
	var c = Game.start(778, _two_sides())["game"]
	_ok(not _deep_eq(a.snapshot(), c.snapshot()), "不同种子开出的局不同（rng 不同）")


## 端到端：装配出来的对局能一路打到主将阵亡，把整条链路走通。
## 主将血量压到 1、贴脸放置，缩短回合数；用种子筛选出必中的那一刀，
## 断言才有意义（不能靠「没命中就跳过」蒙混）。
func _play_to_game_over() -> void:
	_section = "game_over"
	for seed_value in range(1, 200):
		var setup: Dictionary = _setup_boss_kill(seed_value)
		var g = setup["game"]
		var st: BattleState = g.state
		var enemy_boss: UnitInstance = st.units[setup["boss_id"]]
		var r: Dictionary = g.apply({"seq": st.next_seq, "player": 0, "type": "attack",
			"actor": setup["attacker_id"], "target": setup["boss_id"]})
		_ok(r["ok"], "对主将的攻击被执行（错误：%s）" % r["error"])
		if not r["ok"]:
			return
		if enemy_boss.is_alive():
			continue   # 这刀没命中，换种子
		_ok(st.game_over, "主将阵亡后对局结束")
		_eq(st.winner, 0, "赢家是玩家 0")
		var has_over := false
		for ev in r["events"]:
			if ev["type"] == "game_over":
				has_over = true
		_ok(has_over, "产生了 game_over 事件")
		var after: Dictionary = g.apply({"seq": st.next_seq, "player": 0, "type": "pass"})
		_eq(after["error"], "not_action_phase", "对局结束后动作被拒")
		return
	_ok(false, "200 颗种子内没有一击命中主将的排列")


## 摆一个「一血主将贴脸站着我方机炮雷龙」的局面。
## 返回新生成的两个单位 id —— 不能靠 unit_id 反查：选卡里本来就可能有同名牌。
func _setup_boss_kill(seed_value: int) -> Dictionary:
	var sides := _two_sides()
	sides[0]["slots"] = [[1, 4], [2, 3], [3, 2], [-1, 5], [-2, 5], [-3, 5]]
	sides[1]["slots"] = [[-1, -4], [-2, -3], [-3, -2], [1, -5], [2, -5], [3, -5]]
	var g = Game.start(seed_value, sides)["game"]
	var st: BattleState = g.state
	# 清掉中间两格，摆成一血主将贴脸
	for cell in [Vector2i(1, 3), Vector2i(2, 3)]:
		var occ: UnitInstance = st.get_unit_at(cell)
		if occ != null:
			st.remove_unit(occ.id)
	var boss_id: int = st.spawn_unit("elf_queen", 1, Vector2i(1, 3))
	st.units[boss_id].hp = 1
	var attacker_id: int = st.spawn_unit("gatling_thunder_dragon", 0, Vector2i(2, 3))
	return {"game": g, "boss_id": boss_id, "attacker_id": attacker_id}


# ---------------------------------------------------------------- 汇总

func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("开局装配层全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
