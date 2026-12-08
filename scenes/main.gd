extends Node3D
## M0 验收场景：3D 六边形棋盘（灰盒），鼠标点选高亮格子。
##
## 只做「表现层」的事：生成棋盘网格、接收点选、高亮。
## 规则逻辑一律走 res://src/core/ 下的纯逻辑层，这里不碰。

const HexGrid = preload("res://src/core/hex_grid.gd")
const HexLayout = preload("res://src/render/hex_layout.gd")

var _tiles: Dictionary = {}          # Vector2i(axial) -> MeshInstance3D
var _selected := Vector2i(-999, -999)
var _default_mat: StandardMaterial3D
var _center_mat: StandardMaterial3D
var _highlight_mat: StandardMaterial3D
var _label: Label


func _ready() -> void:
	_build_materials()
	_build_board()
	_build_camera()
	_build_light()
	_build_ui()


func _build_materials() -> void:
	_default_mat = StandardMaterial3D.new()
	_default_mat.albedo_color = Color(0.5, 0.52, 0.56)

	_center_mat = StandardMaterial3D.new()
	_center_mat.albedo_color = Color(0.93, 0.58, 0.2)  # 中央魔法晶石

	_highlight_mat = StandardMaterial3D.new()
	_highlight_mat.albedo_color = Color(0.2, 0.75, 1.0)
	_highlight_mat.emission_enabled = true
	_highlight_mat.emission = Color(0.1, 0.4, 0.6)


func _build_board() -> void:
	var mesh := _build_hex_prism()
	for c in HexGrid.cells_in_radius(HexGrid.BOARD_RADIUS):
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.position = HexLayout.axial_to_world(c)
		mi.set_meta("axial", c)
		add_child(mi)
		_tiles[c] = mi
		mi.material_override = _center_mat if c == HexGrid.CENTER else _default_mat


func _build_hex_prism() -> ArrayMesh:
	var c := HexLayout.corners()
	var h := HexLayout.TILE_HEIGHT
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()

	# 顶面（y=h），法线 +Y
	var top := verts.size()
	for i in 6:
		verts.append(Vector3(c[i].x, h, c[i].y))
		norms.append(Vector3.UP)
	for i in range(1, 5):
		idx.append(top)
		idx.append(top + i)
		idx.append(top + i + 1)

	# 底面（y=0），法线 -Y（绕向相反）
	var bot := verts.size()
	for i in 6:
		verts.append(Vector3(c[i].x, 0.0, c[i].y))
		norms.append(Vector3.DOWN)
	for i in range(1, 5):
		idx.append(bot)
		idx.append(bot + i + 1)
		idx.append(bot + i)

	# 侧面 6 个四边形，各自向外法线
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
	cam.look_at_from_position(Vector3(0.0, 15.0, 11.0), Vector3(0.0, 0.0, 0.0))
	cam.current = true


func _build_light() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	add_child(light)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(12, 12)
	_label.add_theme_font_size_override("font_size", 20)
	layer.add_child(_label)
	_label.text = "M0 · 点击棋盘格子高亮"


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
	var hit := from + dir * t
	var axial := HexLayout.world_to_axial(hit)
	if not HexGrid.is_in_radius(axial):
		_label.text = "点到了棋盘外 (%d, %d)" % [axial.x, axial.y]
		return
	_select(axial)


func _select(axial: Vector2i) -> void:
	if _tiles.has(_selected):
		_tiles[_selected].material_override = _center_mat if _selected == HexGrid.CENTER else _default_mat
	_selected = axial
	_tiles[axial].material_override = _highlight_mat
	_label.text = "选中格子 axial = (%d, %d)" % [axial.x, axial.y]
