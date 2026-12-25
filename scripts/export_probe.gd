extends SceneTree
## 导出包体检：只用 .pck（不碰项目目录）验证导出后真正会用到的资源能加载。
## 由 scripts/verify_export.sh 调用：godot --headless --main-pack game.pck --script scripts/export_probe.gd
## 编辑器里一切正常、导出后才坏的问题（直接读 res:// 源文件）只有这样才查得出来。

func _initialize() -> void:
	var fails: Array[String] = []
	var font = load("res://assets/fonts/CJK.ttf")
	if not (font is Font):
		fails.append("字体 CJK.ttf 加载失败")
	else:
		for ch in "击敌方主将阵亡胜利失败技能行动点中":
			if not (font as Font).has_char(ch.unicode_at(0)):
				fails.append("字体缺字：" + ch)
	for p in ["res://assets/audio/bgm_title.ogg", "res://assets/audio/bgm_battle.ogg"]:
		var s = load(p)
		if s == null or (s as AudioStream).get_length() < 10.0:
			fails.append("音频加载失败：" + p)
	for p in ["res://scenes/main.tscn", "res://assets/ui/status_icons.png", "res://assets/ui/title_bg.png",
			"res://assets/cards/art/mechanical_dragon_lord.png", "res://assets/units/dark_elf_paladin.glb"]:
		if load(p) == null:
			fails.append("资源加载失败：" + p)
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var f: Font = main._ui_font
	if f == null or not f.has_char("击".unicode_at(0)):
		fails.append("主场景实际使用的字体缺字（null 或空字体）")
	if ThemeDB.get_default_theme().default_font != f:
		fails.append("默认主题字体不是嵌入字体")
	main._fx.release()
	main.queue_free()
	await create_timer(0.5).timeout
	if fails.is_empty():
		print("EXPORT_PROBE_OK")
	else:
		for m in fails:
			print("EXPORT_PROBE_FAIL ", m)
	quit(0 if fails.is_empty() else 1)
