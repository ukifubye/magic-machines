extends RefCounted
class_name Deployment
## 部署规则：从 9 个可部署单位中选 N 个，必须包含红黄蓝绿四种颜色。
##
## 主将（黑色）与召唤物不参与选择。标准局 N=6，快速模式 N=4。

const UnitData = preload("res://src/core/unit_data.gd")

const STANDARD_DEPLOY := 6
const QUICK_DEPLOY := 4

## 2 人对战：主将固定位置（棋盘两个对位顶点，北/南）。
const BOSS_POSITIONS_2P := {
	0: Vector2i(0, 5),
	1: Vector2i(0, -5),
}


## 校验一组部署选择。返回 {valid: bool, errors: Array[String]}。
static func validate(selection: Array, deploy_count: int = STANDARD_DEPLOY) -> Dictionary:
	var errors: Array = []
	if selection.size() != deploy_count:
		errors.append("部署数量应为 %d，实际 %d" % [deploy_count, selection.size()])

	var colors := {}
	var seen := {}
	for id in selection:
		var u: Dictionary = UnitData.get_unit(id)
		if u.is_empty():
			errors.append("未知单位: %s" % id)
			continue
		if seen.has(id):
			errors.append("重复选择: %s" % id)
		seen[id] = true
		if u.get("is_boss", false):
			errors.append("主将不能参与选择: %s" % id)
		if u.get("is_summon", false):
			errors.append("召唤物不能初始部署: %s" % id)
		colors[u["color"]] = true

	for needed in [UnitData.DieColor.RED, UnitData.DieColor.YELLOW, UnitData.DieColor.BLUE, UnitData.DieColor.GREEN]:
		if not colors.has(needed):
			errors.append("缺少颜色: %s" % _color_name(needed))

	return {"valid": errors.is_empty(), "errors": errors}


static func _color_name(c: int) -> String:
	match c:
		UnitData.DieColor.RED: return "红"
		UnitData.DieColor.YELLOW: return "黄"
		UnitData.DieColor.BLUE: return "蓝"
		UnitData.DieColor.GREEN: return "绿"
		UnitData.DieColor.BLACK: return "黑"
		UnitData.DieColor.WHITE: return "白"
	return "?"
