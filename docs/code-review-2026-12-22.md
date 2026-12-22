# 代码与视觉审阅报告（2026-12-22）

> 供 Hermes / DeepSeek 等后续接手者查阅。本次审阅为只读审阅 + 逐项复核；修复进展见文末「修复记录」。

## 审阅范围与证据

- **范围**：`src/core/*`、`src/ai/battle_ai.gd`、`src/net/net_client.gd`、`src/render/*`、`scenes/*.gd`（含 `main.gd` 全部 5497 行）、`server/*`，以及 `docs/screenshots` 里的最新截图。
- **测试**：动手前跑了一遍 `bash scripts/run_tests.sh`，全部套件通过（含 `test_tutorial`、`test_net*` 共 28 个）。
- **核实方式**：只写进在代码里亲眼确认过的内容。逐条复核过的有：联机抵消、联机撤销、服务器 seq 处理、践踏崩溃、`_show_title` 清理、`_prompt_block`。
- **已剔除**：表现层报告里「人机模式 AI 回合被打断」一条，复核后不成立——单人模式 AI 法师走 `_ai_auto_block()`，之后 `_apply_action_local` 会重新调 `_maybe_run_ai()`。
- **局限**：审阅全程只读，没有实际启动游戏、联机服务器或测试手机 Web。

---

## 一、已确认的 Bug

### 联机（影响最大）

**1. 联机时「魔力法球」抵消发不出去，对局卡死**
- 触发：联机中一方攻击对方的高等精灵法师。
- 原因：引擎规定由被攻击方回应抵消（`src/core/action_layer.gd:89-99`），此时 `current_player` 仍是对手。但 `_submit` 在联机模式下遇到 `current_player != _net_my_seat` 就直接返回（`scenes/main.gd:4826-4828`），法师主人永远提交不了 `block` / `skip_block`。
- 连带问题：`_prompt_block`（`main.gd:5049-5058`）只看 `_ai_enabled`，联机时它为 false，结果**攻击方**反而被弹出抵消窗口，可以让对方替自己决定是否抵消。
- 修复：抵消类动作按 `pending_block` 里法师的归属放行；抵消窗口只给法师主人（以及单人模式下的 AI）弹。
- 回归验证：补一条联机 `block` / `skip_block` 往返测试；再测攻击方在联机下看不到抵消按钮。

**2. 联机可以「撤销」，双端状态分裂**
- `_on_undo` 没有判断当前模式（`main.gd:5173`），而 `_refresh_battle_ui` 在联机里也会显示撤销按钮（`main.gd:796`）。
- 触发：联机中任意一方点撤销，只回退本地快照，服务器和其他端都不知道。
- 修复：联机模式隐藏撤销按钮，并在 `_on_undo` 里加模式守卫。回归：联机下 `_undo_button.visible == false`。

**3. 服务器接受、引擎拒绝的动作会造成永久错位**
- 服务器只比较 `seq` 就 `room.seq += 1` 并广播，不校验动作是否合法，也不校验 `payload.player` 是否就是发送者（`server/ws-relay-server.js:191-199`）。
- 客户端 `_submit` 不做预校验就发；两端 apply 都失败时引擎不推进 `next_seq`。之后客户端只会收到 `resync`，而 `main.gd` 里没有任何处理 `resync` 的代码。
- 影响：UI 竞态或改过的客户端都能让整局永久卡住且无提示；玩家还能冒充对方出手。
- 修复：客户端处理 `resync`（用服务器日志重建局面）或直接断线提示；服务器校验 `payload.player == ws.meta.playerId` 以及 `seq` 类型。回归：注入一条非法动作后，双端都能恢复一致。

**4. 重连失败后不重试，横幅一直停在「正在重连…」**
- `_on_net_error` 把 `_net_reconnecting` 置 false 后不再重试；连接直接失败时 `_on_net_closed` 因为该标志为 true 直接 return（`main.gd:2865-2900`）。
- 常见触发：服务器还没发现旧连接已死，重连时返回 `room_full`；或者服务器重启后 `room_not_found`。
- 修复：加带退避的重试和「放弃重连」入口。

**5. 重连不绑定身份，可能拿错座位或被顶替**
- 重连时服务器按 `room.seats.indexOf(null)` 分配空位（`ws-relay-server.js:128`）。双方都掉线后先回来的人拿到 seat 0；知道房间码的第三方也能趁空位顶替。
- 修复：建房时为每个座位发 token，重连时带上。

**6. 服务器缺少基本防护**（已确认，利用难度未实测）
- 没有消息大小上限（`ws` 默认约 100MiB）、没有速率限制、没有 Origin 校验。
- 房间码是 6 位数字，加入接口无失败惩罚，可以被枚举。
- `ready` 随时可重发，比赛中能覆盖 `deploys`，导致重连者开局与现场不一致。
- 同一连接先 `create` 再 `join` 会覆盖 `ws.meta`，旧房间的座位永不释放（泄漏）。

### 规则层

**7. 「践踏」穿过自爆迅龙时，霸王龙可能被炸死，导致状态只改了一半**
- `_trex_trample` 循环里伤害已经结算，最后无条件调用 `state.move_unit(unit.id, dest)`（`src/core/skills.gd:316`）。
- 如果霸王龙只有 1 血且紧邻被穿过的迅龙，迅龙阵亡触发引燃（`src/core/rules.gd:382-389`），霸王龙已被 `remove_unit` 从 `units` 里删除，`move_unit` 里的 `units[inst_id]`（`src/core/battle_state.gd:71-75`）抛脚本错误。
- 后果：伤害和阵亡已生效，但 AP 没扣、`seq` 没推进，违反「失败不改状态」的硬约束。
- 修复：循环后先判 `unit.is_alive()` 再移动。回归：1 血霸王龙践踏 1 血敌方迅龙。

**8. 速射 split 参数没走 `_i`**
- `action_layer.gd:490-491` 对 `target` / `dice` 直接 `int()`。畸形输入（如 `null`）会抛脚本错误，而不是返回 `bad_args`。属于校验期，状态未改。

### 界面与存档

**9. 教程中「载入游戏」后标准局点不了格子**
- `_load_game`（`main.gd:1919-1955`）不调 `_tut_end()`，也不恢复 `HexGrid.board_radius`（教程把它设成 2，`main.gd:3059`），载入后点选判定全部越界。

**10. 载入联机存档后首次动作空指针**
- 存档写入 `game_mode: "online"`（`main.gd:1791`）并原样还原（`main.gd:1932`），但 `_net` 为 null，第一次 `_submit` 调 `_net.send_action` 就会崩。

**11. 回到标题时清理不全**（`main.gd:3270-3301`）
- 不隐藏 `_menu_panel`，Esc 菜单会留在标题画面下层。
- 不关 `_net`、不清 `_net_state`，下一局本地对局可能应用旧房间的动作。
- 不调 `_tut_end()`，下一局技能被锁。
- 不清 `_dice_tex`，旧骰子会带进布阵期。

**12. Esc 取消「魔力激荡」后 Esc 再也打不开菜单**
- 取消路径（`main.gd:4592` 附近）没清 `_pending_attack_target`，之后每次按 Esc 都进取消分支（`main.gd:4096-4115`）。

**13. 设置里调音乐音量，当前曲目不变响**
- `main.gd:1741` 只改 `_fx.music_volume_db`，但 `battle_fx.gd:72` 同曲提前返回，不更新正在播放的 `_music.volume_db`。

**14. 换阵营时自定义部署按钮的样式被冲掉**
- `_refresh_accent`（`main.gd:2157-2159`）对 `_ghost_buttons` 统一重设样式盒，覆盖了 `_custom_deploy_btn` 的亮字描边（`main.gd:1263-1285`）和联机大厅按钮的尺寸。

**15. 第二次进教程时「跳过教程」按钮消失**（`main.gd:3096`、`3267`）。

**16. 联机非己方回合时「结束回合」可点但没反应**（`main.gd:3383`），玩家会以为卡住了。

**17. 结算界面残留**：结算标题颜色跨局不重置；联机败方也播 `win`（`main.gd:5455`）。

---

## 二、需要确认口径的风险

- **「不屈」额度和光环首伤按「轮」重置**：己方回合受伤后，`damage_taken_this_turn` 会带进对手回合（`battle_state.gd:149`、`turn_manager.gd:26`）。测试 `test_r3.gd:1078` 像是刻意如此，但需对照规则 #25「每回合」的口径。
- **直接写 `target.charges` 绕过 `gain_charge`**（`action_layer.gd:83`、`skills.gd:177`）：给狼灵充能不会汇集到德鲁伊，与 #43「统一入口」不一致。
- **`_group_of` 没校验 `share_allows(g, "skill")`**（`action_layer.gd:270-290`、`618-619`）：理论上仅含 move/attack 的共享组也能整组发技能，目前唯一可达的技能第二人必失败回滚，暂无实害。
- **依赖隐式插入序**：`stats.gd:63` 取遍历到的第一个光环携带者，`action_layer.gd:422/462/509/590` 的 `units.keys()` 未排序。因为插入序恒为 id 升序，目前是确定的，但这只是隐式不变量，建议显式排序。
- **贯穿同线两名法师时 `pending_block` 只保留最后一个**（`rules.gd:316-317`）。
- **`pending_block` 序列化**：`to_dict` 没做 `duplicate()`，与实时字典共享引用；`rollback` 不恢复它（目前不可达）。
- **AI 小问题**：`_best_heal_target`（`battle_ai.gd:411-426`）只看已损血量，满血但流血/中毒的友军永远不会被圣光疗愈。`_nearest_enemy_distance` 在每个候选格循环里排序 keys，`available_for` 有重复计算，有优化空间。
- **联机大厅复用可能已断开的 `_net`**（`main.gd:2680`），状态会停在「正在刷新/匹配…」。

---

## 三、可维护性：建议拆分 `main.gd`

`main.gd` 目前 5497 行、246 个函数，同时持有材质、HUD、输入状态机、网络、教程、存档。建议按下面的顺序拆，每步先跑 `test_main_scene` / `test_session` 回归：

1. `piece_view.gd`（约 22 个函数）：材质、底座、模型、血条/状态牌、选中环。
2. `hud.gd`（约 34 个）：按钮样式、行动点圆点、单位卡、命中率、日志。
3. `net_session.gd`（约 32 个）：全部 `_net_*` 和 `_on_net_*`。
4. `tutorial.gd`（约 14 个）：`_tut_*`。
5. `shell.gd`（约 33 个）：设置、存读档、Esc 菜单、结算。
6. `deploy.gd`（约 22 个）：布阵相关。
7. `battle_flow.gd`（约 64 个）：技能输入状态机、事件播放、AI 循环。

顺带可以清理的小问题：
- `_ghost_buttons` 只增不减（`main.gd:2065`）。
- `_log` 每次都重拼 200 行并起协程（`main.gd:3401-3410`）。
- `_update_status_tip` 每次鼠标移动都遍历全部棋子（`main.gd:2380`）。
- `_refresh_sel_card` 每次都 `new AtlasTexture`（`main.gd:2217`）。
- `_quick_toggle` 永远隐藏，是死代码。

---

## 四、视觉与体验

做得好的部分：标题画面构图和对比都不错，卡牌侧栏信息层级清楚，技能效果摘要在面板里可读，棋子模型和棋盘配色干净。

**主要问题（对照 `docs/screenshots` 最新截图）：**
1. **HUD 遮挡棋盘**：左上角的状态栏和战斗日志盖住了棋盘左上角的敌方棋子。可以把它们收紧或半透明化，或者在镜头默认构图上给左侧留出安全区。
2. **技能栏遮挡己方棋子**：底部单位条和技能按钮压住了己方最下排棋子。建议把镜头中心略上移，或把己方部署线往里收一格。
3. **骰子区域杂乱**：左下角骰子压在棋盘边缘上，几个白底骰面视觉很抢眼。建议固定到独立的底部条，缩小并加底板。
4. **己方格子过重**：纯黑底贴在亮灰棋盘上显得很沉。可以改成深海军蓝或阵营色低透明度底，并保留青色描边。
5. **低对比度文字**：底部操作提示和被禁用的「撤销」按钮都偏暗，建议至少提到 WCAG AA 的对比度。
6. **「行动点」标签和圆点贴在一起**：缺间距，和左侧「战斗日志」标题的对齐也不一致。

**移动端 Web 风险（待真机验证）：**
- 界面按 1152×648 虚拟坐标排布，12–13px 的字在 375px 高的手机上只有约 6–7 物理像素。
- 44px 按钮低于常见触控标准。
- 战斗日志只靠颜色区分敌我（`src/render/narrator.gd:60`），建议加「友/敌」前缀或图标。

---

## 五、确认没问题的部分

- **字体**：扫描了全部 25 个 `.gd` 字符串字面量里的 593 个非 ASCII 字符，全部在 `CJK.ttf` 子集内；只有注释里的 ⚔❤👟 缺失（不渲染）。
- **导出**：表现层没有对 `res://` 用 `FileAccess` / `load_dynamic_font` / `Image.load`，全部走 `load()`。
- **确定性**：规则层没有 `randf` / `randi` / `shuffle`，随机只走 `state.rng`；坐标都是 `[q, r]` 数组；各 `_do_*` 校验基本都在改状态之前。

---

## 六、建议的修复优先级

1. 联机第 1、2、3 条（会直接卡死或分裂对局）
2. 规则层第 7 条（状态只改一半）
3. 存档 / 回标题第 9–12 条
4. 联机服务器防护第 4–6 条
5. 其余界面问题与 `main.gd` 拆分

---

## 修复记录（2026-12-22）

按第六节优先级修复，全套 `bash scripts/run_tests.sh` 通过（22 套件 1936 断言 + 联机/教程套件），`server/test-relay.js` 18 项通过。改动尚未提交 git。

### 第一批：联机卡死 / 分裂（第 1、2、3 条）

| 编号 | 改动 | 回归测试 |
|---|---|---|
| 1 联机抵消 | `main.gd`：新增 `_online_may_submit()`，联机 `_submit` 允许「轮到自己」或「自己法师的 block/skip_block」；`_prompt_block` 在联机下只给法师主人弹窗 | `test_net_play.gd` 新增 block 经服务器广播往返、攻击方冒充法师主人发 skip_block 被拒（15→25 项） |
| 2 联机撤销 | `main.gd`：`_refresh_battle_ui` 联机隐藏撤销按钮；`_on_undo` 加 `_game_mode == "online"` 守卫 | 联机下按钮不可见（场景测试覆盖刷新路径） |
| 3 错位 | `ws-relay-server.js`：action 校验 `payload.player === ws.meta.seat`、`payload.seq === msg.seq`、`type` 为字符串，不符回 `bad_action`；`main.gd`：联机发送前用快照探针预校验，接上 `resync_received` → `_on_net_resync` 按服务器日志重建局面 | `server/test-relay.js` 冒充出手报 bad_action；`test_net_play.gd` 冒充实测 |

### 第二批：规则层（第 7、8 条）

| 编号 | 改动 | 回归测试 |
|---|---|---|
| 7 践踏自爆 | `src/core/skills.gd` `_trex_trample`：循环后先判 `unit.is_alive()` 再 `move_unit` | `test_r3.gd`：1 血霸王龙践踏 1 血敌方自爆迅龙，双方阵亡、终点不占格（202→214） |
| 8 速射畸形参数 | `src/core/action_layer.gd`：split 的 target/dice 改走 `_i`；surge 非数值返回 `bad_args` | `test_r3.gd` 速射畸形 split 用例 |

### 第三批：存档 / 回标题（第 9–12 条）

| 编号 | 改动 | 回归测试 |
|---|---|---|
| 9 教程载入 | `main.gd` `_load_game`：调用 `_tut_end()` 恢复标准棋盘半径 | 全套回归 |
| 10 联机存档 | `main.gd` `_load_game`：online / tutorial 存档按 `ai` 模式恢复 | 全套回归 |
| 11 回标题 | `main.gd` `_show_title`：断开并清空 `_net` / `_net_state` / 重连标志 / token，隐藏 `_net_banner`、`_net_panel`、`_menu_panel`，调用 `_tut_end()`、`_clear_dice_views()` | `test_session` / `test_main_scene` |
| 12 魔力激荡取消 | `main.gd`：新增 `_cancel_surge()`，Esc 取消链与取消按钮都走它 | 全套回归 |

### 第四批：联机服务器防护（第 4–6 条）

| 编号 | 改动 | 回归测试 |
|---|---|---|
| 4 重连重试 | `main.gd`：`_net_schedule_retry()` 指数退避（1/2/4/8/16/32s，最多 6 次），`_on_net_error` / `_on_net_closed` 重连中都排重试；回标题会清掉重连状态 | `test_net_reconnect` |
| 5 座位 token | `ws-relay-server.js`：每座位 `tokens[]`，create/join/match 下发 `token`；带 token 的 join 找回原座位并顶掉旧连接，无 token 只能坐从未被占过的空位（否则 `seat_taken`）；`net_client.gd` `send_join(name, token)`；`main.gd` 保存 `_net_token` 并在重连时带回 | `test_net_reconnect.gd` 带 token 重连仍坐 seat 1、无 token 顶替报 seat_taken（6→7）；`test-relay.js` 同步 |
| 6 基本防护 | `ws-relay-server.js`：`maxPayload` 64KB、`ws.on("error")`、每连接 30 条/秒速率限制、累计加入失败 10 次断开、`ALLOWED_ORIGINS` 环境变量 Origin 白名单（不设则不校验，原生客户端无 Origin 不受影响）；`create/join/match` 拒绝已入座连接（`already_in_room`）；`ready` 仅 `waiting` 状态可发且 sides 须为对象（`bad_ready`） | `test-relay.js`：bad_ready、already_in_room 等（16→18） |

### 第五批：其余界面（第 13–17 条）

| 编号 | 改动 | 回归测试 |
|---|---|---|
| 13 音乐音量 | `battle_fx.gd` 新增 `apply_music_volume()`；`main.gd` `_on_music_changed` 调用 | 全套回归 |
| 14 ghost 按钮样式 | `main.gd` `_refresh_accent` 只改 hover 描边色，不再整只重设样式盒 | 全套回归 |
| 15 教程跳过按钮 | `main.gd` `_show_tut_start` 恢复 `_tut_skip_btn.visible = true` | `test_tutorial` |
| 16 联机结束回合 | `main.gd` `_refresh_hud`：联机非己方回合禁用结束回合按钮 | 全套回归 |
| 17 结算残留 | `main.gd` `_show_result`：先移除标题颜色覆盖；联机按 `winner == _net_my_seat` 判胜负与胜负音效 | `test_fx_scene` / `test_main_scene` |

### 未做

- `main.gd` 拆分（第三节）是重构而非 bug 修复，未在本轮执行。
- 第二节「需要确认口径的风险」未改动，等规则口径确认后再处理。
- 视觉问题（第四节）未改动。
- `ALLOWED_ORIGINS` 建议在 `server/DEPLOY.md` 的 pm2 环境变量里配置为 `https://magicmachines.kiidschool.cn`。
