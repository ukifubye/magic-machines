extends Node
## 标题画面 + 玩法说明面板。从 main.gd 拆出（2026-12-17）。
##
## 只负责「画」：选阵营 / 打开玩法说明通过信号交还给主场景，这里不碰对局状态。
## 主场景用 `layer` / `panel` / `rules_panel` 控制显隐与淡入。

const UnitData = preload("res://src/core/unit_data.gd")
const UiKit = preload("res://scenes/ui_kit.gd")

signal faction_chosen(race_p0: String, race_p1: String, mode: String)
signal rules_toggled
signal fullscreen_toggled
signal quit_requested
signal settings_requested
signal load_requested
signal tutorial_requested

var layer: CanvasLayer
var panel: VBoxContainer
var rules_panel: PanelContainer
## 中文字体（主场景载入后赋值，标题字渐变用得到）。
var font: Font = null

var _ghost_factory: Callable
var _menu: PanelContainer = null    # hover 水晶展开的菜单
var _menu_box: VBoxContainer = null # 菜单按钮列表
var _crystal_hit: Control = null    # 水晶 hover 命中区
var _hint: Label = null             # 水晶下方常驻的「点击水晶开始游戏」提示
var _tagline: Label = null          # 世界观 tagline
var _rules_title: Label = null      # 玩法说明标题
var _rules_body: Label = null       # 玩法说明正文
var _lang_btn: Button = null        # 语言切换按钮
var _rules_btn: Button = null       # 玩法说明按钮
var _close_tween: Tween = null
var _menu_level := "main"           # main / mode / race
var _pending_mode := ""             # ai / hotseat / online
var _race_step := 0                 # 热座两轮：0=玩家1，1=玩家2
var _p0_race := ""                  # 玩家1（owner 0）的种族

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

func build(ghost_factory: Callable) -> void:
	_ghost_factory = ghost_factory
	layer = CanvasLayer.new()
	layer.layer = 10
	add_child(layer)

	# ① 背景：夜空渐变 + 三色氛围光 + 星点 + 暗角 + 底部 scrim（16:9 贴图，铺满裁切）
	var bg := TextureRect.new()
	bg.texture = load("res://assets/ui/title_bg.png")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bg)

	# ② 阵营氛围光：左冷青 / 右暖金，在立绘背后托出轮廓，把两侧「染」成各自阵营的色温
	_place_tex(layer, "res://assets/ui/glow_soft.png", Vector2(0.10, 0.80), 760.0, 760.0, Color(UiKit.TITLE_CYAN, 0.34))
	_place_tex(layer, "res://assets/ui/glow_soft.png", Vector2(0.90, 0.80), 760.0, 760.0, Color(UiKit.TITLE_GOLD, 0.28))

	# ③ 立绘（清理版贴图：去掉了脚下的灰白地面）：压暗 + 微色调，退到氛围层
	layer.add_child(_make_char("res://assets/ui/title_dragon.png", true, Color(0.78, 0.84, 0.93, 0.94)))
	layer.add_child(_make_char("res://assets/ui/title_elf.png", false, Color(0.86, 0.82, 0.78, 0.92)))

	# ④ 中央列：标题组 → 晶石组 → 选择组（VBox，用固定间隔控制节奏）
	panel = VBoxContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(panel)

	panel.add_child(_make_title_text())
	panel.add_child(UiKit.vspace(6))
	panel.add_child(_make_cn_title_text())
	# 世界观一句话：作为标题组的「副标 tagline」紧贴在标题下方（自上而下读：名字 → 讲什么 → 晶石 → 选边）
	panel.add_child(UiKit.vspace(8))
	_tagline = UiKit.label(
		I18n.t("时空裂隙开启，能源枯竭的机械龙族闯入精灵世界，\n争夺那能提供无限能源的魔法晶石。"),
		14, UiKit.TITLE_TEXT_DIM)
	panel.add_child(_tagline)

	# 晶石：即梦魔法水晶 + hover 展开菜单（水晶是「镇场」焦点，菜单从水晶下方展开）
	panel.add_child(UiKit.vspace(44))
	var gem_wrap := Control.new()
	gem_wrap.custom_minimum_size = Vector2(0, 150)
	gem_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gem_wrap.clip_contents = false
	panel.add_child(gem_wrap)

	var gem_h := 150.0
	var gem_w := gem_h * 3.0 / 4.0              # 112.5：即梦水晶 3:4
	var halo_side := gem_h * 260.0 / 128.0      # 304.7：光晕与晶石同比例
	var halo := _make_centered_tex("res://assets/ui/crystal_halo.png", halo_side, halo_side)
	halo.pivot_offset = Vector2(halo_side, halo_side) * 0.5
	# 晶石背后再垫一层柔光（bloom）：给焦点一点「在发光」的体积感，不抢形状
	var bloom := _make_centered_tex("res://assets/ui/glow_soft.png", 320.0, 320.0)
	bloom.modulate = Color(0.72, 0.84, 1.0, 0.42)
	gem_wrap.add_child(bloom)
	gem_wrap.add_child(halo)
	gem_wrap.add_child(_make_centered_tex("res://assets/ui/crystal.png", gem_w, gem_h))

	# 呼吸动画：scale 0.96↔1.04、透明度 0.8↔1.0，4s 一循环
	var breathe := halo.create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	breathe.tween_property(halo, "scale", Vector2(1.04, 1.04), 2.0).from(Vector2(0.96, 0.96))
	breathe.parallel().tween_property(halo, "modulate:a", 1.0, 2.0).from(0.8)
	breathe.tween_property(halo, "scale", Vector2(0.96, 0.96), 2.0)
	breathe.parallel().tween_property(halo, "modulate:a", 0.8, 2.0)

	# 水晶 hover 命中区：覆盖水晶 + 余量，鼠标移入展开菜单
	_crystal_hit = Control.new()
	_crystal_hit.mouse_filter = Control.MOUSE_FILTER_STOP
	_crystal_hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_crystal_hit.set_anchors_preset(Control.PRESET_CENTER)
	_crystal_hit.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crystal_hit.grow_vertical = Control.GROW_DIRECTION_BOTH
	_crystal_hit.offset_left = -80.0
	_crystal_hit.offset_right = 80.0
	_crystal_hit.offset_top = -90.0
	_crystal_hit.offset_bottom = 90.0
	_crystal_hit.mouse_entered.connect(_on_hub_enter)
	_crystal_hit.mouse_exited.connect(_schedule_menu_close)
	# 点击也能展开：触屏 / 触控板没有「悬停」，只靠 mouse_entered 的话手机上根本进不了游戏。
	_crystal_hit.gui_input.connect(_on_crystal_input)
	gem_wrap.add_child(_crystal_hit)

	# 常驻开始提示：菜单收起时一直可见（静态画面里看不出「悬停水晶才有菜单」），菜单展开后隐藏。
	_hint = UiKit.label(I18n.t("点击水晶开始游戏"), 15, UiKit.TITLE_TEXT)
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.offset_top = 6.0
	_hint.offset_bottom = 32.0
	_hint.offset_left = -140.0
	_hint.offset_right = 140.0
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gem_wrap.add_child(_hint)
	var pulse := _hint.create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse.tween_property(_hint, "modulate:a", 0.45, 1.1).from(1.0)
	pulse.tween_property(_hint, "modulate:a", 1.0, 1.1)

	# 菜单：深色卡片，从水晶下方展开（锚定 gem_wrap 顶部中心，offset_top 落到水晶下方）
	_menu = PanelContainer.new()
	_menu.set_anchors_preset(Control.PRESET_CENTER)
	_menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_menu.grow_vertical = Control.GROW_DIRECTION_BOTH
	_menu.offset_left = -205.0
	_menu.offset_right = 205.0
	_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu.mouse_entered.connect(_on_hub_enter)
	_menu.mouse_exited.connect(_schedule_menu_close)
	var mstyle := StyleBoxFlat.new()
	mstyle.bg_color = Color(0.05, 0.06, 0.09, 0.97)
	mstyle.border_color = Color(0.32, 0.38, 0.48, 0.85)
	mstyle.set_border_width_all(1)
	mstyle.set_corner_radius_all(10)
	mstyle.content_margin_left = 12.0
	mstyle.content_margin_right = 12.0
	mstyle.content_margin_top = 10.0
	mstyle.content_margin_bottom = 10.0
	_menu.add_theme_stylebox_override("panel", mstyle)
	_menu.visible = false
	_menu.modulate.a = 0.0
	gem_wrap.add_child(_menu)

	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 6)
	_menu.add_child(_menu_box)
	_refresh_menu()

	# ⑤ 次级工具条（右上角）：玩法说明。不属于「选阵营」的主决策路径，放角落、12px 弱色。
	#    快速模式不在这里 —— 它是开局布阵的选项，挪到布阵界面（见 _build_ui 里的 _quick_toggle）。
	var util := HBoxContainer.new()
	util.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	util.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	util.offset_left = -180.0
	util.offset_right = -16.0
	util.offset_top = 12.0
	util.offset_bottom = 44.0
	util.alignment = BoxContainer.ALIGNMENT_END
	util.add_theme_constant_override("separation", 8)
	layer.add_child(util)

	var fullscreen: Button = _ghost_factory.call("")
	fullscreen.icon = load("res://assets/ui/icon_fullscreen.png")
	fullscreen.expand_icon = false
	fullscreen.tooltip_text = I18n.t("全屏切换")
	fullscreen.custom_minimum_size = Vector2(44, 32)
	fullscreen.pressed.connect(fullscreen_toggled.emit)
	util.add_child(fullscreen)

	_rules_btn = _ghost_factory.call(I18n.t("玩法说明"))
	_rules_btn.pressed.connect(rules_toggled.emit)
	util.add_child(_rules_btn)

	var lang_btn: Button = _ghost_factory.call(_lang_label())
	lang_btn.custom_minimum_size = Vector2(44, 32)
	lang_btn.pressed.connect(_on_lang_toggle)
	util.add_child(lang_btn)
	_lang_btn = lang_btn
	I18n.on_lang_changed(_refresh_texts)

	# ⑥ 玩法说明面板（浮在标题之上）：深色底 + 细描边，压住背后的立绘保证正文可读
	rules_panel = PanelContainer.new()
	rules_panel.set_anchors_preset(Control.PRESET_CENTER)
	rules_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	rules_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.055, 0.075, 0.11, 0.96)
	psb.border_color = Color(0.30, 0.38, 0.48, 0.9)
	psb.set_border_width_all(1)
	psb.set_corner_radius_all(10)
	psb.content_margin_left = 28.0
	psb.content_margin_right = 28.0
	psb.content_margin_top = 20.0
	psb.content_margin_bottom = 20.0
	rules_panel.add_theme_stylebox_override("panel", psb)
	rules_panel.visible = false
	layer.add_child(rules_panel)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 10)
	rules_panel.add_child(rv)

	_rules_title = UiKit.label(I18n.t("玩法说明"), 24, UiKit.TITLE_TEXT)
	rv.add_child(_rules_title)

	_rules_body = Label.new()
	_rules_body.text = _rules_text()
	_rules_body.add_theme_font_size_override("font_size", 14)
	_rules_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rules_body.custom_minimum_size = Vector2(560, 0)
	rv.add_child(_rules_body)

	var close: Button = _ghost_factory.call(I18n.t("返回"))
	close.custom_minimum_size = Vector2(120, 44)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(rules_toggled.emit)
	rv.add_child(close)


## ── 语言切换 ────────────────────────────────────────────────

## 语言按钮文字：显示「点了会变成什么」（中文界面显示 EN，英文界面显示 中文）。
func _lang_label() -> String:
	return "中文" if I18n.is_en() else "EN"


func _on_lang_toggle() -> void:
	I18n.toggle_lang()


## 语言切换后刷新静态文本（菜单/种族是动态重建的，调 _refresh_menu()）。
func _refresh_texts() -> void:
	if _tagline != null:
		_tagline.text = I18n.t("时空裂隙开启，能源枯竭的机械龙族闯入精灵世界，\n争夺那能提供无限能源的魔法晶石。")
	if _hint != null:
		_hint.text = I18n.t("点击水晶开始游戏")
	if _rules_title != null:
		_rules_title.text = I18n.t("玩法说明")
	if _rules_body != null:
		_rules_body.text = _rules_text()
	if _rules_btn != null:
		_rules_btn.text = I18n.t("玩法说明")
	if _lang_btn != null:
		_lang_btn.text = _lang_label()
	_refresh_menu()


## ── 标题菜单：hover 水晶展开，层级 main → mode → race ─────────────────────────

func _refresh_menu() -> void:
	if _menu_box == null:
		return
	for c in _menu_box.get_children():
		c.queue_free()
	match _menu_level:
		"main":
			_menu_box.add_child(_menu_button(I18n.t("新手教程"), "", true, _on_tutorial))
			_menu_box.add_child(_menu_button(I18n.t("开始游戏"), "", true, _on_menu_new))
			_menu_box.add_child(_menu_button(I18n.t("载入游戏"), "", true, _on_menu_load))
			_menu_box.add_child(_menu_button(I18n.t("设置"), "", true, _on_menu_settings))
			_menu_box.add_child(_menu_button(I18n.t("退出游戏"), "", true, _on_menu_quit))
		"mode":
			_menu_box.add_child(_menu_button(I18n.t("人机模式"), "", true, _on_mode_pick.bind("ai"), "res://assets/ui/icon_ai.png"))
			_menu_box.add_child(_menu_button(I18n.t("热座模式"), "", true, _on_mode_pick.bind("hotseat"), "res://assets/ui/icon_hotseat.png"))
			_menu_box.add_child(_menu_button(I18n.t("联机模式"), "", true, _on_mode_pick.bind("online"), "res://assets/ui/icon_online.png"))
			_menu_box.add_child(_menu_button(I18n.t("‹ 返回"), "", true, _on_menu_back))
		"race":
			_menu_box.add_child(_race_row())
			_menu_box.add_child(_menu_button(I18n.t("‹ 返回"), "", true, _on_menu_back))


func _on_menu_new() -> void:
	_menu_level = "mode"
	_refresh_menu()


func _on_mode_pick(mode: String) -> void:
	_pending_mode = mode
	_race_step = 0
	_p0_race = ""
	_menu_level = "race"
	_refresh_menu()


func _on_tutorial() -> void:
	tutorial_requested.emit()


func _on_menu_back() -> void:
	if _menu_level == "mode":
		_menu_level = "main"
	elif _menu_level == "race":
		_menu_level = "mode"
	_refresh_menu()


## 从战斗返回标题时重置菜单层级到「主菜单」（别停在种族/模式选择）。
func reset_menu() -> void:
	_menu_level = "main"
	_refresh_menu()
	if _menu != null:
		_menu.visible = false
		_menu.modulate.a = 0.0
	if _hint != null:
		_hint.visible = true


func _on_menu_placeholder() -> void:
	# 占位：载入 / 设置 / 联机 在后续里程碑补齐
	pass


func _on_menu_quit() -> void:
	quit_requested.emit()


func _on_menu_settings() -> void:
	settings_requested.emit()


func _on_menu_load() -> void:
	load_requested.emit()


func _on_hub_enter() -> void:
	if _close_tween != null and _close_tween.is_valid():
		_close_tween.kill()
	_set_menu_open(true)


func _schedule_menu_close() -> void:
	if _close_tween != null and _close_tween.is_valid():
		_close_tween.kill()
	_close_tween = create_tween()
	_close_tween.tween_interval(0.2)
	_close_tween.tween_callback(_do_close_check)


func _do_close_check() -> void:
	var mp := Vector2.ZERO
	if _menu != null:
		mp = _menu.get_viewport().get_mouse_position()
	var over_hit := _crystal_hit != null and _crystal_hit.get_global_rect().has_point(mp)
	var over_menu := _menu != null and _menu.visible and _menu.get_global_rect().has_point(mp)
	if not over_hit and not over_menu:
		_set_menu_open(false)


func _on_crystal_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_on_hub_enter()


func _set_menu_open(open: bool) -> void:
	if _menu == null:
		return
	if _hint != null and open:
		_hint.visible = false
	if open:
		_menu.visible = true
		var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		t.tween_property(_menu, "modulate:a", 1.0, 0.16)
	else:
		var t := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		t.tween_property(_menu, "modulate:a", 0.0, 0.12)
		t.tween_callback(func() -> void:
			_menu.visible = false
			if _hint != null:
				_hint.visible = true)


## 菜单通用按钮：主标 + 可选副标，深色卡片 + 晶石紫 hover。
func _menu_button(cn: String, sub: String, enabled: bool, cb: Callable, icon: String = "") -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(0, 40)
	b.disabled = not enabled
	# 行布局：图标（可选）在左，文字列在右
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 0.0
	row.offset_right = 0.0
	row.offset_top = 0.0
	row.offset_bottom = 0.0
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	if icon != "":
		var ic := TextureRect.new()
		ic.texture = load(icon)
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.custom_minimum_size = Vector2(26, 26)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic.modulate = Color(0.86, 0.90, 0.94) if enabled else Color(0.45, 0.48, 0.52)
		row.add_child(ic)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.add_child(box)
	var fg := Color(0.90, 0.93, 0.96) if enabled else Color(0.46, 0.49, 0.53)
	box.add_child(UiKit.label(cn, 18, fg))
	if sub != "":
		box.add_child(UiKit.label(sub, 13, Color(0.55, 0.58, 0.62)))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.03)
	sb.border_color = Color(0.40, 0.46, 0.55, 0.4)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	b.add_theme_stylebox_override("normal", sb)
	if enabled:
		var hov: StyleBoxFlat = sb.duplicate()
		hov.bg_color = Color(1, 1, 1, 0.09)
		hov.border_color = Color(UiKit.TITLE_VIOLET, 0.85)
		b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if enabled:
		b.pressed.connect(cb)
	_wire_hover_motion(b)
	return b


## 种族选择行：两个阵营按钮（复用原菱形 / 椭圆样式），确认后发 faction_chosen(race, mode)。
func _race_row() -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	# 选择者标题：热座两轮分别提示玩家 1 / 玩家 2
	var title := I18n.t("选择你的阵营")
	if _pending_mode == "hotseat":
		title = I18n.t("玩家 %d · 选择阵营") % (_race_step + 1)
	vb.add_child(UiKit.label(title, 14, UiKit.TITLE_TEXT_DIM))

	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 16)

	var dragon := _make_faction_button(I18n.t("机械龙族"), Vector2(170, 64),
		Color(0.87, 0.96, 0.98))
	dragon.add_theme_stylebox_override("normal", _btn_tex("res://assets/ui/btn_dragon.png"))
	dragon.add_theme_stylebox_override("hover", _btn_tex("res://assets/ui/btn_dragon_hover.png"))
	dragon.add_theme_stylebox_override("pressed", _btn_tex("res://assets/ui/btn_dragon_pressed.png"))
	dragon.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	dragon.pressed.connect(_on_race_pick.bind(UnitData.RACE_DRAGON))
	hb.add_child(dragon)

	var elf := _make_faction_button(I18n.t("魔法精灵族"), Vector2(170, 64),
		Color(0.97, 0.92, 0.81))
	var esb := StyleBoxFlat.new()
	esb.bg_color = Color(0.12, 0.16, 0.10, 0.96)
	esb.border_color = Color(0.54, 0.48, 0.24)
	esb.set_border_width_all(1)
	esb.set_corner_radius_all(24)
	esb.shadow_color = Color(UiKit.TITLE_GOLD, 0.16)
	esb.shadow_size = 12
	elf.add_theme_stylebox_override("normal", esb)
	var esb_h: StyleBoxFlat = esb.duplicate()
	esb_h.bg_color = Color(0.18, 0.24, 0.14, 0.98)
	esb_h.border_color = Color(0.90, 0.76, 0.44)
	esb_h.shadow_color = Color(UiKit.TITLE_GOLD, 0.42)
	esb_h.shadow_size = 18
	elf.add_theme_stylebox_override("hover", esb_h)
	var esb_p: StyleBoxFlat = esb.duplicate()
	esb_p.bg_color = Color(0.10, 0.13, 0.08, 0.98)
	esb_p.border_color = Color(0.70, 0.60, 0.34)
	esb_p.shadow_color = Color(UiKit.TITLE_GOLD, 0.10)
	elf.add_theme_stylebox_override("pressed", esb_p)
	elf.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	elf.pressed.connect(_on_race_pick.bind(UnitData.RACE_ELF))
	hb.add_child(elf)

	vb.add_child(hb)
	return vb


## 选种族：热座两轮（玩家1 → 玩家2）；人机/联机单轮。
func _on_race_pick(race: String) -> void:
	if _pending_mode == "hotseat":
		if _race_step == 0:
			_p0_race = race
			_race_step = 1
			_refresh_menu()
		else:
			faction_chosen.emit(_p0_race, race, "hotseat")
	else:
		faction_chosen.emit(race, "", _pending_mode)


## 标题字：逐字染成「冷青 → 近白 → 暖金」渐变（Label 只能单色；Label 着色器会按单个字形
## 平铺，所以用 BBCode 逐字上色最稳），加轻微暗色投影保证任何背景上可读。
func _make_title_text() -> RichTextLabel:
	var words := "Magic & Machines"
	var n := words.length()
	var mid := Color(0.93, 0.97, 0.99)
	var bb := "[center]"
	for i in n:
		var t := float(i) / float(max(n - 1, 1))
		var c := UiKit.TITLE_CYAN.lerp(mid, t / 0.46) if t < 0.46 else mid.lerp(UiKit.TITLE_GOLD, (t - 0.46) / 0.54)
		bb += "[color=#%s]%s[/color]" % [c.to_html(false), words[i]]
	bb += "[/center]"

	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.autowrap_mode = TextServer.AUTOWRAP_OFF
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if font != null:
		# 字重加粗（FontVariation.variation_embolden）：标题要像「游戏 Logo」，与按钮/副标拉开层级
		var fv := FontVariation.new()
		fv.base_font = font
		fv.variation_embolden = 0.55
		rt.add_theme_font_override("normal_font", fv)
	rt.add_theme_font_size_override("normal_font_size", 56)
	rt.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.55))
	rt.add_theme_constant_override("shadow_offset_x", 0)
	rt.add_theme_constant_override("shadow_offset_y", 3)
	rt.text = bb
	return rt


## 中文主标题：与英文同级 —— 字号接近、反向渐变（暖金→白→冷青），加粗 + 投影，形成对称呼应。
func _make_cn_title_text() -> RichTextLabel:
	var words := "机 械 魔 法 战 棋"
	var n := words.length()
	var mid := Color(0.95, 0.94, 0.90)
	var bb := "[center]"
	for i in n:
		var ch := words[i]
		if ch == " ":
			bb += " "
			continue
		var t := float(i) / float(max(n - 1, 1))
		# 暖金 → 白 → 冷青（与英文「冷青→白→暖金」反向，形成对称）
		var c := UiKit.TITLE_GOLD.lerp(mid, t / 0.5) if t < 0.5 else mid.lerp(UiKit.TITLE_CYAN, (t - 0.5) / 0.5)
		bb += "[color=#%s]%s[/color]" % [c.to_html(false), ch]
	bb += "[/center]"

	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.autowrap_mode = TextServer.AUTOWRAP_OFF
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if font != null:
		var fv := FontVariation.new()
		fv.base_font = font
		fv.variation_embolden = 0.55
		rt.add_theme_font_override("normal_font", fv)
	rt.add_theme_font_size_override("normal_font_size", 48)
	rt.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.55))
	rt.add_theme_constant_override("shadow_offset_x", 0)
	rt.add_theme_constant_override("shadow_offset_y", 2)
	rt.text = bb
	return rt


## 阵营按钮：中文主标 22px 单行，VBox 居中承载（点击落在按钮本身）。悬停统一加一点放大反馈。
func _make_faction_button(cn: String, min_size: Vector2, fg: Color) -> Button:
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
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	box.add_child(UiKit.label(cn, 22, fg))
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
	if I18n.is_en():
		return I18n.RULES_EN
	return """【目标】消灭对方主将（机械龙王 / 精灵女王）即可获胜。

【布阵】开始战斗前，把 6 个单位摆到己方亮起的部署格上，主将自动上场。

【行动】每回合你有 3 点行动点（AP）：
· 移动：选中己方单位 → 点绿色高亮格
· 攻击：选中己方单位 → 点红色高亮的敌人
· 技能：选中己方单位 → 点下方技能栏（★主动 / △被动）

【充能】消灭敌方单位 → 己方主将 +1○；回合结束站在中央魔法晶石格 +1○。
多数技能需要消耗 ○。

【回合】点右上「结束回合」换对方行动（对方由 AI 托管）。

【视角】滚轮缩放 · 右键/中键拖动或 WASD 平移 · 左键拖动旋转/俯仰（上下拖调俯仰）· Q/E 旋转 · Z/X 俯仰 · F 对焦选中 · R 复位 · M 静音。

【胜负】主将阵亡即输，消灭对方主将即赢。"""
