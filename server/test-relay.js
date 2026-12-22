// 服务器自测：spawn 服务器，验证 create/join/座位/seed/action 广播/seq 去重/ready/peer_left/补发。
// 用法: node server/test-relay.js
import { spawn } from "child_process";
import { WebSocket } from "ws";

const PORT = 18080;
const URL = `ws://localhost:${PORT}`;
const server = spawn("node", ["ws-relay-server.js"], {
  env: { ...process.env, PORT: String(PORT) },
  stdio: ["ignore", "ignore", "inherit"],
});

const wait = (ms) => new Promise((r) => setTimeout(r, ms));

function client(onOpen) {
  const ws = new WebSocket(URL);
  const inbox = [];
  ws.on("message", (raw) => inbox.push(JSON.parse(raw)));
  ws.on("open", () => onOpen && onOpen(ws));
  return { ws, inbox };
}

function waitFor(inbox, t, timeout = 3000) {
  return new Promise((resolve, reject) => {
    const start = Date.now();
    const timer = setInterval(() => {
      const found = inbox.find((m) => m.t === t);
      if (found) { clearInterval(timer); resolve(found); }
      else if (Date.now() - start > timeout) {
        clearInterval(timer);
        reject(new Error(`timeout waiting ${t}; got ${JSON.stringify(inbox)}`));
      }
    }, 20);
  });
}

let pass = 0, fail = 0;
const ok = (name, cond) => { if (cond) { pass++; console.log(`  ✅ ${name}`); } else { fail++; console.log(`  ❌ ${name}`); } };

await wait(500); // 等服务器起来

// a 创建房间
const a = client((ws) => ws.send(JSON.stringify({ t: "create", name: "甲" })));
const created = await waitFor(a.inbox, "created");
ok("create 返回 created", !!created.room);
ok("房间码是 6 位纯数字", /^\d{6}$/.test(created.room));
ok("创建者 seat 0 / playerId 1", created.seat === 0 && created.playerId === 1);

// b 加入
const b = client((ws) => ws.send(JSON.stringify({ t: "join", room: created.room, name: "乙" })));
const seatB = await waitFor(b.inbox, "seat");
ok("b 加入 seat 1 / playerId 2", seatB.seat === 1 && seatB.playerId === 2);
ok("seed 两端一致", created.seed === seatB.seed);

// 房间满
const c = client((ws) => ws.send(JSON.stringify({ t: "join", room: created.room, name: "乙" })));
ok("房间满报 room_full", (await waitFor(c.inbox, "error")).reason === "room_full");

// 不存在的房间
const d = client((ws) => ws.send(JSON.stringify({ t: "join", room: "000000", name: "丁" })));
ok("不存在房间报 room_not_found", (await waitFor(d.inbox, "error")).reason === "room_not_found");

// action 广播（seq 从 1 开始，与游戏内 next_seq 对齐）
a.ws.send(JSON.stringify({ t: "action", seq: 1, payload: { type: "move", unit: 3, from: [2, 3], to: [3, 4], player: 0, seq: 1 } }));
const actA = await waitFor(a.inbox, "action");
const actB = await waitFor(b.inbox, "action");
ok("a 发 action 双方都收到", actA.seq === 1 && actB.seq === 1);
ok("payload 原样转发", actB.payload.unit === 3 && actB.payload.to[0] === 3);

// seq 重复 → resync
a.ws.send(JSON.stringify({ t: "action", seq: 1, payload: { type: "move", player: 0, seq: 1 } }));
ok("重复 seq 丢弃 + resync(seq=2)", (await waitFor(a.inbox, "resync")).seq === 2);

// 冒充对方出手（seat 0 发 player=1 的动作）被拒，且不进入日志
a.ws.send(JSON.stringify({ t: "action", seq: 2, payload: { type: "end_turn", player: 1, seq: 2 } }));
ok("冒充对方出手报 bad_action", (await waitFor(a.inbox, "error")).reason === "bad_action");

// ready 广播
a.ws.send(JSON.stringify({ t: "ready", sides: { race: "dragon", picks: ["space_portal"], slots: [[-1, 5]] } }));
const readyB = await waitFor(b.inbox, "ready");
ok("ready 广播给对手", readyB.from === 1 && readyB.sides.race === "dragon");
// 双方 ready 后状态变 playing，再发 ready 被拒（防止覆盖 deploys）
b.ws.send(JSON.stringify({ t: "ready", sides: { race: "elf", picks: [], slots: [] } }));
await wait(100);
a.inbox.length = 0;
a.ws.send(JSON.stringify({ t: "ready", sides: { race: "dragon", picks: ["hacked"], slots: [[0, 0]] } }));
ok("开局后再 ready 报 bad_ready", (await waitFor(a.inbox, "error")).reason === "bad_ready");
// 已在房间的连接再 create 被拒（防止 meta 覆盖 / 座位泄漏）
a.inbox.length = 0;
a.ws.send(JSON.stringify({ t: "create", name: "甲" }));
ok("已在房间再 create 报 already_in_room", (await waitFor(a.inbox, "error")).reason === "already_in_room");

// peer_left
b.ws.close();
ok("对手掉线 peer_left(playerId=2)", (await waitFor(a.inbox, "peer_left")).playerId === 2);

// 重连补发：新客户端 join 同一房间，应拿到完整 log（含 seq 0 那条 action）
const e = client((ws) => ws.send(JSON.stringify({ t: "join", room: created.room, name: "乙", token: seatB.token })));
const seatE = await waitFor(e.inbox, "seat");
ok("重连拿到 log 补发", seatE.log.length === 1 && seatE.log[0].seq === 1);
ok("重连后仍是原座位 seat 1", seatE.seat === 1);

// e 再次掉线空出座位后，无 token 想顶替这个「被占过」的座位 → seat_taken
e.ws.close();
await wait(200);
const intruder = client((ws) => ws.send(JSON.stringify({ t: "join", room: created.room, name: "丙" })));
ok("无 token 顶替座位报 seat_taken", (await waitFor(intruder.inbox, "error")).reason === "seat_taken");

console.log(`\n${pass} 通过 / ${fail} 失败`);
server.kill();
process.exit(fail === 0 ? 0 : 1);
