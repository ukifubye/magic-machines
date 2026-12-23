extends SceneTree
## R3 单元测试：技能系统第一批（7 个技能）。
## 运行：godot --headless --path <项目根> --script res://tests/test_r3.gd

const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const Skills = preload("res://src/core/skills.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const Rules = preload("res://src/core/rules.gd")
const Stats = preload("res://src/core/stats.gd")
const Triggers = preload("res://src/core/triggers.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_test_framework()
	_test_portal_swap()
	_test_portal_link()
	_test_raptor_explode()
	_test_treant_sap()
	_test_treant_quake()
	_test_heal()
	_test_trex_bite()
	_test_trex_trample()
	_test_gatling_buffs()
	_test_ignite()
	_test_death_removal()
	_test_lord_roar()
	_test_line_attack()
	_test_pterosaur_double()
	_test_fire_aoe()
	_test_factory_produce()
	_test_druid_summon()
	_test_treant_grow()
	_test_stats()
	_test_sword_guard()
	_test_queen_songs()
	_test_damage_triggers()
	_test_turn_triggers()
	_test_invisible()
	_test_precision_shot()
	_test_paladin_aura()
	_test_mage_surge()
	_test_orb_block()
	_test_pierce_double_mage_block()
	_test_queen_distribute()
	_test_druid_beast()
	_test_pierce_normal_attack()
	_test_suppressive_fire()
	_test_rapid_fire()
	_test_unstoppable()
	_test_bloodlust()
	_test_shared_ap()
	_test_raptor_squad()
	_test_prince_mirror()
	_test_lord_laser()
	_test_unyielding()
	_report()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


func _mk_state() -> BattleState:
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	return st


# ---------------------------------------------------------------- 框架

func _test_framework() -> void:
	_section = "framework"
	_eq(Skills.skills_of("space_portal").size(), 2, "空间传送门有 2 个技能")
	_eq(Skills.skills_of("mechanical_dragon_lord").size(), 2, "机械龙王有 2 个技能（巨龙咆哮 + 引导激光）")
	_ok(Skills.can_use(UnitInstance.new(1, "space_portal", 0, Vector2i.ZERO), "portal_swap"), "无充能也能用空间跃迁")

	var unit := UnitInstance.new(1, "golden_treant", 0, Vector2i.ZERO)
	_ok(not Skills.can_use(unit, "treant_quake"), "充能不足不能用震地波")
	unit.charges = 3
	_ok(Skills.can_use(unit, "treant_quake"), "有充能可用震地波")


# ---------------------------------------------------------------- 空间跃迁

func _test_portal_swap() -> void:
	_section = "portal_swap"
	var st := _mk_state()
	var portal_id := st.spawn_unit("space_portal", 0, Vector2i(1, 1))
	var portal: UnitInstance = st.units[portal_id]
	var ally_id := st.spawn_unit("sword_armor_dragon", 0, Vector2i(3, 1))
	var ally: UnitInstance = st.units[ally_id]

	var r: Dictionary = Skills.use_skill(portal, "portal_swap", st, {"target": ally})
	_ok(r["ok"], "空间跃迁成功")
	_eq(portal.position, Vector2i(3, 1), "传送门换到目标位置")
	_eq(ally.position, Vector2i(1, 1), "目标换到传送门原位置")
	_eq(ally.charges, 1, "目标友方 +1○")

	# 换到敌方应失败
	var portal2_id := st.spawn_unit("space_portal", 0, Vector2i(0, 1))
	var portal2: UnitInstance = st.units[portal2_id]
	var enemy: UnitInstance = st.get_unit_at(Vector2i(0, -5))  # 精灵女王
	var r2: Dictionary = Skills.use_skill(portal2, "portal_swap", st, {"target": enemy})
	_ok(not r2["ok"], "不能与敌方互换")


# ---------------------------------------------------------------- 能量链接

func _test_portal_link() -> void:
	_section = "portal_link"
	var st := _mk_state()
	var portal_id := st.spawn_unit("space_portal", 0, Vector2i(1, 1))
	var portal: UnitInstance = st.units[portal_id]
	var a_id := st.spawn_unit("sword_armor_dragon", 0, Vector2i(2, 1))
	var a: UnitInstance = st.units[a_id]
	var b_id := st.spawn_unit("scavenger_wyrm", 0, Vector2i(1, 2))
	var b: UnitInstance = st.units[b_id]
	a.charges = 2

	var r: Dictionary = Skills.use_skill(portal, "portal_link", st, {"from": a, "to": b, "amount": 2})
	_ok(r["ok"], "能量链接成功")
	_eq(a.charges, 0, "来源○清零")
	_eq(b.charges, 2, "目标获得 2○")

	# 超量拿取应只拿实际数量
	a.charges = 1
	portal.has_used_skill = false  # 重置（测试连续施放）
	var r2: Dictionary = Skills.use_skill(portal, "portal_link", st, {"from": a, "to": b, "amount": 5})
	_ok(r2["ok"], "超额拿取仍成功（拿实际量）")
	_eq(r2.get("moved", -1), 1, "实际只转移 1 个")


# ---------------------------------------------------------------- 自爆

func _test_raptor_explode() -> void:
	_section = "raptor_explode"
	var st := _mk_state()
	var raptor_id := st.spawn_unit("self_destruct_raptor", 0, Vector2i(1, 1))
	var raptor: UnitInstance = st.units[raptor_id]
	# 相邻放一个友军和一个敌军
	var ally_id := st.spawn_unit("scavenger_wyrm", 0, Vector2i(2, 1))
	var ally: UnitInstance = st.units[ally_id]
	var enemy_id := st.spawn_unit("elf_prince", 1, Vector2i(1, 2))
	var enemy: UnitInstance = st.units[enemy_id]
	var ally_hp := ally.hp
	var enemy_hp := enemy.hp

	var r: Dictionary = Skills.use_skill(raptor, "raptor_explode", st, {})
	_ok(r["ok"], "自爆成功")
	_ok(not st.units.has(raptor_id), "自爆单位被移除")
	_eq(ally.hp, ally_hp - 1, "友军受 1 伤害（误伤）")
	_eq(enemy.hp, enemy_hp - 1, "敌军受 1 伤害")


# ---------------------------------------------------------------- 叶木降林

func _test_treant_sap() -> void:
	_section = "treant_sap"
	var st := _mk_state()
	var treant_id := st.spawn_unit("golden_treant", 0, Vector2i(1, 1))
	var treant: UnitInstance = st.units[treant_id]

	var r: Dictionary = Skills.use_skill(treant, "treant_sap", st, {})
	_ok(r["ok"], "叶木降林成功")
	_eq(treant.hp, 4, "消耗 1 血（5→4）")
	_eq(treant.charges, 1, "获得 1○")

	treant.hp = 1
	var r2: Dictionary = Skills.use_skill(treant, "treant_sap", st, {})
	_ok(not r2["ok"], "只剩 1 血不能自伤换○")


# ---------------------------------------------------------------- 震地波

func _test_treant_quake() -> void:
	_section = "treant_quake"
	var st := _mk_state()
	var treant_id := st.spawn_unit("golden_treant", 0, Vector2i(1, 1))
	var treant: UnitInstance = st.units[treant_id]
	treant.charges = 3
	var enemy_id := st.spawn_unit("elf_prince", 1, Vector2i(2, 1))
	var enemy: UnitInstance = st.units[enemy_id]
	var enemy_hp := enemy.hp

	var r: Dictionary = Skills.use_skill(treant, "treant_quake", st, {})
	_ok(r["ok"], "震地波成功")
	_eq(enemy.hp, enemy_hp - 1, "相邻敌方受 1 伤害")
	_ok(enemy.has_status(UnitInstance.STATUS_STUN), "敌方被晕眩")
	_eq(treant.charges, 3, "消耗1○且影响1敌人+1○，净不变（3-1+1）")


# ---------------------------------------------------------------- 回血

func _test_heal() -> void:
	_section = "heal"
	var st := _mk_state()
	# 修修补补
	var wyrm_id := st.spawn_unit("scavenger_wyrm", 0, Vector2i(1, 1))
	var wyrm: UnitInstance = st.units[wyrm_id]
	wyrm.charges = 3
	var ally_id := st.spawn_unit("sword_armor_dragon", 0, Vector2i(2, 1))
	var ally: UnitInstance = st.units[ally_id]
	ally.hp = 2
	var r: Dictionary = Skills.use_skill(wyrm, "wyrm_repair", st, {"target": ally})
	_ok(r["ok"], "修修补补成功")
	_eq(ally.hp, 3, "回血 +1")

	# 满血且无状态：治疗空转 → 按 rules.md #19 不生效、不计费
	ally.hp = ally.max_hp()
	wyrm.has_used_skill = false  # 重置（测试连续施放）
	var charges_before := wyrm.charges
	var r2: Dictionary = Skills.use_skill(wyrm, "wyrm_repair", st, {"target": ally})
	_ok(not r2["ok"], "满血且无状态时不生效")
	_eq(ally.hp, ally.max_hp(), "回血不超过初始值")
	_eq(wyrm.charges, charges_before, "空转不扣充能")

	# 满血但中毒：生命回复要负责清除中毒（rules.md #3），因此仍然有效
	ally.add_status(UnitInstance.STATUS_POISON, -1)
	var r2b: Dictionary = Skills.use_skill(wyrm, "wyrm_repair", st, {"target": ally})
	_ok(r2b["ok"], "满血但中毒时可施放")
	_ok(not ally.has_status(UnitInstance.STATUS_POISON), "治疗清除中毒")

	# 圣光疗愈（2格内视线）
	var pal_id := st.spawn_unit("dark_elf_paladin", 1, Vector2i(2, 3))
	var pal: UnitInstance = st.units[pal_id]
	pal.charges = 3
	var ally2_id := st.spawn_unit("elf_prince", 1, Vector2i(2, 1))
	var ally2: UnitInstance = st.units[ally2_id]
	ally2.hp = 1
	var r3: Dictionary = Skills.use_skill(pal, "paladin_heal", st, {"target": ally2})
	_ok(r3["ok"], "圣光疗愈成功")
	_eq(ally2.hp, 2, "2格内回血 +1")


# ---------------------------------------------------------------- 撕咬

func _test_trex_bite() -> void:
	_section = "trex_bite"
	var st := _mk_state()
	var trex_id := st.spawn_unit("vibranium_t_rex", 0, Vector2i(1, 1))
	var trex: UnitInstance = st.units[trex_id]
	trex.charges = 3
	var enemy_id := st.spawn_unit("elf_prince", 1, Vector2i(2, 1))
	var enemy: UnitInstance = st.units[enemy_id]
	var r: Dictionary = Skills.use_skill(trex, "trex_bite", st, {"target": enemy})
	_ok(r["ok"], "撕咬成功")
	_eq(enemy.has_status(UnitInstance.STATUS_BLEED), r["hits"] > 0, "命中则流血，未命中不流血")


# ---------------------------------------------------------------- 践踏

func _test_trex_trample() -> void:
	_section = "trex_trample"
	var st := _mk_state()
	var trex_id := st.spawn_unit("vibranium_t_rex", 0, Vector2i(1, 1))
	var trex: UnitInstance = st.units[trex_id]
	trex.charges = 3
	# 非直线应失败（(2,2) 与 (1,1) 不共线，距离 2）
	var bad: Dictionary = Skills.use_skill(trex, "trex_trample", st, {"dest": Vector2i(2, 2)})
	_ok(not bad["ok"], "非直线不能践踏")
	# 直线践踏
	trex.has_used_skill = false
	trex.charges = 3
	var victim_id := st.spawn_unit("scavenger_wyrm", 1, Vector2i(2, 1))
	var victim: UnitInstance = st.units[victim_id]
	var vhp := victim.hp
	var r: Dictionary = Skills.use_skill(trex, "trex_trample", st, {"dest": Vector2i(3, 1)})
	_ok(r["ok"], "践踏成功")
	_eq(trex.position, Vector2i(3, 1), "移动到终点")
	_eq(victim.hp, vhp - 1, "被穿过单位受 1 伤害")

	# 回归：1 血霸王龙践踏穿过 1 血敌方自爆迅龙 → 迅龙阵亡引燃炸死霸王龙，
	# 不能对已移除的施法者调用 move_unit（否则脚本错误，AP 未扣、seq 不推进）
	var st2 := _mk_state()
	var trex2_id := st2.spawn_unit("vibranium_t_rex", 0, Vector2i(1, 1))
	var trex2: UnitInstance = st2.units[trex2_id]
	trex2.charges = 3
	trex2.hp = 1
	var raptor_id := st2.spawn_unit("self_destruct_raptor", 1, Vector2i(2, 1))
	st2.units[raptor_id].hp = 1
	var r2: Dictionary = Skills.use_skill(trex2, "trex_trample", st2, {"dest": Vector2i(3, 1)})
	_ok(r2["ok"], "践踏（自爆迅龙）成功")
	_ok(not st2.units.has(raptor_id), "被穿过的 1 血自爆迅龙阵亡")
	_ok(not st2.units.has(trex2_id), "引燃炸死 1 血霸王龙")
	_ok(not st2.has_unit_at(Vector2i(3, 1)), "阵亡的霸王龙不会占到终点格")
	_ok(st2.get_unit_at(Vector2i(1, 1)) == null, "原格已腾空")


# ---------------------------------------------------------------- 燃烧弹/冰冻弹

func _test_gatling_buffs() -> void:
	_section = "gatling_buffs"
	var st := _mk_state()
	var g_id := st.spawn_unit("gatling_thunder_dragon", 0, Vector2i(1, 1))
	var g: UnitInstance = st.units[g_id]
	g.charges = 3
	var r: Dictionary = Skills.use_skill(g, "gatling_incendiary", st, {})
	_ok(r["ok"], "燃烧弹成功")
	_ok(g.has_status(UnitInstance.STATUS_INCENDIARY), "获得燃烧弹增益")

	var g2_id := st.spawn_unit("gatling_thunder_dragon", 0, Vector2i(0, 1))
	var g2: UnitInstance = st.units[g2_id]
	g2.charges = 3
	var r2: Dictionary = Skills.use_skill(g2, "gatling_frost", st, {})
	_ok(r2["ok"], "冰冻弹成功")
	_ok(g2.has_status(UnitInstance.STATUS_FROST), "获得冰冻弹增益")


# ---------------------------------------------------------------- 引燃

func _test_ignite() -> void:
	_section = "ignite"
	var st := _mk_state()
	var raptor_id := st.spawn_unit("self_destruct_raptor", 1, Vector2i(1, 1))
	var ally_id := st.spawn_unit("scavenger_wyrm", 1, Vector2i(2, 1))
	var ally: UnitInstance = st.units[ally_id]
	var ally_hp := ally.hp
	# 敌方杀死迅龙 → 引燃相邻（含友军）
	Rules.on_unit_death(st, raptor_id, 0)
	_ok(not st.units.has(raptor_id), "迅龙被移除")
	_eq(ally.hp, ally_hp - 1, "引燃对相邻友军也造成 1 伤害")


# ---------------------------------------------------------------- 死亡结算

func _test_death_removal() -> void:
	_section = "death_removal"
	var st := _mk_state()
	var boss: UnitInstance = st.units[st.players[0]["boss_id"]]
	_eq(boss.charges, 0, "主将初始 0○")
	var enemy_id := st.spawn_unit("scavenger_wyrm", 1, Vector2i(1, 1))
	var enemy: UnitInstance = st.units[enemy_id]
	Rules.on_unit_death(st, enemy_id, 0)
	_ok(not st.units.has(enemy_id), "死亡单位被移除")
	_ok(not st.has_unit_at(Vector2i(1, 1)), "占位清除")
	_eq(boss.charges, 1, "击杀敌方 → 主将 +1○")


# ---------------------------------------------------------------- 巨龙咆哮

func _test_lord_roar() -> void:
	_section = "lord_roar"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	var lord_id := st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(1, 1))
	var lord: UnitInstance = st.units[lord_id]
	lord.charges = 3
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var e_id := st.spawn_unit("elf_prince", 1, Vector2i(1, 0))
	var e: UnitInstance = st.units[e_id]
	var f_id := st.spawn_unit("scavenger_wyrm", 0, Vector2i(0, 1))
	var f: UnitInstance = st.units[f_id]
	var r: Dictionary = Skills.use_skill(lord, "lord_roar", st, {"dir": Vector2i(0, -1)})
	_ok(r["ok"], "巨龙咆哮成功")
	_eq(lord.charges, 1, "消耗 2○（3→1）")
	_ok(e.has_status(UnitInstance.STATUS_STUN), "锥形内敌方被震慑")
	_ok(not f.has_status(UnitInstance.STATUS_STUN), "锥形内友军不被震慑（只打敌方）")


# ---------------------------------------------------------------- 贯穿攻击

func _test_line_attack() -> void:
	_section = "line_attack"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var attacker_id := st.spawn_unit("wind_pterosaur", 0, Vector2i(0, 0))
	var attacker: UnitInstance = st.units[attacker_id]
	st.spawn_unit("scavenger_wyrm", 0, Vector2i(1, 0))  # 友军在直线中间
	st.spawn_unit("elf_prince", 1, Vector2i(2, 0))      # 敌人在友军后方
	var res: Dictionary = Rules.line_attack(attacker, Vector2i(1, 0), st)
	_eq(res["results"].size(), 0, "友军阻挡：光束不能穿过友军命中后方敌人")


# ---------------------------------------------------------------- 双管齐下

func _test_pterosaur_double() -> void:
	_section = "pterosaur_double"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var pter_id := st.spawn_unit("wind_pterosaur", 0, Vector2i(1, 1))
	var pter: UnitInstance = st.units[pter_id]
	pter.charges = 3
	# 两条线都空 = 空挥，不生效（审计修复：空挥不计费）
	var empty: Dictionary = Skills.use_skill(pter, "pterosaur_double", st, {"dir1": Vector2i(1, 0), "dir2": Vector2i(0, 1)})
	_ok(not empty["ok"] and pter.charges == 3, "两条线都没有单位：空挥不生效、不扣 ○")
	st.spawn_unit("golden_treant", 1, Vector2i(3, 1))   # 任一条线上有目标即可
	var r: Dictionary = Skills.use_skill(pter, "pterosaur_double", st, {"dir1": Vector2i(1, 0), "dir2": Vector2i(0, 1)})
	_ok(r["ok"], "双管齐下成功")
	pter.has_used_skill = false
	pter.charges = 3
	var bad: Dictionary = Skills.use_skill(pter, "pterosaur_double", st, {"dir1": Vector2i(1, 0), "dir2": Vector2i(1, 0)})
	_ok(not bad["ok"], "两个方向相同应失败")


# ---------------------------------------------------------------- 燃烧弹 AOE

func _test_fire_aoe() -> void:
	_section = "fire_aoe"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var defender_id := st.spawn_unit("elf_prince", 1, Vector2i(2, 1))
	var defender: UnitInstance = st.units[defender_id]
	var friend_id := st.spawn_unit("scavenger_wyrm", 0, Vector2i(2, 0))
	var friend: UnitInstance = st.units[friend_id]
	var enemy_id := st.spawn_unit("high_elf_mage", 1, Vector2i(3, 1))
	var enemy: UnitInstance = st.units[enemy_id]
	var d_hp := defender.hp
	var f_hp := friend.hp
	var e_hp := enemy.hp
	Rules._fire_aoe(st, defender, 0)
	_eq(defender.hp, d_hp - 1, "目标受 1 火伤")
	_eq(friend.hp, f_hp - 1, "相邻友军也受 1 火伤（不分敌我）")
	_eq(enemy.hp, e_hp - 1, "相邻敌军受 1 火伤")


# ---------------------------------------------------------------- 生产

func _test_factory_produce() -> void:
	_section = "factory_produce"
	var st := _mk_state()
	var fac_id := st.spawn_unit("heat_factory", 0, Vector2i(1, 1))
	var fac: UnitInstance = st.units[fac_id]
	fac.charges = 2
	var r: Dictionary = Skills.use_skill(fac, "factory_produce", st, {"amount": 2})
	_ok(r["ok"], "生产成功")
	_eq(r["produced"], 2, "生产 2 只自爆迅龙")
	_eq(fac.charges, 0, "消耗 2○")
	_eq(st.count_units("self_destruct_raptor", 0), 2, "场上有 2 只自爆迅龙")


# ---------------------------------------------------------------- 野兽召唤

func _test_druid_summon() -> void:
	_section = "druid_summon"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(0, 5))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -5))
	var druid_id := st.spawn_unit("druid", 0, Vector2i(1, 1))
	var druid: UnitInstance = st.units[druid_id]
	_eq(druid.charges, 2, "德鲁伊开局自带 2○（自然之力）")
	var r: Dictionary = Skills.use_skill(druid, "druid_summon", st, {"amount": 2})
	_ok(r["ok"], "野兽召唤成功")
	_eq(r["produced"], 2, "召唤 2 只狼灵")
	_eq(st.count_units("wolf_spirit", 0), 2, "场上有 2 只狼灵")
	_eq(druid.charges, 0, "消耗 2○")


# ---------------------------------------------------------------- 野蛮生长

func _test_treant_grow() -> void:
	_section = "treant_grow"
	var st := _mk_state()
	var treant_id := st.spawn_unit("golden_treant", 0, Vector2i(1, 1))
	var treant: UnitInstance = st.units[treant_id]
	treant.charges = 3
	treant.hp = 2
	var r: Dictionary = Skills.use_skill(treant, "treant_grow", st, {"amount": 2})
	_ok(r["ok"], "野蛮生长成功")
	_eq(treant.charges, 1, "消耗 2○（3→1）")
	_eq(treant.hp, 4, "回复 2❤（2→4）")
	# 回血不超上限
	treant.has_used_skill = false
	treant.charges = 3
	var r2: Dictionary = Skills.use_skill(treant, "treant_grow", st, {"amount": 3})
	_ok(r2["ok"], "再次野蛮生长成功")
	_eq(treant.hp, treant.max_hp(), "回复不超上限")


# ---------------------------------------------------------------- 有效数值

func _test_stats() -> void:
	_section = "stats"
	var st := _mk_state()
	# 加速领域：传送门 2 格内友方生命单位移速 +1
	var portal_id := st.spawn_unit("space_portal", 0, Vector2i(1, 0))
	var sword_id := st.spawn_unit("sword_armor_dragon", 0, Vector2i(0, 1))
	var sword: UnitInstance = st.units[sword_id]
	_eq(Stats.effective_move(sword, st), 3, "加速领域：2 格内移速 +1（2→3）")
	var far_id := st.spawn_unit("sword_armor_dragon", 0, Vector2i(0, 3))
	var far: UnitInstance = st.units[far_id]
	_eq(Stats.effective_move(far, st), 2, "距离外不受加速领域影响")
	# 攻击力加减
	var e_id := st.spawn_unit("elf_prince", 1, Vector2i(2, 0))
	var e: UnitInstance = st.units[e_id]
	_eq(Stats.effective_attack(e, st), 3, "攻击力基础值")
	e.add_status(UnitInstance.STATUS_ATK_UP, 1)
	_eq(Stats.effective_attack(e, st), 4, "攻击力 +1")


# ---------------------------------------------------------------- 玄武力场

func _test_sword_guard() -> void:
	_section = "sword_guard"
	var st := _mk_state()
	var sword_id := st.spawn_unit("sword_armor_dragon", 0, Vector2i(1, 1))
	var sword: UnitInstance = st.units[sword_id]
	sword.charges = 3
	var ally_id := st.spawn_unit("scavenger_wyrm", 0, Vector2i(2, 1))
	var ally: UnitInstance = st.units[ally_id]
	var r: Dictionary = Skills.use_skill(sword, "sword_guard", st, {})
	_ok(r["ok"], "玄武力场成功")
	_ok(ally.has_status(UnitInstance.STATUS_GUARD), "相邻友方获得护盾")
	var ahp := ally.hp
	Rules.deal_damage(st, ally, 2, 1)
	_eq(ally.hp, ahp - 1, "护盾使受伤 -1（2→1）")


# ---------------------------------------------------------------- 女王之歌

func _test_queen_songs() -> void:
	_section = "queen_songs"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(1, 1))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -5))
	var queen: UnitInstance = st.get_unit_at(Vector2i(1, 1))
	queen.charges = 3
	var ally_id := st.spawn_unit("wood_elf_ranger", 0, Vector2i(2, 1))
	var ally: UnitInstance = st.units[ally_id]
	var enemy_id := st.spawn_unit("scavenger_wyrm", 1, Vector2i(1, 0))
	var enemy: UnitInstance = st.units[enemy_id]
	var r: Dictionary = Skills.use_skill(queen, "queen_guard_song", st, {})
	_ok(r["ok"], "守御之歌成功")
	_ok(enemy.has_status(UnitInstance.STATUS_MOVE_DOWN), "敌方移速 -1")
	_ok(enemy.has_status(UnitInstance.STATUS_ATK_DOWN), "敌方攻击力 -1")
	_ok(not ally.has_status(UnitInstance.STATUS_ATK_DOWN), "友方不受守御之歌影响")
	queen.has_used_skill = false
	queen.charges = 3
	var r2: Dictionary = Skills.use_skill(queen, "queen_inspire_song", st, {})
	_ok(r2["ok"], "鼓舞之歌成功")
	_ok(ally.has_status(UnitInstance.STATUS_MOVE_UP), "友方移速 +1")
	_ok(ally.has_status(UnitInstance.STATUS_ATK_UP), "友方攻击力 +1")


# ---------------------------------------------------------------- 伤害触发

func _test_damage_triggers() -> void:
	_section = "damage_triggers"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(1, 1))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -5))
	var queen: UnitInstance = st.get_unit_at(Vector2i(1, 1))
	queen.charges = 0
	Rules.deal_damage(st, queen, 2, 1)
	_eq(queen.charges, 1, "女王之怒：受伤 +1○")
	var prince_id := st.spawn_unit("elf_prince", 0, Vector2i(0, 1))
	var prince: UnitInstance = st.units[prince_id]
	Triggers.on_dealt_damage(st, prince, 2)
	_eq(prince.charges, 2, "战意汹涌：造成 2 伤害 → +2○")


# ---------------------------------------------------------------- 回合触发

func _test_turn_triggers() -> void:
	_section = "turn_triggers"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 5))
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var factory_id := st.spawn_unit("heat_factory", 0, Vector2i(1, 1))
	var factory: UnitInstance = st.units[factory_id]
	var mage_id := st.spawn_unit("high_elf_mage", 1, Vector2i(2, 2))
	var mage: UnitInstance = st.units[mage_id]
	Triggers.on_turn_start(st, 0)
	_eq(factory.charges, 1, "蓄能：未受伤 → +1○")
	factory.damaged_this_round = true
	Triggers.on_turn_start(st, 0)
	_eq(factory.charges, 1, "蓄能：受伤则不 +1○")
	Triggers.on_turn_end(st, 1)
	_eq(mage.charges, 1, "魔力法球：未攻击 → +1○")


# ---------------------------------------------------------------- 隐匿

func _test_invisible() -> void:
	_section = "invisible"
	var st := _mk_state()
	var ranger_id := st.spawn_unit("wood_elf_ranger", 0, Vector2i(1, 1))
	var ranger: UnitInstance = st.units[ranger_id]
	ranger.charges = 3
	var enemy_id := st.spawn_unit("scavenger_wyrm", 1, Vector2i(2, 1))
	var enemy: UnitInstance = st.units[enemy_id]
	var r: Dictionary = Skills.use_skill(ranger, "ranger_invisible", st, {})
	_ok(r["ok"], "隐匿成功")
	_ok(ranger.has_status(UnitInstance.STATUS_INVISIBLE), "进入隐匿状态")
	# 敌方无法选中隐匿单位
	var atk: Dictionary = Rules.attack_range(enemy, st)
	_ok(not atk.has(Vector2i(1, 1)), "隐匿单位不可被选中")
	# 攻击解除隐匿
	var res: Dictionary = Rules.resolve_attack(ranger, enemy, st)
	_ok(not ranger.has_status(UnitInstance.STATUS_INVISIBLE), "攻击后解除隐匿")


# ---------------------------------------------------------------- 精准抛射

func _test_precision_shot() -> void:
	_section = "precision_shot"
	var st := _mk_state()
	var ranger_id := st.spawn_unit("wood_elf_ranger", 0, Vector2i(0, 0))
	var ranger: UnitInstance = st.units[ranger_id]
	st.spawn_unit("scavenger_wyrm", 0, Vector2i(1, 0))  # 友军阻挡视线
	st.spawn_unit("elf_prince", 1, Vector2i(2, 0))      # 敌人
	var atk: Dictionary = Rules.attack_range(ranger, st)
	_ok(atk.has(Vector2i(2, 0)), "精准抛射：无视视线可攻击")


# ---------------------------------------------------------------- 守护光环

func _test_paladin_aura() -> void:
	_section = "paladin_aura"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(0, 5))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -5))
	var pal_id := st.spawn_unit("dark_elf_paladin", 0, Vector2i(1, 0))
	var pal: UnitInstance = st.units[pal_id]
	var ally_id := st.spawn_unit("wood_elf_ranger", 0, Vector2i(0, 1))
	var ally: UnitInstance = st.units[ally_id]
	var ally_hp := ally.hp
	Rules.deal_damage(st, ally, 1, 1)
	_eq(ally.hp, ally_hp, "守护光环：首伤 1 点被抵消")
	# 卡面「当回合结束时获得」：减伤当下只记账，回合结束才兑现（见 test_fixes P16）
	_eq(pal.charges, 0, "触发光环当下圣武士还没拿到 ○")
	_eq(pal.pending_charges, 1, "○ 记入待结算")
	Rules.deal_damage(st, ally, 1, 1)
	_eq(ally.hp, ally_hp - 1, "第二次受伤不减")
	var tm := TurnManager.new(st)
	tm.end_action()
	_eq(pal.charges, 1, "回合结束时圣武士获得 +1○")


# ---------------------------------------------------------------- 魔力激荡

func _test_mage_surge() -> void:
	_section = "mage_surge"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(0, 5))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -5))
	var mage_id := st.spawn_unit("high_elf_mage", 0, Vector2i(1, 1))
	var mage: UnitInstance = st.units[mage_id]
	var enemy_id := st.spawn_unit("scavenger_wyrm", 1, Vector2i(2, 1))
	var enemy: UnitInstance = st.units[enemy_id]
	# 魔力激荡改为「命中后触发」：攻击命中 → 设 pending_surge → surge 动作消耗 ○ + 1 AP 追加伤害。
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var proven := false
	for i in 80:
		enemy.hp = enemy.max_hp()
		mage.charges = 2
		mage.has_attacked = false
		mage.attacks_this_turn = 0
		st.pending_surge = {}
		_attack(st, tm, mage_id, {}, enemy_id)
		if not st.pending_surge.is_empty():
			_eq(mage.charges, 2, "命中后选 surge 前 ○ 保留")
			var hp_before: int = enemy.hp
			var r2: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": st.current_player, "type": "surge", "actor": mage_id, "args": {"amount": 2}})
			_ok(r2["ok"], "surge 动作成功")
			_eq(mage.charges, 0, "surge 消耗 2○")
			_ok(enemy.hp < hp_before, "surge 追加伤害")
			proven = true
			break
		_eq(mage.charges, 2, "未命中时 ○ 保留")
	_ok(proven, "该用例应至少命中一次")


# ---------------------------------------------------------------- 魔力法球抵伤 / 女王分配

func _test_orb_block() -> void:
	_section = "orb_block"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(0, 5))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -5))
	var mage_id := st.spawn_unit("high_elf_mage", 0, Vector2i(1, 1))
	var mage: UnitInstance = st.units[mage_id]
	mage.charges = 2
	var hp0: int = mage.hp
	mage.hp = hp0 - 2   # 假装刚受了 2 点伤害
	# 待抵消响应 + block 动作：回血 + 扣○
	st.pending_block = [{"unit_id": mage_id, "damage": 2}]
	var tm := TurnManager.new(st)
	st.phase = BattleState.Phase.ACTION
	var action := {"type": "block", "actor": mage_id, "args": {"amount": 2},
		"seq": st.next_seq, "player": 0}
	var res: Dictionary = ActionLayer.apply_action(st, tm, action)
	_ok(res["ok"], "block 动作成功")
	_eq(mage.charges, 0, "消耗 2○")
	_eq(mage.hp, hp0, "回血 2 抵消伤害")
	_eq(st.pending_block.is_empty(), true, "清除待抵消状态")
	# 强制响应：pending_block 非空时，非 block/skip_block 动作被拒
	st.pending_block = [{"unit_id": mage_id, "damage": 1}]
	var pass_a := {"type": "pass", "seq": st.next_seq, "player": 0}
	var r2: Dictionary = ActionLayer.apply_action(st, tm, pass_a)
	_ok(not r2["ok"], "有待抵消时非 block 动作被拒")
	# skip_block 清除
	var skip := {"type": "skip_block", "actor": mage_id, "seq": st.next_seq, "player": 0}
	var r3: Dictionary = ActionLayer.apply_action(st, tm, skip)
	_ok(r3["ok"], "skip_block 成功")
	_eq(st.pending_block.is_empty(), true, "skip 清除待抵消")


## 贯穿攻击命中两个法师：两个都进入待抵消队列，逐个响应（各可抵消）。
func _test_pierce_double_mage_block() -> void:
	_section = "pierce_double_mage_block"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(0, 5))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -5))
	var m1_id := st.spawn_unit("high_elf_mage", 0, Vector2i(1, 1))
	var m2_id := st.spawn_unit("high_elf_mage", 0, Vector2i(2, 1))
	var m1: UnitInstance = st.units[m1_id]
	var m2: UnitInstance = st.units[m2_id]
	m1.charges = 2
	m2.charges = 2
	var m1_hp: int = m1.hp
	var m2_hp: int = m2.hp
	m1.hp = m1_hp - 1   # 各假装刚受了 1 点伤害
	m2.hp = m2_hp - 1
	# 贯穿命中两个法师 → 队列 [m1, m2]
	st.pending_block = [{"unit_id": m1_id, "damage": 1}, {"unit_id": m2_id, "damage": 1}]
	var tm := TurnManager.new(st)
	st.phase = BattleState.Phase.ACTION
	# 第二个法师（m2）抢先响应：必须被拒（只能响应队列头 m1）
	var wrong := {"type": "block", "actor": m2_id, "args": {"amount": 1}, "seq": st.next_seq, "player": 0}
	var rw: Dictionary = ActionLayer.apply_action(st, tm, wrong)
	_ok(not rw["ok"] and rw["error"] == "pending_block", "只能响应队列头法师（m1），不能跳 m2")
	# 第一个法师 m1 抵消 1 点
	var b1 := {"type": "block", "actor": m1_id, "args": {"amount": 1}, "seq": st.next_seq, "player": 0}
	var r1: Dictionary = ActionLayer.apply_action(st, tm, b1)
	_ok(r1["ok"], "第一个法师 block 成功")
	_eq(st.pending_block.size(), 1, "队列剩一个法师")
	_eq(m1.hp, m1_hp, "m1 回血 1 点")
	# 第二个法师 m2 抵消 1 点
	var b2 := {"type": "block", "actor": m2_id, "args": {"amount": 1}, "seq": st.next_seq, "player": 0}
	var r2: Dictionary = ActionLayer.apply_action(st, tm, b2)
	_ok(r2["ok"], "第二个法师 block 成功")
	_eq(m2.hp, m2_hp, "m2 回血 1 点")
	_ok(st.pending_block.is_empty(), "两个法师都响应后队列清空")


func _test_queen_distribute() -> void:
	_section = "queen_distribute"
	var st := BattleState.new(8)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	var q_id := st.spawn_unit("elf_queen", 0, Vector2i(0, 0))
	var q: UnitInstance = st.units[q_id]
	q.charges = 3
	var t_id := st.spawn_unit("druid", 0, Vector2i(1, 0))
	var t: UnitInstance = st.units[t_id]
	t.charges = 0  # 清空「自然之力」开局 2○
	var tm := TurnManager.new(st)
	st.phase = BattleState.Phase.ACTION
	var action := {"type": "distribute", "actor": q_id, "target": t_id, "args": {"amount": 2},
		"seq": st.next_seq, "player": 0}
	var res: Dictionary = ActionLayer.apply_action(st, tm, action)
	_ok(res["ok"], "女王分配成功")
	_eq(q.charges, 1, "女王剩 1○")
	_eq(t.charges, 2, "德鲁伊得 2○")


# ---------------------------------------------------------------- 荒野形态

func _test_druid_beast() -> void:
	_section = "druid_beast"
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_ELF)
	st.add_player(UnitData.RACE_DRAGON)
	st.spawn_unit("elf_queen", 0, Vector2i(0, 5))
	st.spawn_unit("mechanical_dragon_lord", 1, Vector2i(0, -5))
	var druid_id := st.spawn_unit("druid", 0, Vector2i(1, 1))
	var druid: UnitInstance = st.units[druid_id]
	_eq(druid.charges, 2, "自然之力：开局 2○")
	var r: Dictionary = Skills.use_skill(druid, "druid_beast", st, {})
	_ok(r["ok"], "荒野形态成功")
	_ok(druid.has_status(UnitInstance.STATUS_BEAST), "进入熊形态")
	_eq(Stats.effective_move(druid, st), 3, "熊移速 3")
	_eq(Stats.effective_attack(druid, st), 4, "熊攻击 4")
	_eq(druid.charges, 3, "变身净 +1○（2-1+2=3）")
	var hp := druid.hp
	Rules.deal_damage(st, druid, 2, 1)
	_eq(druid.hp, hp, "○盾抵消 2 伤害")
	_eq(druid.charges, 1, "消耗 2○（3→1）")
	Rules.deal_damage(st, druid, 2, 1)
	_eq(druid.charges, 0, "○耗尽")
	_ok(not druid.has_status(UnitInstance.STATUS_BEAST), "○耗尽解除荒野形态")


# ---------------------------------------------------------------- 贯穿光束（普攻）

## △贯穿光束：普攻改成「选方向」，直线上所有单位（不分敌我）用同一组骰面结算。
func _test_pierce_normal_attack() -> void:
	_section = "pierce_attack"
	var st := _mk_state()
	var ptero: UnitInstance = st.units[st.spawn_unit("wind_pterosaur", 0, Vector2i(0, 0))]
	var e1: int = st.spawn_unit("elf_prince", 1, Vector2i(1, 0))
	var e2: int = st.spawn_unit("elf_prince", 1, Vector2i(2, 0))
	var ally: int = st.spawn_unit("sword_armor_dragon", 0, Vector2i(3, 0))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var r: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0,
		"type": "attack", "actor": ptero.id, "args": {"dir": [1, 0]}})
	_ok(r["ok"], "贯穿普攻成功（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "贯穿普攻消耗 1 AP")
	_ok(ptero.has_attacked, "贯穿普攻打 has_attacked")
	var damaged := 0
	for ev in r["events"]:
		if ev["type"] == "damaged":
			damaged += 1
	_eq(damaged, 2, "直线上的敌方被命中，末尾友军构成阻挡不受伤")
	_ok(st.units.has(e1) and st.units.has(e2) and st.units.has(ally), "三方都还在场")
	var r2: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0,
		"type": "attack", "actor": ptero.id, "args": {"dir": [1, 0]}})
	_eq(r2["error"], "already_attacked", "同回合第二次贯穿攻击被拒")

	var st2 := _mk_state()
	var p2: UnitInstance = st2.units[st2.spawn_unit("wind_pterosaur", 0, Vector2i(0, 0))]
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()
	_eq(_attack(st2, tm2, p2.id, {"dir": [1, 0]})["error"], "invalid_target", "空直线不算合法目标")
	st2.spawn_unit("sword_armor_dragon", 0, Vector2i(1, 0))  # 直线上只有己方单位、无敌方
	_eq(_attack(st2, tm2, p2.id, {"dir": [1, 0]})["error"], "invalid_target", "直线上只有己方单位（无敌方）不算合法目标")
	_eq(_attack(st2, tm2, p2.id, {"dir": [2, 0]})["error"], "bad_args", "非法方向被拒")


# ---------------------------------------------------------------- 火力覆盖

## △火力覆盖：1 AP 连打两次，第二击不额外扣 AP。
func _test_suppressive_fire() -> void:
	_section = "suppressive_fire"
	var st := _mk_state()
	var g: UnitInstance = st.units[st.spawn_unit("gatling_thunder_dragon", 0, Vector2i(0, 0))]
	var t1: int = st.spawn_unit("elf_prince", 1, Vector2i(1, 0))
	var t2: int = st.spawn_unit("elf_prince", 1, Vector2i(0, 2))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var r1: Dictionary = _attack(st, tm, g.id, {}, t1)
	_ok(r1["ok"], "第一击成功")
	_eq(tm.current_action_points(), 2, "第一击消耗 1 AP")
	var r2: Dictionary = _attack(st, tm, g.id, {}, t2)
	_ok(r2["ok"], "火力覆盖：第二击成功（错误：%s）" % r2["error"])
	_eq(tm.current_action_points(), 2, "第二击不额外消耗 AP")
	_eq(g.attacks_this_turn, 2, "本回合已宣告 2 次攻击")
	_eq(_attack(st, tm, g.id, {}, t1)["error"], "already_attacked", "同一 AP 内最多两击")


# ---------------------------------------------------------------- 连续速射

## △连续速射：攻击距离 -1、攻击力 +1，掷骰前把骰数分配给不同目标。
func _test_rapid_fire() -> void:
	_section = "rapid_fire"
	var st := _mk_state()
	var ranger: UnitInstance = st.units[st.spawn_unit("wood_elf_ranger", 0, Vector2i(0, 0))]
	var t1: int = st.spawn_unit("elf_prince", 1, Vector2i(1, 0))
	var t2: int = st.spawn_unit("elf_prince", 1, Vector2i(2, 0))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var split := [{"target": t1, "dice": 2}, {"target": t2, "dice": 1}]
	var r: Dictionary = _attack(st, tm, ranger.id, {"mode": "rapid", "split": split})
	_ok(r["ok"], "速射成功（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "速射消耗 1 AP")
	_ok(ranger.has_attacked, "速射打攻击标记")
	var damaged := 0
	for ev in r["events"]:
		if ev["type"] == "damaged":
			damaged += 1
	_eq(damaged, 2, "两个目标各自结算")

	# 骰数总和不等于 攻击力+1（游侠攻击 2 → 共 3 颗）→ bad_args
	var st2 := _mk_state()
	var r2: UnitInstance = st2.units[st2.spawn_unit("wood_elf_ranger", 0, Vector2i(0, 0))]
	var u1: int = st2.spawn_unit("elf_prince", 1, Vector2i(1, 0))
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()
	_eq(_attack(st2, tm2, r2.id, {"mode": "rapid", "split": [{"target": u1, "dice": 2}]})["error"],
		"bad_args", "骰数总和不符被拒")
	# 速射射程 = 3-1 = 2 格
	var u3: int = st2.spawn_unit("elf_prince", 1, Vector2i(3, 0))
	_eq(_attack(st2, tm2, r2.id, {"mode": "rapid", "split": [{"target": u3, "dice": 3}]})["error"],
		"invalid_target", "3 格目标超出速射射程")
	# 畸形 split：target / dice 为 null / 字典时返回 bad_args，而不是 int() 抛脚本错误
	for bad in [null, {}, []]:
		_eq(_attack(st2, tm2, r2.id, {"mode": "rapid", "split": [{"target": bad, "dice": 3}]})["error"],
			"invalid_target", "split.target 畸形被拒：" + str(bad))
		_eq(_attack(st2, tm2, r2.id, {"mode": "rapid", "split": [{"target": u1, "dice": bad}]})["error"],
			"bad_args", "split.dice 畸形被拒：" + str(bad))
	_ok(st2.next_seq == 1 and not r2.has_attacked, "畸形 split 不改状态、不推进序号")


# ---------------------------------------------------------------- 势不可挡

## △势不可挡：本回合直线移动了 X 格 → 正前方目标攻击 +X；命中可推开一格。
func _test_unstoppable() -> void:
	_section = "unstoppable"
	var st := _mk_state()
	var sword: UnitInstance = st.units[st.spawn_unit("sword_armor_dragon", 0, Vector2i(0, 0))]
	var front_id: int = st.spawn_unit("elf_prince", 1, Vector2i(0, -3))
	var side_id: int = st.spawn_unit("elf_prince", 1, Vector2i(1, -1))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	_ok(ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0,
		"type": "move", "actor": sword.id, "to": [0, -2]})["ok"], "直线移动 2 格")
	_eq(sword.straight_move_dist, 2, "记录直线移动距离")
	_eq(Rules.unstoppable_bonus(sword, st.units[front_id]), 2, "正前方目标 +2 攻击")
	_eq(Rules.unstoppable_bonus(sword, st.units[side_id]), 0, "不在正前方不加成")

	# 命中后推目标：找一组能命中的骰子
	var pushed := false
	for seed_value in range(1, 120):
		var st2 := _mk_state()
		st2.rng.seed = seed_value
		var sw: UnitInstance = st2.units[st2.spawn_unit("sword_armor_dragon", 0, Vector2i(0, 0))]
		var target: int = st2.spawn_unit("elf_prince", 1, Vector2i(0, -3))
		var tm2 := TurnManager.new(st2)
		tm2.begin_turn()
		ActionLayer.apply_action(st2, tm2, {"seq": st2.next_seq, "player": 0,
			"type": "move", "actor": sw.id, "to": [0, -2]})
		var r: Dictionary = _attack(st2, tm2, sw.id, {"push_dir": [0, -1]}, target)
		if not r["ok"]:
			continue
		var hits := 0
		for ev in r["events"]:
			if ev["type"] == "dice":
				hits = ev["hits"]
		if hits <= 0:
			continue
		_eq(st2.units[target].position, Vector2i(0, -4), "命中后推开一格")
		pushed = true
		break
	_ok(pushed, "找到命中种子验证击退")


# ---------------------------------------------------------------- 狂暴嗜血

## △狂暴嗜血：多只狼灵攻击同一目标时，每有一只已攻击的狼 +1 攻击。
func _test_bloodlust() -> void:
	_section = "bloodlust"
	var st := _mk_state()
	var w1: UnitInstance = st.units[st.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))]
	var w2: UnitInstance = st.units[st.spawn_unit("wolf_spirit", 0, Vector2i(0, 1))]
	var target: UnitInstance = st.units[st.spawn_unit("elf_prince", 1, Vector2i(1, 0))]
	_eq(Rules.bloodlust_bonus(w2, target, st), 0, "第一只狼没有加成")
	Rules.mark_attacked(w1, target)
	_eq(Rules.bloodlust_bonus(w2, target, st), 1, "第二只狼 +1 攻击")
	var r: Dictionary = Rules.resolve_attack(w2, target, st)
	_eq(r["dice"].size(), 2, "加攻后掷 2 颗骰（攻击 1 + 1）")


# ---------------------------------------------------------------- 共享行动点

## △群狼共舞 / 联合作战：同组单位同一动作只花 1 AP（同位移移动 / 同目标攻击）。
func _test_shared_ap() -> void:
	_section = "shared_ap"
	var st := _mk_state()
	var w1: UnitInstance = st.units[st.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))]
	var w2: UnitInstance = st.units[st.spawn_unit("wolf_spirit", 0, Vector2i(0, 1))]
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var r: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0,
		"type": "move", "actor": w1.id, "to": [1, 0], "args": {"group": [w2.id]}})
	_ok(r["ok"], "两只狼同时移动（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "同组同时移动只消耗 1 AP")
	_eq(w1.position, Vector2i(1, 0), "本体位移")
	_eq(w2.position, Vector2i(1, 1), "同伴同位移")
	_ok(w1.has_moved and w2.has_moved, "两者都打移动标记")

	var target: int = st.spawn_unit("elf_prince", 1, Vector2i(2, 0))
	var ra: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0,
		"type": "attack", "actor": w1.id, "target": target, "args": {"group": [w2.id]}})
	_ok(ra["ok"], "两只狼同时攻击（错误：%s）" % ra["error"])
	_eq(tm.current_action_points(), 1, "同组同时攻击只消耗 1 AP")
	_ok(w1.has_attacked and w2.has_attacked, "两者都打攻击标记")

	# 不同组不能拼队
	var st2 := _mk_state()
	var w: UnitInstance = st2.units[st2.spawn_unit("wolf_spirit", 0, Vector2i(0, 0))]
	var sw: UnitInstance = st2.units[st2.spawn_unit("sword_armor_dragon", 0, Vector2i(0, 1))]
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()
	_eq(ActionLayer.apply_action(st2, tm2, {"seq": st2.next_seq, "player": 0, "type": "move",
		"actor": w.id, "to": [1, 0], "args": {"group": [sw.id]}})["error"],
		"invalid_group", "跨组拼队被拒")


## △联合作战：多只自爆迅龙用 1 AP 同时自爆。
func _test_raptor_squad() -> void:
	_section = "raptor_squad"
	var st := _mk_state()
	var r1: UnitInstance = st.units[st.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 0))]
	var r2: UnitInstance = st.units[st.spawn_unit("self_destruct_raptor", 0, Vector2i(0, 1))]
	var enemy: int = st.spawn_unit("elf_prince", 1, Vector2i(1, 0))
	var hp0: int = st.units[enemy].hp
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var r: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0,
		"type": "skill", "actor": r1.id, "skill": "raptor_explode", "args": {"group": [r2.id]}})
	_ok(r["ok"], "两龙同时自爆（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "同组同时发动技能只消耗 1 AP")
	_ok(not st.units.has(r1.id) and not st.units.has(r2.id), "两只迅龙都离场")
	_eq(st.units[enemy].hp, hp0 - 2, "两次引燃各造成 1 点伤害")


# ---------------------------------------------------------------- 幻象分身

## ★幻象分身：2○ 造一个 ❤1 的幻象（场上最多 1 个），与本共享行动点，本体亡则消散。
func _test_prince_mirror() -> void:
	_section = "prince_mirror"
	var st := _mk_state()
	var prince: UnitInstance = st.units[st.spawn_unit("elf_prince", 0, Vector2i(0, 0))]
	prince.charges = 2
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var r: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0,
		"type": "skill", "actor": prince.id, "skill": "prince_mirror"})
	_ok(r["ok"], "幻象分身成功（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "分身消耗 1 AP")
	_eq(prince.charges, 0, "分身消耗 2○")
	var ill: UnitInstance = null
	for u in st.units.values():
		if u.is_illusion:
			ill = u
	_ok(ill != null, "幻象已生成")
	if ill != null:
		_eq(ill.hp, 1, "幻象 ❤1")
		_eq(ill.base_attack(), prince.base_attack(), "幻象攻击力与本体相同")
		_eq(ill.base_move(), prince.base_move(), "幻象移速与本体相同")
	# 场上最多 1 个
	var prince2: UnitInstance = st.units[st.spawn_unit("elf_prince", 0, Vector2i(3, 0))]
	prince2.charges = 2
	_ok(not Skills.use_skill(prince2, "prince_mirror", st, {})["ok"], "场上最多 1 个幻象")
	# 本体阵亡 → 幻象消散
	Rules.on_unit_death(st, prince.id, 1)
	_ok(not st.units.has(ill.id), "本体阵亡后幻象消散")

	# 本体与幻象共享行动点
	var st2 := _mk_state()
	var p2: UnitInstance = st2.units[st2.spawn_unit("elf_prince", 0, Vector2i(0, 0))]
	p2.charges = 2
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()
	_ok(Skills.use_skill(p2, "prince_mirror", st2, {})["ok"], "第二个幻象生成")
	var ill2: UnitInstance = null
	for u in st2.units.values():
		if u.is_illusion:
			ill2 = u
	var tgt: int = st2.spawn_unit("elf_prince", 1, Vector2i(1, -1))
	tm2.state = st2
	var ra: Dictionary = ActionLayer.apply_action(st2, tm2, {"seq": st2.next_seq, "player": 0,
		"type": "attack", "actor": p2.id, "target": tgt, "args": {"group": [ill2.id]}})
	_ok(ra["ok"], "本体与幻象同时攻击（错误：%s）" % ra["error"])
	_eq(tm2.current_action_points(), 2, "同组同时攻击只消耗 1 AP")


# ---------------------------------------------------------------- 引导激光

## ★引导激光：锁定视线 3 格内目标，所有能攻击它的己方单位 1 AP 同时开火。
func _test_lord_laser() -> void:
	_section = "lord_laser"
	var st := _mk_bare()
	var lord: UnitInstance = st.units[st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 0))]
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var enemy: int = st.spawn_unit("elf_prince", 1, Vector2i(1, 0))
	var sword: int = st.spawn_unit("sword_armor_dragon", 0, Vector2i(2, 0))
	var tm := TurnManager.new(st)
	tm.begin_turn()
	var r: Dictionary = ActionLayer.apply_action(st, tm, {"seq": st.next_seq, "player": 0,
		"type": "skill", "actor": lord.id, "skill": "lord_laser", "args": {"target": enemy}})
	_ok(r["ok"], "引导激光成功（错误：%s）" % r["error"])
	_eq(tm.current_action_points(), 2, "引导激光消耗 1 AP")
	_ok(lord.has_used_skill, "本回合技能名额已用")
	_ok(lord.has_attacked and st.units[sword].has_attacked, "参战单位都消耗了攻击行动")

	# 没有能攻击目标的己方单位 → 失败、不计费
	var st2 := _mk_bare()
	var lord2: UnitInstance = st2.units[st2.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 0))]
	st2.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var far: int = st2.spawn_unit("elf_prince", 1, Vector2i(3, 0))
	var tm2 := TurnManager.new(st2)
	tm2.begin_turn()
	var r2: Dictionary = ActionLayer.apply_action(st2, tm2, {"seq": st2.next_seq, "player": 0,
		"type": "skill", "actor": lord2.id, "skill": "lord_laser", "args": {"target": far}})
	_eq(r2["error"], "skill_failed", "没有参战单位时失败")
	_eq(tm2.current_action_points(), 3, "失败不扣 AP")
	_ok(not lord2.has_used_skill, "失败不占技能名额")


# ---------------------------------------------------------------- 不屈龙魂

## △不屈龙魂：❤<3 进入不屈（每回合最多受 1 点伤害）并 +2○；
## 己方阵亡的生命单位的 △/★ 永久吸收。
func _test_unyielding() -> void:
	_section = "unyielding"
	var st := _mk_bare()
	var lord: UnitInstance = st.units[st.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 0))]
	st.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	_eq(lord.hp, 5, "龙王 ❤5")
	Rules.deal_damage(st, lord, 2, 1)
	_eq(lord.hp, 3, "❤3 尚未进入不屈")
	_ok(not lord.has_status(UnitInstance.STATUS_UNYIELDING), "❤3 没有不屈状态")
	Rules.deal_damage(st, lord, 1, 1)
	_eq(lord.hp, 2, "❤2 已进入不屈区间")
	_ok(lord.has_status(UnitInstance.STATUS_UNYIELDING), "❤<3 进入不屈")
	_eq(lord.charges, 2, "进入不屈立刻 +2○")
	Rules.deal_damage(st, lord, 5, 1)
	_eq(lord.hp, 1, "本回合最多再受 1 点伤害")
	Rules.deal_damage(st, lord, 5, 1)
	_eq(lord.hp, 1, "同回合后续伤害被完全吸收")
	st.reset_action_flags(0)
	lord.hp = 3
	Rules.deal_damage(st, lord, 5, 1)
	_eq(lord.hp, 2, "新回合恢复 1 点上限")

	# 吸收阵亡生命单位的 △/★：仅在「进入不屈（hp<3）」后生效
	var st2 := _mk_bare()
	var lord2: UnitInstance = st2.units[st2.spawn_unit("mechanical_dragon_lord", 0, Vector2i(0, 0))]
	st2.spawn_unit("elf_queen", 1, Vector2i(0, -5))
	var sword: int = st2.spawn_unit("sword_armor_dragon", 0, Vector2i(1, 0))
	var portal: int = st2.spawn_unit("space_portal", 0, Vector2i(2, 0))
	# hp=5 未进不屈：阵亡单位不被吸收，但记录待补吸收
	Rules.on_unit_death(st2, sword, 1)
	_ok(not lord2.absorbed_units.has("sword_armor_dragon"), "未进不屈（hp=5）不吸收阵亡单位")
	_ok(st2.fallen_units.size() == 1, "阵亡单位已记录待补吸收")
	# 进入不屈（hp<3）：补吸收之前阵亡的生命单位
	Rules.deal_damage(st2, lord2, 3, 1)
	_ok(lord2.has_status(UnitInstance.STATUS_UNYIELDING), "进入不屈")
	_ok(lord2.absorbed_units.has("sword_armor_dragon"), "进入不屈后补吸收之前阵亡的生命单位")
	_ok(Skills.instance_skills(lord2).has("sword_guard"), "获得其 ★技能")
	_ok(lord2.has_trait(UnitData.TRAIT_UNSTOPPABLE), "获得其 △特性")
	# 建筑不吸收（进不屈后阵亡的建筑也不吸收）
	Rules.on_unit_death(st2, portal, 1)
	_ok(not lord2.absorbed_units.has("space_portal"), "建筑不吸收")


func _mk_bare() -> BattleState:
	var st := BattleState.new(7)
	st.add_player(UnitData.RACE_DRAGON)
	st.add_player(UnitData.RACE_ELF)
	return st


func _attack(st: BattleState, tm: TurnManager, actor_id: int, args: Dictionary, target_id: int = -1) -> Dictionary:
	var a := {"seq": st.next_seq, "player": st.current_player, "type": "attack", "actor": actor_id}
	if target_id >= 0:
		a["target"] = target_id
	if not args.is_empty():
		a["args"] = args
	return ActionLayer.apply_action(st, tm, a)


# ---------------------------------------------------------------- 汇总

func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("R3 第一批全部通过：%d 项断言" % _pass)
	else:
		print("R3 失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
