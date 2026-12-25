# 机械魔法战棋 · 中英对照审阅文档

> 左列中文 = 源文（游戏内实际显示）；右列英文 = 我的翻译草稿。
> 请审阅英文：直接改右列，或按「编号」告诉我哪条要改成什么。
> 符号约定：`○`=充能点、`★`=主动技能、`△`=被动特性、`%d/%s/%f`=格式占位符（保留原样）。


## 标题 / 主菜单

| # | 中文（源文） | English（草稿） |
|---|------|------|
| 1 | 新手教程 | Tutorial |
| 2 | 开始游戏 | Start Game |
| 3 | 载入游戏 | Load Game |
| 4 | 设置 | Settings |
| 5 | 退出游戏 | Quit Game |
| 6 | 人机模式 | Versus AI |
| 7 | 热座模式 | Hot-Seat |
| 8 | 联机模式 | Online |
| 9 | ‹ 返回 | ‹ Back |
| 10 | 玩法说明 | How to Play |
| 11 | 返回 | Back |
| 12 | 机械龙族 | Machine Dragons |
| 13 | 魔法精灵族 | Magic Elves |
| 14 | 选择你的阵营 | Choose Your Faction |
| 15 | 玩家 %d · 选择阵营 | Player %d · Choose Faction |
| 16 | 点击水晶开始游戏 | Click the Crystal to Start |
| 17 | 全屏切换 | Fullscreen |
| 18 | 时空裂隙开启，能源枯竭的机械龙族闯入精灵世界， / 争夺那能提供无限能源的魔法晶石。 | A rift in spacetime opens. The energy-starved Machine Dragons / invade the elven world, fighting for the magic crystal of infinite energy. |

## 布阵界面

| # | 中文（源文） | English（草稿） |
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

| # | 中文（源文） | English（草稿） |
|---|------|------|
| 27 | 红 | Red |
| 28 | 黄 | Yellow |
| 29 | 蓝 | Blue |
| 30 | 绿 | Green |
| 31 | 黑 | Black |
| 32 | 白 | White |

## 技能名

| # | 中文（源文） | English（草稿） |
|---|------|------|
| 33 | 空间跃迁 | Spatial Warp |
| 34 | 能量链接 | Energy Link |
| 35 | 自爆 | Self-Destruct |
| 36 | 叶木降林 | Sap Offering |
| 37 | 震地波 | Seismic Wave |
| 38 | 修修补补 | Patch Up |
| 39 | 圣光疗愈 | Holy Light |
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

| # | 中文（源文） | English（草稿） |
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

| # | 中文（源文） | English（草稿） |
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

| # | 中文（源文） | English（草稿） |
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

| # | 中文（源文） | English（草稿） |
|---|------|------|
| 112 | 结束回合 | End Turn |
| 113 | ⎌ 撤销 | ⎌ Undo |
| 114 | 投降 | Surrender |
| 115 | 继续游戏 | Resume |
| 116 | 重开一局 | Restart |
| 117 | 保存游戏 | Save Game |
| 118 | 主菜单 | Main Menu |
| 119 | 音效 | SFX |
| 120 | 音效音量 | SFX Volume |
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

| # | 中文（源文） | English（草稿） |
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

| # | 中文（源文） | English（草稿） |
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

| # | 中文（源文） | English（草稿） |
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
