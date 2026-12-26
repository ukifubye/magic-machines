# 阶段 3.3 — 技能实现（33 个新单位）任务规划

> **本文件给接手者（Claude Code）的完整任务书。** 目标：实现矮人/虫族/兽人三族 33 个新单位的 △特性 + ★技能。
> 单位数据已就位（`src/core/unit_data.gd` 的 `UNITS` 表 + `DLC_UNITS`），完整技能文案见 `docs/races-data.md`（第 128 行起）。
> 模型已就位（`assets/dlc/models/<race>/<unit_id>.glb`），已挂入 `scenes/main.gd` 的 `UNIT_MODELS`。

---

## 〇、架构速览（先读懂再动手）

游戏是 **纯逻辑层 + 表现层分离** 的确定性引擎。技能只改逻辑层，表现层自动跟随。

### 核心文件（改技能必动这几处）

| 文件 | 职责 | 关键位置 |
|---|---|---|
| `src/core/unit_data.gd` | 单位数据 + △特性常量/映射 + 共享行动点 | `TRAIT_*` 常量 40–55 行；`TRAITS` 映射 57–73 行；`SHARE_AP`/`SHARE_KINDS` 76–88 行 |
| `src/core/skills.gd` | ★技能元数据 + 效果实现 | `SKILLS` 17–41；`UNIT_SKILLS` 44–60；`_apply()` 分发 123–148；实现函数 154–691 |
| `src/core/triggers.gd` | △被动触发钩子（回合始/末、受伤、造成伤害） | 全文件 44 行 |
| `src/core/unit_instance.gd` | 单位实例 + 状态常量 | `STATUS_*` 11–28 行 |
| `src/core/rules.gd` | 攻击/伤害/视线/光环等规则 | 攻击 `resolve_attack`、直线 `line_attack`、伤害 `deal_damage` |
| `src/core/battle_state.gd` | 棋盘状态（单位/格子/生成/移动） | `spawn_unit`/`move_unit`/`swap_positions`/`gain_charge` |
| `src/render/skill_text.gd` | ★技能文案（每个技能补一条） | `TEXT` 字典 |
| `src/render/trait_text.gd` | △特性文案（每个特性补一条） | `TEXT` 字典 |
| `src/i18n.gd` | 中英翻译（新文案要加英文） | 键值对 |

### 已有状态（`unit_instance.gd`，18 个，直接可用）

`bleed`(流血) `poison`(中毒) `stun`(晕眩/震慑/失能) `root`(禁足) `slow`(移速-1) `invisible`(隐匿) `incendiary` `frost` `atk_up` `atk_down` `move_up` `move_down` `range_up` `range_down` `guard` `beast` `unyielding` `illusion`

> ⚠️ `bleed`/`poison` 已存在，但需确认 `rules.gd` 里「中毒=移速-1+受伤伤害+1」「流血=每回合❤-1」「生命回复清除两者」的完整结算是否已实现。若未实现，按 `docs/races-data.md` 语义补齐（这是兽人重弩手/毒液怪的依赖）。

---

## 一、复用清单（照抄现有模式，改参数即可）

新增 ★技能时：在 `skills.gd` 补 `SKILLS` 元数据 + `UNIT_SKILLS` 映射 + `_apply()` 的 match 分支 + 实现函数；在 `skill_text.gd` 补文案。参考以下「样板」：

| 新技能（单位） | 参考样板（skills.gd 函数） | 说明 |
|---|---|---|
| 燃火术/专注研发/制药/顿悟/驯化/战术准备（各 +1○） | `_treant_sap` 的 `_add_charge(unit,1)` 部分 | 纯「获得 1○」，注意校验条件（如「本回合未行动」等） |
| 矮人医生★治疗 | `_wyrm_repair` / `_paladin_heal` | 相邻/范围内友方回血 X，用 `_heal_has_effect()` 防空转 |
| 虫族女王★繁殖（孵化 2X 异变兽，场上≤6） | `_factory_produce` / `_druid_summon` | `spawn_unit("mutant_beast", ...)` + cap 6 |
| 兽人驯兽师★呼唤支援（召唤狮鹫，场上≤1） | `_prince_mirror` 的召唤段 | `spawn_unit("griffin", ...)` + cap 1 |
| 矮人狂战士★旋风斩（相邻每个敌攻击） | `_treant_quake` 的遍历段 | 遍历 `HexGrid.neighbours()` 逐个 `resolve_attack` |
| 兽人族长★开天辟地（锥形 2 格） | `_lord_roar` | `HexGrid.cone()`，改「震慑」为「攻击」 |
| 泥浆蝇★溅射（锥形 AOE） | `_lord_roar` 的锥形 + 攻击 | 同上 |
| 矮人战斗机甲★激光（直线贯穿） | `_pterosaur_double` 的 `Rules.line_attack()` | 单方向版 |
| 火球术（3×3 AOE） | `_queen_guard_song` 的 `HexGrid.cells_within()` | 对范围内每单位掷骰 |
| 王之荣耀（相邻友方 +1○） | `_sword_guard` 的相邻遍历 | 改「+guard」为「gain_charge」 |
| 战吼（相邻友方攻击+1） | `_queen_inspire_song` 缩小到相邻 | `add_status(STATUS_ATK_UP, 1)` |
| 魔能爆破（相邻敌 1 伤+击退） | `_treant_quake` + `_knockback` | 固定 1 伤 + 击退 |
| 附魔攻击（攻击力+2+命中击退） | `_gatling_incendiary` 的自增益模式 | `add_status(STATUS_ATK_UP, 1)` + 攻击附带击退 |
| 狂暴（攻击+2 受伤减半） | 自增益状态 | `add_status(STATUS_ATK_UP, ...)` + 减伤标记 |
| 强弩（命中→倒地=下回合无法行动） | `_trex_bite` 的命中附状态 | 复用 `STATUS_STUN`（倒地语义=失能） |
| 狙击（攻击力+1 命中额外+1） | `_gatling_incendiary` 自增益 + 攻击附加 | |
| 连珠炮（连射模式） | 参照 `TRAIT_SUPPRESSIVE`（火力覆盖）实现 | 本回合可多次攻击 |
| 疾风连击（消耗 X○ 打 X 次） | 循环 `resolve_attack` X 次 | 可变消耗，参照 `_factory_produce` 的 `amount` 参数 |
| 神迹（神域翻倍） | 自增益状态 | 光环数值翻倍标记 |
| 治疗类（疗愈真言等） | `_paladin_heal` | 范围回血 |

---

## 二、需要新写的机制（难点，按依赖排序）

### 2.1 新光环（trait，复用 `TRAIT_HASTE_AURA` 模式）

「加速领域」已实现为 `TRAIT_HASTE_AURA` + rules.gd 里的光环判定。下列新 trait 同类，照做：

| 新 trait | 效果 | 关键 |
|---|---|---|
| 提供道具（矮人工匠） | 相邻己方攻击+1 | 相邻范围光环 |
| 士气激发（兽人指挥官） | 2 格己方移速+1 | 2 格光环 |
| 神域（兽人战争牧师） | 2 格友方受伤-1 | 2 格光环，注意与 guard 叠加 |
| 粘稠菌毯（诞育之巢） | 3 格敌移-1 / 己移+1 | 3 格双向光环 |
| 火焰护甲（火焰术士） | 相邻敌回合开始受 1 火伤 | 回合开始钩子 + 光环 |

### 2.2 新被动触发（扩展 `triggers.gd`）

现有 4 个钩子：`on_turn_start` / `on_turn_end` / `on_damaged` / `on_dealt_damage`。下列 trait 需要新增钩子或扩展现有钩子：

| 新 trait | 触发时点 | 钩子 |
|---|---|---|
| 凝神聚气/屏息（回合结束+○） | 回合结束，本回合未行动 | `on_turn_end` 扩展 |
| 战舞（命中+○）/ 杀气血脉（击杀+○）/ 力拔山兮（命中+伤+○） | 造成伤害/击杀 | `on_dealt_damage` + 击杀钩子 |
| 能量转化（受伤+○）/ 真气护体（受伤减半+反伤） | 受伤 | `on_damaged` 扩展 |
| 蓄能（无伤+○） | 回合开始 | 已有 `TRAIT_STORE` |
| 噬能（被命中者回合结束-○） | 回合结束 | `on_turn_end` 扩展 |
| 不灭兽身（❤<1 昏迷不死） | 死亡结算 | `rules.gd` 死亡结算前拦截 |
| 终焉之光（女王死→巢变新女王） | 死亡结算 | 同上 |
| 相对时空（弃 AP 换○） | 放弃行动点 | action_layer |

### 2.3 载具系统（大型扑翼机 + 兽人战车，全新机制）

现有代码**无载具概念**，需从零建：
- 「搭载」= 单位放载体正上方，两者绑定为一个整体移动（载体移动时携带单位）。
- 登机/投放（扑翼机）、搭车/下车（战车）：把相邻己方单位搬上/搬下。
- 载体被消灭前搭载单位不受伤害；被消灭时搭载单位受 1 点坠落伤害。
- 载体 `attack=0`（已在 UNITS 数据里），扑翼机 `move_type=FLYING`。
- **建议**：在 `UnitInstance` 加 `carrying: Array` / `carried_by: int` 字段，`battle_state.move_unit` 里联动；或单独建一个「载具」模块，避免污染核心移动逻辑。二选一，选**污染最小**的方案。

### 2.4 精神控制 / 摄魂术（改阵营，全新）

- 虫族女王★精神控制：目标本回合（1○）或到下回合（2○）变为己方。
- 死灵法师★摄魂术：目标被消灭后满❤复活为己方。
- **关键**：单位 `owner` 可变会导致 AI/胜负判定/共享行动点复杂化。建议：先实现「临时 owner 覆盖」字段（`temp_owner` + 到期回合），不动基础 `owner`；摄魂术走「死亡后重生为新 owner」路径（已有 `spawn_unit` 可复用）。

### 2.5 史莱姆（战力浮动 + 分裂变色，全新）

- △战力浮动：`move`/`attack` = 当前 `hp`（动态，改 `Stats.effective_move` / 攻击力取值时对史莱姆特殊处理，或用 `slime` trait 判定的重载）。
- △分裂：受伤瞬间变色（绿→蓝→黄）并分裂成 hp 减半的两个，选一个承伤；❤=1 无法分裂。
- △流动：所有史莱姆共享行动点（复用 `SHARE_AP`）。
- **建议**：变色用「按 hp 档位映射颜色」+ 分裂在 `deal_damage` 前拦截。

### 2.6 模仿 / 吞噬 / 封印（复用「不屈龙魂」吸收机制）

- 矮人学者★意会、兽人织法者★愿力具现化：复制目标技能/属性 → 参照 `Skills.instance_skills()` + `unit.absorbed_units`（机械龙王的「不屈龙魂」已实现「动态获得技能」）。
- 兵王蚁△噬魂者：击杀后获得目标 △特性 → 完全同「不屈龙魂」的 trait 吸收，加一个 `TRAIT_SOUL_EATER` 复用即可。
- 巨型狼蛛★封印：覆盖目标格子（双方重叠）→ 全新，但可先降级为「目标 stun + 双方不可行动」的近似，标注 TODO。

### 2.7 时间停滞（跳过回合，全新）

- 超时空机龙★时间停滞：四种颜色己方单位各 1○，对手跳过 1 回合。
- 改 `turn_manager.gd` 的回合推进：加「跳过下一玩家回合」标记。

---

## 三、推荐执行顺序（Claude Code 照此推进）

1. **先补文案 + 元数据骨架**：把 33 个单位的全部 △/★ 写进 `trait_text.gd` / `skill_text.gd` / `SKILLS` / `UNIT_SKILLS` / `TRAITS`（效果先 stub 返回 `{"ok": false, "error": "未实现"}`）。这样文案/卡面先完整，`test_skill_text` 能过。
2. **Phase A 复用型技能**（第一节清单）：逐个实现，每个写一个测试断言。
3. **Phase B 新状态/新触发**（第二节 2.1/2.2）：先补 `bleed`/`poison` 结算（若缺），再加新光环 + 新钩子。
4. **Phase C 全新机制**（2.3–2.7）：载具 → 精神控制 → 史莱姆 → 模仿/吞噬 → 时间停滞，按依赖逐个攻，每个独立 commit。
5. **每步跑** `bash scripts/run_tests.sh`，保持全绿再进下一步。

---

## 四、验收标准

- [ ] `bash scripts/run_tests.sh` 全绿（exit 0）。
- [ ] 33 个单位的每个 △特性 + ★技能都有实现（不是 stub），并在 `tests/test_all.gd` 或新建 `tests/test_dlc_skills.gd` 里有对应断言。
- [ ] 每个新技能/特性在 `skill_text.gd` / `trait_text.gd` 有中英文案（`i18n.gd` 同步）。
- [ ] 新单位可在对局中部署、移动、攻击、使用技能（冒烟测试截图或 `test_dlc_skills.gd`）。
- [ ] 不改动基础版 22 个单位的现有行为（现有测试全绿即保证）。
- [ ] 每个全新机制（载具/精神控制/史莱姆/模仿/时间停滞）单独一个 commit + devlog 条目。

---

## 五、约束与坑（务必遵守）

- **纯逻辑层确定性**：技能实现不引入随机（随机走 `state.rng`），不依赖渲染节点。
- **先校验后改状态**：`use_skill` 的约定——校验失败返回 `{"ok":false}` 且不留副作用（否则「选错目标」变不可逆）。
- **无效果不计费**：空挥/满血治疗/无目标时返回失败，不扣○（`rules.md #19`）。
- **○ 上限 3**：所有 `+○` 用 `_add_charge`/`gain_charge` 封顶。
- **每回合一个 ★技能**：`has_used_skill` 标记已存在，新技能不用管，自动生效。
- **文案措辞以 `docs/races-data.md` 原文为准**，不自行改写技能语义。
- **兽人 9 个可部署是「9 选 6」**：技能实现阶段不处理选择界面（那是 3.5），但别假设「每族固定 6 个可部署单位一定同时在场」。
- **测试**：新技能必须覆盖「成功」「空挥不扣○」「目标非法不扣○」三种情形（现有测试都这么写）。
