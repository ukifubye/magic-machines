# 发布前待办（GameJam 提交清单）

> 游戏从「能玩」到「可发布」还差这些。按优先级排序，✅ 已完成。3D 建模已落地（16 单位）。
> 更新于 2026-12-14。

## P0 · 上线门槛（不做就发不出去）

- [ ] **itch.io 上传**：`build/web/` 已导出但未上传。自动化浏览器被 Cloudflare 人机验证拦截
      （「正在进行安全验证」Ray ID `a6811bcb0d36821f`），登录态在用户自己的 Chrome。
      待用户手动上传，或用户帮过验证后继续自动化。
- [ ] **重新导出最新 Web build**：AI 阵型改造（P1 最后一项）落地后需**再导一次**。
      命令：`godot --headless --path . --export-release "Web" build/web/index.html`

## P1 · 评审能玩懂（上线前必做）

- [x] **中文字体嵌入**：`assets/fonts/CJK.otf`（351KB 子集，覆盖 1087 汉字），
      `_load_cjk_font()` 读 res:// + `ThemeDB.fallback_font`。✅ 已提交
- [x] **标题 / 玩法说明画面**：`_build_title_ui()` / `_show_title()` / `_rules_text()`。✅ 已提交
- [x] **技能面板效果摘要**（2026-12-17，悬停浮窗 + 灰显原因）。原条目：卡面接入技能面板：`assets/cards/Slide25–47.png`（24 张）已备但 `scenes/main.gd` 未用。
      技能面板 `_skill_panel` 应展示卡面 / 技能说明，让玩家看懂每个技能。
- [x] **胜负结算画面**：胜负标题 + 对局统计（伤害 / 击杀 / 攻击 / 存活）+ 再来一局 / 查看棋盘 / 返回标题。✅
- [x] **单位 3D 模型**：16 个可玩单位已接入 Tripo 图生3D 的 GLB 模型（`assets/units/`，约 1 单位、原点在脚底），
      `_make_piece` 动态加载 + `UNIT_MODELS` 映射；德鲁伊「荒野形态」变形切熊已接入。✅
- [x] **阵营选择**：标题界面选「机械龙族 / 精灵族」（`_my_race` 变量 + `_enemy_race()`），可「返回标题」换阵营。✅
- [ ] **AI 阵型改造**：见 `docs/ai-formation-task.md`（龙族进攻 / 精灵防守反击，替代 boss_hold）。
      这是 Claude Code 的下一批工作。

## P2 · 体验打磨

- [x] **音效 + BGM**：12 种代码合成音效；标题 / 战斗两首合成 BGM（`scripts/gen_bgm.py`），M 键静音。✅  BGM 待人耳审校。
- [x] **移动 / 攻击 / 受击动画**：滑动、冲刺、受击闪红 + 抖动、浮动伤害数字、阵亡淡出。✅  待机呼吸未做。
- [ ] **平衡调优**：消融已定位（龙族基础偏强，纯普攻龙 87.5%；精灵完全依赖技能）。
      等设计者判断是否回调龙族数值；AI 阵型改造后再复测自博弈比例。

## P3 · 加分 / 可砍

- [ ] PvP 热座 / 联机（单人优先，赶不上就砍）
- [ ] 触屏 / 移动端（itch.io 桌面评审为主）
- [ ] 主题叙事扩充（教学关包装成第一章）

## 导出体检（每次导出 Web 版都做）

- [ ] `bash scripts/verify_export.sh` 输出「导出体检通过」（只用 .pck 验证字体字形 / 音频 / 场景 / 贴图 / 模型能加载）。
- [ ] 在自己的 Chrome 里用本地服务打开（`cd build/web && python3 -m http.server 8000`），过一遍标题 → 布阵 → 战斗 → 结算，确认中文与音频。

## 授权提醒

- ✅ 字体已换成 Noto Sans SC 子集（SIL OFL，可再分发），`assets/fonts/CJK.ttf`；重新裁剪用 `scripts/subset_font.py`。
- （旧）`CJK.otf` 曾来自 Hiragino，已替换：
      正式发布前换成 **Noto Sans SC**（SIL OFL，可再分发）——`/tmp/subset_font.py` 可重跑，
      网络恢复后约 5 分钟。
