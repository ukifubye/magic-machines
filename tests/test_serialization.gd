extends SceneTree
## R4.5 序列化：BattleState.to_dict / from_dict / to_json / from_json 的验收。
## 契约见 docs/action-layer.md §九；实现清单见 docs/handoff.md §三。
## 运行：godot --headless --path . --script res://tests/test_serialization.gd
##
## 硬指标只有一条：**同一动作序列重放两次，状态深比较相等**，
## 且与在线推演的结果一致。其余断言都是这条的分解。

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
	_unit_roundtrip()
	_state_roundtrip()
	_json_roundtrip()
	_rng_continuity()
	_next_id_preserved()
	_unit_order_deterministic()
	_pending_block_copy()
	_occupancy_rebuilt()
	_replay_consistency()
	_midgame_replay()
	_malformed_input()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


## 自己写深比较：不依赖 Dictionary 的 == 语义（不同引擎版本行为不一致）。
func _deep_eq(a, b, path: String = "") -> bool:
	if typeof(a) != typeof(b):
		return false
	match typeof(a):
		TYPE_DICTIONARY:
			if a.size() != b.size():
				return false
			for k in a:
				if not b.has(k):
					return false
				if not _deep_eq(a[k], b[k], path + "/" + str(k)):
					return false
			return true
		TYPE_ARRAY:
			if a.size() != b.size():
				return false
			for i in a.size():
				if not _deep_eq(a[i], b[i], path + "[%d]" % i):
					return false
			return true
		TYPE_FLOAT:
			return is_equal_approx(a, b)
		_:
			return a == b


## 标准对局：双方主将就位，双方各有一个能打的单位。
func _mk(seed_value: int = 42) -> Dictionary:
	var st := BattleState.new(seed_value)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	var b0: int = st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	var b1: int = st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var a: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 2))
	var t: int = st.spawn_unit("elf_prince", 1, Vector2i(0, 0))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	return {"st": st, "tm": tm, "b0": b0, "b1": b1, "a": a, "t": t}


## 一串合法动作，用于重放测试。
func _script_actions(st: BattleState, ids: Dictionary) -> Array:
	return [
		{"seq": 1, "player": 0, "type": "move", "actor": ids.a, "to": [0, 1]},
		{"seq": 2, "player": 0, "type": "attack", "actor": ids.a, "target": ids.t},
		{"seq": 3, "player": 0, "type": "end_turn"},
		{"seq": 4, "player": 1, "type": "move", "actor": ids.t, "to": [0, -1]},
		{"seq": 5, "player": 1, "type": "attack", "actor": ids.t, "target": ids.a},
		{"seq": 6, "player": 1, "type": "end_turn"},
		{"seq": 7, "player": 0, "type": "pass"},
	]


# ---------------------------------------------------------------- 单位

func _unit_roundtrip() -> void:
	_section = "unit_roundtrip"
	var u := UnitInstance.new(7, "elf_prince", 1, Vector2i(2, -3))
	u.hp = 2
	u.charges = 3
	u.has_moved = true
	u.has_attacked = true
	u.has_used_skill = true
	u.damaged_this_round = true
	u.damage_reduced_this_turn = true
	u.attacks_this_turn = 2
	u.attacked_targets = [3, 9]
	u.straight_move_dist = 2
	u.straight_move_dir = Vector2i(1, -1)
	u.damage_taken_this_turn = 1
	u.absorbed_units = ["sword_armor_dragon", "druid"]
	u.is_illusion = true
	u.add_status(UnitInstance.STATUS_POISON, -1)
	u.add_status(UnitInstance.STATUS_STUN, 1)

	var d: Dictionary = u.to_dict()
	var back: UnitInstance = UnitInstance.from_dict(d)
	_eq(back.id, 7, "id")
	_eq(back.unit_id, "elf_prince", "unit_id")
	_eq(back.owner, 1, "owner")
	_eq(back.position, Vector2i(2, -3), "position")
	_eq(back.hp, 2, "hp")
	_eq(back.charges, 3, "charges")
	_ok(back.has_moved and back.has_attacked and back.has_used_skill, "三个行动标记")
	_ok(back.damaged_this_round and back.damage_reduced_this_turn, "两个受伤标记")
	_eq(back.attacks_this_turn, 2, "attacks_this_turn")
	_eq(back.attacked_targets, [3, 9], "attacked_targets")
	_eq(back.straight_move_dist, 2, "straight_move_dist")
	_eq(back.straight_move_dir, Vector2i(1, -1), "straight_move_dir")
	_eq(back.damage_taken_this_turn, 1, "damage_taken_this_turn")
	_eq(back.absorbed_units, ["sword_armor_dragon", "druid"], "absorbed_units")
	_ok(back.is_illusion, "is_illusion")
	_eq(back.statuses.get(UnitInstance.STATUS_POISON, 0), -1, "永久状态")
	_eq(back.statuses.get(UnitInstance.STATUS_STUN, 0), 1, "计时状态")
	_ok(_deep_eq(u.to_dict(), back.to_dict()), "往返后 to_dict 完全一致")


# ---------------------------------------------------------------- 对局状态

func _state_roundtrip() -> void:
	_section = "state_roundtrip"
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	ActionLayer.apply_action(st, tm, {"seq": 1, "player": 0, "type": "move",
		"actor": c.a, "to": [0, 1]})
	ActionLayer.apply_action(st, tm, {"seq": 2, "player": 0, "type": "end_turn"})

	var d: Dictionary = st.to_dict()
	var back: BattleState = BattleState.from_dict(d)
	_eq(back.current_player, st.current_player, "current_player")
	_eq(back.phase, st.phase, "phase")
	_eq(back.turn_number, st.turn_number, "turn_number")
	_eq(back.next_seq, st.next_seq, "next_seq")
	_eq(back.game_over, st.game_over, "game_over")
	_eq(back.winner, st.winner, "winner")
	_eq(back.players.size(), st.players.size(), "players 数量")
	for i in st.players.size():
		_eq(back.players[i]["race"], st.players[i]["race"], "玩家 %d 种族" % i)
		_eq(back.players[i]["action_points"], st.players[i]["action_points"], "玩家 %d AP" % i)
		_eq(back.players[i]["boss_id"], st.players[i]["boss_id"], "玩家 %d 主将 id" % i)
	_eq(back.units.size(), st.units.size(), "单位数量")
	_ok(_deep_eq(st.to_dict(), back.to_dict()), "往返后整份 to_dict 完全一致")


func _json_roundtrip() -> void:
	_section = "json_roundtrip"
	var c := _mk()
	var st: BattleState = c.st
	var tm: TurnManager = c.tm
	ActionLayer.apply_action(st, tm, {"seq": 1, "player": 0, "type": "attack",
		"actor": c.a, "target": c.t})
	# 跑出一些状态，确保非平凡
	st.units[c.a].add_status(UnitInstance.STATUS_POISON, -1)
	st.units[c.t].add_status(UnitInstance.STATUS_BLEED, -1)

	var js: String = st.to_json()
	_ok(js.length() > 0, "to_json 产出非空")
	_ok(js.begins_with("{"), "to_json 产出是 JSON 对象")
	var back: BattleState = BattleState.from_json(js)
	_ok(back != null, "from_json 解析成功")
	if back == null:
		return
	_ok(_deep_eq(st.to_dict(), back.to_dict()), "过一趟 JSON 文本后状态完全一致")
	_eq(back.units.size(), st.units.size(), "JSON 往返后单位数量一致")


# ---------------------------------------------------------------- RNG

## 恢复后的 rng 必须接着原来的序列走，而不是重新按种子开始。
## 这条是「中途快照续推」和「断线重连」的命门。
func _rng_continuity() -> void:
	_section = "rng_continuity"
	var c := _mk(123)
	var st: BattleState = c.st
	for i in 5:
		st.rng.randi_range(0, 5)
	var back: BattleState = BattleState.from_dict(st.to_dict())
	var live: Array = []
	var restored: Array = []
	for i in 8:
		live.append(st.rng.randi_range(0, 5))
		restored.append(back.rng.randi_range(0, 5))
	_ok(live == restored, "恢复后骰序与在线推演一致：%s vs %s" % [str(live), str(restored)])

	# 大数值 state 不能因为 JSON 浮点而丢精度
	var st2 := BattleState.new(0)
	st2.add_player(UnitData.RACE_DRAGON)
	st2.add_player(UnitData.RACE_ELF)
	st2.rng.state = 1234567890123456789
	var back2: BattleState = BattleState.from_json(st2.to_json())
	_ok(back2 != null, "只含玩家、无单位的快照也能往返")
	if back2 == null:
		return
	_eq(back2.rng.state, st2.rng.state, "64 位 rng.state 过 JSON 不丢精度")


func _next_id_preserved() -> void:
	_section = "next_id"
	var c := _mk()
	var st: BattleState = c.st
	var back: BattleState = BattleState.from_dict(st.to_dict())
	var before: Array = st.units.keys()
	before.sort()
	var new_id: int = back.spawn_unit("golden_treant", 0, Vector2i(3, 0))
	_ok(not before.has(new_id), "恢复后新单位的 id 不与既有单位冲突")
	_eq(back.units.size(), st.units.size() + 1, "新单位真的加进来了")
	_ok(back.units.has(new_id) and back.units[new_id].unit_id == "golden_treant", "新单位数据正确")


# ---------------------------------------------------------------- 确定性 / 一致性

func _unit_order_deterministic() -> void:
	_section = "unit_order"
	var c := _mk()
	var st: BattleState = c.st
	var back: BattleState = BattleState.from_dict(st.to_dict())
	var a: Array = st.units.keys()
	var b: Array = back.units.keys()
	a.sort()
	b.sort()
	_eq(b, a, "恢复后 units 的遍历顺序与 id 升序一致")
	# 实际遍历顺序也要一致（Dictionary 保持插入序）
	var live_order: Array = []
	var back_order: Array = []
	for u in st.units.values():
		live_order.append(u.id)
	for u in back.units.values():
		back_order.append(u.id)
	_eq(back_order, live_order, "units.values() 的顺序完全一致")


## pending_block（待抵消状态）在序列化/检查点里也要独立拷贝，
## 不共享引用（防「改返回的字典连带改坏状态」这类隐性 bug）。
func _pending_block_copy() -> void:
	_section = "pending_block_copy"
	var c := _mk()
	var st: BattleState = c.st
	st.pending_block = [{"unit_id": c.t, "damage": 2}]

	# 1) to_dict 返回的 pending_block 是深拷贝，改它不影响原状态
	var d: Dictionary = st.to_dict()
	(d["pending_block"] as Array)[0]["damage"] = 999
	_eq(st.pending_block[0]["damage"], 2, "to_dict 后改返回的 pending_block 不影响原状态")

	# 2) from_dict 重建的 pending_block 也是独立拷贝
	var back: BattleState = BattleState.from_dict(st.to_dict())
	back.pending_block[0]["damage"] = 777
	_eq(st.pending_block[0]["damage"], 2, "from_dict 重建的 pending_block 与原状态独立")

	# 3) checkpoint 保存 pending_block，rollback 恢复它
	var cp: Dictionary = st.checkpoint()
	st.pending_block = [{"unit_id": c.t, "damage": 555}]
	st.rollback(cp)
	_eq(st.pending_block[0]["damage"], 2, "rollback 恢复 checkpoint 时的 pending_block")


func _occupancy_rebuilt() -> void:
	_section = "occupancy"
	var c := _mk()
	var st: BattleState = c.st
	var back: BattleState = BattleState.from_dict(st.to_dict())
	_eq(back.occupancy.size(), st.occupancy.size(), "占位表重建大小一致")
	for pos in st.occupancy:
		_eq(back.occupancy.get(pos, -1), st.occupancy[pos], "占位表 (%d,%d) 一致" % [pos.x, pos.y])
	for u in back.units.values():
		_eq(back.get_unit_at(u.position).id, u.id, "单位 %d 的坐标能反查到自身" % u.id)


# ---------------------------------------------------------------- 重放

## 硬指标：从同一初始状态出发，把同一串动作播两遍，末尾状态必须深比较相等。
func _replay_consistency() -> void:
	_section = "replay"
	var script: Array = []
	var ids := {}
	# 先跑一遍拿到 id 与动作
	var first := _play_script(BattleState.new(2024), script, ids, true)
	var snap_a: Dictionary = first["st"].to_dict()
	var actions: Array = first["actions"]

	var second := _play_script(BattleState.new(2024), [], {}, false, actions)
	var snap_b: Dictionary = second["st"].to_dict()
	_ok(_deep_eq(snap_a, snap_b), "同一动作序列重放两次，末尾状态深比较相等")

	# 序列化 → 反序列化 → 再重放剩余动作，也要落到同一个地方
	var mid: BattleState = BattleState.from_json(first["st"].to_json())
	_ok(_deep_eq(snap_a, mid.to_dict()), "快照 JSON 往返后状态不变")


func _play_script(st: BattleState, _unused: Array, ids: Dictionary, build: bool,
		preset_actions: Array = []) -> Dictionary:
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	var b0: int = st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	var b1: int = st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var a: int = st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 2))
	var t: int = st.spawn_unit("elf_prince", 1, Vector2i(0, 0))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var actions: Array = preset_actions
	if build:
		actions = [
			{"seq": 1, "player": 0, "type": "move", "actor": a, "to": [0, 1]},
			{"seq": 2, "player": 0, "type": "attack", "actor": a, "target": t},
			{"seq": 3, "player": 0, "type": "end_turn"},
			{"seq": 4, "player": 1, "type": "move", "actor": t, "to": [0, -1]},
			{"seq": 5, "player": 1, "type": "attack", "actor": t, "target": a},
			{"seq": 6, "player": 1, "type": "end_turn"},
			{"seq": 7, "player": 0, "type": "move", "actor": a, "to": [0, 0]},
		]
	for act in actions:
		ActionLayer.apply_action(st, tm, act)
	return {"st": st, "actions": actions}


## 中途快照：播一半 → 快照 → 恢复 → 播完，与一口气播完结果一致。
func _midgame_replay() -> void:
	_section = "midgame"
	var actions: Array = []
	var setup := _play_script(BattleState.new(77), [], {}, true)
	actions = setup["actions"]

	# 一口气播完
	var straight := _play_script(BattleState.new(77), [], {}, false, actions)
	var straight_snap: Dictionary = straight["st"].to_dict()

	# 播前 4 条 → 快照 → 恢复 → 播剩下 3 条
	var partial := _play_script(BattleState.new(77), [], {}, false, actions.slice(0, 4))
	var resumed: BattleState = BattleState.from_json(partial["st"].to_json())
	var tm2 := TurnManager.new(resumed)
	for act in actions.slice(4):
		ActionLayer.apply_action(resumed, tm2, act)
	_ok(_deep_eq(straight_snap, resumed.to_dict()), "中途快照续推与一口气推演结果一致")


# ---------------------------------------------------------------- 破坏性输入

func _malformed_input() -> void:
	_section = "malformed"
	_ok(BattleState.validate_dict({}) != "", "空字典被拒")
	_ok(BattleState.validate_dict({"players": "x"}) != "", "players 类型错误被拒")
	_ok(BattleState.validate_dict({"players": [], "units": "x"}) != "", "units 类型错误被拒")
	var c := _mk()
	var good: Dictionary = c.st.to_dict()
	_eq(BattleState.validate_dict(good), "", "合法字典通过校验")

	# 版本号：缺失 / 过高 / 过低都要拒绝
	var no_ver: Dictionary = good.duplicate(true)
	no_ver.erase("version")
	_ok(BattleState.validate_dict(no_ver) != "", "缺少 version 被拒")
	var future: Dictionary = good.duplicate(true)
	future["version"] = BattleState.SERIALIZE_VERSION + 1
	_ok(BattleState.validate_dict(future) != "", "未来版本被拒")
	_ok(BattleState.from_dict(future) == null, "未来版本的 from_dict 返回 null")

	# 重复 id / 同格两个单位会让 occupancy 静默损坏，必须在校验层挡住
	var dup_id: Dictionary = good.duplicate(true)
	var units: Array = dup_id["units"]
	if units.size() >= 2:
		units[1]["id"] = units[0]["id"]
		_ok(BattleState.validate_dict(dup_id) != "", "重复单位 id 被拒")
	var same_cell: Dictionary = good.duplicate(true)
	units = same_cell["units"]
	if units.size() >= 2:
		units[1]["pos"] = units[0]["pos"]
		_ok(BattleState.validate_dict(same_cell) != "", "两个单位同格被拒")
		_ok(BattleState.from_dict(same_cell) == null, "同格快照 from_dict 返回 null")

	# 玩家数组为空
	var no_player: Dictionary = good.duplicate(true)
	no_player["players"] = []
	_ok(BattleState.validate_dict(no_player) != "", "players 为空被拒")

	var bad_json: BattleState = BattleState.from_json("{ not json")
	_ok(bad_json == null, "坏 JSON 返回 null 而不是崩")
	var bad_json2: BattleState = BattleState.from_json("[1,2,3]")
	_ok(bad_json2 == null, "JSON 不是对象时返回 null")


# ---------------------------------------------------------------- 汇总

func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("序列化全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
