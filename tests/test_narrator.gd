extends SceneTree
## 战斗叙述（Narrator）：事件 → 人话，以及攻击命中概率。
## 运行：godot --headless --path . --script res://tests/test_narrator.gd

const Game = preload("res://src/core/game.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const Narrator = preload("res://src/render/narrator.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_faces()
	_describe()
	_odds()
	_binomial()
	_purity()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


func _near(actual: float, expected: float, msg: String) -> void:
	_ok(absf(actual - expected) < 0.0001, "%s — 期望 %f，实际 %f" % [msg, expected, actual])


func _faces() -> void:
	_section = "骰面"
	_eq(Narrator.face_name(UnitData.DieColor.WHITE), "白", "白")
	_eq(Narrator.face_name(UnitData.DieColor.BLACK), "黑", "黑")
	_eq(Narrator.face_name(UnitData.DieColor.RED), "红", "红")
	_eq(Narrator.face_name(UnitData.DieColor.GREEN), "绿", "绿")
	_eq(Narrator.face_name(99), "?", "越界不崩")
	_eq(Narrator.dice_text([2, 1, 0]), "红 黑 白", "骰面串")
	_eq(Narrator.dice_text([]), "", "空骰面")
	_ok(Narrator.dice_bbcode([2, 3]).count("●") == 2, "bbcode 每颗骰一个圆点")


func _describe() -> void:
	_section = "叙述"
	var names := {1: "振金霸王龙", 2: "精灵游侠"}
	_eq(Narrator.describe([], names), "已执行", "空事件")
	_eq(Narrator.describe([{"type": "moved", "actor": 1, "from": [0, 0], "to": [1, 0]}], names),
		"振金霸王龙 →", "移动")
	var atk := [
		{"type": "dice", "unit": 1, "dice": [2, 1, 0], "hits": 2, "charges": 1},
		{"type": "damaged", "target": 2, "amount": 2},
		{"type": "charged", "unit": 1, "amount": 1},
	]
	var s := Narrator.describe(atk, names)
	_ok(s.contains("振金霸王龙 掷") and s.count("●") == 3, "攻击含骰面（圆点色块）：" + s)
	_ok(s.contains("精灵游侠 ♥-2"), "攻击含伤害：" + s)
	_ok(s.contains("○+1"), "攻击含充能：" + s)
	# 0 伤害：说「Miss」而不是「0 点伤害」
	var miss := Narrator.describe([{"type": "damaged", "target": 2, "amount": 0}], names)
	_ok(miss.contains("Miss") and not miss.contains("0 点"), "未命中文案：" + miss)
	# 贯穿攻击 dice.hits = -1，不能被说成 -1 点伤害
	var pierce := Narrator.describe([{"type": "dice", "unit": 1, "dice": [2], "hits": -1, "charges": 0}], names)
	_ok(not pierce.contains("-1"), "贯穿攻击不显示 -1：" + pierce)
	# 隐匿优势：显示「优势掷骰」+ 两组骰面（较好组 + 弃组）共 4 颗圆点
	var adv := Narrator.describe([{"type": "dice", "unit": 2, "dice": [2, 1], "hits": 1, "charges": 0,
		"advantage": true, "first": [0, 1], "second": [2, 1]}], names)
	_ok(adv.contains("优势掷骰") and adv.contains("弃") and adv.count("●") == 4, "隐匿优势标注两组骰面：" + adv)
	# 阵亡单位已不在 state 里，名字靠调用方提前存的快照
	_eq(Narrator.describe([{"type": "died", "target": 2, "killer_owner": 0}], names), "精灵游侠 ×", "阵亡")
	# 名字快照缺失时不崩
	_eq(Narrator.describe([{"type": "died", "target": 99, "killer_owner": 0}], names), "单位 ×", "未知单位")
	_ok(Narrator.describe([{"type": "game_over", "loser": 1, "winner": 0}], names).contains("玩家 1 胜"), "胜负")
	_ok(Narrator.describe([{"type": "game_over", "loser": -1, "winner": -1}], names) == "对局结束", "平局无胜者")
	_ok(Narrator.describe([{"type": "skill", "unit": 1, "skill": "trex_bite", "result": {}}], names).contains("【撕咬】"), "技能名")
	_eq(Narrator.skill_name("不存在"), "不存在", "未知技能回退为 id")
	# 敌我配色：viewer=0 时 owner 0（我方）蓝、owner 1（对方）红
	var owners := {1: 0, 2: 1}
	var colored := Narrator.describe([{"type": "damaged", "target": 2, "amount": 1},
		{"type": "damaged", "target": 1, "amount": 1}], names, owners, 0)
	_ok(colored.contains("color=#6ab0ff") and colored.contains("color=#ff7b72"), "敌我配色：" + colored)
	_eq(Narrator.describe([{"type": "damaged", "target": 2, "amount": 1}], names, owners, -1),
		"精灵游侠 ♥-1", "viewer=-1 退回纯文本")


## 用真对局里的单位验证概率：彩色目标 1/3，黑色主将 1/6。
func _odds() -> void:
	_section = "命中概率"
	var sides := [_side(UnitData.RACE_DRAGON, 0), _side(UnitData.RACE_ELF, 1)]
	var r: Dictionary = Game.start(7, sides)
	_ok(r["ok"], "开局成功")
	var g = r["game"]
	var st: BattleState = g.state
	var colored = null
	var boss = null
	var attacker = null
	for id in st.units.keys():
		var u = st.units[id]
		if u.owner == 0 and attacker == null and u.base_attack() > 0 and not u.is_boss():
			attacker = u
		if u.owner == 1:
			if u.color() == UnitData.DieColor.BLACK and boss == null:
				boss = u
			elif u.color() != UnitData.DieColor.BLACK and colored == null:
				colored = u
	_ok(attacker != null and colored != null, "找到攻击者与彩色目标")
	if attacker == null or colored == null:
		return
	var o: Dictionary = Narrator.attack_odds(attacker, colored)
	_near(float(o["p_die"]), 1.0 / 3.0, "打彩色单位每颗 1/3")
	_eq(int(o["dice"]), attacker.base_attack(), "骰数 = 攻击力")
	_near(float(o["expected"]), float(o["dice"]) / 3.0, "期望命中数")
	_ok(float(o["p_any"]) > 0.0 and float(o["p_any"]) <= 1.0, "至少命中 1 次在 (0,1]")
	_ok(Narrator.odds_text(o).contains("1/3"), "文案含 1/3")
	if boss != null:
		var ob: Dictionary = Narrator.attack_odds(attacker, boss)
		_near(float(ob["p_die"]), 1.0 / 6.0, "打黑色主将每颗 1/6")
		_ok(float(ob["p_any"]) < float(o["p_any"]), "主将更难命中")
		_ok(Narrator.odds_text(ob).contains("1/6"), "文案含 1/6")
	_ok(Narrator.odds_text({"dice": 2, "p_die": 1.0 / 3.0, "expected": 0.7, "p_any": 0.56, "p_kill": 0.0, "hp": 4}).contains("无法击杀"), "生命高于骰数 → 无法击杀")
	_ok(Narrator.odds_text({"dice": 4, "p_die": 1.0 / 3.0, "expected": 1.3, "p_any": 0.8, "p_kill": 0.05, "hp": 4}).contains("击杀（生命 4）约 5%"), "可击杀 → 给概率")
	_eq(Narrator.odds_text({"dice": 0, "p_die": 0.3, "expected": 0.0, "p_any": 0.0, "p_kill": 0.0, "hp": 3}),
		"攻击力 0：无法造成伤害", "0 攻击力")


func _binomial() -> void:
	_section = "二项分布"
	_near(Narrator._binom_at_least(3, 0.5, 0), 1.0, "k=0 恒为 1")
	_near(Narrator._binom_at_least(3, 0.5, 4), 0.0, "k>n 恒为 0")
	_near(Narrator._binom_at_least(3, 0.5, 3), 0.125, "3 颗都中")
	_near(Narrator._binom_at_least(3, 0.5, 1), 0.875, "至少 1 次")
	_near(Narrator._binom_at_least(2, 1.0 / 3.0, 2), 1.0 / 9.0, "2 颗 1/3 全中")


## 叙述与概率只读：不改 state、不消耗 RNG。
func _purity() -> void:
	_section = "纯度"
	var sides := [_side(UnitData.RACE_DRAGON, 0), _side(UnitData.RACE_ELF, 1)]
	var r: Dictionary = Game.start(7, sides)
	var g = r["game"]
	var before: int = g.state.rng.state
	var ids: Array = g.state.units.keys()
	Narrator.attack_odds(g.state.units[ids[0]], g.state.units[ids[ids.size() - 1]])
	_eq(g.state.rng.state, before, "概率计算不消耗 RNG")


func _picks(race: String, n: int) -> Array:
	var out: Array = []
	var colors := {}
	for id in UnitData.deployable(race):
		var c: int = UnitData.UNITS[id]["color"]
		if not colors.has(c):
			colors[c] = true
			out.append(id)
	for id in UnitData.deployable(race):
		if out.size() >= n:
			break
		if not out.has(id):
			out.append(id)
	return out.slice(0, n)


func _side(race: String, p: int, n: int = 6) -> Dictionary:
	var slots: Array = []
	for cell in Deployment.deploy_slots(2, p).slice(0, n):
		slots.append([cell.x, cell.y])
	return {"race": race, "picks": _picks(race, n), "slots": slots}


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("战斗叙述全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
