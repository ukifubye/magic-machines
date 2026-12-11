extends SceneTree

# 临时：feature 级细化消融（逐个关 combo / kite / boss_hold）

const DRAGON_SKILLS := [
	"lord_roar", "lord_laser", "pterosaur_double", "sword_guard",
	"portal_swap", "portal_link", "factory_produce", "raptor_explode",
	"trex_bite", "trex_trample", "gatling_incendiary", "gatling_frost",
]


func _init() -> void:
	print("")
	print("=== feature 级细化（40 局/组，种子 1–40）===")
	_run("baseline 全开", {}, {})
	_run("关 combo(两步评估)", {}, {"combo": true})
	_run("关 kite(游侠风筝)", {}, {"kite": true})
	_run("关 boss_hold(主将不冒进)", {}, {"boss_hold": true})
	_run("关 combo+kite", {}, {"combo": true, "kite": true})
	_run("关 combo+boss_hold", {}, {"combo": true, "boss_hold": true})
	_run("关 kite+boss_hold", {}, {"kite": true, "boss_hold": true})
	_run("全关三 feature", {}, {"combo": true, "kite": true, "boss_hold": true})
	print("")
	quit(0)


func _run(label: String, skills: Dictionary, features: Dictionary) -> void:
	BattleAI.disabled_skills = skills
	BattleAI.disabled_features = features
	var dragon := 0
	var elf := 0
	for i in range(40):
		var g = _make_game(i + 1)
		if g == null:
			continue
		var plies := 0
		while not g.state.game_over and plies < 120:
			plies += 1
			BattleAI.play_turn(g)
		if g.state.game_over:
			if g.state.winner == 0:
				dragon += 1
			else:
				elf += 1
	print("%-28s 龙 %2d : 精灵 %2d" % [label, dragon, elf])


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
