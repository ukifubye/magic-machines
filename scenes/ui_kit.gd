extends RefCounted
class_name UiKit
## 界面小工具：配色常量 + 标签 / 间距 / 小标题分隔线。无状态、不碰场景树以外的任何东西。
## 从 main.gd 拆出（2026-12-17），标题画面与战斗 HUD 共用。

const TITLE_CYAN := Color(0.435, 0.831, 0.909)      # #6fd4e8 机械龙族
const TITLE_GOLD := Color(0.902, 0.769, 0.463)      # #e6c476 魔法精灵族
const TITLE_VIOLET := Color(0.706, 0.541, 0.910)    # #b48ae8 晶石魔力
const TITLE_TEXT := Color(0.914, 0.945, 0.969)      # #e9f1f7 主文字
const TITLE_TEXT_DIM := Color(0.596, 0.651, 0.714)  # #98a6b6 次级文字
const TITLE_TEXT_FAINT := Color(0.478, 0.533, 0.596) # #7a8898 弱文字


## 加粗字体（按钮/强调文字用）：基于项目 CJK 字体做 FontVariation 加粗，黑底上更醒目。
static func bold_font() -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = load("res://assets/fonts/CJK.ttf")
	fv.variation_embolden = 0.6
	return fv


## 标题界面统一的小标签：居中 + 可选暗色投影，统一走主题字号。
## 文案登记：源文在 I18n.EN 表里的，记下 i18n_key 并按当前语言翻译
## （语言切换时 main._apply_language_tree 按 meta 重刷；没登记的按原样显示）。
static func label(text: String, size: int, color: Color, shadow: bool = true) -> Label:
	var l := Label.new()
	if I18n.has_en(text):
		l.set_meta("i18n_key", text)
	l.text = I18n.t(text)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if shadow:
		l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.5))
		l.add_theme_constant_override("shadow_offset_y", 2)
	return l


## 竖向占位（间距节奏用，不接受鼠标事件）。
static func vspace(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## 小标题两侧细线：—— 选 择 你 的 阵 营 ——
static func divider(text: String) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 3:
		if i == 1:
			hb.add_child(label(text, 13, TITLE_TEXT_DIM))
		else:
			var line := ColorRect.new()
			line.color = Color(0.32, 0.38, 0.47, 0.85)
			line.custom_minimum_size = Vector2(56, 1)
			line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hb.add_child(line)
	return hb
