# 交接：下次从这里继续

> 更新于 2026-12-19 评估修复之后。分支 `main`，**22 个套件全绿，断言合计 1920**（基线一律用 `bash scripts/run_tests.sh`，下文旧的逐套数字以它为准）。
> 这份文档只回答一个问题：**下次打开项目，从哪一行接着写。**

## 〇（最新）、2026-12-26 卡面英文化（dev 分支）

英文模式下右侧单位卡面不再是中文卡面：`CardView`（`src/render/card_view.gd`）在原卡面图上用**不透明色块**覆盖两个区域——
名称区（`NAME_RECT` = 卡片顶部 y 2–53，避让 1.5px 边框与 y≥54 插画）按卡底色 + 英文单位名；规则区（`RULES_TOP`=309，分隔线 307–308 之下）
纯白底 + 蓝△/红★ 小标题 + 英文正文。字号先缩（名 30→13，正文 15→12），正文缩到 12px 仍放不下才**向下扩卡**（`MAX_EXTRA`=60，仅向下，
`_card_panel.grow_vertical = GROW_DIRECTION_END`）。**英文文案表在 `src/render/card_text.gd`**（`unit_id → [[△/★, 中文名键, 英文正文]]`），
新增卡面单位必须补一条，否则 `tests/test_card_face.gd` 报错。实测 16 张里 4 张扩高（机械龙王 / 木精灵游侠 538，精灵女王 / 德鲁伊 520）。
中文模式仍只贴原图（`show_card(..., "zh")` 不叠字、不扩高）。截图探针：`tests/_probe_card.gd` 的写法（SubViewport 逐张渲染 PNG）可直接复用。

顺手修了两处 previously freed（非本轮引入）：`_rebuild_board()` 清 `_tile_dots`；`_show_result_later()` / `_run_ai_turn()` / 联机重连 await 后用 `weakref(self)` 判活。

## 〇（上一轮）、2026-12-26 i18n 补全（dev 分支）

英文版界面文字已全量补齐：`src/i18n.gd` 的 `EN` 表 412 条；`main.gd` 工厂函数登记 `i18n_key` meta，
`_apply_language()` 切语言时递归重刷 + 重算状态相关文案（HUD / 提示 / 技能栏 / 卡牌 / 日志 / 联机横幅 / 结算）；
日志 `_log_history` 每条是 `[中文, 英文]`；`_names` 存中文原名，`Narrator.describe(..., lang)` 按语言渲染。
**左上角宽度不许被英文撑宽**：状态卡与日志卡都是 360，标题走 `_set_hud_title()`（英文按像素宽自动收字号）。
回归在 `tests/test_i18n.gd`（字表 / 占位符 / 源码覆盖 / EN 实景扫树 / 宽度）。新增界面文案必须进 EN 表。
**遗留**：右侧单位卡面仍是中文卡面 —— 已在下一节（卡面英文化）解决。

## 〇、2026-12-19 评估与修复（先读这段）

做了一轮全面评估（测试基线 + 类型检查 + 规则层/AI 通读 + 表现层评审 + 真实截图评审），已修：

- **规则层（`tests/test_p0_fixes.gd`）**：生产/召唤的重复落点（两个单位占同一格、快照无法恢复）；落点经 JSON 往返丢失（联网会失步）；
  待抵消响应指向已死亡法师导致对局卡死；动作字段是字典/数组/null 时 `int()` 抛错并绕过序号校验。新增 `ActionLayer._i()`，**读外部输入一律用它，别直接 `int()`**。
- **会话复位（`tests/test_session.gd`）**：`main._reset_input_state()` 是开局 / 载入 / 返回标题 / 撤销共用的复位入口；载入存档现在清撤销栈、日志、统计、结算标记；终局后禁止撤销。
- **测试基线**：`scripts/run_tests.sh` 把 `SCRIPT ERROR` / `Parse Error` 算失败（只 grep「通过」会让被运行时错误跳过的断言悄悄消失）。
- **规则一致性（`tests/test_rules_consistency.gd`，`rules.md` #49–#51）**：能量链接 / 震地波 / 咆哮 / 守御之歌无效果不再计费；`end_turn` 流血致死补发 `died`；`block` / `skip_block` 校验发送者；AI 不再选隐匿目标撕咬（此前自博弈里整回合停手）。基线脚本现在把「AI 动作被拒」也算失败。
- **可读性（2026-12-19 后半）**：可走格改偏青的亮绿并在格中叠白色圆点（`_update_tile_dot`，红绿色盲靠形状 + 明暗区分「能走」与「能打」）；小于 13px 的界面字号全部提到 13px；可点击控件高度统一 44px（日志 ▼▲ 为 44×30，高度再大会撑高日志卡、重新压住棋盘）；折叠日志滚动延迟到布局之后，不再切半行。
- **视觉**：日志默认只露两行不再遮挡棋盘；开战清空布阵提示；锁定技能保留卡片外观；标题加常驻「点击水晶开始游戏」且水晶可点击（原先只能悬停）。

**评估里确认但没处理的（在 `todo.md` 之外也记在这里）：**
`from_dict` 校验偏松（版本检查放行 1–3、不查 `current_player` / 坐标出界）；
BGM 两个 wav 的 `.import` 是 `compress/mode=1`，与下文要求的 `mode=0` 不一致；`hit_flash` 抖动 Tween 未登记可能与滑动抢位置；触屏（T5）；
`main.gd` 仍约 4000 行（拆 `PieceFactory` / `HudController`）；视觉上还没做的：触屏（T5）仍未做。

## 一、一分钟恢复上下文

按顺序读三份，不要通读全部文档：

1. `README.md` —— 架构原则（规则引擎与表现层解耦、无状态同步、确定性）
2. `docs/action-layer.md` —— 动作层契约，**§十 那张表就是剩余任务清单**
3. 本文 —— 当前停点与下一步的具体做法

然后跑一遍基线，确认环境没坏：

```bash
cd ~/magic_machines
for t in test_all test_r1 test_r2 test_r3 test_fixes test_r4 test_serialization test_game test_view_model test_main_scene test_ai; do
  printf "%-20s " "$t"
  godot --headless --path . --script res://tests/$t.gd 2>&1 | grep -E "通过|失败" | tail -1
done
```

期望：98 / 73 / 19 / 195 / 470 / 129 / 72 / 130 / 66 / 95 / 56 / 40 / 63 / 172（合计 1678；基线命令还要补 `test_skill_text`；后两套是 `test_narrator`、`test_fx_scene`，基线命令里要补上）。

## 二（补）、导出环境字体 bug（2026-12-17）

Web 版中文显示异常的根因：`_load_cjk_font` 用 `load_dynamic_font("res://assets/fonts/CJK.ttf")`，导出后 `res://` 里没有原始 `.ttf`（只有导入副本），读文件失败却仍返回 OK，得到空字体；上一轮又把它设成默认主题字体，所以整个界面没字形。改为 `load()` 并校验「中」字真的在。
防回归：`test_main_scene` 断言字体含常用字形；`scripts/verify_export.sh` + `scripts/export_probe.gd` 在「只有 .pck」的环境里体检（旧的坏包上会报失败）。**涉及导出的改动都要跑它**，编辑器里测不出这类问题。

## 二（补）、浅色棋盘与 BGM（2026-12-17）

棋盘底色 `_mat_default` 改为浅灰白 `Color(0.71, 0.70, 0.69)`（渲染后约 #BDBDBF）。别再调亮：象牙白精灵底座会和底色糊在一起；别再调暗：黑色龙族底座的轮廓对比会下降。
BGM：`python3 scripts/gen_bgm.py` 合成 `assets/audio/bgm_title.wav` / `bgm_battle.wav`（22.05 kHz 16 位 PCM，导入设置整段正向循环，`compress/mode=0`——不要用默认的 QOA 压缩）。`BattleFx.play_music()` / `stop_music()`；静音是暂停而非停止。**BGM 只做了结构性核对（和弦 / 无削波 / 循环缝），没人耳审校。**

## 二（补）、main.gd 拆分进度（2026-12-17）

3413 → 约 2900 行。已拆：`scenes/camera_rig.gd`（轨道相机，主场景只转交输入）、`scenes/title_screen.gd`（标题 + 玩法说明，选阵营 / 开说明走信号）、`scenes/ui_kit.gd`（配色常量 + label / vspace / divider）。
**没拆**：棋子视图（`_make_piece` / `_refresh_plate` / 材质 / 状态图集，约 300 行，测试直接引用 `main._make_piece` 等）、HUD（约 500 行）、事件播放。拆这些要先决定材质 / 纹理怎么传，建议做成持有这些资源的 `PieceFactory`，`main` 留一行委托让测试不用改。
原则：只搬代码不改行为；每步全套测试 + 截图对比 + 单独提交。

## 二（补）、技能面板效果摘要（2026-12-17）

`src/render/skill_text.gd`：24 个技能各一句效果 + 操作提示 + 「为什么暂时不能用」。`ViewModel.selection` 新增 `locked_skills`（灰显按钮）；悬停按钮在上方弹出浮窗（费用 / 效果 / 操作 / 原因 / 每回合 1 个★）。**新增技能必须在 `SkillText.TEXT` 补一条**，`test_skill_text` 会逐个检查。

## 二（补）、AI v4 种族阵型（2026-12-17）

`boss_hold` 已删除，换成种族阵型（`src/ai/battle_ai.gd`，规则层零改动）：龙族进攻；精灵普通单位以女王 3 格圈为防线、只为「一击必杀」出圈；女王挑罩住最多友军的落点；龙族主将跟随前线（不冲在己方最前面单位前面）。
消融开关 `disabled_features`：`formation` / `defender` / `queen` / `boss_follow` / `combo` / `kite`。
**自博弈结果见 `tests/selfplay_ablation.gd`（两个座位顺序各 40 局）：龙胜率 v3 约 82% → v4 约 23%。AI 一改，两族胜率就整个翻转，说明自博弈比例不能当平衡依据。**

## 二（补）、代码评审修复 + 精灵推进阵型（2026-12-17 晚）

**评审修复（规则层，回归见 `test_fixes` P20，规则见 `rules.md` #30–#34）：**
- `Rules.deal_damage_ex`：`amount<=0` 提前返回——0 命中曾让女王白得 ○、浪费光环名额、打断蓄能。
- `ActionLayer._group_of`：拒绝重复成员（重复 id 曾让移动位移翻倍、1 AP 多攻击一次）。
- `Skills._trex_trample`：终点必须在棋盘内；`_druid_summon`：荒野形态下失败。
- `ActionLayer._finish`：两个主将同时阵亡 → `winner=-1`（平局），此前恒判玩家 1 胜。
- `main._run_ai_turn`：AI 动作被拒时兜底发 `end_turn`，否则 `current_player` 仍是 AI，对局永久卡死。
- `apply_action` 补发间接伤害 `damaged` 事件（`indirect: true`），自爆 / 引燃 / 践踏等的伤害此前画面上看不到。
- 卡牌底部显示**有效移速**（与卡面不同时标「卡面 N」），并优先取选中的那一只单位。
  「卡面速度 1 却走 2 格」多为传送门加速领域 / 鼓舞之歌，**不是引擎错误**。

**AI v4.1 推进阵型**（`battle_ai.gd`，开关沿用 `formation` / `queen` / `defender`）：
- 此前精灵在敌人远时**一步不动**（女王只找「覆盖更优」落点、队员在圈内就待命）。
- 现在最近敌人离女王 > `ADVANCE_HOLD`(6) 时进入推进：`_queen_advance` 带队前压（允许 `ADVANCE_MAX_STRAGGLERS`=2 人暂时掉队、不贴脸、不进交战距离）；
  `_defender_advance` 圈内队员向前贴近（不出圈、不进近战、远程守 `_standoff`）；圈外队员补位，离女王越远越优先（防高 id 被饿死）。
  敌人进入 6 格后回到 v4 的防守反击。女王走位门槛提高到「至少多罩住 1 个友军」，避免来回踱步。
- 德鲁伊周围 5 格无敌人时不再变身。
- 已知：德鲁伊会在圈内外往返出击（沿用 v4「能击杀才出圈」），未处理。**胜率未重测**，见 `todo.md` §二。

## 二（补）、2026-12-17 增量

- `src/render/narrator.gd`：`events` → 人话日志（单位名取自 `main._names` 快照，阵亡单位 state 里已查不到）；`attack_odds()` 命中概率（彩色 1/3、黑色主将 1/6）。
- `scenes/battle_fx.gd`：滑动 / 冲刺 / 受击闪红 / 浮动数字 / 阵亡淡出 + 代码合成音效（无音频文件）。`animations=false` 时瞬间完成，测试用。
- `main.gd`：`_play_events()` 在 `_sync_pieces()` 之前播放；结算画面 `_show_result()`；骰面条；命中率浮窗；选中光环；M 键静音。
- 修了一个字体坑：控件用的是默认主题字体，不是 `ThemeDB.fallback_font`，见 CLAUDE.md。

## 二、停在哪

**引擎侧全部完成**（R1–R4 + 序列化 + 开局装配层），**表现层 T3 全部完成**（含布阵界面）：

- `src/core/action_layer.gd` —— `ActionLayer.apply_action()` 是唯一改动 `BattleState` 的公共入口
- `src/core/game.gd` —— `Game.start()` 把「部署 → begin_turn」串成一局；`available_for()` 供 UI / AI 枚举
- 快照：`BattleState.to_dict / from_dict / to_json / from_json / validate_dict`（R4.5）
- `scenes/main.gd` 两阶段状态机：`PHASE_DEPLOY`（布阵）→ `PHASE_BATTLE`（战斗）
  - 布阵：`_deploy_slots` 高亮 → 点板凳选单位 → 点格子落位；点已摆好的棋子拿起 / 再点取回
  - 摆满 6 个后「开始战斗」→ `_begin_battle()` 按槽位顺序生成 picks/slots → `Game.start`
  - 敌方位仍由 `_auto_slots(1)` 自动摆；将来 AI 接管只改这一处
- `src/render/view_model.gd` 新增 `deploy_piece()`：布阵预览棋子（unit_id 当键，未进 `Game`）

`skill` 的闸门顺序（`_do_skill`）：归属 `invalid_skill` → `already_used_skill`
→ AP（`meta.ap_cost`）→ `Skills.can_use` → `_parse_skill_args` → 执行。

## 三、下一步：三选一（都在 `todo.md` §二）

引擎与表现层已经能单独走完一局，接下来按需要挑：

1. **AI 进阶**：v1 贪心已完成（`src/ai/battle_ai.gd`，玩家 1 自动托管）。
   下一步是**技能评估**（24 个主动技能参数各异，逐个写）、走位防守、多步搜索。
2. **Tripo3D 模型**：`addons/tripo_bridge`（WS 60650）+ `asset-gen` 技能，把 `_make_piece()`
   里的圆柱换成真模型。纯美术，不碰规则。
3. **联网 R6**：WebSocket 房间 + 序号去重 + 历史补发，协议就是动作层格式；
   快照续局（`Game.from_json`）已经就绪。

表现层只读 `state` 与 `events`，**不要在其中做任何规则判定**——所有合法性都来自
`available_for()` 与 `apply()` 的返回值。

**一个坑**：`events` 里的 `dice` 事件 `hits = -1` 表示贯穿攻击（每个目标各自算命中），
播放时别把它当成「-1 点伤害」。

## 四、任务队列

| 顺序 | 任务 | 文档 | 说明 |
|---|---|---|---|
| 1–5 | ~~R4 动作层 / R4.5 序列化 / R3 技能~~ ✅ | `action-layer.md` / `r3-progress.md` | 全部完成 |
| 6 | ~~T2 开局装配层~~ ✅ | `todo.md` T2 | `Game.start` / `apply` / 快照 / `available_for` |
| 7 | ~~T3 表现层 + 布阵界面~~ ✅ | `todo.md` T3 | 点板凳 → 点格子落位 → 开始战斗 |
| 8 | ~~AI 对手 v1（贪心）~~ ✅ | `todo.md` T4 | 30 局自博弈龙 16 : 精灵 14 |
| 9 | Tripo3D 模型 | `assets.md` | 替换占位圆柱 |
| 10 | R6 联网 | `roadmap.md` | WebSocket；协议复用动作层 |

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
