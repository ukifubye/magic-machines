extends RefCounted
class_name Skills
## 技能系统：△特性（被动）+ ★技能（主动）的元数据与效果逻辑。
##
## 纯逻辑层，确定性，只依赖 battle_state 数据。随机走 state.rng。
## 使用流程：can_use() 前置检查 → use_skill() 消耗资源并应用效果。
## 「N 选 1」：一个单位每回合只能发动一个 ★技能（由 has_used_skill 标记限制）。

const UnitData = preload("res://src/core/unit_data.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")

# 技能元数据：id -> {unit, name, kind(active/passive), ap_cost, charge_cost}
const SKILLS := {
	"portal_swap": {"unit": "space_portal", "name": "空间跃迁", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"portal_link": {"unit": "space_portal", "name": "能量链接", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"raptor_explode": {"unit": "self_destruct_raptor", "name": "自爆", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"treant_sap": {"unit": "golden_treant", "name": "叶木降林", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"treant_quake": {"unit": "golden_treant", "name": "震地波", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"wyrm_repair": {"unit": "scavenger_wyrm", "name": "修修补补", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"paladin_heal": {"unit": "dark_elf_paladin", "name": "圣光疗愈", "kind": "active", "ap_cost": 1, "charge_cost": 1},
}

# 单位 -> 其技能列表
const UNIT_SKILLS := {
	"space_portal": ["portal_swap", "portal_link"],
	"self_destruct_raptor": ["raptor_explode"],
	"golden_treant": ["treant_sap", "treant_quake"],
	"scavenger_wyrm": ["wyrm_repair"],
	"dark_elf_paladin": ["paladin_heal"],
}


static func skills_of(unit_id: String) -> Array:
	return UNIT_SKILLS.get(unit_id, [])


static func skill_meta(skill_id: String) -> Dictionary:
	return SKILLS.get(skill_id, {})


## 前置检查：技能存在、本回合未用过技能、充能足够。
static func can_use(unit: UnitInstance, skill_id: String) -> bool:
	var meta: Dictionary = SKILLS.get(skill_id, {})
	if meta.is_empty():
		return false
	if unit.has_used_skill:
		return false
	if unit.charges < meta.get("charge_cost", 0):
		return false
	return true


## 消耗资源并应用效果。args 依技能而定。
static func use_skill(unit: UnitInstance, skill_id: String, state: BattleState, args: Dictionary) -> Dictionary:
	if not can_use(unit, skill_id):
		return {"ok": false, "error": "不能使用该技能"}
	var meta: Dictionary = SKILLS[skill_id]
	unit.charges -= meta.get("charge_cost", 0)
	unit.has_used_skill = true
	match skill_id:
		"portal_swap": return _portal_swap(unit, state, args)
		"portal_link": return _portal_link(unit, state, args)
		"raptor_explode": return _raptor_explode(unit, state, args)
		"treant_sap": return _treant_sap(unit, state, args)
		"treant_quake": return _treant_quake(unit, state, args)
		"wyrm_repair": return _wyrm_repair(unit, state, args)
		"paladin_heal": return _paladin_heal(unit, state, args)
	return {"ok": false, "error": "技能未实现"}


# ---------------------------------------------------------------- 效果

## 空间跃迁：与任意友方单位互换位置，目标友方 +1○。
static func _portal_swap(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var target: UnitInstance = args.get("target")
	if target == null or target.owner != unit.owner or target.id == unit.id:
		return {"ok": false, "error": "目标无效"}
	state.swap_positions(unit.id, target.id)
	_add_charge(target, 1)
	return {"ok": true}


## 能量链接：3 格内，从一个己方单位拿 amount 个○放到另一个己方单位。
static func _portal_link(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var from: UnitInstance = args.get("from")
	var to: UnitInstance = args.get("to")
	var amount: int = args.get("amount", 0)
	if from == null or to == null or amount <= 0:
		return {"ok": false, "error": "参数无效"}
	if from.owner != unit.owner or to.owner != unit.owner:
		return {"ok": false, "error": "目标必须是己方"}
	if HexGrid.distance(unit.position, from.position) > 3 or HexGrid.distance(unit.position, to.position) > 3:
		return {"ok": false, "error": "目标须在 3 格内"}
	var moved := mini(amount, from.charges)
	from.charges -= moved
	to.charges = mini(to.charges + moved, BattleState.MAX_CHARGES)
	return {"ok": true, "moved": moved}


## 自爆：消灭自身，相邻所有单位（敌我）各受 1 伤害。
static func _raptor_explode(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var owner := unit.owner
	for nb in HexGrid.neighbours(unit.position):
		var t: UnitInstance = state.get_unit_at(nb)
		if t != null:
			_deal_damage(state, t, 1, owner)
	state.remove_unit(unit.id)
	return {"ok": true}


## 叶木降林：消耗 1❤ 换 1○，不能消耗最后 1 血。
static func _treant_sap(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	if unit.hp <= 1:
		return {"ok": false, "error": "生命不足，不能消耗最后 1 血"}
	unit.hp -= 1
	_add_charge(unit, 1)
	return {"ok": true}


## 震地波：相邻所有单位 1 伤害、击退 1 格、晕眩 1 回合；每影响 1 个敌人 +1○。
static func _treant_quake(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var affected := 0
	for nb in HexGrid.neighbours(unit.position):
		var t: UnitInstance = state.get_unit_at(nb)
		if t == null:
			continue
		_deal_damage(state, t, 1, unit.owner)
		if t.is_alive():
			_knockback(unit, t, state)
			t.add_status(UnitInstance.STATUS_STUN, 1)
		if t.owner != unit.owner:
			affected += 1
	_add_charge(unit, affected)
	return {"ok": true, "affected": affected}


## 修修补补：相邻一个己方单位回血 +1。
static func _wyrm_repair(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var target: UnitInstance = args.get("target")
	if target == null or target.owner != unit.owner:
		return {"ok": false, "error": "目标无效"}
	if HexGrid.distance(unit.position, target.position) != 1:
		return {"ok": false, "error": "目标须相邻"}
	target.heal(1)
	return {"ok": true}


## 圣光疗愈：视线内 2 格内一个友方单位回血 +1。
static func _paladin_heal(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var target: UnitInstance = args.get("target")
	if target == null or target.owner != unit.owner:
		return {"ok": false, "error": "目标无效"}
	var d: int = HexGrid.distance(unit.position, target.position)
	if d < 1 or d > 2:
		return {"ok": false, "error": "目标须在 2 格内"}
	if not HexGrid.has_line_of_sight(unit.position, target.position, state.occupancy):
		return {"ok": false, "error": "目标不在视线内"}
	target.heal(1)
	return {"ok": true}


# ---------------------------------------------------------------- 公共工具

## 造成伤害；击杀则移除并给来源方主将 +1○。返回是否击杀。
static func _deal_damage(state: BattleState, target: UnitInstance, amount: int, source_owner: int) -> bool:
	target.hp -= amount
	if not target.is_alive():
		state.remove_unit(target.id)
		var boss: UnitInstance = state.units.get(state.players[source_owner]["boss_id"])
		if boss != null:
			_add_charge(boss, 1)
		return true
	return false


static func _add_charge(inst: UnitInstance, amount: int) -> void:
	inst.charges = mini(inst.charges + amount, BattleState.MAX_CHARGES)


## 把 target 沿「远离 source」方向击退 1 格（目标格须为空且在棋盘内）。
static func _knockback(source: UnitInstance, target: UnitInstance, state: BattleState) -> void:
	var dir: Vector2i = target.position - source.position
	var push_to := target.position + dir
	if HexGrid.is_in_radius(push_to) and not state.has_unit_at(push_to):
		state.move_unit(target.id, push_to)
