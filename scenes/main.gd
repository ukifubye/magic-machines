extends Node3D
## 表现层（R5/T3）：把 `Game` 装配出来的对局摆到 3D 棋盘上。
##
## 职责边界（与 CLAUDE.md 的约束一致）：
##   - 这里**不做任何规则判定**。可走格 / 可打目标 / 可用技能全部来自
##     `Game.available_for()`，文案与配色来自 `ViewModel`。
##   - 规则状态只读：本文件从不修改 `state.units`、`state.players`。
##   - 动作一律经 `Game.apply()`，再按返回的 `events` 更新画面。
##
## 16 个可玩单位已接入 Tripo3D GLB 模型（`UNIT_MODELS` 映射）；占位圆柱仅作兜底。

const HexGrid = preload("res://src/core/hex_grid.gd")
const HexLayout = preload("res://src/render/hex_layout.gd")
const Game = preload("res://src/core/game.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const Deployment = preload("res://src/core/deployment.gd")
const ViewModel = preload("res://src/render/view_model.gd")
const BattleAI = preload("res://src/ai/battle_ai.gd")

## 每局随机种子。原先写死常量会让每一局逐骰复现（同一布阵 → 同一结果），
## 评审玩第二遍就会发现「这游戏是脚本」。种子仍存进 `BattleState`，
## 联网（无状态同步）要求双方用同一个种子，所以它必须是显式状态而不是隐式的时钟。
const SEED_RANGE := 1000000

## 状态栏保留最近几条动作结果。只显示一条会被下一次选中立刻覆盖，
## 玩家永远看不到「造成 3 点伤害 · 命中 2」。
const LOG_HISTORY_MAX := 3

## 三个阶段：标题 → 布阵 → 战斗。布阵期 `_game` 为 null，棋盘上只有预览棋子。
const PHASE_TITLE := "title"
const PHASE_DEPLOY := "deploy"
const PHASE_BATTLE := "battle"

var _my_race := UnitData.RACE_DRAGON   # 玩家阵营，标题界面选择
var _quick_mode := false              # 快速模式：6 选 4，更快一局

## 玩家 1 由 `BattleAI` 托管。每步之间留间隔，否则一回合瞬间打完看不清。
const AI_PLAYER := 1
const AI_STEP_DELAY := 0.45

var _phase := PHASE_TITLE
var _game = null

## 本局种子。测试可以预先赋值来固定骰子序列。
var _seed := 0

## AI 托管开关与运行标记（测试里关掉 / 把延迟设 0 就能同步跑）。
var _ai_enabled := true
var _ai_running := false
var _ai_step_delay := AI_STEP_DELAY

# 布阵（玩家 0）
var _deploy_picks: Array = []        # 固定阵容：6 个 unit_id
var _deploy_slots: Array = []        # 己方 6 个 • 位（Vector2i）
var _deploy_assign: Dictionary = {}  # unit_id -> Vector2i
var _deploy_selected := ""           # 拿起待落位的 unit_id，"" 表示没有
var _deploy_pieces: Dictionary = {}  # unit_id -> Node3D（预览棋子）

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
var _start_button: Button
var _skill_panel: HBoxContainer
var _bench_panel: HBoxContainer
var _hint_label: Label
var _hud_panel: PanelContainer
var _restart_button: Button
var _to_title_button: Button

# 标题 / 规则画面
var _title_layer: CanvasLayer
var _title_panel: VBoxContainer
var _rules_panel: PanelContainer

## 3D 名签用的字体。Label3D 不继承 2D UI 的字体回退，中文必须显式挂系统字体。
var _ui_font: Font = null

# 待完成的技能输入
var _pending_skill := ""
var _pending_input := ""
var _pending_from := -1
## dir2 输入（双管齐下）暂存第一个方向；ZERO 表示还没选。
var _pending_dir1 := Vector2i.ZERO

# 状态栏动作记录（保留最近 LOG_HISTORY_MAX 条）
var _log_history: Array[String] = []


func _ready() -> void:
	_ui_font = _load_cjk_font()
	if _ui_font != null:
		ThemeDB.fallback_font = _ui_font
	_build_materials()
	_build_board()
	_build_camera()
	_build_light()
	_build_ui()
	_build_title_ui()
	_show_title()


## 载入中文字体：优先用打进 res:// 的 CJK 子集（Web 导出时评审浏览器没有本机字体，
## 绝不能依赖系统字体路径）；开发机兜底读系统字体。
## 子集来源：Noto Sans SC（SIL OFL，可再分发），只保留项目实际用到的 1115 个字符。
## 旧版是 macOS Hiragino 的子集——Apple 授权不可再分发，已替换。
func _load_cjk_font() -> Font:
	var f := FontFile.new()
	if f.load_dynamic_font("res://assets/fonts/CJK.ttf") == OK:
		return f
	for path in ["/System/Library/Fonts/Hiragino Sans GB.ttc", "/System/Library/Fonts/STHeiti Light.ttc"]:
		if FileAccess.file_exists(path):
			var ff := FontFile.new()
			if ff.load_dynamic_font(path) == OK:
				return ff
	return null


# ---------------------------------------------------------------- 开局

## 重开 = 回到布阵阶段。旧对局直接丢弃，没有"接手残局"的路径。
func _start_new_game() -> void:
	_phase = PHASE_DEPLOY
	_game = null
	_selected = -1
	_selection_cache = {}
	_pending_skill = ""
	_pending_input = ""
	_pending_from = -1
	_pending_dir1 = Vector2i.ZERO
	_seed = _new_seed()
	_log_history.clear()

	_deploy_picks = Deployment.default_lineup(_my_race)
	_deploy_slots = Deployment.deploy_slots(2, 0)
	_deploy_assign = {}
	_deploy_selected = ""
	_clear_pieces()
	_rebuild_deploy_pieces()
	_auto_pick_next()            # 先决定手上拿谁，再刷新界面才有正确的提示
	_refresh_deploy_ui()
	_log("布阵阶段：点下方的单位选中，再点亮的格子落位；点已摆好的棋子可取回。")


## 把布阵结果提交给 `Game.start`。走的是与自动开局完全相同的入口，
## 校验交给 `Deployment.validate_placement` / `Game.start`，这里不重复判定。
## 按种族选阵容：标准局全上；快速模式（4 个）一色挑一个，保证红黄蓝绿四色齐全。
## 用 id 排序的确定性顺序挑每种颜色的第一个，可复现截图 / 测试。
func _pick_lineup(race: String, count: int) -> Array:
	var lineup: Array = Deployment.default_lineup(race)
	if lineup.size() <= count:
		return lineup
	var seen := {}
	var out: Array = []
	for uid in lineup:
		var c = int(UnitData.get_unit(uid).get("color", 0))
		if not seen.has(c):
			seen[c] = true
			out.append(uid)
	return out.slice(0, count)


func _begin_battle() -> void:
	if _phase != PHASE_DEPLOY:
		return
	var count: int = Deployment.deploy_count(2, _quick_mode)
	if _deploy_assign.size() != count:
		_log("还有 %d 个单位没摆。" % (count - _deploy_assign.size()))
		return

	# picks 与 slots 必须一一对应，所以按槽位顺序一次生成（也是确定性顺序）。
	# 快速模式只摆 4 个，空槽跳过。
	var picks: Array = []
	var slots: Array = []
	for cell in _deploy_slots:
		var uid := _unit_at_slot(cell)
		if uid != "":
			picks.append(uid)
			slots.append([cell.x, cell.y])

	var enemy_lineup: Array = _pick_lineup(_enemy_race(), count)
	var sides: Array = [
		{"race": _my_race, "picks": picks, "slots": slots},
		{"race": _enemy_race(),
			"picks": enemy_lineup,
			"slots": _auto_slots(1)},
	]
	var r: Dictionary = Game.start(_seed, sides, _quick_mode)
	if not r["ok"]:
		_log("开局失败：%s" % r["error"])
		return

	_game = r["game"]
	_phase = PHASE_BATTLE
	_deploy_selected = ""
	_clear_pieces()          # 丢掉全部布阵预览（含主将幽灵）
	_rebuild_pieces()
	_refresh_battle_ui()
	_log("战斗开始（种子 %06d）。" % _seed)


## 敌方（2 号玩家）由机器自动摆成默认落位。将来 AI 接管时替换这一处即可。
func _auto_slots(seat: int) -> Array:
	var out: Array = []
	for cell in Deployment.deploy_slots(2, seat).slice(0, Deployment.deploy_count(2, _quick_mode)):
		out.append([cell.x, cell.y])
	return out


# ---------------------------------------------------------------- 布阵

## 点棋盘：布阵期只处理部署位，战斗期走原来的行动流程。
func _on_deploy_cell(cell: Vector2i) -> void:
	if not _deploy_slots.has(cell):
		_log("那不是你的部署位。")
		return

	var occupant := _unit_at_slot(cell)

	# 点已占格：拿起该单位；若它正好是手上这个，则取回板凳
	if occupant != "":
		if occupant == _deploy_selected:
			_deploy_assign.erase(occupant)
			_deploy_selected = ""
			_log("已取回 %s。" % _unit_name(occupant))
			_auto_pick_next()
		else:
			_deploy_selected = occupant
			_log("拿起 %s：点空格子放下，或再点它一次取回。" % _unit_name(occupant))
		_rebuild_deploy_pieces()
		_refresh_deploy_ui()
		return

	# 点空格：手上没单位就提示
	if _deploy_selected == "":
		_log("先在下方选一个单位。")
		return

	var uid := _deploy_selected
	_deploy_assign[uid] = cell
	_deploy_selected = ""
	_log("%s → (%d, %d)。" % [_unit_name(uid), cell.x, cell.y])
	_auto_pick_next()
	_rebuild_deploy_pieces()
	_refresh_deploy_ui()


## 点板凳：选中该单位；若已落位则先取回。
func _on_bench_unit(unit_id: String) -> void:
	if _phase != PHASE_DEPLOY:
		return
	if _deploy_assign.has(unit_id):
		_deploy_assign.erase(unit_id)
		_log("%s 已取回。" % _unit_name(unit_id))
	_rebuild_deploy_pieces()
	_deploy_selected = unit_id
	_refresh_deploy_ui()


func _unit_at_slot(cell: Vector2i) -> String:
	for uid in _deploy_picks:
		if _deploy_assign.get(uid) == cell:
			return uid
	return ""


func _unit_name(unit_id: String) -> String:
	return str(UnitData.get_unit(unit_id).get("name", unit_id))


## 摆好一个后自动接着选下一个没摆的，连点格子就能摆满。
func _auto_pick_next() -> void:
	if _deploy_selected != "":
		return
	for uid in _deploy_picks:
		if not _deploy_assign.has(uid):
			_deploy_selected = uid
			return
	_deploy_selected = ""


func _my_boss_id() -> String:
	for id in UnitData.bosses():
		if str(UnitData.get_unit(id).get("race", "")) == _my_race:
			return str(id)
	return ""


## 布阵期只画「主将 + 已落位单位」的预览棋子，全部用 unit_id 当键。
func _rebuild_deploy_pieces() -> void:
	for node in _deploy_pieces.values():
		node.queue_free()
	_deploy_pieces.clear()
	var boss := _my_boss_id()
	if boss != "":
		var bc: Vector2i = Deployment.boss_position(2, 0)
		_deploy_pieces[boss] = _make_piece(ViewModel.deploy_piece(boss, bc, 0))
	for uid in _deploy_picks:
		if _deploy_assign.has(uid):
			_deploy_pieces[uid] = _make_piece(ViewModel.deploy_piece(uid, _deploy_assign[uid], 0))


func _highlight_deploy_slots() -> void:
	_clear_highlights()
	for cell in _deploy_slots:
		_set_tile(cell, _mat_dir if _unit_at_slot(cell) != "" else _mat_move)
	if _deploy_selected != "" and _deploy_assign.has(_deploy_selected):
		_set_tile(_deploy_assign[_deploy_selected], _mat_select)
	# 主将固定位单独标出来（不可移动，只是让玩家看清阵型）
	_set_tile(Deployment.boss_position(2, 0), _mat_center)


## 骰子颜色 → 中文单字。快速模式「6 选 4」要一色挑一个，板凳按钮得标出来。
func _die_color_name(color: int) -> String:
	match color:
		UnitData.DieColor.RED: return "红"
		UnitData.DieColor.YELLOW: return "黄"
		UnitData.DieColor.BLUE: return "蓝"
		UnitData.DieColor.GREEN: return "绿"
		UnitData.DieColor.BLACK: return "黑"
		UnitData.DieColor.WHITE: return "白"
	return "?"


func _refresh_bench() -> void:
	for child in _bench_panel.get_children():
		_bench_panel.remove_child(child)
		child.queue_free()
	for uid in _deploy_picks:
		var b := Button.new()
		var color: int = int(UnitData.get_unit(uid).get("color", 0))
		b.text = ("✓ " if _deploy_assign.has(uid) else "") + _unit_name(uid) + " · " + _die_color_name(color)
		b.custom_minimum_size = Vector2(160, 34)
		if uid == _deploy_selected:
			b.modulate = Color(1.0, 0.94, 0.55)
		b.pressed.connect(_on_bench_unit.bind(uid))
		_bench_panel.add_child(b)


func _refresh_deploy_ui() -> void:
	_highlight_deploy_slots()
	_refresh_bench()
	var total: int = Deployment.deploy_count(2, _quick_mode)
	if _hud_label != null:
		_hud_label.text = "布阵 · %s · 已放置 %d/%d" % [_race_name(), _deploy_assign.size(), total]
	_hint_label.visible = true       # 从标题返回后曾被隐藏，这里必须设回
	_turn_button.visible = false
	_start_button.visible = true
	_start_button.disabled = _deploy_assign.size() < Deployment.deploy_count(2, _quick_mode)
	_skill_panel.visible = false
	_bench_panel.visible = true
	if _deploy_selected != "":
		_hint_label.text = "「%s」待落位：点一个亮的格子。" % _unit_name(_deploy_selected)
	else:
		_hint_label.text = "点下方单位 → 点亮的格子落位。"


func _refresh_battle_ui() -> void:
	_turn_button.visible = true
	_start_button.visible = false
	_bench_panel.visible = false
	_skill_panel.visible = true
	_hint_label.visible = true
	_clear_highlights()          # 布阵阶段的黄/绿格不能带进战斗
	_refresh_hud()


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
	_hud_panel = panel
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

	# 布阵阶段用「开始战斗」占同一个位置；两个按钮互斥显示
	_start_button = Button.new()
	_start_button.text = "开始战斗"
	_start_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_start_button.size = Vector2(120, 34)
	_start_button.position = Vector2(-132, 14)
	_start_button.pressed.connect(_begin_battle)
	layer.add_child(_start_button)

	var restart := Button.new()
	_restart_button = restart
	restart.text = "重开一局"
	restart.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	restart.size = Vector2(120, 30)
	restart.position = Vector2(-132, 54)
	restart.pressed.connect(_start_new_game)
	layer.add_child(restart)

	var to_title := Button.new()
	_to_title_button = to_title
	to_title.text = "返回标题"
	to_title.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	to_title.size = Vector2(120, 30)
	to_title.position = Vector2(-132, 88)
	to_title.pressed.connect(_show_title)
	layer.add_child(to_title)

	# ── 底部：技能栏 + 提示（锚定底部中央，之前的写死 y=660 在 648 高的窗口里根本看不见）
	_skill_panel = HBoxContainer.new()
	_skill_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_skill_panel.offset_top = -92
	_skill_panel.offset_bottom = -58
	_skill_panel.offset_left = 16
	_skill_panel.offset_right = -16
	_skill_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	layer.add_child(_skill_panel)

	# 布阵阶段的「板凳」：与技能栏同位置，两阶段互斥显示
	_bench_panel = HBoxContainer.new()
	_bench_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bench_panel.offset_top = -92
	_bench_panel.offset_bottom = -58
	_bench_panel.offset_left = 16
	_bench_panel.offset_right = -16
	_bench_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	layer.add_child(_bench_panel)

	_hint_label = Label.new()
	_hint_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint_label.offset_top = -50
	_hint_label.offset_bottom = -22
	_hint_label.offset_left = 16
	_hint_label.offset_right = -16
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 14)
	layer.add_child(_hint_label)


# ---------------------------------------------------------------- 标题 / 规则

func _build_title_ui() -> void:
	_title_layer = CanvasLayer.new()
	_title_layer.layer = 10
	add_child(_title_layer)

	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.05, 0.06, 0.09, 0.97)
	_title_layer.add_child(bg)

	# 左右阵营角色立绘（同源素材，锚到底部）
	_title_layer.add_child(_make_char("res://assets/ui/mechanical_dragon_lord.png", true))
	_title_layer.add_child(_make_char("res://assets/ui/elf_queen.png", false))

	_title_panel = VBoxContainer.new()
	_title_panel.set_anchors_preset(Control.PRESET_CENTER)
	_title_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_title_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_panel.add_theme_constant_override("separation", 14)
	_title_layer.add_child(_title_panel)

	var title := Label.new()
	title.text = "Magic & Machines"
	title.add_theme_font_size_override("font_size", 54)
	title.add_theme_color_override("font_color", Color(0.78, 0.9, 0.97))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_panel.add_child(title)

	var sub := Label.new()
	sub.text = "机 械 魔 法 战 棋"
	sub.add_theme_font_size_override("font_size", 26)
	sub.add_theme_color_override("font_color", Color(0.62, 0.66, 0.72))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_panel.add_child(sub)

	# 中央魔法晶石
	var crystal := TextureRect.new()
	crystal.texture = load("res://assets/ui/crystal.png")
	crystal.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	crystal.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crystal.custom_minimum_size = Vector2(0, 150)
	crystal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_panel.add_child(crystal)

	var pick := Label.new()
	pick.text = "选择你的阵营："
	pick.add_theme_font_size_override("font_size", 17)
	pick.add_theme_color_override("font_color", Color(0.72, 0.76, 0.82))
	pick.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_panel.add_child(pick)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 30)
	_title_panel.add_child(btns)

	# 机械龙族：菱形（贴图）
	var dragon := Button.new()
	dragon.text = "机械龙族"
	dragon.custom_minimum_size = Vector2(240, 104)
	dragon.add_theme_font_size_override("font_size", 22)
	dragon.add_theme_color_override("font_color", Color(0.87, 0.96, 0.98))
	dragon.add_theme_color_override("font_hover_color", Color(0.95, 1.0, 1.0))
	dragon.add_theme_color_override("font_pressed_color", Color(0.7, 0.9, 0.95))
	var dsb := StyleBoxTexture.new()
	dsb.texture = load("res://assets/ui/btn_dragon.png")
	dsb.content_margin_left = 46
	dsb.content_margin_right = 46
	dsb.content_margin_top = 40
	dsb.content_margin_bottom = 40
	dragon.add_theme_stylebox_override("normal", dsb)
	dragon.add_theme_stylebox_override("hover", dsb)
	dragon.add_theme_stylebox_override("pressed", dsb)
	dragon.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	dragon.pressed.connect(_start_from_title.bind(UnitData.RACE_DRAGON))
	btns.add_child(dragon)

	# 魔法精灵族：椭圆（圆角）
	var elf := Button.new()
	elf.text = "魔法精灵族"
	elf.custom_minimum_size = Vector2(240, 96)
	elf.add_theme_font_size_override("font_size", 22)
	elf.add_theme_color_override("font_color", Color(0.97, 0.92, 0.81))
	elf.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.9))
	elf.add_theme_color_override("font_pressed_color", Color(0.85, 0.8, 0.7))
	var esb := StyleBoxFlat.new()
	esb.bg_color = Color(0.17, 0.23, 0.14)
	esb.border_color = Color(0.54, 0.48, 0.24)
	esb.set_border_width_all(1)
	esb.set_corner_radius_all(48)
	esb.content_margin_left = 46
	esb.content_margin_right = 46
	esb.content_margin_top = 26
	esb.content_margin_bottom = 26
	elf.add_theme_stylebox_override("normal", esb)
	var esb_h := esb.duplicate()
	esb_h.bg_color = Color(0.22, 0.3, 0.18)
	esb_h.border_color = Color(0.9, 0.76, 0.44)
	elf.add_theme_stylebox_override("hover", esb_h)
	elf.add_theme_stylebox_override("pressed", esb)
	elf.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	elf.pressed.connect(_start_from_title.bind(UnitData.RACE_ELF))
	btns.add_child(elf)

	var story := Label.new()
	story.text = "时空裂隙开启，能源枯竭的机械龙族闯入精灵世界，争夺那能提供无限能源的魔法晶石。"
	story.add_theme_font_size_override("font_size", 14)
	story.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	story.modulate = Color(0.72, 0.74, 0.8)
	_title_panel.add_child(story)

	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 18)
	_title_panel.add_child(foot)

	var rules := Button.new()
	rules.text = "玩法说明"
	rules.custom_minimum_size = Vector2(120, 40)
	rules.pressed.connect(_toggle_rules)
	foot.add_child(rules)

	var quick := CheckButton.new()
	quick.text = "快速模式（6 选 4，更快一局）"
	quick.custom_minimum_size = Vector2(150, 40)
	quick.toggled.connect(func(on: bool) -> void: _quick_mode = on)
	foot.add_child(quick)

	_rules_panel = PanelContainer.new()
	_rules_panel.set_anchors_preset(Control.PRESET_CENTER)
	_rules_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_rules_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_rules_panel.visible = false
	_title_layer.add_child(_rules_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	_rules_panel.add_child(rv)

	var rt := Label.new()
	rt.text = "玩法说明"
	rt.add_theme_font_size_override("font_size", 24)
	rt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(rt)

	var rb := Label.new()
	rb.text = _rules_text()
	rb.add_theme_font_size_override("font_size", 14)
	rb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rb.custom_minimum_size = Vector2(560, 0)
	rv.add_child(rb)

	var close := Button.new()
	close.text = "返回"
	close.custom_minimum_size = Vector2(120, 40)
	close.pressed.connect(_toggle_rules)
	rv.add_child(close)


## 标题界面左右阵营角色立绘。贴底、占屏高约 430px。
## 注意：TextureRect 直接挂在 CanvasLayer 下，尺寸完全由锚点+offset 决定，
## 四个 offset 必须都设齐，否则宽度/高度会算成 0 或负数、纹理不渲染。
func _make_char(tex_path: String, left: bool) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(tex_path)
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var char_w := 322.0   # 450×600 立绘按 430 高等比
	var char_h := 430.0
	tr.set_anchor(SIDE_TOP, 1.0)
	tr.set_anchor(SIDE_BOTTOM, 1.0)
	tr.grow_vertical = Control.GROW_DIRECTION_BEGIN
	if left:
		tr.set_anchor(SIDE_LEFT, 0.0)
		tr.set_anchor(SIDE_RIGHT, 0.0)
		tr.grow_horizontal = Control.GROW_DIRECTION_END
		tr.offset_left = 10.0
		tr.offset_right = 10.0 + char_w
	else:
		tr.set_anchor(SIDE_LEFT, 1.0)
		tr.set_anchor(SIDE_RIGHT, 1.0)
		tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		tr.offset_left = -10.0 - char_w
		tr.offset_right = -10.0
	tr.offset_top = -char_h
	tr.offset_bottom = 0.0
	return tr


func _rules_text() -> String:
	return """【目标】消灭对方主将（机械龙王 / 精灵女王）即可获胜。

【布阵】开始战斗前，把 6 个单位摆到己方亮起的部署格上，主将自动上场。

【行动】每回合你有 3 点行动点（AP）：
· 移动：选中己方单位 → 点绿色高亮格
· 攻击：选中己方单位 → 点红色高亮的敌人
· 技能：选中己方单位 → 点下方技能栏（★主动 / △被动）

【充能】消灭敌方单位 → 己方主将 +1○；回合结束站在中央魔法晶石格 +1○。
多数技能需要消耗 ○。

【回合】点右上「结束回合」换对方行动（对方由 AI 托管）。

【胜负】主将阵亡即输，消灭对方主将即赢。"""


func _show_title() -> void:
	_phase = PHASE_TITLE
	_game = null            # 从战斗中返回：丢弃对局（AI 循环检测 _game==null 自行退出）
	_clear_pieces()
	_title_layer.visible = true
	_title_panel.visible = true
	_rules_panel.visible = false
	_hud_panel.visible = false
	_turn_button.visible = false
	_start_button.visible = false
	_restart_button.visible = false
	_to_title_button.visible = false
	_skill_panel.visible = false
	_bench_panel.visible = false
	_hint_label.visible = false


func _enemy_race() -> String:
	return UnitData.RACE_ELF if _my_race == UnitData.RACE_DRAGON else UnitData.RACE_DRAGON


## 阵营显示名。布阵栏原先硬编码「机械龙族」，选精灵开局时文案是错的。
func _race_name(race: String = "") -> String:
	var r := race if race != "" else _my_race
	return "机械龙族" if r == UnitData.RACE_DRAGON else "精灵族"


## 本局随机种子。种子只影响骰子序列，不影响任何规则判定。
## 用时钟取种：同一次运行内不会重复，测试可预先覆盖 `_seed`。
func _new_seed() -> int:
	return int(Time.get_ticks_usec() / 1000) % SEED_RANGE


func _start_from_title(race: String = UnitData.RACE_DRAGON) -> void:
	_my_race = race
	_title_layer.visible = false
	_hud_panel.visible = true
	_restart_button.visible = true
	_to_title_button.visible = true
	_start_new_game()


func _toggle_rules() -> void:
	_rules_panel.visible = not _rules_panel.visible
	_title_panel.visible = not _rules_panel.visible


func _refresh_hud() -> void:
	if _game == null:
		return
	var h: Dictionary = ViewModel.hud(_game)
	_hud_label.text = "%s · %s" % [_race_name(), h["text"]]
	_turn_button.disabled = not h["can_end_turn"]


## 动作结果进滚动记录，保留最近 LOG_HISTORY_MAX 条。
## 只写一条会被紧随其后的选中提示覆盖，玩家根本看不到伤害/命中骰。
func _log(msg: String) -> void:
	if _log_label == null:
		return
	_log_history.append(msg)
	while _log_history.size() > LOG_HISTORY_MAX:
		_log_history.pop_front()
	_log_label.text = "\n".join(_log_history)


# ---------------------------------------------------------------- 棋子

func _rebuild_pieces() -> void:
	_clear_pieces()
	if _game == null:
		return
	for p in ViewModel.pieces(_game):
		_pieces[p["id"]] = _make_piece(p)


## 清掉战斗棋子与布阵预览两套节点。
func _clear_pieces() -> void:
	for node in _pieces.values():
		node.queue_free()
	_pieces.clear()
	for node in _deploy_pieces.values():
		node.queue_free()
	_deploy_pieces.clear()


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
		# 模型切换（德鲁伊荒野形态 ↔ 人形）：模型路径变了就重建这一个棋子
		var want: String = _model_path(str(p.get("unit_id", "")), p.get("statuses", []))
		if str(node.get_meta("model_path", "")) != want:
			node.queue_free()
			_pieces[p["id"]] = _make_piece(p)
			continue
		var cell := Vector2i(int(p["pos"][0]), int(p["pos"][1]))
		node.position = HexLayout.axial_to_world(cell)
		var label := node.get_node_or_null("Info")
		if label != null:
			label.text = _piece_short_text(p)
		_apply_spent(node, bool(p.get("spent", false)))
	# 清理已阵亡的棋子
	for id in _pieces.keys():
		if not alive.has(id):
			_pieces[id].queue_free()
			_pieces.erase(id)


## 单位 3D 模型映射：unit_id -> res:// 模型路径。未录入的单位仍用占位圆柱。
const UNIT_MODELS := {
	# 机械龙族
	"mechanical_dragon_lord": "res://assets/units/mechanical_dragon_lord.glb",
	"wind_pterosaur": "res://assets/units/wind_pterosaur.glb",
	"sword_armor_dragon": "res://assets/units/sword_armor_dragon.glb",
	"space_portal": "res://assets/units/space_portal.glb",
	"heat_factory": "res://assets/units/heat_factory.glb",
	"self_destruct_raptor": "res://assets/units/self_destruct_raptor.glb",
	"vibranium_t_rex": "res://assets/units/vibranium_t_rex.glb",
	"gatling_thunder_dragon": "res://assets/units/gatling_thunder_dragon.glb",
	# 精灵
	"elf_queen": "res://assets/units/elf_queen.glb",
	"wood_elf_ranger": "res://assets/units/wood_elf_ranger.glb",
	"high_elf_mage": "res://assets/units/high_elf_mage.glb",
	"golden_treant": "res://assets/units/golden_treant.glb",
	"elf_prince": "res://assets/units/elf_prince.glb",
	"druid": "res://assets/units/druid.glb",
	"dark_elf_paladin": "res://assets/units/dark_elf_paladin.glb",
	"wolf_spirit": "res://assets/units/wolf_spirit.glb",
}


## 有真模型就挂真模型（Tripo 导入原点已在脚底、约 1 单位高）。失败返回 false。
func _add_model(root: Node3D, model_path: String) -> bool:
	var res: Resource = load(model_path)
	if res == null or not (res is PackedScene):
		return false
	var inst: Node3D = (res as PackedScene).instantiate()
	inst.position.y = HexLayout.TILE_HEIGHT
	inst.name = "Model"      # _sync_pieces 靠这个名字做「已行动变暗」
	root.add_child(inst)
	return true


## 占位圆柱（暂无模型的单位）。颜色按阵营，主将加自发光。
func _add_cylinder(root: Node3D, p: Dictionary) -> void:
	var mesh := CylinderMesh.new()
	var r := 0.52 if p.get("is_boss", false) else 0.40
	mesh.top_radius = r
	mesh.bottom_radius = r * 1.08
	mesh.height = 0.95 if p.get("is_boss", false) else 0.55
	var mi := MeshInstance3D.new()
	mi.name = "Model"
	mi.mesh = mesh
	mi.position.y = HexLayout.TILE_HEIGHT + mesh.height * 0.5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = p.get("color", Color.WHITE)
	mat.roughness = 0.6
	if p.get("is_boss", false):
		mat.emission_enabled = true
		mat.emission = (p.get("color", Color.WHITE) as Color) * 0.35
	mesh.material = mat   # 颜色放 mesh 上，material_override 留给「已行动压暗」
	root.add_child(mi)


## 底座阵营色环。16 个单位全部接入真模型后，`owner_color` 只画在占位圆柱上，
## 棋盘上 12 个黑色模型分不出敌我——这条色环是现在唯一的阵营标识。
func _add_owner_ring(root: Node3D, p: Dictionary) -> void:
	var mesh := CylinderMesh.new()
	var is_boss: bool = p.get("is_boss", false)
	mesh.top_radius = 0.72 if is_boss else 0.58
	mesh.bottom_radius = mesh.top_radius
	mesh.height = 0.045
	var mi := MeshInstance3D.new()
	mi.name = "Ring"
	mi.mesh = mesh
	mi.position.y = HexLayout.TILE_HEIGHT - 0.08
	var color: Color = p.get("color", Color.WHITE)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color * (0.75 if is_boss else 0.55)
	mat.roughness = 0.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # 色环不受光照影响，颜色才准
	mi.material_override = mat
	root.add_child(mi)


## 状态 → 棋盘上显示的单字。只挑「玩家必须知道」的：不能动 / 打不动 / 会掉血。
## 用文字而不是 Sprite3D：棋子互相贴脸时图标会撞，文字串进名签最稳。
const STATUS_GLYPH := {
	"stun": "眩",
	"root": "禁",
	"invisible": "隐",
	"poison": "毒",
	"bleed": "血",
	"guard": "盾",
	"beast": "熊",
	"atk_up": "攻↑",
	"atk_down": "攻↓",
	"move_up": "速↑",
	"move_down": "速↓",
	"range_up": "程↑",
	"range_down": "程↓",
	"incendiary": "火",
	"frost": "冰",
	"unyielding": "韧",
}


## 把状态列表压成一行短字，顺序按状态名排序（确定性，截图可复现）。
func _status_glyphs(status_keys: Array) -> String:
	var keys: Array = status_keys.duplicate()
	keys.sort()
	var out := ""
	for k in keys:
		if STATUS_GLYPH.has(k):
			out += STATUS_GLYPH[k]
	return out


## 根据单位 + 状态返回模型路径（德鲁伊荒野形态→熊），无模型返回空串。
func _model_path(unit_id: String, statuses: Array) -> String:
	if unit_id == "druid" and statuses.has(UnitInstance.STATUS_BEAST):
		return "res://assets/units/druid_beast.glb"
	return UNIT_MODELS.get(unit_id, "")


## 已行动的棋子压暗：3 AP 回合制里「谁还能动」是核心可读信息。
## Node3D 没有 modulate（那是 2D CanvasItem 的属性），改给 MeshInstance3D 套深色 override。
func _apply_spent(root: Node3D, spent: bool) -> void:
	var model := root.get_node_or_null("Model") as Node3D
	if model != null:
		for mi in _mesh_instances(model):
			mi.material_override = _spent_material() if spent else null
	var ring := root.get_node_or_null("Ring") as MeshInstance3D
	if ring != null and ring.material_override is StandardMaterial3D:
		var m: StandardMaterial3D = ring.material_override
		m.albedo_color.a = 0.35 if spent else 1.0


## 收集一个节点下所有 MeshInstance3D（含自身）。GLB 根是 Node3D，真正的网格在子节点里。
func _mesh_instances(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_mesh_instances(c))
	return out


func _spent_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.24, 0.24, 0.28)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color.a = 0.7
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _make_piece(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var cell := Vector2i(int(p["pos"][0]), int(p["pos"][1]))
	root.position = HexLayout.axial_to_world(cell)

	var model_path: String = _model_path(str(p.get("unit_id", "")), p.get("statuses", []))
	if model_path == "" or not _add_model(root, model_path):
		_add_cylinder(root, p)
	root.set_meta("model_path", model_path)   # 记录当前模型，_sync_pieces 据此判断是否要切换
	_add_owner_ring(root, p)
	_apply_spent(root, bool(p.get("spent", false)))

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


## 棋子头顶只显示「生命 + 充能 + 状态字」，名字交给状态栏。
func _piece_short_text(p: Dictionary) -> String:
	var st := _status_glyphs(p.get("statuses", []))
	var base := "❤%s  %s" % [p["hp_text"], p["charges_text"]]
	return base if st == "" else "%s  %s" % [base, st]


# ---------------------------------------------------------------- 输入

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_pick(event.position)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_cancel_or_deselect()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_or_deselect()


## 右键 / ESC：先取消「等输入的技能」，没有再取消选中。
## 之前技能一旦进入等待输入就出不来（双管齐下点下去等于界面假死）。
func _cancel_or_deselect() -> void:
	if _pending_skill != "":
		_cancel_pending()
		return
	_select(-1)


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
	if _phase == PHASE_TITLE:
		return
	if _phase == PHASE_DEPLOY:
		_on_deploy_cell(cell)
		return
	if _game == null or _ai_running:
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

	# ③ 攻击。贯穿单位的合法「目标」是方向而不是一个个敌人：
	#    黄色方向格才是它的开火按钮，点红色棋子只是恰好共线时的便捷路径。
	if _selected >= 0:
		var actor = _game.state.units.get(_selected)
		var targets: Dictionary = _selection_cache.get("attack_targets", {})
		var is_pierce: bool = actor != null and actor.has_trait(UnitData.TRAIT_PIERCE_LASER)
		if is_pierce:
			var d := _adjacent_dir(actor.position, cell)
			if d != Vector2i.ZERO and _dir_is_open(d):
				_submit({"type": "attack", "actor": _selected, "args": {"dir": [d.x, d.y]}})
				return
			# 点远处的红色敌人：与自身共线才反推方向，非共线一律忽略
			if targets.has(cell) and HexGrid.same_line(actor.position, cell):
				var ds: Vector2i = _dir_towards(_selected, cell)
				if HexGrid.DIRECTIONS.find(ds) != -1:
					_submit({"type": "attack", "actor": _selected, "args": {"dir": [ds.x, ds.y]}})
					return
		elif targets.has(cell):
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


## 该方向是否在「贯穿单位可开火方向」里（视图模型算好的 pierce_dirs）。
func _dir_is_open(d: Vector2i) -> bool:
	for item in _selection_cache.get("pierce_dirs", []):
		if Vector2i(int(item[0]), int(item[1])) == d:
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
	# 贯穿单位：把「可以往哪个方向开火」也画出来。之前只算不画，
	# 玩家点了个不在六向直线上的敌人时 `_dir_towards` 会算出非法方向（如 (1,1)）。
	if u.has_trait(UnitData.TRAIT_PIERCE_LASER):
		for d in _selection_cache.get("pierce_dirs", []):
			_set_tile(u.position + Vector2i(int(d[0]), int(d[1])), _mat_dir)
	_build_skill_buttons(_selection_cache.get("skills", []))
	_refresh_hud()
	# 选中信息写底部提示栏，不写动作记录——否则「造成 3 点伤害」会被立刻覆盖。
	var p: Dictionary = ViewModel.piece_of(u)
	_hint_label.text = "已选中：%s（❤%s  %s）" % [p["name"], p["hp_text"], p["charges_text"]]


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
	_pending_dir1 = Vector2i.ZERO
	if input == "none":
		_do_skill({})
		return
	_clear_highlights_preserve_select()
	_hint_label.text = _input_hint(input, str(s["name"]))
	_hint_label.visible = true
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
	_pending_dir1 = Vector2i.ZERO
	_select(_selected)


## 点格 → 方向。只有正相邻的 6 格才算「方向」；其它格返回 ZERO。
## 原来用 `_dir_towards` 做整除截断，非直线目标会算出 (1,1) 这种非法方向。
func _adjacent_dir(from_pos: Vector2i, cell: Vector2i) -> Vector2i:
	var d: Vector2i = cell - from_pos
	return d if HexGrid.DIRECTIONS.find(d) != -1 else Vector2i.ZERO


func _resolve_skill_input(cell: Vector2i) -> void:
	var uid := _piece_at(cell)
	var from_pos: Vector2i = _game.state.units[_selected].position if _selected >= 0 else Vector2i.ZERO
	match _pending_input:
		"enemy":
			if uid >= 0 and _game.state.units[uid].owner != _game.state.current_player:
				_do_skill({"target": uid})
			else:
				_cancel_pending()
			return
		"ally":
			if uid >= 0 and _game.state.units[uid].owner == _game.state.current_player:
				_do_skill({"target": uid})
			else:
				_cancel_pending()
			return
		"dest":
			_do_skill({"dest": [cell.x, cell.y]})
			return
		"dir":
			var d := _adjacent_dir(from_pos, cell)
			if d == Vector2i.ZERO:
				_hint_label.text = "「%s」需要一个相邻格作为方向（再点一次可取消）" % _skill_display_name()
				return
			_do_skill({"dir": [d.x, d.y]})
			return
		"dir2":
			var d2 := _adjacent_dir(from_pos, cell)
			if d2 == Vector2i.ZERO:
				_hint_label.text = "「%s」需要相邻格作为方向（再点一次可取消）" % _skill_display_name()
				return
			if _pending_dir1 == Vector2i.ZERO:
				_pending_dir1 = d2
				_hint_label.text = "已选第一个方向，再点另一个相邻格（不能同向）"
				_clear_highlights_preserve_select()
				_set_tile(from_pos + d2, _mat_dir)
				return
			if d2 == _pending_dir1:
				_hint_label.text = "两个方向必须不同，请点另一个相邻格"
				return
			_do_skill({"dir1": [_pending_dir1.x, _pending_dir1.y], "dir2": [d2.x, d2.y]})
			return
		"from_to":
			if uid >= 0 and _game.state.units[uid].owner == _game.state.current_player:
				if _pending_from < 0:
					_pending_from = uid
					_hint_label.text = "再点第二个己方单位（充能转移的接收方）"
				else:
					_do_skill({"from": _pending_from, "to": uid, "amount": 1})
			else:
				_cancel_pending()
			return


## 当前待输入技能的中文名，给提示语用。
func _skill_display_name() -> String:
	var meta: Dictionary = Skills.skill_meta(_pending_skill)
	return str(meta.get("name", _pending_skill))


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
	if _game == null or _phase != PHASE_BATTLE or _ai_running:
		return
	_pending_skill = ""
	_pending_input = ""
	_submit({"type": "end_turn"})
	_selected = -1
	_selection_cache = {}
	_clear_highlights()
	_clear_skill_buttons()
	_refresh_hud()
	_maybe_run_ai()


# ---------------------------------------------------------------- AI 托管

## 结束回合后若轮到 AI，就让它把这一回合打完。
func _maybe_run_ai() -> void:
	if not _ai_enabled or _ai_running:
		return
	if _game == null or _game.state.game_over:
		return
	if _game.state.current_player != AI_PLAYER:
		return
	await _run_ai_turn()


## 逐条出招。动作仍然只经 `Game.apply()`；这里没有任何规则判定，
## 合法性全部由 AI 通过 `available_for()` 枚举、由动作层把关。
func _run_ai_turn() -> void:
	_ai_running = true
	var guard := 0
	while guard < BattleAI.MAX_ACTIONS_PER_TURN:
		guard += 1
		if _game == null or _game.state.game_over:
			break
		if _game.state.current_player != AI_PLAYER:
			break
		var a: Dictionary = BattleAI.next_action(_game)
		if a.is_empty():
			break
		a["seq"] = _game.state.next_seq
		a["player"] = AI_PLAYER
		var r: Dictionary = _game.apply(a)
		if not r["ok"]:
			# AI 与动作层口径不一致是缺陷，不重试，直接把回合交还
			_log("AI 动作被拒：%s" % _error_text(str(r["error"])))
			break
		_log("AI：" + _describe(r["events"]))
		_after_action()
		var done: bool = str(a["type"]) == "end_turn" or _game.state.game_over
		if done:
			break
		if _ai_step_delay > 0.0:
			await get_tree().create_timer(_ai_step_delay).timeout
		else:
			await get_tree().process_frame
	_ai_running = false
	_after_action()
