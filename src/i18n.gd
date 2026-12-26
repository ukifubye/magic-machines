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
	"虫族": "Swarm",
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
	"依次点两个不同的相邻格": "Tap two different adjacent tiles in order",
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

}


## 主入口：zh 原样返回，en 查表，查不到返回源文。
static func t(s: String) -> String:
	if lang == "en":
		return EN.get(s, s)
	return s


## 注册语言切换回调（static 类没有信号，用回调列表替代）。
static func on_lang_changed(cb: Callable) -> void:
	if not _listeners.has(cb):
		_listeners.append(cb)


static func _notify() -> void:
	for cb in _listeners:
		cb.call()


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
