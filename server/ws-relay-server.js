// 回合制游戏 WebSocket 中转服务器 —— 零游戏逻辑。
// 职责：房间表 / 座位分配 / 动作序号单调 / 广播 / 历史补发（+ 部署同步 + 心跳保活
//       + 大厅列表 + 快速匹配 + 一次性昵称）。
// 不校验、不模拟、不存档 —— 两端客户端各自确定性重放同一份动作日志。
//
// 用法:
//   npm i ws
//   node server/ws-relay-server.js          # 默认端口 8080
//   PORT=9000 node server/ws-relay-server.js
//
// 上线必须选「长连接不休眠」的托管；免费层自动休眠会把对局踢断。

import { WebSocketServer } from "ws";
import { randomBytes } from "crypto";

const PORT = Number(process.argv[2] || process.env.PORT || 8080);
const HEARTBEAT_MS = 30 * 1000;   // 30s 心跳，清死连接
const ROOM_TTL_MS = 60 * 60 * 1000; // 空房间 1 小时后回收
const NAME_MAX = 20;              // 昵称最长字符数

// 允许的浏览器 Origin（逗号分隔，如 https://magicmachines.kiidschool.cn）。不设 = 不校验（本地开发 / 原生客户端）。
// 原生客户端不带 Origin 头，不受此项影响。
const ALLOWED_ORIGINS = (process.env.ALLOWED_ORIGINS || "").split(",").map((x) => x.trim()).filter(Boolean);
const MSG_PER_SEC = 30;          // 单连接每秒最多处理的消息数（超出直接断开）
const JOIN_FAIL_MAX = 10;        // 单连接累计加入失败次数上限（防枚举房间码）

const rooms = new Map(); // code -> { seats, seq, log, deploys, seed, last_active, name, nicknames, status, created_at }
const matchQueue = [];   // 快速匹配队列：{ ws, name }

function newRoom(code) {
  return {
    seats: [null, null],
    tokens: [null, null], // 每个座位的重连令牌（首次入座时生成，只有持有者能找回该座位）
    seq: 1,               // 动作序号从 1 开始，与客户端 BattleState.next_seq 对齐（首个动作 seq=1）
    log: [],              // 动作日志（补发 / 重连重放）
    deploys: [null, null], // 两端各自的部署信息（sides）
    seed: Math.floor(Math.random() * 1e9), // 两端共用同一个种子
    last_active: Date.now(),
    name: "",             // 房间名 = 创建者昵称（大厅列表展示；匹配房 = "A vs B"）
    nicknames: [null, null], // 双方昵称（座位对应），横幅 / 大厅展示用
    status: "waiting",    // waiting（可加入，出现在大厅） / playing（双方 ready 后，退出大厅）
    created_at: Date.now(),
  };
}

// 昵称清洗：去控制字符、trim、截断到 NAME_MAX；空串返回 ""（调用方据此报 name_required）。
function sanitizeName(raw) {
  if (typeof raw !== "string") return "";
  const s = raw.replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, NAME_MAX);
  return s;
}

function send(ws, obj) {
  if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
}

function broadcast(room, obj, except) {
  for (const ws of room.seats) if (ws && ws !== except) send(ws, obj);
}

function randomToken() {
  return randomBytes(16).toString("hex");
}

function genCode() {
  let code;
  do { code = String(Math.floor(Math.random() * 900000) + 100000); } while (rooms.has(code));
  return code;
}

// 尝试从匹配队列配对：队首两个「活连接」配对开新房，通知双方。
function tryMatch() {
  while (matchQueue.length && matchQueue[0].ws.readyState !== 1) matchQueue.shift();
  if (matchQueue.length < 2) return;
  const p1 = matchQueue.shift();
  const p2 = matchQueue.shift();

  const code = genCode();
  const room = newRoom(code);
  room.name = `${p1.name} vs ${p2.name}`;
  room.nicknames[0] = p1.name;
  room.nicknames[1] = p2.name;
  rooms.set(code, room);
  room.seats[0] = p1.ws;
  room.seats[1] = p2.ws;
  room.last_active = Date.now();
  room.tokens[0] = randomToken();
  room.tokens[1] = randomToken();
  p1.ws.meta = { room: code, seat: 0, playerId: 1, nickname: p1.name };
  p2.ws.meta = { room: code, seat: 1, playerId: 2, nickname: p2.name };

  send(p1.ws, { t: "matched", room: code, seat: 0, playerId: 1, token: room.tokens[0], seed: room.seed, opponent: p2.name, log: room.log, deploys: room.deploys });
  send(p2.ws, { t: "matched", room: code, seat: 1, playerId: 2, token: room.tokens[1], seed: room.seed, opponent: p1.name, log: room.log, deploys: room.deploys });
}

// 单条消息上限：正常动作 / 部署都远小于此值；防止超大帧占满内存
const MAX_PAYLOAD_BYTES = 64 * 1024;
const wss = new WebSocketServer({ host: "127.0.0.1", port: PORT, maxPayload: MAX_PAYLOAD_BYTES });

wss.on("connection", (ws, req) => {
  ws.isAlive = true;
  ws.on("pong", () => { ws.isAlive = true; });
  ws.on("error", () => {});   // 坏连接（如超限帧）只断开该连接，不让未捕获异常拖垮进程
  ws.meta = null;
  ws.winStart = Date.now();
  ws.winCount = 0;
  ws.joinFails = 0;
  // 浏览器 Origin 白名单（只配了 ALLOWED_ORIGINS 时生效；原生客户端无 Origin 头，放行）
  const origin = req && req.headers ? req.headers.origin : undefined;
  if (ALLOWED_ORIGINS.length > 0 && origin && !ALLOWED_ORIGINS.includes(origin)) {
    ws.close(1008, "origin_not_allowed");
    return;
  }

  ws.on("message", (raw) => {
    // 速率限制：1 秒滑动窗口，超过直接断开
    const nowMs = Date.now();
    if (nowMs - ws.winStart >= 1000) { ws.winStart = nowMs; ws.winCount = 0; }
    if (++ws.winCount > MSG_PER_SEC) { ws.terminate(); return; }
    let msg;
    try { msg = JSON.parse(raw); } catch { return; }
    if (!msg || typeof msg.t !== "string") return;

    // --- 创建房间（6 位纯数字房间码，创建者坐 seat 0，昵称即房间名）---
    if (msg.t === "create") {
      if (ws.meta) return send(ws, { t: "error", reason: "already_in_room" });
      const name = sanitizeName(msg.name);
      if (name === "") return send(ws, { t: "error", reason: "name_required" });
      const code = genCode();
      const room = newRoom(code);
      room.name = name;
      room.nicknames[0] = name;
      rooms.set(code, room);
      room.seats[0] = ws;
      room.last_active = Date.now();
      room.tokens[0] = randomToken();
      ws.meta = { room: code, seat: 0, playerId: 1, nickname: name };
      send(ws, {
        t: "created",
        room: code,
        name,
        playerId: 1,
        seat: 0,
        token: room.tokens[0],
        seed: room.seed,
        log: room.log,
        deploys: room.deploys,
      });
      return;
    }

    // --- 加入房间（6 位纯数字房间码；重连 / 朋友约战随时可加，不校验 status）---
    if (msg.t === "join") {
      if (ws.meta) return send(ws, { t: "error", reason: "already_in_room" });
      const code = String(msg.room || "").replace(/\D/g, "").slice(0, 6);
      if (code.length < 6) return send(ws, { t: "error", reason: "room_required" });
      const name = sanitizeName(msg.name);
      if (name === "") return send(ws, { t: "error", reason: "name_required" });

      const room = rooms.get(code);
      if (!room) {
        ws.joinFails += 1;
        if (ws.joinFails > JOIN_FAIL_MAX) { ws.terminate(); return; }
        return send(ws, { t: "error", reason: "room_not_found" });
      }
      let seat = -1;
      if (typeof msg.token === "string" && msg.token !== "") {
        // ① 带 token：按 token 找回原座位（重连）。旧连接若还挂着（服务器还没发现它死了）直接顶掉
        for (let s = 0; s < 2; s++) if (room.tokens[s] === msg.token) { seat = s; break; }
        if (seat === -1) return send(ws, { t: "error", reason: "bad_token" });
        const old = room.seats[seat];
        if (old && old !== ws) {
          old.meta = null;   // 让旧连接的 close 回调不再清空这个座位
          try { old.terminate(); } catch {}
        }
      } else {
        // ② 无 token：只能坐进从未被占过的空位。被占过的座位（含开局后掉线空出的）必须带 token 找回，防顶替
        seat = room.seats.indexOf(null);
        if (seat === -1) return send(ws, { t: "error", reason: "room_full" });
        if (room.tokens[seat] != null) return send(ws, { t: "error", reason: "seat_taken" });
        room.tokens[seat] = randomToken();
      }

      room.seats[seat] = ws;
      room.nicknames[seat] = name;
      room.last_active = Date.now();
      ws.meta = { room: code, seat, playerId: seat + 1, nickname: name };

      // seat 包带 token + seed + 完整动作日志 + 已到的部署：重连的客户端靠它快速追到当前局面
      send(ws, {
        t: "seat",
        playerId: ws.meta.playerId,
        seat,
        token: room.tokens[seat],
        seed: room.seed,
        log: room.log,
        deploys: room.deploys,
        opponent: room.nicknames[1 - seat],
      });
      broadcast(room, { t: "peer_joined", playerId: ws.meta.playerId }, ws);
      return;
    }

    // --- 大厅列表：列出所有可加入（waiting 且有空位）的房间 ---
    if (msg.t === "list") {
      const out = [];
      const now = Date.now();
      for (const [code, room] of rooms) {
        if (room.status !== "waiting") continue;
        if (room.seats.indexOf(null) === -1) continue;
        out.push({
          code,
          name: room.name || code,
          waiting_for: Math.floor((now - room.created_at) / 1000),
        });
      }
      // Map 遍历顺序即插入顺序 = 创建顺序，无需再排
      return send(ws, { t: "rooms", rooms: out });
    }

    // --- 快速匹配：进队列（攒够 2 人自动配对开新房）---
    if (msg.t === "match") {
      if (ws.meta) return send(ws, { t: "error", reason: "already_in_room" });
      const name = sanitizeName(msg.name);
      if (name === "") return send(ws, { t: "error", reason: "name_required" });
      if (matchQueue.some((e) => e.ws === ws)) return; // 已在队列，忽略重复
      matchQueue.push({ ws, name });
      send(ws, { t: "matching" });
      tryMatch();
      return;
    }

    // --- 取消匹配 ---
    if (msg.t === "match_cancel") {
      const idx = matchQueue.findIndex((e) => e.ws === ws);
      if (idx !== -1) matchQueue.splice(idx, 1);
      return send(ws, { t: "match_cancelled" });
    }

    if (!ws.meta) return;
    const room = rooms.get(ws.meta.room);
    if (!room) return;
    room.last_active = Date.now();

    // --- 动作：序号单调递增，重复提交直接丢弃 + resync ---
    // 发送者校验：payload.player 必须是发送者自己的座位（0/1），payload.seq 必须等于 seq。
    // 服务器不懂规则，但能挡住「冒充对方出手」和明显畸形的动作，避免污染动作日志。
    if (msg.t === "action") {
      const p = msg.payload;
      if (!p || typeof p !== "object" || Array.isArray(p) || typeof p.type !== "string"
          || p.player !== ws.meta.seat || p.seq !== msg.seq) {
        return send(ws, { t: "error", reason: "bad_action" });
      }
      if (!Number.isInteger(msg.seq) || msg.seq !== room.seq) {
        return send(ws, { t: "resync", seq: room.seq, log: room.log });
      }
      room.seq += 1;
      const entry = { from: ws.meta.playerId, seq: msg.seq, payload: p };
      room.log.push(entry);
      broadcast(room, { t: "action", ...entry }, null); // null = 含发起者，两端走同一条 apply 路径
      return;
    }

    // --- 准备就绪（附部署信息，不进动作日志，两端到齐后各自开局）---
    if (msg.t === "ready") {
      if (room.status !== "waiting" || !msg.sides || typeof msg.sides !== "object" || Array.isArray(msg.sides)) {
        return send(ws, { t: "error", reason: "bad_ready" });
      }
      room.deploys[ws.meta.seat] = msg.sides;
      // 双方都 ready → 房间进入 playing，退出大厅列表
      if (room.deploys[0] != null && room.deploys[1] != null) room.status = "playing";
      broadcast(room, { t: "ready", from: ws.meta.playerId, sides: msg.sides }, null);
      return;
    }
  });

  ws.on("close", () => {
    // 若在匹配队列里，移除（避免把死连接配给活玩家）
    const qi = matchQueue.findIndex((e) => e.ws === ws);
    if (qi !== -1) matchQueue.splice(qi, 1);

    const m = ws.meta;
    if (!m) return;
    const room = rooms.get(m.room);
    if (!room) return;
    room.seats[m.seat] = null;
    // 不判负、不立即销毁房间：单方（尤其创建者）短暂断线（手机切后台/网络抖动）只是暂停，
    // 座位置空等它重连 join 找回；房间统一交给 TTL 定时器回收（双方都空且超时）。
    // 之前这里 `seats.every(null)` 就删房，导致「创建者刚建房、对方还没来、创建者一断线」房间即被删、重连 room_not_found。
    broadcast(room, { t: "peer_left", playerId: m.playerId }, null);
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
