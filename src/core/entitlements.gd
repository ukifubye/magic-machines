extends RefCounted
class_name Entitlements
## 权益查询接口 —— 游戏内「当前账号是否有某 dlc 的权限」。
##
## 这是「内容层（dlc 数据）」与「发行层（账号/付费）」之间的唯一接口。
## 开发期 = 本地占位（全解锁）；发行期 = 只改这一个文件接真后端权益表，
## 游戏逻辑（种族选择 / 部署校验 / UI 灰显）全部经这里判断，无需改动。
##
## 数据流（发行期）：
##   官网购买 → 后端写权益表；Steam 买 DLC → 登录时 Steamworks 查询 → 后端更新权益表（退款收回）
##   游戏登录 → 拉取该账号「已解锁 dlc 集合」→ 填入 _unlocked → 本接口据此应答。


## 是否拥有某 dlc。空串 = 基础免费内容，恒 true。
static func owns_dlc(dlc_id: String) -> bool:
	if dlc_id == "":
		return true
	return _unlocked.get(dlc_id, false)


## 是否解锁某种族（基础种族 dlc="" 恒 true）。
static func has_race(race_id: String) -> bool:
	return owns_dlc(RaceData.dlc_of(race_id))


## 是否解锁某单位（基础单位 dlc="" 恒 true）。
static func has_unit(unit_id: String) -> bool:
	return owns_dlc(UnitData.dlc_of(unit_id))


## 当前账号已解锁的 dlc 集合（本地占位：开发期全解锁）。
## 发行期替换：由登录态从后端权益表拉取（账号 → 拥有的 dlc），退款时同步移除。
static var _unlocked: Dictionary = {
	"dwarf": true,
	"zerg": true,
	"orc": true,
	"expansion": true,
}
