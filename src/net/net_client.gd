class_name NetClient
extends RefCounted
## WebSocket 客户端：连中转服务器、创建/加入房间、发动作、发准备（附部署）、收广播。
## 纯逻辑类（不依赖场景树），可在 headless 测试；由调用方在 _process 里轮询 poll()。
## 协议见 server/ws-relay-server.js：create/created/join/seat/action/ready/resync/peer_left。

signal created_received(info: Dictionary)   # {room, playerId, seat, seed, log, deploys}
signal seat_received(info: Dictionary)       # {playerId, seat, seed, log, deploys}
signal action_received(entry: Dictionary)    # {from, seq, payload}
signal ready_received(info: Dictionary)      # {from, sides}
signal peer_joined(player_id: int)
signal peer_left(player_id: int)
signal resync_received(seq: int, log: Array)
signal error_received(reason: String)
signal connection_closed()
signal rooms_received(rooms: Array)          # 大厅列表 [{code, name, waiting_for}]
signal matched_received(info: Dictionary)    # 快速匹配成功 {room, seat, playerId, seed, opponent, log, deploys}
signal matching_received()                   # 已进匹配队列
signal match_cancelled_received()            # 已取消匹配

var _ws: WebSocketPeer = null
var _room: String = ""
var _name: String = ""       # 一次性昵称（create/join/match 时带上）
var _token: String = ""      # 座位重连令牌（created / seat / matched 里下发，重连 join 时带回）
var _closed_emitted := false
var _pending: Array = []     # 握手未完成（非 OPEN）时排队待发的消息


func connect_to(url: String, room: String) -> Error:
	_room = room
	_ws = WebSocketPeer.new()
	return _ws.connect_to_url(url)


func poll() -> void:
	if _ws == null:
		return
	_ws.poll()
	var state := _ws.get_ready_state()
	match state:
		WebSocketPeer.STATE_OPEN:
			_closed_emitted = false
			_flush_pending()
			_read()
		WebSocketPeer.STATE_CLOSED:
			if not _closed_emitted:
				_closed_emitted = true
				connection_closed.emit()


## 所有 send_* 都走 _send：未握手（非 OPEN）时入 _pending 队列，poll() 到 OPEN 时统一 flush。
func send_create(name: String = "") -> void:
	_name = name
	_send({"t": "create", "name": name})


func send_join(name: String = "", token: String = "") -> void:
	_name = name
	_token = token
	_send({"t": "join", "room": _room, "name": name, "token": token})


func send_list() -> void:
	_send({"t": "list"})


func send_match(name: String = "") -> void:
	_name = name
	_send({"t": "match", "name": name})


func send_match_cancel() -> void:
	_send({"t": "match_cancel"})


func send_action(seq: int, payload: Dictionary) -> void:
	_send({"t": "action", "seq": seq, "payload": payload})


func send_ready(sides: Dictionary) -> void:
	_send({"t": "ready", "sides": sides})


func _flush_pending() -> void:
	for obj in _pending:
		if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_ws.send_text(JSON.stringify(obj))
	_pending.clear()


func close() -> void:
	if _ws != null:
		_ws.close()


## 调试用：返回底层 WebSocketPeer 的 ready_state（-1 表示未初始化）。
func debug_state() -> int:
	return _ws.get_ready_state() if _ws != null else -1


func _send(obj: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(obj))
	else:
		_pending.append(obj)


func _read() -> void:
	while _ws.get_available_packet_count() > 0:
		var pkt := _ws.get_packet()
		var text := pkt.get_string_from_utf8()
		var data: Variant = JSON.parse_string(text)
		if data is Dictionary:
			_dispatch(data)


func _dispatch(msg: Dictionary) -> void:
	match str(msg.get("t", "")):
		"created":
			created_received.emit(msg)
		"seat":
			seat_received.emit(msg)
		"action":
			action_received.emit(msg)
		"ready":
			ready_received.emit(msg)
		"peer_joined":
			peer_joined.emit(int(msg.get("playerId", -1)))
		"peer_left":
			peer_left.emit(int(msg.get("playerId", -1)))
		"resync":
			resync_received.emit(int(msg.get("seq", 0)), msg.get("log", []))
		"rooms":
			rooms_received.emit(msg.get("rooms", []))
		"matched":
			matched_received.emit(msg)
		"matching":
			matching_received.emit()
		"match_cancelled":
			match_cancelled_received.emit()
		"error":
			error_received.emit(str(msg.get("reason", "unknown")))
