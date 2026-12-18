extends RefCounted
class_name UnitInstance
## 棋盘上一个单位的「运行实例」——区别于 unit_data.gd 的静态卡牌数据。
##
## 同一张卡可以在场上出现多个实例（如 3 只自爆迅龙、3 只狼灵），
## 所以用实例 id 区分；卡牌静态数值一律从 UnitData 读取，这里只存运行时状态。

const UnitData = preload("res://src/core/unit_data.gd")

# 状态标记名（统一枚举，供 turn_manager / 规则层使用）
const STATUS_BLEED := "bleed"          # 流血：每回合准备阶段 ❤-1，生命回复消除
const STATUS_POISON := "poison"        # 中毒：移速-1 + 受伤时伤害+1，生命回复消除
const STATUS_STUN := "stun"            # 晕眩/震慑/失能：无法行动（同名）
const STATUS_ROOT := "root"            # 禁足：无法移动
const STATUS_SLOW := "slow"            # 移速-1（可叠加，栈式）
const STATUS_INVISIBLE := "invisible"  # 隐匿：不可被选中为目标、不阻挡视线
const STATUS_INCENDIARY := "incendiary"  # 燃烧弹：本回合攻击命中→目标+相邻敌方额外+1火伤
const STATUS_FROST := "frost"            # 冰冻弹：本回合攻击命中→目标+相邻敌方禁足1回合
const STATUS_ATK_UP := "atk_up"          # 攻击力 +1
const STATUS_ATK_DOWN := "atk_down"      # 攻击力 -1
const STATUS_MOVE_UP := "move_up"        # 移速 +1
const STATUS_MOVE_DOWN := "move_down"    # 移速 -1
const STATUS_RANGE_UP := "range_up"      # 远程攻击距离 +1
const STATUS_RANGE_DOWN := "range_down"  # 远程攻击距离 -1
const STATUS_GUARD := "guard"            # 每次受伤 -1
const STATUS_BEAST := "beast"            # 荒野形态：熊（移速3 攻击4，○可挡伤）
const STATUS_UNYIELDING := "unyielding"  # 不屈：每回合最多受 1 点伤害
const STATUS_ILLUSION := "illusion"      # 幻象分身（借用精灵王子卡面数据，❤1）

# 「持续到己方下回合开始前」的状态：在「自己回合开始」递减（而非回合结束），
# 用于「下回合开始前」语义（玄武力场 guard / 鼓舞之歌强化）。
const TURN_START_DECAY := [STATUS_GUARD, STATUS_MOVE_UP, STATUS_ATK_UP, STATUS_RANGE_UP]

var id: int                 # 实例唯一 id
var unit_id: String         # UnitData.UNITS 的 key
var owner: int              # 所属玩家下标（0/1/...）
var position: Vector2i      # axial 坐标
var hp: int                 # 当前生命
var charges: int            # 充能○，0..3
var statuses: Dictionary    # 状态名 -> 剩余回合数（>0=持续N回合；-1=直到被消除）
var has_moved: bool         # 本回合是否已移动
var has_attacked: bool      # 本回合是否已攻击
var has_used_skill: bool    # 本回合是否已发动 ★技能
var damaged_this_round: bool  # 本回合是否受过伤（蓄能用）
var damage_reduced_this_turn: bool  # 本回合守护光环是否已减伤（首伤-1）
var surge: int = 0           # 魔力激荡：下次攻击额外伤害
var attacks_this_turn: int = 0   # 本回合已宣告攻击次数（火力覆盖允许 2 次）
var attacked_targets: Array = [] # 本回合攻击过的目标 id（狂暴嗜血判定）
var straight_move_dist: int = 0  # 本回合直线移动的格数（势不可挡）
var straight_move_dir: Vector2i = Vector2i.ZERO  # 直线移动方向
var damage_taken_this_turn: int = 0  # 本回合已受到的伤害（不屈上限 1）
## 待结算的 ○：守护光环「当回合结束时获得」，由 TurnManager 在充能阶段兑现
var pending_charges: int = 0
## 不屈龙魂：吸收的己方阵亡生命单位（存 unit_id，trait/技能在读取时展开）
var absorbed_units: Array = []
## 幻象分身标记：借用 elf_prince 的卡面数据，❤1、随本体阵亡
var is_illusion: bool = false


func _init(p_id: int, p_unit_id: String, p_owner: int, p_position: Vector2i) -> void:
	id = p_id
	unit_id = p_unit_id
	owner = p_owner
	position = p_position
	hp = UnitData.get_unit(unit_id).get("hp", 0)
	charges = UnitData.get_unit(unit_id).get("start_charges", 0)
	statuses = {}
	has_moved = false
	has_attacked = false
	has_used_skill = false
	damaged_this_round = false
	damage_reduced_this_turn = false
	surge = 0
	attacks_this_turn = 0
	attacked_targets = []
	straight_move_dist = 0
	straight_move_dir = Vector2i.ZERO
	damage_taken_this_turn = 0
	pending_charges = 0
	absorbed_units = []
	is_illusion = false


## 把另一个实例的全部运行时状态原位拷进来（id / unit_id 不变）。
## 原子回滚用：外部持有的实例引用（UI、测试）在回滚后必须仍然有效。
func copy_state_from(o: UnitInstance) -> void:
	owner = o.owner
	position = o.position
	hp = o.hp
	charges = o.charges
	statuses = o.statuses.duplicate()
	has_moved = o.has_moved
	has_attacked = o.has_attacked
	has_used_skill = o.has_used_skill
	damaged_this_round = o.damaged_this_round
	damage_reduced_this_turn = o.damage_reduced_this_turn
	surge = o.surge
	attacks_this_turn = o.attacks_this_turn
	attacked_targets = o.attacked_targets.duplicate()
	straight_move_dist = o.straight_move_dist
	straight_move_dir = o.straight_move_dir
	damage_taken_this_turn = o.damage_taken_this_turn
	pending_charges = o.pending_charges
	absorbed_units = o.absorbed_units.duplicate()
	is_illusion = o.is_illusion


func is_alive() -> bool:
	return hp > 0


func is_building() -> bool:
	return UnitData.is_building(unit_id)


func is_living() -> bool:
	return UnitData.is_living(unit_id)


func is_boss() -> bool:
	return UnitData.get_unit(unit_id).get("is_boss", false)


func base_move() -> int:
	return UnitData.get_unit(unit_id).get("move", 0)


func base_attack() -> int:
	return UnitData.get_unit(unit_id).get("attack", 0)


func color() -> int:
	return UnitData.get_unit(unit_id).get("color", 0)


func race() -> String:
	return UnitData.get_unit(unit_id).get("race", "")


func has_status(name: String) -> bool:
	return statuses.has(name)


## 是否拥有某个 △特性：卡面自带 + 不屈龙魂吸收来的。
func has_trait(trait_id: String) -> bool:
	if UnitData.has_trait(unit_id, trait_id):
		return true
	for uid in absorbed_units:
		if UnitData.has_trait(uid, trait_id):
			return true
	return false


func add_status(name: String, duration: int) -> void:
	statuses[name] = duration


## 叠加式状态（移速-1 等「可叠加」效果）：层数累加。
## 时长递减在 TurnManager 里对正数 duration 逐回合 -1，因此层数天然「每回合掉一层」。
func stack_status(name: String, amount: int) -> void:
	statuses[name] = int(statuses.get(name, 0)) + amount


func remove_status(name: String) -> void:
	statuses.erase(name)


## 初始生命值（生命回复的上限）。
func max_hp() -> int:
	if is_illusion:
		return 1    # 幻象分身卡面「❤1」：治疗不能把它奶过 1 点
	return UnitData.get_unit(unit_id).get("hp", 0)


## 生命回复，不超过初始值。
## 流血与中毒都可以被生命回复消除（docs/rules.md 第 2、3 条）。
func heal(amount: int) -> void:
	if amount <= 0:
		return
	hp = mini(hp + amount, max_hp())
	remove_status(STATUS_BLEED)
	remove_status(STATUS_POISON)


## 当前有效移速 = 基础移速 - 中毒(1) - 移速down(1) + 移速up(1)。
## 光环（加速领域）在 Stats.effective_move 里叠加。
func effective_move() -> int:
	var m := base_move()
	if has_status(STATUS_POISON):
		m -= 1
	m -= int(statuses.get(STATUS_MOVE_DOWN, 0))   # 移速-1 可叠加（层数，rules.md #13）
	if has_status(STATUS_MOVE_UP):
		m += 1
	return maxi(m, 0)


# ---------------------------------------------------------------- 序列化

## 单位实例的完整运行时状态。坐标一律存成 [q, r] 数组——
## Vector2i 过不了 JSON，而这份字典要直接进快照与网络。
##
## 只存「运行时状态」：卡面数值（攻击/移速/生命上限）从 UnitData 重新读，
## 存进快照只会制造两份真相。
func to_dict() -> Dictionary:
	return {
		"id": id,
		"unit_id": unit_id,
		"owner": owner,
		"pos": [position.x, position.y],
		"hp": hp,
		"charges": charges,
		"statuses": statuses.duplicate(),
		"has_moved": has_moved,
		"has_attacked": has_attacked,
		"has_used_skill": has_used_skill,
		"damaged_this_round": damaged_this_round,
		"damage_reduced_this_turn": damage_reduced_this_turn,
		"surge": surge,
		"attacks_this_turn": attacks_this_turn,
		"attacked_targets": attacked_targets.duplicate(),
		"straight_move_dist": straight_move_dist,
		"straight_move_dir": [straight_move_dir.x, straight_move_dir.y],
		"damage_taken_this_turn": damage_taken_this_turn,
		"pending_charges": pending_charges,
		"absorbed_units": absorbed_units.duplicate(),
		"is_illusion": is_illusion,
	}


## 从快照还原。输入非法返回 null，绝不抛脚本错误——
## 快照可能来自网络，也可能是被改过的存档。
static func from_dict(d: Dictionary) -> UnitInstance:
	if typeof(d.get("unit_id")) != TYPE_STRING:
		return null
	var uid: String = d["unit_id"]
	if UnitData.get_unit(uid).is_empty():
		return null
	if not (d.get("pos") is Array) or (d["pos"] as Array).size() != 2:
		return null
	var p: Array = d["pos"]
	if not _is_num(p[0]) or not _is_num(p[1]):
		return null
	var inst := UnitInstance.new(_as_int(d.get("id"), 0), uid,
		_as_int(d.get("owner"), 0), Vector2i(_as_int(p[0], 0), _as_int(p[1], 0)))
	inst.hp = _as_int(d.get("hp"), inst.hp)
	inst.charges = _as_int(d.get("charges"), inst.charges)
	inst.statuses = _int_dict(d.get("statuses"))
	inst.has_moved = bool(d.get("has_moved", false))
	inst.has_attacked = bool(d.get("has_attacked", false))
	inst.has_used_skill = bool(d.get("has_used_skill", false))
	inst.damaged_this_round = bool(d.get("damaged_this_round", false))
	inst.damage_reduced_this_turn = bool(d.get("damage_reduced_this_turn", false))
	inst.surge = _as_int(d.get("surge"), 0)
	inst.attacks_this_turn = _as_int(d.get("attacks_this_turn"), 0)
	inst.attacked_targets = _int_array(d.get("attacked_targets"))
	inst.straight_move_dist = _as_int(d.get("straight_move_dist"), 0)
	var sd = d.get("straight_move_dir")
	if sd is Array and (sd as Array).size() == 2:
		inst.straight_move_dir = Vector2i(_as_int(sd[0], 0), _as_int(sd[1], 0))
	inst.damage_taken_this_turn = _as_int(d.get("damage_taken_this_turn"), 0)
	inst.pending_charges = _as_int(d.get("pending_charges"), 0)
	inst.absorbed_units = _str_array(d.get("absorbed_units"))
	inst.is_illusion = bool(d.get("is_illusion", false))
	return inst


static func _is_num(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


## JSON 解析出来的数字可能是 float，统一收敛成 int（坐标与计数都必须是整数）。
static func _as_int(v, fallback: int) -> int:
	if typeof(v) == TYPE_INT:
		return v
	if typeof(v) == TYPE_FLOAT:
		return int(v)
	return fallback


static func _int_dict(v) -> Dictionary:
	var out := {}
	if typeof(v) != TYPE_DICTIONARY:
		return out
	for k in v:
		out[str(k)] = _as_int(v[k], 0)
	return out


static func _int_array(v) -> Array:
	var out: Array = []
	if typeof(v) != TYPE_ARRAY:
		return out
	for item in v:
		out.append(_as_int(item, 0))
	return out


static func _str_array(v) -> Array:
	var out: Array = []
	if typeof(v) != TYPE_ARRAY:
		return out
	for item in v:
		out.append(str(item))
	return out
