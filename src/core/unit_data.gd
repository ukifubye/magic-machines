extends RefCounted
class_name UnitData
## 单位静态数据表 —— 两个种族共 22 张卡。
##
## 数据来源：桌面《机械魔法战棋》的 卡牌.pptx 与卡面导出图。
## 数值读取顺序已按卡面图标核实：❤生命 / 👟移速 / ⚔攻击。
## （pptx 里文本末尾的数字串顺序相反，是「攻击/移速/生命」，不要照抄。）
##
## 约定：
##   - color 用 DieColor，与命中骰六面一一对应（白/黑/红/黄/蓝/绿）
##   - 白色不是任何单位的颜色，只是骰面结果（给充能）
##   - 建筑 = 初始移速 0；载具 = 可搭载他人整体移动；生命单位 = 非建筑非载具
##   - is_summon 的单位由技能产出，不占初始部署名额

## 骰面 / 单位颜色的统一取值。数值即骰面值（0..5）。
enum DieColor { WHITE, BLACK, RED, YELLOW, BLUE, GREEN }

const RACE_DRAGON := "dragon"
const RACE_ELF := "elf"
const RACE_DWARF := "dwarf"
const RACE_ZERG := "zerg"
const RACE_ORC := "orc"

const MOVE_GROUND := "ground"
const MOVE_FLYING := "flying"

const ATTACK_MELEE := "melee"
const ATTACK_RANGED := "ranged"

## 远程攻击最大射程（格）
const RANGED_MAX_RANGE := 3

# ---------------------------------------------------------------- △特性（trait）
#
# 被动效果一律按 trait 判定，不再按 unit_id 硬编码。
# 原因：「不屈龙魂」要让机械龙王动态「获得」己方阵亡生命单位的 △，
# 只有把 trait 做成可叠加到实例上的数据，吸收才有意义
# （engine-gaps.md §三 第 2 条就是这条硬编码留下的坑）。

const TRAIT_IGNITE := "ignite"              # 引燃（自爆迅龙）
const TRAIT_NATURAL_FORCE := "natural_force"  # 自然之力（德鲁伊开局 2○）
const TRAIT_HASTE_AURA := "haste_aura"        # 加速领域（空间传送门）
const TRAIT_PRECISE_SHOT := "precise_shot"    # 精准抛射（游侠无视视线）
const TRAIT_STORE := "store"                  # 蓄能（热能工厂）
const TRAIT_ORB := "orb"                      # 魔力法球（法师）
const TRAIT_QUEEN_RAGE := "queen_rage"        # 女王之怒
const TRAIT_BATTLE_LUST := "battle_lust"      # 战意汹涌
const TRAIT_GUARD_AURA := "guard_aura"        # 守护光环
const TRAIT_PIERCE_LASER := "pierce_laser"    # 贯穿光束（翼龙普攻走直线）
const TRAIT_UNSTOPPABLE := "unstoppable"      # 势不可挡（剑甲龙）
const TRAIT_SUPPRESSIVE := "suppressive"      # 火力覆盖（机炮雷龙 1AP 两攻）
const TRAIT_RAPID_FIRE := "rapid_fire"        # 连续速射（游侠）
const TRAIT_BLOODLUST := "bloodlust"          # 狂暴嗜血（狼灵）
const TRAIT_PACK_FLOW := "pack_flow"          # 群狼共舞：获得的○汇集到德鲁伊
const TRAIT_UNYIELDING := "unyielding"        # 不屈龙魂（机械龙王）

## unit_id -> 该单位的△特性列表
const TRAITS := {
	"mechanical_dragon_lord": [TRAIT_UNYIELDING],
	"self_destruct_raptor": [TRAIT_IGNITE],
	"space_portal": [TRAIT_HASTE_AURA],
	"druid": [TRAIT_NATURAL_FORCE],
	"wood_elf_ranger": [TRAIT_PRECISE_SHOT, TRAIT_RAPID_FIRE],
	"heat_factory": [TRAIT_STORE],
	"high_elf_mage": [TRAIT_ORB],
	"elf_queen": [TRAIT_QUEEN_RAGE],
	"elf_prince": [TRAIT_BATTLE_LUST],
	"dark_elf_paladin": [TRAIT_GUARD_AURA],
	"wind_pterosaur": [TRAIT_PIERCE_LASER],
	"sword_armor_dragon": [TRAIT_UNSTOPPABLE],
	"gatling_thunder_dragon": [TRAIT_SUPPRESSIVE],
	"wolf_spirit": [TRAIT_BLOODLUST, TRAIT_PACK_FLOW],
}

## 共享行动点的分组（同组单位同一动作只花 1 AP）
const SHARE_AP := {
	"self_destruct_raptor": "raptor",   # 联合作战
	"wolf_spirit": "wolf",              # 群狼共舞
	"elf_prince": "prince",             # 幻象分身与本体共享
}

## 各共享组「哪些动作类型能共享行动点」（按卡面原文，kind = move / attack / skill）。
## 联合作战写明「移动、攻击或发动技能」；群狼共舞、幻象分身只写「移动或攻击」。
const SHARE_KINDS := {
	"raptor": ["move", "attack", "skill"],
	"wolf": ["move", "attack"],
	"prince": ["move", "attack"],
}

const UNITS := {
	# ---------------------------------------------------------- 机械龙族
	"mechanical_dragon_lord": {
		"name": "机械龙王", "race": RACE_DRAGON, "color": DieColor.BLACK,
		"hp": 5, "move": 2, "attack": 4,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": true, "is_summon": false,
	},
	"wind_pterosaur": {
		"name": "风神翼龙", "race": RACE_DRAGON, "color": DieColor.RED,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_FLYING, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"sword_armor_dragon": {
		"name": "剑甲龙", "race": RACE_DRAGON, "color": DieColor.GREEN,
		"hp": 4, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"space_portal": {
		"name": "空间传送门", "race": RACE_DRAGON, "color": DieColor.BLUE,
		"hp": 6, "move": 0, "attack": 0,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"heat_factory": {
		"name": "热能工厂", "race": RACE_DRAGON, "color": DieColor.YELLOW,
		"hp": 6, "move": 0, "attack": 0,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"self_destruct_raptor": {
		"name": "自爆迅龙", "race": RACE_DRAGON, "color": DieColor.YELLOW,
		"hp": 2, "move": 2, "attack": 1,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": true,
	},
	"vibranium_t_rex": {
		"name": "振金霸王龙", "race": RACE_DRAGON, "color": DieColor.YELLOW,
		"hp": 4, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"gatling_thunder_dragon": {
		"name": "机炮雷龙", "race": RACE_DRAGON, "color": DieColor.BLUE,
		"hp": 4, "move": 1, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"fearless_brute_dragon": {
		"name": "无畏蛮龙", "race": RACE_DRAGON, "color": DieColor.RED,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_FLYING, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"chrono_dragon": {
		"name": "超时空机龙", "race": RACE_DRAGON, "color": DieColor.GREEN,
		"hp": 4, "move": 2, "attack": 3,
		"move_type": MOVE_FLYING, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"scavenger_wyrm": {
		"name": "拾荒小龙", "race": RACE_DRAGON, "color": DieColor.YELLOW,
		"hp": 3, "move": 2, "attack": 1,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},

	# ---------------------------------------------------------- 精灵
	"elf_queen": {
		"name": "精灵女王", "race": RACE_ELF, "color": DieColor.BLACK,
		"hp": 4, "move": 1, "attack": 3,
		"move_type": MOVE_FLYING, "attack_type": ATTACK_RANGED,
		"is_boss": true, "is_summon": false,
	},
	"wood_elf_ranger": {
		"name": "木精灵游侠", "race": RACE_ELF, "color": DieColor.GREEN,
		"hp": 3, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"high_elf_mage": {
		"name": "高等精灵法师", "race": RACE_ELF, "color": DieColor.BLUE,
		"hp": 3, "move": 1, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"golden_treant": {
		"name": "黄金树人", "race": RACE_ELF, "color": DieColor.YELLOW,
		"hp": 5, "move": 1, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"elf_prince": {
		"name": "精灵王子", "race": RACE_ELF, "color": DieColor.RED,
		"hp": 4, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"druid": {
		"name": "德鲁伊", "race": RACE_ELF, "color": DieColor.GREEN,
		"hp": 3, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false, "start_charges": 2,
	},
	"dark_elf_paladin": {
		"name": "暗精灵圣武士", "race": RACE_ELF, "color": DieColor.YELLOW,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"wolf_spirit": {
		"name": "狼灵召唤兽", "race": RACE_ELF, "color": DieColor.YELLOW,
		"hp": 2, "move": 2, "attack": 1,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": true,
	},
	"elf_bard": {
		"name": "精灵吟游诗人", "race": RACE_ELF, "color": DieColor.YELLOW,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"necromancer": {
		"name": "死灵法师", "race": RACE_ELF, "color": DieColor.BLUE,
		"hp": 3, "move": 1, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"xenohunter": {
		"name": "异族追猎者", "race": RACE_ELF, "color": DieColor.RED,
		"hp": 4, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},

	# ---------------------------------------------------------- 矮人族（dlc=dwarf）
	"dwarf_king": {
		"name": "矮人国王", "race": RACE_DWARF, "color": DieColor.BLACK,
		"hp": 4, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": true, "is_summon": false,
	},
	"dwarf_monk": {
		"name": "矮人武僧", "race": RACE_DWARF, "color": DieColor.BLUE,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"flame_mage": {
		"name": "火焰术士", "race": RACE_DWARF, "color": DieColor.RED,
		"hp": 3, "move": 1, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"dwarf_musketeer": {
		"name": "矮人火枪手", "race": RACE_DWARF, "color": DieColor.YELLOW,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"dwarf_tank": {
		"name": "矮人坦克", "race": RACE_DWARF, "color": DieColor.GREEN,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"dwarf_berserker": {
		"name": "矮人狂战士", "race": RACE_DWARF, "color": DieColor.RED,
		"hp": 4, "move": 3, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"dwarf_artisan": {
		"name": "矮人工匠", "race": RACE_DWARF, "color": DieColor.YELLOW,
		"hp": 3, "move": 2, "attack": 1,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"ornithopter": {
		"name": "大型扑翼机", "race": RACE_DWARF, "color": DieColor.BLUE,
		"hp": 3, "move": 3, "attack": 0,
		"move_type": MOVE_FLYING, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": true,
	},
	"dwarf_mech": {
		"name": "矮人战斗机甲", "race": RACE_DWARF, "color": DieColor.GREEN,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"dwarf_medic": {
		"name": "矮人医生", "race": RACE_DWARF, "color": DieColor.BLUE,
		"hp": 3, "move": 2, "attack": 1,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"dwarf_scholar": {
		"name": "矮人学者", "race": RACE_DWARF, "color": DieColor.RED,
		"hp": 3, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},

	# ---------------------------------------------------------- 虫族（dlc=zerg）
	"zerg_queen": {
		"name": "虫族女王", "race": RACE_ZERG, "color": DieColor.BLACK,
		"hp": 4, "move": 2, "attack": 4,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": true, "is_summon": false,
	},
	"giant_tarantula": {
		"name": "巨型狼蛛", "race": RACE_ZERG, "color": DieColor.GREEN,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"slime": {
		"name": "史莱姆", "race": RACE_ZERG, "color": DieColor.BLUE,
		"hp": 4, "move": 4, "attack": 4,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"soldier_ant": {
		"name": "兵王蚁", "race": RACE_ZERG, "color": DieColor.RED,
		"hp": 4, "move": 3, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"venom_spitter": {
		"name": "毒液怪", "race": RACE_ZERG, "color": DieColor.GREEN,
		"hp": 3, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"brood_nest": {
		"name": "诞育之巢", "race": RACE_ZERG, "color": DieColor.YELLOW,
		"hp": 6, "move": 0, "attack": 0,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"mud_fly": {
		"name": "泥浆蝇", "race": RACE_ZERG, "color": DieColor.YELLOW,
		"hp": 3, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"mutant_beast": {
		"name": "异变兽", "race": RACE_ZERG, "color": DieColor.RED,
		"hp": 1, "move": 2, "attack": 1,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": true,
	},
	"shield_beetle": {
		"name": "盾甲虫", "race": RACE_ZERG, "color": DieColor.BLUE,
		"hp": 5, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"red_dragonfly": {
		"name": "红蜻蜓", "race": RACE_ZERG, "color": DieColor.RED,
		"hp": 4, "move": 2, "attack": 2,
		"move_type": MOVE_FLYING, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"berserk_ant": {
		"name": "狂暴兵蚁", "race": RACE_ZERG, "color": DieColor.RED,
		"hp": 4, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},

	# ---------------------------------------------------------- 兽人族（dlc=orc）
	"orc_chieftain": {
		"name": "兽人族长", "race": RACE_ORC, "color": DieColor.BLACK,
		"hp": 5, "move": 2, "attack": 5,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": true, "is_summon": false,
	},
	"griffin": {
		"name": "狮鹫", "race": RACE_ORC, "color": DieColor.YELLOW,
		"hp": 6, "move": 3, "attack": 4,
		"move_type": MOVE_FLYING, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": true,
	},
	"orc_war_wagon": {
		"name": "兽人战车", "race": RACE_ORC, "color": DieColor.BLUE,
		"hp": 4, "move": 3, "attack": 0,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"orc_weaver": {
		"name": "兽人织法者", "race": RACE_ORC, "color": DieColor.BLUE,
		"hp": 5, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"orc_beastmaster": {
		"name": "兽人驯兽师", "race": RACE_ORC, "color": DieColor.GREEN,
		"hp": 5, "move": 2, "attack": 2,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"orc_commander": {
		"name": "兽人指挥官", "race": RACE_ORC, "color": DieColor.RED,
		"hp": 4, "move": 2, "attack": 4,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"orc_warrior": {
		"name": "兽人战士", "race": RACE_ORC, "color": DieColor.RED,
		"hp": 4, "move": 2, "attack": 4,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"orc_arbalest": {
		"name": "兽人重弩手", "race": RACE_ORC, "color": DieColor.YELLOW,
		"hp": 5, "move": 2, "attack": 4,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_RANGED,
		"is_boss": false, "is_summon": false,
	},
	"orc_spellblade": {
		"name": "兽人魔剑士", "race": RACE_ORC, "color": DieColor.GREEN,
		"hp": 4, "move": 2, "attack": 4,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"orc_warlock": {
		"name": "兽人契术师", "race": RACE_ORC, "color": DieColor.YELLOW,
		"hp": 5, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
	"orc_war_priest": {
		"name": "兽人战争牧师", "race": RACE_ORC, "color": DieColor.BLUE,
		"hp": 5, "move": 2, "attack": 3,
		"move_type": MOVE_GROUND, "attack_type": ATTACK_MELEE,
		"is_boss": false, "is_summon": false,
	},
}


static func get_unit(id: String) -> Dictionary:
	return UNITS.get(id, {})


static func all_ids() -> Array:
	return UNITS.keys()


static func units_for_race(race: String) -> Array:
	var out: Array = []
	for id in UNITS:
		if UNITS[id]["race"] == race:
			out.append(id)
	return out


static func bosses() -> Array:
	var out: Array = []
	for id in UNITS:
		if UNITS[id]["is_boss"]:
			out.append(id)
	return out


## 扩展包单位：卡池里有数据（卡面已提取），但**当前阶段不参与对局**。
## 移出范围后每族可部署单位正好 6 个，「9 选 6」退化为固定阵容。
## 扩展单位 → 归属 dlc 的映射（空串 = 基础免费内容）。
## 由设计者确认（2026-12-09）：现阶段这 6 个单位暂不启用（基础版每族 6 个可部署单位已排满标准局）。
## 将来细分：龙族扩展 / 精灵扩展 / dwarf / zerg / orc 各自成 dlc。
const DLC_UNITS := {
	# —— 扩展包附加单位（dlc=expansion，龙/精灵/矮人/虫族各 3 个）——
	"fearless_brute_dragon": "expansion",   # 无畏蛮龙
	"chrono_dragon": "expansion",           # 超时空机龙
	"scavenger_wyrm": "expansion",          # 拾荒小龙
	"elf_bard": "expansion",                # 精灵吟游诗人
	"necromancer": "expansion",             # 死灵法师
	"xenohunter": "expansion",              # 异族追猎者
	"dwarf_mech": "expansion",              # 矮人战斗机甲
	"dwarf_medic": "expansion",             # 矮人医生
	"dwarf_scholar": "expansion",           # 矮人学者
	"shield_beetle": "expansion",           # 盾甲虫
	"red_dragonfly": "expansion",           # 红蜻蜓
	"berserk_ant": "expansion",             # 狂暴兵蚁
	# —— dlc 种族基础单位（dlc=各自种族 id）——
	"dwarf_king": "dwarf",
	"dwarf_monk": "dwarf",
	"flame_mage": "dwarf",
	"dwarf_musketeer": "dwarf",
	"dwarf_tank": "dwarf",
	"dwarf_berserker": "dwarf",
	"dwarf_artisan": "dwarf",
	"ornithopter": "dwarf",
	"zerg_queen": "zerg",
	"giant_tarantula": "zerg",
	"slime": "zerg",
	"soldier_ant": "zerg",
	"venom_spitter": "zerg",
	"brood_nest": "zerg",
	"mud_fly": "zerg",
	"mutant_beast": "zerg",
	"orc_chieftain": "orc",
	"griffin": "orc",
	"orc_war_wagon": "orc",
	"orc_weaver": "orc",
	"orc_beastmaster": "orc",
	"orc_commander": "orc",
	"orc_warrior": "orc",
	"orc_arbalest": "orc",
	"orc_spellblade": "orc",
	"orc_warlock": "orc",
	"orc_war_priest": "orc",
}


## 单位归属的 dlc id（空串 = 基础免费）。
static func dlc_of(id: String) -> String:
	return str(DLC_UNITS.get(id, ""))


static func is_expansion(id: String) -> bool:
	return dlc_of(id) != ""


## 可部署单位：非主将、非召唤物、且不是「扩展包附加」单位（dlc=expansion）。
## 基础种族（dragon/elf）与 dlc 种族（dwarf/zerg/orc）的基础单位各 6 个，正好凑满标准局。
static func deployable(race: String) -> Array:
	var out: Array = []
	for id in UNITS:
		var u: Dictionary = UNITS[id]
		if u["race"] != race or u["is_boss"] or u["is_summon"]:
			continue
		if dlc_of(id) == "expansion":
			continue
		out.append(id)
	return out


## 建筑单位：初始移速为 0。
static func is_building(id: String) -> bool:
	var u: Dictionary = get_unit(id)
	return not u.is_empty() and u["move"] == 0


## 载具单位：可搭载其他单位并视为整体移动。目前卡池中尚无此类单位。
static func is_vehicle(_id: String) -> bool:
	return false


## 生命单位 = 非建筑、非载具。
static func is_living(id: String) -> bool:
	return not is_building(id) and not is_vehicle(id)


static func traits_of(unit_id: String) -> Array:
	return TRAITS.get(unit_id, [])


static func has_trait(unit_id: String, trait_id: String) -> bool:
	return traits_of(unit_id).has(trait_id)


## 该共享组是否允许这一类动作共享行动点。
static func share_allows(group: String, kind: String) -> bool:
	return (SHARE_KINDS.get(group, []) as Array).has(kind)


## 共享行动点分组；空串 = 独享。
static func share_group(unit_id: String) -> String:
	return SHARE_AP.get(unit_id, "")
