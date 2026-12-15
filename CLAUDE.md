# CLAUDE.md

GDScript 项目（Godot 4.7）。Hex 战棋桌游的电子化版：`src/core/` 是纯逻辑规则引擎，
必须能脱离场景树无头运行；`scenes/` 是表现层。

## 当前进度

**R3 技能 + R4 动作层 + 序列化 + 装配层 + 表现层 + AI v3 + 16 单位 3D 模型 + 阵营选择全部完成。
下一步：AI 阵型改造 / 卡面接入技能面板 / 胜负结算 / 音频 / 联网（R6），顺序见 `docs/todo.md`。**

恢复上下文只需读 `docs/handoff.md`（停点、下一步的具体实现顺序、已知陷阱都在里面）。
任务队列见 `docs/todo.md`。

## 基线

```bash
for t in test_all test_r1 test_r2 test_r3 test_fixes test_r4 \
         test_serialization test_game test_view_model test_main_scene test_ai; do
  printf "%-20s " "$t"
  godot --headless --path . --script res://tests/$t.gd 2>&1 | grep -E "通过|失败" | tail -1
done
```

期望 98 / 73 / 19 / 195 / 470 / 129 / 72 / 130 / 66 / 46 / 34，合计 **1332**。

## 不可违反的约束

1. **确定性**：随机数只走 `state.rng`（对局种子）。规则层禁止 `randf()` / `randi()`。
   遍历顺序不得依赖 `Dictionary` 插入序。
2. **`ActionLayer.apply_action()` 是唯一改 `BattleState` 的公共入口。**
   校验全部前置；失败时不改状态、不消耗 RNG、不推进 `state.next_seq`。
3. **`src/core/` 不 import 任何场景/节点。** 表现层只读 `events`，不参与规则判定。
4. **坐标过线一律用数组 `[q, r]`**，不要用 `Vector2i`（JSON 序列化不了自定类型）。
5. **胜负判定先过 `BattleState.all_bosses_deployed()`**：未部署时 `loser()` 会误判阵亡。

## 提交

测试先行；提交信息用中文；结尾固定 `Co-Authored-By: Claude <noreply@anthropic.com>`。
改动后同步文档里的断言数（`README.md`、`docs/roadmap.md`、`docs/r3-progress.md`、`docs/README.md`）。
