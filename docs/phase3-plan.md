# 阶段 3：扩展内容开发 · 规划

> 目标：把矮人/虫族/兽人 + 龙/精灵扩展单位真正做进游戏（可部署、可对战），配合付费解锁。
> 前置：阶段 0（种族表化）+ 阶段 1（dlc 标记）+ 阶段 2（Entitlements 接口）已完成。

## 输入（已就绪）

- `docs/races-data.md` — 5 种族全量单位数据（属性/△特性/★技能/dlc 归属）
- `~/Desktop/机械魔法战棋/3D模型储备/` — 39 个 GLB + 立绘（扩展 6 + 矮人 11 + 虫族 11 + 兽人 11），规格统一（8.5k–11.5k 三角面、1K JPEG 贴图、无动画）

## 开源架构（3.0）

Git 子模块分离 public/private：

```
magic-machines（public，基础版开源）
└── assets/dlc/（submodule → magic-machines-dlc，private）
    ├── models/   39 个 GLB
    ├── art/      立绘 png
    └── data/     单位数据表
```

- 公开：战棋引擎 + 基础版 dragon/elf + 权益接口框架（`Entitlements`/`RaceData`/`DLC_UNITS`）
- 私有：3D 模型 + 立绘 + 单位设计数据（商业资产）
- `Web` 导出 preset 已排除 `assets/dlc/*`（双保险）

## 任务拆解

| 步骤 | 内容 | 依赖 | 风险 |
|---|---|---|---|
| **3.0 开源架构** | 建 private 仓库 + `assets/dlc/` 变 submodule + 迁模型/立绘/数据 | 无 | 低（纯 Git） |
| **3.1 模型导入** | 39 个 GLB 入库 + 中文名→unit_id 匹配 + 配置 model_path | 3.0 | 低 |
| **3.2 单位数据** | `races-data.md` → 导入 UnitData（属性/颜色/类型/主将/召唤物） | 3.1 | 低（纯数据） |
| **3.3 技能实现** | 新单位 △特性/★技能逻辑（每族独特机制）→ 任务书见 [`docs/phase3-3-skills-plan.md`](phase3-3-skills-plan.md) | 3.2 | **高**（最大工作量） |
| **3.4 AI 泛化** | 新种族对局走通用 AI（「龙vs精灵」策略留作特例） | 3.3 | 中 |
| **3.5 选择界面** | 5 种族选择 + 未解锁灰显（`Entitlements.has_race`） | 3.2 | 中 |
| **3.6 测试导出** | 全量回归 + 本地 macOS 导出 | 全 | 低 |

## 依赖顺序

```
3.0 → 3.1 → 3.2 ─┬→ 3.3 → 3.4
                  └→ 3.5
                       └→ 3.6
```

## 关键决策点（3.2 已定）

- 单位数据放 private `data/`（JSON）还是继续硬编码 `unit_data.gd`？
  → **已决策（3.2）：继续硬编码在 `unit_data.gd` 的 `UNITS` 表 + `DLC_UNITS`**。理由：模型已进 private submodule，数据表本身不含商业资产（数值/文案），硬编码避免启动时 JSON 加载链路；发行期若需「数据与代码分离」再迁。
- 每个种族的主将（黑色单位）：矮人国王 / 虫族女王 / 兽人族长。✅ 已写入（`is_boss=true`）。
- 召唤物/建筑/载具标记：诞育之巢（建筑，move=0）、兽人战车 + 大型扑翼机（载具，attack=0）、狮鹫 / 异变兽 / 狼灵（召唤物，`is_summon=true`）。✅ 已写入。
