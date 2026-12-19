extends SceneTree
## 对局会话复位回归（评审 2026-12-19，P0 #5–#7）：
##   载入存档 / 重开一局 / 返回标题 之后，撤销栈、输入状态、统计、日志都必须回到初值；
##   终局后不能再撤销（否则结算面板盖在被恢复的对局上，再次打赢也不弹结算）。
## 无头运行：godot --headless --path . --script res://tests/test_session.gd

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


func _place(main) -> void:
	main._on_custom_deploy()   # 清空默认布局，进入手动摆位
	for i in main._deploy_picks.size():
		main._on_bench_unit(main._deploy_picks[i])
		main._on_deploy_cell(main._deploy_slots[i])


func _fresh_battle(main) -> void:
	main._start_new_game()
	_place(main)
	main._begin_battle()
	_place(main)
	main._begin_battle()


## 把「一局进行到一半、选到一半」的脏状态灌进去。
func _dirty(main) -> void:
	main._pending_skill = "factory_produce"
	main._pending_input = "positions"
	main._pending_amount = 2
	main._pending_positions = [[1, 0]]
	main._pending_attack_target = 5
	main._pending_distribute = true
	main._pending_distribute_target = 7
	main._pending_from = 3
	main._rapid_total = 3
	main._rapid_remaining = 2
	main._rapid_split = [{"target": 1, "dice": 1}]
	main._selected = 9
	main._inspected_id = 4
	main._result_shown = true
	main._stats["damage"][0] = 11
	for i in 3:
		main._log("旧对局日志 %d" % i)


func _is_clean(main, tag: String) -> void:
	_ok(main._pending_skill == "" and main._pending_input == "", tag + "：待输入技能清空")
	_ok(main._pending_amount == 0 and main._pending_positions.is_empty(), tag + "：落点数量与已选落点清空")
	_ok(main._pending_attack_target == -1, tag + "：魔力激荡待选目标清空")
	_ok(not main._pending_distribute and main._pending_distribute_target == -1, tag + "：女王分配状态清空")
	_ok(main._pending_from == -1, tag + "：来源单位清空")
	_ok(main._rapid_total == 0 and main._rapid_remaining == 0 and main._rapid_split.is_empty(), tag + "：速射分骰状态清空")
	_ok(main._selected == -1 and main._inspected_id == -1, tag + "：选中与查看清空")
	_ok(main._undo_stack.is_empty(), tag + "：撤销栈清空")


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

	# ── 载入存档：撤销栈、输入状态、结算标记、统计、日志都要复位
	main._submit({"type": "end_turn"})
	main._save_game()
	main._submit({"type": "end_turn"})
	_ok(main._undo_stack.size() == 2, "夹具：撤销栈里有两项")
	_dirty(main)
	main._load_game()
	await process_frame
	_is_clean(main, "载入存档")
	_ok(not main._result_shown, "载入存档：结算标记复位（终局后还能弹结算）")
	_ok(main._stats["damage"][0] == 0, "载入存档：统计清零")
	_ok(main._log_history.size() == 1, "载入存档：旧对局日志不带过来（%d 条）" % main._log_history.size())
	# 载入后撤销不能把别的对局拉回来
	var units_after_load: int = main._game.state.units.size()
	var json_after_load: String = main._game.to_json()
	main._on_undo()
	_ok(main._game.to_json() == json_after_load, "载入后撤销是空操作，不会换成别的对局")
	_ok(main._game.state.units.size() == units_after_load, "载入后撤销不改单位集合")

	# ── 重开一局
	_fresh_battle(main)
	await process_frame
	main._submit({"type": "end_turn"})
	_dirty(main)
	main._start_new_game()
	_is_clean(main, "重开一局")
	_ok(not main._result_shown and main._stats["damage"][0] == 0, "重开一局：结算标记与统计复位")

	# ── 返回标题
	_fresh_battle(main)
	await process_frame
	main._submit({"type": "end_turn"})
	_dirty(main)
	main._show_title()
	_is_clean(main, "返回标题")
	_ok(main._game == null and main._phase == "title", "返回标题：丢弃对局")

	# ── 撤销自身也要清掉全部输入状态（含速射）
	_fresh_battle(main)
	await process_frame
	main._submit({"type": "end_turn"})
	_dirty(main)
	main._on_undo()
	_ok(main._rapid_total == 0 and main._rapid_split.is_empty() and main._rapid_remaining == 0, "撤销：速射分骰状态清空")
	_ok(main._pending_attack_target == -1 and not main._pending_distribute, "撤销：待选目标与女王分配状态清空")

	# ── 终局后不能撤销
	_fresh_battle(main)
	await process_frame
	main._submit({"type": "end_turn"})
	var depth: int = main._undo_stack.size()
	main._game.state.game_over = true
	main._game.state.winner = 0
	main._on_undo()
	_ok(main._undo_stack.size() == depth, "终局后撤销被拒绝（撤销栈不变）")
	_ok(main._game.state.game_over, "终局后撤销不会把对局恢复成进行中")

	print("会话复位：通过 %d / 失败 %d" % [_pass, _fail])
	main.queue_free()
	await create_timer(0.5).timeout
	quit(0 if _fail == 0 else 1)
