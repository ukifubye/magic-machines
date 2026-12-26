extends RefCounted
class_name SkillText
## 技能面板文案：每个 ★技能一句话效果 + 操作提示 + 「现在为什么用不了」。
##
## 纯文案、只读：不做规则判定。摘要对照卡牌原文（docs/card-text.md）与
## `Skills` 的实现逐条写成，措辞有出入时以实现为准（实现才是对局里真正发生的事）。
## 新增技能时必须在这里补一条，test_skill_text 会逐个检查。

const UnitInstance = preload("res://src/core/unit_instance.gd")
const Skills = preload("res://src/core/skills.gd")

## skill_id -> [效果摘要, 操作提示]
const TEXT := {
	"lord_laser": ["锁定视线内 3 格内的一个敌人，本回合所有打得到它且还没攻击过的己方单位，共用这 1 点行动点同时开火，各自独立掷骰。",
		"点一个敌方单位"],
	"lord_roar": ["朝一个方向喷出锥形咆哮，范围内的敌方单位震慑 1 回合（无法行动）。",
		"点一个相邻格决定方向"],
	"pterosaur_double": ["同时朝两个不同的直线方向发动贯穿攻击，每个方向各掷一次骰。",
		"点选两条黄色射线确认两个方向（每条 3 格）"],
	"sword_guard": ["张开力场：相邻的友方单位在下回合开始前，每次受到的伤害 -1。",
		"直接发动"],
	"portal_swap": ["和场上任意一个友方单位互换位置，对方获得 1 个○。",
		"点一个友方单位"],
	"portal_link": ["3 格内，把一个友方单位身上任意数量的○转移给另一个友方单位。",
		"依次点来源与目标，再选数量"],
	"factory_produce": ["消耗 X 个○，在相邻空位生产 X 只自爆迅龙（场上最多 3 只）。",
		"选择数量"],
	"raptor_explode": ["主动引爆，消灭自身；引燃会对相邻的所有单位各造成 1 点伤害。",
		"直接发动"],
	"trex_bite": ["对相邻的敌人发动一次攻击；若命中，目标进入流血状态。",
		"点一个相邻的敌方单位"],
	"trex_trample": ["沿直线冲锋并穿过其他单位，被穿过的每个单位受到 1 点伤害。",
		"点终点格（须在一条直线上、不超过移速）"],
	"gatling_incendiary": ["本回合攻击命中的目标及其相邻单位，额外受到 1 点火焰伤害。",
		"直接发动，再去攻击"],
	"gatling_frost": ["本回合攻击命中的目标及其相邻单位，失去移动力 1 回合。",
		"直接发动，再去攻击"],
	"queen_guard_song": ["3 格内的敌方单位下回合移速 -1、攻击力 -1、远程距离 -1。",
		"直接发动"],
	"queen_inspire_song": ["3 格内的友方单位在己方下回合之前获得强化：移速 +1、攻击力 +1、远程距离 +1。",
		"直接发动"],
	"ranger_invisible": ["进入隐匿：不会被敌人选为目标，也不挡视线，直到下次攻击；隐匿时的攻击掷两次骰取较好的一组。",
		"直接发动"],
	"treant_sap": ["消耗 1 点生命，获得 1 个○（不能消耗最后 1 点生命）。",
		"直接发动"],
	"treant_grow": ["消耗 X 个○，自身回复 X 点生命。",
		"选择数量"],
	"treant_quake": ["相邻的所有单位受到 1 点伤害、被击退 1 格并晕眩 1 回合；每影响 1 个敌人，自己获得 1 个○。",
		"直接发动"],
	"prince_mirror": ["在相邻空位造一个移速、攻击力相同、生命 1 的幻象分身（最多 1 个），与本体共用行动点。",
		"直接发动"],
	"druid_beast": ["变成熊：移速 3、近战攻击 4，并立刻获得 2 个○；每个○可抵消 1 点伤害，○耗尽自动变回人形。",
		"直接发动"],
	"druid_summon": ["消耗 X 个○，在相邻空位召唤 X 只狼灵（场上最多 3 只）。",
		"选择数量"],
	"paladin_heal": ["视线内 2 格内的一名友方单位（含自己）回复 1 点生命，同时清除流血 / 中毒。",
		"点一个友方单位"],
	"wyrm_repair": ["相邻的一名友方单位回复 1 点生命，同时清除流血 / 中毒。",
		"点一个相邻的友方单位"],
}

const FOOTER := "每个单位每回合只能发动 1 个★技能"


static func has_text(skill_id: String) -> bool:
	return TEXT.has(skill_id)


## 文案一律经 I18n.t（中文是源文，英文查表；新的中文文案必须同步补 EN 表，
## 否则 test_i18n 会报「未翻译」）。
static func summary(skill_id: String) -> String:
	return I18n.t(str(TEXT.get(skill_id, ["", ""])[0]))


static func how(skill_id: String) -> String:
	return I18n.t(str(TEXT.get(skill_id, ["", ""])[1]))


## 费用行：只显示「消耗 X○」（每次主动技能消耗 1 行动点是默认规则，不再标注）。
static func cost_text(ap_cost: int, charge_cost: int) -> String:
	if charge_cost > 0:
		return I18n.t("消耗 %d○") % charge_cost
	return I18n.t("不消耗 ○")


## 解释「这个技能现在为什么点不了」。只描述单位自身状态，不裁决规则——
## 真正的可用与否仍由 `Skills.can_use` 决定；调用方保证传进来的是 can_use == false 的技能。
## 顺序与 `Skills.can_use` 的检查顺序一致（晕眩 → 本回合已用 → 充能不足）。
static func locked_reason(unit: UnitInstance, skill_id: String) -> String:
	var meta: Dictionary = Skills.skill_meta(skill_id)
	if unit.has_status(UnitInstance.STATUS_STUN):
		return I18n.t("该单位被晕眩，无法行动")
	if unit.has_used_skill:
		return I18n.t("本回合已经发动过 ★技能")
	var need: int = int(meta.get("charge_cost", 0))
	if unit.charges < need:
		return I18n.t("充能不足：需要 ○%d，现有 ○%d") % [need, unit.charges]
	return I18n.t("现在不能发动")
