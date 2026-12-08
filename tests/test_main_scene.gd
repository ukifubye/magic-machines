extends SceneTree
## T3 表现层冒烟测试：真实实例化 scenes/main.tscn，验证
##   ① 场景能加载、能开局；② 棋子节点数与核心状态一致；
##   ③ 点选/移动/攻击/结束回合走的都是 Game.apply，且不改核心状态之外的东西。
## 无头运行：godot --headless --path . --script res://tests/test_main_scene.gd

const MainScene = preload("res://scenes/main.tscn")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	# 让 _ready 跑完
	await process_frame
	await process_frame

	_ok(main._game != null, "场景已开局")
	if main._game == null:
		_report()
		return

	# ① 棋子节点数与核心单位数一致
	var expected: int = main._game.state.units.size()
	_ok(main._pieces.size() == expected,
		"棋子节点数 %d == 核心单位数 %d" % [main._pieces.size(), expected])

	# 每个单位的棋子在棋盘上都有对应位置
	var all_placed := true
	for u in main._game.state.units.values():
		if not main._pieces.has(u.id):
			all_placed = false
	_ok(all_placed, "每个单位都有棋子节点")

	# ② 选中当前玩家的单位 → 高亮集合非空
	var my_id := -1
	for u in main._game.state.units.values():
		if u.owner == 0 and not u.is_boss():
			my_id = u.id
			break
	main._select(my_id)
	_ok(main._selected == my_id, "选中成功")
	_ok(main._selection_cache.has("move_cells"), "生成可走格缓存")

	# ③ 走一步：直接调 _submit（等价于点格子）
	var moves: Array = main._selection_cache.get("move_cells", [])
	if moves.size() > 0:
		var before_pos = main._game.state.units[my_id].position
		var dest = Vector2i(int(moves[0][0]), int(moves[0][1]))
		main._submit({"type": "move", "actor": my_id, "to": [dest.x, dest.y]})
		_ok(main._game.state.units[my_id].position == dest, "移动真的生效")
		_ok(main._game.state.units[my_id].position != before_pos, "位置确实变了")
		_ok(main._pieces.size() == main._game.state.units.size(), "移动后棋子数仍一致")

	# ④ 结束回合
	var old_player: int = main._game.state.current_player
	main._on_end_turn()
	_ok(main._game.state.current_player != old_player, "结束回合后换人")
	_ok(main._hud_label.text.contains("玩家"), "HUD 文案已刷新")

	# ⑤ 非法动作不会改状态
	var sanity: Dictionary = main._game.snapshot()
	var bad: Dictionary = main._game.apply({"seq": 999, "player": 0, "type": "pass"})
	_ok(not bad["ok"], "非法序号被拒")
	_ok(main._game.snapshot() == sanity, "被拒的动作不改状态")

	main.queue_free()
	await process_frame
	_report()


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
		print("表现层冒烟全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
