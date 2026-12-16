# 战斗界面信息呈现（血条 / 名称 / 状态图标）

> 2026-12-16 改版的设计依据与实现对照。改版前：棋盘上每个棋子头顶是一行 Label3D 文字
> `❤6/6  1/3 眩血`（52° 俯角下字号 ≈ 8px，相邻单位互相叠字，状态是字不是图形）；
> 底部名签把「充能 1/3 眩血」也写成文字串。

## 参考了哪些游戏 / 文章

| 参考 | 拿到的原则 |
|---|---|
| **Into the Breach**（RPS 对谈 Matthew Davis / Justin Ma，2019） | 他们把 4 年开发的一半时间花在 UI 上。核心约束是「玩家必须能看懂任何局面」：一格只承载一种效果（不然棋盘上画不出来）；信息用图形而不是文字堆叠。 |
| **Subway Legibility**（stfj.net） | 画面要「路人一眼读懂」：第一眼＝主体是什么，第二眼＝谁对谁做了什么，第三眼＝**当下才需要的细节**（场景化信息才出现）。 |
| **Tactics Ogre: Reborn** | 血条「浮在精灵上方」——信息附着在实体上（info attached to entity），但只给最关键的一条。 |
| **Gears Tactics** | 血条上出现骷髅图标＝这一击能杀死——图标做**结论型摘要**，比数字更快的判断。 |
| **Ajai Raj《UI and UX in Tactical Games》** | 信息「需要时唾手可得，不需要时收起来」；多余才是 clutter（avoid unnecessary clutter 的关键词是 unnecessary）。 |
| **通用状态图标惯例**（如 UQcsse3200 wiki「Status Icons and Tooltips」） | 状态＝血条下方一排图标（不是文字），数字/说明放到悬停或详情面板里。 |

## 落地的五条原则

1. **世界里只放图形，文字留在 HUD**：头顶牌＝状态图标行（上）＋血条（中）＋充能菱形（下）。不写名字、不写数字。
2. **按需出现（收紧版）**：只显示「携带信息」的图形——
   - 血条：`hp < max_hp` / 主将 / 当前选中 才显示（满血绿条不携带信息，不再常驻）；
   - 充能菱形：`charges > 0` / 主将 / 当前选中 才显示（能看到 0/3 容量），0 充能时整行不出现；
   - 状态图标：有状态就显示（哪怕满血）；
   - 三行按需压缩：没有血条时图标/充能行向中轴收拢，单行牌居中于 y=0。
3. **数字去 HUD**：名字 / `2/4` / 状态说明 → 底部选中名签 + 右侧原版卡面（悬停/选中才出）。
4. **一色一义**：血条三段色（>55% 绿 / >28% 琥珀 / 其余红，3D 与 2D 共用 `_hp_color`）；充能菱形＝晶石紫 `#b48ae8`；状态图标颜色只表达类别——琥珀＝控制（眩晕/禁锢）、红＝减益（debuff、流血、中毒、燃烧、冰缓）、绿＝增益（上升、护盾、不屈）、紫＝特殊姿态（野兽、隐身）。
5. **屏幕等大**：信息牌在 `_process` 里按镜头距离等比缩放（`_scale_plates`：基准 × `_cam_dist / CAM_DIST_DEFAULT`）——拉近不挡模型，拉远不缩成看不清的点。

## 三条打磨（2026-12-16 第二轮）

- **状态说明浮窗（tooltip）**：悬停棋盘上的 3D 状态图标或底部名签的 2D 状态图标 → 紫色细边浮窗（`_tip_panel`，独立 `CanvasLayer`，不拦鼠标）：名称 + 说明 + 剩余回合（`<0` 显示「直到被消除」）。文案表 `STATUS_INFO`（17 条，源自 `unit_instance.gd` 的 `STATUS_*` 注释）。命中判定 `_update_status_tip(pos)`：2D 用 `get_global_rect()`，3D 用 `cam.unproject_position(icon.global_position)` + 12px 半径；图标 `meta["status_key"]`、信息牌 `meta["unit_db_id"]` 由 `_refresh_plate` 写入。
- **「+N」溢出角标**：有效状态 > 5 个时，显示前 4 个图标 + 末位 `+N`（3D 是 `Label3D "More"`，2D 是 `_sel_status_more`）。
- **收紧显隐**：见上文第 2 条。
- 顺带补上此前漏掉的 `illusion`（幻象分身，精灵王子技能会给）状态图标 → 图集 17 个图标（9 列 × 2 行）。

## 实现对照（`scenes/main.gd`）

- 头顶：`Plate` 节点（`_make_piece`）＝ `HpBg` / `HpFill`（QuadMesh + Billboard 无光照材质 `_mat_plate_bg` / `_mat_hp_*`，宽度按 `scale.x=hp/max` 左对齐收缩）＋ `Pip0..2`（Sprite3D，`pip_on.png` / `pip_off.png`）＋ `Status0..4`（Sprite3D，图集 `assets/ui/status_icons.png`，`hframes=9 vframes=2`）+ `More`（Label3D「+N」）。
  - 注意 `plate.rotation.y = -root.rotation.y`：棋子本身有朝向（主将→中心），牌内 x 偏移必须对齐世界 x，否则图标/充能点会斜着排。
  - 刷新入口 `_refresh_plate(root, p)`：`_make_piece`、`_sync_pieces`、`_refresh_info_labels` 都走它。
- 底部名签：`_sel_card` 去掉文字串，改为 `名字｜血条 ProgressBar｜hp 数字｜3 颗充能菱形｜状态图标（2D AtlasTexture）`。
- 图集生成：`scripts/gen_status_icons.py`（PIL 画 192 → 降采样 96；同时生成 pip_on/pip_off）；索引必须与 `STATUS_ICON_INDEX` 一致（状态 key 字母序：atk_down, atk_up, beast, bleed, frost, guard, illusion, incendiary, invisible, move_down, move_up, poison, range_down, range_up, root, stun, unyielding）。
- 可调旋钮：`PLATE_BAR_W/H`、`PLATE_PIP/PITCH/Y`、`PLATE_ICON/GAP/Y`、`PLATE_Y / PLATE_Y_BOSS / PLATE_TITLE_Y`、`PLATE_MAX_STATUS_ICONS`。

## 还可以继续做的（未做）

- 「+N」角标本身悬停 → 列出剩余状态（现在 tooltip 只认单个图标）。
- 底部名签的充能菱形与左侧 AP 圆点可统一成同一种点形。
- 状态说明表若改规则（`rules.md`）需同步 `STATUS_INFO` 与 `unit_instance.gd` 注释。
