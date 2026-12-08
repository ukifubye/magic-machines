extends RefCounted
class_name BattleState
## 对局状态：纯数据、确定性、可序列化重建。
##
## 这是「无状态同步」的核心——整场对局由「初始状态 + 动作序列」唯一确定，
## 双方各自推演。因此本类不依赖任何节点/场景，所有坐标用整数 axial。
## 随机数只走这里注入的 rng（对局种子），规则层禁止自建随机源。

const HexGrid = preload("res://src/core/hex_grid.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")

enum Phase { PREPARE, ACTION, CHARGE, SETTLE }

const MAX_ACTION_POINTS := 3
const MAX_CHARGES := 3

var players: Array = []          # 每项 {race: String, action_points: int, boss_id: int}
var units: Dictionary = {}       # instance_id -> UnitInstance
var occupancy: Dictionary = {}   # Vector2i -> instance_id
var current_player: int = 0
var phase: int = Phase.PREPARE
var turn_number: int = 0
var rng: RandomNumberGenerator

## 动作序列号：每条被接受的动作 +1。联网时是天然的去重键与补发游标。
var next_seq: int = 1
## 对局是否已结束（主将阵亡）。结束后动作层拒绝一切动作。
var game_over: bool = false
## 获胜玩家下标；-1 = 未分胜负或规则未覆盖（多人同时阵亡）。
var winner: int = -1

var _next_id: int = 1


func _init(p_seed: int = 0) -> void:
	rng = RandomNumberGenerator.new()
	rng.seed = p_seed


func add_player(race: String) -> int:
	players.append({"race": race, "action_points": 0, "boss_id": -1})
	return players.size() - 1


func spawn_unit(unit_id: String, owner: int, position: Vector2i) -> int:
	var inst := UnitInstance.new(_next_id, unit_id, owner, position)
	_next_id += 1
	units[inst.id] = inst
	occupancy[position] = inst.id
	if inst.is_boss():
		players[owner]["boss_id"] = inst.id
	return inst.id


func get_unit_at(pos: Vector2i) -> UnitInstance:
	var inst_id: int = occupancy.get(pos, -1)
	return units.get(inst_id)


func has_unit_at(pos: Vector2i) -> bool:
	return occupancy.has(pos)


func move_unit(inst_id: int, to: Vector2i) -> void:
	var inst: UnitInstance = units[inst_id]
	occupancy.erase(inst.position)
	inst.position = to
	occupancy[to] = inst_id


func remove_unit(inst_id: int) -> void:
	var inst: UnitInstance = units.get(inst_id)
	if inst == null:
		return
	occupancy.erase(inst.position)
	units.erase(inst_id)


## 同时移动一组单位（相同位移）。调用方负责校验落点。
## 必须「先全部离场、再全部落位」：否则成员间的目标格会互相覆盖占用表。
func shift_units(ids: Array, delta: Vector2i) -> void:
	for id in ids:
		occupancy.erase(units[id].position)
	for id in ids:
		var u: UnitInstance = units[id]
		u.position += delta
	for id in ids:
		occupancy[units[id].position] = id


## 交换两个单位的位置。
func swap_positions(a_id: int, b_id: int) -> void:
	var a: UnitInstance = units[a_id]
	var b: UnitInstance = units[b_id]
	var pa := a.position
	var pb := b.position
	occupancy[pa] = b_id
	occupancy[pb] = a_id
	a.position = pb
	b.position = pa


## 统计某玩家场上某种单位的数量。
func count_units(unit_id: String, owner: int) -> int:
	var c := 0
	for inst in units.values():
		if inst.unit_id == unit_id and inst.owner == owner:
			c += 1
	return c


## 某格周围在棋盘内的空位列表。
func empty_neighbours(pos: Vector2i) -> Array:
	var out: Array = []
	for nb in HexGrid.neighbours(pos):
		if HexGrid.is_in_radius(nb) and not occupancy.has(nb):
			out.append(nb)
	return out


## 重置「行动标记」：移动/攻击/技能已用、守护光环本回合已减伤。
##
## owner 传 -1 = 全量重置（初始化、测试、重开对局用）；回合流转只重置
## **当前玩家**的单位。别人的标记是别人的行动预算，在下家回合开始时清掉会让
## 「守护光环每回合首伤 -1」退化成每半轮一次（守护光环护的是己方单位，
## 常在对手回合受伤，那时标记必须仍是脏的）。
func reset_action_flags(owner: int = -1) -> void:
	for inst in units.values():
		if owner >= 0 and inst.owner != owner:
			continue
		inst.has_moved = false
		inst.has_attacked = false
		inst.has_used_skill = false
		inst.damage_reduced_this_turn = false
		inst.attacks_this_turn = 0
		inst.attacked_targets = []
		inst.straight_move_dist = 0
		inst.straight_move_dir = Vector2i.ZERO
		inst.damage_taken_this_turn = 0


## 主将是否还活着（未部署返回 false）。
func is_boss_alive(owner: int) -> bool:
	var boss_id: int = players[owner].get("boss_id", -1)
	return boss_id >= 0 and units.has(boss_id) and units[boss_id].is_alive()


## 所有玩家是否都已完成主将部署。
## 胜负判定必须先过这一关：`is_boss_alive` 在「还没放上去」时也返回 false，
## 直接看 loser() 会在部署阶段就把对局判死。
func all_bosses_deployed() -> bool:
	for p in players.size():
		if int(players[p].get("boss_id", -1)) < 0:
			return false
	return true


## 若某玩家主将已死，返回该玩家下标；否则返回 -1（胜负未分）。
## 注意：多人模式下可能存在多名玩家同时主将阵亡，这里只报第一个。
func loser() -> int:
	for p in players.size():
		if not is_boss_alive(p):
			return p
	return -1
