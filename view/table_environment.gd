class_name TableEnvironment
extends Node3D
## M2.7 电影级华北秋日真实 3D 战场光影环境：
## 低角度暖金秋日午后斜阳（~31° 投射锐利长影）+ 冷蓝天光补光 + SSAO/SSIL + ACES Filmic + 仅远景山脊深度雾（前景零灰霾）。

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
	smat.sky_top_color = Color(0.24, 0.30, 0.38)
	smat.sky_horizon_color = Color(0.62, 0.63, 0.61)
	smat.ground_bottom_color = Color(0.20, 0.19, 0.17)
	smat.ground_horizon_color = Color(0.48, 0.47, 0.44)
	smat.sun_angle_max = 18.0
	smat.sun_curve = 0.22
	sky.sky_material = smat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.68
	env.ambient_light_color = Color("#6f8296")
	env.ambient_light_energy = 0.34
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.90
	env.glow_enabled = true
	env.glow_intensity = 0.22
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.40
	# SSAO + SSIL 强化建筑/树木/士兵/战壕接触阴影与间接反弹光
	env.ssao_enabled = true
	env.ssao_radius = 0.85
	env.ssao_intensity = 1.75
	env.ssil_enabled = true
	env.ssil_radius = 3.5
	env.ssil_intensity = 0.62
	# 雾气严格推至远景山脊（34m 起雾），绝不糊灰前景战场
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 34.0
	env.fog_depth_end = 118.0
	env.fog_depth_curve = 1.35
	env.fog_light_color = Color(0.58, 0.60, 0.60)
	env.fog_light_energy = 0.82
	env.fog_aerial_perspective = 0.45
	env.fog_sky_affect = 0.55
	# M2.8 电影级冷峻低饱和低对比色调（参考《集结号》/《拯救大兵瑞恩》）
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.72
	env.adjustment_contrast = 0.94
	env.adjustment_brightness = 0.98
	we.environment = env
	add_child(we)


func _build_lights() -> void:
	# 降饱和冷秋暮微暖白主阳光（清晰长影，不发黄发刺）
	_sun = DirectionalLight3D.new()
	_sun.light_color = Color("#e2e4e0")
	_sun.light_energy = 1.78
	_sun.shadow_enabled = true
	_sun.shadow_blur = 0.90
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_max_distance = 72.0
	_sun.directional_shadow_fade_start = 0.85
	_sun.rotation_degrees = Vector3(-30.0, -42.0, 0.0)
	add_child(_sun)
	# 冷灰青天光侧向补光（拉出战争片冷峻阴影层次）
	var fill: DirectionalLight3D = DirectionalLight3D.new()
	fill.light_color = Color("#6f8296")
	fill.light_energy = 0.42
	fill.rotation_degrees = Vector3(-52.0, 138.0, 0.0)
	add_child(fill)


func _build_distant_mountains(center: Vector3, inner_r: float) -> void:
	# 远处延伸的晋北黄土荒原基底
	var ground: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(280.0, 280.0)
	ground.mesh = pm
	ground.material_override = MeshKit.color_material(Color(0.36, 0.31, 0.23), 0.96)
	ground.position = Vector3(center.x, -0.35, center.z)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ground)
	# 两圈太行山剪影山脊（近岭暖褐土坡 + 远山青灰剪影）
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1939
	var kit: MeshKit = MeshKit.new()
	var rings: Array[Dictionary] = [
		{"r0": inner_r + 6.5, "r1": inner_r + 24.0, "h": 7.0, "col": Color(0.40, 0.35, 0.28), "segs": 52},
		{"r0": inner_r + 22.0, "r1": inner_r + 52.0, "h": 15.5, "col": Color(0.30, 0.34, 0.40), "segs": 60},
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
			kit.add_quad(p0, p1, o1, o0, col.darkened(0.20), -in_dir + Vector3.UP)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = MeshKit.vertex_material(0.96)
	mi.position = Vector3(center.x, 0.0, center.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
