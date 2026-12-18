# CLAUDE.md

GDScript 项目（Godot 4.7）。Hex 战棋桌游的电子化版：`src/core/` 是纯逻辑规则引擎，
必须能脱离场景树无头运行；`scenes/` 是表现层。

## 当前进度

**R3 技能 + R4 动作层 + 序列化 + 装配层 + 表现层 + AI v3 + 16 单位 3D 模型 + 阵营选择全部完成。
下一步：继续拆 main.gd（棋子视图 / HUD / 事件播放） / BGM / 联网（R6），顺序见 `docs/todo.md`。
已完成：浅灰白棋盘、合成 BGM（`scripts/gen_bgm.py`）、main.gd 拆出 `camera_rig.gd` / `title_screen.gd` / `ui_kit.gd`（3413 → 约 2900 行）、技能面板效果摘要（`src/render/skill_text.gd`，新增技能必须补文案）、AI v4 种族阵型、胜负结算画面、命中率浮窗、叙述式日志、棋子动画、合成音效（`scenes/battle_fx.gd`）。**

**导出前后行为不一样的坑**：导出包里没有原始 `res://…/*.ttf` 等源文件，只有导入后的副本。
凡是 `FileAccess` / `FontFile.load_dynamic_font("res://…")` / `Image.load("res://…")` 直接读源文件的代码，
编辑器里一切正常，导出后会读不到（`load_dynamic_font` 甚至返回 OK 却给一个空字体）。**一律用 `load()`**。
改完导出相关内容后跑 `bash scripts/verify_export.sh`：它导出 Web 版，再把 `.pck` 复制到没有项目文件的临时目录里只用 `.pck` 跑探针。

字体：`assets/fonts/CJK.ttf` 是 Noto Sans SC 子集（SIL OFL）。新增中文文案后跑
`python3 scripts/subset_font.py <NotoSansSC-Regular.ttf>` 重新裁剪；字体必须设为默认主题字体
（`ThemeDB.get_default_theme().default_font`），只设 `fallback_font` 会让 Web 版缺字。

恢复上下文只需读 `docs/handoff.md`（停点、下一步的具体实现顺序、已知陷阱都在里面）。
任务队列见 `docs/todo.md`。

## 基线

```bash
for t in test_all test_r1 test_r2 test_r3 test_fixes test_r4 \
         test_serialization test_game test_view_model test_main_scene test_ai \
         test_narrator test_fx_scene test_skill_text test_shared_ap test_audit_fixes test_wolf_pack; do
  printf "%-20s " "$t"
  godot --headless --path . --script res://tests/$t.gd 2>&1 | grep -E "通过|失败" | tail -1
done
```

期望 98 / 73 / 19 / 196 / 492 / 129 / 72 / 130 / 66 / 95 / 72 / 40 / 63 / 172 / 36 / 17 / 24，合计 **1794**。

> macOS 没有 `timeout` 命令；`godot` 出致命错误时会弹模态框并无限挂起，建议用
> `perl -e 'alarm shift; exec @ARGV' 300 godot ...` 兜底。
> 看真实画面：非 headless 运行带 `--resolution 1280x720 --script <capture.gd>`，脚本里 `root.get_texture().get_image().save_png()`。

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
