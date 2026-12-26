# 分支策略与扩展（DLC）开发

## 分支

| 分支 | 用途 | 线上影响 |
|---|---|---|
| `main` | 稳定基础版（GitHub Pages 从这里部署） | 已打 tag `v1.0-base` 冻结 |
| `dev` | 扩展开发（矮人 / 虫族 / 兽人等新种族、扩展单位） | push 不触发任何部署 |

## 规则

1. **扩展内容只在 `dev` 分支开发**，不要 merge 回 `main`（除非决定发布完整版）。
2. `main` 的 Web 导出预设 `exclude_filter="assets/dlc/*"` —— 即使 dlc 资源误入 main，也**不会**打进网页版 `.pck`（双保险）。
3. **影响基础版行为的改动**（bug 修复 / 体验回退 / 资源替换）先落 `main`，再同步到 `dev`
   （`cherry-pick` 或 `git rebase main`）。「内容归属」判断优先于「在哪支顺手改」——
   卡牌回退（体验回退）曾做在 `dev` 导致 `main` 长期停留在模拟卡牌，是反例。
4. 切分支后若资源结构变化大（dev 加了 `assets/dlc/`），跑 `rm -rf .godot && godot --headless --path . --import` 干净重导。

## 本地导出 / 测试（dev 分支）

```bash
bash scripts/run_tests.sh                                                        # 无头跑测试
godot --path .                                                                   # 直接运行调试（最快迭代）
godot --headless --path . --export-release "macOS" build/macos/MagicMachines.zip # 本地 macOS 打包测试
godot --headless --path . --export-release "Web-Full" build/web/index.html       # 完整版 Web（含 dlc）
```

## 导出预设

| 预设 | 用途 | 是否含 dlc |
|---|---|---|
| `Web` | 基础版线上部署（CI 用这个） | ❌ 排除 `assets/dlc/*` |
| `Web-Full` | 完整版 / 测试版 | ✅ 全量 |
| `macOS` / `Windows Desktop` / `Linux` | 本地测试 | ✅ 全量 |

## 扩展资源目录

`assets/dlc/<race>/`（基础版 Web 预设会排除这个目录）。
