extends SceneTree
## 联机大厅/匹配测试：昵称 → 房间名、list 大厅列表、快速匹配（匹配队列）、取消匹配、房间状态。
## 用法: godot --headless --path . --script res://tests/test_net_lobby.gd

const NetClient = preload("res://src/net/net_client.gd")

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


func _has_room(rooms: Array, code: String, name: String = "") -> bool:
	for r in rooms:
		if str(r.get("code", "")) == code:
			if name == "" or str(r.get("name", "")) == name:
				return true
	return false


func _run() -> void:
	_server_pid = OS.create_process("node", ["server/ws-relay-server.js", "18080"], false)
	if _server_pid <= 0:
		print("跳过：无法启动 node 服务器（需要 node + npm i ws）")
		quit(0)
		return
	_ok("服务器进程已启动", _server_pid > 0)
	await create_timer(0.6).timeout

	var box := {}

	# --- 1. 昵称创建房间：房间名 = 昵称 ---
	var a := NetClient.new()
	a.connect_to("ws://localhost:18080", "")
	a.created_received.connect(func(info: Dictionary): box["created"] = info)
	a.send_create("爱丽丝")
	for i in 300:
		a.poll()
		await process_frame
		if box.has("created"):
			break
	_ok("a 创建房间（带昵称）", box.has("created"))
	_ok("created 回包带昵称名", str(box.get("created", {}).get("name", "")) == "爱丽丝")
	var room_a := str(box.get("created", {}).get("room", ""))

	# --- 2. list：能看到 a 的 waiting 房间 ---
	var c := NetClient.new()
	c.connect_to("ws://localhost:18080", "")
	c.rooms_received.connect(func(rooms: Array): box["rooms"] = rooms)
	c.send_list()
	for i in 200:
		a.poll()
		c.poll()
		await process_frame
		if box.has("rooms"):
			break
	_ok("list 收到回包", box.has("rooms"))
	var rooms: Array = box.get("rooms", [])
	_ok("list 包含 a 的房间", _has_room(rooms, room_a))
	_ok("list 房间名 = 昵称", _has_room(rooms, room_a, "爱丽丝"))

	# --- 3. 快速匹配：两个客户端 match，配对成功 ---
	var p1 := NetClient.new()
	p1.connect_to("ws://localhost:18080", "")
	p1.matched_received.connect(func(info: Dictionary): box["matched_p1"] = info)
	p1.send_match("玩家甲")
	for i in 100:
		p1.poll()
		await process_frame

	var p2 := NetClient.new()
	p2.connect_to("ws://localhost:18080", "")
	p2.matched_received.connect(func(info: Dictionary): box["matched_p2"] = info)
	p2.send_match("玩家乙")
	for i in 300:
		p1.poll()
		p2.poll()
		await process_frame
		if box.has("matched_p1") and box.has("matched_p2"):
			break
	_ok("p1 匹配成功", box.has("matched_p1"))
	_ok("p2 匹配成功", box.has("matched_p2"))
	_ok("两人同房同 seed", str(box.get("matched_p1", {}).get("room", "")) == str(box.get("matched_p2", {}).get("room", "")) and int(box.get("matched_p1", {}).get("seed", -1)) == int(box.get("matched_p2", {}).get("seed", -1)))
	_ok("p1 seat 0", int(box.get("matched_p1", {}).get("seat", -1)) == 0)
	_ok("p2 seat 1", int(box.get("matched_p2", {}).get("seat", -1)) == 1)
	_ok("p1 看到对手昵称", str(box.get("matched_p1", {}).get("opponent", "")) == "玩家乙")
	_ok("p2 看到对手昵称", str(box.get("matched_p2", {}).get("opponent", "")) == "玩家甲")

	# --- 4. 匹配房（已满 2 人）不出现在 list ---
	var matched_room := str(box.get("matched_p1", {}).get("room", ""))
	box.erase("rooms")
	c.send_list()
	for i in 200:
		c.poll()
		await process_frame
		if box.has("rooms"):
			break
	var rooms2: Array = box.get("rooms", [])
	_ok("匹配房（已满）不出现在 list", not _has_room(rooms2, matched_room))

	# --- 5. 取消匹配 ---
	var p3 := NetClient.new()
	p3.connect_to("ws://localhost:18080", "")
	p3.match_cancelled_received.connect(func(): box["cancelled"] = true)
	p3.send_match("玩家丙")
	for i in 100:
		p3.poll()
		await process_frame
	p3.send_match_cancel()
	for i in 100:
		p3.poll()
		await process_frame
		if box.has("cancelled"):
			break
	_ok("取消匹配收到回包", box.has("cancelled"))

	# --- 6. 双方 ready 后房间 status=playing，list 不再返回 ---
	var x := NetClient.new()
	x.connect_to("ws://localhost:18080", "")
	x.created_received.connect(func(info: Dictionary): box["x_created"] = info)
	x.send_create("房主")
	for i in 200:
		x.poll()
		await process_frame
		if box.has("x_created"):
			break
	var x_room := str(box.get("x_created", {}).get("room", ""))
	var y := NetClient.new()
	y.connect_to("ws://localhost:18080", x_room)
	y.seat_received.connect(func(info: Dictionary): box["y_seat"] = info)
	y.send_join("房客")
	for i in 200:
		x.poll()
		y.poll()
		await process_frame
		if box.has("y_seat"):
			break
	x.send_ready({"race": "dragon", "picks": [], "slots": []})
	y.send_ready({"race": "elf", "picks": [], "slots": []})
	for i in 100:
		x.poll()
		y.poll()
		await process_frame
	box.erase("rooms")
	c.send_list()
	for i in 200:
		c.poll()
		await process_frame
		if box.has("rooms"):
			break
	var rooms3: Array = box.get("rooms", [])
	_ok("已开局房间不出现在 list", not _has_room(rooms3, x_room))

	a.close()
	c.close()
	p1.close()
	p2.close()
	p3.close()
	x.close()
	y.close()
	if _server_pid > 0:
		OS.kill(_server_pid)

	print("\n%d 通过 / %d 失败" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
