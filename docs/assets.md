# 视觉素材（已入库）

> 原素材在 `~/Desktop/机械魔法战棋/`，已全部复制进仓库 `assets/`（约 9.6 MB）。
> 本文件是「文件 → 单位 / 状态」的对照表，也是渲染层取材的唯一索引。
> 设计源文件（`*.pptx`）**未入库**，见文末说明。

## 目录

```
assets/
  units/   单位立绘 21 个（jpg/png）
  tokens/  状态标记 11 个（png）
  cards/   卡面 22 张 + 卡背 2 张（png）
```

## units/（单位立绘）

| 文件 | `unit_id` | 单位 |
|---|---|---|
| `龙族机械龙王.jpg` | `mechanical_dragon_lord` | 机械龙王 |
| `龙族风神翼龙.jpg` | `wind_pterosaur` | 风神翼龙 |
| `龙族剑甲龙.jpg` | `sword_armor_dragon` | 剑甲龙 |
| `龙族传送门.jpg` | `space_portal` | 空间传送门 |
| `龙族热能工厂.jpg` | `heat_factory` | 热能工厂 |
| `龙族自爆迅龙*3.jpg` | `self_destruct_raptor` | 自爆迅龙（3 只同框） |
| `龙族霸王龙.jpg` | `vibranium_t_rex` | 振金霸王龙 |
| `龙族机炮雷龙.jpg` | `gatling_thunder_dragon` | 机炮雷龙 |
| `精灵女王.jpg` | `elf_queen` | 精灵女王 |
| `精灵游侠.jpg` | `wood_elf_ranger` | 木精灵游侠 |
| `精灵法师.jpg` | `high_elf_mage` | 高等精灵法师 |
| `精灵黄金树人.jpg` | `golden_treant` | 黄金树人 |
| `精灵王子.jpg` | `elf_prince` | 精灵王子 |
| `精灵王子幻象.jpg` | `elf_prince`（幻象） | 精灵王子的幻象分身 |
| `精灵德鲁伊.jpg` | `druid` | 德鲁伊 |
| `精灵德鲁伊熊.jpg` | `druid`（荒野形态） | 德鲁伊的熊形态 |
| `精灵圣武士.jpg` | `dark_elf_paladin` | 暗精灵圣武士 |
| `精灵召唤兽 *3.jpg` | `wolf_spirit` | 狼灵召唤兽（3 只同框） |
| `龙族族徽.jpg` / `精灵族徽.jpg` | — | 种族徽记 |
| `Picture143.png` | — | 用途待识别 |

> 立绘覆盖第一阶段全部 16 个可部署单位 + 2 主将 + 2 召唤物；6 个扩展包单位无立绘。
> 文件名里的短名（精灵法师、精灵游侠、精灵圣武士）是别名，以 `unit_id` 为准。

## tokens/（状态标记）

| 文件 | `unit_instance.gd` 常量 | 含义 |
|---|---|---|
| `attack+1.png` | `STATUS_ATK_UP` | 攻击力 +1 |
| `attack-1.png` | `STATUS_ATK_DOWN` | 攻击力 -1 |
| `bleeding.png` | `STATUS_BLEED` | 流血 |
| `invisible.png` | `STATUS_INVISIBLE` | 隐匿 |
| `movement-1.png` | `STATUS_MOVE_DOWN` | 移速 -1 |
| `no-move.png` | `STATUS_ROOT` | 禁足 |
| `poison.png` | `STATUS_POISON` | 中毒 |
| `stunned.png` | `STATUS_STUN` | 晕眩/震慑/失能 |
| `target-blue.png` / `target-red.png` | — | 命中骰目标标记（蓝色 / 红色目标） |
| `trap.png` | — | 陷阱（异族追猎者，扩展包，规则未接入） |

> 规则里还有「充能 ○」和「伤害 ■」两种标记，目前没有对应图片，渲染层需要自制。

## cards/（卡面图 + 插画）

右侧单位卡牌显示**完整卡面图**（`Slide25–47.png`，PPT 导出、中文规则文字已压进图），映射见 `scenes/main.gd` 的 `UNIT_CARDS`。英文翻译问题留作「待解决」，中英文版当前都显示这张中文卡面。

| 目录 | 内容 |
|---|---|
| `cards/SlideNN.png` | 22 张对局单位完整卡面图（中文规则全文在图上），由 `UNIT_CARDS` 映射 `unit_id → SlideNN` |
| `cards/机械龙族卡背.png` / `cards/精灵卡背.png` | 2 张卡背 |
| `cards/art/<unit_id>.png` | 16 张对局单位插画（从原 Slide 卡面 y84~378 裁出的干净插画，无文字；当前卡牌已不用，保留备用） |

- 卡面图映射 = `unit_id` → `SlideNN`（`mechanical_dragon_lord` → Slide25 等），见 `scenes/main.gd` 的 `UNIT_CARDS`。
- `art/` 插画是「模拟卡牌」方案（已回退）的产物，当前不参与卡牌渲染，保留备用。

## 使用注意

- **文件名含中文、空格、`*`、`+`**。Godot 能导入，但跨平台（Windows 检出）和命令行引用时容易出错。若接入渲染层，建议改名为 `<unit_id>.jpg` / `<status>.png`，改完同步更新本表。
- 目前**没有任何代码引用**这些素材（表现层还停在 M0 灰盒）。
- 立绘是 Tripo3D 建模的参考图。

## 未入库：设计源文件

`Magic_Machine_v10.pptx`（13 MB）与 `卡牌.pptx`（12 MB）留在桌面，未提交。规则原文已提取为
`docs/rules-reference.md` 与 `docs/card-text.md`，卡面已导出为 `assets/cards/`，因此仓库不依赖 pptx 也能读懂全部内容。
若希望仓库完全自包含（换机器 / 备份），可以再单独提交这两个文件，代价是仓库体积翻倍。

## GLB 模型正面朝向（2026-12-16 实测）

17 个单位 GLB（16 可玩 + `druid_beast.glb`）里，**15 个原生正面 = 模型本地 +X 轴**（不是 Godot/glTF 文档常说的 +Z），
**两个例外（设计者核对）：剑甲龙 `sword_armor_dragon.glb` = +Z、木精灵游侠 `wood_elf_ranger.glb` = −Z**。
默认 +X 的依据：
把每个模型从 +Z / +X / −Z / −X 四个方位各渲染一张对比，脸 / 胸口反应堆 / 弓口 / 盾面 / 炮口 都只在「相机位于 +X」那一张朝向镜头；
体型数据也佐证（如 `wolf_spirit` 包围盒 1.00×0.51×0.27，长轴在 X）。
- 影响：渲染层 `scenes/main.gd` 按 `unit_id` 取偏移（`MODEL_FRONT_YAW_OVERRIDE`，默认 `-PI/2`）：
  - 正面 +X（默认）→ 偏移 −90°：`yaw = atan2(dir.x, dir.z) − 90°`
  - 剑甲龙（+Z）→ 偏移 0°：`yaw = atan2(dir.x, dir.z)`
  - 木精灵游侠（−Z）→ 偏移 180°
  漏掉偏移会让棋子横着朝侧方；配色子必须按 unit_id（`_facing_yaw(owner, unit_id)`，`_make_piece` 传入 `p["unit_id"]`）。
- 复查脚本思路：临时 SceneTree 脚本把模型归一化到高 1.3、相机绕 Y 每 90° 拍一张（见 CHANGELOG 2026-12-16 条目）。新增 GLB 时先这样拍四视图再接入。
