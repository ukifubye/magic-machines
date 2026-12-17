extends SceneTree
## 存档 / 读档冒烟：战斗中保存快照，读档恢复后状态一致。
## 无头运行：godot --headless --path . --script res://tests/test_save_load.gd

const MainScene = preload("res://scenes/main.tscn")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  ✗ ", msg)


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._start_from_title("dragon", "elf", "hotseat")
	_place(main)
	main._begin_battle()
	_place(main)
	main._begin_battle()
	await process_frame
	_ok(main._phase == "battle" and main._game != null, "进入战斗")

	# 保存
	var before: String = main._game.to_json()
	main._save_game()
	_ok(FileAccess.file_exists("user://save.json"), "存档文件已写入")

	var units_before: int = main._game.state.units.size()
	var player_before: int = main._game.state.current_player

	# 载入
	main._load_game()
	await process_frame
	_ok(main._phase == "battle" and main._game != null, "读档后回到战斗")
	_ok(main._game.state.units.size() == units_before, "单位数一致")
	_ok(main._game.state.current_player == player_before, "当前玩家一致")
	_ok(main._game.to_json() == before, "快照完全一致")

	_report()
	quit(0 if _fail == 0 else 1)


func _place(main) -> void:
	for i in main._deploy_picks.size():
		main._on_bench_unit(main._deploy_picks[i])
		main._on_deploy_cell(main._deploy_slots[i])


func _report() -> void:
	print("存档冒烟：通过 %d / 失败 %d" % [_pass, _fail])
