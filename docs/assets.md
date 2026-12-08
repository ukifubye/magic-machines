# 视觉素材清单（源素材索引）

> 原始素材在桌面，**尚未入库**（`~/Desktop/机械魔法战棋/`）。
> 本文件记录「哪个文件对应哪个单位/状态」，供后续入库与 Tripo3D 建模参考。

## 源目录

`~/Desktop/机械魔法战棋/`

| 路径 | 内容 |
|---|---|
| `Magic_Machine_v10.pptx` | 主规则 PPT（部署图 slide4 尚未解读） |
| `卡牌.pptx` | 卡牌 PPT（24 页，已解压提取文本 → docs/card-text.md） |
| `New Units/` | 单位立绘（jpg） |
| `Tokens/` | 状态 token（png，11 个） |
| `卡牌/` | 卡面导出图（Slide PNG + 卡背） |

## New Units/（单位立绘）

| 文件 | 对应单位 |
|---|---|
| 龙族机械龙王.jpg | 机械龙王 |
| 龙族风神翼龙.jpg | 风神翼龙 |
| 龙族剑甲龙.jpg | 剑甲龙 |
| 龙族传送门.jpg | 空间传送门 |
| 龙族热能工厂.jpg | 热能工厂 |
| 龙族自爆迅龙*3.jpg | 自爆迅龙 |
| 龙族霸王龙.jpg | 振金霸王龙 |
| 龙族机炮雷龙.jpg | 机炮雷龙 |
| 精灵女王.jpg | 精灵女王 |
| 精灵游侠.jpg | 木精灵游侠 |
| 精灵法师.jpg | 高等精灵法师 |
| 精灵黄金树人.jpg | 黄金树人 |
| 精灵王子.jpg | 精灵王子 |
| 精灵王子幻象.jpg | 精灵王子（幻象形态，供「幻象分身」） |
| 精灵德鲁伊.jpg | 德鲁伊 |
| 精灵德鲁伊熊.jpg | 德鲁伊（熊形态，供「荒野形态」） |
| 精灵圣武士.jpg | 暗精灵圣武士 |
| 精灵召唤兽 *3.jpg | 狼灵召唤兽 |
| 龙族族徽.jpg / 精灵族徽.jpg | 种族徽记 |
| Picture143.png | ⚠️ 待识别 |

> 立绘恰好覆盖 16 个第一阶段单位（每种族 8）；6 个扩展包单位无立绘。

## Tokens/（状态 token）

| 文件 | 对应状态（unit_instance.gd 常量） |
|---|---|
| attack+1.png | ATK_UP |
| attack-1.png | ATK_DOWN |
| bleeding.png | BLEED 流血 |
| invisible.png | INVISIBLE 隐匿 |
| movement-1.png | MOVE_DOWN 移速-1 |
| no-move.png | ROOT 禁足 / STUN 失能 |
| poison.png | POISON 中毒 |
| stunned.png | STUN 晕眩/震慑 |
| target-blue.png | 命中骰目标标记（蓝） |
| target-red.png | 命中骰目标标记（红） |
| trap.png | 陷阱（暂未接入规则） |

## 卡牌/（卡面）

- 24 张卡面 `Slide25–47.png`（对应 docs/card-text.md 的 24 页原文）
- 2 张卡背：`机械龙族卡背.png`、`精灵卡背.png`

## TODO

- 素材尚未入库到 repo。建议：大体积 jpg/png 不入代码仓，单独 asset 仓或 Git LFS。
- 单位立绘 → 未来 Tripo3D 建模参考图。
- `Picture143.png` 需识别用途。
