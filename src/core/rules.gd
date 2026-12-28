extends RefCounted
class_name Rules
## 移动 / 攻击合法性 + 命中结算 + 统一死亡结算（纯函数，确定性）。
##
## 全部基于 battle_state 的纯数据，不依赖任何渲染节点。
## 随机只走 state.rng（对局种子），保证无状态同步。

const HexGrid = preload("res://src/core/hex_grid.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const Combat = preload("res://src/core/combat.gd")
const Stats = preload("res://src/core/stats.gd")
const Triggers = preload("res://src/core/triggers.gd")


## 移动范围：BFS 可达的空位格（不含起点）。
## 地面不能穿过单位；飞行可穿过被占格、但落脚点必须是空位。
## ignore_ids：共享行动点时，同组单位会同时离开原地，不能再互相挡路。
static func move_range(unit: UnitInstance, state: BattleState, ignore_ids: Dictionary = {}) -> Dictionary:
	if unit.has_status(UnitInstance.STATUS_STUN):
		return {}  # 晕眩/震慑/失能：无法行动
	if unit.has_status(UnitInstance.STATUS_ROOT):
		return {}  # 禁足：无法移动
	var speed := Stats.effective_move(unit, state)
	var flying: bool = UnitData.get_unit(unit.unit_id).get("move_type", "ground") == "flying"
	var reachable := {}   # 可落脚空位 -> 步数
	var visited := {}     # 所有到达格（含飞行穿过被占格）-> 步数
	var frontier := [unit.position]
	visited[unit.position] = 0
	var i := 0
	while i < frontier.size():
		var cur: Vector2i = frontier[i]
		i += 1
		var d: int = visited[cur]
		if d >= speed:
			continue
		for nb in HexGrid.neighbours(cur):
			if not HexGrid.is_in_radius(nb):
				continue
			if visited.has(nb):
				continue
			var occ_id := int(state.occupancy.get(nb, -1))
			var occupied: bool = occ_id >= 0 and not ignore_ids.has(occ_id)
			if occupied and not flying:
				continue  # 地面不能穿过单位
			visited[nb] = d + 1
			frontier.append(nb)
			if not occupied:
				reachable[nb] = d + 1
	return reachable


## 「没有指定站位」的哨兵值：棋盘半径只有 5，这个坐标永远在棋盘外。
const NO_POS := Vector2i(1 << 20, 1 << 20)


## 攻击范围：可攻击的敌方单位所在格。近战=相邻；远程=1..3 格且视线内。
## 精准抛射（游侠）不受视线限制；隐匿单位不可被选中、也不阻挡视线。
## max_override >= 0 时覆盖射程（连续速射：攻击距离 -1）。
## at != NO_POS 时按「假设站在该格」计算（单位原位置视为已腾空）——
## 只读查询，AI 评估「走过去能不能打到」用，不改任何状态。
static func attack_range(unit: UnitInstance, state: BattleState, max_override: int = -1, at: Vector2i = NO_POS) -> Dictionary:
	if unit.has_status(UnitInstance.STATUS_STUN):
		return {}  # 晕眩/震慑/失能：无法行动
	var origin: Vector2i = unit.position if at == NO_POS else at
	var attack_type: String = UnitData.get_unit(unit.unit_id).get("attack_type", "melee")
	if unit.has_status(UnitInstance.STATUS_BEAST):
		attack_type = UnitData.ATTACK_MELEE  # 荒野形态：熊是近战
	var result := {}
	var ignore_los: bool = unit.has_trait(UnitData.TRAIT_PRECISE_SHOT)  # 精准抛射
	if attack_type == "melee":
		for nb in HexGrid.neighbours(origin):
			if state.has_unit_at(nb):
				var t: UnitInstance = state.get_unit_at(nb)
				if t.owner != unit.owner and not t.has_status(UnitInstance.STATUS_INVISIBLE):
					result[nb] = true
	else:
		var max_range := Stats.effective_range(unit, state)
		if max_override >= 0:
			max_range = max_override
		var blockers := {} if ignore_los else _blockers(state)
		if origin != unit.position:
			blockers.erase(unit.position)   # 假设已经离开原位，原位不再挡视线
		for c in HexGrid.cells_within(origin, max_range):
			var d: int = HexGrid.distance(origin, c)
			if d < 1 or d > max_range:
				continue
			if not state.has_unit_at(c):
				continue
			var t: UnitInstance = state.get_unit_at(c)
			if t.owner == unit.owner:
				continue
			if t.has_status(UnitInstance.STATUS_INVISIBLE):
				continue  # 隐匿不可被选中
			if not ignore_los and not HexGrid.has_line_of_sight(origin, c, blockers):
				continue
			result[c] = true
	return result


## 不阻挡视线的占位表（排除隐匿单位）。
static func _blockers(state: BattleState) -> Dictionary:
	var b := {}
	for pos in state.occupancy.keys():
		var u: UnitInstance = state.get_unit_at(pos)
		if u != null and not u.has_status(UnitInstance.STATUS_INVISIBLE):
			b[pos] = true
	return b


## 结算一次攻击：掷骰、命中、中毒加成、伤害、击杀、充能、增益扩散。
## bonus：势不可挡等「本次攻击临时加成」，由调用方算好传进来。
## 白色骰 → 攻击者充能；击杀 → 走统一死亡结算（主将+1○ / 引燃）。
## coordinated = 这是一次「协同攻击」（多只狼同时宣告打同一目标）：狂暴嗜血按卡面每只 +1，
## 而不是逐只累加（总数已知，不必再用「已攻击数量」代替）。
## 攻击结算：掷骰 + 命中伤害。魔力激荡改「命中后 pending_surge 追加」（见 action_layer._do_attack）。
static func resolve_attack(attacker: UnitInstance, defender: UnitInstance, state: BattleState, bonus: int = 0, coordinated: bool = false) -> Dictionary:
	var blood: int = (1 if attacker.has_trait(UnitData.TRAIT_BLOODLUST) else 0) if coordinated \
		else bloodlust_bonus(attacker, defender, state)
	var n := Stats.effective_attack(attacker, state) + bonus + blood
	var def_color: int = defender.color()
	var adv: Dictionary = {}
	var dice: Array = roll_attack(attacker, maxi(n, 0), state, func(d: Array) -> int:
		var rr: Dictionary = Combat.resolve_dice(d, def_color)
		return int(rr["hits"]) * 10 + int(rr["charges"]), adv)
	var r: Dictionary = Combat.resolve_dice(dice, def_color)
	var hits: int = r["hits"]
	# 中毒与魔力激荡都以「真的命中」为前提：0 命中就是 0 伤害。
	# 中毒 = 每次受到伤害时伤害额外 +1；魔力激荡 = 命中时消耗 ○ 额外造成 X 点，未命中不消耗。
	if hits > 0:
		if defender.has_status(UnitInstance.STATUS_POISON):
			hits += 1
	var dmg: Dictionary = deal_damage_ex(state, defender, hits, attacker.owner)
	var killed: bool = dmg["killed"]
	Triggers.on_dealt_damage(state, attacker, dmg["actual"])
	attacker.remove_status(UnitInstance.STATUS_INVISIBLE)  # 攻击解除隐匿
	# 魔力法球：被攻击命中后，若法师存活且有○，进入「待抵消」响应（法师方选消耗几○抵消伤害）。
	# 注意：这里不含 line_attack / resolve_assigned，它们各自在同位置补同一条逻辑。
	if not killed and defender.has_trait(UnitData.TRAIT_ORB) and defender.charges > 0 and dmg["actual"] > 0:
		state.pending_block = [{"unit_id": defender.id, "damage": dmg["actual"]}]
	# 注意：这里不打「本回合已攻击」标记。★技能（撕咬 / 引导激光）也走本函数，
	# 但「攻击」与「技能」是两种独立行动，各自每回合 1 次（rules.md / 行动表）。
	# 标记由 ActionLayer 在真正的攻击动作里打。
	# 充能：白色骰 → 攻击者
	if r["charges"] > 0:
		state.gain_charge(attacker, r["charges"])
	# 燃烧弹 / 冰冻弹：命中时对目标（若存活）+ 相邻敌方生效
	if hits > 0:
		if attacker.has_status(UnitInstance.STATUS_INCENDIARY):
			_fire_aoe(state, defender, attacker.owner)
		if attacker.has_status(UnitInstance.STATUS_FROST):
			_frost_aoe(state, defender, attacker.owner)
	var res := {"dice": dice, "hits": hits, "actual": dmg["actual"], "reduced": dmg["reduced"], "aura": dmg["aura"], "charges": r["charges"], "killed": killed, "defender_id": defender.id}
	if adv.has("advantage"):
		res["advantage"] = true
		res["first"] = adv["first"]
		res["second"] = adv["second"]
	return res


## 攻击掷骰的统一入口。隐匿 = 优势：同样的 n 颗骰掷两组，取 score 较高的一组
## （平手取先掷的）。一律先掷满两组再比较，所以耗骰数恒为 2n，回放不会错位。
## score：骰面数组 → 整数，由调用方按「这次攻击怎样算好」给出。
static func roll_attack(attacker: UnitInstance, n: int, state: BattleState, score: Callable, out: Dictionary = {}) -> Array:
	var first: Array = Combat.roll(n, state.rng)
	if not attacker.has_status(UnitInstance.STATUS_INVISIBLE):
		return first
	var second: Array = Combat.roll(n, state.rng)
	var use_second: bool = int(score.call(second)) > int(score.call(first))
	out["advantage"] = true
	out["first"] = first
	out["second"] = second
	return second if use_second else first


## 记录「本回合攻击过谁」：狂暴嗜血与火力覆盖都要读它。
static func mark_attacked(unit: UnitInstance, target: UnitInstance) -> void:
	unit.attacks_this_turn += 1
	unit.has_attacked = true
	unit.attacked_targets.append(target.id)


## 狂暴嗜血（逐只攻击时）：只要有另一只同族狼灵已经攻击过同一目标 → +1（封顶 +1）。
## 卡面写的是「每只攻击力 +1」；以前按「已攻击过的狼有几只」累加（0/1/2 → 骰子 1/2/3），与卡面不符。
## 现在逐只点也按卡面「另一只狼也打了它 → 这只 +1」走；协同攻击（总数宣告时已知）仍每只固定 +1，见 resolve_attack。
## 实现口径见 rules.md #24。
static func bloodlust_bonus(attacker: UnitInstance, defender: UnitInstance, state: BattleState) -> int:
	if not attacker.has_trait(UnitData.TRAIT_BLOODLUST):
		return 0
	for u in state.units.values():
		if u.id != attacker.id and u.owner == attacker.owner \
				and u.has_trait(UnitData.TRAIT_BLOODLUST) and u.attacked_targets.has(defender.id):
			return 1
	return 0


## 势不可挡：本回合沿直线移动了 X 格，且目标在移动方向的正前方 → 攻击力 +X。
static func unstoppable_bonus(attacker: UnitInstance, target: UnitInstance) -> int:
	if not attacker.has_trait(UnitData.TRAIT_UNSTOPPABLE) or attacker.straight_move_dist <= 0:
		return 0
	if attacker.straight_move_dir == Vector2i.ZERO:
		return 0
	var delta: Vector2i = target.position - attacker.position
	if delta.x * attacker.straight_move_dir.y - delta.y * attacker.straight_move_dir.x != 0:
		return 0  # 不在同一条直线上（叉积）
	# 必须在正前方：delta 与 dir 同向
	if delta.x * attacker.straight_move_dir.x + delta.y * attacker.straight_move_dir.y <= 0:
		return 0
	return attacker.straight_move_dist


## 造成伤害；击杀则走统一死亡结算。返回是否击杀。
static func deal_damage(state: BattleState, target: UnitInstance, amount: int, owner: int) -> bool:
	return deal_damage_ex(state, target, amount, owner)["killed"]


## 同 deal_damage，但把「实际扣掉的生命」一并返回：
## 战意汹涌这类以「造成的伤害」计数的△需要的是扣减后的值，
## 不是掷出的命中数（减伤、荒野形态都可能把伤害吃掉）。
## 注：魔力法球「被攻击后抵消」不走这里，而是攻击结算后设置 pending_block，
##     由法师方用独立的 block 动作回血 + 扣○（方案 A 响应机制）。
static func deal_damage_ex(state: BattleState, target: UnitInstance, amount: int, owner: int) -> Dictionary:
	# 0 命中 = 没有受到伤害：不触发光环 / 女王之怒 / 蓄能中断，也不消耗荒野形态的判定
	if amount <= 0:
		return {"actual": 0, "killed": false, "reduced": 0, "aura": 0}
	var actual := amount
	var reduced := 0   # 「抵消」掉的总伤害（荒野形态○ / guard / 守护光环），供日志展示
	var aura := 0      # 其中由守护光环抵消的伤害（首伤-1），日志单独标注「光环抵消」
	# 荒野形态：每个○抵消 1 点伤害；○耗尽自动解除形态
	if target.has_status(UnitInstance.STATUS_BEAST):
		var blocked := mini(target.charges, actual)
		actual -= blocked
		reduced += blocked
		target.charges -= blocked
		if target.charges <= 0:
			target.remove_status(UnitInstance.STATUS_BEAST)
	# 常规减伤（guard + 守护光环首伤-1）
	var dr := Stats.damage_reduction(state, target)
	if dr["red"] > 0:
		var before := actual
		actual = maxi(actual - dr["red"], 0)
		reduced += before - actual
		if dr["aura_paladin"] != null:
			aura = 1
			target.damage_reduced_this_turn = true
			# 卡面：「当回合结束时获得」——先记账，TurnManager 在充能阶段兑现
			dr["aura_paladin"].pending_charges += 1
	# 不屈龙魂（触发前）：伤害会把血量打到 <3 时，先把伤害截断在 hp=2（触发不屈、不吃致死一击）。
	# 例：hp=3 受 3 点 → 只扣 1 点掉到 hp=2 并进入不屈，而非直接死到 0。
	if target.has_trait(UnitData.TRAIT_UNYIELDING) \
			and not target.has_status(UnitInstance.STATUS_UNYIELDING) \
			and target.hp >= 3 and target.hp - actual < 3:
		actual = target.hp - 2
	# 不屈：每回合最多受 1 点伤害（超出部分直接吃掉，不扣血）
	if target.has_status(UnitInstance.STATUS_UNYIELDING):
		actual = mini(actual, maxi(1 - target.damage_taken_this_turn, 0))
	target.hp -= actual
	target.damage_taken_this_turn += actual
	target.damaged_this_round = true
	Triggers.on_damaged(state, target)
	_check_unyielding(state, target)
	if not target.is_alive():
		on_unit_death(state, target.id, owner)
		return {"actual": actual, "killed": true, "reduced": reduced, "aura": aura}
	return {"actual": actual, "killed": false, "reduced": reduced, "aura": aura}


## 流血结算：❤-1，作为「伤害」走完整减伤管线（荒野形态○ / 玄武力场 / 守护光环 / 不屈龙魂 +
## 女王之怒 / 守护光环充能），语义与其他伤害完全统一。
## 建筑（移速 0）免疫流血：流血仅作用于生命单位。返回是否致死。
static func apply_bleed(state: BattleState, inst: UnitInstance) -> bool:
	if inst.is_building():
		return false   # 建筑免疫流血
	return deal_damage_ex(state, inst, 1, inst.owner)["killed"]


## 不屈龙魂：❤<3 时进入不屈状态，立刻获得 2 个○（只触发一次）。
## 「每回合最多受 1 点伤害」从进入状态那一刻起算：进入时把本回合已记的伤害清零，
## 否则「掉到 2 血」这一下会把整个回合的额度吃光，变成当回合无敌（见 rules.md #25）。
static func _check_unyielding(state: BattleState, target: UnitInstance) -> void:
	if target.is_alive() and target.has_trait(UnitData.TRAIT_UNYIELDING) \
			and not target.has_status(UnitInstance.STATUS_UNYIELDING) and target.hp < 3:
		target.add_status(UnitInstance.STATUS_UNYIELDING, -1)
		target.damage_taken_this_turn = 0
		_add_charge(target, 2)
		# 进入不屈：补吸收之前阵亡的己方生命单位（之后的阵亡走 on_unit_death）
		for f in state.fallen_units:
			var f_owner := int(f.get("owner", -1))
			var f_id := str(f.get("unit_id", ""))
			if f_owner == target.owner and UnitData.is_living(f_id) \
					and not target.absorbed_units.has(f_id):
				target.absorbed_units.append(f_id)


## 直线贯穿攻击：朝方向 dir，射程内（1..3）依次检查——己方单位阻挡（光束不能穿过），
## 敌方单位被命中并贯穿。用同一组骰面分别结算；白色骰充能只给攻击者一次。
static func line_attack(attacker: UnitInstance, dir: Vector2i, state: BattleState) -> Dictionary:
	var line_units: Array = []
	for dist in range(1, Stats.effective_range(attacker, state) + 1):
		var cell: Vector2i = attacker.position + dir * dist
		if not HexGrid.is_in_radius(cell):
			break
		var lu: UnitInstance = state.get_unit_at(cell)
		if lu != null:
			if lu.owner == attacker.owner:
				break   # 己方单位阻挡视线：光束不能穿过它打到后面的敌人
			line_units.append(lu)
	var adv: Dictionary = {}
	var dice: Array = roll_attack(attacker, Stats.effective_attack(attacker, state), state,
		func(d: Array) -> int:
			var total := 0
			for lu in line_units:
				var h: int = Combat.resolve_dice(d, lu.color())["hits"]
				total += h if lu.owner != attacker.owner else -h
			return total, adv)
	var charges := 0
	for d in dice:
		if d == UnitData.DieColor.WHITE:
			charges += 1
	if charges > 0:
		state.gain_charge(attacker, charges)
	var results: Array = []
	for dist in range(1, Stats.effective_range(attacker, state) + 1):
		var c: Vector2i = attacker.position + dir * dist
		if not HexGrid.is_in_radius(c):
			break
		var t: UnitInstance = state.get_unit_at(c)
		if t == null:
			continue
		if t.owner == attacker.owner:
			break   # 己方单位阻挡：光束不能穿过
		var hits := 0
		for d in dice:
			if d == UnitData.DieColor.BLACK or d == t.color():
				hits += 1
		# 与 resolve_attack 同一口径：中毒只在真的造成伤害时追加
		if hits > 0 and t.has_status(UnitInstance.STATUS_POISON):
			hits += 1
		var dmg: Dictionary = deal_damage_ex(state, t, hits, attacker.owner)
		Triggers.on_dealt_damage(state, attacker, dmg["actual"])
		# 魔力法球：贯穿命中的法师（存活且有○）进入待抵消响应
		if not dmg["killed"] and t.has_trait(UnitData.TRAIT_ORB) and t.charges > 0 and dmg["actual"] > 0:
			state.pending_block.append({"unit_id": t.id, "damage": dmg["actual"]})
		results.append({"target_id": t.id, "hits": hits, "actual": dmg["actual"], "reduced": dmg["reduced"], "aura": dmg["aura"], "killed": dmg["killed"]})
	attacker.remove_status(UnitInstance.STATUS_INVISIBLE)  # 攻击解除隐匿
	var res := {"dice": dice, "charges": charges, "results": results}
	if adv.has("advantage"):
		res["advantage"] = true
		res["first"] = adv["first"]
		res["second"] = adv["second"]
	return res


## 一回合允许宣告的攻击次数：火力覆盖让机炮雷龙 1 AP 打两次。
static func max_attacks(unit: UnitInstance) -> int:
	return 2 if unit.has_trait(UnitData.TRAIT_SUPPRESSIVE) else 1


## 连续速射：把「掷骰前宣告分配」的一组骰面结算到一个目标上。
## 伤害口径与普通攻击一致（中毒以命中为前提；白色骰给攻击者充能），
## 但魔力激荡不参与（速射是多次分配结算，激荡只作用于一次普通攻击）。
static func resolve_assigned(attacker: UnitInstance, defender: UnitInstance, state: BattleState, dice: Array) -> Dictionary:
	var r: Dictionary = Combat.resolve_dice(dice, defender.color())
	var hits: int = r["hits"]
	if hits > 0 and defender.has_status(UnitInstance.STATUS_POISON):
		hits += 1
	var dmg: Dictionary = deal_damage_ex(state, defender, hits, attacker.owner)
	Triggers.on_dealt_damage(state, attacker, dmg["actual"])
	attacker.remove_status(UnitInstance.STATUS_INVISIBLE)
	# 魔力法球：速射命中的法师（存活且有○）进入待抵消响应
	if not dmg["killed"] and defender.has_trait(UnitData.TRAIT_ORB) and defender.charges > 0 and dmg["actual"] > 0:
		state.pending_block = [{"unit_id": defender.id, "damage": dmg["actual"]}]
	if r["charges"] > 0:
		state.gain_charge(attacker, r["charges"])
	return {"hits": hits, "actual": dmg["actual"], "reduced": dmg["reduced"], "aura": dmg["aura"], "charges": r["charges"], "killed": dmg["killed"]}


## 统一死亡结算：移除 + 击杀方主将 +1○（敌方才算）+ 引燃连锁。
## 引燃走 deal_damage，因此减伤（玄武力场/荒野形态）、受伤钩子（女王之怒）
## 和连锁死亡与其他伤害完全同一条管线，不再有绕过。
static func on_unit_death(state: BattleState, dead_id: int, killer_owner: int) -> void:
	var dead: UnitInstance = state.units.get(dead_id)
	if dead == null:
		return
	var pos: Vector2i = dead.position
	var dead_owner: int = dead.owner
	var is_enemy: bool = dead_owner != killer_owner
	state.remove_unit(dead_id)
	# 幻象分身：精灵王子本体阵亡 → 同主人的幻象一并消散
	if dead.unit_id == "elf_prince" and not dead.is_illusion:
		var illusions: Array = []
		for u in state.units.values():
			if u.owner == dead_owner and u.is_illusion:
				illusions.append(u.id)
		for iid in illusions:
			state.remove_unit(iid)
	# 野兽召唤：每有 1 只狼灵召唤兽被消灭，己方德鲁伊获得 1 个○
	if dead.unit_id == "wolf_spirit":
		for u in state.units.values():
			if u.owner == dead_owner and u.unit_id == "druid" and u.is_alive():
				_add_charge(u, 1)
	# 记录阵亡单位（不屈龙魂「进入不屈时补吸收」用；主将不记）
	if dead_owner >= 0 and dead_owner < state.players.size() and not dead.is_boss():
		state.fallen_units.append({"owner": dead_owner, "unit_id": dead.unit_id})
	# 不屈龙魂：己方生命单位阵亡 → 主将永久吸收其 △ 与 ★（rules.md #11）
	# 仅在「已进入不屈（hp<3）」后吸收；进入不屈之前阵亡的由 _check_unyielding 补吸收
	if dead_owner >= 0 and dead_owner < state.players.size() and not dead.is_boss():
		var lord: UnitInstance = state.units.get(state.players[dead_owner]["boss_id"])
		if lord != null and lord.has_trait(UnitData.TRAIT_UNYIELDING) \
				and lord.has_status(UnitInstance.STATUS_UNYIELDING) \
				and UnitData.is_living(dead.unit_id) and not lord.absorbed_units.has(dead.unit_id):
			lord.absorbed_units.append(dead.unit_id)
	if is_enemy and killer_owner >= 0 and killer_owner < state.players.size():
		var boss: UnitInstance = state.units.get(state.players[killer_owner]["boss_id"])
		if boss != null:
			_add_charge(boss, 1)
	# 引燃：自爆迅龙（或被吸收了该特性的单位）被消灭 → 相邻敌我各受 1 伤害
	if dead.has_trait(UnitData.TRAIT_IGNITE):
		var victims: Array = []
		for nb in HexGrid.neighbours(pos):
			var t: UnitInstance = state.get_unit_at(nb)
			if t != null:
				victims.append(t)
		for t in victims:
			deal_damage(state, t, 1, dead_owner)


static func _fire_aoe(state: BattleState, defender: UnitInstance, owner: int) -> void:
	if defender.is_alive():
		deal_damage(state, defender, 1, owner)
	for nb in HexGrid.neighbours(defender.position):
		var u: UnitInstance = state.get_unit_at(nb)
		if u != null:
			deal_damage(state, u, 1, owner)


static func _frost_aoe(state: BattleState, defender: UnitInstance, owner: int) -> void:
	if defender.is_alive():
		defender.stack_status(UnitInstance.STATUS_MOVE_DOWN, 1)
	for nb in HexGrid.neighbours(defender.position):
		var u: UnitInstance = state.get_unit_at(nb)
		if u != null:
			# 友军与施放者同 owner，会在本回合结束多结算一次 → 层数 +1 补偿
			var layers := 2 if u.owner == owner else 1
			u.stack_status(UnitInstance.STATUS_MOVE_DOWN, layers)


static func _add_charge(inst: UnitInstance, amount: int) -> void:
	inst.charges = mini(inst.charges + amount, BattleState.MAX_CHARGES)
