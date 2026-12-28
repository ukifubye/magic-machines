extends SceneTree
## R4.1 动作层：骨架 + move / pass / end_turn + 胜负接线。
## 契约见 docs/action-layer.md；每条断言对应契约里的一条规则。
## 运行：godot --headless --path . --script res://tests/test_r4.gd

const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_move_basics()
	_move_gates()
	_precheck_codes()
	_bad_args()
	_pass_action()
	_end_turn()
	_victory()
	_determinism()
	_attack_basics()
	_attack_gates()
	_attack_zero_hit()
	_attack_kill()
	_attack_invisible_break()
	_skill_basics()
	_skill_gates()
	_skill_args()
	_skill_no_effect()
	_skill_death_events()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


## 标准对局：双方主将就位，玩家 0 的行动阶段。
func _mk(seed_value: int = 42) -> Dictionary:
	var st := BattleState.new(seed_value)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	var b0: int = st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 4))
	var b1: int = st.spawn_unit("elf_queen", 1, Vector2i(0, -4))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	return {"st": st, "tm": tm, "b0": b0, "b1": b1}


## 构造动作：actor 传 -1 表示不需要单位（pass / end_turn）。
func _act(st: BattleState, tm: TurnManager, type: String, actor: int, extra := {}) -> Dictionary:
	var a := {"seq": st.next_seq, "player": st.current_player, "type": type}
	if actor >= 0:
		a["actor"] = actor
	a.merge(extra, true)
	return ActionLayer.apply_action(st, tm, a)


# ---------------------------------------------------------------- 移动

func _move_basics() -> void:
	_section = "r4_move"

	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var a_id: int = st.spawn_unit("golden_treant", 0, Vector2i(0, 1))

	var r := _act(st, tm, "move", a_id, {"to": [0, 0]})
	_ok(r["ok"], "合法移动成功（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "移动消耗 1 AP")
	_ok(st.units[a_id].has_moved, "移动后打 has_moved 标记")
	_eq(st.units[a_id].position, Vector2i(0, 0), "单位位置已更新")
	_ok(not st.occupancy.has(Vector2i(0, 1)), "原格已释放")
	_ok(st.occupancy.get(Vector2i(0, 0), -1) == a_id, "新格已占用")
	_eq(st.next_seq, 2, "成功后序号 +1")
	_eq(r["events"].size(), 1, "产生 1 条 moved 事件")
	_eq(r["events"][0]["type"], "moved", "事件类型是 moved")

	# 同一单位不能移动两次
	var r2 := _act(st, tm, "move", a_id, {"to": [1, 0]})
	_eq(r2["error"], "already_moved", "同单位二次移动被拒")
	_eq(tm.current_action_points(), 2, "被拒不扣 AP")
	_eq(st.next_seq, 2, "被拒不推进序号")


func _move_gates() -> void:
	_section = "r4_move_gates"

	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var a_id: int = st.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	var b_id: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(1, -1))
	var c_id: int = st.spawn_unit("golden_treant", 0, Vector2i(-1, 0))
	var d_id: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(2, -1))

	_ok(_act(st, tm, "move", a_id, {"to": [0, 0]})["ok"], "A 移动")
	_ok(_act(st, tm, "move", b_id, {"to": [1, -2]})["ok"], "B 移动")
	_ok(_act(st, tm, "move", c_id, {"to": [-2, 0]})["ok"], "C 移动")
	_eq(tm.current_action_points(), 0, "三次移动耗尽 3 AP")

	# 第四个单位：AP 已空
	var r := _act(st, tm, "move", d_id, {"to": [3, -1]})
	_eq(r["error"], "no_action_points", "AP 耗尽后不能再行动")
	_ok(not st.units[d_id].has_moved, "被拒不打标记")
	_eq(st.units[d_id].position, Vector2i(2, -1), "被拒不动位置")

	# 不可达：树木移速 1，走 2 格
	var c2 := _mk()
	var st2: BattleState = c2.st
	var tm2: TurnManager = c2.tm
	var t_id: int = st2.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	var r2 := _act(st2, tm2, "move", t_id, {"to": [0, 3]})
	_eq(r2["error"], "unreachable", "超出移速的目标被拒")
	_eq(tm2.current_action_points(), 3, "不可达不扣 AP")

	# 目标格被占
	var blocker: int = st2.spawn_unit("vibranium_t_rex", 1, Vector2i(0, 0))
	var r3 := _act(st2, tm2, "move", t_id, {"to": [0, 0]})
	_eq(r3["error"], "unreachable", "被占格不可作为落脚点")
	_ok(blocker > 0, "阻挡单位存在")

	# 晕眩单位不能移动
	var c3 := _mk()
	var st3: BattleState = c3.st
	var tm3: TurnManager = c3.tm
	var s_id: int = st3.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	st3.units[s_id].add_status(UnitInstance.STATUS_STUN, 1)
	_eq(_act(st3, tm3, "move", s_id, {"to": [0, 0]})["error"], "unit_stunned", "晕眩单位不能移动")

	# 死亡单位不能行动
	var c4 := _mk()
	var st4: BattleState = c4.st
	var tm4: TurnManager = c4.tm
	var x_id: int = st4.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	st4.units[x_id].hp = 0
	_eq(_act(st4, tm4, "move", x_id, {"to": [0, 0]})["error"], "unit_dead", "死亡单位不能行动")


# ---------------------------------------------------------------- 前置校验

func _precheck_codes() -> void:
	_section = "r4_precheck"

	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var mine: int = st.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	var foes: int = st.spawn_unit("golden_treant", 1, Vector2i(0, -1))

	# 序号错：重放 / 乱序
	_eq(_act(st, tm, "move", mine, {"to": [0, 0], "seq": 99})["error"],
		"seq_out_of_order", "序号不符被拒")
	_eq(_act(st, tm, "move", mine, {"to": [0, 0], "seq": 0})["error"],
		"seq_out_of_order", "序号过小被拒")

	# 非当前玩家
	_eq(_act(st, tm, "pass", -1, {"player": 1})["error"],
		"not_your_turn", "非当前玩家被拒")

	# 对手单位
	_eq(_act(st, tm, "move", foes, {"to": [0, 0]})["error"],
		"not_your_unit", "对手单位不能驱使")

	# 不存在的单位
	_eq(_act(st, tm, "move", 99999, {"to": [0, 0]})["error"],
		"no_such_unit", "不存在的单位被拒")

	# 非行动阶段（准备阶段）
	var c2 := _mk()
	var st2: BattleState = c2.st
	var tm2: TurnManager = c2.tm
	var u: int = st2.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	st2.phase = BattleState.Phase.PREPARE
	_eq(_act(st2, tm2, "move", u, {"to": [0, 0]})["error"],
		"not_action_phase", "非行动阶段被拒")


func _bad_args() -> void:
	_section = "r4_bad_args"

	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var u: int = st.spawn_unit("golden_treant", 0, Vector2i(0, 1))

	_eq(_act(st, tm, "move", u, {})["error"], "bad_args", "缺 to 被拒")
	_eq(_act(st, tm, "move", u, {"to": "0,0"})["error"], "bad_args", "to 非数组被拒")
	_eq(_act(st, tm, "move", u, {"to": [0]})["error"], "bad_args", "to 长度错被拒")
	_eq(_act(st, tm, "move", u, {"to": [0, 1, 2]})["error"], "bad_args", "to 三元组被拒")
	_eq(_act(st, tm, "move", u, {"to": ["0", "0"]})["error"], "bad_args", "to 元素非数被拒")
	_eq(_act(st, tm, "nonsense", u, {})["error"], "bad_args", "未知动作类型被拒")

	# 以上全部失败后，序号与 AP 都未被消耗
	_eq(st.next_seq, 1, "连续失败不推进序号")
	_eq(tm.current_action_points(), 3, "连续失败不扣 AP")


# ---------------------------------------------------------------- 放弃 / 结束回合

func _pass_action() -> void:
	_section = "r4_pass"

	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var u: int = st.spawn_unit("golden_treant", 0, Vector2i(0, 1))

	var r := _act(st, tm, "pass", -1)
	_ok(r["ok"], "放弃行动点成功")
	_eq(tm.current_action_points(), 2, "放弃消耗 1 AP")
	_ok(not st.units[u].has_moved, "放弃不打单位标记")
	_eq(st.next_seq, 2, "放弃推进序号")

	_act(st, tm, "pass", -1)
	_act(st, tm, "pass", -1)
	_eq(tm.current_action_points(), 0, "AP 耗尽")
	_eq(_act(st, tm, "pass", -1)["error"], "no_action_points", "无 AP 时不能再放弃")


func _end_turn() -> void:
	_section = "r4_end_turn"

	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var u: int = st.spawn_unit("golden_treant", 0, Vector2i(0, 1))

	_act(st, tm, "move", u, {"to": [0, 0]})
	_eq(tm.current_action_points(), 2, "结束前剩 2 AP")

	var r := _act(st, tm, "end_turn", -1)
	_ok(r["ok"], "结束回合成功（错误：%s）" % r["error"])
	_eq(st.current_player, 1, "回合推进到玩家 1")
	_eq(st.turn_number, 2, "已进入第 2 回合")
	_eq(tm.current_action_points(), 3, "新玩家 AP 重置为 3")
	_ok(st.units[u].has_moved, "结束回合不清上家单位的标记（P8：只清新玩家）")
	_eq(st.next_seq, 3, "结束回合也推进序号")
	_ok(r["events"][0]["type"] == "turn_end", "产生 turn_end 事件")

	# 转回自己回合时才清：这是 has_moved 的完整生命周期
	_act(st, tm, "end_turn", -1)
	_eq(st.current_player, 0, "回合轮回玩家 0")
	_ok(not st.units[u].has_moved, "回到自己回合后标记被清")

	# 上家的标记在对手回合内必须保留（P8 回归的第二道保险）
	var c2 := _mk()
	var st2: BattleState = c2.st
	var tm2: TurnManager = c2.tm
	var v: int = st2.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	var w: int = st2.spawn_unit("golden_treant", 1, Vector2i(0, -1))
	_act(st2, tm2, "move", v, {"to": [0, 0]})
	st2.units[w].has_moved = true
	_act(st2, tm2, "end_turn", -1)
	_ok(st2.units[v].has_moved, "玩家 0 的移动标记在玩家 1 回合仍在")
	_ok(not st2.units[w].has_moved, "玩家 1 的标记在新回合被清")


# ---------------------------------------------------------------- 胜负接线

func _victory() -> void:
	_section = "r4_victory"

	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	_ok(not st.game_over, "开局未结束")

	st.units[c.b1].hp = 0
	var r := _act(st, tm, "pass", -1)
	_ok(r["ok"], "主将阵亡后该动作本身仍结算")
	_ok(st.game_over, "主将阵亡 → 对局结束")
	_eq(st.winner, 0, "2 人局胜者为玩家 0")

	var last: Dictionary = r["events"][r["events"].size() - 1]
	_eq(last["type"], "game_over", "最后一条事件是 game_over")
	_eq(last["loser"], 1, "game_over 事件记录了败者")

	_eq(_act(st, tm, "pass", -1)["error"], "not_action_phase", "结束后拒绝一切动作")
	_eq(_act(st, tm, "end_turn", -1)["error"], "not_action_phase", "结束后拒绝结束回合")

	# 主将尚未部署时不能把「还没放上去」误判成阵亡
	var st2 := BattleState.new(7)
	st2.add_player(UnitData.RACE_DRAGON)
	st2.add_player(UnitData.RACE_ELF)
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()
	var r2 := _act(st2, tm2, "pass", -1)
	_ok(r2["ok"], "无主将时 pass 仍可用")
	_ok(not st2.game_over, "主将未部署不判负")


# ---------------------------------------------------------------- 确定性

func _determinism() -> void:
	_section = "r4_determinism"

	var snaps: Array = []
	for run in 2:
		var c := _mk(1234)
		var st: BattleState = c.st
		var tm: TurnManager = c.tm
		var u: int = st.spawn_unit("golden_treant", 0, Vector2i(0, 1))
		_act(st, tm, "move", u, {"to": [0, 0]})
		_act(st, tm, "pass", -1)
		_act(st, tm, "end_turn", -1)
		snaps.append("%s|%d|%d|%d|%d" % [str(st.units[u].position), st.current_player,
			st.turn_number, st.next_seq, st.players[0]["action_points"]])
	_eq(snaps[0], snaps[1], "同一动作序列两次推演结果一致")


# ---------------------------------------------------------------- 攻击（R4.2）

func _attack_basics() -> void:
	_section = "r4_attack"
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var atk: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))
	var tgt: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	var tgt_hp: int = st.units[tgt].hp

	var r := _act(st, tm, "attack", atk, {"target": tgt})
	_ok(r["ok"], "合法攻击成功（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "攻击消耗 1 AP")
	_ok(st.units[atk].has_attacked, "攻击后打 has_attacked 标记")
	_eq(st.next_seq, 2, "成功后序号 +1")
	_eq(r["events"][0]["type"], "dice", "第一条事件是 dice")
	_eq(r["events"][1]["type"], "damaged", "第二条事件是 damaged")
	var hits: int = r["events"][0]["hits"]
	_eq(st.units[tgt].hp, tgt_hp - hits, "目标掉血 = 命中数")

	# 同单位二次攻击被拒
	var r2 := _act(st, tm, "attack", atk, {"target": tgt})
	_eq(r2["error"], "already_attacked", "同单位二次攻击被拒")
	_eq(tm.current_action_points(), 2, "被拒不扣 AP")
	_eq(st.next_seq, 2, "被拒不推进序号")


func _attack_gates() -> void:
	_section = "r4_attack_gates"
	# AP 耗尽
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var atk: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))
	var tgt: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	_act(st, tm, "pass", -1)
	_act(st, tm, "pass", -1)
	_act(st, tm, "pass", -1)
	_eq(tm.current_action_points(), 0, "AP 耗尽")
	var r_ap := _act(st, tm, "attack", atk, {"target": tgt})
	_eq(r_ap["error"], "no_action_points", "AP 耗尽时攻击被拒")
	_ok(not st.units[atk].has_attacked, "被拒不打标记")

	# 射程外 / 打友军 / 打隐匿
	var c2 := _mk()
	var st2: BattleState = c2.st
	var tm2: TurnManager = c2.tm
	var atk2: int = st2.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))
	var far: int = st2.spawn_unit("golden_treant", 1, Vector2i(2, 0))
	_eq(_act(st2, tm2, "attack", atk2, {"target": far})["error"], "invalid_target", "射程外目标被拒")
	_eq(tm2.current_action_points(), 3, "射程外不扣 AP")
	var ally: int = st2.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	_eq(_act(st2, tm2, "attack", atk2, {"target": ally})["error"], "invalid_target", "打友军被拒")
	var inv: int = st2.spawn_unit("golden_treant", 1, Vector2i(0, -1))
	st2.units[inv].add_status(UnitInstance.STATUS_INVISIBLE, -1)
	_eq(_act(st2, tm2, "attack", atk2, {"target": inv})["error"], "invalid_target", "隐匿单位不可被选中")


func _attack_zero_hit() -> void:
	_section = "r4_attack_zerohit"
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	# 建筑攻击力 0 → 不能发起攻击
	var atk: int = st.spawn_unit("space_portal", 0, Vector2i(0, 0))
	var tgt: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	var tgt_hp: int = st.units[tgt].hp
	var r := _act(st, tm, "attack", atk, {"target": tgt})
	_ok(not r["ok"], "攻击力 0 的建筑不能发起攻击（错误：%s）" % r["error"])
	_eq(st.units[tgt].hp, tgt_hp, "目标不掉血")


func _attack_kill() -> void:
	_section = "r4_attack_kill"
	# 攻击力 3 打 1 血主将：遍历种子直到命中击杀（确定性，无裸随机）
	for seed in range(80):
		var c := _mk(seed)
		var st: BattleState = c.st
		var tm: TurnManager = c.tm
		st.units[c.b1].hp = 1
		var atk: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, -3))
		var r := _act(st, tm, "attack", atk, {"target": c.b1})
		if not r["ok"]:
			continue
		var died := false
		var kill_charge := false
		var boss_id := int(st.players[0]["boss_id"])
		for e in r["events"]:
			if e.get("type") == "died":
				died = true
			if e.get("type") == "charged" and bool(e.get("kill", false)) and int(e.get("unit", -1)) == boss_id:
				kill_charge = true
		if died:
			_ok(true, "击杀产生 died 事件（seed=%d）" % seed)
			_ok(kill_charge, "击杀敌方 → 给击杀方主将补发 charged(kill) 事件（★ 以前静默无提示）")
			_ok(st.game_over, "击杀主将 → 对局结束")
			_eq(st.winner, 0, "2 人局胜者玩家 0")
			var last: Dictionary = r["events"][r["events"].size() - 1]
			_eq(last["type"], "game_over", "最后一条事件是 game_over")
			return
	_ok(false, "80 颗种子内未找到击杀")


func _attack_invisible_break() -> void:
	_section = "r4_attack_invisible"
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var atk: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))
	var tgt: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	st.units[atk].add_status(UnitInstance.STATUS_INVISIBLE, -1)
	_ok(st.units[atk].has_status(UnitInstance.STATUS_INVISIBLE), "攻击前处于隐匿")
	_act(st, tm, "attack", atk, {"target": tgt})
	_ok(not st.units[atk].has_status(UnitInstance.STATUS_INVISIBLE), "攻击后解除隐匿")


# ---------------------------------------------------------------- 技能（R4.3）

func _skill_basics() -> void:
	_section = "r4_skill"
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var t_id: int = st.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	var t: UnitInstance = st.units[t_id]
	var hp0 := t.hp

	var r := _act(st, tm, "skill", t_id, {"skill": "treant_sap"})
	_ok(r["ok"], "合法技能成功（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "技能消耗 1 AP（来自元数据）")
	_eq(t.hp, hp0 - 1, "叶木降林消耗 1❤")
	_eq(t.charges, 1, "叶木降林获得 1○")
	_ok(t.has_used_skill, "技能成功打 has_used_skill")
	_eq(st.next_seq, 2, "成功后序号 +1")
	_ok(r["events"].size() > 0 and r["events"][0]["type"] == "skill", "产生 skill 事件")

	var r2 := _act(st, tm, "skill", t_id, {"skill": "treant_sap"})
	_eq(r2["error"], "already_used_skill", "同单位第二次技能被拒")
	_eq(tm.current_action_points(), 2, "被拒不扣 AP")
	_eq(st.next_seq, 2, "被拒不推进序号")


func _skill_gates() -> void:
	_section = "r4_skill_gates"

	# 未知技能 / 不是本单位的技能
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var trex_id: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))
	var rex: UnitInstance = st.units[trex_id]
	rex.charges = 1
	_eq(_act(st, tm, "skill", trex_id, {"skill": "no_such_skill"})["error"],
		"invalid_skill", "未知技能被拒")
	_eq(_act(st, tm, "skill", trex_id, {"skill": "treant_sap"})["error"],
		"invalid_skill", "非本单位技能被拒")
	_ok(not rex.has_used_skill, "被拒的技能不占名额")
	_eq(tm.current_action_points(), 3, "被拒的技能不扣 AP")

	# 充能不足 → Skills.can_use 拦截
	rex.charges = 0
	st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	var r3 := _act(st, tm, "skill", trex_id, {"skill": "trex_bite", "args": {"target": st.get_unit_at(Vector2i(1, 0)).id}})
	_eq(r3["error"], "cannot_use_skill", "充能不足被拒")
	_eq(tm.current_action_points(), 3, "充能不足不扣 AP")
	_ok(not rex.has_used_skill, "充能不足不占名额")

	# AP 耗尽
	var c2 := _mk()
	var st2: BattleState = c2.st
	var tm2: TurnManager = c2.tm
	var sap_id: int = st2.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	_act(st2, tm2, "pass", -1)
	_act(st2, tm2, "pass", -1)
	_act(st2, tm2, "pass", -1)
	var r4 := _act(st2, tm2, "skill", sap_id, {"skill": "treant_sap"})
	_eq(r4["error"], "no_action_points", "AP 耗尽时技能被拒")

	# 晕眩
	var c3 := _mk()
	var st3: BattleState = c3.st
	var tm3: TurnManager = c3.tm
	var stun_id: int = st3.spawn_unit("golden_treant", 0, Vector2i(0, 1))
	st3.units[stun_id].add_status(UnitInstance.STATUS_STUN, 1)
	_eq(_act(st3, tm3, "skill", stun_id, {"skill": "treant_sap"})["error"],
		"unit_stunned", "晕眩单位不能发动技能")


## args 过线：省略 args、Vector2i 不能用、方向/落点用数组、单位用 instance_id。
func _skill_args() -> void:
	_section = "r4_skill_args"

	# 践踏：dest 用 [q, r] 数组
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var rex_id: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 1))
	var rex: UnitInstance = st.units[rex_id]
	rex.charges = 1
	var r := _act(st, tm, "skill", rex_id, {"skill": "trex_trample", "args": {"dest": [2, 1]}})
	_ok(r["ok"], "践踏按数组落点成功（错误：%s）" % r["error"])
	_eq(rex.position, Vector2i(2, 1), "践踏后到达目标格")

	# 双管齐下：dir 用数组
	var c2 := _mk()
	var st2: BattleState = c2.st
	var tm2: TurnManager = c2.tm
	var p_id: int = st2.spawn_unit("wind_pterosaur", 0, Vector2i(0, 1))
	st2.units[p_id].charges = 1
	var r2 := _act(st2, tm2, "skill", p_id, {"skill": "pterosaur_double",
		"args": {"dir1": [1, 0], "dir2": [0, 1]}})
	_ok(r2["ok"], "双管齐下按数组方向成功（错误：%s）" % r2["error"])

	# 非法 args：落点不是数组
	var c3 := _mk()
	var st3: BattleState = c3.st
	var tm3: TurnManager = c3.tm
	var rex3: int = st3.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 1))
	st3.units[rex3].charges = 1
	_eq(_act(st3, tm3, "skill", rex3, {"skill": "trex_trample", "args": {"dest": "x"}})["error"],
		"bad_args", "落点类型错误被拒")
	_eq(tm3.current_action_points(), 3, "参数错误不扣 AP")
	_ok(not st3.units[rex3].has_used_skill, "参数错误不占名额")


## 技能自身校验失败（目标不相邻）→ 不扣 AP / ○、不占名额、不推进 seq、不消耗 RNG。
func _skill_no_effect() -> void:
	_section = "r4_skill_failed"
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var rex_id: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 1))
	var rex: UnitInstance = st.units[rex_id]
	rex.charges = 2
	var far_id: int = st.spawn_unit("golden_treant", 1, Vector2i(4, 1))

	var rng_before: int = st.rng.state
	var r := _act(st, tm, "skill", rex_id, {"skill": "trex_bite", "args": {"target": far_id}})
	_eq(r["error"], "skill_failed", "目标不相邻 → 失败")
	_eq(rex.charges, 2, "失败不扣充能")
	_eq(tm.current_action_points(), 3, "失败不扣 AP")
	_ok(not rex.has_used_skill, "失败不占技能名额")
	_eq(st.next_seq, 1, "失败不推进序号")
	_eq(st.rng.state, rng_before, "失败不消耗 RNG")


## 技能造成的击杀也要落到 events 上（自爆迅龙自爆、死亡结算在技能内部）。
func _skill_death_events() -> void:
	_section = "r4_skill_death"
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	var raptor_id: int = st.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 1))
	var neighbour_id: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 1))
	var nhp: int = st.units[neighbour_id].hp
	var r := _act(st, tm, "skill", raptor_id, {"skill": "raptor_explode"})
	_ok(r["ok"], "自爆成功（错误：%s）" % r["error"])
	_ok(not st.units.has(raptor_id), "自爆后自身离场")
	_eq(st.units[neighbour_id].hp, nhp - 1, "引燃伤害相邻单位")
	var died_ids: Array = []
	for ev in r["events"]:
		if ev["type"] == "died":
			died_ids.append(ev["target"])
	_ok(died_ids.has(raptor_id), "自爆产生 died 事件")


# ---------------------------------------------------------------- 汇总

func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("R4 全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
