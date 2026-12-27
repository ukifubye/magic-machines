extends RefCounted
class_name CardText
## 卡面英文文案（EN 模式由 CardView 覆盖写在中文卡面上）。
##
## 每单位按卡面自上而下的顺序：[标记, 技能/特性中文名（作键查 I18n 取英文名）, 英文正文]。
## 原文见 docs/card-text.md（卡牌原文）；英文措辞对齐 TraitText / SkillText 的现有译文。
## 标记：△ = 被动特性（卡面蓝色）/ ★ = 主动技能（卡面红色）。

const MARK_PASSIVE := "△"
const MARK_ACTIVE := "★"

const EN := {
	"mechanical_dragon_lord": [
		[MARK_PASSIVE, "不屈龙魂", "When HP < 3, enter the Unyielding state (max 1 damage per turn); immediately gain 2 ○ and absorb the dragon souls of all your fallen living units, gaining their △traits and ★skills."],
		[MARK_ACTIVE, "引导激光", "Lock onto an enemy within 3 tiles in line of sight. This turn, all your units that can attack it spend just 1 AP to attack it together, each attack resolved separately."],
		[MARK_ACTIVE, "巨龙咆哮", "Spend 2 ○ to stagger enemies in a cone within 2 tiles for 1 turn (they cannot act)."],
	],
	"wind_pterosaur": [
		[MARK_PASSIVE, "贯穿光束", "Each attack pierces all enemy units in range along a chosen straight line (roll the hit die once; resolve damage separately for each target hit)."],
		[MARK_ACTIVE, "双管齐下", "Spend 1 ○ to attack in two straight directions at once, rolling the hit die separately for each attack."],
	],
	"sword_armor_dragon": [
		[MARK_PASSIVE, "势不可挡", "If you moved X tiles in a straight line this turn, attacking the enemy directly ahead in your move direction gets +X attack. On hit, you may push the target 1 tile away in any direction."],
		[MARK_ACTIVE, "玄武力场", "Spend 1 ○ to raise a force field: all allied units within 1 tile take 1 less damage each time until your next turn starts."],
	],
	"space_portal": [
		[MARK_PASSIVE, "加速领域", "All your living units within 2 tiles get +1 move."],
		[MARK_ACTIVE, "空间跃迁", "Swap places with any allied unit on the field; that unit gains 1 ○."],
		[MARK_ACTIVE, "能量链接", "Within 3 tiles, take any number of ○ from one allied unit and place them on another allied unit."],
	],
	"heat_factory": [
		[MARK_PASSIVE, "蓄能", "If the Heat Factory took no damage during other players' turns, gain 1 ○ (once per round)."],
		[MARK_ACTIVE, "生产", "Spend X charge markers to produce X Self-Destruct Raptors in adjacent empty tiles (max 3 on the field)."],
	],
	"self_destruct_raptor": [
		[MARK_PASSIVE, "联合作战", "All Self-Destruct Raptors on the field share AP: spending 1 AP lets them move, attack or use a skill at once."],
		[MARK_PASSIVE, "引燃", "When the Self-Destruct Raptor is destroyed, deal 1 damage to all adjacent units."],
		[MARK_ACTIVE, "自爆", "Detonate yourself and be destroyed."],
	],
	"vibranium_t_rex": [
		[MARK_ACTIVE, "撕咬", "Spend 1 ○ to attack an adjacent enemy unit; if it hits, the target starts bleeding."],
		[MARK_ACTIVE, "践踏", "Spend 1 ○ to move in a chosen straight direction, passing through other units; each unit passed through takes 1 damage."],
	],
	"gatling_thunder_dragon": [
		[MARK_PASSIVE, "火力覆盖", "The Gatling Thunder Dragon can spend 1 AP to make two attacks each turn, declaring targets separately."],
		[MARK_ACTIVE, "燃烧弹", "Spend 1 ○: this turn, targets hit by your attacks and all their adjacent units take 1 extra fire damage."],
		[MARK_ACTIVE, "冰冻弹", "Spend 1 ○: this turn, targets hit by your attacks and all their adjacent units lose their movement for 1 turn."],
	],
	"elf_queen": [
		[MARK_PASSIVE, "女王之怒", "Whenever she gains ○, she may immediately distribute them to any allied unit within 3 tiles. She gains 1 ○ each time she takes damage."],
		[MARK_ACTIVE, "守御之歌", "Spend 1 ○: enemy units within 3 tiles get -1 move, -1 attack and -1 range (ranged units) next turn."],
		[MARK_ACTIVE, "鼓舞之歌", "Spend 1 ○: allied units within 3 tiles are empowered until your next turn starts: +1 move, +1 attack and +1 range (ranged units)."],
	],
	"wood_elf_ranger": [
		[MARK_PASSIVE, "精准抛射", "The Ranger's target selection ignores line-of-sight rules."],
		[MARK_PASSIVE, "连续速射", "May attack in Rapid Fire mode: range -1, attack +1; choose different enemy targets in range and declare dice assigned to each before rolling."],
		[MARK_ACTIVE, "隐匿", "Spend 1 ○: until your next attack you are hidden — enemies cannot target you and you do not block line of sight. An attack made from stealth has advantage (roll hit dice twice, use the highest)."],
	],
	"high_elf_mage": [
		[MARK_PASSIVE, "魔力法球", "If the Mage didn't attack this turn, gain 1 ○ at turn end. When attacked, you may spend X ○ to block X damage."],
		[MARK_ACTIVE, "魔力激荡", "When your attack hits an enemy unit, you may spend X ○ to deal X extra damage."],
	],
	"golden_treant": [
		[MARK_ACTIVE, "叶木降林", "Spend 1 HP to gain 1 ○."],
		[MARK_ACTIVE, "野蛮生长", "Spend X ○ to heal X HP."],
		[MARK_ACTIVE, "震地波", "Spend 1 ○: all adjacent units take 1 damage, are pushed back 1 tile and stunned for 1 turn. Gain 1 ○ per enemy affected."],
	],
	"elf_prince": [
		[MARK_PASSIVE, "战意汹涌", "If your attack deals X damage to an enemy unit, gain X ○."],
		[MARK_ACTIVE, "幻象分身", "Spend 2 ○ to create an illusion copy in an adjacent empty tile with the same move and attack but 1 HP (max 1). It shares AP with you: spending 1 AP lets both move or both attack. When the Prince is destroyed, the copy is destroyed too."],
	],
	"druid": [
		[MARK_PASSIVE, "自然之力", "The Druid starts the game with 2 ○."],
		[MARK_ACTIVE, "荒野形态", "Spend 1 ○ to turn into a bear with 3 move and 4 melee attack, and immediately gain 2 extra ○. In this form each ○ blocks 1 damage. When all ○ are spent, Wild Shape ends."],
		[MARK_ACTIVE, "野兽召唤", "Outside Wild Shape, spend X ○ to summon X Wolf Spirits in adjacent empty tiles (max 3 on the field). Each Wolf Spirit destroyed gives the Druid 1 ○."],
	],
	"dark_elf_paladin": [
		[MARK_PASSIVE, "守护光环", "All allied units within 2 tiles gain holy protection: -1 damage from the first hit each turn. When triggered, the Paladin gains 1 ○ at turn end."],
		[MARK_ACTIVE, "圣光疗愈", "Spend 1 ○ to target an allied unit within 2 tiles in line of sight; it heals 1 HP."],
	],
	"wolf_spirit": [
		[MARK_PASSIVE, "群狼共舞", "All Wolf Spirits on the field share AP: spending 1 AP lets them all move or all attack at once. ○ they gain is pooled to the Druid."],
		[MARK_PASSIVE, "狂暴嗜血", "When multiple Wolf Spirits attack the same target, each gets +1 attack."],
	],
}


static func has_text(unit_id: String) -> bool:
	return EN.has(unit_id)


## 该单位卡面上的行（空数组 = 卡面没有规则文字 / 未知单位）。
static func lines(unit_id: String) -> Array:
	return EN.get(unit_id, [])


## 英文名显示：单位名与技能/特性名都走 I18n 的 EN 表。
static func unit_name(unit_id: String, unit_zh_name: String) -> String:
	return I18n.t(unit_zh_name)


static func entry_title(entry: Array) -> String:
	return I18n.t(str(entry[1]))


static func entry_mark(entry: Array) -> String:
	return str(entry[0])


static func entry_body(entry: Array) -> String:
	return str(entry[2])
