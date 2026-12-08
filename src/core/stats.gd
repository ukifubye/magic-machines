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
	var m := unit.effective_move()
	# 加速领域：2 格内己方传送门 → 生命单位移速 +1
	if unit.is_living() and _has_friendly(state, unit, "space_portal", 2):
		m += 1
	return maxi(m, 0)


## 有效攻击力 = 基础 + 状态（攻击±）。
static func effective_attack(unit: UnitInstance, state: BattleState) -> int:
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


## 伤害减免（玄武力场的 guard；守护光环的「首次受伤-1」待实现）。
static func damage_reduction(state: BattleState, target: UnitInstance) -> int:
	var red := 0
	if target.has_status(UnitInstance.STATUS_GUARD):
		red += 1
	return red


## 目标单位在 radius 格内是否有己方的 source_id 单位。
static func _has_friendly(state: BattleState, unit: UnitInstance, source_id: String, radius: int) -> bool:
	for other in state.units.values():
		if other.id != unit.id and other.owner == unit.owner and other.unit_id == source_id:
			if HexGrid.distance(unit.position, other.position) <= radius:
				return true
	return false
