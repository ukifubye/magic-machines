# 种族表化 + dlc 标记 + 权益接口 · 任务清单

> 付费解锁 + 跨端同步（Steam/网站）共同的地基。三个任务按依赖顺序做，每步跑全量回归（基线断言不漂移）。

## 现状（已摸清）

- ✅ 单位数据已数据驱动：`UnitData.UNITS` 每单位带 `race` 字段；`units_for_race()` / `deployable()` 已按 race 过滤。
- ✅ 已有「扩展单位」概念：`UnitData.EXPANSION_UNITS`（6 个）+ `is_expansion(id)`（部署校验在用）。
- ❌ **种族是二元硬编码**：`RACE_DRAGON`/`RACE_ELF` 两个常量，`main.gd` 里 `is_elf ? A : B` 式的配色/名字/底座/敌人判断到处是。
- ❌ AI 有「龙 vs 精灵」的种族特定启发式（集火圣武士、精灵锚点）。

---

## 阶段 0：种族表化重构（唯一会动核心代码的一步）

**目标**：加新种族 = 加数据 + 素材，核心逻辑零改动。

### 0.1 建种族数据表

新建 `src/core/race_data.gd`（`class_name RaceData`）：

```gdscript
const RACES := {
    "dragon": {"name": "机械龙族", "theme": TITLE_CYAN, "base_shape": "hex",    "dlc": ""},
    "elf":    {"name": "魔法精灵族", "theme": TITLE_GOLD, "base_shape": "circle", "dlc": ""},
    # 将来： "dwarf": {"name": "矮人族", "theme": …, "base_shape": "square", "dlc": "dwarf"},
}
```

- 保留 `RACE_DRAGON`/`RACE_ELF` 常量作为 id（向后兼容，避免大改测试）。
- `theme` 色值从 `main.gd` 的 `TITLE_CYAN`/`TITLE_GOLD` 迁过来。

### 0.2 `main.gd`：二元判断 → 查表

| 位置 | 现状 | 改法 |
|---|---|---|
| `_race_name()` (3852) | `机械龙族 if dragon else 精灵族` | `I18n.t(RaceData.RACES[race].name)` |
| 配色 `_accent()` (2362) | `TITLE_CYAN if dragon else TITLE_GOLD` | `RaceData.RACES[race].theme` |
| 卡牌阵营标签 `is_elf` (2702) | `race == RACE_ELF` | `RaceData.RACES[race]` 查表（名字/配色） |
| `_enemy_race()` (3845) | `ELF if dragon else DRAGON`（二元） | 通用：从 `RACES` 里选一个 ≠ 我方的（2 人局） |

### 0.3 底座形状查表

`_make_piece` 里「六边形（龙）vs 圆形（精灵）」的底座形状判断 → `RaceData.RACES[race].base_shape`。

### 0.4 `Deployment.DEFAULT_LAYOUT` 迁表

`DEFAULT_LAYOUT`（`RACE_DRAGON`/`RACE_ELF` 两个 key）→ 迁到 `RACES[race]["layout"]`。

### 0.5 `battle_ai.gd` 种族特定策略

- 172 行「龙集火圣武士」、894 行「精灵锚点」是**龙 vs 精灵的专属 AI 启发式**。
- 方案：保留这两条作为「dragon vs elf 对局」的策略分支，**新种族对局走通用 AI**（不集火特定单位），后续再为新种族补专属策略。

### 0.6 验证

全量回归全绿（基线 104+ 断言一个不漂），`bad_keys()=0`。

---

## 阶段 1：dlc 标记（解锁数据）

**目标**：每个种族/单位标注「归属哪个 dlc」，基础内容 dlc=""。

- `RACES` 表已带 `dlc` 字段（0.1 里就预留了）：`dragon`/`elf` = `""`（基础免费），`dwarf`/`zerg`/`orc` = 各自的 dlc id。
- `UnitData`：
  - 把 `EXPANSION_UNITS`（硬编码列表）泛化成 `UNITS[id]["dlc"]` 字段（每个单位标注归属 dlc，基础单位 `""`）。
  - `is_expansion(id)` → 改 `dlc_of(id) -> String`（返回 dlc id，空串 = 基础）。
- 部署校验 `deployment.gd:189` 的 `is_expansion` 判断同步改成读 `dlc` 字段 + `Entitlements`。

---

## 阶段 2：Entitlements 权益接口

**目标**：游戏能查「当前账号是否有某 dlc 的权益」，开发期用本地占位、发行期换真后端。

### 2.1 新建 `src/core/entitlements.gd`

```gdscript
class_name Entitlements
# 本地占位实现：开发期默认「全解锁」，发行期换成查后端权益表。
static func owns_dlc(dlc_id: String) -> bool:
    return true  # 占位
static func has_race(race_id: String) -> bool:
    return owns_dlc(RaceData.RACES[race_id].dlc)  # 基础种族 dlc="" → 恒 true
```

### 2.2 UI 集成（解锁检查）

- 阵营选择界面：未解锁种族**灰显 + 锁图标**（复用 `dlc` 字段 + `Entitlements.has_race`）。
- 布阵校验：`deployable()` 过滤掉「未解锁 dlc」的单位。

### 2.3 发行期替换（真账号系统，本清单不做）

- 把 `Entitlements.owns_dlc` 的占位实现换成查后端权益表（账号 → 拥有的 dlc）。
- Steam 端：登录时 Steamworks API 查 DLC 列表 → 更新权益表；退款收回。
- 网站端：购买 → 写权益表；登录 → 读权益表。

---

## 依赖与顺序

```
阶段 0（种族表化）→ 阶段 1（dlc 标记）→ 阶段 2（Entitlements）
        └─ 只有 0 会动核心逻辑，1/2 都是加数据/加接口，风险递减
```

每阶段独立提交 + 全量回归，保证「基础版断言不漂移」。
