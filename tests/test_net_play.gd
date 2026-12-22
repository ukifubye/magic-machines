extends SceneTree
## 联机对局确定性测试：两端通过服务器交换部署，各自 Game.start(seed, sides)，
## 再 apply 同一条动作，验证两端状态快照逐字节一致（确定性重放是联机的根基）。
## 用法: godot --headless --path . --script res://tests/test_net_play.gd

const NetClient = preload("res://src/net/net_client.gd")
const Game = preload("res://src/core/game.gd")
const Deployment = preload("res://src/core/deployment.gd")
const UnitData = preload("res://src/core/unit_data.gd")
const HexGrid = preload("res://src/core/hex_grid.gd")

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

	# 经服务器收发一条动作，返回两端收到的 payload（超时返回空字典）
	var recv := {}
	a.action_received.connect(func(entry: Dictionary): recv["a"] = entry)
	b.action_received.connect(func(entry: Dictionary): recv["b"] = entry)
	# a（先手）发一条 end_turn 动作，经服务器广播到两端后各自 apply
	recv.clear()
	a.send_action(1, {"type": "end_turn", "seq": 1, "player": 0})
	for i in 200:
		a.poll()
		b.poll()
		await process_frame
		if recv.has("a") and recv.has("b"):
			break
	_ok("end_turn 经服务器广播到两端", recv.has("a") and recv.has("b"))
	var ev_a: Dictionary = ga.apply((recv.get("a", {}).get("payload", {}) as Dictionary).duplicate())
	var ev_b: Dictionary = gb.apply((recv.get("b", {}).get("payload", {}) as Dictionary).duplicate())
	_ok("a apply ok", ev_a["ok"])
	_ok("b apply ok", ev_b["ok"])
	_ok("两端 apply 后状态一致", ga.snapshot() == gb.snapshot())
	_ok("轮到 b（seat 1）", ga.state.current_player == 1)

	# 再来一条：b 结束回合，回到 a
	recv.clear()
	b.send_action(2, {"type": "end_turn", "seq": 2, "player": 1})
	for i in 200:
		a.poll()
		b.poll()
		await process_frame
		if recv.has("a") and recv.has("b"):
			break
	ga.apply((recv.get("a", {}).get("payload", {}) as Dictionary).duplicate())
	gb.apply((recv.get("b", {}).get("payload", {}) as Dictionary).duplicate())
	_ok("两个回合后两端一致", ga.snapshot() == gb.snapshot())
	_ok("回到 a（seat 0）", ga.state.current_player == 0)

	# --- 联机抵消往返：法师主人（seat 1）回应 block，经服务器广播后两端各自 apply 仍一致 ---
	# 直接构造待抵消局面（绕过攻击流程，只测联机协议与动作层；现在轮到 a，seq=3）
	var mage_cell := Vector2i(999, 999)
	for q in range(-5, 6):
		for r in range(-5, 6):
			var c := Vector2i(q, r)
			if HexGrid.distance(Vector2i.ZERO, c) <= 5 and not ga.state.has_unit_at(c):
				mage_cell = c
				break
		if mage_cell.x != 999:
			break
	var mage_id: int = ga.state.spawn_unit("high_elf_mage", 1, mage_cell)
	gb.state.spawn_unit("high_elf_mage", 1, mage_cell)
	for g in [ga, gb]:
		var m: UnitInstance = g.state.units[mage_id]
		m.charges = 2
		m.hp = 1
		g.state.pending_block = [{"unit_id": mage_id, "damage": 2}]
	_ok("构造：待抵消已就位", not ga.state.pending_block.is_empty() and ga.state.units[mage_id].charges == 2)

	# a（攻击方，seat 0）此时不能提交普通动作：引擎会以 pending_block 拒绝
	var probe_a: Dictionary = ga.apply({"type": "end_turn", "seq": 3, "player": 0})
	_ok("待抵消期间普通动作被引擎拒绝", not probe_a["ok"] and probe_a["error"] == "pending_block")

	# b（法师主人，seat 1）发 block：payload.player 必须是 1（服务器按发送者座位校验）
	recv.clear()
	b.send_action(3, {"type": "block", "actor": mage_id, "args": {"amount": 2}, "player": 1, "seq": 3})
	for i in 200:
		a.poll()
		b.poll()
		await process_frame
		if recv.has("a") and recv.has("b"):
			break
	_ok("block 经服务器广播到两端", recv.has("a") and recv.has("b"))
	var ra: Dictionary = ga.apply((recv.get("a", {}).get("payload", {}) as Dictionary).duplicate())
	var rb: Dictionary = gb.apply((recv.get("b", {}).get("payload", {}) as Dictionary).duplicate())
	_ok("block 两端 apply 均成功", ra["ok"] and rb["ok"])
	_ok("block 后两端状态一致", ga.snapshot() == gb.snapshot())
	_ok("block 后待抵消已清、○扣 2、血量 +2", ga.state.pending_block.is_empty() and ga.state.units[mage_id].charges == 0 and ga.state.units[mage_id].hp == 3)

	# 攻击方（seat 0）冒充法师主人发 skip_block：服务器拒绝
	a.error_received.connect(func(reason: String): box["bad_from_a"] = reason)
	a.send_action(4, {"type": "skip_block", "actor": mage_id, "player": 1, "seq": 4})
	for i in 200:
		a.poll()
		b.poll()
		await process_frame
		if box.has("bad_from_a"):
			break
	_ok("冒充法师主人发 skip_block 被服务器拒绝", str(box.get("bad_from_a", "")) == "bad_action")
	_ok("被拒后两端状态不变", ga.snapshot() == gb.snapshot() and ga.state.next_seq == 4)
	_ok("被拒后 b 未收到伪造动作", not recv.has("a") or int(recv.get("a", {}).get("seq", 0)) == 3)

	a.close()
	b.close()
	if _server_pid > 0:
		OS.kill(_server_pid)

	print("\n%d 通过 / %d 失败" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
