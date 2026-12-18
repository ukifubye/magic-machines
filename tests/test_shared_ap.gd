extends SceneTree
## 共享行动点（群狼共舞 / 联合作战 / 幻象分身）：同组同类动作本回合只付一次 AP，
## 之后同组其他单位各自行动（落点 / 目标各不相同）不再扣点。
## 运行：godot --headless --path . --script res://tests/test_shared_ap.gd

const BattleState = preload("res://src/core/battle_state.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Game = preload("res://src/core/game.gd")
const Rules = preload("res://src/core/rules.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_move()
	_attack()
	_isolation()
	_reset_and_save()
	_raptor()
	_prince()
	print("共享行动点：通过 %d / 失败 %d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _ok(c: bool, m: String) -> void:
	if c:
		_pass += 1
	else:
		_fail += 1
		print("  ✗ ", m)


func _mk() -> Array:
	var st := BattleState.new(7)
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


func _move() -> void:
	var c := _mk()
	var st: BattleState = c[0]
	var tm: TurnManager = c[1]
	st.current_player = 0   # 玩家 0 = 龙；狼灵只看 owner，不校验种族
	var w1: int = st.spawn_unit("wolf_spirit", 0, Vector2i(-2, 0))
	var w2: int = st.spawn_unit("wolf_spirit", 0, Vector2i(2, 0))
	var w3: int = st.spawn_unit("wolf_spirit", 0, Vector2i(0, 1))
	var ap0: int = tm.current_action_points()
	var r := _act(st, tm, "move", w1, {"to": [-2, 1]})
	_ok(r["ok"], "狼 1 移动成功 " + r["error"])
	_ok(tm.current_action_points() == ap0 - 1, "第一只狼移动扣 1 AP")
	r = _act(st, tm, "move", w2, {"to": [2, -1]})   # 与狼 1 位移不同
	_ok(r["ok"], "狼 2 各自移动成功 " + r["error"])
	r = _act(st, tm, "move", w3, {"to": [0, 2]})
	_ok(r["ok"], "狼 3 各自移动成功 " + r["error"])
	_ok(tm.current_action_points() == ap0 - 1, "三只狼移动合计只扣 1 AP")
	r = _act(st, tm, "move", w1, {"to": [-2, 2]})
	_ok(r["error"] == "already_moved", "同一只狼仍不能再移动")
	_ok(tm.current_action_points() == ap0 - 1, "被拒不扣 AP")
	var g := Game.new(st, tm)
	_ok(not g.available_for(w1)["move"].size() > 0, "已移动的狼没有移动选项")


func _attack() -> void:
	var c := _mk()
	var st: BattleState = c[0]
	var tm: TurnManager = c[1]
	var w1: int = st.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))
	var w2: int = st.spawn_unit("wolf_spirit", 0, Vector2i(2, 0))
	var e1: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	var e2: int = st.spawn_unit("golden_treant", 1, Vector2i(3, 0))
	var ap0: int = tm.current_action_points()
	var r := _act(st, tm, "attack", w1, {"target": e1})
	_ok(r["ok"], "狼 1 攻击成功 " + r["error"])
	_ok(tm.current_action_points() == ap0 - 1, "第一只狼攻击扣 1 AP")
	r = _act(st, tm, "attack", w2, {"target": e2})
	_ok(r["ok"], "狼 2 攻击另一目标成功 " + r["error"])
	_ok(tm.current_action_points() == ap0 - 1, "两只狼各自攻击合计 1 AP")
	# 攻击与移动是两类动作，各付一次
	var m := _act(st, tm, "move", w1, {"to": [0, 1]})
	_ok(m["ok"] and tm.current_action_points() == ap0 - 2, "移动另付 1 AP")


func _isolation() -> void:
	var c := _mk()
	var st: BattleState = c[0]
	var tm: TurnManager = c[1]
	var w: int = st.spawn_unit("wolf_spirit", 0, Vector2i(-2, 0))
	var other: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(2, 0))
	var ap0: int = tm.current_action_points()
	_act(st, tm, "move", w, {"to": [-2, 1]})
	var r := _act(st, tm, "move", other, {"to": [2, 1]})
	_ok(r["ok"] and tm.current_action_points() == ap0 - 2, "不同组单位不蹭 AP")
	# AP 耗尽时，无组单位被拒；同组仍可行动
	var w2: int = st.spawn_unit("wolf_spirit", 0, Vector2i(3, -1))
	st.players[0]["action_points"] = 0
	var r2 := _act(st, tm, "move", other, {"to": [2, 2]})
	_ok(not r2["ok"], "AP=0 时无组单位被拒")
	var r3 := _act(st, tm, "move", w2, {"to": [3, 0]})
	_ok(r3["ok"], "AP=0 但同组已付过，狼仍可移动 " + r3["error"])


func _reset_and_save() -> void:
	var c := _mk()
	var st: BattleState = c[0]
	var tm: TurnManager = c[1]
	var w1: int = st.spawn_unit("wolf_spirit", 0, Vector2i(-2, 0))
	var w2: int = st.spawn_unit("wolf_spirit", 0, Vector2i(2, 0))
	_act(st, tm, "move", w1, {"to": [-2, 1]})
	# 存档往返后「已付费」状态保留
	var st2 := BattleState.from_json(st.to_json())
	var tm2 := TurnManager.new(st2)
	_ok(st2.shared_paid(0, "wolf", "move"), "存档往返保留已付费标记")
	var r := _act(st2, tm2, "move", w2, {"to": [2, 1]})
	_ok(r["ok"] and tm2.current_action_points() == tm.current_action_points(), "读档后同组继续免费")
	# 结束回合两轮后标记已清
	_act(st, tm, "end_turn", -1)
	_act(st, tm, "end_turn", -1)
	_ok(not st.shared_paid(0, "wolf", "move"), "新回合标记清空")


func _raptor() -> void:
	var c := _mk()
	var st: BattleState = c[0]
	var tm: TurnManager = c[1]
	var r1: int = st.spawn_unit("self_destruct_raptor", 0, Vector2i(-3, 0))
	var r2: int = st.spawn_unit("self_destruct_raptor", 0, Vector2i(3, 0))
	var r3: int = st.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 2))
	var foe: int = st.spawn_unit("golden_treant", 1, Vector2i(-3, 1))
	var foe_hp: int = st.units[foe].hp
	var ap0: int = tm.current_action_points()
	# 联合作战：移动、攻击、技能三类各付一次
	var r := _act(st, tm, "move", r1, {"to": [-3, -1]})
	_ok(r["ok"] and tm.current_action_points() == ap0 - 1, "迅龙 1 移动扣 1 AP")
	r = _act(st, tm, "move", r2, {"to": [3, -1]})
	_ok(r["ok"] and tm.current_action_points() == ap0 - 1, "迅龙 2 各自移动免费 " + r["error"])
	r = _act(st, tm, "skill", r1, {"skill": "raptor_explode"})
	_ok(r["ok"] and tm.current_action_points() == ap0 - 2, "迅龙 1 自爆扣 1 AP " + r["error"])
	_ok(not st.units.has(r1), "迅龙 1 已引爆")
	r = _act(st, tm, "skill", r2, {"skill": "raptor_explode"})
	_ok(r["ok"] and tm.current_action_points() == ap0 - 2, "迅龙 2 自爆免费（联合作战含技能）" + r["error"])
	r = _act(st, tm, "skill", r3, {"skill": "raptor_explode"})
	_ok(r["ok"] and tm.current_action_points() == ap0 - 2, "迅龙 3 自爆免费 " + r["error"])
	_ok(st.units.has(foe) and st.units[foe].hp <= foe_hp, "引燃照常结算")


func _prince() -> void:
	var c := _mk()
	var st: BattleState = c[0]
	var tm: TurnManager = c[1]
	st.current_player = 1
	tm.begin_turn()
	var pr: int = st.spawn_unit("elf_prince", 1, Vector2i(0, 0))
	st.units[pr].charges = 2
	var ap0: int = tm.current_action_points()
	var r := _act(st, tm, "skill", pr, {"skill": "prince_mirror"})
	_ok(r["ok"], "幻象分身成功 " + r["error"])
	var ill := -1
	for u in st.units.values():
		if u.is_illusion:
			ill = u.id
	_ok(ill >= 0 and st.units[ill].hp == 1, "幻象 ❤1")
	_ok(tm.current_action_points() == ap0 - 1, "分身技能扣 1 AP")
	# 幻象不能被治疗到 1 点以上
	st.units[ill].heal(3)
	_ok(st.units[ill].hp == 1 and st.units[ill].max_hp() == 1, "幻象治疗不超过 ❤1")
	# 本体与幻象共享：各自移动 1 AP
	var ap1: int = tm.current_action_points()
	var pp: Vector2i = st.units[pr].position
	var ip: Vector2i = st.units[ill].position
	var dest_p := _free_neighbour(st, pp)
	r = _act(st, tm, "move", pr, {"to": [dest_p.x, dest_p.y]})
	_ok(r["ok"] and tm.current_action_points() == ap1 - 1, "本体移动 1 AP " + r["error"])
	var dest_i := _free_neighbour(st, ip)
	r = _act(st, tm, "move", ill, {"to": [dest_i.x, dest_i.y]})
	_ok(r["ok"] and tm.current_action_points() == ap1 - 1, "幻象移动免费 " + r["error"])
	# 攻击共享
	var foe: int = st.spawn_unit("golden_treant", 0, st.units[pr].position + Vector2i(1, 0))
	var foe2: int = st.spawn_unit("golden_treant", 0, st.units[ill].position + Vector2i(0, 1))
	var ap2: int = tm.current_action_points()
	r = _act(st, tm, "attack", pr, {"target": foe})
	_ok(r["ok"] and tm.current_action_points() == ap2 - 1, "本体攻击 1 AP " + r["error"])
	r = _act(st, tm, "attack", ill, {"target": foe2})
	_ok(r["ok"] and tm.current_action_points() == ap2 - 1, "幻象攻击免费 " + r["error"])
	# 本体阵亡 → 幻象消散
	st.units[pr].hp = 0
	Rules.on_unit_death(st, pr, 0)
	_ok(not st.units.has(ill), "本体阵亡幻象消散")
	# 狼的技能不蹭共享（卡面只写移动或攻击）
	_ok(not UnitData.share_allows("wolf", "skill") and not UnitData.share_allows("prince", "skill"), "狼 / 王子组不共享技能")


func _free_neighbour(st: BattleState, from: Vector2i) -> Vector2i:
	for d in HexGrid.DIRECTIONS:
		var c: Vector2i = from + d
		if HexGrid.is_in_radius(c) and not st.has_unit_at(c):
			return c
	return from
