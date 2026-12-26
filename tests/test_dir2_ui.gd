extends SceneTree
## 风神翼龙「双管齐下」(dir2 输入) 的界面行为：
##   ① 激活技能 → 画出与被动「贯穿光束」同一口径的 6 方向 × 3 格黄色射线；
##   ② 点射线上任意一格（不必是相邻格）就选中该方向 → 那条射线的格子变红，其余仍是黄色；
##   ③ 同方向再点不提交；点射线外 / 被己方单位挡住的方向不提交并给出提示；
##   ④ 点第二条射线 → 提交 dir1/dir2，消耗 1○ 并记为已发动。
## 无头运行：godot --headless --path . --script res://tests/test_dir2_ui.gd

const MainScene = preload("res://scenes/main.tscn")
const ViewModel = preload("res://src/render/view_model.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")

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


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._start_from_title()
	await process_frame
	main._begin_battle()
	main._ai_enabled = false
	await process_frame

	# ── 找玩家 0 的风神翼龙（默认阵容含它）
	var ptero = null
	for u in main._game.state.units.values():
		if u.owner == 0 and u.unit_id == "wind_pterosaur":
			ptero = u
			break
	_ok(ptero != null, "默认阵容里有玩家 0 的风神翼龙")
	if ptero == null:
		_report()
		return
	ptero.charges = 2   # 让「双管齐下」(1 AP + 1○) 可发动

	# 先按视图模型算出被动贯穿光束的射线，按方向分组（用于后面「射线一致」比对）
	var vm: Dictionary = ViewModel.selection(main._game, ptero.id)
	var dir_cells := {}
	for item in vm.get("pierce_cells", []):
		var c0 := Vector2i(int(item[0]), int(item[1]))
		var dd: Vector2i = main._pierce_dir_of(ptero.position, c0)
		if dd == Vector2i.ZERO:
			continue
		if not dir_cells.has(dd):
			dir_cells[dd] = []
		(dir_cells[dd] as Array).append(c0)
	_ok(dir_cells.size() >= 2, "被动射线覆盖至少 2 个方向（%d）" % dir_cells.size())

	# 默认部署下风神翼龙在边角，射线上常常没人 —— 双管齐下「空挥不计费」。
	# 挪一个敌方单位到较长射线的最远格（敌人不阻挡射线；最远格保证不截断前面的格子），
	# 让技能有目标可打，后面的「提交」断言才有意义。
	var anchor_dir := Vector2i.ZERO
	for d in HexGrid.DIRECTIONS:
		if dir_cells.has(d) and (dir_cells[d] as Array).size() >= 2:
			anchor_dir = d
			break
	if anchor_dir != Vector2i.ZERO:
		var line_occupied := false
		var ray_set := {}
		for d in dir_cells:
			for c in dir_cells[d]:
				ray_set[c] = true
				if main._game.state.has_unit_at(c):
					line_occupied = true
		var acells: Array = dir_cells[anchor_dir]
		var anchor: Vector2i = acells[acells.size() - 1]
		if not line_occupied and not main._game.state.has_unit_at(anchor):
			for u in main._game.state.units.values():
				if u.owner != ptero.owner and not u.is_boss() and not ray_set.has(u.position):
					main._game.state.move_unit(u.id, anchor)
					break
		_ok(main._game.state.has_unit_at(anchor) or line_occupied, "至少一条射线上有单位（技能才有目标）")

	# ── 选中 → 取技能 → 激活
	main._select(ptero.id)
	var sk := {}
	for s in main._selection_cache.get("skills", []):
		if str(s.get("id", "")) == "pterosaur_double":
			sk = s
	_ok(not sk.is_empty(), "技能栏里有「双管齐下」")
	if sk.is_empty():
		_report()
		return
	_eq(str(sk.get("input", "")), "dir2", "双管齐下的输入类型是 dir2")

	# 被动「贯穿光束」的黄色格集合（视图模型，作为对照基准）
	var passive := {}
	for item in main._selection_cache.get("pierce_cells", []):
		passive[Vector2i(int(item[0]), int(item[1]))] = true
	_ok(not passive.is_empty(), "被动贯穿光束给出了黄色射线格")

	main._on_skill_chosen(sk)
	_eq(main._pending_skill, "pterosaur_double", "进入待选方向状态")
	_ok(main._pending_dir1 == Vector2i.ZERO, "尚未选第一个方向")

	# ── ① 激活技能后画出与被动一致的射线
	var rays: Dictionary = main._dir2_rays
	var ray_cells := {}
	for d in rays:
		for c in rays[d]:
			ray_cells[c] = true
	_ok(ray_cells.size() > 0, "画出黄色射线（%d 格）" % ray_cells.size())
	var same_rays: bool = ray_cells.size() == passive.size()
	if same_rays:
		for c in ray_cells:
			if not passive.has(c):
				same_rays = false
		for c in passive:
			if not ray_cells.has(c):
				same_rays = false
	_ok(same_rays, "射线格集合 == 被动贯穿光束的黄色格集合（%d vs %d）" % [ray_cells.size(), passive.size()])
	var yellow_all := true
	for c in ray_cells:
		if main._tiles[c].material_override != main._mat_dir:
			yellow_all = false
	_ok(yellow_all, "射线上的格子都是黄色（_mat_dir）")

	# ── ② 被己方单位挡住的方向：点了不算选
	var blocked_dir := Vector2i.ZERO
	for d in HexGrid.DIRECTIONS:
		if rays.has(d):
			continue
		var bc: Vector2i = ptero.position + d
		if not HexGrid.is_in_radius(bc):
			continue
		var bu = main._game.state.get_unit_at(bc)
		if bu != null and bu.owner == ptero.owner and bu.id != ptero.id:
			blocked_dir = d
			break
	if blocked_dir != Vector2i.ZERO:
		main._resolve_skill_input(ptero.position + blocked_dir)
		_ok(main._pending_dir1 == Vector2i.ZERO and main._pending_skill == "pterosaur_double",
			"被己方单位挡住的方向点了不算选")
		_ok(main._hint_label.text.contains("挡住"), "提示被己方单位挡住：" + main._hint_label.text)

	# ── ③ 选第一条射线（优先挑第 2 格可点的方向）
	var dir1 := Vector2i.ZERO
	if rays.has(anchor_dir) and (rays[anchor_dir] as Array).size() >= 2:
		dir1 = anchor_dir
	if dir1 == Vector2i.ZERO:
		for d in rays:
			if (rays[d] as Array).size() >= 2:
				dir1 = d
				break
	_ok(dir1 != Vector2i.ZERO, "存在至少 2 格的射线可点")
	if dir1 == Vector2i.ZERO:
		_report()
		return
	var d1_cells: Array = rays[dir1]

	main._resolve_skill_input(d1_cells[1])
	_ok(main._pending_dir1 == dir1, "点射线第 2 格 → 选中该方向")
	_ok(main._pending_skill == "pterosaur_double", "只选了一条射线，技能未提交")
	var red_all := true
	for c in d1_cells:
		if main._tiles[c].material_override != main._mat_attack:
			red_all = false
	_ok(red_all, "选中方向的 %d 格变红（_mat_attack）" % d1_cells.size())
	var rest_yellow := true
	for d in rays:
		if d == dir1:
			continue
		for c in rays[d]:
			if main._tiles[c].material_override != main._mat_dir:
				rest_yellow = false
	_ok(rest_yellow, "其余射线保持黄色")
	_eq(main._tiles[ptero.position].material_override, main._mat_select, "风神翼龙脚下保持选中色")

	# 同方向再点：不提交
	main._resolve_skill_input(d1_cells[0])
	_ok(main._pending_skill == "pterosaur_double" and main._pending_dir1 == dir1, "同方向再点不提交")
	_ok(main._hint_label.text.contains("不同"), "提示两个方向必须不同：" + main._hint_label.text)

	# 点射线外的格子：不提交
	var outside := Vector2i(-99, -99)
	var all_keys: Array = main._tiles.keys()
	all_keys.sort()
	for c in all_keys:
		if not ray_cells.has(c) and c != ptero.position:
			outside = c
			break
	if outside != Vector2i(-99, -99):
		main._resolve_skill_input(outside)
		_ok(main._pending_skill == "pterosaur_double" and main._pending_dir1 == dir1, "点射线外的格子不提交")
		_ok(main._hint_label.text.contains("黄色射线"), "点射线外给出提示：" + main._hint_label.text)

	# ── ④ 点第二条射线 → 提交
	var dir2 := Vector2i.ZERO
	for d in HexGrid.DIRECTIONS:
		if rays.has(d) and d != dir1:
			dir2 = d
			break
	_ok(dir2 != Vector2i.ZERO, "还有第二条射线可选")
	if dir2 != Vector2i.ZERO:
		var d2_cells: Array = rays[dir2]
		var charges_before: int = ptero.charges
		main._resolve_skill_input(d2_cells[0])
		_eq(main._pending_skill, "", "第二条射线选定后离开待输入状态")
		_ok(ptero.has_used_skill, "技能已发动（本回合已用 ★）")
		# 消耗 1○；命中掷骰若掷出白色骰还会 +○（上限 3），所以是「至少扣 1、最多回补 2」
		_ok(ptero.charges >= charges_before - 1 and ptero.charges <= mini(3, charges_before + 1),
			"消耗 1 个○（掷骰白骰可能回补）：%d → %d" % [charges_before, ptero.charges])

	# ── ⑤ 取消路径：技能输入中途取消 → 回到普通选中高亮，_dir2_rays 清空
	ptero.has_used_skill = false
	ptero.charges = 2
	main._select(ptero.id)
	main._on_skill_chosen(sk)
	_ok(not main._dir2_rays.is_empty(), "再次进入 dir2 状态有射线")
	main._cancel_pending()
	_ok(main._dir2_rays.is_empty() and main._pending_skill == "", "取消后射线数据清空、离开待输入状态")

	main.queue_free()
	_report()
	quit(0 if _fail == 0 else 1)


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("双管齐下界面全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
	print("==================================================")
