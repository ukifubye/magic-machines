extends SceneTree
## 存档 / 读档冒烟：战斗中保存快照，读档恢复后状态一致。
## 无头运行：godot --headless --path . --script res://tests/test_save_load.gd

const MainScene = preload("res://scenes/main.tscn")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run()


func _ok(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  ✗ ", msg)


func _run() -> void:
	var main = MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._start_from_title("dragon", "elf", "hotseat")
	_place(main)
	main._begin_battle()
	_place(main)
	main._begin_battle()
	await process_frame
	_ok(main._phase == "battle" and main._game != null, "进入战斗")

	# 保存
	var before: String = main._game.to_json()
	main._save_game()
	_ok(FileAccess.file_exists("user://save.json"), "存档文件已写入")

	var units_before: int = main._game.state.units.size()
	var player_before: int = main._game.state.current_player

	# 载入
	main._load_game()
	await process_frame
	_ok(main._phase == "battle" and main._game != null, "读档后回到战斗")
	_ok(main._game.state.units.size() == units_before, "单位数一致")
	_ok(main._game.state.current_player == player_before, "当前玩家一致")
	_ok(main._game.to_json() == before, "快照完全一致")

	# ── 多存档：手动保存建新槽，同局再存覆盖同一槽；列表可见；载入指定槽；删除
	for f in DirAccess.get_files_at("user://saves") if DirAccess.dir_exists_absolute("user://saves") else PackedStringArray():
		DirAccess.remove_absolute("user://saves/" + f)
	main._save_slot = ""
	main._manual_save()
	var slot1: String = main._save_slot
	_ok(slot1.begins_with("user://saves/") and FileAccess.file_exists(slot1), "手动保存写入 saves 目录")
	main._manual_save()
	_ok(main._save_slot == slot1 and DirAccess.get_files_at("user://saves").size() == 1, "同一局再保存覆盖同一槽")
	var turn1: int = main._game.state.turn_number
	var snap1: String = main._game.to_json()

	# 推进对局后另存为新局的存档：新建一局 → 新槽
	main._start_new_game()
	_place(main)
	main._begin_battle()
	_place(main)
	main._begin_battle()
	await process_frame
	_ok(main._save_slot == "", "新一局不绑定旧存档")
	main._manual_save()
	_ok(main._save_slot != slot1 and DirAccess.get_files_at("user://saves").size() == 2, "新一局保存成第二个槽")
	var saves: Array = main._list_saves()
	_ok(saves.size() >= 3, "列表含 2 个手动槽 + 自动存档（%d）" % saves.size())
	for i in range(saves.size() - 1):
		_ok(int(saves[i]["saved_at"]) >= int(saves[i + 1]["saved_at"]), "列表按时间倒序")

	# 载入第一个槽：恢复到当时的快照
	main._load_game(slot1)
	await process_frame
	_ok(main._game.to_json() == snap1 and main._game.state.turn_number == turn1, "载入指定槽恢复到该局")
	_ok(main._save_slot == slot1, "载入后绑定该槽，再保存覆盖它")

	# 面板：打开不崩、行数 = 存档数；删除后少一条
	main._open_load_panel()
	_ok(main._load_panel.visible and main._load_list.get_child_count() == main._list_saves().size(), "载入面板列出全部存档")
	main._delete_save(slot1)
	_ok(main._confirm_panel.visible and main._confirm_pending_path == slot1, "删除先弹确认弹窗")
	main._confirm_delete()
	_ok(not FileAccess.file_exists(slot1), "确认后删除存档")
	# 损坏文件不拖垮列表
	var bad := FileAccess.open("user://saves/slot_bad.json", FileAccess.WRITE)
	bad.store_string("{not json")
	bad.close()
	_ok(main._list_saves().size() >= 1, "损坏存档被跳过")
	DirAccess.remove_absolute("user://saves/slot_bad.json")
	for f in DirAccess.get_files_at("user://saves"):
		DirAccess.remove_absolute("user://saves/" + f)

	_report()
	quit(0 if _fail == 0 else 1)


func _place(main) -> void:
	main._on_custom_deploy()   # 清空默认布局，进入手动摆位
	for i in main._deploy_picks.size():
		main._on_bench_unit(main._deploy_picks[i])
		main._on_deploy_cell(main._deploy_slots[i])


func _report() -> void:
	print("存档冒烟：通过 %d / 失败 %d" % [_pass, _fail])
