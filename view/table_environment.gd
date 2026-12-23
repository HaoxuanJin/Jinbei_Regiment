class_name TableEnvironment
extends Node3D
## 窑洞指挥桌：木桌、窑洞拱壁、马灯暖光（闪烁）、桌面道具、WorldEnvironment。

var _lamp_light: OmniLight3D
var _lamp_flame: MeshInstance3D
var _t: float = 0.0
var _noise: FastNoiseLite = FastNoiseLite.new()
var lamp_energy: float = 5.0


func build(center: Vector3, extent: Vector3) -> void:
	var tw: float = extent.x + 9.0
	var td: float = extent.z + 8.0
	_build_world_env()
	_build_table(center, tw, td)
	_build_cave(center, tw, td)
	_build_lamp(center + Vector3(-tw * 0.5 + 1.6, 0, -td * 0.5 + 1.6))
	_build_props(center, tw, td)
	# 主照明：暖金桌灯聚光 + 柔和阴影（避免过曝，保留窑洞氛围与立体感）
	var key: SpotLight3D = SpotLight3D.new()
	key.light_color = Color(1.0, 0.85, 0.62)
	key.light_energy = 6.2
	key.spot_range = 42.0
	key.spot_angle = 50.0
	key.spot_attenuation = 0.65
	key.shadow_enabled = true
	key.shadow_blur = 1.6
	key.position = center + Vector3(1.5, 16.5, 6.5)
	add_child(key)
	key.look_at(center, Vector3.UP)
	# 冷灰天光补光（拉出棋子轮廓与地形高低差层次）
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.light_color = Color(0.56, 0.68, 0.86)
	fill.light_energy = 0.30
	fill.rotation_degrees = Vector3(-52, 42, 0)
	add_child(fill)
	# 柔和背轮廓光（让微缩兵棋顶部与肩线立体突出）
	var rim: DirectionalLight3D = DirectionalLight3D.new()
	rim.light_color = Color(1.0, 0.78, 0.50)
	rim.light_energy = 0.22
	rim.rotation_degrees = Vector3(-34, -155, 0)
	add_child(rim)


func _build_world_env() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.028, 0.020, 0.014)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.34, 0.26)
	env.ambient_light_energy = 0.38
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.86
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.25
	env.ssao_enabled = true
	env.ssao_radius = 0.85
	env.ssao_intensity = 1.8
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.02
	env.adjustment_contrast = 1.08
	env.fog_enabled = false
	we.environment = env
	add_child(we)


func _wood_material(base: Color, grain_scale: Vector3) -> StandardMaterial3D:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_PERLIN
	noise.frequency = 0.02
	noise.fractal_octaves = 3
	var tex: NoiseTexture2D = NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.width = 512
	tex.height = 512
	var grad: Gradient = Gradient.new()
	grad.set_color(0, base.darkened(0.35))
	grad.set_color(1, base.lightened(0.12))
	grad.add_point(0.5, base)
	tex.color_ramp = grad
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 0.62
	m.uv1_scale = grain_scale
	m.uv1_triplanar = true
	return m


func _build_table(center: Vector3, tw: float, td: float) -> void:
	var top: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(tw, 0.6, td)
	top.mesh = bm
	top.material_override = _wood_material(Color(0.33, 0.20, 0.11), Vector3(0.08, 0.08, 0.9))
	top.position = center + Vector3(0, -0.38, 0)
	add_child(top)
	# 桌沿厚边
	var edge_m: StandardMaterial3D = _wood_material(Color(0.25, 0.14, 0.07), Vector3(0.9, 0.1, 0.1))
	for sz: float in [-1.0, 1.0]:
		var e: MeshInstance3D = MeshInstance3D.new()
		var eb: BoxMesh = BoxMesh.new()
		eb.size = Vector3(tw + 0.6, 0.8, 0.4)
		e.mesh = eb
		e.material_override = edge_m
		e.position = center + Vector3(0, -0.45, sz * (td * 0.5 + 0.2))
		add_child(e)
	for sx: float in [-1.0, 1.0]:
		var e2: MeshInstance3D = MeshInstance3D.new()
		var eb2: BoxMesh = BoxMesh.new()
		eb2.size = Vector3(0.4, 0.8, td)
		e2.mesh = eb2
		e2.material_override = edge_m
		e2.position = center + Vector3(sx * (tw * 0.5 + 0.2), -0.45, 0)
		add_child(e2)
	# 地面
	var floor_mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(160, 160)
	floor_mi.mesh = pm
	floor_mi.material_override = MeshKit.color_material(Color(0.16, 0.11, 0.07), 1.0)
	floor_mi.position = center + Vector3(0, -6.0, 0)
	add_child(floor_mi)


func _build_cave(center: Vector3, tw: float, td: float) -> void:
	# 窑洞拱顶：半圆柱内壁（黄土），后墙 + 拱门轮廓
	var loess: Color = Color(0.36, 0.27, 0.18)
	var kit: MeshKit = MeshKit.new()
	var r: float = maxf(tw, td) * 0.75 + 4.0
	var length: float = td + 34.0
	var seg: int = 22
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var rows: int = 10
	for i: int in seg:
		var a0: float = PI * float(i) / float(seg)
		var a1: float = PI * float(i + 1) / float(seg)
		for j: int in rows:
			var z0: float = -length * 0.5 + length * float(j) / float(rows)
			var z1: float = -length * 0.5 + length * float(j + 1) / float(rows)
			var p00: Vector3 = Vector3(cos(a0) * r, sin(a0) * r - 6.0, z0)
			var p10: Vector3 = Vector3(cos(a1) * r, sin(a1) * r - 6.0, z0)
			var p01: Vector3 = Vector3(cos(a0) * r, sin(a0) * r - 6.0, z1)
			var p11: Vector3 = Vector3(cos(a1) * r, sin(a1) * r - 6.0, z1)
			var inward: Vector3 = -Vector3(cos((a0 + a1) * 0.5), sin((a0 + a1) * 0.5), 0)
			kit.add_quad(p00, p10, p11, p01, MeshKit.jitter(loess, rng, 0.04), inward)
	# 后墙（北面），带木窗格
	var back_z: float = -length * 0.5
	for i: int in seg:
		var a0b: float = PI * float(i) / float(seg)
		var a1b: float = PI * float(i + 1) / float(seg)
		var c0: Vector3 = Vector3(0, -6.0, back_z)
		kit.add_tri(c0, Vector3(cos(a0b) * r, sin(a0b) * r - 6.0, back_z), Vector3(cos(a1b) * r, sin(a1b) * r - 6.0, back_z), loess.darkened(0.15), Vector3.BACK)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	var m: StandardMaterial3D = MeshKit.vertex_material(1.0)
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.frequency = 0.05
	noise.fractal_octaves = 4
	var tex: NoiseTexture2D = NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.as_normal_map = false
	var grad: Gradient = Gradient.new()
	grad.set_color(0, Color(0.6, 0.6, 0.6))
	grad.set_color(1, Color(1, 1, 1))
	tex.color_ramp = grad
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.15, 0.15, 0.15)
	mi.material_override = m
	mi.position = Vector3(center.x, 0, center.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	# 后墙木窗棂（剪影）
	var win: MeshKit = MeshKit.new()
	var wood: Color = Color(0.2, 0.12, 0.06)
	var wz: float = back_z + 0.2
	for k: int in 7:
		var x: float = -3.0 + float(k)
		win.add_box(Vector3(x, 6.0, wz), Vector3(0.12, 6.0, 0.12), wood)
	for k2: int in 6:
		win.add_box(Vector3(0, 3.0 + float(k2) * 1.2, wz), Vector3(6.2, 0.12, 0.12), wood)
	var paper: MeshInstance3D = MeshInstance3D.new()
	var pbm: BoxMesh = BoxMesh.new()
	pbm.size = Vector3(6.0, 6.0, 0.05)
	paper.mesh = pbm
	paper.material_override = MeshKit.emissive_material(Color(0.55, 0.42, 0.28), 0.35)
	paper.position = Vector3(center.x, 6.0, center.z + back_z + 0.1)
	add_child(paper)
	var wmi: MeshInstance3D = MeshInstance3D.new()
	wmi.mesh = win.commit()
	wmi.material_override = MeshKit.vertex_material(0.8)
	wmi.position = Vector3(center.x, 0, center.z)
	add_child(wmi)
	# 墙上地图挂毯 / 标语布（无文字版权问题）
	var banner: MeshInstance3D = MeshInstance3D.new()
	var bb: BoxMesh = BoxMesh.new()
	bb.size = Vector3(4.0, 1.2, 0.04)
	banner.mesh = bb
	banner.material_override = MeshKit.color_material(Color(0.55, 0.1, 0.08), 0.95)
	banner.position = Vector3(center.x, 10.2, center.z + back_z + 0.25)
	add_child(banner)
	var bl: Label3D = Label3D.new()
	bl.text = "坚持敌后抗战"
	bl.font_size = 120
	bl.pixel_size = 0.006
	bl.modulate = Color(0.95, 0.85, 0.55)
	bl.position = Vector3(center.x, 10.2, center.z + back_z + 0.28)
	add_child(bl)


func _build_lamp(p: Vector3) -> void:
	var kit: MeshKit = MeshKit.new()
	var brass: Color = Color(0.55, 0.40, 0.18)
	kit.add_prism(Vector3(0, 0, 0), 0.42, 0.12, 12, brass, brass.darkened(0.2))
	kit.add_prism(Vector3(0, 0.12, 0), 0.36, 0.28, 12, brass.darkened(0.1), brass.darkened(0.25))
	kit.add_prism(Vector3(0, 1.08, 0), 0.32, 0.1, 12, brass, brass.darkened(0.2))
	kit.add_prism(Vector3(0, 1.18, 0), 0.18, 0.18, 10, brass.darkened(0.1), brass.darkened(0.3))
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0 + 0.4
		var o: Vector3 = Vector3(cos(a), 0, sin(a)) * 0.37
		kit.add_cylinder(o + Vector3(0, 0.38, 0), o + Vector3(0, 1.1, 0), 0.025, 5, Color(0.25, 0.25, 0.25))
	kit.add_cylinder(Vector3(-0.2, 1.35, 0), Vector3(0.2, 1.35, 0), 0.02, 5, Color(0.25, 0.25, 0.25))
	var body: MeshInstance3D = MeshInstance3D.new()
	body.mesh = kit.commit()
	var bm: StandardMaterial3D = MeshKit.vertex_material(0.35)
	bm.metallic = 0.6
	body.material_override = bm
	body.position = p
	add_child(body)
	var glass: MeshInstance3D = MeshInstance3D.new()
	var gm: SphereMesh = SphereMesh.new()
	gm.radius = 0.34
	gm.height = 0.8
	glass.mesh = gm
	var gmat: StandardMaterial3D = StandardMaterial3D.new()
	gmat.albedo_color = Color(1.0, 0.78, 0.45, 0.35)
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.emission_enabled = true
	gmat.emission = Color(1.0, 0.6, 0.25)
	gmat.emission_energy_multiplier = 1.2
	gmat.roughness = 0.1
	glass.material_override = gmat
	glass.position = p + Vector3(0, 0.74, 0)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glass)
	_lamp_flame = MeshInstance3D.new()
	var fm: SphereMesh = SphereMesh.new()
	fm.radius = 0.07
	fm.height = 0.22
	_lamp_flame.mesh = fm
	_lamp_flame.material_override = MeshKit.emissive_material(Color(1.0, 0.7, 0.3), 8.0)
	_lamp_flame.position = p + Vector3(0, 0.72, 0)
	_lamp_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lamp_flame)
	_lamp_light = OmniLight3D.new()
	_lamp_light.light_color = Color(1.0, 0.66, 0.34)
	_lamp_light.light_energy = lamp_energy
	_lamp_light.omni_range = 26.0
	_lamp_light.omni_attenuation = 1.2
	_lamp_light.shadow_enabled = true
	_lamp_light.position = p + Vector3(0, 0.9, 0)
	add_child(_lamp_light)


func _build_props(center: Vector3, tw: float, td: float) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 11
	var kit: MeshKit = MeshKit.new()
	# 右后方：电台箱
	var rp: Vector3 = center + Vector3(tw * 0.5 - 2.0, 0, -td * 0.5 + 1.6)
	kit.add_box(rp + Vector3(0, 0.45, 0), Vector3(2.0, 0.9, 1.2), Color(0.25, 0.27, 0.2))
	kit.add_box(rp + Vector3(0, 0.62, 0.61), Vector3(1.6, 0.4, 0.02), Color(0.12, 0.12, 0.1))
	for i: int in 4:
		kit.add_cylinder(rp + Vector3(-0.6 + 0.4 * float(i), 0.25, 0.6), rp + Vector3(-0.6 + 0.4 * float(i), 0.25, 0.68), 0.09, 8, Color(0.1, 0.1, 0.1), Color(0.7, 0.6, 0.4))
	kit.add_cylinder(rp + Vector3(0.8, 0.9, -0.3), rp + Vector3(1.1, 3.0, -0.4), 0.02, 4, Color(0.4, 0.4, 0.4))
	# 左前方：文件夹与纸张
	var lp: Vector3 = center + Vector3(-tw * 0.5 + 2.2, 0, td * 0.5 - 2.2)
	kit.add_box(lp + Vector3(0, 0.03, 0), Vector3(1.8, 0.05, 2.4), Color(0.45, 0.32, 0.18), 0.15)
	for k: int in 4:
		kit.add_box(lp + Vector3(rng.randf_range(-0.2, 0.2), 0.07 + 0.01 * float(k), rng.randf_range(-0.2, 0.2)), Vector3(1.4, 0.008, 1.9), Color(0.86, 0.82, 0.70).darkened(0.04 * float(k)), 0.15 + rng.randf_range(-0.2, 0.2))
	# 铅笔
	kit.add_cylinder(lp + Vector3(0.9, 0.06, -0.8), lp + Vector3(1.6, 0.06, -0.4), 0.03, 6, Color(0.75, 0.6, 0.15))
	kit.add_cylinder(lp + Vector3(0.9, 0.06, -0.6), lp + Vector3(1.5, 0.06, -0.1), 0.03, 6, Color(0.2, 0.4, 0.25))
	# 右前方：搪瓷缸 + 弹药箱
	var mp: Vector3 = center + Vector3(tw * 0.5 - 1.6, 0, td * 0.5 - 1.8)
	kit.add_prism(mp, 0.28, 0.5, 14, Color(0.85, 0.85, 0.80), Color(0.88, 0.87, 0.82))
	kit.add_prism(mp + Vector3(0, 0.5, 0), 0.24, 0.01, 14, Color(0.25, 0.15, 0.08), Color(0.2, 0.15, 0.1))
	kit.add_box(mp + Vector3(0, 0.22, 0.28), Vector3(0.18, 0.12, 0.06), Color(0.7, 0.1, 0.08))
	kit.add_box(mp + Vector3(-1.4, 0.35, 0.3), Vector3(1.4, 0.7, 0.9), Color(0.36, 0.38, 0.24), 0.2)
	# 左后：骰盘用的毛毡托盘（装饰）与指南针
	var cp: Vector3 = center + Vector3(-tw * 0.5 + 1.4, 0, 0.0)
	kit.add_prism(cp, 0.5, 0.08, 16, Color(0.55, 0.42, 0.2), Color(0.45, 0.32, 0.15))
	kit.add_prism(cp + Vector3(0, 0.08, 0), 0.42, 0.01, 16, Color(0.85, 0.82, 0.7), Color(0.8, 0.8, 0.7))
	kit.add_box(cp + Vector3(0, 0.1, 0), Vector3(0.05, 0.01, 0.7), Color(0.7, 0.1, 0.08), 0.5)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = MeshKit.vertex_material(0.55)
	add_child(mi)


func _process(delta: float) -> void:
	_t += delta
	if _lamp_light:
		var n: float = _noise.get_noise_1d(_t * 60.0)
		_lamp_light.light_energy = lamp_energy * (0.9 + 0.12 * n)
		_lamp_flame.scale = Vector3(1.0, 1.0 + 0.15 * n, 1.0)
