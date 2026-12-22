# 文档索引

> Magic & Machines（机械魔法战棋电子化）本地文档导航。

## 项目文档（docs/）

| 文档 | 内容 |
|---|---|
| [handoff.md](handoff.md) | **交接文档：下次从这里继续**（停点 / 下一步的具体做法 / 坑） |
| [todo.md](todo.md) | **待办任务**（序列化 / 开局装配层 / 表现层 + 已移出范围的事项） |
| [rules-reference.md](rules-reference.md) | **规则手册全文**（v10 PPT 9 页原文提取：目标/回合/战斗/概念/状态/设置/魔王模式） |
| [rules.md](rules.md) | 规则裁定记录（20 条，优先级最高；冲突时以本文为准） |
| [roadmap.md](roadmap.md) | 项目目标 + 里程碑进度（M0–R6）+ 测试统计 |
| [units.md](units.md) | 22 单位速查表（数值/颜色/技能/扩展包） |
| [gdd.md](gdd.md) | **游戏设计文档（GDD）**：愿景 / 核心循环 / 阵营对立 / 平衡 / 视觉方向 |
| [archive/r3-progress.md](archive/r3-progress.md) | 〔归档〕R3 技能系统进度清单 |
| [archive/engine-gaps.md](archive/engine-gaps.md) | 〔归档〕引擎层已知缺口 |
| [action-layer.md](action-layer.md) | **动作层契约（R4）**：动作格式 / 执行管线 / 错误码 / 实现顺序 |
| [card-text.md](card-text.md) | 24 页卡牌原文（含扩展包标注） |
| [deployment.md](deployment.md) | 部署规则 + **2 人局可选位坐标（已从 PPT 还原）** |
| [assets.md](assets.md) | 视觉素材索引（已入库 `assets/`，含 文件 → 单位 对照） |
| [ui-combat-info.md](ui-combat-info.md) | 战斗信息呈现设计依据（血条 / 名称 / 状态图标；参考游戏 + 五条原则 + 实现对照） |

## 根目录

| 文件 | 内容 |
|---|---|
| [README.md](../README.md) | 项目概述 + 核心设计决定 + 架构原则 + 工具链 |
| [CHANGELOG.md](../CHANGELOG.md) | 更新日志（按里程碑批次） |
| [CLAUDE.md](../CLAUDE.md) | **当前进度 + 不可违反的约束**（进入目录自动加载） |
| [project.godot](../project.godot) | Godot 工程配置 |
| [export_presets.cfg](../export_presets.cfg) | Web 导出预设 |

## 代码结构（src/）

| 路径 | 职责 |
|---|---|
| `src/core/hex_grid.gd` | 六边形几何（axial/cube、距离、邻格、直线、视线、锥形） |
| `src/core/unit_data.gd` | 22 单位静态数据表 + 骰面颜色枚举 |
| `src/core/combat.gd` | 命中骰掷骰与判定（种子 RNG） |
| `src/core/unit_instance.gd` | 单位运行实例（HP/充能/状态/移动/攻击） |
| `src/core/battle_state.gd` | 对局状态（占位/单位/玩家/阶段/RNG/胜负）+ 快照序列化 |
| `src/core/game.gd` | **开局装配层**：2 人开局、动作转发、快照续局、可用动作查询 |
| `src/core/deployment.gd` | 部署规则 + 主将对位顶点 |
| `src/core/rules.gd` | 移动/攻击/伤害/死亡结算（统一入口） |
| `src/core/stats.gd` | 有效数值（基础 + 状态 + 光环） |
| `src/core/triggers.gd` | 触发钩子（回合开始/结束/受伤/造成伤害） |
| `src/core/skills.gd` | 技能元数据 + 效果逻辑（N 选 1） |
| `src/core/turn_manager.gd` | 回合状态机 |
| `src/core/action_layer.gd` | **动作层**：唯一状态变更入口（校验/扣费/效果/胜负） |
| `src/render/hex_layout.gd` | 六边形布局（表现层） |
| `src/render/view_model.gd` | **视图模型**：核心状态 → 棋子/高亮/文案（纯函数，无头可测） |
| `scenes/main.gd` / `main.tscn` | **可玩界面**：开局、选中高亮、移动/攻击/技能、回合流转 |

## 测试（tests/）

| 文件 | 覆盖 |
|---|---|
| `test_all.gd` | core（几何/战斗/数据）98 |
| `test_r1.gd` | 回合/部署/部署位 73 |
| `test_r2.gd` | 移动/攻击 19 |
| `test_r3.gd` | 技能 195 |
| `test_fixes.gd` | P1–P19 缺陷回归 470 |
| `test_r4.gd` | 动作层（R4.1–R4.4）129 |
| `test_serialization.gd` | 序列化与重放一致性（R4.5）72 |
| `test_game.gd` | 开局装配层（T2）130 |
| `test_view_model.gd` | 表现层视图模型（T3）66 |
| `test_main_scene.gd` | 场景冒烟：真实实例化 main.tscn（T3）104 |
| `test_ai.gd` | AI 贪心（v3）34 |
