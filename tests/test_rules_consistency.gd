extends SceneTree
## 规则一致性（评审 2026-12-19，P1）：
##   1. ★技能无效果不计费（rules.md #19）：能量链接来源 0○、震地波相邻无人、咆哮锥内无敌、守御之歌范围内无敌——
##      一律被拒，且不扣○、不占名额、不动状态。
##   2. end_turn 阶段流血致死也要发 died 事件（否则画面没有阵亡动画与音效）。
##   3. block / skip_block 只接受法师所有者发出，防止联网时任一端代发。
## 运行：godot --headless --path . --script res://tests/test_rules_consistency.gd

const BattleState = preload("res://src/core/battle_state.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const Skills = preload("res://src/core/skills.gd")
const BattleAI = preload("res://src/ai/battle_ai.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_no_effect_refund()
	_bleed_death_event()
	_block_sender()
	_ai_skips_invisible()
	print("规则一致性：通过 %d / 失败 %d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


## AI 的候选目标必须与规则口径一致：隐匿单位不可被敌方选中（撕咬会被规则拒绝，AI 因此停手）。
func _ai_skips_invisible() -> void:
	var st: BattleState = _mk()[0]
	var rex: UnitInstance = st.units[st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))]
	var ranger: UnitInstance = st.units[st.spawn_unit("wood_elf_ranger", 1, Vector2i(1, 0))]
	_ok(BattleAI._weakest_adjacent_enemy(st, rex) == ranger, "可见的相邻敌人被选为撕咬目标")
	ranger.add_status(UnitInstance.STATUS_INVISIBLE, -1)
	_ok(BattleAI._weakest_adjacent_enemy(st, rex) == null, "隐匿的相邻敌人不会被 AI 选为撕咬目标")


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


func _no_effect_refund() -> void:
	# 能量链接：来源没有○，什么都转移不了
	var st: BattleState = _mk()[0]
	var portal: UnitInstance = st.units[st.spawn_unit("space_portal", 0, Vector2i(0, 0))]
	var src: UnitInstance = st.units[st.spawn_unit("druid", 0, Vector2i(1, 0))]
	var dst: UnitInstance = st.units[st.spawn_unit("elf_prince", 0, Vector2i(-1, 0))]
	src.charges = 0
	var r := Skills.use_skill(portal, "portal_link", st, {"from": src, "to": dst, "amount": 2})
	_ok(not r["ok"], "能量链接：来源 0○ 被拒绝")
	_ok(not portal.has_used_skill, "能量链接：被拒不占名额")
	src.charges = 2
	r = Skills.use_skill(portal, "portal_link", st, {"from": src, "to": dst, "amount": 2})
	_ok(r["ok"] and dst.charges == 2, "能量链接：来源有○时正常转移")

	# 震地波：相邻没有任何单位
	var st2: BattleState = _mk()[0]
	var treant: UnitInstance = st2.units[st2.spawn_unit("golden_treant", 0, Vector2i(0, 0))]
	treant.charges = 1
	var r2 := Skills.use_skill(treant, "treant_quake", st2, {})
	_ok(not r2["ok"], "震地波：相邻无人被拒绝")
	_ok(treant.charges == 1 and not treant.has_used_skill, "震地波：被拒不扣○、不占名额")
	st2.spawn_unit("wood_elf_ranger", 1, Vector2i(1, 0))
	r2 = Skills.use_skill(treant, "treant_quake", st2, {})
	_ok(r2["ok"], "震地波：相邻有敌人时正常发动")

	# 巨龙咆哮：锥形范围内没有敌人（队友不算）
	var pair := _mk()
	var st3: BattleState = pair[0]
	var lord: UnitInstance = st3.units[st3.players[0]["boss_id"]]
	lord.charges = 2
	var dir := Vector2i(0, -1)
	var r3 := Skills.use_skill(lord, "lord_roar", st3, {"dir": dir})
	_ok(not r3["ok"], "咆哮：锥内无敌人被拒绝")
	_ok(lord.charges == 2 and not lord.has_used_skill, "咆哮：被拒不扣○、不占名额")
	st3.spawn_unit("golden_treant", 0, lord.position + dir)     # 友军不算
	r3 = Skills.use_skill(lord, "lord_roar", st3, {"dir": dir})
	_ok(not r3["ok"], "咆哮：锥内只有友军仍被拒绝")
	st3.spawn_unit("wood_elf_ranger", 1, lord.position + dir * 2)
	r3 = Skills.use_skill(lord, "lord_roar", st3, {"dir": dir})
	_ok(r3["ok"] and lord.charges == 0, "咆哮：锥内有敌人时正常发动并扣费")

	# 守御之歌：3 格内没有敌人
	var st4: BattleState = _mk()[0]
	var queen: UnitInstance = st4.units[st4.players[1]["boss_id"]]
	queen.charges = 1
	var r4 := Skills.use_skill(queen, "queen_guard_song", st4, {})
	_ok(not r4["ok"], "守御之歌：范围内无敌人被拒绝")
	_ok(queen.charges == 1 and not queen.has_used_skill, "守御之歌：被拒不扣○、不占名额")
	st4.spawn_unit("heat_factory", 0, queen.position + Vector2i(1, 0))
	r4 = Skills.use_skill(queen, "queen_guard_song", st4, {})
	_ok(r4["ok"], "守御之歌：范围内有敌人时正常发动")


func _bleed_death_event() -> void:
	var pair := _mk()
	var st: BattleState = pair[0]
	var tm: TurnManager = pair[1]
	var victim: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(3, -2))]
	victim.hp = 1
	victim.add_status(UnitInstance.STATUS_BLEED, -1)
	var vid := victim.id
	var r := _act(st, tm, "end_turn", -1)
	_ok(r["ok"], "结束回合成功")
	_ok(not st.units.has(vid), "流血致死的单位已移除")
	var died := false
	var damaged := false
	for ev in r["events"]:
		if ev["type"] == "died" and int(ev["target"]) == vid:
			died = true
		if ev["type"] == "damaged" and int(ev["target"]) == vid:
			damaged = true
	_ok(died, "end_turn 流血致死补发 died 事件")
	_ok(damaged, "同时仍有 damaged 事件")
	# died 不得排在 damaged 前面（画面先飘字再淡出）
	var idx_d := -1
	var idx_x := -1
	for i in r["events"].size():
		var ev: Dictionary = r["events"][i]
		if ev["type"] == "damaged" and int(ev["target"]) == vid:
			idx_d = i
		if ev["type"] == "died" and int(ev["target"]) == vid:
			idx_x = i
	_ok(idx_d >= 0 and idx_x > idx_d, "damaged 在 died 之前")
	for ev in r["events"]:
		if ev["type"] == "died" and int(ev["target"]) == vid:
			_ok(int(ev.get("killer_owner", 99)) == -1, "流血没有击杀者（killer_owner = -1，不计入击杀统计）")


func _block_sender() -> void:
	var pair := _mk()
	var st: BattleState = pair[0]
	var tm: TurnManager = pair[1]
	var mage: UnitInstance = st.units[st.spawn_unit("high_elf_mage", 1, Vector2i(2, -3))]
	mage.charges = 1
	st.pending_block = [{"unit_id": mage.id, "damage": 1}]
	# 当前玩家 0（攻击方）冒充法师所有者发 skip_block：必须被拒，状态不变
	var seq_before: int = st.next_seq
	var a := {"seq": st.next_seq, "player": 0, "type": "skip_block", "actor": mage.id}
	var r := ActionLayer.apply_action(st, tm, a)
	_ok(not r["ok"], "非法师所有者发 skip_block 被拒绝")
	_ok(not st.pending_block.is_empty() and st.next_seq == seq_before, "被拒后待抵消状态与序号不变")
	a = {"seq": st.next_seq, "player": 0, "type": "block", "actor": mage.id, "args": {"amount": 1}}
	r = ActionLayer.apply_action(st, tm, a)
	_ok(not r["ok"] and mage.charges == 1, "非法师所有者发 block 被拒绝且不扣○")
	# 法师所有者（玩家 1）本人发出：通过
	a = {"seq": st.next_seq, "player": 1, "type": "skip_block", "actor": mage.id}
	r = ActionLayer.apply_action(st, tm, a)
	_ok(r["ok"] and st.pending_block.is_empty(), "法师所有者本人发 skip_block 通过")
