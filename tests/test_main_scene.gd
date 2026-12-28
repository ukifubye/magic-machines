extends SceneTree
## T3 表现层冒烟测试：真实实例化 scenes/main.tscn，验证
##   ① 场景能加载并进入布阵阶段；② 摆位真的作用到 Game.start 的落位上；
##   ③ 点选/移动/攻击/结束回合走的都是 Game.apply，且不改核心状态之外的东西。
## 无头运行：godot --headless --path . --script res://tests/test_main_scene.gd

const MainScene = preload("res://scenes/main.tscn")
const ViewModel = preload("res://src/render/view_model.gd")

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
	# 标题画面 → 模拟点击「开始游戏」进入布阵阶段
	main._start_from_title()
	await process_frame

	# ── 字体：嵌入的 CJK 子集必须真的有字形，且是控件实际用到的默认主题字体
	#    （导出环境下用 load_dynamic_font 读 res:// 会得到空字体，见 scenes/main.gd 的 _load_cjk_font）
	var probe_chars := "击敌方主将阵亡胜利失败技能行动点"
	var all_present := true
	for ch in probe_chars:
		if not main._ui_font.has_char(ch.unicode_at(0)):
			all_present = false
	_ok(main._ui_font != null and all_present, "嵌入字体含常用中文字形")
	_ok(ThemeDB.get_default_theme().default_font == main._ui_font, "默认主题字体就是嵌入的 CJK 字体")

	# ── ① 布阵阶段
	_ok(main._phase == "deploy", "启动后进入布阵阶段")
	_ok(main._game == null, "布阵阶段还没有对局")
	_ok(main._deploy_picks.size() == 6, "固定阵容 6 个单位")
	_ok(main._deploy_slots.size() == 6, "拥有 6 个部署位")
	_ok(main._deploy_assign.size() == 6, "初始默认布局已摆满 6 个")
	_ok(not main._start_button.disabled, "默认布局摆满后「开始战斗」可用")
	_ok(main._deploy_pieces.size() == 7, "棋盘上 6 个单位 + 主将预览")
	_ok(main._deploy_selected == "", "默认布局摆满后没有待落位单位")

	# ── ② 自定义部署：清空默认布局，进入手动摆位
	main._on_custom_deploy()
	_ok(main._deploy_assign.is_empty(), "自定义部署清空默认布局")
	_ok(main._deploy_selected == main._deploy_picks[0], "自定义部署后默认选中最前面的未落位单位")
	_ok(main._start_button.disabled, "自定义部署未摆满时「开始战斗」禁用")
	_ok(main._deploy_pieces.size() == 1, "自定义部署后棋盘上只有主将预览")

	# ── ② 落位 / 拿起 / 取回
	var first_slot: Vector2i = main._deploy_slots[0]
	var first_uid: String = main._deploy_picks[0]
	main._on_bench_unit(first_uid)
	main._on_deploy_cell(first_slot)
	_ok(main._deploy_assign.get(first_uid) == first_slot, "点板凳 + 点格子 = 落位")
	_ok(main._deploy_assign.size() == 1, "只落位了一个")

	main._on_deploy_cell(first_slot)
	_ok(main._deploy_selected == first_uid, "点已占格 = 拿起那个单位")
	_ok(main._deploy_assign.size() == 1, "拿起不会改变落位")

	main._on_deploy_cell(first_slot)
	_ok(main._deploy_assign.is_empty(), "对同一格再点一次 = 取回板凳")

	main._on_bench_unit(first_uid)
	main._on_deploy_cell(first_slot)
	_ok(main._deploy_assign.size() == 1, "重新放回原位")

	# ── ③ 摆满六个
	for i in main._deploy_picks.size():
		var uid: String = main._deploy_picks[i]
		main._on_bench_unit(uid)
		main._on_deploy_cell(main._deploy_slots[i])
	_ok(main._deploy_assign.size() == 6, "六个单位全部落位")
	_ok(main._deploy_selected == "", "摆满后没有待落位单位")
	_ok(not main._start_button.disabled, "摆满后「开始战斗」可用")
	_ok(main._deploy_pieces.size() == 7, "棋盘上 6 个单位 + 主将预览")

	# ── ④ 开战
	main._begin_battle()
	main._ai_enabled = false          # 先关掉 AI 托管，让下面的断言可预期
	_ok(main._phase == "battle", "开始战斗后进入战斗阶段")
	_ok(main._game != null, "场景已开局")
	_ok(main._deploy_pieces.is_empty(), "布阵预览已清理")
	_ok(not main._bench_panel.visible, "布阵面板已隐藏")
	_ok(main._start_button.visible == false, "「开始战斗」按钮已隐藏")
	_ok(main._tiles[main._deploy_slots[0]].material_override == main._mat_default,
		"布阵阶段的格子高亮在开战后清掉")
	# ⑧-0 初始镜头（参考截图定版）：进入战斗 = 己方主将身后正对敌方主将，主将→主将对角线是画面中轴
	var rig = main._rig
	_ok(is_equal_approx(rig.YAW_DEFAULT, 30.0) and is_equal_approx(rig.pitch_desired, rig.PITCH_DEG)
		and is_equal_approx(rig.dist_desired, rig.DIST_DEFAULT) and rig.target_desired.is_equal_approx(rig.TARGET_DEFAULT),
		"开战后镜头回到初始位（yaw 30° / 俯角 30.5° / 距离 17.9 / 目标点 2.80,0,3.08）")
	_ok(is_equal_approx(rig.yaw_desired, 30.0) and absf(rig.pitch_desired - 30.5) < 0.01 \
		and absf(rig.dist_desired - 17.9) < 0.01, "初始镜头数值：yaw 30°、俯角 30.5°、距离 17.9")
	# 主将→主将 的对角线方向：world 里 boss0(0,5)→boss1(0,-5) 的向量是 (−0.5, 0, −0.866) = yaw 30° 的镜头前向
	var fwd := Vector3(-sin(deg_to_rad(rig.yaw_desired)), 0.0, -cos(deg_to_rad(rig.yaw_desired)))
	_ok(fwd.distance_to(Vector3(-0.5, 0.0, -0.8660254)) < 0.001, "yaw 30° 的镜头前向正对主将→主将方向（对角线 = 画面中轴）")
	# 反向座位：seat 1 是对向（yaw +180°）
	main._orient_camera_for_seat(1)
	_ok(absf(rig.yaw_desired - (-150.0)) < 0.001 and absf(rig.yaw - (-150.0)) < 0.001, "seat 1 镜头转到对向（yaw -150°）")
	main._orient_camera_for_seat(0)
	_ok(is_equal_approx(rig.yaw_desired, 30.0), "seat 0 镜头回默认（yaw 30°）")
	if main._game == null:
		_report()
		return

	# 落位按玩家选择生效
	var chosen := {}
	for cell in main._deploy_slots:
		chosen[cell] = true
	var placed_ok := true
	var mine := 0
	for u in main._game.state.units.values():
		if u.owner == 0 and not u.is_boss():
			mine += 1
			if not chosen.has(u.position):
				placed_ok = false
	_ok(mine == 6, "玩家 0 上了 6 个非主将单位")
	_ok(placed_ok, "落位按玩家选择的格子生效")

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

	# ④b AI 托管：轮到玩家 1，让 AI 打完这一回合再交还
	main._ai_enabled = true
	main._ai_step_delay = 0.0
	_ok(main._game.state.current_player == 1, "此刻轮到 AI")
	var seq_before: int = main._game.state.next_seq
	await main._run_ai_turn()
	_ok(not main._ai_running, "AI 回合在有限步内结束")
	_ok(main._game.state.next_seq > seq_before, "AI 至少执行了一条动作")
	_ok(main._game.state.game_over or main._game.state.current_player == 0,
		"AI 打完回到玩家 0")

	# ⑤ 非法动作不会改状态
	var sanity: Dictionary = main._game.snapshot()
	var bad: Dictionary = main._game.apply({"seq": 999, "player": 0, "type": "pass"})
	_ok(not bad["ok"], "非法序号被拒")
	_ok(main._game.snapshot() == sanity, "被拒的动作不改状态")

	# ⑤b 结束回合按钮 → AI 自动接管，跑完再交还
	main._on_end_turn()
	var spins := 0
	while main._ai_running and spins < 600:
		spins += 1
		await process_frame
	_ok(not main._ai_running, "AI 托管在有限帧内收尾")
	_ok(main._game.state.game_over or main._game.state.current_player == 0,
		"AI 托管后回到玩家 0")

	# ⑥ 重开 → 回到布阵阶段（不是直接开打）
	main._start_new_game()
	_ok(main._phase == "deploy", "重开一局回到布阵阶段")
	_ok(main._game == null, "重开后旧对局已丢弃")
	_ok(main._deploy_assign.size() == 6, "重开后默认布局摆满 6 个")

	# ⑦ 快速模式开关入口暂时隐藏（顶中央与「开始战斗」按钮重叠）；切换逻辑仍在，直接调函数验证
	_ok(not main._quick_toggle.visible, "布阵期隐藏「快速模式」开关（入口暂时下线）")
	main._on_custom_deploy()   # 清空默认布局，进入手动摆位
	for i in main._deploy_picks.size():
		var f_uid: String = main._deploy_picks[i]
		main._on_bench_unit(f_uid)
		main._on_deploy_cell(main._deploy_slots[i])
	_ok(main._deploy_assign.size() == 6, "标准模式摆满 6 个")
	main._on_quick_mode_toggled(true)
	_ok(main._quick_mode, "快速模式已开启")
	_ok(main._deploy_assign.size() == 4, "切到快速模式：多摆的 2 个退回板凳")
	_ok(not main._start_button.disabled, "快速模式 4/4 即可开战")
	main._on_quick_mode_toggled(false)
	_ok(not main._quick_mode, "快速模式已关闭")
	_ok(main._deploy_assign.size() == 4, "切回标准模式保留已摆的 4 个")
	_ok(main._start_button.disabled, "标准模式 4/6 还不能开战")
	# 补齐剩下 2 个
	for f_uid2 in main._deploy_picks:
		if main._deploy_assign.has(f_uid2):
			continue
		main._on_bench_unit(f_uid2)
		for cell in main._deploy_slots:
			if main._unit_at_slot(cell) == "":
				main._on_deploy_cell(cell)
				break
	_ok(main._deploy_assign.size() == 6, "切回标准后补满 6 个")

	# ⑧ 相机（轨道）：缩放 / 复位
	main._rig.zoom(0.5)
	_ok(main._rig.dist_desired < main._rig.DIST_DEFAULT, "滚轮缩放改变相机距离（拉近）")
	main._rig.reset()
	_ok(is_equal_approx(main._rig.dist_desired, main._rig.DIST_DEFAULT), "R 复位相机距离")

	# ⑨ 单位底座：机械龙族 = 六边形黑色底座，魔法精灵族 = 圆形白色底座
	main._start_new_game()
	await process_frame
	var d_piece: Node3D = main._deploy_pieces[main._my_boss_id()]
	var d_base := d_piece.get_node_or_null("Base") as MeshInstance3D
	_ok(d_base != null and d_base.material_override == main._mat_base_black, "龙族单位：六边形黑色底座")
	var e_piece: Node3D = main._make_piece(ViewModel.deploy_piece("elf_queen", Vector2i(0, 0), 0))
	var e_base := e_piece.get_node_or_null("Base") as MeshInstance3D
	_ok(e_base != null and e_base.material_override == main._mat_base_white, "精灵单位：圆形白色底座")
	e_piece.queue_free()

	# ⑩ 侧边栏卡牌：仅悬停显示（选中不再常驻），切换阵营标签，标题界面隐藏
	_ok(not main._card_panel.visible, "布阵默认选中 → 不再常驻卡牌（仅悬停显示）")
	main._set_hover_unit("vibranium_t_rex")
	_ok(main._card_panel.visible and main._card_race.text == "机械龙族", "悬停龙族单位 → 卡面 + 机械龙族标签")
	_ok(main._card_view.texture_path().ends_with("Slide31.png"), "卡面图对应振金霸王龙（完整卡面 Slide31）")
	main._set_hover_unit("elf_queen")
	_ok(main._card_race.text == "魔法精灵族", "悬停精灵单位 → 标签改为魔法精灵族")
	main._set_hover_unit("")

	# ⑪ 朝向：棋子默认朝「正前方」= 己方主将 → 棋盘中心；中心格有魔法水晶纹章
	#    模型原生正面 = 本地 +X（不是 +Z），所以 yaw = dir的方位角 − 90°：
	#    龙族 dir 方位角 = −150° → yaw = −240°；精灵 30° → −60°。
	_ok(absf(angle_difference(main._facing_yaw(0), deg_to_rad(-240.0))) < 0.001, "龙族正前方 yaw（主将→中心，−240°）")
	_ok(absf(angle_difference(main._facing_yaw(1), deg_to_rad(-60.0))) < 0.001, "精灵正前方 yaw 为对向（−60°）")
	_ok(absf(angle_difference(main._facing_yaw(1) - main._facing_yaw(0), PI)) < 0.001, "双方朝向互为反向")
	#    例外：剑甲龙正面 +Z（偏移 0°）→ owner0 yaw = −150°；木精灵游侠正面 −Z（偏移 180°）→ owner1 yaw = 30°+180° = 210°
	_ok(absf(angle_difference(main._facing_yaw(0, "mechanical_dragon_lord"), deg_to_rad(-240.0))) < 0.001, "默认正面 +X：机械龙王 −240°")
	_ok(absf(angle_difference(main._facing_yaw(0, "sword_armor_dragon"), deg_to_rad(-150.0))) < 0.001, "剑甲龙正面 +Z → yaw −150°")
	_ok(absf(angle_difference(main._facing_yaw(1, "wood_elf_ranger"), deg_to_rad(210.0))) < 0.001, "木精灵游侠正面 −Z → yaw 210°")
	_ok(absf(angle_difference(d_piece.rotation.y, main._facing_yaw(0))) < 0.001, "棋子落地即按正前方朝向")
	_ok(main._center_crystal_pivot != null and main._center_crystal_pivot.get_child_count() == 1, "中心格挂载魔法水晶纹章")
	var cq := main._center_crystal_pivot.get_child(0) as MeshInstance3D
	_ok(cq != null and cq.material_override == main._mat_center_crystal, "纹章使用中心水晶材质")
	_ok(main._mat_center_crystal.albedo_texture.resource_path.ends_with("center_crystal.png"), "纹章贴图 = center_crystal.png")

	# ⑫ 头顶信息牌（图形化）：血条比例/三段色、充能菱形、状态图标帧位；满血无状态则整块隐藏
	var vp_p: Dictionary = ViewModel.deploy_piece("vibranium_t_rex", Vector2i(0, 0), 0)
	vp_p["hp"] = 1
	vp_p["max_hp"] = 6
	vp_p["hp_text"] = "1/6"
	vp_p["charges"] = 2
	vp_p["statuses"] = ["bleed", "stun"]
	var vp_node: Node3D = main._make_piece(vp_p)
	var plate: Node3D = vp_node.get_node("Plate")
	var fill := plate.get_node("HpFill") as MeshInstance3D
	_ok(fill.visible and absf(fill.scale.x - 1.0 / 6.0) < 0.01, "信息牌：血条按血量比例收缩")
	_ok(fill.material_override == main._mat_hp_low, "信息牌：低血量用红色填充")
	_ok((plate.get_node("Pip0") as MeshInstance3D).material_override == main._mat_pip_on, "信息牌：已充能菱形为亮")
	_ok((plate.get_node("Pip2") as MeshInstance3D).material_override == main._mat_pip_off, "信息牌：空充能菱形为暗")
	var s0 := plate.get_node("Status0") as Sprite3D
	_ok(s0.visible and s0.frame == int(main.STATUS_ICON_INDEX["bleed"]), "信息牌：状态图标按字母序，第一个 = bleed")
	_ok((plate.get_node("Status1") as Sprite3D).frame == int(main.STATUS_ICON_INDEX["stun"]), "信息牌：第二个状态图标 = stun")
	_ok(not (plate.get_node("Status2") as Sprite3D).visible, "信息牌：多余图标位隐藏")
	vp_node.queue_free()
	# 默认开「显示单位状态」：满血 0 充能无状态也常显 血条 + 充能○（头顶极简状态条）
	var on_p: Dictionary = ViewModel.deploy_piece("elf_prince", Vector2i(0, 0), 0)
	on_p["hp"] = int(on_p["max_hp"])
	on_p["charges"] = 0
	on_p["statuses"] = []
	var on_node: Node3D = main._make_piece(on_p)
	var on_plate: Node3D = on_node.get_node("Plate")
	_ok((on_plate.get_node("HpFill") as MeshInstance3D).visible and (on_plate.get_node("Pip0") as MeshInstance3D).visible, "显示单位状态=开：满血 0 充能也常显血条 + 充能○")
	on_node.queue_free()
	# 关掉开关（省画面模式）→ 回到旧规则：满血 0 充能无状态 → 信息牌整块隐藏
	main._show_unit_status = false
	var full_p: Dictionary = ViewModel.deploy_piece("elf_prince", Vector2i(0, 0), 0)
	full_p["hp"] = int(full_p["max_hp"])
	full_p["charges"] = 0
	full_p["statuses"] = []
	var full_node: Node3D = main._make_piece(full_p)
	var fplate: Node3D = full_node.get_node("Plate")
	_ok(not (fplate.get_node("HpFill") as MeshInstance3D).visible and not (fplate.get_node("Pip0") as MeshInstance3D).visible, "显示单位状态=关：满血 0 充能无状态 → 信息牌整块隐藏")
	full_node.queue_free()
	_ok(main._status_icons_tex != null and main._status_icon_region(9) == Rect2(0, 96, 96, 96), "状态图标图集（9 列）：index 9 在第 2 行第 1 列")
	_ok(main._status_icon_region(int(main.STATUS_ICON_INDEX["illusion"])) == Rect2(672, 0, 96, 96), "幻象分身图标 = 第 1 行第 8 列（index 7，haste 插入后顺延）")

	# ⑬ 打磨：收紧显隐规则 / 「+N」角标 / 状态说明浮窗
	#    a) 省画面模式（显示单位状态=关）：满血但有充能 → 不画满血红条，只出充能○
	var charged: Dictionary = ViewModel.deploy_piece("self_destruct_raptor", Vector2i(0, 0), 0)
	charged["hp"] = int(charged["max_hp"])
	charged["charges"] = 3
	charged["statuses"] = []
	var ch_node: Node3D = main._make_piece(charged)
	var ch_plate: Node3D = ch_node.get_node("Plate")
	_ok(not (ch_plate.get_node("HpFill") as MeshInstance3D).visible and (ch_plate.get_node("Pip0") as MeshInstance3D).visible, "显示单位状态=关：满血有充能只显示充能○，不画满血红条")
	ch_node.queue_free()
	main._show_unit_status = true
	#    b) 选中时即使满血 0 充能也显示血条 + 充能点（能看到 0/3 容量）
	var sel_p: Dictionary = ViewModel.deploy_piece("elf_prince", Vector2i(0, 0), 0)
	sel_p["id"] = 999
	sel_p["hp"] = int(sel_p["max_hp"])
	sel_p["charges"] = 0
	sel_p["statuses"] = []
	var sel_node: Node3D = main._make_piece(sel_p)
	main._selected = 999
	main._refresh_plate(sel_node, sel_p)
	main._selected = -1
	var sel_plate: Node3D = sel_node.get_node("Plate")
	_ok((sel_plate.get_node("HpFill") as MeshInstance3D).visible and (sel_plate.get_node("Pip0") as MeshInstance3D).visible, "选中单位：满血也显示血条 + 充能点")
	sel_node.queue_free()
	#    c) 状态超过 5 个：显示 4 个图标 + 「+N」角标
	var many: Dictionary = ViewModel.deploy_piece("vibranium_t_rex", Vector2i(0, 0), 0)
	many["hp"] = 1
	many["statuses"] = ["bleed", "stun", "poison", "guard", "frost", "root", "invisible"]
	var many_node: Node3D = main._make_piece(many)
	var many_plate: Node3D = many_node.get_node("Plate")
	var more_lbl := many_plate.get_node("More") as Label3D
	_ok((many_plate.get_node("Status3") as Sprite3D).visible and not (many_plate.get_node("Status4") as Sprite3D).visible, "7 个状态：只显示前 4 个图标")
	_ok(more_lbl.visible and more_lbl.text == "+3", "状态溢出角标：+3")
	many_node.queue_free()
	#    d) 状态说明浮窗：显示文案、空 key 隐藏；选中名签有 +N 角标控件
	main._set_status_tip("bleed", -1, Vector2(100, 100))
	_ok(main._tip_panel.visible and main._tip_title.text == "流血" and main._tip_desc.text != "", "悬停状态图标 → 浮窗显示名称与说明")
	main._set_status_tip("", -1, Vector2(100, 100))
	_ok(not main._tip_panel.visible, "离开图标 → 浮窗隐藏")
	_ok(main._sel_status_more != null, "底部名签带「+N」角标控件")

	main._show_title()
	_ok(not main._quick_toggle.visible, "标题界面不显示快速模式开关")
	_ok(not main._hud_root.visible, "标题界面隐藏战斗 HUD")
	_ok(not main._card_panel.visible, "标题界面隐藏单位卡牌")

	main._fx.release()                 # 放掉音频流引用，退出时才不会报「资源仍在使用」
	main.queue_free()
	await create_timer(0.8).timeout    # 给音频线程几个混音周期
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
