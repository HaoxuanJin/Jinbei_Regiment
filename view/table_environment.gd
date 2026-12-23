class_name TableEnvironment
extends Node3D
## M2.5 华北秋冬冷峻真实 3D 战场环境：去木桌/去窑洞壳，改为冷峻低角度秋暮侧逆日光 + 冷灰蓝阴影 + 雾霾 + 远处太行山剪影天际线。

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
	smat.sky_top_color = Color(0.24, 0.29, 0.35)
	smat.sky_horizon_color = Color(0.55, 0.54, 0.50)
	smat.ground_bottom_color = Color(0.20, 0.18, 0.15)
	smat.ground_horizon_color = Color(0.46, 0.44, 0.39)
	smat.sun_angle_max = 18.0
	smat.sun_curve = 0.22
	sky.sky_material = smat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.ambient_light_color = Color(0.44, 0.48, 0.54)
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.96
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.15
	env.ssao_enabled = true
	env.ssao_radius = 0.9
	env.ssao_intensity = 1.65
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.54, 0.53, 0.49)
	env.fog_light_energy = 0.85
	env.fog_density = 0.0085
	env.fog_sky_affect = 0.65
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.82
	env.adjustment_contrast = 1.10
	we.environment = env
	add_child(we)


func _build_lights() -> void:
	# 阴冷秋暮低角度侧逆日光（微冷灰金）
	_sun = DirectionalLight3D.new()
	_sun.light_color = Color(0.96, 0.90, 0.78)
	_sun.light_energy = 1.85
	_sun.shadow_enabled = true
	_sun.shadow_blur = 1.5
	_sun.directional_shadow_max_distance = 75.0
	_sun.rotation_degrees = Vector3(-28.0, -48.0, 0.0)
	add_child(_sun)
	# 冷灰蓝天光补光（拉出阴影层次）
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.light_color = Color(0.50, 0.62, 0.80)
	fill.light_energy = 0.42
	fill.rotation_degrees = Vector3(-55.0, 125.0, 0.0)
	add_child(fill)


func _build_distant_mountains(center: Vector3, inner_r: float) -> void:
	# 远处延伸的黄土荒原基底
	var ground: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(260.0, 260.0)
	ground.mesh = pm
	ground.material_override = MeshKit.color_material(Color(0.32, 0.29, 0.24), 0.98)
	ground.position = Vector3(center.x, -0.35, center.z)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	# 两圈太行山剪影山脊（近岭灰褐 + 远山冷青灰）
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1939
	var kit: MeshKit = MeshKit.new()
	var rings: Array[Dictionary] = [
		{"r0": inner_r + 6.0, "r1": inner_r + 22.0, "h": 6.5, "col": Color(0.34, 0.32, 0.28), "segs": 48},
		{"r0": inner_r + 20.0, "r1": inner_r + 48.0, "h": 14.5, "col": Color(0.28, 0.30, 0.32), "segs": 56},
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
			heights.append(maxf(1.2, hmax * wave * rng.randf_range(0.75, 1.2)))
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
			kit.add_quad(p0, p1, o1, o0, col.darkened(0.18), -in_dir + Vector3.UP)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = MeshKit.vertex_material(0.98)
	mi.position = Vector3(center.x, 0.0, center.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
