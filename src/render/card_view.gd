extends Control
class_name CardView
## 侧边栏单位卡牌：贴原卡面图（360×504）。
##
## 中文模式：只贴原图（卡面上的中文原样，一字不动）。
## 英文模式：原图之上覆盖——
##   · 名称区（卡片顶部横条）：原卡名称区底色（按卡取样，不透明）+ 英文单位名居中，
##     宽度 = 整卡宽度，名字太长逐级缩字号（30 → 13），不会撑出卡外；
##   · 规则区（蓝分隔线以下）：白色不透明底 + 彩色 △/★ 小标题（蓝 / 红，同原卡配色）
##     + 英文规则正文；字号 15 → 12 逐级缩小，仍放不下就向下扩卡（最多 MAX_EXTRA 像素，
##     白色不透明底一直延续到新卡底，左右边框线也续上）。
##
## 尺寸：控件宽度固定 252（360 的 0.7 倍），高度随扩卡自适应（card_height()）。
## 所有排版都在 360 宽的「卡面坐标」里算，绘制时 draw_set_transform 统一缩放。

const CARD_W := 360.0
const CARD_H := 504.0
const MAX_EXTRA := 60.0
const VIEW_W := 252.0

## 名称区可覆盖矩形：左右各留 1.5px 蓝色边框、上方留 2px 边框；y=54 起是插画，不能碰
const NAME_RECT := Rect2(1.5, 2.0, 357.0, 51.0)
const NAME_PAD_X := 16.0
const NAME_FONT_MAX := 30
const NAME_FONT_MIN := 13

## 规则区：蓝分隔线在 y 307–308，以下到卡底都是白底
const RULES_TOP := 309.0
const RULES_PAD_X := 14.0
const RULES_PAD_TOP := 9.0
const RULES_PAD_BOTTOM := 10.0
const SKILL_GAP := 6.0
const BODY_FONT_MAX := 15
const BODY_FONT_MIN := 12

const COL_PASSIVE := Color8(72, 116, 203)   # 原卡 △ 特性标题的蓝
const COL_ACTIVE := Color8(192, 0, 0)       # 原卡 ★ 技能标题的红
const COL_BODY := Color8(0, 0, 0)
const COL_RULES_BG := Color8(255, 255, 255)
const COL_BORDER := Color8(72, 116, 203)

## 每张卡名称区的 [底色, 字色]，从原卡面扫描取样（卡片顶部 0–52 行 / 干净行 y=47）
const NAME_COLORS := {
	"mechanical_dragon_lord": [Color8(0, 0, 0), Color8(255, 255, 255)],
	"wind_pterosaur": [Color8(239, 148, 158), Color8(0, 0, 0)],
	"sword_armor_dragon": [Color8(172, 215, 142), Color8(0, 0, 0)],
	"space_portal": [Color8(145, 172, 224), Color8(0, 0, 0)],
	"heat_factory": [Color8(254, 217, 97), Color8(0, 0, 0)],
	"self_destruct_raptor": [Color8(254, 217, 97), Color8(0, 0, 0)],
	"vibranium_t_rex": [Color8(254, 217, 97), Color8(0, 0, 0)],
	"gatling_thunder_dragon": [Color8(145, 172, 224), Color8(0, 0, 0)],
	"elf_queen": [Color8(0, 0, 0), Color8(255, 255, 255)],
	"wood_elf_ranger": [Color8(172, 215, 142), Color8(0, 0, 0)],
	"high_elf_mage": [Color8(145, 172, 224), Color8(0, 0, 0)],
	"golden_treant": [Color8(254, 217, 97), Color8(0, 0, 0)],
	"elf_prince": [Color8(239, 148, 158), Color8(0, 0, 0)],
	"druid": [Color8(172, 215, 142), Color8(0, 0, 0)],
	"dark_elf_paladin": [Color8(254, 217, 97), Color8(0, 0, 0)],
	"wolf_spirit": [Color8(254, 217, 97), Color8(0, 0, 0)],
}

var _uid := ""
var _tex: Texture2D = null
var _en := false
var _card_h := CARD_H
var _name := ""
var _name_bg := Color(0, 0, 0)
var _name_fg := Color(1, 1, 1)
var _name_fs := NAME_FONT_MAX
var _body_fs := BODY_FONT_MAX
var _blocks: Array = []     # [{head, body, color}]
var _bold: Font = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	custom_minimum_size = Vector2(VIEW_W, round(CARD_H * VIEW_W / CARD_W))


## 显示某张卡：lang == "en" 时叠英文，否则只贴原图。
func show_card(uid: String, tex: Texture2D, lang: String) -> void:
	_uid = uid
	_tex = tex
	_en = lang == "en" and CardText.has_text(uid)
	_name = ""
	_blocks = []
	if _en:
		_build_en()
	_layout()
	queue_redraw()


## 当前卡高（卡面坐标 360×_card_h）——测试与布局用。
func card_height() -> float:
	return _card_h


func name_font_size() -> int:
	return _name_fs


func body_font_size() -> int:
	return _body_fs


## 卡面图来源（测试用）。
func texture_path() -> String:
	return _tex.resource_path if _tex != null else ""


func _build_en() -> void:
	var data: Dictionary = UnitData.get_unit(_uid)
	_name = I18n.t(str(data.get("name", "")))
	var cols: Array = NAME_COLORS.get(_uid, [Color(0, 0, 0), Color(1, 1, 1)])
	_name_bg = cols[0]
	_name_fg = cols[1]
	for e in CardText.lines(_uid):
		var mark := CardText.entry_mark(e)
		_blocks.append({
			"head": mark + " " + CardText.entry_title(e),
			"body": CardText.entry_body(e),
			"color": COL_ACTIVE if mark == CardText.MARK_ACTIVE else COL_PASSIVE,
		})


func _font() -> Font:
	return get_theme_default_font()


func _bold_font() -> Font:
	if _bold == null:
		var fv := FontVariation.new()
		fv.base_font = get_theme_default_font()
		fv.variation_embolden = 0.5
		_bold = fv
	return _bold


## 规则正文整块需要的高度（卡面坐标）。
func _body_h(fs: int) -> float:
	var f: Font = _font()
	var w := CARD_W - RULES_PAD_X * 2.0
	var h := 0.0
	for i in _blocks.size():
		if i > 0:
			h += SKILL_GAP
		var b: Dictionary = _blocks[i]
		h += _bold_font().get_height(fs)                                                        # 标题行
		h += f.get_multiline_string_size(str(b.body), HORIZONTAL_ALIGNMENT_LEFT, w, fs).y      # 正文
	return h


func _layout() -> void:
	_card_h = CARD_H
	_name_fs = NAME_FONT_MAX
	_body_fs = BODY_FONT_MAX
	if _en:
		var bf: Font = _bold_font()
		var avail_w := NAME_RECT.size.x - NAME_PAD_X * 2.0
		while _name_fs > NAME_FONT_MIN and bf.get_string_size(_name, HORIZONTAL_ALIGNMENT_LEFT, -1, _name_fs).x > avail_w:
			_name_fs -= 1
		var avail_h := CARD_H - RULES_TOP - RULES_PAD_TOP - RULES_PAD_BOTTOM
		while _body_fs > BODY_FONT_MIN and _body_h(_body_fs) > avail_h:
			_body_fs -= 1
		var need := _body_h(_body_fs)
		if need > avail_h:
			# 缩到最小字号仍放不下：才向下扩卡（封顶 MAX_EXTRA）
			_card_h = minf(CARD_H + MAX_EXTRA, RULES_TOP + RULES_PAD_TOP + need + RULES_PAD_BOTTOM)
	custom_minimum_size = Vector2(VIEW_W, ceil(_card_h * VIEW_W / CARD_W))


func _draw() -> void:
	if _tex == null:
		return
	var s := size.x / CARD_W
	if s <= 0.0:
		return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(s, s))
	draw_texture_rect(_tex, Rect2(0, 0, CARD_W, CARD_H), false)
	if not _en:
		return
	var bf: Font = _bold_font()
	var f: Font = _font()
	# ── 名称区：原卡底色 + 英文单位名（居中，撑不满整卡宽）
	draw_rect(NAME_RECT, _name_bg, true)
	var asc := bf.get_ascent(_name_fs)
	var desc := bf.get_descent(_name_fs)
	var base_y := NAME_RECT.position.y + (NAME_RECT.size.y - (asc + desc)) * 0.5 + asc
	draw_string(bf, Vector2(NAME_RECT.position.x, base_y), _name, HORIZONTAL_ALIGNMENT_CENTER, NAME_RECT.size.x, _name_fs, _name_fg)
	# ── 规则区：白底盖掉中文规则；扩出来的部分左右边框线续上
	draw_rect(Rect2(1.5, RULES_TOP, CARD_W - 3.0, _card_h - RULES_TOP), COL_RULES_BG, true)
	if _card_h > CARD_H + 0.01:
		draw_rect(Rect2(0.0, CARD_H, 1.5, _card_h - CARD_H), COL_BORDER, true)
		draw_rect(Rect2(CARD_W - 1.5, CARD_H, 1.5, _card_h - CARD_H), COL_BORDER, true)
		draw_rect(Rect2(0.0, RULES_TOP, 1.5, CARD_H - RULES_TOP), COL_BORDER, true)
		draw_rect(Rect2(CARD_W - 1.5, RULES_TOP, 1.5, CARD_H - RULES_TOP), COL_BORDER, true)
	# ── 技能/特性：彩色小标题 + 黑色正文
	var w := CARD_W - RULES_PAD_X * 2.0
	var y := RULES_TOP + RULES_PAD_TOP
	for i in _blocks.size():
		var b: Dictionary = _blocks[i]
		if i > 0:
			y += SKILL_GAP
		draw_string(bf, Vector2(RULES_PAD_X, y + bf.get_ascent(_body_fs)), str(b.head), HORIZONTAL_ALIGNMENT_LEFT, -1, _body_fs, b.color)
		y += bf.get_height(_body_fs)
		draw_multiline_string(f, Vector2(RULES_PAD_X, y + f.get_ascent(_body_fs)), str(b.body), HORIZONTAL_ALIGNMENT_LEFT, w, _body_fs, -1, COL_BODY)
		y += f.get_multiline_string_size(str(b.body), HORIZONTAL_ALIGNMENT_LEFT, w, _body_fs).y
