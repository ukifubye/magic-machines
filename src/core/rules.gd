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
static func move_range(unit: UnitInstance, state: BattleState) -> Dictionary:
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
			var occupied: bool = state.has_unit_at(nb)
			if occupied and not flying:
				continue  # 地面不能穿过单位
			visited[nb] = d + 1
			frontier.append(nb)
			if not occupied:
				reachable[nb] = d + 1
	return reachable


## 攻击范围：可攻击的敌方单位所在格。近战=相邻；远程=1..3 格且视线内。
## 精准抛射（游侠）不受视线限制；隐匿单位不可被选中、也不阻挡视线。
static func attack_range(unit: UnitInstance, state: BattleState) -> Dictionary:
	if unit.has_status(UnitInstance.STATUS_STUN):
		return {}  # 晕眩/震慑/失能：无法行动
	var attack_type: String = UnitData.get_unit(unit.unit_id).get("attack_type", "melee")
	if unit.has_status(UnitInstance.STATUS_BEAST):
		attack_type = UnitData.ATTACK_MELEE  # 荒野形态：熊是近战
	var result := {}
	var ignore_los: bool = unit.unit_id == "wood_elf_ranger"  # 精准抛射
	if attack_type == "melee":
		for nb in HexGrid.neighbours(unit.position):
			if state.has_unit_at(nb):
				var t: UnitInstance = state.get_unit_at(nb)
				if t.owner != unit.owner and not t.has_status(UnitInstance.STATUS_INVISIBLE):
					result[nb] = true
	else:
		var max_range := Stats.effective_range(unit, state)
		var blockers := {} if ignore_los else _blockers(state)
		for c in HexGrid.cells_within(unit.position, max_range):
			var d: int = HexGrid.distance(unit.position, c)
			if d < 1 or d > max_range:
				continue
			if not state.has_unit_at(c):
				continue
			var t: UnitInstance = state.get_unit_at(c)
			if t.owner == unit.owner:
				continue
			if t.has_status(UnitInstance.STATUS_INVISIBLE):
				continue  # 隐匿不可被选中
			if not ignore_los and not HexGrid.has_line_of_sight(unit.position, c, blockers):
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
## 白色骰 → 攻击者充能；击杀 → 走统一死亡结算（主将+1○ / 引燃）。
static func resolve_attack(attacker: UnitInstance, defender: UnitInstance, state: BattleState) -> Dictionary:
	var n := Stats.effective_attack(attacker, state)
	var dice: Array = Combat.roll(n, state.rng)
	var r: Dictionary = Combat.resolve_dice(dice, defender.color())
	var hits: int = r["hits"]
	# 中毒与魔力激荡都以「真的命中」为前提：0 命中就是 0 伤害。
	# 中毒 = 每次受到伤害时伤害额外 +1；魔力激荡 = 命中时额外造成 X 点，未命中不消耗。
	if hits > 0:
		if defender.has_status(UnitInstance.STATUS_POISON):
			hits += 1
		hits += attacker.surge
		attacker.surge = 0
	var dmg: Dictionary = deal_damage_ex(state, defender, hits, attacker.owner)
	var killed: bool = dmg["killed"]
	Triggers.on_dealt_damage(state, attacker, dmg["actual"])
	attacker.remove_status(UnitInstance.STATUS_INVISIBLE)  # 攻击解除隐匿
	# 充能：白色骰 → 攻击者
	if r["charges"] > 0:
		_add_charge(attacker, r["charges"])
	# 燃烧弹 / 冰冻弹：命中时对目标（若存活）+ 相邻敌方生效
	if hits > 0:
		if attacker.has_status(UnitInstance.STATUS_INCENDIARY):
			_fire_aoe(state, defender, attacker.owner)
		if attacker.has_status(UnitInstance.STATUS_FROST):
			_frost_aoe(state, defender, attacker.owner)
	return {"dice": dice, "hits": hits, "charges": r["charges"], "killed": killed, "defender_id": defender.id}


## 造成伤害；击杀则走统一死亡结算。返回是否击杀。
static func deal_damage(state: BattleState, target: UnitInstance, amount: int, owner: int) -> bool:
	return deal_damage_ex(state, target, amount, owner)["killed"]


## 同 deal_damage，但把「实际扣掉的生命」一并返回：
## 战意汹涌这类以「造成的伤害」计数的△需要的是扣减后的值，
## 不是掷出的命中数（减伤、荒野形态都可能把伤害吃掉）。
static func deal_damage_ex(state: BattleState, target: UnitInstance, amount: int, owner: int) -> Dictionary:
	var actual := amount
	# 荒野形态：每个○抵消 1 点伤害；○耗尽自动解除形态
	if target.has_status(UnitInstance.STATUS_BEAST):
		var blocked := mini(target.charges, actual)
		actual -= blocked
		target.charges -= blocked
		if target.charges <= 0:
			target.remove_status(UnitInstance.STATUS_BEAST)
	# 常规减伤（guard + 守护光环首伤-1）
	var dr := Stats.damage_reduction(state, target)
	actual = maxi(actual - dr["red"], 0)
	if dr["aura_paladin"] != null:
		target.damage_reduced_this_turn = true
		_add_charge(dr["aura_paladin"], 1)  # 圣武士 +1○
	target.hp -= actual
	target.damaged_this_round = true
	Triggers.on_damaged(state, target)
	if not target.is_alive():
		on_unit_death(state, target.id, owner)
		return {"actual": actual, "killed": true}
	return {"actual": actual, "killed": false}


## 直线贯穿攻击：朝方向 dir，射程内（1..3）所有单位（不分敌我、无视视线）
## 用同一组骰面分别结算；白色骰充能只给攻击者一次。
static func line_attack(attacker: UnitInstance, dir: Vector2i, state: BattleState) -> Dictionary:
	var dice: Array = Combat.roll(Stats.effective_attack(attacker, state), state.rng)
	var charges := 0
	for d in dice:
		if d == UnitData.DieColor.WHITE:
			charges += 1
	if charges > 0:
		_add_charge(attacker, charges)
	var results: Array = []
	for dist in range(1, Stats.effective_range(attacker, state) + 1):
		var c: Vector2i = attacker.position + dir * dist
		if not HexGrid.is_in_radius(c):
			break
		var t: UnitInstance = state.get_unit_at(c)
		if t == null:
			continue
		var hits := 0
		for d in dice:
			if d == UnitData.DieColor.BLACK or d == t.color():
				hits += 1
		# 与 resolve_attack 同一口径：中毒只在真的造成伤害时追加
		if hits > 0 and t.has_status(UnitInstance.STATUS_POISON):
			hits += 1
		var dmg: Dictionary = deal_damage_ex(state, t, hits, attacker.owner)
		Triggers.on_dealt_damage(state, attacker, dmg["actual"])
		results.append({"target_id": t.id, "hits": hits, "killed": dmg["killed"]})
	attacker.remove_status(UnitInstance.STATUS_INVISIBLE)  # 攻击解除隐匿
	return {"dice": dice, "charges": charges, "results": results}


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
	if is_enemy and killer_owner >= 0 and killer_owner < state.players.size():
		var boss: UnitInstance = state.units.get(state.players[killer_owner]["boss_id"])
		if boss != null:
			_add_charge(boss, 1)
	# 引燃：自爆迅龙被消灭 → 相邻敌我各受 1 伤害（伤害归于迅龙自身）
	if dead.unit_id == "self_destruct_raptor":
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
		defender.add_status(UnitInstance.STATUS_MOVE_DOWN, 1)
	for nb in HexGrid.neighbours(defender.position):
		var u: UnitInstance = state.get_unit_at(nb)
		if u != null:
			u.add_status(UnitInstance.STATUS_MOVE_DOWN, 1)


static func _add_charge(inst: UnitInstance, amount: int) -> void:
	inst.charges = mini(inst.charges + amount, BattleState.MAX_CHARGES)
