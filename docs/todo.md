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

### ~~T3 · 表现层接入（R5）~~ ✅ 已完成

`scenes/main.gd` 已从 M0 灰盒换成可玩界面：

- 开局：`Game.start` 自动选一手合法牌并落位，按 `state.units` 生成占位棋子（圆柱 + 血/充能名签）
- 选中：点己方单位 → `ViewModel.selection()` 给出可走格（绿）/ 可打目标（红）/ 可用技能（底部按钮）
- 动作：点格子 → `Game.apply()` → 按 `events` 文案反馈 + 增量同步棋子（不重建节点，避免闪帧）
- 技能：`SKILL_INPUT` 表驱动「点完技能还要点哪儿」，覆盖 none/敌/友/落点/方向/双方向/数量/双选
- 回合：结束回合按钮、重开一局、HUD 显示玩家/回合/AP
- **布阵界面**：点板凳选中单位 → 点亮的部署位落位；点已摆好的棋子可拿起/取回；
  摆满 6 个后「开始战斗」可用。重开一局回到布阵阶段。敌方仍由 `_auto_slots()` 自动摆位

配套：`src/render/view_model.gd`（纯函数视图模型，无头可测），新增 `ViewModel.deploy_piece()`
（布阵预览棋子，用 unit_id 当键，尚未进 `Game`）。
验收 `tests/test_view_model.gd` 66 项 + `tests/test_main_scene.gd` 46 项（真实实例化场景，含 AI 托管）。

### ~~T4 · AI 对手（v1 贪心）~~ ✅ 已完成

`src/ai/battle_ai.gd`（`class_name BattleAI`）：只走 `Game.available_for()` 与 `Game.apply()`，
不做任何规则判定。每次给出一条动作，调用方 apply 后重新询问。

- 决策：能打就打（一击必杀 > 打主将 > 伤害高 > 目标残血）→ 否则往最近敌人靠近
  （必须**严格缩短**距离才花 AP）→ 否则 `end_turn`
- 贯穿单位（风神翼龙）按「方向」出招，与动作层口径一致
- 确定性：单位 / 目标 / 格子均排序遍历，不碰随机数
- 场景接入：结束回合后 `_maybe_run_ai()` 自动托管玩家 1，逐条出招并留 0.45s 间隔；
  AI 回合期间锁住点击
- 实测：30 局 AI 对 AI 全部分出胜负，龙族 16 : 精灵 14，平均 21 回合

**v1 暂不做**：技能（24 个主动技能的参数各异，需要逐个写评估）、站位与走位防守、
多步规划、连续速射的 `split` 分配、势不可挡的击退方向。
验收 `tests/test_ai.gd` 20 项（含 `test_main_scene` 新增的 6 项托管断言）。

## 二、之后再看

| 项 | 说明 |
|---|---|
| AI 进阶 | 技能评估、走位防守、多步搜索（v1 贪心见上） |
| 联网（R6） | WebSocket 房间 + 序号去重 + 历史补发，协议即动作层格式 |
| `engine-gaps.md` §三 四条 | 守护光环时点、硬编码精准抛射、贯穿接入普攻（本轮处理）、游侠优势骰 |

## 三、已移出范围（不再实现）

由设计者确认，现阶段只做 **2 人对战**：

- 3 人混战布局（三足鼎立，每人 6 个可选位）
- 4 人 2v2 布局（四角，每人 4 个可选位）
- 【魔王模式】（3/4 人、讨伐方 2 AP、魔王方 2N AP）
- 3P/4P 的回合顺序（顺时针轮流 / 阵营交替）

`deployment.gd` 对非 2 人局返回 `INVALID_CELL` / 空数组，属于预期行为。
