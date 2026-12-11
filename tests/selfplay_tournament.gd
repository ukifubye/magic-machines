extends SceneTree

# 临时脚本：AI v3 自博弈平衡统计（跑完即删，不进版本库）

func _init() -> void:
	var N := 40
	var dragon := 0
	var elf := 0
	var undecided := 0
	var turns_total := 0
	var finished := 0

	for i in range(N):
		var g = _make_game(i + 101)
		if g == null:
			undecided += 1
			continue
		var plies := 0
		while not g.state.game_over and plies < 120:
			plies += 1
			var applied: Array = BattleAI.play_turn(g)
			if applied.is_empty():
				undecided += 1
				break
		if g.state.game_over:
			finished += 1
			turns_total += plies
			if g.state.winner == 0:
				dragon += 1
			elif g.state.winner == 1:
				elf += 1
			else:
				undecided += 1
		else:
			undecided += 1

	print("")
	print("=== AI v3 自博弈 %d 局 ===" % N)
	print("龙族(玩家0) 胜：%d 局" % dragon)
	print("精灵(玩家1) 胜：%d 局" % elf)
	print("未分胜负/超时：%d 局" % undecided)
	if finished > 0:
		print("平均回合数：%.1f（已分胜负 %d 局）" % [float(turns_total) / float(finished), finished])
	quit(0)


func _make_game(seed_value: int):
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
		return null
	return r["game"]


func _slots(seat: int) -> Array:
	var out: Array = []
	for cell in Deployment.deploy_slots(2, seat):
		out.append([cell.x, cell.y])
	return out
