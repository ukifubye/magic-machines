# 动作层契约（R4）

> 状态：**设计已定，待实现**（2026-12-08）
> 这份文档是「规则库」变成「一局游戏」的那一层定义。它同时是
> **联网动作协议、对局回放格式、AI 决策输出**的同一份契约——三者是同一个东西，
> 所以先定格式再写代码，改接口的代价落在这三处之外。

## 一、问题

当前 `src/core/` 是一套**规则库**，不是一个**流程**：

- `TurnManager.spend_action_point()`（`turn_manager.gd:60`）全仓无调用方
- `has_moved` / `has_attacked` 从未被置为 `true`（只有初始化和重置）
- 所以实测**同一单位一回合能无限次攻击、且不扣行动点**
- 主将阵亡后 `_advance_player()` 照常换人，对局不结束

规则依据在 [rules-reference.md](rules-reference.md#行动)：

| 规则 | 含义 |
|---|---|
| 每玩家每回合 **3 个行动点** | `BattleState.MAX_ACTION_POINTS` |
| 每个行动点使**任一己方单位**执行 移动 / 攻击 / ★技能 之一 | AP 是玩家级资源，不是单位级 |
| 行动点可**放弃** | 需要一个「放弃 1 AP」动作，不等于结束回合 |
| **同一单位每回合每种行动只能 1 次** | 移动 1、攻击 1、技能 1，与 AP 是两套独立约束 |
| △ 特性自动结算，不耗 AP | 不进动作层 |
| 共享行动点：多单位共享时只花 **1 AP** | 见第六节，第一阶段留钩子不实现 |

> 魔王模式的 AP 规则（讨伐方 2、魔王方 2N）不在本阶段范围内。

## 二、动作的数据格式

一个动作就是一个 **JSON 可序列化的 Dictionary**。用 Dictionary 不用自定类型，
是因为它要直接过 WebSocket、落回放日志、喂给 AI，`Vector2i` 这类类型过不了线。

```gdscript
{
	"seq": 12,               # 自增序号，从 1 开始；对局内唯一，用于去重与补发
	"player": 0,             # 提交方（服务端校验用，客户端不可信）
	"type": "move",          # move | attack | skill | pass | end_turn
	"actor": 7,              # 行动单位 instance_id
	"to": [2, -1],           # 仅 move：目标格 axial，用数组而非 Vector2i
	"target": 9,             # 仅 attack/skill 需要指向单位时：目标 instance_id
	"skill": "trex_bite",    # 仅 skill：Skills.SKILLS 的 key
	"args": {},              # 技能变量 X / 方向 / 选择集，一律放进 args
}
```

`args` 承载各技能的变量参数，具体 keys 由各技能的 `_apply` 约定（践踏要 `dest`、
生产要 `x`、双管齐下要 `dirs`）。**不要把技能专属字段提到顶层**——否则每加一个技能就动一次协议。

## 三、唯一入口

```gdscript
# src/core/action_layer.gd（新建）
class_name ActionLayer

static func apply_action(state: BattleState, tm: TurnManager, action: Dictionary) -> Dictionary
```

返回：

```gdscript
{
	"ok": true,
	"error": "",             # 失败时是错误码，见第五节
	"events": [ {…}, … ],    # 表现层要播的东西；由推演派生，不是权威数据
}
```

三条硬性约定：

1. **`apply_action` 是唯一会改动 `BattleState` 的公共入口。**
   `Rules.*` / `Skills.*` 保持纯函数或局部效果，不再被外部直接调用。
2. **校验全部前置。** 任何一步校验失败都在**改动任何状态、消耗任何随机数之前**返回。
   这是 P5 的教训（技能目标非法时仍扣充能），动作层必须从结构上杜绝。
3. **失败不消耗 RNG。** 否则回放与断线重连时骰序错位，确定性直接崩。

## 四、执行管线

```
① 序号检查       seq == state.next_seq（防重放/乱序）
② 阶段检查       state.phase == ACTION（game_over 时一律拒绝）
③ 归属检查       action.player == state.current_player
④ 单位检查       actor 存在、存活、owner == player、未被 STUN
⑤ 类型分派校验   见第五节；含 AP 余额与「本回合已做」标记
─────────── 以上全部只读，以下开始改状态 ───────────
⑥ 扣费          技能走 Skills.use_skill 的「先执行、成功才算账」；
                 AP 在技能成功之后才扣（见 §五 补充 4）
⑦ 应用效果       移动 / 攻击 / 技能
⑧ 打标记         has_moved / has_attacked / has_used_skill
⑨ 收尾           胜负判定 → 事件生成 → seq++
```

第 ⑨ 步的胜负判定每次动作后都跑：`state.loser() != -1` 时置 `state.winner`、
`state.game_over = true`，此后 ② 一律拒绝。**这是「主将死了还在换人」的修法。**

## 五、动作类型

| type | 校验 | 效果 | 扣费 | 打标记 |
|---|---|---|---|---|
| `move` | `to` ∈ `Rules.move_range(actor, state)`；`not actor.has_moved` | `state.move_unit()` | 1 AP | `has_moved` |
| `attack` | `target.position` ∈ `Rules.attack_range(actor, state)`；`not actor.has_attacked` | `Rules.resolve_attack()` | 1 AP | `has_attacked` |
| `skill` | `Skills.can_use(actor, skill)`；`not actor.has_used_skill`；技能自身校验 | `Skills.use_skill()` | `meta.ap_cost` | `has_used_skill` |
| `pass` | 仅 ①–④ | 无 | 1 AP | 无 |
| `end_turn` | 仅 ①–④ | `tm.end_action()` → 充能 → 结算 → 下一位 | 剩余全部放弃 | — |

补充三条：

- **`attack` 的「本回合已攻击」和 AP 是两套独立闸门**：3 AP 可以让三个不同单位各打一次，
  但同一单位只能打一次。判 `has_attacked` 在判 AP 之前，错误码要能区分。
- **`skill` 的 AP 费来自元数据**（`SKILLS[id].ap_cost`），目前全是 1，但别写死。
- **`end_turn` 不校验 AP**——行动点可以放弃，也可以带着剩余点数结束行动阶段。
- **`skill` 的归属要单独查**：`Skills.can_use()` 只查元数据与充能，不检查技能是否属于该单位。
  `_do_skill` 先用 `Skills.skills_of(actor.unit_id)` 过滤，不属于 → `invalid_skill`。
- **`skill` 的 AP 在成功之后才扣**：`Skills.use_skill` 自带「未生效不计费」
  （○ 退还、不占名额），若先扣 AP 就得写回滚。失败路径 AP 必须一动不动。

## 六、共享行动点 / 多单位动作（已实现）

「联合作战 / 群狼共舞 / 幻象分身」这三个能力让多个单位吃同一个行动点。动作格式：

- 共享同行成员放在 **`args.group: [instance_id…]`**，发起者是 `actor`；
- 每个成员都要通过 ④ 与「本回合未做该行动」；
- 移动按**相同位移**同时移动（`BattleState.shift_units`，落点各自可达）；
- 攻击打**同一目标**，每个成员独立掷骰；
- 技能全组同时发动（当前只支持「自爆」这种无目标、无失败分支的技能）。

> `args.members` 留给**技能自己**的单位列表（目前只有引导激光），不要和 `args.group` 混用。
> 两组单位可能不同：引导激光的参战单位是「能打到目标的己方单位」，不是共享行动小队。

### 6.1 攻击的变体（都由 `args` 表达）

| 变体 | 触发 | 字段 |
|---|---|---|
| 贯穿光束（翼龙普攻） | 单位带 `pierce_laser` 特性 | `args.dir: [q, r]`（6 方向之一） |
| 连续速射（游侠） | 单位带 `rapid_fire` 特性 | `args.mode: "rapid"`、`args.split: [{target, dice}…]` |
| 火力覆盖（机炮雷龙） | 单位带 `suppressive` 特性 | 第二击同 AP 免费，无需字段 |
| 势不可挡击退（剑甲龙） | 单位带 `unstoppable` 特性 | `args.push_dir: [q, r]` |

## 七、事件（events）

表现层**只读 events，不读状态**，也不参与规则判定。事件同时就是回放时的字幕。

```
{type: "moved",      actor: 7, from: [0,0], to: [2,-1]}
{type: "dice",       dice: [1,3,5], hits: 2, charges: 1}
{type: "damaged",    target: 9, amount: 2, blocked: 0}
{type: "damaged",    target: 4, amount: 1, indirect: true}   # 间接伤害（见下）
{type: "died",       target: 9, killer_owner: 0}
{type: "charged",    unit: 5, amount: 1}
{type: "status",     unit: 9, status: "stun", turns: 1}
{type: "game_over",  winner: 0, loser: 0}
```

**间接伤害事件**：引燃 / 燃烧弹波及 / 践踏 / 震地波 / 撕咬 / 流血等伤害在规则层内部结算，
没有各自的事件。`apply_action` 在动作结束时按「动作前后血量差」补发 `damaged`（带 `indirect: true`，
`amount` 为实际扣掉的血），规则：已有 `damaged` 事件的目标不重复报；技能发动者自身的血量变化
（叶木降林的代价）不算伤害；补发的事件排在第一个 `died` 之前，让表现层先飘字再淡出。
注意直接攻击的 `damaged.amount` 仍是名义命中数（未扣减伤），与 `indirect` 事件口径不同。

events 由推演派生，**不参与序列化**——对局状态只存「初始状态 + 动作序列」，
事件随时可以重放出来。这是无状态同步的前提。

## 八、错误码

失败时 `error` 取下列之一（中文串，直接可显示；需要稳定标识再加数字前缀）：

| 码 | 触发 |
|---|---|
| `seq_out_of_order` | 序号不符 |
| `not_action_phase` | 阶段不对 / 对局已结束 |
| `not_your_turn` | 非当前玩家 |
| `no_such_unit` / `unit_dead` / `not_your_unit` / `unit_stunned` | ④ 失败 |
| `no_action_points` | AP 耗尽 |
| `already_moved` / `already_attacked` / `already_used_skill` | 标记拦截 |
| `invalid_skill` | 技能不存在，或不属于该单位 |
| `cannot_use_skill` | `Skills.can_use` 为假（充能不足等） |
| `skill_failed` | 技能自身校验失败（目标不相邻 / 参数语义非法）——不扣 AP、不扣 ○、不占名额 |
| `invalid_group` | `args.group` 含非法或**重复**成员（重复会让同一单位多位移 / 多攻击） |
| `invalid_target` / `unreachable` / `bad_args` | ⑤ 目标或参数非法（`bad_args` 含 args 过线类型错误） |

## 九、与序列化 / 联网 / 回放

动作层定死后，剩下两件紧跟着：

1. **`BattleState.to_dict()` / `from_dict()`** ✅（R4.5 已完成）：
   初始状态（种子、玩家、部署结果）序列化，之后只追加动作。
   重放 = `from_dict(initial)` 后逐条 `apply_action`，末尾状态逐字段一致
   （`tests/test_serialization.gd` 72 项）。
2. **联网**：服务端只做「校验 + 广播 + 存序列」，不做推演也行——双方本地推。
   房间消息体就是 `{room, seat, action}`，`seq` 是天然的去重键。

### 9.1 快照格式（v1）

```gdscript
{
	"version": 1,                  # BattleState.SERIALIZE_VERSION，改字段就 +1
	"rng_state": "1234567890",     # 字符串！64 位整数，JSON number 存不下
	"players": [{race, action_points, boss_id}…],
	"units": [ UnitInstance.to_dict()… ],   # 按 id 升序
	"current_player", "phase", "turn_number", "next_seq",
	"game_over", "winner", "next_id",
}
```

单位项：`id / unit_id / owner / pos:[q,r] / hp / charges / statuses / 五个行动标记 /
surge / attacks_this_turn / attacked_targets / straight_move_dist / straight_move_dir:[q,r] /
damage_taken_this_turn / absorbed_units / is_illusion`。

**`occupancy` 不单独存**：完全由 units 的坐标派生，重建时顺带校验（重复 id、同格两单位都拒绝）。

### 9.2 三条不能破的

1. 存 `rng.state` 而**不是** seed——中途快照必须接着原来的骰序继续推；
2. 存 `_next_id`——否则恢复后新生产的单位会覆盖既有 id；
3. units 按 id 升序重建——`Dictionary` 保持插入序，顺序变了会让「取第一个匹配」的
   规则（光环等）选到不同对象。

## 十、实现顺序（每步独立可测）

| 步 | 内容 | 验收 |
|---|---|---|
| R4.1 ✅ | `ActionLayer.apply_action` 骨架 + `move` + `pass` + `end_turn` | ✅（`tests/test_r4.gd`） |
| R4.2 ✅ | `attack` 接入 + `already_attacked` | ✅ 攻击闸门 / 击杀主将 / 隐匿解除（`tests/test_r4.gd`） |
| R4.3 ✅ | `skill` 接入 + 四套闸门 + args 过线 | ✅ 归属/名额/AP/can_use、数组坐标、失败零副作用 |
| R4.4 ✅ | 胜负接线 + `state.game_over` / `state.winner` | ✅ 主将阵亡后任何动作被拒；`winner` 正确；部署阶段不误判 |
| R4.5 ✅ | `to_dict` / `from_dict` / `to_json` / `from_json` + 重放一致性 | ✅ `tests/test_serialization.gd` 72 项：往返深比较、RNG 续推、中途快照续推、破坏性输入 |

同时收口：`rules-reference.md` 第 162 行「动作层未接线」、`engine-gaps.md` 第一节第一行，
每完成一步就划掉一条。

## 十一、已裁定（2026-12-08，用户确认）

| # | 问题 | 裁定 | 实现影响 |
|---|---|---|---|
| 1 | 充能阶段是否需要玩家交互？ | **不需要** | `end_turn` 一口气跑完 充能 → 结算 → 换人，无中间动作 |
| 2 | 召唤/生产出的单位能否当回合行动？ | **能** | **不加** `spawned_this_turn` 标记；新单位立即享有全部行动权限 |
| 3 | 结束回合时剩余 AP 是否有收益？ | **没有** | `end_turn` 直接丢弃剩余 AP，不转换、不结算收益 |
| 4 | 魔王模式是否并入 R4？ | **不并入**，做成之后再议 | AP 建模只覆盖 3 点的标准模式，不预留魔王模式分支 |

> 第 2 条是规则层面的裁定（原 PPT 未写），已同步写入 [rules.md](rules.md) 第五节。
