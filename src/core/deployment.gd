extends RefCounted
class_name Deployment
## 部署规则：每族 6 个可部署单位，标准局**全部上场**（固定阵容）。
##
## 范围调整（2026-12-09，设计者确认）：6 个扩展包单位不参与对局，
## 于是每族可部署单位正好 6 个——原来的「9 选 6」退化为「6 选 6」，
## 没有选卡余地，只需决定**落位**。
##
## 主将（黑色）与召唤物不参与部署。快速模式仍是「6 选 4」，保留选择空间。

const UnitData = preload("res://src/core/unit_data.gd")

const STANDARD_DEPLOY := 6
const QUICK_DEPLOY := 4

## 2 人对战：主将固定位置（棋盘两个对位顶点，北/南）。
const BOSS_POSITIONS_2P := {
	0: Vector2i(0, 5),
	1: Vector2i(0, -5),
}

## 每人可选部署位（自信 PPT 第 4 页的矢量形状还原，方法与验证见 docs/deployment.md）。
## 玩家 1 的六格是玩家 0 关于棋盘中心的点对称结果。
const DEPLOY_SLOTS_2P := {
	0: [
		Vector2i(1, 4), Vector2i(2, 3), Vector2i(3, 2),
		Vector2i(-1, 5), Vector2i(-2, 5), Vector2i(-3, 5),
	],
	1: [
		Vector2i(-1, -4), Vector2i(-2, -3), Vector2i(-3, -2),
		Vector2i(1, -5), Vector2i(2, -5), Vector2i(3, -5),
	],
}

## 默认阵型：每族 6 个单位沿主将两侧各 3 个，顺序由设计者指定（近→远）。
## left = 玩家视角的左手边（面向对手），right = 右手边。
const DEFAULT_LAYOUT := {
	UnitData.RACE_DRAGON: {
		"left": ["space_portal", "gatling_thunder_dragon", "heat_factory"],
		"right": ["vibranium_t_rex", "sword_armor_dragon", "wind_pterosaur"],
	},
	UnitData.RACE_ELF: {
		"left": ["dark_elf_paladin", "druid", "elf_prince"],
		"right": ["golden_treant", "high_elf_mage", "wood_elf_ranger"],
	},
}

## 默认阵型的落位顺序：主将左手边 3 格（近→远）+ 右手边 3 格（近→远）。
## 玩家 1 是玩家 0 的点对称，故左右两组槽位取负。
const DEFAULT_SIDE_SLOTS := {
	0: {
		"left": [Vector2i(-1, 5), Vector2i(-2, 5), Vector2i(-3, 5)],
		"right": [Vector2i(1, 4), Vector2i(2, 3), Vector2i(3, 2)],
	},
	1: {
		"left": [Vector2i(1, -5), Vector2i(2, -5), Vector2i(3, -5)],
		"right": [Vector2i(-1, -4), Vector2i(-2, -3), Vector2i(-3, -2)],
	},
}

## 非法坐标哨兵（与 scenes/main.gd 的约定一致）。
const INVALID_CELL := Vector2i(-999, -999)

## 每人可选部署位数量。
## 标准局 6 个（正好放满固定阵容）；快速模式 4 个。
const SLOTS_2P := 6
const SLOTS_3P := 6
const SLOTS_4P := 4


## 按对局人数（和是否快速游戏）返回每人应放几个单位。
static func deploy_count(player_count: int, quick: bool = false) -> int:
	if quick:
		return QUICK_DEPLOY
	match player_count:
		4: return SLOTS_4P
		3: return SLOTS_3P
		_: return SLOTS_2P


## 该种族的固定阵容：可部署单位按 id 排序后返回（标准局顺序即落位顺序）。
## 排序而不是依赖字典插入序，是这片代码库的硬约束（见 README「确定性」）。
static func default_lineup(race: String) -> Array:
	var out: Array = UnitData.deployable(race)
	out.sort()
	return out


## 默认落位：返回 {unit_id: Vector2i}，主将固定位不在这里（boss_position 单独给）。
## 用于「初始默认布局」，玩家点「自定义部署」才清空重摆。非 2 人对战返回空字典。
static func default_placement(race: String, player_index: int) -> Dictionary:
	var out := {}
	var layout: Dictionary = DEFAULT_LAYOUT.get(race, {})
	var sides: Dictionary = DEFAULT_SIDE_SLOTS.get(player_index, {})
	var left: Array = layout.get("left", [])
	var right: Array = layout.get("right", [])
	var left_slots: Array = sides.get("left", [])
	var right_slots: Array = sides.get("right", [])
	for i in mini(left.size(), left_slots.size()):
		out[str(left[i])] = left_slots[i]
	for i in mini(right.size(), right_slots.size()):
		out[str(right[i])] = right_slots[i]
	return out


## 教程对局布局：小棋盘（r=2）+ 每方主将 + 2 单位，近距开局（玩家走一步即可接敌）。
## 返回 sides 数组，形如 [{"race", "boss_cell", "units": [{"id", "cell"}, …]}, …]。
## 龙方（玩家 0，下方）对精灵方（玩家 1，上方）。单位 id 见 UnitData。
static func tutorial_sides() -> Array:
	return [
		{
			"race": UnitData.RACE_DRAGON,
			"boss_cell": Vector2i(0, -2),
			"units": [
				{"id": "sword_armor_dragon", "cell": Vector2i(-1, -1)},
				{"id": "vibranium_t_rex", "cell": Vector2i(1, -1)},
			],
		},
		{
			"race": UnitData.RACE_ELF,
			"boss_cell": Vector2i(0, 2),
			"units": [
				{"id": "wood_elf_ranger", "cell": Vector2i(-1, 1)},
				{"id": "elf_prince", "cell": Vector2i(1, 1)},
			],
		},
	]


## 主将位置。3 人 / 4 人布局尚未还原，返回 INVALID_CELL。
static func boss_position(player_count: int, player_index: int) -> Vector2i:
	if player_count != 2:
		return INVALID_CELL
	return BOSS_POSITIONS_2P.get(player_index, INVALID_CELL)


## 某玩家可选部署位。3 人 / 4 人布局尚未还原，返回空数组。
static func deploy_slots(player_count: int, player_index: int) -> Array:
	if player_count != 2:
		return []
	return DEPLOY_SLOTS_2P.get(player_index, [])


## 该格是否是该玩家可用的部署位。
static func is_valid_slot(player_count: int, player_index: int, cell: Vector2i) -> bool:
	return deploy_slots(player_count, player_index).has(cell)


## 校验一组摆放：数量、是否都在己方可选位内、是否重复占格。
## positions 的元素应是 Vector2i；其他类型会被拒绝而不是崩掉。
static func validate_placement(positions: Array, player_count: int, player_index: int, count: int = STANDARD_DEPLOY) -> Dictionary:
	var errors: Array = []
	if positions.size() != count:
		errors.append("应放置 %d 个单位，实际 %d" % [count, positions.size()])
	var seen := {}
	for p in positions:
		if not (p is Vector2i):
			errors.append("坐标类型非法: %s" % str(p))
			continue
		if not is_valid_slot(player_count, player_index, p):
			errors.append("不是可选部署位: (%d, %d)" % [p.x, p.y])
		if seen.has(p):
			errors.append("同一格重复放置: (%d, %d)" % [p.x, p.y])
		seen[p] = true
	return {"valid": errors.is_empty(), "errors": errors}


## 校验一组部署选择。返回 {valid: bool, errors: Array[String]}。
## race 是选择方所属种族——每个种族只能用自己那 6 个可部署单位。
static func validate(selection: Array, race: String, count: int = STANDARD_DEPLOY) -> Dictionary:
	var errors: Array = []
	if selection.size() != count:
		errors.append("部署数量应为 %d，实际 %d" % [count, selection.size()])

	var colors := {}
	var seen := {}
	for id in selection:
		var u: Dictionary = UnitData.get_unit(id)
		if u.is_empty():
			errors.append("未知单位: %s" % id)
			continue
		if seen.has(id):
			errors.append("重复选择: %s" % id)
		seen[id] = true
		if u.get("is_boss", false):
			errors.append("主将不能参与选择: %s" % id)
		if u.get("is_summon", false):
			errors.append("召唤物不能初始部署: %s" % id)
		if UnitData.is_expansion(id):
			errors.append("扩展包单位当前不可部署: %s" % id)
		if not race.is_empty() and u["race"] != race:
			errors.append("异族单位不能部署: %s（%s ≠ %s）" % [id, u["race"], race])
		colors[u["color"]] = true

	for needed in [UnitData.DieColor.RED, UnitData.DieColor.YELLOW, UnitData.DieColor.BLUE, UnitData.DieColor.GREEN]:
		if not colors.has(needed):
			errors.append("缺少颜色: %s" % _color_name(needed))

	return {"valid": errors.is_empty(), "errors": errors}


static func _color_name(c: int) -> String:
	match c:
		UnitData.DieColor.RED: return "红"
		UnitData.DieColor.YELLOW: return "黄"
		UnitData.DieColor.BLUE: return "蓝"
		UnitData.DieColor.GREEN: return "绿"
		UnitData.DieColor.BLACK: return "黑"
		UnitData.DieColor.WHITE: return "白"
	return "?"
