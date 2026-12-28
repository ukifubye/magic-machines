extends RefCounted
class_name Narrator
## 战斗叙述：把动作层的 `events` 翻译成人话，并给出攻击的命中概率。
##
## 纯函数、不依赖节点、不改状态 —— 与 ViewModel 同属表现层的「只读派生物」，
## 因此能在无头模式下测试。表现层只读 `events`，不在这里做任何规则判定：
## 命中概率只是把规则表（Combat.resolve_dice 的口径）换算成数字给玩家看。

const UnitData = preload("res://src/core/unit_data.gd")
const Stats = preload("res://src/core/stats.gd")
const Skills = preload("res://src/core/skills.gd")

## 骰面（UnitData.DieColor 序号 0..5）→ 中文单字 / 显示色。
const FACE_NAMES := ["白", "黑", "红", "黄", "蓝", "绿"]
const FACE_COLORS := [
	Color(0.95, 0.96, 0.98),   # 白（充能）
	Color(0.30, 0.31, 0.36),   # 黑（万能）
	Color(0.90, 0.30, 0.28),   # 红
	Color(0.96, 0.80, 0.28),   # 黄
	Color(0.30, 0.58, 0.95),   # 蓝
	Color(0.36, 0.78, 0.46),   # 绿
]


static func face_name(face: int) -> String:
	return FACE_NAMES[face] if face >= 0 and face < FACE_NAMES.size() else "?"


static func face_color(face: int) -> Color:
	return FACE_COLORS[face] if face >= 0 and face < FACE_COLORS.size() else Color.GRAY


## 一组骰面 → 「红 黑 白」。
static func dice_text(dice: Array) -> String:
	var parts: Array = []
	for d in dice:
		parts.append(face_name(int(d)))
	return " ".join(parts)


## 一组骰面 → RichTextLabel 用的 bbcode（彩色圆点，空格分隔）。
static func dice_bbcode(dice: Array) -> String:
	var parts: Array = []
	for d in dice:
		parts.append("[color=#%s]●[/color]" % face_color(int(d)).to_html(false))
	return " ".join(parts)


## 敌我配色（战斗日志）：我方蓝、对方红。
const COLOR_ALLY := "#6ab0ff"
const COLOR_ENEMY := "#ff7b72"


## 单位显示名（带敌我配色）。names 是 unit_id(int)->名字 的快照（阵亡单位已不在 state 里，所以要提前存）；
## owners 是 unit_id(int)->owner；viewer 是观察者玩家（-1 = 不染色，纯文本）。
static func _u(names: Dictionary, owners: Dictionary, viewer: int, id, lang: String = "") -> String:
	var name := I18n.t_lang(str(names.get(int(id), "单位")), _lang(lang))
	if viewer < 0 or not owners.has(int(id)):
		return name
	var color: String = COLOR_ALLY if int(owners[int(id)]) == viewer else COLOR_ENEMY
	return "[color=%s]%s[/color]" % [color, name]


## lang 参数缺省（""）= 跟随当前界面语言；显式传 "zh"/"en" 用于双语文案日志。
static func _lang(lang: String) -> String:
	return lang if lang != "" else I18n.lang


static func skill_name(skill_id: String, lang: String = "") -> String:
	return I18n.t_lang(str(Skills.SKILLS.get(skill_id, {}).get("name", skill_id)), _lang(lang))


## events → 一句话（精简符号版）。每条事件一个短语，用「 · 」连接；没有可说的就返回「已执行」。
## 贯穿攻击的 dice 事件 hits = -1（每个目标各自算命中），不当作「-1 点伤害」。
## owners / viewer 用于敌我配色：我方蓝、对方红；传 viewer=-1 或空 owners 时退回纯文本（无头测试用）。
static func describe(events: Array, names: Dictionary, owners: Dictionary = {}, viewer: int = -1, lang: String = "") -> String:
	var lang2: String = _lang(lang)
	var parts: Array = []
	var attacker := ""
	for ev in events:
		match str(ev["type"]):
			"moved":
				parts.append("%s →" % _u(names, owners, viewer, ev["actor"], lang2))
			"dice":
				attacker = _u(names, owners, viewer, ev["unit"], lang2)
				var faces: Array = ev.get("dice", [])
				if faces.is_empty():
					parts.append(I18n.t_lang("%s 攻击", lang2) % attacker)
				elif ev.get("advantage", false):
					var first: Array = ev.get("first", [])
					var second: Array = ev.get("second", [])
					var dropped: Array = second if first == faces else first
					parts.append(I18n.t_lang("%s 优势掷骰 %s（弃 %s）", lang2) % [attacker, dice_bbcode(faces), dice_bbcode(dropped)])
				else:
					parts.append(I18n.t_lang("%s 掷 %s", lang2) % [attacker, dice_bbcode(faces)])
			"damaged":
				var amt := int(ev["amount"])   # 原始命中数
				var actual := int(ev.get("actual", amt))
				var reduced := int(ev.get("reduced", 0))
				var aura := int(ev.get("aura", 0))
				var tname: String = _u(names, owners, viewer, ev["target"], lang2)
				if amt == 0:
					parts.append("%s Miss" % tname)
				elif reduced > 0:
					# 有减伤时说明白：攻击伤害 N、抵消（或光环抵消）M、实际扣血 K
					var reduce_label: String = I18n.t_lang("光环抵消%d", lang2) % aura if aura > 0 else I18n.t_lang("抵消%d", lang2) % reduced
					if actual > 0:
						parts.append(I18n.t_lang("%s 攻击伤害%d，%s，生命♥-%d", lang2) % [tname, amt, reduce_label, actual])
					else:
						parts.append(I18n.t_lang("%s 攻击伤害%d，%s，生命不变", lang2) % [tname, amt, reduce_label])
				else:
					parts.append("%s ♥-%d" % [tname, actual])
			"charged":
				if bool(ev.get("kill", false)):
					parts.append(I18n.t_lang("击杀！%s ○+%d", lang2) % [_u(names, owners, viewer, ev["unit"], lang2), int(ev["amount"])])
				else:
					parts.append("%s ○+%d" % [_u(names, owners, viewer, ev["unit"], lang2), int(ev["amount"])])
			"pushed":
				parts.append("%s ←" % _u(names, owners, viewer, ev["unit"], lang2))
			"skill":
				parts.append("%s 【%s】" % [_u(names, owners, viewer, ev["unit"], lang2), skill_name(str(ev["skill"]), lang2)])
			"died":
				parts.append("%s ×" % _u(names, owners, viewer, ev["target"], lang2))
			"turn_end":
				parts.append(I18n.t_lang("【回合结束】", lang2))
			"game_over":
				var w := int(ev.get("winner", -1))
				parts.append(I18n.t_lang("对局结束，玩家 %d 胜", lang2) % (w + 1) if w >= 0 else I18n.t_lang("对局结束", lang2))
	return "  ·  ".join(parts) if not parts.is_empty() else I18n.t_lang("已执行", lang2)


## 攻击的命中概率（按骰面表口径）：
##   打彩色单位：本色 + 黑 = 2/6；打黑色主将：只有黑 = 1/6；白色骰不造成伤害。
## 返回：
##   dice        掷骰数（攻击力，含增益 / 减益；势不可挡等临时加成不计，所以说「约」）
##   p_die       单颗骰命中概率
##   expected    期望命中数
##   p_any       至少命中 1 次的概率
##   p_kill      命中数 ≥ 目标当前生命 的概率（二项分布；中毒 +1 等不计）
static func attack_odds(attacker, defender) -> Dictionary:
	var n: int = maxi(Stats.effective_attack(attacker, null), 0)
	var color: int = defender.color()
	var p: float = 1.0 / 6.0 if color == UnitData.DieColor.BLACK else 2.0 / 6.0
	var hp: int = int(defender.hp)
	return {
		"dice": n,
		"p_die": p,
		"expected": float(n) * p,
		"p_any": 1.0 - pow(1.0 - p, n),
		"p_kill": _binom_at_least(n, p, hp),
		"hp": hp,
		"advantage": attacker.has_status(UnitInstance.STATUS_INVISIBLE),
	}


## P(X ≥ k)，X ~ Binomial(n, p)。k ≤ 0 恒为 1，k > n 恒为 0。
static func _binom_at_least(n: int, p: float, k: int) -> float:
	if k <= 0:
		return 1.0
	if k > n:
		return 0.0
	var total := 0.0
	for i in range(k, n + 1):
		total += _choose(n, i) * pow(p, i) * pow(1.0 - p, n - i)
	return total


static func _choose(n: int, k: int) -> float:
	var r := 1.0
	for i in range(1, k + 1):
		r = r * float(n - k + i) / float(i)
	return r


## 命中概率 → 悬停提示文案。
static func odds_text(odds: Dictionary) -> String:
	var n: int = int(odds["dice"])
	if n <= 0:
		return I18n.t("攻击力 0：无法造成伤害")
	var s := I18n.t("掷 %d 颗骰 · 每颗命中 %s") % [n, _frac(float(odds["p_die"]))]
	s += "\n" + I18n.t("期望 %.1f 点 · 至少命中 1 次 %d%%") % [float(odds["expected"]), roundi(float(odds["p_any"]) * 100.0)]
	if int(odds["hp"]) > 0:
		if int(odds["hp"]) > n:
			s += "\n" + I18n.t("生命 %d：这一击无法击杀") % int(odds["hp"])
		else:
			s += "\n" + I18n.t("击杀（生命 %d）约 %d%%") % [int(odds["hp"]), roundi(float(odds["p_kill"]) * 100.0)]
	if odds.get("advantage", false):
		s += "\n" + I18n.t("隐匿优势：掷两组取较好")
	return s


static func _frac(p: float) -> String:
	if absf(p - 1.0 / 6.0) < 0.001:
		return "1/6"
	if absf(p - 1.0 / 3.0) < 0.001:
		return "1/3"
	return "%d%%" % roundi(p * 100.0)
