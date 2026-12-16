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
const BattleState = preload("res://src/core/battle_state.gd")
const Narrator = preload("res://src/render/narrator.gd")
const BattleFx = preload("res://scenes/battle_fx.gd")
const SkillText = preload("res://src/render/skill_text.gd")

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

## 标题画面的阵营色板（与战斗 HUD 的阵营点缀一致；详见 `_build_title_ui` 上方的视觉规范）。
const TITLE_CYAN := Color(0.435, 0.831, 0.909)      # #6fd4e8 机械龙族
const TITLE_GOLD := Color(0.902, 0.769, 0.463)      # #e6c476 魔法精灵族
const TITLE_VIOLET := Color(0.706, 0.541, 0.910)    # #b48ae8 晶石魔力
const TITLE_TEXT := Color(0.914, 0.945, 0.969)      # #e9f1f7 主文字
const TITLE_TEXT_DIM := Color(0.596, 0.651, 0.714)  # #98a6b6 次级文字
const TITLE_TEXT_FAINT := Color(0.478, 0.533, 0.596) # #7a8898 弱文字

## 战斗 / 布阵 HUD 与相机（改这里之前先读 sketches/003-battle-hud 的规范注释）：
## 相机是「轨道相机」= 目标点 + 偏航(yaw) + 俯仰(固定) + 距离(dist)，全部带指数阻尼。
## 俯角 52° 是 3D 战棋的甜品区：能看出棋子体积，六边形也不会被压扁；FOV 46 少透视畸变。
const CAM_FOV := 46.0
const CAM_PITCH_DEG := 52.0
const CAM_DIST_DEFAULT := 20.5
const CAM_DIST_MIN := 11.0
const CAM_DIST_MAX := 34.0
const CAM_YAW_DEFAULT := 0.0
## 目标点略向镜头一侧 +z：棋盘因此落在屏幕中线上方，给底部名签/技能栏让出位置。
const CAM_TARGET_DEFAULT := Vector3(0.9, 0.0, 2.3)   # x 略偏右 = 棋盘在屏幕上略偏左，给右侧卡牌面板让位
const CAM_PAN_LIMIT := 9.5          # 目标点水平活动半径（世界单位，棋盘半径约 10）
const CAM_ZOOM_STEP := 0.88         # 滚轮每一格缩放比例
const CAM_ROTATE_STEP := 30.0       # Q / E 每次旋转角
const CAM_SMOOTH := 12.0            # 阻尼速度（越大越跟手；指数平滑，帧率无关）
const CAM_DRAG_THRESHOLD := 6.0     # 右键拖动超过这么多像素才算平移，否则算一次右键点击

## 单位底座：顶面高出棋盘顶面的量（模型 / 占位圆柱 / 名签都以此为基准）。
## 底座是阵营识别的第一手段：机械龙族 = 六边形黑色底座，魔法精灵族 = 圆形白色底座。
const BASE_TOP := 0.08
const BASE_SINK := 0.03             # 底座略微嵌进棋格里，侧面不会悬空
## GLB 模型的原生「正面」：默认 = 本地 +X 轴（17 个模型四视图逐个核对，见 docs/assets.md）；
## 两个例外（设计者核对）：剑甲龙 = +Z、木精灵游侠 = −Z。
## 把本地正面轴 v 转到目标方向 dir 的 yaw = atan2(dir.x, dir.z) + 偏移，其中
##   偏移 = −atan2(v.x, v.z)：v=+X → −90°（默认）；v=+Z → 0°；v=−Z → 180°。
const MODEL_FRONT_YAW_OFFSET := -PI * 0.5
const MODEL_FRONT_YAW_OVERRIDE := {
	"sword_armor_dragon": 0.0,    # 正面 = 本地 +Z
	"wood_elf_ranger": PI,        # 正面 = 本地 −Z
}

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
var _mat_boss_slot: StandardMaterial3D      # 布阵期「主将预览位」格（暖橙，和中心水晶紫区分）
var _mat_move: StandardMaterial3D
var _mat_attack: StandardMaterial3D
var _mat_select: StandardMaterial3D
var _mat_dir: StandardMaterial3D
var _mat_base_black: StandardMaterial3D     # 龙族：六边形黑底座
var _mat_base_white: StandardMaterial3D     # 精灵：圆形白底座
var _mat_base_rim_cyan: StandardMaterial3D  # 龙族底座外圈细环（冷青）
var _mat_base_rim_gold: StandardMaterial3D  # 精灵底座外圈细环（暖金）
var _mat_center_crystal: StandardMaterial3D # 中心格：魔法水晶纹章（贴图平铺）
var _center_crystal_pivot: Node3D           # 纹章枢轴（呼吸 / 轻摆都转它，不碰 Quad 自身的 X 轴 -90° 朝向）
var _mat_plate_bg: StandardMaterial3D       # 头顶信息牌：血条底
var _mat_hp_high: StandardMaterial3D        # 头顶信息牌：血条填充（高 / 中 / 低三色）
var _mat_hp_mid: StandardMaterial3D
var _mat_hp_low: StandardMaterial3D
var _status_icons_tex: Texture2D            # 状态图标图集（3D Sprite3D 与 2D TextureRect 共用）
var _pip_on_tex: Texture2D                  # 充能菱形：已充能 / 空位
var _pip_off_tex: Texture2D

# 状态说明浮窗（悬停状态图标时出现）
var _tip_layer: CanvasLayer
var _tip_panel: PanelContainer
var _tip_title: Label
var _tip_desc: Label
var _tip_turns: Label
var _tip_key := ""
var _tile_mesh: ArrayMesh                   # 棋盘格 / 龙族六边形底座共用同一套单位六棱柱
var _anim_t := 0.0                          # 中心水晶纹章的动画时钟（秒）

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

# HUD 零件（战斗/布阵共用）
var _hud_root: VBoxContainer          # 左上整列（状态卡 + 日志卡），显隐都走它
var _ap_row: HBoxContainer            # 「行动点 ●●○」这一行，布阵期隐藏
var _ap_dots: Array[Panel] = []
var _sel_card: PanelContainer         # 底部选中单位名签
var _sel_name: Label
var _sel_hp_bar: ProgressBar
var _sel_hp_text: Label
var _sel_pips: Array[TextureRect] = []        # 充能菱形点（3 颗）
var _sel_status_row: HBoxContainer
var _sel_status_icons: Array[TextureRect] = []   # 状态图标（2D，取自同一张图集）
var _sel_status_more: Label                       # 状态超过上限时的「+N」角标
var _sel_hp_fill_sb: StyleBoxFlat
var _quick_toggle: CheckButton        # 布阵期的「快速模式」开关
var _ghost_buttons: Array[Button] = []   # 幽灵小按钮，换阵营时要跟着换 hover 描边色

# 右侧单位卡牌侧边栏（悬停 / 选中时出现）
var _hover_unit := ""                 # 鼠标悬停单位的 unit_id（"" = 无）
var _card_panel: PanelContainer
var _card_img: TextureRect
var _card_race: Label
var _card_boss: Label
var _card_live: Label

# 相机（轨道相机）
var _cam: Camera3D
var _cam_target := CAM_TARGET_DEFAULT
var _cam_target_desired := CAM_TARGET_DEFAULT
var _cam_yaw := CAM_YAW_DEFAULT
var _cam_yaw_desired := CAM_YAW_DEFAULT
var _cam_dist := CAM_DIST_DEFAULT
var _cam_dist_desired := CAM_DIST_DEFAULT
var _cam_drag_btn := MOUSE_BUTTON_NONE
var _cam_drag_moved := 0.0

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

# ── 动画 / 音效 / 叙述
var _fx: Node                              # BattleFx：棋子动画 + 合成音效
var _names: Dictionary = {}                # instance_id -> 显示名（阵亡后 state 里查不到，所以提前存）
var _stats := {"damage": [0, 0], "kills": [0, 0], "attacks": [0, 0]}   # 按玩家座位统计，结算画面用
var _result_shown := false
var _sound_button: Button
var _sel_ring: MeshInstance3D
var _skill_tip_active := false            # 技能按钮浮窗正在显示（此时状态图标浮窗逻辑别把它收掉）
var _dice_panel: PanelContainer
var _dice_text: RichTextLabel
var _dice_tween: Tween
var _odds_panel: PanelContainer
var _odds_label: Label
var _result_layer: CanvasLayer
var _result_title: Label
var _result_sub: Label
var _result_stats: Label


func _ready() -> void:
	_ui_font = _load_cjk_font()
	if _ui_font != null:
		ThemeDB.fallback_font = _ui_font
		# 控件取字体走的是默认主题的 default_font，而不是 fallback_font。
		# 只设 fallback_font 时，嵌入子集里的字形根本没人用，中文全靠系统字体回退——
		# 本机看着正常，Web 导出（评审浏览器没有对应系统字体）就是满屏方框。
		ThemeDB.get_default_theme().default_font = _ui_font
	_fx = BattleFx.new()
	_fx.name = "Fx"
	add_child(_fx)
	_build_materials()
	_build_board()
	_build_camera()
	_build_light()
	_build_ui()
	_build_overlays()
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
	_cam_reset()                 # 新一局镜头回正（上一局的缩放/平移/旋转不带过来）
	_selected = -1
	_selection_cache = {}
	_pending_skill = ""
	_pending_input = ""
	_pending_from = -1
	_pending_dir1 = Vector2i.ZERO
	_set_status_tip("", -1, Vector2.ZERO)
	_seed = _new_seed()
	_log_history.clear()
	_reset_match_stats()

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
	_fx.play("click")
	_auto_pick_next()
	_rebuild_deploy_pieces()
	_refresh_deploy_ui()


## 点板凳：选中该单位；若已落位则先取回。
func _on_bench_unit(unit_id: String) -> void:
	if _phase != PHASE_DEPLOY:
		return
	_fx.play("select")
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
	_set_tile(Deployment.boss_position(2, 0), _mat_boss_slot)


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
		b.custom_minimum_size = Vector2(150, 36)
		_style_bench_button(b, uid == _deploy_selected)
		b.pressed.connect(_on_bench_unit.bind(uid))
		b.mouse_entered.connect(_set_hover_unit.bind(uid))
		b.mouse_exited.connect(_set_hover_unit.bind(""))
		_bench_panel.add_child(b)


## 板凳卡片：未选中 = 深底细边；选中（手上待落位）= 金边提亮。
func _style_bench_button(b: Button, selected: bool) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 13)
	if selected:
		b.add_theme_color_override("font_color", Color(1.0, 0.94, 0.62))
		b.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.72))
	else:
		b.add_theme_color_override("font_color", Color(0.82, 0.87, 0.92))
		b.add_theme_color_override("font_hover_color", Color(0.95, 0.97, 0.99))
	var normal := StyleBoxFlat.new()
	normal.set_corner_radius_all(8)
	normal.set_border_width_all(1)
	normal.content_margin_left = 10.0
	normal.content_margin_right = 10.0
	normal.content_margin_top = 6.0
	normal.content_margin_bottom = 6.0
	normal.shadow_color = Color(0, 0, 0, 0.3)
	normal.shadow_size = 4
	if selected:
		normal.bg_color = Color(0.16, 0.14, 0.07, 0.95)
		normal.border_color = TITLE_GOLD
		normal.shadow_color = Color(TITLE_GOLD, 0.30)
		normal.shadow_size = 8
	else:
		normal.bg_color = Color(0.07, 0.09, 0.13, 0.92)
		normal.border_color = Color(0.26, 0.31, 0.39, 0.9)
	b.add_theme_stylebox_override("normal", normal)
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(0.11, 0.14, 0.19, 0.96)
	hover.border_color = Color(TITLE_GOLD, 0.85)
	b.add_theme_stylebox_override("hover", hover)
	var pressed: StyleBoxFlat = normal.duplicate()
	pressed.bg_color = Color(TITLE_GOLD, 0.25)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _refresh_deploy_ui() -> void:
	_highlight_deploy_slots()
	_refresh_bench()
	var total: int = Deployment.deploy_count(2, _quick_mode)
	if _hud_label != null:
		_hud_label.text = "布阵 · %s · 已放置 %d/%d" % [_race_name(), _deploy_assign.size(), total]
	_hint_label.visible = true       # 从标题返回后曾被隐藏，这里必须设回
	_ap_row.visible = false          # 布阵期没有行动点
	_quick_toggle.visible = true
	_quick_toggle.set_pressed_no_signal(_quick_mode)
	_sel_card.visible = false
	_turn_button.visible = false
	_start_button.visible = true
	_start_button.disabled = _deploy_assign.size() < Deployment.deploy_count(2, _quick_mode)
	_skill_panel.visible = false
	_bench_panel.visible = true
	if _deploy_selected != "":
		_hint_label.text = "「%s」待落位：点一个亮的格子。" % _unit_name(_deploy_selected)
	else:
		_hint_label.text = "点下方单位 → 点亮的格子落位。"
	_refresh_accent()
	_refresh_unit_card()


## 布阵界面「快速模式」开关：切到 4 个或 6 个。多摆的部分按槽位顺序退回板凳。
func _on_quick_mode_toggled(on: bool) -> void:
	if _quick_mode == on:
		return
	_quick_mode = on
	if _phase != PHASE_DEPLOY:
		return
	var keep: int = Deployment.deploy_count(2, _quick_mode)
	if _deploy_assign.size() > keep:
		var placed: Array = []
		for cell in _deploy_slots:
			var uid := _unit_at_slot(cell)
			if uid != "":
				placed.append(uid)
		for i in range(keep, placed.size()):
			_deploy_assign.erase(placed[i])
		_deploy_selected = ""
	_rebuild_deploy_pieces()
	_auto_pick_next()
	_refresh_deploy_ui()
	_log("快速模式已%s：本局摆 %d 个单位。" % ["开启" if on else "关闭", keep])


func _refresh_battle_ui() -> void:
	_turn_button.visible = true
	_start_button.visible = false
	_bench_panel.visible = false
	_skill_panel.visible = true
	_hint_label.visible = true
	_ap_row.visible = true
	_quick_toggle.visible = false
	_clear_highlights()          # 布阵阶段的黄/绿格不能带进战斗
	_refresh_sel_card()
	_refresh_accent()
	_refresh_hud()
	_hint_label.text = "点一个己方单位开始行动 · 右键拖动平移 · 滚轮缩放 · Q / E 旋转 · M 静音"


# ---------------------------------------------------------------- 棋盘

func _build_materials() -> void:
	# 棋盘底色压暗（石板蓝灰）：高亮色（走/打/选中/方向）才跳得出来，也不和 HUD 抢亮度
	_mat_default = _mat(Color(0.20, 0.23, 0.30))
	# 一色一义：紫=晶石。中心格是「魔法水晶」的底座色（深紫石质，微弱自发光），水晶纹章叠在上面
	_mat_center = _mat(Color(0.27, 0.20, 0.42), Color(0.13, 0.08, 0.24))
	_mat_boss_slot = _mat(Color(0.93, 0.58, 0.2), Color(0.42, 0.20, 0.02))
	_mat_move = _mat(Color(0.20, 0.62, 0.36), Color(0.05, 0.22, 0.10))
	_mat_attack = _mat(Color(0.78, 0.20, 0.20), Color(0.34, 0.04, 0.04))
	_mat_select = _mat(Color(0.22, 0.60, 1.0), Color(0.10, 0.32, 0.60))
	_mat_dir = _mat(Color(0.90, 0.72, 0.22), Color(0.30, 0.22, 0.02))
	# 底座材质：黑 = 哑光金属质感；白 = 象牙白（带一点自发光，暗底上也能读成「白」）
	_mat_base_black = _mat(Color(0.045, 0.05, 0.065))
	_mat_base_black.metallic = 0.35
	_mat_base_black.roughness = 0.38
	_mat_base_white = _mat(Color(0.88, 0.91, 0.95), Color(0.16, 0.17, 0.19))
	_mat_base_white.roughness = 0.5
	_mat_base_rim_cyan = _unshaded(Color(0.435, 0.831, 0.909))
	_mat_base_rim_gold = _unshaded(Color(0.902, 0.769, 0.463))
	# 中心格魔法水晶纹章：贴图自带透明与柔光 → ALPHA 混合 + 不受光照（Unshaded，紫色才准）
	_mat_center_crystal = StandardMaterial3D.new()
	_mat_center_crystal.albedo_texture = load("res://assets/ui/center_crystal.png")
	_mat_center_crystal.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_center_crystal.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_center_crystal.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_center_crystal.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# 头顶信息牌（图形）：Billboard 无光照材质 + 状态图标图集 + 充能菱形贴图
	_mat_plate_bg = _billboard_mat(Color(0.02, 0.03, 0.05, 0.85))
	_mat_hp_high = _billboard_mat(HP_COLOR_HIGH)
	_mat_hp_mid = _billboard_mat(HP_COLOR_MID)
	_mat_hp_low = _billboard_mat(HP_COLOR_LOW)
	_status_icons_tex = load(STATUS_ICONS_PATH)
	_pip_on_tex = load(PIP_ON_PATH)
	_pip_off_tex = load(PIP_OFF_PATH)


## 棋盘上的头顶图形牌用：无光照 + 始终面向镜头（棋子 / 镜头旋转都不影响可读）+ 不写深度。
func _billboard_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.no_depth_test = true
	return m


## 不受光照影响的纯色材质（底座外圈细环用：颜色必须和 HUD 的阵营色一致）。
func _unshaded(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _mat(albedo: Color, emission: Color = Color(0, 0, 0)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = 0.85
	if emission != Color(0, 0, 0):
		m.emission_enabled = true
		m.emission = emission
	return m


func _build_board() -> void:
	_tile_mesh = _build_hex_prism()
	for c in HexGrid.cells_in_radius(HexGrid.BOARD_RADIUS):
		var mi := MeshInstance3D.new()
		mi.mesh = _tile_mesh
		mi.position = HexLayout.axial_to_world(c)
		mi.scale = Vector3(0.94, 1.0, 0.94)   # 每格留一点缝 → 网格线自然显出来（不然 91 格是一整块灰板）
		add_child(mi)
		_tiles[c] = mi
		_tile_default_color(c)
	# 棋盘中心格：魔法水晶地面纹章（1.72 见方的 Quad 平放，贴图内容收在内切圆 0.74 内不溢出邻格）
	_center_crystal_pivot = Node3D.new()
	_center_crystal_pivot.name = "CenterCrystal"
	_center_crystal_pivot.position = HexLayout.axial_to_world(HexGrid.CENTER) + Vector3(0.0, HexLayout.TILE_HEIGHT + 0.012, 0.0)
	add_child(_center_crystal_pivot)
	var crystal_quad := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(1.72, 1.72)
	crystal_quad.mesh = quad
	crystal_quad.rotation.x = -PI * 0.5      # 面朝上；贴图「上」落向 -Z（屏幕远离镜头方向 = 立着的晶石）
	crystal_quad.material_override = _mat_center_crystal
	crystal_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_center_crystal_pivot.add_child(crystal_quad)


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
	_cam = Camera3D.new()
	add_child(_cam)
	_cam.fov = CAM_FOV
	_cam.current = true
	_apply_camera()


## 把当前（已阻尼到位的）目标点/偏航/距离写成相机变换。
## 相机 = 目标点 + 球面方向 * 距离；俯仰固定 CAM_PITCH_DEG（不开放自由俯仰，免得格子看不清）。
func _apply_camera() -> void:
	if _cam == null:
		return
	var y := deg_to_rad(_cam_yaw)
	var p := deg_to_rad(CAM_PITCH_DEG)
	var dir := Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p))
	_cam.position = _cam_target + dir * _cam_dist
	_cam.look_at(_cam_target, Vector3.UP)


## 每帧：键盘平移（WASD/方向键）+ 向目标值做指数阻尼（帧率无关，不会过冲）。
func _process(delta: float) -> void:
	# 中心格水晶纹章：极慢的轻摆 + 呼吸（和标题晶石的呼吸同语言；静止图案会像贴纸）
	if _center_crystal_pivot != null:
		_anim_t += delta
		_center_crystal_pivot.rotation.y = sin(_anim_t * 0.7) * 0.10
		_center_crystal_pivot.scale = Vector3.ONE * (1.0 + 0.025 * sin(_anim_t * 1.5))
	if _sel_ring != null and is_instance_valid(_sel_ring):
		_sel_ring.scale = Vector3.ONE * (1.0 + 0.06 * sin(_anim_t * 4.0))
	# 头顶信息牌「屏幕等大」：世界尺寸随镜头距离等比缩放 → 拉近拉远像素大小不变
	_scale_plates()
	_cam_keys_pan(delta)
	if _cam == null:
		return
	var k: float = 1.0 - exp(-CAM_SMOOTH * delta)
	var dirty := false
	if not _cam_target.is_equal_approx(_cam_target_desired):
		_cam_target = _cam_target.lerp(_cam_target_desired, k)
		dirty = true
	var dyaw: float = wrapf(_cam_yaw_desired - _cam_yaw, -180.0, 180.0)
	if absf(dyaw) > 0.02:
		_cam_yaw = wrapf(_cam_yaw + dyaw * k, -180.0, 180.0)
		dirty = true
	if absf(_cam_dist - _cam_dist_desired) > 0.02:
		_cam_dist = lerpf(_cam_dist, _cam_dist_desired, k)
		dirty = true
	if dirty:
		_apply_camera()


## 头顶信息牌的屏幕等大补偿：世界尺寸 = 基准 × (镜头距离 / 默认距离)。
## 拉近时信息牌不跟着放大（不挡模型），拉远时也不缩成看不清的小点。
func _scale_plates() -> void:
	if _cam == null:
		return
	var k: float = clampf(_cam_dist / CAM_DIST_DEFAULT, 0.35, 2.2)
	for node in _pieces.values():
		var plate := (node as Node3D).get_node_or_null("Plate") as Node3D
		if plate != null:
			plate.scale = Vector3.ONE * k
	for node in _deploy_pieces.values():   # 布阵预览（主将位）也一起缩放
		var plate := (node as Node3D).get_node_or_null("Plate") as Node3D
		if plate != null:
			plate.scale = Vector3.ONE * k


## 键盘平移：WASD / 方向键，方向按当前镜头朝向换算（旋转了 90° 后 W 仍然是「屏幕上方」）。
func _cam_keys_pan(delta: float) -> void:
	if _phase == PHASE_TITLE:
		return
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y += 1.0
	if v == Vector2.ZERO:
		return
	var yaw := deg_to_rad(_cam_yaw_desired)
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))      # 屏幕上方 = 镜头朝向的水平投影
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var speed: float = 13.0 * (_cam_dist_desired / CAM_DIST_DEFAULT)   # 拉远时走得更快
	_cam_target_desired += (right * v.x - fwd * v.y) * speed * delta
	_clamp_cam_target()


func _clamp_cam_target() -> void:
	var flat := Vector2(_cam_target_desired.x, _cam_target_desired.z)
	if flat.length() > CAM_PAN_LIMIT:
		flat = flat.normalized() * CAM_PAN_LIMIT
	_cam_target_desired.x = flat.x
	_cam_target_desired.z = flat.y


func _cam_zoom(factor: float) -> void:
	_cam_dist_desired = clampf(_cam_dist_desired * factor, CAM_DIST_MIN, CAM_DIST_MAX)


func _cam_rotate(step_deg: float) -> void:
	_cam_yaw_desired = wrapf(_cam_yaw_desired + step_deg, -180.0, 180.0)


## 把镜头目标点移到某一格（地面平面 y=0）。
func _cam_focus_cell(cell: Vector2i) -> void:
	var w := HexLayout.axial_to_world(cell)
	_cam_target_desired = Vector3(w.x, 0.0, w.z)
	_clamp_cam_target()


## F：镜头对准选中单位；没选中就回棋盘中心。
func _cam_focus_selected() -> void:
	if _phase == PHASE_BATTLE and _selected >= 0 and _game != null and _game.state.units.has(_selected):
		_cam_focus_cell(_game.state.units[_selected].position)
	else:
		_cam_target_desired = CAM_TARGET_DEFAULT
		_clamp_cam_target()


## R：视角复位（回正、回默认距离与目标点）。
func _cam_reset() -> void:
	_cam_target_desired = CAM_TARGET_DEFAULT
	_cam_yaw_desired = CAM_YAW_DEFAULT
	_cam_dist_desired = CAM_DIST_DEFAULT


## 拖动平移：把像素位移换算成地面位移（随相机距离缩放），方向与「拖地图」一致。
func _cam_pan_drag(rel: Vector2) -> void:
	if _cam == null:
		return
	var vp_h: float = get_viewport().get_visible_rect().size.y
	if vp_h <= 0.0:
		return
	var units_per_px: float = 2.0 * _cam_dist * tan(deg_to_rad(_cam.fov * 0.5)) / vp_h
	var b: Basis = _cam.global_transform.basis
	var right := Vector3(b.x.x, 0.0, b.x.z).normalized()
	var fwd := Vector3(-b.z.x, 0.0, -b.z.z).normalized()
	_cam_target_desired -= right * rel.x * units_per_px    # 向右拖 → 画面跟着手走 → 目标点左移
	_cam_target_desired += fwd * rel.y * units_per_px      # 向下拖 → 目标点往远处走
	_clamp_cam_target()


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

# ---------------------------------------------------------------- UI（战斗 / 布阵 HUD）
#
# HUD 设计规范（对应 sketches/003-battle-hud，改之前先读）：
#   ① 四个角分区，棋盘中央永远留给棋盘：左上 = 状态卡（阵营·回合·AP 圆点）+ 日志卡；
#      右上 = 主操作「结束回合 / 开始战斗」（accent 实心，全屏最醒目的可点元素）
#      + 次级「重开一局 / 返回标题」（幽灵小按钮）；底部 = 选中单位名签 + 技能卡片 + 一句提示
#      （布阵期换成板凳栏 + 快速模式开关）。
#   ② 统一深色底座（#10131a，α .92）+ 1px 细边 + 8px 圆角 + 柔阴影；强调色只跟阵营走
#      （龙族冷青 #6fd4e8 / 精灵暖金 #e6c476，见 `_accent()`）；功能色固定：可走绿、可打红、
#      选中蓝、方向黄（棋盘材质那边）。同一屏不再出现别的强调色。
#   ③ 字号阶梯：状态 15 / 单位名 15 / 技能名 14 / 日志·提示 13 / 花费·AP 11 / 角落 12。
#   ④ 未选中不显示技能栏；选中才弹出名签 + 技能，减少常态噪音。

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# ── 左上：状态卡 + 日志卡（一列 VBox，整列显隐走 _hud_root）
	_hud_root = VBoxContainer.new()
	_hud_root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_hud_root.position = Vector2(12, 10)
	_hud_root.add_theme_constant_override("separation", 6)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hud_root)

	var hud_card := PanelContainer.new()
	_hud_panel = hud_card
	hud_card.custom_minimum_size = Vector2(330, 0)
	hud_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(hud_card)

	var hud_v := VBoxContainer.new()
	hud_v.add_theme_constant_override("separation", 5)
	hud_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_card.add_child(hud_v)

	_hud_label = Label.new()
	_hud_label.add_theme_font_size_override("font_size", 15)
	_hud_label.add_theme_color_override("font_color", Color(0.92, 0.96, 0.98))
	hud_v.add_child(_hud_label)

	# AP 圆点：用 3 个亮点/暗点代替「行动点 2/3」的数字——一眼扫出还剩几点
	_ap_row = HBoxContainer.new()
	_ap_row.add_theme_constant_override("separation", 5)
	_ap_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_v.add_child(_ap_row)
	var ap_lbl := Label.new()
	ap_lbl.text = "行动点"
	ap_lbl.add_theme_font_size_override("font_size", 11)
	ap_lbl.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	ap_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ap_row.add_child(ap_lbl)
	for i in BattleState.MAX_ACTION_POINTS:
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(13, 13)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ap_row.add_child(dot)
		_ap_dots.append(dot)

	var log_card := PanelContainer.new()
	log_card.add_theme_stylebox_override("panel", _sb_card(Color(0.42, 0.48, 0.56), 0.86, 0.30))
	log_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(log_card)

	_log_label = Label.new()
	_log_label.add_theme_font_size_override("font_size", 12)
	_log_label.add_theme_color_override("font_color", Color(0.70, 0.76, 0.84))
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_label.custom_minimum_size = Vector2(302, 0)
	log_card.add_child(_log_label)

	# ── 右上：主操作 + 次级按钮
	var right_col := VBoxContainer.new()
	right_col.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right_col.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_col.offset_left = -170.0
	right_col.offset_right = -12.0
	right_col.offset_top = 10.0
	right_col.offset_bottom = 190.0
	right_col.alignment = BoxContainer.ALIGNMENT_BEGIN
	right_col.add_theme_constant_override("separation", 6)
	layer.add_child(right_col)

	_turn_button = _make_accent_button("结束回合")
	_turn_button.pressed.connect(_on_end_turn)
	right_col.add_child(_turn_button)

	# 布阵阶段用「开始战斗」占同一个位置；两个按钮互斥显示（隐藏的那个不占 VBox 空间）
	_start_button = _make_accent_button("开始战斗")
	_start_button.pressed.connect(_begin_battle)
	right_col.add_child(_start_button)

	var restart := _make_ghost_button("重开一局")
	_restart_button = restart
	restart.pressed.connect(_start_new_game)
	right_col.add_child(restart)

	var to_title := _make_ghost_button("返回标题")
	_to_title_button = to_title
	to_title.pressed.connect(_show_title)
	right_col.add_child(to_title)

	_sound_button = _make_ghost_button("音效：开")
	_sound_button.pressed.connect(_toggle_sound)
	right_col.add_child(_sound_button)

	# ── 底部：选中名签 → 技能栏 / 板凳栏 → 提示（互斥区共用同一列，alignment=END 贴底）
	var bottom_col := VBoxContainer.new()
	bottom_col.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_col.offset_left = 12.0
	bottom_col.offset_right = -12.0
	bottom_col.offset_top = -168.0
	bottom_col.offset_bottom = -10.0
	bottom_col.alignment = BoxContainer.ALIGNMENT_END
	bottom_col.add_theme_constant_override("separation", 8)
	bottom_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bottom_col)

	# 选中单位名签：名字 + 血条 + 数字 + 充能/状态
	_sel_card = PanelContainer.new()
	_sel_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_sel_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sel_card.visible = false
	bottom_col.add_child(_sel_card)

	var sel_row := HBoxContainer.new()
	sel_row.add_theme_constant_override("separation", 10)
	sel_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sel_card.add_child(sel_row)

	_sel_name = Label.new()
	_sel_name.add_theme_font_size_override("font_size", 15)
	_sel_name.add_theme_color_override("font_color", Color(0.93, 0.96, 0.98))
	sel_row.add_child(_sel_name)

	_sel_hp_bar = ProgressBar.new()
	_sel_hp_bar.show_percentage = false
	_sel_hp_bar.custom_minimum_size = Vector2(110, 9)
	_sel_hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sel_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hp_bg := StyleBoxFlat.new()
	hp_bg.bg_color = Color(0.13, 0.16, 0.20)
	hp_bg.set_corner_radius_all(4)
	_sel_hp_fill_sb = StyleBoxFlat.new()
	_sel_hp_fill_sb.bg_color = Color(0.31, 0.82, 0.54)
	_sel_hp_fill_sb.set_corner_radius_all(4)
	_sel_hp_bar.add_theme_stylebox_override("background", hp_bg)
	_sel_hp_bar.add_theme_stylebox_override("fill", _sel_hp_fill_sb)
	sel_row.add_child(_sel_hp_bar)

	_sel_hp_text = Label.new()
	_sel_hp_text.add_theme_font_size_override("font_size", 12)
	_sel_hp_text.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	sel_row.add_child(_sel_hp_text)

	# 充能菱形点（3 颗）与状态图标 —— 图形代替「充能 1/3 眩血」这种文字串
	var sel_pips := HBoxContainer.new()
	sel_pips.add_theme_constant_override("separation", 2)
	sel_pips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sel_pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sel_row.add_child(sel_pips)
	_sel_pips = []
	for i in BattleState.MAX_CHARGES:
		var pip := TextureRect.new()
		pip.texture = _pip_off_tex
		pip.custom_minimum_size = Vector2(12, 12)
		pip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sel_pips.add_child(pip)
		_sel_pips.append(pip)

	_sel_status_row = HBoxContainer.new()
	_sel_status_row.add_theme_constant_override("separation", 4)
	_sel_status_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sel_status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sel_row.add_child(_sel_status_row)
	_sel_status_icons = []
	for i in PLATE_MAX_STATUS_ICONS:
		var ic := TextureRect.new()
		ic.custom_minimum_size = Vector2(20, 20)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.visible = false
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sel_status_row.add_child(ic)
		_sel_status_icons.append(ic)
	_sel_status_more = Label.new()
	_sel_status_more.add_theme_font_size_override("font_size", 11)
	_sel_status_more.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	_sel_status_more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sel_status_more.visible = false
	_sel_status_more.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sel_status_row.add_child(_sel_status_more)

	_skill_panel = HBoxContainer.new()
	_skill_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	_skill_panel.add_theme_constant_override("separation", 10)
	_skill_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_col.add_child(_skill_panel)

	_bench_panel = HBoxContainer.new()
	_bench_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	_bench_panel.add_theme_constant_override("separation", 8)
	_bench_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_col.add_child(_bench_panel)

	_hint_label = Label.new()
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 13)
	_hint_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	_hint_label.add_theme_constant_override("shadow_offset_y", 2)
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_col.add_child(_hint_label)

	# ── 布阵期：快速模式开关（顶部居中，只在 PHASE_DEPLOY 显示）
	_quick_toggle = CheckButton.new()
	_quick_toggle.text = "快速模式：只摆 4 个单位（6 选 4）"
	_quick_toggle.focus_mode = Control.FOCUS_NONE
	_quick_toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_quick_toggle.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_quick_toggle.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_quick_toggle.offset_left = -150.0
	_quick_toggle.offset_right = 150.0
	_quick_toggle.offset_top = 12.0
	_quick_toggle.offset_bottom = 44.0
	_quick_toggle.add_theme_font_size_override("font_size", 12)
	_quick_toggle.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	_quick_toggle.add_theme_color_override("font_hover_color", TITLE_TEXT)
	_quick_toggle.add_theme_color_override("font_pressed_color", TITLE_TEXT)
	_quick_toggle.add_theme_color_override("font_focus_color", TITLE_TEXT_DIM)
	_quick_toggle.add_theme_color_override("font_hover_pressed_color", TITLE_TEXT)
	_quick_toggle.add_theme_stylebox_override("normal", _sb_card(Color(0.42, 0.48, 0.56), 0.86, 0.30))
	_quick_toggle.add_theme_stylebox_override("hover", _sb_card(Color(0.62, 0.70, 0.78), 0.92, 0.50))
	_quick_toggle.add_theme_stylebox_override("pressed", _sb_card(Color(0.62, 0.70, 0.78), 0.92, 0.50))
	_quick_toggle.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_quick_toggle.toggled.connect(_on_quick_mode_toggled)
	_quick_toggle.visible = false
	layer.add_child(_quick_toggle)

	# ── 右侧：单位卡牌侧边栏（悬停 / 选中单位时出现，显示原版卡面）
	#    贴右缘 12px；纵向从 y≈124 起（避开右上按钮列）到 y≈542（避开底部板凳/技能栏）。
	_card_panel = PanelContainer.new()
	_card_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_card_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_card_panel.offset_left = -276.0
	_card_panel.offset_right = -12.0
	_card_panel.offset_top = -200.0
	_card_panel.offset_bottom = 218.0
	_card_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_panel.visible = false
	layer.add_child(_card_panel)

	var card_v := VBoxContainer.new()
	card_v.add_theme_constant_override("separation", 6)
	card_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_panel.add_child(card_v)

	var card_head := HBoxContainer.new()
	card_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_v.add_child(card_head)
	_card_race = Label.new()
	_card_race.add_theme_font_size_override("font_size", 12)
	card_head.add_child(_card_race)
	var card_sp := Control.new()
	card_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_head.add_child(card_sp)
	_card_boss = Label.new()
	_card_boss.text = "主 将"
	_card_boss.add_theme_font_size_override("font_size", 11)
	_card_boss.add_theme_color_override("font_color", TITLE_GOLD)
	card_head.add_child(_card_boss)

	_card_img = TextureRect.new()
	_card_img.custom_minimum_size = Vector2(252, 353)   # 原卡面 360×504 等比
	_card_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_card_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_card_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_v.add_child(_card_img)

	_card_live = Label.new()
	_card_live.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_live.add_theme_font_size_override("font_size", 11)
	_card_live.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	card_v.add_child(_card_live)

	# ── 状态说明浮窗（悬停状态图标时出现；独立 CanvasLayer，盖在所有 HUD 之上；不拦鼠标）
	_tip_layer = CanvasLayer.new()
	_tip_layer.layer = 5
	add_child(_tip_layer)
	_tip_panel = PanelContainer.new()
	_tip_panel.visible = false
	_tip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_panel.add_theme_stylebox_override("panel", _sb_card(TITLE_VIOLET, 0.96, 0.55, 10.0))
	_tip_layer.add_child(_tip_panel)
	var tip_v := VBoxContainer.new()
	tip_v.add_theme_constant_override("separation", 4)
	tip_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_panel.add_child(tip_v)
	_tip_title = Label.new()
	_tip_title.add_theme_font_size_override("font_size", 13)
	_tip_title.add_theme_color_override("font_color", TITLE_TEXT)
	tip_v.add_child(_tip_title)
	_tip_desc = Label.new()
	_tip_desc.custom_minimum_size = Vector2(200, 0)
	_tip_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_desc.add_theme_font_size_override("font_size", 12)
	_tip_desc.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	tip_v.add_child(_tip_desc)
	_tip_turns = Label.new()
	_tip_turns.add_theme_font_size_override("font_size", 11)
	_tip_turns.add_theme_color_override("font_color", TITLE_TEXT_FAINT)
	tip_v.add_child(_tip_turns)


## 当前阵营的强调色（龙族冷青 / 精灵暖金）。整套 HUD 的强调色只从这里取。
func _accent() -> Color:
	return TITLE_CYAN if _my_race == UnitData.RACE_DRAGON else TITLE_GOLD


## 统一 HUD 卡片底座：深色半透明 + 1px 细边（带一点强调色）+ 8px 圆角 + 柔阴影。
func _sb_card(accent: Color, bg_alpha: float = 0.92, border_alpha: float = 0.38, pad_x: float = 14.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.063, 0.075, 0.102, bg_alpha)
	sb.border_color = Color(accent, border_alpha)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 8.0
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0.0, 2.0)
	return sb


## accent 实心主按钮（结束回合 / 开始战斗）：全屏最醒目的可点元素。
func _make_accent_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	_style_accent_button(b)
	return b


func _style_accent_button(b: Button) -> void:
	var a := _accent()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(140, 36)
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_color_override("font_color", Color(0.04, 0.06, 0.08))
	b.add_theme_color_override("font_hover_color", Color(0.04, 0.06, 0.08))
	b.add_theme_color_override("font_pressed_color", Color(0.04, 0.06, 0.08))
	b.add_theme_color_override("font_disabled_color", Color(0.34, 0.38, 0.44))
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(7)
		sb.content_margin_left = 14.0
		sb.content_margin_right = 14.0
		sb.content_margin_top = 8.0
		sb.content_margin_bottom = 8.0
		match state:
			"normal":
				sb.bg_color = a.darkened(0.10)
				sb.shadow_color = Color(a, 0.22)
				sb.shadow_size = 8
			"hover":
				sb.bg_color = a.lightened(0.16)
				sb.shadow_color = Color(a, 0.50)
				sb.shadow_size = 14
			"pressed":
				sb.bg_color = a.darkened(0.30)
			_:
				sb.bg_color = Color(0.15, 0.18, 0.23)
				sb.border_color = Color(0.26, 0.30, 0.37)
				sb.set_border_width_all(1)
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


## 次级「幽灵」按钮（重开 / 返回标题 / 玩法说明 / 取消）：透明底 + 细描边 + 小字。
func _make_ghost_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	_style_ghost_button(b)
	_ghost_buttons.append(b)
	return b


func _style_ghost_button(b: Button) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(96, 30)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", Color(0.62, 0.68, 0.75))
	b.add_theme_color_override("font_hover_color", Color(0.93, 0.96, 0.98))
	b.add_theme_color_override("font_pressed_color", Color(0.93, 0.96, 0.98))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.03)
	sb.border_color = Color(0.45, 0.53, 0.62, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 5.0
	sb.content_margin_bottom = 5.0
	b.add_theme_stylebox_override("normal", sb)
	var hover: StyleBoxFlat = sb.duplicate()
	hover.bg_color = Color(1, 1, 1, 0.09)
	hover.border_color = Color(_accent(), 0.85)
	b.add_theme_stylebox_override("hover", hover)
	var pressed: StyleBoxFlat = sb.duplicate()
	pressed.bg_color = Color(1, 1, 1, 0.14)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


## 阵营色变了（标题选完阵营）时刷新所有亮色：状态卡描边、accent 按钮、名签、提示行、AP 圆点。
func _refresh_accent() -> void:
	var a := _accent()
	if _hud_panel != null:
		_hud_panel.add_theme_stylebox_override("panel", _sb_card(a))
	if _sel_card != null:
		_sel_card.add_theme_stylebox_override("panel", _sb_card(a))
	if _hint_label != null:
		_hint_label.add_theme_color_override("font_color", a)
	for b in [_turn_button, _start_button]:
		if b != null:
			_style_accent_button(b)
	for b in _ghost_buttons:
		if is_instance_valid(b):
			_style_ghost_button(b)
	_refresh_ap_dots()


## AP 圆点：已用变暗、可用亮 accent 色并带一点辉光。
func _refresh_ap_dots() -> void:
	if _ap_dots.is_empty():
		return
	var ap := 0
	if _game != null:
		ap = int(ViewModel.hud(_game).get("ap", 0))
	var a := _accent()
	for i in _ap_dots.size():
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(7)
		if i < ap:
			sb.bg_color = a
			sb.shadow_color = Color(a, 0.55)
			sb.shadow_size = 6
		else:
			sb.bg_color = Color(0.19, 0.22, 0.27)
		_ap_dots[i].add_theme_stylebox_override("panel", sb)


## 底部选中名签：名字 / 血条（绿→黄→红）/ 数字 / 充能点 + 状态字。
func _refresh_sel_card() -> void:
	if _sel_card == null:
		return
	if _selected < 0 or _game == null or not _game.state.units.has(_selected):
		_sel_card.visible = false
		return
	var u = _game.state.units[_selected]
	var p: Dictionary = ViewModel.piece_of(u)
	_sel_name.text = str(p["name"])
	var max_hp: float = maxf(1.0, float(p["max_hp"]))
	_sel_hp_bar.max_value = max_hp
	_sel_hp_bar.value = float(p["hp"])
	_sel_hp_text.text = str(p["hp_text"])
	var ratio: float = float(p["hp"]) / max_hp
	_sel_hp_fill_sb.bg_color = _hp_color(ratio)
	# 充能菱形点 + 状态图标（与头顶信息牌同一张图集 / 同一份排序规则）
	var charges: int = int(p["charges"])
	for i in _sel_pips.size():
		_sel_pips[i].texture = _pip_on_tex if i < charges else _pip_off_tex
	var valid: Array = _valid_status_keys(p.get("statuses", []))
	var shown: Array = valid
	var overflow := 0
	if valid.size() > _sel_status_icons.size():
		shown = valid.slice(0, _sel_status_icons.size() - 1)   # 末尾位让给「+N」
		overflow = valid.size() - shown.size()
	for i in _sel_status_icons.size():
		var ic: TextureRect = _sel_status_icons[i]
		if i < shown.size():
			var at := AtlasTexture.new()
			at.atlas = _status_icons_tex
			at.region = _status_icon_region(int(STATUS_ICON_INDEX[shown[i]]))
			ic.texture = at
			ic.set_meta("status_key", str(shown[i]))
			ic.visible = true
		else:
			ic.set_meta("status_key", "")
			ic.visible = false
	if _sel_status_more != null:
		_sel_status_more.text = "+%d" % overflow if overflow > 0 else ""
		_sel_status_more.visible = overflow > 0
	_sel_card.visible = true


## 把状态 key 列表过滤成「有图标 & 有说明」的有序数组（字母序，确定性；头顶牌与底部名签共用）。
func _valid_status_keys(status_keys: Array) -> Array:
	var keys: Array = status_keys.duplicate()
	keys.sort()
	var out: Array = []
	for k in keys:
		if STATUS_ICON_INDEX.has(k):
			out.append(str(k))
	return out


## 血条三段色（与头顶信息牌共用）：>55% 绿 / >28% 琥珀 / 其余红。
func _hp_color(ratio: float) -> Color:
	if ratio > 0.55:
		return HP_COLOR_HIGH
	if ratio > 0.28:
		return HP_COLOR_MID
	return HP_COLOR_LOW


## 状态图标在图集里的区域（96px 方格，行优先）。
func _status_icon_region(idx: int) -> Rect2:
	var col: int = idx % STATUS_ICON_COLS
	var row: int = idx / STATUS_ICON_COLS
	return Rect2(float(col * STATUS_ICON_PX), float(row * STATUS_ICON_PX), float(STATUS_ICON_PX), float(STATUS_ICON_PX))


# ---------------------------------------------------------------- 侧边栏单位卡牌

## unit_id → 卡面图（assets/cards/SlideNN.png，对应关系见 docs/assets.md「cards/」表）
const UNIT_CARDS := {
	"mechanical_dragon_lord": "res://assets/cards/Slide25.png",
	"wind_pterosaur": "res://assets/cards/Slide26.png",
	"sword_armor_dragon": "res://assets/cards/Slide27.png",
	"space_portal": "res://assets/cards/Slide28.png",
	"heat_factory": "res://assets/cards/Slide29.png",
	"self_destruct_raptor": "res://assets/cards/Slide30.png",
	"vibranium_t_rex": "res://assets/cards/Slide31.png",
	"gatling_thunder_dragon": "res://assets/cards/Slide32.png",
	"elf_queen": "res://assets/cards/Slide37.png",
	"wood_elf_ranger": "res://assets/cards/Slide38.png",
	"high_elf_mage": "res://assets/cards/Slide39.png",
	"golden_treant": "res://assets/cards/Slide40.png",
	"elf_prince": "res://assets/cards/Slide41.png",
	"druid": "res://assets/cards/Slide42.png",
	"dark_elf_paladin": "res://assets/cards/Slide43.png",
	"wolf_spirit": "res://assets/cards/Slide44.png",
}


## 侧边栏卡牌显示谁？优先级：鼠标悬停 > 选中（战斗期 _selected / 布阵期 _deploy_selected）。
func _display_unit_id() -> String:
	if _hover_unit != "":
		return _hover_unit
	if _phase == PHASE_BATTLE and _selected >= 0 and _game != null and _game.state.units.has(_selected):
		return str(_game.state.units[_selected].unit_id)
	if _phase == PHASE_DEPLOY and _deploy_selected != "":
		return _deploy_selected
	return ""


## 刷新侧边栏卡牌：原版卡面（数据与规则全文都在卡上）+ 顶部阵营标签 / 主将标 + 底部实时状态。
func _refresh_unit_card() -> void:
	if _card_panel == null:
		return
	var uid := _display_unit_id()
	if uid == "" or not UNIT_CARDS.has(uid):
		_card_panel.visible = false
		return
	var data: Dictionary = UnitData.get_unit(uid)
	var is_elf: bool = str(data.get("race", "")) == UnitData.RACE_ELF
	var a: Color = TITLE_GOLD if is_elf else TITLE_CYAN
	_card_panel.add_theme_stylebox_override("panel", _sb_card(a, 0.94, 0.5, 10.0))
	_card_img.texture = load(UNIT_CARDS[uid])
	_card_race.text = "魔法精灵族" if is_elf else "机械龙族"
	_card_race.add_theme_color_override("font_color", a)
	_card_boss.visible = bool(data.get("is_boss", false))
	# 底部一行：战斗期给实时数值（生命/充能），布阵期给卡面静态三维
	var live := "生命 %d · 攻击 %d · 移动 %d" % [int(data.get("hp", 0)), int(data.get("attack", 0)), int(data.get("move", 0))]
	if _phase == PHASE_BATTLE and _game != null:
		for u in _game.state.units.values():
			if str(u.unit_id) == uid:
				live = "当前 生命 %d/%d · 充能 %d/%d" % [u.hp, u.max_hp(), u.charges, BattleState.MAX_CHARGES]
				break
	_card_live.text = live
	_card_panel.visible = true


## 设置悬停单位（"" 清空）：刷新卡牌 + 鼠标变手型（悬停可交互提示）。
func _set_hover_unit(uid: String) -> void:
	if _hover_unit == uid:
		return
	_hover_unit = uid
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if uid != "" else Input.CURSOR_ARROW)
	_refresh_unit_card()


## 显示 / 隐藏状态说明浮窗（key=="" 或没有说明就隐藏）。unit_db_id 用于读取剩余回合（布阵预览传 -1）。
func _set_status_tip(key: String, unit_db_id: int, at: Vector2) -> void:
	if _tip_panel == null:
		return
	if key == "" or not STATUS_INFO.has(key):
		if _tip_key != "" or _tip_panel.visible:
			_tip_key = ""
			_tip_panel.visible = false
		return
	_tip_key = key
	var info: Array = STATUS_INFO[key]
	_tip_title.text = str(info[0])
	_tip_desc.text = str(info[1])
	var turns_text := ""
	if _game != null and unit_db_id >= 0 and _game.state.units.has(unit_db_id):
		var dur: int = int(_game.state.units[unit_db_id].statuses.get(key, 0))
		if dur < 0:
			turns_text = "持续：直到被消除"
		elif dur > 0:
			turns_text = "剩余 %d 回合" % dur
	_tip_turns.text = turns_text
	_tip_turns.visible = turns_text != ""
	_tip_panel.visible = true
	_tip_panel.reset_size()
	var sz: Vector2 = _tip_panel.size
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var pos: Vector2 = at + Vector2(16, 18)
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vp.y - sz.y - 8.0))
	_tip_panel.position = pos


## 鼠标位置 → 是否悬停在某个状态图标上（先测底部名签的 2D 图标，再测棋盘上的 3D 图标）。
## 悬停到 → 出说明浮窗；否则收起。每帧鼠标移动调用（不拦截任何点击）。
func _update_status_tip(screen_pos: Vector2) -> void:
	if _skill_tip_active:
		return   # 技能按钮的浮窗优先，别被「没悬停在状态图标上」收掉
	# 1) 底部选中名签里的 2D 状态图标（TextureRect 命中矩形）
	for ic in _sel_status_icons:
		if not ic.visible:
			continue
		var k2 := str(ic.get_meta("status_key", ""))
		if k2 != "" and ic.get_global_rect().has_point(screen_pos):
			_set_status_tip(k2, _selected, screen_pos)
			return
	# 2) 棋盘上的 3D 状态图标：把图标世界坐标投到屏幕，按 12px 半径判定
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		for node in _pieces.values():
			var plate := (node as Node3D).get_node_or_null("Plate") as Node3D
			if plate == null:
				continue
			var uid: int = int(plate.get_meta("unit_db_id", -1))
			for i in PLATE_MAX_STATUS_ICONS:
				var ic3 := plate.get_node_or_null("Status%d" % i) as Sprite3D
				if ic3 == null or not ic3.visible:
					continue
				var k3 := str(ic3.get_meta("status_key", ""))
				if k3 == "":
					continue
				var sp: Vector2 = cam.unproject_position(ic3.global_position)
				if sp.distance_to(screen_pos) <= 12.0:
					_set_status_tip(k3, uid, screen_pos)
					return
	_set_status_tip("", -1, screen_pos)


## 鼠标位置 → 悬停中的单位（布阵期认已落位单位 + 主将预览位；战斗期认场上任意单位）。
func _update_hover(screen_pos: Vector2) -> void:
	var cell := _cell_at(screen_pos)
	var uid := ""
	if cell.x != -999 or cell.y != -999:
		if _phase == PHASE_DEPLOY:
			uid = _unit_at_slot(cell)
			if uid == "" and cell == Deployment.boss_position(2, 0):
				uid = _my_boss_id()
		elif _phase == PHASE_BATTLE and _game != null:
			var id := _piece_at(cell)
			if id >= 0:
				uid = str(_game.state.units[id].unit_id)
	_set_hover_unit(uid)
	_update_odds(cell, screen_pos)


# ---------------------------------------------------------------- 标题 / 规则
#
# 标题画面视觉规范（改这里之前先读）：
#   ① 单一焦点：「标题 + 晶石」居中最亮、对比最高；立绘是氛围层（压暗、底部渐隐进背景）；
#      世界观一句话并入标题组当 tagline，玩法说明 / 快速模式收到右上角工具条（最低权重）。
#   ② 阵营色彩编码：冷青 #6fd4e8 = 机械龙族（左侧立绘光、龙族按钮），
#      暖金 #e6c476 = 魔法精灵族（右侧立绘光、精灵按钮），紫 #b48ae8 = 晶石魔力（中央）。
#      同一种颜色只表达一个意思，不再引入新色。
#   ③ 排版阶梯（自上而下的阅读顺序：名字 → 讲什么 → 晶石 → 选边）：
#      标题 56 / 按钮 22 / 副标 15 / tagline 13 / 分隔小标 13 / 角落工具条 12–9px；
#      组内间距 4–14，组间 14–18。中文小标一律加宽字距（每字之间留空格）。
#   ④ 形状语言区分阵营：龙族 = 菱形棱角（贴图），精灵族 = 圆润胶囊（圆角 48）。
#   ⑤ 贴图由 scripts/gen_crystal.py、scripts/gen_title_assets.py 生成，别手改形状/颜色。

func _build_title_ui() -> void:
	_title_layer = CanvasLayer.new()
	_title_layer.layer = 10
	add_child(_title_layer)

	# ① 背景：夜空渐变 + 三色氛围光 + 星点 + 暗角 + 底部 scrim（16:9 贴图，铺满裁切）
	var bg := TextureRect.new()
	bg.texture = load("res://assets/ui/title_bg.png")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_layer.add_child(bg)

	# ② 阵营氛围光：左冷青 / 右暖金，在立绘背后托出轮廓，把两侧「染」成各自阵营的色温
	_place_tex(_title_layer, "res://assets/ui/glow_soft.png", Vector2(0.10, 0.80), 760.0, 760.0, Color(TITLE_CYAN, 0.34))
	_place_tex(_title_layer, "res://assets/ui/glow_soft.png", Vector2(0.90, 0.80), 760.0, 760.0, Color(TITLE_GOLD, 0.28))

	# ③ 立绘（清理版贴图：去掉了脚下的灰白地面）：压暗 + 微色调，退到氛围层
	_title_layer.add_child(_make_char("res://assets/ui/title_dragon.png", true, Color(0.78, 0.84, 0.93, 0.94)))
	_title_layer.add_child(_make_char("res://assets/ui/title_elf.png", false, Color(0.86, 0.82, 0.78, 0.92)))

	# ④ 中央列：标题组 → 晶石组 → 选择组（VBox，用固定间隔控制节奏）
	_title_panel = VBoxContainer.new()
	_title_panel.set_anchors_preset(Control.PRESET_CENTER)
	_title_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_title_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_layer.add_child(_title_panel)

	_title_panel.add_child(_make_title_text())
	_title_panel.add_child(_vspace(4))
	_title_panel.add_child(_make_label("机 械 魔 法 战 棋", 15, TITLE_TEXT_DIM))
	# 世界观一句话：作为标题组的「副标 tagline」紧贴在标题下方（自上而下读：名字 → 讲什么 → 晶石 → 选边）
	_title_panel.add_child(_vspace(8))
	_title_panel.add_child(_make_label(
		"时空裂隙开启，能源枯竭的机械龙族闯入精灵世界，争夺那能提供无限能源的魔法晶石。",
		13, TITLE_TEXT_FAINT))

	# 晶石：竖六边形晶体 + 呼吸光晕（规范见 sketches/002-soft-fusion/index.html）
	_title_panel.add_child(_vspace(14))
	var gem_wrap := Control.new()
	gem_wrap.custom_minimum_size = Vector2(0, 150)
	gem_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_panel.add_child(gem_wrap)

	var gem_h := 150.0
	var gem_w := gem_h * 90.0 / 128.0           # 105.5：保持样稿 90:128
	var halo_side := gem_h * 260.0 / 128.0      # 304.7：光晕与晶石同比例
	var halo := _make_centered_tex("res://assets/ui/crystal_halo.png", halo_side, halo_side)
	halo.pivot_offset = Vector2(halo_side, halo_side) * 0.5
	# 晶石背后再垫一层柔光（bloom）：给焦点一点「在发光」的体积感，不抢形状
	var bloom := _make_centered_tex("res://assets/ui/glow_soft.png", 320.0, 320.0)
	bloom.modulate = Color(0.72, 0.84, 1.0, 0.42)
	gem_wrap.add_child(bloom)
	gem_wrap.add_child(halo)
	gem_wrap.add_child(_make_centered_tex("res://assets/ui/crystal.png", gem_w, gem_h))

	# 呼吸动画：scale 0.96↔1.04、透明度 0.8↔1.0，4s 一循环（样稿 @keyframes breathe）
	var breathe := halo.create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	breathe.tween_property(halo, "scale", Vector2(1.04, 1.04), 2.0).from(Vector2(0.96, 0.96))
	breathe.parallel().tween_property(halo, "modulate:a", 1.0, 2.0).from(0.8)
	breathe.tween_property(halo, "scale", Vector2(0.96, 0.96), 2.0)
	breathe.parallel().tween_property(halo, "modulate:a", 0.8, 2.0)

	# 选择组：细分隔线 + 小标 → 两个阵营按钮
	_title_panel.add_child(_vspace(12))
	_title_panel.add_child(_make_divider("选 择 你 的 阵 营"))
	_title_panel.add_child(_vspace(14))

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 28)
	_title_panel.add_child(btns)

	# 机械龙族：菱形棱角贴图；hover 提亮 + 冷青外发光（gen_title_assets.py 生成的三态贴图）
	var dragon := _make_faction_button("机械龙族", "MECHANICAL DRAGONS", Vector2(250, 104),
		Color(0.87, 0.96, 0.98), Color(0.55, 0.80, 0.88))
	dragon.add_theme_stylebox_override("normal", _btn_tex("res://assets/ui/btn_dragon.png"))
	dragon.add_theme_stylebox_override("hover", _btn_tex("res://assets/ui/btn_dragon_hover.png"))
	dragon.add_theme_stylebox_override("pressed", _btn_tex("res://assets/ui/btn_dragon_pressed.png"))
	dragon.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	dragon.pressed.connect(_start_from_title.bind(UnitData.RACE_DRAGON))
	btns.add_child(dragon)

	# 魔法精灵族：圆润胶囊（圆角 48）+ 暖金描边与柔光
	var elf := _make_faction_button("魔法精灵族", "MAGICAL ELVES", Vector2(250, 96),
		Color(0.97, 0.92, 0.81), Color(0.80, 0.66, 0.34))
	var esb := StyleBoxFlat.new()
	esb.bg_color = Color(0.12, 0.16, 0.10, 0.96)
	esb.border_color = Color(0.54, 0.48, 0.24)
	esb.set_border_width_all(1)
	esb.set_corner_radius_all(48)
	esb.shadow_color = Color(TITLE_GOLD, 0.16)
	esb.shadow_size = 12
	elf.add_theme_stylebox_override("normal", esb)
	var esb_h: StyleBoxFlat = esb.duplicate()
	esb_h.bg_color = Color(0.18, 0.24, 0.14, 0.98)
	esb_h.border_color = Color(0.90, 0.76, 0.44)
	esb_h.shadow_color = Color(TITLE_GOLD, 0.42)
	esb_h.shadow_size = 18
	elf.add_theme_stylebox_override("hover", esb_h)
	var esb_p: StyleBoxFlat = esb.duplicate()
	esb_p.bg_color = Color(0.10, 0.13, 0.08, 0.98)
	esb_p.border_color = Color(0.70, 0.60, 0.34)
	esb_p.shadow_color = Color(TITLE_GOLD, 0.10)
	elf.add_theme_stylebox_override("pressed", esb_p)
	elf.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	elf.pressed.connect(_start_from_title.bind(UnitData.RACE_ELF))
	btns.add_child(elf)

	# ⑤ 次级工具条（右上角）：玩法说明。不属于「选阵营」的主决策路径，放角落、12px 弱色。
	#    快速模式不在这里 —— 它是开局布阵的选项，挪到布阵界面（见 _build_ui 里的 _quick_toggle）。
	var util := HBoxContainer.new()
	util.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	util.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	util.offset_left = -140.0
	util.offset_right = -16.0
	util.offset_top = 12.0
	util.offset_bottom = 44.0
	util.alignment = BoxContainer.ALIGNMENT_END
	util.add_theme_constant_override("separation", 8)
	_title_layer.add_child(util)

	var rules := _make_ghost_button("玩法说明")
	rules.pressed.connect(_toggle_rules)
	util.add_child(rules)

	# ⑥ 玩法说明面板（浮在标题之上）：深色底 + 细描边，压住背后的立绘保证正文可读
	_rules_panel = PanelContainer.new()
	_rules_panel.set_anchors_preset(Control.PRESET_CENTER)
	_rules_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_rules_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.055, 0.075, 0.11, 0.96)
	psb.border_color = Color(0.30, 0.38, 0.48, 0.9)
	psb.set_border_width_all(1)
	psb.set_corner_radius_all(10)
	psb.content_margin_left = 28.0
	psb.content_margin_right = 28.0
	psb.content_margin_top = 20.0
	psb.content_margin_bottom = 20.0
	_rules_panel.add_theme_stylebox_override("panel", psb)
	_rules_panel.visible = false
	_title_layer.add_child(_rules_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	_rules_panel.add_child(rv)

	var rt := _make_label("玩法说明", 24, TITLE_TEXT)
	rv.add_child(rt)

	var rb := Label.new()
	rb.text = _rules_text()
	rb.add_theme_font_size_override("font_size", 14)
	rb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rb.custom_minimum_size = Vector2(560, 0)
	rv.add_child(rb)

	var close := _make_ghost_button("返回")
	close.custom_minimum_size = Vector2(120, 36)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(_toggle_rules)
	rv.add_child(close)


## 标题字：逐字染成「冷青 → 近白 → 暖金」渐变（Label 只能单色；Label 着色器会按单个字形
## 平铺，所以用 BBCode 逐字上色最稳），加轻微暗色投影保证任何背景上可读。
func _make_title_text() -> RichTextLabel:
	var words := "Magic & Machines"
	var n := words.length()
	var mid := Color(0.93, 0.97, 0.99)
	var bb := "[center]"
	for i in n:
		var t := float(i) / float(max(n - 1, 1))
		var c := TITLE_CYAN.lerp(mid, t / 0.46) if t < 0.46 else mid.lerp(TITLE_GOLD, (t - 0.46) / 0.54)
		bb += "[color=#%s]%s[/color]" % [c.to_html(false), words[i]]
	bb += "[/center]"

	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.autowrap_mode = TextServer.AUTOWRAP_OFF
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		# 字重加粗（FontVariation.variation_embolden）：标题要像「游戏 Logo」，与按钮/副标拉开层级
		var fv := FontVariation.new()
		fv.base_font = _ui_font
		fv.variation_embolden = 0.55
		rt.add_theme_font_override("normal_font", fv)
	rt.add_theme_font_size_override("normal_font_size", 56)
	rt.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.55))
	rt.add_theme_constant_override("shadow_offset_x", 0)
	rt.add_theme_constant_override("shadow_offset_y", 3)
	rt.text = bb
	return rt


## 标题界面统一的小标签：居中 + 可选暗色投影，统一走主题字号。
func _make_label(text: String, size: int, color: Color, shadow: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if shadow:
		l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.5))
		l.add_theme_constant_override("shadow_offset_y", 2)
	return l


## 竖向占位（间距节奏用，不接受鼠标事件）。
func _vspace(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## 小标题两侧细线：—— 选 择 你 的 阵 营 ——
func _make_divider(text: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 3:
		if i == 1:
			hb.add_child(_make_label(text, 13, TITLE_TEXT_DIM))
		else:
			var line := ColorRect.new()
			line.color = Color(0.32, 0.38, 0.47, 0.85)
			line.custom_minimum_size = Vector2(56, 1)
			line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hb.add_child(line)
	return hb


## 阵营按钮：中文主标 22px + 英文小标 9px（Button 只支持单一字号，用内嵌 VBox 承载两行；
## 子节点全设 mouse_filter=IGNORE，点击落在按钮本身）。悬停统一加一点放大反馈。
func _make_faction_button(cn: String, en: String, min_size: Vector2, fg: Color, tag_color: Color) -> Button:
	var b := Button.new()
	b.text = ""
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 0.0
	box.offset_right = 0.0
	box.offset_top = 0.0
	box.offset_bottom = 0.0
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 1)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	box.add_child(_make_label(cn, 22, fg))
	box.add_child(_make_label(en, 9, tag_color, false))
	_wire_hover_motion(b)
	return b


## 9-slice 贴图样式（菱形按钮贴图直接铺满控件矩形）。
func _btn_tex(tex_path: String) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load(tex_path)
	return sb


## 悬停微动：以中心为轴放大 3.5%，鼠标离开回 1.0。
func _wire_hover_motion(b: Button) -> void:
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	b.mouse_entered.connect(_pop_button.bind(b, 1.035))
	b.mouse_exited.connect(_pop_button.bind(b, 1.0))


func _pop_button(b: Button, target: float) -> void:
	b.pivot_offset = b.size * 0.5
	if b.has_meta(&"_pop_tween"):
		var old: Tween = b.get_meta(&"_pop_tween")
		if old != null and old.is_valid():
			old.kill()
	var t := b.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	t.tween_property(b, "scale", Vector2(target, target), 0.14)
	b.set_meta(&"_pop_tween", t)


## 把贴图按「归一化锚点 = 贴图中心 + 固定像素尺寸」摆到父节点上（父节点是 CanvasLayer 时，
## 锚点相对整个视口）。四个 offset 必须设齐，否则会算成负宽不渲染。
func _place_tex(parent: Node, tex_path: String, anchor: Vector2, w: float, h: float, tint: Color = Color.WHITE) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(tex_path)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.anchor_left = anchor.x
	tr.anchor_right = anchor.x
	tr.anchor_top = anchor.y
	tr.anchor_bottom = anchor.y
	tr.offset_left = -w * 0.5
	tr.offset_right = w * 0.5
	tr.offset_top = -h * 0.5
	tr.offset_bottom = h * 0.5
	tr.modulate = tint
	parent.add_child(tr)
	return tr


## 以父 Control 中心为基准摆放的贴图（晶石/光晕用）。
## 注意：TextureRect 尺寸完全由锚点 + 四个 offset 决定，必须设齐，否则会算成负宽不渲染。
func _make_centered_tex(tex_path: String, w: float, h: float) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(tex_path)
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.set_anchors_preset(Control.PRESET_CENTER)
	tr.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tr.grow_vertical = Control.GROW_DIRECTION_BOTH
	tr.offset_left = -w * 0.5
	tr.offset_right = w * 0.5
	tr.offset_top = -h * 0.5
	tr.offset_bottom = h * 0.5
	return tr


## 标题界面左右阵营角色立绘。贴底、占屏高约 460px（源图 450×600 等比），用 tint 压暗退到氛围层。
## 注意：TextureRect 直接挂在 CanvasLayer 下，尺寸完全由锚点+offset 决定，
## 四个 offset 必须都设齐，否则宽度/高度会算成 0 或负数、纹理不渲染。
func _make_char(tex_path: String, left: bool, tint: Color = Color.WHITE) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = load(tex_path)
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.modulate = tint
	var char_w := 345.0   # 450×600 立绘按 460 高等比
	var char_h := 460.0
	tr.set_anchor(SIDE_TOP, 1.0)
	tr.set_anchor(SIDE_BOTTOM, 1.0)
	tr.grow_vertical = Control.GROW_DIRECTION_BEGIN
	if left:
		tr.set_anchor(SIDE_LEFT, 0.0)
		tr.set_anchor(SIDE_RIGHT, 0.0)
		tr.grow_horizontal = Control.GROW_DIRECTION_END
		tr.offset_left = 8.0
		tr.offset_right = 8.0 + char_w
	else:
		tr.set_anchor(SIDE_LEFT, 1.0)
		tr.set_anchor(SIDE_RIGHT, 1.0)
		tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		tr.offset_left = -8.0 - char_w
		tr.offset_right = -8.0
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

【视角】滚轮缩放 · 右键/中键拖动或 WASD 平移 · Q/E 旋转 · F 对焦选中 · R 复位。

【胜负】主将阵亡即输，消灭对方主将即赢。"""


func _show_title() -> void:
	_phase = PHASE_TITLE
	_game = null            # 从战斗中返回：丢弃对局（AI 循环检测 _game==null 自行退出）
	_clear_pieces()
	_title_layer.visible = true
	_title_panel.visible = true
	_rules_panel.visible = false
	_hud_root.visible = false
	_sel_card.visible = false
	_quick_toggle.visible = false
	_hover_unit = ""
	_card_panel.visible = false
	_set_status_tip("", -1, Vector2.ZERO)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_turn_button.visible = false
	_start_button.visible = false
	_restart_button.visible = false
	_to_title_button.visible = false
	_sound_button.visible = false
	_result_hide()
	_skill_panel.visible = false
	_bench_panel.visible = false
	_hint_label.visible = false
	# 中央列淡入：0.35s，让标题组从背景里浮出来（每次回到标题都重放）
	_title_panel.modulate.a = 0.0
	var fade := _title_panel.create_tween()
	fade.tween_property(_title_panel, "modulate:a", 1.0, 0.35)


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
	_hud_root.visible = true
	_restart_button.visible = true
	_to_title_button.visible = true
	_sound_button.visible = true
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
	_refresh_ap_dots()
	_refresh_unit_card()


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
		_names[p["id"]] = str(p["name"])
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
		_names[p["id"]] = str(p["name"])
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
		var dest: Vector3 = HexLayout.axial_to_world(cell)
		# 逻辑位置变了才滑动；没变就别碰 position（否则会打断正在播放的冲刺 / 受击动画）
		if not node.has_meta(&"rest") or (node.get_meta(&"rest") as Vector3) != dest:
			node.set_meta(&"rest", dest)
			_fx.slide(node, dest)
		_refresh_plate(node, p)   # 头顶信息牌：血条 / 充能菱形 / 状态图标 原地刷新
		_apply_spent(node, bool(p.get("spent", false)))
	# 清理已阵亡的棋子
	for id in _pieces.keys():
		if not alive.has(id):
			_fx.fade_out(_pieces[id])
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
	inst.position.y = HexLayout.TILE_HEIGHT + BASE_TOP   # 站在底座顶面上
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
	mi.position.y = HexLayout.TILE_HEIGHT + BASE_TOP + mesh.height * 0.5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = p.get("color", Color.WHITE)
	mat.roughness = 0.6
	if p.get("is_boss", false):
		mat.emission_enabled = true
		mat.emission = (p.get("color", Color.WHITE) as Color) * 0.35
	mesh.material = mat   # 颜色放 mesh 上，material_override 留给「已行动压暗」
	root.add_child(mi)


## 单位底座 —— 阵营识别的第一手段（形状 + 黑白双编码，扫一眼就能分敌我）：
##   机械龙族 = 六边形黑色底座（外圈冷青细环）    魔法精灵族 = 圆形白色底座（外圈暖金细环）
## 主将的底座更大一号。节点名固定 "Base" / "Rim"：`_apply_spent` 按名字查找做压暗，
## 原始材质存在 meta["base_mat"]，压暗解除时还原。
func _add_unit_base(root: Node3D, p: Dictionary) -> void:
	var race := str(UnitData.get_unit(str(p.get("unit_id", ""))).get("race", UnitData.RACE_DRAGON))
	var is_boss: bool = bool(p.get("is_boss", false))
	var y0 := HexLayout.TILE_HEIGHT
	if race == UnitData.RACE_ELF:
		# 圆形白色底座：白色圆盘 + 外圈暖金细环
		var rim := _make_cyl_base(0.74 if is_boss else 0.66, 0.056, y0 - 0.045, _mat_base_rim_gold)
		rim.name = "Rim"
		root.add_child(rim)
		var body := _make_cyl_base(0.68 if is_boss else 0.60, 0.11, y0 - BASE_SINK, _mat_base_white)
		body.name = "Base"
		root.add_child(body)
	else:
		# 六边形黑色底座：黑色六棱柱 + 外圈冷青细环（复用棋盘格的六棱柱网格，缩放得到）
		var rim := _make_hex_base(0.78 if is_boss else 0.70, 0.056, y0 - 0.045, _mat_base_rim_cyan)
		rim.name = "Rim"
		root.add_child(rim)
		var body := _make_hex_base(0.72 if is_boss else 0.64, 0.11, y0 - BASE_SINK, _mat_base_black)
		body.name = "Base"
		root.add_child(body)


func _make_cyl_base(r: float, h: float, y_bottom: float, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = h
	mesh.radial_segments = 40
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position.y = y_bottom + h * 0.5
	mi.material_override = mat
	mi.set_meta("base_mat", mat)
	return mi


func _make_hex_base(r: float, h: float, y_bottom: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _tile_mesh
	mi.scale = Vector3(r, h / HexLayout.TILE_HEIGHT, r)   # 单位六棱柱：半径 1、高 TILE_HEIGHT
	mi.position.y = y_bottom
	mi.material_override = mat
	mi.set_meta("base_mat", mat)
	return mi


## 状态 → 棋盘上显示的单字。只挑「玩家必须知道」的：不能动 / 打不动 / 会掉血。
## 用文字而不是 Sprite3D：棋子互相贴脸时图标会撞，文字串进名签最稳。
## 状态图标图集（assets/ui/status_icons.png，9 列 × 2 行 × 96px，17 个图标 + 1 空位；生成脚本 scripts/gen_status_icons.py）。
## 索引 = 状态 key 字母序，必须与生成脚本 KEYS 一致；颜色只分四类（琥珀=控制/红=减益/绿=增益/紫=特殊）。
const STATUS_ICON_INDEX := {
	"atk_down": 0, "atk_up": 1, "beast": 2, "bleed": 3,
	"frost": 4, "guard": 5, "illusion": 6, "incendiary": 7,
	"invisible": 8, "move_down": 9, "move_up": 10, "poison": 11,
	"range_down": 12, "range_up": 13, "root": 14, "stun": 15,
	"unyielding": 16,
}
const STATUS_ICON_COLS := 9
const STATUS_ICON_ROWS := 2

## 状态说明（悬停状态图标时的浮窗文案）：key → [名称, 说明]。文案以 src/core/unit_instance.gd 的 STATUS_* 注释为准。
const STATUS_INFO := {
	"atk_down": ["攻击↓", "攻击力 -1"],
	"atk_up": ["攻击↑", "攻击力 +1"],
	"beast": ["荒野形态", "变成熊：移速 3、攻击 4，○ 可挡伤"],
	"bleed": ["流血", "每回合准备阶段 ♥-1；生命回复可消除"],
	"frost": ["冰冻弹", "本回合攻击命中 → 目标及相邻敌方禁足 1 回合"],
	"guard": ["护盾", "每次受伤 -1"],
	"illusion": ["幻象分身", "借用精灵王子数据的幻象（♥1）"],
	"incendiary": ["燃烧弹", "本回合攻击命中 → 目标及相邻敌方额外 +1 火伤"],
	"invisible": ["隐匿", "不可被选为目标、不阻挡视线；攻击后解除"],
	"move_down": ["移速↓", "移速 -1"],
	"move_up": ["移速↑", "移速 +1"],
	"poison": ["中毒", "移速 -1；每次受伤伤害 +1；生命回复可消除"],
	"range_down": ["射程↓", "远程攻击距离 -1"],
	"range_up": ["射程↑", "远程攻击距离 +1"],
	"root": ["禁足", "无法移动"],
	"stun": ["晕眩", "无法行动"],
	"unyielding": ["不屈", "每回合最多受 1 点伤害"],
}
const STATUS_ICON_PX := 96
const STATUS_ICONS_PATH := "res://assets/ui/status_icons.png"
const PIP_ON_PATH := "res://assets/ui/pip_on.png"
const PIP_OFF_PATH := "res://assets/ui/pip_off.png"

## 头顶信息牌（纯图形，不写字）：状态图标行（上）+ 血条（中）+ 充能菱形（下，有充能才出现），全部 Billboard。
## 数字 / 名字 / 说明交给底部名签与右侧卡牌 —— 世界里的信息只回答「有没有事」。
## 尺寸按默认镜头（dist 23、648p）定：血条 ≈ 38×6px、状态图标 ≈ 17px、充能点 ≈ 6px；
## `_process` 里按镜头距离做「屏幕等大」补偿（拉近拉远像素尺寸不变，永远读得清、也不挡棋盘）。
const PLATE_BAR_W := 1.15
const PLATE_BAR_H := 0.17
const PLATE_PIP := 0.19
const PLATE_PIP_PITCH := 0.25
const PLATE_PIP_Y := -0.21          # 充能点行相对血条中心的高度
const PLATE_ICON := 0.52
const PLATE_ICON_GAP := 0.08
const PLATE_ICON_Y := 0.48          # 状态图标行相对血条中心的高度
const PLATE_MAX_STATUS_ICONS := 5
const PLATE_Y := 1.30               # 普通单位信息牌高度（模型 ≈ 1.0 高，留出三行）
const PLATE_Y_BOSS := 1.62
const PLATE_TITLE_Y := 2.45         # 主将名字 Label3D 高度

## 血条三段阈值配色（3D 信息牌与底部名签共用一套，色义一致）。
const HP_COLOR_HIGH := Color(0.31, 0.82, 0.54)
const HP_COLOR_MID := Color(0.90, 0.72, 0.30)
const HP_COLOR_LOW := Color(0.86, 0.32, 0.28)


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
	for nm in ["Base", "Rim"]:
		var part := root.get_node_or_null(nm) as MeshInstance3D
		if part == null:
			continue
		if spent:
			part.material_override = _spent_material()
		else:
			var orig: Material = part.get_meta("base_mat", null)
			part.material_override = orig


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
	root.set_meta(&"rest", root.position)
	root.rotation.y = _facing_yaw(int(p.get("owner", 0)), str(p.get("unit_id", "")))   # 统一朝「正前方」= 己方主将 → 棋盘中心

	var model_path: String = _model_path(str(p.get("unit_id", "")), p.get("statuses", []))
	if model_path == "" or not _add_model(root, model_path):
		_add_cylinder(root, p)
	root.set_meta("model_path", model_path)   # 记录当前模型，_sync_pieces 据此判断是否要切换
	_add_unit_base(root, p)
	_apply_spent(root, bool(p.get("spent", false)))

	# 头顶信息牌：纯图形（血条 + 充能菱形 + 状态图标），不写字。
	# 之前的一行文字「❤6/6  1/3 眩血」在 52° 俯角下又小又挤，相邻单位还会叠在一起；
	# 现在世界里只留「一眼看出有没有事」的三样图形，数字/名字/说明交给底部名签与右侧卡牌。
	var plate := Node3D.new()
	plate.name = "Plate"
	plate.position = Vector3(0.0, PLATE_Y_BOSS if p["is_boss"] else PLATE_Y, 0.0)
	plate.rotation.y = -root.rotation.y   # 抵消棋子朝向：牌内 x 偏移必须对齐世界 x（图标/充能点才不会斜着排）
	root.add_child(plate)

	var bg := MeshInstance3D.new()
	bg.name = "HpBg"
	var bg_mesh := QuadMesh.new()
	bg_mesh.size = Vector2(PLATE_BAR_W + 0.05, PLATE_BAR_H + 0.05)
	bg.mesh = bg_mesh
	bg.material_override = _mat_plate_bg
	bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plate.add_child(bg)

	var fill := MeshInstance3D.new()
	fill.name = "HpFill"
	var fill_mesh := QuadMesh.new()
	fill_mesh.size = Vector2(PLATE_BAR_W, PLATE_BAR_H)
	fill.mesh = fill_mesh
	fill.material_override = _mat_hp_high
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plate.add_child(fill)

	# 充能菱形点：血条正下方居中（3 颗；亮=已充能，晶石紫）。有充能才出现 -> 见 _refresh_plate
	for i in BattleState.MAX_CHARGES:
		var pip := Sprite3D.new()
		pip.name = "Pip%d" % i
		pip.texture = _pip_off_tex
		pip.pixel_size = PLATE_PIP / 48.0
		pip.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		pip.no_depth_test = true
		pip.shaded = false
		pip.position = Vector3((float(i) - float(BattleState.MAX_CHARGES - 1) * 0.5) * PLATE_PIP_PITCH, PLATE_PIP_Y, 0.0)
		plate.add_child(pip)

	# 状态图标行：血条正上方，按 key 字母序从左到右（最多 5 个）
	for i in PLATE_MAX_STATUS_ICONS:
		var ic := Sprite3D.new()
		ic.name = "Status%d" % i
		ic.texture = _status_icons_tex
		ic.hframes = STATUS_ICON_COLS
		ic.vframes = STATUS_ICON_ROWS
		ic.pixel_size = PLATE_ICON / float(STATUS_ICON_PX)
		ic.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		ic.no_depth_test = true
		ic.shaded = false
		ic.visible = false
		ic.position = Vector3(0.0, PLATE_ICON_Y, 0.0)
		plate.add_child(ic)

	# 状态超过上限时的「+N」角标（排在图标行末位）
	var more := Label3D.new()
	more.name = "More"
	more.font = _ui_font
	more.font_size = 48
	more.pixel_size = 0.0115
	more.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	more.no_depth_test = true
	more.modulate = Color(0.97, 0.98, 1.0)
	more.outline_size = 14
	more.outline_modulate = Color(0, 0, 0, 0.9)
	more.position = Vector3(0.0, PLATE_ICON_Y, 0.0)
	more.visible = false
	plate.add_child(more)

	_refresh_plate(root, p)   # 按当前血量 / 充能 / 状态设置初值（满血 0 充能 无状态 → 整块隐藏）

	# 主将额外挂一个名字（全场只有两个，不会互相撞；普通单位的名字交给底部名签/卡牌）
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
		title.position = Vector3(0, PLATE_TITLE_Y, 0)
		root.add_child(title)

	add_child(root)
	return root


## 刷新头顶信息牌（纯图形）：血条宽度/三段色、充能菱形亮暗、状态图标（帧 + 居中排布 + 「+N」角标）。
## 可见规则（收紧版 —— 只显示「携带信息」的图形）：
##   血条：hp < max_hp，或主将，或当前选中 → 显示（满血绿条不带信息，不再常驻）。
##   充能点：charges > 0，或主将 / 当前选中（能看到 0/3 容量）→ 显示。
##   状态图标：有状态就显示（哪怕满血）。
##   三行按需压缩：没有血条时图标 / 充能行向中轴收拢（单行牌居中于 y=0）。
##   同时把 unit_db_id / 每个图标的 status_key 写进 meta，供悬停 tooltip 用。
func _refresh_plate(root: Node3D, p: Dictionary) -> void:
	var plate := root.get_node_or_null("Plate")
	if plate == null:
		return
	var hp: int = int(p.get("hp", 0))
	var mx: int = maxi(1, int(p.get("max_hp", 1)))
	var ratio: float = clampf(float(hp) / float(mx), 0.0, 1.0)
	var charges: int = int(p.get("charges", 0))
	var is_sel: bool = str(p.get("id", "")) == str(_selected)
	var is_boss: bool = bool(p.get("is_boss", false))
	var pid = p.get("id", -1)
	plate.set_meta("unit_db_id", int(pid) if pid is int else -1)
	var show_bar: bool = hp < mx or is_boss or is_sel
	var show_pips: bool = charges > 0 or is_boss or is_sel
	var valid: Array = _valid_status_keys(p.get("statuses", []))
	var shown: Array = valid
	var overflow := 0
	if valid.size() > PLATE_MAX_STATUS_ICONS:
		shown = valid.slice(0, PLATE_MAX_STATUS_ICONS - 1)   # 末尾图标位让给「+N」
		overflow = valid.size() - shown.size()
	var icons_on: bool = shown.size() > 0 or overflow > 0
	var icons_y: float = PLATE_ICON_Y if (show_bar or show_pips) else 0.0
	var pips_y: float = PLATE_PIP_Y if (show_bar or icons_on) else 0.0

	var bg := plate.get_node_or_null("HpBg") as MeshInstance3D
	if bg != null:
		bg.visible = show_bar
	var fill := plate.get_node_or_null("HpFill") as MeshInstance3D
	if fill != null:
		fill.visible = show_bar
		fill.scale.x = maxf(ratio, 0.02)
		fill.position.x = -PLATE_BAR_W * 0.5 + PLATE_BAR_W * ratio * 0.5   # 左对齐收缩
		fill.material_override = _mat_hp_high if ratio > 0.55 else (_mat_hp_mid if ratio > 0.28 else _mat_hp_low)
	for i in BattleState.MAX_CHARGES:
		var pip := plate.get_node_or_null("Pip%d" % i) as Sprite3D
		if pip != null:
			pip.visible = show_pips
			pip.position.y = pips_y
			pip.texture = _pip_on_tex if i < charges else _pip_off_tex
	for i in PLATE_MAX_STATUS_ICONS:
		var ic := plate.get_node_or_null("Status%d" % i) as Sprite3D
		if ic == null:
			continue
		if i < shown.size():
			ic.set_meta("status_key", str(shown[i]))
			ic.frame = int(STATUS_ICON_INDEX[shown[i]])
			ic.position = Vector3((float(i) - (float(shown.size()) - 1.0) * 0.5) * (PLATE_ICON + PLATE_ICON_GAP), icons_y, 0.0)
			ic.visible = true
		else:
			ic.set_meta("status_key", "")
			ic.visible = false
	var more := plate.get_node_or_null("More") as Label3D
	if more != null:
		if overflow > 0:
			more.text = "+%d" % overflow
			more.position = Vector3((float(shown.size()) - (float(shown.size()) - 1.0) * 0.5) * (PLATE_ICON + PLATE_ICON_GAP), icons_y, 0.0)
			more.visible = true
		else:
			more.visible = false


func _piece_at(cell: Vector2i) -> int:
	if _game == null:
		return -1
	var u = _game.state.get_unit_at(cell)
	return -1 if u == null else u.id


## 棋子的「正前方」= 己方主将 → 棋盘中心的向量方向（对应 owner 的 yaw，弧度）。
## 2 人对战下该向量 = ±(−0.5, 0, ∓0.866)，正好是六边形的一条轴，所以六边形底座转过去仍与棋格对齐。
## 模型的正面轴因模型而异（默认 +X；剑甲龙 +Z、木精灵游侠 −Z 见 MODEL_FRONT_YAW_OVERRIDE），
## 所以按 unit_id 取偏移 —— 漏掉偏移会让棋子横着朝侧方。
func _facing_yaw(owner_id: int, unit_id: String = "") -> float:
	var boss_cell: Vector2i = Deployment.boss_position(2, owner_id)
	if boss_cell == Deployment.INVALID_CELL:
		return 0.0
	var from: Vector3 = HexLayout.axial_to_world(boss_cell)
	var to: Vector3 = HexLayout.axial_to_world(HexGrid.CENTER)
	var d := Vector3(to.x - from.x, 0.0, to.z - from.z)
	if d.length_squared() < 0.000001:
		return 0.0
	d = d.normalized()
	return atan2(d.x, d.z) + float(MODEL_FRONT_YAW_OVERRIDE.get(unit_id, MODEL_FRONT_YAW_OFFSET))


## 选中变化后刷新全部棋子的头顶信息牌（选中会改变血条的显示条件）。
func _refresh_info_labels() -> void:
	if _game == null:
		return
	for p in ViewModel.pieces(_game):
		var node: Node3D = _pieces.get(p["id"])
		if node == null:
			continue
		_refresh_plate(node, p)


# ---------------------------------------------------------------- 输入
#
# 相机方案（3D 战棋惯例，鼠标优先）：
#   左键      选中 / 点格（规则动作）          右键点击      取消 / 取消选中
#   右键·中键拖动 或 WASD·方向键  平移          滚轮        缩放（每格 ×0.88）
#   Q / E     绕目标点旋转 30°                 F          对焦选中单位（无选中回棋盘中心）
#   R         视角复位                         ESC        取消
# 右键「按下→松开」位移 < CAM_DRAG_THRESHOLD 像素才算点击，否则是平移，两者不打架。

func _unhandled_input(event: InputEvent) -> void:
	if _phase == PHASE_TITLE:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				_cam_zoom(CAM_ZOOM_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / CAM_ZOOM_STEP)
			return
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.pressed:
				_cam_drag_btn = event.button_index
				_cam_drag_moved = 0.0
			elif _cam_drag_btn == event.button_index:
				_cam_drag_btn = MOUSE_BUTTON_NONE
				if event.button_index == MOUSE_BUTTON_RIGHT and _cam_drag_moved < CAM_DRAG_THRESHOLD:
					_cancel_or_deselect()
			return
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_pick(event.position)
		return
	if event is InputEventMouseMotion:
		if _cam_drag_btn != MOUSE_BUTTON_NONE:
			_cam_drag_moved += event.relative.length()
			if _cam_drag_moved >= CAM_DRAG_THRESHOLD:
				_cam_pan_drag(event.relative)
		else:
			_update_hover(event.position)      # 悬停单位 → 侧边栏卡牌
			_update_status_tip(event.position)  # 悬停状态图标 → 说明浮窗
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				_cancel_or_deselect()
			KEY_Q:
				_cam_rotate(-CAM_ROTATE_STEP)
			KEY_E:
				_cam_rotate(CAM_ROTATE_STEP)
			KEY_F:
				_cam_focus_selected()
			KEY_R:
				_cam_reset()
			KEY_M:
				_toggle_sound()


## 右键 / ESC：先取消「等输入的技能」，没有再取消选中。
## 之前技能一旦进入等待输入就出不来（双管齐下点下去等于界面假死）。
func _cancel_or_deselect() -> void:
	if _pending_skill != "":
		_cancel_pending()
		return
	_select(-1)


## 屏幕点 → 棋盘轴向格：先与地面 y=0 平面求交，再 cube rounding 吸附 + 半径校验。
## 不在棋盘内返回哨兵格 (-999,-999)（和 `_hover_axial` 同一约定）。
func _cell_at(screen_pos: Vector2) -> Vector2i:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector2i(-999, -999)
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return Vector2i(-999, -999)
	var t := -from.y / dir.y
	if t <= 0.0:
		return Vector2i(-999, -999)
	var axial := HexLayout.world_to_axial(from + dir * t)
	if not HexGrid.is_in_radius(axial):
		return Vector2i(-999, -999)
	return axial


func _pick(screen_pos: Vector2) -> void:
	var axial := _cell_at(screen_pos)
	if axial.x == -999 or axial.y == -999:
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
	_set_status_tip("", -1, Vector2.ZERO)   # 选中变化 → 图标位置会变，先收起旧浮窗
	_clear_highlights()
	_selected = unit_id
	_selection_cache = {}
	_clear_skill_buttons()
	_update_sel_ring()
	if unit_id >= 0:
		_fx.play("select")
	if unit_id < 0:
		_refresh_hud()
		_refresh_sel_card()
		_refresh_info_labels()
		_refresh_unit_card()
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
	_build_skill_buttons(_selection_cache.get("skills", []), _selection_cache.get("locked_skills", []))
	_refresh_hud()
	_refresh_sel_card()
	_refresh_info_labels()
	_refresh_unit_card()
	# 选中信息写底部提示栏，不写动作记录——否则「造成 3 点伤害」会被立刻覆盖。
	# 数值细节交给名签（名字 / 血条 / 充能），这里只讲「接下来点哪」。
	if not _selection_cache.get("skills", []).is_empty():
		_hint_label.text = "绿格移动 · 红格攻击 · 或点下方技能（右键 / ESC 取消）"
	else:
		_hint_label.text = "绿格移动 · 红格攻击（右键 / ESC 取消）"


## 选中光环：套在选中棋子脚下的细环，随棋子移动，轻微脉动。
func _update_sel_ring() -> void:
	if _sel_ring != null and is_instance_valid(_sel_ring):
		_sel_ring.queue_free()
	_sel_ring = null
	if _selected < 0 or not _pieces.has(_selected):
		return
	var ring := MeshInstance3D.new()
	ring.name = "SelRing"
	var t := TorusMesh.new()
	t.inner_radius = 0.80
	t.outer_radius = 0.90
	t.rings = 32
	t.ring_segments = 8
	ring.mesh = t
	ring.material_override = _unshaded(Color(_accent(), 0.95))
	ring.position = Vector3(0.0, BASE_TOP + 0.02, 0.0)
	_pieces[_selected].add_child(ring)
	_sel_ring = ring


func _clear_highlights() -> void:
	for c in _tiles.keys():
		_tiles[c].material_override = _mat_center if c == HexGrid.CENTER else _mat_default


func _set_tile(cell: Vector2i, mat: StandardMaterial3D) -> void:
	if _tiles.has(cell):
		_tiles[cell].material_override = mat


func _build_skill_buttons(skills: Array, locked: Array = []) -> void:
	_hide_skill_tip()
	for child in _skill_panel.get_children():
		_skill_panel.remove_child(child)
		child.queue_free()
	if skills.is_empty() and locked.is_empty():
		return
	for s in skills:
		_skill_panel.add_child(_make_skill_button(s, false))
	# 暂时用不了的技能：灰显，悬停说明差什么条件
	for s in locked:
		_skill_panel.add_child(_make_skill_button(s, true))


func _make_skill_button(s: Dictionary, is_locked: bool) -> Button:
	var b := Button.new()
	b.text = ""
	b.custom_minimum_size = Vector2(128, 52)
	_style_skill_button(b)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 0.0
	vb.offset_right = 0.0
	vb.offset_top = 0.0
	vb.offset_bottom = 0.0
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)
	vb.add_child(_make_label(str(s["name"]), 14, Color(0.88, 0.93, 0.97), false))
	var cost_parts: Array[String] = ["%d AP" % int(s.get("ap_cost", 1))]
	var charge_cost: int = int(s["cost"])
	if charge_cost > 0:
		cost_parts.append("○%d" % charge_cost)
	vb.add_child(_make_label(" · ".join(cost_parts), 11, TITLE_TEXT_DIM, false))
	if is_locked:
		b.disabled = true
		b.modulate = Color(1.0, 1.0, 1.0, 0.45)
	else:
		b.pressed.connect(_on_skill_chosen.bind(s))
	b.mouse_entered.connect(_show_skill_tip.bind(s, b))
	b.mouse_exited.connect(_hide_skill_tip)
	return b


## 悬停技能按钮：在按钮上方弹出「效果摘要 + 费用 + 怎么操作（+ 为什么暂时不能用）」。
## 复用状态说明浮窗的那块面板，位置放在按钮正上方，不遮住按钮本身。
func _show_skill_tip(s: Dictionary, button: Control) -> void:
	if _tip_panel == null or not is_instance_valid(button):
		return
	_skill_tip_active = true
	_tip_key = ""
	_tip_title.text = "%s    %s" % [str(s["name"]), SkillText.cost_text(int(s.get("ap_cost", 1)), int(s.get("cost", 0)))]
	_tip_desc.text = str(s.get("summary", ""))
	var foot := "操作：%s" % str(s.get("how", ""))
	if s.has("reason"):
		foot = "× %s" % str(s["reason"])
	foot += "\n" + SkillText.FOOTER
	_tip_turns.text = foot
	_tip_turns.visible = true
	_tip_panel.visible = true
	_tip_panel.reset_size()
	var sz: Vector2 = _tip_panel.size
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var rect: Rect2 = button.get_global_rect()
	var pos := Vector2(rect.position.x, rect.position.y - sz.y - 8.0)
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	pos.y = maxf(8.0, pos.y)
	_tip_panel.position = pos


func _hide_skill_tip() -> void:
	if not _skill_tip_active:
		return
	_skill_tip_active = false
	if _tip_panel != null:
		_tip_panel.visible = false


## 技能卡片：深底卡片 + 名字（14）/ 花费（11：AP 与 ○ 消耗）；hover 用阵营色描边 + 柔光。
func _style_skill_button(b: Button) -> void:
	var a := _accent()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var base := StyleBoxFlat.new()
	base.bg_color = Color(0.08, 0.10, 0.14, 0.94)
	base.border_color = Color(0.26, 0.31, 0.39)
	base.set_border_width_all(1)
	base.set_corner_radius_all(8)
	base.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	base.shadow_size = 5
	b.add_theme_stylebox_override("normal", base)
	var hover: StyleBoxFlat = base.duplicate()
	hover.bg_color = Color(0.12, 0.15, 0.20, 0.96)
	hover.border_color = Color(a, 0.85)
	hover.shadow_color = Color(a, 0.28)
	hover.shadow_size = 10
	b.add_theme_stylebox_override("hover", hover)
	var pressed: StyleBoxFlat = base.duplicate()
	pressed.bg_color = Color(a, 0.26)
	pressed.border_color = a
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _clear_skill_buttons() -> void:
	_hide_skill_tip()
	for child in _skill_panel.get_children():
		_skill_panel.remove_child(child)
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
		_skill_panel.remove_child(child)
		child.queue_free()
	var u = _game.state.units[_selected]
	var cap: int = ViewModel.max_amount(u)
	for n in range(1, mini(cap, 3) + 1):
		var b := _make_ghost_button("×%d" % n)
		b.custom_minimum_size = Vector2(64, 40)
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(_do_skill.bind({"amount": n}))
		_skill_panel.add_child(b)
	var cancel := _make_ghost_button("取消")
	cancel.custom_minimum_size = Vector2(72, 40)
	cancel.add_theme_font_size_override("font_size", 15)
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
		_log("× %s" % _error_text(r["error"]))
		_fx.play("error")
		_select(_selected)   # 刷新一次高亮（比如 AP 用完）
		return
	_log(Narrator.describe(r["events"], _names))
	_play_events(r["events"])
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


## 事件 → 动画 / 音效 / 统计。只读 `events` 与棋子节点，不碰规则状态。
## 在 `_sync_pieces()` 之前调用：此时攻击者与目标都还在原位，冲刺方向才对；
## 滑动（移动 / 击退）与阵亡淡出则由随后的 `_sync_pieces()` 负责。
func _play_events(events: Array) -> void:
	if _game == null:
		return
	var st: BattleState = _game.state
	var attacker := -1
	var k: float = _cam_dist / CAM_DIST_DEFAULT
	for i in events.size():
		var ev: Dictionary = events[i]
		match str(ev["type"]):
			"moved":
				_fx.play("move")
			"dice":
				attacker = int(ev["unit"])
				_fx.play("dice")
				_show_dice(attacker, ev.get("dice", []))
				if st.units.has(attacker):
					var seat: int = st.units[attacker].owner
					_stats["attacks"][seat] += 1
				# 冲刺方向：这条 dice 之后第一个 damaged 的目标
				for j in range(i + 1, events.size()):
					if str(events[j]["type"]) == "damaged":
						_lunge_at(attacker, int(events[j]["target"]))
						break
					if str(events[j]["type"]) == "dice":
						break
			"damaged":
				var amt := int(ev["amount"])
				var tnode: Node3D = _pieces.get(int(ev["target"]))
				if tnode == null:
					continue
				var rest: Vector3 = tnode.get_meta(&"rest", tnode.position)
				if amt > 0:
					_fx.play("hit")
					_fx.hit_flash(tnode, rest)
					_fx.float_text(self, rest, "-%d" % amt, Color(1.0, 0.45, 0.38), _ui_font, k)
					if attacker >= 0 and st.units.has(attacker):
						_stats["damage"][st.units[attacker].owner] += amt
				elif amt == 0:
					_fx.play("miss")
					_fx.float_text(self, rest, "未命中", Color(0.75, 0.80, 0.86), _ui_font, k)
			"charged":
				var cnode: Node3D = _pieces.get(int(ev["unit"]))
				if cnode != null:
					_fx.float_text(self, cnode.get_meta(&"rest", cnode.position),
						"+%d ○" % int(ev["amount"]), TITLE_VIOLET, _ui_font, k)
			"skill":
				_fx.play("skill")
			"died":
				_fx.play("die")
				var ko := int(ev.get("killer_owner", -1))
				if ko >= 0 and ko < 2:
					_stats["kills"][ko] += 1
			"turn_end":
				_fx.play("turn")


func _lunge_at(attacker_id: int, target_id: int) -> void:
	var a: Node3D = _pieces.get(attacker_id)
	var t: Node3D = _pieces.get(target_id)
	if a == null or t == null:
		return
	_fx.lunge(a, a.get_meta(&"rest", a.position), t.get_meta(&"rest", t.position))


## 顶部居中的骰面条：谁掷了什么。约 2 秒后淡出。
func _show_dice(unit_id: int, dice: Array) -> void:
	if _dice_panel == null or dice.is_empty():
		return
	_dice_text.text = "[center]%s  掷出  %s[/center]" % [str(_names.get(unit_id, "单位")), Narrator.dice_bbcode(dice)]
	_dice_panel.visible = true
	_dice_panel.modulate.a = 1.0
	if _dice_tween != null and _dice_tween.is_valid():
		_dice_tween.kill()
	if not _fx.animations:
		return
	_dice_tween = _dice_panel.create_tween()
	_dice_tween.tween_interval(1.6)
	_dice_tween.tween_property(_dice_panel, "modulate:a", 0.0, 0.4)
	_dice_tween.tween_callback(func() -> void: _dice_panel.visible = false)


func _after_action() -> void:
	_sync_pieces()
	if _game != null and _game.state.game_over and not _result_shown:
		_result_shown = true
		_show_result_later()
	if _odds_panel != null:
		_odds_panel.visible = false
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
		_refresh_sel_card()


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
		_log("AI：" + Narrator.describe(r["events"], _names))
		_play_events(r["events"])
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


# ---------------------------------------------------------------- 叠加层：骰面条 / 命中率 / 结算

func _build_overlays() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)

	# 骰面条：顶部居中，战斗时掷骰才出现
	_dice_panel = PanelContainer.new()
	_dice_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_dice_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dice_panel.offset_left = -190.0
	_dice_panel.offset_right = 190.0
	_dice_panel.offset_top = 52.0
	_dice_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dice_panel.add_theme_stylebox_override("panel", _sb_card(Color(0.75, 0.80, 0.88), 0.92, 0.35))
	_dice_panel.visible = false
	layer.add_child(_dice_panel)
	_dice_text = RichTextLabel.new()
	_dice_text.bbcode_enabled = true
	_dice_text.fit_content = true
	_dice_text.scroll_active = false
	_dice_text.custom_minimum_size = Vector2(360, 26)
	_dice_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dice_text.add_theme_font_size_override("normal_font_size", 16)
	_dice_text.add_theme_color_override("default_color", TITLE_TEXT)
	_dice_panel.add_child(_dice_text)

	# 命中率浮窗：悬停红色目标时跟着鼠标
	_odds_panel = PanelContainer.new()
	_odds_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_odds_panel.add_theme_stylebox_override("panel", _sb_card(Color(0.95, 0.45, 0.40), 0.95, 0.55, 10.0))
	_odds_panel.visible = false
	_odds_panel.z_index = 5
	layer.add_child(_odds_panel)
	_odds_label = Label.new()
	_odds_label.add_theme_font_size_override("font_size", 13)
	_odds_label.add_theme_color_override("font_color", TITLE_TEXT)
	_odds_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_odds_panel.add_child(_odds_label)

	# 结算画面
	_result_layer = CanvasLayer.new()
	_result_layer.layer = 10
	_result_layer.visible = false
	add_child(_result_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_layer.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(440, 0)
	card.add_theme_stylebox_override("panel", _sb_card(_accent(), 0.97, 0.6, 28.0))
	center.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)
	_result_title = _make_label("", 44, TITLE_TEXT)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_result_title)
	_result_sub = _make_label("", 15, TITLE_TEXT_DIM, false)
	_result_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_result_sub)
	v.add_child(_make_divider("对局统计"))
	_result_stats = _make_label("", 14, TITLE_TEXT, false)
	_result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_result_stats)
	v.add_child(_vspace(6))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var again := _make_accent_button("再来一局")
	again.custom_minimum_size = Vector2(120, 38)
	again.pressed.connect(func() -> void:
		_result_hide()
		_start_new_game())
	row.add_child(again)
	var look := _make_ghost_button("查看棋盘")
	look.custom_minimum_size = Vector2(110, 38)
	look.pressed.connect(_result_hide)
	row.add_child(look)
	var home := _make_ghost_button("返回标题")
	home.custom_minimum_size = Vector2(110, 38)
	home.pressed.connect(func() -> void:
		_result_hide()
		_show_title())
	row.add_child(home)


func _reset_match_stats() -> void:
	_stats = {"damage": [0, 0], "kills": [0, 0], "attacks": [0, 0]}
	_names.clear()
	_result_shown = false
	_result_hide()


func _result_hide() -> void:
	if _result_layer != null:
		_result_layer.visible = false


## 终局后先等死亡动画播完再弹结算。期间若重开 / 回标题（_game 变了）就放弃。
func _show_result_later() -> void:
	var g = _game
	if _fx.animations:
		await get_tree().create_timer(1.1).timeout
	if _game != g or _phase != PHASE_BATTLE:
		return
	_show_result()


func _show_result() -> void:
	if _game == null or not _game.state.game_over:
		return
	var st: BattleState = _game.state
	var winner: int = st.winner
	var human_win: bool = winner == 0
	_style_accent_button_all_result()
	if winner < 0:
		_result_title.text = "平局"
		_result_sub.text = "双方主将同时倒下"
	elif _ai_enabled:
		_result_title.text = "胜利" if human_win else "失败"
		_result_title.add_theme_color_override("font_color", TITLE_GOLD if human_win else Color(0.90, 0.42, 0.38))
		var wr: String = _race_name(_my_race) if human_win else _race_name(_enemy_race())
		_result_sub.text = "%s获胜 · 敌方主将已阵亡" % wr if human_win else "%s获胜 · 己方主将已阵亡" % wr
	else:
		_result_title.text = "玩家 %d 获胜" % (winner + 1)
		_result_sub.text = ""
	var alive := [0, 0]
	for id in st.units.keys():
		var o: int = st.units[id].owner
		if o >= 0 and o < 2:
			alive[o] += 1
	_result_stats.text = "共 %d 回合 · 种子 %06d\n己方  造成伤害 %d · 击杀 %d · 发动攻击 %d 次 · 存活 %d\n敌方  造成伤害 %d · 击杀 %d · 发动攻击 %d 次 · 存活 %d" % [
		st.turn_number, _seed,
		_stats["damage"][0], _stats["kills"][0], _stats["attacks"][0], alive[0],
		_stats["damage"][1], _stats["kills"][1], _stats["attacks"][1], alive[1]]
	_result_layer.visible = true
	_fx.play("win" if (winner == 0 or not _ai_enabled) else "lose")


## 结算卡的强调色跟随当前阵营（换阵营后重绘一次）。
func _style_accent_button_all_result() -> void:
	var card := _result_layer.get_child(1).get_child(0) as PanelContainer
	if card != null:
		card.add_theme_stylebox_override("panel", _sb_card(_accent(), 0.97, 0.6, 28.0))


## 悬停红色目标：显示命中概率。只做换算展示，合法性仍由 available_for 给出的 attack_targets 决定。
func _update_odds(cell: Vector2i, screen_pos: Vector2) -> void:
	if _odds_panel == null:
		return
	_odds_panel.visible = false
	if _phase != PHASE_BATTLE or _game == null or _ai_running or _selected < 0 or _pending_skill != "":
		return
	if cell.x == -999 or not _game.state.units.has(_selected):
		return
	var targets: Dictionary = _selection_cache.get("attack_targets", {})
	if not targets.has(cell):
		return
	var tid := int(targets[cell])
	if not _game.state.units.has(tid):
		return
	var odds: Dictionary = Narrator.attack_odds(_game.state.units[_selected], _game.state.units[tid])
	_odds_label.text = "攻击 %s\n%s" % [str(_names.get(tid, "单位")), Narrator.odds_text(odds)]
	_odds_panel.visible = true
	var vp := get_viewport().get_visible_rect().size
	_odds_panel.reset_size()
	var pos := screen_pos + Vector2(18.0, 18.0)
	pos.x = minf(pos.x, vp.x - _odds_panel.size.x - 8.0)
	pos.y = minf(pos.y, vp.y - _odds_panel.size.y - 8.0)
	_odds_panel.position = pos


func _toggle_sound() -> void:
	_fx.muted = not _fx.muted
	_sound_button.text = "音效：关" if _fx.muted else "音效：开"
	if not _fx.muted:
		_fx.play("click")
