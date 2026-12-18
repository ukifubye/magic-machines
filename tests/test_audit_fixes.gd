extends SceneTree
## 卡面对照审计（2026-12-18）后的修复回归：
## 隐匿目标（撕咬 / 引导激光）、双管齐下空挥不计费、荒野形态 ○ 抽空解除、
## 势不可挡只能向远离方向推、狼灵阵亡德鲁伊 +1○、幻象 ❤1 上限。
## 运行：godot --headless --path . --script res://tests/test_audit_fixes.gd

const BattleState = preload("res://src/core/battle_state.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const Skills = preload("res://src/core/skills.gd")
const Rules = preload("res://src/core/rules.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_invisible()
	_double_shot()
	_beast_link()
	_push_dir()
	_wolf_death()
	print("审计修复：通过 %d / 失败 %d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _ok(c: bool, m: String) -> void:
	if c:
		_pass += 1
	else:
		_fail += 1
		print("  ✗ ", m)


func _mk() -> Array:
	var st := BattleState.new(11)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 4))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -4))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	return [st, tm]


func _act(st, tm, type: String, actor: int, extra := {}) -> Dictionary:
	var a := {"seq": st.next_seq, "player": st.current_player, "type": type, "actor": actor}
	a.merge(extra, true)
	return ActionLayer.apply_action(st, tm, a)


func _invisible() -> void:
	var st: BattleState = _mk()[0]
	var rex: UnitInstance = st.units[st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))]
	rex.charges = 1
	var ranger: UnitInstance = st.units[st.spawn_unit("wood_elf_ranger", 1, Vector2i(1, 0))]
	ranger.add_status(UnitInstance.STATUS_INVISIBLE, -1)
	var r := Skills.use_skill(rex, "trex_bite", st, {"target": ranger})
	_ok(not r["ok"], "撕咬不能选中隐匿单位")
	_ok(rex.charges == 1 and not rex.has_used_skill, "被拒不扣 ○、不占名额")
	ranger.remove_status(UnitInstance.STATUS_INVISIBLE)
	r = Skills.use_skill(rex, "trex_bite", st, {"target": ranger})
	_ok(r["ok"], "现身后可以撕咬")

	# 引导激光：不能锁定隐匿单位；隐匿单位也不挡视线
	var lord: UnitInstance = st.units[st.players[0]["boss_id"]]
	lord.position = Vector2i(0, 3)
	st.occupancy.clear()
	for u in st.units.values():
		st.occupancy[u.position] = u.id
	var foe: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(0, 1))]
	var blocker: UnitInstance = st.units[st.spawn_unit("wood_elf_ranger", 1, Vector2i(0, 2))]
	blocker.add_status(UnitInstance.STATUS_INVISIBLE, -1)
	var r2 := Skills.use_skill(lord, "lord_laser", st, {"target": foe})
	_ok(r2["ok"], "隐匿单位不阻挡引导激光视线 " + str(r2.get("error", "")))
	lord.has_used_skill = false
	var r3 := Skills.use_skill(lord, "lord_laser", st, {"target": blocker})
	_ok(not r3["ok"], "引导激光不能锁定隐匿单位")


func _double_shot() -> void:
	var st: BattleState = _mk()[0]
	var ptero: UnitInstance = st.units[st.spawn_unit("wind_pterosaur", 0, Vector2i(0, 0))]
	ptero.charges = 1
	var r := Skills.use_skill(ptero, "pterosaur_double", st, {"dir1": Vector2i(1, 0), "dir2": Vector2i(-1, 0)})
	_ok(not r["ok"], "两条线都没有单位：双管齐下不生效")
	_ok(ptero.charges == 1 and not ptero.has_used_skill, "空挥不扣 ○、不占名额")
	var rng_before: int = st.rng.state
	Skills.use_skill(ptero, "pterosaur_double", st, {"dir1": Vector2i(1, 0), "dir2": Vector2i(-1, 0)})
	_ok(st.rng.state == rng_before, "空挥不消耗随机数")
	st.spawn_unit("golden_treant", 1, Vector2i(2, 0))
	r = Skills.use_skill(ptero, "pterosaur_double", st, {"dir1": Vector2i(1, 0), "dir2": Vector2i(-1, 0)})
	_ok(r["ok"], "一条线有目标即可发动")


func _beast_link() -> void:
	var st: BattleState = _mk()[0]
	var portal: UnitInstance = st.units[st.spawn_unit("space_portal", 0, Vector2i(0, 0))]
	var druid: UnitInstance = st.units[st.spawn_unit("druid", 0, Vector2i(1, 0))]
	var other: UnitInstance = st.units[st.spawn_unit("elf_prince", 0, Vector2i(-1, 0))]
	druid.add_status(UnitInstance.STATUS_BEAST, -1)
	druid.charges = 2
	var r := Skills.use_skill(portal, "portal_link", st, {"from": druid, "to": other, "amount": 2})
	_ok(r["ok"] and druid.charges == 0, "能量链接抽空德鲁伊 ○")
	_ok(not druid.has_status(UnitInstance.STATUS_BEAST), "○ 抽空 → 荒野形态解除")


func _push_dir() -> void:
	var c := _mk()
	var st: BattleState = c[0]
	var tm: TurnManager = c[1]
	var sword: int = st.spawn_unit("sword_armor_dragon", 0, Vector2i(0, 0))
	var foe: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	# 推向 (-1,0) 会撞回剑甲龙方向（更近）→ 非法；(1,0) 远离 → 合法
	var bad := _act(st, tm, "attack", sword, {"target": foe, "args": {"push_dir": [-1, 0]}})
	_ok(not bad["ok"], "不能朝靠近剑甲龙的方向推 " + str(bad.get("error", "")))
	# (1,0) 的邻格 (1,-1) 离剑甲龙仍是 1 格：侧向、距离不增加 → 非法
	var side := _act(st, tm, "attack", sword, {"target": foe, "args": {"push_dir": [0, -1]}})
	_ok(not side["ok"], "侧向（距离不增加）也不行 " + str(side.get("error", "")))
	var good := _act(st, tm, "attack", sword, {"target": foe, "args": {"push_dir": [1, 0]}})
	_ok(good["ok"], "远离方向合法 " + str(good.get("error", "")))


func _wolf_death() -> void:
	var st: BattleState = _mk()[0]
	var druid: UnitInstance = st.units[st.spawn_unit("druid", 1, Vector2i(0, -2))]
	var w1: int = st.spawn_unit("wolf_spirit", 1, Vector2i(1, -2))
	var w2: int = st.spawn_unit("wolf_spirit", 1, Vector2i(-1, -2))
	var enemy_druid: UnitInstance = st.units[st.spawn_unit("druid", 0, Vector2i(3, 0))]
	druid.charges = 0
	enemy_druid.charges = 0
	st.units[w1].hp = 0
	Rules.on_unit_death(st, w1, 0)
	_ok(druid.charges == 1, "狼灵被消灭：己方德鲁伊 +1○")
	_ok(enemy_druid.charges == 0, "敌方德鲁伊不受影响")
	st.units[w2].hp = 0
	Rules.on_unit_death(st, w2, 0)
	_ok(druid.charges == 2, "第二只狼灵：再 +1○")
