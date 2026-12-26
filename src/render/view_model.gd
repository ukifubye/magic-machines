extends RefCounted
class_name ViewModel
## 表现层视图模型：把 `Game` 的核心状态翻译成「画什么」。
##
## 纯函数、不依赖任何节点 —— 因此能在无头模式下测试，也从结构上保证
## **表现层不做规则判定**：所有合法性都来自 `Game.available_for()`，
## 本类只负责排版、配色、文案。
##
## 对应关系：
##   Game.state  ──ViewModel──▶  棋子列表 / HUD / 高亮集合
##   （唯一真相）                  （只读派生物）

const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const Skills = preload("res://src/core/skills.gd")
const SkillText = preload("res://src/render/skill_text.gd")
const Rules = preload("res://src/core/rules.gd")
const Stats = preload("res://src/core/stats.gd")

## 阵营配色：0 = 机械龙族（暖红），1 = 精灵（冷蓝）。
const OWNER_COLORS := [
	Color(0.86, 0.34, 0.28),
	Color(0.30, 0.55, 0.92),
]

## 状态 → `assets/tokens/` 下的文件名。没有图的状态留空。
const STATUS_TOKEN := {
	"atk_up": "attack+1.png",
	"atk_down": "attack-1.png",
	"bleed": "bleeding.png",
	"invisible": "invisible.png",
	"move_down": "movement-1.png",
	"root": "no-move.png",
	"poison": "poison.png",
	"stun": "stunned.png",
}

## 技能需要玩家提供什么参数。表现层据此决定「点技能之后还要点哪儿」。
##   none        直接发动
##   ally        点一个己方单位
##   enemy       点一个敌方单位
##   dest        点一个落点格
##   dir         点一个相邻格决定方向
##   dir2        点两个相邻格（双管齐下）
##   amount      先选数量，再发动
##   from_to     点两个己方单位（能量链接）
const SKILL_INPUT := {
	"portal_swap": "ally",
	"portal_link": "from_to",
	"raptor_explode": "none",
	"treant_sap": "none",
	"treant_quake": "none",
	"wyrm_repair": "ally",
	"paladin_heal": "ally",
	"trex_bite": "enemy",
	"trex_trample": "dest",
	"gatling_incendiary": "none",
	"gatling_frost": "none",
	"lord_roar": "dir",
	"pterosaur_double": "dir2",
	"factory_produce": "positions",
	"druid_summon": "positions",
	"treant_grow": "amount",
	"sword_guard": "none",
	"queen_guard_song": "none",
	"queen_inspire_song": "none",
	"ranger_invisible": "none",
	"druid_beast": "none",
	"prince_mirror": "positions",
	"lord_laser": "enemy",
}


static func owner_color(owner: int) -> Color:
	return OWNER_COLORS[owner % OWNER_COLORS.size()]


## 场上一枚棋子要画成什么样。
static func piece_of(unit: UnitInstance) -> Dictionary:
	var data: Dictionary = UnitData.get_unit(unit.unit_id)
	return {
		"id": unit.id,
		"unit_id": unit.unit_id,
		"name": I18n.t(str(data.get("name", unit.unit_id))),
		"pos": [unit.position.x, unit.position.y],
		"owner": unit.owner,
		"color": owner_color(unit.owner),
		"is_boss": unit.is_boss(),
		"is_illusion": unit.is_illusion,
		"hp": unit.hp,
		"max_hp": unit.max_hp(),
		"hp_text": "%d/%d" % [unit.hp, unit.max_hp()],
		"charges": unit.charges,
		"charges_text": _pips(unit.charges, BattleState.MAX_CHARGES),
		"statuses": unit.statuses.keys(),
		"status_icons": _status_icons(unit),
		# 已行动过的单位画暗一点，玩家一眼能看出谁还能动
		"spent": unit.has_moved and unit.has_attacked and unit.has_used_skill,
	}


static func pieces(game) -> Array:
	# 按 id 排序，保证同状态渲染顺序稳定（可复现截图 / 测试）
	var ids: Array = game.state.units.keys()
	ids.sort()
	var out: Array = []
	for id in ids:
		out.append(piece_of(game.state.units[id]))
	return out


## 部署阶段的预览棋子：这些单位还没进 `Game`，没有 instance_id，用 unit_id 当键。
## 返回的字典与 `piece_of()` 同构，好让 `_make_piece` 一并复用。
static func deploy_piece(unit_id: String, pos: Vector2i, owner: int = 0) -> Dictionary:
	var data: Dictionary = UnitData.get_unit(unit_id)
	var hp := int(data.get("hp", 0))
	return {
		"id": unit_id,
		"unit_id": unit_id,
		"name": I18n.t(str(data.get("name", unit_id))),
		"pos": [pos.x, pos.y],
		"owner": owner,
		"color": owner_color(owner),
		"is_boss": bool(data.get("is_boss", false)),
		"is_illusion": false,
		"hp": hp,
		"max_hp": hp,
		"hp_text": "%d/%d" % [hp, hp],
		"charges": 0,
		"charges_text": _pips(0, BattleState.MAX_CHARGES),
		"statuses": [],
		"status_icons": [],
		"spent": false,
	}


## 顶部状态栏。
static func hud(game) -> Dictionary:
	var st: BattleState = game.state
	if st.game_over:
		var text := I18n.t("对局结束")
		if st.winner >= 0:
			text = I18n.t("玩家 %d 获胜") % (st.winner + 1)
		return {
			"current_player": st.current_player,
			"ap": 0,
			"turn": st.turn_number,
			"text": text,
			"game_over": true,
			"can_end_turn": false,
		}
	return {
		"current_player": st.current_player,
		"ap": game.tm.current_action_points(),
		"turn": st.turn_number,
		"text": I18n.t("玩家 %d · 回合 %d · 行动点 %d/%d") % [
			st.current_player + 1, st.turn_number,
			game.tm.current_action_points(), BattleState.MAX_ACTION_POINTS,
		],
		"game_over": false,
		"can_end_turn": st.phase == BattleState.Phase.ACTION,
	}


## 选中某个单位后要画的全部东西。
## 返回空字典表示没选中 / 这个单位不能动。
static func selection(game, unit_id: int) -> Dictionary:
	if unit_id < 0 or not game.state.units.has(unit_id):
		return {}
	var avail: Dictionary = game.available_for(unit_id)
	var st: BattleState = game.state
	var u: UnitInstance = st.units[unit_id]

	# 可打目标：格子集合 + 目标 id 集合（后者用于「点点击中」的判定）
	var attack_cells: Array = []
	var attack_targets: Dictionary = {}
	var is_pierce: bool = u.has_trait(UnitData.TRAIT_PIERCE_LASER)
	var pierce_dirs: Array = []
	var pierce_cells: Array = []
	if is_pierce:
		# 贯穿光束：6 方向直线 3 格；己方单位阻挡（其后的格子不算），敌方单位是可攻击目标
		for d in HexGrid.DIRECTIONS:
			var dir_has_enemy := false
			for dist in range(1, UnitData.RANGED_MAX_RANGE + 1):
				var c: Vector2i = u.position + d * dist
				if not HexGrid.is_in_radius(c):
					break
				var tu: UnitInstance = st.get_unit_at(c)
				if tu != null and tu.owner == u.owner:
					break   # 己方单位阻挡视线
				pierce_cells.append([c.x, c.y])
				if tu != null and tu.owner != u.owner and not tu.has_status(UnitInstance.STATUS_INVISIBLE):
					dir_has_enemy = true
					attack_cells.append([c.x, c.y])
					attack_targets[c] = tu.id
			if dir_has_enemy:
				pierce_dirs.append([d.x, d.y])
	else:
		for tid in avail["attack"]:
			if st.units.has(tid):
				var t: UnitInstance = st.units[tid]
				attack_cells.append([t.position.x, t.position.y])
				attack_targets[t.position] = tid

	var skills: Array = []
	for sid in avail["skill"]:
		skills.append({
			"id": sid,
			"name": I18n.t(str(Skills.skill_meta(sid).get("name", sid))),
			"cost": int(Skills.skill_meta(sid).get("charge_cost", 0)),
			"ap_cost": int(Skills.skill_meta(sid).get("ap_cost", 1)),
			"input": str(SKILL_INPUT.get(sid, "none")),
			"summary": SkillText.summary(sid),
			"how": SkillText.how(sid),
		})

	# 暂时用不了的技能也列出来（灰显 + 原因），玩家才知道这个单位到底有哪些技能、差什么条件。
	# 是否可用仍以 Skills.can_use 为准；这里只负责把「为什么不行」翻成人话。
	var locked: Array = []
	if not st.game_over and u.owner == st.current_player:
		for sid in Skills.instance_skills(u):
			if avail["skill"].has(sid):
				continue
			locked.append({
				"id": sid,
				"name": I18n.t(str(Skills.skill_meta(sid).get("name", sid))),
				"cost": int(Skills.skill_meta(sid).get("charge_cost", 0)),
				"ap_cost": int(Skills.skill_meta(sid).get("ap_cost", 1)),
				"summary": SkillText.summary(sid),
				"how": SkillText.how(sid),
				"reason": SkillText.locked_reason(u, sid),
			})

	# 群狼共舞 + 狂暴嗜血：「协同攻击」入口。不是 ★ 技能（不占技能名额），而是一次多狼同时宣告的攻击。
	if u.has_trait(UnitData.TRAIT_BLOODLUST) and not st.game_over and u.owner == st.current_player:
		var pack := pack_entry(game, unit_id)
		if pack.has("reason"):
			locked.append(pack)
		else:
			skills.append(pack)

	# 连续速射（游侠）：「速射」入口。不是 ★ 技能，而是一种攻击模式（射程 -1、攻击力 +1、掷骰前分配骰数）。
	if u.has_trait(UnitData.TRAIT_RAPID_FIRE) and not st.game_over and u.owner == st.current_player:
		var rapid := rapid_entry(game, unit_id)
		if rapid.has("reason"):
			locked.append(rapid)
		else:
			skills.append(rapid)

	return {
		"unit_id": unit_id,
		"move_cells": avail["move"],
		"attack_cells": attack_cells,
		"attack_targets": attack_targets,
		"pierce_dirs": pierce_dirs,
		"pierce_cells": pierce_cells,
		"skills": skills,
		"locked_skills": locked,
		"has_attacked": u.has_attacked,
		"has_moved": u.has_moved,
	}


## 协同攻击按钮的数据。`targets` = 有 ≥2 只狼（含选中的这只）打得到的敌方单位 id。
## 没有可协同的目标时带 `reason`（灰显 + 悬停说明差什么）。
const PACK_ID := "wolf_pack"
const RAPID_ID := "rapid_fire"


static func rapid_entry(game, unit_id: int) -> Dictionary:
	var u: UnitInstance = game.state.units[unit_id]
	var total := Stats.effective_attack(u, game.state) + 1
	var rapid_range := Stats.effective_range(u, game.state) - 1
	var entry := {
		"id": RAPID_ID,
		"name": I18n.t("速射"),
		"cost": 0,
		"ap_cost": 1,
		"input": "rapid",
		"summary": I18n.t("连续速射：攻击距离 -1、攻击力 +1（共 %d 骰），掷骰前把骰子分配给射程内的不同敌人。") % total,
		"how": I18n.t("点敌方单位逐个分配骰数"),
		"footer": I18n.t("不占★技能名额；魔力激荡不参与"),
	}
	var targets: Array = []
	if rapid_range >= 1:
		var in_range: Dictionary = Rules.attack_range(u, game.state, rapid_range)
		for c in in_range.keys():
			var t: UnitInstance = game.state.get_unit_at(c)
			if t != null and t.is_alive() and t.owner != u.owner:
				targets.append(t.id)
	entry["targets"] = targets
	if targets.is_empty():
		if u.has_attacked or not game.can_attack(u):
			entry["reason"] = I18n.t("本回合不能再攻击")
		else:
			entry["reason"] = I18n.t("速射射程内没有敌人")
	return entry


static func pack_entry(game, unit_id: int) -> Dictionary:
	var entry := {
		"id": PACK_ID,
		"name": I18n.t("协同攻击"),
		"cost": 0,
		"ap_cost": 1,
		"input": "enemy",
		"summary": I18n.t("点一个敌人，所有打得到它且还没攻击的狼灵一起攻击：共用 1 点行动点，每只狼攻击力 +1（狂暴嗜血）。"),
		"how": I18n.t("点一个敌方单位"),
		"footer": I18n.t("不占★技能名额；本回合已付过「攻击」共享点时不再扣行动点"),
	}
	var targets: Array = []
	var opts: Dictionary = game.pack_attack_options()
	var tids: Array = opts.keys()
	tids.sort()
	for tid in tids:
		var ids: Array = opts[tid]
		if ids.size() >= 2 and ids.has(unit_id):
			targets.append(tid)
	entry["targets"] = targets
	if targets.is_empty():
		var u: UnitInstance = game.state.units[unit_id]
		if u.has_attacked or not game.can_attack(u):
			entry["reason"] = I18n.t("这只狼本回合不能再攻击")
		else:
			entry["reason"] = I18n.t("需要至少 2 只狼同时打得到同一个敌人")
	return entry


## 该单位本回合最多能花多少 ○（技能里 X 的上限）。
static func max_amount(unit: UnitInstance) -> int:
	return clampi(unit.charges, 0, 3)


# ---------------------------------------------------------------- 内部

static func _pips(n: int, total: int) -> String:
	var s := ""
	for i in total:
		s += "○" if i < n else "·"
	return s


static func _status_icons(unit: UnitInstance) -> Array:
	var out: Array = []
	var keys: Array = unit.statuses.keys()
	keys.sort()
	for k in keys:
		if STATUS_TOKEN.has(k):
			out.append(STATUS_TOKEN[k])
	return out


## 从 origin 沿方向 d 走到射程内，是否至少有一个单位。
static func _ray_has_unit(st: BattleState, origin: Vector2i, d: Vector2i) -> bool:
	for dist in range(1, UnitData.RANGED_MAX_RANGE + 2):
		var c: Vector2i = origin + d * dist
		if not HexGrid.is_in_radius(c):
			return false
		if st.has_unit_at(c):
			return true
	return false
