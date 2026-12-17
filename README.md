# Magic & Machines

原创六边形战棋桌游的电子游戏版。目标形态：单机对战 + 联网对战。

## 在线试玩

- **GitHub Pages**：https://ukifubye.github.io/magic-machines/ （每次 `git push main` 自动构建部署）
- **itch.io**：https://ukifubye.itch.io/magic-machines/ （网页版，浏览器即玩）

## 核心设计决定

| 项目 | 决定 |
|---|---|
| 棋盘 | 六边形网格，自中心格向外 **5 层**（半径 r=5，共 `3r(r+1)+1` = **91 格**） |
| 联网模型 | **无状态同步**：只传"谁在何时对什么做了什么动作"，双方各自确定性推演 |
| 引擎 | Godot 4.7.2 / GDScript |
| 渲染 | `gl_compatibility` |
| 物理 | Jolt Physics（3D） |

## 架构原则

**规则引擎必须与表现层彻底解耦。** 棋盘逻辑不能依赖任何渲染节点，
要能脱离场景树单独运行。这样 AI 对手、单元测试、对局回放、断线重连
全部建立在同一套确定性核心之上，而不是各写一遍。

### 无状态同步带来的硬约束

既然是各自推演，**任何一处不确定性都会导致双方棋盘分叉**，且回放和
断线重连也会跟着错。因此：

- 所有随机数必须走同步种子的 `RandomNumberGenerator`，禁止裸 `randf()`
- 遍历顺序必须确定（不要依赖 `Dictionary` 的插入顺序做规则判定）
- 浮点参与规则计算的地方尽量收敛，或改用整数运算（格子坐标天然是整数）

## 目录规划

```
addons/          引擎插件（提交入库，保证 clone 即用）
  godot_mcp/     编辑器 MCP —— 让 AI 直接操作 Godot 编辑器
  tripo_bridge/  Tripo3D 模型生成桥接
src/
  core/          规则引擎（纯逻辑层，可无头测试）
  render/        表现层（棋盘布局 / 视图模型）
  ai/            AI 对手（v4：24 技能全量 + 战术 + 种族阵型）
scenes/          场景（完整可玩：标题选阵营/布阵/战斗/AI 托管/3D 模型/德鲁伊变形）
tests/           无头测试（14 套，共 1678 项断言）
assets/audio/    背景音乐（scripts/gen_bgm.py 合成，无外部素材）
scripts/         生成脚本（字体子集 / BGM / 贴图）
docs/            项目文档（见 docs/README.md 索引）
```

规则设计决定见 `docs/rules.md`；游戏设计总览见 `docs/gdd.md`；开发计划见 `docs/roadmap.md`；单位/素材速查见
`docs/units.md` 与 `docs/assets.md`。

## 本地开发

需要 Godot 4.7+。用编辑器打开本目录即可。

`addons/godot_mcp` 已随仓库提交，启用状态下会注入 3 个 autoload
（`MCPRuntimeBridge` / `MCPInputBridge` / `MCPScreenshotBridge`），
禁用插件时会自动移除。

## 工具链

- [Godogen](https://github.com/htdt/godogen) —— Claude Code 技能包（`engine-guide` / `asset-gen`）
- [godot-mcp](https://github.com/mkdevkit/godot-mcp) —— 编辑器 MCP，173 个工具，WebSocket 6505
- [Tripo3D](https://tripo3d.ai) —— 3D 模型生成

## 音频资产

| 名称 | 说明 | 时长 / 用途 | 路径 | 来源 |
|---|---|---|---|---|
| bgm_title | 标题 / 布阵：A 小调 72 BPM，垫音 + 铃音琶音 | 8 小节 / 26.7 s 循环 | `assets/audio/bgm_title.wav` | `scripts/gen_bgm.py` 合成，免费 |
| bgm_battle | 战斗：D 小调 96 BPM，低音脉冲 + 轻鼓点 + 弦乐 | 8 小节 / 20.0 s 循环 | `assets/audio/bgm_battle.wav` | `scripts/gen_bgm.py` 合成，免费 |
| 12 种音效 | 点击 / 移动 / 骰子 / 命中 / 死亡 / 回合 / 胜负… | 0.1–0.8 s | 运行时由 `scenes/battle_fx.gd` 合成 | 代码合成，免费 |

重新生成 BGM：`python3 scripts/gen_bgm.py`（需要 numpy），然后 `godot --headless --import`。
