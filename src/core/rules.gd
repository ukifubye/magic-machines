extends RefCounted
class_name Rules
## 移动 / 攻击合法性 + 命中结算（纯函数，确定性）。
##
## 全部基于 battle_state 的纯数据，不依赖任何渲染节点。
## 随机只走 state.rng（对局种子），保证无状态同步。

const HexGrid = preload("res://src/core/hex_grid.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const Combat = preload("res://src/core/combat.gd")


## 移动范围：BFS 可达的空位格（不含起点）。
## 地面不能穿过单位；飞行可穿过被占格、但落脚点必须是空位。
static func move_range(unit: UnitInstance, state: BattleState) -> Dictionary:
	var speed := unit.effective_move()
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
static func attack_range(unit: UnitInstance, state: BattleState) -> Dictionary:
	var attack_type: String = UnitData.get_unit(unit.unit_id).get("attack_type", "melee")
	var result := {}
	if attack_type == "melee":
		for nb in HexGrid.neighbours(unit.position):
			if state.has_unit_at(nb):
				var t: UnitInstance = state.get_unit_at(nb)
				if t.owner != unit.owner:
					result[nb] = true
	else:
		for c in HexGrid.cells_within(unit.position, UnitData.RANGED_MAX_RANGE):
			var d: int = HexGrid.distance(unit.position, c)
			if d < 1 or d > UnitData.RANGED_MAX_RANGE:
				continue
			if not state.has_unit_at(c):
				continue
			var t: UnitInstance = state.get_unit_at(c)
			if t.owner == unit.owner:
				continue
			if not HexGrid.has_line_of_sight(unit.position, c, state.occupancy):
				continue
			result[c] = true
	return result


## 结算一次攻击：掷骰、命中、中毒加成、伤害、击杀、充能。返回结果字典。
## 白色骰 → 攻击者充能；击杀 → 攻击方主将立刻 +1○。
static func resolve_attack(attacker: UnitInstance, defender: UnitInstance, state: BattleState) -> Dictionary:
	var n := attacker.base_attack()
	var dice: Array = Combat.roll(n, state.rng)
	var r: Dictionary = Combat.resolve_dice(dice, defender.color())
	var hits: int = r["hits"]
	# 中毒：每次受到伤害时伤害额外 +1
	if defender.has_status(UnitInstance.STATUS_POISON):
		hits += 1
	defender.hp -= hits
	var killed := not defender.is_alive()

	# 充能：白色骰 → 攻击者
	if r["charges"] > 0:
		_add_charge(attacker, r["charges"])
	# 击杀 → 攻击方主将 +1○
	if killed:
		var boss: UnitInstance = state.units.get(state.players[attacker.owner]["boss_id"])
		if boss != null:
			_add_charge(boss, 1)

	return {"dice": dice, "hits": hits, "charges": r["charges"], "killed": killed, "defender_id": defender.id}


static func _add_charge(inst: UnitInstance, amount: int) -> void:
	inst.charges = mini(inst.charges + amount, BattleState.MAX_CHARGES)
