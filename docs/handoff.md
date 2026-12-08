# 交接：下次从这里继续

> 更新于 2026-12-08。分支 `main`，工作区干净，**465 项断言全绿**（R4.2 attack 完成）。
> 这份文档只回答一个问题：**下次打开项目，从哪一行接着写。**

## 一、一分钟恢复上下文

按顺序读三份，不要通读全部文档：

1. `README.md` —— 架构原则（规则引擎与表现层解耦、无状态同步、确定性）
2. `docs/action-layer.md` —— 动作层契约，**§十 那张表就是剩余任务清单**
3. 本文 —— 当前停点与下一步的具体做法

然后跑一遍基线，确认环境没坏：

```bash
cd ~/magic_machines
for t in test_all test_r1 test_r2 test_r3 test_fixes test_r4; do
  printf "%-12s " "$t"
  godot --headless --path . --script res://tests/$t.gd 2>&1 | grep -E "通过|失败" | tail -1
done
```

期望：87 / 65 / 19 / 116 / 84 / 94。

## 二、停在哪

R3 技能系统告一段落（主动 22 + 被动 9 已实现，剩 10 个里 5 个依赖共享行动点，见下）。

**R4 动作层做完了 R4.1、R4.2 和 R4.4**：

- `src/core/action_layer.gd` —— `ActionLayer.apply_action()` 是唯一改动 `BattleState` 的公共入口
- 已接入 `move` / `attack` / `pass` / `end_turn`
- 胜负接线完成：`state.game_over` / `state.winner` / `BattleState.all_bosses_deployed()`
- `skill` 仍返回 `not_implemented`

**已知半开放状态**：绕过 `ActionLayer` 直接调 `Rules.resolve_attack()` / `Skills.use_skill()`
仍能无限次攻击 / 施放技能。在 R4.3 接完之前，规则库对外仍是敞开的。

## 三、下一步：R4.3 技能接入

> R4.2（attack）已完成落地（`_do_attack`，验收见 `tests/test_r4.gd`）。
> 下面 §3.1–3.5 是 R4.2 的实现记录；R4.3 照同一模子实现 `_do_skill()`，
> 闸门顺序：`already_used_skill` → `no_action_points` → `Skills.can_use`。

### 3.1 要改的文件

只有一个：`src/core/action_layer.gd` 里的 `apply_action()` 分派分支。

```gdscript
"attack":
	err = _do_attack(state, tm, action, events)
```

把现在 `"attack", "skill":` 合并成 `not_implemented` 的那一行拆开。

### 3.2 `_do_attack()` 的实现顺序（严格照 `_do_move` 的模子）

```
1. _resolve_actor()                    → 单位存在/存活/归属/未晕眩
2. actor.has_attacked                  → "already_attacked"     ← 单位级闸门先判
3. tm.current_action_points() <= 0     → "no_action_points"     ← 玩家级闸门后判
4. target = state.units[action.target] → 存在 / 存活
5. Rules.attack_range(actor, state) 的键里是否含 target.position
                                       → "invalid_target"
──────── 以上全部只读 ────────
6. tm.spend_action_point()
7. r = Rules.resolve_attack(actor, target, state)
8. actor.has_attacked = true
9. 把 r 转成 events
```

**第 5 步的返回结构已经确认过**：`Rules.attack_range()`（`rules.gd:54`）返回
`{ Vector2i 目标格: true }`。所以判的是 `range_dict.has(target.position)`，不是 `has(target.id)`。
⚠️ `attack_range` 已经排除了友军、隐匿单位和视线外的格子——**不要重复实现这些判断**。

**`resolve_attack()` 的返回结构**（`rules.gd:98`）：

```gdscript
{"dice": Array, "hits": int, "charges": int, "killed": bool, "defender_id": int}
```

### 3.3 必须守住的两条

1. **`Rules.resolve_attack()` 会消耗 RNG。** 第 6 步之后才允许调用它。
   任何校验失败必须发生在它之前，否则回放时骰序错位、确定性直接崩。
2. **命中 0 不造成伤害。** 中毒 / 魔力激荡以「命中」为前提（rules.md 第 18 条，
   P1 缺陷）。攻击走的是 `resolve_attack`，这里已经是对的，但**测试要从动作层路径验证一次**，
   不能只有 P1 在 `Rules` 层的旧断言。

### 3.4 events 转换

```gdscript
{"type": "dice",    "dice": r["dice"], "hits": r["hits"], "charges": r["charges"]}
{"type": "damaged", "target": target.id, "amount": r["hits"]}
{"type": "died",    "target": r["defender_id"]}          # 仅 killed
{"type": "charged", "unit": actor.id, "amount": r["charges"]}  # 仅 charges > 0
```

事件只给表现层看，不参与规则、不进序列化。格式见 `docs/action-layer.md` §七。

### 3.5 验收（写进 `tests/test_r4.gd` 的新段落）

- [ ] 同单位第二次攻击 → `already_attacked`，且不扣 AP、不推进 seq
- [ ] AP 已耗尽时的攻击 → `no_action_points`
- [ ] 射程外目标 → `invalid_target`，不消耗 RNG
- [ ] 打友军 → `invalid_target`
- [ ] 打隐匿单位 → `invalid_target`
- [ ] 命中 0 → 目标不掉血，事件里 `hits == 0`
- [ ] 击杀 → `died` + `game_over`（主将时）
- [ ] 攻击后 `has_attacked` 为真
- [ ] 攻击解除隐匿（`resolve_attack` 已内置，验一次即可）

> 骰子确定性靠固定种子。`_mk(seed)` 已支持传种子，直接复用。

## 四、之后的任务队列

| 顺序 | 任务 | 文档 | 说明 |
|---|---|---|---|
| 1 | ~~R4.2 attack~~ ✅ | `action-layer.md` §十 | 已完成（`_do_attack`，94 项断言） |
| 2 | R4.3 skill | `action-layer.md` §十 | 三套闸门：AP / ○ / N 选 1；P5 回归要进新路径 |
| 3 | R4.5 序列化 | `action-layer.md` §九 | `to_dict` / `from_dict` + 重放一致性 |
| 4 | R3 剩余 10 技能 | `r3-progress.md` §三 | 其中 5 个依赖共享行动点（`args.members` 钩子已留），建议排在 R4 之后 |
| 5 | R5 表现层 | `roadmap.md` | `scenes/main.gd` 仍是 M0 灰盒，等 R4 接口稳定 |
| 6 | R6 联网 | `roadmap.md` | WebSocket；动作层已定，协议可直接复用 |

`engine-gaps.md` §三 还有 4 条已知不一致，优先级低于上面。

## 五、容易踩的坑（都是这轮实际踩到的）

1. **`BattleState.loser()` 在「主将还没部署」时返回 0。** `is_boss_alive()` 对未部署返回 false，
   所以胜负判定必须先过 `all_bosses_deployed()`。R4.1 已修，新代码别绕开。
2. **`apply_action` 的参数是 `Dictionary` 类型。** 传 String / null 是编译期错误，
   所以「非字典动作」这类防御是死代码，不要在测试里再写。
3. **`end_turn` 不重置上家单位的标记。** 这是 P8 修完的正确语义（只清新玩家的）。
   写测试时别断言成「结束回合后全清」。
4. **轴向坐标走线是数组 `[q, r]`**，不是 `Vector2i`——JSON 过不了自定类型。
   `ActionLayer._parse_pos()` 负责解析，接受 int 和 float（JSON 数字可能解析成 float）。
5. **`_parse_pos` 的返回值是 Variant**，用 `if to == null` 判空，不要强转 `Vector2i`。

## 六、提交约定

- 测试先行：新功能先写断言，跑红，再实现，再跑绿
- 提交信息中文，结尾固定：
  ```
  Co-Authored-By: Claude <noreply@anthropic.com>
  ```
- 文档里的断言数要同步：`README.md`、`docs/roadmap.md`、`docs/r3-progress.md`、`docs/README.md`
