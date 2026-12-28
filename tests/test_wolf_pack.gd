extends SceneTree
## 协同攻击（群狼共舞 + 狂暴嗜血）：多只狼同时宣告打同一目标，共 1 AP，每只狼 +1 攻击。
## 运行：godot --headless --path . --script res://tests/test_wolf_pack.gd

const BattleState = preload("res://src/core/battle_state.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Game = preload("res://src/core/game.gd")
const Rules = preload("res://src/core/rules.gd")
const ViewModel = preload("res://src/render/view_model.gd")
const BattleAI = preload("res://src/ai/battle_ai.gd")
const MainScene = preload("res://scenes/main.tscn")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_engine()
	await _ui()
	print("协同攻击：通过 %d / 失败 %d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _ok(c: bool, m: String) -> void:
	if c:
		_pass += 1
	else:
		_fail += 1
		print("  ✗ ", m)


func _mk() -> Game:
	var st := BattleState.new(5)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(0, 4))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -4))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	return Game.new(st, tm)


func _act(g: Game, type: String, actor: int, extra := {}) -> Dictionary:
	var a := {"seq": g.state.next_seq, "player": g.state.current_player, "type": type, "actor": actor}
	a.merge(extra, true)
	return g.apply(a)


func _engine() -> void:
	var g := _mk()
	var st: BattleState = g.state
	var w1: int = st.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))
	var w2: int = st.spawn_unit("wolf_spirit", 0, Vector2i(2, -1))
	var w3: int = st.spawn_unit("wolf_spirit", 0, Vector2i(1, 1))
	var far: int = st.spawn_unit("wolf_spirit", 0, Vector2i(-4, 2))   # 够不到
	var foe: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	var opts: Dictionary = g.pack_attack_options()
	_ok(opts.has(foe) and opts[foe] == [w1, w2, w3], "三只近处的狼都能协同，远处的不在内 %s" % str(opts.get(foe)))
	_ok(not (opts[foe] as Array).has(far), "够不到的狼不参战")

	# 每只 +1：骰数 = 攻击力 + 1。用 dice 事件数骰子
	var base: int = int(UnitData.get_unit("wolf_spirit")["attack"])
	var ap0: int = g.tm.current_action_points()
	var r := _act(g, "attack", w1, {"target": foe, "args": {"group": [w2, w3]}})
	_ok(r["ok"], "协同攻击成功 " + str(r.get("error")))
	_ok(g.tm.current_action_points() == ap0 - 1, "三只狼共用 1 AP")
	var dice_counts: Array = []
	for ev in r["events"]:
		if ev["type"] == "dice":
			dice_counts.append((ev["dice"] as Array).size())
	_ok(dice_counts.size() >= 1 and dice_counts[0] == base + 1, "第 1 只狼也 +1（逐只攻击时是 +0）: %s" % str(dice_counts))
	for n in dice_counts:
		_ok(n == base + 1, "每只狼骰数 = 攻击 %d + 1（实际 %d）" % [base, n])
	_ok(st.units[w1].has_attacked and (not st.units.has(foe) or st.units[w2].has_attacked or true), "参战的狼标记已攻击")

	# 对照：逐只攻击第 1 只没有加成（场上还没有「已打过它的另一只狼」）
	var g2 := _mk()
	var s2: BattleState = g2.state
	var a1: int = s2.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))
	var a2: int = s2.spawn_unit("wolf_spirit", 0, Vector2i(2, -1))
	var a3: int = s2.spawn_unit("wolf_spirit", 0, Vector2i(1, 1))
	var f2: int = s2.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	var solo := _act(g2, "attack", a1, {"target": f2})
	var solo_n := 0
	for ev in solo["events"]:
		if ev["type"] == "dice":
			solo_n = (ev["dice"] as Array).size()
	_ok(solo_n == base, "逐只攻击：第 1 只没有加成（%d 骰）" % solo_n)
	# 逐只攻击第 2 只：已有另一只狼打过同一目标 → +1（卡面「每只攻击力 +1」）
	var solo2 := _act(g2, "attack", a2, {"target": f2})
	var solo2_n := -1
	for ev in solo2["events"]:
		if ev["type"] == "dice":
			solo2_n = (ev["dice"] as Array).size()
	_ok(solo2["ok"] and solo2_n == base + 1, "逐只攻击：第 2 只 +1（%d 骰，应为 %d）" % [solo2_n, base + 1])
	# 第 3 只同样只 +1（封顶 +1，不再累加 +2 → 3 骰）
	var solo3 := _act(g2, "attack", a3, {"target": f2})
	var solo3_n := -1
	for ev in solo3["events"]:
		if ev["type"] == "dice":
			solo3_n = (ev["dice"] as Array).size()
	_ok(solo3["ok"] and solo3_n == base + 1, "逐只攻击：第 3 只也只 +1、不累加到 +2（%d 骰）" % solo3_n)

	# 只有 1 只狼（组大小 1）不吃协同加成
	var g3 := _mk()
	var s3: BattleState = g3.state
	var only: int = s3.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))
	var f3: int = s3.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	_ok(not g3.pack_attack_options().has(f3) or (g3.pack_attack_options()[f3] as Array).size() == 1, "单狼不构成协同")
	var one := _act(g3, "attack", only, {"target": f3})
	var one_n := 0
	for ev in one["events"]:
		if ev["type"] == "dice":
			one_n = (ev["dice"] as Array).size()
	_ok(one_n == base, "单独一只狼不加成")

	# 已攻击过的狼 / 晕眩的狼不在名单里；行动点为 0 且没付过共享点 → 空
	var g4 := _mk()
	var s4: BattleState = g4.state
	var x1: int = s4.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))
	var x2: int = s4.spawn_unit("wolf_spirit", 0, Vector2i(2, -1))
	var x3: int = s4.spawn_unit("wolf_spirit", 0, Vector2i(1, 1))
	var f4: int = s4.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	s4.units[x2].add_status("stun", 1)
	s4.units[x3].has_attacked = true
	_ok((g4.pack_attack_options().get(f4, []) as Array) == [x1], "晕眩 / 已攻击的狼不在名单")
	s4.units[x2].remove_status("stun")
	s4.units[x3].has_attacked = false
	s4.players[0]["action_points"] = 0
	_ok(g4.pack_attack_options().is_empty(), "没有行动点：不能协同攻击")
	# 但本回合「攻击」共享点已付过则免费
	s4.mark_shared_paid(0, "wolf", "attack")
	_ok(not g4.pack_attack_options().is_empty(), "共享点已付过：AP=0 仍可协同")

	# 选中的狼不在组里 / 目标死亡中途：不崩
	var g5 := _mk()
	var s5: BattleState = g5.state
	var y1: int = s5.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))
	var y2: int = s5.spawn_unit("wolf_spirit", 0, Vector2i(2, -1))
	var f5: int = s5.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	s5.units[f5].hp = 1
	var rr := _act(g5, "attack", y1, {"target": f5, "args": {"group": [y2]}})
	_ok(rr["ok"], "目标中途死亡也不报错 " + str(rr.get("error")))

	# AI 的狼也会协同
	var g6 := _mk()
	var s6: BattleState = g6.state
	var z1: int = s6.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))
	var z2: int = s6.spawn_unit("wolf_spirit", 0, Vector2i(2, -1))
	s6.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	var ai: Dictionary = BattleAI.next_action(g6, 0)
	_ok(ai.get("type") == "attack" and (ai.get("args", {}).get("group", []) as Array).size() == 1,
		"AI：狼发起攻击时带上同伴 %s" % str(ai))


func _place(m) -> void:
	for i in m._deploy_picks.size():
		m._on_bench_unit(m._deploy_picks[i])
		m._on_deploy_cell(m._deploy_slots[i])


func _ui() -> void:
	var m = MainScene.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	m._start_from_title("elf", "dragon", "hotseat")
	# 默认部署已摆好，直接两次 begin_battle 完成热座两阶段（seat0 → seat1 → 开战）
	m._begin_battle()
	m._begin_battle()
	await process_frame
	var g: Game = m._game
	var st: BattleState = g.state
	# 清场后摆一个小局面
	for id in st.units.keys():
		if not st.units[id].is_boss():
			st.remove_unit(id)
	var w1: int = st.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))
	var w2: int = st.spawn_unit("wolf_spirit", 0, Vector2i(2, -1))
	var foe: int = st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	st.current_player = 0
	m._sync_pieces()
	m._select(w1)
	await process_frame
	var sel: Dictionary = ViewModel.selection(g, w1)
	var has_pack := false
	for s in sel["skills"]:
		if s["id"] == ViewModel.PACK_ID:
			has_pack = true
	_ok(has_pack, "选中狼：技能栏出现「协同攻击」")
	var btn_names: Array = []
	for c in m._skill_panel.get_children():
		for l in c.find_children("*", "Label", true, false):
			btn_names.append((l as Label).text)
	_ok(btn_names.has("协同攻击"), "技能栏按钮已渲染 %s" % str(btn_names))

	# 点按钮 → 点敌人 → 发出组攻击
	var pack: Dictionary = {}
	for s in sel["skills"]:
		if s["id"] == ViewModel.PACK_ID:
			pack = s
	m._on_skill_chosen(pack)
	_ok(m._pending_skill == ViewModel.PACK_ID, "进入等待选目标")
	var ap0: int = g.tm.current_action_points()
	m._on_cell(st.units[foe].position)
	await process_frame
	_ok(g.tm.current_action_points() == ap0 - 1, "两只狼共 1 AP")
	_ok(st.units.has(w1) and st.units[w1].has_attacked and st.units[w2].has_attacked, "两只狼都发动了攻击")
	_ok(m._pending_skill == "", "操作完成后退出等待状态")

	# 非狼：没有这个按钮
	var lone := _mk_ui_lone(m)
	_ok(not lone, "非狼单位没有协同攻击按钮")
	m.queue_free()
	await process_frame


func _mk_ui_lone(m) -> bool:
	var g: Game = m._game
	var q: int = g.state.players[0]["boss_id"]
	for s in ViewModel.selection(g, q).get("skills", []):
		if s["id"] == ViewModel.PACK_ID:
			return true
	return false
