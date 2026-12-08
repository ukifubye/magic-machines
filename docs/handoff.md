# 交接：下次从这里继续

> 更新于 2026-12-09。分支 `main`，**806 项断言全绿**（T2 开局装配层完成）。
> 这份文档只回答一个问题：**下次打开项目，从哪一行接着写。**

## 一、一分钟恢复上下文

按顺序读三份，不要通读全部文档：

1. `README.md` —— 架构原则（规则引擎与表现层解耦、无状态同步、确定性）
2. `docs/action-layer.md` —— 动作层契约，**§十 那张表就是剩余任务清单**
3. 本文 —— 当前停点与下一步的具体做法

然后跑一遍基线，确认环境没坏：

```bash
cd ~/magic_machines
for t in test_all test_r1 test_r2 test_r3 test_fixes test_r4 test_serialization test_game; do
  printf "%-20s " "$t"
  godot --headless --path . --script res://tests/$t.gd 2>&1 | grep -E "通过|失败" | tail -1
done
```

期望：87 / 65 / 19 / 193 / 111 / 129 / 72 / 130。

## 二、停在哪

**R3 技能全部完成**（24 主动 + 17 被动），**R4 动作层全部完成**（含 R4.5 序列化）：

- `src/core/action_layer.gd` —— `ActionLayer.apply_action()` 是唯一改动 `BattleState` 的公共入口
- 已接入 `move` / `attack` / `skill` / `pass` / `end_turn`（R4.1–R4.4 全部落地）
- 胜负接线完成：`state.game_over` / `state.winner` / `BattleState.all_bosses_deployed()`
- 快照：`BattleState.to_dict / from_dict / to_json / from_json / validate_dict`（R4.5）
- 本批把被动从「按 unit_id 硬编码」改成了 **trait 表**（`UnitData.TRAITS`），
  不屈龙魂才能动态获得阵亡单位的 △ / ★

**下一步是 T2 开局装配层**（`docs/todo.md`）：目前没有任何代码把「部署 → `begin_turn`」串起来。

`skill` 的闸门顺序（`_do_skill`）：归属 `invalid_skill` → `already_used_skill`
→ AP（`meta.ap_cost`）→ `Skills.can_use` → `_parse_skill_args` → 执行。

**本轮顺带修掉 P10–P15**（见 `engine-gaps.md` §二），其中两条改了既有语义：

- P13「满血回血」现在**判失败**（不扣 ○、不占名额），但**满血且中毒/流血时依然可施放**——
  因为生命回复还负责清除状态（rules.md #2/#3）。`test_r3` 的旧断言已同步改写。
- P15 攻击的 `died` 事件改为「前后差集」，燃烧弹/引燃连带击杀都会上报。

## 三、下一步：T3 表现层接入

引擎侧已经完整：`Game` 能开局、能接动作、能快照续局。现在把 `scenes/main.gd` 从灰盒接上来。
做法见 `todo.md` T3。

建议顺序（每步都能在编辑器里看见效果）：

1. **开局**：`Game.start(seed, sides)` 开一局固定阵容，按 `state.units` 生成占位棋子
   （`CylinderMesh` / `BoxMesh` 即可，先不接 Tripo3D）。主将和普通单位用不同颜色区分。
2. **选中与高亮**：点棋子 → `game.available_for(unit_id)` 拿到可走格 / 可打目标 / 可用技能，
   用地砖材质高亮。可打目标用另一套颜色，别和可走格混。
3. **提交动作**：点目标格 → `game.apply({...})` → 按返回的 `events` 播放。
   `moved` / `damaged` / `died` / `dice` 先只做「更新棋子位置 + 血量数字」，动画后置。
4. **回合按钮**：结束回合 → `{type: "end_turn"}`；顶部显示当前玩家、AP、回合数。
5. **部署界面**（最后做）：`Deployment.deploy_slots()` 给可选位，玩家摆完再 `Game.start`。

表现层只读 `state` 与 `events`，**不要在其中做任何规则判定**——所有合法性都来自
`available_for()` 与 `apply()` 的返回值。

**一个坑**：`events` 里的 `dice` 事件 `hits = -1` 表示贯穿攻击（每个目标各自算命中），
播放时别把它当成「-1 点伤害」。

## 四、之后的任务队列

| 顺序 | 任务 | 文档 | 说明 |
|---|---|---|---|
| 1 | ~~R4.1 move/pass/end_turn~~ ✅ | `action-layer.md` §十 | 97 项 |
| 2 | ~~R4.2 attack~~ ✅ | `action-layer.md` §十 | 94 项 |
| 3 | ~~R4.3 skill~~ ✅ | `action-layer.md` §十 | 129 项（含技能闸门 / args 过线 / 事件） |
| 4 | ~~R4.5 序列化~~ ✅ | `action-layer.md` §九 | 全部完成（`tests/test_serialization.gd` 72 项） |
| 5 | ~~R3 剩余 10 技能~~ ✅ | `r3-progress.md` §三 | 全部完成（193 项，含共享行动点 / trait 化 / 不屈龙魂） |
| 6 | 开局装配层（新） | `todo.md` T2 | 目前**没有任何代码**从部署阶段走到 `begin_turn`，一盘游戏跑不起来 |
| 7 | R5 表现层 | `todo.md` T3 | `scenes/main.gd` 仍是 M0 灰盒，等 R4 接口稳定 |
| 8 | R6 联网 | `roadmap.md` | WebSocket；动作层已定，协议可直接复用 |

`engine-gaps.md` §三 还有 4 条已知不一致，优先级低于上面。

## 五、容易踩的坑（都是实际踩到的）

1. **`BattleState.loser()` 在「主将还没部署」时返回 0。** 胜负判定必须先过 `all_bosses_deployed()`。
2. **`apply_action` 的参数是 `Dictionary` 类型。** 传 String / null 是编译期错误。
3. **`end_turn` 不重置上家单位的标记。** 只清当前玩家（P8 语义）。
4. **轴向坐标走线是数组 `[q, r]`**，不是 `Vector2i`；`_parse_pos()` 负责解析。
5. **`_parse_pos` 的返回值是 Variant**，用 `if to == null` 判空。
6. **技能的 AP「先执行、成功后再扣」**：`Skills.use_skill` 自带「未生效不计费」，
   在它之前扣 AP 就得写回滚逻辑。失败路径必须连 AP 一起不动。
7. **技能归属要单独查**：`Skills.can_use` 不检查技能是否属于该单位，
   `_do_skill` 里先按 `Skills.skills_of(actor.unit_id)` 过滤，否则任意单位都能放任意技能。
8. **改 `deal_damage` 返回值要顺手改全部调用方**：`deal_damage()` 仍返回 bool，
   「实际伤害」走 `deal_damage_ex()["actual"]`——战意汹涌按它记 ○。
9. **`trait` 是 GDScript 关键字**，不能当参数名用（会报 Expected parameter name）。用 `trait_id`。
10. **共享行动点用 `args.group`，技能自己的单位列表用 `args.members`**，两者不要混用。
11. **`resolve_attack` 不打「已攻击」标记**：★撕咬 / 引导激光也走这条管线，
    但「攻击」和「技能」是两种独立行动。标记只在 `_do_attack` 里打。
12. **新增被动一律走 `UnitData.TRAITS`**，别再写 `unit_id ==`；否则不屈龙魂吸收不到。
13. **`rng.state` 是 64 位整数**，JSON number 存不下：快照里存成字符串，读回来 `int()`。
   测试里发现过 `Dictionary` 深比较用 `==` 不靠谱，断言统一用自己写的 `_deep_eq`。
14. **快照校验要挡住结构性坏数据**：重复 unit id、两个单位同格，都会让 `occupancy`
    静默损坏且后续规则全部错位，所以放在 `validate_dict` 而不是 `from_dict` 里逐个兜。

## 六、提交约定

- 测试先行：新功能先写断言，跑红，再实现，再跑绿
- 提交信息中文，结尾固定：
  ```
  Co-Authored-By: Claude <noreply@anthropic.com>
  ```
- 文档里的断言数要同步：`README.md`、`docs/roadmap.md`、`docs/r3-progress.md`、`docs/README.md`、`CLAUDE.md`
- `project.godot` 里的 `MCPRuntimeBridge` 等 3 个 autoload 是编辑器插件临时注入的，**不要提交**
