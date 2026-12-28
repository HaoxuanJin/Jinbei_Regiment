class_name TableEnvironment
extends Node3D
## M3.6 电影级华北深秋明朗晴空 3D 战场光影环境（Headquarters: WWII 写实标杆）：
## 5300K 明朗深秋午后低斜暖金阳光（34° 侧逆光雕塑陡崖/冲沟/车辙锐利长影）
## + 晴朗秋空冷蓝天光补光 + 高密 4-Split CSM + 强缝隙 SSAO/SSIL + ACES Filmic + 远景黄土高原台塬。

var _sun: DirectionalLight3D


func build(center: Vector3, extent: Vector3) -> void:
	_build_world_env()
	_build_lights()
	_build_distant_mountains(center, maxf(extent.x, extent.z) * 0.5 + 10.0)


func _build_world_env() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var smat: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	# 深秋明朗晴空：高空澄澈秋蓝 -> 地平线微暖清透浅蓝灰
	smat.sky_top_color = Color(0.20, 0.44, 0.78)
	smat.sky_horizon_color = Color(0.84, 0.86, 0.89)
	smat.ground_bottom_color = Color(0.32, 0.25, 0.17)
	smat.ground_horizon_color = Color(0.72, 0.63, 0.49)
	smat.sun_angle_max = 10.0
	smat.sun_curve = 0.14
	sky.sky_material = smat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.78
	env.ambient_light_color = Color("#8cb2da")
	env.ambient_light_energy = 0.46
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.86
	env.glow_enabled = false
	# 柔和自然的接触阴影 SSAO + SSIL（避免死黑高反差）
	env.ssao_enabled = true
	env.ssao_radius = 0.62
	env.ssao_intensity = 1.35
	env.ssao_power = 1.25
	env.ssao_detail = 0.55
	env.ssil_enabled = true
	env.ssil_radius = 3.2
	env.ssil_intensity = 0.42
	# 远景微暖清透空气透视（44m 起，前景 100% 锐利通透）
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 44.0
	env.fog_depth_end = 145.0
	env.fog_depth_curve = 1.30
	env.fog_light_color = Color(0.76, 0.76, 0.72)
	env.fog_light_energy = 0.80
	env.fog_aerial_perspective = 0.48
	env.fog_sky_affect = 0.34
	# 柔和耐看的写实色彩平衡（降低曝光与硬对比，护眼且保留暗部层次）
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.98
	env.adjustment_contrast = 0.94
	env.adjustment_brightness = 0.96
	we.environment = env
	add_child(we)


func _build_lights() -> void:
	# 深秋晴日 34° 侧向暖金主阳光（拉出陡崖、冲沟、高粱地与炮楼的锐利立体雕塑感）
	_sun = DirectionalLight3D.new()
	_sun.light_color = Color(1.0, 0.95, 0.87)
	_sun.light_energy = 1.55
	_sun.shadow_enabled = true
	_sun.shadow_blur = 0.65
	_sun.shadow_bias = 0.025
	_sun.shadow_normal_bias = 0.78
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_blend_splits = true
	_sun.directional_shadow_max_distance = 58.0
	_sun.directional_shadow_split_1 = 0.12
	_sun.directional_shadow_split_2 = 0.28
	_sun.directional_shadow_split_3 = 0.56
	_sun.directional_shadow_fade_start = 0.86
	_sun.rotation_degrees = Vector3(-34.0, -44.0, 0.0)
	add_child(_sun)
	# 晴朗秋空冷蓝天光侧向补光（拉出向阳暖金与背阴冷青的电影级明暗对比）
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.light_color = Color(0.68, 0.80, 0.94)
	fill.light_energy = 0.36
	fill.rotation_degrees = Vector3(-52.0, 136.0, 0.0)
	add_child(fill)


func _build_distant_mountains(center: Vector3, inner_r: float) -> void:
	# 远处延伸的晋北黄土高原基底（与外围黄土裙边无缝衔接）
	var ground: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(320.0, 320.0)
	ground.mesh = pm
	ground.material_override = MeshKit.color_material(Color(0.54, 0.45, 0.32), 0.96)
	ground.position = Vector3(center.x, -0.35, center.z)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	# 两圈晋北黄土台塬与远方太行山脊剪影（近塬暖赭黄土 + 远山淡青空气透视）
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1939
	var kit: MeshKit = MeshKit.new()
	var rings: Array[Dictionary] = [
		{"r0": inner_r + 6.0, "r1": inner_r + 25.0, "h": 6.8, "col": Color(0.56, 0.46, 0.33), "segs": 60},
		{"r0": inner_r + 23.0, "r1": inner_r + 58.0, "h": 15.5, "col": Color(0.50, 0.54, 0.60), "segs": 68},
	]
	for rg: Dictionary in rings:
		var segs: int = int(rg["segs"])
		var r0: float = float(rg["r0"])
		var r1: float = float(rg["r1"])
		var hmax: float = float(rg["h"])
		var col: Color = rg["col"]
		var heights: Array[float] = []
		for i: int in segs:
			var a: float = TAU * float(i) / float(segs)
			var wave: float = 0.5 + 0.3 * sin(a * 5.0 + 0.7) + 0.2 * cos(a * 11.0 - 0.3)
			heights.append(maxf(1.4, hmax * wave * rng.randf_range(0.75, 1.22)))
		for i: int in segs:
			var j: int = (i + 1) % segs
			var a0: float = TAU * float(i) / float(segs)
			var a1: float = TAU * float(j) / float(segs)
			var d0: Vector3 = Vector3(cos(a0), 0, sin(a0))
			var d1: Vector3 = Vector3(cos(a1), 0, sin(a1))
			var b0: Vector3 = d0 * r0 + Vector3(0, -0.4, 0)
			var b1: Vector3 = d1 * r0 + Vector3(0, -0.4, 0)
			var p0: Vector3 = d0 * ((r0 + r1) * 0.5) + Vector3(0, heights[i], 0)
			var p1: Vector3 = d1 * ((r0 + r1) * 0.5) + Vector3(0, heights[j], 0)
			var o0: Vector3 = d0 * r1 + Vector3(0, -0.4, 0)
			var o1: Vector3 = d1 * r1 + Vector3(0, -0.4, 0)
			var in_dir: Vector3 = -(d0 + d1).normalized() + Vector3.UP * 0.4
			kit.add_quad(b0, b1, p1, p0, MeshKit.jitter(col, rng, 0.025), in_dir)
			kit.add_quad(p0, p1, o1, o0, col.darkened(0.22), -in_dir + Vector3.UP)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = MeshKit.vertex_material(0.96)
	mi.position = Vector3(center.x, 0.0, center.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
