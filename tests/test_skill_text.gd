extends SceneTree
## 技能面板文案：24 个技能都有摘要与操作提示；不可用技能带原因；文案与实现口径一致。
## 运行：godot --headless --path . --script res://tests/test_skill_text.gd

const Game = preload("res://src/core/game.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const Skills = preload("res://src/core/skills.gd")
const ViewModel = preload("res://src/render/view_model.gd")
const SkillText = preload("res://src/render/skill_text.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_coverage()
	_cost_text()
	_locked()
	_selection()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append(msg)


func _coverage() -> void:
	for sid in Skills.SKILLS.keys():
		_ok(SkillText.has_text(sid), "技能 %s 有文案" % sid)
		_ok(SkillText.summary(sid).length() >= 8, "技能 %s 摘要不是空话" % sid)
		_ok(SkillText.how(sid) != "", "技能 %s 有操作提示" % sid)
		_ok(ViewModel.SKILL_INPUT.has(sid), "技能 %s 有输入类型" % sid)
	for sid in SkillText.TEXT.keys():
		_ok(Skills.SKILLS.has(sid), "文案 %s 对应真实技能（不留孤儿）" % sid)
	_ok(SkillText.TEXT.size() == Skills.SKILLS.size(), "文案条数 == 技能条数")
	# 带「选数量」的技能，提示里必须提到数量；带「点单位 / 格 / 方向」的要提到对应操作
	for sid in ViewModel.SKILL_INPUT.keys():
		var how := SkillText.how(sid)
		match str(ViewModel.SKILL_INPUT[sid]):
			"amount": _ok(how.contains("数量"), "%s 的操作提示提到数量" % sid)
			"none": _ok(how.contains("直接发动"), "%s 的操作提示是直接发动" % sid)
			"dir": _ok(how.contains("方向"), "%s 的操作提示提到方向" % sid)
			"dir2": _ok(how.contains("两个"), "%s 的操作提示提到两个方向" % sid)
			"enemy": _ok(how.contains("敌方"), "%s 的操作提示提到敌方" % sid)
			"ally": _ok(how.contains("友方"), "%s 的操作提示提到友方" % sid)
			"dest": _ok(how.contains("格"), "%s 的操作提示提到格" % sid)
			"from_to": _ok(how.contains("来源") and how.contains("目标"), "%s 的操作提示提到来源与目标" % sid)


func _cost_text() -> void:
	_ok(SkillText.cost_text(1, 0) == "1 行动点", "无充能消耗")
	_ok(SkillText.cost_text(1, 2) == "1 行动点 · 消耗 ○2", "带充能消耗")
	# 文案里写的消耗必须和实现一致：摘要里出现「消耗 X 个○」的，charge_cost 必须是 0（X 由玩家选）
	for sid in ["factory_produce", "druid_summon", "treant_grow", "mage_surge"]:
		_ok(int(Skills.skill_meta(sid)["charge_cost"]) == 0, "%s 的数量型消耗不计入固定费用" % sid)
		_ok(SkillText.summary(sid).contains("X"), "%s 的摘要写明 X" % sid)


func _locked() -> void:
	var g = _mk(41)
	var u = _find(g.state, 0, "mechanical_dragon_lord")
	_ok(u != null, "找到龙王")
	if u == null:
		return
	u.charges = 0
	var r := SkillText.locked_reason(u, "lord_roar")
	_ok(r.contains("充能不足") and r.contains("需要 ○2") and r.contains("现有 ○0"), "充能不足的原因带数字：" + r)
	u.charges = 1
	_ok(SkillText.locked_reason(u, "lord_roar").contains("现有 ○1"), "原因随充能变化")
	u.has_used_skill = true
	_ok(SkillText.locked_reason(u, "lord_roar").contains("已经发动过"), "已用过技能")
	u.add_status(UnitInstance.STATUS_STUN, 1)
	_ok(SkillText.locked_reason(u, "lord_roar").contains("晕眩"), "晕眩优先于其它原因")


func _selection() -> void:
	var g = _mk(43)
	var st: BattleState = g.state
	var lord = _find(st, 0, "mechanical_dragon_lord")
	_ok(lord != null, "找到龙王")
	if lord == null:
		return
	lord.charges = 0
	var sel: Dictionary = ViewModel.selection(g, lord.id)
	var usable: Array = sel["skills"]
	var locked: Array = sel["locked_skills"]
	var ids := {}
	for s in usable:
		ids[s["id"]] = true
		_ok(Skills.can_use(lord, s["id"]), "可用列表里的 %s 确实 can_use" % s["id"])
		_ok(str(s["summary"]) != "" and str(s["how"]) != "", "%s 带摘要与操作提示" % s["id"])
	for s in locked:
		_ok(not ids.has(s["id"]), "%s 不会同时出现在可用与灰显两处" % s["id"])
		_ok(not Skills.can_use(lord, s["id"]), "灰显的 %s 确实不能用（与规则层一致）" % s["id"])
		_ok(str(s["reason"]) != "", "灰显的 %s 有原因" % s["id"])
	# 龙王有 2 个技能：引导激光（0 费）可用，巨龙咆哮（2○）灰显
	_ok(usable.size() + locked.size() == Skills.instance_skills(lord).size(), "可用 + 灰显 = 单位全部技能")
	_ok(ids.has("lord_laser"), "引导激光（0 费）可用")
	var roar_locked := false
	for s in locked:
		if s["id"] == "lord_roar":
			roar_locked = true
	_ok(roar_locked, "巨龙咆哮因充能不足灰显")
	lord.charges = 2
	sel = ViewModel.selection(g, lord.id)
	_ok(sel["locked_skills"].is_empty(), "充能够了就没有灰显技能")
	# 对手的单位：不是当前玩家，不给灰显列表（也就没有按钮）
	var foe = _find(st, 1, "elf_queen")
	var sel2: Dictionary = ViewModel.selection(g, foe.id)
	_ok(sel2["locked_skills"].is_empty() and sel2["skills"].is_empty(), "非当前玩家的单位没有技能按钮")
	# 只读：不改状态、不消耗 RNG
	var rng_before: int = st.rng.state
	ViewModel.selection(g, lord.id)
	_ok(st.rng.state == rng_before, "生成摘要不消耗 RNG")


func _find(st, owner: int, unit_id: String):
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var u = st.units[id]
		if u.owner == owner and u.unit_id == unit_id:
			return u
	return null


func _mk(seed_value: int):
	var sides: Array = [
		{"race": UnitData.RACE_DRAGON, "picks": Deployment.default_lineup(UnitData.RACE_DRAGON), "slots": _slots(0)},
		{"race": UnitData.RACE_ELF, "picks": Deployment.default_lineup(UnitData.RACE_ELF), "slots": _slots(1)},
	]
	var r: Dictionary = Game.start(seed_value, sides)
	return r["game"]


func _slots(seat: int) -> Array:
	var out: Array = []
	for cell in Deployment.deploy_slots(2, seat):
		out.append([cell.x, cell.y])
	return out


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("技能文案全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
