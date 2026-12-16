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


## 一组骰面 → RichTextLabel 用的 bbcode（彩色圆点 + 单字）。
static func dice_bbcode(dice: Array) -> String:
	var out := ""
	for d in dice:
		out += "[color=#%s]●[/color]" % face_color(int(d)).to_html(false)
	return out


## 单位显示名。names 是 `unit_id(int) -> 名字` 的快照（阵亡单位已不在 state 里，所以要提前存）。
static func _n(names: Dictionary, id) -> String:
	return str(names.get(int(id), "单位"))


static func skill_name(skill_id: String) -> String:
	return str(Skills.SKILLS.get(skill_id, {}).get("name", skill_id))


## events → 一句话。每条事件一个短语，用「，」连接；没有可说的就返回「已执行」。
## 贯穿攻击的 dice 事件 hits = -1（每个目标各自算命中），不当作「-1 点伤害」。
static func describe(events: Array, names: Dictionary) -> String:
	var parts: Array = []
	var attacker := ""
	for ev in events:
		match str(ev["type"]):
			"moved":
				parts.append("%s 移动" % _n(names, ev["actor"]))
			"dice":
				attacker = _n(names, ev["unit"])
				var faces: Array = ev.get("dice", [])
				if faces.is_empty():
					parts.append("%s 发动攻击" % attacker)
				else:
					parts.append("%s 掷出 %s" % [attacker, dice_text(faces)])
			"damaged":
				var amt := int(ev["amount"])
				if amt > 0:
					parts.append("%s 受到 %d 点伤害" % [_n(names, ev["target"]), amt])
				elif amt == 0:
					parts.append("%s 未被命中" % _n(names, ev["target"]))
			"charged":
				parts.append("%s 充能 +%d" % [_n(names, ev["unit"]), int(ev["amount"])])
			"pushed":
				parts.append("%s 被击退" % _n(names, ev["unit"]))
			"skill":
				parts.append("%s 发动【%s】" % [_n(names, ev["unit"]), skill_name(str(ev["skill"]))])
			"died":
				parts.append("%s 阵亡" % _n(names, ev["target"]))
			"turn_end":
				parts.append("回合结束")
			"game_over":
				var w := int(ev.get("winner", -1))
				parts.append("对局结束，玩家 %d 获胜" % (w + 1) if w >= 0 else "对局结束")
	return "，".join(parts) if not parts.is_empty() else "已执行"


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
		return "攻击力 0：无法造成伤害"
	var s := "掷 %d 颗骰 · 每颗命中 %s" % [n, _frac(float(odds["p_die"]))]
	s += "\n期望 %.1f 点 · 至少命中 1 次 %d%%" % [float(odds["expected"]), roundi(float(odds["p_any"]) * 100.0)]
	if int(odds["hp"]) > 0:
		if int(odds["hp"]) > n:
			s += "\n生命 %d：这一击无法击杀" % int(odds["hp"])
		else:
			s += "\n击杀（生命 %d）约 %d%%" % [int(odds["hp"]), roundi(float(odds["p_kill"]) * 100.0)]
	return s


static func _frac(p: float) -> String:
	if absf(p - 1.0 / 6.0) < 0.001:
		return "1/6"
	if absf(p - 1.0 / 3.0) < 0.001:
		return "1/3"
	return "%d%%" % roundi(p * 100.0)
