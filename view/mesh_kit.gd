class_name MeshKit
extends RefCounted
## 程序化低多边形网格小工具：平面着色三角形 + 顶点色。
## Godot 以顺时针为正面；add_tri 会依据期望朝向自动调整绕序。

var st: SurfaceTool = SurfaceTool.new()
## 后续所有图元都会先经过此变换（用于旋转的轮子、倾斜的枪管等）
var xf: Transform3D = Transform3D.IDENTITY


func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


func add_tri(a: Vector3, b: Vector3, c: Vector3, col: Color, outward: Vector3 = Vector3.ZERO) -> void:
	if xf != Transform3D.IDENTITY:
		a = xf * a
		b = xf * b
		c = xf * c
		outward = xf.basis * outward
	var n_ccw: Vector3 = (b - a).cross(c - a)
	if n_ccw.length_squared() < 1e-12:
		return
	var front: Vector3 = -n_ccw
	if outward != Vector3.ZERO and front.dot(outward) < 0.0:
		var t: Vector3 = b
		b = c
		c = t
		front = -front
	var n: Vector3 = front.normalized()
	for v: Vector3 in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.set_uv(Vector2(v.x, v.z))
		st.add_vertex(v)


func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, outward: Vector3 = Vector3.ZERO) -> void:
	add_tri(a, b, c, col, outward)
	add_tri(a, c, d, col, outward)


## 带厚度的 n 边棱柱（用于盒子/屋顶等），中心在 base_center，自底向上 height。
func add_prism(base_center: Vector3, radius: float, height: float, sides: int, col_top: Color, col_side: Color, rot: float = 0.0) -> void:
	var top: Array[Vector3] = []
	var bot: Array[Vector3] = []
	for i: int in sides:
		var a: float = rot + TAU * float(i) / float(sides)
		var off: Vector3 = Vector3(cos(a) * radius, 0.0, sin(a) * radius)
		bot.append(base_center + off)
		top.append(base_center + off + Vector3(0, height, 0))
	var tc: Vector3 = base_center + Vector3(0, height, 0)
	for i: int in sides:
		var j: int = (i + 1) % sides
		add_tri(tc, top[i], top[j], col_top, Vector3.UP)
		var mid: Vector3 = (bot[i] + bot[j]) * 0.5 - base_center
		add_quad(bot[i], bot[j], top[j], top[i], col_side, mid)


func add_box(center: Vector3, size: Vector3, col: Color, yaw: float = 0.0, col_top: Color = Color(0, 0, 0, 0)) -> void:
	var b: Basis = Basis(Vector3.UP, yaw)
	var h: Vector3 = size * 0.5
	var p: Array[Vector3] = []
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				p.append(center + b * Vector3(sx * h.x, sy * h.y, sz * h.z))
	# index = ix*4 + iy*2 + iz
	var top_c: Color = col if col_top.a == 0.0 else col_top
	var side_dark: Color = col.darkened(0.12)
	add_quad(p[2], p[3], p[7], p[6], top_c, b * Vector3.UP)
	add_quad(p[0], p[4], p[5], p[1], col.darkened(0.3), b * Vector3.DOWN)
	add_quad(p[4], p[6], p[7], p[5], col, b * Vector3.RIGHT)
	add_quad(p[0], p[1], p[3], p[2], side_dark, b * Vector3.LEFT)
	add_quad(p[1], p[5], p[7], p[3], col, b * Vector3.BACK)
	add_quad(p[0], p[2], p[6], p[4], side_dark, b * Vector3.FORWARD)


## 以 from→to 为轴的圆柱（轮子、枪管）
func add_cylinder(from: Vector3, to: Vector3, radius: float, sides: int, col: Color, col_cap: Color = Color(0, 0, 0, 0)) -> void:
	var axis: Vector3 = to - from
	var axis_len: float = axis.length()
	if axis_len < 1e-5:
		return
	var y: Vector3 = axis / axis_len
	var x: Vector3 = y.cross(Vector3.FORWARD) if absf(y.dot(Vector3.FORWARD)) < 0.9 else y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z: Vector3 = x.cross(y).normalized()
	var saved: Transform3D = xf
	xf = saved * Transform3D(Basis(x, y, z), from)
	add_prism(Vector3.ZERO, radius, axis_len, sides, col if col_cap.a == 0.0 else col_cap, col)
	# 底面
	var bc: Array[Vector3] = []
	for i: int in sides:
		var a: float = TAU * float(i) / float(sides)
		bc.append(Vector3(cos(a) * radius, 0.0, sin(a) * radius))
	for i: int in sides:
		add_tri(Vector3.ZERO, bc[i], bc[(i + 1) % sides], col if col_cap.a == 0.0 else col_cap, Vector3.DOWN)
	xf = saved


## 低多边形球（头部等）
func add_ball(center: Vector3, radius: float, col: Color) -> void:
	var top: Vector3 = center + Vector3(0, radius, 0)
	var bot: Vector3 = center - Vector3(0, radius, 0)
	var ring: Array[Vector3] = []
	for i: int in 6:
		var a: float = TAU * float(i) / 6.0
		ring.append(center + Vector3(cos(a) * radius, 0, sin(a) * radius))
	for i: int in 6:
		var j: int = (i + 1) % 6
		var mid: Vector3 = (ring[i] + ring[j]) * 0.5 - center
		add_tri(top, ring[i], ring[j], col, mid + Vector3.UP * 0.5)
		add_tri(bot, ring[j], ring[i], col.darkened(0.15), mid - Vector3.UP * 0.5)


func commit() -> ArrayMesh:
	return st.commit()


static func vertex_material(roughness: float = 0.92) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = roughness
	return m


static func color_material(col: Color, roughness: float = 0.8, metallic: float = 0.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = roughness
	m.metallic = metallic
	return m


static func unshaded_material(col: Color, no_depth: bool = false) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	if col.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = no_depth
	return m


static func emissive_material(col: Color, energy: float = 2.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	if col.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func jitter(col: Color, rng: RandomNumberGenerator, amount: float) -> Color:
	var k: float = rng.randf_range(-amount, amount)
	return Color(clampf(col.r + k, 0, 1), clampf(col.g + k, 0, 1), clampf(col.b + k * 0.8, 0, 1), col.a)
