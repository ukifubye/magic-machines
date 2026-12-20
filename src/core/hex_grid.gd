extends RefCounted
class_name HexGrid
## 六边形棋盘的纯几何层。
##
## 坐标采用 axial 坐标 (q, r)，转 cube 坐标 (x, y, z) 做判定，满足 x + y + z = 0。
## 棋盘是半径 5 的六边形，共 3r(r+1)+1 = 91 格，中心格为「魔法晶石」。
##
## 本文件不含任何节点、场景或渲染依赖，可在无头模式下被单元测试直接调用。
## 所有坐标与距离都是整数运算，不会引入浮点误差——这是无状态同步能成立的前提。

## 六个轴向邻居。顺序固定，禁止依赖字典遍历顺序。
const DIRECTIONS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
]

## 地图半径。半径 5 → 91 格。教程临时改为 2（19 格小棋盘），结束恢复 5。
static var board_radius := 5

## 中央「魔法晶石」格。己方回合结束时，站在此格的己方单位获得 1 个充能标记 ○。
const CENTER := Vector2i.ZERO


static func to_cube(h: Vector2i) -> Vector3i:
	return Vector3i(h.x, h.y, -h.x - h.y)


static func to_axial(c: Vector3i) -> Vector2i:
	return Vector2i(c.x, c.y)


## 两格之间的距离（步数）。
static func distance(a: Vector2i, b: Vector2i) -> int:
	var d := to_cube(a) - to_cube(b)
	return maxi(maxi(absi(d.x), absi(d.y)), absi(d.z))


static func neighbours(c: Vector2i) -> Array:
	var out: Array = []
	for d in DIRECTIONS:
		out.append(c + d)
	return out


## 以原点为中心、半径 radius 内的全部格子（含原点）。
static func cells_in_radius(radius: int) -> Array:
	var out: Array = []
	for q in range(-radius, radius + 1):
		var r_min := maxi(-radius, -q - radius)
		var r_max := mini(radius, -q + radius)
		for r in range(r_min, r_max + 1):
			out.append(Vector2i(q, r))
	return out


static func cells_within(origin: Vector2i, radius: int) -> Array:
	var out: Array = []
	for d in cells_in_radius(radius):
		out.append(origin + d)
	return out


static func is_in_radius(c: Vector2i, radius: int = -1) -> bool:
	if radius < 0:
		radius = board_radius
	return distance(c, Vector2i.ZERO) <= radius


## 两点是否在同一「直线」上。
## 立方坐标中三个分量只要有一个相等，两点就共享一条轴向直线。
## 六边形有 6 个方向，对应 x/y/z 三个轴各两个方向。
static func same_line(a: Vector2i, b: Vector2i) -> bool:
	var ca := to_cube(a)
	var cb := to_cube(b)
	return ca.x == cb.x or ca.y == cb.y or ca.z == cb.z


## 两点之间的格子（不含两端）。不共线时返回空数组。
static func cells_between(a: Vector2i, b: Vector2i) -> Array:
	var out: Array = []
	var dist := distance(a, b)
	if dist <= 1 or not same_line(a, b):
		return out
	var step := Vector2i((b.x - a.x) / dist, (b.y - a.y) / dist)
	var cur := a
	for i in range(dist - 1):
		cur += step
		out.append(cur)
	return out


## 视线判定：两点共线，且中间没有任何被占据的格子。
## occupied 是「格子 -> true」的字典；目标格自身是否被占据不影响判定。
static func has_line_of_sight(a: Vector2i, b: Vector2i, occupied: Dictionary) -> bool:
	if a == b:
		return false
	if not same_line(a, b):
		return false
	for c in cells_between(a, b):
		if occupied.has(c):
			return false
	return true


## 锥形：以 origin 为顶点、朝方向 d 的 2 格深锥形。
## 第一层 2 格 + 第二层 3 格 = 5 格（不含顶点，不保证在棋盘内，调用方过滤）。
## d 必须是 6 个方向之一。
static func cone(origin: Vector2i, d: Vector2i) -> Array:
	var idx := DIRECTIONS.find(d)
	if idx == -1:
		return []
	var d1: Vector2i = DIRECTIONS[idx]
	var d2: Vector2i = DIRECTIONS[(idx + 1) % 6]
	return [
		origin + d1, origin + d2,
		origin + d1 + d1, origin + d1 + d2, origin + d2 + d2,
	]
