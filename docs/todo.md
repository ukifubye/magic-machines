# 待办任务

> R3 技能已全部完成（24 主动 + 17 被动）。下面按建议顺序排下一批工作。

## 一、待办（已排期）

### ~~T1 · R4.5 状态序列化~~ ✅ 已完成（2026-12-09）

`BattleState.to_dict()` / `from_dict()` / `to_json()` / `from_json()` / `validate_dict()`
已实现，格式与三条硬约束见 `action-layer.md` §9。
验收 `tests/test_serialization.gd` 72 项：往返深比较、RNG 续推、中途快照续推、破坏性输入。

### ~~T2 · 开局装配层~~ ✅ 已完成（2026-12-09）

`src/core/game.gd`（`class_name Game`）：

- `Game.start(seed, sides, quick)` —— 2 人开局：校验选卡与落位 → 部署主将 + N 个单位 → `begin_turn`
- `game.apply(action)` —— 直接转 `ActionLayer`，装配层不重复实现校验
- `game.snapshot()` / `to_json()` / `Game.from_snapshot()` / `from_json()` —— 快照与续局
- `game.available_for(unit_id)` —— 给 UI 高亮 / AI 枚举用的只读查询

校验全部前置、构造完再提交，失败不留半成品。验收 `tests/test_game.gd` 130 项：
开局、落位、七类非法输入、动作循环、快速模式、快照往返、中途续局、确定性、打到判负。

### T3 · 表现层接入（R5）

`scenes/main.gd` 仍是 M0 灰盒（91 格 + 点选高亮），未接 `src/core/`。
现在 `Game` 已经能开出可玩的对局，接表现层的时机成熟了。需要：

- 用 `Game.start` 开局，按 `state.units` 摆棋子（先占位几何体）
- 点选走 `game.available_for()` 高亮可走格 / 可打目标 / 可用技能
- 提交动作走 `game.apply()`，播放返回的 `events`
- 部署界面：`Deployment.deploy_slots()` 给可选位，`Game.start` 校验

## 二、之后再看

| 项 | 说明 |
|---|---|
| AI 对手 | 复用 `ActionLayer`，按动作序列搜索 / 启发式 |
| 联网（R6） | WebSocket 房间 + 序号去重 + 历史补发，协议即动作层格式 |
| `engine-gaps.md` §三 四条 | 守护光环时点、硬编码精准抛射、贯穿接入普攻（本轮处理）、游侠优势骰 |

## 三、已移出范围（不再实现）

由设计者确认，现阶段只做 **2 人对战**：

- 3 人混战布局（三足鼎立，每人 6 个可选位）
- 4 人 2v2 布局（四角，每人 4 个可选位）
- 【魔王模式】（3/4 人、讨伐方 2 AP、魔王方 2N AP）
- 3P/4P 的回合顺序（顺时针轮流 / 阵营交替）

`deployment.gd` 对非 2 人局返回 `INVALID_CELL` / 空数组，属于预期行为。
