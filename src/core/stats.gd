extends RefCounted
class_name Stats
## 有效数值计算：移速 / 攻击力 / 远程射程 / 伤害减免。
## 集中处理「基础值 + 状态 + 光环」的叠加，规则层统一从这里取有效值。

const UnitData = preload("res://src/core/unit_data.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")


## 有效移速 = 基础 + 状态（中毒/移速±）+ 光环（加速领域）。
static func effective_move(unit: UnitInstance, state: BattleState) -> int:
	if unit.has_status(UnitInstance.STATUS_BEAST):
		return 3  # 荒野形态：熊
	var m := unit.effective_move()
	# 加速领域：2 格内己方传送门（或吸收该特性的单位）→ 生命单位移速 +1
	if unit.is_living() and _has_friendly_trait(state, unit, UnitData.TRAIT_HASTE_AURA, 2):
		m += 1
	return maxi(m, 0)


## 有效攻击力 = 基础 + 状态（攻击±）。
static func effective_attack(unit: UnitInstance, state: BattleState) -> int:
	if unit.has_status(UnitInstance.STATUS_BEAST):
		return 4  # 荒野形态：熊
	var a := unit.base_attack()
	if unit.has_status(UnitInstance.STATUS_ATK_DOWN):
		a -= 1
	if unit.has_status(UnitInstance.STATUS_ATK_UP):
		a += 1
	return maxi(a, 0)


## 有效远程射程 = 基础 + 状态（远程距离±）。
static func effective_range(unit: UnitInstance, state: BattleState) -> int:
	var r := UnitData.RANGED_MAX_RANGE
	if unit.has_status(UnitInstance.STATUS_RANGE_DOWN):
		r -= 1
	if unit.has_status(UnitInstance.STATUS_RANGE_UP):
		r += 1
	return maxi(r, 1)


## 伤害减免（玄武力场的 guard + 守护光环的「首伤-1」）。
## 返回 {red: 减伤量, aura_paladin: 触发光环的圣武士实例或 null}。
static func damage_reduction(state: BattleState, target: UnitInstance) -> Dictionary:
	var red := 0
	var aura_paladin: UnitInstance = null
	if target.has_status(UnitInstance.STATUS_GUARD):
		red += 1
	# 守护光环：2 格内友方圣武士（或吸收该特性的单位），本回合首次受伤 -1
	if not target.damage_reduced_this_turn:
		var p := _find_friendly_trait(state, target, UnitData.TRAIT_GUARD_AURA, 2)
		if p != null:
			red += 1
			aura_paladin = p
	return {"red": red, "aura_paladin": aura_paladin}


## 目标单位在 radius 格内的己方「拥有某 trait」的单位（返回实例或 null）。
static func _find_friendly_trait(state: BattleState, unit: UnitInstance, trait_id: String, radius: int) -> UnitInstance:
	# 按 id 升序遍历：确定「第一个匹配」= id 最小，不依赖 Dictionary 隐式插入序
	var ids: Array = state.units.keys()
	ids.sort()
	for id in ids:
		var other: UnitInstance = state.units[id]
		if other.owner == unit.owner and other.has_trait(trait_id):
			if HexGrid.distance(unit.position, other.position) <= radius:
				return other
	return null


static func _has_friendly_trait(state: BattleState, unit: UnitInstance, trait_id: String, radius: int) -> bool:
	return _find_friendly_trait(state, unit, trait_id, radius) != null
