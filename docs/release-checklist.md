# 收尾 / 发布硬清单

> **这是「完成」的定义，不是参考。`commit` 完成 ≠ 完成；本清单全勾才算完成。**
> 触发时机：任何代码 / 资源 / 内容改动收尾时。
> 自动化：第 3-4 步的机械部分用 `bash scripts/publish.sh` 跑（导出→打包→itchio→release），devlog/Notion 仍手动（内容型）。

## 1. 测试回归（不可跳过）

- [ ] `bash scripts/run_tests.sh` 全绿（exit=0）。

## 2. 双分支同步（按内容归属）

- [ ] 判断改动归属 —— 影响基础版行为？（bug 修复 / 体验回退 / 资源替换）
  - **是** → 落 `main`，再同步 `dev`（规则见 `branching-and-dlc.md`）
  - **否**（纯 dlc / 扩展）→ 只落 `dev`
- [ ] 确认相关分支都已 `push`。

## 3. 导出（基础版从 `main`，完整版从 `dev`）

- [ ] 基础版（`main`）：macOS / Windows / Linux / Web 四平台 + **Android APK**（`Android` 预设，debug 签名；`Web` 预设 exclude dlc）。
- [ ] 完整版（`dev`，若需要）：`Web-Full`。
- [ ] 导出无 `Parse Error`、exit 全 0。

## 4. 交付物更新（不可跳过）

- [ ] `~/Desktop/itchio-上传/` 全部覆盖为最新：`MagicMachines_网页版_HTML5.zip`、`MagicMachines_macOS.zip`、`MagicMachines_Windows.zip`、`MagicMachines_Linux.zip`、`web.tar.gz`、`MagicMachines_Android_debug.apk`。
- [ ] GitHub release `v1.0.0` 的 `web.tar.gz` 更新：`gh release upload v1.0.0 --clobber`。
- [ ] Notion「机械魔法战棋devlog」页面同步。
- [ ] `docs/devlog.md` 记录本条。

## 5. 验证交付物是最新（不可跳过）

- [ ] itchio 包 / release 资产时间戳 ≥ 本次 commit 时间。
- [ ] `gh release view v1.0.0 --json assets --jq '.assets[].size'` 与本地 `web.tar.gz` 一致。

---

## 附：历史 GameJam 提交清单（2026-12-14 归档，仅留档）

- 中文字体嵌入、标题/玩法说明、技能面板、胜负结算、16 单位 3D 模型、阵营选择、音效/BGM、移动/攻击/受击动画 —— 均已落地 ✅
- 字体已换 Noto Sans SC 子集（SIL OFL 可再分发）。
- 导出体检：`bash scripts/verify_export.sh` + 本地 `http.server` 过一遍标题→布阵→战斗→结算。
