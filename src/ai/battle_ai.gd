extends RefCounted
class_name BattleAI
## 贪心 AI（v1）：只走公开接口，本类不做任何规则判定。
##
## 合法性全部来自 `Game.available_for()` 与 `ActionLayer.apply_action()`——
## AI 只负责「挑一个看起来最好的动作」，被拒时会停下而不是硬改状态。
##
## 每次只出一条动作；调用方 apply 之后重新询问（局面变了，旧结论作废）。
## 决策顺序：
##   ① 能打就打：一击必杀 > 打主将 > 伤害高 > 目标残血
##   ② 打不到就靠近：往最近敌人方向走，且必须**严格缩短**距离
##   ③ 都不行 → end_turn
##
## v2/v3：24 个主动技能全部参与评估；速射分骰、击退方向、游侠风筝、主将不冒进、
## 「先走位再攻击」的两步评估。详见 `docs/todo.md`。
##
## 确定性：单位按 id 升序、目标按 id 升序、格子按 (q, r) 排序；
## 本类不调用任何随机数，骰子只在 `apply_action` 内部走 `state.rng`。

const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const Stats = preload("res://src/core/stats.gd")
const Rules = preload("res://src/core/rules.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")

## 一击必杀的权重，必须压过任何普通攻击的收益。
const KILL_BONUS := 1000.0
const BOSS_BONUS := 120.0
## 被禁用的技能 id（调试 / 难度分级 / 消融实验用）。默认全开。
static var disabled_skills: Dictionary = {}
## 被禁用的行为开关（消融实验用）：combo 两步评估 / kite 远程站桩 / boss_hold 主将不冒进。
static var disabled_features: Dictionary = {}

## 单回合动作数上限：防止任何情况下死循环（规则上 3 AP 用不到这个数）。
const MAX_ACTIONS_PER_TURN := 40


## 返回下一步动作（**不含** seq / player，由调用方补齐）。
## 无棋可走时返回 `{"type": "end_turn"}`；对局已结束时返回空字典。
static func next_action(game, player: int = -1) -> Dictionary:
	var st: BattleState = game.state
	if st.game_over or st.phase != BattleState.Phase.ACTION:
		return {}
	var p := player if player >= 0 else int(st.current_player)
	var ids := _own_ids(st, p)
	if ids.is_empty():
		return {"type": "end_turn"}

	# ① 攻击与技能：同场竞价，取分数最高的一条
	var ap: int = game.tm.current_action_points()
	var best: Dictionary = {}
	var best_score := 0.0
	for uid in ids:
		var u: UnitInstance = st.units[uid]
		var avail: Dictionary = game.available_for(uid)

		var targets: Array = avail["attack"].duplicate()
		targets.sort()          # available_for 的字典序不可靠，排序保证确定性
		for tid in targets:
			if not st.units.has(tid):
				continue
			var t: UnitInstance = st.units[tid]
			var score := _attack_score(u, t, st)
			if score > best_score:
				best_score = score
				best = _attack_action(u, t, st)

		if ap <= 0:
			continue
		var skills: Array = avail["skill"].duplicate()
		skills.sort()
		for sid in skills:
			var cand := _skill_candidate(st, u, sid, ap)
			if cand.is_empty():
				continue
			if float(cand["score"]) > best_score:
				best_score = float(cand["score"])
				best = cand["action"]
	if not best.is_empty():
		return best

	# ② 靠近敌人
	var mv := _best_move(game, st, ids)
	if not mv.is_empty():
		return mv

	# ③ 收工
	return {"type": "end_turn"}


## 把当前玩家的整个回合打完（含 end_turn），返回实际执行的动作序列。
## 供无头测试与「AI 托管」使用；场景里为了逐条播放动画，走的是自己的一步循环。
static func play_turn(game) -> Array:
	var applied: Array = []
	var guard := 0
	while guard < MAX_ACTIONS_PER_TURN:
		guard += 1
		var st: BattleState = game.state
		if st.game_over or st.phase != BattleState.Phase.ACTION:
			break
		var a := next_action(game)
		if a.is_empty():
			break
		a["seq"] = st.next_seq
		a["player"] = st.current_player
		var r: Dictionary = game.apply(a)
		if not r["ok"]:
			# 走到了这里说明 AI 与动作层口径不一致，是缺陷；不要重试，直接停手。
			push_error("AI 动作被拒：%s → %s" % [str(a), str(r["error"])])
			break
		applied.append(a)
		if str(a["type"]) == "end_turn":
			break
	return applied


# ---------------------------------------------------------------- 打分

static func _attack_score(attacker: UnitInstance, target: UnitInstance, st: BattleState) -> float:
	var dmg := float(Stats.effective_attack(attacker, st))
	var red: Dictionary = Stats.damage_reduction(st, target)
	dmg = maxf(dmg - float(red.get("red", 0)), 0.0)
	# 基础分：伤害为主，残血目标略微优先
	var score := dmg * 10.0 + (100.0 - float(target.hp)) / 10.0
	if dmg >= float(target.hp):
		score += KILL_BONUS
	if target.is_boss():
		score += BOSS_BONUS
	return score


static func _attack_action(attacker: UnitInstance, target: UnitInstance, st: BattleState = null) -> Dictionary:
	# 贯穿单位不是「点目标」而是「点方向」，否则动作层会按普通攻击解析而报错
	if attacker.has_trait(UnitData.TRAIT_PIERCE_LASER):
		var d := _dir_towards(attacker.position, target.position)
		return {"type": "attack", "actor": attacker.id, "args": {"dir": [d.x, d.y]}}
	if st != null:
		var rapid := _rapid_action(attacker, target, st)
		if not rapid.is_empty():
			return rapid
		if attacker.has_trait(UnitData.TRAIT_UNSTOPPABLE):
			var pd := _best_push_dir(st, attacker, target)
			if pd != Vector2i.ZERO:
				return {"type": "attack", "actor": attacker.id, "target": target.id,
					"args": {"push_dir": [pd.x, pd.y]}}
	return {"type": "attack", "actor": attacker.id, "target": target.id}


## 连续速射：攻击力 +1、射程 -1。目标落在缩短后的射程内就改用速射（白赚 1 颗骰）。
## 骰子先够目标「期望击杀」，多出来的分给另一个更弱的目标。
## 每颗骰命中概率：打黑色主将 1/6，打彩色单位 1/3（本色 + 黑色万能）。
static func _rapid_action(attacker: UnitInstance, target: UnitInstance, st: BattleState) -> Dictionary:
	if not attacker.has_trait(UnitData.TRAIT_RAPID_FIRE):
		return {}
	var rapid_range := Stats.effective_range(attacker, st) - 1
	if rapid_range < 1:
		return {}
	var in_range: Dictionary = Rules.attack_range(attacker, st, rapid_range)
	if not in_range.has(target.position):
		return {}
	var total := Stats.effective_attack(attacker, st) + 1
	var need := mini(total, _dice_to_kill(target))
	var split: Array = [{"target": target.id, "dice": need}]
	if total > need:
		var second = null
		for c in in_range.keys():
			var t: UnitInstance = st.get_unit_at(c)
			if t == null or t.id == target.id or t.owner == attacker.owner:
				continue
			if second == null or t.hp < second.hp or (t.hp == second.hp and t.id < second.id):
				second = t
		if second != null:
			split.append({"target": second.id, "dice": total - need})
		else:
			split[0]["dice"] = total
	return {"type": "attack", "actor": attacker.id, "target": target.id,
		"args": {"mode": "rapid", "split": split}}


## 期望要掷多少颗骰才能打死目标（至少 1）。
static func _dice_to_kill(t: UnitInstance) -> int:
	var per_six := 1 if t.is_boss() else 2     # 6 面里有几面算命中
	return maxi(int(ceil(float(t.hp) * 6.0 / float(per_six))), 1)


## 势不可挡的击退方向：把目标推到「我方更多单位贴着」的空格里（下一击更容易围上）；
## 都一样就顺着攻击方向往外推。推不动（出界 / 被占）的方向不考虑。
static func _best_push_dir(st: BattleState, attacker: UnitInstance, target: UnitInstance) -> Vector2i:
	var best := Vector2i.ZERO
	var best_score := -1
	var away := _dir_towards(attacker.position, target.position)
	for d in HexGrid.DIRECTIONS:
		var dest: Vector2i = target.position + d
		if not HexGrid.is_in_radius(dest) or st.has_unit_at(dest):
			continue
		var friends := 0
		for nb in HexGrid.neighbours(dest):
			var u: UnitInstance = st.get_unit_at(nb)
			if u != null and u.owner == attacker.owner and u.id != attacker.id:
				friends += 1
		var sc := friends * 2 + (1 if d == away else 0)
		if sc > best_score:
			best_score = sc
			best = d
	return best


# ---------------------------------------------------------------- 技能

## 给一个技能打分。返回 {"action": {...}, "score": float}；不划算 / 条件不满足返回 {}。
##
## 这里逐条写策略而不是「能放就放」：技能基本都要花 1 AP 和 ○，
## 乱放会挤掉攻击。**参数的取值规则必须与技能实现的前置校验一致**，
## 否则会发出必然被拒的动作（动作层拒绝后 AI 会停手，回合白费）。
static func _skill_candidate(st: BattleState, u: UnitInstance, sid: String, ap: int = 99) -> Dictionary:
	if u.has_status(UnitInstance.STATUS_STUN) or disabled_skills.has(sid):
		return {}
	match sid:
		# ── 治疗 ──
		"paladin_heal":
			var t = _best_heal_target(st, u)
			if t == null:
				return {}
			var missing: int = t.max_hp() - t.hp
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"target": t.id}}, 30.0 + float(missing) * 4.0)
		"treant_grow":
			if not _heal_has_effect(u):
				return {}
			var amount: int = mini(u.charges, u.max_hp() - u.hp)
			if amount < 1:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"amount": amount}}, 26.0 + float(amount) * 4.0)
		# 召唤要花全队共享的 1 AP，只有在还有富余行动点时才做——
		# 否则等于用行动点换一个很快会死的召唤物，自博弈里龙族就是这么输的。
		"factory_produce", "druid_summon":
			var summon_id := "self_destruct_raptor" if sid == "factory_produce" else "wolf_spirit"
			if u.charges < 1 or st.count_units(summon_id, u.owner) >= 3:
				return {}
			if st.empty_neighbours(u.position).is_empty():
				return {}
			# 自爆迅龙只有 ❤2 ⚔1，生产它几乎不增加战力；消融实验里单关「生产」
			# 龙族胜率 3/20 → 14/20。所以只在 AP 充裕（≥3）、且战场上没有近身交战时才做，
			# 分数压到比一次普通攻击还低，让行动点优先打人。
			if ap < 3 or _enemies_within(st, u.owner, u.position, 3) > 0:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"amount": 1}}, 8.0)
		# ── 增益 / 减益 ──
		"sword_guard":
			if _adjacent_ally_count(st, u) < 1:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}}, 24.0)
		"queen_guard_song":
			var n := _enemies_within(st, u.owner, u.position, 3)
			if n < 2:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}},
				30.0 + float(n) * 5.0)
		"queen_inspire_song":
			var n2 := _allies_within(st, u.owner, u.position, 3)
			if n2 < 2:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}},
				26.0 + float(n2) * 4.0)
		"ranger_invisible":
			if _enemies_within(st, u.owner, u.position, 2) < 1:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}}, 28.0)
		"druid_beast":
			if u.has_status(UnitInstance.STATUS_BEAST):
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}}, 45.0)
		"prince_mirror":
			if u.charges < 2 or u.is_illusion or _has_illusion(st, u.owner):
				return {}
			if st.empty_neighbours(u.position).is_empty():
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}}, 45.0)
		# 攻击前自我强化：只有这一回合确实能打出去才值得花 AP
		"gatling_incendiary", "gatling_frost":
			if not _has_attack_target(st, u):
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}}, 42.0)
		# ── 伤害 ──
		"treant_quake":
			var n3 := _enemies_within(st, u.owner, u.position, 1)
			if n3 < 2:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}},
				35.0 + float(n3) * 10.0)
		"raptor_explode":
			var n4 := _enemies_within(st, u.owner, u.position, 1)
			if not (n4 >= 2 or (u.hp <= 1 and n4 >= 1)):
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}}, 70.0)
		"trex_bite":
			var t2 = _weakest_adjacent_enemy(st, u)
			if t2 == null:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"target": t2.id}}, 44.0)
		"lord_laser":
			var t3 = _weakest_enemy_in_range(st, u, 3)
			if t3 == null:
				return {}
			# 技能要求「至少有一个己方能攻击该目标」，否则必然 skill_failed
			if not _has_laser_member(st, u, t3):
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"target": t3.id}}, 50.0)
		"lord_roar":
			var dir := _best_cone_dir(st, u)
			if dir == Vector2i.ZERO:
				return {}
			var hit := _enemies_in_cone_count(st, u, dir)
			if hit < 2:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"dir": [dir.x, dir.y]}}, 40.0 + float(hit) * 10.0)
		# ── 走位 / 充能 / 贯穿 ──
		"mage_surge":
			# 激荡只在「真的命中」时兑现，且下一击还要再花 1 AP：行动点紧时不做
			if ap < 2 or u.has_attacked or u.charges < 1 or not _has_attack_target(st, u):
				return {}
			var x := mini(u.charges, 2)
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {"amount": x}},
				34.0 + float(x) * 4.0)
		"treant_sap":
			# 用 1❤ 换 1○ 只为接一记震地波：身边至少 2 个敌人、没有 ○、血够厚才换
			if ap < 2 or u.charges > 0 or u.hp < 3 or _enemies_within(st, u.owner, u.position, 1) < 2:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}}, 36.0)
		"pterosaur_double":
			var pd := _best_double_dirs(st, u)
			if pd.is_empty():
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"dir1": pd["dir1"], "dir2": pd["dir2"]}}, float(pd["score"]))
		"trex_trample":
			var tr := _best_trample(st, u)
			if tr.is_empty():
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"dest": [tr["dest"].x, tr["dest"].y]}}, float(tr["score"]))
		"portal_swap":
			var sw = _best_swap_target(st, u)
			if sw == null:
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"target": sw.id}}, 30.0 + float(4 - mini(sw.hp, 4)) * 5.0 + (20.0 if sw.is_boss() else 0.0))
		"portal_link":
			if ap < 2:
				return {}
			var ln := _best_link(st, u)
			if ln.is_empty():
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"from": ln["from"], "to": ln["to"], "amount": ln["amount"]}}, 18.0)
	return {}


static func _cand(action: Dictionary, score: float) -> Dictionary:
	return {"action": action, "score": score}


# ---------------------------------------------------------------- 技能判定用的小工具

## 生命回复有没有意义：受伤，或带可被治疗清除的流血 / 中毒。
static func _heal_has_effect(u: UnitInstance) -> bool:
	return u.hp < u.max_hp() \
		or u.has_status(UnitInstance.STATUS_BLEED) \
		or u.has_status(UnitInstance.STATUS_POISON)


## 治疗目标：2 格内（自身距离 0）视线可达、最需要治的己方单位。
static func _best_heal_target(st: BattleState, u: UnitInstance):
	var best = null
	var best_missing := 0
	for id in _ids_sorted(st.units.keys()):
		var a: UnitInstance = st.units[id]
		if a.owner != u.owner or not a.is_alive():
			continue
		var missing: int = a.max_hp() - a.hp
		if missing <= 0 and not _heal_has_effect(a):
			continue
		if a.id != u.id:
			var d := HexGrid.distance(u.position, a.position)
			if d < 1 or d > 2:
				continue
			if not HexGrid.has_line_of_sight(u.position, a.position, st.occupancy):
				continue
		if missing > best_missing:
			best_missing = missing
			best = a
	return best


static func _adjacent_ally_count(st: BattleState, u: UnitInstance) -> int:
	var n := 0
	for nb in HexGrid.neighbours(u.position):
		var t: UnitInstance = st.get_unit_at(nb)
		if t != null and t.owner == u.owner and t.id != u.id:
			n += 1
	return n


static func _enemies_within(st: BattleState, owner: int, pos: Vector2i, radius: int) -> int:
	var n := 0
	for id in _ids_sorted(st.units.keys()):
		var t: UnitInstance = st.units[id]
		if t.owner == owner or not t.is_alive():
			continue
		if HexGrid.distance(pos, t.position) <= radius:
			n += 1
	return n


static func _allies_within(st: BattleState, owner: int, pos: Vector2i, radius: int) -> int:
	var n := 0
	for id in _ids_sorted(st.units.keys()):
		var t: UnitInstance = st.units[id]
		if t.owner != owner or not t.is_alive():
			continue
		if HexGrid.distance(pos, t.position) <= radius:
			n += 1
	return n


static func _has_illusion(st: BattleState, owner: int) -> bool:
	for id in _ids_sorted(st.units.keys()):
		var t: UnitInstance = st.units[id]
		if t.owner == owner and t.is_illusion and t.is_alive():
			return true
	return false


static func _has_attack_target(st: BattleState, u: UnitInstance) -> bool:
	return not Rules.attack_range(u, st).is_empty()


## 引导激光要求「至少有一个己方单位能攻击该目标」（自动收集参战单位）。
static func _has_laser_member(st: BattleState, u: UnitInstance, target: UnitInstance) -> bool:
	for id in _ids_sorted(st.units.keys()):
		var a: UnitInstance = st.units[id]
		if a.owner != u.owner or not a.is_alive():
			continue
		if a.has_attacked or a.attacks_this_turn > 0 or a.has_status(UnitInstance.STATUS_STUN):
			continue
		if Rules.attack_range(a, st).has(target.position):
			return true
	return false


static func _weakest_adjacent_enemy(st: BattleState, u: UnitInstance):
	var best = null
	for nb in HexGrid.neighbours(u.position):
		var t: UnitInstance = st.get_unit_at(nb)
		if t == null or t.owner == u.owner or not t.is_alive():
			continue
		if best == null or t.hp < best.hp or (t.hp == best.hp and t.id < best.id):
			best = t
	return best


static func _weakest_enemy_in_range(st: BattleState, u: UnitInstance, radius: int):
	var best = null
	for id in _ids_sorted(st.units.keys()):
		var t: UnitInstance = st.units[id]
		if t.owner == u.owner or not t.is_alive():
			continue
		var d := HexGrid.distance(u.position, t.position)
		if d < 1 or d > radius:
			continue
		if not HexGrid.has_line_of_sight(u.position, t.position, st.occupancy):
			continue
		if best == null or t.hp < best.hp or (t.hp == best.hp and t.id < best.id):
			best = t
	return best


## 锥形朝向里敌人最多的那个方向；一个敌人都没有时返回 ZERO。
static func _best_cone_dir(st: BattleState, u: UnitInstance) -> Vector2i:
	var best := Vector2i.ZERO
	var best_hit := 0
	for d in HexGrid.DIRECTIONS:
		var hit := _enemies_in_cone_count(st, u, d)
		if hit > best_hit:
			best_hit = hit
			best = d
	return best


static func _enemies_in_cone_count(st: BattleState, u: UnitInstance, dir: Vector2i) -> int:
	var n := 0
	for c in HexGrid.cone(u.position, dir):
		if not HexGrid.is_in_radius(c):
			continue
		var t: UnitInstance = st.get_unit_at(c)
		if t != null and t.owner != u.owner and t.is_alive():
			n += 1
	return n


## 双管齐下选两个方向：每条射线上的单位按「命中期望」计分，敌方加分、友军（误伤）扣分。
## 计分口径与 `_attack_score` 一致（名义伤害 ×10，一击必杀 / 主将另有加成）。
static func _best_double_dirs(st: BattleState, u: UnitInstance) -> Dictionary:
	var n := Stats.effective_attack(u, st)
	var reach := Stats.effective_range(u, st)
	var per_dir: Array = []
	var enemies_on: Array = []
	for d in HexGrid.DIRECTIONS:
		var sc := 0.0
		var foes := 0
		for dist in range(1, reach + 1):
			var c: Vector2i = u.position + d * dist
			if not HexGrid.is_in_radius(c):
				break
			var t: UnitInstance = st.get_unit_at(c)
			if t == null:
				continue
			if t.owner == u.owner:
				sc -= float(n) * 12.0
			else:
				sc += _attack_score(u, t, st)
				foes += 1
		per_dir.append(sc)
		enemies_on.append(foes)
	var best := {}
	var best_sc := 0.0
	for i in 6:
		for j in range(i + 1, 6):
			if enemies_on[i] + enemies_on[j] < 1:
				continue
			var sc: float = per_dir[i] + per_dir[j]
			if sc > best_sc:
				best_sc = sc
				best = {"dir1": [HexGrid.DIRECTIONS[i].x, HexGrid.DIRECTIONS[i].y],
					"dir2": [HexGrid.DIRECTIONS[j].x, HexGrid.DIRECTIONS[j].y], "score": sc}
	return best


## 践踏：沿直线穿过敌人，每个被穿过的单位受 1 伤害。绝不穿过友军；终点必须是空格。
static func _best_trample(st: BattleState, u: UnitInstance) -> Dictionary:
	var reach := Stats.effective_move(u, st)
	var best := {}
	var best_key := -1.0
	for d in HexGrid.DIRECTIONS:
		var foes := 0
		var kills := 0
		var blocked := false
		for dist in range(1, reach + 1):
			var c: Vector2i = u.position + d * dist
			if not HexGrid.is_in_radius(c):
				break
			var t: UnitInstance = st.get_unit_at(c)
			if t != null:
				if t.owner == u.owner:
					blocked = true
					break
				foes += 1
				if t.hp <= 1:
					kills += 1
				continue
			if foes < 1:
				continue
			# 终点是空格；落点贴着的敌人越多越好（下一击直接开打）
			var near := _enemies_within(st, u.owner, c, 1)
			var key := float(foes) * 100.0 + float(kills) * 50.0 + float(near)
			if key > best_key:
				best_key = key
				best = {"dest": c, "score": 38.0 + float(foes) * 10.0 + float(kills) * 40.0 + float(near)}
		if blocked:
			continue
	return best


## 空间跃迁的救人对象：血少、贴着敌人、而传送门自己更安全（换过去传送门挡刀）。
static func _best_swap_target(st: BattleState, u: UnitInstance):
	var mine := _nearest_enemy_distance(st, u.owner, u.position)
	var best = null
	for id in _ids_sorted(st.units.keys()):
		var a: UnitInstance = st.units[id]
		if a.owner != u.owner or a.id == u.id or not a.is_alive():
			continue
		var theirs := _nearest_enemy_distance(st, a.owner, a.position)
		if a.hp > 2 or theirs > 2 or mine < theirs + 2:
			continue
		if best == null or (a.is_boss() and not best.is_boss()) or (a.hp < best.hp and a.is_boss() == best.is_boss()):
			best = a
	return best


## 能量链接：3 格内，从 ○ 多的搬给 ○ 少的（来源至少留 1 个）。
static func _best_link(st: BattleState, u: UnitInstance) -> Dictionary:
	var src = null
	var dst = null
	for id in _ids_sorted(st.units.keys()):
		var a: UnitInstance = st.units[id]
		if a.owner != u.owner or not a.is_alive() or HexGrid.distance(u.position, a.position) > 3:
			continue
		if a.charges >= 2 and (src == null or a.charges > src.charges):
			src = a
		if not a.is_building() and a.charges <= 1 and (dst == null or a.charges < dst.charges):
			dst = a
	if src == null or dst == null or src.id == dst.id:
		return {}
	var amount := mini(src.charges - 1, BattleState.MAX_CHARGES - dst.charges)
	if amount < 1:
		return {}
	return {"from": src.id, "to": dst.id, "amount": amount}


static func _ids_sorted(keys: Array) -> Array:
	var out: Array = keys.duplicate()
	out.sort()
	return out


# ---------------------------------------------------------------- 移动

static func _best_move(game, st: BattleState, ids: Array) -> Dictionary:
	var ap: int = game.tm.current_action_points()
	# ① 两步评估：走到某格之后本回合就能开火（移动 + 攻击共 2 AP）。
	#    打分取「落点上最好的那一击」，略打折；同分偏好离敌人远一点的落点（远程不贴脸）。
	if ap >= 2 and not disabled_features.has("combo"):
		var combo := _best_move_then_attack(game, st, ids)
		if not combo.is_empty():
			return combo
	# ② 往最近的敌人靠，但要有分寸：
	#    - 远程单位只靠到射程边缘，不必贴脸；
	#    - 主将在敌人还远（>3 格）时原地待命——它阵亡就输，不该打头阵。
	var best: Dictionary = {}
	var best_gain := 0          # 必须严格缩短距离才值得花 1 AP
	for uid in ids:
		var u: UnitInstance = st.units[uid]
		var cur := _nearest_enemy_distance(st, u.owner, u.position)
		var stand := _standoff(st, u)
		if cur <= stand:
			continue   # 已经在理想站位上；还打不到通常是 AP 用完 / 本回合已攻击
		# 主将待命只在「还有护卫」时成立；护卫死光了就得自己上，否则双方主将互相等死局
		if u.is_boss() and cur > 3 and _escort_count(st, u) > 0 and not disabled_features.has("boss_hold"):
			continue
		var cells: Array = game.available_for(uid)["move"].duplicate()
		cells.sort_custom(_cell_less)
		for raw in cells:
			var c := Vector2i(int(raw[0]), int(raw[1]))
			var gain: int = maxi(cur - stand, 0) - maxi(_nearest_enemy_distance(st, u.owner, c) - stand, 0)
			if gain > best_gain:
				best_gain = gain
				best = {"type": "move", "actor": uid, "to": [c.x, c.y]}
	return best


## 己方除主将外还活着的、能动的单位数。
static func _escort_count(st: BattleState, boss: UnitInstance) -> int:
	var n := 0
	for id in _ids_sorted(st.units.keys()):
		var a: UnitInstance = st.units[id]
		# 建筑（移速 0）不算护卫：它们永远在场，会让主将永远「待命」
		if a.owner == boss.owner and a.id != boss.id and a.is_alive() and not a.is_building():
			n += 1
	return n


## 单位愿意停在离最近敌人多远的地方：近战 1（贴上去），远程取射程（站桩输出）。
static func _standoff(st: BattleState, u: UnitInstance) -> int:
	if disabled_features.has("kite"):
		return 1
	if u.has_status(UnitInstance.STATUS_BEAST):
		return 1
	if UnitData.get_unit(u.unit_id).get("attack_type", "melee") == UnitData.ATTACK_RANGED:
		return Stats.effective_range(u, st)
	return 1


## 本回合走一步就能开火的最佳移动；没有则返回空字典。
static func _best_move_then_attack(game, st: BattleState, ids: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_score := 0.0
	for uid in ids:
		var u: UnitInstance = st.units[uid]
		if u.has_moved or u.is_building() or not game.can_attack(u):
			continue
		# 现在就能打的单位不走位：直接开火更省行动点（上层已优先处理）
		if not game.available_for(uid)["attack"].is_empty():
			continue
		var cells: Array = game.available_for(uid)["move"].duplicate()
		cells.sort_custom(_cell_less)
		for raw in cells:
			var c := Vector2i(int(raw[0]), int(raw[1]))
			var targets: Dictionary = Rules.attack_range(u, st, -1, c)
			if targets.is_empty():
				continue
			if u.is_boss() and _enemies_within(st, u.owner, c, 2) > 1:
				continue   # 主将不为了一刀把自己送进人堆
			var top := 0.0
			for cell in targets.keys():
				var t: UnitInstance = st.get_unit_at(cell)
				if t != null:
					top = maxf(top, _attack_score(u, t, st))
			var sc := top * 0.85 + float(_nearest_enemy_distance(st, u.owner, c)) * 0.1
			if sc > best_score:
				best_score = sc
				best = {"type": "move", "actor": uid, "to": [c.x, c.y]}
	return best


static func _cell_less(a, b) -> bool:
	var ca := Vector2i(int(a[0]), int(a[1]))
	var cb := Vector2i(int(b[0]), int(b[1]))
	if ca.x != cb.x:
		return ca.x < cb.x
	return ca.y < cb.y


## 到最近敌人的格距；没有敌人时返回一个大数（让「靠近」自然失效）。
static func _nearest_enemy_distance(st: BattleState, owner: int, pos: Vector2i) -> int:
	var best := 1 << 20
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var u: UnitInstance = st.units[id]
		if u.owner == owner or not u.is_alive():
			continue
		var d := HexGrid.distance(pos, u.position)
		if d < best:
			best = d
	return best


static func _dir_towards(origin: Vector2i, target: Vector2i) -> Vector2i:
	var delta: Vector2i = target - origin
	var dist: int = maxi(absi(delta.x), absi(delta.y))
	if dist == 0:
		return Vector2i.ZERO
	return Vector2i(delta.x / dist, delta.y / dist)


static func _own_ids(st: BattleState, owner: int) -> Array:
	var out: Array = []
	for id in st.units.keys():
		var u: UnitInstance = st.units[id]
		if u.owner == owner and u.is_alive():
			out.append(int(id))
	out.sort()
	return out
