extends SceneTree
## 新手教程冒烟测试：启动 → 状态机推进（intro→deploy→move→attack→end_turn→free）→ AI 放水 → 跳过。
## 无头运行：godot --headless --path . --script res://tests/test_tutorial.gd

const MainScene = preload("res://scenes/main.tscn")
const ViewModel = preload("res://src/render/view_model.gd")
const BattleAI = preload("res://src/ai/battle_ai.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run()


func _ok(name: String, cond: bool) -> void:
	if cond:
		_pass += 1
		print("  ✅ ", name)
	else:
		_fail += 1
		print("  ❌ ", name)


## 取玩家（owner 0）的任意一个单位 id。
func _player_unit(main) -> int:
	var st = main._game.state
	for uid in st.units:
		if st.units[uid].owner == 0:
			return uid
	return -1


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	# ── 启动教程
	main._start_tutorial()
	await process_frame
	_ok("教程已激活", main._tut_active)
	_ok("初始步骤 = intro", main._tut_step == 0)
	_ok("进入布阵阶段", main._phase == "deploy")
	_ok("模式 = tutorial", main._game_mode == "tutorial")
	_ok("教程固定机械龙族", main._my_race == "dragon")
	_ok("教程面板可见", main._tut_panel != null and main._tut_panel.visible)
	_ok("intro 步显示下一步按钮", main._tut_next.visible)

	# ── intro → deploy
	main._tut_on_next()
	await process_frame
	_ok("推进到 deploy", main._tut_step == 1)
	_ok("deploy 步按钮=开始战斗", main._tut_next.text == "开始战斗")

	# ── deploy → 进入战斗
	main._tut_on_next()
	await process_frame
	await process_frame
	_ok("deploy 步点按钮后进入战斗", main._phase == "battle")
	_ok("推进到 move", main._tut_step == 2)
	_ok("操作步隐藏下一步按钮", not main._tut_next.visible)

	# ── move 步锁定
	_ok("move 步允许 move", main._tut_allow("move"))
	_ok("move 步禁止 attack", not main._tut_allow("attack"))
	_ok("move 步禁止 end_turn", not main._tut_allow("end_turn"))

	# ── 实际移动 → 推进到 attack（验证动作钩子）
	var pid: int = _player_unit(main)
	_ok("找到玩家单位", pid >= 0)
	var vm: Dictionary = ViewModel.selection(main._game, pid)
	var move_cells: Array = vm.get("move_cells", [])
	_ok("玩家单位有可移动格", not move_cells.is_empty())
	if not move_cells.is_empty():
		main._select(pid)
		main._submit({"type": "move", "actor": pid, "to": [int(move_cells[0][0]), int(move_cells[0][1])]})
		await process_frame
		_ok("移动后推进到 attack", main._tut_step == 3)
		_ok("attack 步允许 attack", main._tut_allow("attack"))
		_ok("attack 步允许 move（先走位再打）", main._tut_allow("move"))

	# ── 纯逻辑：手动设到 end_turn 步，验证锁定
	main._tut_step = 4
	main._tut_update()
	_ok("end_turn 步允许 end_turn", main._tut_allow("end_turn"))
	_ok("end_turn 步禁止 move", not main._tut_allow("move"))

	# ── free 步不限制
	main._tut_step = 5
	main._tut_update()
	_ok("free 步允许 move", main._tut_allow("move"))
	_ok("free 步允许 attack", main._tut_allow("attack"))
	_ok("free 步允许 end_turn", main._tut_allow("end_turn"))

	# ── 放水规则：allow_attack=false 时 AI 不返回 attack 动作（照常移动/放技能）
	var a_noatk: Dictionary = BattleAI.next_action(main._game, -1, false)
	_ok("放水(禁攻击)不返回 attack 动作", str(a_noatk.get("type", "")) != "attack")

	# ── 跳过教程
	main._tut_skip_now()
	await process_frame
	_ok("跳过后教程结束", not main._tut_active)
	_ok("跳过后面板隐藏", not main._tut_panel.visible)

	main.queue_free()
	print("\n%d 通过 / %d 失败" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
