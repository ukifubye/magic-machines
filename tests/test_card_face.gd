extends SceneTree
## 卡面英文化回归测试：EN 模式下卡面用「不透明底色 + 英文」盖掉原卡中文，且不改卡宽。
## 运行：godot --headless --path . --script res://tests/test_card_face.gd
##
## 防四类回归：
##   ① 新单位加了卡面图但没补 CardText 英文文案 → 英文模式卡面又是中文；
##   ② 英文字号/扩卡逻辑失效 → 文字溢出卡外、或被裁掉；
##   ③ 名称区覆盖矩形碰到插画（y≥54 是插画起点）；
##   ④ 中文模式被英文覆盖（必须只贴原图）。

const MainScript = preload("res://scenes/main.gd")
const MainScene = preload("res://scenes/main.tscn")

var _pass := 0
var _fail := 0
var _failures: Array[String] = []
var _section := ""


func _initialize() -> void:
	_run()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_failures.append("[%s] %s" % [_section, msg])


func _has_cjk(s: String) -> bool:
	for ch in s:
		var c := ch.unicode_at(0)
		if c >= 0x4E00 and c <= 0x9FFF:
			return true
	return false


func _lum(c: Color) -> float:
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b


# ------------------------------------------------------------------ ① 文案表

func _texts() -> void:
	_section = "文案"
	var cards: Dictionary = MainScript.UNIT_CARDS
	_ok(CardText.EN.size() == cards.size(), "CardText 覆盖全部 %d 张卡面（实际 %d）" % [cards.size(), CardText.EN.size()])
	var bad_mark: Array = []
	var bad_title: Array = []
	var bad_body: Array = []
	var missing: Array = []
	for uid in cards:
		if not CardText.has_text(uid):
			missing.append(uid)
			continue
		var lines: Array = CardText.lines(uid)
		if lines.is_empty():
			bad_body.append(uid)
		for e in lines:
			var mark := CardText.entry_mark(e)
			if mark != CardText.MARK_PASSIVE and mark != CardText.MARK_ACTIVE:
				bad_mark.append("%s:%s" % [uid, mark])
			var title := str(e[1])
			var title_en := I18n.t(title)
			if not I18n.has_en(title) or _has_cjk(title_en) or title_en.strip_edges() == "":
				bad_title.append("%s:%s" % [uid, title])
			var body := str(e[2])
			if body.length() < 20 or _has_cjk(body) or not body.ends_with("."):
				bad_body.append("%s:%s" % [uid, title])
	_ok(missing.is_empty(), "每张卡面都有英文文案（缺 %s）" % str(missing))
	_ok(bad_mark.is_empty(), "标记只有 △ / ★（异常 %s）" % str(bad_mark))
	_ok(bad_title.is_empty(), "技能/特性名都有英文且无汉字（异常 %s）" % str(bad_title))
	_ok(bad_body.is_empty(), "英文正文非空、无汉字、以句号结尾（异常 %s）" % str(bad_body))


# ------------------------------------------------------------------ ② 版式约束

func _layout() -> void:
	_section = "版式"
	_ok(CardView.NAME_RECT.end.y <= 54.0, "名称区覆盖矩形不碰插画（底边 %.1f ≤ 54）" % CardView.NAME_RECT.end.y)
	_ok(CardView.RULES_TOP >= 309.0, "规则区顶边在分隔线（y 307–308）之下")
	_ok(CardView.NAME_RECT.position.x >= 1.0 and CardView.NAME_RECT.end.x <= CardView.CARD_W - 1.0, "名称区不盖左右边框")
	var cards: Dictionary = MainScript.UNIT_CARDS
	var view := CardView.new()
	root.add_child(view)
	var bad_size: Array = []
	var bad_fit: Array = []
	var bad_name: Array = []
	var bad_h: Array = []
	var body_min_used := 99
	for uid in cards:
		view.show_card(uid, load(str(cards[uid])), "en")
		if view.body_font_size() < CardView.BODY_FONT_MIN or view.body_font_size() > CardView.BODY_FONT_MAX:
			bad_size.append("%s=%d" % [uid, view.body_font_size()])
		body_min_used = mini(body_min_used, view.body_font_size())
		var h: float = view.card_height()
		if h < CardView.CARD_H - 0.01 or h > CardView.CARD_H + CardView.MAX_EXTRA + 0.01:
			bad_h.append("%s=%.0f" % [uid, h])
		# 文字块必须装得下（卡高 − 规则区顶 − 上下内边距）
		var room := h - CardView.RULES_TOP - CardView.RULES_PAD_TOP - CardView.RULES_PAD_BOTTOM
		if view._body_h(view.body_font_size()) > room + 0.5:
			bad_fit.append("%s need=%.0f room=%.0f" % [uid, view._body_h(view.body_font_size()), room])
		# 名称宽度：字号已收到放得下，且字号不小于下限
		var name_w: float = view._bold_font().get_string_size(view._name, HORIZONTAL_ALIGNMENT_LEFT, -1, view.name_font_size()).x
		if name_w > CardView.NAME_RECT.size.x - CardView.NAME_PAD_X * 2.0 + 0.5:
			bad_name.append("%s %.0fpx" % [uid, name_w])
		if view.name_font_size() < CardView.NAME_FONT_MIN:
			bad_name.append("%s fs=%d" % [uid, view.name_font_size()])
		# 英文模式必须真的叠了字
		if not view._en or view._blocks.is_empty() or view._name == "":
			bad_name.append("%s 没叠英文" % uid)
	_ok(bad_size.is_empty(), "正文字号落在 %d–%d 之间（异常 %s；最小用到 %d）" % [CardView.BODY_FONT_MIN, CardView.BODY_FONT_MAX, str(bad_size), body_min_used])
	_ok(bad_fit.is_empty(), "英文正文装得下（异常 %s）" % str(bad_fit))
	_ok(bad_name.is_empty(), "名称字号收得住、英文确实叠上了（异常 %s）" % str(bad_name))
	_ok(bad_h.is_empty(), "卡高 504 ± 最多扩 %d px（异常 %s）" % [int(CardView.MAX_EXTRA), str(bad_h)])
	# 中文模式：只贴原图，不叠字、不扩高
	var zh_bad: Array = []
	for uid in cards:
		view.show_card(uid, load(str(cards[uid])), "zh")
		if view._en or not view._blocks.is_empty() or absf(view.card_height() - CardView.CARD_H) > 0.01:
			zh_bad.append(uid)
	_ok(zh_bad.is_empty(), "中文模式只贴原图（异常 %s）" % str(zh_bad))
	# 宽度锁定 252（= 360 的 0.7 倍），不因英文变宽
	view.show_card("mechanical_dragon_lord", load(str(cards["mechanical_dragon_lord"])), "en")
	_ok(absf(view.custom_minimum_size.x - 252.0) < 0.01, "卡面控件宽度锁定 252")
	view.free()


# ------------------------------------------------------------------ ③ 配色

func _colors() -> void:
	_section = "配色"
	var cards: Dictionary = MainScript.UNIT_CARDS
	var miss: Array = []
	var low_contrast: Array = []
	for uid in cards:
		if not CardView.NAME_COLORS.has(uid):
			miss.append(uid)
			continue
		var cols: Array = CardView.NAME_COLORS[uid]
		var bg: Color = cols[0]
		var fg: Color = cols[1]
		if bg.a < 0.99:
			low_contrast.append(uid + ":bg透明")
		if absf(_lum(bg) - _lum(fg)) < 0.4:
			low_contrast.append(uid)
	_ok(miss.is_empty(), "每张卡都有名称区取色（缺 %s）" % str(miss))
	_ok(low_contrast.is_empty(), "名称区底色不透明、字色对比度足够（异常 %s）" % str(low_contrast))
	_ok(CardView.COL_RULES_BG == Color(1, 1, 1, 1), "规则区底色是纯白不透明")
	_ok(CardView.COL_PASSIVE.is_equal_approx(Color8(72, 116, 203)) and CardView.COL_ACTIVE.is_equal_approx(Color8(192, 0, 0)), "△蓝 / ★红 沿用原卡配色")


# ------------------------------------------------------------------ ④ 实景

func _scene() -> void:
	_section = "实景"
	I18n.set_lang("en")
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._start_from_title()
	await process_frame
	main._begin_battle()
	for i in 4:
		await process_frame
	main._set_hover_unit("vibranium_t_rex")
	await process_frame
	_ok(main._card_panel.visible, "悬停单位 → 卡面显示")
	_ok(main._card_view.texture_path().ends_with("Slide31.png"), "卡面对应振金霸王龙 Slide31")
	_ok(main._card_view._en, "英文模式：卡面叠了英文")
	_ok(main._card_view.size.x <= 252.5, "卡面显示宽 252（未被英文撑宽）：%.1f" % main._card_view.size.x)
	var ok_panel: bool = main._card_panel.size.x <= 276.0
	_ok(ok_panel, "卡牌面板未被英文撑宽：%.1f" % main._card_panel.size.x)
	# 切回中文：必须回到纯原图
	I18n.set_lang("zh")
	main._apply_language()
	await process_frame
	_ok(not main._card_view._en, "切回中文 → 卡面只剩原图")
	_ok(absf(main._card_view.card_height() - CardView.CARD_H) < 0.01, "切回中文 → 卡高回到 504")
	# 英文下换一张要扩卡的（机械龙王）→ 面板只向下长，顶不动
	I18n.set_lang("en")
	main._apply_language()
	await process_frame
	main._set_hover_unit("heat_factory")
	await process_frame
	var top_before: float = main._card_panel.position.y
	main._set_hover_unit("mechanical_dragon_lord")
	await process_frame
	_ok(main._card_view.card_height() > CardView.CARD_H, "机械龙王英文卡向下扩了：%.0f" % main._card_view.card_height())
	_ok(absf(main._card_panel.position.y - top_before) < 0.5, "扩卡只向下长（面板顶边不动 %.1f → %.1f）" % [top_before, main._card_panel.position.y])
	var hint_top: float = main._hint_label.get_global_rect().position.y
	var panel_bottom: float = main._card_panel.get_global_rect().end.y
	_ok(panel_bottom < hint_top, "扩卡后没顶到底部提示栏（卡底 %.0f < 提示栏 %.0f）" % [panel_bottom, hint_top])
	main.queue_free()
	await process_frame
	I18n.set_lang("zh")


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("卡面英文化全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)


func _run() -> void:
	ThemeDB.get_default_theme().default_font = load("res://assets/fonts/CJK.ttf")
	I18n.set_lang("en")
	_texts()
	_layout()
	_colors()
	await _scene()
	_report()
