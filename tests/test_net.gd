extends SceneTree
## NetClient 联调测试：spawn 本地 Node 服务器，验证 create / join / 座位 / seed / ready / action 广播。
## 用法: godot --headless --path . --script res://tests/test_net.gd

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


func _run() -> void:
	# 起服务器（端口 18080，避免和默认 8080 冲突）
	_server_pid = OS.create_process("node", ["server/ws-relay-server.js", "18080"], false)
	if _server_pid <= 0:
		# 无 Node / 服务器启动失败：跳过网络测试，不算失败（无 Node 的 CI 环境也能过）
		print("跳过：无法启动 node 服务器（需要 node + npm i ws）")
		quit(0)
		return
	_ok("服务器进程已启动", _server_pid > 0)
	await create_timer(0.6).timeout

	# 注意：lambda 闭包对局部变量重新赋值不传播到外部，用 Dictionary 容器承载
	var box := {}

	# --- a 创建房间 ---
	var a := NetClient.new()
	a.connect_to("ws://localhost:18080", "")
	a.created_received.connect(func(info: Dictionary): box["created"] = info)
	a.send_create("测试A")
	for i in 300:
		a.poll()
		await process_frame
		if box.has("created"):
			break
	_ok("a 收到 created", box.has("created"))
	var room_code := str(box.get("created", {}).get("room", ""))
	_ok("房间码是 6 位纯数字", room_code.length() == 6 and room_code.is_valid_int())
	_ok("创建者 seat 0", box.get("created", {}).get("seat", -1) == 0)

	# --- b 加入房间 ---
	var b := NetClient.new()
	b.connect_to("ws://localhost:18080", room_code)
	b.seat_received.connect(func(info: Dictionary): box["seat_b"] = info)
	b.send_join("测试B")
	for i in 300:
		a.poll()
		b.poll()
		await process_frame
		if box.has("seat_b"):
			break
	_ok("b 收到 seat", box.has("seat_b"))
	_ok("b seat 1 / playerId 2", box.get("seat_b", {}).get("seat", -1) == 1)
	_ok("seed 两端一致", box.get("created", {}).get("seed", -1) == box.get("seat_b", {}).get("seed", -1))

	# --- ready 广播：a 发准备（附部署），b 收到 ---
	b.ready_received.connect(func(info: Dictionary): box["ready_b"] = info)
	a.send_ready({"race": "dragon", "picks": [], "slots": []})
	for i in 200:
		a.poll()
		b.poll()
		await process_frame
		if box.has("ready_b"):
			break
	_ok("ready 广播给对手", box.get("ready_b", {}).get("from", -1) == 1)

	# --- action 广播：a 发 seq 1（与游戏内 next_seq 对齐），双方都收到 ---
	a.action_received.connect(func(entry: Dictionary): box["act_a"] = entry)
	b.action_received.connect(func(entry: Dictionary): box["act_b"] = entry)
	a.send_action(1, {"type": "move", "unit": 3, "from": [2, 3], "to": [3, 4], "player": 0, "seq": 1})
	for i in 200:
		a.poll()
		b.poll()
		await process_frame
		if box.has("act_a") and box.has("act_b"):
			break
	_ok("action 双方都收到", box.has("act_a") and box.has("act_b"))
	_ok("payload 原样转发", box.get("act_b", {}).get("payload", {}).get("unit", -1) == 3)

	a.close()
	b.close()
	if _server_pid > 0:
		OS.kill(_server_pid)

	print("\n%d 通过 / %d 失败" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
