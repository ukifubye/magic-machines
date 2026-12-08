extends RefCounted
class_name HexLayout
## 六边形「表现层」坐标映射：axial ↔ 世界坐标（顶点朝上 pointy-top）。
##
## 核心层 hex_grid.gd 只做整数轴向几何；这里的浮点世界坐标映射属于渲染层，
## 保持「规则引擎与表现层解耦」。点选命中时用 cube rounding 吸附最近格子。

## 六边形外接圆半径（顶点到中心距离，世界单位）。
const HEX_RADIUS := 1.0

## 棋盘格子厚度（仅渲染用，不影响规则逻辑）。
const TILE_HEIGHT := 0.2


## axial → 世界坐标（y=0 为棋盘顶面，x/z 为地面轴）。
static func axial_to_world(h: Vector2i) -> Vector3:
	return Vector3(
		HEX_RADIUS * sqrt(3.0) * (h.x + h.y * 0.5),
		0.0,
		HEX_RADIUS * 1.5 * h.y
	)


## 世界坐标 → axial（含 cube rounding）。用于鼠标点选命中最近的格子。
static func world_to_axial(p: Vector3) -> Vector2i:
	var fr := p.z / (HEX_RADIUS * 1.5)
	var fq := p.x / (HEX_RADIUS * sqrt(3.0)) - fr * 0.5
	return _axial_round(fq, fr)


## 六边形 6 个角点（顶点朝上，从 30° 起）。返回 Vector2，x=世界 x，y=世界 z。
static func corners() -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 6:
		var ang := deg_to_rad(30.0 + 60.0 * i)
		pts.append(Vector2(HEX_RADIUS * cos(ang), HEX_RADIUS * sin(ang)))
	return pts


## cube rounding：把分数轴向坐标吸附到最近的整数格子。
static func _axial_round(fq: float, fr: float) -> Vector2i:
	var fx := fq
	var fy := fr
	var fz := -fq - fr
	var rx := roundi(fx)
	var ry := roundi(fy)
	var rz := roundi(fz)
	var dx := absf(rx - fx)
	var dy := absf(ry - fy)
	var dz := absf(rz - fz)
	if dx > dy and dx > dz:
		rx = -ry - rz
	elif dy > dz:
		ry = -rx - rz
	else:
		rz = -rx - ry
	return Vector2i(rx, ry)
