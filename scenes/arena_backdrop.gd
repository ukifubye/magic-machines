extends Node3D
## 棋盘外背景：贴在相机前的一块四边形（相机局部空间），按相机 FOV / 视口比例铺满整个视野。
## 挂在 CameraRig.camera 下面，所以轨道相机旋转/缩放/平移时背景一直跟着画面，不会「掉出屏幕」。
##
## 换图规则（对阵双方种族）：
##   机械龙族 vs 精灵族  → 时空裂隙  mm_bg_rift.jpg
##   机械龙族 vs 机械龙族 → 机械废土  mm_bg_mech.jpg
##   精灵族   vs 精灵族   → 魔法森林  mm_bg_forest.jpg
## 素材由 Tripo Studio 文生图产出（20 分/张，16:9 1376×768），原图在 art/concepts/。

const BG_MIXED := "res://assets/backgrounds/mm_bg_rift.jpg"
const BG_DRAGON := "res://assets/backgrounds/mm_bg_mech.jpg"
const BG_ELF := "res://assets/backgrounds/mm_bg_forest.jpg"
const DIST := 120.0     # 相机前方多远（世界几何都在 10~30 内，这里放远一点，不参与遮挡）
const PAD := 1.06       # 多铺 6%，避免镜头轻微移动时露出边缘

var _mat: StandardMaterial3D
var _quad: QuadMesh
var _mi: MeshInstance3D
var _last := Vector2(-1, -1)
var _tex_cache := {}


func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.disable_fog = true
	_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_mat.albedo_texture = _tex(BG_MIXED)
	_quad = QuadMesh.new()
	_mi = MeshInstance3D.new()
	_mi.name = "BackdropQuad"
	_mi.mesh = _quad
	_mi.material_override = _mat
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mi.position = Vector3(0, 0, -DIST)
	_mi.extra_cull_margin = 0.0
	add_child(_mi)
	_fit()


func _tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_tex_cache[path] = t
	return t


## 按双方种族挑背景图。首次进入战斗（_begin_battle）调用。
func set_matchup(race_a: String, race_b: String) -> void:
	var path := BG_MIXED
	if race_a == UnitData.RACE_DRAGON and race_b == UnitData.RACE_DRAGON:
		path = BG_DRAGON
	elif race_a == UnitData.RACE_ELF and race_b == UnitData.RACE_ELF:
		path = BG_ELF
	var t := _tex(path)
	if t != null:
		_mat.albedo_texture = t


func _process(_delta: float) -> void:
	_fit()


## 让四边形恰好盖住整个视野：高 = 2·DIST·tan(fov/2)，宽按视口宽高比换算。
func _fit() -> void:
	var cam := get_parent() as Camera3D
	if cam == null:
		return
	var vs := get_viewport().get_visible_rect().size
	if vs.y <= 1.0:
		return
	var h: float = 2.0 * DIST * tan(deg_to_rad(cam.fov * 0.5)) * PAD
	var w: float = h * (vs.x / vs.y)
	if absf(w - _last.x) > 0.05 or absf(h - _last.y) > 0.05:
		_last = Vector2(w, h)
		_quad.size = Vector2(w, h)
