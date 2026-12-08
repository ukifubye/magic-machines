extends RefCounted
class_name Triggers
## 被动触发钩子：回合开始/回合结束/受伤/造成伤害时，结算对应的△被动。
##
## 规则层与回合管理器在关键时点调用这些钩子，本类只做「单位类型判定 + 效果」，
## 不引入随机、不依赖渲染。所有○增减都封到 MAX_CHARGES。

const UnitInstance = preload("res://src/core/unit_instance.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const UnitData = preload("res://src/core/unit_data.gd")


## 回合开始（该玩家准备阶段）：蓄能——工厂在本方上回合未受伤 → +1○。
## 同时重置本玩家所有单位的「本回合是否受伤」标记。
static func on_turn_start(state: BattleState, player: int) -> void:
	for inst in state.units.values():
		if inst.owner != player:
			continue
		if inst.has_trait(UnitData.TRAIT_STORE) and not inst.damaged_this_round:
			_add_charge(inst, 1)
		inst.damaged_this_round = false


## 回合结束（该玩家结算阶段）：魔力法球——法师本回合未攻击 → +1○。
static func on_turn_end(state: BattleState, player: int) -> void:
	for inst in state.units.values():
		if inst.owner == player and inst.has_trait(UnitData.TRAIT_ORB) and not inst.has_attacked:
			_add_charge(inst, 1)


## 受伤时：女王之怒——女王每次受到伤害 → +1○。
static func on_damaged(state: BattleState, target: UnitInstance) -> void:
	if target.is_alive() and target.has_trait(UnitData.TRAIT_QUEEN_RAGE):
		_add_charge(target, 1)


## 造成伤害时：战意汹涌——对敌方造成 X 点伤害 → +X○。
static func on_dealt_damage(state: BattleState, attacker: UnitInstance, amount: int) -> void:
	if amount > 0 and attacker.is_alive() and attacker.has_trait(UnitData.TRAIT_BATTLE_LUST):
		_add_charge(attacker, amount)


static func _add_charge(inst: UnitInstance, amount: int) -> void:
	inst.charges = mini(inst.charges + amount, BattleState.MAX_CHARGES)
