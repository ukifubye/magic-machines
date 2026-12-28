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
const Stats = preload("res://src/core/stats.gd")
const Rules = preload("res://src/core/rules.gd")
const Skills = preload("res://src/core/skills.gd")
const UnitInstance = preload("res://src/core/unit_instance.gd")
const Narrator = preload("res://src/render/narrator.gd")
const BattleFx = preload("res://scenes/battle_fx.gd")
const Die3D = preload("res://scenes/die3d.gd")
const SkillText = preload("res://src/render/skill_text.gd")
const CameraRig = preload("res://scenes/camera_rig.gd")
const ArenaBackdrop = preload("res://scenes/arena_backdrop.gd")

## 每局随机种子。原先写死常量会让每一局逐骰复现（同一布阵 → 同一结果），
## 评审玩第二遍就会发现「这游戏是脚本」。种子仍存进 `BattleState`，
## 联网（无状态同步）要求双方用同一个种子，所以它必须是显式状态而不是隐式的时钟。
const SEED_RANGE := 1000000

## 状态栏保留最近几条动作结果。只显示一条会被下一次选中立刻覆盖，
## 玩家永远看不到「造成 3 点伤害 · 命中 2」。
const LOG_HISTORY_MAX := 200
## 日志卡折叠时的滚动区高度：约两行 12px 文字，只露最新两条，不遮挡棋盘。
const LOG_COLLAPSED_H := 48.0   # 折叠高度 = 2 行（12px 字号 × 行高 24px）

## 三个阶段：标题 → 布阵 → 战斗。布阵期 `_game` 为 null，棋盘上只有预览棋子。
const PHASE_TITLE := "title"
const PHASE_DEPLOY := "deploy"
const PHASE_BATTLE := "battle"

## 标题画面的阵营色板（与战斗 HUD 的阵营点缀一致；详见 `scenes/title_screen.gd` 头部的视觉规范）。
const UiKit = preload("res://scenes/ui_kit.gd")
const TitleScreen = preload("res://scenes/title_screen.gd")
const TITLE_CYAN := UiKit.TITLE_CYAN              # 机械龙族
const TITLE_GOLD := UiKit.TITLE_GOLD                # 魔法精灵族
const TITLE_VIOLET := UiKit.TITLE_VIOLET            # 晶石魔力
const TITLE_TEXT := UiKit.TITLE_TEXT                # 主文字
const TITLE_TEXT_DIM := UiKit.TITLE_TEXT_DIM        # 次级文字
const TITLE_TEXT_FAINT := UiKit.TITLE_TEXT_FAINT    # 弱文字

## 单位底座：顶面高出棋盘顶面的量（模型 / 占位圆柱 / 名签都以此为基准）。
## 底座是阵营识别的第一手段：机械龙族 = 六边形黑色底座，魔法精灵族 = 圆形白色底座。
const BASE_TOP := 0.08
const BASE_SINK := 0.03             # 底座略微嵌进棋格里，侧面不会悬空
const DRAGON_MODEL_SCALE := 1.32    # 机械龙族模型放大（压迫感），精灵族保持原比例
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
var _game_mode := "ai"                # ai / hotseat / online（标题菜单选择）
var _enemy_race_override := ""        # 热座：玩家2 的种族；空串 = 自动取相反阵营

## 玩家 1 由 `BattleAI` 托管。每步之间留间隔，否则一回合瞬间打完看不清。
const AI_PLAYER := 1
const AI_STEP_DELAY := 0.45

var _phase := PHASE_TITLE
var _game: Game = null
## 撤销栈：每项 {snapshot: 动作前 Game 快照(含 rng_state), log: 动作前日志历史}。
## 撤销 = pop 最近一项并恢复；快照含 rng.state，撤销后重复攻击骰子结果不变（防刷骰）。
var _undo_stack: Array = []
var _undo_button: Button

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
var _deploy_seat := 0                # 热座布阵：0=玩家1，1=玩家2
var _deploy_assign_p0: Dictionary = {}  # 玩家1 的布阵（热座，切玩家2 时保存）
var _deploy_selected := ""           # 拿起待落位的 unit_id，"" 表示没有
var _deploy_pieces: Dictionary = {}  # unit_id -> Node3D（预览棋子）
var _peer_deploy_pieces: Dictionary = {}  # 联机：对方 ready 后的部署预览棋子（unit_id -> Node3D）
var _custom_deploy := false          # 已点「自定义部署」：清空默认布局，进入手动摆位

# 棋盘
var _tiles: Dictionary = {}          # Vector2i -> MeshInstance3D
var _tile_dots: Dictionary = {}      # Vector2i -> MeshInstance3D：可走格中央的圆点（色盲友好的形状线索）
var _dot_mat: StandardMaterial3D
var _hover_axial := Vector2i(-999, -999)
var _selected := -1                  # 选中单位的 instance_id
var _inspected_id := -1              # 点敌方单位「只读查看」的 instance_id（不选中、不显示高亮，只显示底部名签）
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
var _mat_pip_on: StandardMaterial3D          # 充能菱形材质（billboard + 贴图，和血条同套机制）
var _mat_pip_off: StandardMaterial3D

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
var _log_label: RichTextLabel
var _log_scroll: ScrollContainer
var _log_card: PanelContainer = null    # 日志卡片（背景半透明，可展开）
var _log_expand_btn: Button = null      # ▼ 展开日志
var _log_collapse_btn: Button = null    # ▲ 折叠日志
var _log_expanded := false              # 日志是否展开（4 行 / 10 行）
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
var _sel_move: Label
var _sel_move_box: HBoxContainer
var _sel_move_icon: TextureRect
var _move_ground_tex: Texture2D
var _move_flying_tex: Texture2D
var _sel_pips: Array[TextureRect] = []        # 充能菱形点（3 颗）
var _sel_status_row: HBoxContainer
var _sel_status_icons: Array[TextureRect] = []   # 状态图标（2D，取自同一张图集）
var _sel_status_more: Label                       # 状态超过上限时的「+N」角标
var _pinned_status_key: String = ""               # 点击固定的状态说明（触屏无 hover，点击补上）
var _pinned_unit_db_id: int = -1
var _sel_hp_fill_sb: StyleBoxFlat
var _quick_toggle: CheckButton        # 布阵期的「快速模式」开关
var _custom_deploy_btn: Button        # 布阵期的「自定义部署」按钮：清空默认布局进入手动摆位
var _ghost_buttons: Array[Button] = []   # 幽灵小按钮，换阵营时要跟着换 hover 描边色

# 右侧单位卡牌侧边栏（悬停 / 选中时出现）
var _hover_unit := ""                 # 鼠标悬停单位的 unit_id（"" = 无）
var _hover_inst := -1                 # 鼠标悬停单位的实例 id（-1 = 无；底部状态栏悬停回显用）
var _card_panel: PanelContainer
var _card_view: CardView
var _card_race: Label
var _card_boss: Label
var _card_live: Label

# 相机（轨道相机）
var _rig: CameraRig                    # CameraRig：轨道相机（缩放 / 旋转 / 平移 / 阻尼）
var _backdrop: ArenaBackdrop           # 棋盘外背景（按对阵种族换图，挂在相机下）

# 标题 / 规则画面
var _title: TitleScreen                     # TitleScreen：标题画面 + 玩法说明

## 3D 名签用的字体。Label3D 不继承 2D UI 的字体回退，中文必须显式挂系统字体。
var _ui_font: Font = null

# 待完成的技能输入
var _pending_skill := ""
var _pending_input := ""
var _pending_amount := 0           # positions 输入：要选的落点数量
var _pending_positions: Array = [] # positions 输入：已选的落点 [q,r]
var _pending_attack_target := -1   # 魔力激荡：选 surge 前的待攻击目标
var _rapid_total := 0              # 速射：总骰数（攻击力 + 1）
var _rapid_split: Array = []       # 速射：已分配 [{target, dice}]
var _rapid_remaining := 0          # 速射：剩余未分配骰数
var _pending_distribute := false   # 女王分配○：正在选目标
var _pending_distribute_target := -1  # 女王分配○：选中的目标
var _left_dragging := false      # 左键是否处于按住拖动（位移超阈值后转旋转视角）
var _left_drag_moved := 0.0      # 本次左键按下累计位移（像素）
# ── 移动端触摸：单指靠 Godot 的 emulate_mouse_from_touch 模拟鼠标（点选/拖动旋转已复用现有逻辑），
#    双指捏合缩放 + 双指拖动平移在这里单独处理（见 _handle_screen_touch / _handle_screen_drag）。
var _touch_points: Dictionary = {}       # 触摸点 index -> Vector2 位置
var _two_finger_dist := 0.0              # 双指距离（捏合缩放）
var _two_finger_mid_prev := Vector2.ZERO # 双指中点上一次位置（平移）
var _two_finger_active := false          # 双指手势进行中（忽略模拟鼠标，防第一个手指拖旋转干扰）
var _landscape_guard: ColorRect = null   # 移动端竖屏时的「请横屏」全屏遮罩
var _wechat_guard: ColorRect = null      # 微信内置浏览器引导「在浏览器打开」遮罩
var _landscape_label: Label = null
var _pending_from := -1
## dir2 输入（双管齐下）暂存第一个方向；ZERO 表示还没选。
var _pending_dir1 := Vector2i.ZERO
## dir2 输入：6 条黄色射线（方向 Vector2i -> 该方向可达格 Array[Vector2i]），选方向时按它判定与上色。
var _dir2_rays: Dictionary = {}

# 状态栏动作记录（保留最近 LOG_HISTORY_MAX 条）
var _log_history: Array = []        # 每条 = [中文, 英文]；切语言时整段重渲染

# ── 动画 / 音效 / 叙述
var _fx: BattleFx                          # 棋子动画 + 合成音效
var _names: Dictionary = {}                # instance_id -> 显示名（阵亡后 state 里查不到，所以提前存）
var _names_owner: Dictionary = {}           # instance_id -> owner（日志敌我配色用）
var _stats := {"damage": [0, 0], "kills": [0, 0], "attacks": [0, 0]}   # 按玩家座位统计，结算画面用
var _result_shown := false
var _settings_panel: PanelContainer = null
var _save_button: Button                # 战斗中的「保存游戏」
var _load_panel: PanelContainer = null  # 标题「载入游戏」的存档列表
var _load_list: VBoxContainer = null
var _confirm_panel: PanelContainer = null  # 删除存档的确认弹窗
var _confirm_title: Label = null
var _confirm_msg: Label = null
var _confirm_pending_path := ""  # 待删除的存档路径
var _menu_panel: PanelContainer = null  # Esc 弹出菜单（重开/保存/返回/音效）
var _menu_btn: Button = null            # 触屏设备右上角「菜单」按钮（没有 Esc 键，点它打开 Esc 菜单）
var _lang_btn: Button = null            # 右上角「EN/中文」语言切换按钮
var _save_slot := ""                    # 当前对局绑定的存档文件（空 = 还没手动存过；存过后再存覆盖同一档）
var _sfx_slider: HSlider = null
var _music_slider: HSlider = null
var _fullscreen_toggle: CheckButton = null
var _sound_toggle: CheckButton = null
var _unit_status_toggle: CheckButton = null   # 设置里的「显示单位状态」开关（头顶极简状态条常显）
var _show_unit_status := true                 # true = 每个单位头顶常显 血条 + 充能○ + 状态图标
var _sel_ring: MeshInstance3D
var _skill_tip_active := false            # 技能按钮浮窗正在显示（此时状态图标浮窗逻辑别把它收掉）
var _dice_viewport: SubViewport          # 独立渲染 3D 骰子（透明背景，左下角显示）
var _dice_tex: TextureRect               # 左下角显示骰子视口的贴图
var _dice_root: Node3D                   # 视口内的骰子容器（骰子并排）
var _dice_views: Array = []              # 当前显示的 Die3D 列表
var _odds_panel: PanelContainer
var _odds_label: Label
var _result_layer: CanvasLayer
var _result_title: Label
var _result_sub: Label
var _result_stats: Label

# ── 联机（R6）：网络层 + 房间状态
const NetClient = preload("res://src/net/net_client.gd")
## 联机中继服务器地址：debug 构建连本地 localhost:8080，正式（release）导出连腾讯云生产 wss。
## 腾讯云：nginx 监听 443 做 TLS 终止，反代到本机 ws-relay-server（8080）。
const NET_SERVER_PROD := "wss://magicmachines.kiidschool.cn/ws"

func _net_server_url() -> String:
	return "ws://localhost:8080" if OS.is_debug_build() else NET_SERVER_PROD
var _net: NetClient = null
var _net_state := ""              # ""（未联机）/ room（大厅）/ deploy（部署）/ battle（战斗）
var _net_room_code := ""
var _net_seed := 0
var _net_my_seat := 0
var _net_deploys: Array = [null, null]   # 两端部署申报（按座位索引），都齐了才开局
var _net_ready := false
var _net_panel: PanelContainer = null    # 联机大厅（创建/加入房间）
var _net_status: Label = null            # 联机大厅内的状态提示
var _net_status_key := ""                # 状态提示的源文 key（切语言时重算）
var _net_status_args: Array = []
var _net_banner: Label = null            # 部署/战斗阶段的联机状态横幅（房间码/等待对方）
var _net_code_input: LineEdit = null
var _net_reconnecting := false           # 断线后是否正在自动重连
var _net_retry_count := 0                # 本次断线已重试次数
var _net_retry_pending := false          # 是否已排了一次重试（避免重复排）
var _net_token := ""                     # 座位重连令牌：重连时带回服务器，找回自己的座位
var _net_peer_present := false           # 对方是否已加入房间（创建者视角：false=等待匹配中）
var _net_name_input: LineEdit = null     # 昵称输入（一次性，创建房间时作为房间名）
var _native_input_active := false        # 原生 HTML input 覆盖层正在显示（移动端软键盘用）
var _native_input_target: LineEdit = null
var _net_my_name := ""                    # 已确定的昵称：进对局后固定，重连时复用（不依赖可能已销毁的输入框）
var _net_room_list: VBoxContainer = null # 大厅房间列表容器
var _net_rooms: Array = []               # 最近一次 list 返回的房间摘要
var _net_matching := false               # 是否正在匹配队列中
var _net_room_name := ""                 # 房间名 / 对手昵称（横幅显示）
var _net_match_btn: Button = null        # 快速匹配按钮（匹配中切换为「取消匹配」）

# ── 新手教程（引导关卡）
var _tut_active := false                 # 是否在教程中
var _tut_stage := 1                      # 1 = 第一关（基础），2 = 第二关（技能解锁）
var _tut_waiting_start := false          # 是否在等玩家点「开始训练」（点了才能操作）
var _tut_explained: Dictionary = {}      # 已说明过的操作：{"move": true, "attack": true, "skill": true}
var _tut_layer: CanvasLayer = null       # 教程专用 CanvasLayer
var _tut_start_btn: Button = null        # 中央「开始训练」大按钮
var _tut_start_backdrop: ColorRect = null  # 中央大按钮背后的半透明遮罩（聚焦 + 拦截误点）
var _tut_rule_panel: PanelContainer = null  # 画面右侧规则说明浮窗
var _tut_rule_title: Label = null        # 规则说明标题
var _tut_rule_text: Label = null         # 规则说明正文
var _tut_rule_btn: Button = null         # 「了解」按钮
var _tut_skip_btn: Button = null         # 角落「跳过教程」按钮

## 教程规则说明：首次执行对应操作时，画面右侧弹出说明浮窗（带「了解」按钮，点掉后同类操作不再出现）。
## 说明是「事后」给的——玩家先体验一次动作，再看规则，印象更深。
const TUT_RULES := {
	"move": {
		"title": "移动",
		"text": "点击选中你的一个单位，绿色格子就是它能走到的范围（取决于移动力）。\n点一个绿格即可移动过去，移动会消耗行动点。",
	},
	"attack": {
		"title": "攻击与掷骰",
		"text": "红格是攻击范围，点一个红色敌人即可攻击。\n· 骰子数量 = 攻击方的攻击力\n· 骰面颜色 = 目标颜色 → 命中，计入伤害\n· 目标生命值降到 0 → 被消灭，你的主将 +1 充能 ○",
	},
	"skill": {
		"title": "技能",
		"text": "选中单位后，界面正下方会显示技能按钮（★）。\n技能消耗行动点 + 充能 ○（消灭敌人得 ○）。\n点技能按钮，再按提示选择目标。",
	},
	"camera": {
		"title": "视角操作",
		"text": "视角操作：\n· 左键拖动 = 旋转\n· 右键拖动 / WASD = 平移\n· 滚轮 = 缩放　Q / E = 旋转　R = 复位\n· 触屏：单指拖动旋转，双指拖动平移，双指捏合缩放",
	},
}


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
	_rig = CameraRig.new()
	_rig.name = "CameraRig"
	add_child(_rig)
	_backdrop = ArenaBackdrop.new()
	_backdrop.name = "Backdrop"
	_rig.camera.add_child(_backdrop)      # 挂相机下：跟着镜头走，铺满视野
	_build_light()
	_build_ui()
	_build_overlays()
	_build_landscape_guard()
	_build_wechat_guard()
	_title = TitleScreen.new()
	_title.name = "TitleScreen"
	_title.font = _ui_font
	add_child(_title)
	_title.build(_make_ghost_button)
	_title.faction_chosen.connect(_start_from_title)
	_title.rules_toggled.connect(_toggle_rules)
	_title.fullscreen_toggled.connect(_toggle_fullscreen)
	_title.quit_requested.connect(_on_quit)
	_title.settings_requested.connect(_open_settings)
	_title.load_requested.connect(_open_load_panel)
	_setup_native_input()   # Web 移动端：原生 HTML input 覆盖层（Godot LineEdit 软键盘不稳定）
	_title.tutorial_requested.connect(_start_tutorial)
	_show_title()
	_load_settings()
	if OS.has_feature("web"):
		_try_fullscreen_landscape()   # 加载成功即自动尝试全屏横屏（无手势可能被浏览器拒绝，兜底靠「开始训练」）
		# 微信内置浏览器：显示「在浏览器打开」引导（微信 WebView 不支持横屏全屏）
		if _wechat_guard != null and _is_wechat_env():
			_wechat_guard.visible = true
		# 手机浏览器：注入原生 DOM 监听，第一次点击（用户手势）直接请求全屏横屏
		_setup_fullscreen_tap()


## 载入中文字体：优先用打进 res:// 的 CJK 子集（Web 导出时评审浏览器没有本机字体，
## 绝不能依赖系统字体路径）；开发机兜底读系统字体。
## 子集来源：Noto Sans SC（SIL OFL，可再分发），只保留项目实际用到的 1115 个字符。
## 旧版是 macOS Hiragino 的子集——Apple 授权不可再分发，已替换。
func _load_cjk_font() -> Font:
	# 必须用 load()，不能用 FontFile.load_dynamic_font("res://….ttf")：
	# 导出后 res:// 里只有导入后的副本（.godot/imported/*.fontdata），没有原始 .ttf，
	# load_dynamic_font 读不到文件却仍返回 OK，得到一个**空字体**——本机编辑器里读得到源文件所以看不出来，
	# Web / 桌面导出里中文就全没了。load() 走资源重映射，两边都对。
	var res = load("res://assets/fonts/CJK.ttf")
	if res is Font and (res as Font).has_char(0x4E2D):   # 「中」：确认字形真的在
		return res
	# 开发机兜底：读系统字体（只在编辑器里有意义）
	for path in ["/System/Library/Fonts/Hiragino Sans GB.ttc", "/System/Library/Fonts/STHeiti Light.ttc"]:
		if FileAccess.file_exists(path):
			var ff := FontFile.new()
			if ff.load_dynamic_font(path) == OK:
				return ff
	return null


# ---------------------------------------------------------------- 开局

## 重开 = 回到布阵阶段。旧对局直接丢弃，没有"接手残局"的路径。
## 相机朝向：让本地玩家从「己方棋子身后」正对对手（对手在远端），主将→主将 的对角线是画面中轴。
## seat 0（主将 (0,5) 一侧）= yaw YAW_DEFAULT（30°）；seat 1（对向） = yaw +180°（wrap 后 -150°）。
func _orient_camera_for_seat(seat: int) -> void:
	var tgt := CameraRig.TARGET_DEFAULT
	var y := CameraRig.YAW_DEFAULT
	if seat == 1:
		y = wrapf(CameraRig.YAW_DEFAULT + 180.0, -180.0, 180.0)
		# 目标点关于棋盘中心(0,0)镜像：TARGET_DEFAULT 的偏移是为 seat 0 视角设计的，
		# 只转 yaw 不镜像 target 会让棋盘在反视角下跑到屏幕对侧（玩家看到的「中心偏移」）。
		tgt = Vector3(-tgt.x, 0.0, -tgt.z)
	# 立即到位（snap 不经阻尼）：保留玩家调好的缩放/俯仰，只镜像目标点 + 转偏航，
	# 避免「yaw 转了 180° 而 target 还没跟上」的过渡错乱。
	_rig.snap_to(tgt, _rig.dist_desired, _rig.pitch_desired, y)


func _start_new_game() -> void:
	if HexGrid.board_radius != 5:
		HexGrid.board_radius = 5   # 教程小棋盘结束后，任何标准开局都恢复 r=5（否则人机/热座误用小棋盘）
		_rebuild_board()
	_save_slot = ""              # 新一局不覆盖上一局的存档
	_phase = PHASE_DEPLOY
	_game = null
	_undo_stack.clear()         # 新一局清空撤销栈
	_rig.reset()                 # 新一局镜头回正（上一局的缩放/平移/旋转不带过来）
	_reset_input_state()
	_set_status_tip("", -1, Vector2.ZERO)
	_seed = _new_seed()
	_log_history.clear()
	_reset_match_stats()
	_fx.play_music("title")

	_deploy_picks = Deployment.default_lineup(_my_race)
	_deploy_slots = Deployment.deploy_slots(2, 0)
	_deploy_assign = Deployment.default_placement(_my_race, 0)
	_custom_deploy = false
	_deploy_seat = 0
	_deploy_assign_p0 = {}
	_deploy_selected = ""
	_clear_pieces()
	_rebuild_deploy_pieces()
	_auto_pick_next()            # 先决定手上拿谁，再刷新界面才有正确的提示
	_refresh_deploy_ui()
	_log("布阵阶段：已用默认布局摆好。点「开始战斗」直接开打，或点「自定义部署」重摆。")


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
		_log("还有 %d 个单位没摆。", [count - _deploy_assign.size()])
		return

	# 联机：部署完点「开始战斗」→ 发 ready（附部署），等对方也准备好再开局
	if _game_mode == "online":
		_net_send_ready()
		return

	# 热座：玩家1 布阵完 → 保存并切换到玩家2 布阵
	if _game_mode == "hotseat" and _deploy_seat == 0:
		_deploy_assign_p0 = _deploy_assign.duplicate()
		_start_deploy_seat(1)
		return

	var p0_assign := _deploy_assign_p0 if _game_mode == "hotseat" else _deploy_assign
	var p0: Dictionary = _deploy_result(p0_assign, Deployment.deploy_slots(2, 0))

	var p1_picks: Array
	var p1_slots: Array
	if _game_mode == "hotseat":
		var p1 := _deploy_result(_deploy_assign, Deployment.deploy_slots(2, 1))
		p1_picks = p1["picks"]
		p1_slots = p1["slots"]
	else:
		p1_picks = _pick_lineup(_enemy_race(), count)
		p1_slots = _auto_slots(1)

	var sides: Array = [
		{"race": _my_race, "picks": p0["picks"], "slots": p0["slots"]},
		{"race": _enemy_race(), "picks": p1_picks, "slots": p1_slots},
	]
	var r: Dictionary = Game.start(_seed, sides, _quick_mode)
	if not r["ok"]:
		_log("开局失败：%s", [r["error"]])
		return

	_game = r["game"]
	_phase = PHASE_BATTLE
	_deploy_selected = ""
	_clear_pieces()          # 丢掉全部布阵预览（含主将幽灵）
	_rebuild_pieces()
	_refresh_battle_ui()
	_fx.play_music("battle")
	_log_history.clear()     # 布阵阶段的操作提示到此为止，战斗日志从「战斗开始」写起
	_log("战斗开始（种子 %06d）。", [_seed])
	_orient_camera_for_seat(0)   # 每次进入战斗：镜头回到初始位（己方主将身后正对敌方主将）
	if _backdrop != null:
		_backdrop.set_matchup(_my_race, _enemy_race())   # 背景按对阵种族换图


## 热座：切换布阵玩家（seat 0=玩家1，1=玩家2），重建该玩家的阵容与部署位。
func _start_deploy_seat(seat: int) -> void:
	_deploy_seat = seat
	_orient_camera_for_seat(seat)   # 热座切换玩家：镜头转到当前玩家身后
	_deploy_assign = Deployment.default_placement(_current_deploy_race(), seat)
	_custom_deploy = false
	_deploy_selected = ""
	_deploy_picks = Deployment.default_lineup(_current_deploy_race())
	_deploy_slots = Deployment.deploy_slots(2, seat)
	_clear_pieces()
	_rebuild_deploy_pieces()
	_auto_pick_next()
	_refresh_deploy_ui()
	_log("玩家 %d 布阵：已用默认布局摆好，点「开始战斗」或点「自定义部署」重摆。", [seat + 1])


func _current_deploy_race() -> String:
	if _game_mode == "online":
		return _my_race   # 联机：只部署自己，座位只决定部署位
	return _my_race if _deploy_seat == 0 else _enemy_race()


## 从布阵字典 + 槽位列表提取 (picks, slots)，picks 与 slots 按槽位顺序一一对应。
func _deploy_result(assign: Dictionary, slots: Array) -> Dictionary:
	var picks: Array = []
	var placed: Array = []
	for cell in slots:
		var uid := _unit_at_slot_in(assign, cell)
		if uid != "":
			picks.append(uid)
			placed.append([cell.x, cell.y])
	return {"picks": picks, "slots": placed}


func _unit_at_slot_in(assign: Dictionary, cell: Vector2i) -> String:
	for uid in assign:
		if assign[uid] == cell:
			return uid
	return ""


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
			_log("已取回 %s。", [_unit_name(occupant)])
			_auto_pick_next()
		else:
			_deploy_selected = occupant
			_log("拿起 %s：点空格子放下，或再点它一次取回。", [_unit_name(occupant)])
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
	_log("%s → (%d, %d)。", [_unit_name(uid), cell.x, cell.y])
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
		_log("%s 已取回。", [_unit_name(unit_id)])
	_rebuild_deploy_pieces()
	_deploy_selected = unit_id
	_refresh_deploy_ui()


func _unit_at_slot(cell: Vector2i) -> String:
	for uid in _deploy_picks:
		if _deploy_assign.get(uid) == cell:
			return uid
	return ""


func _unit_name(unit_id: String) -> String:
	return I18n.t(str(UnitData.get_unit(unit_id).get("name", unit_id)))


## 摆好一个后自动接着选下一个没摆的，连点格子就能摆满。
func _auto_pick_next() -> void:
	if _deploy_selected != "":
		return
	for uid in _deploy_picks:
		if not _deploy_assign.has(uid):
			_deploy_selected = uid
			return
	_deploy_selected = ""


## 某种族的主将 unit_id（空串 = 找不到）。
func _boss_id_for_race(race: String) -> String:
	for id in UnitData.bosses():
		if str(UnitData.get_unit(id).get("race", "")) == race:
			return str(id)
	return ""


## 当前阵营（玩家1）的主将。战斗期用；布阵期要用 _boss_id_for_race(_current_deploy_race()) 才能拿到当前 seat 的主将。
func _my_boss_id() -> String:
	return _boss_id_for_race(_my_race)


## 布阵期只画「主将 + 已落位单位」的预览棋子，全部用 unit_id 当键。
func _rebuild_deploy_pieces() -> void:
	for node in _deploy_pieces.values():
		node.queue_free()
	_deploy_pieces.clear()
	var boss := _boss_id_for_race(_current_deploy_race())
	if boss != "":
		var bc: Vector2i = Deployment.boss_position(2, _deploy_seat)
		_deploy_pieces[boss] = _make_piece(ViewModel.deploy_piece(boss, bc, _deploy_seat))
	for uid in _deploy_picks:
		if _deploy_assign.has(uid):
			_deploy_pieces[uid] = _make_piece(ViewModel.deploy_piece(uid, _deploy_assign[uid], _deploy_seat))


func _highlight_deploy_slots() -> void:
	_clear_highlights()
	for cell in _deploy_slots:
		_set_tile(cell, _mat_dir if _unit_at_slot(cell) != "" else _mat_move)
	if _deploy_selected != "" and _deploy_assign.has(_deploy_selected):
		_set_tile(_deploy_assign[_deploy_selected], _mat_select)
	# 主将固定位单独标出来（不可移动，只是让玩家看清阵型）
	_set_tile(Deployment.boss_position(2, _deploy_seat), _mat_boss_slot)


## 骰子颜色 → 中文单字。快速模式「6 选 4」要一色挑一个，板凳按钮得标出来。
func _die_color_name(color: int) -> String:
	match color:
		UnitData.DieColor.RED: return I18n.t("红")
		UnitData.DieColor.YELLOW: return I18n.t("黄")
		UnitData.DieColor.BLUE: return I18n.t("蓝")
		UnitData.DieColor.GREEN: return I18n.t("绿")
		UnitData.DieColor.BLACK: return I18n.t("黑")
		UnitData.DieColor.WHITE: return I18n.t("白")
	return "?"


func _refresh_bench() -> void:
	for child in _bench_panel.get_children():
		_bench_panel.remove_child(child)
		child.queue_free()
	for uid in _deploy_picks:
		var b := Button.new()
		var color: int = int(UnitData.get_unit(uid).get("color", 0))
		b.text = ("✓ " if _deploy_assign.has(uid) else "") + _unit_name(uid) + " · " + _die_color_name(color)
		b.custom_minimum_size = Vector2(150, 44)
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
		var who := ""
		if _game_mode == "hotseat":
			who = I18n.t("玩家 %d · ") % (_deploy_seat + 1)
		_set_hud_title(I18n.t("布阵 · %s%s · 已放置 %d/%d") % [who, _race_name(_current_deploy_race()), _deploy_assign.size(), total])
	_hint_label.visible = true       # 从标题返回后曾被隐藏，这里必须设回
	_ap_row.visible = false          # 布阵期没有行动点
	_quick_toggle.visible = false   # 快速模式入口暂时隐藏（顶中央与「开始战斗」按钮重叠，待重排后再开放）
	_custom_deploy_btn.visible = not _custom_deploy   # 默认布局态显示「自定义部署」；点进去后隐藏
	_custom_deploy_btn.text = I18n.t("自定义部署")
	_sel_card.visible = false
	_turn_button.visible = false
	_start_button.visible = true
	_start_button.text = I18n.t("准备好了") if (_game_mode == "online" or _game_mode == "hotseat") else I18n.t("开始战斗")
	_undo_button.visible = false
	_start_button.disabled = _deploy_assign.size() < Deployment.deploy_count(2, _quick_mode)
	_skill_panel.visible = false
	_bench_panel.visible = true
	if _deploy_selected != "":
		_set_hint("「%s」待落位：点一个亮的格子。", [_unit_name(_deploy_selected)])
	elif _custom_deploy:
		_set_hint("点下方单位 → 点亮的格子落位。")
	else:
		_set_hint("已用默认布局摆好：点「开始战斗」，或点「自定义部署」重摆。")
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
	_log(("快速模式已开启：本局摆 %d 个单位。" if on else "快速模式已关闭：本局摆 %d 个单位。"), [keep])


## 「自定义部署」：清空默认布局，进入手动摆位（复用现有板凳 + 落位流程）。
func _on_custom_deploy() -> void:
	if _phase != PHASE_DEPLOY:
		return
	_deploy_assign = {}
	_custom_deploy = true
	_deploy_selected = ""
	_fx.play("click")
	_rebuild_deploy_pieces()
	_auto_pick_next()
	_refresh_deploy_ui()
	_log("已切换为自定义部署：点下方单位选中，再点亮的格子落位。")


func _refresh_battle_ui() -> void:
	_save_button.visible = _phase == PHASE_BATTLE
	_turn_button.visible = true
	_start_button.visible = false
	_undo_button.visible = _game_mode != "online"   # 联机无状态同步：撤销只在本地回退会造成双端分裂
	_bench_panel.visible = false
	_skill_panel.visible = true
	_hint_label.visible = true
	_ap_row.visible = true
	_quick_toggle.visible = false
	_custom_deploy_btn.visible = false
	_clear_highlights()          # 布阵阶段的黄/绿格不能带进战斗
	_refresh_sel_card()
	_refresh_accent()
	_refresh_hud()
	_set_hint("点单位行动 · 空格 结束回合 · Backspace 撤销 · Esc 菜单 · 右键平移 · 滚轮缩放 · Q/E 旋转")


# ---------------------------------------------------------------- 棋盘

func _build_materials() -> void:
	# 棋盘底色：偏冷的浅灰白（石灰岩）。棋子才是主角——黑色六边形底座（龙族）压在浅灰上
	# 轮廓最锐，象牙白圆底座（精灵）靠金色外环和投影与底色分开；底色再亮就会和白底座糊在一起。
	# 格间缝隙透出深色背景，网格线自然显出来。高亮色（走 / 打 / 选中 / 方向）是饱和色，
	# 在中性浅灰上仍然最跳。
	_mat_default = _mat(Color(0.71, 0.70, 0.69))
	# 一色一义：紫=晶石。中心格是「魔法水晶」的底座色（深紫石质，微弱自发光），水晶纹章叠在上面
	_mat_center = _mat(Color(0.27, 0.20, 0.42), Color(0.13, 0.08, 0.24))
	_mat_boss_slot = _mat(Color(0.93, 0.58, 0.2), Color(0.42, 0.20, 0.02))
	# 可走格：偏青、偏亮的绿（亮度与红色拉开，色盲玩家也靠明暗 + 格中圆点区分「能走」和「能打」）
	_mat_move = _mat(Color(0.25, 0.64, 0.50), Color(0.06, 0.24, 0.18))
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
	_mat_plate_bg = _billboard_mat(Color(0.80, 0.83, 0.87, 0.92))   # 空血槽浅灰：黑背景下掉血部分清晰可见
	_mat_hp_high = _billboard_mat(HP_COLOR_HIGH)
	_mat_hp_mid = _billboard_mat(HP_COLOR_MID)
	_mat_hp_low = _billboard_mat(HP_COLOR_LOW)
	# 底板与填充共面且都是 ALPHA + 无深度测试：不指定优先级时按到相机距离排序，
	# 远处的主将会先画填充再被半透明底板盖住（血条发暗发糊）。底板 0 → 填充 1 固定顺序。
	_mat_plate_bg.render_priority = 0
	for m in [_mat_hp_high, _mat_hp_mid, _mat_hp_low]:
		m.render_priority = 1
	_status_icons_tex = load(STATUS_ICONS_PATH)
	_pip_on_tex = load(PIP_ON_PATH)
	_pip_off_tex = load(PIP_OFF_PATH)
	_move_ground_tex = load("res://assets/ui/icon_move_ground.png")
	_move_flying_tex = load("res://assets/ui/icon_move_flying.png")
	_mat_pip_on = _billboard_tex_mat(_pip_on_tex)
	_mat_pip_off = _billboard_tex_mat(_pip_off_tex)


## 棋盘上的头顶图形牌材质：无光照 + 不写深度。
## 面向镜头不再靠材质 billboard（那会让血条 fill 的 position.x 左对齐偏移随镜头 yaw 旋转而错位、分离），
## 改由 plate 节点在 _scale_plate_of 里绕 Y 轴 look_at 镜头承担。
func _billboard_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	return m


## 带贴图的头顶图形牌材质（和 _billboard_mat 同一套，额外挂贴图）。
func _billboard_tex_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.render_priority = 1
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
	for c in HexGrid.cells_in_radius(HexGrid.board_radius):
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


## 重建棋盘（教程切换小棋盘用）：清掉旧格子与中心水晶，按当前 board_radius 重建。
func _rebuild_board() -> void:
	for c in _tiles.keys():
		if is_instance_valid(_tiles[c]):
			_tiles[c].queue_free()
	_tiles.clear()
	_tile_dots.clear()   # 圆点是格子的子节点，随格子一起释放；不清理会留下悬空引用（_clear_highlights 报 previously freed）
	if _center_crystal_pivot != null:
		_center_crystal_pivot.queue_free()
		_center_crystal_pivot = null
	_build_board()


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


## 每帧：中心水晶 / 选中光环的脉动，信息牌屏幕等大补偿。相机自己在 CameraRig 里跑。
## ── 移动端横屏引导：竖屏（宽<高）时盖一层全屏遮罩提示转横屏；转横屏自动放行。
## 只在 Web 平台生效（桌面窗口可自由拖动，不做限制）。
func _build_landscape_guard() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 100   # 最顶层，盖住一切 UI
	add_child(cl)
	_landscape_guard = ColorRect.new()
	_landscape_guard.color = Color(0.03, 0.04, 0.06, 1.0)
	_landscape_guard.set_anchors_preset(Control.PRESET_FULL_RECT)
	_landscape_guard.mouse_filter = Control.MOUSE_FILTER_STOP   # 拦截触摸，竖屏时别误点到底下的按钮
	cl.add_child(_landscape_guard)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_landscape_guard.add_child(v)
	var icon := Label.new()
	icon.text = "↺"
	icon.add_theme_font_size_override("font_size", 72)
	icon.add_theme_color_override("font_color", Color(0.62, 0.70, 0.78))
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(icon)
	_landscape_label = Label.new()
	_register_i18n_text(_landscape_label, "横屏穿越时空裂隙，启动！")
	_landscape_label.add_theme_font_size_override("font_size", 44)
	_landscape_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.30))
	_landscape_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_landscape_label)
	# 第一次点击任意位置会触发全屏横屏（见 _input），这里只做竖屏提示，不再放按钮
	var hint := Label.new()
	_register_i18n_text(hint, "点屏幕任意位置进入横屏全屏")
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", Color(0.62, 0.70, 0.78))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)
	_landscape_guard.visible = false


## ── 微信内置浏览器引导：微信 WebView 不支持横屏全屏，引导用户「在浏览器打开」。
## 检测到 MicroMessenger UA 时显示，盖在横屏引导之上（layer 101 > 100）。
func _build_wechat_guard() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 101
	add_child(cl)
	_wechat_guard = ColorRect.new()
	_wechat_guard.color = Color(0.03, 0.04, 0.06, 0.98)
	_wechat_guard.set_anchors_preset(Control.PRESET_FULL_RECT)
	_wechat_guard.mouse_filter = Control.MOUSE_FILTER_STOP
	cl.add_child(_wechat_guard)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 16)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wechat_guard.add_child(v)
	var icon := Label.new()
	icon.text = "···"
	icon.add_theme_font_size_override("font_size", 64)
	icon.add_theme_color_override("font_color", Color(0.45, 0.85, 0.45))
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(icon)
	var title := Label.new()
	_register_i18n_text(title, "请在浏览器中打开")
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.96, 0.98, 0.99))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var body := Label.new()
	_register_i18n_text(body, "微信内置浏览器无法横屏游玩\n点右上角「···」→ 选择「在浏览器打开」")
	body.add_theme_font_size_override("font_size", 18)
	body.add_theme_color_override("font_color", Color(0.80, 0.86, 0.92))
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body)
	_wechat_guard.visible = false


func _update_landscape_guard() -> void:
	if _landscape_guard == null:
		return
	var size := get_viewport().get_visible_rect().size
	_landscape_guard.visible = OS.has_feature("web") and size.x < size.y


func _process(delta: float) -> void:
	if _net != null:
		_net.poll()   # 联机：轮询 WebSocket 收包（seat/action/ready 等）
	_update_landscape_guard()
	# 中心格水晶纹章：极慢的轻摆 + 呼吸（和标题晶石的呼吸同语言；静止图案会像贴纸）
	if _center_crystal_pivot != null:
		_anim_t += delta
		_center_crystal_pivot.rotation.y = sin(_anim_t * 0.7) * 0.10
		_center_crystal_pivot.scale = Vector3.ONE * (1.0 + 0.025 * sin(_anim_t * 1.5))
	if _sel_ring != null and is_instance_valid(_sel_ring):
		_sel_ring.scale = Vector3.ONE * (1.0 + 0.06 * sin(_anim_t * 4.0))
	_rig.keys_enabled = _phase != PHASE_TITLE
	# Q/E 持续旋转：按住时每帧旋转（速度固定，不随帧率漂移）
	if _rig.keys_enabled:
		var rot_speed := 120.0   # 度/秒
		if Input.is_key_pressed(KEY_Q):
			_rig.rotate_by(-rot_speed * delta)
		if Input.is_key_pressed(KEY_E):
			_rig.rotate_by(rot_speed * delta)
		# Z/X 俯仰、C/V 缩放：按住持续（参考 Q/E），单次触发已从 _unhandled_input 移除
		var tilt_speed := 40.0   # 度/秒
		if Input.is_key_pressed(KEY_Z):
			_rig.tilt_by(-tilt_speed * delta)
		if Input.is_key_pressed(KEY_X):
			_rig.tilt_by(tilt_speed * delta)
		if Input.is_key_pressed(KEY_C):
			_rig.zoom_continuous(true, delta)
		if Input.is_key_pressed(KEY_V):
			_rig.zoom_continuous(false, delta)
	# 头顶信息牌「屏幕等大」：世界尺寸随镜头距离等比缩放 → 拉近拉远像素大小不变
	_scale_plates()
	# Web 移动端：轮询原生 input 覆盖层的值 + blur 状态（软键盘输入同步）
	if _native_input_active:
		_poll_native_input()


## 头顶信息牌的屏幕等大补偿：世界尺寸 = 基准 × (镜头距离 / 默认距离)。
## 拉近时信息牌不跟着放大（不挡模型），拉远时也不缩成看不清的小点。
func _scale_plates() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	for node in _pieces.values():
		_scale_plate_of(node as Node3D, cam)
	for node in _deploy_pieces.values():   # 布阵预览（主将位）也一起缩放
		_scale_plate_of(node as Node3D, cam)


## 单个棋子的信息牌 / 主将名字缩放：按「相机到这个棋子」的真实距离补偿透视，
## 远端主将与近端主将在屏幕上一样大（只按轨道距离缩放时，对面主将会小一圈、名字糊成一团）。
func _scale_plate_of(node: Node3D, cam: Camera3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	var head: Vector3 = node.global_position + Vector3(0.0, PLATE_Y, 0.0)
	var k: float = clampf(cam.global_position.distance_to(head) / CameraRig.DIST_DEFAULT, 0.35, 2.2)
	var plate := node.get_node_or_null("Plate") as Node3D
	if plate != null:
		plate.scale = Vector3.ONE * k
		# 绕 Y 轴面向镜头（替代材质 billboard）：血条 fill 的 position.x 左对齐在 plate 局部系 = 屏幕水平，
		# 不会随镜头 yaw 旋转错位，充能点/状态图标也随之稳定。
		var to_cam: Vector3 = cam.global_position - plate.global_position
		to_cam.y = 0.0
		if to_cam.length() > 0.001:
			plate.look_at(plate.global_position + to_cam, Vector3.UP)


## F：镜头对准选中单位；没选中就回棋盘默认位置。
func _cam_focus_selected() -> void:
	if _phase == PHASE_BATTLE and _selected >= 0 and _game != null and _game.state.units.has(_selected):
		_rig.focus_cell(_game.state.units[_selected].position)
	else:
		_rig.focus_default()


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
	hud_card.custom_minimum_size = Vector2(360, 0)
	hud_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(hud_card)

	var hud_v := VBoxContainer.new()
	hud_v.add_theme_constant_override("separation", 5)
	hud_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_card.add_child(hud_v)

	_hud_label = Label.new()
	_hud_label.add_theme_font_size_override("font_size", 20)
	_hud_label.add_theme_color_override("font_color", Color(0.92, 0.96, 0.98))
	hud_v.add_child(_hud_label)

	# AP 圆点：用 3 个亮点/暗点代替「行动点 2/3」的数字——一眼扫出还剩几点
	_ap_row = HBoxContainer.new()
	_ap_row.add_theme_constant_override("separation", 5)
	_ap_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_v.add_child(_ap_row)
	var ap_lbl := Label.new()
	_register_i18n_text(ap_lbl, "行动点")
	ap_lbl.add_theme_font_size_override("font_size", 13)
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

	# ── 左上：战斗日志（半透明底、默认 4 行、可展开到 10 行并滚动）
	var log_card := PanelContainer.new()
	_log_card = log_card
	log_card.add_theme_stylebox_override("panel", _sb_card(Color(0.42, 0.48, 0.56), 0.52, 0.30))
	log_card.mouse_filter = Control.MOUSE_FILTER_PASS
	_hud_root.add_child(log_card)
	var log_v := VBoxContainer.new()
	log_v.add_theme_constant_override("separation", 4)
	log_card.add_child(log_v)
	var log_head := HBoxContainer.new()
	log_head.add_theme_constant_override("separation", 6)
	log_v.add_child(log_head)
	var log_title := Label.new()
	_register_i18n_text(log_title, "战斗日志")
	log_title.add_theme_font_size_override("font_size", 13)
	log_title.add_theme_color_override("font_color", Color(0.86, 0.90, 0.94))
	log_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	log_head.add_child(log_title)
	_log_collapse_btn = _make_icon_button("▲")
	_log_collapse_btn.pressed.connect(_collapse_log)
	_log_collapse_btn.visible = false
	log_head.add_child(_log_collapse_btn)
	_log_expand_btn = _make_icon_button("▼")
	_log_expand_btn.pressed.connect(_expand_log)
	log_head.add_child(_log_expand_btn)
	var log_scroll := ScrollContainer.new()
	_log_scroll = log_scroll
	log_scroll.custom_minimum_size = Vector2(190, LOG_COLLAPSED_H)
	log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	log_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	log_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	log_v.add_child(log_scroll)

	_log_label = RichTextLabel.new()
	_log_label.bbcode_enabled = true
	_log_label.add_theme_font_size_override("font_size", 12)   # 比标题「战斗日志」(13px) 小一号
	_log_label.add_theme_color_override("default_color", Color(0.70, 0.76, 0.84))
	_log_label.add_theme_color_override("font_color", Color(0.70, 0.76, 0.84))
	_log_label.fit_content = true
	_log_label.scroll_active = false
	_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE   # 不接鼠标，让触摸/模拟鼠标落到 ScrollContainer 上滚动日志
	log_scroll.add_child(_log_label)

	# ── 顶中央：结束回合 + 撤销（主操作，醒目居中）
	var top_center := HBoxContainer.new()
	top_center.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_center.offset_top = 44.0
	top_center.offset_bottom = 92.0
	top_center.alignment = BoxContainer.ALIGNMENT_CENTER
	top_center.add_theme_constant_override("separation", 12)
	layer.add_child(top_center)

	_turn_button = _make_accent_button(I18n.t("结束回合"))
	_turn_button.custom_minimum_size = Vector2(150, 44)
	_turn_button.add_theme_font_size_override("font_size", 16)
	_turn_button.pressed.connect(_on_end_turn)
	top_center.add_child(_turn_button)

	_undo_button = _make_ghost_button(I18n.t("⎌ 撤销"))
	_undo_button.custom_minimum_size = Vector2(120, 44)
	_undo_button.add_theme_font_size_override("font_size", 15)
	# 撤销按钮：不透明背景（单机模式下也别让它在黑底上「隐身」）
	var usb := StyleBoxFlat.new()
	usb.bg_color = Color(0.18, 0.22, 0.28, 1.0)
	usb.border_color = Color(0.50, 0.58, 0.68, 0.65)
	usb.set_border_width_all(1)
	usb.set_corner_radius_all(7)
	usb.content_margin_left = 14.0
	usb.content_margin_right = 14.0
	usb.content_margin_top = 6.0
	usb.content_margin_bottom = 6.0
	_undo_button.add_theme_stylebox_override("normal", usb)
	var usb_h: StyleBoxFlat = usb.duplicate()
	usb_h.bg_color = Color(0.26, 0.31, 0.40, 1.0)
	usb_h.border_color = Color(_accent(), 0.85)
	_undo_button.add_theme_stylebox_override("hover", usb_h)
	_undo_button.pressed.connect(_on_undo)
	top_center.add_child(_undo_button)

	# 布阵阶段用「开始战斗」占同一个位置；两个按钮互斥显示（隐藏的那个不占 HBox 空间）
	_start_button = _make_accent_button("开始战斗")
	_start_button.custom_minimum_size = Vector2(150, 44)
	_start_button.add_theme_font_size_override("font_size", 16)
	_start_button.pressed.connect(_begin_battle)
	top_center.add_child(_start_button)

	# 布阵阶段：默认布局旁边放「自定义部署」——点它清空默认布局，进入手动摆位流程。
	# 「自定义部署」是布阵期重要次级操作，不能像普通 ghost 那么暗：半实心底 + 亮字 + 阵营色描边。
	_custom_deploy_btn = _make_ghost_button(I18n.t("自定义部署"))
	_custom_deploy_btn.custom_minimum_size = Vector2(120, 44)
	_custom_deploy_btn.add_theme_font_size_override("font_size", 15)
	_custom_deploy_btn.add_theme_color_override("font_color", Color(0.95, 0.97, 0.99))
	_custom_deploy_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	_custom_deploy_btn.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	var cd_sb := StyleBoxFlat.new()
	cd_sb.bg_color = Color(0.16, 0.20, 0.26, 0.92)
	cd_sb.border_color = Color(_accent(), 0.75)
	cd_sb.set_border_width_all(1)
	cd_sb.set_corner_radius_all(6)
	cd_sb.content_margin_left = 12.0
	cd_sb.content_margin_right = 12.0
	cd_sb.content_margin_top = 5.0
	cd_sb.content_margin_bottom = 5.0
	_custom_deploy_btn.add_theme_stylebox_override("normal", cd_sb)
	var cd_hover: StyleBoxFlat = cd_sb.duplicate()
	cd_hover.bg_color = Color(_accent(), 0.28)
	cd_hover.border_color = Color(_accent(), 1.0)
	_custom_deploy_btn.add_theme_stylebox_override("hover", cd_hover)
	var cd_pressed: StyleBoxFlat = cd_sb.duplicate()
	cd_pressed.bg_color = Color(_accent(), 0.42)
	_custom_deploy_btn.add_theme_stylebox_override("pressed", cd_pressed)
	_custom_deploy_btn.pressed.connect(_on_custom_deploy)
	_custom_deploy_btn.visible = false
	top_center.add_child(_custom_deploy_btn)

	# ── Esc 菜单（画面中央、不透明）：重开 / 保存 / 返回 / 音效
	_menu_panel = PanelContainer.new()
	_menu_panel.set_anchors_preset(Control.PRESET_CENTER)
	_menu_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_menu_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu_panel.custom_minimum_size = Vector2(340, 0)
	_menu_panel.add_theme_stylebox_override("panel", _sb_card(TITLE_VIOLET, 1.0, 0.60, 22.0))
	_menu_panel.visible = false
	layer.add_child(_menu_panel)
	var menu_v := VBoxContainer.new()
	menu_v.add_theme_constant_override("separation", 10)
	_menu_panel.add_child(menu_v)
	menu_v.add_child(UiKit.label("菜 单", 20, TITLE_TEXT))
	var surrender_btn := _make_ghost_button(I18n.t("投降"))
	surrender_btn.pressed.connect(_on_surrender)
	menu_v.add_child(surrender_btn)
	var menu_close := _make_ghost_button(I18n.t("继续游戏"))
	menu_close.pressed.connect(func(): _menu_panel.visible = false)
	menu_v.add_child(menu_close)
	_restart_button = _make_ghost_button(I18n.t("重开一局"))
	_restart_button.pressed.connect(_start_new_game)
	menu_v.add_child(_restart_button)
	_save_button = _make_ghost_button(I18n.t("保存游戏"))
	_save_button.pressed.connect(_manual_save)
	menu_v.add_child(_save_button)
	var load_button := _make_ghost_button(I18n.t("载入游戏"))
	load_button.pressed.connect(func():
		_menu_panel.visible = false
		_open_load_panel())
	menu_v.add_child(load_button)
	_to_title_button = _make_ghost_button(I18n.t("主菜单"))
	_to_title_button.pressed.connect(_show_title)
	menu_v.add_child(_to_title_button)
	var settings_button := _make_ghost_button(I18n.t("设置"))
	settings_button.pressed.connect(func():
		_menu_panel.visible = false
		_open_settings())
	menu_v.add_child(settings_button)

	# ── 右上角「EN/中文」语言切换按钮（点了会变成什么：中文界面显示 EN，英文界面显示 中文）
	_lang_btn = _make_ghost_button(_lang_label())
	_lang_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_lang_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_lang_btn.offset_left = -232.0
	_lang_btn.offset_right = -184.0
	_lang_btn.offset_top = 10.0
	_lang_btn.offset_bottom = 62.0
	_lang_btn.custom_minimum_size = Vector2(48, 52)
	_lang_btn.add_theme_font_size_override("font_size", 17)
	_lang_btn.pressed.connect(_on_lang_toggle)
	layer.add_child(_lang_btn)

	# ── 右上角「全屏切换」按钮（一键进入/退出全屏）
	var _fullscreen_btn := _make_ghost_button("")
	_fullscreen_btn.icon = load("res://assets/ui/icon_fullscreen.png")
	_fullscreen_btn.expand_icon = false
	_fullscreen_btn.tooltip_text = I18n.t("全屏切换")
	_fullscreen_btn.set_meta("i18n_tip", "全屏切换")
	_fullscreen_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_fullscreen_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_fullscreen_btn.offset_left = -176.0
	_fullscreen_btn.offset_right = -128.0
	_fullscreen_btn.offset_top = 10.0
	_fullscreen_btn.offset_bottom = 62.0
	_fullscreen_btn.custom_minimum_size = Vector2(48, 52)
	_fullscreen_btn.pressed.connect(_toggle_fullscreen)
	layer.add_child(_fullscreen_btn)

	# ── 右上角「菜单」按钮（触屏设备专用：没有 Esc 键，点它打开 Esc 菜单）
	_menu_btn = _make_ghost_button(I18n.t("菜单"))
	_menu_btn.icon = load("res://assets/ui/icon_menu.png")   # ☰ 字形度量异常（全角+偏高），改用受控的三横线图标
	_menu_btn.expand_icon = false   # 原始尺寸 22×18，和 18px 文本高度对齐
	_menu_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_menu_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_menu_btn.offset_left = -122.0
	_menu_btn.offset_right = -12.0
	_menu_btn.offset_top = 10.0
	_menu_btn.offset_bottom = 62.0
	_menu_btn.custom_minimum_size = Vector2(110, 52)
	_menu_btn.add_theme_font_size_override("font_size", 18)
	_menu_btn.pressed.connect(_toggle_menu)
	_menu_btn.visible = _has_touchscreen()
	layer.add_child(_menu_btn)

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
	hp_bg.bg_color = Color(0.80, 0.83, 0.87, 0.95)
	hp_bg.set_corner_radius_all(4)
	_sel_hp_fill_sb = StyleBoxFlat.new()
	_sel_hp_fill_sb.bg_color = Color(0.31, 0.82, 0.54)
	_sel_hp_fill_sb.set_corner_radius_all(4)
	_sel_hp_bar.add_theme_stylebox_override("background", hp_bg)
	_sel_hp_bar.add_theme_stylebox_override("fill", _sel_hp_fill_sb)
	sel_row.add_child(_sel_hp_bar)

	_sel_hp_text = Label.new()
	_sel_hp_text.add_theme_font_size_override("font_size", 13)
	_sel_hp_text.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	sel_row.add_child(_sel_hp_text)

	_sel_move_box = HBoxContainer.new()
	_sel_move_box.add_theme_constant_override("separation", 3)
	_sel_move_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sel_move_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sel_row.add_child(_sel_move_box)
	_sel_move_icon = TextureRect.new()
	_sel_move_icon.custom_minimum_size = Vector2(16, 16)
	_sel_move_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sel_move_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sel_move_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sel_move_box.add_child(_sel_move_icon)
	_sel_move = Label.new()
	_sel_move.add_theme_font_size_override("font_size", 13)
	_sel_move.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	_sel_move_box.add_child(_sel_move)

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
	_sel_status_more.add_theme_font_size_override("font_size", 13)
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
	_register_i18n_text(_quick_toggle, "快速模式：只摆 4 个单位（6 选 4）")
	_quick_toggle.focus_mode = Control.FOCUS_NONE
	_quick_toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_quick_toggle.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_quick_toggle.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_quick_toggle.offset_left = -150.0
	_quick_toggle.offset_right = 150.0
	_quick_toggle.offset_top = 12.0
	_quick_toggle.offset_bottom = 44.0
	_quick_toggle.add_theme_font_size_override("font_size", 13)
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
	_card_panel.grow_vertical = Control.GROW_DIRECTION_END   # 英文卡面变高时只向下长，不往上顶右上角按钮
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

	var card_head := CenterContainer.new()
	card_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_v.add_child(card_head)
	var card_head_h := HBoxContainer.new()
	card_head_h.add_theme_constant_override("separation", 8)
	card_head_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_head.add_child(card_head_h)
	_card_race = Label.new()
	_card_race.add_theme_font_size_override("font_size", 13)
	_card_race.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_head_h.add_child(_card_race)
	_card_boss = Label.new()
	_register_i18n_text(_card_boss, "主 将")
	_card_boss.add_theme_font_size_override("font_size", 13)
	_card_boss.add_theme_color_override("font_color", TITLE_GOLD)
	card_head_h.add_child(_card_boss)

	# ── 完整卡面（原 Slide 卡面）：中文模式原图；英文模式由 CardView 用不透明色块盖掉
	#    名称区与规则区的中文，改写英文（宽度与卡面一致，字多则缩字号 / 向下扩卡）
	_card_view = CardView.new()
	card_v.add_child(_card_view)

	_card_live = Label.new()
	_card_live.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_live.add_theme_font_size_override("font_size", 13)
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
	_tip_desc.add_theme_font_size_override("font_size", 13)
	_tip_desc.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	tip_v.add_child(_tip_desc)
	_tip_turns = Label.new()
	_tip_turns.add_theme_font_size_override("font_size", 13)
	_tip_turns.add_theme_color_override("font_color", TITLE_TEXT_FAINT)
	tip_v.add_child(_tip_turns)

	# ── 设置面板（标题菜单「设置」打开）：音量滑条 + 全屏切换 + 关闭
	# 弹窗层必须高于标题层（10），否则从标题打开的设置 / 载入面板被标题画面盖住看不见
	var popup_layer := CanvasLayer.new()
	popup_layer.layer = 12
	add_child(popup_layer)
	_settings_panel = PanelContainer.new()
	_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	_settings_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_settings_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_settings_panel.custom_minimum_size = Vector2(420, 0)
	_settings_panel.add_theme_stylebox_override("panel", _sb_card(TITLE_VIOLET, 0.97, 0.55, 22.0))
	_settings_panel.visible = false
	popup_layer.add_child(_settings_panel)
	var set_v := VBoxContainer.new()
	set_v.add_theme_constant_override("separation", 12)
	_settings_panel.add_child(set_v)
	set_v.add_child(UiKit.label("设 置", 22, TITLE_TEXT))
	# 全屏显示放最上面并高亮（手机横屏是首要操作）
	_fullscreen_toggle = CheckButton.new()
	_register_i18n_text(_fullscreen_toggle, "全屏显示")
	_fullscreen_toggle.focus_mode = Control.FOCUS_NONE
	_fullscreen_toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_fullscreen_toggle.add_theme_font_size_override("font_size", 18)
	_fullscreen_toggle.add_theme_color_override("font_color", Color(1.0, 0.92, 0.4))
	_fullscreen_toggle.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.6))
	_fullscreen_toggle.toggled.connect(_on_fullscreen_toggled)
	set_v.add_child(_fullscreen_toggle)
	_sound_toggle = CheckButton.new()
	_sound_toggle.text = I18n.t("音效")
	_sound_toggle.focus_mode = Control.FOCUS_NONE
	_sound_toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_sound_toggle.add_theme_font_size_override("font_size", 15)
	_sound_toggle.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	_sound_toggle.toggled.connect(_on_sound_toggled)
	set_v.add_child(_sound_toggle)
	# 单位状态常显开关（头顶血条 + 充能○ + 状态图标；关掉就回到「有事才显示」的省画面模式）
	_unit_status_toggle = CheckButton.new()
	_register_i18n_text(_unit_status_toggle, "显示单位状态")
	_unit_status_toggle.focus_mode = Control.FOCUS_NONE
	_unit_status_toggle.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_unit_status_toggle.add_theme_font_size_override("font_size", 15)
	_unit_status_toggle.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	_unit_status_toggle.toggled.connect(_on_unit_status_toggled)
	set_v.add_child(_unit_status_toggle)
	_sfx_slider = _make_setting_slider()
	_music_slider = _make_setting_slider()
	_sfx_slider.value_changed.connect(_on_sfx_changed)
	_music_slider.value_changed.connect(_on_music_changed)
	set_v.add_child(_setting_row(I18n.t("音效音量"), _sfx_slider))
	set_v.add_child(_setting_row(I18n.t("音乐音量"), _music_slider))
	var set_close := _make_ghost_button(I18n.t("关闭"))
	set_close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	set_close.pressed.connect(_close_settings)
	set_v.add_child(set_close)

	# ── 载入面板（标题菜单「载入游戏」打开）：存档列表，每行 载入 / 删除
	_load_panel = PanelContainer.new()
	_load_panel.set_anchors_preset(Control.PRESET_CENTER)
	_load_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_load_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_load_panel.custom_minimum_size = Vector2(560, 0)
	_load_panel.add_theme_stylebox_override("panel", _sb_card(TITLE_VIOLET, 0.97, 0.55, 22.0))
	_load_panel.visible = false
	popup_layer.add_child(_load_panel)
	var load_v := VBoxContainer.new()
	load_v.add_theme_constant_override("separation", 12)
	_load_panel.add_child(load_v)
	load_v.add_child(UiKit.label("载 入 游 戏", 22, TITLE_TEXT))
	var load_scroll := ScrollContainer.new()
	load_scroll.custom_minimum_size = Vector2(0, 280)
	load_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	load_v.add_child(load_scroll)
	_load_list = VBoxContainer.new()
	_load_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_load_list.add_theme_constant_override("separation", 8)
	load_scroll.add_child(_load_list)
	var load_close := _make_ghost_button(I18n.t("关闭"))
	load_close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	load_close.pressed.connect(func(): _load_panel.visible = false)
	load_v.add_child(load_close)

	# ── 删除确认弹窗（存档列表点「删除」后弹出，避免误删）
	_confirm_panel = PanelContainer.new()
	_confirm_panel.set_anchors_preset(Control.PRESET_CENTER)
	_confirm_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_confirm_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_confirm_panel.custom_minimum_size = Vector2(420, 0)
	_confirm_panel.add_theme_stylebox_override("panel", _sb_card(TITLE_GOLD, 0.97, 0.55, 22.0))
	_confirm_panel.visible = false
	popup_layer.add_child(_confirm_panel)
	var conf_v := VBoxContainer.new()
	conf_v.add_theme_constant_override("separation", 14)
	_confirm_panel.add_child(conf_v)
	_confirm_title = UiKit.label("删 除 存 档", 20, TITLE_TEXT)
	conf_v.add_child(_confirm_title)
	_confirm_msg = UiKit.label("确定要删除这个存档吗？", 14, TITLE_TEXT_DIM)
	_confirm_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	conf_v.add_child(_confirm_msg)
	var conf_row := HBoxContainer.new()
	conf_row.alignment = BoxContainer.ALIGNMENT_CENTER
	conf_row.add_theme_constant_override("separation", 16)
	conf_v.add_child(conf_row)
	var conf_yes := _make_ghost_button(I18n.t("确认删除"))
	conf_yes.pressed.connect(_confirm_delete)
	conf_row.add_child(conf_yes)
	var conf_no := _make_ghost_button(I18n.t("取消"))
	conf_no.pressed.connect(func(): _confirm_panel.visible = false)
	conf_row.add_child(conf_no)


## ── 设置系统：音量 / 全屏，持久化到 user://settings.cfg ─────────────────────────

const SETTINGS_PATH := "user://settings.cfg"
const SETTINGS_VERSION := 2   # v2：显示单位状态开关 + 全屏默认值迁移（v1 的 fullscreen 是「退出时的窗口状态」不是玩家选择）
const SFX_DB_MIN := -40.0
const SFX_DB_MAX := 0.0


func _make_setting_slider() -> HSlider:
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 100.0
	s.step = 1.0
	s.custom_minimum_size = Vector2(200, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.focus_mode = Control.FOCUS_NONE
	return s


func _setting_row(title: String, slider: HSlider) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	var lbl := UiKit.label(title, 15, TITLE_TEXT_DIM)
	lbl.custom_minimum_size = Vector2(80, 0)
	hb.add_child(lbl)
	hb.add_child(slider)
	return hb


func _db_to_percent(db: float) -> float:
	return clampf((db - SFX_DB_MIN) / (SFX_DB_MAX - SFX_DB_MIN), 0.0, 1.0) * 100.0


func _percent_to_db(p: float) -> float:
	return lerpf(SFX_DB_MIN, SFX_DB_MAX, p / 100.0)


func _is_fullscreen() -> bool:
	return DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN


func _apply_fullscreen(fs: bool) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fs else DisplayServer.WINDOW_MODE_WINDOWED)


## 桌面版（macOS / Windows / Linux）默认全屏：首次启动没有 settings.cfg 时生效（之后听 settings.cfg 里用户的开关）。
## Web 不算（浏览器全屏需要用户手势，走 _try_fullscreen_landscape）；编辑器 F5 运行、headless 测试也不抢全屏。
func _desktop_fullscreen_default() -> bool:
	if OS.has_feature("web") or OS.has_feature("editor"):
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return true


## settings.cfg 的读写只在真窗口下做：--headless（测试 / 导出探针）会把 _is_fullscreen() 读成 false，
## 退出时 _save_settings() 又把 fullscreen=false 写回玩家存档 —— 测一次就把玩家的全屏选择冲掉。
func _settings_io_enabled() -> bool:
	return DisplayServer.get_name() != "headless"


## 语言按钮文字：显示「点了会变成什么」（中文界面显示 EN，英文界面显示 中文）。
func _lang_label() -> String:
	return "中文" if I18n.is_en() else "EN"


func _on_lang_toggle() -> void:
	I18n.toggle_lang()
	_apply_language()


## 一键切换全屏：桌面切 DisplayServer 全屏，Web 切浏览器全屏（requestFullscreen/exitFullscreen）。
func _toggle_fullscreen() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("""
		if (document.fullscreenElement) {
			document.exitFullscreen().catch(function(){});
		} else {
			document.documentElement.requestFullscreen().catch(function(){});
		}
		""")
	else:
		_apply_fullscreen(not _is_fullscreen())


## Web 端：请求全屏 + 锁定横屏（移动浏览器全屏即横屏）。
## 加载成功后自动尝试一次；「开始训练」按钮点击时作为用户手势再触发一次（浏览器要求手势才能全屏）。
func _try_fullscreen_landscape() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("""
	if (screen.orientation && screen.orientation.lock) {
		screen.orientation.lock('landscape').catch(function(){});
	}
	if (document.documentElement.requestFullscreen && !document.fullscreenElement) {
		document.documentElement.requestFullscreen().catch(function(){});
	}
	""")


## 手机浏览器：注入原生 DOM 监听，第一次点击（用户手势）直接请求全屏横屏。
## 不能用 Godot 的 _input：Godot Web 的输入在 requestAnimationFrame 循环里派发，已脱离浏览器
## 的「用户手势」(transient user activation) 调用栈，requestFullscreen 会被浏览器静默拒绝
## （实测手机点不动）。必须用原生 addEventListener 在浏览器原始 touch/pointer/click/keydown
## 事件里调用，那才是真用户手势；成功进全屏 (fullscreenElement) 才撤监听，失败保留下次重试。
func _setup_fullscreen_tap() -> void:
	if not OS.has_feature("web") or not _has_touchscreen():
		return
	JavaScriptBridge.eval("""
	(function(){
		if (window.__mm_fullscreen_bound) return;
		window.__mm_fullscreen_bound = true;
		function tryFullscreen() {
			if (document.fullscreenElement) { cleanup(); return; }
			if (screen.orientation && screen.orientation.lock) {
				screen.orientation.lock('landscape').catch(function(){});
			}
			if (document.documentElement.requestFullscreen) {
				document.documentElement.requestFullscreen().then(cleanup).catch(function(){});
			} else {
				cleanup();
			}
		}
		function cleanup() {
			['pointerdown','touchstart','click','keydown'].forEach(function(t){
				window.removeEventListener(t, tryFullscreen, {capture:true, passive:true});
			});
		}
		['pointerdown','touchstart','click','keydown'].forEach(function(t){
			window.addEventListener(t, tryFullscreen, {capture:true, passive:true});
		});
	})();
	""")


func _load_settings() -> void:
	if not _settings_io_enabled():
		return
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		# 首次运行（还没有 settings.cfg）：桌面版默认全屏；Web / 编辑器运行 / headless 测试维持窗口
		_apply_fullscreen(_desktop_fullscreen_default())
		return
	_fx.volume_db = float(cfg.get_value("audio", "sfx_db", _fx.volume_db))
	_fx.music_volume_db = float(cfg.get_value("audio", "music_db", _fx.music_volume_db))
	_fx.muted = bool(cfg.get_value("audio", "muted", false))
	# v1 的 settings.cfg 每次退出都会把当时的窗口状态写进 display/fullscreen（旧版本默认窗口化 → 全存成 false），
	# 那不是玩家主动选的。v1 文件忽略存下来的 fullscreen，按桌面默认（全屏）走；v2 起才尊重存档里的开关。
	var ver: int = int(cfg.get_value("meta", "version", 1))
	var fs_default: bool = _desktop_fullscreen_default()
	_apply_fullscreen(bool(cfg.get_value("display", "fullscreen", fs_default)) if ver >= SETTINGS_VERSION else fs_default)
	_show_unit_status = bool(cfg.get_value("display", "unit_status", true))
	if _sfx_slider != null:
		_sfx_slider.set_value_no_signal(_db_to_percent(_fx.volume_db))
		_music_slider.set_value_no_signal(_db_to_percent(_fx.music_volume_db))
		_fullscreen_toggle.set_pressed_no_signal(_is_fullscreen())
	if _unit_status_toggle != null:
		_unit_status_toggle.set_pressed_no_signal(_show_unit_status)


func _save_settings() -> void:
	if not _settings_io_enabled():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", SETTINGS_VERSION)
	cfg.set_value("audio", "sfx_db", _fx.volume_db)
	cfg.set_value("audio", "music_db", _fx.music_volume_db)
	cfg.set_value("audio", "muted", _fx.muted)
	cfg.set_value("display", "fullscreen", _is_fullscreen())
	cfg.set_value("display", "unit_status", _show_unit_status)
	cfg.save(SETTINGS_PATH)


func _on_sfx_changed(v: float) -> void:
	_fx.volume_db = _percent_to_db(v)
	_save_settings()


func _on_music_changed(v: float) -> void:
	_fx.music_volume_db = _percent_to_db(v)
	_fx.apply_music_volume()   # 当前正在放的曲目立刻生效（play_music 同曲会提前返回）
	_save_settings()


func _on_fullscreen_toggled(on: bool) -> void:
	_apply_fullscreen(on)
	_save_settings()


func _on_sound_toggled(on: bool) -> void:
	_fx.muted = not on
	_save_settings()


## 设置里的「显示单位状态」：开着 = 每个单位头顶常显 血条 + 充能○ + 状态图标；关掉 = 回到「有事才显示」。
func _on_unit_status_toggled(on: bool) -> void:
	_show_unit_status = on
	_save_settings()
	_refresh_info_labels()


func _open_settings() -> void:
	if _settings_panel == null:
		return
	# 打开时同步当前音效开关 / 音量 / 全屏状态到控件（避免显示过期值）
	if _sound_toggle != null:
		_sound_toggle.set_pressed_no_signal(not _fx.muted)
	if _sfx_slider != null:
		_sfx_slider.set_value_no_signal(_db_to_percent(_fx.volume_db))
	if _music_slider != null:
		_music_slider.set_value_no_signal(_db_to_percent(_fx.music_volume_db))
	if _fullscreen_toggle != null:
		_fullscreen_toggle.set_pressed_no_signal(_is_fullscreen())
	if _unit_status_toggle != null:
		_unit_status_toggle.set_pressed_no_signal(_show_unit_status)
	_settings_panel.visible = true


func _close_settings() -> void:
	if _settings_panel != null:
		_settings_panel.visible = false


## ── 存档：保存 / 载入对局快照到 user://save.json ─────────────────────────────

const SAVE_PATH := "user://save.json"      # 自动存档（返回标题 / 退出时写入）
const SAVE_DIR := "user://saves"           # 手动存档目录：每局一个 slot_*.json


## 写一份存档到 path。成功返回 true。
func _save_game(path: String = SAVE_PATH) -> bool:
	if _game == null:
		return false
	var data := {
		"version": 2,
		"saved_at": int(Time.get_unix_time_from_system()),
		"turn": _game.state.turn_number,
		"my_race": _my_race,
		"game_mode": _game_mode,
		"enemy_race_override": _enemy_race_override,
		"seed": _seed,
		"quick_mode": _quick_mode,
		"game": _game.snapshot(),
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	return true


## 战斗中点「保存游戏」：第一次建一个新存档，之后在同一局里再点覆盖它。
## （从存档载入的对局沿用原存档位。想存成另一份？重开 / 回标题再开新局即可。）
func _manual_save() -> void:
	if _game == null or _phase != PHASE_BATTLE or _game.state.game_over:
		return
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	if _save_slot == "":
		var stamp := int(Time.get_unix_time_from_system())
		var path := "%s/slot_%d.json" % [SAVE_DIR, stamp]
		var n := 1
		while FileAccess.file_exists(path):     # 同一秒内连存不覆盖
			path = "%s/slot_%d_%d.json" % [SAVE_DIR, stamp, n]
			n += 1
		_save_slot = path
	if _save_game(_save_slot):
		_log("已保存游戏（回合 %d）。", [_game.state.turn_number])
		_register_i18n_text(_save_button, "已保存")
		get_tree().create_timer(1.2).timeout.connect(func():
			if is_instance_valid(_save_button):
				_register_i18n_text(_save_button, "保存游戏"))
	else:
		_log("保存失败：无法写入 %s。", [_save_slot])
		_save_slot = ""


## 读存档文件头信息（不恢复对局）。损坏返回空字典。
func _read_save_meta(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary) or not data.has("game"):
		return {}
	return {
		"path": path,
		"saved_at": int(data.get("saved_at", FileAccess.get_modified_time(path))),
		"turn": int(data.get("turn", 0)),
		"my_race": str(data.get("my_race", "")),
		"enemy": str(data.get("enemy_race_override", "")),
		"mode": str(data.get("game_mode", "ai")),
	}


## 全部可读存档（含自动存档），最新的在前。
func _list_saves() -> Array:
	var out: Array = []
	var paths: Array = []
	if DirAccess.dir_exists_absolute(SAVE_DIR):
		for f in DirAccess.get_files_at(SAVE_DIR):
			if f.ends_with(".json"):
				paths.append("%s/%s" % [SAVE_DIR, f])
	paths.append(SAVE_PATH)
	for pth in paths:
		var m := _read_save_meta(pth)
		if not m.is_empty():
			m["auto"] = pth == SAVE_PATH
			out.append(m)
	out.sort_custom(func(a, b): return int(a["saved_at"]) > int(b["saved_at"]))
	return out


func _save_title(m: Dictionary) -> String:
	var enemy: String = str(m["enemy"])
	if enemy == "":
		for rid in RaceData.all():
			if rid != str(m["my_race"]):
				enemy = rid
				break
	var mode: String = I18n.t({"ai": "人机", "hotseat": "热座"}.get(str(m["mode"]), "对战") as String)
	var when := Time.get_datetime_string_from_unix_time(int(m["saved_at"]) + int(Time.get_time_zone_from_system()["bias"]) * 60, true)
	var head: String = I18n.t("自动存档 · ") if m["auto"] else ""
	return I18n.t("%s%s vs %s · %s · 第 %d 回合\n%s") % [head, _race_name(str(m["my_race"])), _race_name(enemy), mode, int(m["turn"]), when.substr(0, 16)]


## 标题「载入游戏」：打开存档列表。没有任何存档时给出提示而不是静默无反应。
func _open_load_panel() -> void:
	for c in _load_list.get_children():
		c.queue_free()
	var saves := _list_saves()
	if saves.is_empty():
		_load_list.add_child(UiKit.label("还没有存档。战斗中点「保存游戏」可以存下当前对局。", 14, TITLE_TEXT_DIM))
	for m in saves:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var lbl := UiKit.label(_save_title(m), 14, TITLE_TEXT, false)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var load_btn := _make_ghost_button(I18n.t("载入"))
		load_btn.pressed.connect(_load_from_panel.bind(str(m["path"])))
		row.add_child(load_btn)
		var del_btn := _make_ghost_button(I18n.t("删除"))
		del_btn.pressed.connect(_delete_save.bind(str(m["path"])))
		row.add_child(del_btn)
		_load_list.add_child(row)
	_load_panel.visible = true


func _load_from_panel(path: String) -> void:
	_load_panel.visible = false
	_load_game(path)


func _delete_save(path: String) -> void:
	_confirm_pending_path = path
	_register_i18n_text(_confirm_msg, "确定要删除这个存档吗？删除后无法恢复。")
	_confirm_panel.visible = true


## 确认删除：真正删文件，回到存档列表。
func _confirm_delete() -> void:
	_confirm_panel.visible = false
	if FileAccess.file_exists(_confirm_pending_path):
		DirAccess.remove_absolute(_confirm_pending_path)
	_confirm_pending_path = ""
	_open_load_panel()


func _load_game(path: String = SAVE_PATH) -> void:
	if not FileAccess.file_exists(path):
		_log("没有存档。")
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary) or not data.has("game"):
		_log("存档损坏。")
		return
	var g: Game = Game.from_snapshot(data["game"])
	if g == null:
		_log("存档无法恢复。")
		return
	_my_race = str(data.get("my_race", _my_race))
	_game_mode = str(data.get("game_mode", _game_mode))
	# 存档里可能记着 online / tutorial：载入后没有联机会话、也不在教程流程里，一律按普通单机对局恢复
	if _game_mode == "online" or _game_mode == "tutorial":
		_game_mode = "ai"
	_enemy_race_override = str(data.get("enemy_race_override", ""))
	_seed = int(data.get("seed", _seed))
	_quick_mode = bool(data.get("quick_mode", false))
	_ai_enabled = _game_mode != "hotseat"
	_tut_end()   # 教程中载入：结束教程状态并恢复标准棋盘半径（否则点选判定全部越界）
	_save_slot = path if path.begins_with(SAVE_DIR) else ""   # 自动存档不绑定：之后手动保存会新建一档
	_game = g
	_phase = PHASE_BATTLE
	# 载入 = 换一局：上一局的撤销栈 / 输入状态 / 统计 / 日志都不能带过来，
	# 否则载入后按撤销会用旧对局的快照覆盖当前对局，结算也因 _result_shown 残留而不再弹出。
	_undo_stack.clear()
	_reset_input_state()
	_log_history.clear()
	_reset_match_stats()
	_title.layer.visible = false
	_title.reset_menu()              # 载入对局后同样收起标题菜单
	if _menu_panel != null:
		_menu_panel.visible = false
	_hud_root.visible = true
	_clear_pieces()
	_rebuild_pieces()
	_refresh_battle_ui()
	_fx.play_music("battle")
	_log("已载入存档（种子 %06d）。", [_seed])


## 是否为触屏设备。DisplayServer.is_touchscreen_available() 在 Web 端依赖 'ontouchstart'，
## 有些手机浏览器/模拟器只报 maxTouchPoints，这里再补一道，确保「菜单」按钮在手机浏览器上出现。
func _has_touchscreen() -> bool:
	if DisplayServer.is_touchscreen_available():
		return true
	if OS.has_feature("web"):
		var nav = JavaScriptBridge.get_interface("navigator")
		if nav != null:
			return int(nav.maxTouchPoints) > 0
	return false


## 是否在微信内置浏览器里（UA 含 MicroMessenger）。
func _is_wechat_env() -> bool:
	if not OS.has_feature("web"):
		return false
	var ua = JavaScriptBridge.eval("navigator.userAgent || ''")
	return str(ua).find("MicroMessenger") >= 0


## ── Web 移动端原生输入：Godot 4.x 的 LineEdit 在移动浏览器上激活软键盘不稳定，
## 用原生 HTML <input> 覆盖层替代（能稳定弹出系统软键盘）。仅 Web 导出启用。 ──

func _setup_native_input() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("""
	window.__mm_input = {
		el: null, blurred: false,
		ensure: function() {
			if (!this.el) {
				var el = document.createElement('input');
				el.type = 'text';
				el.setAttribute('autocapitalize', 'off');
				el.setAttribute('autocorrect', 'off');
				el.setAttribute('autocomplete', 'off');
				el.style.position = 'fixed';
				el.style.left = '-9999px';
				el.style.zIndex = '2147483647';
				el.style.fontSize = '20px';
				el.style.padding = '10px';
				el.style.border = '2px solid #66aaff';
				el.style.borderRadius = '8px';
				el.style.background = '#ffffff';
				el.style.color = '#000000';
				el.style.display = 'none';
				var self = this;
				el.addEventListener('blur', function() { self.blurred = true; });
				el.addEventListener('input', function() { self.blurred = false; });
				document.body.appendChild(el);
				this.el = el;
			}
			return this.el;
		},
		show: function(x, y, w, h, text, maxlen) {
			var el = this.ensure();
			el.value = text;
			if (maxlen > 0) { el.maxLength = maxlen; } else { el.removeAttribute('maxlength'); }
			el.style.left = x + 'px';
			el.style.top = y + 'px';
			el.style.width = w + 'px';
			el.style.height = h + 'px';
			el.style.display = 'block';
			this.blurred = false;
			el.focus();
			el.select();
		},
		hide: function() {
			if (this.el) { this.el.style.display = 'none'; if (document.activeElement === this.el) this.el.blur(); }
			this.blurred = false;
		},
		value: function() { return this.el ? this.el.value : ''; }
	};
	""")


## 把 Godot LineEdit 接到原生 input：Web 移动端点击时弹原生软键盘。
func _bind_native_input(le: LineEdit) -> void:
	if not OS.has_feature("web"):
		return
	le.gui_input.connect(_on_native_input_click.bind(le))


func _on_native_input_click(le: LineEdit, event: InputEvent) -> void:
	if not OS.has_feature("web"):
		return
	var is_click := false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		is_click = mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT
	elif event is InputEventScreenTouch:
		is_click = (event as InputEventScreenTouch).pressed
	if not is_click:
		return
	le.accept_event()   # 阻止 Godot LineEdit 自己聚焦（它的软键盘不稳定）
	_show_native_input(le)


## 显示原生 input 覆盖层，定位到 LineEdit 的屏幕位置。
func _show_native_input(le: LineEdit) -> void:
	_native_input_target = le
	_native_input_active = true
	var rect: Rect2 = le.get_global_rect()
	var s := _web_canvas_scale()
	var x := rect.position.x * s
	var y := rect.position.y * s
	var w := rect.size.x * s
	var h := rect.size.y * s
	var code := "window.__mm_input.show(%f, %f, %f, %f, %s, %d);" % [x, y, w, h, JSON.stringify(le.text), le.max_length]
	JavaScriptBridge.eval(code)


## canvas 的 CSS 宽 / 内部宽 = 视口逻辑坐标 → CSS 像素的缩放系数。
func _web_canvas_scale() -> float:
	if not OS.has_feature("web"):
		return 1.0
	var v = JavaScriptBridge.eval("(function(){var c=document.querySelector('canvas'); if(!c) return 1.0; return c.getBoundingClientRect().width / c.width;})();")
	if v == null:
		return 1.0
	var f := float(v)
	return f if f > 0.0 else 1.0


## 每帧把原生 input 的值同步回 Godot LineEdit；blur 后收起。
func _poll_native_input() -> void:
	if _native_input_target == null:
		_native_input_active = false
		return
	var val = JavaScriptBridge.eval("window.__mm_input.value();")
	if val != null:
		_native_input_target.text = str(val)
	var blurred = JavaScriptBridge.eval("window.__mm_input.blurred ? 1 : 0;")
	if int(blurred) == 1:
		_native_input_active = false
		_native_input_target = null
		JavaScriptBridge.eval("window.__mm_input.hide();")


## 当前阵营的强调色（龙族冷青 / 精灵暖金）。整套 HUD 的强调色只从这里取。
func _accent() -> Color:
	return RaceData.theme(_my_race)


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
## 左上角状态标题可用宽度：卡片 360 − 左右内边距 14×2 − 余量 2 = 330。
## 英文文案比中文长，宁可收字号也不让整列变宽（日志卡与状态卡等宽，一宽全宽）。
const HUD_TITLE_MAX_W := 330.0
const HUD_TITLE_SIZE := 20


## 设置左上角状态标题：中文固定 20px；英文按实测像素宽逐级收字号（最小 12px）。
func _set_hud_title(text: String) -> void:
	_hud_label.text = text
	var size := HUD_TITLE_SIZE
	if I18n.is_en() and _ui_font != null:
		while size > 12 and _ui_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > HUD_TITLE_MAX_W:
			size -= 1
	_hud_label.add_theme_font_size_override("font_size", size)


# ---------------------------------------------------------------- i18n 文案登记
## 界面上所有「会变的文字」都走这三条路：
##   · 工厂函数（_make_*_button / UiKit.label）→ _register_i18n_text：源文在 EN 表就记 meta 并翻译
##   · 带格式参数的动态文案（回合标题 / 提示栏目 / 结算统计）→ _tr(node, key, args)
##   · 语言切换：_apply_language() 先按 meta 把整棵控件树重刷一遍，再重算状态相关文案
## 新增界面文案时必须把它登记进 I18n.EN，否则切到英文会原样显示中文（test_i18n 会报出来）。

var _hint_computed := false   ## 提示栏当前是不是「临时计算文案」（技能输入提示等），切语言时先重建


## 登记一条静态文案：source 是中文源文；EN 表里没有的（数字、"×3"、已经翻过的英文）原样使用。
func _register_i18n_text(node, source: String) -> void:
	node.set("text", I18n.t(source))
	if I18n.has_en(source):
		node.set_meta("i18n_key", source)


## 登记一条带格式参数的文案（参数随对局状态变；切语言时按同一组参数重算）。
func _tr(node, key: String, args: Array = []) -> void:
	node.set_meta("i18n_key", key)
	if args.is_empty():
		node.set("text", I18n.t(key))
	else:
		node.set_meta("i18n_args", args)
		node.set("text", I18n.t(key) % args)


## 把一棵子树里登记过的控件按当前语言重刷（语言切换入口）。
func _apply_language_tree(n: Node = null) -> void:
	if n == null:
		n = self
	if n.has_meta("i18n_tip"):
		n.set("tooltip_text", I18n.t(str(n.get_meta("i18n_tip"))))
	if n.has_meta("i18n_key"):
		var k := str(n.get_meta("i18n_key"))
		var args = n.get_meta("i18n_args", [])
		if args is Array and not args.is_empty():
			n.set("text", I18n.t(k) % args)
		else:
			n.set("text", I18n.t(k))
	for c in n.get_children():
		_apply_language_tree(c)


## 设置底部提示栏（源文 + 参数）：切语言时按新语言重算同一条提示。
func _set_hint(key: String, args: Array = []) -> void:
	_hint_computed = false
	if _hint_label == null:
		return
	_hint_label.set_meta("i18n_key", key)
	if args.is_empty():
		_hint_label.remove_meta("i18n_args")
		_hint_label.text = I18n.t(key)
	else:
		_hint_label.set_meta("i18n_args", args)
		_hint_label.text = I18n.t(key) % args


## 设置底部提示栏（已经在别处算好的句子，如技能输入提示）：切语言时由 _select() 重建，不登记。
func _set_hint_raw(text: String) -> void:
	_hint_computed = true
	if _hint_label == null:
		return
	_hint_label.remove_meta("i18n_key")
	_hint_label.remove_meta("i18n_args")
	_hint_label.text = text


## 语言切换总入口：重刷整棵树 + 重算状态相关文案（HUD / 名签 / 技能栏 / 卡牌 / 日志 / 联机横幅）。
func _apply_language() -> void:
	_apply_language_tree(self)
	if _lang_btn != null:
		_lang_btn.text = _lang_label()
	_apply_log_text()             # 日志双语存档：整段按新语言重渲染
	_set_status_tip("", -1, Vector2.ZERO)
	_hide_skill_tip()
	if _tut_rule_panel != null and _tut_rule_panel.visible:
		pass                      # 教程说明面板是当前动作的说明：下一次触发时按新语言重建
	if _phase == PHASE_DEPLOY:
		_refresh_deploy_ui()
	elif _phase == PHASE_BATTLE and _game != null:
		if _pending_skill != "" or _pending_distribute or _pending_input != "":
			_cancel_pending()     # 技能输入中途切语言：取消待输入，回到选中态（提示与高亮重建）
		elif _selected >= 0:
			_select(_selected)
		else:
			_clear_skill_buttons()
			_refresh_hud()
			_refresh_sel_card()
	_refresh_unit_card()
	_net_update_banner()
	if _net_status != null and _net_status_key != "":
		_net_set_status(_net_status_key, _net_status_args)
	if _result_layer != null and _result_layer.visible:
		_show_result()           # 结算画面整块按新语言重算


func _make_accent_button(text: String) -> Button:
	var b := Button.new()
	_register_i18n_text(b, text)
	_style_accent_button(b)
	return b


func _style_accent_button(b: Button) -> void:
	var a := _accent()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(140, 44)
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


## 小图标按钮（日志展开 ▼ / 折叠 ▲）：紧凑方形，悬停阵营色高亮。
func _make_icon_button(text: String) -> Button:
	var b := Button.new()
	_register_i18n_text(b, text)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(44, 30)    # 宽度拉到 44：日志 ▼▲ 是常点的按钮，高度再大会把日志卡撑高、重新压住棋盘
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(0.78, 0.83, 0.89))
	b.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.06)
	sb.border_color = Color(0.45, 0.53, 0.62, 0.4)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	b.add_theme_stylebox_override("normal", sb)
	var hover: StyleBoxFlat = sb.duplicate()
	hover.bg_color = Color(_accent(), 0.30)
	hover.border_color = Color(_accent(), 0.8)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


## 次级「幽灵」按钮（重开 / 返回标题 / 玩法说明 / 取消）：透明底 + 细描边 + 小字。
func _make_ghost_button(text: String) -> Button:
	var b := Button.new()
	_register_i18n_text(b, text)
	_style_ghost_button(b)
	_ghost_buttons.append(b)
	return b


func _style_ghost_button(b: Button) -> void:
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(100, 44)
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_font_override("font", UiKit.bold_font())
	b.add_theme_color_override("font_color", Color(0.88, 0.91, 0.95))
	b.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	b.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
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


## 数量选择按钮（选数量 / 骰数 / ○数）：不透明深底 + 阵营色描边 + 高亮大字。
## ghost 按钮是透明底 + 暗字，浮在棋盘上时数字几乎看不清——数量选择是关键决策，必须用这个。
## primary=false 用于「取消」这类次要按钮（灰描边、稍暗字）。
func _make_amount_button(text: String, primary: bool = true) -> Button:
	var b := Button.new()
	_register_i18n_text(b, text)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(64, 44)
	b.add_theme_font_size_override("font_size", 16)
	if primary:
		b.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
		b.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
		b.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	else:
		b.add_theme_color_override("font_color", Color(0.72, 0.77, 0.84))
		b.add_theme_color_override("font_hover_color", Color(0.92, 0.95, 0.98))
		b.add_theme_color_override("font_pressed_color", Color(0.92, 0.95, 0.98))
	var a := _accent()
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(7)
		sb.content_margin_left = 13.0
		sb.content_margin_right = 13.0
		sb.content_margin_top = 7.0
		sb.content_margin_bottom = 7.0
		match state:
			"normal":
				sb.bg_color = Color(0.17, 0.21, 0.28)   # 不透明深底（比棋盘亮一档，轮廓分明）
				sb.border_color = Color(a, 0.9) if primary else Color(0.46, 0.53, 0.62)
				sb.set_border_width_all(2)
				sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
				sb.shadow_size = 6
			"hover":
				sb.bg_color = Color(a, 0.34) if primary else Color(0.24, 0.29, 0.37)
				sb.border_color = Color(a, 1.0) if primary else Color(0.58, 0.65, 0.75)
				sb.set_border_width_all(2)
				sb.shadow_color = Color(a, 0.45) if primary else Color(0.0, 0.0, 0.0, 0.45)
				sb.shadow_size = 8
			"pressed":
				sb.bg_color = Color(a, 0.55) if primary else Color(0.30, 0.35, 0.43)
				sb.border_color = Color(a, 1.0) if primary else Color(0.58, 0.65, 0.75)
				sb.set_border_width_all(2)
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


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
	# ghost 按钮只更新 hover 描边色：整只重设会冲掉自定义部署按钮的亮字描边和联机大厅按钮的尺寸
	for b in _ghost_buttons:
		if is_instance_valid(b):
			var hov = b.get_theme_stylebox("hover")
			if hov is StyleBoxFlat:
				hov.border_color = Color(a, 0.85)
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


## 底部状态栏（名签）：名字 / 血条（绿→黄→红）/ 数字 / 充能○ + 状态图标。
## 显示优先级：选中 > 点击查看（敌方只读）> 鼠标悬停（悬停任意单位实时回显，和右侧卡牌同步）。
func _refresh_sel_card() -> void:
	if _sel_card == null:
		return
	var display_id := _selected if _selected >= 0 else (_inspected_id if _inspected_id >= 0 else _hover_inst)
	if display_id < 0 or _game == null or not _game.state.units.has(display_id):
		_sel_card.visible = false
		return
	var u = _game.state.units[display_id]
	var p: Dictionary = ViewModel.piece_of(u)
	_sel_name.text = str(p["name"])
	var max_hp: float = maxf(1.0, float(p["max_hp"]))
	_sel_hp_bar.max_value = max_hp
	_sel_hp_bar.value = float(p["hp"])
	_sel_hp_text.text = str(p["hp_text"])
	# 移速（有效移速，含光环/中毒等；与卡面不同时标注卡面值）。飞行单位用翅膀符号、地面用靴子符号（取自卡牌）。
	var mt: String = str(UnitData.get_unit(u.unit_id).get("move_type", "ground"))
	_sel_move_icon.texture = _move_flying_tex if mt == "flying" else _move_ground_tex
	var eff: int = Stats.effective_move(u, _game.state)
	var base: int = u.base_move()
	_sel_move.text = "%d" % eff if eff == base else "%d（%d）" % [eff, base]
	var ratio: float = float(p["hp"]) / max_hp
	_sel_hp_fill_sb.bg_color = _hp_color(ratio)
	# 充能菱形点 + 状态图标（与头顶信息牌同一张图集 / 同一份排序规则）
	var charges: int = int(p["charges"])
	for i in _sel_pips.size():
		_sel_pips[i].texture = _pip_on_tex if i < charges else _pip_off_tex
	var valid: Array = _valid_status_keys(_with_haste(u, p.get("statuses", [])))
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


## 加速领域（光环，不是状态）：空间传送门 2 格内的己方生命单位 → 追加「加速」符号。
## 纯表现层检测，不改规则——移速 +1 仍由 Stats.effective_move 实时计算。
func _with_haste(u, status_keys: Array) -> Array:
	var out: Array = status_keys.duplicate()
	if u == null or out.has("haste") or not u.is_living() or _game == null:
		return out
	var st: BattleState = _game.state
	var ids: Array = st.units.keys()
	ids.sort()
	for id in ids:
		var o: UnitInstance = st.units[id]
		if o.owner == u.owner and o.has_trait(UnitData.TRAIT_HASTE_AURA) \
				and HexGrid.distance(u.position, o.position) <= 2:
			out.append("haste")
			break
	return out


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

## 单位 -> 完整卡面图（原 Slide 卡面，中文规则全文压在图上）。
## 中文模式原图照贴；英文模式由 CardView（src/render/card_view.gd）盖英文——
## 文案表在 src/render/card_text.gd，名称区/规则区底色与尺寸约束在 CardView 常量里。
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


## 侧边栏卡牌显示谁？悬停优先（桌面鼠标即时反馈）；触屏没有悬停，点击选中/只读查看
## （战斗期）或手上拿起/待落位（布阵期）的单位也常驻显示——点空白时清空随之隐藏。
func _display_unit_id() -> String:
	if _hover_unit != "":
		return _hover_unit
	if _phase == PHASE_BATTLE and _game != null:
		var inst := _selected if _selected >= 0 else _inspected_id
		if inst >= 0 and _game.state.units.has(inst):
			return str(_game.state.units[inst].unit_id)
	elif _phase == PHASE_DEPLOY and _deploy_selected != "":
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
	var race_id: String = str(data.get("race", ""))
	var a: Color = RaceData.theme(race_id)
	_card_panel.add_theme_stylebox_override("panel", _sb_card(a, 0.94, 0.5, 10.0))
	_card_view.show_card(uid, load(UNIT_CARDS[uid]), I18n.lang)
	_card_race.text = RaceData.name(race_id)
	_card_race.add_theme_color_override("font_color", a)
	_card_boss.visible = bool(data.get("is_boss", false))
	# 底部一行：卡面静态三维（实时生命 / 充能 / 移速已移到点击单位的底部名签）
	_card_live.text = I18n.t("生命 %d · 移动 %d · 攻击 %d") % [int(data.get("hp", 0)), int(data.get("move", 0)), int(data.get("attack", 0))]
	_card_panel.visible = true


## 设置悬停单位（"" 清空）：刷新卡牌 + 底部状态栏 + 鼠标变手型（悬停可交互提示）。
func _set_hover_unit(uid: String, inst: int = -1) -> void:
	if _hover_unit == uid and _hover_inst == inst:
		return
	_hover_unit = uid
	_hover_inst = inst
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if uid != "" else Input.CURSOR_ARROW)
	_refresh_unit_card()
	_refresh_sel_card()   # 底部状态栏：没选中/没查看时跟着鼠标悬停的单位实时显示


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
	_tr(_tip_title, str(info[0]))
	_tr(_tip_desc, str(info[1]))
	# 还原状态浮窗的默认排版（技能浮窗改了亮色 / 小字号，这里复位）
	_tip_desc.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	_tip_desc.add_theme_font_size_override("font_size", 13)
	_tip_turns.add_theme_color_override("font_color", TITLE_TEXT_FAINT)
	_tip_turns.add_theme_font_size_override("font_size", 13)
	var turns_text := ""
	if _game != null and unit_db_id >= 0 and _game.state.units.has(unit_db_id):
		var dur: int = int(_game.state.units[unit_db_id].statuses.get(key, 0))
		if dur < 0:
			turns_text = I18n.t("持续：直到被消除")
		elif dur > 0:
			turns_text = I18n.t("剩余 %d 回合") % dur
	_tip_turns.remove_meta("i18n_key")
	_tip_turns.remove_meta("i18n_args")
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
	if _pinned_status_key != "":
		return   # 点击固定显示中：悬停不覆盖、也不收起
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


## 点击状态图标（底部名签 2D + 头顶 3D）：命中则固定显示说明并返回 true（触屏无 hover，点击补上）。
func _pick_status_icon(screen_pos: Vector2) -> bool:
	# 1) 底部名签里的 2D 状态图标
	for ic in _sel_status_icons:
		if not ic.visible:
			continue
		var k2 := str(ic.get_meta("status_key", ""))
		if k2 != "" and ic.get_global_rect().has_point(screen_pos):
			_toggle_pinned_status(k2, _selected, screen_pos)
			return true
	# 2) 棋盘上的 3D 状态图标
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
				if sp.distance_to(screen_pos) <= 16.0:
					_toggle_pinned_status(k3, uid, screen_pos)
					return true
	return false


## 切换点击固定的状态说明：再点一次取消，点别的换成新的。
func _toggle_pinned_status(key: String, unit_db_id: int, at: Vector2) -> void:
	if _pinned_status_key == key:
		_pinned_status_key = ""
		_pinned_unit_db_id = -1
		_set_status_tip("", -1, at)
	else:
		_pinned_status_key = key
		_pinned_unit_db_id = unit_db_id
		_set_status_tip(key, unit_db_id, at)


## 鼠标位置 → 悬停中的单位（布阵期认已落位单位 + 主将预览位；战斗期认场上任意单位）。
## 悬停时：右侧卡牌跟着显示（`_hover_unit`），底部状态栏也实时回显这个单位（`_hover_inst`）。
func _update_hover(screen_pos: Vector2) -> void:
	var cell := _cell_at(screen_pos)
	var uid := ""
	var inst := -1
	if cell.x != -999 or cell.y != -999:
		if _phase == PHASE_DEPLOY:
			uid = _unit_at_slot(cell)
			if uid == "" and cell == Deployment.boss_position(2, _deploy_seat):
				uid = _boss_id_for_race(_current_deploy_race())
		elif _phase == PHASE_BATTLE and _game != null:
			var id := _piece_at(cell)
			if id >= 0:
				uid = str(_game.state.units[id].unit_id)
				inst = id
	_set_hover_unit(uid, inst)
	_update_odds(cell, screen_pos)


# ---------------------------------------------------------------- 标题 / 规则
#
## 共用的小工具委托给 UiKit（调用点很多，保留原名）。
func _make_label(text: String, size: int, color: Color, shadow: bool = true) -> Label:
	return UiKit.label(text, size, color, shadow)


func _vspace(h: float) -> Control:
	return UiKit.vspace(h)


func _make_divider(text: String) -> HBoxContainer:
	return UiKit.divider(text)


## 联机大厅输入框统一样式：比面板底色略亮的底 + 亮边框 + 大字号 + 阵营色聚焦边框，让输入区一眼可辨。
func _style_line_edit(le: LineEdit) -> void:
	le.add_theme_font_size_override("font_size", 17)
	le.add_theme_color_override("font_color", Color(0.96, 0.98, 0.99))
	le.add_theme_color_override("font_placeholder_color", Color(0.52, 0.60, 0.70))
	le.add_theme_color_override("caret_color", _accent())
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.13, 0.18)
	sb.border_color = Color(0.42, 0.50, 0.60, 0.65)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	le.add_theme_stylebox_override("normal", sb)
	var focus: StyleBoxFlat = sb.duplicate()
	focus.border_color = Color(_accent(), 0.95)
	focus.set_border_width_all(2)
	le.add_theme_stylebox_override("focus", focus)


# ---------------------------------------------------------------- 联机（R6）

## 显示联机大厅：创建房间 / 输入房间码加入。
func _net_show_lobby() -> void:
	_phase = PHASE_TITLE
	_hud_root.visible = false
	_net_state = "room"
	_net_ready = false
	_net_deploys = [null, null]
	_net_room_code = ""
	_net_my_seat = 0
	_net_matching = false
	_net_room_name = ""
	_net_my_name = ""
	if _net_panel == null:
		_build_net_panel()
	_net_set_status("")
	_net_code_input.text = ""
	if _net_match_btn != null:
		_register_i18n_text(_net_match_btn, "快速匹配")
	_net_panel.visible = true
	if _net_banner != null:
		_net_banner.visible = false
	_net_refresh_rooms()   # 进大厅自动刷新公开房间列表


## 构建联机大厅面板（独立浮层，浮在标题背景之上）。
func _build_net_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)

	_net_panel = PanelContainer.new()
	_net_panel.set_anchors_preset(Control.PRESET_CENTER)
	_net_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_net_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_net_panel.custom_minimum_size = Vector2(520, 0)
	_net_panel.add_theme_stylebox_override("panel", _sb_card(_accent(), 0.97, 0.66, 28.0))
	layer.add_child(_net_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	_net_panel.add_child(v)

	# ── 标题区：大标题 + 副标，居中
	var title := _make_label(I18n.t("联 机 对 战"), 32, TITLE_TEXT, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)

	# ── 昵称输入（placeholder 已说明用途，不再另加「昵称」标题）
	_net_name_input = LineEdit.new()
	_net_name_input.custom_minimum_size = Vector2(0, 52)
	_net_name_input.placeholder_text = I18n.t("输入昵称（限英文字母）") if OS.has_feature("web") else I18n.t("输入昵称（会作为房间名）")
	_net_name_input.max_length = 20
	_style_line_edit(_net_name_input)
	_bind_native_input(_net_name_input)
	v.add_child(_net_name_input)

	# ── 主操作区：创建房间（accent 实心）+ 快速匹配（亮字 ghost）严格等宽等高并排
	var main_row := HBoxContainer.new()
	main_row.add_theme_constant_override("separation", 12)
	v.add_child(main_row)
	var create_btn := _make_accent_button(I18n.t("创建房间"))
	create_btn.custom_minimum_size = Vector2(0, 56)
	create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_btn.add_theme_font_size_override("font_size", 18)
	create_btn.pressed.connect(_net_create_room)
	main_row.add_child(create_btn)
	_net_match_btn = _make_ghost_button(I18n.t("快速匹配"))
	_net_match_btn.custom_minimum_size = Vector2(0, 56)
	_net_match_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_match_btn.add_theme_font_size_override("font_size", 18)
	_net_match_btn.add_theme_color_override("font_color", Color(0.95, 0.97, 0.99))
	_net_match_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	_net_match_btn.pressed.connect(_net_match)
	main_row.add_child(_net_match_btn)

	# ── 加入房间区
	v.add_child(_make_divider("或输入房间码加入"))
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 10)
	v.add_child(join_row)
	_net_code_input = LineEdit.new()
	_net_code_input.custom_minimum_size = Vector2(0, 52)
	_net_code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_code_input.placeholder_text = I18n.t("6 位数字房间码")
	_net_code_input.max_length = 6
	_style_line_edit(_net_code_input)
	_bind_native_input(_net_code_input)
	join_row.add_child(_net_code_input)
	var join_btn := _make_ghost_button(I18n.t("加入"))
	join_btn.custom_minimum_size = Vector2(120, 52)
	join_btn.add_theme_font_size_override("font_size", 17)
	join_btn.pressed.connect(_net_join_room)
	join_row.add_child(join_btn)

	# ── 公开房间区（下半区：与上面的房间码加入用明显的阵营色分隔条 + 大标题区分）
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 2)
	sep.color = Color(_accent(), 0.55)
	v.add_child(sep)
	var list_head := HBoxContainer.new()
	list_head.add_theme_constant_override("separation", 8)
	v.add_child(list_head)
	var list_title := _make_label("公开房间", 22, _accent(), true)
	list_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_head.add_child(list_title)
	var refresh_btn := _make_ghost_button("刷新")
	refresh_btn.icon = load("res://assets/ui/icon_refresh.png")   # ↺ 字形度量异常（全角+偏高），改用受控的环形箭头图标
	refresh_btn.expand_icon = false
	refresh_btn.custom_minimum_size = Vector2(120, 52)
	refresh_btn.add_theme_font_size_override("font_size", 17)
	refresh_btn.pressed.connect(_net_refresh_rooms)
	list_head.add_child(refresh_btn)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 130)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	_net_room_list = VBoxContainer.new()
	_net_room_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_room_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_net_room_list)

	# ── 状态提示（连接 / 错误反馈，放底部）
	_net_status = _make_label("", 14, TITLE_TEXT_DIM, false)
	_net_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_net_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_net_status)

	# ── 底部返回
	var back_btn := _make_ghost_button("返回标题")
	back_btn.custom_minimum_size = Vector2(0, 48)
	back_btn.add_theme_font_size_override("font_size", 16)
	back_btn.pressed.connect(_net_leave)
	v.add_child(back_btn)


## 大厅状态提示：登记源文 + 参数，语言切换时按新语言重算同一句。
func _net_set_status(key: String, args: Array = []) -> void:
	_net_status_key = key
	_net_status_args = args
	if _net_status == null:
		return
	if key == "":
		_net_status.text = ""
		return
	_net_status.text = I18n.t(key) if args.is_empty() else (I18n.t(key) % args)


## 取大厅输入的昵称（空则返回兜底名）。记住本次非空昵称，重连时复用（输入框可能已销毁/清空）。
func _net_nickname() -> String:
	if _net_name_input != null:
		var t := _net_name_input.text.strip_edges()
		if t != "":
			_net_my_name = t
	if _net_my_name == "":
		_net_my_name = I18n.t("玩家") + str(_net_my_seat + 1)
	return _net_my_name


## 创建房间：连服务器 → send_create(昵称作房间名)。
func _net_create_room() -> void:
	if _net_name_input != null and _net_name_input.text.strip_edges() == "":
		_net_set_status("请先输入昵称（会作为房间名）。")
		return
	_net_set_status("正在连接服务器…")
	if _net != null:
		_net.close()   # 关闭大厅 list 用的旧连接，避免泄漏
	_net = _make_net_client()
	_net.created_received.connect(_on_net_created)
	_net.connect_to(_net_server_url(), "")
	_net.send_create(_net_nickname())


## 加入房间：连服务器 → send_join(输入码)。code 参数供「房间列表点选」复用。
func _net_join_room(code: String = "") -> void:
	if code == "":
		code = _net_code_input.text.strip_edges()
	if code.length() != 6 or not code.is_valid_int():
		_net_set_status("请输入 6 位数字房间码。")
		return
	_net_room_code = code
	_net_set_status("正在连接服务器…")
	if _net != null:
		_net.close()   # 关闭大厅 list 用的旧连接，避免泄漏
	_net = _make_net_client()
	_net.connect_to(_net_server_url(), code)
	_net.send_join(_net_nickname())


## 确保大厅连接可用：_net 为空或已断开（CLOSED/CLOSING/未初始化）时重建，
## 避免「刷新房间 / 快速匹配」复用一条已断开的死连接、状态卡在「正在…」。
func _net_ensure_lobby_connected() -> NetClient:
	if _net != null:
		var st := _net.debug_state()
		if st == WebSocketPeer.STATE_CONNECTING or st == WebSocketPeer.STATE_OPEN:
			return _net
		_net.close()
	_net = _make_net_client()
	_net.connect_to(_net_server_url(), "")
	return _net


## 刷新公开房间列表：连服务器（若未连）→ send_list。
func _net_refresh_rooms() -> void:
	_net = _net_ensure_lobby_connected()
	_net_set_status("正在刷新房间列表…")
	_net.send_list()


## 收到 rooms 回包：重建房间列表。
func _on_net_rooms(rooms: Array) -> void:
	_net_rooms = rooms
	for c in _net_room_list.get_children():
		c.queue_free()
	if rooms.is_empty():
		_net_room_list.add_child(_make_label("暂无公开房间，点「创建房间」开一局。", 13, TITLE_TEXT_DIM, false))
		_net_set_status("暂无公开房间。")
	else:
		_net_set_status("共 %d 个公开房间，点「加入」进入。", [rooms.size()])
		for room in rooms:
			_net_add_room_row(room)


## 房间列表一行：房间名（创建者昵称）+ 等待时长 + 加入按钮。
func _net_add_room_row(room: Dictionary) -> void:
	var code := str(room.get("code", ""))
	var name := str(room.get("name", code))
	var wait := int(room.get("waiting_for", 0))
	var wait_txt := I18n.t("刚刚")
	if wait >= 60:
		wait_txt = I18n.t("%d 分钟") % (wait / 60)
	elif wait > 0:
		wait_txt = I18n.t("%d 秒") % wait

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_net_room_list.add_child(row)

	var name_label := _make_label(I18n.t("%s · 房间 %s") % [name, code], 14, TITLE_TEXT, false)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var wait_label := _make_label(wait_txt, 13, TITLE_TEXT_DIM, false)
	row.add_child(wait_label)

	var join_btn := _make_ghost_button(I18n.t("加入"))
	join_btn.custom_minimum_size = Vector2(64, 36)
	join_btn.pressed.connect(_net_join_room.bind(code))
	row.add_child(join_btn)


## 快速匹配：连服务器 → send_match(昵称)；已匹配中则取消。
func _net_match() -> void:
	if _net_matching:
		_net_match_cancel()
		return
	if _net_name_input != null and _net_name_input.text.strip_edges() == "":
		_net_set_status("请先输入昵称。")
		return
	_net = _net_ensure_lobby_connected()
	_net_set_status("正在匹配…")
	_net.send_match(_net_nickname())


## 取消匹配。
func _net_match_cancel() -> void:
	if _net != null:
		_net.send_match_cancel()
	_net_matching = false
	if _net_match_btn != null:
		_register_i18n_text(_net_match_btn, "快速匹配")
	_net_set_status("已取消匹配。")


func _on_net_matching() -> void:
	_net_matching = true
	if _net_match_btn != null:
		_register_i18n_text(_net_match_btn, "取消匹配")
	_net_set_status("已进入匹配队列，正在寻找对手…")


func _on_net_match_cancelled() -> void:
	_net_matching = false
	if _net_match_btn != null:
		_register_i18n_text(_net_match_btn, "快速匹配")
	_net_set_status("已取消匹配。")


## 匹配成功：记录房间/座位/种子/对手，进入部署（与 join 成功同路径）。
func _on_net_matched(info: Dictionary) -> void:
	_net_matching = false
	if _net_match_btn != null:
		_register_i18n_text(_net_match_btn, "快速匹配")
	_net_room_code = str(info.get("room", ""))
	_net_seed = int(info.get("seed", 0))
	_net_my_seat = int(info.get("seat", 0))
	_net_token = str(info.get("token", ""))
	_net_room_name = str(info.get("opponent", ""))
	_net_peer_present = true    # 匹配成功，双方都在
	_net_apply_deploys(info.get("deploys", [null, null]))
	_net_panel.visible = false
	_net_enter_deploy()
	_net_update_banner()


## 建一个联好信号的 NetClient。
func _make_net_client() -> NetClient:
	var c := NetClient.new()
	c.seat_received.connect(_on_net_seat)
	c.ready_received.connect(_on_net_ready)
	c.action_received.connect(_on_net_action)
	c.peer_left.connect(_on_net_peer_left)
	c.peer_joined.connect(_on_net_peer_joined)
	c.error_received.connect(_on_net_error)
	c.connection_closed.connect(_on_net_closed)
	c.resync_received.connect(_on_net_resync)
	c.rooms_received.connect(_on_net_rooms)
	c.matched_received.connect(_on_net_matched)
	c.matching_received.connect(_on_net_matching)
	c.match_cancelled_received.connect(_on_net_match_cancelled)
	return c


## 收到 created：记录房间码/座位/种子，进入部署，等对方加入。
func _on_net_created(info: Dictionary) -> void:
	_net_room_code = str(info.get("room", ""))
	_net_room_name = str(info.get("name", ""))
	_net_seed = int(info.get("seed", 0))
	_net_my_seat = int(info.get("seat", 0))
	_net_token = str(info.get("token", ""))
	_net_peer_present = false   # 创建者：对方还没加入，等匹配
	_net_panel.visible = false
	_net_enter_deploy()
	_net_update_banner()


## 收到 seat：加入者记录座位/种子，补发已到的部署，进入部署。
func _on_net_seat(info: Dictionary) -> void:
	_net_seed = int(info.get("seed", 0))
	_net_my_seat = int(info.get("seat", 0))
	_net_token = str(info.get("token", _net_token))
	_net_room_name = str(info.get("opponent", ""))
	_net_apply_deploys(info.get("deploys", [null, null]))
	if _net_reconnecting:
		_net_reconnecting = false
		_net_retry_count = 0
		_net_replay_log(info.get("log", []))
		return
	_net_peer_present = true    # 加入者：对方（创建者）在线
	_net_panel.visible = false
	_net_enter_deploy()
	_net_update_banner()


## 服务器判定序号错位（收到 resync）：按服务器日志重建局面，回到与服务器一致的状态。
func _on_net_resync(_seq: int, log: Array) -> void:
	if _net_state != "battle":
		return
	_net_replay_log(log, "局面已与服务器同步。")


## 断线重连：从双方部署重新开局，重放动作日志追回当前局面（不播动画、不写日志）。
func _net_replay_log(log: Array, notice: String = "已重连，对局恢复。") -> void:
	if _net_deploys[0] == null or _net_deploys[1] == null:
		# 还没开局（部署阶段断线）：回到部署阶段继续等
		_net_enter_deploy()
		_net_update_banner()
		return
	var sides: Array = [
		{"race": str(_net_deploys[0]["race"]), "picks": _net_deploys[0]["picks"], "slots": _net_deploys[0]["slots"]},
		{"race": str(_net_deploys[1]["race"]), "picks": _net_deploys[1]["picks"], "slots": _net_deploys[1]["slots"]},
	]
	var r: Dictionary = Game.start(_net_seed, sides, false)
	if not r["ok"]:
		_log("重连开局失败：%s", [r["error"]])
		return
	_game = r["game"]
	_net_state = "battle"
	_phase = PHASE_BATTLE
	# 重放动作日志：只 apply，不播动画、不写战斗日志（重连一次重放几十条，播动画会卡几十秒）
	for entry in log:
		var payload = entry.get("payload", null)
		if payload is Dictionary:
			_game.apply(payload.duplicate())
	_clear_pieces()
	_rebuild_pieces()
	_refresh_battle_ui()
	_fx.play_music("battle")
	_log_history.clear()
	_log(notice)
	_net_update_banner()
	# 重放后若停在待响应状态（魔力激荡/魔力法球），补弹窗口，避免重连后对局卡死
	if _game != null and not _game.state.pending_surge.is_empty():
		_prompt_surge()
	if _game != null and not _game.state.pending_block.is_empty():
		_prompt_block()


## 从 seat 包补发部署（对方可能已 ready）。
func _net_apply_deploys(deploys) -> void:
	if deploys is Array:
		for i in mini(deploys.size(), 2):
			if deploys[i] is Dictionary:
				_net_deploys[i] = deploys[i]


## 收到对方 ready：记录部署，提示「对方已准备好」，齐了就开局。
func _on_net_ready(info: Dictionary) -> void:
	var from := int(info.get("from", -1))
	var sides = info.get("sides", null)
	if from >= 1 and from <= 2 and sides is Dictionary:
		_net_deploys[from - 1] = sides
	_rebuild_peer_deploy_preview()
	_net_update_banner()
	_net_try_begin()


## 联机：对方 ready 后，把对方的部署棋子渲染到棋盘上（预览，朝向/颜色按对方 seat）。
func _rebuild_peer_deploy_preview() -> void:
	for node in _peer_deploy_pieces.values():
		node.queue_free()
	_peer_deploy_pieces.clear()
	var sides = _net_deploys[1 - _net_my_seat]
	if sides == null or not sides is Dictionary:
		return
	var peer_seat := 1 - _net_my_seat
	var race := str(sides.get("race", ""))
	var boss := _boss_id_for_race(race)
	if boss != "":
		var bc: Vector2i = Deployment.boss_position(2, peer_seat)
		_peer_deploy_pieces[boss] = _make_piece(ViewModel.deploy_piece(boss, bc, peer_seat))
	var picks = sides.get("picks", [])
	var slots = sides.get("slots", [])
	for i in mini(picks.size(), slots.size()):
		var uid: String = str(picks[i])
		var cell_arr = slots[i]
		var cell := Vector2i(int(cell_arr[0]), int(cell_arr[1]))
		_peer_deploy_pieces[uid] = _make_piece(ViewModel.deploy_piece(uid, cell, peer_seat))


## 收到动作广播：两端各自 apply（确定性重放）。
func _on_net_action(entry: Dictionary) -> void:
	if _game == null or _net_state != "battle":
		return
	var payload = entry.get("payload", null)
	if payload is Dictionary:
		_apply_action_local(payload.duplicate())


func _on_net_peer_left(_id: int) -> void:
	_net_peer_present = false
	if _net_banner != null:
		_net_banner.visible = true
		_net_banner.text = I18n.t("对方已离开，对局暂停。")


func _on_net_peer_joined(_id: int) -> void:
	_net_peer_present = true
	_net_update_banner()


const NET_RETRY_MAX := 6           # 断线重连最多尝试次数
const NET_RETRY_BASE_DELAY := 1.0  # 首次重试等待秒数，之后指数退避


func _on_net_error(reason: String) -> void:
	if _net_reconnecting:
		_net_schedule_retry("重连失败：%s" % reason)
		return
	if _net_status != null:
		_net_set_status("连接失败：%s", [reason])


func _on_net_closed() -> void:
	if _net_state == "" or _net_state == "room":
		# 大厅 / 未联机：断线只提示，不自动重连
		if _net_status != null:
			_net_set_status("连接已断开。")
		return
	# 部署 / 战斗阶段：自动重连（重放 log 追回局面）
	if _net_reconnecting:
		_net_schedule_retry("连接断开")
		return
	_net_reconnecting = true
	_net_retry_count = 0
	if _net_banner != null:
		_net_banner.visible = true
		_net_banner.text = I18n.t("连接断开，正在重连…")
	_net_retry_connect()


## 排一次带指数退避的重试（1,2,4,8,16,32 秒）；超过上限后停下并提示。
func _net_schedule_retry(reason: String) -> void:
	if not _net_reconnecting or _net_retry_pending:
		return
	if _net_retry_count >= NET_RETRY_MAX:
		_net_reconnecting = false
		if _net_banner != null:
			_net_banner.visible = true
			_net_banner.text = I18n.t("%s。重连失败，请返回标题后重新加入。") % reason
		return
	_net_retry_pending = true
	_net_retry_count += 1
	var delay: float = NET_RETRY_BASE_DELAY * pow(2.0, _net_retry_count - 1)
	if _net_banner != null:
		_net_banner.visible = true
		_net_banner.text = I18n.t("%s，%d 秒后重试（第 %d/%d 次）…") % [reason, int(delay), _net_retry_count, NET_RETRY_MAX]
	var me: WeakRef = weakref(self)
	await get_tree().create_timer(delay).timeout
	if me.get_ref() == null:
		return
	_net_retry_pending = false
	if not _net_reconnecting:
		return   # 等待期间已回标题 / 已放弃重连
	_net_retry_connect()


## 断线重连：用原房间码 + 座位 token 重新 join，收到 seat（带 log）后重放。
func _net_retry_connect() -> void:
	if _net != null:
		_net.close()
	_net = _make_net_client()
	_net.connect_to(_net_server_url(), _net_room_code)
	_net.send_join(_net_nickname(), _net_token)


## 发 ready（附自己的部署）。部署完点「开始战斗」时调用。
func _net_send_ready() -> void:
	var res := _deploy_result(_deploy_assign, Deployment.deploy_slots(2, _net_my_seat))
	var sides := {"race": _my_race, "picks": res["picks"], "slots": res["slots"]}
	_net_ready = true
	_net_deploys[_net_my_seat] = sides
	_net.send_ready(sides)
	_net_update_banner()


## 双方都 ready 了 → Game.start(seed, [deploys[0], deploys[1]])，进入战斗。
func _net_try_begin() -> void:
	if _net_deploys[0] == null or _net_deploys[1] == null:
		return
	if _net_state != "deploy":
		return
	var sides: Array = [
		{"race": str(_net_deploys[0]["race"]), "picks": _net_deploys[0]["picks"], "slots": _net_deploys[0]["slots"]},
		{"race": str(_net_deploys[1]["race"]), "picks": _net_deploys[1]["picks"], "slots": _net_deploys[1]["slots"]},
	]
	var r: Dictionary = Game.start(_net_seed, sides, false)
	if not r["ok"]:
		_log("开局失败：%s", [r["error"]])
		return
	_game = r["game"]
	_net_state = "battle"
	_phase = PHASE_BATTLE
	_deploy_selected = ""
	_clear_pieces()
	_rebuild_pieces()
	_refresh_battle_ui()
	_fx.play_music("battle")
	_log_history.clear()
	_log("战斗开始（种子 %06d）。", [_net_seed])
	_net_update_banner()


## 进入联机部署阶段：部署自己（座位 = _net_my_seat）。
func _net_enter_deploy() -> void:
	_net_state = "deploy"
	_phase = PHASE_DEPLOY
	_game = null
	_undo_stack.clear()
	_orient_camera_for_seat(_net_my_seat)
	_reset_input_state()
	_set_status_tip("", -1, Vector2.ZERO)
	_seed = _net_seed
	_log_history.clear()
	_reset_match_stats()
	_fx.play_music("title")
	_hud_root.visible = true
	_deploy_seat = _net_my_seat
	_deploy_picks = Deployment.default_lineup(_my_race)
	_deploy_slots = Deployment.deploy_slots(2, _net_my_seat)
	_deploy_assign = Deployment.default_placement(_my_race, _net_my_seat)
	_custom_deploy = false
	_deploy_assign_p0 = {}
	_deploy_selected = ""
	_clear_pieces()
	_rebuild_deploy_pieces()
	_auto_pick_next()
	_refresh_deploy_ui()
	_ensure_net_banner()
	_log("联机布阵：已用默认布局摆好。点「开始战斗」提交，等对方准备好后开局。")


## 联机状态横幅（部署/战斗阶段右上角）：房间码 + 准备状态，accent 亮色、字号加大。
func _ensure_net_banner() -> void:
	if _net_banner != null:
		return
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	_net_banner = _make_label("", 14, _accent(), true)
	_net_banner.anchor_left = 0.5
	_net_banner.anchor_right = 0.5
	_net_banner.anchor_top = 0.0
	_net_banner.anchor_bottom = 0.0
	_net_banner.offset_left = -340.0
	_net_banner.offset_right = 340.0
	_net_banner.offset_top = 6.0
	_net_banner.offset_bottom = 32.0
	_net_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_net_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_net_banner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_net_banner.add_theme_constant_override("shadow_offset_y", 2)
	layer.add_child(_net_banner)


func _net_update_banner() -> void:
	if _net_banner == null:
		return
	_net_banner.visible = true
	var me_ready := _net_deploys[_net_my_seat] != null
	var peer_ready := _net_deploys[1 - _net_my_seat] != null
	var msg := ""
	if _net_room_name != "":
		msg = I18n.t("房间 %s（%s）· ") % [_net_room_code, _net_room_name]
	else:
		msg = I18n.t("房间 %s · ") % _net_room_code
	if _net_state == "battle":
		msg += I18n.t("对局中")
	elif not _net_peer_present:
		msg += I18n.t("等待匹配中…")
	elif me_ready and not peer_ready:
		msg += I18n.t("等待对方准备…")
	elif peer_ready and not me_ready:
		msg += I18n.t("对方已准备好，请你部署并点「准备好了」")
	elif not me_ready:
		msg += I18n.t("请部署，点「准备好了」提交")
	else:
		msg += I18n.t("双方已准备")
	_net_banner.text = msg


## 离开联机，回标题。
func _net_leave() -> void:
	if _net != null:
		_net.close()
		_net = null
	_net_state = ""
	_net_ready = false
	_net_matching = false
	_net_room_name = ""
	_net_deploys = [null, null]
	if _net_panel != null:
		_net_panel.visible = false
	if _net_banner != null:
		_net_banner.visible = false
	_show_title()


# ---------------------------------------------------------------- 新手教程

## 启动教程：固定机械龙族，对手 AI 放水，进入部署后逐步引导。
func _start_tutorial() -> void:
	_tut_active = true
	_tut_stage = 1
	_tut_waiting_start = true
	_tut_explained = {}
	_my_race = UnitData.RACE_DRAGON
	_game_mode = "tutorial"
	_ai_enabled = true
	_enemy_race_override = ""
	_title.layer.visible = false
	_title.reset_menu()
	if _menu_panel != null:
		_menu_panel.visible = false
	_hud_root.visible = true
	_save_slot = ""
	_undo_stack.clear()
	# 教程小棋盘（r=2，半径约 4.5 世界单位）：标准局默认镜头 18.75 太远 → 对准棋盘中心拉近，朝向沿用默认 yaw
	_rig.snap_to(Vector3(0.0, 0.0, 0.0), 9.5)
	_reset_input_state()
	_set_status_tip("", -1, Vector2.ZERO)
	_seed = _new_seed()
	_log_history.clear()
	_reset_match_stats()
	_fx.play_music("battle")
	HexGrid.board_radius = 2   # 教程小棋盘（r=2，19 格）
	_rebuild_board()
	_build_tut_panel()
	_tut_start_battle()
	_show_tut_start()


## 教程开局：固定小场景布局，直接进入战斗（跳过布阵）。
func _tut_start_battle() -> void:
	var r: Dictionary = Game.start_tutorial(_seed, Deployment.tutorial_sides())
	if not r["ok"]:
		push_error("教程开局失败：%s" % str(r.get("error")))
		_tut_end()
		_show_title()
		return
	_game = r["game"]
	# 教程专属：敌方女王残血（1 点生命）。否则玩家拿 1/6 命中的黑骰硬刮 + 女王每受伤 +1○ 无限放守御之歌，
	# 测试反馈「围着她打了五个回合一点血没掉」。只改教程局的实例，不动全局数值。
	for u in _game.state.units.values():
		if u.unit_id == "elf_queen":
			u.hp = 1
	_phase = PHASE_BATTLE
	_deploy_selected = ""
	_clear_pieces()
	_rebuild_pieces()
	_refresh_battle_ui()
	_log("战斗开始（教程 · 种子 %06d）。", [_seed])


## 第一关胜利 → 第二关：相同布局，解锁技能，重开对局。
func _tut_start_stage2() -> void:
	_tut_stage = 2
	_result_shown = false
	_seed = _new_seed()
	_undo_stack.clear()
	_clear_pieces()
	_tut_start_battle()
	_log("第一关通过！解锁技能机制。")


## 构建教程 UI：中央「开始训练」大按钮 + 画面右侧规则说明浮窗 + 角落「跳过教程」。
func _build_tut_panel() -> void:
	if _tut_layer != null:
		return
	_tut_layer = CanvasLayer.new()
	_tut_layer.layer = 9
	add_child(_tut_layer)

	# ① 中央「开始训练」大按钮：半透明遮罩聚焦，拦截下方误点（点开始前不能操作单位）
	_tut_start_backdrop = ColorRect.new()
	_tut_start_backdrop.color = Color(0.0, 0.0, 0.0, 0.42)
	_tut_start_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tut_start_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_tut_layer.add_child(_tut_start_backdrop)
	var start_card := PanelContainer.new()
	start_card.set_anchors_preset(Control.PRESET_CENTER)
	start_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	start_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	start_card.add_theme_stylebox_override("panel", _sb_card(_accent(), 0.97, 0.92, 18.0))
	start_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tut_start_backdrop.add_child(start_card)
	var start_v := VBoxContainer.new()
	start_v.alignment = BoxContainer.ALIGNMENT_CENTER
	start_v.add_theme_constant_override("separation", 14)
	start_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	start_card.add_child(start_v)
	var start_title := _make_label("新手训练", 26, TITLE_TEXT, true)
	start_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	start_v.add_child(start_title)
	var start_hint := _make_label("目标：先消灭敌方主将（黑色单位）", 16, Color(0.92, 0.95, 0.98), false)
	start_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	start_v.add_child(start_hint)
	_tut_start_btn = _make_accent_button("开始训练")
	_tut_start_btn.custom_minimum_size = Vector2(240, 64)
	_tut_start_btn.add_theme_font_size_override("font_size", 22)
	_tut_start_btn.pressed.connect(_tut_on_start)
	start_v.add_child(_tut_start_btn)

	# ② 画面右侧规则说明浮窗（首次执行移动/攻击/技能时弹出，带「了解」按钮）
	_build_tut_rule_panel()

	# ③ 角落「跳过教程」小按钮（右上角）
	_tut_skip_btn = _make_ghost_button("跳过教程")
	_tut_skip_btn.anchor_left = 1.0
	_tut_skip_btn.anchor_right = 1.0
	_tut_skip_btn.anchor_top = 0.0
	_tut_skip_btn.anchor_bottom = 0.0
	_tut_skip_btn.offset_left = -128.0
	_tut_skip_btn.offset_right = -16.0
	_tut_skip_btn.offset_top = 68.0
	_tut_skip_btn.offset_bottom = 104.0
	_tut_skip_btn.pressed.connect(_tut_skip_now)
	_tut_layer.add_child(_tut_skip_btn)


## 画面右侧规则说明浮窗：标题 + 正文 + 「了解」按钮。
func _build_tut_rule_panel() -> void:
	_tut_rule_panel = PanelContainer.new()
	_tut_rule_panel.anchor_left = 1.0
	_tut_rule_panel.anchor_right = 1.0
	_tut_rule_panel.anchor_top = 0.5
	_tut_rule_panel.anchor_bottom = 0.5
	_tut_rule_panel.offset_left = -360.0
	_tut_rule_panel.offset_right = -20.0
	_tut_rule_panel.offset_top = -170.0
	_tut_rule_panel.offset_bottom = 170.0
	_tut_rule_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_tut_rule_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_tut_rule_panel.add_theme_stylebox_override("panel", _sb_card(_accent(), 0.97, 0.92, 16.0))
	_tut_rule_panel.visible = false
	_tut_layer.add_child(_tut_rule_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_tut_rule_panel.add_child(v)
	_tut_rule_title = _make_label("", 20, TITLE_TEXT, true)
	v.add_child(_tut_rule_title)
	_tut_rule_text = _make_label("", 15, Color(0.90, 0.93, 0.96), false)
	_tut_rule_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_rule_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_tut_rule_text)
	_tut_rule_btn = _make_accent_button("了解")
	_tut_rule_btn.custom_minimum_size = Vector2(0, 44)
	_tut_rule_btn.pressed.connect(_tut_on_understood)
	v.add_child(_tut_rule_btn)


## 显示中央「开始训练」大按钮（进入教程时）。
func _show_tut_start() -> void:
	if _tut_start_backdrop != null:
		_tut_start_backdrop.visible = true
	if _tut_skip_btn != null:
		_tut_skip_btn.visible = true   # 第二次进教程时 _build_tut_panel 早退，这里负责恢复


## 点「开始训练」：解锁操作，收起按钮，顺手请求全屏 + 横屏（用户手势触发）。
func _tut_on_start() -> void:
	_tut_waiting_start = false
	if _tut_start_backdrop != null:
		_tut_start_backdrop.visible = false
	_try_fullscreen_landscape()
	_tut_explain("camera")   # 玩家反馈「不知道可以拖视角」：开始训练先教视角操作


## 动作成功后：首次执行某类操作时，右侧弹出对应规则说明（点「了解」后同类操作不再出现）。
func _tut_explain(action_type: String) -> void:
	if not _tut_active or _tut_waiting_start:
		return
	if not TUT_RULES.has(action_type):
		return
	if _tut_explained.get(action_type, false):
		return
	_tut_explained[action_type] = true
	_show_tut_rule(action_type)


func _show_tut_rule(action_type: String) -> void:
	if _tut_rule_panel == null:
		return
	_tr(_tut_rule_title, str(TUT_RULES[action_type]["title"]))
	_tr(_tut_rule_text, str(TUT_RULES[action_type]["text"]))
	_tut_rule_panel.visible = true
	# 单位卡牌也停在画面右侧（垂直居中），与说明浮窗重叠 → 浮窗优先，临时收起卡牌
	if _card_panel != null:
		_card_panel.visible = false


func _tut_on_understood() -> void:
	if _tut_rule_panel != null:
		_tut_rule_panel.visible = false
	# 恢复单位卡牌（仍有选中单位时）
	if _selected >= 0 and _game != null and _game.state.units.has(_selected):
		_refresh_unit_card()


## 教程中：当前动作是否被允许。
## 第一关技能全程锁定；第二关解锁技能。点「开始训练」前所有操作都锁定。
func _tut_allow(action_type: String) -> bool:
	if not _tut_active:
		return true
	if _tut_waiting_start:
		return false
	if action_type == "skill":
		return _tut_stage >= 2
	return true


## 操作被教程锁定时，给一句提醒（只写日志，不打断）。
func _tut_hint_locked(action_type: String) -> void:
	if not _tut_active:
		return
	if _tut_waiting_start:
		_log("点画面中央的「开始训练」按钮，进入战场。")
	elif action_type == "skill":
		_log("技能机制将在第二关解锁。")


## 跳过教程：结束教程并回到标题（方案 A：不再转正常对局）。
func _tut_skip_now() -> void:
	_tut_end()
	_show_title()


## 结束教程：隐藏面板、清标志、恢复标准棋盘。
func _tut_end() -> void:
	_tut_active = false
	_tut_waiting_start = false
	_tut_stage = 1
	_tut_explained = {}
	if HexGrid.board_radius != 5:
		HexGrid.board_radius = 5   # 恢复标准棋盘
		_rebuild_board()
	if _tut_start_backdrop != null:
		_tut_start_backdrop.visible = false
	if _tut_rule_panel != null:
		_tut_rule_panel.visible = false
	if _tut_skip_btn != null:
		_tut_skip_btn.visible = false


func _show_title() -> void:
	if _game != null and not _game.state.game_over:
		_save_game()         # 从战斗中返回：先存盘，方便「载入游戏」接着打
	# 联机会话：断开并清空，避免回到标题后仍收旧房间的广播 / 自动重连
	if _net != null:
		_net.close()
		_net = null
	_net_state = ""
	_net_reconnecting = false
	_net_retry_count = 0
	_net_retry_pending = false
	_net_token = ""
	_net_peer_present = false
	if _net_banner != null:
		_net_banner.visible = false
	if _net_panel != null:
		_net_panel.visible = false
	_tut_end()               # 教程中回标题：清掉教程状态，否则下一局技能被锁、提示仍会弹
	_clear_dice_views()      # 骰子视图不跨局保留
	if _menu_panel != null:
		_menu_panel.visible = false
	_phase = PHASE_TITLE
	_game = null            # 从战斗中返回：丢弃对局（AI 循环检测 _game==null 自行退出）
	_undo_stack.clear()
	_reset_input_state()
	_clear_pieces()
	_title.layer.visible = true
	_title.panel.visible = true
	_title.rules_panel.visible = false
	_title.reset_menu()     # 回到「主菜单」层级，而不是停在种族选择
	_fx.play_music("title")
	_hud_root.visible = false
	_sel_card.visible = false
	_quick_toggle.visible = false
	_custom_deploy_btn.visible = false
	_hover_unit = ""
	_card_panel.visible = false
	_set_status_tip("", -1, Vector2.ZERO)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_turn_button.visible = false
	_start_button.visible = false
	_undo_button.visible = false
	_result_hide()
	_skill_panel.visible = false
	_bench_panel.visible = false
	_hint_label.visible = false
	# 中央列淡入：0.35s，让标题组从背景里浮出来（每次回到标题都重放）
	_title.panel.modulate.a = 0.0
	var fade := _title.panel.create_tween()
	fade.tween_property(_title.panel, "modulate:a", 1.0, 0.35)


func _enemy_race() -> String:
	if _enemy_race_override != "":
		return _enemy_race_override
	for rid in RaceData.all():
		if rid != _my_race:
			return str(rid)
	return UnitData.RACE_ELF  # 兜底（RACES 表至少两个种族）


## 阵营显示名。布阵栏原先硬编码「机械龙族」，选精灵开局时文案是错的。
func _race_name(race: String = "") -> String:
	var r := race if race != "" else _my_race
	return RaceData.name(r)


## 本局随机种子。种子只影响骰子序列，不影响任何规则判定。
## 用时钟取种：同一次运行内不会重复，测试可预先覆盖 `_seed`。
func _new_seed() -> int:
	return int(Time.get_ticks_usec() / 1000) % SEED_RANGE


func _start_from_title(race_p0: String = UnitData.RACE_DRAGON, race_p1: String = "", mode: String = "ai") -> void:
	if mode == "online":
		# 联机：选完阵营先进大厅（创建/加入房间），部署与开局走网络同步
		_my_race = race_p0
		_game_mode = "online"
		_ai_enabled = false
		_enemy_race_override = ""
		_title.layer.visible = false
		_title.reset_menu()
		if _menu_panel != null:
			_menu_panel.visible = false
		_net_show_lobby()
		return
	_my_race = race_p0
	_game_mode = mode
	_enemy_race_override = race_p1   # 热座：玩家2的种族；人机/联机空串 → 自动取相反阵营
	_ai_enabled = mode != "hotseat"  # 热座下不托管，双方都是人
	_title.layer.visible = false
	_title.reset_menu()              # 显式收起标题水晶菜单：选完种族后别让菜单还悬浮在画面中央
	if _menu_panel != null:
		_menu_panel.visible = false  # 顺带确保 Esc 菜单也处于收起态（只有 Esc 才打开）
	_hud_root.visible = true
	_start_new_game()


func _on_quit() -> void:
	if _game != null and not _game.state.game_over:
		_save_game()
	if OS.has_feature("web"):
		OS.alert(I18n.t("Web 版请直接关闭浏览器标签页"), I18n.t("退出游戏"))
	else:
		get_tree().quit()


func _toggle_rules() -> void:
	_title.rules_panel.visible = not _title.rules_panel.visible
	_title.panel.visible = not _title.rules_panel.visible


## 当前玩家显示名：联机用昵称（自己 / 对方），人机/热座用「玩家1/玩家2」。
func _player_display_name(seat: int) -> String:
	if _game_mode == "online":
		if seat == _net_my_seat:
			return _net_nickname()
		return _net_room_name if _net_room_name != "" else I18n.t("对手")
	return I18n.t("玩家%d") % (seat + 1)


func _refresh_hud() -> void:
	if _game == null:
		return
	var h: Dictionary = ViewModel.hud(_game)
	if h.get("game_over", false):
		_hud_label.text = h["text"]
		_hud_label.add_theme_color_override("font_color", Color(0.92, 0.96, 0.98))
	else:
		var cur: int = int(h["current_player"])
		var name: String = _player_display_name(cur)
		_set_hud_title(I18n.t("【%s】的回合 · 第 %d 回合") % [name, int(h["turn"])])
		var mine: bool = (cur == _log_viewer())
		_hud_label.add_theme_color_override("font_color", Color(0.45, 0.70, 1.0) if mine else Color(1.0, 0.50, 0.45))
	# 联机：不是自己的回合时「结束回合」必须禁用（否则可点但 _submit 静默返回，像是卡住）
	var may_end: bool = h["can_end_turn"]
	if _game_mode == "online" and _game.state.current_player != _net_my_seat:
		may_end = false
	_turn_button.disabled = not may_end
	_refresh_ap_dots()
	_refresh_unit_card()


## 动作结果进滚动记录，保留最近 LOG_HISTORY_MAX 条。
## 只写一条会被紧随其后的选中提示覆盖，玩家根本看不到伤害/命中骰。
## 日志的「我方」视角：AI 模式固定人类玩家 0；热座跟随当前玩家。
func _log_viewer() -> int:
	if _game == null:
		return -1
	if _game_mode == "hotseat":
		return _game.state.current_player
	if _game_mode == "online":
		return _net_my_seat   # 联机：日志「我方」= 自己的座位
	return 0


func _log(key: String, args: Array = []) -> void:
	if _log_label == null:
		return
	_log_push([_fmt_lang(key, args, "zh"), _fmt_lang(key, args, "en")])


## 中英两版都算好的日志（旁白 events / 带已翻译参数的句子）。
func _log_bi(zh: String, en: String) -> void:
	if _log_label == null:
		return
	_log_push([zh, en])


## 占位符文案：参数本身也是可翻译文案时，中文参数与英文参数分开给。
func _log_args_bi(key: String, zh_args: Array, en_args: Array) -> void:
	_log_bi(_fmt_lang(key, zh_args, "zh"), _fmt_lang(key, en_args, "en"))


## 源文 key 按指定语言格式化（中文原样、英文查表；查不到就用源文）。
func _fmt_lang(key: String, args: Array, lang: String) -> String:
	var t: String = I18n.t_lang(key, lang)
	return t if args.is_empty() else (t % args)


## 旁白事件 → 双语日志（同一组 events 各描述一次，语言切换时历史记录也跟着切）。
func _log_events(events: Array) -> void:
	var names := _names
	var owners := _names_owner
	var viewer := _log_viewer()
	_log_bi(Narrator.describe(events, names, owners, viewer, "zh"),
		Narrator.describe(events, names, owners, viewer, "en"))


func _log_push(entry: Array) -> void:
	_log_history.append(entry)
	while _log_history.size() > LOG_HISTORY_MAX:
		_log_history.pop_front()
	_apply_log_text()


## 按当前语言重渲染整段日志（滚动到底部：文本改完布局还没重排，延迟到下一帧）。
func _apply_log_text() -> void:
	if _log_label == null:
		return
	var en := I18n.is_en()
	var lines: Array = []
	for e in _log_history:
		if e is Array and (e as Array).size() >= 2:
			lines.append(str(e[1]) if en else str(e[0]))
		else:
			lines.append(str(e))
	_log_label.text = "\n".join(lines)
	call_deferred("_scroll_log_to_end")


func _scroll_log_to_end() -> void:
	if _log_scroll == null:
		return
	await get_tree().process_frame   # 等 RichTextLabel 布局重排，max_value 才是最新值
	if _log_scroll != null:
		_log_scroll.scroll_vertical = int(_log_scroll.get_v_scroll_bar().max_value)


# ---------------------------------------------------------------- 棋子

func _rebuild_pieces() -> void:
	_clear_pieces()
	if _game == null:
		return
	for p in ViewModel.pieces(_game):
		_names[p["id"]] = str(UnitData.get_unit(str(p["unit_id"])).get("name", p["name"]))
		_names_owner[p["id"]] = int(p["owner"])
		_pieces[p["id"]] = _make_piece(p)


## 清掉战斗棋子与布阵预览两套节点。
func _clear_pieces() -> void:
	for node in _pieces.values():
		node.queue_free()
	_pieces.clear()
	for node in _deploy_pieces.values():
		node.queue_free()
	_deploy_pieces.clear()
	for node in _peer_deploy_pieces.values():
		node.queue_free()
	_peer_deploy_pieces.clear()


## 不重建节点，只把现有棋子的位置 / 血量 / 充能改到最新。
## 每次动作后走这条路：重建会让棋子闪一帧，也会白白丢掉节点引用。
func _sync_pieces() -> void:
	if _game == null:
		return
	var alive := {}
	for p in ViewModel.pieces(_game):
		alive[p["id"]] = true
		_names[p["id"]] = str(UnitData.get_unit(str(p["unit_id"])).get("name", p["name"]))
		_names_owner[p["id"]] = int(p["owner"])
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
	# —— 扩展单位（assets/dlc/ 私有子模块，Web 基础版导出排除）——
	# 龙族扩展
	"scavenger_wyrm": "res://assets/dlc/models/dragon_ext/scavenger_wyrm.glb",
	"fearless_brute_dragon": "res://assets/dlc/models/dragon_ext/fearless_brute_dragon.glb",
	"chrono_dragon": "res://assets/dlc/models/dragon_ext/chrono_dragon.glb",
	# 精灵扩展
	"elf_bard": "res://assets/dlc/models/elf_ext/elf_bard.glb",
	"necromancer": "res://assets/dlc/models/elf_ext/necromancer.glb",
	"xenohunter": "res://assets/dlc/models/elf_ext/xenohunter.glb",
	# 矮人族
	"dwarf_king": "res://assets/dlc/models/dwarf/dwarf_king.glb",
	"flame_mage": "res://assets/dlc/models/dwarf/flame_mage.glb",
	"dwarf_musketeer": "res://assets/dlc/models/dwarf/dwarf_musketeer.glb",
	"dwarf_tank": "res://assets/dlc/models/dwarf/dwarf_tank.glb",
	"dwarf_berserker": "res://assets/dlc/models/dwarf/dwarf_berserker.glb",
	"dwarf_artisan": "res://assets/dlc/models/dwarf/dwarf_artisan.glb",
	"ornithopter": "res://assets/dlc/models/dwarf/ornithopter.glb",
	"dwarf_monk": "res://assets/dlc/models/dwarf/dwarf_monk.glb",
	"dwarf_mech": "res://assets/dlc/models/dwarf/dwarf_mech.glb",
	"dwarf_medic": "res://assets/dlc/models/dwarf/dwarf_medic.glb",
	"dwarf_scholar": "res://assets/dlc/models/dwarf/dwarf_scholar.glb",
	# 虫族
	"zerg_queen": "res://assets/dlc/models/zerg/zerg_queen.glb",
	"giant_tarantula": "res://assets/dlc/models/zerg/giant_tarantula.glb",
	"soldier_ant": "res://assets/dlc/models/zerg/soldier_ant.glb",
	"mud_fly": "res://assets/dlc/models/zerg/mud_fly.glb",
	"venom_spitter": "res://assets/dlc/models/zerg/venom_spitter.glb",
	"mutant_beast": "res://assets/dlc/models/zerg/mutant_beast.glb",
	"slime": "res://assets/dlc/models/zerg/slime.glb",
	"brood_nest": "res://assets/dlc/models/zerg/brood_nest.glb",
	"shield_beetle": "res://assets/dlc/models/zerg/shield_beetle.glb",
	"red_dragonfly": "res://assets/dlc/models/zerg/red_dragonfly.glb",
	"berserk_ant": "res://assets/dlc/models/zerg/berserk_ant.glb",
	# 兽人族
	"orc_chieftain": "res://assets/dlc/models/orc/orc_chieftain.glb",
	"griffin": "res://assets/dlc/models/orc/griffin.glb",
	"orc_war_wagon": "res://assets/dlc/models/orc/orc_war_wagon.glb",
	"orc_weaver": "res://assets/dlc/models/orc/orc_weaver.glb",
	"orc_beastmaster": "res://assets/dlc/models/orc/orc_beastmaster.glb",
	"orc_commander": "res://assets/dlc/models/orc/orc_commander.glb",
	"orc_warrior": "res://assets/dlc/models/orc/orc_warrior.glb",
	"orc_arbalest": "res://assets/dlc/models/orc/orc_arbalest.glb",
	"orc_spellblade": "res://assets/dlc/models/orc/orc_spellblade.glb",
	"orc_warlock": "res://assets/dlc/models/orc/orc_warlock.glb",
	"orc_war_priest": "res://assets/dlc/models/orc/orc_war_priest.glb",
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
	var owner_id := int(p.get("owner", 0))
	var y0 := HexLayout.TILE_HEIGHT
	# 底座颜色：人机/联机按阵营（龙黑精灵白）；热座按玩家（玩家0黑、玩家1白）。形状 + 外环始终按阵营。
	var body_mat: Material
	if _game_mode == "hotseat":
		body_mat = _mat_base_black if owner_id == 0 else _mat_base_white
	else:
		body_mat = _mat_base_black if RaceData.base_mat(race) == "black" else _mat_base_white
	if RaceData.base_shape(race) == "circle":
		# 圆形底座（精灵）+ 外圈暖金细环
		var rim := _make_cyl_base(0.74 if is_boss else 0.66, 0.056, y0 - 0.045, _mat_base_rim_gold)
		rim.name = "Rim"
		root.add_child(rim)
		var body := _make_cyl_base(0.68 if is_boss else 0.60, 0.11, y0 - BASE_SINK, body_mat)
		body.name = "Base"
		root.add_child(body)
	else:
		# 六边形底座（龙）+ 外圈冷青细环：放大到几乎填满棋盘格（棋盘格半径 0.94，留一线边）
		var rim := _make_hex_base(0.92 if is_boss else 0.90, 0.056, y0 - 0.045, _mat_base_rim_cyan)
		rim.name = "Rim"
		root.add_child(rim)
		var body := _make_hex_base(0.88 if is_boss else 0.86, 0.11, y0 - BASE_SINK, body_mat)
		body.name = "Base"
		root.add_child(body)
		# 底座六边形与棋盘格对齐：让底座在世界坐标里落在最近的 60° 对称角上（六边形 6 折）。
		# 正解是 body.rotation.y = snap60(root.rotation.y) - root.rotation.y，抵消朝向后与棋盘格顶点/边重合。
		# （之前误写成 snap(-root.rotation.y)，结果世界角度 = root.y + snap(-root.y) 未必是 60° 倍数，剑甲龙这类朝向就错位 30°。）
		var target: float = roundf(root.rotation.y / (PI / 3.0)) * (PI / 3.0)
		var base_yaw: float = target - root.rotation.y
		rim.rotation.y = base_yaw
		body.rotation.y = base_yaw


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
## 状态图标图集（assets/ui/status_icons.png，9 列 × 2 行 × 96px，18 个图标；生成脚本 scripts/gen_status_icons.py）。
## 索引 = 状态 key 字母序，必须与生成脚本 KEYS 一致；颜色只分四类（琥珀=控制/红=减益/绿=增益/紫=特殊）。
const STATUS_ICON_INDEX := {
	"atk_down": 0, "atk_up": 1, "beast": 2, "bleed": 3,
	"frost": 4, "guard": 5, "haste": 6, "illusion": 7,
	"incendiary": 8, "invisible": 9, "move_down": 10, "move_up": 11,
	"poison": 12, "range_down": 13, "range_up": 14, "root": 15,
	"stun": 16, "unyielding": 17,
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
	"haste": ["加速", "移速 +1（空间传送门 2 格内）"],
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
	else:
		# 机械龙族模型放大（压迫感），精灵族保持原比例
		var race := str(UnitData.get_unit(str(p.get("unit_id", ""))).get("race", UnitData.RACE_DRAGON))
		var mscale := RaceData.model_scale(race)
		if mscale != 1.0:
			var model := root.get_node_or_null("Model")
			if model != null:
				model.scale = Vector3.ONE * mscale
	root.set_meta("model_path", model_path)   # 记录当前模型，_sync_pieces 据此判断是否要切换
	_add_unit_base(root, p)
	_apply_spent(root, bool(p.get("spent", false)))

	# 头顶信息牌：纯图形（血条 + 充能菱形 + 状态图标），不写字。
	# 之前的一行文字「❤6/6  1/3 眩血」在 52° 俯角下又小又挤，相邻单位还会叠在一起；
	# 现在世界里只留「一眼看出有没有事」的三样图形，数字/名字/说明交给底部名签与右侧卡牌。
	# 龙族模型放大后，信息牌高度同步抬高（×DRAGON_MODEL_SCALE），避免被模型头部挡住。
	var plate_y := PLATE_Y_BOSS if p["is_boss"] else PLATE_Y
	var plate_race := str(UnitData.get_unit(str(p.get("unit_id", ""))).get("race", UnitData.RACE_DRAGON))
	plate_y *= RaceData.model_scale(plate_race)
	var plate := Node3D.new()
	plate.name = "Plate"
	plate.position = Vector3(0.0, plate_y, 0.0)
	# 面向镜头由 _scale_plate_of 每帧绕 Y 轴 look_at 承担（不再抵消棋子朝向 / 材质 billboard）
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
	# 用 QuadMesh + 材质 billboard（和血条同一套机制），确保无论 plate 怎么转都严格面向镜头。
	for i in BattleState.MAX_CHARGES:
		var pip := MeshInstance3D.new()
		pip.name = "Pip%d" % i
		var pip_mesh := QuadMesh.new()
		pip_mesh.size = Vector2(PLATE_PIP, PLATE_PIP)
		pip.mesh = pip_mesh
		pip.material_override = _mat_pip_off
		pip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
		ic.no_depth_test = true
		ic.shaded = false
		ic.flip_h = true   # Sprite3D 默认 billboard 绕 Y 轴转 180°（Plate 已 look_at 面向镜头），抵消左右镜像
		ic.visible = false
		ic.position = Vector3(0.0, PLATE_ICON_Y, 0.0)
		plate.add_child(ic)

	# 状态超过上限时的「+N」角标（排在图标行末位）
	var more := Label3D.new()
	more.name = "More"
	more.font = _ui_font
	more.font_size = 48
	more.pixel_size = 0.0115
	more.no_depth_test = true
	more.modulate = Color(0.97, 0.98, 1.0)
	more.outline_size = 14
	more.outline_modulate = Color(0, 0, 0, 0.9)
	more.position = Vector3(0.0, PLATE_ICON_Y, 0.0)
	more.visible = false
	plate.add_child(more)

	_refresh_plate(root, p)   # 按当前血量 / 充能 / 状态设置初值（满血 0 充能 无状态 → 整块隐藏）

	add_child(root)
	return root


## 刷新头顶信息牌（纯图形）：血条宽度/三段色、充能圆点亮暗、状态图标（帧 + 居中排布 + 「+N」角标）。
## 可见规则：
##   _show_unit_status 开（默认）：**每个单位常显** 血条 + 充能○ + 状态图标（头顶极简状态条）。
##   _show_unit_status 关（「有事才显示」的省画面模式）：
##     血条：hp < max_hp，或当前选中 → 显示；充能点：charges > 0，或主将 / 当前选中 → 显示；状态图标：有状态就显示。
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
	var pid = p.get("id", -1)
	plate.set_meta("unit_db_id", int(pid) if pid is int else -1)
	var show_bar: bool = _show_unit_status or hp < mx or is_sel
	var show_pips: bool = _show_unit_status or charges > 0 or is_sel
	var uu: UnitInstance = _game.state.units.get(int(pid)) if (_game != null and _game.state.units.has(int(pid))) else null
	var valid: Array = _valid_status_keys(_with_haste(uu, p.get("statuses", [])))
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
		var pip := plate.get_node_or_null("Pip%d" % i) as MeshInstance3D
		if pip != null:
			pip.visible = show_pips
			pip.position.y = pips_y
			pip.material_override = _mat_pip_on if i < charges else _mat_pip_off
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
#   Z / X     降低 / 抬高俯仰（也可左键上下拖）  R          视角复位      ESC        取消
# 右键「按下→松开」位移 < CameraRig.DRAG_THRESHOLD 像素才算点击，否则是平移，两者不打架。

## ── 移动端触摸（双指手势）──
## 单指点选 / 单指拖动旋转由 Godot 的 emulate_mouse_from_touch 模拟成鼠标、复用现有鼠标逻辑；
## 这里只补双指：捏合缩放 + 双指拖动平移。第二个手指按下即置 _two_finger_active，忽略第一个手指的模拟鼠标。
func _touch_distance() -> float:
	if _touch_points.size() < 2:
		return 0.0
	var pts: Array = _touch_points.values()
	return (pts[0] as Vector2).distance_to(pts[1] as Vector2)


func _touch_mid() -> Vector2:
	if _touch_points.size() < 2:
		return Vector2.ZERO
	var pts: Array = _touch_points.values()
	return ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5


func _handle_screen_touch(event: InputEventScreenTouch) -> bool:
	if event.pressed:
		_touch_points[event.index] = event.position
		if _touch_points.size() == 2:
			_two_finger_active = true
			_two_finger_dist = _touch_distance()
			_two_finger_mid_prev = _touch_mid()
			_left_dragging = false        # 取消第一个手指的模拟鼠标拖动
			_left_drag_moved = 0.0
	else:
		_touch_points.erase(event.index)
		if _touch_points.size() < 2:
			_two_finger_active = false
			_two_finger_dist = 0.0
			# 双指结束（剩 1 指）才取消残留的模拟鼠标拖动；单指松开（0 指）不设，
			# 让模拟鼠标的 released 事件正常触发点选（_pick）
			if _touch_points.size() == 1:
				_left_dragging = false
				_left_drag_moved = 0.0
	return _two_finger_active


func _handle_screen_drag(event: InputEventScreenDrag) -> bool:
	if not _two_finger_active:
		return false                    # 单指拖动交给模拟鼠标（旋转视角）
	if not _touch_points.has(event.index):
		return false
	_touch_points[event.index] = event.position
	if _touch_points.size() < 2:
		return true
	# 捏合缩放：双指远离(factor>1)=拉近
	var new_dist := _touch_distance()
	if _two_finger_dist > 0.0 and new_dist > 0.0:
		var factor: float = new_dist / _two_finger_dist
		if absf(factor - 1.0) > 0.002:
			_rig.zoom(1.0 / factor)
	_two_finger_dist = new_dist
	# 双指拖动平移（用两指中点的位移，方向与「拖地图」一致）
	var mid := _touch_mid()
	var mid_delta := mid - _two_finger_mid_prev
	if mid_delta.length() > 0.5:
		_rig.pan_drag(mid_delta)
	_two_finger_mid_prev = mid
	return true


func _unhandled_input(event: InputEvent) -> void:
	if _phase == PHASE_TITLE:
		return
	# 移动端触摸：ScreenTouch 无条件吞掉（单指交给模拟鼠标、双指在这里处理）；双指时再忽略模拟鼠标。
	# 例外：触摸落在战斗日志 ScrollContainer 上时不拦截——让模拟鼠标落回 ScrollContainer 做上下划动滚动。
	if event is InputEventScreenTouch:
		if _log_scroll != null and _log_scroll.get_global_rect().has_point(event.position):
			return
		_handle_screen_touch(event)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenDrag:
		if _log_scroll != null and _log_scroll.get_global_rect().has_point(event.position):
			return
		if _handle_screen_drag(event):
			get_viewport().set_input_as_handled()
		return
	# 触控板捏合缩放（macOS trackpad pinch）—— Godot 把它当 MagnifyGesture，不是滚轮。
	# 双指远离(factor>1)=拉近、双指靠近(factor<1)=拉远（标准方向；factor 乘进距离会让方向反过来，故取倒数）。
	if event is InputEventMagnifyGesture:
		if event.factor != 1.0:
			_rig.zoom(1.0 / event.factor)
		return
	# 触控板双指滑动（PanGesture）：按住 Alt/Option 时竖滑调俯仰、横滑转向；否则上下滑动 = 缩放（上滑拉近、下滑拉远）。
	if event is InputEventPanGesture:
		if event.alt_pressed:
			_rig.rotate_drag(event.delta.x * 4.0, event.delta.y * 4.0)
		else:
			_rig.zoom_by_pan(event.delta.y)
		return
	if event is InputEventMouseButton:
		if _two_finger_active:
			return   # 双指手势中：忽略模拟鼠标（第一个手指的模拟左键会拖旋转/误点选）
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				_rig.wheel(event.button_index == MOUSE_BUTTON_WHEEL_UP)
			return
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			if _rig.on_drag_button(event.button_index, event.pressed):
				_cancel_or_deselect()
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_left_dragging = true
				_left_drag_moved = 0.0
			else:
				# 松开：位移 < 阈值才是「点击」；超过阈值这一下是拖动旋转，不触发选择
				if _left_dragging and _left_drag_moved < CameraRig.DRAG_THRESHOLD:
					_pick(event.position)
				_left_dragging = false
			return
	if event is InputEventMouseMotion:
		if _two_finger_active:
			return   # 双指手势中：忽略模拟鼠标移动
		if _left_dragging:
			# 左键按住拖动：超过阈值后按水平位移旋转视角，期间不做悬停检测
			_left_drag_moved += event.relative.length()
			if _left_drag_moved >= CameraRig.DRAG_THRESHOLD:
				_rig.rotate_drag(event.relative.x, event.relative.y)
			return
		if not _rig.on_motion(event.relative):
			_update_hover(event.position)      # 悬停单位 → 侧边栏卡牌
			_update_status_tip(event.position)  # 悬停状态图标 → 说明浮窗
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				_toggle_menu()
			KEY_SPACE:
				if _phase == PHASE_BATTLE and _turn_button.visible and not _turn_button.disabled:
					_on_end_turn()
			KEY_BACKSPACE:
				if _phase == PHASE_BATTLE and _undo_button.visible:
					_on_undo()
			KEY_PAGEUP:
				_rig.tilt_by(-_rig.PITCH_STEP)     # 压低 → 更平视
			KEY_PAGEDOWN:
				_rig.tilt_by(_rig.PITCH_STEP)      # 抬高 → 更俯视
			KEY_F:
				_cam_focus_selected()
			KEY_R:
				_rig.reset()
			KEY_M:
				_toggle_sound()


## 日志展开：默认只露最新两行（不压住棋盘左上角的敌方单位）→ 10 行（可滚动）。
func _expand_log() -> void:
	_log_expanded = true
	if _log_scroll != null:
		_log_scroll.custom_minimum_size.y = 196
	if _log_expand_btn != null:
		_log_expand_btn.visible = false
	if _log_collapse_btn != null:
		_log_collapse_btn.visible = true


## 日志折叠：回到最新两行。
func _collapse_log() -> void:
	_log_expanded = false
	if _log_scroll != null:
		_log_scroll.custom_minimum_size.y = LOG_COLLAPSED_H
	if _log_expand_btn != null:
		_log_expand_btn.visible = true
	if _log_collapse_btn != null:
		_log_collapse_btn.visible = false


## Esc：关菜单 > 取消等待输入 > 取消选中 > 开菜单（优先级从高到低）。
func _toggle_menu() -> void:
	if _menu_panel == null:
		return
	if _menu_panel.visible:
		_menu_panel.visible = false
		return
	if _pending_skill != "" or _pending_distribute or _pending_attack_target >= 0 or _pending_from >= 0:
		_cancel_or_deselect()
		return
	if _selected >= 0:
		_select(-1)
		return
	_save_button.visible = _phase == PHASE_BATTLE
	_menu_panel.visible = true


## 右键 / ESC：先取消「等输入的技能」，没有再取消选中。
## 之前技能一旦进入等待输入就出不来（双管齐下点下去等于界面假死）。
func _cancel_or_deselect() -> void:
	if _pending_attack_target >= 0:
		_cancel_surge()
		return
	if _pending_skill != "":
		_cancel_pending()
		return
	if _pending_distribute:
		_cancel_distribute()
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
	# 点击状态图标 → 固定显示其说明（触屏没有 hover，点击补上）
	if _pick_status_icon(screen_pos):
		return
	# 点击别处：收起之前点击固定的状态说明
	if _pinned_status_key != "":
		_pinned_status_key = ""
		_pinned_unit_db_id = -1
		_set_status_tip("", -1, screen_pos)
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

	# ①b 女王分配○：正在选目标
	if _pending_distribute:
		_resolve_distribute(cell)
		return

	# ② 点可走格 → 移动
	if _selected >= 0 and _in_list(_selection_cache.get("move_cells", []), cell):
		if not _tut_allow("move"):
			_tut_hint_locked("move")
			return
		_submit({"type": "move", "actor": _selected, "to": [cell.x, cell.y]})
		return

	# ③ 攻击。贯穿单位的合法「目标」是方向：点黄色射线格（任意距离）或红色敌人即可开火。
	if _selected >= 0:
		var actor = _game.state.units.get(_selected)
		var targets: Dictionary = _selection_cache.get("attack_targets", {})
		var is_pierce: bool = actor != null and actor.has_trait(UnitData.TRAIT_PIERCE_LASER)
		var is_attack_click := false
		if is_pierce:
			var pd: Vector2i = _pierce_dir_of(actor.position, cell)
			is_attack_click = pd != Vector2i.ZERO and _dir_is_open(pd)
		elif targets.has(cell):
			is_attack_click = true
		if is_attack_click and not _tut_allow("attack"):
			_tut_hint_locked("attack")
			return
		if is_pierce:
			var pd2: Vector2i = _pierce_dir_of(actor.position, cell)
			if pd2 != Vector2i.ZERO and _dir_is_open(pd2):
				_submit({"type": "attack", "actor": _selected, "args": {"dir": [pd2.x, pd2.y]}})
				return
		elif targets.has(cell):
			_begin_attack(int(targets[cell]))
			return

	# ④ 点己方单位 → 选中
	var uid := _piece_at(cell)
	if uid >= 0 and _game.state.units[uid].owner == _game.state.current_player:
		_select(uid)
		return

	# ⑤ 点敌方单位 → 只读查看（显示名签）；点空白 → 取消
	_inspect(uid)


## 点敌方单位：只读查看（底部名签显示名称 / 血 / 充能 / 移速），不选中、不显示移动 / 攻击高亮。
func _inspect(unit_id: int) -> void:
	_set_status_tip("", -1, Vector2.ZERO)
	_clear_highlights()
	_clear_skill_buttons()
	_selected = -1
	_inspected_id = unit_id
	_update_sel_ring()
	_refresh_hud()
	_refresh_sel_card()
	_refresh_info_labels()
	_refresh_unit_card()
	if unit_id >= 0:
		_fx.play("select")


func _dir_towards(unit_id: int, cell: Vector2i) -> Vector2i:
	var u = _game.state.units[unit_id]
	var delta: Vector2i = cell - u.position
	var dist: int = maxi(abs(delta.x), abs(delta.y))
	if dist == 0:
		return Vector2i.ZERO
	return Vector2i(delta.x / dist, delta.y / dist)


## cell 是否在 from_pos 的 6 方向直线上（距离 1..3 内），是则返回该方向，否则 ZERO。
func _pierce_dir_of(from_pos: Vector2i, cell: Vector2i) -> Vector2i:
	var delta: Vector2i = cell - from_pos
	for d in HexGrid.DIRECTIONS:
		for dist in range(1, UnitData.RANGED_MAX_RANGE + 1):
			if delta == d * dist:
				return d
	return Vector2i.ZERO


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
	_inspected_id = -1
	_selection_cache = {}
	_dir2_rays = {}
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
		for cell in _selection_cache.get("pierce_cells", []):
			_set_tile(Vector2i(int(cell[0]), int(cell[1])), _mat_dir)
	if not (_tut_active and _tut_stage < 2):
		_build_skill_buttons(_selection_cache.get("skills", []), _selection_cache.get("locked_skills", []))
	# 女王之怒：有○时在技能栏末尾加「分配○」按钮
	if u.has_trait(UnitData.TRAIT_QUEEN_RAGE) and u.charges > 0:
		_add_distribute_button()
	_refresh_hud()
	_refresh_sel_card()
	_refresh_info_labels()
	_refresh_unit_card()
	# 选中信息写底部提示栏，不写动作记录——否则「造成 3 点伤害」会被立刻覆盖。
	# 数值细节交给名签（名字 / 血条 / 充能），这里只讲「接下来点哪」。
	if not (_tut_active and _tut_stage < 2) and not _selection_cache.get("skills", []).is_empty():
		_set_hint("绿格移动 · 红格攻击 · 或点下方技能（右键 / ESC 取消）")
	else:
		_set_hint("绿格移动 · 红格攻击（右键 / ESC 取消）")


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
	for c in _tile_dots.keys():
		_tile_dots[c].visible = false


func _set_tile(cell: Vector2i, mat: StandardMaterial3D) -> void:
	if _tiles.has(cell):
		_tiles[cell].material_override = mat
		_update_tile_dot(cell, mat == _mat_move)


## 形状线索：可走格中央叠一个小圆点。只靠绿 / 红区分「能走」和「能打」的话，红绿色盲玩家分不清；
## 圆点让「空的可走格」有独立于颜色的标记（可打格上站着敌人，本来就和空格不同形）。
func _update_tile_dot(cell: Vector2i, show: bool) -> void:
	var dot: MeshInstance3D = _tile_dots.get(cell)
	if dot == null:
		if not show:
			return
		dot = MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.13
		mesh.bottom_radius = 0.13
		mesh.height = 0.01
		mesh.radial_segments = 24
		dot.mesh = mesh
		dot.position = Vector3(0.0, HexLayout.TILE_HEIGHT + 0.008, 0.0)
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _dot_mat == null:
			_dot_mat = _unshaded(Color(1.0, 1.0, 1.0, 0.9))
			_dot_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dot.material_override = _dot_mat
		_tiles[cell].add_child(dot)
		_tile_dots[cell] = dot
	dot.visible = show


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
	b.custom_minimum_size = Vector2(138, 56)
	_style_skill_button(b)
	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 0.0
	vb.offset_right = 0.0
	vb.offset_top = 0.0
	vb.offset_bottom = 0.0
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 2)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(vb)
	vb.add_child(_make_label(str(s["name"]), 15, Color(0.99, 1.0, 1.0), true))
	var charge_cost: int = int(s["cost"])
	var cost_txt: String = I18n.t("消耗 %d○") % charge_cost if charge_cost > 0 else I18n.t("不消耗 ○")
	vb.add_child(_make_label(cost_txt, 13, Color(0.82, 0.87, 0.93), false))
	if is_locked:
		b.disabled = true
		b.modulate = Color(1.0, 1.0, 1.0, 0.7)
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
	_tip_title.text = "%s · %s" % [str(s["name"]), SkillText.cost_text(int(s.get("ap_cost", 1)), int(s.get("cost", 0)))]
	_tip_desc.text = str(s.get("summary", ""))
	# 技能描述（主内容）用亮色，触发条件/操作行用更小字号 + 更暗，视觉分层
	_tip_desc.add_theme_color_override("font_color", TITLE_TEXT)
	_tip_desc.add_theme_font_size_override("font_size", 13)
	var foot := I18n.t("操作：%s") % str(s.get("how", ""))
	if s.has("reason"):
		foot = "× %s" % str(s["reason"])
	var ft: String = str(s.get("footer", ""))
	if ft != "":
		foot += "\n" + ft
	_tip_turns.text = foot
	_tip_turns.add_theme_color_override("font_color", TITLE_TEXT_DIM)
	_tip_turns.add_theme_font_size_override("font_size", 12)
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


## 技能卡片：更亮的深底 + 阵营色边框（一眼看清），hover 用阵营色填充 + 柔光。
func _style_skill_button(b: Button) -> void:
	var a := _accent()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var base := StyleBoxFlat.new()
	base.bg_color = Color(0.14, 0.19, 0.27, 0.98)      # 更亮、接近不透明，从深底浮出
	base.border_color = Color(a, 0.55)                   # 阵营色边框，一眼可辨
	base.set_border_width_all(1)
	base.set_corner_radius_all(8)
	base.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	base.shadow_size = 6
	b.add_theme_stylebox_override("normal", base)
	var hover: StyleBoxFlat = base.duplicate()
	hover.bg_color = Color(a, 0.26)
	hover.border_color = Color(a, 1.0)
	hover.shadow_color = Color(a, 0.38)
	hover.shadow_size = 12
	b.add_theme_stylebox_override("hover", hover)
	var pressed: StyleBoxFlat = base.duplicate()
	pressed.bg_color = Color(a, 0.40)
	pressed.border_color = a
	b.add_theme_stylebox_override("pressed", pressed)
	# 锁定（暂时用不了）的技能也要保持「卡片」外观：只压暗底色和边框，
	# 否则 disabled 回落到默认主题，整张卡片消失，只剩两行灰字，新手看不出这是按钮。
	var locked: StyleBoxFlat = base.duplicate()
	locked.bg_color = Color(0.11, 0.14, 0.20, 0.96)
	locked.border_color = Color(a, 0.22)
	locked.shadow_size = 3
	b.add_theme_stylebox_override("disabled", locked)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _clear_skill_buttons() -> void:
	_hide_skill_tip()
	for child in _skill_panel.get_children():
		_skill_panel.remove_child(child)
		child.queue_free()


# ---------------------------------------------------------------- 技能输入

func _on_skill_chosen(s: Dictionary) -> void:
	if not _tut_allow("skill"):
		_tut_hint_locked("skill")
		return
	var input: String = s["input"]
	_pending_skill = s["id"]
	_pending_input = input
	_pending_from = -1
	_pending_dir1 = Vector2i.ZERO
	_pending_amount = 0
	_pending_positions = []
	if input == "none":
		_do_skill({})
		return
	_clear_highlights_preserve_select()
	if input == "dir2":
		# 双管齐下：先画出与被动「贯穿光束」相同的 6 条黄色射线（每方向 3 格）
		_show_dir2_rays()
	if _pending_skill == ViewModel.PACK_ID:
		# 协同攻击：只把「至少 2 只狼打得到」的敌人标红
		for tid in s.get("targets", []):
			if _game.state.units.has(tid):
				_set_tile(_game.state.units[tid].position, _mat_attack)
	elif _pending_skill == ViewModel.RAPID_ID:
		# 速射：标红速射射程内的敌人，初始化骰数分配
		_rapid_total = Stats.effective_attack(_game.state.units[_selected], _game.state) + 1
		_rapid_remaining = _rapid_total
		_rapid_split = []
		for tid in s.get("targets", []):
			if _game.state.units.has(tid):
				_set_tile(_game.state.units[tid].position, _mat_attack)
	_set_hint_raw(_input_hint(input, str(s["name"])))
	_hint_label.visible = true
	if input == "amount":
		_show_amount_buttons(s)
	elif input == "positions":
		if _pending_skill == "prince_mirror":
			_start_positions(1)      # 幻象分身固定 1 个落点
		else:
			_show_amount_buttons(s)  # 生产 / 召唤先选数量


func _input_hint(input: String, name: String) -> String:
	match input:
		"enemy": return I18n.t("「%s」：点一个敌方单位") % name
		"ally": return I18n.t("「%s」：点一个己方单位") % name
		"dest": return I18n.t("「%s」：点一个落点格") % name
		"dir": return I18n.t("「%s」：点一个相邻格决定方向") % name
		"dir2": return I18n.t("「%s」：点选两条黄色射线（每条 3 格 = 一个方向）") % name
		"from_to": return I18n.t("「%s」：先后点两个己方单位") % name
		"amount": return I18n.t("「%s」：选数量") % name
		"positions": return I18n.t("「%s」：选数量后点落点格") % name
		"rapid": return I18n.t("「%s」：点敌方单位分配骰数（剩余 %d 骰）") % [name, _rapid_remaining]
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
	var is_positions: bool = str(s.get("input", "")) == "positions"
	for n in range(1, mini(cap, 3) + 1):
		var b := _make_amount_button("×%d" % n)
		if is_positions:
			b.pressed.connect(_start_positions.bind(n))
		else:
			b.pressed.connect(_do_skill.bind({"amount": n}))
		_skill_panel.add_child(b)
	var cancel := _make_amount_button("取消", false)
	cancel.pressed.connect(_cancel_pending)
	_skill_panel.add_child(cancel)


## 进入「选落点」状态：依次点 n 个相邻空位，点满提交技能（amount + positions）。
func _start_positions(n: int) -> void:
	_pending_amount = n
	_pending_positions = []
	_set_hint("「%s」：点 %d 个相邻空位落点（右键/ESC 取消）", [_skill_display_name(), n])
	_hint_label.visible = true
	var u = _game.state.units[_selected]
	for pos in _game.state.empty_neighbours(u.position):
		_set_tile(pos, _mat_move)


## 普通攻击入口：直接攻击。魔力激荡改「命中后」弹窗（见 _prompt_surge）。
func _begin_attack(target: int) -> void:
	_submit({"type": "attack", "actor": _selected, "target": target})


## 魔力激荡：攻击命中后弹窗，选消耗几个○（+1 AP）追加伤害（0 = 不追加）。
func _show_surge_buttons() -> void:
	var ps: Dictionary = _game.state.pending_surge
	var u = _game.state.units.get(int(ps.get("attacker_id", -1)))
	if u == null:
		return
	var cap := mini(u.charges, 3)
	_clear_skill_buttons()
	var none := _make_amount_button("不追加")
	none.pressed.connect(_do_surge.bind(0))
	_skill_panel.add_child(none)
	for n in range(1, cap + 1):
		var b := _make_amount_button("○×%d" % n)
		b.pressed.connect(_do_surge.bind(n))
		_skill_panel.add_child(b)
	var cancel := _make_amount_button("取消", false)
	cancel.pressed.connect(_cancel_surge)
	_skill_panel.add_child(cancel)
	_set_hint("「魔力激荡」：命中！消耗几个○追加伤害（+1 行动点）？")
	_hint_label.visible = true


## 取消「魔力激荡」选○：提交跳过（否则 Esc 永远进不了菜单）。
func _cancel_surge() -> void:
	if _game == null or _game.state.pending_surge.is_empty():
		return
	var attacker := int((_game.state.pending_surge as Dictionary).get("attacker_id", -1))
	_submit({"type": "skip_surge", "actor": attacker})


## 提交 surge 动作（amount=0 等价跳过）。
func _do_surge(amount: int) -> void:
	if _game == null or _game.state.pending_surge.is_empty():
		return
	var attacker := int((_game.state.pending_surge as Dictionary).get("attacker_id", -1))
	_submit({"type": "surge", "actor": attacker, "args": {"amount": amount}})


## 把「选中 + 待完成的技能输入」全部回到初值。开局 / 载入 / 返回标题 / 撤销都走这里，
## 不要再各处手写一份——曾经每处复位的集合都不一样，漏掉的变量会带着上一局的半截操作进入下一局。
## 不碰撤销栈和统计：它们的生命周期与「一局」绑定，由调用方决定。
func _reset_input_state() -> void:
	_selected = -1
	_inspected_id = -1
	_hover_inst = -1
	_selection_cache = {}
	_pending_skill = ""
	_pending_input = ""
	_pending_from = -1
	_pending_dir1 = Vector2i.ZERO
	_dir2_rays = {}
	_pending_amount = 0
	_pending_positions = []
	_pending_attack_target = -1
	_pending_distribute = false
	_pending_distribute_target = -1
	_rapid_split = []
	_rapid_remaining = 0
	_rapid_total = 0


func _cancel_pending() -> void:
	_pending_skill = ""
	_pending_input = ""
	_pending_from = -1
	_pending_dir1 = Vector2i.ZERO
	_dir2_rays = {}
	_pending_amount = 0
	_pending_positions = []
	_rapid_split = []
	_rapid_remaining = 0
	_rapid_total = 0
	_select(_selected)


## 点格 → 方向。只有正相邻的 6 格才算「方向」；其它格返回 ZERO。
## 原来用 `_dir_towards` 做整除截断，非直线目标会算出 (1,1) 这种非法方向。
func _adjacent_dir(from_pos: Vector2i, cell: Vector2i) -> Vector2i:
	var d: Vector2i = cell - from_pos
	return d if HexGrid.DIRECTIONS.find(d) != -1 else Vector2i.ZERO


## 双管齐下（dir2 输入）：6 个直线方向各 3 格黄色射线——与被动「贯穿光束」的黄色标识同一口径
## （射程 RANGED_MAX_RANGE、出界即止、己方单位阻挡）。
## 玩家点射线选方向，选中的那条整条变红（见 `_resolve_skill_input` 的 dir2 分支）。
func _show_dir2_rays() -> void:
	_dir2_rays = _dir2_ray_cells()
	for d in _dir2_rays:
		for c in _dir2_rays[d]:
			_set_tile(c, _mat_dir)


## 6 方向射线数据（方向 -> 该方向可达格）。口径对照 `ViewModel.selection` 的 pierce_cells。
func _dir2_ray_cells() -> Dictionary:
	var out := {}
	if _game == null or _selected < 0 or not _game.state.units.has(_selected):
		return out
	var u = _game.state.units[_selected]
	for d in HexGrid.DIRECTIONS:
		var cells: Array = []
		for dist in range(1, UnitData.RANGED_MAX_RANGE + 1):
			var c: Vector2i = u.position + d * dist
			if not HexGrid.is_in_radius(c):
				break
			var tu = _game.state.get_unit_at(c)
			if tu != null and tu.owner == u.owner:
				break   # 己方单位阻挡：射线到此为止（和被动贯穿光束一样）
			cells.append(c)
		if not cells.is_empty():
			out[d] = cells
	return out


func _resolve_skill_input(cell: Vector2i) -> void:
	var uid := _piece_at(cell)
	var from_pos: Vector2i = _game.state.units[_selected].position if _selected >= 0 else Vector2i.ZERO
	match _pending_input:
		"enemy":
			if _pending_skill == ViewModel.PACK_ID:
				_do_pack_attack(uid)
				return
			if uid >= 0 and _game.state.units[uid].owner != _game.state.current_player:
				_do_skill({"target": uid})
			else:
				_cancel_pending()
			return
		"rapid":
			_do_rapid_target(uid)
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
				_set_hint("「%s」需要一个相邻格作为方向（再点一次可取消）", [_skill_display_name()])
				return
			_do_skill({"dir": [d.x, d.y]})
			return
		"dir2":
			# 双管齐下：点黄色射线上的任意一格 = 选这条射线（方向）。射线口径与被动「贯穿光束」一致。
			var u2 = _game.state.units[_selected]
			var d2: Vector2i = _pierce_dir_of(u2.position, cell)
			if d2 == Vector2i.ZERO:
				_set_hint("「%s」：只能点黄色射线上的格子（右键/ESC 取消）", [_skill_display_name()])
				return
			if not _dir2_rays.has(d2):
				_set_hint("这个方向被己方单位挡住，换一条黄色射线")
				return
			if _pending_dir1 == Vector2i.ZERO:
				_pending_dir1 = d2
				_set_hint("已选第一条射线（红格），再点另一条黄色射线")
				_show_dir2_rays()
				_set_tile(u2.position, _mat_select)
				for c in _dir2_rays.get(d2, []):
					_set_tile(c, _mat_attack)
				return
			if d2 == _pending_dir1:
				_set_hint("两个方向必须不同，请点另一条黄色射线")
				return
			_do_skill({"dir1": [_pending_dir1.x, _pending_dir1.y], "dir2": [d2.x, d2.y]})
			return
		"from_to":
			if uid >= 0 and _game.state.units[uid].owner == _game.state.current_player:
				if _pending_from < 0:
					_pending_from = uid
					_set_hint("再点第二个己方单位（充能转移的接收方）")
				else:
					_do_skill({"from": _pending_from, "to": uid, "amount": 1})
			else:
				_cancel_pending()
			return
		"positions":
			var u = _game.state.units[_selected]
			if HexGrid.distance(u.position, cell) != 1 or not HexGrid.is_in_radius(cell) or _piece_at(cell) >= 0:
				_set_hint("落点必须是相邻空位（右键/ESC 取消）")
				return
			var key := [cell.x, cell.y]
			if _pending_positions.has(key):
				_set_hint("这个落点已选过，换一个")
				return
			_pending_positions.append(key)
			_set_tile(cell, _mat_select)
			if _pending_positions.size() >= _pending_amount:
				_do_skill({"amount": _pending_amount, "positions": _pending_positions})
			else:
				_set_hint("已选 %d/%d 个落点", [_pending_positions.size(), _pending_amount])
			return


## 当前待输入技能的中文名，给提示语用。
func _skill_display_name() -> String:
	if _pending_skill == ViewModel.PACK_ID:
		return I18n.t("协同攻击")
	var meta: Dictionary = Skills.skill_meta(_pending_skill)
	return I18n.t(str(meta.get("name", _pending_skill)))


## 协同攻击：把所有打得到该目标的狼编成一组，一次攻击动作（共 1 AP，每只 +1 攻击）。
## 点到打不到 / 只有 1 只狼打得到的目标时留在待输入状态，提示原因（右键 / ESC 取消）。
func _do_pack_attack(target_id: int) -> void:
	var ids: Array = _game.pack_attack_options().get(target_id, [])
	if ids.size() < 2:
		_set_hint("「协同攻击」要点一个至少 2 只狼打得到的敌人（红格）· 右键 / ESC 取消")
		return
	_pending_skill = ""
	_pending_input = ""
	_pending_from = -1
	_submit({"type": "attack", "actor": int(ids[0]), "target": target_id,
		"args": {"group": ids.slice(1)}})


## 速射：点一个敌方单位 → 弹窗选分配几颗骰。
func _do_rapid_target(target_id: int) -> void:
	if target_id < 0 or not _game.state.units.has(target_id):
		_cancel_pending()
		return
	var t = _game.state.units[target_id]
	if t.owner == _game.state.current_player:
		_set_hint("「速射」要点敌方单位 · 右键 / ESC 取消")
		return
	for item in _rapid_split:
		if int(item["target"]) == target_id:
			_set_hint("这个目标已分配过，点另一个敌人")
			return
	_show_rapid_dice(target_id)


## 速射：弹窗选给目标几颗骰（1..剩余）。
func _show_rapid_dice(target_id: int) -> void:
	_clear_skill_buttons()
	var n: int = _rapid_remaining
	for k in range(1, n + 1):
		var b := _make_amount_button("骰×%d" % k)
		b.pressed.connect(_do_rapid_dice.bind(target_id, k))
		_skill_panel.add_child(b)
	var cancel := _make_amount_button("取消", false)
	cancel.pressed.connect(_cancel_pending)
	_skill_panel.add_child(cancel)
	_set_hint("「速射」：给这个目标几颗骰？（剩余 %d）", [n])
	_hint_label.visible = true


## 速射：把 n 颗骰分配给目标；分配完提交，否则重新标红未分配目标继续。
func _do_rapid_dice(target_id: int, n: int) -> void:
	_rapid_split.append({"target": target_id, "dice": n})
	_rapid_remaining -= n
	if _rapid_remaining <= 0:
		var split: Array = _rapid_split
		_pending_skill = ""
		_pending_input = ""
		_rapid_split = []
		_rapid_remaining = 0
		_submit({"type": "attack", "actor": _selected, "target": int(split[0]["target"]),
			"args": {"mode": "rapid", "split": split}})
		return
	# 还有剩余：重新标红未分配的目标，继续点
	_clear_highlights_preserve_select()
	var u = _game.state.units[_selected]
	var rapid_range := Stats.effective_range(u, _game.state) - 1
	var in_range: Dictionary = Rules.attack_range(u, _game.state, rapid_range)
	for c in in_range.keys():
		var t = _game.state.get_unit_at(c)
		if t == null or not t.is_alive() or t.owner == u.owner:
			continue
		var done := false
		for item in _rapid_split:
			if int(item["target"]) == t.id:
				done = true
				break
		if not done:
			_set_tile(t.position, _mat_attack)
	_set_hint("「速射」：剩余 %d 骰，点下一个敌方单位（右键 / ESC 取消）", [_rapid_remaining])


func _do_skill(args: Dictionary) -> void:
	var skill_id := _pending_skill
	_pending_skill = ""
	_pending_input = ""
	_pending_from = -1
	_pending_amount = 0
	_pending_positions = []
	_submit({"type": "skill", "actor": _selected, "skill": skill_id, "args": args})


# ---------------------------------------------------------------- 提交动作

func _submit(partial: Dictionary) -> void:
	if _game == null:
		return
	_clear_dice_views()   # 玩家执行新动作：清掉上一轮掷骰留下的骰子（骰子保留到下一次行动才消失）
	var action := partial.duplicate()
	action["seq"] = _game.state.next_seq
	_fill_action_player(action)
	if _game_mode == "online":
		# 联机：动作发服务器，广播回来后两端各自 apply（确定性重放）；本地不直接结算
		if not _online_may_submit(action):
			return
		if _net == null:
			return
		# 发送前在快照副本上预校验：引擎会拒绝的动作绝不发出去（否则服务器推进了 seq、两端却 apply 失败 → 永久错位）
		var probe: Game = Game.from_snapshot(_game.snapshot())
		var chk: Dictionary = probe.apply(action)
		if not chk["ok"]:
			_log_args_bi("× %s", [_error_text(str(chk["error"]), "zh")], [_error_text(str(chk["error"]), "en")])
			_fx.play("error")
			_select(_selected)
			return
		_net.send_action(action["seq"], action)
		return
	_apply_action_local(action)


## 联机下这条动作是否该由本端提交：轮到自己，或者是自己法师的抵消响应（被攻击方答复）。
func _online_may_submit(action: Dictionary) -> bool:
	if _game.state.current_player == _net_my_seat:
		return true
	var atype := str(action.get("type", ""))
	if atype != "block" and atype != "skip_block":
		return false
	if _game.state.pending_block.is_empty():
		return false
	var uid := int((_game.state.pending_block[0] as Dictionary).get("unit_id", -1))
	var mage = _game.state.units.get(uid)
	return mage != null and mage.owner == _net_my_seat


## 填 action 的 player 字段：block/skip_block 记被攻击方（法师），其余记当前玩家。
func _fill_action_player(action: Dictionary) -> void:
	var atype := str(action.get("type", ""))
	if atype == "surrender":
		return   # 投降的 player 由调用方显式填（投降方 = 本端玩家，不一定是 current_player）
	if atype == "block" or atype == "skip_block":
		var uid := int(action.get("actor", -1))
		action["player"] = _game.state.units[uid].owner if _game.state.units.has(uid) else _game.state.current_player
	else:
		action["player"] = _game.state.current_player


## 把一条动作应用进本地对局（含撤销快照 + 日志 + 动画）。action 需已带 seq 和 player。
## 本地模式 _submit 与联机收包共用这一条路径，保证两端结算一致。
func _apply_action_local(action: Dictionary) -> bool:
	var undo_snap: Dictionary = _game.snapshot()   # 动作前完整快照（含 rng_state）
	var undo_log: Array = _log_history.duplicate()
	var r: Dictionary = _game.apply(action)
	if not r["ok"]:
		_log_args_bi("× %s", [_error_text(str(r["error"]), "zh")], [_error_text(str(r["error"]), "en")])
		_fx.play("error")
		_select(_selected)   # 刷新一次高亮（比如 AP 用完）
		return false
	_undo_stack.append({"snapshot": undo_snap, "log": undo_log})
	_log_events(r["events"])
	_play_events(r["events"])
	_after_action()
	_tut_explain(str(action.get("type", "")))   # 教程：首次执行某类操作时弹出右侧规则说明
	return true


const ERROR_TEXT := {
	"seq_out_of_order": "动作序号错位",
	"not_action_phase": "现在不是行动阶段",
	"not_your_turn": "还没轮到你",
	"no_action_points": "行动点已用完",
	"already_moved": "这个单位本回合已经移动过",
	"already_attacked": "这个单位本回合已经攻击过",
	"already_used_skill": "这个单位本回合已经用过技能",
	"unreachable": "那个格子走不到",
	"invalid_target": "目标不合法",
	"invalid_skill": "这个单位没有该技能",
	"cannot_use_skill": "充能不足或状态不允许",
	"skill_failed": "技能未生效（目标或条件不满足）",
	"bad_args": "参数不合法",
	"unit_stunned": "该单位被晕眩",
}


## 动作层错误码 → 人话。lang 缺省跟随界面语言；日志双语存档时显式传 "zh"/"en"。
func _error_text(code: String, lang: String = "") -> String:
	if not ERROR_TEXT.has(code):
		return code
	return I18n.t_lang(str(ERROR_TEXT[code]), lang if lang != "" else I18n.lang)


## 技能 → 音效家族（按效果类型分类，详见 docs/audio-vfx-plan.md）。
const SKILL_SFX := {
	"trex_bite": "phys_hit", "trex_trample": "phys_hit",
	"gatling_incendiary": "fire", "gatling_frost": "frost",
	"lord_roar": "magic", "lord_laser": "magic",
	"pterosaur_double": "ranged_shot",
	"paladin_heal": "heal", "wyrm_repair": "heal",
	"queen_inspire_song": "heal", "treant_grow": "heal", "treant_sap": "heal",
	"druid_beast": "heal", "sword_guard": "heal",
	"queen_guard_song": "debuff",
	"druid_summon": "summon", "factory_produce": "summon", "prince_mirror": "summon",
	"ranger_invisible": "summon",
	"raptor_explode": "explode", "treant_quake": "explode",
	"portal_swap": "magic", "portal_link": "magic",
}


## 普通攻击命中音效：远程 → ranged_shot，近战 → phys_hit。
func _hit_sfx_for(st: BattleState, attacker_id: int) -> String:
	if attacker_id < 0 or not st.units.has(attacker_id):
		return "hit"
	var u: UnitInstance = st.units[attacker_id]
	if str(UnitData.get_unit(u.unit_id).get("attack_type", "melee")) == UnitData.ATTACK_RANGED:
		return "ranged_shot"
	return "phys_hit"


## 技能范围圈/召唤闪光的颜色（按技能语义：土/金/紫/蓝/绿/橙）。
func _skill_ring_color(sid: String) -> Color:
	match sid:
		"treant_quake": return Color(0.85, 0.60, 0.20)
		"queen_guard_song", "queen_inspire_song": return Color(0.90, 0.72, 0.40)
		"lord_roar": return Color(0.72, 0.52, 1.0)
		"sword_guard": return Color(0.50, 0.80, 1.0)
		"druid_summon": return Color(0.50, 0.90, 0.50)
		"factory_produce": return Color(1.0, 0.70, 0.30)
		"prince_mirror": return Color(0.72, 0.60, 1.0)
	return Color(1.0, 1.0, 1.0)


## 事件 → 动画 / 音效 / 统计。只读 `events` 与棋子节点，不碰规则状态。
## 在 `_sync_pieces()` 之前调用：此时攻击者与目标都还在原位，冲刺方向才对；
## 滑动（移动 / 击退）与阵亡淡出则由随后的 `_sync_pieces()` 负责。
func _play_events(events: Array) -> void:
	if _game == null:
		return
	var st: BattleState = _game.state
	# 合并所有 dice 事件的骰子：协同攻击 = 多只狼各一个 dice 事件，合并成一次显示全部骰子。
	var merged_dice: Array = []
	for ev in events:
		if str(ev["type"]) == "dice":
			merged_dice.append_array(ev.get("dice", []))
	var dice_shown := false
	var attacker := -1
	var k: float = _rig.dist / _rig.DIST_DEFAULT
	for i in events.size():
		var ev: Dictionary = events[i]
		match str(ev["type"]):
			"moved":
				_fx.play("move")
			"dice":
				attacker = int(ev["unit"])
				_fx.play("dice")
				if not dice_shown:
					dice_shown = true
					_show_dice(attacker, merged_dice)   # 协同攻击：一次显示全部狼的骰子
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
					_fx.play(_hit_sfx_for(st, attacker), 0.1)
					_fx.hit_flash(tnode, rest)
					_fx.float_text(self, rest, "-%d" % amt, Color(1.0, 0.45, 0.38), _ui_font, k)
					_fx.burst(self, rest, Color(1.0, 0.75, 0.4), 6, 0.7)   # 命中爆点
					if int(ev.get("aura", 0)) > 0:
						_fx.aura_burst(tnode)   # 守护光环减伤波纹（被动触发微特效）
					if attacker >= 0 and st.units.has(attacker):
						_stats["damage"][st.units[attacker].owner] += amt
				elif amt == 0:
					_fx.play("miss")
					_fx.float_text(self, rest, I18n.t("未命中"), Color(0.75, 0.80, 0.86), _ui_font, k)
			"charged":
				_fx.play("charge")
				var cnode: Node3D = _pieces.get(int(ev["unit"]))
				if cnode != null:
					_fx.float_text(self, cnode.get_meta(&"rest", cnode.position),
						"+%d ○" % int(ev["amount"]), TITLE_VIOLET, _ui_font, k)
			"skill":
				var sid := str(ev.get("skill", ""))
				_fx.play(SKILL_SFX.get(sid, "skill"))
				# 技能专属动画：范围技能圈扩散 / 召唤闪光
				var sunit: Node3D = _pieces.get(int(ev.get("unit", -1)))
				if sunit != null:
					var spos: Vector3 = sunit.get_meta(&"rest", sunit.position)
					match sid:
						"treant_quake", "queen_guard_song", "queen_inspire_song", "lord_roar", "sword_guard":
							_fx.ring_expand(self, spos, _skill_ring_color(sid), 1.8)
						"druid_summon", "factory_produce", "prince_mirror":
							_fx.summon_flash(self, spos, _skill_ring_color(sid))
			"died":
				_fx.play("explode")
				var ko := int(ev.get("killer_owner", -1))
				if ko >= 0 and ko < 2:
					_stats["kills"][ko] += 1
				var dnode: Node3D = _pieces.get(int(ev.get("target", -1)))
				if dnode != null:
					_fx.burst(self, dnode.get_meta(&"rest", dnode.position), Color(1.0, 0.5, 0.15), 10, 1.2)
			"turn_end":
				_fx.play("turn")


func _lunge_at(attacker_id: int, target_id: int) -> void:
	var a: Node3D = _pieces.get(attacker_id)
	var t: Node3D = _pieces.get(target_id)
	if a == null or t == null:
		return
	_fx.lunge(a, a.get_meta(&"rest", a.position), t.get_meta(&"rest", t.position))


## 左下角的 3D 六面骰：N 颗骰子旋转多圈 + 抛起约 0.6 秒，停在「结果面朝上」。
## 结果即 `dice`（动作层已用确定性 RNG 掷出并据此结算），动画只展示它，二者天然一致。
func _show_dice(_unit_id: int, dice: Array) -> void:
	if _dice_root == null or dice.is_empty():
		return
	_clear_dice_views()
	_dice_tex.visible = true
	_dice_tex.modulate.a = 1.0

	var faces: Array = []
	for d in dice:
		faces.append(int(d))

	# 结果面朝向相机（正俯视：结果面朝上 +Y，玩家从顶部看到结果面颜色）
	var cam_dir: Vector3 = Vector3.UP

	# 表现层随机只用于「起手姿态 + 骰盘散布位置」，最终结果 faces[i] 是规则 RNG 定的，不影响结算。
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var n := faces.size()
	# 虚拟骰盘：4 行 × 3 列 = 12 个固定位置（无材质、无边框），从中随机选 n 个显示
	var slots: Array = []
	for row in 4:
		for col in 3:
			slots.append(Vector3((col - 1) * 1.4, 0.0, (row - 1.5) * 1.4))
	# Fisher-Yates 洗牌，取前 n 个
	for i in range(slots.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Vector3 = slots[i]
		slots[i] = slots[j]
		slots[j] = tmp

	for i in n:
		var die: Node3D = Die3D.new()
		die.position = slots[i]
		_dice_root.add_child(die)
		_dice_views.append(die)

		var target: Vector3 = die.result_rotation(faces[i], cam_dir)   # 结果面朝向相机（弧度）
		if not _fx.animations:
			die.rotation = target   # 无动画：直接停结果面
			continue

		# 随机起手姿态 → 旋转到结果面朝向相机。
		# 增量必须都是 TAU 的整数倍（整圈），否则会改变最终朝向（曾用 TAU*1.5 让骰子绕 Y 多转 180°，结果朝向玩家的面变成了对面、颜色和日志对不上）。
		die.rotation = Vector3(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU))
		var spin := die.create_tween()
		spin.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		spin.tween_property(die, "rotation", target + Vector3(TAU * 2.0, TAU * 2.0, 0.0), 0.6)

		# 抛起再落下（0.6s）
		var bounce := die.create_tween()
		bounce.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		bounce.tween_property(die, "position:y", 0.45, 0.3)
		bounce.set_ease(Tween.EASE_IN)
		bounce.tween_property(die, "position:y", 0.0, 0.3)

	# 不再自动淡出：骰子保留到玩家执行下一个行动时才清除（见 _submit 开头 _clear_dice_views）。


## 清掉骰子视口里所有骰子（下一次掷骰或淡出结束时调用）。
func _clear_dice_views() -> void:
	for die in _dice_views:
		if is_instance_valid(die):
			die.queue_free()
	_dice_views.clear()
	if _dice_tex != null:
		_dice_tex.visible = false


func _after_action() -> void:
	_sync_pieces()
	if _game != null and _game.state.game_over and not _result_shown:
		_result_shown = true
		if _tut_active and _tut_stage == 1:
			_tut_start_stage2()   # 第一关胜利 → 第二关（不弹结算）
			return
		if _tut_active:
			_tut_end()   # 第二关胜利：教程完成
		_show_result_later()
	if _odds_panel != null:
		_odds_panel.visible = false
	# 单位可能阵亡：选中失效就清掉
	if _selected >= 0 and not _game.state.units.has(_selected):
		_selected = -1
		_selection_cache = {}
		_clear_skill_buttons()
	if _inspected_id >= 0 and not _game.state.units.has(_inspected_id):
		_inspected_id = -1
	_clear_highlights()
	if _selected >= 0:
		_select(_selected)
	else:
		_refresh_hud()
		_refresh_sel_card()
	# 魔力法球：攻击命中后若有法师待抵消，弹出响应（人类）或 AI 自动抵消
	if _game != null and not _game.state.pending_block.is_empty() and not _ai_running:
		_prompt_block()
	# 魔力激荡：攻击命中后若攻击方待选 surge，弹出响应（人类）或 AI 自动追加
	if _game != null and not _game.state.pending_surge.is_empty() and not _ai_running:
		_prompt_surge()


## 魔力法球响应：法师方是人类则弹窗选抵消，是 AI 则自动抵消。
func _prompt_block() -> void:
	var head: Dictionary = _game.state.pending_block[0] as Dictionary
	var uid := int(head.get("unit_id", -1))
	var inst = _game.state.units.get(uid)
	if inst == null:
		return
	if _ai_enabled and inst.owner == AI_PLAYER:
		_ai_auto_block()
	elif _game_mode == "online" and inst.owner != _net_my_seat:
		return   # 联机：抵消窗口只弹给法师主人，攻击方不弹
	else:
		_show_block_buttons(uid)


## AI 法师被攻击后：消耗○抵消到不亏（优先保住血量）。
func _ai_auto_block() -> void:
	var head: Dictionary = _game.state.pending_block[0] as Dictionary
	var uid := int(head.get("unit_id", -1))
	var inst = _game.state.units.get(uid)
	if inst == null:
		return
	var amount := mini(inst.charges, int(head.get("damage", 0)))
	_do_block(amount)


## 弹窗让法师方选消耗几个○抵消。
func _show_block_buttons(uid: int) -> void:
	var head: Dictionary = _game.state.pending_block[0] as Dictionary
	var damage := int(head.get("damage", 0))
	var inst = _game.state.units.get(uid)
	var cap := mini(inst.charges, damage)
	_clear_skill_buttons()
	var none := _make_ghost_button("不抵消")
	none.custom_minimum_size = Vector2(72, 44)
	none.add_theme_font_size_override("font_size", 14)
	none.pressed.connect(_do_block.bind(0))
	_skill_panel.add_child(none)
	for n in range(1, cap + 1):
		var b := _make_ghost_button("○×%d" % n)
		b.custom_minimum_size = Vector2(64, 44)
		b.add_theme_font_size_override("font_size", 14)
		b.pressed.connect(_do_block.bind(n))
		_skill_panel.add_child(b)
	_set_hint("「魔力法球」：受到 %d 点伤害，消耗几个○抵消？", [damage])
	_hint_label.visible = true


## 提交抵消动作。
func _do_block(amount: int) -> void:
	if _game == null or _game.state.pending_block.is_empty():
		return
	var uid := int((_game.state.pending_block[0] as Dictionary).get("unit_id", -1))
	_submit({"type": "block", "actor": uid, "args": {"amount": amount}})


## 魔力激荡：攻击命中后，决定谁来选 surge（AI 自动 / 联机对方不弹 / 本地玩家弹窗）。
func _prompt_surge() -> void:
	var ps: Dictionary = _game.state.pending_surge
	var uid := int(ps.get("attacker_id", -1))
	var inst = _game.state.units.get(uid)
	if inst == null:
		return
	if _ai_enabled and inst.owner == AI_PLAYER:
		_ai_auto_surge()
	elif _game_mode == "online" and inst.owner != _net_my_seat:
		return   # 联机：surge 窗口只弹给攻击方本人
	else:
		_show_surge_buttons()


## AI 法师攻击命中后：有○就追加（尽量打满）。
func _ai_auto_surge() -> void:
	var ps: Dictionary = _game.state.pending_surge
	var uid := int(ps.get("attacker_id", -1))
	var inst = _game.state.units.get(uid)
	if inst == null:
		return
	_do_surge(mini(inst.charges, 3))


## 女王之怒：技能栏末尾加「分配○」按钮。
func _add_distribute_button() -> void:
	var b := Button.new()
	_register_i18n_text(b, "分配○")
	b.custom_minimum_size = Vector2(128, 52)
	_style_skill_button(b)
	b.pressed.connect(_start_distribute)
	_skill_panel.add_child(b)


## 进入「分配○」选目标状态：高亮 3 格内己方单位。
func _start_distribute() -> void:
	_pending_distribute = true
	_pending_distribute_target = -1
	_set_hint("「女王之怒」：点一个 3 格内己方单位分配○（右键/ESC 取消）")
	_hint_label.visible = true
	_clear_highlights_preserve_select()
	var u = _game.state.units[_selected]
	for other in _game.state.units.values():
		if other.owner == u.owner and other.id != u.id and other.is_alive() \
				and HexGrid.distance(u.position, other.position) <= 3:
			_set_tile(other.position, _mat_move)


## 点格解析：合法己方单位 → 弹数量；否则取消。
func _resolve_distribute(cell: Vector2i) -> void:
	var uid := _piece_at(cell)
	var u = _game.state.units[_selected]
	if uid >= 0 and _game.state.units[uid].owner == u.owner and uid != _selected \
			and HexGrid.distance(u.position, cell) <= 3:
		_pending_distribute_target = uid
		_show_distribute_amount()
	else:
		_cancel_distribute()


## 弹窗选分配几个○。
func _show_distribute_amount() -> void:
	var u = _game.state.units[_selected]
	_clear_skill_buttons()
	for n in range(1, u.charges + 1):
		var b := _make_ghost_button("○×%d" % n)
		b.custom_minimum_size = Vector2(64, 44)
		b.add_theme_font_size_override("font_size", 14)
		b.pressed.connect(_do_distribute.bind(n))
		_skill_panel.add_child(b)
	var cancel := _make_ghost_button(I18n.t("取消"))
	cancel.custom_minimum_size = Vector2(64, 44)
	cancel.add_theme_font_size_override("font_size", 14)
	cancel.pressed.connect(_cancel_distribute)
	_skill_panel.add_child(cancel)
	_set_hint("选分配几个○给目标")
	_hint_label.visible = true


## 提交 distribute 动作。
func _do_distribute(n: int) -> void:
	var target := _pending_distribute_target
	_pending_distribute = false
	_pending_distribute_target = -1
	_submit({"type": "distribute", "actor": _selected, "target": target, "args": {"amount": n}})


## 取消分配○。
func _cancel_distribute() -> void:
	_pending_distribute = false
	_pending_distribute_target = -1
	_select(_selected)


## 撤销：pop 撤销栈最近一项，恢复到动作前（快照含 rng_state，撤销后重复攻击骰子结果不变）。
func _on_undo() -> void:
	if _game_mode == "online":
		return   # 联机不能撤销：本地回退不会同步到对端
	if _game == null or _phase != PHASE_BATTLE or _ai_running or _undo_stack.is_empty():
		return
	if _game.state.game_over:
		return   # 终局后不可撤销：结算面板已出 / 将出，恢复进行中的对局会让结算状态与对局脱节
	var frame: Dictionary = _undo_stack.pop_back()
	_game = Game.from_snapshot(frame["snapshot"])
	_log_history = (frame["log"] as Array).duplicate()
	_apply_log_text()
	# 重置选中与输入状态
	_reset_input_state()
	_clear_highlights()
	_clear_skill_buttons()
	# 刷新表现层（撤销可能改变单位集合——召唤 / 阵亡）
	_rebuild_pieces()
	_refresh_hud()
	_refresh_sel_card()
	_refresh_info_labels()
	_refresh_unit_card()
	_log("↶ 已撤销上一步。")


func _on_surrender() -> void:
	if _game == null or _phase != PHASE_BATTLE or _game.state.game_over:
		return
	_menu_panel.visible = false
	var p: int = _net_my_seat if _game_mode == "online" else _game.state.current_player
	_submit({"type": "surrender", "player": p})


func _on_end_turn() -> void:
	if _game == null or _phase != PHASE_BATTLE or _ai_running:
		return
	if not _tut_allow("end_turn"):
		_tut_hint_locked("end_turn")
		return
	_pending_skill = ""
	_pending_input = ""
	_submit({"type": "end_turn"})
	_selected = -1
	_inspected_id = -1
	_selection_cache = {}
	_clear_highlights()
	_clear_skill_buttons()
	# 热座：结束回合后镜头转到下一玩家身后（否则下一玩家面对反过来的棋盘，几乎没法操作）
	if _game_mode == "hotseat" and _game != null and not _game.state.game_over:
		_orient_camera_for_seat(_game.state.current_player)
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
	var me: WeakRef = weakref(self)   # await 期间场景可能被释放（测试 / 返回标题重开）：续跑前先确认还活着
	var guard := 0
	var attacks_this_turn := 0   # 教程放水：本回合 AI 攻击次数（每回合最多 1 次）
	while guard < BattleAI.MAX_ACTIONS_PER_TURN:
		guard += 1
		if _game == null or _game.state.game_over:
			break
		if _game.state.current_player != AI_PLAYER:
			break
		if not _game.state.pending_block.is_empty():
			break   # 有法师待抵消响应，暂停 AI，等人类选抵消
		if not _game.state.pending_surge.is_empty():
			# 魔力激荡：AI 攻击命中后自动追加伤害（有○就追加，无 AP 就跳过）
			var ps: Dictionary = _game.state.pending_surge
			var uid := int(ps.get("attacker_id", -1))
			var inst = _game.state.units.get(uid)
			if inst != null:
				var amount := mini(inst.charges, 3)
				var sa := {"type": "surge", "actor": uid, "args": {"amount": amount},
					"seq": _game.state.next_seq, "player": AI_PLAYER}
				var sr: Dictionary = _game.apply(sa)
				if sr["ok"]:
					_log_events(sr["events"])
					_play_events(sr["events"])
				else:
					var sk := {"type": "skip_surge", "actor": uid, "seq": _game.state.next_seq, "player": AI_PLAYER}
					var skr := _game.apply(sk)
					if skr["ok"]:
						_play_events(skr["events"])
			await get_tree().process_frame
			if me.get_ref() == null:
				return
			continue
		_clear_dice_views()   # AI 执行新动作：清掉上一轮掷骰留下的骰子
		# 教程放水：AI 照常移动/放技能，但每回合最多攻击一次（攻击过 1 次后只移动）
		var allow_attack := (not _tut_active) or attacks_this_turn < 1
		var a: Dictionary = BattleAI.next_action(_game, -1, allow_attack)
		if a.is_empty():
			break
		if str(a.get("type", "")) == "attack":
			attacks_this_turn += 1
		a["seq"] = _game.state.next_seq
		a["player"] = AI_PLAYER
		var r: Dictionary = _game.apply(a)
		if not r["ok"]:
			# AI 与动作层口径不一致是缺陷，不重试，直接把回合交还
			_log_args_bi("AI 动作被拒：%s", [_error_text(str(r["error"]), "zh")], [_error_text(str(r["error"]), "en")])
			# 兜底：改发 end_turn，否则 current_player 仍是 AI，对局永久卡死
			var fb: Dictionary = {"type": "end_turn", "seq": _game.state.next_seq, "player": AI_PLAYER}
			var fr: Dictionary = _game.apply(fb)
			if fr["ok"]:
				_play_events(fr["events"])
			break
		_log_events(r["events"])
		_play_events(r["events"])
		_after_action()
		var done: bool = str(a["type"]) == "end_turn" or _game.state.game_over
		if done:
			break
		if _ai_step_delay > 0.0:
			await get_tree().create_timer(_ai_step_delay).timeout
		else:
			await get_tree().process_frame
		if me.get_ref() == null:
			return
	_ai_running = false
	_after_action()


# ---------------------------------------------------------------- 叠加层：骰面条 / 命中率 / 结算

func _build_overlays() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)

	# 3D 骰子：独立 SubViewport 渲染（透明背景），左下角 TextureRect 显示。
	# 骰子容器 _dice_root 在视口内，_show_dice 往里面放 Die3D 并驱动旋转动画。
	_dice_viewport = SubViewport.new()
	_dice_viewport.transparent_bg = true
	_dice_viewport.size = Vector2i(190, 250)   # 4 行 3 列骰盘，留足旋转/抛起余量，避免被视口边界裁剪
	_dice_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_dice_viewport.msaa_3d = Viewport.MSAA_2X
	_dice_viewport.own_world_3d = true   # 独立 3D 世界：骰子光照只由本视口内的灯/环境提供
	add_child(_dice_viewport)

	_dice_root = Node3D.new()
	_dice_root.name = "DiceRoot"
	_dice_viewport.add_child(_dice_root)

	# 虚拟骰盘：无材质、无可见边框，只是 3×3 固定位置（见 _show_dice 的 9 格槽位）
	var dice_cam := Camera3D.new()
	dice_cam.fov = 35.0
	dice_cam.position = Vector3(0, 11.0, 0.0)   # 正俯视：从桌面顶部垂直往下看，骰子平铺无纵深
	dice_cam.current = true   # SubViewport 必须有 current 相机，否则黑屏
	_dice_viewport.add_child(dice_cam)
	dice_cam.look_at(Vector3.ZERO, Vector3.FORWARD)   # 加入树后再 look_at（up 用 FORWARD 避免正俯视 gimbal lock）

	# 主光（斜上方）+ 补光（背阴面），让骰子有立方体立体感
	var dice_light := DirectionalLight3D.new()
	dice_light.rotation_degrees = Vector3(-48, -32, 0)
	dice_light.light_energy = 1.1
	_dice_viewport.add_child(dice_light)
	var dice_ambient := DirectionalLight3D.new()
	dice_ambient.rotation_degrees = Vector3(50, 150, 0)
	dice_ambient.light_energy = 0.45
	_dice_viewport.add_child(dice_ambient)

	# 环境光兜底：方向灯照不到的面也有基础亮度，骰子不至于黑成一片
	var dice_env := WorldEnvironment.new()
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.63, 0.68)
	env.ambient_light_energy = 0.6
	dice_env.environment = env
	_dice_viewport.add_child(dice_env)

	# 左下角贴图：显示骰子视口
	_dice_tex = TextureRect.new()
	_dice_tex.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_dice_tex.grow_horizontal = Control.GROW_DIRECTION_END
	_dice_tex.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dice_tex.offset_left = 70.0
	_dice_tex.offset_right = 260.0   # 70 + 190 宽
	_dice_tex.offset_top = -420.0
	_dice_tex.offset_bottom = -170.0
	_dice_tex.custom_minimum_size = Vector2(190, 250)
	_dice_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_dice_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_dice_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dice_tex.texture = _dice_viewport.get_texture()
	_dice_tex.visible = false
	layer.add_child(_dice_tex)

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
	again.custom_minimum_size = Vector2(120, 44)
	again.pressed.connect(func() -> void:
		_result_hide()
		_start_new_game())
	row.add_child(again)
	var look := _make_ghost_button("查看棋盘")
	look.custom_minimum_size = Vector2(110, 44)
	look.pressed.connect(_result_hide)
	row.add_child(look)
	var home := _make_ghost_button("返回标题")
	home.custom_minimum_size = Vector2(110, 44)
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
## 注意：等 1.1 秒期间场景可能被释放（测试 / 返回标题重开场景）——续跑时不能碰已释放的节点。
func _show_result_later() -> void:
	var g = _game
	if _fx.animations:
		var me: WeakRef = weakref(self)
		await get_tree().create_timer(1.1).timeout
		if me.get_ref() == null:
			return
	if _game != g or _phase != PHASE_BATTLE:
		return
	_show_result()


func _show_result() -> void:
	if _game == null or not _game.state.game_over:
		return
	var st: BattleState = _game.state
	var winner: int = st.winner
	var human_win: bool = winner == 0
	if _game_mode == "online":
		human_win = winner == _net_my_seat   # 联机：按自己的座位判断胜负
	_style_accent_button_all_result()
	_result_title.remove_theme_color_override("font_color")   # 跨局不残留上一局的胜负配色
	if winner < 0:
		_tr(_result_title, "平局")
		_tr(_result_sub, "双方主将同时倒下")
	elif st.surrendered >= 0:
		# 投降导致的对局结束：投降方看「你已投降」，对手看「对方已投降」
		var i_surrendered: bool = (st.surrendered == _net_my_seat) if _game_mode == "online" else (st.surrendered == 0)
		_tr(_result_title, "你已投降" if i_surrendered else "对方已投降")
		_result_title.add_theme_color_override("font_color", Color(0.90, 0.42, 0.38) if i_surrendered else TITLE_GOLD)
		_result_sub.text = ""
	elif _game_mode == "online":
		_tr(_result_title, "胜利" if human_win else "失败")
		_result_title.add_theme_color_override("font_color", TITLE_GOLD if human_win else Color(0.90, 0.42, 0.38))
		_tr(_result_sub, "")
	elif _ai_enabled:
		_tr(_result_title, "胜利" if human_win else "失败")
		_result_title.add_theme_color_override("font_color", TITLE_GOLD if human_win else Color(0.90, 0.42, 0.38))
		var wr: String = _race_name(_my_race) if human_win else _race_name(_enemy_race())
		_tr(_result_sub, "%s获胜 · 敌方主将已阵亡" if human_win else "%s获胜 · 己方主将已阵亡", [wr])
	else:
		_tr(_result_title, "玩家 %d 获胜", [winner + 1])
		_tr(_result_sub, "")
	var alive := [0, 0]
	for id in st.units.keys():
		var o: int = st.units[id].owner
		if o >= 0 and o < 2:
			alive[o] += 1
	_tr(_result_stats, "共 %d 回合 · 种子 %06d\n己方  造成伤害 %d · 击杀 %d · 发动攻击 %d 次 · 存活 %d\n敌方  造成伤害 %d · 击杀 %d · 发动攻击 %d 次 · 存活 %d", [
		st.turn_number, _seed,
		_stats["damage"][0], _stats["kills"][0], _stats["attacks"][0], alive[0],
		_stats["damage"][1], _stats["kills"][1], _stats["attacks"][1], alive[1]])
	_result_layer.visible = true
	_fx.stop_music(1.0)
	_fx.play("win" if (human_win or winner < 0) else "lose")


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
	_odds_label.text = I18n.t("攻击 %s\n%s") % [I18n.t(str(_names.get(tid, "单位"))), Narrator.odds_text(odds)]
	_odds_panel.visible = true
	var vp := get_viewport().get_visible_rect().size
	_odds_panel.reset_size()
	var pos := screen_pos + Vector2(18.0, 18.0)
	pos.x = minf(pos.x, vp.x - _odds_panel.size.x - 8.0)
	pos.y = minf(pos.y, vp.y - _odds_panel.size.y - 8.0)
	_odds_panel.position = pos


func _toggle_sound() -> void:
	_fx.muted = not _fx.muted
	if _sound_toggle != null:
		_sound_toggle.set_pressed_no_signal(not _fx.muted)
	_save_settings()
	if not _fx.muted:
		_fx.play("click")
