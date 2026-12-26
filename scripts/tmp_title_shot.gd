extends SceneTree
# 临时：抓一张 1920x1080 的标题画面用于即梦首帧

var M


func _initialize() -> void:
	_run()


func _run() -> void:
	var ps: PackedScene = load("res://scenes/main.tscn")
	M = ps.instantiate()
	root.add_child(M)
	for i in 60:
		await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png("/tmp/mm_trailer/title_1080_native.png")
	print("saved ", img.get_size())
	quit()
