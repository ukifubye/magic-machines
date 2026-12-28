extends RefCounted
class_name I18n
## 中英双语 i18n：中文是源文（zh 模式原样返回，零风险），EN 是查表。
## 渲染点一律 `I18n.t(中文源文)`；数据文本（技能名/描述、单位名）也走这张表。
## bad_keys() 扫「值为空 / 值里仍含汉字」的键，测试断言为空，防漏翻。
## 用 class_name（static 类）而非 autoload：--script 测试模式编译期也能解析全局标识符。

static var lang: String = "zh"

static var _listeners: Array = []

const EN := {
	# ────────────────────────── 标题 / 主菜单 ──────────────────────────
	"新手教程": "Tutorial",
	"开始游戏": "Start Game",
	"载入游戏": "Load Game",
	"设置": "Settings",
	"退出游戏": "Quit Game",
	"人机模式": "Single Player",
	"热座模式": "Hot-Seat",
	"联机模式": "Multi-Players",
	"‹ 返回": "‹ Back",
	"玩法说明": "How to Play",
	"返回": "Back",
	"机械龙族": "Mechanical Dragons",
	"魔法精灵族": "Magic Elves",
	"矮人族": "Dwarves",
	"虫族": "Zerg",
	"兽人族": "Orcs",
	"选择你的阵营": "Choose Your Faction",
	"玩家 %d · 选择阵营": "Player %d · Choose Faction",
	"点击水晶开始游戏": "Click the Crystal to Start",
	"全屏切换": "Fullscreen",
	"时空裂隙开启，能源枯竭的机械龙族闯入精灵世界，\n争夺那能提供无限能源的魔法晶石。":
		"A rift in spacetime opens. The energy-starved Machine Dragons\ninvade the elven world, fighting for the magic crystal of infinite energy.",

	# ────────────────────────── 布阵界面 ──────────────────────────
	"精灵族": "Elves",
	"准备好了": "Ready",
	"开始战斗": "Start Battle",
	"自定义部署": "Custom Deploy",
	"布阵 · %s%s · 已放置 %d/%d": "Deployment · %s%s · Placed %d/%d",
	"「%s」待落位：点一个亮的格子。": "\"%s\" is ready to place: tap a lit tile.",
	"点下方单位 → 点亮的格子落位。": "Tap a unit below → tap a lit tile to place it.",
	"已用默认布局摆好：点「开始战斗」，或点「自定义部署」重摆。": "Default layout ready: tap \"Start Battle\", or \"Custom Deploy\" to rearrange.",

# ────────────────────────── 骰子颜色 ──────────────────────────
	"红": "Red",
	"黄": "Yellow",
	"蓝": "Blue",
	"绿": "Green",
	"黑": "Black",
	"白": "White",

# ────────────────────────── 技能名 ──────────────────────────
	"空间跃迁": "Spatial Warp",
	"能量链接": "Energy Link",
	"自爆": "Self-Destruct",
	"叶木降林": "Sap Offering",
	"震地波": "Seismic Wave",
	"修修补补": "Patch Up",
	"圣光疗愈": "Divine Healing",
	"撕咬": "Bite",
	"践踏": "Trample",
	"燃烧弹": "Incendiary Rounds",
	"冰冻弹": "Frost Rounds",
	"巨龙咆哮": "Dragon's Roar",
	"双管齐下": "Double Barrage",
	"生产": "Produce",
	"野兽召唤": "Summon Beasts",
	"野蛮生长": "Wild Growth",
	"玄武力场": "Aegis Field",
	"守御之歌": "Song of Warding",
	"鼓舞之歌": "Song of Inspiration",
	"隐匿": "Stealth",
	"荒野形态": "Wild Shape",
	"幻象分身": "Mirror Image",
	"引导激光": "Guiding Laser",

	# ────────────────────────── 技能描述 ──────────────────────────
	"锁定视线内 3 格内的一个敌人，本回合所有打得到它且还没攻击过的己方单位，共用这 1 点行动点同时开火，各自独立掷骰。":
		"Lock onto an enemy within 3 tiles in line of sight. This turn, every allied unit that can reach it and hasn't attacked yet spends this 1 AP to fire together, each rolling separately.",
	"朝一个方向喷出锥形咆哮，范围内的敌方单位震慑 1 回合（无法行动）。":
		"Breathe a cone of roaring force in one direction. Enemy units in the area are staggered for 1 turn (cannot act).",
	"同时朝两个不同的直线方向发动贯穿攻击，每个方向各掷一次骰。":
		"Launch piercing attacks along two different straight lines at once, rolling once per direction.",
	"张开力场：相邻的友方单位在下回合开始前，每次受到的伤害 -1。":
		"Raise a field: until the start of your next turn, adjacent allied units take 1 less damage each time.",
	"和场上任意一个友方单位互换位置，对方获得 1 个○。":
		"Swap places with any allied unit on the field; that unit gains 1 ○.",
	"3 格内，把一个友方单位身上任意数量的○转移给另一个友方单位。":
		"Within 3 tiles, move any number of ○ from one allied unit to another.",
	"消耗 X 个○，在相邻空位生产 X 只自爆迅龙（场上最多 3 只）。":
		"Spend X ○ to produce X Self-Destruct Raptors in adjacent empty tiles (max 3 on field).",
	"主动引爆，消灭自身；引燃会对相邻的所有单位各造成 1 点伤害。":
		"Detonate yourself, destroying this unit; the blast deals 1 damage to every adjacent unit.",
	"对相邻的敌人发动一次攻击；若命中，目标进入流血状态。":
		"Attack an adjacent enemy; if it hits, the target starts bleeding.",
	"沿直线冲锋并穿过其他单位，被穿过的每个单位受到 1 点伤害。":
		"Charge in a straight line through other units, dealing 1 damage to each unit passed through.",
	"本回合攻击命中的目标及其相邻单位，额外受到 1 点火焰伤害。":
		"This turn, targets you hit with attacks, plus their adjacent units, take 1 extra fire damage.",
	"本回合攻击命中的目标及其相邻单位，失去移动力 1 回合。":
		"This turn, targets you hit with attacks, plus their adjacent units, lose movement for 1 turn.",
	"3 格内的敌方单位下回合移速 -1、攻击力 -1、远程距离 -1。":
		"Enemy units within 3 tiles get -1 move, -1 attack, -1 range next turn.",
	"3 格内的友方单位在己方下回合之前获得强化：移速 +1、攻击力 +1、远程距离 +1。":
		"Allied units within 3 tiles gain +1 move, +1 attack, +1 range until your next turn.",
	"进入隐匿：不会被敌人选为目标，也不挡视线，直到下次攻击；隐匿时的攻击掷两次骰取较好的一组。":
		"Enter stealth: enemies cannot target you and you don't block line of sight until your next attack. While stealthed, attacks are rolled twice and the better set is used.",
	"%s 优势掷骰 %s（弃 %s）": "%s rolls %s with advantage (drops %s)",
	"隐匿优势：掷两组取较好": "Stealth advantage: roll two sets, keep the better",
	"消耗 1 点生命，获得 1 个○（不能消耗最后 1 点生命）。":
		"Lose 1 HP to gain 1 ○ (cannot spend your last HP).",
	"消耗 X 个○，自身回复 X 点生命。":
		"Spend X ○ to heal yourself for X HP.",
	"相邻的所有单位受到 1 点伤害、被击退 1 格并晕眩 1 回合；每影响 1 个敌人，自己获得 1 个○。":
		"All adjacent units take 1 damage, are pushed back 1 tile, and are stunned for 1 turn; you gain 1 ○ per enemy affected.",
	"在相邻空位造一个移速、攻击力相同、生命 1 的幻象分身（最多 1 个），与本体共用行动点。":
		"Create a mirror image with the same move and attack but 1 HP, in an adjacent empty tile (max 1); it shares AP with you.",
	"变成熊：移速 3、近战攻击 4，并立刻获得 2 个○；每个○可抵消 1 点伤害，○耗尽自动变回人形。":
		"Transform into a bear: move 3, melee attack 4, and immediately gain 2 ○. Each ○ absorbs 1 damage; when ○ run out you revert to human form.",
	"消耗 X 个○，在相邻空位召唤 X 只狼灵（场上最多 3 只）。":
		"Spend X ○ to summon X Wolf Spirits in adjacent empty tiles (max 3 on field).",
	"视线内 2 格内的一名友方单位（含自己）回复 1 点生命，同时清除流血 / 中毒。":
		"Heal an allied unit (including yourself) within 2 tiles in line of sight for 1 HP, and remove bleeding / poison.",
	"相邻的一名友方单位回复 1 点生命，同时清除流血 / 中毒。":
		"Heal an adjacent allied unit for 1 HP and remove bleeding / poison.",

	# ────────────────────────── 操作提示 ──────────────────────────
	"点一个敌方单位": "Tap an enemy unit",
	"点一个相邻格决定方向": "Tap an adjacent tile to choose direction",
	"点选两条黄色射线确认两个方向（每条 3 格）": "Pick two yellow rays to choose two directions (3 tiles each)",
	"直接发动": "Activate",
	"点一个友方单位": "Tap an allied unit",
	"依次点来源与目标，再选数量": "Tap source then target, then choose amount",
	"选择数量": "Choose amount",
	"点一个相邻的敌方单位": "Tap an adjacent enemy unit",
	"点终点格（须在一条直线上、不超过移速）": "Tap destination tile (straight line, within move range)",
	"直接发动，再去攻击": "Activate, then attack",
	"点一个相邻的友方单位": "Tap an adjacent allied unit",

	# ────────────────────────── 单位名 ──────────────────────────
	"机械龙王": "Mechanical Dragon Lord",
	"风神翼龙": "Wind Pterosaur",
	"剑甲龙": "Sword-Armor Dragon",
	"空间传送门": "Space Portal",
	"热能工厂": "Heat Factory",
	"自爆迅龙": "Self-Destruct Raptor",
	"振金霸王龙": "Vibranium T-Rex",
	"机炮雷龙": "Gatling Thunder Dragon",
	"无畏蛮龙": "Fearless Brute Dragon",
	"超时空机龙": "Chrono Dragon",
	"拾荒小龙": "Scavenger Wyrm",
	"精灵女王": "Elf Queen",
	"木精灵游侠": "Wood Elf Ranger",
	"高等精灵法师": "High Elf Mage",
	"黄金树人": "Golden Treant",
	"精灵王子": "Elf Prince",
	"德鲁伊": "Druid",
	"暗精灵圣武士": "Dark Elf Paladin",
	"狼灵召唤兽": "Wolf Spirit",
	"精灵吟游诗人": "Elf Bard",
	"死灵法师": "Necromancer",
	"异族追猎者": "Xenohunter",

	# ────────────────────────── 战斗界面 / 设置 / 联机 ──────────────────────────
	"结束回合": "End Turn",
	"⎌ 撤销": "⎌ Undo",
	"投降": "Surrender",
	"继续游戏": "Resume",
	"重开一局": "Restart",
	"保存游戏": "Save Game",
	"主菜单": "Main Menu",
	"音效": "Sound",
	"音效音量": "Sound Volume",
	"音乐音量": "Music Volume",
	"关闭": "Close",
	"确认删除": "Confirm Delete",
	"取消": "Cancel",
	"联 机 对 战": "Online Battle",
	"创建房间": "Create Room",
	"快速匹配": "Quick Match",
	"加入": "Join",
	"载入": "Load",
	"删除": "Delete",
	"点单位行动 · 空格 结束回合 · Backspace 撤销 · Esc 菜单 · 右键平移 · 滚轮缩放 · Q/E 旋转": "Tap a unit to act · Space End Turn · Backspace Undo · Esc Menu · Right-drag Pan · Scroll Zoom · Q/E Rotate",
	"绿格移动 · 红格攻击 · 或点下方技能（右键 / ESC 取消）": "Green = move · Red = attack · or tap a skill below (right-click / ESC to cancel)",
	"绿格移动 · 红格攻击（右键 / ESC 取消）": "Green = move · Red = attack (right-click / ESC to cancel)",
	"「协同攻击」要点一个至少 2 只狼打得到的敌人（红格）· 右键 / ESC 取消": "\"Coordinated Attack\" needs an enemy at least 2 wolves can reach (red tile) · right-click / ESC to cancel",

# ────────────────────────── 旁白 / 战斗日志 ──────────────────────────
	"%s 攻击": "%s attacks",
	"光环抵消%d": "aura absorbed %d",
	"抵消%d": "absorbed %d",
	"%s 攻击伤害%d，%s，生命♥-%d": "%s dealt %d damage, %s, HP -%d",
	"%s 攻击伤害%d，%s，生命不变": "%s dealt %d damage, %s, HP unchanged",
	"对局结束，玩家 %d 胜": "Game over, Player %d wins",
	"对局结束": "Game over",
	"已执行": "Done",
	"攻击力 0：无法造成伤害": "Attack 0: cannot deal damage",
	"掷 %d 颗骰 · 每颗命中 %s": "Rolls %d dice · each hits on %s",
	"期望 %.1f 点 · 至少命中 1 次 %d%%": "Expected %.1f hits · at least 1 hit %d%%",
	"生命 %d：这一击无法击杀": "HP %d: this attack cannot kill",
	"击杀（生命 %d）约 %d%%": "Kill (HP %d) ≈ %d%%",
	"连续速射：攻击距离 -1、攻击力 +1（共 %d 骰），掷骰前把骰子分配给射程内的不同敌人。": "Rapid Fire: range -1, attack +1 (%d dice total); assign dice to different enemies in range before rolling.",
	"点一个敌人，所有打得到它且还没攻击的狼灵一起攻击：共用 1 点行动点，每只狼攻击力 +1（狂暴嗜血）。": "Tap an enemy; every Wolf Spirit that can reach it and hasn't attacked strikes together: share 1 AP, each wolf gets +1 attack (Bloodlust).",

# ────────────────────────── 特性（△）──────────────────────────
	"不屈龙魂": "Unyielding Dragon Soul",
	"贯穿光束": "Piercing Beam",
	"势不可挡": "Unstoppable",
	"加速领域": "Haste Aura",
	"蓄能": "Energy Store",
	"引燃": "Ignite",
	"火力覆盖": "Suppressive Fire",
	"女王之怒": "Queen's Wrath",
	"精准抛射": "Precise Shot",
	"连续速射": "Rapid Fire",
	"魔力法球": "Mana Orb",
	"战意汹涌": "Battle Lust",
	"自然之力": "Nature's Force",
	"守护光环": "Guardian Aura",
	"群狼共舞": "Pack Flow",
	"狂暴嗜血": "Bloodlust",
	"联合作战": "Joint Operation",
	"魔力激荡": "Magic Surge",
	"当❤️<3 时进入不屈状态（每回合最多受 1 点伤害），立刻获得 2 个○，并吸收己方所有被消灭的生命单位的龙魂，获得其 △特性和★技能。": "When HP < 3, enter an Unyielding state (max 1 damage per turn), immediately gain 2 ○, and absorb the dragon souls of all your fallen living units, gaining their △traits and ★skills.",
	"每次攻击可以贯穿指定直线方向上射程范围内的所有敌方单位（命中骰仅掷 1 次，对每个被命中的目标分别结算伤害）。": "Each attack pierces all enemy units in range along a chosen straight line (roll the hit die once; resolve damage separately for each target hit).",
	"如果在本回合内沿直线移动了 X 格，那么以移动方向正前方的敌方单位为攻击目标时，攻击力增加 X。如果攻击命中，可以将目标向远离剑甲龙的任意方向推开一格。": "If you moved X tiles in a straight line this turn, attacking the enemy directly ahead in your move direction gets +X attack. On hit, you may push the target 1 tile away in any direction.",
	"2 格范围内所有己方的生命单位移速 +1。": "All your living units within 2 tiles get +1 move.",
	"如果热能工厂在其他玩家的回合里没有受到伤害，就增加 1 个○（每轮 1 次）。": "If the Heat Factory took no damage during other players' turns, gain 1 ○ (once per round).",
	"当自爆迅龙被消灭时，对所有相邻单位造成 1 点伤害。": "When the Self-Destruct Raptor is destroyed, deal 1 damage to all adjacent units.",
	"机炮雷龙每回合可以消耗 1 个行动点发动两次攻击，可以为每次攻击单独宣告目标。": "The Gatling Thunder Dragon can spend 1 AP to make two attacks each turn, declaring targets separately.",
	"每当获得○时可以立刻分配给 3 格范围内的任何己方单位。女王每次受到伤害，获得 1 个○。": "Whenever she gains ○, she may immediately distribute them to any allied unit within 3 tiles. She gains 1 ○ each time she takes damage.",
	"游侠的攻击目标选取不受视线规则限制。": "The Ranger's target selection ignores line-of-sight rules.",
	"可选择以速射模式发动攻击，攻击距离 -1、攻击力 +1，可以选择射程内的不同敌方单位作为目标，并在掷骰前宣告分配给每个目标的命中骰数量。": "May attack in Rapid Fire mode: range -1, attack +1; choose different enemy targets in range and declare dice assigned to each before rolling.",
	"如果本回合里法师没有发动攻击，回合结束时获得 1 个○。在被敌方攻击时，可以消耗 X 个○来抵御 X 点伤害。": "If the Mage didn't attack this turn, gain 1 ○ at turn end. When attacked, you may spend X ○ to block X damage.",
	"如果攻击对敌方单位造成了 X 点伤害，那么就获得 X 个○。": "If your attack deals X damage to an enemy unit, gain X ○.",
	"德鲁伊在游戏开始时自带 2 个○。": "The Druid starts the game with 2 ○.",
	"距离 2 格范围内的所有友方单位获得圣光庇护，任一回合里首次受到的伤害 -1。如果该技能被触发，圣武士在当回合结束时获得 1 个○。": "All allied units within 2 tiles gain holy protection: -1 damage from the first hit each turn. When triggered, the Paladin gains 1 ○ at turn end.",
	"所有场上的狼灵召唤兽共享行动点，只消耗 1 个行动点可以同时移动或同时攻击。狼灵召唤兽获得的○会汇集到德鲁伊身上。": "All Wolf Spirits on the field share AP, spending 1 AP to move or attack together. ○ they gain is pooled to the Druid.",
	"当多只狼灵召唤兽攻击同一目标时，每一只狼灵召唤兽的攻击力 +1。": "When multiple Wolf Spirits attack the same target, each gets +1 attack.",
	"生命 %d · 移动 %d · 攻击 %d": "HP %d · Move %d · Attack %d",

# ────────────────────────── 技能面板脚注 / 费用 / 锁定原因 ──────────────────────────
	"每个单位每回合只能发动 1 个★技能": "Each unit can use only 1 ★skill per turn",
	"消耗 %d○": "Cost %d○",
	"不消耗 ○": "No ○ cost",
	"该单位被晕眩，无法行动": "This unit is stunned and cannot act",
	"本回合已经发动过 ★技能": "Already used a ★skill this turn",
	"充能不足：需要 ○%d，现有 ○%d": "Not enough charge: need ○%d, have ○%d",
	"现在不能发动": "Cannot use right now",


# ────────────────────────── 第二批：战斗 HUD / 日志 / 提示 / 状态 / 联机 / 教程 / 结算 ──────────────────────────
	"移动": "Move",
	"点击选中你的一个单位，绿色格子就是它能走到的范围（取决于移动力）。\n点一个绿格即可移动过去，移动会消耗行动点。": "Click to select one of your units — green tiles show how far it can move (based on Move).\nClick a green tile to move there; moving costs an Action Point.",
	"攻击与掷骰": "Attack & Dice",
	"红格是攻击范围，点一个红色敌人即可攻击。\n· 骰子数量 = 攻击方的攻击力\n· 骰面颜色 = 目标颜色 → 命中，计入伤害\n· 目标生命值降到 0 → 被消灭": "Red tiles are in attack range — click a red enemy to attack.\n· Number of dice = the attacker's Attack\n· Dice face color = the target's color → hit, counts as damage\n· Target's HP drops to 0 → destroyed",
	"技能": "Skills",
	"红格是攻击范围，点一个红色敌人即可攻击。\n· 骰子数量 = 攻击方的攻击力\n· 骰面颜色 = 目标颜色 → 命中，计入伤害\n· 目标生命值降到 0 → 被消灭，你的主将 +1 充能 ○": "Red tiles are in attack range — click a red enemy to attack.\n· Number of dice = the attacker's Attack\n· Dice face color = the target's color → hit, counts as damage\n· Target's HP drops to 0 → destroyed, and your leader gains +1 charge ○",
	"视角操作": "Camera",
	"视角操作：\n· 左键拖动 = 旋转\n· 右键拖动 / WASD = 平移\n· 滚轮 = 缩放　Q / E = 旋转　R = 复位\n· 触屏：单指拖动旋转，双指拖动平移，双指捏合缩放": "Moving the camera:\n· Left-drag = rotate\n· Right-drag / WASD = pan\n· Scroll = zoom   Q / E = rotate   R = reset\n· Touch: one-finger drag rotates, two-finger drag pans, pinch zooms",
	"显示单位状态": "Show Unit Status",
	"击杀！%s ○+%d": "Kill! %s ○+%d",
	"选中单位后，界面正下方会显示技能按钮（★）。\n技能消耗行动点 + 充能 ○（消灭敌人得 ○）。\n点技能按钮，再按提示选择目标。": "When you select a unit, its skill buttons (★) appear at the bottom of the screen.\nSkills cost an Action Point plus charge ○ (destroying enemies grants ○).\nClick a skill, then follow the prompt to choose its target.",
	"新手训练": "Tutorial",
	"目标：先消灭敌方主将（黑色单位）": "Goal: destroy the enemy leader (the black unit) first",
	"开始训练": "Start Training",
	"跳过教程": "Skip Tutorial",
	"了解": "Got it",
	"点画面中央的「开始训练」按钮，进入战场。": "Click \"Start Training\" in the center of the screen to enter the battlefield.",
	"技能机制将在第二关解锁。": "Skills will be unlocked in stage 2.",
	"第一关通过！解锁技能机制。": "Stage 1 cleared! Skills unlocked.",
	"战斗开始（教程 · 种子 %06d）。": "Battle start (tutorial · seed %06d).",
	"布阵阶段：已用默认布局摆好。点「开始战斗」直接开打，或点「自定义部署」重摆。": "Deployment: default layout is ready. Click \"Start Battle\" to begin, or \"Custom Deploy\" to rearrange.",
	"还有 %d 个单位没摆。": "%d unit(s) still unplaced.",
	"开局失败：%s": "Failed to start: %s",
	"战斗开始（种子 %06d）。": "Battle start (seed %06d).",
	"玩家 %d 布阵：已用默认布局摆好，点「开始战斗」或点「自定义部署」重摆。": "Player %d deployment: default layout is ready. Click \"Start Battle\" or \"Custom Deploy\" to rearrange.",
	"那不是你的部署位。": "That is not your deployment tile.",
	"已取回 %s。": "%s taken back.",
	"拿起 %s：点空格子放下，或再点它一次取回。": "Picked up %s: click an empty tile to place it, or click it again to put it back.",
	"先在下方选一个单位。": "Pick a unit below first.",
	"%s → (%d, %d)。": "%s → (%d, %d).",
	"%s 已取回。": "%s taken back.",
	"玩家 %d · ": "Player %d · ",
	"快速模式已开启：本局摆 %d 个单位。": "Quick mode ON: %d units this match.",
	"快速模式已关闭：本局摆 %d 个单位。": "Quick mode OFF: %d units this match.",
	"已切换为自定义部署：点下方单位选中，再点亮的格子落位。": "Switched to custom deployment: pick a unit below, then click a lit tile to place it.",
	"快速模式：只摆 4 个单位（6 选 4）": "Quick Mode: deploy 4 units (pick 4 of 6)",
	"横屏穿越时空裂隙，启动！": "Turn to landscape to open the rift!",
	"点屏幕任意位置进入横屏全屏": "Tap anywhere to enter landscape fullscreen",
	"请在浏览器中打开": "Please open in a browser",
	"微信内置浏览器无法横屏游玩\n点右上角「···」→ 选择「在浏览器打开」": "WeChat's built-in browser cannot run in landscape.\nTap \"···\" (top right) → \"Open in Browser\".",
	"行动点": "AP",
	"战斗日志": "Battle Log",
	"菜 单": "Menu",
	"设 置": "Settings",
	"全屏显示": "Fullscreen",
	"主 将": "LEADER",
	"载 入 游 戏": "Load Game",
	"删 除 存 档": "Delete Save",
	"确定要删除这个存档吗？": "Delete this save?",
	"已保存游戏（回合 %d）。": "Game saved (turn %d).",
	"已保存": "Saved",
	"保存失败：无法写入 %s。": "Save failed: cannot write %s.",
	"人机": "Single Player",
	"热座": "Hot-Seat",
	"对战": "Online",
	"自动存档 · ": "Auto Save · ",
	"%s%s vs %s · %s · 第 %d 回合\n%s": "%s%s vs %s · %s · Turn %d\n%s",
	"还没有存档。战斗中点「保存游戏」可以存下当前对局。": "No saves yet. Use \"Save Game\" during battle to store the current match.",
	"确定要删除这个存档吗？删除后无法恢复。": "Delete this save? This cannot be undone.",
	"没有存档。": "No save found.",
	"存档损坏。": "Save file is corrupted.",
	"存档无法恢复。": "Save file cannot be restored.",
	"已载入存档（种子 %06d）。": "Save loaded (seed %06d).",
	"输入昵称（限英文字母）": "Enter nickname (letters only)",
	"输入昵称（会作为房间名）": "Enter nickname (used as room name)",
	"或输入房间码加入": "Or join with a room code",
	"6 位数字房间码": "6-digit room code",
	"公开房间": "Public Rooms",
	"刷新": "Refresh",
	"返回标题": "Back to Title",
	"玩家": "Player",
	"请先输入昵称（会作为房间名）。": "Enter a nickname first (it becomes the room name).",
	"正在连接服务器…": "Connecting to server…",
	"请输入 6 位数字房间码。": "Enter the 6-digit room code.",
	"正在刷新房间列表…": "Refreshing room list…",
	"暂无公开房间，点「创建房间」开一局。": "No public rooms. Click \"Create Room\" to start one.",
	"暂无公开房间。": "No public rooms.",
	"共 %d 个公开房间，点「加入」进入。": "%d public room(s). Click \"Join\" to enter.",
	"刚刚": "just now",
	"%d 分钟": "%d min",
	"%d 秒": "%d s",
	"%s · 房间 %s": "%s · Room %s",
	"请先输入昵称。": "Enter a nickname first.",
	"正在匹配…": "Matching…",
	"已取消匹配。": "Matchmaking cancelled.",
	"取消匹配": "Cancel Match",
	"已进入匹配队列，正在寻找对手…": "In queue, looking for an opponent…",
	"局面已与服务器同步。": "Board synced with the server.",
	"已重连，对局恢复。": "Reconnected, match resumed.",
	"重连开局失败：%s": "Reconnect failed to start: %s",
	"联机布阵：已用默认布局摆好。点「开始战斗」提交，等对方准备好后开局。": "Online deployment: default layout is ready. Click \"Start Battle\" to submit, then wait for your opponent.",
	"房间 %s（%s）· ": "Room %s (%s) · ",
	"房间 %s · ": "Room %s · ",
	"对局中": "Match in progress",
	"等待匹配中…": "Waiting for an opponent…",
	"等待对方准备…": "Waiting for opponent to get ready…",
	"对方已准备好，请你部署并点「准备好了」": "Opponent is ready — deploy and click \"Ready\"",
	"请部署，点「准备好了」提交": "Deploy, then click \"Ready\" to submit",
	"双方已准备": "Both players ready",
	"对方已离开，对局暂停。": "Opponent left — match paused.",
	"连接失败：%s": "Connection failed: %s",
	"连接已断开。": "Connection closed.",
	"连接断开": "Disconnected",
	"连接断开，正在重连…": "Disconnected, reconnecting…",
	"%s。重连失败，请返回标题后重新加入。": "%s. Reconnect failed — go back to title and join again.",
	"%s，%d 秒后重试（第 %d/%d 次）…": "%s, retrying in %d s (attempt %d/%d)…",
	"重连失败：%s": "Reconnect failed: %s",
	"攻击↓": "ATK ↓",
	"攻击力 -1": "Attack -1",
	"攻击↑": "ATK ↑",
	"攻击力 +1": "Attack +1",
	"变成熊：移速 3、攻击 4，○ 可挡伤": "Bear form: Move 3, Attack 4; ○ absorbs damage",
	"流血": "Bleed",
	"每回合准备阶段 ♥-1；生命回复可消除": "HP -1 at the start of each turn; removed by healing",
	"本回合攻击命中 → 目标及相邻敌方禁足 1 回合": "Attacks this turn root the target and adjacent enemies for 1 turn",
	"护盾": "Guard",
	"每次受伤 -1": "-1 damage each time hit",
	"加速": "Haste",
	"移速 +1（空间传送门 2 格内）": "Move +1 (within 2 tiles of a Space Portal)",
	"借用精灵王子数据的幻象（♥1）": "An illusion using the Elf Prince's stats (1 HP)",
	"本回合攻击命中 → 目标及相邻敌方额外 +1 火伤": "Attacks this turn deal +1 fire damage to the target and adjacent enemies",
	"不可被选为目标、不阻挡视线；攻击后解除": "Cannot be targeted and does not block line of sight; ends after attacking",
	"移速↓": "Move ↓",
	"移速 -1": "Move -1",
	"移速↑": "Move ↑",
	"移速 +1": "Move +1",
	"中毒": "Poison",
	"移速 -1；每次受伤伤害 +1；生命回复可消除": "Move -1; takes +1 damage from each hit; removed by healing",
	"射程↓": "Range ↓",
	"远程攻击距离 -1": "Ranged attack range -1",
	"射程↑": "Range ↑",
	"远程攻击距离 +1": "Ranged attack range +1",
	"禁足": "Rooted",
	"无法移动": "Cannot move",
	"晕眩": "Stunned",
	"无法行动": "Cannot act",
	"不屈": "Unyielding",
	"每回合最多受 1 点伤害": "Takes at most 1 damage per turn",
	"持续：直到被消除": "Lasts: until removed",
	"剩余 %d 回合": "%d turn(s) left",
	"「%s」：点一个敌方单位": "\"%s\": pick an enemy unit",
	"「%s」：点一个己方单位": "\"%s\": pick an allied unit",
	"「%s」：点一个落点格": "\"%s\": pick a destination tile",
	"「%s」：点一个相邻格决定方向": "\"%s\": pick an adjacent tile for direction",
	"「%s」：点选两条黄色射线（每条 3 格 = 一个方向）": "\"%s\": pick two yellow rays (3 tiles each = one direction)",
	"「%s」：只能点黄色射线上的格子（右键/ESC 取消）": "\"%s\": pick a tile on a yellow ray (right-click / ESC to cancel)",
	"这个方向被己方单位挡住，换一条黄色射线": "That direction is blocked by a friendly unit — pick another yellow ray",
	"已选第一条射线（红格），再点另一条黄色射线": "First ray selected (red tiles) — pick a second yellow ray",
	"两个方向必须不同，请点另一条黄色射线": "The two directions must differ — pick another yellow ray",
	"「%s」：先后点两个己方单位": "\"%s\": pick two allied units, source first",
	"「%s」：选数量": "\"%s\": choose an amount",
	"「%s」：选数量后点落点格": "\"%s\": choose an amount, then pick destination tiles",
	"「%s」：点敌方单位分配骰数（剩余 %d 骰）": "\"%s\": pick enemies to assign dice (%d dice left)",
	"「%s」：点 %d 个相邻空位落点（右键/ESC 取消）": "\"%s\": pick %d adjacent empty tiles (right-click / ESC to cancel)",
	"不追加": "No bonus",
	"「魔力激荡」：命中！消耗几个○追加伤害（+1 行动点）？": "\"Magic Surge\": Hit! Spend how many ○ for extra damage (+1 AP)?",
	"「%s」需要一个相邻格作为方向（再点一次可取消）": "\"%s\" needs an adjacent tile as its direction (click again to cancel)",
	"「%s」需要相邻格作为方向（再点一次可取消）": "\"%s\" needs an adjacent tile as its direction (click again to cancel)",
	"已选第一个方向，再点另一个相邻格（不能同向）": "First direction set — click another adjacent tile (must differ)",
	"两个方向必须不同，请点另一个相邻格": "The two directions must differ — click another adjacent tile",
	"再点第二个己方单位（充能转移的接收方）": "Now click the second allied unit (the charge receiver)",
	"落点必须是相邻空位（右键/ESC 取消）": "Destination must be an adjacent empty tile (right-click / ESC to cancel)",
	"这个落点已选过，换一个": "That tile is already chosen — pick another",
	"已选 %d/%d 个落点": "%d/%d destinations chosen",
	"协同攻击": "Pack Attack",
	"「速射」要点敌方单位 · 右键 / ESC 取消": "\"Rapid Fire\": pick an enemy unit · right-click / ESC to cancel",
	"这个目标已分配过，点另一个敌人": "That target already has dice — pick another enemy",
	"骰×%d": "Dice×%d",
	"「速射」：给这个目标几颗骰？（剩余 %d）": "\"Rapid Fire\": how many dice for this target? (%d left)",
	"「速射」：剩余 %d 骰，点下一个敌方单位（右键 / ESC 取消）": "\"Rapid Fire\": %d dice left — pick the next enemy (right-click / ESC to cancel)",
	"不抵消": "No block",
	"「魔力法球」：受到 %d 点伤害，消耗几个○抵消？": "\"Mana Orb\": taking %d damage — spend how many ○ to block?",
	"分配○": "Give ○",
	"「女王之怒」：点一个 3 格内己方单位分配○（右键/ESC 取消）": "\"Queen's Wrath\": pick an allied unit within 3 tiles to give ○ (right-click / ESC to cancel)",
	"选分配几个○给目标": "How many ○ for the target?",
	"↶ 已撤销上一步。": "↶ Undone.",
	"操作：%s": "How: %s",
	"对局已结束，点「重开一局」。": "Match over — click \"New Game\".",
	"未命中": "Miss",
	"AI 动作被拒：%s": "AI action rejected: %s",
	"AI 动作被拒：%s → %s": "AI action rejected: %s → %s",
	"动作序号错位": "Action sequence out of order",
	"现在不是行动阶段": "Not the action phase",
	"还没轮到你": "It is not your turn yet",
	"行动点已用完": "No Action Points left",
	"这个单位本回合已经移动过": "This unit already moved this turn",
	"这个单位本回合已经攻击过": "This unit already attacked this turn",
	"这个单位本回合已经用过技能": "This unit already used a skill this turn",
	"那个格子走不到": "That tile is unreachable",
	"目标不合法": "Invalid target",
	"这个单位没有该技能": "This unit has no such skill",
	"充能不足或状态不允许": "Not enough charge or state blocks it",
	"技能未生效（目标或条件不满足）": "Skill had no effect (target or condition unmet)",
	"参数不合法": "Invalid arguments",
	"该单位被晕眩": "This unit is stunned",
	"对局统计": "Match Stats",
	"再来一局": "Play Again",
	"查看棋盘": "View Board",
	"平局": "Draw",
	"双方主将同时倒下": "Both leaders fell at once",
	"你已投降": "You Surrendered",
	"对方已投降": "Opponent Surrendered",
	"胜利": "Victory",
	"失败": "Defeat",
	"%s获胜 · 敌方主将已阵亡": "%s wins · enemy leader destroyed",
	"%s获胜 · 己方主将已阵亡": "%s wins · your leader was destroyed",
	"玩家 %d 获胜": "Player %d wins",
	"共 %d 回合 · 种子 %06d\n己方  造成伤害 %d · 击杀 %d · 发动攻击 %d 次 · 存活 %d\n敌方  造成伤害 %d · 击杀 %d · 发动攻击 %d 次 · 存活 %d": "%d turns · Seed %06d\nYou   Damage %d · Kills %d · Attacks %d · Alive %d\nEnemy  Damage %d · Kills %d · Attacks %d · Alive %d",
	"攻击 %s\n%s": "Attack %s\n%s",
	"单位": "Unit",
	"对手": "Opponent",
	"玩家%d": "Player %d",
	"【%s】的回合 · 第 %d 回合": "%s's Turn · Turn %d",
	"Web 版请直接关闭浏览器标签页": "On the web version, just close the browser tab",
	"玩家 %d · 回合 %d · 行动点 %d/%d": "Player %d · Turn %d · AP %d/%d",
	"速射": "Rapid Fire",
	"点敌方单位逐个分配骰数": "Pick enemies one by one to assign dice",
	"不占★技能名额；魔力激荡不参与": "Doesn't use the ★skill slot; Magic Surge doesn't apply",
	"本回合不能再攻击": "Cannot attack again this turn",
	"速射射程内没有敌人": "No enemies in Rapid Fire range",
	"不占★技能名额；本回合已付过「攻击」共享点时不再扣行动点": "Doesn't use the ★skill slot; no extra AP if you already paid the shared Attack AP this turn",
	"这只狼本回合不能再攻击": "This wolf cannot attack again this turn",
	"需要至少 2 只狼同时打得到同一个敌人": "Needs at least 2 wolves able to reach the same enemy",

	# ── 旁白（Narrator）补充 ──
	"%s 掷 %s": "%s rolls %s",
	"【回合结束】": "[Turn End]",

	# ── 补漏 ──
	"菜单": "Menu",
	"教程开局失败：%s": "Tutorial failed to start: %s",

}


## 源文是否已登记英文（界面登记用：没登记的不参与语言切换重刷）。
static func has_en(s: String) -> bool:
	return EN.has(s)


## 按指定语言取文案（不看全局 lang；日志双语存档 / 重渲染时用）。
static func t_lang(s: String, l: String) -> String:
	if l == "en":
		return EN.get(s, s)
	return s


## 主入口：zh 原样返回，en 查表，查不到返回源文。
static func t(s: String) -> String:
	return t_lang(s, lang)


## 注册语言切换回调（static 类没有信号，用回调列表替代）。
static func on_lang_changed(cb: Callable) -> void:
	if not _listeners.has(cb):
		_listeners.append(cb)


static func _notify() -> void:
	# 已释放的监听者（场景被 queue_free 后）直接摘掉：否则切语言会打到空实例上。
	var alive: Array = []
	for cb in _listeners:
		if cb.is_valid():
			alive.append(cb)
			cb.call()
	_listeners = alive


## 切换语言并广播。
static func toggle_lang() -> void:
	lang = "en" if lang == "zh" else "zh"
	_notify()


static func set_lang(l: String) -> void:
	if l != lang:
		lang = l
		_notify()


static func is_en() -> bool:
	return lang == "en"


## 漏翻检查：返回「值为空」或「值里仍含汉字」的键。
static func bad_keys() -> Array:
	var out: Array = []
	for k in EN:
		var v: String = EN[k]
		if v.strip_edges() == "":
			out.append(k)
			continue
		for ch in v:
			var c := ch.unicode_at(0)
			if c >= 0x4E00 and c <= 0x9FFF:
				out.append(k)
				break
	return out


## 玩法说明英文正文（独立 const；中文正文保留在 title_screen.gd 的 _rules_text()）。
const RULES_EN := """[Goal] Defeat the enemy leader (Mechanical Dragon Lord / Elf Queen) to win.

[Deployment] Before battle, place 6 units onto your glowing deployment tiles; your leader enters automatically.

[Actions] Each turn you have 3 Action Points (AP):
· Move: select your unit → tap a green highlighted tile
· Attack: select your unit → tap a red highlighted enemy
· Skill: select your unit → tap the skill bar below (★ active / △ passive)

[Charge] Destroy an enemy unit → your leader +1○; ending your turn on the central magic crystal tile → +1○. Most skills cost ○.

[Turns] Tap "End Turn" in the top-right to hand over (the opponent is AI-controlled).

[Camera] Scroll to zoom · right/middle-drag or WASD to pan · left-drag to rotate/pitch (drag up/down for pitch) · Q/E rotate · Z/X pitch · F focus selection · R reset · M mute.

[Win/Loss] If your leader falls you lose; defeat the enemy leader to win."""
