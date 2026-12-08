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
	_test_druid_beast()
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
	_eq(Skills.skills_of("mechanical_dragon_lord").size(), 1, "机械龙王有 1 个技能（巨龙咆哮）")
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
	_eq(res["results"].size(), 2, "贯穿命中 2 个单位（不分敌我、无视视线）")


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
	_eq(pal.charges, 1, "圣武士触发光环 +1○")
	Rules.deal_damage(st, ally, 1, 1)
	_eq(ally.hp, ally_hp - 1, "第二次受伤不减")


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
	mage.charges = 2
	var r: Dictionary = Skills.use_skill(mage, "mage_surge", st, {"amount": 2})
	_ok(r["ok"], "魔力激荡成功")
	_eq(mage.charges, 0, "消耗 2○")
	_eq(mage.surge, 2, "surge = 2")
	var enemy_id := st.spawn_unit("scavenger_wyrm", 1, Vector2i(2, 1))
	var enemy: UnitInstance = st.units[enemy_id]
	# surge 只在真的命中时生效并消耗；空骰时保留到下几次攻击
	var proven := false
	for i in 80:
		enemy.hp = enemy.max_hp()
		mage.surge = 2
		var res: Dictionary = Rules.resolve_attack(mage, enemy, st)
		if res["hits"] > 0:
			_eq(mage.surge, 0, "命中时 surge 已消耗")
			_eq(enemy.hp, enemy.max_hp() - res["hits"], "伤害含 surge")
			proven = true
			break
		_eq(mage.surge, 2, "未命中时 surge 保留")
	_ok(proven, "该用例应至少命中一次")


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
