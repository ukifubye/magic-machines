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
## v2/v3：24 个主动技能全部参与评估；速射分骰、击退方向、游侠风筝、
## 「先走位再攻击」的两步评估。详见 `docs/todo.md`。
## v5：种族阵型——机械龙族进攻（含主将 + 中央水晶运营 + 集火圣武士）；精灵族以圣武士
## 守护光环为锚点主动前压（德鲁伊抢中央水晶召唤狼灵占位、游侠/王子/女王围绕圣武士）。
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
## 龙族集火精灵圣武士的权重（圣武士 = 守护光环 + 圣光疗愈，是精灵阵型的关键支撑）。
const PALADIN_BONUS := 80.0
## 被禁用的技能 id（调试 / 难度分级 / 消融实验用）。默认全开。
static var disabled_skills: Dictionary = {}
## 被禁用的行为开关（消融实验用）：combo 两步评估 / kite 远程站桩 /
## paladin 圣武士走位 / druid 德鲁伊抢水晶 / elf_anchor 精灵围绕圣武士 /
## queen 女王站圣武士身后 / gatling 机炮雷龙贴传送门 /
## boss_follow 龙族主将跟随前线（关掉则主将想冲多前就冲多前）。
static var disabled_features: Dictionary = {}

## 单回合动作数上限：防止任何情况下死循环（规则上 3 AP 用不到这个数）。
const MAX_ACTIONS_PER_TURN := 40


## 返回下一步动作（**不含** seq / player，由调用方补齐）。
## 无棋可走时返回 `{"type": "end_turn"}`；对局已结束时返回空字典。
## allow_attack=false 时跳过攻击竞价（只移动/放技能）——教程「每回合最多攻击一次」用。
static func next_action(game, player: int = -1, allow_attack: bool = true) -> Dictionary:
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

		if allow_attack:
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
		# 魔力法球待抵消响应：法师方（可能是对手）自动抵消，再继续当前玩家回合
		if not st.pending_block.is_empty():
			var uid := int((st.pending_block[0] as Dictionary).get("unit_id", -1))
			var inst: UnitInstance = st.units.get(uid)
			if inst != null:
				var amount := mini(inst.charges, int((st.pending_block[0] as Dictionary).get("damage", 0)))
				var ba := {"type": "block", "actor": uid, "args": {"amount": amount},
					"seq": st.next_seq, "player": inst.owner}
				var br: Dictionary = game.apply(ba)
				if br["ok"]:
					applied.append(ba)
				continue
		# 魔力激荡待 surge 响应：攻击方（当前玩家）自动选追加伤害，再继续回合
		if not st.pending_surge.is_empty():
			var ps: Dictionary = st.pending_surge
			var uid := int(ps.get("attacker_id", -1))
			var inst: UnitInstance = st.units.get(uid)
			if inst != null:
				var amount := mini(inst.charges, 3)
				var sa := {"type": "surge", "actor": uid, "args": {"amount": amount},
					"seq": st.next_seq, "player": inst.owner}
				var sr: Dictionary = game.apply(sa)
				if sr["ok"]:
					applied.append(sa)
					continue
				# surge 失败（无 AP 等）则跳过
				var skip := {"type": "skip_surge", "actor": uid, "seq": st.next_seq, "player": inst.owner}
				var skr: Dictionary = game.apply(skip)
				if skr["ok"]:
					applied.append(skip)
				continue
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
	# 龙族 vs 精灵：优先集中火力消灭圣武士（守护光环 + 圣光疗愈是精灵阵型的关键支撑）
	if target.unit_id == "dark_elf_paladin" and not disabled_features.has("paladin_focus") \
			and str(UnitData.get_unit(attacker.unit_id).get("race", "")) == UnitData.RACE_DRAGON:
		score += PALADIN_BONUS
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
	# 群狼共舞 + 狂暴嗜血：能一起打这个目标的狼同时宣告（共 1 AP，每只 +1 攻击）
	if st != null and attacker.has_trait(UnitData.TRAIT_BLOODLUST):
		var mates: Array = []
		for u in st.units.values():
			if u.id != attacker.id and u.owner == attacker.owner and u.has_trait(UnitData.TRAIT_BLOODLUST) \
					and not u.has_attacked and not u.has_status(UnitInstance.STATUS_STUN) \
					and Rules.attack_range(u, st).has(target.position):
				mates.append(u.id)
		mates.sort()
		if not mates.is_empty():
			return {"type": "attack", "actor": attacker.id, "target": target.id, "args": {"group": mates}}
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
	var base_dist := HexGrid.distance(attacker.position, target.position)
	for d in HexGrid.DIRECTIONS:
		var dest: Vector2i = target.position + d
		if not HexGrid.is_in_radius(dest) or st.has_unit_at(dest):
			continue
		# 必须「远离剑甲龙」（与 action_layer 校验一致），否则动作会被 bad_args 拒绝
		if HexGrid.distance(attacker.position, dest) <= base_dist:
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
		"factory_produce":
			# 龙族中央运营：热能工厂攒 ≥2○ 才生产（自爆迅龙范围伤害强），一次产 2 只
			if u.charges < 2 or st.count_units("self_destruct_raptor", u.owner) >= 3:
				return {}
			if st.empty_neighbours(u.position).is_empty():
				return {}
			var want := mini(2, u.charges)
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"amount": want}}, 22.0)
		"druid_summon":
			# 德鲁伊召唤狼灵：优先占中央水晶格，其次在 AP 充裕时补充狼灵
			if u.charges < 1 or st.count_units("wolf_spirit", u.owner) >= 3:
				return {}
			if u.has_status(UnitInstance.STATUS_BEAST):
				return {}   # 荒野形态下不可召唤
			if st.empty_neighbours(u.position).is_empty():
				return {}
			var crystal := Vector2i.ZERO
			if HexGrid.distance(u.position, crystal) == 1 and not st.has_unit_at(crystal):
				# 德鲁伊在水晶旁边：召唤狼灵占中央水晶格（获得能量），优先级压过变熊
				return _cand({"type": "skill", "actor": u.id, "skill": sid,
					"args": {"amount": 1, "positions": [[crystal.x, crystal.y]]}}, 60.0)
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
		"gatling_incendiary":
			# 有充能且能攻击时优先用燃烧弹（增加伤害）
			if not _has_attack_target(st, u):
				return {}
			return _cand({"type": "skill", "actor": u.id, "skill": sid, "args": {}}, 55.0)
		"gatling_frost":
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
			var sw_score := 30.0 + float(4 - mini(sw.hp, 4)) * 5.0 + (20.0 if sw.is_boss() else 0.0)
			# 龙族中央运营：把工厂/自己换到中央水晶格，分数压过普通救援
			if u.unit_id == "space_portal" and (sw.unit_id == "heat_factory" or sw.position == Vector2i.ZERO):
				sw_score = 60.0
			return _cand({"type": "skill", "actor": u.id, "skill": sid,
				"args": {"target": sw.id}}, sw_score)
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
		if t.has_status(UnitInstance.STATUS_INVISIBLE):
			continue   # 隐匿：不可被敌方选中（撕咬会被规则拒绝，AI 因此整回合停手）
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


## 空间跃迁的目标：
## 龙族中央运营（传送门）：优先把传送门/热能工厂换到中央水晶格；
## 否则退回「救血少贴敌人的友军」。
static func _best_swap_target(st: BattleState, u: UnitInstance):
	if u.unit_id == "space_portal" and not disabled_features.has("portal_op"):
		var crystal := Vector2i.ZERO
		var factory = _factory_of(st, u.owner)
		if u.position == crystal:
			# 传送门已在中央：把工厂换过来（工厂在中央才能持续产仔）
			if factory != null and factory.position != crystal:
				return factory
			return null
		var on_crystal: UnitInstance = st.get_unit_at(crystal)
		if on_crystal != null and on_crystal.owner == u.owner and on_crystal.id != u.id:
			return on_crystal   # 换中央格上的友军，把自己换过去
		if factory != null and factory.position == crystal:
			return null   # 工厂已在中央，传送门不用动
	# 兜底：救血少贴敌人的友军（原有逻辑）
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
	# ① 龙族抢占中央水晶：开局前 3 回合优先（获得能量 → 传送门/工厂运营），之后让位给攻击
	if st.turn_number <= 3 and not disabled_features.has("crystal"):
		for uid in ids:
			var cu: UnitInstance = st.units[uid]
			if cu.owner == 0 and not cu.is_boss() and not cu.is_building():
				var cm := _crystal_move(game, st, cu)
				if not cm.is_empty():
					return cm["action"]
	# ② 两步评估：走到某格之后本回合就能开火（移动 + 攻击共 2 AP）。
	#    打分取「落点上最好的那一击」，略打折；同分偏好离敌人远一点的落点（远程不贴脸）。
	if ap >= 2 and not disabled_features.has("combo"):
		var combo := _best_move_then_attack(game, st, ids)
		if not combo.is_empty():
			return combo
	# ② 走位。每个单位给出自己的「收益」，取最大者（必须 > 0 才值得花 1 AP）：
	#    - 圣武士：前压到中轴、光环覆盖最多前线友军（_paladin_move）；
	#    - 德鲁伊：抢中央水晶旁边（待在圣武士光环内），就位后召唤狼灵占水晶（_druid_move）；
	#    - 女王：第 3 回合后站圣武士身后（_queen_move）；
	#    - 其余精灵：围绕圣武士光环前压（_elf_advance_move）；
	#    - 机炮雷龙：贴传送门 2 格内吃加速再冲（_gatling_move）；
	#    - 其余（龙族含主将）：往最近敌人靠 + 抢中央水晶，远程只靠到射程边缘。
	var best: Dictionary = {}
	var best_gain := 0.0
	for uid in ids:
		var u: UnitInstance = st.units[uid]
		var cand: Dictionary = {}
		if _is_paladin(u) and not disabled_features.has("paladin"):
			cand = _paladin_move(game, st, u)
		elif _is_druid(u) and not disabled_features.has("druid"):
			cand = _druid_move(game, st, u)
		elif _is_queen(u) and not disabled_features.has("queen"):
			cand = _queen_move(game, st, u)
		elif _is_elf_unit(u):
			cand = _elf_advance_move(game, st, u)
		elif _is_gatling(u) and not disabled_features.has("gatling"):
			cand = _gatling_move(game, st, u)
		else:
			cand = _crystal_move(game, st, u)   # 龙族：中央水晶空时优先抢占（获得能量）
			if cand.is_empty():
				cand = _advance_move(game, st, u)
		if not cand.is_empty() and float(cand["gain"]) > best_gain:
			best_gain = float(cand["gain"])
			best = cand["action"]
	return best


## 龙族抢占中央水晶：水晶格空时，非主将/非建筑单位优先走过去占位（回合结束 +1○）。
static func _crystal_move(game, st: BattleState, u: UnitInstance) -> Dictionary:
	if disabled_features.has("crystal"):
		return {}
	var crystal := Vector2i.ZERO
	if st.has_unit_at(crystal):
		return {}   # 水晶已被占
	if u.is_boss() or u.is_building():
		return {}   # 主将/建筑不抢水晶
	var cur := HexGrid.distance(u.position, crystal)
	if cur <= 0:
		return {}   # 已在水晶上
	var best: Dictionary = {}
	var best_d := cur
	var cells: Array = game.available_for(u.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var d := HexGrid.distance(c, crystal)
		if d < best_d:
			best_d = d
			best = {"type": "move", "actor": u.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	# 抢水晶收益：距离缩短 + 5 点基础（略优先于普通进攻走位，但不挤掉攻击竞价）
	return {"action": best, "gain": float(cur - best_d) + 5.0}


## 进攻式走位：往最近敌人靠。返回 {action, gain} 或空字典。
static func _advance_move(game, st: BattleState, u: UnitInstance) -> Dictionary:
	var cur := _nearest_enemy_distance(st, u.owner, u.position)
	var stand := _standoff(st, u)
	if cur <= stand:
		return {}   # 已经在理想站位上；还打不到通常是 AP 用完 / 本回合已攻击
	var best: Dictionary = {}
	var best_gain := 0
	# 主将跟着前线走，但不冲在己方最前面单位的前面：它阵亡就输，
	# 「进攻」是和大部队一起压上去，而不是单骑突进。护卫死光了就不再限制。
	var front := _front_distance(st, u)
	var cells: Array = game.available_for(u.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var nd := _nearest_enemy_distance(st, u.owner, c)
		if front >= 0 and nd < front:
			continue
		var gain: int = maxi(cur - stand, 0) - maxi(nd - stand, 0)
		if gain > best_gain:
			best_gain = gain
			best = {"type": "move", "actor": u.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	return {"action": best, "gain": float(best_gain)}


## 己方非主将、非建筑单位里「离最近敌人最近」的那个距离，即前线位置。
## 返回 -1 表示不需要限制（本单位不是主将 / 开关关闭 / 没有护卫）。
static func _front_distance(st: BattleState, u: UnitInstance) -> int:
	if not u.is_boss() or disabled_features.has("boss_follow"):
		return -1
	var front := -1
	for id in _ids_sorted(st.units.keys()):
		var a: UnitInstance = st.units[id]
		if a.owner != u.owner or a.id == u.id or not a.is_alive() or a.is_building():
			continue
		var d := _nearest_enemy_distance(st, a.owner, a.position)
		if front < 0 or d < front:
			front = d
	return front


# ---------------------------------------------------------------- 精灵阵型（圣武士锚点）

## 守护光环 / 加速领域的作用半径。
const PALADIN_RADIUS := 2
## 推进阵型：最近的敌人离圣武士超过这个格数时，精灵整队往前压。
const ADVANCE_HOLD := 6
## 推进时圣武士最多允许几名队员暂时掉出光环（他们会在随后回合补位）。
const ADVANCE_MAX_STRAGGLERS := 2


static func _is_queen(u: UnitInstance) -> bool:
	return u.unit_id == "elf_queen"


static func _is_paladin(u: UnitInstance) -> bool:
	return u.unit_id == "dark_elf_paladin"


static func _is_druid(u: UnitInstance) -> bool:
	return u.unit_id == "druid"


static func _is_prince(u: UnitInstance) -> bool:
	return u.unit_id == "elf_prince"


static func _is_gatling(u: UnitInstance) -> bool:
	return u.unit_id == "gatling_thunder_dragon"


## 己方的圣武士；不在场返回 null。
static func _paladin_of(st: BattleState, owner: int):
	for id in _ids_sorted(st.units.keys()):
		var p: UnitInstance = st.units[id]
		if p.owner == owner and p.is_alive() and _is_paladin(p):
			return p
	return null


## 己方的热能工厂；不在场返回 null。
static func _factory_of(st: BattleState, owner: int):
	for id in _ids_sorted(st.units.keys()):
		var f: UnitInstance = st.units[id]
		if f.owner == owner and f.is_alive() and f.unit_id == "heat_factory":
			return f
	return null


## 己方的空间传送门；不在场返回 null。
static func _portal_of(st: BattleState, owner: int):
	for id in _ids_sorted(st.units.keys()):
		var g: UnitInstance = st.units[id]
		if g.owner == owner and g.is_alive() and g.unit_id == "space_portal":
			return g
	return null


## 其余精灵生命单位：精灵族、非主将、非建筑、非圣武士/德鲁伊（游侠/王子/树人/法师/狼灵）。
static func _is_elf_unit(u: UnitInstance) -> bool:
	if disabled_features.has("elf_anchor") or u.is_boss() or u.is_building() or _is_paladin(u) or _is_druid(u):
		return false
	return str(UnitData.get_unit(u.unit_id).get("race", "")) == UnitData.RACE_ELF


static func _adjacent_enemy_count(st: BattleState, owner: int, pos: Vector2i) -> int:
	var n := 0
	for nb in HexGrid.neighbours(pos):
		var t: UnitInstance = st.get_unit_at(nb)
		if t != null and t.owner != owner and t.is_alive():
			n += 1
	return n


## 圣武士在 c 时，光环（2 格）内能罩住的友军数（不含自己）。
static func _paladin_cover(st: BattleState, p: UnitInstance, c: Vector2i) -> int:
	var n := 0
	for id in _ids_sorted(st.units.keys()):
		var t: UnitInstance = st.units[id]
		if t.owner == p.owner and t.id != p.id and t.is_alive() \
				and HexGrid.distance(c, t.position) <= PALADIN_RADIUS:
			n += 1
	return n


## 圣武士落点评分：罩住的友军 ×10，相邻敌人 ×-20。
static func _paladin_cell_score(st: BattleState, p: UnitInstance, c: Vector2i) -> float:
	return float(_paladin_cover(st, p, c)) * 10.0 - float(_adjacent_enemy_count(st, p.owner, c)) * 20.0


## 圣武士走位：前压到中轴，光环覆盖最多前线友军。收益 = 分差 / 10。
static func _paladin_move(game, st: BattleState, p: UnitInstance) -> Dictionary:
	if not _paladin_engaged(st, p):
		var adv := _paladin_advance(game, st, p)
		if not adv.is_empty():
			return adv
	var cur := _paladin_cell_score(st, p, p.position)
	var best: Dictionary = {}
	# 提升不足 1 个友军的收益不值得动：否则队员一调整位置，他就在两格之间来回踱步
	var best_score := cur + 9.0
	var cells: Array = game.available_for(p.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var sc := _paladin_cell_score(st, p, c)
		if sc > best_score:
			best_score = sc
			best = {"type": "move", "actor": p.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	return {"action": best, "gain": (best_score - cur) / 10.0}


## 敌人是否已逼近（最近敌人离圣武士 ≤ ADVANCE_HOLD）。
static func _paladin_engaged(st: BattleState, p: UnitInstance) -> bool:
	return _nearest_enemy_distance(st, p.owner, p.position) <= ADVANCE_HOLD


## 推进时圣武士的落点：不丢队（光环覆盖 ≥ 友军总数 - 2）+ 不贴脸 + 靠近敌人。
static func _paladin_advance(game, st: BattleState, p: UnitInstance) -> Dictionary:
	var allies := 0
	for id in _ids_sorted(st.units.keys()):
		var t: UnitInstance = st.units[id]
		if t.owner == p.owner and t.id != p.id and t.is_alive():
			allies += 1
	var need := maxi(allies - ADVANCE_MAX_STRAGGLERS, 0)
	var cur := _nearest_enemy_distance(st, p.owner, p.position)
	var best: Dictionary = {}
	var best_d := cur
	var cells: Array = game.available_for(p.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var nd := _nearest_enemy_distance(st, p.owner, c)
		if nd >= best_d or nd <= ADVANCE_HOLD - 2:
			continue   # 必须严格更近，且推进阶段不冲进交战距离
		if _adjacent_enemy_count(st, p.owner, c) > 0 or _paladin_cover(st, p, c) < need:
			continue
		best_d = nd
		best = {"type": "move", "actor": p.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	return {"action": best, "gain": float(cur - best_d)}


## 德鲁伊走位：往中央水晶旁边（距离 ≤1）靠，优先待在圣武士光环内；就位后等召唤狼灵占水晶。
static func _druid_move(game, st: BattleState, u: UnitInstance) -> Dictionary:
	var crystal := Vector2i.ZERO
	var p = _paladin_of(st, u.owner)
	var cur := HexGrid.distance(u.position, crystal)
	if cur <= 1:
		return {}   # 已在水晶旁边：原地待命，等召唤狼灵占水晶
	var best: Dictionary = {}
	var best_d := cur
	var best_in_aura := false
	var cells: Array = game.available_for(u.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var d := HexGrid.distance(c, crystal)
		if d >= cur:
			continue   # 必须严格靠近水晶
		var in_aura := p != null and HexGrid.distance(c, p.position) <= PALADIN_RADIUS
		# 优先更近水晶；距离相同时优先待在光环内（有光环保护不易死）
		if d < best_d or (d == best_d and in_aura and not best_in_aura):
			best_d = d
			best_in_aura = in_aura
			best = {"type": "move", "actor": u.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	return {"action": best, "gain": float(cur - best_d)}


## 女王走位：第 3 回合后站圣武士身后（远离敌人方向）。
static func _queen_move(game, st: BattleState, u: UnitInstance) -> Dictionary:
	var p = _paladin_of(st, u.owner)
	if p == null:
		return _advance_move(game, st, u)
	if st.turn_number <= 2:
		return {}   # 前 2 回合待命
	var away := _away_from_enemies(st, u.owner, p.position)
	var best: Dictionary = {}
	var best_key := [0, 0]   # [是否圣武士身后, -离圣武士距离]
	var cells: Array = game.available_for(u.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var behind := 1 if (away != Vector2i.ZERO and c == p.position + away) else 0
		var key := [behind, -HexGrid.distance(c, p.position)]
		if best.is_empty() or _key_greater(key, best_key):
			best_key = key
			best = {"type": "move", "actor": u.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	return {"action": best, "gain": 1.0}


## 其余精灵生命单位走位：围绕圣武士光环前压（王子前 2 回合待命）。
static func _elf_advance_move(game, st: BattleState, u: UnitInstance) -> Dictionary:
	if _is_prince(u) and st.turn_number <= 2:
		return {}   # 王子前 2 回合待命，之后随圣武士前压
	var p = _paladin_of(st, u.owner)
	if p == null:
		return _advance_move(game, st, u)
	var cur := HexGrid.distance(u.position, p.position)
	if cur > PALADIN_RADIUS:
		return _move_towards(game, st, u, p.position)   # 出圈回圈
	# 在光环内：前压，落点保持光环内 + 不主动进近战（远程站桩）
	var stand := _standoff(st, u)
	var nearest := _nearest_enemy_distance(st, u.owner, u.position)
	if nearest <= stand:
		return {}   # 已到位
	var best: Dictionary = {}
	var best_gain := 0
	var cells: Array = game.available_for(u.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		if HexGrid.distance(c, p.position) > PALADIN_RADIUS:
			continue
		if _adjacent_enemy_count(st, u.owner, c) > 0:
			continue
		var nd := _nearest_enemy_distance(st, u.owner, c)
		var gain: int = maxi(nearest - stand, 0) - maxi(nd - stand, 0)
		if gain > best_gain:
			best_gain = gain
			best = {"type": "move", "actor": u.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	return {"action": best, "gain": float(best_gain)}


## 机炮雷龙走位：落点尽量在传送门 2 格内（吃加速领域），其次前压。
static func _gatling_move(game, st: BattleState, u: UnitInstance) -> Dictionary:
	var portal = _portal_of(st, u.owner)
	if portal == null:
		return _advance_move(game, st, u)
	var cur := _nearest_enemy_distance(st, u.owner, u.position)
	var stand := _standoff(st, u)
	if cur <= stand:
		return {}   # 已到位
	var best: Dictionary = {}
	var best_key := [0, cur]   # [是否传送门 2 格内, -离最近敌人距离]
	var cells: Array = game.available_for(u.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var near_portal := 1 if HexGrid.distance(c, portal.position) <= 2 else 0
		var nd := _nearest_enemy_distance(st, u.owner, c)
		var key := [near_portal, -nd]
		if best.is_empty() or _key_greater(key, best_key):
			best_key = key
			best = {"type": "move", "actor": u.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	var gain: int = cur - (-int(best_key[1]))
	if gain <= 0:
		return {}
	return {"action": best, "gain": float(gain)}


## 往目标点靠近（移动范围内选离 target 最近的落点）。返回 {action, gain} 或 {}。
static func _move_towards(game, st: BattleState, u: UnitInstance, target: Vector2i) -> Dictionary:
	var cur := HexGrid.distance(u.position, target)
	var best: Dictionary = {}
	var best_d := cur
	var cells: Array = game.available_for(u.id)["move"].duplicate()
	cells.sort_custom(_cell_less)
	for raw in cells:
		var c := Vector2i(int(raw[0]), int(raw[1]))
		var d := HexGrid.distance(c, target)
		if d < best_d:
			best_d = d
			best = {"type": "move", "actor": u.id, "to": [c.x, c.y]}
	if best.is_empty():
		return {}
	return {"action": best, "gain": float(cur - best_d)}


## 从 pos 出发「远离最近敌人」的方向（单位向量）；无敌人返回 ZERO。
static func _away_from_enemies(st: BattleState, owner: int, pos: Vector2i) -> Vector2i:
	var ids: Array = st.units.keys()
	ids.sort()
	var nearest := Vector2i.ZERO
	var best_d := 1 << 20
	for id in ids:
		var e: UnitInstance = st.units[id]
		if e.owner == owner or not e.is_alive():
			continue
		var d := HexGrid.distance(pos, e.position)
		if d < best_d:
			best_d = d
			nearest = e.position
	if best_d == 1 << 20:
		return Vector2i.ZERO
	return _dir_towards(nearest, pos)   # 从敌人指向 pos = 远离敌人


static func _key_greater(a: Array, b: Array) -> bool:
	for i in a.size():
		if a[i] != b[i]:
			return int(a[i]) > int(b[i])
	return false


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
		# 精灵单位「走一步开火」也要待在圣武士光环内（不脱队）
		var elf_anchor := _is_elf_unit(u)
		var paladin = null
		if elf_anchor:
			paladin = _paladin_of(st, u.owner)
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
			# 精灵单位「走一步开火」不脱离圣武士光环
			if elf_anchor and paladin != null and HexGrid.distance(c, paladin.position) > PALADIN_RADIUS:
				continue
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
