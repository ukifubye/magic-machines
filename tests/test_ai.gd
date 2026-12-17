extends SceneTree
## 贪心 AI（`src/ai/battle_ai.gd`）验收：
##   ① 出招合法（全部经 ActionLayer）；② 同种子同局面决策完全一致；
##   ③ 有一击必杀时优先打它；④ 整局连打不卡死、不产生非法动作。
## 运行：godot --headless --path . --script res://tests/test_ai.gd

const Game = preload("res://src/core/game.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const BattleAI = preload("res://src/ai/battle_ai.gd")
const Stats = preload("res://src/core/stats.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	_basic()
	_determinism()
	_kill_preference()
	_attack_over_move()
	_skills()
	_skills_in_self_play()
	_formation()
	_play_until_game_over()
	_report()


# ---------------------------------------------------------------- 用例

func _basic() -> void:
	var g = _mk(7)
	var a: Dictionary = BattleAI.next_action(g)
	_ok(not a.is_empty(), "开局能给出动作")
	_ok(a.has("type"), "动作带 type")
	a["seq"] = g.state.next_seq
	a["player"] = g.state.current_player
	var r: Dictionary = g.apply(a)
	_ok(r["ok"], "首条动作合法（%s）" % str(r["error"]))
	_ok(r["events"] is Array, "返回事件数组")


func _determinism() -> void:
	var g1 = _mk(11)
	var g2 = _mk(11)
	var s1: Array = BattleAI.play_turn(g1)
	var s2: Array = BattleAI.play_turn(g2)
	_ok(s1.size() > 0, "AI 打完了一整个回合")
	_ok(_deep_eq(s1, s2), "同种子下动作序列一致")
	_ok(g1.to_json() == g2.to_json(), "同种子下局面快照一致")
	_ok(str(s1[s1.size() - 1]["type"]) == "end_turn", "回合以 end_turn 收尾")
	_ok(g1.state.current_player == 1, "打完轮到对手")


func _kill_preference() -> void:
	var g = _mk(5)
	var st: BattleState = g.state
	# 找一个不走贯穿的己方单位，把某个敌人挪到它旁边并打成 1 血
	var attacker = null
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var u = st.units[id]
		if u.owner == 0 and u.is_alive() and not u.has_trait(UnitData.TRAIT_PIERCE_LASER):
			attacker = u
			break
	_ok(attacker != null, "找到普通攻击单位")
	if attacker == null:
		return

	var spot = null
	for c in HexGrid.neighbours(attacker.position):
		if HexGrid.is_in_radius(c) and not st.has_unit_at(c):
			spot = c
			break
	_ok(spot != null, "身边有空格可以放目标")
	if spot == null:
		return

	var victim = null
	for id in ids:
		var u = st.units[id]
		if u.owner == 1 and u.is_alive() and not u.is_boss():
			victim = u
			break
	_ok(victim != null, "找到一个敌方普通单位")
	if victim == null:
		return

	st.move_unit(victim.id, spot)
	victim.hp = 1

	var a: Dictionary = BattleAI.next_action(g)
	_ok(str(a.get("type", "")) == "attack", "残血目标在侧翼时选择攻击")
	_ok(int(a.get("target", -1)) == victim.id, "优先打能一击必杀的目标")


func _attack_over_move() -> void:
	var g = _mk(13)
	# 让双方直接贴脸：先跑一轮 AI，再找是否存在任何可攻击目标
	BattleAI.play_turn(g)          # 0 号回合结束
	BattleAI.play_turn(g)          # 1 号回合结束
	var st: BattleState = g.state
	var any_attack := false
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		if st.units[id].owner == st.current_player:
			if not g.available_for(id)["attack"].is_empty():
				any_attack = true
	if any_attack:
		_ok(str(BattleAI.next_action(g)["type"]) == "attack", "有攻击机会时不移动")


## 技能策略：治疗要落在残血的人身上，召唤 / 鼓舞要真的给出动作。
func _skills() -> void:
	# ① 治疗：圣武士残血时优先治自己
	var g = _mk(17)
	_end_turn(g, 0)
	var st: BattleState = g.state
	var paladin = _find_unit(st, 1, "dark_elf_paladin")
	_ok(paladin != null, "找到暗精灵圣武士")
	if paladin != null:
		paladin.charges = 3
		paladin.hp = 1
		# 全局竞价里「变熊」等技能可能分更高，所以这里验证治疗策略本身
		var heal: Dictionary = BattleAI._skill_candidate(st, paladin, "paladin_heal")
		_ok(not heal.is_empty(), "残血时圣光疗愈可用")
		if not heal.is_empty():
			_ok(int(heal["action"]["args"]["target"]) == paladin.id, "治疗目标选残血的自己")
		var a: Dictionary = BattleAI.next_action(g)
		_ok(str(a.get("type", "")) == "skill", "有技能可放时优先用技能（实际 %s）" % str(a))

	# ② 召唤：德鲁伊有充能且身边有空位
	g = _mk(19)
	_end_turn(g, 0)
	st = g.state
	var druid = _find_unit(st, 1, "druid")
	_ok(druid != null, "找到德鲁伊")
	if druid != null:
		druid.charges = 3
		var cand: Dictionary = BattleAI._skill_candidate(st, druid, "druid_summon")
		_ok(not cand.is_empty(), "德鲁伊能召唤")
		if not cand.is_empty():
			_ok(int(cand["action"]["args"]["amount"]) == 1, "召唤数量取 1")

	# ③ 鼓舞之歌：女王 3 格内友军够多时可用
	var queen = _find_unit(st, 1, "elf_queen")
	_ok(queen != null, "找到精灵女王")
	if queen != null:
		queen.charges = 3
		var cand2: Dictionary = BattleAI._skill_candidate(st, queen, "queen_inspire_song")
		_ok(not cand2.is_empty(), "女王周围友军 ≥2 时可用鼓舞之歌")
		if not cand2.is_empty():
			_ok(str(cand2["action"]["skill"]) == "queen_inspire_song", "技能 id 正确")
			_ok(float(cand2["score"]) > 0.0, "技能有正分")


## 真实自博弈里确实会用到技能（不是只有单测能触发）。
func _skills_in_self_play() -> void:
	var used := 0
	for seed_value in [3, 5, 9, 11]:
		var g = _mk(seed_value)
		var plies := 0
		while not g.state.game_over and plies < 40:
			plies += 1
			for a in BattleAI.play_turn(g):
				if str(a["type"]) == "skill":
					used += 1
	_ok(used > 0, "自博弈中确实用到了技能（%d 次）" % used)


## 连打 60 个回合：每一步都必须合法，且不能卡死（不会连续空转）。
func _play_until_game_over() -> void:
	for seed_value in [3, 5, 9]:
		var g = _mk(seed_value)
		var plies := 0
		var stuck := 0
		var bad := false
		while not g.state.game_over and plies < 60:
			plies += 1
			var before_player: int = g.state.current_player
			var applied: Array = BattleAI.play_turn(g)
			if applied.is_empty():
				bad = true
				break
			var last: Dictionary = applied[applied.size() - 1]
			if str(last["type"]) != "end_turn" and not g.state.game_over:
				bad = true
				break
			if g.state.current_player == before_player and not g.state.game_over:
				stuck += 1
			else:
				stuck = 0
			if stuck >= 2:
				bad = true
				break
		_ok(not bad, "种子 %d：%d 个回合内没有非法动作 / 卡死" % [seed_value, plies])
		_ok(plies > 1, "种子 %d：至少打过一个完整回合" % seed_value)


# ---------------------------------------------------------------- 工具

func _mk(seed_value: int):
	var sides: Array = [
		{"race": UnitData.RACE_DRAGON,
			"picks": Deployment.default_lineup(UnitData.RACE_DRAGON),
			"slots": _slots(0)},
		{"race": UnitData.RACE_ELF,
			"picks": Deployment.default_lineup(UnitData.RACE_ELF),
			"slots": _slots(1)},
	]
	var r: Dictionary = Game.start(seed_value, sides)
	if not r["ok"]:
		push_error("开局失败：" + str(r["error"]))
		return null
	return r["game"]


func _slots(seat: int) -> Array:
	var out: Array = []
	for cell in Deployment.deploy_slots(2, seat):
		out.append([cell.x, cell.y])
	return out


## 种族阵型（v4）：精灵以女王的 3 格圈为防线、龙族进攻（含主将）、同种子仍然确定。
func _formation() -> void:
	BattleAI.disabled_features = {}
	var g = _mk(23)
	_end_turn(g, 0)                      # 轮到精灵
	var st: BattleState = g.state
	var queen = _find_unit(st, 1, "elf_queen")
	var dboss = _find_unit(st, 0, "mechanical_dragon_lord")
	_ok(queen != null and dboss != null, "找到双方主将")
	if queen == null or dboss == null:
		return
	# 挑一个精灵普通单位当「防守者」
	var defender = null
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var u = st.units[id]
		if u.owner == 1 and not u.is_boss() and not u.is_building():
			defender = u
			break
	_ok(defender != null, "找到精灵防守单位")
	if defender == null:
		return

	# ① 谁走防守反击
	_ok(BattleAI._is_elf_defender(st, defender), "精灵普通单位走防守阵型")
	_ok(not BattleAI._is_elf_defender(st, queen), "女王不是普通防守者")
	_ok(not BattleAI._is_elf_defender(st, dboss), "龙族主将不是防守者")
	BattleAI.disabled_features = {"formation": true}
	_ok(not BattleAI._is_elf_defender(st, defender), "关闭 formation 后回到旧逻辑")
	BattleAI.disabled_features = {}

	# ② 清场：只留双方主将 + 防守者，便于单独验证走位
	for id in ids:
		var u = st.units[id]
		if u.id != queen.id and u.id != dboss.id and u.id != defender.id:
			st.remove_unit(u.id)

	# 防守者被丢在圈外很远的地方（离龙王也远，打不到任何人）
	var far = null
	for q in range(-5, 6):
		for r in range(-5, 6):
			var c := Vector2i(q, r)
			if HexGrid.is_in_radius(c) and not st.has_unit_at(c) \
					and HexGrid.distance(c, queen.position) >= 6 and HexGrid.distance(c, dboss.position) >= 6:
				far = c
	_ok(far != null, "找到离女王和龙王都远的格子")
	if far == null:
		return
	st.move_unit(defender.id, far)
	var before := HexGrid.distance(defender.position, queen.position)
	var mv: Dictionary = BattleAI._defender_move(g, st, defender)
	_ok(not mv.is_empty(), "圈外的防守者会走位")
	if not mv.is_empty():
		var to := Vector2i(int(mv["action"]["to"][0]), int(mv["action"]["to"][1]))
		_ok(HexGrid.distance(to, queen.position) < before, "防守者走位是缩短到女王的距离")
	# 已在圈内：原地待命
	var inside = null
	for c in HexGrid.cells_within(queen.position, BattleAI.QUEEN_RADIUS):
		if c != queen.position and HexGrid.is_in_radius(c) and not st.has_unit_at(c):
			inside = c
			break
	_ok(inside != null, "女王圈里有空格")
	var engaged_cell = _cell_at_distance(st, queen.position, BattleAI.ADVANCE_HOLD)
	_ok(engaged_cell != null, "找到离女王恰为交战距离的格子")
	if inside != null and engaged_cell != null:
		st.move_unit(defender.id, inside)
		# 敌人还远（未交战）：圈内的防守者向前贴近，但不出圈、不进近战
		_ok(not BattleAI._formation_engaged(st, queen), "敌人远时未交战")
		var adv: Dictionary = BattleAI._defender_move(g, st, defender)
		if not adv.is_empty():
			var ato := Vector2i(int(adv["action"]["to"][0]), int(adv["action"]["to"][1]))
			_ok(HexGrid.distance(ato, queen.position) <= BattleAI.QUEEN_RADIUS, "推进的队员不出女王圈")
			_ok(BattleAI._nearest_enemy_distance(st, 1, ato) < BattleAI._nearest_enemy_distance(st, 1, inside),
				"推进的队员比原位更靠近敌人")
		# 敌人逼近到交战距离：圈内的防守者原地待命
		var saved_boss: Vector2i = dboss.position
		st.move_unit(dboss.id, engaged_cell)
		_ok(BattleAI._formation_engaged(st, queen), "敌人进入交战距离")
		_ok(BattleAI._defender_move(g, st, defender).is_empty(), "交战时圈内的防守者原地待命")
		st.move_unit(dboss.id, saved_boss)

	# ③ 女王带队（交战时）：落点罩住的友军只会更多，且最终停下
	st.move_unit(dboss.id, engaged_cell)
	st.move_unit(defender.id, far)
	var guard := 0
	while guard < 8:
		guard += 1
		var qm: Dictionary = BattleAI._queen_move(g, st, queen)
		if qm.is_empty():
			break
		var cur_score: float = BattleAI._queen_cell_score(st, queen, queen.position)
		var to := Vector2i(int(qm["action"]["to"][0]), int(qm["action"]["to"][1]))
		_ok(BattleAI._queen_cell_score(st, queen, to) > cur_score, "女王只走向严格更好的落点")
		st.move_unit(queen.id, to)
	_ok(guard < 8, "女王走位会收敛（不来回横跳）")

	# ④ 反击只为击杀：敌人要走一步才打得到时，普通一击不出圈，能打死才出圈
	st.move_unit(defender.id, queen.position + Vector2i(1, 0) if not st.has_unit_at(queen.position + Vector2i(1, 0)) else inside)
	var reach := 1
	if str(UnitData.get_unit(defender.unit_id).get("attack_type", "melee")) == UnitData.ATTACK_RANGED:
		reach = Stats.effective_range(defender, st)
	var foe_cell = null
	for c in HexGrid.cells_within(defender.position, reach + 1):
		if HexGrid.is_in_radius(c) and not st.has_unit_at(c) and HexGrid.distance(c, defender.position) == reach + 1:
			foe_cell = c
			break
	_ok(foe_cell != null, "找到「要走一步才打得到」的格子")
	if foe_cell != null:
		st.move_unit(dboss.id, foe_cell)
		dboss.hp = dboss.max_hp()
		var sortie: Dictionary = BattleAI._best_move_then_attack(g, st, [defender.id])
		_ok(sortie.is_empty(), "打不死人就不出圈")
		dboss.hp = 1
		sortie = BattleAI._best_move_then_attack(g, st, [defender.id])
		_ok(not sortie.is_empty(), "能一击必杀就出圈")

	# ⑤ 龙族主将不再原地待命；有护卫时不冲在最前面
	var g2 = _mk(29)
	var st2: BattleState = g2.state
	var boss2 = _find_unit(st2, 0, "mechanical_dragon_lord")
	_ok(boss2 != null, "找到龙王")
	if boss2 != null:
		var ids2: Array = st2.units.keys()
		ids2.sort()
		var escorts: Array = []
		for id in ids2:
			var u = st2.units[id]
			if u.owner == 0 and u.id != boss2.id:
				escorts.append(u.id)
		var front := BattleAI._front_distance(st2, boss2)
		_ok(front > 0, "有护卫时前线距离有效（%d）" % front)
		var adv: Dictionary = BattleAI._advance_move(g2, st2, boss2)
		if not adv.is_empty():
			var to2 := Vector2i(int(adv["action"]["to"][0]), int(adv["action"]["to"][1]))
			_ok(BattleAI._nearest_enemy_distance(st2, 0, to2) >= front, "龙王不越过己方最前线")
		for id in escorts:
			st2.remove_unit(id)
		_ok(BattleAI._front_distance(st2, boss2) == -1, "护卫死光后不再限制")
		var free_adv: Dictionary = BattleAI._advance_move(g2, st2, boss2)
		_ok(not free_adv.is_empty(), "没有护卫时龙王主动前压，不再龟缩")

	# ⑥ 阵型改造后同种子整回合依旧一致
	BattleAI.disabled_features = {}
	var a1 = _mk(31)
	var a2 = _mk(31)
	BattleAI.play_turn(a1)
	BattleAI.play_turn(a2)
	BattleAI.play_turn(a1)
	BattleAI.play_turn(a2)
	_ok(a1.to_json() == a2.to_json(), "阵型改造后两回合快照仍然确定")

	# ⑦ 推进阵型：对手一动不动时，精灵整队前压，直到进入交战距离为止
	var g3 = _mk(5)
	var st3: BattleState = g3.state
	var q3 = _find_unit(st3, 1, "elf_queen")
	var start_gap := BattleAI._nearest_enemy_distance(st3, 1, q3.position)
	var moved_cells := 0
	for i in 8:
		_end_turn(g3, 0)
		BattleAI.play_turn(g3)
	var end_gap := BattleAI._nearest_enemy_distance(st3, 1, q3.position)
	_ok(start_gap > BattleAI.ADVANCE_HOLD, "开局双方不在交战距离（%d）" % start_gap)
	_ok(end_gap < start_gap, "对手不动时女王带队前压（%d → %d）" % [start_gap, end_gap])
	var lagging := 0
	for id in st3.units.keys():
		var u = st3.units[id]
		if u.owner == 1 and u.id != q3.id and u.is_alive() and HexGrid.distance(u.position, q3.position) > 4:
			lagging += 1
	_ok(lagging <= 1, "推进后基本没有掉队的单位（掉队 %d）" % lagging)


## 棋盘内、无单位、与 center 恰好相距 d 的格子（按 q, r 排序取第一个）；没有则 null。
func _cell_at_distance(st, center: Vector2i, d: int):
	for q in range(-5, 6):
		for r in range(-5, 6):
			var c := Vector2i(q, r)
			if HexGrid.is_in_radius(c) and not st.has_unit_at(c) and HexGrid.distance(c, center) == d:
				return c
	return null


## 让指定玩家结束回合（AI 用例里用它把回合交到玩家 1 手上）。
func _end_turn(g, player: int) -> void:
	var r: Dictionary = g.apply({"seq": g.state.next_seq, "player": player, "type": "end_turn"})
	_ok(r["ok"], "结束玩家 %d 的回合" % player)


func _find_unit(st, owner: int, unit_id: String):
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var u = st.units[id]
		if u.owner == owner and u.unit_id == unit_id:
			return u
	return null


func _deep_eq(a, b) -> bool:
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
		print("AI 全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
