extends SceneTree
## 确定性核心的单元测试入口。
## 运行：godot --headless --path <项目根> --script res://tests/test_all.gd
##
## 只测纯逻辑层：六边形坐标、单位数据、命中判定。
## 这些模块不依赖场景树，可在无头模式下跑完。

const HexGrid = preload("res://src/core/hex_grid.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Combat = preload("res://src/core/combat.gd")
const Deployment = preload("res://src/core/deployment.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_test_hex_grid()
	_test_unit_data()
	_test_combat()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


# ---------------------------------------------------------------- 六边形坐标

func _test_hex_grid() -> void:
	_section = "hex"

	# 半径 r 的六边形格子总数 = 3r(r+1)+1
	_eq(HexGrid.cells_in_radius(0).size(), 1, "半径0 应为1格")
	_eq(HexGrid.cells_in_radius(1).size(), 7, "半径1 应为7格")
	_eq(HexGrid.cells_in_radius(2).size(), 19, "半径2 应为19格")
	_eq(HexGrid.cells_in_radius(5).size(), 91, "半径5 应为91格（棋盘）")

	# 距离
	var o := Vector2i(0, 0)
	_eq(HexGrid.distance(o, o), 0, "自身距离为0")
	_eq(HexGrid.distance(o, Vector2i(3, 0)), 3, "轴向直线距离")
	_eq(HexGrid.distance(o, Vector2i(2, -1)), 2, "斜向相邻两格")
	_eq(HexGrid.distance(Vector2i(-2, 3), Vector2i(1, -1)), 4, "任意两点距离")

	# 相邻：6 个，且距离都是 1
	var nb: Array = HexGrid.neighbours(o)
	_eq(nb.size(), 6, "相邻格子应为6个")
	var all_one := true
	for c in nb:
		if HexGrid.distance(o, c) != 1:
			all_one = false
	_ok(all_one, "所有相邻格距离必须为1")

	# 边界
	_ok(HexGrid.is_in_radius(Vector2i(5, 0), 5), "(5,0) 在半径5内")
	_ok(not HexGrid.is_in_radius(Vector2i(6, 0), 5), "(6,0) 在半径5外")
	_ok(HexGrid.is_in_radius(Vector2i(0, -5), 5), "(0,-5) 在半径5内")

	# 同一直线（视线的前提）
	_ok(HexGrid.same_line(o, Vector2i(3, 0)), "(0,0)-(3,0) 同一直线")
	_ok(HexGrid.same_line(o, Vector2i(3, -3)), "斜向也是同一直线")
	_ok(not HexGrid.same_line(o, Vector2i(2, -1)), "(0,0)-(2,-1) 不在同一直线")

	# 中间格
	_eq(HexGrid.cells_between(o, Vector2i(3, 0)), [Vector2i(1, 0), Vector2i(2, 0)], "直线中间格")
	_eq(HexGrid.cells_between(o, Vector2i(1, 0)), [], "相邻之间无中间格")
	_eq(HexGrid.cells_between(o, Vector2i(2, -1)), [], "不共线时无中间格")

	# 视线：中间有单位则被阻挡
	_ok(HexGrid.has_line_of_sight(o, Vector2i(3, 0), {}), "空棋盘视线通畅")
	_ok(not HexGrid.has_line_of_sight(o, Vector2i(3, 0), {Vector2i(1, 0): true}), "被近处单位阻挡")
	_ok(not HexGrid.has_line_of_sight(o, Vector2i(3, 0), {Vector2i(2, 0): true}), "被远处单位阻挡")
	_ok(not HexGrid.has_line_of_sight(o, Vector2i(2, -1), {}), "不共线不能构成视线")
	_ok(HexGrid.has_line_of_sight(o, Vector2i(1, 0), {Vector2i(1, 0): true}), "相邻且有单位仍有视线（相邻不计中间）")

	# X 格范围：包含自身
	_eq(HexGrid.cells_within(o, 1).size(), 7, "1格范围内含自身共7格")
	_eq(HexGrid.cells_within(o, 2).size(), 19, "2格范围内含自身共19格")

	# 中央魔法晶石格
	_eq(HexGrid.CENTER, Vector2i(0, 0), "魔法晶石格应在原点")
	_ok(HexGrid.is_in_radius(HexGrid.CENTER), "晶石格必须在棋盘点内")

	# --- 破坏性输入 ---
	_eq(HexGrid.cells_in_radius(-1).size(), 0, "负半径应返回空")
	_eq(HexGrid.distance(Vector2i(4, -2), o), HexGrid.distance(o, Vector2i(4, -2)), "距离必须对称")
	_eq(HexGrid.cells_between(Vector2i(3, 0), o), [Vector2i(2, 0), Vector2i(1, 0)], "中间格反向应镜像")
	_ok(not HexGrid.has_line_of_sight(o, o, {}), "自身对自己不构成视线")
	_eq(HexGrid.neighbours(o).size(), 6, "相邻格数量恒定")
	var uniq := {}
	for c in HexGrid.neighbours(o):
		uniq[c] = true
	_eq(uniq.size(), 6, "相邻格不得重复")

	# 半径 5 的每一格，自身距离都必须 <= 5
	var all_inside := true
	for c in HexGrid.cells_in_radius(5):
		if HexGrid.distance(o, c) > 5:
			all_inside = false
	_ok(all_inside, "半径5的所有格子距离都应 <= 5")


# ---------------------------------------------------------------- 单位数据

func _test_unit_data() -> void:
	_section = "units"

	_eq(UnitData.UNITS.size(), 55, "全卡池应为55个单位（基础22 + 扩展33）")

	var bosses: Array = UnitData.bosses()
	_eq(bosses.size(), 5, "应有5个主将")
	var all_black := true
	for id in bosses:
		if UnitData.UNITS[id]["color"] != UnitData.DieColor.BLACK:
			all_black = false
	_ok(all_black, "主将必须都是黑色")

	# 每族：1 主将 + 6 可部署 + 若干召唤物。
	# dlc=expansion 的「附加单位」不参与基础部署；dlc 种族基础单位可部署。
	_eq(UnitData.DLC_UNITS.size(), 39, "应有 39 个单位带 dlc 归属")
	for race in [UnitData.RACE_DRAGON, UnitData.RACE_ELF, UnitData.RACE_DWARF, UnitData.RACE_ZERG]:
		var deployable: Array = UnitData.deployable(race)
		_eq(deployable.size(), 6, "%s 可部署单位应为6个" % race)
		var colors := {}
		for id in deployable:
			var c = UnitData.UNITS[id]["color"]
			colors[c] = colors.get(c, 0) + 1
			_ok(UnitData.dlc_of(id) != "expansion", "%s 不该混入扩展附加单位：%s" % [race, id])
		# 固定阵容必须自带红黄蓝绿四色（否则默认开局就非法）
		for needed in [UnitData.DieColor.RED, UnitData.DieColor.YELLOW,
				UnitData.DieColor.BLUE, UnitData.DieColor.GREEN]:
			_ok(colors.has(needed), "%s 可部署单位含 %s" % [race, Deployment._color_name(needed)])
	# 兽人族无「扩展」区分，11 - 主将 - 召唤(狮鹫) = 9 个可部署（9 选 6，由部署界面处理）
	_eq(UnitData.deployable(UnitData.RACE_ORC).size(), 9, "orc 可部署单位应为9个")

	# 具体数值抽查（以卡面为准）
	var lord: Dictionary = UnitData.UNITS["mechanical_dragon_lord"]
	_eq(lord["hp"], 5, "机械龙王 生命")
	_eq(lord["move"], 2, "机械龙王 移速")
	_eq(lord["attack"], 4, "机械龙王 攻击")
	_eq(lord["attack_type"], "melee", "机械龙王 近战")
	_eq(lord["move_type"], "ground", "机械龙王 地面")

	var queen: Dictionary = UnitData.UNITS["elf_queen"]
	_eq(queen["hp"], 4, "精灵女王 生命")
	_eq(queen["move"], 1, "精灵女王 移速")
	_eq(queen["attack"], 3, "精灵女王 攻击")
	_eq(queen["attack_type"], "ranged", "精灵女王 远程")
	_eq(queen["move_type"], "flying", "精灵女王 飞行")

	# 建筑 = 初始移速 0，且都不是生命单位
	for id in ["space_portal", "heat_factory"]:
		_eq(UnitData.UNITS[id]["move"], 0, "%s 移速为0（建筑）" % id)
		_ok(UnitData.is_building(id), "%s 应判定为建筑" % id)
		_ok(not UnitData.is_living(id), "%s 不是生命单位" % id)
	_ok(UnitData.is_living("elf_prince"), "精灵王子的幻象本体是生命单位")

	# 召唤物不占部署名额
	for id in ["self_destruct_raptor", "wolf_spirit"]:
		_ok(UnitData.UNITS[id]["is_summon"], "%s 是召唤物" % id)


# ---------------------------------------------------------------- 命中判定

func _test_combat() -> void:
	_section = "combat"
	var C = UnitData.DieColor

	# 打彩色单位：本面色命中，黑色万能命中，白色只给充能不命中
	var r1: Dictionary = Combat.resolve_dice([C.BLACK, C.RED, C.WHITE, C.GREEN], C.RED)
	_eq(r1["hits"], 2, "黑+红 打红色目标 = 2命中")
	_eq(r1["charges"], 1, "白色 = 1个充能")

	# 打黑色主将：只有黑色算命中
	var r2: Dictionary = Combat.resolve_dice([C.BLACK, C.BLACK, C.RED, C.YELLOW], C.BLACK)
	_eq(r2["hits"], 2, "打黑色主将只有黑色命中")
	_eq(r2["charges"], 0, "无白色则无充能")

	var r3: Dictionary = Combat.resolve_dice([C.RED, C.GREEN, C.BLUE], C.BLACK)
	_eq(r3["hits"], 0, "彩色打黑色主将 = 0命中")

	# 白色永远不会造成伤害
	var r4: Dictionary = Combat.resolve_dice([C.WHITE, C.WHITE], C.WHITE)
	_eq(r4["hits"], 0, "白色打白色不造成伤害")
	_eq(r4["charges"], 2, "两颗白 = 2充能")

	# 空骰子（攻击力 0 的建筑）
	var r5: Dictionary = Combat.resolve_dice([], C.RED)
	_eq(r5["hits"], 0, "攻击力0 = 0命中")
	_eq(r5["charges"], 0, "攻击力0 = 0充能")

	# 全中上限
	var all_red: Array = [C.RED, C.RED, C.RED]
	_eq(Combat.resolve_dice(all_red, C.RED)["hits"], 3, "三红打红 = 3命中")

	# 骰子产出：同一随机种子必须得到同一序列（无状态同步的前提）
	var a := RandomNumberGenerator.new()
	a.seed = 12345
	var b := RandomNumberGenerator.new()
	b.seed = 12345
	var rolls_a: Array = Combat.roll(50, a)
	var rolls_b: Array = Combat.roll(50, b)
	_eq(rolls_a, rolls_b, "同种子必须产出同一骰子序列")
	_eq(rolls_a.size(), 50, "掷骰数量应等于攻击力")

	# 六面六色，值域必须是 0..5 且六个面都被用到
	var seen := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	for v in Combat.roll(6000, rng):
		seen[v] = true
	_eq(seen.size(), 6, "骰子六面六色都应出现")
	var in_range := true
	for v in seen.keys():
		if v < 0 or v > 5:
			in_range = false
	_ok(in_range, "骰面值域应在 0..5")

	# --- 破坏性输入 ---
	_eq(Combat.roll(-3, rng).size(), 0, "负骰数应返回空")
	_eq(Combat.roll(0, rng).size(), 0, "零骰数应返回空")
	var r6: Dictionary = Combat.resolve_dice([C.BLACK], C.WHITE)
	_eq(r6["hits"], 1, "黑色打白色目标仍算命中（黑=任意色）")
	_eq(r6["charges"], 0, "黑色不产生充能")


# ---------------------------------------------------------------- 汇总

func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
