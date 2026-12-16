extends SceneTree
## AI 阵型消融：两个座位顺序（龙先手 / 精灵先手）各 40 局，合并看龙族胜率。
## 只有这样才能把「先手优势」和「阵型强弱」分开。
## 运行：godot --headless --path . --script res://tests/selfplay_ablation.gd

const SEEDS := 40
const MAX_PLIES := 120


func _init() -> void:
	print("")
	print("=== AI 阵型消融（每组 %d 局：龙先手 %d + 精灵先手 %d）===" % [SEEDS * 2, SEEDS, SEEDS])
	_run("v4 阵型全开", {})
	_run("关 formation（全员往最近敌人走）", {"formation": true})
	_run("只关 defender（精灵单位进攻）", {"defender": true})
	_run("只关 queen（女王进攻）", {"queen": true})
	_run("关 boss_follow（龙王单骑突进）", {"boss_follow": true})
	_run("关 formation + boss_follow", {"formation": true, "boss_follow": true})
	print("")
	quit(0)


func _run(label: String, features: Dictionary) -> void:
	BattleAI.disabled_features = features
	var dragon_first := _play(true)
	var elf_first := _play(false)
	var dragon_wins: int = dragon_first[0] + elf_first[0]
	var total: int = dragon_first[0] + dragon_first[1] + elf_first[0] + elf_first[1]
	print("%-34s 龙 %2d : 精灵 %2d（龙胜率 %3d%%）| 龙先手 %2d:%2d · 精灵先手 %2d:%2d | 均 %.0f 回合" % [
		label, dragon_wins, total - dragon_wins, roundi(100.0 * dragon_wins / maxf(total, 1.0)),
		dragon_first[0], dragon_first[1], elf_first[0], elf_first[1],
		float(dragon_first[2] + elf_first[2]) / maxf(total, 1.0)])


## 返回 [龙胜, 精灵胜, 总回合数]。
func _play(dragon_first: bool) -> Array:
	var dragon := 0
	var elf := 0
	var plies_total := 0
	for i in range(SEEDS):
		var g = _make_game(i + 1, dragon_first)
		if g == null:
			continue
		var plies := 0
		while not g.state.game_over and plies < MAX_PLIES:
			plies += 1
			BattleAI.play_turn(g)
		if not g.state.game_over:
			continue
		plies_total += plies
		var dragon_seat := 0 if dragon_first else 1
		if g.state.winner == dragon_seat:
			dragon += 1
		else:
			elf += 1
	return [dragon, elf, plies_total]


func _make_game(seed_value: int, dragon_first: bool):
	var d := {"race": UnitData.RACE_DRAGON, "picks": Deployment.default_lineup(UnitData.RACE_DRAGON)}
	var e := {"race": UnitData.RACE_ELF, "picks": Deployment.default_lineup(UnitData.RACE_ELF)}
	var sides: Array = [d, e] if dragon_first else [e, d]
	for seat in 2:
		sides[seat]["slots"] = _slots(seat)
	var r: Dictionary = Game.start(seed_value, sides)
	if not r["ok"]:
		return null
	return r["game"]


func _slots(seat: int) -> Array:
	var out: Array = []
	for cell in Deployment.deploy_slots(2, seat):
		out.append([cell.x, cell.y])
	return out
