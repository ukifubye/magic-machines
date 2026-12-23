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
const Rules = preload("res://src/core/rules.gd")
const Stats = preload("res://src/core/stats.gd")

# 技能元数据：id -> {unit, name, kind(active/passive), ap_cost, charge_cost}
const SKILLS := {
	"portal_swap": {"unit": "space_portal", "name": "空间跃迁", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"portal_link": {"unit": "space_portal", "name": "能量链接", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"raptor_explode": {"unit": "self_destruct_raptor", "name": "自爆", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"treant_sap": {"unit": "golden_treant", "name": "叶木降林", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"treant_quake": {"unit": "golden_treant", "name": "震地波", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"wyrm_repair": {"unit": "scavenger_wyrm", "name": "修修补补", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"paladin_heal": {"unit": "dark_elf_paladin", "name": "圣光疗愈", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"trex_bite": {"unit": "vibranium_t_rex", "name": "撕咬", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"trex_trample": {"unit": "vibranium_t_rex", "name": "践踏", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"gatling_incendiary": {"unit": "gatling_thunder_dragon", "name": "燃烧弹", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"gatling_frost": {"unit": "gatling_thunder_dragon", "name": "冰冻弹", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"lord_roar": {"unit": "mechanical_dragon_lord", "name": "巨龙咆哮", "kind": "active", "ap_cost": 1, "charge_cost": 2},
	"pterosaur_double": {"unit": "wind_pterosaur", "name": "双管齐下", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"factory_produce": {"unit": "heat_factory", "name": "生产", "kind": "active", "ap_cost": 1, "charge_cost": 0},
	"druid_summon": {"unit": "druid", "name": "野兽召唤", "kind": "active", "ap_cost": 1, "charge_cost": 0, "min_charge": 1},
	"treant_grow": {"unit": "golden_treant", "name": "野蛮生长", "kind": "active", "ap_cost": 1, "charge_cost": 0, "min_charge": 1},
	"sword_guard": {"unit": "sword_armor_dragon", "name": "玄武力场", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"queen_guard_song": {"unit": "elf_queen", "name": "守御之歌", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"queen_inspire_song": {"unit": "elf_queen", "name": "鼓舞之歌", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"ranger_invisible": {"unit": "wood_elf_ranger", "name": "隐匿", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"druid_beast": {"unit": "druid", "name": "荒野形态", "kind": "active", "ap_cost": 1, "charge_cost": 1},
	"prince_mirror": {"unit": "elf_prince", "name": "幻象分身", "kind": "active", "ap_cost": 1, "charge_cost": 2},
	"lord_laser": {"unit": "mechanical_dragon_lord", "name": "引导激光", "kind": "active", "ap_cost": 1, "charge_cost": 0},
}

# 单位 -> 其技能列表
const UNIT_SKILLS := {
	"space_portal": ["portal_swap", "portal_link"],
	"self_destruct_raptor": ["raptor_explode"],
	"golden_treant": ["treant_sap", "treant_quake", "treant_grow"],
	"scavenger_wyrm": ["wyrm_repair"],
	"dark_elf_paladin": ["paladin_heal"],
	"vibranium_t_rex": ["trex_bite", "trex_trample"],
	"gatling_thunder_dragon": ["gatling_incendiary", "gatling_frost"],
	"mechanical_dragon_lord": ["lord_roar", "lord_laser"],
	"wind_pterosaur": ["pterosaur_double"],
	"heat_factory": ["factory_produce"],
	"druid": ["druid_summon", "druid_beast"],
	"sword_armor_dragon": ["sword_guard"],
	"elf_queen": ["queen_guard_song", "queen_inspire_song"],
	"elf_prince": ["prince_mirror"],
	"wood_elf_ranger": ["ranger_invisible"],
}


static func skills_of(unit_id: String) -> Array:
	return UNIT_SKILLS.get(unit_id, [])


## 该实例可用的技能：本卡自带 + 不屈龙魂吸收来的阵亡单位技能。
static func instance_skills(unit: UnitInstance) -> Array:
	var out: Array = skills_of(unit.unit_id).duplicate()
	for uid in unit.absorbed_units:
		for sid in skills_of(uid):
			if not out.has(sid):
				out.append(sid)
	return out


static func skill_meta(skill_id: String) -> Dictionary:
	return SKILLS.get(skill_id, {})


## 前置检查：技能存在且属于该实例、未晕眩、本回合未用过技能、充能足够。
static func can_use(unit: UnitInstance, skill_id: String) -> bool:
	var meta: Dictionary = SKILLS.get(skill_id, {})
	if meta.is_empty():
		return false
	if not instance_skills(unit).has(skill_id):
		return false
	if unit.has_status(UnitInstance.STATUS_STUN):
		return false  # 晕眩/震慑/失能：无法行动
	if unit.has_used_skill:
		return false
	if unit.charges < meta.get("charge_cost", 0):
		return false
	# 可变充能（消耗 X 个○、charge_cost 记 0 的）技能：至少要 1 个○才能发动，否则灰显
	if unit.charges < meta.get("min_charge", 0):
		return false
	return true


## 应用效果；只有效果真的生效才计费。
## 目标非法、条件不满足时既不能扣充能，也不能占用本回合的 ★技能名额——
## 否则「选错目标」会变成不可逆的代价，而且要发给对手的动作序列里会出现
## 只有一方认账的状态差异。
static func use_skill(unit: UnitInstance, skill_id: String, state: BattleState, args: Dictionary) -> Dictionary:
	if not can_use(unit, skill_id):
		return {"ok": false, "error": "不能使用该技能"}
	var meta: Dictionary = SKILLS[skill_id]
	var cost: int = meta.get("charge_cost", 0)
	# 先付费再结算：○ 上限是 3，付 1 再 +1 必须回到 3，而不是卡在上限再被扣成 2。
	unit.charges -= cost
	var result: Dictionary = _apply(unit, skill_id, state, args)
	if result.get("ok", false):
		unit.has_used_skill = true
	elif cost > 0:
		# 效果未生效则全额退还。各技能分支约定在改动状态前完成校验，
		# 因此失败时 charges 未被效果动过，退还是精确的。
		unit.charges = mini(unit.charges + cost, BattleState.MAX_CHARGES)
	return result


## 各技能的效果实现。约定：每个分支必须先完成全部校验、再改动状态，
## 校验失败时直接返回 {"ok": false} 且不留副作用。
static func _apply(unit: UnitInstance, skill_id: String, state: BattleState, args: Dictionary) -> Dictionary:
	match skill_id:
		"portal_swap": return _portal_swap(unit, state, args)
		"portal_link": return _portal_link(unit, state, args)
		"raptor_explode": return _raptor_explode(unit, state, args)
		"treant_sap": return _treant_sap(unit, state, args)
		"treant_quake": return _treant_quake(unit, state, args)
		"wyrm_repair": return _wyrm_repair(unit, state, args)
		"paladin_heal": return _paladin_heal(unit, state, args)
		"trex_bite": return _trex_bite(unit, state, args)
		"trex_trample": return _trex_trample(unit, state, args)
		"gatling_incendiary": return _gatling_incendiary(unit, state, args)
		"gatling_frost": return _gatling_frost(unit, state, args)
		"lord_roar": return _lord_roar(unit, state, args)
		"pterosaur_double": return _pterosaur_double(unit, state, args)
		"factory_produce": return _factory_produce(unit, state, args)
		"druid_summon": return _druid_summon(unit, state, args)
		"treant_grow": return _treant_grow(unit, state, args)
		"sword_guard": return _sword_guard(unit, state, args)
		"queen_guard_song": return _queen_guard_song(unit, state, args)
		"queen_inspire_song": return _queen_inspire_song(unit, state, args)
		"ranger_invisible": return _ranger_invisible(unit, state, args)
		"druid_beast": return _druid_beast(unit, state, args)
		"prince_mirror": return _prince_mirror(unit, state, args)
		"lord_laser": return _lord_laser(unit, state, args)
	return {"ok": false, "error": "技能未实现"}


# ---------------------------------------------------------------- 效果

## 空间跃迁：与任意友方单位互换位置，目标友方 +1○。
static func _portal_swap(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var target: UnitInstance = args.get("target")
	if target == null or target.owner != unit.owner or target.id == unit.id:
		return {"ok": false, "error": "目标无效"}
	state.swap_positions(unit.id, target.id)
	state.gain_charge(target, 1)
	return {"ok": true}


## 能量链接：3 格内，从一个己方单位拿 amount 个○放到另一个己方单位。
static func _portal_link(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var from: UnitInstance = args.get("from")
	var to: UnitInstance = args.get("to")
	var amount: int = _int_arg(args, "amount", 0)
	if from == null or to == null or amount <= 0:
		return {"ok": false, "error": "参数无效"}
	if from.owner != unit.owner or to.owner != unit.owner:
		return {"ok": false, "error": "目标必须是己方"}
	if from.id == to.id:
		return {"ok": false, "error": "来源与目标必须是不同的单位"}
	if HexGrid.distance(unit.position, from.position) > 3 or HexGrid.distance(unit.position, to.position) > 3:
		return {"ok": false, "error": "目标须在 3 格内"}
	var moved := mini(amount, from.charges)
	if moved <= 0:
		return {"ok": false, "error": "来源没有可转移的○"}   # 无效果不计费（rules.md #19）
	from.charges -= moved
	state.gain_charge(to, moved)
	# 荒野形态：○ 全部耗尽自动解除（不只在受伤时）
	if from.has_status(UnitInstance.STATUS_BEAST) and from.charges <= 0:
		from.remove_status(UnitInstance.STATUS_BEAST)
	return {"ok": true, "moved": moved}


## 自爆：主动引爆，消灭自身（引燃：相邻敌我各受 1 伤害）。
static func _raptor_explode(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	Rules.on_unit_death(state, unit.id, unit.owner)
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
	var has_neighbour := false
	for nb0 in HexGrid.neighbours(unit.position):
		if state.get_unit_at(nb0) != null:
			has_neighbour = true
			break
	if not has_neighbour:
		return {"ok": false, "error": "相邻没有单位"}   # 无效果不计费（rules.md #19）
	var affected := 0
	var damages: Array = []
	for nb in HexGrid.neighbours(unit.position):
		var t: UnitInstance = state.get_unit_at(nb)
		if t == null:
			continue
		var dmg: Dictionary = Rules.deal_damage_ex(state, t, 1, unit.owner)
		damages.append({"target": t.id, "amount": 1, "actual": dmg["actual"], "reduced": dmg["reduced"], "aura": dmg["aura"]})
		if t.is_alive():
			_knockback(unit, t, state)
			# 友军与施放者同 owner，会在本回合结束多结算一次 → duration +1 补偿
			var stun_dur := 2 if t.owner == unit.owner else 1
			t.add_status(UnitInstance.STATUS_STUN, stun_dur)
		if t.owner != unit.owner:
			affected += 1
	_add_charge(unit, affected)
	return {"ok": true, "affected": affected, "damages": damages}


## 生命回复会不会产生效果。满血且没有流血/中毒时是空转——
## 生命回复同时承担清除流血、中毒的职责（rules.md #2/#3），
## 所以满血但中毒时治疗仍然有意义，不能按「血量已满」一刀切拒绝。
static func _heal_has_effect(target: UnitInstance) -> bool:
	return target.hp < target.max_hp() \
		or target.has_status(UnitInstance.STATUS_BLEED) \
		or target.has_status(UnitInstance.STATUS_POISON)


## 修修补补：相邻一个己方单位回血 +1。
static func _wyrm_repair(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var target: UnitInstance = args.get("target")
	if target == null or target.owner != unit.owner:
		return {"ok": false, "error": "目标无效"}
	if HexGrid.distance(unit.position, target.position) != 1:
		return {"ok": false, "error": "目标须相邻"}
	if not _heal_has_effect(target):
		return {"ok": false, "error": "目标生命已满且没有可清除的状态"}  # 无效果不计费（rules.md #19）
	target.heal(1)
	return {"ok": true}


## 圣光疗愈：视线内 2 格内一个友方单位回血 +1。
## 「友方单位」包含自身（规则书概念索引），自身距离 0、无需视线。
static func _paladin_heal(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var target: UnitInstance = args.get("target")
	if target == null or target.owner != unit.owner:
		return {"ok": false, "error": "目标无效"}
	if target.hp >= target.max_hp() and not _heal_has_effect(target):
		return {"ok": false, "error": "目标生命已满且没有可清除的状态"}
	if target.id != unit.id:
		var d: int = HexGrid.distance(unit.position, target.position)
		if d < 1 or d > 2:
			return {"ok": false, "error": "目标须在 2 格内"}
		if not HexGrid.has_line_of_sight(unit.position, target.position, state.occupancy):
			return {"ok": false, "error": "目标不在视线内"}
	target.heal(1)
	return {"ok": true}


## 撕咬：攻击相邻敌方，命中则目标流血。
static func _trex_bite(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var target: UnitInstance = args.get("target")
	if target == null or target.owner == unit.owner:
		return {"ok": false, "error": "目标无效"}
	if HexGrid.distance(unit.position, target.position) != 1:
		return {"ok": false, "error": "目标须相邻"}
	if target.has_status(UnitInstance.STATUS_INVISIBLE):
		return {"ok": false, "error": "目标无效"}    # 隐匿：不可被敌方选中
	var res: Dictionary = Rules.resolve_attack(unit, target, state)
	if res["hits"] > 0 and target.is_alive() and not target.is_building():
		target.add_status(UnitInstance.STATUS_BLEED, -1)   # 命中才流血；建筑免疫流血
	# 把攻击结果透传出去，让动作层拼 dice / damaged 事件（表现层要能看到「发动了一次攻击」）
	return {
		"ok": true,
		"hits": res["hits"],
		"attack": {
			"unit": unit.id,
			"target": target.id,
			"dice": res["dice"],
			"hits": res["hits"],
			"actual": res["actual"],
			"reduced": res["reduced"],
			"aura": res["aura"],
			"charges": res["charges"],
		},
	}


## 践踏：直线移动穿过单位，被穿过的单位各受 1 伤害。
static func _trex_trample(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var dest = _vec_arg(args, "dest")
	if dest == null:
		return {"ok": false, "error": "缺少目标格"}
	if not HexGrid.is_in_radius(dest):
		return {"ok": false, "error": "终点在棋盘外"}
	if not HexGrid.same_line(unit.position, dest):
		return {"ok": false, "error": "必须直线移动"}
	var d: int = HexGrid.distance(unit.position, dest)
	if d <= 0 or d > Stats.effective_move(unit, state):
		return {"ok": false, "error": "距离超出移速"}
	if state.has_unit_at(dest):
		return {"ok": false, "error": "终点被占"}
	var damages: Array = []
	for c in HexGrid.cells_between(unit.position, dest):
		var t: UnitInstance = state.get_unit_at(c)
		if t != null:
			var dmg: Dictionary = Rules.deal_damage_ex(state, t, 1, unit.owner)
			damages.append({"target": t.id, "amount": 1, "actual": dmg["actual"], "reduced": dmg["reduced"], "aura": dmg["aura"]})
	# 穿过自爆迅龙时引燃可能把施法者自己炸死（已从 state.units 移除），此时不能再移动
	if unit.is_alive():
		state.move_unit(unit.id, dest)
	return {"ok": true, "damages": damages}


## 燃烧弹：本回合攻击命中目标及相邻敌方额外 +1 火伤（自我增益）。
static func _gatling_incendiary(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	unit.add_status(UnitInstance.STATUS_INCENDIARY, 1)
	return {"ok": true}


## 冰冻弹：本回合攻击命中目标及相邻敌方禁足 1 回合（自我增益）。
static func _gatling_frost(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	unit.add_status(UnitInstance.STATUS_FROST, 1)
	return {"ok": true}


## 巨龙咆哮：消耗2○，锥形（5格）范围内敌方单位震慑1回合。
static func _lord_roar(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var d = _vec_arg(args, "dir")
	if d == null:
		return {"ok": false, "error": "方向无效"}
	var cells: Array = HexGrid.cone(unit.position, d)
	if cells.is_empty():
		return {"ok": false, "error": "方向无效"}
	var victims: Array = []
	for c in cells:
		if not HexGrid.is_in_radius(c):
			continue
		var t: UnitInstance = state.get_unit_at(c)
		if t != null and t.owner != unit.owner:
			victims.append(t)
	if victims.is_empty():
		return {"ok": false, "error": "范围内没有敌人"}   # 无效果不计费（rules.md #19）
	for v in victims:
		v.add_status(UnitInstance.STATUS_STUN, 1)
	return {"ok": true, "hit": victims.size()}


## 双管齐下：同时对两个直线方向贯穿攻击（各掷一次）。
static func _pterosaur_double(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var dir1 = _vec_arg(args, "dir1")
	var dir2 = _vec_arg(args, "dir2")
	if dir1 == null or dir2 == null:
		return {"ok": false, "error": "方向无效"}
	if dir1 == dir2:
		return {"ok": false, "error": "两个方向必须不同"}
	if HexGrid.DIRECTIONS.find(dir1) == -1 or HexGrid.DIRECTIONS.find(dir2) == -1:
		return {"ok": false, "error": "方向无效"}
	# 两条直线上都没有单位 = 空挥：不生效、不计费（rules.md #19）
	if not _line_has_unit(unit, dir1, state) and not _line_has_unit(unit, dir2, state):
		return {"ok": false, "error": "直线上没有目标"}
	var la1: Dictionary = Rules.line_attack(unit, dir1, state)
	var la2: Dictionary = Rules.line_attack(unit, dir2, state)
	return {"ok": true, "line_attacks": [la1, la2]}


## 从 unit 沿 dir 在有效射程内是否有任何单位。
static func _line_has_unit(unit: UnitInstance, dir: Vector2i, state: BattleState) -> bool:
	for dist in range(1, Stats.effective_range(unit, state) + 1):
		var c: Vector2i = unit.position + dir * dist
		if not HexGrid.is_in_radius(c):
			return false
		if state.has_unit_at(c):
			return true
	return false


## 生产：消耗 X○，在相邻空位生产 X 只自爆迅龙（场上总数不超过 3 只）。
static func _factory_produce(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var x: int = _int_arg(args, "amount", 0)
	if x <= 0:
		return {"ok": false, "error": "数量无效"}
	if x > unit.charges:
		return {"ok": false, "error": "充能不足"}
	var cap := 3 - state.count_units("self_destruct_raptor", unit.owner)
	var want := mini(x, cap)
	var positions: Array = _positions_arg(args, "positions")
	var perr := _check_positions(unit, state, positions, want)
	if perr != "":
		return {"ok": false, "error": perr}
	var produced := 0
	if not positions.is_empty():
		for pos in positions:
			if produced >= want:
				break
			state.spawn_unit("self_destruct_raptor", unit.owner, pos)
			produced += 1
	else:
		for pos in state.empty_neighbours(unit.position):
			if produced >= want:
				break
			state.spawn_unit("self_destruct_raptor", unit.owner, pos)
			produced += 1
	if produced == 0:
		return {"ok": false, "error": "已达 3 只上限或没有相邻空位"}  # 无效果不计费
	unit.charges -= produced
	return {"ok": true, "produced": produced}


## 野兽召唤：消耗 X○，在相邻空位召唤 X 只狼灵（场上总数不超过 3 只）。
## 荒野形态下不可召唤（卡面：在非荒野形态下）。
static func _druid_summon(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	if unit.has_status(UnitInstance.STATUS_BEAST):
		return {"ok": false, "error": "荒野形态下不能召唤"}
	var x: int = _int_arg(args, "amount", 0)
	if x <= 0:
		return {"ok": false, "error": "数量无效"}
	if x > unit.charges:
		return {"ok": false, "error": "充能不足"}
	var cap := 3 - state.count_units("wolf_spirit", unit.owner)
	var want := mini(x, cap)
	var positions: Array = _positions_arg(args, "positions")
	var perr := _check_positions(unit, state, positions, want)
	if perr != "":
		return {"ok": false, "error": perr}
	var produced := 0
	if not positions.is_empty():
		for pos in positions:
			if produced >= want:
				break
			state.spawn_unit("wolf_spirit", unit.owner, pos)
			produced += 1
	else:
		for pos in state.empty_neighbours(unit.position):
			if produced >= want:
				break
			state.spawn_unit("wolf_spirit", unit.owner, pos)
			produced += 1
	if produced == 0:
		return {"ok": false, "error": "已达 3 只上限或没有相邻空位"}  # 无效果不计费
	unit.charges -= produced
	return {"ok": true, "produced": produced}


## 野蛮生长：消耗 X○，自身生命回复 ❤+X。
static func _treant_grow(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var x: int = _int_arg(args, "amount", 0)
	if x <= 0:
		return {"ok": false, "error": "数量无效"}
	if x > unit.charges:
		return {"ok": false, "error": "充能不足"}
	if not _heal_has_effect(unit):
		return {"ok": false, "error": "生命已满且没有可清除的状态"}  # 无效果不计费（rules.md #19）
	unit.charges -= x
	unit.heal(x)
	return {"ok": true}


## 玄武力场：1 格内友方单位（含自己）获得 guard（每次受伤-1，持续到下回合）。
static func _sword_guard(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var guarded := 0
	unit.add_status(UnitInstance.STATUS_GUARD, 1)
	guarded += 1
	for nb in HexGrid.neighbours(unit.position):
		var t: UnitInstance = state.get_unit_at(nb)
		if t != null and t.owner == unit.owner:
			t.add_status(UnitInstance.STATUS_GUARD, 1)
			guarded += 1
	return {"ok": true, "guarded": guarded}


## 守御之歌：3 格内敌方单位下回合移速-1、攻击力-1、远程距离-1。
static func _queen_guard_song(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var victims: Array = []
	for c in HexGrid.cells_within(unit.position, 3):
		var t: UnitInstance = state.get_unit_at(c)
		if t != null and t.owner != unit.owner:
			victims.append(t)
	if victims.is_empty():
		return {"ok": false, "error": "范围内没有敌人"}   # 无效果不计费（rules.md #19）
	for v in victims:
		v.stack_status(UnitInstance.STATUS_MOVE_DOWN, 1)
		v.add_status(UnitInstance.STATUS_ATK_DOWN, 1)
		v.add_status(UnitInstance.STATUS_RANGE_DOWN, 1)
	return {"ok": true, "hit": victims.size()}


## 鼓舞之歌：3 格内友方单位移速+1、攻击力+1、远程距离+1（持续到下回合）。
static func _queen_inspire_song(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var hit := 0
	for c in HexGrid.cells_within(unit.position, 3):
		var t: UnitInstance = state.get_unit_at(c)
		if t != null and t.owner == unit.owner:
			t.add_status(UnitInstance.STATUS_MOVE_UP, 1)
			t.add_status(UnitInstance.STATUS_ATK_UP, 1)
			t.add_status(UnitInstance.STATUS_RANGE_UP, 1)
			hit += 1
	return {"ok": true, "hit": hit}


## 隐匿：进入隐匿状态（不可被选中、不挡视线），直到下次攻击。
static func _ranger_invisible(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	unit.add_status(UnitInstance.STATUS_INVISIBLE, -1)
	return {"ok": true}


## 荒野形态：变成熊（移速3 攻击4），立刻获得 2○；○可挡伤，耗尽自动解除。
static func _druid_beast(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	if unit.has_status(UnitInstance.STATUS_BEAST):
		return {"ok": false, "error": "已在荒野形态"}
	unit.add_status(UnitInstance.STATUS_BEAST, -1)
	unit.charges = mini(unit.charges + 2, BattleState.MAX_CHARGES)
	return {"ok": true}


## 幻象分身：消耗 2○，在相邻空位造一个移速/攻击相同、❤1 的幻象（场上最多 1 个）。
## 幻象与本体共享行动点（`UnitData.SHARE_AP` 的 prince 组），本体阵亡随之消散。
static func _prince_mirror(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	if unit.is_illusion:
		return {"ok": false, "error": "幻象不能再分身"}
	for u in state.units.values():
		if u.owner == unit.owner and u.is_illusion:
			return {"ok": false, "error": "场上已有幻象分身"}
	var pos = null
	var positions: Array = _positions_arg(args, "positions")
	if not positions.is_empty():
		pos = positions[0]
		if not HexGrid.is_in_radius(pos) or state.has_unit_at(pos) \
				or HexGrid.distance(unit.position, pos) != 1:
			return {"ok": false, "error": "落点无效（须相邻空位）"}
	else:
		for nb in HexGrid.neighbours(unit.position):
			if HexGrid.is_in_radius(nb) and not state.has_unit_at(nb):
				pos = nb
				break
	if pos == null:
		return {"ok": false, "error": "相邻没有空位"}
	var id: int = state.spawn_unit("elf_prince", unit.owner, pos)
	var ill: UnitInstance = state.units[id]
	ill.is_illusion = true
	ill.hp = 1
	ill.add_status(UnitInstance.STATUS_ILLUSION, -1)
	return {"ok": true, "illusion": id}


## 引导激光：锁定视线内 3 格的一个敌方单位，本回合所有能攻击它的己方单位
## 用这 1 个行动点同时开火，每个攻击独立结算。
## args.target 必须是敌方单位；args.members 可显式指定参战单位，
## 省略时自动取「所有能攻击该目标且本回合还没攻击过」的己方单位。
static func _lord_laser(unit: UnitInstance, state: BattleState, args: Dictionary) -> Dictionary:
	var target: UnitInstance = args.get("target")
	if target == null or target.owner == unit.owner or not target.is_alive():
		return {"ok": false, "error": "目标无效"}
	var d: int = HexGrid.distance(unit.position, target.position)
	if d < 1 or d > 3:
		return {"ok": false, "error": "目标须在 3 格内"}
	if target.has_status(UnitInstance.STATUS_INVISIBLE):
		return {"ok": false, "error": "目标无效"}    # 隐匿：不可被敌方选中
	# 隐匿单位不阻挡视线（与普通攻击同一口径）
	if not HexGrid.has_line_of_sight(unit.position, target.position, Rules._blockers(state)):
		return {"ok": false, "error": "目标不在视线内"}
	var members: Array = []
	var raw = args.get("members")
	if raw != null:
		if typeof(raw) != TYPE_ARRAY:
			return {"ok": false, "error": "参战单位列表无效"}
		var eligible: Array = laser_candidates(unit, target, state)
		var seen := {}
		for m in raw:
			var inst: UnitInstance = m
			if inst == null or inst.owner != unit.owner or not inst.is_alive():
				return {"ok": false, "error": "参战单位无效"}
			if seen.has(inst.id):
				return {"ok": false, "error": "参战单位重复"}   # 否则同一单位能靠重复点名多打一次
			seen[inst.id] = true
			if inst.has_attacked or inst.attacks_this_turn > 0:
				return {"ok": false, "error": "参战单位本回合已攻击过"}
			if not eligible.has(inst):
				return {"ok": false, "error": "参战单位打不到目标"}
			members.append(inst)
	else:
		members = laser_candidates(unit, target, state)
	if members.is_empty():
		return {"ok": false, "error": "没有能攻击该目标的己方单位"}
	# 参战顺序决定骰序，必须按 id 固定，不能依赖字典遍历顺序
	members.sort_custom(func(a, b): return a.id < b.id)
	var shots: Array = []
	var attacks: Array = []
	for m in members:
		if not target.is_alive() or not state.units.has(target.id):
			break
		var r: Dictionary = Rules.resolve_attack(m, target, state)
		Rules.mark_attacked(m, target)   # 参战即消耗该单位本回合的攻击行动
		shots.append({"unit": m.id, "hits": r["hits"], "killed": r["killed"]})
		attacks.append({"unit": m.id, "target": target.id, "dice": r["dice"], "hits": r["hits"], "actual": r["actual"], "reduced": r["reduced"], "aura": r["aura"], "charges": r["charges"]})
	return {"ok": true, "shots": shots, "attacks": attacks}


## 引导激光的候选参战单位：能打到目标、本回合还没攻击过的己方单位，按 id 升序。
## 表现层用它列出可勾选的名单；技能自身也用它校验显式点名。
static func laser_candidates(unit: UnitInstance, target: UnitInstance, state: BattleState) -> Array:
	var out: Array = []
	for u in state.units.values():
		if u.owner == unit.owner and u.is_alive() and not u.has_attacked and u.attacks_this_turn == 0 \
				and not u.has_status(UnitInstance.STATUS_STUN) \
				and Rules.attack_range(u, state).has(target.position):
			out.append(u)
	out.sort_custom(func(a, b): return a.id < b.id)
	return out


# ---------------------------------------------------------------- 公共工具

## 造成伤害；击杀则走统一死亡结算。返回是否击杀。
static func _deal_damage(state: BattleState, target: UnitInstance, amount: int, source_owner: int) -> bool:
	return Rules.deal_damage(state, target, amount, source_owner)


## 从 args 取 Vector2i；缺失或类型不对返回 null，调用方须自行拒绝。
## args 的最终来源是网络上的动作序列，不能假设字段一定齐全。
static func _vec_arg(args: Dictionary, key: String):
	var v = args.get(key)
	if v is Vector2i:
		return v
	return null


## 从 args 取整数；缺失或类型不对返回默认值。
static func _int_arg(args: Dictionary, key: String, fallback: int = 0) -> int:
	var v = args.get(key)
	if v is int:
		return v
	if v is float:
		return int(v)
	return fallback


## 从 args 取落点数组（每个元素 Vector2i 或 [q,r]）；缺失返回空数组。
static func _positions_arg(args: Dictionary, key: String) -> Array:
	var raw = args.get(key)
	if not (raw is Array):
		return []
	var out: Array = []
	for p in raw:
		if p is Vector2i:
			out.append(p)
		elif p is Array and p.size() == 2 \
				and (p[0] is int or p[0] is float) and (p[1] is int or p[1] is float):
			# JSON 往返后整数会变成 float；与 ActionLayer._parse_pos 口径一致，取整而不丢弃。
			out.append(Vector2i(int(p[0]), int(p[1])))
	return out


## 校验「在相邻空位上」的落点数组（生产 / 召唤共用）。空数组表示让引擎自动选，直接通过。
## 返回错误文案，"" 表示通过。重复格会让两个单位占同一格、快照无法恢复，必须拒绝。
static func _check_positions(unit: UnitInstance, state: BattleState, positions: Array, want: int) -> String:
	if positions.is_empty():
		return ""
	if positions.size() < want:
		return "落点数量不足"
	var seen := {}
	for pos in positions:
		if not HexGrid.is_in_radius(pos) or state.has_unit_at(pos) \
				or HexGrid.distance(unit.position, pos) != 1:
			return "落点无效（须相邻空位）"
		if seen.has(pos):
			return "落点重复"
		seen[pos] = true
	return ""


static func _add_charge(inst: UnitInstance, amount: int) -> void:
	inst.charges = mini(inst.charges + amount, BattleState.MAX_CHARGES)


## 把 target 沿「远离 source」方向击退 1 格（目标格须为空且在棋盘内）。
static func _knockback(source: UnitInstance, target: UnitInstance, state: BattleState) -> void:
	var dir: Vector2i = target.position - source.position
	var push_to := target.position + dir
	if HexGrid.is_in_radius(push_to) and not state.has_unit_at(push_to):
		state.move_unit(target.id, push_to)
