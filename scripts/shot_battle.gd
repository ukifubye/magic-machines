extends SceneTree
## 对局截图（验证背景/美术用）：godot --path . -s scripts/shot_battle.gd -- <race0> <race1> <out.png>
##   race: dragon | elf（两个都相同 → 同族内战，会走另外两张背景）

var _args: Array = []


func _initialize() -> void:
	_args = OS.get_cmdline_user_args()
	_run()


func _run() -> void:
	var r0 := str(_args[0]) if _args.size() > 0 else "dragon"
	var r1 := str(_args[1]) if _args.size() > 1 else "elf"
	var out := str(_args[2]) if _args.size() > 2 else "/tmp/mm_shot.png"
	var ps: PackedScene = load("res://scenes/main.tscn")
	var m = ps.instantiate()
	root.add_child(m)
	await process_frame
	await process_frame
	m._start_from_title(r0, r1, "ai")
	await process_frame
	m._begin_battle()
	for i in 40:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out)
	print("SAVED ", out, " phase=", m._phase, " race=", m._my_race, "/", m._enemy_race())
	quit()
