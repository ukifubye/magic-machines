extends Node
## 轨道相机：目标点 + 偏航(yaw) + 俯仰(固定) + 距离(dist)，全部带指数阻尼（帧率无关，不会过冲）。
##
## 从 main.gd 拆出（2026-12-17）。纯表现、不读规则状态：
##   - 主场景只负责把输入转交过来（滚轮 / QE / F / R / 拖动），以及告诉它「现在能不能用键盘平移」；
##   - 对准选中单位这类需要游戏状态的事，由主场景算出目标格再调 `focus_cell()`。
## 俯仰角可调（拖动垂直方向 / Z·X 键 / 触控板双指上下），范围 PITCH_MIN~PITCH_MAX。
## 默认俯角 30.5°（参考截图定版）：斜俯视能看到棋子体积与侧面，六边形仍有纵深；FOV 46 少透视畸变。

const HexLayout = preload("res://src/render/hex_layout.gd")

const FOV := 46.0
## 初始镜头 = 参考截图倒推定版（2026-12-23）：
##   镜头在己方主将（0,5）身后、正对敌方主将（0,-5）；主将→主将 的棋盘对角线即画面中轴。
##   - YAW_DEFAULT 30°：主将→主将方向在 xz 平面是 (−0.5,−0.866)，与 yaw 30° 的镜头前向重合（yaw 0 会差 30° 斜着看）。
##   - PITCH_DEG 30.5°：斜俯视（能看到棋子侧面与六边形纵深），按参考截图棋盘剪影拟合（宽高误差 <0.3%）。
##   - DIST_DEFAULT 17.9：棋盘占屏宽约 70%、高约 51%，上下给 HUD 留边。
##   - TARGET_DEFAULT (2.80, 0, 3.08)：目标点沿中轴偏右前 → 棋盘整体略偏左、略偏上，给右侧卡牌与底部名签让位。
const PITCH_DEG := 30.5
const PITCH_MIN := 22.0         # 最低（接近平视）
const PITCH_MAX := 85.0         # 最高（接近正俯视）
const PITCH_STEP := 6.0         # Z / X 每次调整角
const DRAG_PITCH_DEG_PER_PX := 0.18
const DIST_DEFAULT := 17.9
const DIST_MIN := 4.0
const DIST_MAX := 34.0
const YAW_DEFAULT := 30.0
const TARGET_DEFAULT := Vector3(2.80, 0.0, 3.08)
const PAN_LIMIT := 9.5          # 目标点水平活动半径（世界单位，棋盘半径约 10）
const ZOOM_STEP := 0.88         # 滚轮每一格缩放比例
const ROTATE_STEP := 30.0       # Q / E 每次旋转角
const DRAG_ROTATE_DEG_PER_PX := 0.22   # 左键拖动旋转：每像素约 0.22°（拖 ~136px = 一次 Q/E）
const SMOOTH := 12.0            # 阻尼速度（越大越跟手；指数平滑，帧率无关）
const DRAG_THRESHOLD := 6.0     # 右键拖动超过这么多像素才算平移，否则算一次右键点击

var camera: Camera3D
var target := TARGET_DEFAULT
var target_desired := TARGET_DEFAULT
var yaw := YAW_DEFAULT
var yaw_desired := YAW_DEFAULT
var pitch := PITCH_DEG
var pitch_desired := PITCH_DEG
var dist := DIST_DEFAULT
var dist_desired := DIST_DEFAULT
## 键盘平移是否生效（标题画面不响应 WASD）。
var keys_enabled := true

var _drag_btn := MOUSE_BUTTON_NONE
var _drag_moved := 0.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = FOV
	camera.current = true
	add_child(camera)
	apply()


## 把当前（已阻尼到位的）目标点/偏航/距离写成相机变换。
## 相机 = 目标点 + 球面方向 * 距离；俯仰限幅在 PITCH_MIN~PITCH_MAX。
func apply() -> void:
	if camera == null:
		return
	var y := deg_to_rad(yaw)
	var p := deg_to_rad(pitch)
	var dir := Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p))
	camera.position = target + dir * dist
	camera.look_at(target, Vector3.UP)


## 每帧：键盘平移 + 向目标值做指数阻尼。
func _process(delta: float) -> void:
	_keys_pan(delta)
	if camera == null:
		return
	var k: float = 1.0 - exp(-SMOOTH * delta)
	var dirty := false
	if not target.is_equal_approx(target_desired):
		target = target.lerp(target_desired, k)
		dirty = true
	var dyaw: float = wrapf(yaw_desired - yaw, -180.0, 180.0)
	if absf(dyaw) > 0.02:
		yaw = wrapf(yaw + dyaw * k, -180.0, 180.0)
		dirty = true
	if absf(pitch - pitch_desired) > 0.02:
		pitch = lerpf(pitch, pitch_desired, k)
		dirty = true
	if absf(dist - dist_desired) > 0.02:
		dist = lerpf(dist, dist_desired, k)
		dirty = true
	if dirty:
		apply()


## 屏幕等大补偿系数：世界尺寸 = 基准 × (镜头距离 / 默认距离)，夹在 [lo, hi]。
func scale_k(lo: float = 0.35, hi: float = 2.2) -> float:
	return clampf(dist / DIST_DEFAULT, lo, hi)


## 键盘平移：WASD / 方向键，方向按当前镜头朝向换算（旋转了 90° 后 W 仍然是「屏幕上方」）。
func _keys_pan(delta: float) -> void:
	if not keys_enabled:
		return
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y += 1.0
	if v == Vector2.ZERO:
		return
	var yw := deg_to_rad(yaw_desired)
	var fwd := Vector3(-sin(yw), 0.0, -cos(yw))      # 屏幕上方 = 镜头朝向的水平投影
	var right := Vector3(cos(yw), 0.0, -sin(yw))
	var speed: float = 13.0 * (dist_desired / DIST_DEFAULT)   # 拉远时走得更快
	target_desired += (right * v.x - fwd * v.y) * speed * delta
	_clamp_target()


func _clamp_target() -> void:
	var flat := Vector2(target_desired.x, target_desired.z)
	if flat.length() > PAN_LIMIT:
		flat = flat.normalized() * PAN_LIMIT
	target_desired.x = flat.x
	target_desired.z = flat.y


func zoom(factor: float) -> void:
	dist_desired = clampf(dist_desired * factor, DIST_MIN, DIST_MAX)


## 滚轮一格：向上拉近、向下拉远。
func wheel(up: bool) -> void:
	zoom(ZOOM_STEP if up else 1.0 / ZOOM_STEP)


## 触控板双指上下滑动缩放：上滑（delta_y>0，底部→顶部）拉近、下滑拉远。
## 实测 Godot 的 PanGesture delta.y 在 macOS 上「向上划」为正值，与滚轮相反，故取负号对齐滚轮方向。
func zoom_by_pan(delta_y: float) -> void:
	var f := pow(1.0 / ZOOM_STEP, -delta_y * 0.05)
	dist_desired = clampf(dist_desired * f, DIST_MIN, DIST_MAX)


## 键盘缩放：closer=true 拉近一步，false 拉远一步（C / V 键）。
func zoom_step(closer: bool) -> void:
	zoom(ZOOM_STEP if closer else 1.0 / ZOOM_STEP)


## 键盘持续缩放（按住 C / V 每帧调用）：closer=true 拉近、false 拉远；速度约每秒 10 步。
func zoom_continuous(closer: bool, delta: float) -> void:
	var f := pow(ZOOM_STEP, delta * 10.0)
	if not closer:
		f = 1.0 / f
	dist_desired = clampf(dist_desired * f, DIST_MIN, DIST_MAX)


func rotate_by(step_deg: float) -> void:
	yaw_desired = wrapf(yaw_desired + step_deg, -180.0, 180.0)


## 左键按住拖动旋转：水平位移转偏航（往右拖 = E 键方向，往左拖 = Q 方向），
## 垂直位移调俯仰（往下拖 = 抬高视角更俯视，往上拖 = 压低更平视）。
func rotate_drag(rel_x: float, rel_y: float = 0.0) -> void:
	yaw_desired = wrapf(yaw_desired + rel_x * DRAG_ROTATE_DEG_PER_PX, -180.0, 180.0)
	tilt_by(rel_y * DRAG_PITCH_DEG_PER_PX)


## 调整俯仰（正 = 更俯视）。
func tilt_by(deg: float) -> void:
	pitch_desired = clampf(pitch_desired + deg, PITCH_MIN, PITCH_MAX)


## 把镜头目标点移到某一格（地面平面 y=0）。
func focus_cell(cell: Vector2i) -> void:
	var w := HexLayout.axial_to_world(cell)
	target_desired = Vector3(w.x, 0.0, w.z)
	_clamp_target()


## 回棋盘默认目标点（不改缩放与旋转）。
func focus_default() -> void:
	target_desired = TARGET_DEFAULT
	_clamp_target()


## 立即切到指定视角（不经阻尼）。教程小棋盘等特殊场景用。
func snap_to(tgt: Vector3, d: float, p: float = PITCH_DEG, y: float = YAW_DEFAULT) -> void:
	target = tgt
	target_desired = tgt
	dist = d
	dist_desired = d
	pitch = p
	pitch_desired = p
	yaw = y
	yaw_desired = y
	apply()


## R：视角复位（回默认朝向、俯仰、距离与目标点）。
func reset() -> void:
	target_desired = TARGET_DEFAULT
	yaw_desired = YAW_DEFAULT
	pitch_desired = PITCH_DEG
	dist_desired = DIST_DEFAULT


## 拖动平移：把像素位移换算成地面位移（随相机距离缩放），方向与「拖地图」一致。
func pan_drag(rel: Vector2) -> void:
	if camera == null:
		return
	var vp_h: float = get_viewport().get_visible_rect().size.y
	if vp_h <= 0.0:
		return
	var units_per_px: float = 2.0 * dist * tan(deg_to_rad(camera.fov * 0.5)) / vp_h
	var b: Basis = camera.global_transform.basis
	var right := Vector3(b.x.x, 0.0, b.x.z).normalized()
	var fwd := Vector3(-b.z.x, 0.0, -b.z.z).normalized()
	target_desired -= right * rel.x * units_per_px    # 向右拖 → 画面跟着手走 → 目标点左移
	target_desired += fwd * rel.y * units_per_px      # 向下拖 → 目标点往远处走
	_clamp_target()


## 右键 / 中键的按下与松开。返回 true 表示「这次松开算一次右键点击」（位移没超过阈值），
## 由主场景决定点击做什么（取消 / 取消选中）；拖动则在 on_motion 里平移。
func on_drag_button(button: int, pressed: bool) -> bool:
	if pressed:
		_drag_btn = button
		_drag_moved = 0.0
		return false
	if _drag_btn != button:
		return false
	_drag_btn = MOUSE_BUTTON_NONE
	return button == MOUSE_BUTTON_RIGHT and _drag_moved < DRAG_THRESHOLD


## 鼠标移动。正在拖动时平移并返回 true（主场景就别再做悬停检测）。
func on_motion(rel: Vector2) -> bool:
	if _drag_btn == MOUSE_BUTTON_NONE:
		return false
	_drag_moved += rel.length()
	if _drag_moved >= DRAG_THRESHOLD:
		pan_drag(rel)
	return true
