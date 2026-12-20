extends SceneTree
## 联机对局确定性测试：两端通过服务器交换部署，各自 Game.start(seed, sides)，
## 再 apply 同一条动作，验证两端状态快照逐字节一致（确定性重放是联机的根基）。
## 用法: godot --headless --path . --script res://tests/test_net_play.gd

const NetClient = preload("res://src/net/net_client.gd")
const Game = preload("res://src/core/game.gd")
const Deployment = preload("res://src/core/deployment.gd")
const UnitData = preload("res://src/core/unit_data.gd")

var _pass := 0
var _fail := 0
var _server_pid := -1


func _initialize() -> void:
	_run()


func _ok(name: String, cond: bool) -> void:
	if cond:
		_pass += 1
		print("  ✅ ", name)
	else:
		_fail += 1
		print("  ❌ ", name)


## 用默认布局构造一方的 sides（race + picks + slots）。
func _sides(race: String, seat: int) -> Dictionary:
	var assign: Dictionary = Deployment.default_placement(race, seat)
	var picks: Array = []
	var slots: Array = []
	for cell in Deployment.deploy_slots(2, seat):
		var uid := ""
		for id in assign:
			if assign[id] == cell:
				uid = str(id)
				break
		if uid != "":
			picks.append(uid)
			slots.append([cell.x, cell.y])
	return {"race": race, "picks": picks, "slots": slots}


func _run() -> void:
	_server_pid = OS.create_process("node", ["server/ws-relay-server.js", "18080"], false)
	if _server_pid <= 0:
		print("跳过：无法启动 node 服务器（需要 node + npm i ws）")
		quit(0)
		return
	await create_timer(0.6).timeout

	var box := {}

	# a 创建房间（seat 0）
	var a := NetClient.new()
	a.connect_to("ws://localhost:18080", "")
	a.created_received.connect(func(info: Dictionary): box["created"] = info)
	a.send_create("甲")
	for i in 300:
		a.poll()
		await process_frame
		if box.has("created"):
			break
	_ok("a 创建房间", box.has("created"))
	var room := str(box.get("created", {}).get("room", ""))
	var seed := int(box.get("created", {}).get("seed", 0))

	# b 加入（seat 1）
	var b := NetClient.new()
	b.connect_to("ws://localhost:18080", room)
	b.seat_received.connect(func(info: Dictionary): box["seat_b"] = info)
	b.send_join("乙")
	for i in 300:
		a.poll()
		b.poll()
		await process_frame
		if box.has("seat_b"):
			break
	_ok("b 加入房间", box.has("seat_b"))
	_ok("seed 两端一致", seed == int(box.get("seat_b", {}).get("seed", -1)))

	# 双方各自部署 + ready（交换 sides）
	var a_sides := _sides(UnitData.RACE_DRAGON, 0)
	var b_sides := _sides(UnitData.RACE_ELF, 1)
	_ok("a 部署 6 个单位", a_sides["picks"].size() == 6)
	_ok("b 部署 6 个单位", b_sides["picks"].size() == 6)
	a.send_ready(a_sides)
	b.send_ready(b_sides)
	for i in 60:
		a.poll()
		b.poll()
		await process_frame

	# 两端各自 Game.start（模拟 _net_try_begin）
	var r_a: Dictionary = Game.start(seed, [a_sides, b_sides], false)
	var r_b: Dictionary = Game.start(seed, [a_sides, b_sides], false)
	_ok("a 开局成功", r_a["ok"])
	_ok("b 开局成功", r_b["ok"])
	var ga = r_a["game"]
	var gb = r_b["game"]
	_ok("两端初始状态一致（确定性）", ga.snapshot() == gb.snapshot())
	_ok("seat 0 先手", ga.state.current_player == 0)

	# a（先手）发一条 end_turn 动作，两端各自 apply
	var act := {"type": "end_turn", "seq": 1, "player": 0}
	var ev_a: Dictionary = ga.apply(act)
	var ev_b: Dictionary = gb.apply(act)
	_ok("a apply ok", ev_a["ok"])
	_ok("b apply ok", ev_b["ok"])
	_ok("两端 apply 后状态一致", ga.snapshot() == gb.snapshot())
	_ok("轮到 b（seat 1）", ga.state.current_player == 1)

	# 再来一条：b 结束回合，回到 a
	var act2 := {"type": "end_turn", "seq": 2, "player": 1}
	ga.apply(act2)
	gb.apply(act2)
	_ok("两个回合后两端一致", ga.snapshot() == gb.snapshot())
	_ok("回到 a（seat 0）", ga.state.current_player == 0)

	a.close()
	b.close()
	if _server_pid > 0:
		OS.kill(_server_pid)

	print("\n%d 通过 / %d 失败" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
