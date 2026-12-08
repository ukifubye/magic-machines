extends Node3D
## 表现层（R5/T3）：把 `Game` 装配出来的对局摆到 3D 棋盘上。
##
## 职责边界（与 CLAUDE.md 的约束一致）：
##   - 这里**不做任何规则判定**。可走格 / 可打目标 / 可用技能全部来自
##     `Game.available_for()`，文案与配色来自 `ViewModel`。
##   - 规则状态只读：本文件从不修改 `state.units`、`state.players`。
##   - 动作一律经 `Game.apply()`，再按返回的 `events` 更新画面。
##
## 当前是占位几何体棋子（圆柱 + 血量文字），Tripo3D 模型留给后续。

const HexGrid = preload("res://src/core/hex_grid.gd")
const HexLayout = preload("res://src/render/hex_layout.gd")
const Game = preload("res://src/core/game.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const ViewModel = preload("res://src/render/view_model.gd")

## 开局用的固定阵容（部署界面是后续 T3 的最后一步）。
const START_SEED := 20241209
const PICK_COUNT := 6

var _game = null

# 棋盘
var _tiles: Dictionary = {}          # Vector2i -> MeshInstance3D
var _hover_axial := Vector2i(-999, -999)
var _selected := -1                  # 选中单位的 instance_id
var _selection_cache: Dictionary = {}

# 材质
var _mat_default: StandardMaterial3D
var _mat_center: StandardMaterial3D
var _mat_move: StandardMaterial3D
var _mat_attack: StandardMaterial3D
var _mat_select: StandardMaterial3D
var _mat_dir: StandardMaterial3D

# 棋子
var _pieces: Dictionary = {}         # instance_id -> Node3D

# UI
var _hud_label: Label
var _log_label: Label
var _turn_button: Button
var _skill_panel: HBoxContainer
var _hint_label: Label

## 3D 名签用的字体。Label3D 不继承 2D UI 的字体回退，中文必须显式挂系统字体。
var _ui_font: Font = null

# 待完成的技能输入
var _pending_skill := ""
var _pending_input := ""
var _pending_from := -1


func _ready() -> void:
	_ui_font = _load_cjk_font()
	_build_materials()
	_build_board()
	_build_camera()
	_build_light()
	_build_ui()
	_start_new_game()


## 找一个能显示中文的系统字体。找不到就返回 null（Label3D 退回默认字体，中文会变框，
## 但不影响可玩性，也不该为了字体让整个场景起不来）。
func _load_cjk_font() -> Font:
	var candidates := [
		"/System/Library/Fonts/PingFang.ttc",              # macOS
		"/System/Library/Fonts/STHeiti Light.ttc",
		"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
		"/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
		"C:/Windows/Fonts/msyh.ttc",                        # Windows
		"C:/Windows/Fonts/simhei.ttf",
	]
	for path in candidates:
		if FileAccess.file_exists(path):
			var f := FontFile.new()
			if f.load_dynamic_font(path) == OK:
				return f
	return null


# ---------------------------------------------------------------- 开局

func _start_new_game() -> void:
	var sides: Array = [
		{"race": UnitData.RACE_DRAGON,
			"picks": _auto_picks(UnitData.RACE_DRAGON, 0),
			"slots": _auto_slots(0)},
		{"race": UnitData.RACE_ELF,
			"picks": _auto_picks(UnitData.RACE_ELF, 1),
			"slots": _auto_slots(1)},
	]
	var r: Dictionary = Game.start(START_SEED, sides)
	if not r["ok"]:
		_log("开局失败：%s" % r["error"])
		return
	_game = r["game"]
	_selected = -1
	_selection_cache = {}
	_pending_skill = ""
	_pending_input = ""
	_rebuild_pieces()
	_refresh_hud()
	_log("新开一局。")


## 自动选一手合法牌：先凑齐红黄蓝绿，再补满。
func _auto_picks(race: String, _seat: int) -> Array:
	var out: Array = []
	var colors := {}
	for id in UnitData.deployable(race):
		var c: int = UnitData.UNITS[id]["color"]
		if not colors.has(c):
			colors[c] = true
			out.append(id)
	for id in UnitData.deployable(race):
		if out.size() >= PICK_COUNT:
			break
		if not out.has(id):
			out.append(id)
	return out.slice(0, PICK_COUNT)


func _auto_slots(seat: int) -> Array:
	var out: Array = []
	for cell in Deployment.deploy_slots(2, seat).slice(0, PICK_COUNT):
		out.append([cell.x, cell.y])
	return out


# ---------------------------------------------------------------- 棋盘

func _build_materials() -> void:
	_mat_default = _mat(Color(0.46, 0.48, 0.53))
	_mat_center = _mat(Color(0.93, 0.58, 0.2), Color(0.35, 0.18, 0.02))
	_mat_move = _mat(Color(0.28, 0.72, 0.42), Color(0.05, 0.25, 0.10))
	_mat_attack = _mat(Color(0.86, 0.24, 0.24), Color(0.35, 0.04, 0.04))
	_mat_select = _mat(Color(0.25, 0.72, 1.0), Color(0.10, 0.35, 0.60))
	_mat_dir = _mat(Color(0.95, 0.78, 0.25), Color(0.30, 0.22, 0.02))


func _mat(albedo: Color, emission: Color = Color(0, 0, 0)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = 0.85
	if emission != Color(0, 0, 0):
		m.emission_enabled = true
		m.emission = emission
	return m


func _build_board() -> void:
	var mesh := _build_hex_prism()
	for c in HexGrid.cells_in_radius(HexGrid.BOARD_RADIUS):
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = HexLayout.axial_to_world(c)
		add_child(mi)
		_tiles[c] = mi
		_tile_default_color(c)


func _tile_default_color(c: Vector2i) -> void:
	_tiles[c].material_override = _mat_center if c == HexGrid.CENTER else _mat_default


func _build_hex_prism() -> ArrayMesh:
	var c := HexLayout.corners()
	var h := HexLayout.TILE_HEIGHT
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()

	var top := verts.size()
	for i in 6:
		verts.append(Vector3(c[i].x, h, c[i].y))
		norms.append(Vector3.UP)
	for i in range(1, 5):
		idx.append(top)
		idx.append(top + i)
		idx.append(top + i + 1)

	var bot := verts.size()
	for i in 6:
		verts.append(Vector3(c[i].x, 0.0, c[i].y))
		norms.append(Vector3.DOWN)
	for i in range(1, 5):
		idx.append(bot)
		idx.append(bot + i + 1)
		idx.append(bot + i)

	for i in 6:
		var j := (i + 1) % 6
		var a := Vector2(c[i].x, c[i].y)
		var b := Vector2(c[j].x, c[j].y)
		var n := Vector3((a.x + b.x) * 0.5, 0.0, (a.y + b.y) * 0.5).normalized()
		var s := verts.size()
		verts.append(Vector3(a.x, 0.0, a.y))
		verts.append(Vector3(b.x, 0.0, b.y))
		verts.append(Vector3(b.x, h, b.y))
		verts.append(Vector3(a.x, h, a.y))
		for _n in 4:
			norms.append(n)
		idx.append(s)
		idx.append(s + 1)
		idx.append(s + 2)
		idx.append(s)
		idx.append(s + 2)
		idx.append(s + 3)

	var arr := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	arr.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return arr


func _build_camera() -> void:
	var cam := Camera3D.new()
	add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 17.0, 14.0), Vector3(0.0, 0.0, -0.5))
	cam.fov = 55.0
	cam.current = true


func _build_light() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-58.0, -40.0, 0.0)
	light.light_energy = 1.1
	add_child(light)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.09, 0.10, 0.13)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.60, 0.72)
	e.ambient_light_energy = 0.6
	env.environment = e
	add_child(env)


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# ── 左上：状态栏（锚定左上，不写死像素，窗口缩放也不会跑偏）
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(12, 10)
	panel.size = Vector2(440, 92)
	var vbox := VBoxContainer.new()
	panel.add_child(vbox)
	layer.add_child(panel)

	_hud_label = Label.new()
	_hud_label.add_theme_font_size_override("font_size", 17)
	vbox.add_child(_hud_label)

	_log_label = Label.new()
	_log_label.add_theme_font_size_override("font_size", 13)
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_label.custom_minimum_size = Vector2(410, 42)
	vbox.add_child(_log_label)

	# ── 右上：按钮（锚定右上）
	_turn_button = Button.new()
	_turn_button.text = "结束回合"
	_turn_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_turn_button.size = Vector2(120, 34)
	_turn_button.position = Vector2(-132, 14)
	_turn_button.pressed.connect(_on_end_turn)
	layer.add_child(_turn_button)

	var restart := Button.new()
	restart.text = "重开一局"
	restart.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	restart.size = Vector2(120, 30)
	restart.position = Vector2(-132, 54)
	restart.pressed.connect(_start_new_game)
	layer.add_child(restart)

	# ── 底部：技能栏 + 提示（锚定底部中央，之前的写死 y=660 在 648 高的窗口里根本看不见）
	_skill_panel = HBoxContainer.new()
	_skill_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_skill_panel.offset_top = -92
	_skill_panel.offset_bottom = -58
	_skill_panel.offset_left = 16
	_skill_panel.offset_right = -16
	_skill_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	layer.add_child(_skill_panel)

	_hint_label = Label.new()
	_hint_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint_label.offset_top = -50
	_hint_label.offset_bottom = -22
	_hint_label.offset_left = 16
	_hint_label.offset_right = -16
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 14)
	layer.add_child(_hint_label)


func _refresh_hud() -> void:
	if _game == null:
		return
	var h: Dictionary = ViewModel.hud(_game)
	_hud_label.text = h["text"]
	_turn_button.disabled = not h["can_end_turn"]
	_hint_label.text = ""


func _log(msg: String) -> void:
	if _log_label != null:
		_log_label.text = msg


# ---------------------------------------------------------------- 棋子

func _rebuild_pieces() -> void:
	for node in _pieces.values():
		node.queue_free()
	_pieces.clear()
	if _game == null:
		return
	for p in ViewModel.pieces(_game):
		_pieces[p["id"]] = _make_piece(p)


## 不重建节点，只把现有棋子的位置 / 血量 / 充能改到最新。
## 每次动作后走这条路：重建会让棋子闪一帧，也会白白丢掉节点引用。
func _sync_pieces() -> void:
	if _game == null:
		return
	var alive := {}
	for p in ViewModel.pieces(_game):
		alive[p["id"]] = true
		var node: Node3D = _pieces.get(p["id"])
		if node == null:
			_pieces[p["id"]] = _make_piece(p)   # 新单位（召唤 / 生产）
			continue
		var cell := Vector2i(int(p["pos"][0]), int(p["pos"][1]))
		node.position = HexLayout.axial_to_world(cell)
		var label := node.get_node_or_null("Info")
		if label != null:
			label.text = _piece_short_text(p)
	# 清理已阵亡的棋子
	for id in _pieces.keys():
		if not alive.has(id):
			_pieces[id].queue_free()
			_pieces.erase(id)


func _make_piece(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var cell := Vector2i(int(p["pos"][0]), int(p["pos"][1]))
	root.position = HexLayout.axial_to_world(cell)

	var mesh := CylinderMesh.new()
	var r := 0.52 if p["is_boss"] else 0.40
	mesh.top_radius = r
	mesh.bottom_radius = r * 1.08
	mesh.height = 0.95 if p["is_boss"] else 0.55
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position.y = HexLayout.TILE_HEIGHT + mesh.height * 0.5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = p["color"]
	mat.roughness = 0.6
	if p["is_boss"]:
		mat.emission_enabled = true
		mat.emission = (p["color"] as Color) * 0.35
	mi.material_override = mat
	root.add_child(mi)

	# 3D 名签只放「血量 + 充能」这种短文本：相邻 6 格的名牌一定会横向撞在一起，
	# 名字交给状态栏显示（选中时刷新），比在棋盘上硬塞可读得多。
	var label := Label3D.new()
	label.name = "Info"   # _sync_pieces 靠这个名字原地更新文案
	label.text = _piece_short_text(p)
	label.font = _ui_font
	label.font_size = 56
	label.pixel_size = 0.0062
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true      # 名签不被棋子挡住
	label.modulate = Color.WHITE
	label.outline_size = 14
	label.outline_modulate = Color(0, 0, 0, 0.92)
	label.position = Vector3(0, 1.45 if p["is_boss"] else 1.15, 0)
	root.add_child(label)
	# 主将额外挂一个名字（全场只有两个，不会互相撞）
	if p["is_boss"]:
		var title := Label3D.new()
		title.name = "Title"
		title.text = str(p["name"])
		title.font = _ui_font
		title.font_size = 44
		title.pixel_size = 0.0050
		title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		title.no_depth_test = true
		title.modulate = Color(1.0, 0.92, 0.6)
		title.outline_size = 14
		title.outline_modulate = Color(0, 0, 0, 0.92)
		title.position = Vector3(0, 2.05, 0)
		root.add_child(title)

	add_child(root)
	return root


func _piece_at(cell: Vector2i) -> int:
	if _game == null:
		return -1
	var u = _game.state.get_unit_at(cell)
	return -1 if u == null else u.id


## 棋子头顶只显示「生命 + 充能」，名字交给状态栏。
func _piece_short_text(p: Dictionary) -> String:
	return "❤%s  %s" % [p["hp_text"], p["charges_text"]]


# ---------------------------------------------------------------- 输入

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_pick(event.position)


func _pick(screen_pos: Vector2) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return
	var t := -from.y / dir.y
	if t <= 0.0:
		return
	var axial := HexLayout.world_to_axial(from + dir * t)
	if not HexGrid.is_in_radius(axial):
		return
	_on_cell(axial)


func _on_cell(cell: Vector2i) -> void:
	if _game == null:
		return
	if _game.state.game_over:
		_log("对局已结束，点「重开一局」。")
		return

	# ① 正在等技能输入
	if _pending_skill != "":
		_resolve_skill_input(cell)
		return

	# ② 点可走格 → 移动
	if _selected >= 0 and _in_list(_selection_cache.get("move_cells", []), cell):
		_submit({"type": "move", "actor": _selected, "to": [cell.x, cell.y]})
		return

	# ③ 点可打目标 → 攻击
	if _selected >= 0:
		var targets: Dictionary = _selection_cache.get("attack_targets", {})
		if targets.has(cell):
			var actor = _game.state.units.get(_selected)
			# 贯穿单位点目标 = 朝那个方向直线攻击
			if actor != null and actor.has_trait(UnitData.TRAIT_PIERCE_LASER):
				var d: Vector2i = _dir_towards(_selected, cell)
				_submit({"type": "attack", "actor": _selected, "args": {"dir": [d.x, d.y]}})
			else:
				_submit({"type": "attack", "actor": _selected, "target": int(targets[cell])})
			return

	# ④ 点己方单位 → 选中
	var uid := _piece_at(cell)
	if uid >= 0 and _game.state.units[uid].owner == _game.state.current_player:
		_select(uid)
		return

	# ⑤ 点别处 → 取消
	_select(-1)


func _dir_towards(unit_id: int, cell: Vector2i) -> Vector2i:
	var u = _game.state.units[unit_id]
	var delta: Vector2i = cell - u.position
	var dist: int = maxi(abs(delta.x), abs(delta.y))
	if dist == 0:
		return Vector2i.ZERO
	return Vector2i(delta.x / dist, delta.y / dist)


func _in_list(list: Array, cell: Vector2i) -> bool:
	for item in list:
		if int(item[0]) == cell.x and int(item[1]) == cell.y:
			return true
	return false


# ---------------------------------------------------------------- 选中与高亮

func _select(unit_id: int) -> void:
	_clear_highlights()
	_selected = unit_id
	_selection_cache = {}
	_clear_skill_buttons()
	if unit_id < 0:
		_refresh_hud()
		return
	_selection_cache = ViewModel.selection(_game, unit_id)
	for cell in _selection_cache.get("move_cells", []):
		_set_tile(Vector2i(int(cell[0]), int(cell[1])), _mat_move)
	for cell in _selection_cache.get("attack_cells", []):
		_set_tile(Vector2i(int(cell[0]), int(cell[1])), _mat_attack)
	var u = _game.state.units[unit_id]
	_set_tile(u.position, _mat_select)
	_build_skill_buttons(_selection_cache.get("skills", []))
	_refresh_hud()
	var p: Dictionary = ViewModel.piece_of(u)
	_log("已选中：%s（❤%s  %s）" % [p["name"], p["hp_text"], p["charges_text"]])


func _clear_highlights() -> void:
	for c in _tiles.keys():
		_tiles[c].material_override = _mat_center if c == HexGrid.CENTER else _mat_default


func _set_tile(cell: Vector2i, mat: StandardMaterial3D) -> void:
	if _tiles.has(cell):
		_tiles[cell].material_override = mat


func _build_skill_buttons(skills: Array) -> void:
	for child in _skill_panel.get_children():
		child.queue_free()
	if skills.is_empty():
		return
	for s in skills:
		var b := Button.new()
		var cost: int = int(s["cost"])
		b.text = str(s["name"]) + ("" if cost == 0 else " (%d○)" % cost)
		b.custom_minimum_size = Vector2(130, 34)
		b.pressed.connect(_on_skill_chosen.bind(s))
		_skill_panel.add_child(b)


func _clear_skill_buttons() -> void:
	for child in _skill_panel.get_children():
		child.queue_free()


# ---------------------------------------------------------------- 技能输入

func _on_skill_chosen(s: Dictionary) -> void:
	var input: String = s["input"]
	_pending_skill = s["id"]
	_pending_input = input
	_pending_from = -1
	if input == "none":
		_do_skill({})
		return
	_clear_highlights_preserve_select()
	_hint_label.text = _input_hint(input, str(s["name"]))
	if input == "amount":
		_show_amount_buttons(s)


func _input_hint(input: String, name: String) -> String:
	match input:
		"enemy": return "「%s」：点一个敌方单位" % name
		"ally": return "「%s」：点一个己方单位" % name
		"dest": return "「%s」：点一个落点格" % name
		"dir": return "「%s」：点一个相邻格决定方向" % name
		"dir2": return "「%s」：依次点两个相邻格" % name
		"from_to": return "「%s」：先后点两个己方单位" % name
		"amount": return "「%s」：选数量" % name
	return ""


func _clear_highlights_preserve_select() -> void:
	_clear_highlights()
	if _selected >= 0 and _game.state.units.has(_selected):
		_set_tile(_game.state.units[_selected].position, _mat_select)


func _show_amount_buttons(s: Dictionary) -> void:
	for child in _skill_panel.get_children():
		child.queue_free()
	var u = _game.state.units[_selected]
	var cap: int = ViewModel.max_amount(u)
	for n in range(1, mini(cap, 3) + 1):
		var b := Button.new()
		b.text = "×%d" % n
		b.custom_minimum_size = Vector2(70, 34)
		b.pressed.connect(_do_skill.bind({"amount": n}))
		_skill_panel.add_child(b)
	var cancel := Button.new()
	cancel.text = "取消"
	cancel.custom_minimum_size = Vector2(70, 34)
	cancel.pressed.connect(_cancel_pending)
	_skill_panel.add_child(cancel)


func _cancel_pending() -> void:
	_pending_skill = ""
	_pending_input = ""
	_pending_from = -1
	_select(_selected)


func _resolve_skill_input(cell: Vector2i) -> void:
	var uid := _piece_at(cell)
	match _pending_input:
		"enemy":
			if uid >= 0 and _game.state.units[uid].owner != _game.state.current_player:
				_do_skill({"target": uid})
			return
		"ally":
			if uid >= 0 and _game.state.units[uid].owner == _game.state.current_player:
				_do_skill({"target": uid})
			return
		"dest":
			_do_skill({"dest": [cell.x, cell.y]})
			return
		"dir":
			var d: Vector2i = _dir_towards(_selected, cell)
			if d != Vector2i.ZERO:
				_do_skill({"dir": [d.x, d.y]})
			return
		"from_to":
			if uid >= 0 and _game.state.units[uid].owner == _game.state.current_player:
				if _pending_from < 0:
					_pending_from = uid
					_hint_label.text = "再点第二个己方单位（充能转移的接收方）"
				else:
					_do_skill({"from": _pending_from, "to": uid, "amount": 1})
			return


func _do_skill(args: Dictionary) -> void:
	var skill_id := _pending_skill
	_pending_skill = ""
	_pending_input = ""
	_pending_from = -1
	_submit({"type": "skill", "actor": _selected, "skill": skill_id, "args": args})


# ---------------------------------------------------------------- 提交动作

func _submit(partial: Dictionary) -> void:
	if _game == null:
		return
	var action := partial.duplicate()
	action["seq"] = _game.state.next_seq
	action["player"] = _game.state.current_player
	var r: Dictionary = _game.apply(action)
	if not r["ok"]:
		_log("✗ %s" % _error_text(r["error"]))
		_select(_selected)   # 刷新一次高亮（比如 AP 用完）
		return
	_log(_describe(r["events"]))
	_after_action()


func _error_text(code: String) -> String:
	match code:
		"seq_out_of_order": return "动作序号错位"
		"not_action_phase": return "现在不是行动阶段"
		"not_your_turn": return "还没轮到你"
		"no_action_points": return "行动点已用完"
		"already_moved": return "这个单位本回合已经移动过"
		"already_attacked": return "这个单位本回合已经攻击过"
		"already_used_skill": return "这个单位本回合已经用过技能"
		"unreachable": return "那个格子走不到"
		"invalid_target": return "目标不合法"
		"invalid_skill": return "这个单位没有该技能"
		"cannot_use_skill": return "充能不足或状态不允许"
		"skill_failed": return "技能未生效（目标或条件不满足）"
		"bad_args": return "参数不合法"
		"unit_stunned": return "该单位被晕眩"
		_: return code


func _describe(events: Array) -> String:
	var parts: Array = []
	for ev in events:
		match ev["type"]:
			"moved": parts.append("移动")
			"damaged":
				if int(ev["amount"]) >= 0:
					parts.append("造成 %d 点伤害" % int(ev["amount"]))
			"dice":
				if int(ev["hits"]) >= 0:
					parts.append("命中 %d" % int(ev["hits"]))
				parts.append("掷出 %s" % str(ev["dice"]))
			"died": parts.append("单位阵亡")
			"game_over": parts.append("对局结束，玩家 %d 获胜" % (int(ev["winner"]) + 1) if int(ev["winner"]) >= 0 else "对局结束")
			"turn_end": parts.append("回合结束")
			"skill": parts.append("发动技能")
			"charged": parts.append("充能 +%d" % int(ev["amount"]))
			"pushed": parts.append("击退")
	return " · ".join(parts) if not parts.is_empty() else "已执行"


func _after_action() -> void:
	_sync_pieces()
	# 单位可能阵亡：选中失效就清掉
	if _selected >= 0 and not _game.state.units.has(_selected):
		_selected = -1
		_selection_cache = {}
		_clear_skill_buttons()
	_clear_highlights()
	if _selected >= 0:
		_select(_selected)
	else:
		_refresh_hud()


func _on_end_turn() -> void:
	if _game == null:
		return
	_pending_skill = ""
	_pending_input = ""
	_submit({"type": "end_turn"})
	_selected = -1
	_selection_cache = {}
	_clear_highlights()
	_clear_skill_buttons()
	_refresh_hud()
