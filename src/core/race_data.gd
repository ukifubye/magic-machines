extends RefCounted
class_name RaceData
## 种族数据表 —— 把「种族」从二元常量（dragon/elf）抽成 N 元数据表。
##
## 加新种族（矮人/虫族/兽人…）= 加一条数据 + 素材，核心逻辑不改。
## 本表只放「表现/展示」属性（名字、配色、底座、模型缩放、dlc 归属）；
## 规则层仍按 unit_data 的 race 字段判定，不读这里。

## race_id -> { name, theme, base_shape, base_mat, rim_mat, model_scale, dlc }
##   base_shape: "hex" 六边形底座 / "circle" 圆形底座（新种族可加 "square" 等）
##   base_mat:   "black" / "white"（对应 main.gd 的 _mat_base_black / _mat_base_white）
##   rim_mat:    "cyan" / "gold"（对应 _mat_base_rim_cyan / _mat_base_rim_gold）
##   model_scale: 模型缩放（龙族 1.32 压迫感，精灵 1.0 原比例）
##   dlc:        归属的 dlc id；空串 = 基础免费内容
const RACES := {
	"dragon": {
		"name": "机械龙族",
		"theme": Color(0.435, 0.831, 0.909),   # 冷青 #6fd4e8（= UiKit.TITLE_CYAN）
		"base_shape": "hex",
		"base_mat": "black",
		"rim_mat": "cyan",
		"model_scale": 1.32,
		"dlc": "",
	},
	"elf": {
		"name": "魔法精灵族",
		"theme": Color(0.902, 0.769, 0.463),   # 暖金 #e6c476（= UiKit.TITLE_GOLD）
		"base_shape": "circle",
		"base_mat": "white",
		"rim_mat": "gold",
		"model_scale": 1.0,
		"dlc": "",
	},
	# —— 扩展种族（阶段 2 做单位数据；表现属性为占位，待设计确认后填）——
	"dwarf": {
		"name": "矮人族",
		"theme": Color(0.85, 0.55, 0.30),   # 占位（陶土橙）
		"base_shape": "hex",
		"base_mat": "black",
		"rim_mat": "cyan",
		"model_scale": 0.9,
		"dlc": "dwarf",
	},
	"zerg": {
		"name": "虫族",
		"theme": Color(0.55, 0.80, 0.35),   # 占位（毒绿）
		"base_shape": "hex",
		"base_mat": "black",
		"rim_mat": "cyan",
		"model_scale": 1.0,
		"dlc": "zerg",
	},
	"orc": {
		"name": "兽人族",
		"theme": Color(0.80, 0.35, 0.30),   # 占位（兽血红）
		"base_shape": "hex",
		"base_mat": "black",
		"rim_mat": "cyan",
		"model_scale": 1.05,
		"dlc": "orc",
	},
}


## 种族显示名（走 I18n）。未知种族回退为 id 本身。
static func name(race_id: String) -> String:
	return I18n.t(str(RACES.get(race_id, {}).get("name", race_id)))


## 主题色（战斗 HUD 阵营点缀 / 标题阵营按钮 / 卡牌边框）。
static func theme(race_id: String) -> Color:
	return RACES.get(race_id, {}).get("theme", Color(0.7, 0.7, 0.7))


static func base_shape(race_id: String) -> String:
	return str(RACES.get(race_id, {}).get("base_shape", "hex"))


static func base_mat(race_id: String) -> String:
	return str(RACES.get(race_id, {}).get("base_mat", "black"))


static func rim_mat(race_id: String) -> String:
	return str(RACES.get(race_id, {}).get("rim_mat", "cyan"))


static func model_scale(race_id: String) -> float:
	return float(RACES.get(race_id, {}).get("model_scale", 1.0))


## 归属的 dlc id；空串 = 基础免费。
static func dlc_of(race_id: String) -> String:
	return str(RACES.get(race_id, {}).get("dlc", ""))


## 所有种族 id（按 RACES 表顺序）。
static func all() -> Array:
	return RACES.keys()


## 是否已知种族。
static func has(race_id: String) -> bool:
	return RACES.has(race_id)
