extends RefCounted
class_name BattleAI
## 贪心 AI（v1）：只走公开接口，本类不做任何规则判定。
##
## 合法性全部来自 `Game.available_for()` 与 `ActionLayer.apply_action()`——
## AI 只负责「挑一个看起来最好的动作」，被拒时会停下而不是硬改状态。
##
## 每次只出一条动作；调用方 apply 之后重新询问（局面变了，旧结论作废）。
## 决策顺序：
##   ① 能打就打：一击必杀 > 打主将 > 伤害高 > 目标残血
##   ② 打不到就靠近：往最近敌人方向走，且必须**严格缩短**距离
##   ③ 都不行 → end_turn
##
## 技能暂不参与（v1 只做 move / attack / end_turn），见 `docs/todo.md`。
##
## 确定性：单位按 id 升序、目标按 id 升序、格子按 (q, r) 排序；
## 本类不调用任何随机数，骰子只在 `apply_action` 内部走 `state.rng`。

const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const Stats = preload("res://src/core/stats.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")

## 一击必杀的权重，必须压过任何普通攻击的收益。
const KILL_BONUS := 1000.0
const BOSS_BONUS := 120.0
## 单回合动作数上限：防止任何情况下死循环（规则上 3 AP 用不到这个数）。
const MAX_ACTIONS_PER_TURN := 40


## 返回下一步动作（**不含** seq / player，由调用方补齐）。
## 无棋可走时返回 `{"type": "end_turn"}`；对局已结束时返回空字典。
static func next_action(game, player: int = -1) -> Dictionary:
	var st: BattleState = game.state
	if st.game_over or st.phase != BattleState.Phase.ACTION:
		return {}
	var p := player if player >= 0 else int(st.current_player)
	var ids := _own_ids(st, p)
	if ids.is_empty():
		return {"type": "end_turn"}

	# ① 攻击优先
	var best: Dictionary = {}
	var best_score := -1.0
	for uid in ids:
		var u: UnitInstance = st.units[uid]
		var avail: Dictionary = game.available_for(uid)
		var targets: Array = avail["attack"].duplicate()
		targets.sort()          # available_for 的字典序不可靠，排序保证确定性
		for tid in targets:
			if not st.units.has(tid):
				continue
			var t: UnitInstance = st.units[tid]
			var score := _attack_score(u, t, st)
			if score > best_score:
				best_score = score
				best = _attack_action(u, t)
	if not best.is_empty():
		return best

	# ② 靠近敌人
	var mv := _best_move(game, st, ids)
	if not mv.is_empty():
		return mv

	# ③ 收工
	return {"type": "end_turn"}


## 把当前玩家的整个回合打完（含 end_turn），返回实际执行的动作序列。
## 供无头测试与「AI 托管」使用；场景里为了逐条播放动画，走的是自己的一步循环。
static func play_turn(game) -> Array:
	var applied: Array = []
	var guard := 0
	while guard < MAX_ACTIONS_PER_TURN:
		guard += 1
		var st: BattleState = game.state
		if st.game_over or st.phase != BattleState.Phase.ACTION:
			break
		var a := next_action(game)
		if a.is_empty():
			break
		a["seq"] = st.next_seq
		a["player"] = st.current_player
		var r: Dictionary = game.apply(a)
		if not r["ok"]:
			# 走到了这里说明 AI 与动作层口径不一致，是缺陷；不要重试，直接停手。
			push_error("AI 动作被拒：%s → %s" % [str(a), str(r["error"])])
			break
		applied.append(a)
		if str(a["type"]) == "end_turn":
			break
	return applied


# ---------------------------------------------------------------- 打分

static func _attack_score(attacker: UnitInstance, target: UnitInstance, st: BattleState) -> float:
	var dmg := float(Stats.effective_attack(attacker, st))
	var red: Dictionary = Stats.damage_reduction(st, target)
	dmg = maxf(dmg - float(red.get("red", 0)), 0.0)
	# 基础分：伤害为主，残血目标略微优先
	var score := dmg * 10.0 + (100.0 - float(target.hp)) / 10.0
	if dmg >= float(target.hp):
		score += KILL_BONUS
	if target.is_boss():
		score += BOSS_BONUS
	return score


static func _attack_action(attacker: UnitInstance, target: UnitInstance) -> Dictionary:
	# 贯穿单位不是「点目标」而是「点方向」，否则动作层会按普通攻击解析而报错
	if attacker.has_trait(UnitData.TRAIT_PIERCE_LASER):
		var d := _dir_towards(attacker.position, target.position)
		return {"type": "attack", "actor": attacker.id, "args": {"dir": [d.x, d.y]}}
	return {"type": "attack", "actor": attacker.id, "target": target.id}


# ---------------------------------------------------------------- 移动

static func _best_move(game, st: BattleState, ids: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_gain := 0          # 必须严格缩短距离才值得花 1 AP
	for uid in ids:
		var u: UnitInstance = st.units[uid]
		var cur := _nearest_enemy_distance(st, u.owner, u.position)
		if cur <= 1:
			# 贴脸了还打不到，通常是 AP 用完 / 本回合已攻击，再挪没有意义
			continue
		var cells: Array = game.available_for(uid)["move"].duplicate()
		cells.sort_custom(_cell_less)
		for raw in cells:
			var c := Vector2i(int(raw[0]), int(raw[1]))
			var gain: int = cur - _nearest_enemy_distance(st, u.owner, c)
			if gain > best_gain:
				best_gain = gain
				best = {"type": "move", "actor": uid, "to": [c.x, c.y]}
	return best


static func _cell_less(a, b) -> bool:
	var ca := Vector2i(int(a[0]), int(a[1]))
	var cb := Vector2i(int(b[0]), int(b[1]))
	if ca.x != cb.x:
		return ca.x < cb.x
	return ca.y < cb.y


## 到最近敌人的格距；没有敌人时返回一个大数（让「靠近」自然失效）。
static func _nearest_enemy_distance(st: BattleState, owner: int, pos: Vector2i) -> int:
	var best := 1 << 20
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var u: UnitInstance = st.units[id]
		if u.owner == owner or not u.is_alive():
			continue
		var d := HexGrid.distance(pos, u.position)
		if d < best:
			best = d
	return best


static func _dir_towards(origin: Vector2i, target: Vector2i) -> Vector2i:
	var delta: Vector2i = target - origin
	var dist: int = maxi(absi(delta.x), absi(delta.y))
	if dist == 0:
		return Vector2i.ZERO
	return Vector2i(delta.x / dist, delta.y / dist)


static func _own_ids(st: BattleState, owner: int) -> Array:
	var out: Array = []
	for id in st.units.keys():
		var u: UnitInstance = st.units[id]
		if u.owner == owner and u.is_alive():
			out.append(int(id))
	out.sort()
	return out
