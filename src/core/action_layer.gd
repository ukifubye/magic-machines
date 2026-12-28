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
const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const Combat = preload("res://src/core/combat.gd")
const Stats = preload("res://src/core/stats.gd")


## 执行一条动作。成功返回 {"ok": true, "error": "", "events": [...]}，
## 失败返回 {"ok": false, "error": "<错误码>", "events": []}。
static func apply_action(state: BattleState, tm: TurnManager, action: Dictionary) -> Dictionary:
	# 投降：任何时候都可发起（不受 pending 响应 / 回合归属拦截），对手立即获胜。
	if str(action.get("type", "")) == "surrender":
		if state.game_over:
			return {"ok": false, "error": "not_action_phase", "events": []}
		if _i(action.get("seq", -1), -1) != state.next_seq:
			return {"ok": false, "error": "seq_out_of_order", "events": []}
		var sev: Array = []
		var serr := _do_surrender(state, action, sev)
		if serr == "":
			_finish(state, sev)
			return {"ok": true, "error": "", "events": sev}
		return {"ok": false, "error": serr, "events": []}
	var err := ""
	if not state.pending_block.is_empty() and _head_mage(state) != null:
		err = _precheck_block(state, action)   # 有待抵消响应：只接受 block / skip_block，跳过「当前玩家」校验
	elif not state.pending_surge.is_empty() and _surge_attacker(state) != null:
		err = _precheck_surge(state, action)   # 有待 surge 响应：只接受攻击方的 surge / skip_surge
	else:
		err = _precheck(state, action)
	if err == "":
		var events: Array = []
		var hp_before := _hp_snapshot(state)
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
			"distribute":
				err = _do_distribute(state, action, events)
			"block":
				err = _do_block(state, action, events)
			"skip_block":
				err = _do_skip_block(state, action, events)
			"surge":
				err = _do_surge(state, tm, action, events)
			"skip_surge":
				err = _do_skip_surge(state, action, events)
			_:
				err = "bad_args"
		if err == "":
			_append_indirect_damage(hp_before, events, action)
			_append_kill_charges(state, hp_before, events)
			_head_mage(state)   # 清理可能已被同一次结算打死的法师头（pop 掉阵亡项），避免卡死对局
			_finish(state, events)
			return {"ok": true, "error": "", "events": events}
	return {"ok": false, "error": err, "events": []}


## 投降：认输，对手立即获胜（2 人局）。返回错误码（空 = 成功）。
static func _do_surrender(state: BattleState, action: Dictionary, events: Array) -> String:
	var player := _i(action.get("player", -1), -1)
	if player < 0 or player >= state.players.size():
		return "bad_args"
	state.game_over = true
	state.winner = (1 - player) if state.players.size() == 2 else -1
	state.surrendered = player
	events.append({"type": "game_over", "loser": player, "winner": state.winner, "surrender": true})
	return ""


## 女王之怒：女王把 X 个○分配给 3 格内己方单位（0 AP，即时，不计入行动）。
static func _do_distribute(state: BattleState, action: Dictionary, events: Array) -> String:
	var res := _resolve_actor(state, action)
	if res[1] != "":
		return res[1]
	var actor: UnitInstance = res[0]
	if not actor.has_trait(UnitData.TRAIT_QUEEN_RAGE):
		return "bad_args"
	var tid := _i(action.get("target", -1), -1)
	if not state.units.has(tid):
		return "invalid_target"
	var target: UnitInstance = state.units[tid]
	if target.owner != actor.owner or target.id == actor.id or not target.is_alive():
		return "invalid_target"
	if HexGrid.distance(actor.position, target.position) > 3:
		return "out_of_range"
	var amount := _i(_args(action).get("amount", 0), 0)
	if amount <= 0 or amount > actor.charges:
		return "bad_args"
	actor.charges -= amount
	state.gain_charge(target, amount)
	events.append({"type": "distributed", "from": actor.id, "to": target.id, "amount": amount})
	return ""


## 有待抵消响应时，下一个动作必须是该法师的 block / skip_block。
## 「响应」不算回合动作：不校验 current_player（法师是被攻击方，此刻轮到对手）。
static func _precheck_block(state: BattleState, action: Dictionary) -> String:
	if _i(action.get("seq", -1), -1) != state.next_seq:
		return "seq_out_of_order"
	if state.game_over or state.phase != BattleState.Phase.ACTION:
		return "not_action_phase"
	var atype := str(action.get("type", ""))
	if atype != "block" and atype != "skip_block":
		return "pending_block"
	var mage := _head_mage(state)
	if mage == null:
		return "pending_block"
	if _i(action.get("actor", -1), -1) != mage.id:
		return "pending_block"
	# 只有法师的所有者能答复：无状态同步下，任一端都能构造这条动作，不校验就能替对手决定抵消与否。
	if _i(action.get("player", -1), -1) != mage.owner:
		return "not_your_unit"
	return ""


## 魔力法球：被攻击后消耗 Y 个○抵消 Y 点伤害（回血，封顶最大生命）。
static func _do_block(state: BattleState, action: Dictionary, events: Array) -> String:
	var head := _head_mage(state)
	if head == null:
		return "pending_block"
	var actor := _i(action.get("actor", -1), -1)
	if actor != head.id:
		return "pending_block"
	var amount := _i(_args(action).get("amount", 0), 0)
	if amount < 0:
		return "bad_args"
	var cap := mini(head.charges, _i((state.pending_block[0] as Dictionary).get("damage", 0), 0))
	if amount > cap:
		return "bad_args"
	if amount > 0:
		head.charges -= amount
		head.hp = mini(head.hp + amount, head.max_hp())
		events.append({"type": "blocked", "unit": actor, "amount": amount})
	state.pending_block.pop_front()
	return ""


## 跳过抵消（法师方选择不消耗○）。
static func _do_skip_block(state: BattleState, action: Dictionary, events: Array) -> String:
	var head := _head_mage(state)
	if head == null:
		return "pending_block"
	if _i(action.get("actor", -1), -1) != head.id:
		return "pending_block"
	state.pending_block.pop_front()
	return ""


## 有待 surge 响应时，下一个动作必须是攻击方的 surge / skip_surge。
## 攻击方就是当前玩家（surge 是攻击的追加），校验 current_player。
static func _precheck_surge(state: BattleState, action: Dictionary) -> String:
	if _i(action.get("seq", -1), -1) != state.next_seq:
		return "seq_out_of_order"
	if state.game_over or state.phase != BattleState.Phase.ACTION:
		return "not_action_phase"
	var atype := str(action.get("type", ""))
	if atype != "surge" and atype != "skip_surge":
		return "pending_surge"
	var ps: Dictionary = state.pending_surge
	if ps.is_empty():
		return "pending_surge"
	if _i(action.get("actor", -1), -1) != _i(ps.get("attacker_id", -1), -1):
		return "pending_surge"
	if _i(action.get("player", -1), -1) != state.current_player:
		return "not_your_turn"
	return ""


## 魔力激荡：攻击命中后，攻击方选消耗 X 个○（+1 AP）对目标追加 X 点伤害。
static func _do_surge(state: BattleState, tm: TurnManager, action: Dictionary, events: Array) -> String:
	var ps: Dictionary = state.pending_surge
	if ps.is_empty():
		return "pending_surge"
	var actor_id := _i(action.get("actor", -1), -1)
	if actor_id != _i(ps.get("attacker_id", -1), -1):
		return "pending_surge"
	var amount := _i(_args(action).get("amount", 0), 0)
	if amount < 0:
		return "bad_args"
	var actor: UnitInstance = state.units.get(actor_id)
	var target: UnitInstance = state.units.get(_i(ps.get("target_id", -1), -1))
	if amount > 0:
		if tm.current_action_points() <= 0:
			return "no_action_points"
		if actor == null or not actor.is_alive() or amount > actor.charges:
			return "bad_args"
		if target == null or not target.is_alive():
			return "bad_args"
		tm.spend_action_point()
		actor.charges -= amount
		var before: Array = state.units.keys()
		Rules.deal_damage(state, target, amount, actor.owner)
		events.append({"type": "surged", "unit": actor_id, "amount": amount})
		_append_deaths(state, before, actor, events)
	state.pending_surge = {}
	return ""


## 跳过魔力激荡（攻击方不追加伤害）。
static func _do_skip_surge(state: BattleState, action: Dictionary, events: Array) -> String:
	var ps: Dictionary = state.pending_surge
	if ps.is_empty():
		return "pending_surge"
	if _i(action.get("actor", -1), -1) != _i(ps.get("attacker_id", -1), -1):
		return "pending_surge"
	state.pending_surge = {}
	return ""


## 动作前的血量快照：id -> [实例, hp]。事件补全只读它，不改状态。
static func _hp_snapshot(state: BattleState) -> Dictionary:
	var snap := {}
	for id in state.units:
		var inst: UnitInstance = state.units[id]
		snap[id] = [inst, inst.hp]
	return snap


## 间接伤害（引燃 / 燃烧弹波及 / 践踏 / 震地波 / 流血等）规则层已经结算，
## 但没有对应的 damaged 事件，表现层就看不到伤害。这里按血量差补发：
## 已有 damaged 事件的目标不重复报；技能发动者自身的血量变化是技能代价（叶木降林），不算伤害。
## 补发的事件放在第一个 died 之前，让画面先飘字再淡出。
static func _append_indirect_damage(hp_before: Dictionary, events: Array, action: Dictionary) -> void:
	var reported := {}
	for ev in events:
		if str(ev.get("type", "")) == "damaged":
			reported[int(ev["target"])] = true
	var actor := _i(action.get("actor", -1), -1) if str(action.get("type", "")) == "skill" else -1
	var extra: Array = []
	var ids: Array = hp_before.keys()
	ids.sort()
	for id in ids:
		if reported.has(id) or id == actor:
			continue
		var inst: UnitInstance = hp_before[id][0]
		var loss: int = int(hp_before[id][1]) - maxi(inst.hp, 0)
		if loss > 0:
			extra.append({"type": "damaged", "target": id, "amount": loss, "indirect": true})
	if extra.is_empty():
		return
	var at := events.size()
	for i in events.size():
		if str(events[i].get("type", "")) == "died":
			at = i
			break
	for j in extra.size():
		events.insert(at + j, extra[j])


## 击杀奖励：消灭敌方单位 → 击杀方主将 +1○（规则在 Rules.on_unit_death 里已经加过，
## 这里补一条表现层事件，日志 / 画面才知道主将涨了 ○ —— 之前完全静默）。
## 己方单位阵亡（自爆 / 引燃波及自己人）没有奖励，按死亡快照的 owner 判断。
static func _append_kill_charges(state: BattleState, hp_before: Dictionary, events: Array) -> void:
	var extra: Array = []
	for ev in events:
		if str(ev.get("type", "")) != "died":
			continue
		var killer := int(ev.get("killer_owner", -1))
		if killer < 0 or killer >= state.players.size():
			continue
		var snap = hp_before.get(int(ev["target"]), null)
		if snap == null:
			continue
		var dead_inst: UnitInstance = snap[0]
		if dead_inst == null or dead_inst.owner == killer:
			continue
		var boss_id := int(state.players[killer].get("boss_id", -1))
		if not state.units.has(boss_id):
			continue
		extra.append({"type": "charged", "unit": boss_id, "amount": 1, "kill": true})
	if not extra.is_empty():
		events.append_array(extra)


# ---------------------------------------------------------------- 只读校验

static func _precheck(state: BattleState, action: Dictionary) -> String:
	# ① 序号：防重放与乱序
	if _i(action.get("seq", -1), -1) != state.next_seq:
		return "seq_out_of_order"
	# ② 阶段：对局结束或不在行动阶段一律拒绝
	if state.game_over or state.phase != BattleState.Phase.ACTION:
		return "not_action_phase"
	# ③ 归属
	if _i(action.get("player", -1), -1) != state.current_player:
		return "not_your_turn"
	return ""


## 解析并校验 actor。返回 [inst, error]；pass / end_turn 不传 actor，返回 [null, ""]。
static func _resolve_actor(state: BattleState, action: Dictionary) -> Array:
	var id := _i(action.get("actor", -1), -1)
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


## 动作层读外部输入的取整：只有 int / float 才转换，其余（字典 / 数组 / null / 字符串）一律给 fallback。
## 直接 `int(x)` 遇到字典或 null 会抛脚本错误，函数中途终止，序号等校验被悄悄绕过。
static func _i(v, fallback: int) -> int:
	if typeof(v) == TYPE_INT:
		return v
	if typeof(v) == TYPE_FLOAT:
		return int(v)
	return fallback


## 待抵消队列头：返回第一个「还活着」的法师实例，顺手清掉已阵亡的头。
## （例如同一次范围技能先触发响应、随后又把法师打死——阵亡法师的待抵消项直接出队。）
static func _head_mage(state: BattleState) -> UnitInstance:
	while not state.pending_block.is_empty():
		var uid := _i((state.pending_block[0] as Dictionary).get("unit_id", -1), -1)
		var inst: UnitInstance = state.units.get(uid)
		if inst != null and inst.is_alive():
			return inst
		state.pending_block.pop_front()
	return null


## 待 surge 响应的攻击方：若已阵亡/不在场则清空 pending_surge（确定性清理，避免永久阻塞后续动作）。
## 与 _head_mage 同理：pending_block 有阵亡清理、pending_surge 也要有，否则法师阵亡后对局卡死。
static func _surge_attacker(state: BattleState) -> UnitInstance:
	var ps: Dictionary = state.pending_surge
	var uid := _i(ps.get("attacker_id", -1), -1)
	var inst: UnitInstance = state.units.get(uid)
	if inst != null and inst.is_alive():
		return inst
	state.pending_surge = {}
	return null


## 动作的 args 一律当字典读；非字典视作空（技能路径会单独判错）。
static func _args(action: Dictionary) -> Dictionary:
	var a = action.get("args", {})
	if typeof(a) != TYPE_DICTIONARY:
		return {}
	return a


## 共享行动点：args.group 里的成员 id → 实例。类型不对返回 null。
static func _parse_group(state: BattleState, action: Dictionary) -> Variant:
	var raw = _args(action).get("group", [])
	if raw == null:
		return []
	if typeof(raw) != TYPE_ARRAY:
		return null
	var out: Array = []
	for v in raw:
		if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
			return null
		var id := int(v)
		if not state.units.has(id):
			return null
		var inst: UnitInstance = state.units[id]
		if not inst.is_alive():
			return null
		out.append(inst)
	return out


## 把 actor 与 args.group 校验成一支共享行动的小队。返回 Array 或 null（非法）。
static func _group_of(state: BattleState, actor: UnitInstance, action: Dictionary) -> Variant:
	var members = _parse_group(state, action)
	if members == null:
		return null
	if members.is_empty():
		return [actor]
	var g := UnitData.share_group(actor.unit_id)
	var group: Array = [actor]
	var seen := {actor.id: true}
	for m in members:
		if m.id == actor.id:
			continue
		if seen.has(m.id):
			return null   # 重复成员：否则同一单位会被位移 / 攻击两次
		seen[m.id] = true
		if g.is_empty() or UnitData.share_group(m.unit_id) != g:
			return null
		if m.owner != actor.owner or m.has_status(UnitInstance.STATUS_STUN):
			return null
		group.append(m)
	return group


# ---------------------------------------------------------------- 移动

static func _do_move(state: BattleState, tm: TurnManager, action: Dictionary, events: Array) -> String:
	var ar := _resolve_actor(state, action)
	if ar[1] != "":
		return ar[1]
	var actor: UnitInstance = ar[0]
	# 单位级闸门先于玩家级闸门：错误码要能区分「这个单位动过了」与「你没点了」
	if actor.has_moved:
		return "already_moved"
	# 共享行动点：同组本回合已付过「移动」的 AP，则这次免费
	var sgroup := UnitData.share_group(actor.unit_id)
	var move_free: bool = state.shared_paid(actor.owner, sgroup, "move")
	if not move_free and tm.current_action_points() <= 0:
		return "no_action_points"
	var to = _parse_pos(action.get("to"))
	if to == null:
		return "bad_args"
	var group = _group_of(state, actor, action)
	if group == null:
		return "invalid_group"
	for u in group:
		if u.has_moved:
			return "already_moved"
	# 共享行动点：同组单位按相同位移同时移动，落点都必须可达
	var moving := {}
	for u in group:
		moving[u.id] = true
	var delta: Vector2i = to - actor.position
	for u in group:
		var dest: Vector2i = u.position + delta
		if not HexGrid.is_in_radius(dest):
			return "unreachable"
		if not Rules.move_range(u, state, moving).has(dest):
			return "unreachable"

	# ── 校验全部通过，以下开始改状态 ──
	if not move_free:
		tm.spend_action_point()
		state.mark_shared_paid(actor.owner, sgroup, "move")
	var ids: Array = []
	for u in group:
		ids.append(u.id)
	state.shift_units(ids, delta)
	for u in group:
		var from: Vector2i = u.position - delta
		u.has_moved = true
		_record_straight_move(u, from, u.position)
		events.append({"type": "moved", "actor": u.id,
			"from": [from.x, from.y], "to": [u.position.x, u.position.y]})
	return ""


## 势不可挡：记录本回合是否沿直线移动、移动了几格、朝哪个方向。
static func _record_straight_move(unit: UnitInstance, from: Vector2i, to: Vector2i) -> void:
	var dist := HexGrid.distance(from, to)
	if dist > 0 and HexGrid.same_line(from, to):
		unit.straight_move_dist = dist
		unit.straight_move_dir = Vector2i((to.x - from.x) / dist, (to.y - from.y) / dist)
	else:
		unit.straight_move_dist = 0
		unit.straight_move_dir = Vector2i.ZERO


# ---------------------------------------------------------------- 攻击

static func _do_attack(state: BattleState, tm: TurnManager, action: Dictionary, events: Array) -> String:
	var ar := _resolve_actor(state, action)
	if ar[1] != "":
		return ar[1]
	var actor: UnitInstance = ar[0]
	if actor.attacks_this_turn >= Rules.max_attacks(actor):
		return "already_attacked"
	# 建筑（攻击力 0，如热能工厂/空间传送门）不能攻击
	if Stats.effective_attack(actor, state) <= 0:
		return "no_attack"
	# 火力覆盖：同一行动点内的第二击免费
	var sgroup := UnitData.share_group(actor.unit_id)
	var shared_free: bool = state.shared_paid(actor.owner, sgroup, "attack")
	var free_shot: bool = (actor.has_trait(UnitData.TRAIT_SUPPRESSIVE) and actor.attacks_this_turn >= 1) or shared_free
	if not free_shot and tm.current_action_points() <= 0:
		return "no_action_points"

	# ① 贯穿光束：普攻按方向直线结算（args.dir）
	if actor.has_trait(UnitData.TRAIT_PIERCE_LASER):
		return _do_pierce_attack(state, tm, actor, action, events, free_shot)
	# ② 连续速射：args.mode = "rapid"，args.split 宣告每目标的骰数
	if actor.has_trait(UnitData.TRAIT_RAPID_FIRE) and str(_args(action).get("mode", "")) == "rapid":
		return _do_rapid_attack(state, tm, actor, action, events, free_shot)

	# ③ 普通攻击（可带同组单位同时攻击同一目标）
	var group = _group_of(state, actor, action)
	if group == null:
		return "invalid_group"
	var tid := _i(action.get("target", -1), -1)
	if not state.units.has(tid):
		return "invalid_target"
	var target: UnitInstance = state.units[tid]
	if not target.is_alive():
		return "invalid_target"
	for u in group:
		# 发起者已由 max_attacks 计数器把关（火力覆盖允许两击），同伴仍按 has_attacked 判
		if u.id != actor.id and u.has_attacked:
			return "already_attacked"
		# attack_range 已排除友军 / 隐匿 / 视线外 / 晕眩，不要重复实现
		if not Rules.attack_range(u, state).has(target.position):
			return "invalid_target"
	var push = null
	var raw_push = _args(action).get("push_dir")
	if raw_push != null:
		if not actor.has_trait(UnitData.TRAIT_UNSTOPPABLE):
			return "bad_args"
		push = _parse_pos(raw_push)
		if push == null or HexGrid.DIRECTIONS.find(push) == -1:
			return "bad_args"
		# 卡面「远离剑甲龙的任意方向」：落点必须比现在离攻击者更远
		if HexGrid.distance(actor.position, target.position + push) <= HexGrid.distance(actor.position, target.position):
			return "bad_args"
	# ── 校验全部通过，以下开始改状态 ──
	if not free_shot:
		tm.spend_action_point()
		state.mark_shared_paid(actor.owner, sgroup, "attack")
	var before: Array = state.units.keys()
	var last_hits := 0
	for u in group:
		if not target.is_alive():
			break
		var bonus := Rules.unstoppable_bonus(u, target)
		var r: Dictionary = Rules.resolve_attack(u, target, state, bonus, group.size() > 1)
		last_hits = r["hits"]
		Rules.mark_attacked(u, target)
		events.append({"type": "dice", "unit": u.id,
			"dice": r["dice"], "hits": r["hits"], "charges": r["charges"]})
		if r.has("advantage"):
			events[-1]["advantage"] = true
			events[-1]["first"] = r["first"]
			events[-1]["second"] = r["second"]
		events.append({"type": "damaged", "target": target.id, "amount": r["hits"], "actual": r["actual"], "reduced": r["reduced"], "aura": r["aura"]})
		if r["charges"] > 0:
			events.append({"type": "charged", "unit": u.id, "amount": r["charges"]})
		# 势不可挡：命中后可以把目标推开一格
		if push != null and r["hits"] > 0 and target.is_alive():
			_push_target(state, target, push, events)
	# 魔力激荡：法师攻击命中后，进入「待 surge」响应（攻击方选消耗几○追加伤害，耗 1 AP）
	if actor.has_trait(UnitData.TRAIT_ORB) and actor.charges > 0 and target.is_alive() and last_hits > 0 \
			and tm.current_action_points() > 0:
		state.pending_surge = {"attacker_id": actor.id, "target_id": target.id}
	_append_deaths(state, before, actor, events)
	return ""


## 贯穿光束：方向上的所有单位（不分敌我）用同一组骰面分别结算。
static func _do_pierce_attack(state: BattleState, tm: TurnManager, actor: UnitInstance,
		action: Dictionary, events: Array, free_shot: bool) -> String:
	var dir = _parse_pos(_args(action).get("dir"))
	if dir == null or HexGrid.DIRECTIONS.find(dir) == -1:
		return "bad_args"
	# 直线上至少要有一个「可命中」的敌方单位，否则这刀空挥（攻击必须有目标）。
	# 己方单位构成视线阻挡，光束不能穿过它，所以只认第一个遇到的己方单位之前的敌方。
	var has_target := false
	for dist in range(1, Stats.effective_range(actor, state) + 1):
		var c: Vector2i = actor.position + dir * dist
		if not HexGrid.is_in_radius(c):
			break
		var lu: UnitInstance = state.get_unit_at(c)
		if lu != null and lu.owner == actor.owner:
			break   # 己方单位阻挡视线
		if lu != null and lu.owner != actor.owner:
			has_target = true
			break
	if not has_target:
		return "invalid_target"

	# ── 校验通过 ──
	if not free_shot:
		tm.spend_action_point()
	var before: Array = state.units.keys()
	var r: Dictionary = Rules.line_attack(actor, dir, state)
	actor.attacks_this_turn += 1
	actor.has_attacked = true
	events.append({"type": "dice", "unit": actor.id, "dice": r["dice"],
		"hits": -1, "charges": r["charges"]})
	if r.has("advantage"):
		events[-1]["advantage"] = true
		events[-1]["first"] = r["first"]
		events[-1]["second"] = r["second"]
	for item in r["results"]:
		events.append({"type": "damaged", "target": item["target_id"], "amount": item["hits"], "actual": item["actual"], "reduced": item["reduced"], "aura": item["aura"]})
	_append_deaths(state, before, actor, events)
	return ""


## 连续速射：攻击距离 -1、攻击力 +1，掷骰前把总骰数分配给不同目标。
## args.split = [{"target": id, "dice": n}, ...]，骰数之和必须等于 攻击力+1。
static func _do_rapid_attack(state: BattleState, tm: TurnManager, actor: UnitInstance,
		action: Dictionary, events: Array, free_shot: bool) -> String:
	var raw = _args(action).get("split")
	if typeof(raw) != TYPE_ARRAY or raw.is_empty():
		return "bad_args"
	var max_range := Stats.effective_range(actor, state) - 1   # 速射：攻击距离 -1
	if max_range < 1:
		return "invalid_target"
	var total := Stats.effective_attack(actor, state) + 1      # 速射：攻击力 +1
	var entries: Array = []
	var sum := 0
	for item in raw:
		if typeof(item) != TYPE_DICTIONARY:
			return "bad_args"
		var tid := _i(item.get("target", -1), -1)
		var n := _i(item.get("dice", 0), 0)
		if n <= 0:
			return "bad_args"
		if not state.units.has(tid):
			return "invalid_target"
		var t: UnitInstance = state.units[tid]
		if not t.is_alive() or t.owner == actor.owner:
			return "invalid_target"
		if not Rules.attack_range(actor, state, max_range).has(t.position):
			return "invalid_target"
		entries.append([t, n])
		sum += n
	if sum != total:
		return "bad_args"

	# ── 校验通过 ──
	if not free_shot:
		tm.spend_action_point()
	var before: Array = state.units.keys()
	# 隐匿的优势：整组骰掷两遍，比的是「按宣告分配后」的总命中
	var adv: Dictionary = {}
	var dice: Array = Rules.roll_attack(actor, total, state, func(d: Array) -> int:
		var total_hits := 0
		var at := 0
		for pair in entries:
			var part: Array = d.slice(at, at + int(pair[1]))
			at += int(pair[1])
			total_hits += int(Combat.resolve_dice(part, (pair[0] as UnitInstance).color())["hits"])
		return total_hits, adv)
	actor.attacks_this_turn += 1
	actor.has_attacked = true
	var idx := 0
	var first_dice := true
	for pair in entries:
		var t: UnitInstance = pair[0]
		var n: int = pair[1]
		var slice: Array = dice.slice(idx, idx + n)
		idx += n
		if not t.is_alive():
			continue
		actor.attacked_targets.append(t.id)
		var r: Dictionary = Rules.resolve_assigned(actor, t, state, slice)
		events.append({"type": "dice", "unit": actor.id, "dice": slice,
			"hits": r["hits"], "charges": r["charges"]})
		if adv.has("advantage") and first_dice:
			events[-1]["advantage"] = true
			events[-1]["first"] = adv["first"]
			events[-1]["second"] = adv["second"]
			first_dice = false
		events.append({"type": "damaged", "target": t.id, "amount": r["hits"], "actual": r["actual"], "reduced": r["reduced"], "aura": r["aura"]})
	_append_deaths(state, before, actor, events)
	return ""


static func _push_target(state: BattleState, target: UnitInstance, dir: Vector2i, events: Array) -> void:
	var to: Vector2i = target.position + dir
	if not HexGrid.is_in_radius(to) or state.has_unit_at(to):
		return
	var from: Vector2i = target.position
	state.move_unit(target.id, to)
	events.append({"type": "pushed", "unit": target.id,
		"from": [from.x, from.y], "to": [to.x, to.y]})


## 任何动作造成的阵亡都补 died 事件（燃烧弹 / 引燃 / 连锁都在规则层内部结算）。
static func _append_deaths(state: BattleState, before: Array, actor: UnitInstance, events: Array) -> void:
	for id in before:
		if not state.units.has(id):
			events.append({"type": "died", "target": id, "killer_owner": actor.owner})


# ---------------------------------------------------------------- 技能

## 技能：四套闸门（归属 → 名额 → AP → can_use）全部前置，
## 技能自身的参数校验由 Skills._apply 在改动状态前完成。
static func _do_skill(state: BattleState, tm: TurnManager, action: Dictionary, events: Array) -> String:
	var ar := _resolve_actor(state, action)
	if ar[1] != "":
		return ar[1]
	var actor: UnitInstance = ar[0]
	var skill_id := str(action.get("skill", ""))
	var group = _group_of(state, actor, action)
	if group == null:
		return "invalid_group"
	for u in group:
		if not Skills.instance_skills(u).has(skill_id):
			return "invalid_skill"
		if u.has_used_skill:
			return "already_used_skill"
	var meta: Dictionary = Skills.skill_meta(skill_id)
	var cost: int = int(meta.get("ap_cost", 1))
	# 联合作战：同组本回合已为「技能」付过 AP，则后面的同组单位免费（只有自爆迅龙组允许）
	var sgroup := UnitData.share_group(actor.unit_id)
	var skill_free: bool = state.shared_paid(actor.owner, sgroup, "skill")
	if not skill_free and tm.current_action_points() < cost:
		return "no_action_points"
	for u in group:
		if not Skills.can_use(u, skill_id):
			return "cannot_use_skill"   # 充能不足等（晕眩已在 _resolve_actor 拦掉）
	var args = _parse_skill_args(state, action.get("args", {}))
	if args == null:
		return "bad_args"

	# ── 校验全部通过 ──
	# 先执行、成功后再扣 AP：use_skill 内部保证「未生效不计费」（○ 退还、不占名额），
	# 所以失败路径连 AP 都不会动，不需要回滚。
	var before: Array = state.units.keys()
	# 多人同发：后一位失败时前一位已经生效了，所以先设检查点，失败就整体回滚。
	# 单人技能的校验都在改状态之前，不需要这笔开销。
	var cp: Dictionary = state.checkpoint() if group.size() > 1 else {}
	for u in group:
		var res: Dictionary = Skills.use_skill(u, skill_id, state, args)
		if not res.get("ok", false):
			if not cp.is_empty():
				state.rollback(cp)
			return "skill_failed"
		events.append({"type": "skill", "unit": u.id, "skill": skill_id, "result": res})
		# 攻击型技能（撕咬/引导激光等）：把技能内部发动的攻击补成 dice / damaged 事件，表现层才能显示掷骰与伤害
		var atks: Array = []
		if res.has("attack"):
			atks.append(res["attack"])
		elif res.has("attacks"):
			atks = res["attacks"]
		for atk in atks:
			events.append({"type": "dice", "unit": int(atk.get("unit", u.id)), "dice": atk.get("dice", []), "hits": int(atk.get("hits", 0)), "charges": int(atk.get("charges", 0))})
			events.append({"type": "damaged", "target": int(atk.get("target", -1)), "amount": int(atk.get("hits", 0)), "actual": int(atk.get("actual", 0)), "reduced": int(atk.get("reduced", 0)), "aura": int(atk.get("aura", 0))})
		# 固定伤害型技能（践踏 / 震地波等，不掷骰、直接 deal_damage）：把每个受击单位的伤害明细补成 damaged 事件
		for dmg in res.get("damages", []):
			events.append({"type": "damaged", "target": int(dmg.get("target", -1)), "amount": int(dmg.get("amount", 0)), "actual": int(dmg.get("actual", 0)), "reduced": int(dmg.get("reduced", 0)), "aura": int(dmg.get("aura", 0))})
		# 贯穿攻击型技能（双管齐下等，一次掷骰命中一条线上的多个单位）：每方向拼一次 dice + 每个受击单位一个 damaged
		for la in res.get("line_attacks", []):
			events.append({"type": "dice", "unit": u.id, "dice": la.get("dice", []), "hits": 0, "charges": int(la.get("charges", 0))})
			for r in la.get("results", []):
				events.append({"type": "damaged", "target": int(r.get("target_id", -1)), "amount": int(r.get("hits", 0)), "actual": int(r.get("actual", 0)), "reduced": int(r.get("reduced", 0)), "aura": int(r.get("aura", 0))})
	if not skill_free:
		tm.spend_action_points(cost)
		state.mark_shared_paid(actor.owner, sgroup, "skill")
	_append_deaths(state, before, actor, events)
	return ""


## 把线上 args 还原成技能内部用的类型：
##   - target / from / to：instance_id（int）→ 存活单位实例
##   - members：instance_id 数组 → 单位实例数组（引导激光的参战单位）
##   - dest / dir / dir1 / dir2：axial 数组 [q, r] → Vector2i
##   - amount：数字 → int
## 其余键原样透传。任何类型不对都返回 null，由调用方回 bad_args。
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
			"members":
				if typeof(v) != TYPE_ARRAY:
					return null
				var arr: Array = []
				for item in v:
					if typeof(item) != TYPE_INT and typeof(item) != TYPE_FLOAT:
						return null
					var mid := int(item)
					if not state.units.has(mid):
						return null
					var mi: UnitInstance = state.units[mid]
					if not mi.is_alive():
						return null
					arr.append(mi)
				out[key] = arr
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
	var before: Array = state.units.keys()
	before.sort()
	tm.end_action()
	events.append({"type": "turn_end", "next_player": state.current_player, "turn": state.turn_number})
	# 下一位玩家回合开始时的流血致死发生在 tm 内部，没有击杀者；补发 died，
	# 画面才有阵亡动画与音效（killer_owner = -1 不计入击杀统计）。
	for id in before:
		if not state.units.has(id):
			events.append({"type": "died", "target": id, "killer_owner": -1})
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
	# 双方主将同时阵亡 = 平局（winner=-1，结算画面有对应分支）
	var both_dead: bool = state.players.size() == 2 and not state.is_boss_alive(0) and not state.is_boss_alive(1)
	state.winner = (1 - loser) if (state.players.size() == 2 and not both_dead) else -1
	events.append({"type": "game_over", "loser": loser, "winner": state.winner})
