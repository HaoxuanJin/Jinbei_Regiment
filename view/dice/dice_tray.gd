class_name DiceTray
extends SubViewportContainer
## 3D 骰盘：毛毡托盘里两颗骰子落桌弹跳，确定性地停在 sim 预掷的点数（可加速/跳过）。

signal roll_finished

const FACE_NORMALS: Dictionary = {
	1: Vector3.UP, 6: Vector3.DOWN, 2: Vector3.RIGHT, 5: Vector3.LEFT, 3: Vector3.BACK, 4: Vector3.FORWARD,
}

var viewport: SubViewport
var dice: Array[MeshInstance3D] = []
var rolling: bool = false
var _u: float = 1.0
var _duration: float = 1.5
var _starts: Array[Vector3] = []
var _ends: Array[Vector3] = []
var _final: Array[Basis] = []
var _axes: Array[Vector3] = []
var _spins: Array[float] = []
var _bounce_marks: Array[float] = [0.3, 0.55, 0.72, 0.84]
var _next_mark: int = 0
var _roll_count: int = 0
var result_label: Label
var _tray_light: OmniLight3D


func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = false
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.size = Vector2i(360, 170)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	_build_scene()
	result_label = Label.new()
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	result_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	result_label.offset_bottom = -4
	result_label.add_theme_font_size_override("font_size", 18)
	result_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	result_label.add_theme_constant_override("outline_size", 6)
	result_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(result_label)
	show_idle()


func _build_scene() -> void:
	var root: Node3D = Node3D.new()
	viewport.add_child(root)
	var env: WorldEnvironment = WorldEnvironment.new()
	var e: Environment = Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.06, 0.045, 0.03)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.42, 0.32)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var cam: Camera3D = Camera3D.new()
	cam.fov = 38.0
	root.add_child(cam)
	cam.position = Vector3(0, 6.2, 3.4)
	cam.look_at(Vector3(0, 0, 0.1), Vector3.UP)
	cam.current = true
	_tray_light = OmniLight3D.new()
	_tray_light.light_color = Color(1.0, 0.78, 0.5)
	_tray_light.light_energy = 2.2
	_tray_light.omni_range = 14.0
	_tray_light.shadow_enabled = true
	_tray_light.position = Vector3(-2.5, 4.5, 1.0)
	root.add_child(_tray_light)
	var dl: DirectionalLight3D = DirectionalLight3D.new()
	dl.light_energy = 0.5
	dl.rotation_degrees = Vector3(-70, -20, 0)
	root.add_child(dl)
	# 毛毡托盘 + 木框
	var kit: MeshKit = MeshKit.new()
	var felt: Color = Color(0.18, 0.30, 0.20)
	kit.add_box(Vector3(0, -0.05, 0), Vector3(9.0, 0.1, 5.0), felt)
	var wood: Color = Color(0.36, 0.22, 0.11)
	kit.add_box(Vector3(0, 0.15, -2.6), Vector3(9.4, 0.5, 0.2), wood)
	kit.add_box(Vector3(0, 0.15, 2.6), Vector3(9.4, 0.5, 0.2), wood)
	kit.add_box(Vector3(-4.6, 0.15, 0), Vector3(0.2, 0.5, 5.0), wood)
	kit.add_box(Vector3(4.6, 0.15, 0), Vector3(0.2, 0.5, 5.0), wood)
	var tray: MeshInstance3D = MeshInstance3D.new()
	tray.mesh = kit.commit()
	tray.material_override = MeshKit.vertex_material(0.95)
	root.add_child(tray)
	var die_mesh: ArrayMesh = _build_die_mesh()
	for i: int in 2:
		var d: MeshInstance3D = MeshInstance3D.new()
		d.mesh = die_mesh
		var m: StandardMaterial3D = MeshKit.vertex_material(0.35)
		d.material_override = m
		root.add_child(d)
		dice.append(d)
		_starts.append(Vector3.ZERO)
		_ends.append(Vector3.ZERO)
		_final.append(Basis.IDENTITY)
		_axes.append(Vector3.UP)
		_spins.append(0.0)


func _build_die_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	var ivory: Color = Color(0.93, 0.90, 0.82)
	# 削角立方体：主体 + 倒角
	var s: float = 0.5
	var c: float = 0.42
	kit.add_box(Vector3.ZERO, Vector3(2 * c, 2 * s, 2 * c), ivory)
	kit.add_box(Vector3.ZERO, Vector3(2 * s, 2 * c, 2 * c), ivory)
	kit.add_box(Vector3.ZERO, Vector3(2 * c, 2 * c, 2 * s), ivory)
	var layouts: Dictionary = {
		1: [Vector2(0, 0)],
		2: [Vector2(-1, -1), Vector2(1, 1)],
		3: [Vector2(-1, -1), Vector2(0, 0), Vector2(1, 1)],
		4: [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)],
		5: [Vector2(-1, -1), Vector2(1, -1), Vector2(0, 0), Vector2(-1, 1), Vector2(1, 1)],
		6: [Vector2(-1, -1), Vector2(-1, 0), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 0), Vector2(1, 1)],
	}
	for v: int in FACE_NORMALS.keys():
		var n: Vector3 = FACE_NORMALS[v]
		var t1: Vector3 = Vector3.RIGHT if absf(n.x) < 0.5 else Vector3.BACK
		var t2: Vector3 = n.cross(t1).normalized()
		var col: Color = Color(0.75, 0.08, 0.06) if v == 1 or v == 4 else Color(0.1, 0.08, 0.07)
		var r: float = 0.13 if v == 1 else 0.075
		for uv: Vector2 in layouts[v]:
			var p: Vector3 = n * s + (t1 * uv.x + t2 * uv.y) * 0.24
			kit.add_cylinder(p - n * 0.01, p + n * 0.006, r, 8, col)
	return kit.commit()


func show_idle() -> void:
	_place_rest(Vector3(-0.9, 0.5, 0.1), _face_basis(5, 0.3), Vector3(0.9, 0.5, -0.1), _face_basis(1, -0.4))
	result_label.text = "骰盘待命"
	result_label.add_theme_color_override("font_color", Color(0.75, 0.7, 0.6))


func _place_rest(p1: Vector3, b1: Basis, p2: Vector3, b2: Basis) -> void:
	dice[0].position = p1
	dice[0].basis = b1
	dice[1].position = p2
	dice[1].basis = b2


func _face_basis(value: int, yaw: float) -> Basis:
	var n: Vector3 = FACE_NORMALS[value]
	var to_up: Basis
	if n == Vector3.UP:
		to_up = Basis.IDENTITY
	elif n == Vector3.DOWN:
		to_up = Basis(Vector3.RIGHT, PI)
	else:
		to_up = Basis(Quaternion(n, Vector3.UP))
	return Basis(Vector3.UP, yaw) * to_up


## 掷骰：d1/d2 为 sim 预掷结果；speed 为动画倍速。
func roll(d1: int, d2: int, speed: float = 1.0) -> void:
	_roll_count += 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = d1 * 7 + d2 * 13 + _roll_count * 101
	var vals: Array[int] = [clampi(d1, 1, 6), clampi(d2, 1, 6)]
	for i: int in 2:
		var side: float = -1.0 if i == 0 else 1.0
		_starts[i] = Vector3(-4.6 + rng.randf_range(-0.2, 0.2), 3.2, side * 0.7 + rng.randf_range(-0.3, 0.3))
		_ends[i] = Vector3(side * 0.95 + rng.randf_range(-0.15, 0.15), 0.5, rng.randf_range(-0.45, 0.45))
		_final[i] = _face_basis(vals[i], rng.randf_range(-0.5, 0.5))
		_axes[i] = Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.3, 0.3), 1.0).normalized()
		_spins[i] = TAU * float(rng.randi_range(3, 5)) + rng.randf_range(0, PI)
	_duration = 1.5 / maxf(speed, 0.1)
	_u = 0.0
	_next_mark = 0
	rolling = true
	result_label.text = ""
	Sfx.play(&"dice_throw")
	_update_dice()


func skip() -> void:
	if rolling:
		_u = 1.0


func set_result_text(t: String, col: Color) -> void:
	result_label.text = t
	result_label.add_theme_color_override("font_color", col)


func _process(delta: float) -> void:
	if not rolling:
		return
	_u = minf(1.0, _u + delta / _duration)
	while _next_mark < _bounce_marks.size() and _u >= _bounce_marks[_next_mark]:
		if _next_mark < 3:
			Sfx.play(&"dice")
		_next_mark += 1
	_update_dice()
	if _u >= 1.0:
		rolling = false
		roll_finished.emit()


func _height(u: float) -> float:
	if u < 0.3:
		var s: float = u / 0.3
		return 2.7 * (1.0 - s * s)
	var segs: Array[Vector3] = [Vector3(0.3, 0.55, 0.9), Vector3(0.55, 0.72, 0.35), Vector3(0.72, 0.84, 0.12)]
	for sg: Vector3 in segs:
		if u < sg.y:
			var k: float = (u - sg.x) / (sg.y - sg.x)
			return 4.0 * sg.z * k * (1.0 - k)
	return 0.0


func _update_dice() -> void:
	var h: float = _height(_u)
	var hk: float = 1.0 - pow(1.0 - minf(_u / 0.9, 1.0), 2.2)
	var rk: float = 1.0 - smoothstep(0.0, 0.88, _u)
	for i: int in 2:
		var p: Vector3 = _starts[i].lerp(_ends[i], hk)
		p.y = 0.5 + h
		dice[i].position = p
		dice[i].basis = Basis(_axes[i], _spins[i] * rk) * _final[i]
