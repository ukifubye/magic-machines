extends RefCounted
class_name TurnManager
## 回合状态机：准备 → 行动 → 充能 → 结算 → 下一位玩家。
##
## 只负责阶段流转与回合级结算（流血、时长递减、中央晶石充能）。
## 移动/攻击/技能的合法性判定在 R2/R3 接入，本类只留「行动点」账本。

const BattleState = preload("res://src/core/battle_state.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const Triggers = preload("res://src/core/triggers.gd")
const Rules = preload("res://src/core/rules.gd")

var state: BattleState


func _init(p_state: BattleState) -> void:
	state = p_state


## 进入当前玩家的新回合。
func begin_turn() -> void:
	state.turn_number += 1
	state.phase = BattleState.Phase.PREPARE
	state.players[state.current_player]["action_points"] = BattleState.MAX_ACTION_POINTS
	state.reset_action_flags(state.current_player)
	_decay_turn_start_statuses()
	Triggers.on_turn_start(state, state.current_player)
	_prepare()


## 「下回合开始前」类状态（guard / 鼓舞强化）在回合开始时递减——
## 让它们在「己方下回合开始」这一时刻失效，而不是撑到回合结束。
func _decay_turn_start_statuses() -> void:
	for inst in state.units.values():
		if inst.owner != state.current_player:
			continue
		for sn in UnitInstance.TURN_START_DECAY:
			if not inst.statuses.has(sn):
				continue
			var d := int(inst.statuses[sn])
			if d > 0:
				d -= 1
				if d <= 0:
					inst.statuses.erase(sn)
				else:
					inst.statuses[sn] = d


## 准备阶段：流血 ❤-1（只结算「当前玩家」的单位——所有者回合开始才扣）。
## 流血是生命流失而非伤害，因此不吃减伤；但致死一样要走统一死亡结算，
## 否则会在棋盘上留下 hp<=0 的幽灵单位，永久占格。
func _prepare() -> void:
	var bleeding: Array = []
	for inst in state.units.values():
		if inst.owner == state.current_player and inst.has_status(UnitInstance.STATUS_BLEED):
			bleeding.append(inst.id)
	for id in bleeding:
		var inst: UnitInstance = state.units.get(id)
		if inst == null:
			continue  # 已被前面的死亡结算移除
		inst.hp -= 1
		if not inst.is_alive():
			Rules.on_unit_death(state, id, inst.owner)
	state.phase = BattleState.Phase.ACTION


func current_action_points() -> int:
	return state.players[state.current_player]["action_points"]


## 消耗 1 个行动点。仅行动阶段、且还有行动点时成功。
func spend_action_point() -> bool:
	return spend_action_points(1)


## 消耗 n 个行动点（技能的费用来自元数据，别写死 1）。整笔扣或整笔不扣。
func spend_action_points(n: int) -> bool:
	if state.phase != BattleState.Phase.ACTION:
		return false
	var ap: int = current_action_points()
	if n <= 0 or ap < n:
		return false
	state.players[state.current_player]["action_points"] = ap - n
	return true


## 玩家结束行动阶段（进入充能）。
func end_action() -> void:
	state.phase = BattleState.Phase.CHARGE
	_charge()


## 充能阶段：中央魔法晶石——回合结束时站在中心格的己方单位 +1○。
## TODO(R3)：卡牌充能条件、消灭敌方单位时主将立刻 +1○。
func _charge() -> void:
	# 守护光环等「当回合结束时获得」的 ○ 在这里兑现（不分归属：对手回合里挨的打也算那一回合）
	for inst in state.units.values():
		if inst.pending_charges > 0:
			_add_charge(inst, inst.pending_charges)
			inst.pending_charges = 0
	var center: UnitInstance = state.get_unit_at(HexGrid.CENTER)
	if center != null and center.owner == state.current_player:
		state.gain_charge(center, 1)
	state.phase = BattleState.Phase.SETTLE
	_settle()


## 结算阶段：状态时长递减、到期移除（只结算「当前玩家」的单位）。
func _settle() -> void:
	for inst in state.units.values():
		if inst.owner != state.current_player:
			continue
		for status_name in inst.statuses.keys():
			if status_name in UnitInstance.TURN_START_DECAY:
				continue   # 回合开始递减的状态不在这里结算
			var dur: int = inst.statuses[status_name]
			if dur > 0:
				dur -= 1
				if dur <= 0:
					inst.statuses.erase(status_name)
				else:
					inst.statuses[status_name] = dur
		# 己方回合结束：清掉本回合受伤标记，让热能工厂「蓄能」只认对手回合受伤
		inst.damaged_this_round = false
	Triggers.on_turn_end(state, state.current_player)
	_advance_player()


func _advance_player() -> void:
	state.current_player = (state.current_player + 1) % state.players.size()
	begin_turn()


func _add_charge(inst: UnitInstance, amount: int) -> void:
	inst.charges = mini(inst.charges + amount, BattleState.MAX_CHARGES)
