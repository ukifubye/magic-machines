extends SceneTree
## 评审（2026-12-19）P0 修复回归：
##   1. 生产 / 召唤的落点数组里有重复格 → 必须拒绝，不能让两个单位占同一格；
##   2. 落点经 JSON 往返（整数变 float）后含义不变，双方推演一致；
##   3. 待抵消响应指向已死亡 / 不存在的法师 → 不得卡死对局；
##   4. 动作字段类型错误（字典 / 数组 / null）→ 干净拒绝，不抛脚本错误、不绕过序号校验。
## 运行：godot --headless --path . --script res://tests/test_p0_fixes.gd

const BattleState = preload("res://src/core/battle_state.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const Skills = preload("res://src/core/skills.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_duplicate_positions()
	_json_positions()
	_stale_pending_block()
	_malformed_fields()
	print("P0 修复：通过 %d / 失败 %d" % [_pass, _fail])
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


func _act(st, tm, type: String, actor, extra := {}) -> Dictionary:
	var a := {"seq": st.next_seq, "player": st.current_player, "type": type, "actor": actor}
	a.merge(extra, true)
	return ActionLayer.apply_action(st, tm, a)


func _duplicate_positions() -> void:
	# 工厂生产：两个落点相同
	var st: BattleState = _mk()[0]
	var fac: UnitInstance = st.units[st.spawn_unit("heat_factory", 0, Vector2i(0, 0))]
	fac.charges = 2
	var n := st.units.size()
	var r := Skills.use_skill(fac, "factory_produce", st, {"amount": 2, "positions": [[1, 0], [1, 0]]})
	_ok(not r["ok"], "生产：重复落点必须被拒绝")
	_ok(st.units.size() == n, "生产：被拒后单位数不变")
	_ok(fac.charges == 2 and not fac.has_used_skill, "生产：被拒不扣○、不占名额")
	r = Skills.use_skill(fac, "factory_produce", st, {"amount": 2, "positions": [[1, 0], [0, 1]]})
	_ok(r["ok"] and st.units.size() == n + 2, "生产：两个不同落点正常")

	# 德鲁伊召唤：Vector2i 形式的重复落点
	var st2: BattleState = _mk()[0]
	var druid: UnitInstance = st2.units[st2.spawn_unit("druid", 0, Vector2i(0, 0))]
	druid.charges = 2
	var n2 := st2.units.size()
	var r2 := Skills.use_skill(druid, "druid_summon", st2, {"amount": 2, "positions": [Vector2i(1, 0), Vector2i(1, 0)]})
	_ok(not r2["ok"], "召唤：重复落点必须被拒绝")
	_ok(st2.units.size() == n2 and druid.charges == 2, "召唤：被拒后状态不变")

	# 拒绝后快照必须仍可往返
	_ok(BattleState.from_dict(st2.to_dict()) != null, "拒绝后快照仍可恢复")


func _json_positions() -> void:
	var st: BattleState = _mk()[0]
	var fac: UnitInstance = st.units[st.spawn_unit("heat_factory", 0, Vector2i(0, 0))]
	fac.charges = 1
	# 经 JSON 往返：整数变 float，落点含义必须不变
	var args = JSON.parse_string(JSON.stringify({"amount": 1, "positions": [[-1, 1]]}))
	var r := Skills.use_skill(fac, "factory_produce", st, args)
	_ok(r["ok"], "JSON 往返后的落点被接受")
	_ok(st.has_unit_at(Vector2i(-1, 1)), "单位落在指定格 (-1,1)，而不是自动选的格")
	_ok(not st.has_unit_at(Vector2i(1, 0)), "没有落到默认邻格 (1,0)")


func _stale_pending_block() -> void:
	var pair := _mk()
	var st: BattleState = pair[0]
	var tm: TurnManager = pair[1]
	st.pending_block = [{"unit_id": 9999, "damage": 2}]    # 指向不存在的法师
	var r := _act(st, tm, "end_turn", -1)
	_ok(r["ok"], "待抵消的法师已不存在：普通动作仍可执行 " + str(r.get("error", "")))
	_ok(st.pending_block.is_empty(), "失效的待抵消状态被清除")

	# 法师还在但已死亡（hp<=0 尚未移除的中间态）
	var pair2 := _mk()
	var st2: BattleState = pair2[0]
	var tm2: TurnManager = pair2[1]
	var mage: UnitInstance = st2.units[st2.spawn_unit("high_elf_mage", 1, Vector2i(2, -3))]
	st2.pending_block = [{"unit_id": mage.id, "damage": 1}]
	mage.hp = 0
	var r2 := _act(st2, tm2, "end_turn", -1)
	_ok(r2["ok"], "待抵消的法师已死亡：普通动作仍可执行 " + str(r2.get("error", "")))

	# 正常的待抵消仍然生效：法师活着时普通动作被拦
	var pair3 := _mk()
	var st3: BattleState = pair3[0]
	var tm3: TurnManager = pair3[1]
	var mage3: UnitInstance = st3.units[st3.spawn_unit("high_elf_mage", 1, Vector2i(2, -3))]
	st3.pending_block = [{"unit_id": mage3.id, "damage": 1}]
	var r3 := _act(st3, tm3, "end_turn", -1)
	_ok(not r3["ok"] and r3["error"] == "pending_block", "法师活着：仍只接受 block / skip_block")


func _malformed_fields() -> void:
	var bads: Array = [{}, [], null]
	for bad in bads:
		var pair := _mk()
		var st: BattleState = pair[0]
		var tm: TurnManager = pair[1]
		var lord_id: int = st.players[0]["boss_id"]
		var seq_before: int = st.next_seq
		var a := {"seq": bad, "player": 0, "type": "pass"}
		var r := ActionLayer.apply_action(st, tm, a)
		_ok(r.get("ok", true) == false, "seq 类型错误被拒绝：" + str(bad))
		_ok(st.next_seq == seq_before, "seq 类型错误：序号不推进")
		a = {"seq": st.next_seq, "player": bad, "type": "pass"}
		r = ActionLayer.apply_action(st, tm, a)
		_ok(r.get("ok", true) == false, "player 类型错误被拒绝：" + str(bad))
		a = {"seq": st.next_seq, "player": 0, "type": "move", "actor": bad, "to": [0, 3]}
		r = ActionLayer.apply_action(st, tm, a)
		_ok(r.get("ok", true) == false, "actor 类型错误被拒绝：" + str(bad))
		a = {"seq": st.next_seq, "player": 0, "type": "attack", "actor": lord_id, "target": bad}
		r = ActionLayer.apply_action(st, tm, a)
		_ok(r.get("ok", true) == false, "target 类型错误被拒绝：" + str(bad))
		a = {"seq": st.next_seq, "player": 0, "type": "skill", "actor": lord_id, "skill": "lord_roar", "args": {"amount": bad}}
		r = ActionLayer.apply_action(st, tm, a)
		_ok(r.get("ok", true) == false, "args.amount 类型错误被拒绝：" + str(bad))
		_ok(st.next_seq == seq_before, "一连串坏动作之后序号仍未推进")
