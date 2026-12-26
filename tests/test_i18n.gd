extends SceneTree
## i18n 回归测试：EN 模式下界面不许残留中文，且左上角（状态卡 + 日志卡）宽度不变。
## 运行：godot --headless --path . --script res://tests/test_i18n.gd
##
## 防的是两类回归：
##   ① 新写的界面文案没进 EN 表 / 渲染点忘了走 I18n.t → 切 EN 后满屏中文（本轮修复的问题）
##   ② 英文文案更长把左上角那一列撑宽（中文 360 宽，英文不该变）→ 宁可收字号

const MainScene = preload("res://scenes/main.tscn")

## 按设计就该显示中文的两处：语言切换按钮（显示「点了会变成什么」）、标题画面的中文主标题。
const ZH_OK := ["中文", "机 械 魔 法 战 棋"]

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


func _eq(actual, expected, msg: String) -> void:
	_ok(actual == expected, "%s — 期望 %s，实际 %s" % [msg, str(expected), str(actual)])


func _has_cjk(s: String) -> bool:
	for ch in s:
		var c := ch.unicode_at(0)
		if c >= 0x4E00 and c <= 0x9FFF:
			return true
	return false


func _cjk_ok(t: String) -> bool:
	# 标题主标题是 bbcode 逐字上色的（「机] [械」），比对前先把标签剥掉
	var re := RegEx.new()
	re.compile("\\[[^\\]]*\\]")
	var plain: String = re.sub(t, "", true)
	for w in ZH_OK:
		if t.contains(w) or plain.contains(w):
			return true
	return false


# ------------------------------------------------------------------ ① 字表体检

func _table() -> void:
	_section = "字表"
	_eq(I18n.bad_keys(), [], "EN 表没有空值 / 没有值里夹汉字")
	_ok(I18n.EN.size() >= 400, "EN 词条数 %d ≥ 400" % I18n.EN.size())
	_eq(I18n.t_lang("结束回合", "zh"), "结束回合", "t_lang zh 原样返回")
	_eq(I18n.t_lang("结束回合", "en"), "End Turn", "t_lang en 查表")
	_eq(I18n.t_lang("没有这个词条", "en"), "没有这个词条", "未知词条退回源文")
	_eq(I18n.has_en("结束回合"), true, "has_en 认已登记的词条")
	_eq(I18n.has_en("没有这个词条"), false, "has_en 不认未登记的词条")
	# 占位符一致性：中英两版的 %d / %s / %06d 数量必须相同（否则英文 % 会运行时报错）
	var re := RegEx.new()
	re.compile("%(?:%|0?\\d*\\.?\\d*[dsf])")
	var bad: Array = []
	for k in I18n.EN:
		var n_key: int = re.search_all(str(k)).size()
		var n_val: int = re.search_all(str(I18n.EN[k])).size()
		if n_key != n_val:
			bad.append(str(k).substr(0, 24))
	_ok(bad.is_empty(), "占位符数量中英一致（不一致 %d 条：%s）" % [bad.size(), str(bad.slice(0, 5))])


# ------------------------------------------------------------------ ② 源码覆盖

func _literals(code: String) -> Array:
	var out: Array = []
	var i := 0
	var n := code.length()
	while i < n:
		if code[i] == '"':
			i += 1
			var buf := ""
			while i < n and code[i] != '"':
				if code[i] == "\\" and i + 1 < n:
					var nx: String = code[i + 1]
					if nx == "n":
						buf += "\n"
					elif nx == "t":
						buf += "\t"
					else:
						buf += nx
					i += 2
					continue
				buf += code[i]
				i += 1
			out.append(buf)
		i += 1
	return out


func _strip_comment(line: String) -> String:
	var in_str := false
	var out := ""
	for i in line.length():
		var c: String = line[i]
		if c == '"' and (i == 0 or line[i - 1] != "\\"):
			in_str = not in_str
		if c == "#" and not in_str:
			break
		out += c
	return out


func _collect_gd(dir_path: String, out: Array) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	for f in da.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path + "/" + f)
	for d in da.get_directories():
		_collect_gd(dir_path + "/" + d, out)


func _source_coverage() -> void:
	_section = "源码覆盖"
	var files: Array = []
	_collect_gd("res://scenes", files)
	_collect_gd("res://src/render", files)
	_ok(files.size() >= 8, "扫到 %d 个界面脚本" % files.size())
	var miss: Array = []
	for f in files:
		var txt := FileAccess.get_file_as_string(str(f))
		var ln := 0
		for line in txt.split("\n"):
			ln += 1
			if line.contains('"""'):
				continue
			var code := _strip_comment(line)
			for lit in _literals(code):
				var s := str(lit)
				if not _has_cjk(s):
					continue
				if I18n.EN.has(s) or _cjk_ok(s):
					continue
				miss.append("%s:%d %s" % [str(f).get_file(), ln, s.replace("\n", " ").substr(0, 30)])
	_ok(miss.is_empty(), "界面脚本里的中文字面量都进了 EN 表（缺 %d 条：%s）" % [miss.size(), " ; ".join(miss.slice(0, 6))])


# ------------------------------------------------------------------ ③ EN 实景扫描

func _scan(n: Node, out: Array) -> void:
	var t := ""
	if n is Label or n is Button or n is RichTextLabel:
		t = str(n.text)
	elif n is LineEdit:
		t = str(n.placeholder_text)
	if t != "" and _has_cjk(t) and not _cjk_ok(t) and n.is_visible_in_tree():
		out.append("%s「%s」" % [n.get_class(), t.replace("\n", " ").substr(0, 46)])
	if n is Control:
		var tip := str((n as Control).tooltip_text)
		if tip != "" and _has_cjk(tip) and not _cjk_ok(tip) and n.is_visible_in_tree():
			out.append("tooltip「%s」" % tip.substr(0, 46))
	for c in n.get_children():
		_scan(c, out)


func _check(main, tag: String) -> void:
	var out: Array = []
	_scan(main, out)
	_ok(out.is_empty(), "%s 无残留中文：%s" % [tag, str(out.slice(0, 4))])


func _scene_en() -> void:
	_section = "EN 实景"
	I18n.set_lang("en")
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(main, "标题画面")

	main._start_from_title()
	await process_frame
	await process_frame
	_check(main, "布阵界面")
	_ok(main._hud_label.text.contains("Deployment"), "布阵标题是英文：" + main._hud_label.text)

	main._begin_battle()
	for i in 4:
		await process_frame
	_check(main, "战斗开局")
	_ok(main._hud_label.text.contains("Turn"), "回合标题是英文：" + main._hud_label.text)
	_ok(main._log_label.text.contains("Battle start"), "战斗日志是英文：" + main._log_label.text.substr(0, 40))

	# 选中一个有技能的单位 → 技能栏 + 名签 + 卡牌 + 悬停浮窗
	var picked := -1
	for id in main._game.state.units.keys():
		var uid := int(id)
		if main._game.state.units[uid].owner == main._game.state.current_player:
			picked = uid
			break
	if picked >= 0:
		main._select(picked)
		await process_frame
		await process_frame
		_check(main, "选中单位")
		var skills: Array = main._selection_cache.get("skills", [])
		if not skills.is_empty() and main._skill_panel.get_child_count() > 0:
			main._show_skill_tip(skills[0], main._skill_panel.get_child(0))
			await process_frame
			_check(main, "技能悬停浮窗")
			_ok(main._tip_desc.text != "" and not _has_cjk(main._tip_desc.text), "技能摘要英文：%s" % main._tip_desc.text.substr(0, 40))
			main._hide_skill_tip()
		main._set_status_tip("bleed", picked, Vector2(80, 80))
		await process_frame
		_check(main, "状态悬停浮窗")
		_eq(main._tip_title.text, "Bleed", "状态名走英文")
		_ok(main._tip_turns.text.contains("turn") or main._tip_turns.text == "", "状态时长走英文：" + main._tip_turns.text)
		main._set_status_tip("", -1, Vector2.ZERO)

	# 结束回合（AI 会回合一整轮），日志变长
	main._on_end_turn()
	for i in 16:
		await process_frame
	_check(main, "结束回合后")
	_ok(main._log_label.text.contains("[Turn End]") or main._log_label.text.contains("rolls") or main._log_label.text.length() > 0, "日志有内容")

	# Esc 菜单 / 设置 / 载入 / 删除确认
	main._toggle_menu()
	await process_frame
	_check(main, "Esc 菜单")
	main._toggle_menu()
	main._open_settings()
	await process_frame
	_check(main, "设置面板")
	main._close_settings()
	main._open_load_panel()
	await process_frame
	_check(main, "载入面板")
	main._load_panel.visible = false
	main._delete_save("user://__not_exist__.json")
	await process_frame
	_check(main, "删除确认")
	main._confirm_panel.visible = false

	# 结算（投降 → 强制弹结算卡）
	main._on_surrender()
	for i in 6:
		await process_frame
	main._result_hide()
	main._show_result()
	await process_frame
	_check(main, "结算画面")
	_ok(main._result_stats.text.contains("Seed"), "结算统计英文：" + main._result_stats.text.substr(0, 40))
	_ok(main._result_title.text in ["Victory", "Defeat", "Draw", "You Surrendered", "Opponent Surrendered"], "结算标题英文：" + main._result_title.text)
	main._result_hide()

	# 教程
	main._start_tutorial()
	for i in 4:
		await process_frame
	_check(main, "教程开场")
	main._tut_on_start()
	main._show_tut_rule("move")
	await process_frame
	_check(main, "教程说明")
	_eq(main._tut_rule_title.text, "Move", "教程说明标题英文")
	main._tut_end()
	main._show_title()
	await process_frame
	main._net_show_lobby()
	await process_frame
	await process_frame
	_check(main, "联机大厅")
	main._net_leave()
	main.queue_free()
	await process_frame


# ------------------------------------------------------------------ ④ 左上角宽度不变

func _layout() -> void:
	_section = "左上角宽度"
	I18n.set_lang("zh")
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._start_from_title()
	await process_frame
	await process_frame
	var zh_hud: float = main._hud_panel.size.x
	var zh_log: float = main._log_card.size.x
	_eq(zh_hud, 360.0, "中文布阵：状态卡宽 360")
	_eq(zh_log, zh_hud, "中文布阵：日志卡与状态卡等宽")

	main._begin_battle()
	for i in 4:
		await process_frame
	var zh_battle_hud: float = main._hud_panel.size.x
	_eq(zh_battle_hud, 360.0, "中文战斗：状态卡宽 360")

	# 切到英文（不重开页面，走真实的切换入口）
	I18n.set_lang("en")
	main._apply_language()
	for i in 4:
		await process_frame
	_eq(main._hud_panel.size.x, 360.0, "英文战斗：状态卡宽仍 360（不被英文文案撑宽）")
	_eq(main._log_card.size.x, 360.0, "英文战斗：日志卡宽仍 360")

	# 英文布阵：标题最长（Deployment · Mechanical Dragons · Placed 6/6）
	main._start_new_game()
	for i in 4:
		await process_frame
	_eq(main._hud_panel.size.x, 360.0, "英文布阵：状态卡宽仍 360")
	_eq(main._log_card.size.x, 360.0, "英文布阵：日志卡宽仍 360")
	var tsize: int = main._hud_label.get_theme_font_size("font_size")
	_ok(tsize <= main.HUD_TITLE_SIZE, "英文标题字号 ≤ %d（实际 %d：宁可收字号）" % [main.HUD_TITLE_SIZE, tsize])
	var w: float = main._ui_font.get_string_size(main._hud_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, tsize).x
	_ok(w <= main.HUD_TITLE_MAX_W + 0.5, "英文标题实测宽 %.1f ≤ %.1f" % [w, main.HUD_TITLE_MAX_W])

	# 切回中文：整棵树按 meta 重刷回中文
	I18n.set_lang("zh")
	main._apply_language()
	for i in 3:
		await process_frame
	_ok(main._hud_label.text.contains("布阵") or main._hud_label.text.contains("回合"), "切回中文：标题回到中文：" + main._hud_label.text)
	_eq(main._log_card.size.x, 360.0, "切回中文：日志卡宽 360")
	main.queue_free()
	await process_frame


func _report() -> void:
	print("")
	print("==================================================")
	if _fail == 0:
		print("i18n 全部通过：%d 项断言" % _pass)
	else:
		print("失败 %d / 共 %d 项" % [_fail, _pass + _fail])
		for f in _failures:
			print("  ✗ " + f)
	print("==================================================")
	quit(0 if _fail == 0 else 1)


func _run() -> void:
	_table()
	_source_coverage()
	await _scene_en()
	await _layout()
	I18n.set_lang("zh")
	_report()
