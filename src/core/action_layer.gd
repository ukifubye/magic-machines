extends RefCounted
class_name ActionLayer
## 动作层：把规则库串成一局游戏（R4）。
##
## 契约以 docs/action-layer.md 为准——动作格式、执行管线、错误码都在那份文档里，
## 本文件只是它的实现。
##
## 三条硬性约定（改动本文件前先读）：
##   1. apply_action 是唯一会改动 BattleState 的公共入口；Rules/Skills 保持纯函数。
##   2. 校验全部前置：失败时不改状态、不消耗 RNG、不推进 seq。
##   3. 失败不消耗 RNG —— 否则回放与断线重连时骰序错位，确定性直接崩。

const BattleState = preload("res://src/core/battle_state.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const Rules = preload("res://src/core/rules.gd")
const Skills = preload("res://src/core/skills.gd")


## 执行一条动作。成功返回 {"ok": true, "error": "", "events": [...]}，
## 失败返回 {"ok": false, "error": "<错误码>", "events": []}。
static func apply_action(state: BattleState, tm: TurnManager, action: Dictionary) -> Dictionary:
	var err := _precheck(state, action)
	if err == "":
		var events: Array = []
		match str(action.get("type", "")):
			"move":
				err = _do_move(state, tm, action, events)
			"pass":
				err = _do_pass(tm)
			"end_turn":
				err = _do_end_turn(state, tm, events)
			"attack":
				err = _do_attack(state, tm, action, events)
			"skill":
				err = _do_skill(state, tm, action, events)
			_:
				err = "bad_args"
		if err == "":
			_finish(state, events)
			return {"ok": true, "error": "", "events": events}
	return {"ok": false, "error": err, "events": []}


# ---------------------------------------------------------------- 只读校验

static func _precheck(state: BattleState, action: Dictionary) -> String:
	# ① 序号：防重放与乱序
	if int(action.get("seq", -1)) != state.next_seq:
		return "seq_out_of_order"
	# ② 阶段：对局结束或不在行动阶段一律拒绝
	if state.game_over or state.phase != BattleState.Phase.ACTION:
		return "not_action_phase"
	# ③ 归属
	if int(action.get("player", -1)) != state.current_player:
		return "not_your_turn"
	return ""


## 解析并校验 actor。返回 [inst, error]；pass / end_turn 不传 actor，返回 [null, ""]。
static func _resolve_actor(state: BattleState, action: Dictionary) -> Array:
	var id := int(action.get("actor", -1))
	if not state.units.has(id):
		return [null, "no_such_unit"]
	var inst: UnitInstance = state.units[id]
	if not inst.is_alive():
		return [null, "unit_dead"]
	if inst.owner != state.current_player:
		return [null, "not_your_unit"]
	if inst.has_status(UnitInstance.STATUS_STUN):
		return [null, "unit_stunned"]
	return [inst, ""]


## axial 坐标在线上是数组 [q, r]。类型不对一律返回 null，绝不抛脚本错误。
static func _parse_pos(v) -> Variant:
	if typeof(v) != TYPE_ARRAY:
		return null
	var a: Array = v
	if a.size() != 2:
		return null
	for i in 2:
		if typeof(a[i]) != TYPE_INT and typeof(a[i]) != TYPE_FLOAT:
			return null
	return Vector2i(int(a[0]), int(a[1]))


# ---------------------------------------------------------------- 各动作

static func _do_move(state: BattleState, tm: TurnManager, action: Dictionary, events: Array) -> String:
	var ar := _resolve_actor(state, action)
	if ar[1] != "":
		return ar[1]
	var actor: UnitInstance = ar[0]
	# 单位级闸门先于玩家级闸门：错误码要能区分「这个单位动过了」与「你没点了」
	if actor.has_moved:
		return "already_moved"
	if tm.current_action_points() <= 0:
		return "no_action_points"
	var to = _parse_pos(action.get("to"))
	if to == null:
		return "bad_args"
	if not Rules.move_range(actor, state).has(to):
		return "unreachable"

	# ── 校验全部通过，以下开始改状态 ──
	tm.spend_action_point()
	var from: Vector2i = actor.position
	state.move_unit(actor.id, to)
	actor.has_moved = true
	events.append({"type": "moved", "actor": actor.id,
		"from": [from.x, from.y], "to": [to.x, to.y]})
	return ""


static func _do_attack(state: BattleState, tm: TurnManager, action: Dictionary, events: Array) -> String:
	var ar := _resolve_actor(state, action)
	if ar[1] != "":
		return ar[1]
	var actor: UnitInstance = ar[0]
	# 单位级闸门先于玩家级闸门：错误码要能区分「这个单位打过了」与「你没点了」
	if actor.has_attacked:
		return "already_attacked"
	if tm.current_action_points() <= 0:
		return "no_action_points"
	var tid := int(action.get("target", -1))
	if not state.units.has(tid):
		return "invalid_target"
	var target: UnitInstance = state.units[tid]
	if not target.is_alive():
		return "invalid_target"
	# attack_range 已排除友军 / 隐匿 / 视线外 / 晕眩，不要重复实现
	if not Rules.attack_range(actor, state).has(target.position):
		return "invalid_target"

	# ── 校验全部通过，以下开始改状态 ──
	tm.spend_action_point()
	# 攻击可能连带击杀：燃烧弹/冰冻弹的范围效果、引燃的连锁死亡都发生在
	# resolve_attack 内部。表现层只读 events，所以用「前后差集」补齐所有阵亡事件，
	# 不能只看主目标。
	var before: Array = state.units.keys()
	var r: Dictionary = Rules.resolve_attack(actor, target, state)
	actor.has_attacked = true
	# events（只给表现层，不参与规则 / 序列化；格式见 action-layer.md §七）
	events.append({"type": "dice", "dice": r["dice"], "hits": r["hits"], "charges": r["charges"]})
	events.append({"type": "damaged", "target": target.id, "amount": r["hits"]})
	for id in before:
		if not state.units.has(id):
			events.append({"type": "died", "target": id, "killer_owner": actor.owner})
	if r["charges"] > 0:
		events.append({"type": "charged", "unit": actor.id, "amount": r["charges"]})
	return ""


## 技能：三套闸门（归属 → 名额 → AP → can_use）全部前置，
## 技能自身的参数校验由 Skills._apply 在改动状态前完成。
static func _do_skill(state: BattleState, tm: TurnManager, action: Dictionary, events: Array) -> String:
	var ar := _resolve_actor(state, action)
	if ar[1] != "":
		return ar[1]
	var actor: UnitInstance = ar[0]
	var skill_id := str(action.get("skill", ""))
	# 技能必须是这个单位自己的——can_use 只查元数据，不查归属
	if not Skills.skills_of(actor.unit_id).has(skill_id):
		return "invalid_skill"
	if actor.has_used_skill:
		return "already_used_skill"
	var meta: Dictionary = Skills.skill_meta(skill_id)
	var cost: int = int(meta.get("ap_cost", 1))
	if tm.current_action_points() < cost:
		return "no_action_points"
	if not Skills.can_use(actor, skill_id):
		return "cannot_use_skill"   # 充能不足等（晕眩已在 _resolve_actor 拦掉）
	var args = _parse_skill_args(state, action.get("args", {}))
	if args == null:
		return "bad_args"

	# ── 校验全部通过 ──
	# 先执行、成功后再扣 AP：use_skill 内部保证「未生效不计费」（○ 退还、不占名额），
	# 所以失败路径连 AP 都不会动，不需要回滚。
	var before: Array = state.units.keys()
	var res: Dictionary = Skills.use_skill(actor, skill_id, state, args)
	if not res.get("ok", false):
		return "skill_failed"
	tm.spend_action_points(cost)
	events.append({"type": "skill", "unit": actor.id, "skill": skill_id, "result": res})
	for id in before:
		if not state.units.has(id):
			events.append({"type": "died", "target": id, "killer_owner": actor.owner})
	return ""


## 把线上 args 还原成技能内部用的类型：
##   - target / from / to：instance_id（int）→ 存活单位实例
##   - dest / dir / dir1 / dir2：axial 数组 [q, r] → Vector2i
##   - amount：数字 → int
## 其余键原样透传（vehicles/未来扩展用）。任何类型不对都返回 null，
## 由调用方回 bad_args——绝不把线上来的野类型塞进 _apply。
static func _parse_skill_args(state: BattleState, raw) -> Variant:
	if raw == null:
		return {}
	if typeof(raw) != TYPE_DICTIONARY:
		return null
	var out := {}
	for k in raw:
		var key := str(k)
		var v = raw[k]
		match key:
			"target", "from", "to":
				if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
					return null
				var id := int(v)
				if not state.units.has(id):
					return null
				var inst: UnitInstance = state.units[id]
				if not inst.is_alive():
					return null
				out[key] = inst
			"dest", "dir", "dir1", "dir2":
				var pos = _parse_pos(v)
				if pos == null:
					return null
				out[key] = pos
			"amount":
				if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
					return null
				out[key] = int(v)
			_:
				out[key] = v
	return out


static func _do_pass(tm: TurnManager) -> String:
	if tm.current_action_points() <= 0:
		return "no_action_points"
	tm.spend_action_point()
	return ""


static func _do_end_turn(state: BattleState, tm: TurnManager, events: Array) -> String:
	# 充能 → 结算 → 换人 → 下一位 begin_turn（无中间交互，见 action-layer.md §十一）
	tm.end_action()
	events.append({"type": "turn_end", "next_player": state.current_player, "turn": state.turn_number})
	return ""


# ---------------------------------------------------------------- 收尾

## 胜负判定 + 序号推进。每次被接受的动作后都跑。
static func _finish(state: BattleState, events: Array) -> void:
	state.next_seq += 1
	if state.game_over or not state.all_bosses_deployed():
		return   # 未部署完主将时 loser() 会把「还没放上去」误判成阵亡
	var loser := state.loser()
	if loser == -1:
		return
	state.game_over = true
	# 2 人局可直接推胜者；多人模式同时阵亡的规则未定，留 -1 由上层裁定
	state.winner = (1 - loser) if state.players.size() == 2 else -1
	events.append({"type": "game_over", "loser": loser, "winner": state.winner})
