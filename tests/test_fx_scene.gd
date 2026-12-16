extends SceneTree
## 表现层特效 / 结算 / 命中率浮窗的冒烟测试：真实实例化 scenes/main.tscn。
## 运行：godot --headless --path . --script res://tests/test_fx_scene.gd

const MainScene = preload("res://scenes/main.tscn")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append(msg)


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._fx.animations = false     # 无头：动画瞬间完成，断言才确定
	main._ai_enabled = false        # 本测试手动驱动，不要 AI 抢行动
	main._start_from_title()
	await process_frame

	# ── 音效：合成流都存在且非空
	var fx = main._fx
	for nm in ["click", "select", "move", "hit", "miss", "dice", "skill", "die", "turn", "win", "lose", "error"]:
		_ok(fx.has_sound(nm), "合成音效存在：" + nm)
		var s: AudioStreamWAV = fx._streams[nm]
		_ok(s.data.size() > 400, "音效 %s 有样本数据（%d 字节）" % [nm, s.data.size()])
	fx.play("click")   # 无头无音频设备也不能崩
	fx.play("不存在")
	fx.muted = true
	fx.play("hit")
	fx.muted = false
	_ok(true, "播放 / 静音 / 未知音效都不崩")
	main._toggle_sound()
	_ok(fx.muted and main._sound_button.text == "音效：关", "静音开关")
	main._toggle_sound()
	_ok(not fx.muted and main._sound_button.text == "音效：开", "取消静音")

	# ── 背景音乐：两首都能加载、会循环；换曲 / 静音 / 结算淡出都按预期
	for track in fx.MUSIC.keys():
		var ms: AudioStreamWAV = load(fx.MUSIC[track])
		_ok(ms != null and ms.data.size() > 500000, "背景音乐 %s 已导入且不是空文件" % track)
		_ok(ms.mix_rate == 22050 and ms.format == AudioStreamWAV.FORMAT_16_BITS, "背景音乐 %s 是 22.05kHz 16 位" % track)
	_ok(fx.current_music() == "title", "进入布阵后放标题曲（实际 %s）" % fx.current_music())
	fx.play_music("battle")
	var cur: AudioStreamWAV = fx._music.stream
	_ok(cur.loop_mode == AudioStreamWAV.LOOP_FORWARD and cur.loop_end == int(round(cur.get_length() * cur.mix_rate)), "曲子整段循环")
	fx.play_music("不存在")
	_ok(fx.current_music() == "battle", "未知曲名不打断当前音乐")
	fx.play_music("title")
	_ok(fx.current_music() == "title", "切回标题曲")
	main._toggle_sound()
	_ok(fx._music.stream_paused, "静音时背景音乐暂停")
	main._toggle_sound()
	_ok(not fx._music.stream_paused, "取消静音后继续播放")

	# ── 摆满开战
	for i in main._deploy_picks.size():
		main._on_bench_unit(main._deploy_picks[i])
		main._on_deploy_cell(main._deploy_slots[i])
	main._begin_battle()
	await process_frame
	_ok(main._phase == "battle", "进入战斗")
	_ok(fx.current_music() == "battle", "开战后换成战斗曲（实际 %s）" % fx.current_music())
	_ok(main._names.size() == main._game.state.units.size(), "名字快照覆盖全部单位")
	_ok(main._result_layer.visible == false, "开局不显示结算")

	# ── 叙述：移动一步，日志里应有单位名，而不是坐标
	var mine: Array = []
	for id in main._game.state.units.keys():
		if main._game.state.units[id].owner == 0:
			mine.append(id)
	mine.sort()
	var moved := false
	for id in mine:
		main._select(id)
		var cells: Array = main._selection_cache.get("move_cells", [])
		if cells.is_empty():
			continue
		var c0 = cells[0]
		var dest: Vector2i = c0 if c0 is Vector2i else Vector2i(int(c0[0]), int(c0[1]))
		var node: Node3D = main._pieces[id]
		main._submit({"type": "move", "actor": id, "to": [dest.x, dest.y]})
		_ok(main._log_history[-1].contains(main._names[id]) and main._log_history[-1].contains("移动"),
			"移动日志含单位名：" + main._log_history[-1])
		_ok(node.get_meta(&"rest") == main.HexLayout.axial_to_world(dest), "棋子逻辑位置同步")
		_ok(node.position.is_equal_approx(main.HexLayout.axial_to_world(dest)), "动画关闭时位置瞬间到位")
		moved = true
		break
	_ok(moved, "找到一个能移动的己方单位")

	# ── 命中率浮窗：把敌人放到己方单位旁边制造一个可攻击目标
	main._select(-1)
	var st = main._game.state
	var attacker = null
	var defender = null
	for id in mine:
		if st.units[id].base_attack() > 0 and not st.units[id].is_boss():
			attacker = st.units[id]
			break
	for id in st.units.keys():
		if st.units[id].owner == 1 and not st.units[id].is_boss():
			defender = st.units[id]
			break
	if attacker != null and defender != null:
		main._select(attacker.id)
		var targets: Dictionary = main._selection_cache.get("attack_targets", {})
		if targets.is_empty():
			# 直接把敌人挪到相邻格（测试夹具：只为制造目标）
			for d in main.HexGrid.DIRECTIONS:
				var c: Vector2i = attacker.position + d
				if main.HexGrid.is_in_radius(c) and not st.has_unit_at(c):
					st.move_unit(defender.id, c)
					break
			main._select(attacker.id)
			targets = main._selection_cache.get("attack_targets", {})
		if not targets.is_empty():
			var cell: Vector2i = targets.keys()[0]
			main._update_odds(cell, Vector2(300, 300))
			_ok(main._odds_panel.visible, "悬停红色目标显示命中率")
			_ok(main._odds_label.text.contains("1/3") or main._odds_label.text.contains("1/6"), "浮窗含单颗命中率：" + main._odds_label.text)
			main._update_odds(Vector2i(99, 99), Vector2(300, 300))
			_ok(not main._odds_panel.visible, "离开目标后浮窗消失")
		else:
			_ok(false, "未能制造出可攻击目标")

	# ── 事件回放：伤害事件产生统计与浮动数字，不崩
	var dmg_before: int = main._stats["damage"][0]
	main._play_events([
		{"type": "dice", "unit": mine[0], "dice": [2, 1, 0], "hits": 2, "charges": 1},
		{"type": "damaged", "target": defender.id, "amount": 2},
		{"type": "charged", "unit": mine[0], "amount": 1},
		{"type": "damaged", "target": defender.id, "amount": 0},
	])
	_ok(main._stats["damage"][0] == dmg_before + 2, "伤害统计累加")
	_ok(main._stats["attacks"][0] >= 1, "攻击次数统计")
	_ok(main._dice_panel.visible and main._dice_text.text.contains("●"), "骰面条显示彩色骰点")

	# ── 阵亡：棋子从 _pieces 摘除，节点数与核心一致
	var victim_id: int = defender.id
	var kills_before: int = main._stats["kills"][0]
	st.remove_unit(victim_id)
	main._play_events([{"type": "died", "target": victim_id, "killer_owner": 0}])
	main._sync_pieces()
	_ok(not main._pieces.has(victim_id), "阵亡棋子从 _pieces 摘除")
	_ok(main._stats["kills"][0] == kills_before + 1, "击杀统计")

	# ── 结算画面
	st.game_over = true
	st.winner = 0
	main._ai_enabled = true
	main._after_action()
	_ok(main._result_shown, "终局标记已置")
	main._show_result()
	_ok(main._result_layer.visible, "结算画面可见")
	_ok(fx.current_music() == "", "结算时背景音乐淡出停止")
	_ok(main._result_title.text == "胜利", "玩家 0 获胜 → 胜利：" + main._result_title.text)
	main._result_hide()
	_ok(not main._result_layer.visible, "结算可关闭")
	st.winner = 1
	main._ai_enabled = true
	main._show_result()
	_ok(main._result_title.text == "失败", "对手获胜 → 失败")
	_ok(main._result_stats.text.contains("造成伤害") and main._result_stats.text.contains("回合"), "统计文案")
	# 重开：结算收起、统计清零
	main._start_new_game()
	_ok(not main._result_layer.visible and not main._result_shown, "重开一局收起结算")
	_ok(fx.current_music() == "title", "重开后回到标题曲")
	_ok(main._stats["damage"][0] == 0 and main._stats["kills"][0] == 0, "重开一局统计清零")

	cur = null                  # 测试里持有的曲子引用也要放掉
	fx.release()                # 释放全部音频流引用，退出时才不会报「资源仍在使用」
	main.queue_free()
	await create_timer(0.8).timeout    # 给音频线程几个混音周期，放掉播放实例对音频流的引用
	print("")
	print("==================================================")
	if _fail == 0:
		print("特效 / 结算冒烟全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)
