extends Node3D
class_name Die3D
## 单颗 3D 六面骰：6 个 QuadMesh 拼成立方体，每面贴 assets/dice/face_N.png。
## 六面的彩色圆点 = 命中骰六面（白/黑/红/黄/蓝/绿）。转动动画由外部 Tween 驱动：
## 旋转多圈 + 抛起，最后停在「结果面朝上」。

const FACES := [
	"res://assets/dice/face_0.png",
	"res://assets/dice/face_1.png",
	"res://assets/dice/face_2.png",
	"res://assets/dice/face_3.png",
	"res://assets/dice/face_4.png",
	"res://assets/dice/face_5.png",
]

## 每个面的本地法线（世界方向，骰子本地坐标即世界坐标，未旋转时）。
## 面布局：0白=+Y顶、1黑=-Y底、2红=+X右、3黄=-X左、4蓝=+Z前、5绿=-Z后。
const FACE_NORMALS := [
	Vector3(0, 1, 0),
	Vector3(0, -1, 0),
	Vector3(1, 0, 0),
	Vector3(-1, 0, 0),
	Vector3(0, 0, 1),
	Vector3(0, 0, -1),
]

## 六个面的位置与朝向（本地）：[position, rotation_radians]。
## QuadMesh 默认法线朝 +Z；下面把每个面转到朝外。
const FACE_TRANSFORMS := [
	[Vector3(0, 0.5, 0), Vector3(deg_to_rad(-90), 0, 0)],    # 0 白 +Y
	[Vector3(0, -0.5, 0), Vector3(deg_to_rad(90), 0, 0)],     # 1 黑 -Y
	[Vector3(0.5, 0, 0), Vector3(0, deg_to_rad(90), 0)],      # 2 红 +X
	[Vector3(-0.5, 0, 0), Vector3(0, deg_to_rad(-90), 0)],    # 3 黄 -X
	[Vector3(0, 0, 0.5), Vector3.ZERO],                       # 4 蓝 +Z
	[Vector3(0, 0, -0.5), Vector3(0, deg_to_rad(180), 0)],    # 5 绿 -Z
]


func _ready() -> void:
	_build()


func _build() -> void:
	for i in 6:
		var mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(1.0, 1.0)
		qm.material = _face_material(i)
		mi.mesh = qm
		mi.position = FACE_TRANSFORMS[i][0]
		mi.rotation = FACE_TRANSFORMS[i][1]
		add_child(mi)


func _face_material(i: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(FACES[i])
	# UNSHADED：贴图颜色即最终色，不依赖光照。骰子的立体感由「斜视角看到三个面 + 透视」体现。
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


## 让结果面朝向 target_dir（世界方向）的最终旋转角（弧度）。
## 默认朝向相机（骰子在原点、相机在 (0,2.5,5) 方向），玩家看到的是结果面的正面，而非侧面颜色。
## 用「面法线 → target_dir」的轴角旋转算，避免手算 Euler 出错。
func result_rotation(face: int, target_dir: Vector3 = Vector3(0, 0.4472, 0.8944)) -> Vector3:
	var n: Vector3 = FACE_NORMALS[clampi(face, 0, 5)]
	var axis := n.cross(target_dir)
	if axis.length() < 0.001:
		return Vector3.ZERO if n.dot(target_dir) > 0.0 else Vector3(PI, 0, 0)
	axis = axis.normalized()
	var q := Quaternion(axis, n.angle_to(target_dir))
	return q.get_euler()
