extends RefCounted
class_name Combat
## 命中判定层（纯函数，不含随机源）。
##
## 无状态同步的前提是「双方各自推演结果完全一致」。因此这里刻意把
## 「掷出什么」和「掷出的结果怎么算」拆开：
##   - roll() 只负责用注入的 RandomNumberGenerator 产出骰面；
##   - resolve_dice() 只做纯计算，输入骰面数组，输出命中数与充能数。
## 规则层永远不应直接调用 randf()/randi()，否则回放与断线重连都会错位。

const UnitData = preload("res://src/core/unit_data.gd")


## 规则：每个符合条件的骰面造成 1 点伤害。
##   - 黑色：视为任意颜色，永远命中（包括打黑色主将）
##   - 白色：不造成伤害，改为「获得 1 个充能标记 ○」
##   - 其他：与目标颜色相同才算命中
## 打黑色主将时，只有黑色骰面算命中——已由上面三条自然满足。
static func resolve_dice(dice: Array, target_color: int) -> Dictionary:
	var hits := 0
	var charges := 0
	for d in dice:
		if d == UnitData.DieColor.WHITE:
			charges += 1
		elif d == UnitData.DieColor.BLACK:
			hits += 1
		elif d == target_color:
			hits += 1
	return {"hits": hits, "charges": charges}


## 掷 n 颗命中骰。骰面值对应 UnitData.DieColor 的序号（0..5）。
## 必须传入由对局种子初始化过的 rng，禁止使用全局随机源。
static func roll(n: int, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for i in maxi(n, 0):
		out.append(rng.randi_range(0, 5))
	return out
