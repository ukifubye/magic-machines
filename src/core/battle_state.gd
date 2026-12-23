extends RefCounted
class_name BattleState
## 对局状态：纯数据、确定性、可序列化重建。
##
## 这是「无状态同步」的核心——整场对局由「初始状态 + 动作序列」唯一确定，
## 双方各自推演。因此本类不依赖任何节点/场景，所有坐标用整数 axial。
## 随机数只走这里注入的 rng（对局种子），规则层禁止自建随机源。

const HexGrid = preload("res://src/core/hex_grid.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const UnitData = preload("res://src/core/unit_data.gd")

enum Phase { PREPARE, ACTION, CHARGE, SETTLE }

const MAX_ACTION_POINTS := 3
const MAX_CHARGES := 3

## 快照格式版本。字段有增删改时 +1，from_dict 据此拒绝旧格式。
const SERIALIZE_VERSION := 4  # v4：pending_block 从单字典改为多法师队列（贯穿攻击可命中多个法师各抵消）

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
## 投降方下标；-1 = 无投降（对局因主将阵亡结束）。投降时记录，结算画面据此显示「对方已投降」。
var surrendered: int = -1
## 魔力法球「被攻击后抵消」的待响应队列：[{unit_id: int, damage: int}, ...]；空 = 无待响应。
## 队列头 = 当前待响应的法师（贯穿攻击命中多个法师时，逐个排队抵消）。
## 非空时动作层只接受队列头法师的 block / skip_block 动作（强制响应，保证无状态同步确定性）。
var pending_block: Array = []
## 已阵亡单位的 {owner, unit_id} 记录（不屈龙魂「进入不屈时补吸收」用；主将不记）
var fallen_units: Array = []
## 待响应的魔力激荡：{attacker_id, target_id}（法师攻击命中后，等攻击方选 surge 追加伤害）
var pending_surge: Dictionary = {}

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
	for p in players.size():
		if owner < 0 or p == owner:
			players[p]["shared_paid"] = []
	for inst in units.values():
		# 不屈额度「每回合」重置：每个玩家回合开始，所有单位的受伤额度都清零，
		# 自己回合受的伤不该带进对手回合（否则会吃掉对手回合的 1 点减伤上限）。
		# 守护光环的 damage_reduced_this_turn 仍按「轮」重置（护的是己方单位、常在对手回合受伤，见下方 owner 过滤）。
		inst.damage_taken_this_turn = 0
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


## 共享行动点：该玩家本回合是否已为「组 + 动作类型」付过 1 AP（kind = "move" / "attack"）。
## 付过之后，同组其他单位做同类动作不再消耗行动点（群狼共舞 / 联合作战 / 幻象分身）。
func shared_paid(owner: int, group: String, kind: String) -> bool:
	if group == "" or owner < 0 or owner >= players.size() or not UnitData.share_allows(group, kind):
		return false
	return (players[owner].get("shared_paid", []) as Array).has(group + ":" + kind)


func mark_shared_paid(owner: int, group: String, kind: String) -> void:
	if group == "" or owner < 0 or owner >= players.size() or not UnitData.share_allows(group, kind):
		return
	var arr: Array = players[owner].get("shared_paid", [])
	var key := group + ":" + kind
	if not arr.has(key):
		arr.append(key)
	players[owner]["shared_paid"] = arr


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


## 给单位加○（封顶 MAX_CHARGES）。狼灵「群狼共舞」：获得的○汇集到己方德鲁伊。
func gain_charge(inst: UnitInstance, amount: int) -> void:
	if amount <= 0 or inst == null:
		return
	var target: UnitInstance = inst
	if inst.has_trait(UnitData.TRAIT_PACK_FLOW):
		for u in units.values():
			if u.owner == inst.owner and u.unit_id == "druid" and u.is_alive():
				target = u
				break
	target.charges = mini(target.charges + amount, MAX_CHARGES)


# ---------------------------------------------------------------- 原子回滚

## 为「多步技能要么全成要么全不成」留的检查点。
## 只记录规则会动到的东西：单位（含已被移除的）、rng、id 计数、玩家表、胜负。
func checkpoint() -> Dictionary:
	var saved := {}
	for id in units:
		var inst: UnitInstance = units[id]
		saved[id] = [inst, UnitInstance.from_dict(inst.to_dict())]
	return {"units": saved, "rng": rng.state, "next_id": _next_id,
		"players": players.duplicate(true), "game_over": game_over, "winner": winner, "surrendered": surrendered,
		"pending_block": pending_block.duplicate(true), "fallen_units": fallen_units.duplicate(true), "pending_surge": pending_surge.duplicate(true)}


## 回到检查点。**原位**恢复：外部持有的单位引用仍然有效。
func rollback(cp: Dictionary) -> void:
	units.clear()
	occupancy.clear()
	var ids: Array = (cp["units"] as Dictionary).keys()
	ids.sort()   # 按 id 升序重建，保持与快照一致的遍历顺序
	for id in ids:
		var pair: Array = cp["units"][id]
		var inst: UnitInstance = pair[0]
		inst.copy_state_from(pair[1])
		units[id] = inst
		occupancy[inst.position] = id
	rng.state = cp["rng"]
	_next_id = cp["next_id"]
	players = (cp["players"] as Array).duplicate(true)
	game_over = cp["game_over"]
	winner = cp["winner"]
	surrendered = _as_int(cp.get("surrendered"), -1)
	pending_block = (cp.get("pending_block", []) as Array).duplicate(true)
	fallen_units = (cp.get("fallen_units", []) as Array).duplicate(true)
	pending_surge = (cp.get("pending_surge", {}) as Dictionary).duplicate(true)


# ---------------------------------------------------------------- 序列化

## 对局完整快照。契约见 docs/action-layer.md §九。
##
## 三个必须守住的点（踩过的坑写在 docs/handoff.md §三）：
##   1. rng 存 **state** 而不是 seed —— 中途快照要能接着原来的骰序继续推；
##   2. `_next_id` 必须存 —— 否则恢复后生产的单位会覆盖既有 id；
##   3. units 按 id 升序插入 —— Dictionary 保持插入序，顺序变了会让
##      「取第一个匹配」的规则（如光环）选到不同对象。
##
## occupancy 不单独存：它完全由 units 的坐标派生，重建时顺带校验一致性。
func to_dict() -> Dictionary:
	var ids: Array = units.keys()
	ids.sort()
	var unit_list: Array = []
	for id in ids:
		unit_list.append(units[id].to_dict())
	return {
		"version": SERIALIZE_VERSION,
		"rng_state": str(rng.state),
		"players": players.duplicate(true),
		"units": unit_list,
		"current_player": current_player,
		"phase": phase,
		"turn_number": turn_number,
		"next_seq": next_seq,
		"game_over": game_over,
		"winner": winner,
		"surrendered": surrendered,
		"pending_block": pending_block.duplicate(true),
		"fallen_units": fallen_units.duplicate(true),
		"pending_surge": pending_surge.duplicate(true),
		"next_id": _next_id,
	}


## 从快照重建。不抛错：非法输入返回 null。
## 调用方可用 validate_dict() 先拿到具体的错误原因。
static func from_dict(d: Dictionary) -> BattleState:
	if validate_dict(d) != "":
		return null
	var st = load("res://src/core/battle_state.gd").new(0)
	# rng.state 是 64 位无符号整数，JSON 的 number 存不下，线上用字符串传递。
	var rs = d.get("rng_state", 0)
	if typeof(rs) == TYPE_STRING:
		st.rng.state = int(rs)
	elif typeof(rs) == TYPE_INT:
		st.rng.state = rs
	elif typeof(rs) == TYPE_FLOAT:
		st.rng.state = int(rs)
	else:
		st.rng.state = 0
	st.players = (d.get("players", []) as Array).duplicate(true)
	for p in st.players.size():
		st.players[p]["action_points"] = _as_int(st.players[p].get("action_points"), 0)
		st.players[p]["boss_id"] = _as_int(st.players[p].get("boss_id"), -1)
	var list: Array = d.get("units", [])
	list.sort_custom(func(a, b): return _as_int(a.get("id"), 0) < _as_int(b.get("id"), 0))
	for item in list:
		var inst: UnitInstance = UnitInstance.from_dict(item)
		if inst == null:
			continue
		st.units[inst.id] = inst
		st.occupancy[inst.position] = inst.id
	st.current_player = _as_int(d.get("current_player"), 0)
	st.phase = _as_int(d.get("phase"), Phase.PREPARE)
	st.turn_number = _as_int(d.get("turn_number"), 0)
	st.next_seq = _as_int(d.get("next_seq"), 1)
	st.game_over = bool(d.get("game_over", false))
	st.winner = _as_int(d.get("winner"), -1)
	st.surrendered = _as_int(d.get("surrendered"), -1)
	var pb = d.get("pending_block", [])
	if typeof(pb) == TYPE_ARRAY:
		st.pending_block = pb.duplicate(true)
	elif typeof(pb) == TYPE_DICTIONARY and not pb.is_empty():
		st.pending_block = [pb.duplicate(true)]   # 兼容 v3 单字典格式
	else:
		st.pending_block = []
	var fu = d.get("fallen_units", [])
	st.fallen_units = fu.duplicate(true) if typeof(fu) == TYPE_ARRAY else []
	var psu = d.get("pending_surge", {})
	st.pending_surge = psu.duplicate(true) if typeof(psu) == TYPE_DICTIONARY else {}
	st._next_id = _as_int(d.get("next_id"), _max_unit_id(st.units) + 1)
	return st


## 结构校验。返回空串表示合法，否则返回可显示的失败原因。
## 校验只做「类型与必需字段」，不校验规则合法性（那是动作层的事）。
## 但「快照能不能安全重建」必须在这里挡：重复 id、同格两个单位都会让
## occupancy 静默损坏，后面的规则判定全部错位。
static func validate_dict(d) -> String:
	if typeof(d) != TYPE_DICTIONARY:
		return "快照不是字典"
	var dict: Dictionary = d
	var ver = dict.get("version", -1)
	if typeof(ver) != TYPE_INT and typeof(ver) != TYPE_FLOAT:
		return "缺少 version"
	if int(ver) > SERIALIZE_VERSION or int(ver) < 1:
		return "快照版本不支持：%s（当前 %d）" % [str(ver), SERIALIZE_VERSION]
	if typeof(dict.get("players")) != TYPE_ARRAY:
		return "缺少 players 数组"
	var ps: Array = dict["players"]
	if ps.is_empty():
		return "players 为空"
	for i in ps.size():
		if typeof(ps[i]) != TYPE_DICTIONARY:
			return "players[%d] 不是字典" % i
		if typeof(ps[i].get("race")) != TYPE_STRING:
			return "players[%d] 缺少 race" % i
	if typeof(dict.get("units")) != TYPE_ARRAY:
		return "缺少 units 数组"
	var seen_ids := {}
	var seen_pos := {}
	for item in dict["units"]:
		if typeof(item) != TYPE_DICTIONARY:
			return "units 里出现了非字典项"
		var inst: UnitInstance = UnitInstance.from_dict(item)
		if inst == null:
			return "单位数据非法（id=%s）" % str(item.get("id"))
		if seen_ids.has(inst.id):
			return "单位 id 重复：%d" % inst.id
		seen_ids[inst.id] = true
		if seen_pos.has(inst.position):
			return "两个单位落在同一格 (%d, %d)" % [inst.position.x, inst.position.y]
		seen_pos[inst.position] = inst.id
	return ""


func to_json() -> String:
	return JSON.stringify(to_dict())


static func from_json(text: String) -> BattleState:
	# 用 JSON 实例而不是 JSON.parse_string：后者解析失败会往 stderr 打引擎错误，
	# 而坏快照是预期内的输入（网络、旧存档），不该污染日志。
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return null
	if typeof(parser.data) != TYPE_DICTIONARY:
		return null
	return from_dict(parser.data)


static func _max_unit_id(u: Dictionary) -> int:
	var m := 0
	for id in u:
		if int(id) > m:
			m = int(id)
	return m


static func _as_int(v, fallback: int) -> int:
	if typeof(v) == TYPE_INT:
		return v
	if typeof(v) == TYPE_FLOAT:
		return int(v)
	return fallback
