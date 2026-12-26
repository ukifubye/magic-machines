# 机械魔法战棋 · 中英对照审阅文档

> 左列中文 = 源文；右列英文 = 翻译草稿（已按你的审阅意见更新）。
> 符号：`○`=充能点、`★`=主动技能、`△`=被动特性、`%d/%s/%f`=占位符。


## 标题 / 主菜单

| # | 中文（源文） | English |
|---|------|------|
| 1 | 新手教程 | Tutorial |
| 2 | 开始游戏 | Start Game |
| 3 | 载入游戏 | Load Game |
| 4 | 设置 | Settings |
| 5 | 退出游戏 | Quit Game |
| 6 | 人机模式 | Single Player |
| 7 | 热座模式 | Hot-Seat |
| 8 | 联机模式 | Multi-Players |
| 9 | ‹ 返回 | ‹ Back |
| 10 | 玩法说明 | How to Play |
| 11 | 返回 | Back |
| 12 | 机械龙族 | Mechanical Dragons |
| 13 | 魔法精灵族 | Magic Elves |
| 14 | 选择你的阵营 | Choose Your Faction |
| 15 | 玩家 %d · 选择阵营 | Player %d · Choose Faction |
| 16 | 点击水晶开始游戏 | Click the Crystal to Start |
| 17 | 全屏切换 | Fullscreen |
| 18 | 时空裂隙开启，能源枯竭的机械龙族闯入精灵世界， / 争夺那能提供无限能源的魔法晶石。 | A rift in spacetime opens. The energy-starved Machine Dragons / invade the elven world, fighting for the magic crystal of infinite energy. |

## 布阵界面

| # | 中文（源文） | English |
|---|------|------|
| 19 | 精灵族 | Elves |
| 20 | 准备好了 | Ready |
| 21 | 开始战斗 | Start Battle |
| 22 | 自定义部署 | Custom Deploy |
| 23 | 布阵 · %s%s · 已放置 %d/%d | Deployment · %s%s · Placed %d/%d |
| 24 | 「%s」待落位：点一个亮的格子。 | "%s" is ready to place: tap a lit tile. |
| 25 | 点下方单位 → 点亮的格子落位。 | Tap a unit below → tap a lit tile to place it. |
| 26 | 已用默认布局摆好：点「开始战斗」，或点「自定义部署」重摆。 | Default layout ready: tap "Start Battle", or "Custom Deploy" to rearrange. |

## 骰子颜色

| # | 中文（源文） | English |
|---|------|------|
| 27 | 红 | Red |
| 28 | 黄 | Yellow |
| 29 | 蓝 | Blue |
| 30 | 绿 | Green |
| 31 | 黑 | Black |
| 32 | 白 | White |

## 技能名

| # | 中文（源文） | English |
|---|------|------|
| 33 | 空间跃迁 | Spatial Warp |
| 34 | 能量链接 | Energy Link |
| 35 | 自爆 | Self-Destruct |
| 36 | 叶木降林 | Sap Offering |
| 37 | 震地波 | Seismic Wave |
| 38 | 修修补补 | Patch Up |
| 39 | 圣光疗愈 | Divine Healing |
| 40 | 撕咬 | Bite |
| 41 | 践踏 | Trample |
| 42 | 燃烧弹 | Incendiary Rounds |
| 43 | 冰冻弹 | Frost Rounds |
| 44 | 巨龙咆哮 | Dragon's Roar |
| 45 | 双管齐下 | Double Barrage |
| 46 | 生产 | Produce |
| 47 | 野兽召唤 | Summon Beasts |
| 48 | 野蛮生长 | Wild Growth |
| 49 | 玄武力场 | Aegis Field |
| 50 | 守御之歌 | Song of Warding |
| 51 | 鼓舞之歌 | Song of Inspiration |
| 52 | 隐匿 | Stealth |
| 53 | 荒野形态 | Wild Shape |
| 54 | 幻象分身 | Mirror Image |
| 55 | 引导激光 | Guiding Laser |

## 技能描述

| # | 中文（源文） | English |
|---|------|------|
| 56 | 锁定视线内 3 格内的一个敌人，本回合所有打得到它且还没攻击过的己方单位，共用这 1 点行动点同时开火，各自独立掷骰。 | Lock onto an enemy within 3 tiles in line of sight. This turn, every allied unit that can reach it and hasn't attacked yet spends this 1 AP to fire together, each rolling separately. |
| 57 | 朝一个方向喷出锥形咆哮，范围内的敌方单位震慑 1 回合（无法行动）。 | Breathe a cone of roaring force in one direction. Enemy units in the area are staggered for 1 turn (cannot act). |
| 58 | 同时朝两个不同的直线方向发动贯穿攻击，每个方向各掷一次骰。 | Launch piercing attacks along two different straight lines at once, rolling once per direction. |
| 59 | 张开力场：相邻的友方单位在下回合开始前，每次受到的伤害 -1。 | Raise a field: until the start of your next turn, adjacent allied units take 1 less damage each time. |
| 60 | 和场上任意一个友方单位互换位置，对方获得 1 个○。 | Swap places with any allied unit on the field; that unit gains 1 ○. |
| 61 | 3 格内，把一个友方单位身上任意数量的○转移给另一个友方单位。 | Within 3 tiles, move any number of ○ from one allied unit to another. |
| 62 | 消耗 X 个○，在相邻空位生产 X 只自爆迅龙（场上最多 3 只）。 | Spend X ○ to produce X Self-Destruct Raptors in adjacent empty tiles (max 3 on field). |
| 63 | 主动引爆，消灭自身；引燃会对相邻的所有单位各造成 1 点伤害。 | Detonate yourself, destroying this unit; the blast deals 1 damage to every adjacent unit. |
| 64 | 对相邻的敌人发动一次攻击；若命中，目标进入流血状态。 | Attack an adjacent enemy; if it hits, the target starts bleeding. |
| 65 | 沿直线冲锋并穿过其他单位，被穿过的每个单位受到 1 点伤害。 | Charge in a straight line through other units, dealing 1 damage to each unit passed through. |
| 66 | 本回合攻击命中的目标及其相邻单位，额外受到 1 点火焰伤害。 | This turn, targets you hit with attacks, plus their adjacent units, take 1 extra fire damage. |
| 67 | 本回合攻击命中的目标及其相邻单位，失去移动力 1 回合。 | This turn, targets you hit with attacks, plus their adjacent units, lose movement for 1 turn. |
| 68 | 3 格内的敌方单位下回合移速 -1、攻击力 -1、远程距离 -1。 | Enemy units within 3 tiles get -1 move, -1 attack, -1 range next turn. |
| 69 | 3 格内的友方单位在己方下回合之前获得强化：移速 +1、攻击力 +1、远程距离 +1。 | Allied units within 3 tiles gain +1 move, +1 attack, +1 range until your next turn. |
| 70 | 进入隐匿：不会被敌人选为目标，也不挡视线，直到下次攻击；隐匿时的攻击掷两次骰取较好的一组。 | Enter stealth: enemies cannot target you and you don't block line of sight until your next attack. While stealthed, attacks are rolled twice and the better set is used. |
| 71 | 消耗 1 点生命，获得 1 个○（不能消耗最后 1 点生命）。 | Lose 1 HP to gain 1 ○ (cannot spend your last HP). |
| 72 | 消耗 X 个○，自身回复 X 点生命。 | Spend X ○ to heal yourself for X HP. |
| 73 | 相邻的所有单位受到 1 点伤害、被击退 1 格并晕眩 1 回合；每影响 1 个敌人，自己获得 1 个○。 | All adjacent units take 1 damage, are pushed back 1 tile, and are stunned for 1 turn; you gain 1 ○ per enemy affected. |
| 74 | 在相邻空位造一个移速、攻击力相同、生命 1 的幻象分身（最多 1 个），与本体共用行动点。 | Create a mirror image with the same move and attack but 1 HP, in an adjacent empty tile (max 1); it shares AP with you. |
| 75 | 变成熊：移速 3、近战攻击 4，并立刻获得 2 个○；每个○可抵消 1 点伤害，○耗尽自动变回人形。 | Transform into a bear: move 3, melee attack 4, and immediately gain 2 ○. Each ○ absorbs 1 damage; when ○ run out you revert to human form. |
| 76 | 消耗 X 个○，在相邻空位召唤 X 只狼灵（场上最多 3 只）。 | Spend X ○ to summon X Wolf Spirits in adjacent empty tiles (max 3 on field). |
| 77 | 视线内 2 格内的一名友方单位（含自己）回复 1 点生命，同时清除流血 / 中毒。 | Heal an allied unit (including yourself) within 2 tiles in line of sight for 1 HP, and remove bleeding / poison. |
| 78 | 相邻的一名友方单位回复 1 点生命，同时清除流血 / 中毒。 | Heal an adjacent allied unit for 1 HP and remove bleeding / poison. |

## 操作提示

| # | 中文（源文） | English |
|---|------|------|
| 79 | 点一个敌方单位 | Tap an enemy unit |
| 80 | 点一个相邻格决定方向 | Tap an adjacent tile to choose direction |
| 81 | 依次点两个不同的相邻格 | Tap two different adjacent tiles in order |
| 82 | 直接发动 | Activate |
| 83 | 点一个友方单位 | Tap an allied unit |
| 84 | 依次点来源与目标，再选数量 | Tap source then target, then choose amount |
| 85 | 选择数量 | Choose amount |
| 86 | 点一个相邻的敌方单位 | Tap an adjacent enemy unit |
| 87 | 点终点格（须在一条直线上、不超过移速） | Tap destination tile (straight line, within move range) |
| 88 | 直接发动，再去攻击 | Activate, then attack |
| 89 | 点一个相邻的友方单位 | Tap an adjacent allied unit |

## 单位名

| # | 中文（源文） | English |
|---|------|------|
| 90 | 机械龙王 | Mechanical Dragon Lord |
| 91 | 风神翼龙 | Wind Pterosaur |
| 92 | 剑甲龙 | Sword-Armor Dragon |
| 93 | 空间传送门 | Space Portal |
| 94 | 热能工厂 | Heat Factory |
| 95 | 自爆迅龙 | Self-Destruct Raptor |
| 96 | 振金霸王龙 | Vibranium T-Rex |
| 97 | 机炮雷龙 | Gatling Thunder Dragon |
| 98 | 无畏蛮龙 | Fearless Brute Dragon |
| 99 | 超时空机龙 | Chrono Dragon |
| 100 | 拾荒小龙 | Scavenger Wyrm |
| 101 | 精灵女王 | Elf Queen |
| 102 | 木精灵游侠 | Wood Elf Ranger |
| 103 | 高等精灵法师 | High Elf Mage |
| 104 | 黄金树人 | Golden Treant |
| 105 | 精灵王子 | Elf Prince |
| 106 | 德鲁伊 | Druid |
| 107 | 暗精灵圣武士 | Dark Elf Paladin |
| 108 | 狼灵召唤兽 | Wolf Spirit |
| 109 | 精灵吟游诗人 | Elf Bard |
| 110 | 死灵法师 | Necromancer |
| 111 | 异族追猎者 | Xenohunter |

## 战斗界面 / 设置 / 联机

| # | 中文（源文） | English |
|---|------|------|
| 112 | 结束回合 | End Turn |
| 113 | ⎌ 撤销 | ⎌ Undo |
| 114 | 投降 | Surrender |
| 115 | 继续游戏 | Resume |
| 116 | 重开一局 | Restart |
| 117 | 保存游戏 | Save Game |
| 118 | 主菜单 | Main Menu |
| 119 | 音效 | Sound |
| 120 | 音效音量 | Sound Volume |
| 121 | 音乐音量 | Music Volume |
| 122 | 关闭 | Close |
| 123 | 确认删除 | Confirm Delete |
| 124 | 取消 | Cancel |
| 125 | 联 机 对 战 | Online Battle |
| 126 | 创建房间 | Create Room |
| 127 | 快速匹配 | Quick Match |
| 128 | 加入 | Join |
| 129 | 载入 | Load |
| 130 | 删除 | Delete |
| 131 | 点单位行动 · 空格 结束回合 · Backspace 撤销 · Esc 菜单 · 右键平移 · 滚轮缩放 · Q/E 旋转 | Tap a unit to act · Space End Turn · Backspace Undo · Esc Menu · Right-drag Pan · Scroll Zoom · Q/E Rotate |
| 132 | 绿格移动 · 红格攻击 · 或点下方技能（右键 / ESC 取消） | Green = move · Red = attack · or tap a skill below (right-click / ESC to cancel) |
| 133 | 绿格移动 · 红格攻击（右键 / ESC 取消） | Green = move · Red = attack (right-click / ESC to cancel) |
| 134 | 「协同攻击」要点一个至少 2 只狼打得到的敌人（红格）· 右键 / ESC 取消 | "Coordinated Attack" needs an enemy at least 2 wolves can reach (red tile) · right-click / ESC to cancel |

## 旁白 / 战斗日志

| # | 中文（源文） | English |
|---|------|------|
| 135 | %s 攻击 | %s attacks |
| 136 | 光环抵消%d | aura absorbed %d |
| 137 | 抵消%d | absorbed %d |
| 138 | %s 攻击伤害%d，%s，生命♥-%d | %s dealt %d damage, %s, HP -%d |
| 139 | %s 攻击伤害%d，%s，生命不变 | %s dealt %d damage, %s, HP unchanged |
| 140 | 对局结束，玩家 %d 胜 | Game over, Player %d wins |
| 141 | 对局结束 | Game over |
| 142 | 已执行 | Done |
| 143 | 攻击力 0：无法造成伤害 | Attack 0: cannot deal damage |
| 144 | 掷 %d 颗骰 · 每颗命中 %s | Rolls %d dice · each hits on %s |
| 145 | 期望 %.1f 点 · 至少命中 1 次 %d%% | Expected %.1f hits · at least 1 hit %d%% |
| 146 | 生命 %d：这一击无法击杀 | HP %d: this attack cannot kill |
| 147 | 击杀（生命 %d）约 %d%% | Kill (HP %d) ≈ %d%% |
| 148 | 连续速射：攻击距离 -1、攻击力 +1（共 %d 骰），掷骰前把骰子分配给射程内的不同敌人。 | Rapid Fire: range -1, attack +1 (%d dice total); assign dice to different enemies in range before rolling. |
| 149 | 点一个敌人，所有打得到它且还没攻击的狼灵一起攻击：共用 1 点行动点，每只狼攻击力 +1（狂暴嗜血）。 | Tap an enemy; every Wolf Spirit that can reach it and hasn't attacked strikes together: share 1 AP, each wolf gets +1 attack (Bloodlust). |

## 特性（△）

| # | 中文（源文） | English |
|---|------|------|
| 150 | 不屈龙魂 | Unyielding Dragon Soul |
| 151 | 贯穿光束 | Piercing Beam |
| 152 | 势不可挡 | Unstoppable |
| 153 | 加速领域 | Haste Aura |
| 154 | 蓄能 | Energy Store |
| 155 | 引燃 | Ignite |
| 156 | 火力覆盖 | Suppressive Fire |
| 157 | 女王之怒 | Queen's Wrath |
| 158 | 精准抛射 | Precise Shot |
| 159 | 连续速射 | Rapid Fire |
| 160 | 魔力法球 | Mana Orb |
| 161 | 战意汹涌 | Battle Lust |
| 162 | 自然之力 | Nature's Force |
| 163 | 守护光环 | Guardian Aura |
| 164 | 群狼共舞 | Pack Flow |
| 165 | 狂暴嗜血 | Bloodlust |
| 166 | 当❤️<3 时进入不屈状态（每回合最多受 1 点伤害），立刻获得 2 个○，并吸收己方所有被消灭的生命单位的龙魂，获得其 △特性和★技能。 | When HP < 3, enter an Unyielding state (max 1 damage per turn), immediately gain 2 ○, and absorb the dragon souls of all your fallen living units, gaining their △traits and ★skills. |
| 167 | 每次攻击可以贯穿指定直线方向上射程范围内的所有敌方单位（命中骰仅掷 1 次，对每个被命中的目标分别结算伤害）。 | Each attack pierces all enemy units in range along a chosen straight line (roll the hit die once; resolve damage separately for each target hit). |
| 168 | 如果在本回合内沿直线移动了 X 格，那么以移动方向正前方的敌方单位为攻击目标时，攻击力增加 X。如果攻击命中，可以将目标向远离剑甲龙的任意方向推开一格。 | If you moved X tiles in a straight line this turn, attacking the enemy directly ahead in your move direction gets +X attack. On hit, you may push the target 1 tile away in any direction. |
| 169 | 2 格范围内所有己方的生命单位移速 +1。 | All your living units within 2 tiles get +1 move. |
| 170 | 如果热能工厂在其他玩家的回合里没有受到伤害，就增加 1 个○（每轮 1 次）。 | If the Heat Factory took no damage during other players' turns, gain 1 ○ (once per round). |
| 171 | 当自爆迅龙被消灭时，对所有相邻单位造成 1 点伤害。 | When the Self-Destruct Raptor is destroyed, deal 1 damage to all adjacent units. |
| 172 | 机炮雷龙每回合可以消耗 1 个行动点发动两次攻击，可以为每次攻击单独宣告目标。 | The Gatling Thunder Dragon can spend 1 AP to make two attacks each turn, declaring targets separately. |
| 173 | 每当获得○时可以立刻分配给 3 格范围内的任何己方单位。女王每次受到伤害，获得 1 个○。 | Whenever she gains ○, she may immediately distribute them to any allied unit within 3 tiles. She gains 1 ○ each time she takes damage. |
| 174 | 游侠的攻击目标选取不受视线规则限制。 | The Ranger's target selection ignores line-of-sight rules. |
| 175 | 可选择以速射模式发动攻击，攻击距离 -1、攻击力 +1，可以选择射程内的不同敌方单位作为目标，并在掷骰前宣告分配给每个目标的命中骰数量。 | May attack in Rapid Fire mode: range -1, attack +1; choose different enemy targets in range and declare dice assigned to each before rolling. |
| 176 | 如果本回合里法师没有发动攻击，回合结束时获得 1 个○。在被敌方攻击时，可以消耗 X 个○来抵御 X 点伤害。 | If the Mage didn't attack this turn, gain 1 ○ at turn end. When attacked, you may spend X ○ to block X damage. |
| 177 | 如果攻击对敌方单位造成了 X 点伤害，那么就获得 X 个○。 | If your attack deals X damage to an enemy unit, gain X ○. |
| 178 | 德鲁伊在游戏开始时自带 2 个○。 | The Druid starts the game with 2 ○. |
| 179 | 距离 2 格范围内的所有友方单位获得圣光庇护，任一回合里首次受到的伤害 -1。如果该技能被触发，圣武士在当回合结束时获得 1 个○。 | All allied units within 2 tiles gain holy protection: -1 damage from the first hit each turn. When triggered, the Paladin gains 1 ○ at turn end. |
| 180 | 所有场上的狼灵召唤兽共享行动点，只消耗 1 个行动点可以同时移动或同时攻击。狼灵召唤兽获得的○会汇集到德鲁伊身上。 | All Wolf Spirits on the field share AP, spending 1 AP to move or attack together. ○ they gain is pooled to the Druid. |
| 181 | 当多只狼灵召唤兽攻击同一目标时，每一只狼灵召唤兽的攻击力 +1。 | When multiple Wolf Spirits attack the same target, each gets +1 attack. |
| 182 | 生命 %d · 移动 %d · 攻击 %d | HP %d · Move %d · Attack %d |

## 技能面板脚注 / 费用 / 锁定原因

| # | 中文（源文） | English |
|---|------|------|
| 183 | 每个单位每回合只能发动 1 个★技能 | Each unit can use only 1 ★skill per turn |
| 184 | 消耗 %d○ | Cost %d○ |
| 185 | 不消耗 ○ | No ○ cost |
| 186 | 该单位被晕眩，无法行动 | This unit is stunned and cannot act |
| 187 | 本回合已经发动过 ★技能 | Already used a ★skill this turn |
| 188 | 充能不足：需要 ○%d，现有 ○%d | Not enough charge: need ○%d, have ○%d |
| 189 | 现在不能发动 | Cannot use right now |

---

共 **189** 条。


## 玩法说明（How to Play）英文正文

```
[Goal] Defeat the enemy leader (Mechanical Dragon Lord / Elf Queen) to win.

[Deployment] Before battle, place 6 units onto your glowing deployment tiles; your leader enters automatically.

[Actions] Each turn you have 3 Action Points (AP):
· Move: select your unit → tap a green highlighted tile
· Attack: select your unit → tap a red highlighted enemy
· Skill: select your unit → tap the skill bar below (★ active / △ passive)

[Charge] Destroy an enemy unit → your leader +1○; ending your turn on the central magic crystal tile → +1○. Most skills cost ○.

[Turns] Tap "End Turn" in the top-right to hand over (the opponent is AI-controlled).

[Camera] Scroll to zoom · right/middle-drag or WASD to pan · left-drag to rotate/pitch (drag up/down for pitch) · Q/E rotate · Z/X pitch · F focus selection · R reset · M mute.

[Win/Loss] If your leader falls you lose; defeat the enemy leader to win.
```

---

## 附：EN 表全量（自动导出，共 412 条）

> 上面的 1–189 是首批审阅表（标题 / 布阵 / 技能 / 特性 / 面板脚注）。
> **第二批（2026-12-26）** 把战斗 HUD、日志、状态说明、技能输入提示、错误文案、设置 / 存档 / 联机大厅 / 教程 / 结算全部补齐，
> 直接写进 `src/i18n.gd` 的 `EN` 表；这里按字典顺序全量列出，方便对照审阅。
> `%d` / `%s` 是占位符，中英两版数量必须一致（`tests/test_i18n.gd` 会校验）。

| # | 源文 | English |
|---|------|---------|
| 1 | 新手教程 | Tutorial |
| 2 | 开始游戏 | Start Game |
| 3 | 载入游戏 | Load Game |
| 4 | 设置 | Settings |
| 5 | 退出游戏 | Quit Game |
| 6 | 人机模式 | Single Player |
| 7 | 热座模式 | Hot-Seat |
| 8 | 联机模式 | Multi-Players |
| 9 | ‹ 返回 | ‹ Back |
| 10 | 玩法说明 | How to Play |
| 11 | 返回 | Back |
| 12 | 机械龙族 | Mechanical Dragons |
| 13 | 魔法精灵族 | Magic Elves |
| 14 | 矮人族 | Dwarves |
| 15 | 虫族 | Zerg |
| 16 | 兽人族 | Orcs |
| 17 | 选择你的阵营 | Choose Your Faction |
| 18 | 玩家 %d · 选择阵营 | Player %d · Choose Faction |
| 19 | 点击水晶开始游戏 | Click the Crystal to Start |
| 20 | 全屏切换 | Fullscreen |
| 21 | 时空裂隙开启，能源枯竭的机械龙族闯入精灵世界， / 争夺那能提供无限能源的魔法晶石。 | A rift in spacetime opens. The energy-starved Machine Dragons / invade the elven world, fighting for the magic crystal of infinite energy. |
| 22 | 精灵族 | Elves |
| 23 | 准备好了 | Ready |
| 24 | 开始战斗 | Start Battle |
| 25 | 自定义部署 | Custom Deploy |
| 26 | 布阵 · %s%s · 已放置 %d/%d | Deployment · %s%s · Placed %d/%d |
| 27 | 「%s」待落位：点一个亮的格子。 | "%s" is ready to place: tap a lit tile. |
| 28 | 点下方单位 → 点亮的格子落位。 | Tap a unit below → tap a lit tile to place it. |
| 29 | 已用默认布局摆好：点「开始战斗」，或点「自定义部署」重摆。 | Default layout ready: tap "Start Battle", or "Custom Deploy" to rearrange. |
| 30 | 红 | Red |
| 31 | 黄 | Yellow |
| 32 | 蓝 | Blue |
| 33 | 绿 | Green |
| 34 | 黑 | Black |
| 35 | 白 | White |
| 36 | 空间跃迁 | Spatial Warp |
| 37 | 能量链接 | Energy Link |
| 38 | 自爆 | Self-Destruct |
| 39 | 叶木降林 | Sap Offering |
| 40 | 震地波 | Seismic Wave |
| 41 | 修修补补 | Patch Up |
| 42 | 圣光疗愈 | Divine Healing |
| 43 | 撕咬 | Bite |
| 44 | 践踏 | Trample |
| 45 | 燃烧弹 | Incendiary Rounds |
| 46 | 冰冻弹 | Frost Rounds |
| 47 | 巨龙咆哮 | Dragon's Roar |
| 48 | 双管齐下 | Double Barrage |
| 49 | 生产 | Produce |
| 50 | 野兽召唤 | Summon Beasts |
| 51 | 野蛮生长 | Wild Growth |
| 52 | 玄武力场 | Aegis Field |
| 53 | 守御之歌 | Song of Warding |
| 54 | 鼓舞之歌 | Song of Inspiration |
| 55 | 隐匿 | Stealth |
| 56 | 荒野形态 | Wild Shape |
| 57 | 幻象分身 | Mirror Image |
| 58 | 引导激光 | Guiding Laser |
| 59 | 锁定视线内 3 格内的一个敌人，本回合所有打得到它且还没攻击过的己方单位，共用这 1 点行动点同时开火，各自独立掷骰。 | Lock onto an enemy within 3 tiles in line of sight. This turn, every allied unit that can reach it and hasn't attacked yet spends this 1 AP to fire together, each rolling separately. |
| 60 | 朝一个方向喷出锥形咆哮，范围内的敌方单位震慑 1 回合（无法行动）。 | Breathe a cone of roaring force in one direction. Enemy units in the area are staggered for 1 turn (cannot act). |
| 61 | 同时朝两个不同的直线方向发动贯穿攻击，每个方向各掷一次骰。 | Launch piercing attacks along two different straight lines at once, rolling once per direction. |
| 62 | 张开力场：相邻的友方单位在下回合开始前，每次受到的伤害 -1。 | Raise a field: until the start of your next turn, adjacent allied units take 1 less damage each time. |
| 63 | 和场上任意一个友方单位互换位置，对方获得 1 个○。 | Swap places with any allied unit on the field; that unit gains 1 ○. |
| 64 | 3 格内，把一个友方单位身上任意数量的○转移给另一个友方单位。 | Within 3 tiles, move any number of ○ from one allied unit to another. |
| 65 | 消耗 X 个○，在相邻空位生产 X 只自爆迅龙（场上最多 3 只）。 | Spend X ○ to produce X Self-Destruct Raptors in adjacent empty tiles (max 3 on field). |
| 66 | 主动引爆，消灭自身；引燃会对相邻的所有单位各造成 1 点伤害。 | Detonate yourself, destroying this unit; the blast deals 1 damage to every adjacent unit. |
| 67 | 对相邻的敌人发动一次攻击；若命中，目标进入流血状态。 | Attack an adjacent enemy; if it hits, the target starts bleeding. |
| 68 | 沿直线冲锋并穿过其他单位，被穿过的每个单位受到 1 点伤害。 | Charge in a straight line through other units, dealing 1 damage to each unit passed through. |
| 69 | 本回合攻击命中的目标及其相邻单位，额外受到 1 点火焰伤害。 | This turn, targets you hit with attacks, plus their adjacent units, take 1 extra fire damage. |
| 70 | 本回合攻击命中的目标及其相邻单位，失去移动力 1 回合。 | This turn, targets you hit with attacks, plus their adjacent units, lose movement for 1 turn. |
| 71 | 3 格内的敌方单位下回合移速 -1、攻击力 -1、远程距离 -1。 | Enemy units within 3 tiles get -1 move, -1 attack, -1 range next turn. |
| 72 | 3 格内的友方单位在己方下回合之前获得强化：移速 +1、攻击力 +1、远程距离 +1。 | Allied units within 3 tiles gain +1 move, +1 attack, +1 range until your next turn. |
| 73 | 进入隐匿：不会被敌人选为目标，也不挡视线，直到下次攻击；隐匿时的攻击掷两次骰取较好的一组。 | Enter stealth: enemies cannot target you and you don't block line of sight until your next attack. While stealthed, attacks are rolled twice and the better set is used. |
| 74 | %s 优势掷骰 %s（弃 %s） | %s rolls %s with advantage (drops %s) |
| 75 | 隐匿优势：掷两组取较好 | Stealth advantage: roll two sets, keep the better |
| 76 | 消耗 1 点生命，获得 1 个○（不能消耗最后 1 点生命）。 | Lose 1 HP to gain 1 ○ (cannot spend your last HP). |
| 77 | 消耗 X 个○，自身回复 X 点生命。 | Spend X ○ to heal yourself for X HP. |
| 78 | 相邻的所有单位受到 1 点伤害、被击退 1 格并晕眩 1 回合；每影响 1 个敌人，自己获得 1 个○。 | All adjacent units take 1 damage, are pushed back 1 tile, and are stunned for 1 turn; you gain 1 ○ per enemy affected. |
| 79 | 在相邻空位造一个移速、攻击力相同、生命 1 的幻象分身（最多 1 个），与本体共用行动点。 | Create a mirror image with the same move and attack but 1 HP, in an adjacent empty tile (max 1); it shares AP with you. |
| 80 | 变成熊：移速 3、近战攻击 4，并立刻获得 2 个○；每个○可抵消 1 点伤害，○耗尽自动变回人形。 | Transform into a bear: move 3, melee attack 4, and immediately gain 2 ○. Each ○ absorbs 1 damage; when ○ run out you revert to human form. |
| 81 | 消耗 X 个○，在相邻空位召唤 X 只狼灵（场上最多 3 只）。 | Spend X ○ to summon X Wolf Spirits in adjacent empty tiles (max 3 on field). |
| 82 | 视线内 2 格内的一名友方单位（含自己）回复 1 点生命，同时清除流血 / 中毒。 | Heal an allied unit (including yourself) within 2 tiles in line of sight for 1 HP, and remove bleeding / poison. |
| 83 | 相邻的一名友方单位回复 1 点生命，同时清除流血 / 中毒。 | Heal an adjacent allied unit for 1 HP and remove bleeding / poison. |
| 84 | 点一个敌方单位 | Tap an enemy unit |
| 85 | 点一个相邻格决定方向 | Tap an adjacent tile to choose direction |
| 86 | 依次点两个不同的相邻格 | Tap two different adjacent tiles in order |
| 87 | 直接发动 | Activate |
| 88 | 点一个友方单位 | Tap an allied unit |
| 89 | 依次点来源与目标，再选数量 | Tap source then target, then choose amount |
| 90 | 选择数量 | Choose amount |
| 91 | 点一个相邻的敌方单位 | Tap an adjacent enemy unit |
| 92 | 点终点格（须在一条直线上、不超过移速） | Tap destination tile (straight line, within move range) |
| 93 | 直接发动，再去攻击 | Activate, then attack |
| 94 | 点一个相邻的友方单位 | Tap an adjacent allied unit |
| 95 | 机械龙王 | Mechanical Dragon Lord |
| 96 | 风神翼龙 | Wind Pterosaur |
| 97 | 剑甲龙 | Sword-Armor Dragon |
| 98 | 空间传送门 | Space Portal |
| 99 | 热能工厂 | Heat Factory |
| 100 | 自爆迅龙 | Self-Destruct Raptor |
| 101 | 振金霸王龙 | Vibranium T-Rex |
| 102 | 机炮雷龙 | Gatling Thunder Dragon |
| 103 | 无畏蛮龙 | Fearless Brute Dragon |
| 104 | 超时空机龙 | Chrono Dragon |
| 105 | 拾荒小龙 | Scavenger Wyrm |
| 106 | 精灵女王 | Elf Queen |
| 107 | 木精灵游侠 | Wood Elf Ranger |
| 108 | 高等精灵法师 | High Elf Mage |
| 109 | 黄金树人 | Golden Treant |
| 110 | 精灵王子 | Elf Prince |
| 111 | 德鲁伊 | Druid |
| 112 | 暗精灵圣武士 | Dark Elf Paladin |
| 113 | 狼灵召唤兽 | Wolf Spirit |
| 114 | 精灵吟游诗人 | Elf Bard |
| 115 | 死灵法师 | Necromancer |
| 116 | 异族追猎者 | Xenohunter |
| 117 | 结束回合 | End Turn |
| 118 | ⎌ 撤销 | ⎌ Undo |
| 119 | 投降 | Surrender |
| 120 | 继续游戏 | Resume |
| 121 | 重开一局 | Restart |
| 122 | 保存游戏 | Save Game |
| 123 | 主菜单 | Main Menu |
| 124 | 音效 | Sound |
| 125 | 音效音量 | Sound Volume |
| 126 | 音乐音量 | Music Volume |
| 127 | 关闭 | Close |
| 128 | 确认删除 | Confirm Delete |
| 129 | 取消 | Cancel |
| 130 | 联 机 对 战 | Online Battle |
| 131 | 创建房间 | Create Room |
| 132 | 快速匹配 | Quick Match |
| 133 | 加入 | Join |
| 134 | 载入 | Load |
| 135 | 删除 | Delete |
| 136 | 点单位行动 · 空格 结束回合 · Backspace 撤销 · Esc 菜单 · 右键平移 · 滚轮缩放 · Q/E 旋转 | Tap a unit to act · Space End Turn · Backspace Undo · Esc Menu · Right-drag Pan · Scroll Zoom · Q/E Rotate |
| 137 | 绿格移动 · 红格攻击 · 或点下方技能（右键 / ESC 取消） | Green = move · Red = attack · or tap a skill below (right-click / ESC to cancel) |
| 138 | 绿格移动 · 红格攻击（右键 / ESC 取消） | Green = move · Red = attack (right-click / ESC to cancel) |
| 139 | 「协同攻击」要点一个至少 2 只狼打得到的敌人（红格）· 右键 / ESC 取消 | "Coordinated Attack" needs an enemy at least 2 wolves can reach (red tile) · right-click / ESC to cancel |
| 140 | %s 攻击 | %s attacks |
| 141 | 光环抵消%d | aura absorbed %d |
| 142 | 抵消%d | absorbed %d |
| 143 | %s 攻击伤害%d，%s，生命♥-%d | %s dealt %d damage, %s, HP -%d |
| 144 | %s 攻击伤害%d，%s，生命不变 | %s dealt %d damage, %s, HP unchanged |
| 145 | 对局结束，玩家 %d 胜 | Game over, Player %d wins |
| 146 | 对局结束 | Game over |
| 147 | 已执行 | Done |
| 148 | 攻击力 0：无法造成伤害 | Attack 0: cannot deal damage |
| 149 | 掷 %d 颗骰 · 每颗命中 %s | Rolls %d dice · each hits on %s |
| 150 | 期望 %.1f 点 · 至少命中 1 次 %d%% | Expected %.1f hits · at least 1 hit %d%% |
| 151 | 生命 %d：这一击无法击杀 | HP %d: this attack cannot kill |
| 152 | 击杀（生命 %d）约 %d%% | Kill (HP %d) ≈ %d%% |
| 153 | 连续速射：攻击距离 -1、攻击力 +1（共 %d 骰），掷骰前把骰子分配给射程内的不同敌人。 | Rapid Fire: range -1, attack +1 (%d dice total); assign dice to different enemies in range before rolling. |
| 154 | 点一个敌人，所有打得到它且还没攻击的狼灵一起攻击：共用 1 点行动点，每只狼攻击力 +1（狂暴嗜血）。 | Tap an enemy; every Wolf Spirit that can reach it and hasn't attacked strikes together: share 1 AP, each wolf gets +1 attack (Bloodlust). |
| 155 | 不屈龙魂 | Unyielding Dragon Soul |
| 156 | 贯穿光束 | Piercing Beam |
| 157 | 势不可挡 | Unstoppable |
| 158 | 加速领域 | Haste Aura |
| 159 | 蓄能 | Energy Store |
| 160 | 引燃 | Ignite |
| 161 | 火力覆盖 | Suppressive Fire |
| 162 | 女王之怒 | Queen's Wrath |
| 163 | 精准抛射 | Precise Shot |
| 164 | 连续速射 | Rapid Fire |
| 165 | 魔力法球 | Mana Orb |
| 166 | 战意汹涌 | Battle Lust |
| 167 | 自然之力 | Nature's Force |
| 168 | 守护光环 | Guardian Aura |
| 169 | 群狼共舞 | Pack Flow |
| 170 | 狂暴嗜血 | Bloodlust |
| 171 | 当❤️<3 时进入不屈状态（每回合最多受 1 点伤害），立刻获得 2 个○，并吸收己方所有被消灭的生命单位的龙魂，获得其 △特性和★技能。 | When HP < 3, enter an Unyielding state (max 1 damage per turn), immediately gain 2 ○, and absorb the dragon souls of all your fallen living units, gaining their △traits and ★skills. |
| 172 | 每次攻击可以贯穿指定直线方向上射程范围内的所有敌方单位（命中骰仅掷 1 次，对每个被命中的目标分别结算伤害）。 | Each attack pierces all enemy units in range along a chosen straight line (roll the hit die once; resolve damage separately for each target hit). |
| 173 | 如果在本回合内沿直线移动了 X 格，那么以移动方向正前方的敌方单位为攻击目标时，攻击力增加 X。如果攻击命中，可以将目标向远离剑甲龙的任意方向推开一格。 | If you moved X tiles in a straight line this turn, attacking the enemy directly ahead in your move direction gets +X attack. On hit, you may push the target 1 tile away in any direction. |
| 174 | 2 格范围内所有己方的生命单位移速 +1。 | All your living units within 2 tiles get +1 move. |
| 175 | 如果热能工厂在其他玩家的回合里没有受到伤害，就增加 1 个○（每轮 1 次）。 | If the Heat Factory took no damage during other players' turns, gain 1 ○ (once per round). |
| 176 | 当自爆迅龙被消灭时，对所有相邻单位造成 1 点伤害。 | When the Self-Destruct Raptor is destroyed, deal 1 damage to all adjacent units. |
| 177 | 机炮雷龙每回合可以消耗 1 个行动点发动两次攻击，可以为每次攻击单独宣告目标。 | The Gatling Thunder Dragon can spend 1 AP to make two attacks each turn, declaring targets separately. |
| 178 | 每当获得○时可以立刻分配给 3 格范围内的任何己方单位。女王每次受到伤害，获得 1 个○。 | Whenever she gains ○, she may immediately distribute them to any allied unit within 3 tiles. She gains 1 ○ each time she takes damage. |
| 179 | 游侠的攻击目标选取不受视线规则限制。 | The Ranger's target selection ignores line-of-sight rules. |
| 180 | 可选择以速射模式发动攻击，攻击距离 -1、攻击力 +1，可以选择射程内的不同敌方单位作为目标，并在掷骰前宣告分配给每个目标的命中骰数量。 | May attack in Rapid Fire mode: range -1, attack +1; choose different enemy targets in range and declare dice assigned to each before rolling. |
| 181 | 如果本回合里法师没有发动攻击，回合结束时获得 1 个○。在被敌方攻击时，可以消耗 X 个○来抵御 X 点伤害。 | If the Mage didn't attack this turn, gain 1 ○ at turn end. When attacked, you may spend X ○ to block X damage. |
| 182 | 如果攻击对敌方单位造成了 X 点伤害，那么就获得 X 个○。 | If your attack deals X damage to an enemy unit, gain X ○. |
| 183 | 德鲁伊在游戏开始时自带 2 个○。 | The Druid starts the game with 2 ○. |
| 184 | 距离 2 格范围内的所有友方单位获得圣光庇护，任一回合里首次受到的伤害 -1。如果该技能被触发，圣武士在当回合结束时获得 1 个○。 | All allied units within 2 tiles gain holy protection: -1 damage from the first hit each turn. When triggered, the Paladin gains 1 ○ at turn end. |
| 185 | 所有场上的狼灵召唤兽共享行动点，只消耗 1 个行动点可以同时移动或同时攻击。狼灵召唤兽获得的○会汇集到德鲁伊身上。 | All Wolf Spirits on the field share AP, spending 1 AP to move or attack together. ○ they gain is pooled to the Druid. |
| 186 | 当多只狼灵召唤兽攻击同一目标时，每一只狼灵召唤兽的攻击力 +1。 | When multiple Wolf Spirits attack the same target, each gets +1 attack. |
| 187 | 生命 %d · 移动 %d · 攻击 %d | HP %d · Move %d · Attack %d |
| 188 | 每个单位每回合只能发动 1 个★技能 | Each unit can use only 1 ★skill per turn |
| 189 | 消耗 %d○ | Cost %d○ |
| 190 | 不消耗 ○ | No ○ cost |
| 191 | 该单位被晕眩，无法行动 | This unit is stunned and cannot act |
| 192 | 本回合已经发动过 ★技能 | Already used a ★skill this turn |
| 193 | 充能不足：需要 ○%d，现有 ○%d | Not enough charge: need ○%d, have ○%d |
| 194 | 现在不能发动 | Cannot use right now |
| 195 | 移动 | Move |
| 196 | 点击选中你的一个单位，绿色格子就是它能走到的范围（取决于移动力）。 / 点一个绿格即可移动过去，移动会消耗行动点。 | Click to select one of your units — green tiles show how far it can move (based on Move). / Click a green tile to move there; moving costs an Action Point. |
| 197 | 攻击与掷骰 | Attack & Dice |
| 198 | 红格是攻击范围，点一个红色敌人即可攻击。 / · 骰子数量 = 攻击方的攻击力 / · 骰面颜色 = 目标颜色 → 命中，计入伤害 / · 目标生命值降到 0 → 被消灭 | Red tiles are in attack range — click a red enemy to attack. / · Number of dice = the attacker's Attack / · Dice face color = the target's color → hit, counts as damage / · Target's HP drops to 0 → destroyed |
| 199 | 技能 | Skills |
| 200 | 选中单位后，界面正下方会显示技能按钮（★）。 / 技能消耗行动点 + 充能 ○（消灭敌人得 ○）。 / 点技能按钮，再按提示选择目标。 | When you select a unit, its skill buttons (★) appear at the bottom of the screen. / Skills cost an Action Point plus charge ○ (destroying enemies grants ○). / Click a skill, then follow the prompt to choose its target. |
| 201 | 新手训练 | Tutorial |
| 202 | 目标：先消灭敌方主将（黑色单位） | Goal: destroy the enemy leader (the black unit) first |
| 203 | 开始训练 | Start Training |
| 204 | 跳过教程 | Skip Tutorial |
| 205 | 了解 | Got it |
| 206 | 点画面中央的「开始训练」按钮，进入战场。 | Click "Start Training" in the center of the screen to enter the battlefield. |
| 207 | 技能机制将在第二关解锁。 | Skills will be unlocked in stage 2. |
| 208 | 第一关通过！解锁技能机制。 | Stage 1 cleared! Skills unlocked. |
| 209 | 战斗开始（教程 · 种子 %06d）。 | Battle start (tutorial · seed %06d). |
| 210 | 布阵阶段：已用默认布局摆好。点「开始战斗」直接开打，或点「自定义部署」重摆。 | Deployment: default layout is ready. Click "Start Battle" to begin, or "Custom Deploy" to rearrange. |
| 211 | 还有 %d 个单位没摆。 | %d unit(s) still unplaced. |
| 212 | 开局失败：%s | Failed to start: %s |
| 213 | 战斗开始（种子 %06d）。 | Battle start (seed %06d). |
| 214 | 玩家 %d 布阵：已用默认布局摆好，点「开始战斗」或点「自定义部署」重摆。 | Player %d deployment: default layout is ready. Click "Start Battle" or "Custom Deploy" to rearrange. |
| 215 | 那不是你的部署位。 | That is not your deployment tile. |
| 216 | 已取回 %s。 | %s taken back. |
| 217 | 拿起 %s：点空格子放下，或再点它一次取回。 | Picked up %s: click an empty tile to place it, or click it again to put it back. |
| 218 | 先在下方选一个单位。 | Pick a unit below first. |
| 219 | %s → (%d, %d)。 | %s → (%d, %d). |
| 220 | %s 已取回。 | %s taken back. |
| 221 | 玩家 %d ·  | Player %d ·  |
| 222 | 快速模式已开启：本局摆 %d 个单位。 | Quick mode ON: %d units this match. |
| 223 | 快速模式已关闭：本局摆 %d 个单位。 | Quick mode OFF: %d units this match. |
| 224 | 已切换为自定义部署：点下方单位选中，再点亮的格子落位。 | Switched to custom deployment: pick a unit below, then click a lit tile to place it. |
| 225 | 快速模式：只摆 4 个单位（6 选 4） | Quick Mode: deploy 4 units (pick 4 of 6) |
| 226 | 横屏穿越时空裂隙，启动！ | Turn to landscape to open the rift! |
| 227 | 点屏幕任意位置进入横屏全屏 | Tap anywhere to enter landscape fullscreen |
| 228 | 请在浏览器中打开 | Please open in a browser |
| 229 | 微信内置浏览器无法横屏游玩 / 点右上角「···」→ 选择「在浏览器打开」 | WeChat's built-in browser cannot run in landscape. / Tap "···" (top right) → "Open in Browser". |
| 230 | 行动点 | AP |
| 231 | 战斗日志 | Battle Log |
| 232 | 菜 单 | Menu |
| 233 | 设 置 | Settings |
| 234 | 全屏显示 | Fullscreen |
| 235 | 主 将 | LEADER |
| 236 | 载 入 游 戏 | Load Game |
| 237 | 删 除 存 档 | Delete Save |
| 238 | 确定要删除这个存档吗？ | Delete this save? |
| 239 | 已保存游戏（回合 %d）。 | Game saved (turn %d). |
| 240 | 已保存 | Saved |
| 241 | 保存失败：无法写入 %s。 | Save failed: cannot write %s. |
| 242 | 人机 | Single Player |
| 243 | 热座 | Hot-Seat |
| 244 | 对战 | Online |
| 245 | 自动存档 ·  | Auto Save ·  |
| 246 | %s%s vs %s · %s · 第 %d 回合 / %s | %s%s vs %s · %s · Turn %d / %s |
| 247 | 还没有存档。战斗中点「保存游戏」可以存下当前对局。 | No saves yet. Use "Save Game" during battle to store the current match. |
| 248 | 确定要删除这个存档吗？删除后无法恢复。 | Delete this save? This cannot be undone. |
| 249 | 没有存档。 | No save found. |
| 250 | 存档损坏。 | Save file is corrupted. |
| 251 | 存档无法恢复。 | Save file cannot be restored. |
| 252 | 已载入存档（种子 %06d）。 | Save loaded (seed %06d). |
| 253 | 输入昵称（限英文字母） | Enter nickname (letters only) |
| 254 | 输入昵称（会作为房间名） | Enter nickname (used as room name) |
| 255 | 或输入房间码加入 | Or join with a room code |
| 256 | 6 位数字房间码 | 6-digit room code |
| 257 | 公开房间 | Public Rooms |
| 258 | 刷新 | Refresh |
| 259 | 返回标题 | Back to Title |
| 260 | 玩家 | Player |
| 261 | 请先输入昵称（会作为房间名）。 | Enter a nickname first (it becomes the room name). |
| 262 | 正在连接服务器… | Connecting to server… |
| 263 | 请输入 6 位数字房间码。 | Enter the 6-digit room code. |
| 264 | 正在刷新房间列表… | Refreshing room list… |
| 265 | 暂无公开房间，点「创建房间」开一局。 | No public rooms. Click "Create Room" to start one. |
| 266 | 暂无公开房间。 | No public rooms. |
| 267 | 共 %d 个公开房间，点「加入」进入。 | %d public room(s). Click "Join" to enter. |
| 268 | 刚刚 | just now |
| 269 | %d 分钟 | %d min |
| 270 | %d 秒 | %d s |
| 271 | %s · 房间 %s | %s · Room %s |
| 272 | 请先输入昵称。 | Enter a nickname first. |
| 273 | 正在匹配… | Matching… |
| 274 | 已取消匹配。 | Matchmaking cancelled. |
| 275 | 取消匹配 | Cancel Match |
| 276 | 已进入匹配队列，正在寻找对手… | In queue, looking for an opponent… |
| 277 | 局面已与服务器同步。 | Board synced with the server. |
| 278 | 已重连，对局恢复。 | Reconnected, match resumed. |
| 279 | 重连开局失败：%s | Reconnect failed to start: %s |
| 280 | 联机布阵：已用默认布局摆好。点「开始战斗」提交，等对方准备好后开局。 | Online deployment: default layout is ready. Click "Start Battle" to submit, then wait for your opponent. |
| 281 | 房间 %s（%s）·  | Room %s (%s) ·  |
| 282 | 房间 %s ·  | Room %s ·  |
| 283 | 对局中 | Match in progress |
| 284 | 等待匹配中… | Waiting for an opponent… |
| 285 | 等待对方准备… | Waiting for opponent to get ready… |
| 286 | 对方已准备好，请你部署并点「准备好了」 | Opponent is ready — deploy and click "Ready" |
| 287 | 请部署，点「准备好了」提交 | Deploy, then click "Ready" to submit |
| 288 | 双方已准备 | Both players ready |
| 289 | 对方已离开，对局暂停。 | Opponent left — match paused. |
| 290 | 连接失败：%s | Connection failed: %s |
| 291 | 连接已断开。 | Connection closed. |
| 292 | 连接断开 | Disconnected |
| 293 | 连接断开，正在重连… | Disconnected, reconnecting… |
| 294 | %s。重连失败，请返回标题后重新加入。 | %s. Reconnect failed — go back to title and join again. |
| 295 | %s，%d 秒后重试（第 %d/%d 次）… | %s, retrying in %d s (attempt %d/%d)… |
| 296 | 重连失败：%s | Reconnect failed: %s |
| 297 | 攻击↓ | ATK ↓ |
| 298 | 攻击力 -1 | Attack -1 |
| 299 | 攻击↑ | ATK ↑ |
| 300 | 攻击力 +1 | Attack +1 |
| 301 | 变成熊：移速 3、攻击 4，○ 可挡伤 | Bear form: Move 3, Attack 4; ○ absorbs damage |
| 302 | 流血 | Bleed |
| 303 | 每回合准备阶段 ♥-1；生命回复可消除 | HP -1 at the start of each turn; removed by healing |
| 304 | 本回合攻击命中 → 目标及相邻敌方禁足 1 回合 | Attacks this turn root the target and adjacent enemies for 1 turn |
| 305 | 护盾 | Guard |
| 306 | 每次受伤 -1 | -1 damage each time hit |
| 307 | 加速 | Haste |
| 308 | 移速 +1（空间传送门 2 格内） | Move +1 (within 2 tiles of a Space Portal) |
| 309 | 借用精灵王子数据的幻象（♥1） | An illusion using the Elf Prince's stats (1 HP) |
| 310 | 本回合攻击命中 → 目标及相邻敌方额外 +1 火伤 | Attacks this turn deal +1 fire damage to the target and adjacent enemies |
| 311 | 不可被选为目标、不阻挡视线；攻击后解除 | Cannot be targeted and does not block line of sight; ends after attacking |
| 312 | 移速↓ | Move ↓ |
| 313 | 移速 -1 | Move -1 |
| 314 | 移速↑ | Move ↑ |
| 315 | 移速 +1 | Move +1 |
| 316 | 中毒 | Poison |
| 317 | 移速 -1；每次受伤伤害 +1；生命回复可消除 | Move -1; takes +1 damage from each hit; removed by healing |
| 318 | 射程↓ | Range ↓ |
| 319 | 远程攻击距离 -1 | Ranged attack range -1 |
| 320 | 射程↑ | Range ↑ |
| 321 | 远程攻击距离 +1 | Ranged attack range +1 |
| 322 | 禁足 | Rooted |
| 323 | 无法移动 | Cannot move |
| 324 | 晕眩 | Stunned |
| 325 | 无法行动 | Cannot act |
| 326 | 不屈 | Unyielding |
| 327 | 每回合最多受 1 点伤害 | Takes at most 1 damage per turn |
| 328 | 持续：直到被消除 | Lasts: until removed |
| 329 | 剩余 %d 回合 | %d turn(s) left |
| 330 | 「%s」：点一个敌方单位 | "%s": pick an enemy unit |
| 331 | 「%s」：点一个己方单位 | "%s": pick an allied unit |
| 332 | 「%s」：点一个落点格 | "%s": pick a destination tile |
| 333 | 「%s」：点一个相邻格决定方向 | "%s": pick an adjacent tile for direction |
| 334 | 「%s」：依次点两个相邻格 | "%s": pick two adjacent tiles in order |
| 335 | 「%s」：先后点两个己方单位 | "%s": pick two allied units, source first |
| 336 | 「%s」：选数量 | "%s": choose an amount |
| 337 | 「%s」：选数量后点落点格 | "%s": choose an amount, then pick destination tiles |
| 338 | 「%s」：点敌方单位分配骰数（剩余 %d 骰） | "%s": pick enemies to assign dice (%d dice left) |
| 339 | 「%s」：点 %d 个相邻空位落点（右键/ESC 取消） | "%s": pick %d adjacent empty tiles (right-click / ESC to cancel) |
| 340 | 不追加 | No bonus |
| 341 | 「魔力激荡」：命中！消耗几个○追加伤害（+1 行动点）？ | "Magic Surge": Hit! Spend how many ○ for extra damage (+1 AP)? |
| 342 | 「%s」需要一个相邻格作为方向（再点一次可取消） | "%s" needs an adjacent tile as its direction (click again to cancel) |
| 343 | 「%s」需要相邻格作为方向（再点一次可取消） | "%s" needs an adjacent tile as its direction (click again to cancel) |
| 344 | 已选第一个方向，再点另一个相邻格（不能同向） | First direction set — click another adjacent tile (must differ) |
| 345 | 两个方向必须不同，请点另一个相邻格 | The two directions must differ — click another adjacent tile |
| 346 | 再点第二个己方单位（充能转移的接收方） | Now click the second allied unit (the charge receiver) |
| 347 | 落点必须是相邻空位（右键/ESC 取消） | Destination must be an adjacent empty tile (right-click / ESC to cancel) |
| 348 | 这个落点已选过，换一个 | That tile is already chosen — pick another |
| 349 | 已选 %d/%d 个落点 | %d/%d destinations chosen |
| 350 | 协同攻击 | Pack Attack |
| 351 | 「速射」要点敌方单位 · 右键 / ESC 取消 | "Rapid Fire": pick an enemy unit · right-click / ESC to cancel |
| 352 | 这个目标已分配过，点另一个敌人 | That target already has dice — pick another enemy |
| 353 | 骰×%d | Dice×%d |
| 354 | 「速射」：给这个目标几颗骰？（剩余 %d） | "Rapid Fire": how many dice for this target? (%d left) |
| 355 | 「速射」：剩余 %d 骰，点下一个敌方单位（右键 / ESC 取消） | "Rapid Fire": %d dice left — pick the next enemy (right-click / ESC to cancel) |
| 356 | 不抵消 | No block |
| 357 | 「魔力法球」：受到 %d 点伤害，消耗几个○抵消？ | "Mana Orb": taking %d damage — spend how many ○ to block? |
| 358 | 分配○ | Give ○ |
| 359 | 「女王之怒」：点一个 3 格内己方单位分配○（右键/ESC 取消） | "Queen's Wrath": pick an allied unit within 3 tiles to give ○ (right-click / ESC to cancel) |
| 360 | 选分配几个○给目标 | How many ○ for the target? |
| 361 | ↶ 已撤销上一步。 | ↶ Undone. |
| 362 | 操作：%s | How: %s |
| 363 | 对局已结束，点「重开一局」。 | Match over — click "New Game". |
| 364 | 未命中 | Miss |
| 365 | AI 动作被拒：%s | AI action rejected: %s |
| 366 | AI 动作被拒：%s → %s | AI action rejected: %s → %s |
| 367 | 动作序号错位 | Action sequence out of order |
| 368 | 现在不是行动阶段 | Not the action phase |
| 369 | 还没轮到你 | It is not your turn yet |
| 370 | 行动点已用完 | No Action Points left |
| 371 | 这个单位本回合已经移动过 | This unit already moved this turn |
| 372 | 这个单位本回合已经攻击过 | This unit already attacked this turn |
| 373 | 这个单位本回合已经用过技能 | This unit already used a skill this turn |
| 374 | 那个格子走不到 | That tile is unreachable |
| 375 | 目标不合法 | Invalid target |
| 376 | 这个单位没有该技能 | This unit has no such skill |
| 377 | 充能不足或状态不允许 | Not enough charge or state blocks it |
| 378 | 技能未生效（目标或条件不满足） | Skill had no effect (target or condition unmet) |
| 379 | 参数不合法 | Invalid arguments |
| 380 | 该单位被晕眩 | This unit is stunned |
| 381 | 对局统计 | Match Stats |
| 382 | 再来一局 | Play Again |
| 383 | 查看棋盘 | View Board |
| 384 | 平局 | Draw |
| 385 | 双方主将同时倒下 | Both leaders fell at once |
| 386 | 你已投降 | You Surrendered |
| 387 | 对方已投降 | Opponent Surrendered |
| 388 | 胜利 | Victory |
| 389 | 失败 | Defeat |
| 390 | %s获胜 · 敌方主将已阵亡 | %s wins · enemy leader destroyed |
| 391 | %s获胜 · 己方主将已阵亡 | %s wins · your leader was destroyed |
| 392 | 玩家 %d 获胜 | Player %d wins |
| 393 | 共 %d 回合 · 种子 %06d / 己方  造成伤害 %d · 击杀 %d · 发动攻击 %d 次 · 存活 %d / 敌方  造成伤害 %d · 击杀 %d · 发动攻击 %d 次 · 存活 %d | %d turns · Seed %06d / You   Damage %d · Kills %d · Attacks %d · Alive %d / Enemy  Damage %d · Kills %d · Attacks %d · Alive %d |
| 394 | 攻击 %s / %s | Attack %s / %s |
| 395 | 单位 | Unit |
| 396 | 对手 | Opponent |
| 397 | 玩家%d | Player %d |
| 398 | 【%s】的回合 · 第 %d 回合 | %s's Turn · Turn %d |
| 399 | Web 版请直接关闭浏览器标签页 | On the web version, just close the browser tab |
| 400 | 玩家 %d · 回合 %d · 行动点 %d/%d | Player %d · Turn %d · AP %d/%d |
| 401 | 速射 | Rapid Fire |
| 402 | 点敌方单位逐个分配骰数 | Pick enemies one by one to assign dice |
| 403 | 不占★技能名额；魔力激荡不参与 | Doesn't use the ★skill slot; Magic Surge doesn't apply |
| 404 | 本回合不能再攻击 | Cannot attack again this turn |
| 405 | 速射射程内没有敌人 | No enemies in Rapid Fire range |
| 406 | 不占★技能名额；本回合已付过「攻击」共享点时不再扣行动点 | Doesn't use the ★skill slot; no extra AP if you already paid the shared Attack AP this turn |
| 407 | 这只狼本回合不能再攻击 | This wolf cannot attack again this turn |
| 408 | 需要至少 2 只狼同时打得到同一个敌人 | Needs at least 2 wolves able to reach the same enemy |
| 409 | %s 掷 %s | %s rolls %s |
| 410 | 【回合结束】 | [Turn End] |
| 411 | 菜单 | Menu |
| 412 | 教程开局失败：%s | Tutorial failed to start: %s |
