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
## 技能暂不参与（v1 只做 move / attack / end_turn），见 `docs/todo.md`。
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
				best = _attack_action(u, t)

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


static func _attack_action(attacker: UnitInstance, target: UnitInstance) -> Dictionary:
	# 贯穿单位不是「点目标」而是「点方向」，否则动作层会按普通攻击解析而报错
	if attacker.has_trait(UnitData.TRAIT_PIERCE_LASER):
		var d := _dir_towards(attacker.position, target.position)
		return {"type": "attack", "actor": attacker.id, "args": {"dir": [d.x, d.y]}}
	return {"type": "attack", "actor": attacker.id, "target": target.id}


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
	# 走位型 / 需要多步规划的技能暂不参与（portal_swap、portal_link、
	# trex_trample、pterosaur_double、mage_surge、treant_sap）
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


static func _ids_sorted(keys: Array) -> Array:
	var out: Array = keys.duplicate()
	out.sort()
	return out


# ---------------------------------------------------------------- 移动

static func _best_move(game, st: BattleState, ids: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_gain := 0          # 必须严格缩短距离才值得花 1 AP
	for uid in ids:
		var u: UnitInstance = st.units[uid]
		var cur := _nearest_enemy_distance(st, u.owner, u.position)
		if cur <= 1:
			# 贴脸了还打不到，通常是 AP 用完 / 本回合已攻击，再挪没有意义
			continue
		var cells: Array = game.available_for(uid)["move"].duplicate()
		cells.sort_custom(_cell_less)
		for raw in cells:
			var c := Vector2i(int(raw[0]), int(raw[1]))
			var gain: int = cur - _nearest_enemy_distance(st, u.owner, c)
			if gain > best_gain:
				best_gain = gain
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
