extends RefCounted
class_name Game
## 开局装配层（T2）：把「部署 → begin_turn → 行动循环」串成一局可玩的游戏。
##
## 这一层**只做装配，不掺规则**：
##   - 选卡与落位校验交给 `Deployment`
##   - 一切动作转给 `ActionLayer.apply_action`
##   - 快照转给 `BattleState.to_dict / from_dict`
##
## 规则层的三条硬约束在这里同样成立：本类不直接改动任何 `UnitInstance` 的运行时状态
## （除了部署阶段的初始摆放），也不接触随机数。

const BattleState = preload("res://src/core/battle_state.gd")
const TurnManager = preload("res://src/core/turn_manager.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const ActionLayer = preload("res://src/core/action_layer.gd")
const Deployment = preload("res://src/core/deployment.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const Rules = preload("res://src/core/rules.gd")
const Skills = preload("res://src/core/skills.gd")
const Stats = preload("res://src/core/stats.gd")

## 现阶段只支持 2 人对战（3/4 人与魔王模式已移出范围，见 docs/deployment.md）。
const PLAYER_COUNT := 2

var state: BattleState
var tm: TurnManager


func _init(p_state: BattleState, p_tm: TurnManager) -> void:
	state = p_state
	tm = p_tm


# ---------------------------------------------------------------- 开局

## 开一局 2 人对战。
##
## sides 是两名玩家的部署申报，顺序即座位号：
##   [{"race": "dragon",
##     "picks": ["wind_pterosaur", …],      # 卡牌 id，顺序对应 slots（标准局即固定阵容）
##     "slots": [[q, r], …]},               # 落位格，与 picks 一一对应
##    {…}]
##
## 返回 {"ok": bool, "error": String, "game": Game|null}。
## **失败时不返回半成品**：校验全部前置，构造完再一次性提交。
static func start(seed_value: int, sides: Array, quick: bool = false) -> Dictionary:
	# ① 人数：现阶段固定 2 人
	if sides.size() != PLAYER_COUNT:
		return _fail("需要 %d 名玩家的部署申报，实际 %d" % [PLAYER_COUNT, sides.size()])

	var count: int = Deployment.deploy_count(PLAYER_COUNT, quick)
	# ② 逐家校验选卡与落位（只读）
	for p in PLAYER_COUNT:
		var side = sides[p]
		if typeof(side) != TYPE_DICTIONARY:
			return _fail("玩家 %d 的部署申报不是字典" % p)
		if typeof(side.get("race")) != TYPE_STRING:
			return _fail("玩家 %d 缺少 race" % p)
		var race: String = side["race"]
		var picks = side.get("picks")
		if typeof(picks) != TYPE_ARRAY:
			return _fail("玩家 %d 的 picks 不是数组" % p)
		var slots = side.get("slots")
		if typeof(slots) != TYPE_ARRAY:
			return _fail("玩家 %d 的 slots 不是数组" % p)
		# 选卡：数量 / 种族 / 四色 / 不含主将与召唤物
		var vr: Dictionary = Deployment.validate(picks, race, count)
		if not vr["valid"]:
			return _fail("玩家 %d 选卡非法：%s" % [p, "; ".join(vr["errors"])])
		# 落位：数量 / 是否己方可选位 / 是否重复
		var cells: Array = []
		for raw in slots:
			var cell = _parse_cell(raw)
			if cell == null:
				return _fail("玩家 %d 的落位坐标非法：%s" % [p, str(raw)])
			cells.append(cell)
		var vp: Dictionary = Deployment.validate_placement(cells, PLAYER_COUNT, p, count)
		if not vp["valid"]:
			return _fail("玩家 %d 落位非法：%s" % [p, "; ".join(vp["errors"])])

	# ③ 构造：全部校验通过后才建状态，避免留下半成品
	var st := BattleState.new(seed_value)
	for p in PLAYER_COUNT:
		st.add_player(sides[p]["race"])
	for p in PLAYER_COUNT:
		var boss_cell: Vector2i = Deployment.boss_position(PLAYER_COUNT, p)
		if boss_cell == Deployment.INVALID_CELL:
			return _fail("玩家 %d 没有可用的主将位" % p)
		var boss_id := _race_boss(sides[p]["race"])
		if boss_id == "":
			return _fail("种族 %s 没有主将" % sides[p]["race"])
		st.spawn_unit(boss_id, p, boss_cell)
	for p in PLAYER_COUNT:
		var picks: Array = sides[p]["picks"]
		var slots: Array = sides[p]["slots"]
		for i in picks.size():
			var cell = _parse_cell(slots[i])
			if cell == null:
				return _fail("玩家 %d 第 %d 个落位非法" % [p, i])
			if st.has_unit_at(cell):
				return _fail("格子 (%d, %d) 已被占用" % [cell.x, cell.y])
			st.spawn_unit(str(picks[i]), p, cell)

	# ④ 进入第一位玩家的行动阶段
	var tm := TurnManager.new(st)
	tm.begin_turn()
	return {"ok": true, "error": "", "game": load("res://src/core/game.gd").new(st, tm)}


## 教程对局：小棋盘 + 每方主将 + 少量单位，绕过「四色齐全 / 标准部署位」校验。
## sides 形如 [{"race", "boss_cell", "units": [{"id", "cell"}, …]}, …]（见 Deployment.tutorial_sides）。
static func start_tutorial(seed_value: int, sides: Array) -> Dictionary:
	if sides.size() != PLAYER_COUNT:
		return _fail("教程需要 %d 名玩家，实际 %d" % [PLAYER_COUNT, sides.size()])
	var st := BattleState.new(seed_value)
	for p in PLAYER_COUNT:
		var side = sides[p]
		if typeof(side.get("race")) != TYPE_STRING:
			return _fail("玩家 %d 缺少 race" % p)
		st.add_player(side["race"])
	for p in PLAYER_COUNT:
		var side = sides[p]
		var boss_cell = _parse_cell(side.get("boss_cell"))
		if boss_cell == null:
			return _fail("玩家 %d 主将位非法" % p)
		var boss_id := _race_boss(side["race"])
		if boss_id == "":
			return _fail("种族 %s 没有主将" % side["race"])
		if st.has_unit_at(boss_cell):
			return _fail("主将位 (%d, %d) 已被占用" % [boss_cell.x, boss_cell.y])
		st.spawn_unit(boss_id, p, boss_cell)
		for u in side.get("units", []):
			var cell = _parse_cell(u.get("cell"))
			if cell == null:
				return _fail("玩家 %d 单位位非法" % p)
			if st.has_unit_at(cell):
				return _fail("格子 (%d, %d) 已被占用" % [cell.x, cell.y])
			st.spawn_unit(str(u.get("id")), p, cell)
	var tm := TurnManager.new(st)
	tm.begin_turn()
	return {"ok": true, "error": "", "game": load("res://src/core/game.gd").new(st, tm)}


## 该种族的主将卡牌 id。
static func _race_boss(race: String) -> String:
	for id in UnitData.UNITS:
		var u: Dictionary = UnitData.UNITS[id]
		if u.get("is_boss", false) and u["race"] == race:
			return id
	return ""


## 落位坐标：线上是 [q, r] 数组，也接受 Vector2i（本地调用方便）。
## 其他类型一律 null。
static func _parse_cell(raw) -> Variant:
	if raw is Vector2i:
		return raw
	if typeof(raw) != TYPE_ARRAY:
		return null
	var a: Array = raw
	if a.size() != 2:
		return null
	for i in 2:
		if typeof(a[i]) != TYPE_INT and typeof(a[i]) != TYPE_FLOAT:
			return null
	return Vector2i(int(a[0]), int(a[1]))


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "error": msg, "game": null}


# ---------------------------------------------------------------- 对局操作

## 执行一条动作。直接转给动作层——装配层不重复实现任何校验。
func apply(action: Dictionary) -> Dictionary:
	return ActionLayer.apply_action(state, tm, action)


## 当前对局的完整快照（含 rng 状态与 _next_id）。
func snapshot() -> Dictionary:
	return state.to_dict()


func to_json() -> String:
	return state.to_json()


## 从快照恢复一局。快照非法返回 null。
## 恢复后 `tm` 重新绑定到 state，玩家可以接着提交动作。
static func from_snapshot(snap) -> Game:
	if typeof(snap) != TYPE_DICTIONARY:
		return null
	var st: BattleState = BattleState.from_dict(snap)
	if st == null:
		return null
	return load("res://src/core/game.gd").new(st, TurnManager.new(st))


static func from_json(text: String) -> Game:
	var st: BattleState = BattleState.from_json(text)
	if st == null:
		return null
	return load("res://src/core/game.gd").new(st, TurnManager.new(st))


# ---------------------------------------------------------------- 查询（给表现层 / AI 用）

## 当前玩家可用的动作清单快照，供 UI 高亮与 AI 枚举。
## 纯查询：不消耗 RNG、不改状态。
func available_for(unit_id: int) -> Dictionary:
	var out := {"move": [], "attack": [], "skill": []}
	if state.game_over or state.phase != BattleState.Phase.ACTION:
		return out
	if not state.units.has(unit_id):
		return out
	var u: UnitInstance = state.units[unit_id]
	if u.owner != state.current_player or u.has_status(UnitInstance.STATUS_STUN):
		return out
	if not u.has_moved and (tm.current_action_points() > 0 \
			or state.shared_paid(u.owner, UnitData.share_group(u.unit_id), "move")):
		for cell in Rules.move_range(u, state).keys():
			out["move"].append([cell.x, cell.y])
	# 攻击变体多，这里只报「能打到的目标」，具体的 dir/split 由调用方按特性决定
	if can_attack(u):
		for cell in Rules.attack_range(u, state).keys():
			var t: UnitInstance = state.get_unit_at(cell)
			if t != null:
				out["attack"].append(t.id)
	for sid in Skills.instance_skills(u):
		if Skills.can_use(u, sid):
			out["skill"].append(sid)
	return out


## 协同攻击（群狼共舞 + 狂暴嗜血）：当前玩家每个敌方目标 → 现在能一起打它的狼灵 id（升序）。
## 只含「打得到该目标、本回合还没攻击、未晕眩」的狼；行动点不足且本回合没付过共享点则返回空。
## 纯查询：不消耗 RNG、不改状态。
func pack_attack_options() -> Dictionary:
	var out := {}
	if state.game_over or state.phase != BattleState.Phase.ACTION:
		return out
	var me: int = state.current_player
	var wolves: Array = []
	for id in state.units.keys():
		var u: UnitInstance = state.units[id]
		if u.owner == me and u.has_trait(UnitData.TRAIT_BLOODLUST) and not u.has_attacked and can_attack(u):
			wolves.append(u)
	wolves.sort_custom(func(a, b): return a.id < b.id)
	for w in wolves:
		for cell in Rules.attack_range(w, state).keys():
			var t: UnitInstance = state.get_unit_at(cell)
			if t == null or t.owner == me:
				continue
			if not out.has(t.id):
				out[t.id] = []
			(out[t.id] as Array).append(w.id)
	return out


## 该单位现在还能不能再打一次。与 `ActionLayer._do_attack` 的闸门保持同一口径：
## 火力覆盖允许 2 次，且第 2 次在同一 AP 内免费。
func can_attack(u: UnitInstance) -> bool:
	if u.has_status(UnitInstance.STATUS_STUN):
		return false
	if Stats.effective_attack(u, state) <= 0:
		return false   # 建筑（攻击力 0，如热能工厂/空间传送门）不能攻击
	if u.attacks_this_turn >= Rules.max_attacks(u):
		return false
	var free_shot: bool = (u.has_trait(UnitData.TRAIT_SUPPRESSIVE) and u.attacks_this_turn >= 1) \
		or state.shared_paid(u.owner, UnitData.share_group(u.unit_id), "attack")
	return free_shot or tm.current_action_points() > 0
