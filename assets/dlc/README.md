# 扩展内容目录（DLC）

> 付费/扩展种族与单位的所有**资源素材**统一放这里，按种族分子目录。

## 目录约定

- 每个扩展种族一个子目录：`assets/dlc/dwarf/`、`assets/dlc/zerg/`、`assets/dlc/orc/`…
- 基础版（`main` 分支）的 Web 导出预设带 `exclude_filter="assets/dlc/*"`，**这些内容不会打进基础版网页版的 `.pck`**。
- 完整版/测试版用 `Web-Full` 预设（全量导出，含 dlc）。

## 每个种族目录内放

- 单位立绘 / 卡面插画（`<unit_id>.png`）
- 3D 模型（`.glb`）
- 音效 / BGM
- 种族专属 UI 素材

## 数据（不放这里）

单位属性 / 技能 / 特性**数据**加在代码数据表里（`src/core/unit_data.gd`、`skills.gd`、`src/render/trait_text.gd`），每个单位/种族带 `dlc` 解锁标记——数据走代码、素材走本目录。
