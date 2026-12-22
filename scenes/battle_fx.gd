extends Node
## 战斗特效：棋子动画（滑动 / 冲刺 / 受击闪红 / 浮动伤害数字 / 淡出）与程序合成音效。
##
## 纯表现：只吃 main.gd 传来的节点和事件，不读也不改 `BattleState`。
## 音效全部由代码合成（AudioStreamWAV），不引入任何音频文件，也就没有素材授权问题。
## `animations = false` 时一切动画瞬间完成（无头测试 / 需要确定性截图时用）。

const SAMPLE_RATE := 22050
const POOL_SIZE := 6

var animations := true
## 静音同时作用于音效与背景音乐。背景音乐是「暂停」而不是停掉，取消静音后接着放。
var muted := false:
	set(v):
		muted = v
		if _music != null:
			_music.stream_paused = v
var volume_db := -8.0
## 背景音乐比音效轻得多：它是氛围，不能盖过命中 / 骰子的反馈。
var music_volume_db := -17.0

## 背景音乐（scripts/gen_bgm.py 合成）：曲名 -> 资源路径。
const MUSIC := {
	"title": "res://assets/audio/bgm_title.wav",
	"battle": "res://assets/audio/bgm_battle.wav",
}

var _streams: Dictionary = {}    # 音效名 -> AudioStreamWAV
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _hit_overlay: StandardMaterial3D
var _music: AudioStreamPlayer
var _music_name := ""
var _music_tween: Tween


func _ready() -> void:
	for i in POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.volume_db = volume_db
		add_child(p)
		_pool.append(p)
	_music = AudioStreamPlayer.new()
	_music.volume_db = -80.0
	add_child(_music)
	_build_sounds()
	_hit_overlay = StandardMaterial3D.new()
	_hit_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hit_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hit_overlay.albedo_color = Color(1.0, 0.18, 0.12, 0.0)


# ---------------------------------------------------------------- 音效

func play(sound: String) -> void:
	if muted or _pool.is_empty():
		return
	var s: AudioStreamWAV = _streams.get(sound)
	if s == null:
		return
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = s
	p.volume_db = volume_db
	p.play()


## 切换背景音乐。同一首正在放就什么都不做；换曲时旧曲淡出、新曲淡入。
func play_music(track: String, fade: float = 0.8) -> void:
	if not MUSIC.has(track):
		return
	if track == _music_name and _music.playing:
		return
	_music_name = track
	var stream: AudioStreamWAV = load(MUSIC[track])
	if stream == null:
		return
	# 循环点由合成脚本保证无缝（尾音已环绕叠回开头），这里只需整段循环
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = int(round(stream.get_length() * stream.mix_rate))
	_kill_music_tween()
	_music.stream = stream
	_music.stream_paused = muted
	_music.volume_db = -80.0 if (animations and fade > 0.0) else music_volume_db
	_music.play()
	if animations and fade > 0.0 and _music.is_inside_tree():
		_music_tween = create_tween()
		_music_tween.tween_property(_music, "volume_db", music_volume_db, fade)


## 音量滑条即时生效：正在播放的曲目立刻用新音量（不重启、不重新淡入）。
func apply_music_volume() -> void:
	if _music != null and _music.playing:
		_kill_music_tween()
		_music.volume_db = music_volume_db


## 淡出并停止背景音乐（结算时用，让胜负音效单独站出来）。
func stop_music(fade: float = 1.0) -> void:
	_music_name = ""
	_kill_music_tween()
	if not _music.playing:
		return
	if animations and fade > 0.0 and _music.is_inside_tree():
		_music_tween = create_tween()
		_music_tween.tween_property(_music, "volume_db", -80.0, fade)
		_music_tween.tween_callback(_music.stop)
	else:
		_music.stop()


func current_music() -> String:
	return _music_name if _music != null and _music.playing else ""


func _kill_music_tween() -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = null


## 放掉所有音频流引用（停音乐、清空播放池与合成缓存）。无头测试在退出前调用，
## 否则引擎会报「资源仍在使用」；正式运行退出时由引擎统一回收，不需要调。
func release() -> void:
	_music_name = ""
	_kill_music_tween()
	_music.stop()
	_music.stream = null
	for p in _pool:
		p.stop()
		p.stream = null
	_streams.clear()


func has_sound(sound: String) -> bool:
	return _streams.has(sound)


func sound_names() -> Array:
	var names: Array = _streams.keys()
	names.sort()
	return names


func _build_sounds() -> void:
	_streams["click"] = _make([_tone(880.0, 0.05, 0.35, 0.0, "square")])
	_streams["select"] = _make([_tone(660.0, 0.06, 0.4, 0.0, "sine"), _tone(990.0, 0.07, 0.35, 0.0, "sine")])
	_streams["move"] = _make([_tone(320.0, 0.14, 0.4, 180.0, "sine")])
	_streams["hit"] = _make([_noise(0.12, 0.7), _tone(180.0, 0.14, 0.6, -90.0, "square")])
	_streams["miss"] = _make([_tone(520.0, 0.12, 0.3, -260.0, "sine")])
	_streams["dice"] = _make([_noise(0.03, 0.5), _silence(0.04), _noise(0.03, 0.45), _silence(0.05), _noise(0.03, 0.4)])
	_streams["skill"] = _make([_tone(440.0, 0.09, 0.35, 0.0, "sine"), _tone(660.0, 0.09, 0.35, 0.0, "sine"), _tone(880.0, 0.16, 0.4, 0.0, "sine")])
	_streams["die"] = _make([_noise(0.1, 0.5), _tone(220.0, 0.35, 0.55, -170.0, "square")])
	_streams["turn"] = _make([_tone(587.0, 0.1, 0.35, 0.0, "sine"), _tone(784.0, 0.18, 0.35, 0.0, "sine")])
	_streams["win"] = _make([_tone(523.0, 0.12, 0.4, 0.0, "sine"), _tone(659.0, 0.12, 0.4, 0.0, "sine"),
			_tone(784.0, 0.12, 0.4, 0.0, "sine"), _tone(1047.0, 0.4, 0.45, 0.0, "sine")])
	_streams["lose"] = _make([_tone(392.0, 0.18, 0.4, 0.0, "sine"), _tone(330.0, 0.18, 0.4, 0.0, "sine"),
			_tone(262.0, 0.45, 0.45, -40.0, "sine")])
	_streams["error"] = _make([_tone(200.0, 0.1, 0.4, 0.0, "square"), _tone(160.0, 0.14, 0.4, 0.0, "square")])


## 16 位单声道样本 → AudioStreamWAV。parts 依次拼接。
func _make(parts: Array) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	for part in parts:
		samples.append_array(part)
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SAMPLE_RATE
	w.stereo = false
	w.data = bytes
	return w


## 一个音：起始频率 freq，sweep = 结束时相对起始的频率变化（Hz），
## 指数衰减包络，防爆音的 3ms 淡入。
func _tone(freq: float, dur: float, amp: float, sweep: float, wave: String) -> PackedFloat32Array:
	var n := int(dur * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(maxi(n, 1))
		phase += TAU * (freq + sweep * t) / float(SAMPLE_RATE)
		var s := sin(phase)
		if wave == "square":
			s = 1.0 if s >= 0.0 else -1.0
			s *= 0.6
		var env := exp(-3.0 * t) * minf(1.0, float(i) / (0.003 * SAMPLE_RATE))
		out[i] = s * amp * env
	return out


## 噪声爆音（命中 / 骰子）。固定种子，所以每次合成结果一致。
func _noise(dur: float, amp: float) -> PackedFloat32Array:
	var n := int(dur * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261216
	for i in n:
		var t := float(i) / float(maxi(n, 1))
		out[i] = rng.randf_range(-1.0, 1.0) * amp * exp(-5.0 * t)
	return out


func _silence(dur: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(dur * SAMPLE_RATE))
	return out


# ---------------------------------------------------------------- 动画

func _kill_tween(node: Node, key: StringName) -> void:
	if not node.has_meta(key):
		return
	var old: Variant = node.get_meta(key)
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	node.remove_meta(key)


## 滑到新位置（带一点跳起的弧线）。动画关闭时直接到位。
func slide(node: Node3D, to: Vector3, dur: float = 0.28) -> void:
	_kill_tween(node, &"_move_tw")
	if not animations or not node.is_inside_tree():
		node.position = to
		return
	var tw := node.create_tween()
	node.set_meta(&"_move_tw", tw)
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(node, "position:x", to.x, dur)
	tw.parallel().tween_property(node, "position:z", to.z, dur)
	# 竖直方向：上抬 0.25 再落回
	tw.parallel().tween_property(node, "position:y", to.y + 0.25, dur * 0.5)
	tw.tween_property(node, "position:y", to.y, dur * 0.5)


## 朝目标冲刺一小段再回到原位（攻击前摇）。
func lunge(node: Node3D, rest: Vector3, toward: Vector3, dur: float = 0.2) -> void:
	if not animations or not node.is_inside_tree():
		return
	_kill_tween(node, &"_move_tw")
	var dir := toward - rest
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	var peak := rest + dir.normalized() * minf(0.55, dir.length() * 0.45)
	var tw := node.create_tween()
	node.set_meta(&"_move_tw", tw)
	tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(node, "position", peak, dur * 0.4)
	tw.set_ease(Tween.EASE_IN)
	tw.tween_property(node, "position", rest, dur * 0.6)


## 受击：整个棋子闪红并抖动一下。
func hit_flash(node: Node3D, rest: Vector3) -> void:
	if not animations or not node.is_inside_tree():
		return
	for mi in _meshes(node):
		var m: MeshInstance3D = mi
		if m.name == "Base" or m.name == "Rim" or m.get_parent().name == "Plate":
			continue
		var mat := _hit_overlay.duplicate() as StandardMaterial3D
		m.material_overlay = mat
		var tw := m.create_tween()
		tw.tween_property(mat, "albedo_color:a", 0.65, 0.05)
		tw.tween_property(mat, "albedo_color:a", 0.0, 0.3)
		tw.tween_callback(func() -> void:
			if is_instance_valid(m):
				m.material_overlay = null)
	var shake := node.create_tween()
	for i in 3:
		shake.tween_property(node, "position:x", rest.x + (0.08 if i % 2 == 0 else -0.08), 0.04)
	shake.tween_property(node, "position:x", rest.x, 0.04)


## 阵亡：缩小 + 下沉后释放。节点已经从 `_pieces` 里摘掉，这里自己负责 queue_free。
func fade_out(node: Node3D) -> void:
	if not animations or not node.is_inside_tree():
		node.queue_free()
		return
	_kill_tween(node, &"_move_tw")
	var tw := node.create_tween().set_parallel(true)
	tw.tween_property(node, "scale", Vector3(0.05, 0.05, 0.05), 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(node, "position:y", node.position.y - 0.4, 0.4)
	tw.chain().tween_callback(node.queue_free)


## 世界里往上飘的数字（伤害 / 充能 / 未命中）。scale_k：随镜头距离补偿，保证屏幕大小稳定。
func float_text(parent: Node, pos: Vector3, text: String, color: Color, font: Font, scale_k: float = 1.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = font
	l.font_size = 64
	l.pixel_size = 0.0085 * scale_k
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.modulate = color
	l.outline_size = 18
	l.outline_modulate = Color(0, 0, 0, 0.95)
	l.render_priority = 10
	parent.add_child(l)
	l.position = pos + Vector3(0.0, 2.1, 0.0)
	if not animations or not l.is_inside_tree():
		l.queue_free()
		return
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y + 1.0, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.35).set_delay(0.6)
	tw.chain().tween_callback(l.queue_free)


func _meshes(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out
