// 回合制游戏 WebSocket 中转服务器 —— 零游戏逻辑。
// 职责仅五项：房间表 / 座位分配 / 动作序号单调 / 广播 / 历史补发（+ 部署同步 + 心跳保活）。
// 不校验、不模拟、不存档 —— 两端客户端各自确定性重放同一份动作日志。
//
// 用法:
//   npm i ws
//   node server/ws-relay-server.js          # 默认端口 8080
//   PORT=9000 node server/ws-relay-server.js
//
// 上线必须选「长连接不休眠」的托管；免费层自动休眠会把对局踢断。

import { WebSocketServer } from "ws";

const PORT = Number(process.argv[2] || process.env.PORT || 8080);
const HEARTBEAT_MS = 30 * 1000;   // 30s 心跳，清死连接
const ROOM_TTL_MS = 60 * 60 * 1000; // 空房间 1 小时后回收

const rooms = new Map(); // code -> { seats, seq, log, deploys, seed, last_active }

function newRoom(code) {
  return {
    seats: [null, null],
    seq: 1,               // 动作序号从 1 开始，与客户端 BattleState.next_seq 对齐（首个动作 seq=1）
    log: [],              // 动作日志（补发 / 重连重放）
    deploys: [null, null], // 两端各自的部署信息（sides）
    seed: Math.floor(Math.random() * 1e9), // 两端共用同一个种子
    last_active: Date.now(),
  };
}

function send(ws, obj) {
  if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
}

function broadcast(room, obj, except) {
  for (const ws of room.seats) if (ws && ws !== except) send(ws, obj);
}

const wss = new WebSocketServer({ port: PORT });

wss.on("connection", (ws) => {
  ws.isAlive = true;
  ws.on("pong", () => { ws.isAlive = true; });
  ws.meta = null;

  ws.on("message", (raw) => {
    let msg;
    try { msg = JSON.parse(raw); } catch { return; }
    if (!msg || typeof msg.t !== "string") return;

    // --- 创建房间（生成 6 位纯数字房间码，创建者坐 seat 0）---
    if (msg.t === "create") {
      let code;
      do { code = String(Math.floor(Math.random() * 900000) + 100000); } while (rooms.has(code));
      const room = newRoom(code);
      rooms.set(code, room);
      room.seats[0] = ws;
      room.last_active = Date.now();
      ws.meta = { room: code, seat: 0, playerId: 1 };
      send(ws, {
        t: "created",
        room: code,
        playerId: 1,
        seat: 0,
        seed: room.seed,
        log: room.log,
        deploys: room.deploys,
      });
      return;
    }

    // --- 加入房间（6 位纯数字房间码，房间必须已存在）---
    if (msg.t === "join") {
      const code = String(msg.room || "").replace(/\D/g, "").slice(0, 6);
      if (code.length < 6) return send(ws, { t: "error", reason: "room_required" });

      let room = rooms.get(code);
      if (!room) return send(ws, { t: "error", reason: "room_not_found" });
      const seat = room.seats.indexOf(null);
      if (seat === -1) return send(ws, { t: "error", reason: "room_full" });

      room.seats[seat] = ws;
      room.last_active = Date.now();
      ws.meta = { room: code, seat, playerId: seat + 1 };

      // seat 包带 seed + 完整动作日志 + 已到的部署：重连的客户端靠它快速追到当前局面
      send(ws, {
        t: "seat",
        playerId: ws.meta.playerId,
        seat,
        seed: room.seed,
        log: room.log,
        deploys: room.deploys,
      });
      broadcast(room, { t: "peer_joined", playerId: ws.meta.playerId }, ws);
      return;
    }

    if (!ws.meta) return;
    const room = rooms.get(ws.meta.room);
    if (!room) return;
    room.last_active = Date.now();

    // --- 动作：序号单调递增，重复提交直接丢弃 + resync ---
    if (msg.t === "action") {
      if (msg.seq !== room.seq) {
        return send(ws, { t: "resync", seq: room.seq, log: room.log });
      }
      room.seq += 1;
      const entry = { from: ws.meta.playerId, seq: msg.seq, payload: msg.payload };
      room.log.push(entry);
      broadcast(room, { t: "action", ...entry }, null); // null = 含发起者，两端走同一条 apply 路径
      return;
    }

    // --- 准备就绪（附部署信息，不进动作日志，两端到齐后各自开局）---
    if (msg.t === "ready") {
      room.deploys[ws.meta.seat] = msg.sides;
      broadcast(room, { t: "ready", from: ws.meta.playerId, sides: msg.sides }, null);
      return;
    }
  });

  ws.on("close", () => {
    const m = ws.meta;
    if (!m) return;
    const room = rooms.get(m.room);
    if (!room) return;
    room.seats[m.seat] = null;
    // 不判负、不销毁房间：对手掉线只是暂停，靠 log 续局
    broadcast(room, { t: "peer_left", playerId: m.playerId }, null);
    if (room.seats.every((s) => s === null)) rooms.delete(m.room);
  });
});

// 心跳 + 空房间回收
const interval = setInterval(() => {
  const now = Date.now();
  for (const ws of wss.clients) {
    if (ws.isAlive === false) { ws.terminate(); continue; }
    ws.isAlive = false;
    ws.ping();
  }
  for (const [code, room] of rooms) {
    if (room.seats.every((s) => s === null) && now - room.last_active > ROOM_TTL_MS) {
      rooms.delete(code);
    }
  }
}, HEARTBEAT_MS);
wss.on("close", () => clearInterval(interval));

console.log(`relay listening on :${PORT}`);
