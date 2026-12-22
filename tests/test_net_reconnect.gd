extends SceneTree
## 断线重连测试：b 断线后重新 join，收到含完整动作日志的 seat 包，重放后与 a 的状态一致。
## 用法: godot --headless --path . --script res://tests/test_net_reconnect.gd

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
	var a := NetClient.new()
	a.connect_to("ws://localhost:18080", "")
	a.created_received.connect(func(info: Dictionary): box["created"] = info)
	a.send_create("甲")
	for i in 300:
		a.poll()
		await process_frame
		if box.has("created"):
			break
	var room := str(box.get("created", {}).get("room", ""))
	var seed := int(box.get("created", {}).get("seed", 0))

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

	var a_sides := _sides(UnitData.RACE_DRAGON, 0)
	var b_sides := _sides(UnitData.RACE_ELF, 1)
	a.send_ready(a_sides)
	b.send_ready(b_sides)
	for i in 60:
		a.poll()
		b.poll()
		await process_frame

	# 双方开局，a 发两条动作（回合往返），两端各自 apply
	var ga: Game = Game.start(seed, [a_sides, b_sides], false)["game"]
	var gb: Game = Game.start(seed, [a_sides, b_sides], false)["game"]
	a.send_action(1, {"type": "end_turn", "seq": 1, "player": 0})
	for i in 60:
		a.poll()
		b.poll()
		await process_frame
	b.send_action(2, {"type": "end_turn", "seq": 2, "player": 1})   # 服务器校验发送者座位：seat 1 的动作必须由 b 发
	for i in 60:
		a.poll()
		b.poll()
		await process_frame
	ga.apply({"type": "end_turn", "seq": 1, "player": 0})
	ga.apply({"type": "end_turn", "seq": 2, "player": 1})
	gb.apply({"type": "end_turn", "seq": 1, "player": 0})
	gb.apply({"type": "end_turn", "seq": 2, "player": 1})
	_ok("两个动作后两端一致", ga.snapshot() == gb.snapshot())

	# b 断线
	b.close()
	for i in 120:
		a.poll()
		b.poll()   # 让 b 的关闭握手完成，服务器才清空座位
		await process_frame

	# b 重连（重新 join 同一房间）
	var b2 := NetClient.new()
	var b2_connect_err: int = b2.connect_to("ws://localhost:18080", room)
	b2.seat_received.connect(func(info: Dictionary): box["seat_b2"] = info)
	b2.error_received.connect(func(reason: String): box["b2_error"] = reason)
	b2.connection_closed.connect(func(): box["b2_closed"] = true)
	b2.send_join("乙", str(box.get("seat_b", {}).get("token", "")))   # 重连必须带座位 token
	for i in 300:
		a.poll()
		b2.poll()
		await process_frame
		if box.has("seat_b2") or box.has("b2_error") or box.has("b2_closed"):
			break
	var seat_b2: Dictionary = box.get("seat_b2", {})
	_ok("b 重连收到 seat", not seat_b2.is_empty())
	var log: Array = seat_b2.get("log", [])
	_ok("重连 log 含 2 条动作", log.size() == 2)
	_ok("重连 log 顺序正确", int(log[0].get("seq", -1)) == 1 and int(log[1].get("seq", -1)) == 2)

	# b 重放 log（从初始局面重新开局 + 重放）
	var gb2: Game = Game.start(seed, [a_sides, b_sides], false)["game"]
	for entry in log:
		gb2.apply((entry.get("payload", {}) as Dictionary).duplicate())
	_ok("b 重放后与 a 状态一致", ga.snapshot() == gb2.snapshot())
	_ok("重放后轮到 a（seat 0）", gb2.state.current_player == 0)

	# 第三方只知道房间码、不带 token 想顶替空出的座位：被服务器拒绝
	b2.close()
	for i in 120:
		a.poll()
		b2.poll()
		await process_frame
	var intruder := NetClient.new()
	intruder.connect_to("ws://localhost:18080", room)
	intruder.error_received.connect(func(reason: String): box["intruder_err"] = reason)
	intruder.send_join("丙")
	for i in 300:
		a.poll()
		intruder.poll()
		await process_frame
		if box.has("intruder_err"):
			break
	_ok("无 token 顶替座位报 seat_taken", str(box.get("intruder_err", "")) == "seat_taken")
	intruder.close()

	a.close()
	b2.close()
	if _server_pid > 0:
		OS.kill(_server_pid)

	print("\n%d 通过 / %d 失败" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
