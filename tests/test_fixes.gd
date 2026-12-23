extends SceneTree
## P1–P7 回归测试：每一条对应审查中确认的缺陷。
## 运行：godot --headless --path . --script res://tests/test_fixes.gd

const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const Rules = preload("res://src/core/rules.gd")
const Skills = preload("res://src/core/skills.gd")
const Combat = preload("res://src/core/combat.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const Stats = preload("res://src/core/stats.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_p1_poison_and_surge_need_a_hit()
	_p2_bleed_death_is_settled()
	_p3_heal_clears_bleed_and_poison()
	_p4_stun_blocks_action()
	_p5_failed_skill_costs_nothing()
	_p6_ignite_uses_damage_pipeline()
	_p7_deployment_checks_race_and_count()
	_p8_action_flags_are_per_player()
	_p10_beast_form_is_melee()
	_p11_rage_charge_uses_actual_damage()
	_p12_heal_can_target_self()
	_p13_no_effect_skill_costs_nothing()
	_p14_line_attack_respects_range()
	_p15_aoe_death_emits_events()
	_p16_guard_aura_charge_deferred()
	_p17_invisible_advantage()
	_p18_group_skill_is_atomic()
	_p19_laser_member_choice()
	_p20_review_fixes()
	_p21_beast_o_block_bleed()
	_p22_dead_mage_clears_surge()
	_p23_building_immune_to_bleed()
	_edge_inputs()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


func _mk(seed_value: int = 42) -> BattleState:
	var st := BattleState.new(seed_value)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	return st


# ---------------------------------------------------------------- P1 中毒 / 魔力激荡

func _p1_poison_and_surge_need_a_hit() -> void:
	_section = "p1_poison_surge"

	# 攻击力 0（建筑）+ 中毒目标：不该掉血
	var st := _mk()
	var atk: UnitInstance = st.units[st.spawn_unit("space_portal", 0, Vector2i(0, 0))]
	var def: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(1, 0))]
	def.add_status(UnitInstance.STATUS_POISON, -1)
	var hp0: int = def.hp
	Rules.resolve_attack(atk, def, st)
	_eq(def.hp, hp0, "0 命中时中毒不造成伤害")

	# 攻击力 0：0 命中不造成伤害、不消耗 ○（魔力激荡已改命中后 pending_surge，见 test_r3 mage_surge）
	atk.charges = 3
	Rules.resolve_attack(atk, def, st)
	_eq(def.hp, hp0, "0 命中不造成伤害")
	_eq(atk.charges, 3, "0 命中不消耗 ○")

	# 命中时：中毒 +1（surge=0 时）
	var st2 := _mk(2024)
	var lord: UnitInstance = st2.units[st2.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 0))]
	var treant: UnitInstance = st2.units[st2.spawn_unit("golden_treant", 1, Vector2i(1, 0))]
	var saw_zero := false
	var saw_positive := false
	for i in 60:
		treant.hp = treant.max_hp()
		treant.statuses.erase(UnitInstance.STATUS_POISON)
		treant.add_status(UnitInstance.STATUS_POISON, -1)
		var res: Dictionary = Rules.resolve_attack(lord, treant, st2)
		var base: int = Combat.resolve_dice(res["dice"], treant.color())["hits"]
		var expected: int = base + (1 if base > 0 else 0)
		if base == 0:
			saw_zero = true
		else:
			saw_positive = true
		if res["hits"] != expected:
			_fail += 1
			_failures.append("[%s] 命中=%d 中毒加成后应为 %d，实际 %d" % [_section, base, expected, res["hits"]])
			break
		if treant.hp != treant.max_hp() - expected:
			_fail += 1
			_failures.append("[%s] 掉血应为 %d，实际 %d" % [_section, expected, treant.max_hp() - treant.hp])
			break
	_ok(saw_zero and saw_positive, "该用例应同时覆盖 0 命中与有命中两种分支")

	# 有命中时：攻击命中后设 pending_surge，surge 动作消耗 ○ 追加伤害
	var st3 := _mk(99)
	st3.current_player = 1   # 让 ELF（法师）行动
	var mage3: UnitInstance = st3.units[st3.spawn_unit("high_elf_mage", 1, Vector2i(0, 0))]
	var t3: UnitInstance = st3.units[st3.spawn_unit("golden_treant", 0, Vector2i(1, 0))]
	var tm3 := TurnManager.new(st3)
	tm3.begin_turn()
	var consumed_ok := true
	var applied_ok := true
	for i in 80:
		t3.hp = t3.max_hp()
		mage3.charges = 2
		mage3.has_attacked = false
		mage3.attacks_this_turn = 0
		st3.pending_surge = {}
		ActionLayer.apply_action(st3, tm3, {"seq": st3.next_seq, "player": 1, "type": "attack", "actor": mage3.id, "target": t3.id})
		if not st3.pending_surge.is_empty():
			var hp_before: int = t3.hp
			ActionLayer.apply_action(st3, tm3, {"seq": st3.next_seq, "player": 1, "type": "surge", "actor": mage3.id, "args": {"amount": 2}})
			if mage3.charges != 0:
				consumed_ok = false
			if t3.hp >= hp_before:
				applied_ok = false
			break
	_ok(consumed_ok, "命中时 surge 消耗 ○")
	_ok(applied_ok, "命中时 surge 追加伤害")

	# 贯穿攻击是另一条结算路径，中毒口径必须与普通攻击一致
	var st4 := _mk(31)
	var ptero: UnitInstance = st4.units[st4.spawn_unit("wind_pterosaur", 0, Vector2i(0, 0))]
	var t4: UnitInstance = st4.units[st4.spawn_unit("golden_treant", 1, Vector2i(1, 0))]
	var line_ok := true
	var line_zero := false
	var line_positive := false
	for i in 60:
		t4.hp = t4.max_hp()
		t4.statuses.erase(UnitInstance.STATUS_POISON)
		t4.add_status(UnitInstance.STATUS_POISON, -1)
		var lres: Dictionary = Rules.line_attack(ptero, Vector2i(1, 0), st4)
		var per: Dictionary = lres["results"][0]
		var base: int = Combat.resolve_dice(lres["dice"], t4.color())["hits"]
		var expected: int = base + (1 if base > 0 else 0)
		if base == 0:
			line_zero = true
		else:
			line_positive = true
		if per["hits"] != expected:
			line_ok = false
			break
	_ok(line_ok, "贯穿攻击的中毒口径与普通攻击一致")
	_ok(line_zero and line_positive, "贯穿用例应同时覆盖 0 命中与有命中")


# ---------------------------------------------------------------- P2 流血致死

func _p2_bleed_death_is_settled() -> void:
	_section = "p2_bleed_death"

	var st := _mk()
	var id: int = st.spawn_unit("scavenger_wyrm", 1, Vector2i(3, 0))
	var u: UnitInstance = st.units[id]
	u.hp = 1
	u.add_status(UnitInstance.STATUS_BLEED, -1)
	var tm := TurnManager.new(st)
	st.current_player = 1
	tm.begin_turn()

	_ok(not st.units.has(id), "流血致死后实例应移除")
	_ok(not st.has_unit_at(Vector2i(3, 0)), "流血致死后不应继续占格")
	_eq(st.count_units("scavenger_wyrm", 1), 0, "死亡后不再计数")

	# 主将流血致死要判负
	var st2 := _mk()
	var boss_id: int = st2.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st2.units[boss_id].hp = 1
	st2.units[boss_id].add_status(UnitInstance.STATUS_BLEED, -1)
	var tm2 := TurnManager.new(st2)
	st2.current_player = 0
	tm2.begin_turn()
	_eq(st2.loser(), 0, "主将流血致死 → 判负")

	# 流血只结算当前玩家的单位
	var st3 := _mk()
	var enemy_id: int = st3.spawn_unit("scavenger_wyrm", 1, Vector2i(3, 0))
	st3.units[enemy_id].add_status(UnitInstance.STATUS_BLEED, -1)
	var tm3 := TurnManager.new(st3)
	st3.current_player = 0
	tm3.begin_turn()
	_eq(st3.units[enemy_id].hp, 3, "对手的流血不在我方准备阶段结算")


# ---------------------------------------------------------------- P3 生命回复

func _p3_heal_clears_bleed_and_poison() -> void:
	_section = "p3_heal_clears"

	var st := _mk()
	var u: UnitInstance = st.units[st.spawn_unit("elf_prince", 1, Vector2i(0, 0))]
	u.hp = 2
	u.add_status(UnitInstance.STATUS_BLEED, -1)
	u.add_status(UnitInstance.STATUS_POISON, -1)
	u.heal(1)
	_eq(u.hp, 3, "回血生效")
	_ok(not u.has_status(UnitInstance.STATUS_BLEED), "生命回复消除流血")
	_ok(not u.has_status(UnitInstance.STATUS_POISON), "生命回复消除中毒")

	# 回血不超过上限
	u.hp = u.max_hp()
	u.heal(3)
	_eq(u.hp, u.max_hp(), "回血不超过初始值")

	# 没有实际回复量时不清状态
	u.add_status(UnitInstance.STATUS_POISON, -1)
	u.heal(0)
	_ok(u.has_status(UnitInstance.STATUS_POISON), "heal(0) 不算生命回复")

	# 技能路径同样消除（圣光疗愈）
	var st2 := _mk()
	var pal: UnitInstance = st2.units[st2.spawn_unit("dark_elf_paladin", 0, Vector2i(0, 0))]
	pal.charges = 2
	var ally: UnitInstance = st2.units[st2.spawn_unit("elf_prince", 0, Vector2i(1, 0))]
	ally.hp = 2
	ally.add_status(UnitInstance.STATUS_BLEED, -1)
	var r: Dictionary = Skills.use_skill(pal, "paladin_heal", st2, {"target": ally})
	_ok(r["ok"], "圣光疗愈成功")
	_ok(not ally.has_status(UnitInstance.STATUS_BLEED), "圣光疗愈消除流血")


# ---------------------------------------------------------------- P4 晕眩

func _p4_stun_blocks_action() -> void:
	_section = "p4_stun"

	var st := _mk()
	var lord: UnitInstance = st.units[st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 0))]
	st.spawn_unit("golden_treant", 1, Vector2i(1, 0))
	lord.charges = 3
	var before_move: int = Rules.move_range(lord, st).size()
	var before_attack: int = Rules.attack_range(lord, st).size()
	_ok(before_move > 0, "未晕眩时可移动")
	_ok(before_attack > 0, "未晕眩时可攻击")

	lord.add_status(UnitInstance.STATUS_STUN, 1)
	_eq(Rules.move_range(lord, st).size(), 0, "晕眩无法移动")
	_eq(Rules.attack_range(lord, st).size(), 0, "晕眩无法攻击")
	_ok(not Skills.can_use(lord, "lord_roar"), "晕眩无法发动★技能")

	lord.remove_status(UnitInstance.STATUS_STUN)
	_ok(Skills.can_use(lord, "lord_roar"), "解除晕眩后可发动★技能")

	# 禁足只挡移动，不挡行动
	lord.add_status(UnitInstance.STATUS_ROOT, 1)
	_eq(Rules.move_range(lord, st).size(), 0, "禁足无法移动")
	_ok(Skills.can_use(lord, "lord_roar"), "禁足仍可发动★技能")


# ---------------------------------------------------------------- P5 技能失败不计费

func _p5_failed_skill_costs_nothing() -> void:
	_section = "p5_skill_cost"

	var st := _mk()
	var rex: UnitInstance = st.units[st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))]
	rex.charges = 2
	var far: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(4, 0))]
	var r: Dictionary = Skills.use_skill(rex, "trex_bite", st, {"target": far})
	_ok(not r["ok"], "目标不相邻 → 失败")
	_eq(rex.charges, 2, "失败不扣充能")
	_ok(not rex.has_used_skill, "失败不占用本回合技能")

	# 成功后正常计费
	var near: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(1, 0))]
	var r2: Dictionary = Skills.use_skill(rex, "trex_bite", st, {"target": near})
	_ok(r2["ok"], "目标相邻 → 成功")
	_eq(rex.charges, 1, "成功扣 1 充能")
	_ok(rex.has_used_skill, "成功占用本回合技能")

	# 充能不足也不扣
	var st2 := _mk()
	var portal: UnitInstance = st2.units[st2.spawn_unit("space_portal", 0, Vector2i(0, 0))]
	portal.charges = 3
	var r3: Dictionary = Skills.use_skill(portal, "portal_link", st2, {
		"from": portal, "to": portal, "amount": 1,
	})
	_ok(not r3["ok"], "参数非法 → 失败")
	_eq(portal.charges, 3, "失败不扣充能（能量链接）")


# ---------------------------------------------------------------- P6 引燃

func _p6_ignite_uses_damage_pipeline() -> void:
	_section = "p6_ignite"

	# 玄武力场：被引燃时应减伤
	var st := _mk()
	var raptor: int = st.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))
	var guarded: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(1, 0))]
	guarded.add_status(UnitInstance.STATUS_GUARD, 2)
	var hp0: int = guarded.hp
	Rules.on_unit_death(st, raptor, 0)
	_eq(guarded.hp, hp0, "guard 抵消引燃伤害")

	# 荒野形态：○ 抵伤
	var st2 := _mk()
	var raptor2: int = st2.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))
	var druid: UnitInstance = st2.units[st2.spawn_unit("druid", 1, Vector2i(1, 0))]
	druid.add_status(UnitInstance.STATUS_BEAST, -1)
	druid.charges = 2
	var dhp := druid.hp
	Rules.on_unit_death(st2, raptor2, 0)
	_eq(druid.hp, dhp, "荒野形态 ○ 抵挡引燃伤害")
	_eq(druid.charges, 1, "荒野形态消耗 1 个 ○")

	# 受伤钩子要被触发（女王之怒）
	var st3 := _mk()
	var raptor3: int = st3.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))
	var queen: UnitInstance = st3.units[st3.spawn_unit("elf_queen", 1, Vector2i(1, 0))]
	Rules.on_unit_death(st3, raptor3, 0)
	_eq(queen.hp, queen.max_hp() - 1, "引燃造成 1 点伤害")
	_eq(queen.charges, 1, "女王之怒：受伤 +1○")

	# 自身是友军也不能幸免（引燃不分敌我）
	var st4 := _mk()
	var raptor4: int = st4.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))
	var friend: UnitInstance = st4.units[st4.spawn_unit("sword_armor_dragon", 0, Vector2i(1, 0))]
	var fhp := friend.hp
	Rules.on_unit_death(st4, raptor4, 0)
	_eq(friend.hp, fhp - 1, "引燃伤害友军")

	# 连锁：相邻迅龙被烧死也会引爆
	var st5 := _mk()
	var a: int = st5.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))
	var b: int = st5.spawn_unit("self_destruct_raptor", 1, Vector2i(1, 0))
	st5.units[b].hp = 1
	var bystander: UnitInstance = st5.units[st5.spawn_unit("sword_armor_dragon", 1, Vector2i(2, 0))]
	var bhp := bystander.hp
	Rules.on_unit_death(st5, a, 0)
	_ok(not st5.units.has(b), "相邻迅龙被炸死")
	_eq(bystander.hp, bhp - 1, "连锁引燃继续传播")


# ---------------------------------------------------------------- P7 部署

func _p7_deployment_checks_race_and_count() -> void:
	_section = "p7_deployment"

	var dragon6: Array = _pick_six(UnitData.RACE_DRAGON)
	var r: Dictionary = Deployment.validate(dragon6, UnitData.RACE_DRAGON)
	_ok(r["valid"], "龙族 6 选合法（错误：%s）" % str(r["errors"]))

	# 混入异族单位
	var mixed: Array = dragon6.duplicate()
	mixed[0] = "high_elf_mage"
	var r2: Dictionary = Deployment.validate(mixed, UnitData.RACE_DRAGON)
	_ok(not r2["valid"], "混入异族单位应不合法")

	# 数量
	var r3: Dictionary = Deployment.validate(dragon6.slice(0, 4), UnitData.RACE_DRAGON, 6)
	_ok(not r3["valid"], "4 个按 6 校验应不合法")
	var r4: Dictionary = Deployment.validate(dragon6.slice(0, 4), UnitData.RACE_DRAGON, 4)
	_ok(r4["valid"], "4 选（4 人局/快速）合法")

	# 人数 → 数量映射（标准局固定 6，快速 4）
	_eq(Deployment.deploy_count(2), 6, "2 人局 6 个")
	_eq(Deployment.deploy_count(3), 6, "3 人局 6 个")
	_eq(Deployment.deploy_count(4), 4, "4 人局 4 个")
	_eq(Deployment.deploy_count(2, true), 4, "快速游戏 4 个")

	# 每族固定阵容都能直接通过校验，且天然含四色
	for race in [UnitData.RACE_DRAGON, UnitData.RACE_ELF]:
		var six: Array = Deployment.default_lineup(race)
		_eq(six.size(), 6, "%s 固定阵容 6 个" % race)
		var rr: Dictionary = Deployment.validate(six, race)
		_ok(rr["valid"], "%s 固定阵容合法（错误：%s）" % [race, str(rr["errors"])])
		var colors := {}
		for id in six:
			colors[UnitData.UNITS[id]["color"]] = true
		_eq(colors.size(), 4, "%s 固定阵容恰好含红黄蓝绿四色" % race)


# ---------------------------------------------------------------- P8 行动标记作用域

## 回合流转只该重置「当前玩家」的标记。全量重置会把守护光环的
## 「每回合首伤 -1」变成「每半轮一次」——守护光环护的己方单位常在对手回合挨打。
func _p8_action_flags_are_per_player() -> void:
	_section = "p8_flag_scope"

	var st := _mk()
	var mine: UnitInstance = st.units[st.spawn_unit("golden_treant", 0, Vector2i(0, 0))]
	var theirs: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(1, 0))]

	# 全量重置（owner=-1）：两者都清空
	_set_all_flags(mine)
	_set_all_flags(theirs)
	st.reset_action_flags()
	_ok(not _any_flag_set(mine), "全量重置清空 P0 标记")
	_ok(not _any_flag_set(theirs), "全量重置清空 P1 标记")

	# 定向重置：只清 owner=0
	_set_all_flags(mine)
	_set_all_flags(theirs)
	st.reset_action_flags(0)
	_ok(not _any_flag_set(mine), "定向重置清空 owner=0 的四个标记")
	_ok(_any_flag_set(theirs), "定向重置不动 owner=1 的标记")

	# 回合流转：advance 到下家时，上家的标记必须保留
	var tm := TurnManager.new(st)
	tm.begin_turn()                      # current_player = 0，清 P0
	_set_all_flags(mine)
	_set_all_flags(theirs)
	tm.end_action()                      # 推进到 P1，只清 P1
	_eq(st.current_player, 1, "回合推进到玩家 1")
	_ok(_any_flag_set(mine), "推进回合后 P0 的攻击标记仍在")
	_ok(not _any_flag_set(theirs), "推进回合后 P1 的标记被清")

	# 守护光环实景：P1 回合打 P0 单位，减伤只生效一次
	var st2 := _mk()
	var paladin: UnitInstance = st2.units[st2.spawn_unit("dark_elf_paladin", 0, Vector2i(0, 0))]
	var ally: UnitInstance = st2.units[st2.spawn_unit("golden_treant", 0, Vector2i(1, 0))]
	var foe: UnitInstance = st2.units[st2.spawn_unit("vibranium_t_rex", 1, Vector2i(1, 1))]
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()                     # P0 回合
	tm2.end_action()                     # → P1 回合
	ally.damage_reduced_this_turn = false
	var hp0: int = ally.hp
	Rules.deal_damage(st2, ally, 1, 1)
	_eq(ally.hp, hp0, "P1 回合首次受伤被守护光环减为 0")
	_ok(ally.damage_reduced_this_turn, "减伤标记已置脏")
	Rules.deal_damage(st2, ally, 1, 1)
	_eq(ally.hp, hp0 - 1, "同回合第二次受伤不再减伤")
	_ok(foe != null, "攻击者存在")


func _set_all_flags(inst: UnitInstance) -> void:
	inst.has_moved = true
	inst.has_attacked = true
	inst.has_used_skill = true
	inst.damage_reduced_this_turn = true


func _any_flag_set(inst: UnitInstance) -> bool:
	return inst.has_moved or inst.has_attacked or inst.has_used_skill or inst.damage_reduced_this_turn


# ---------------------------------------------------------------- P10 荒野形态近战

## 卡面：荒野形态是「移速 3、近战攻击力 4」的熊。
## attack_range 原本只读静态 attack_type（德鲁伊是远程），变熊后仍能打 2 格目标。
func _p10_beast_form_is_melee() -> void:
	_section = "p10_beast_melee"
	var st := _mk()
	var druid: UnitInstance = st.units[st.spawn_unit("druid", 0, Vector2i(0, 0))]
	druid.charges = 2
	var near_id: int = st.spawn_unit("elf_prince", 1, Vector2i(1, 0))
	var far_id: int = st.spawn_unit("elf_prince", 1, Vector2i(0, 2))   # 另一条直线，视线不被 near 挡
	_ok(Skills.use_skill(druid, "druid_beast", st, {})["ok"], "变熊成功")
	_eq(Stats.effective_attack(druid, st), 4, "变熊攻击力 4")
	var rg: Dictionary = Rules.attack_range(druid, st)
	_ok(rg.has(st.units[near_id].position), "变熊后能打相邻目标")
	_ok(not rg.has(st.units[far_id].position), "变熊后不能打 2 格目标（近战）")
	# 解除形态后回到远程
	druid.remove_status(UnitInstance.STATUS_BEAST)
	_ok(Rules.attack_range(druid, st).has(st.units[far_id].position), "解除形态后恢复远程射程")


# ---------------------------------------------------------------- P11 战意汹涌

## 卡面：「如果攻击对敌方单位造成了 X 点伤害，那么就获得 X 个○」。
## resolve_attack 传的是命中数，减伤抵掉的伤害也被算成了 ○。
func _p11_rage_charge_uses_actual_damage() -> void:
	_section = "p11_rage_charge"
	var checked := false
	for seed_value in range(1, 80):
		var st := _mk(seed_value)
		var prince: UnitInstance = st.units[st.spawn_unit("elf_prince", 0, Vector2i(0, 0))]
		var target: UnitInstance = st.units[st.spawn_unit("elf_prince", 1, Vector2i(1, 0))]
		target.add_status(UnitInstance.STATUS_GUARD, 9)   # 每次受伤 -1
		var hp0: int = target.hp
		var r: Dictionary = Rules.resolve_attack(prince, target, st)
		if r["hits"] <= 0:
			continue
		var actual: int = hp0 - target.hp
		# 王子身上的 ○ 有两个来源：白色骰（r["charges"]）+ 战意汹涌（实际伤害）
		var expected: int = actual + int(r["charges"])
		_eq(prince.charges, expected,
			"战意汹涌按实际伤害给 ○（seed %d，命中 %d，实际 %d）" % [seed_value, r["hits"], actual])
		checked = true
		break
	_ok(checked, "找到命中种子")


# ---------------------------------------------------------------- P12 自我治疗

## 概念索引：「友方单位」包含自身。圣光疗愈的目标是「视线里 2 格内的一名友方单位」，
## 自身距离 0、无需视线，应当可选。
func _p12_heal_can_target_self() -> void:
	_section = "p12_self_heal"
	var st := _mk()
	var pal: UnitInstance = st.units[st.spawn_unit("dark_elf_paladin", 0, Vector2i(0, 0))]
	pal.charges = 1
	pal.hp = 2
	var r: Dictionary = Skills.use_skill(pal, "paladin_heal", st, {"target": pal})
	_ok(r["ok"], "圣光疗愈可以治疗自身（错误：%s）" % str(r.get("error", "")))
	_eq(pal.hp, 3, "自身回血 1")
	_eq(pal.charges, 0, "扣 1 个 ○")


# ---------------------------------------------------------------- P13 无效果不计费

## rules.md #19：★技能未生效时既不扣 ○，也不占「N 选 1」名额。
## 满血回血、场上已达上限的生产/召唤都属于「效果为零」，必须判失败。
func _p13_no_effect_skill_costs_nothing() -> void:
	_section = "p13_no_effect"

	var st := _mk()
	var treant: UnitInstance = st.units[st.spawn_unit("golden_treant", 0, Vector2i(0, 0))]
	treant.charges = 2
	var r: Dictionary = Skills.use_skill(treant, "treant_grow", st, {"amount": 2})
	_ok(not r["ok"], "满血时野蛮生长失败")
	_eq(treant.charges, 2, "满血时野蛮生长不扣充能")
	_ok(not treant.has_used_skill, "满血时野蛮生长不占技能位")

	var st2 := _mk()
	var pal: UnitInstance = st2.units[st2.spawn_unit("dark_elf_paladin", 0, Vector2i(0, 0))]
	pal.charges = 1
	var ally: UnitInstance = st2.units[st2.spawn_unit("elf_prince", 0, Vector2i(1, 0))]
	var r2: Dictionary = Skills.use_skill(pal, "paladin_heal", st2, {"target": ally})
	_ok(not r2["ok"], "满血目标圣光疗愈失败")
	_eq(pal.charges, 1, "满血目标不扣充能")
	_ok(not pal.has_used_skill, "满血目标不占技能位")

	var st3 := _mk()
	var factory: UnitInstance = st3.units[st3.spawn_unit("heat_factory", 0, Vector2i(0, 0))]
	factory.charges = 3
	for p in [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1)]:
		st3.spawn_unit("self_destruct_raptor", 0, p)
	var r3: Dictionary = Skills.use_skill(factory, "factory_produce", st3, {"amount": 1})
	_ok(not r3["ok"], "场上已达 3 只上限时生产失败")
	_eq(factory.charges, 3, "达上限不扣充能")
	_ok(not factory.has_used_skill, "达上限不占技能位")

	var st4 := _mk()
	var druid: UnitInstance = st4.units[st4.spawn_unit("druid", 0, Vector2i(0, 0))]
	druid.charges = 2
	for p in [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1)]:
		st4.spawn_unit("wolf_spirit", 0, p)
	var r4: Dictionary = Skills.use_skill(druid, "druid_summon", st4, {"amount": 1})
	_ok(not r4["ok"], "场上已达 3 只狼灵时召唤失败")
	_eq(druid.charges, 2, "达上限不扣充能")


# ---------------------------------------------------------------- P14 贯穿射程

## 贯穿光束「受射程规则限制」；守御之歌让远程单位攻击距离 -1。
## line_attack 原本写死 RANGED_MAX_RANGE，无视射程减益。
func _p14_line_attack_respects_range() -> void:
	_section = "p14_line_range"
	var st := _mk()
	var ptero: UnitInstance = st.units[st.spawn_unit("wind_pterosaur", 0, Vector2i(0, 0))]
	st.spawn_unit("elf_prince", 1, Vector2i(3, 0))
	var normal_hits: int = Rules.line_attack(ptero, Vector2i(1, 0), st)["results"].size()
	_eq(normal_hits, 1, "默认射程 3：3 格目标在贯穿范围内")
	ptero.add_status(UnitInstance.STATUS_RANGE_DOWN, 5)
	var reduced_hits: int = Rules.line_attack(ptero, Vector2i(1, 0), st)["results"].size()
	_eq(reduced_hits, 0, "射程 -1 后 3 格目标不在贯穿范围内")


# ---------------------------------------------------------------- P15 AOE 击杀事件

## 表现层只读 events。燃烧弹 / 引燃在 resolve_attack 内部补刀，
## 原来只有「主目标被打死」才发 died，连锁阵亡的棋子会在表现层永远留在场上。
func _p15_aoe_death_emits_events() -> void:
	_section = "p15_aoe_events"
	var checked := false
	for seed_value in range(1, 100):
		var st := _mk(seed_value)
		var tm := TurnManager.new(st)
		tm.begin_turn()
		var lord_id: int = st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 0))
		var bomber_id: int = st.spawn_unit("self_destruct_raptor", 1, Vector2i(1, 0))
		var neighbour_id: int = st.spawn_unit("self_destruct_raptor", 1, Vector2i(1, 1))
		st.units[bomber_id].hp = 1
		st.units[neighbour_id].hp = 1
		var r: Dictionary = ActionLayer.apply_action(st, tm, {
			"seq": st.next_seq, "player": 0, "type": "attack",
			"actor": lord_id, "target": bomber_id,
		})
		if not r["ok"] or st.units.has(bomber_id):
			continue
		var died_ids: Array = []
		for ev in r["events"]:
			if ev["type"] == "died":
				died_ids.append(ev["target"])
		_ok(died_ids.has(bomber_id), "主目标阵亡有 died 事件")
		_ok(not st.units.has(neighbour_id), "相邻迅龙被引燃连锁炸死")
		_ok(died_ids.has(neighbour_id), "连锁阵亡同样有 died 事件")
		checked = true
		break
	_ok(checked, "找到击杀种子")


# ---------------------------------------------------------------- P16 守护光环的 ○ 延后到回合结束

## 卡面：「当回合结束时获得」。原先在减伤那一瞬间就 +1○，
## 圣武士能在同一回合里立刻拿这个 ○ 去放圣光疗愈。
func _p16_guard_aura_charge_deferred() -> void:
	_section = "p16_aura_deferred"
	var st := _mk()
	var tm := TurnManager.new(st)
	tm.begin_turn()
	# 不能放中心格：站在魔法晶石上回合结束会另外 +1○，会混进断言
	var paladin: UnitInstance = st.units[st.spawn_unit("dark_elf_paladin", 0, Vector2i(0, 2))]
	var ally: UnitInstance = st.units[st.spawn_unit("golden_treant", 0, Vector2i(1, 0))]
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(4, 0))
	st.spawn_unit("elf_queen", 0, Vector2i(-4, 0))

	Rules.deal_damage(st, ally, 2, 1)
	_eq(ally.hp, ally.max_hp() - 1, "守护光环仍然把首伤 -1")
	_eq(paladin.charges, 0, "减伤当下圣武士还没有拿到 ○")
	_eq(paladin.pending_charges, 1, "○ 记入待结算")

	# 同一回合第二次受伤不再触发（每回合首次）
	Rules.deal_damage(st, ally, 1, 1)
	_eq(paladin.pending_charges, 1, "同回合第二次受伤不再累加")

	# 回合结束时才兑现
	tm.end_action()
	_eq(paladin.charges, 1, "回合结束时圣武士获得 1○")
	_eq(paladin.pending_charges, 0, "待结算清零")

	# 对手回合里受伤：在「那一回合」结束时兑现，不是自己回合结束
	st.reset_action_flags(-1)
	var ally2: UnitInstance = st.units[st.spawn_unit("golden_treant", 0, Vector2i(0, 1))]
	Rules.deal_damage(st, ally2, 2, 1)
	_eq(paladin.pending_charges, 1, "对手回合里受伤也进待结算")
	tm.end_action()
	_eq(paladin.charges, 2, "该回合结束时兑现")

	# 圣武士在兑现前阵亡：不报错、不复活
	st.reset_action_flags(-1)
	var ally3: UnitInstance = st.units[st.spawn_unit("golden_treant", 0, Vector2i(-1, 1))]
	Rules.deal_damage(st, ally3, 2, 1)
	_eq(paladin.pending_charges, 1, "第三次待结算")
	Rules.on_unit_death(st, paladin.id, 1)
	tm.end_action()
	_ok(not st.units.has(paladin.id), "阵亡的圣武士不会因待结算复活")

	# 上限 3，且待结算字段随快照往返
	var st2 := _mk()
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()
	var p2: UnitInstance = st2.units[st2.spawn_unit("dark_elf_paladin", 0, Vector2i(0, 0))]
	p2.charges = 3
	p2.pending_charges = 2
	var back: BattleState = BattleState.from_dict(st2.to_dict())
	_eq(back.units[p2.id].pending_charges, 2, "pending_charges 随快照往返")
	tm2.end_action()
	_eq(p2.charges, 3, "兑现时 ○ 不超过上限 3")


# ---------------------------------------------------------------- P17 隐匿的「优势」

## 游侠隐匿：下一次攻击的命中骰掷两次取较好的一次。
func _p17_invisible_advantage() -> void:
	_section = "p17_advantage"
	var differed := false
	for seed_value in range(1, 60):
		# 预演：同一颗种子，先掷 n 再掷 n
		var probe := RandomNumberGenerator.new()
		probe.seed = seed_value
		var d1: Array = Combat.roll(2, probe)
		var d2: Array = Combat.roll(2, probe)
		var h1: int = Combat.resolve_dice(d1, UnitData.DieColor.YELLOW)["hits"]
		var h2: int = Combat.resolve_dice(d2, UnitData.DieColor.YELLOW)["hits"]

		var st := _mk(seed_value)
		var ranger: UnitInstance = st.units[st.spawn_unit("wood_elf_ranger", 0, Vector2i(0, 0))]
		var tgt: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(2, 0))]
		ranger.add_status(UnitInstance.STATUS_INVISIBLE, -1)
		var hp0: int = tgt.hp
		var r: Dictionary = Rules.resolve_attack(ranger, tgt, st)
		_eq(r["hits"], maxi(h1, h2), "种子 %d：隐匿攻击取两次骰中命中较多的" % seed_value)
		_eq(hp0 - tgt.hp, maxi(h1, h2), "种子 %d：伤害按较好的一次结算" % seed_value)
		_ok(not ranger.has_status(UnitInstance.STATUS_INVISIBLE), "攻击后解除隐匿")
		# 一定消耗 2n 颗骰（回放时骰序不能错位）
		var probe2 := RandomNumberGenerator.new()
		probe2.seed = seed_value
		Combat.roll(4, probe2)
		_eq(st.rng.state, probe2.state, "种子 %d：优势攻击恰好消耗 2n 颗骰" % seed_value)
		if h1 != h2:
			differed = true
	_ok(differed, "样本里出现过两次结果不同的情形（否则测不出「取较好」）")

	# 没隐匿：只掷一次，行为不变
	var st3 := _mk(7)
	var ranger3: UnitInstance = st3.units[st3.spawn_unit("wood_elf_ranger", 0, Vector2i(0, 0))]
	var tgt3: UnitInstance = st3.units[st3.spawn_unit("golden_treant", 1, Vector2i(2, 0))]
	Rules.resolve_attack(ranger3, tgt3, st3)
	var probe3 := RandomNumberGenerator.new()
	probe3.seed = 7
	Combat.roll(2, probe3)
	_eq(st3.rng.state, probe3.state, "未隐匿只消耗 n 颗骰")

	# 连续速射同样吃优势：掷两整组、取总命中较多的一组
	for seed_value in range(1, 30):
		var st4 := _mk(seed_value)
		var tm4 := TurnManager.new(st4)
		tm4.begin_turn()
		var rg: UnitInstance = st4.units[st4.spawn_unit("wood_elf_ranger", 0, Vector2i(0, 0))]
		var tg: UnitInstance = st4.units[st4.spawn_unit("golden_treant", 1, Vector2i(2, 0))]
		st4.spawn_unit("mechanical_dragon_lord", 1, Vector2i(4, 0))
		rg.add_status(UnitInstance.STATUS_INVISIBLE, -1)
		var probe4 := RandomNumberGenerator.new()
		probe4.seed = seed_value
		var a: Array = Combat.roll(3, probe4)
		var b: Array = Combat.roll(3, probe4)
		var best: int = maxi(Combat.resolve_dice(a, UnitData.DieColor.YELLOW)["hits"],
			Combat.resolve_dice(b, UnitData.DieColor.YELLOW)["hits"])
		var hp4: int = tg.hp
		var res: Dictionary = ActionLayer.apply_action(st4, tm4, {
			"seq": st4.next_seq, "player": 0, "type": "attack", "actor": rg.id,
			"args": {"mode": "rapid", "split": [{"target": tg.id, "dice": 3}]},
		})
		_ok(res["ok"], "速射动作合法（%s）" % str(res["error"]))
		_eq(hp4 - tg.hp, best, "种子 %d：速射优势取较好的一组" % seed_value)
		var probe5 := RandomNumberGenerator.new()
		probe5.seed = seed_value
		Combat.roll(6, probe5)
		_eq(st4.rng.state, probe5.state, "种子 %d：速射优势消耗 2×总骰数" % seed_value)


# ---------------------------------------------------------------- P18 共享行动点技能 · 原子性

## 同组多人发动技能，要么全员生效，要么全部回滚——不能出现「前一个人已经生效、
## 后一个人失败」的半成品（失败必须不改状态、不耗 RNG、不推进 seq）。
func _p18_group_skill_is_atomic() -> void:
	_section = "p18_group_atomic"
	var st := _mk(21)
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var a: UnitInstance = st.units[st.spawn_unit("elf_prince", 0, Vector2i(0, 0))]
	var b: UnitInstance = st.units[st.spawn_unit("elf_prince", 0, Vector2i(0, 1))]
	st.spawn_unit("elf_queen", 0, Vector2i(-4, 0))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(4, 0))
	a.charges = 2
	b.charges = 2
	var before: String = st.to_json()
	var ap0: int = tm.current_action_points()
	var seq0: int = st.next_seq
	# 第一人分身成功后，第二人因「场上已有幻象」失败 → 整体回滚
	var r: Dictionary = ActionLayer.apply_action(st, tm, {
		"seq": st.next_seq, "player": 0, "type": "skill", "actor": a.id,
		"skill": "prince_mirror", "args": {"group": [b.id]},
	})
	_ok(not r["ok"], "第二人失败时整组被拒")
	_eq(r["error"], "skill_failed", "错误码是 skill_failed")
	_eq(st.to_json(), before, "失败后状态与动作前逐字一致（幻象被回滚）")
	_eq(tm.current_action_points(), ap0, "AP 不动")
	_eq(st.next_seq, seq0, "seq 不推进")
	_ok(st.units[a.id] == a and st.units[b.id] == b, "回滚后仍是原来的单位对象（外部持有的引用不失效）")
	_eq(a.charges, 2, "已扣的 ○ 退回")
	_ok(not a.has_used_skill, "技能名额退回")

	# 自爆（原来唯一允许的组技能）照常整组生效、只花 1 AP
	var st2 := _mk(22)
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()
	var r1: UnitInstance = st2.units[st2.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))]
	var r2: UnitInstance = st2.units[st2.spawn_unit("self_destruct_raptor", 0, Vector2i(3, 0))]
	st2.spawn_unit("elf_queen", 0, Vector2i(-4, 0))
	st2.spawn_unit("mechanical_dragon_lord", 1, Vector2i(4, 3))
	var ap2: int = tm2.current_action_points()
	var ok2: Dictionary = ActionLayer.apply_action(st2, tm2, {
		"seq": st2.next_seq, "player": 0, "type": "skill", "actor": r1.id,
		"skill": "raptor_explode", "args": {"group": [r2.id]},
	})
	_ok(ok2["ok"], "自爆整组发动（%s）" % str(ok2["error"]))
	_ok(not st2.units.has(r1.id) and not st2.units.has(r2.id), "两只迅龙都炸了")
	_eq(tm2.current_action_points(), ap2 - 1, "整组只花 1 AP")

	# 非同组单位仍然不能混进来
	var st3 := _mk(23)
	var tm3 := TurnManager.new(st3)
	tm3.begin_turn()
	var x: UnitInstance = st3.units[st3.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))]
	var y: UnitInstance = st3.units[st3.spawn_unit("golden_treant", 0, Vector2i(1, 0))]
	st3.spawn_unit("elf_queen", 0, Vector2i(-4, 0))
	st3.spawn_unit("mechanical_dragon_lord", 1, Vector2i(4, 0))
	var bad: Dictionary = ActionLayer.apply_action(st3, tm3, {
		"seq": st3.next_seq, "player": 0, "type": "skill", "actor": x.id,
		"skill": "raptor_explode", "args": {"group": [y.id]},
	})
	_eq(bad["error"], "invalid_group", "不同组的单位不能一起发动")


# ---------------------------------------------------------------- P19 引导激光 · 选择性参战

func _p19_laser_member_choice() -> void:
	_section = "p19_laser_members"
	var build := func() -> Array:
		var st := _mk(31)
		var lord: UnitInstance = st.units[st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 0))]
		var gat: UnitInstance = st.units[st.spawn_unit("gatling_thunder_dragon", 0, Vector2i(1, 1))]
		var sword: UnitInstance = st.units[st.spawn_unit("sword_armor_dragon", 0, Vector2i(2, -1))]
		var tgt: UnitInstance = st.units[st.spawn_unit("golden_treant", 1, Vector2i(2, 0))]
		st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
		return [st, lord, gat, sword, tgt]

	var s: Array = build.call()
	var cands: Array = Skills.laser_candidates(s[1], s[4], s[0])
	var ids: Array = []
	for c in cands:
		ids.append(c.id)
	_eq(ids, [s[2].id, s[3].id], "候选参战单位 = 能打到目标的己方单位（按 id 排序）")

	# 只让其中一个参战：另一个本回合的攻击行动保留
	var only: Array = build.call()
	var r: Dictionary = Skills.use_skill(only[1], "lord_laser", only[0],
		{"target": only[4], "members": [only[2]]})
	_ok(r["ok"], "显式指定一名参战单位")
	_ok(only[2].has_attacked, "被点名的单位开了火")
	_ok(not only[3].has_attacked, "没被点名的单位保留自己的攻击行动")

	# 同一单位重复点名：不能靠它多打一次
	var dup: Array = build.call()
	var before: String = dup[0].to_json()
	var rd: Dictionary = Skills.use_skill(dup[1], "lord_laser", dup[0],
		{"target": dup[4], "members": [dup[2], dup[2]]})
	_ok(not rd["ok"], "重复点名同一单位被拒")
	_eq(dup[0].to_json(), before, "被拒时不改状态、不耗骰")

	# 省略 members：仍然是全员参战（向后兼容）
	var auto: Array = build.call()
	var ra: Dictionary = Skills.use_skill(auto[1], "lord_laser", auto[0], {"target": auto[4]})
	_ok(ra["ok"], "省略 members 自动收集")
	_ok(auto[2].has_attacked and auto[3].has_attacked, "自动模式全员参战")


## args 最终来自网络动作序列，字段缺失或类型不对必须被拒绝，不能抛脚本错误。
func _edge_inputs() -> void:
	_section = "edge_inputs"
	var st := _mk()

	var rex: UnitInstance = st.units[st.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))]
	rex.charges = 2
	var r1: Dictionary = Skills.use_skill(rex, "trex_trample", st, {})
	_ok(not r1["ok"], "践踏缺 dest 被拒")
	_eq(rex.charges, 2, "践踏缺 dest 不扣充能")

	var lord: UnitInstance = st.units[st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(2, 0))]
	lord.charges = 3
	_ok(not Skills.use_skill(lord, "lord_roar", st, {})["ok"], "咆哮缺 dir 被拒")

	var ptero: UnitInstance = st.units[st.spawn_unit("wind_pterosaur", 0, Vector2i(4, 0))]
	ptero.charges = 3
	_ok(not Skills.use_skill(ptero, "pterosaur_double", st, {})["ok"], "双管齐下缺方向被拒")
	_ok(not Skills.use_skill(ptero, "pterosaur_double", st, {"dir1": "x", "dir2": 3})["ok"], "双管齐下方向类型错误被拒")

	var portal: UnitInstance = st.units[st.spawn_unit("space_portal", 0, Vector2i(3, 0))]
	portal.charges = 3
	_ok(not Skills.use_skill(portal, "portal_swap", st, {})["ok"], "跃迁缺 target 被拒")
	_ok(not Skills.use_skill(portal, "portal_link", st, {"amount": null})["ok"], "数量为 null 被拒")
	_ok(not Skills.use_skill(portal, "portal_link", st, {"from": portal, "to": portal, "amount": 1})["ok"], "不能给自己转移充能")
	_ok(not Skills.use_skill(portal, "no_such_skill", st, {})["ok"], "未知技能被拒")

	# 死亡结算的幂等与参数边界
	Rules.on_unit_death(st, 999, 0)
	_ok(true, "不存在的单位死亡结算不报错")
	Rules.on_unit_death(st, rex.id, 42)
	_ok(true, "越界 killer 不报错")
	Rules.on_unit_death(st, rex.id, 0)
	_ok(not st.units.has(rex.id), "重复结算不会复活单位")

	# 部署的破坏性输入
	_ok(not Deployment.validate([], UnitData.RACE_DRAGON)["valid"], "空选择不合法")
	_ok(not Deployment.validate(["nope"], UnitData.RACE_DRAGON)["valid"], "未知单位不合法")
	var dup: Array = _pick_six(UnitData.RACE_DRAGON)
	dup[1] = dup[0]
	_ok(not Deployment.validate(dup, UnitData.RACE_DRAGON)["valid"], "重复选择不合法")
	# 空种族串 = 不校验种族，但数量校验照常生效
	_ok(Deployment.validate(_pick_six(UnitData.RACE_DRAGON), "")["valid"], "空种族串跳过种族校验")
	_ok(not Deployment.validate(_pick_six(UnitData.RACE_DRAGON).slice(0, 4), "")["valid"], "空种族串仍校验数量")


func _pick_six(race: String) -> Array:
	var out: Array = []
	var colors := {}
	for id in UnitData.deployable(race):
		var c: int = UnitData.UNITS[id]["color"]
		if not colors.has(c):
			colors[c] = true
			out.append(id)
	for id in UnitData.deployable(race):
		if out.size() >= 6:
			break
		if not out.has(id):
			out.append(id)
	return out


# ---------------------------------------------------------------- P20 代码评审修复回归

func _p20_review_fixes() -> void:
	_section = "P20"
	var st := _mk()
	var tm := TurnManager.new(st)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	var qid := st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var q: UnitInstance = st.units[qid]
	# ① 0 伤害不触发女王之怒 / 受伤标记
	var c0 := q.charges
	Rules.deal_damage_ex(st, q, 0, 0)
	_eq(q.charges, c0, "0 伤害不触发女王之怒")
	_ok(not q.damaged_this_round, "0 伤害不标记 damaged_this_round")
	Rules.deal_damage_ex(st, q, 1, 0)
	_eq(q.charges, c0 + 1, "真实伤害仍触发女王之怒")

	# ② group 重复成员被拒，且不改状态
	var pid := st.spawn_unit("elf_prince", 0, Vector2i(0, 2))
	var iid := st.spawn_unit("elf_prince", 0, Vector2i(1, 1))
	st.units[iid].is_illusion = true
	tm.begin_turn()
	var r: Dictionary = ActionLayer.apply_action(st, tm, {"type": "move", "seq": st.next_seq,
		"player": 0, "actor": pid, "to": [0, 1], "args": {"group": [iid, iid]}})
	_ok(not r["ok"] and r["error"] == "invalid_group", "重复 group 成员 → invalid_group")
	_eq(st.units[iid].position, Vector2i(1, 1), "被拒后位置不变")
	r = ActionLayer.apply_action(st, tm, {"type": "move", "seq": st.next_seq,
		"player": 0, "actor": pid, "to": [0, 1], "args": {"group": [iid]}})
	_ok(r["ok"], "正常 group 移动仍可用")
	_eq(st.units[iid].position, Vector2i(1, 0), "同组按相同位移移动一次")

	# ③ 践踏不能落到棋盘外
	var st2 := _mk()
	st2.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st2.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var tid := st2.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 4))
	var tr: UnitInstance = st2.units[tid]
	tr.charges = 3
	var res: Dictionary = Skills.use_skill(tr, "trex_trample", st2, {"dest": Vector2i(0, 6)})
	_ok(not res["ok"], "践踏到棋盘外被拒")
	_eq(tr.position, Vector2i(0, 4), "被拒后位置不变")
	_eq(tr.charges, 3, "被拒后不扣 ○")

	# ④ 荒野形态下不能召唤
	var st3 := _mk()
	st3.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st3.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var did := st3.spawn_unit("druid", 1, Vector2i(0, 3))
	var dr: UnitInstance = st3.units[did]
	dr.charges = 3
	dr.add_status(UnitInstance.STATUS_BEAST, -1)
	res = Skills.use_skill(dr, "druid_summon", st3, {"amount": 1})
	_ok(not res["ok"], "荒野形态下召唤被拒")
	_eq(dr.charges, 3, "被拒后不扣 ○")
	dr.remove_status(UnitInstance.STATUS_BEAST)
	res = Skills.use_skill(dr, "druid_summon", st3, {"amount": 1})
	_ok(res["ok"], "非荒野形态可召唤")

	# ⑤ 双方主将同时阵亡 → 平局
	var st4 := _mk()
	var b0 := st4.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 1))
	var b1 := st4.spawn_unit("elf_queen", 1, Vector2i(0, -1))
	var raptor := st4.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))
	var tm4 := TurnManager.new(st4)
	tm4.begin_turn()
	st4.units[b0].hp = 1
	st4.units[b1].hp = 1
	var r4: Dictionary = ActionLayer.apply_action(st4, tm4, {"type": "skill", "seq": st4.next_seq,
		"player": 0, "actor": raptor, "skill": "raptor_explode", "args": {}})
	_ok(r4["ok"], "自爆可执行")
	_ok(st4.game_over, "双主将阵亡 → 对局结束")
	_eq(st4.winner, -1, "同时阵亡 → 平局 winner=-1")

	# ⑥ 间接伤害要有 damaged 事件（否则画面上看不到自爆 / 引燃的伤害）
	var st5 := _mk()
	st5.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st5.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var rp := st5.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))
	var wolf := st5.spawn_unit("wolf_spirit", 1, Vector2i(1, 0))
	var ally := st5.spawn_unit("wind_pterosaur", 0, Vector2i(0, 1))
	var tm5 := TurnManager.new(st5)
	tm5.begin_turn()
	var hp_w: int = st5.units[wolf].hp
	var r5: Dictionary = ActionLayer.apply_action(st5, tm5, {"type": "skill", "seq": st5.next_seq,
		"player": 0, "actor": rp, "skill": "raptor_explode", "args": {}})
	_ok(r5["ok"], "自爆可执行")
	var dmg_targets := {}
	var died_at := -1
	var first_dmg := -1
	for i in r5["events"].size():
		var ev: Dictionary = r5["events"][i]
		if ev["type"] == "damaged":
			dmg_targets[int(ev["target"])] = int(ev["amount"])
			if first_dmg < 0:
				first_dmg = i
		elif ev["type"] == "died" and died_at < 0:
			died_at = i
	_eq(dmg_targets.get(wolf, 0), 1, "相邻敌方单位有 damaged 事件（-1）")
	_eq(dmg_targets.get(ally, 0), 1, "相邻友方单位也有 damaged 事件（引燃敌我皆伤）")
	_eq(st5.units[wolf].hp, hp_w - 1, "事件与真实血量一致")
	_ok(first_dmg >= 0 and (died_at < 0 or first_dmg < died_at), "damaged 事件排在 died 之前")
	_ok(not dmg_targets.has(rp), "自爆者自身不报伤害")


# ---------------------------------------------------------------- 汇总

# ---------------------------------------------------------------- P21 荒野形态 ○ 抵消流血

## 熊形态下，流血伤害应被 ○ 抵消（每个 ○ 抵消 1 点），○ 耗尽自动解除形态。
func _p21_beast_o_block_bleed() -> void:
	_section = "p21_beast_block_bleed"
	var st := _mk()
	var druid: UnitInstance = st.units[st.spawn_unit("druid", 0, Vector2i(0, 0))]
	druid.charges = 2
	druid.hp = 4
	druid.add_status(UnitInstance.STATUS_BEAST, -1)
	druid.add_status(UnitInstance.STATUS_BLEED, -1)
	var tm := TurnManager.new(st)
	st.current_player = 0
	tm.begin_turn()
	_eq(druid.hp, 4, "熊形态 ○ 抵消流血：不扣血")
	_eq(druid.charges, 1, "抵消流血消耗 1 个 ○")
	_ok(druid.has_status(UnitInstance.STATUS_BEAST), "○ 未耗尽，保持熊形态")
	# ○ 耗尽后解除形态，流血不再被抵挡
	druid.charges = 0
	druid.hp = 4
	tm.begin_turn()
	_ok(not druid.has_status(UnitInstance.STATUS_BEAST), "○ 耗尽自动解除熊形态")
	_eq(druid.hp, 3, "无 ○ 时流血正常扣血")


# ---------------------------------------------------------------- P22 法师阵亡自动清 pending_surge

## 法师攻击命中后 pending_surge 待响应；若法师阵亡，后续动作应自动清空 pending_surge 放行（不再死锁）。
func _p22_dead_mage_clears_surge() -> void:
	_section = "p22_dead_mage_surge"
	var st := _mk()
	var tm := TurnManager.new(st)
	st.current_player = 0
	tm.begin_turn()
	var mage_id: int = st.spawn_unit("high_elf_mage", 1, Vector2i(0, 0))
	st.pending_surge = {"attacker_id": mage_id, "target_id": -1}
	st.remove_unit(mage_id)   # 法师阵亡/离场
	var r: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0, "type": "pass"})
	_ok(r["ok"], "法师阵亡后 pending_surge 自动清空，pass 动作放行")
	_ok(st.pending_surge.is_empty(), "pending_surge 已清空")


# ---------------------------------------------------------------- P23 建筑免疫流血

## 建筑（移速 0，如热能工厂）免疫流血：apply_bleed 跳过，撕咬命中也不施加流血。
func _p23_building_immune_to_bleed() -> void:
	_section = "p23_building_immune_bleed"
	# ① apply_bleed：建筑即使挂着流血状态也不扣血
	var st := _mk()
	var fac: UnitInstance = st.units[st.spawn_unit("heat_factory", 0, Vector2i(0, 0))]
	fac.hp = 3
	fac.add_status(UnitInstance.STATUS_BLEED, -1)
	_ok(not Rules.apply_bleed(st, fac), "建筑 apply_bleed 返回 false（免疫）")
	_eq(fac.hp, 3, "建筑流血不扣血")
	# ② 撕咬命中建筑：不施加流血
	var hit := false
	for seed_value in range(1, 100):
		var st2 := _mk(seed_value)
		var trex: UnitInstance = st2.units[st2.spawn_unit("vibranium_t_rex", 0, Vector2i(0, 0))]
		var fac2: UnitInstance = st2.units[st2.spawn_unit("heat_factory", 1, Vector2i(1, 0))]
		var r: Dictionary = Skills._trex_bite(trex, st2, {"target": fac2})
		if r.get("ok", false) and int(r.get("hits", 0)) > 0:
			hit = true
			_ok(not fac2.has_status(UnitInstance.STATUS_BLEED), "撕咬命中建筑不施加流血")
			break
	_ok(hit, "多种子内找到撕咬命中建筑")


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("P1–P7 全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
