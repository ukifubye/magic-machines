extends SceneTree
## 贪心 AI（`src/ai/battle_ai.gd`）验收：
##   ① 出招合法（全部经 ActionLayer）；② 同种子同局面决策完全一致；
##   ③ 有一击必杀时优先打它；④ 整局连打不卡死、不产生非法动作。
## 运行：godot --headless --path . --script res://tests/test_ai.gd

const Game = preload("res://src/core/game.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")
const BattleState = preload("res://src/core/battle_state.gd")
const BattleAI = preload("res://src/ai/battle_ai.gd")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	_basic()
	_determinism()
	_kill_preference()
	_attack_over_move()
	_skills()
	_skills_in_self_play()
	_play_until_game_over()
	_report()


# ---------------------------------------------------------------- 用例

func _basic() -> void:
	var g = _mk(7)
	var a: Dictionary = BattleAI.next_action(g)
	_ok(not a.is_empty(), "开局能给出动作")
	_ok(a.has("type"), "动作带 type")
	a["seq"] = g.state.next_seq
	a["player"] = g.state.current_player
	var r: Dictionary = g.apply(a)
	_ok(r["ok"], "首条动作合法（%s）" % str(r["error"]))
	_ok(r["events"] is Array, "返回事件数组")


func _determinism() -> void:
	var g1 = _mk(11)
	var g2 = _mk(11)
	var s1: Array = BattleAI.play_turn(g1)
	var s2: Array = BattleAI.play_turn(g2)
	_ok(s1.size() > 0, "AI 打完了一整个回合")
	_ok(_deep_eq(s1, s2), "同种子下动作序列一致")
	_ok(g1.to_json() == g2.to_json(), "同种子下局面快照一致")
	_ok(str(s1[s1.size() - 1]["type"]) == "end_turn", "回合以 end_turn 收尾")
	_ok(g1.state.current_player == 1, "打完轮到对手")


func _kill_preference() -> void:
	var g = _mk(5)
	var st: BattleState = g.state
	# 找一个不走贯穿的己方单位，把某个敌人挪到它旁边并打成 1 血
	var attacker = null
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var u = st.units[id]
		if u.owner == 0 and u.is_alive() and not u.has_trait(UnitData.TRAIT_PIERCE_LASER):
			attacker = u
			break
	_ok(attacker != null, "找到普通攻击单位")
	if attacker == null:
		return

	var spot = null
	for c in HexGrid.neighbours(attacker.position):
		if HexGrid.is_in_radius(c) and not st.has_unit_at(c):
			spot = c
			break
	_ok(spot != null, "身边有空格可以放目标")
	if spot == null:
		return

	var victim = null
	for id in ids:
		var u = st.units[id]
		if u.owner == 1 and u.is_alive() and not u.is_boss():
			victim = u
			break
	_ok(victim != null, "找到一个敌方普通单位")
	if victim == null:
		return

	st.move_unit(victim.id, spot)
	victim.hp = 1

	var a: Dictionary = BattleAI.next_action(g)
	_ok(str(a.get("type", "")) == "attack", "残血目标在侧翼时选择攻击")
	_ok(int(a.get("target", -1)) == victim.id, "优先打能一击必杀的目标")


func _attack_over_move() -> void:
	var g = _mk(13)
	# 让双方直接贴脸：先跑一轮 AI，再找是否存在任何可攻击目标
	BattleAI.play_turn(g)          # 0 号回合结束
	BattleAI.play_turn(g)          # 1 号回合结束
	var st: BattleState = g.state
	var any_attack := false
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		if st.units[id].owner == st.current_player:
			if not g.available_for(id)["attack"].is_empty():
				any_attack = true
	if any_attack:
		_ok(str(BattleAI.next_action(g)["type"]) == "attack", "有攻击机会时不移动")


## 技能策略：治疗要落在残血的人身上，召唤 / 鼓舞要真的给出动作。
func _skills() -> void:
	# ① 治疗：圣武士残血时优先治自己
	var g = _mk(17)
	_end_turn(g, 0)
	var st: BattleState = g.state
	var paladin = _find_unit(st, 1, "dark_elf_paladin")
	_ok(paladin != null, "找到暗精灵圣武士")
	if paladin != null:
		paladin.charges = 3
		paladin.hp = 1
		# 全局竞价里「变熊」等技能可能分更高，所以这里验证治疗策略本身
		var heal: Dictionary = BattleAI._skill_candidate(st, paladin, "paladin_heal")
		_ok(not heal.is_empty(), "残血时圣光疗愈可用")
		if not heal.is_empty():
			_ok(int(heal["action"]["args"]["target"]) == paladin.id, "治疗目标选残血的自己")
		var a: Dictionary = BattleAI.next_action(g)
		_ok(str(a.get("type", "")) == "skill", "有技能可放时优先用技能（实际 %s）" % str(a))

	# ② 召唤：德鲁伊有充能且身边有空位
	g = _mk(19)
	_end_turn(g, 0)
	st = g.state
	var druid = _find_unit(st, 1, "druid")
	_ok(druid != null, "找到德鲁伊")
	if druid != null:
		druid.charges = 3
		var cand: Dictionary = BattleAI._skill_candidate(st, druid, "druid_summon")
		_ok(not cand.is_empty(), "德鲁伊能召唤")
		if not cand.is_empty():
			_ok(int(cand["action"]["args"]["amount"]) == 1, "召唤数量取 1")

	# ③ 鼓舞之歌：女王 3 格内友军够多时可用
	var queen = _find_unit(st, 1, "elf_queen")
	_ok(queen != null, "找到精灵女王")
	if queen != null:
		queen.charges = 3
		var cand2: Dictionary = BattleAI._skill_candidate(st, queen, "queen_inspire_song")
		_ok(not cand2.is_empty(), "女王周围友军 ≥2 时可用鼓舞之歌")
		if not cand2.is_empty():
			_ok(str(cand2["action"]["skill"]) == "queen_inspire_song", "技能 id 正确")
			_ok(float(cand2["score"]) > 0.0, "技能有正分")


## 真实自博弈里确实会用到技能（不是只有单测能触发）。
func _skills_in_self_play() -> void:
	var used := 0
	for seed_value in [3, 5, 9, 11]:
		var g = _mk(seed_value)
		var plies := 0
		while not g.state.game_over and plies < 40:
			plies += 1
			for a in BattleAI.play_turn(g):
				if str(a["type"]) == "skill":
					used += 1
	_ok(used > 0, "自博弈中确实用到了技能（%d 次）" % used)


## 连打 60 个回合：每一步都必须合法，且不能卡死（不会连续空转）。
func _play_until_game_over() -> void:
	for seed_value in [3, 5, 9]:
		var g = _mk(seed_value)
		var plies := 0
		var stuck := 0
		var bad := false
		while not g.state.game_over and plies < 60:
			plies += 1
			var before_player: int = g.state.current_player
			var applied: Array = BattleAI.play_turn(g)
			if applied.is_empty():
				bad = true
				break
			var last: Dictionary = applied[applied.size() - 1]
			if str(last["type"]) != "end_turn" and not g.state.game_over:
				bad = true
				break
			if g.state.current_player == before_player and not g.state.game_over:
				stuck += 1
			else:
				stuck = 0
			if stuck >= 2:
				bad = true
				break
		_ok(not bad, "种子 %d：%d 个回合内没有非法动作 / 卡死" % [seed_value, plies])
		_ok(plies > 1, "种子 %d：至少打过一个完整回合" % seed_value)


# ---------------------------------------------------------------- 工具

func _mk(seed_value: int):
	var sides: Array = [
		{"race": UnitData.RACE_DRAGON,
			"picks": Deployment.default_lineup(UnitData.RACE_DRAGON),
			"slots": _slots(0)},
		{"race": UnitData.RACE_ELF,
			"picks": Deployment.default_lineup(UnitData.RACE_ELF),
			"slots": _slots(1)},
	]
	var r: Dictionary = Game.start(seed_value, sides)
	if not r["ok"]:
		push_error("开局失败：" + str(r["error"]))
		return null
	return r["game"]


func _slots(seat: int) -> Array:
	var out: Array = []
	for cell in Deployment.deploy_slots(2, seat):
		out.append([cell.x, cell.y])
	return out


## 让指定玩家结束回合（AI 用例里用它把回合交到玩家 1 手上）。
func _end_turn(g, player: int) -> void:
	var r: Dictionary = g.apply({"seq": g.state.next_seq, "player": player, "type": "end_turn"})
	_ok(r["ok"], "结束玩家 %d 的回合" % player)


func _find_unit(st, owner: int, unit_id: String):
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var u = st.units[id]
		if u.owner == owner and u.unit_id == unit_id:
			return u
	return null


func _deep_eq(a, b) -> bool:
	match typeof(a):
		TYPE_DICTIONARY:
			if a.size() != b.size():
				return false
			for k in a:
				if not b.has(k) or not _deep_eq(a[k], b[k]):
					return false
			return true
		TYPE_ARRAY:
			if a.size() != b.size():
				return false
			for i in a.size():
				if not _deep_eq(a[i], b[i]):
					return false
			return true
		_:
			return a == b


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append(msg)


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("AI 全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
