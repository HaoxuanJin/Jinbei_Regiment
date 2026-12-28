class_name FoliageLayer
extends Node3D
## M3.6 华北深秋高密度 MultiMeshInstance3D 生态植被与黄土碎石层（Headquarters: WWII 写实标杆）：
## 1. 茂密深秋暗红赭金高粱丛（5 茎错落 + 弧垂秋叶 + 饱满高粱穗 + 透光风摆着色器）
## 2. 华北崖边/路肩/沟畔干枯锈褐灌木丛（细枝 + 枯叶簇，强化崖顶与路缘自然过渡）
## 3. 盘曲多枝华北深秋榆/杨/山柏（三杈主干 + 多簇锯齿叶团，金黄/赭红/暗榄绿层次）
## 4. 路肩与崖缘枯黄野草簇（9 叶弧垂干草，绝不侵占公路车辙）
## 5. 陡崖坡脚、沟底与高地棱角风化碎石/黄土块
## 6. 村院风化木栅栏

var _mm_sorghum: MultiMeshInstance3D
var _mm_grass: MultiMeshInstance3D
var _mm_shrubs: MultiMeshInstance3D
var _mm_trunks: MultiMeshInstance3D
var _mm_canopies: MultiMeshInstance3D
var _mm_rocks: MultiMeshInstance3D
var _mm_fences: MultiMeshInstance3D


func build(board: HexBoard) -> void:
	for c: Node in get_children():
		c.queue_free()
	var sorghum_xforms: Array[Transform3D] = []
	var sorghum_cols: Array[Color] = []
	var grass_xforms: Array[Transform3D] = []
	var grass_cols: Array[Color] = []
	var shrub_xforms: Array[Transform3D] = []
	var shrub_cols: Array[Color] = []
	var trunk_xforms: Array[Transform3D] = []
	var trunk_cols: Array[Color] = []
	var canopy_xforms: Array[Transform3D] = []
	var canopy_cols: Array[Color] = []
	var rock_xforms: Array[Transform3D] = []
	var rock_cols: Array[Color] = []
	var fence_xforms: Array[Transform3D] = []
	var fence_cols: Array[Color] = []

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 193909

	for h: Vector2i in board.codes.keys():
		var code: String = board.code_at(h)
		var wp: Vector3 = HexLayout.axial_to_world(h)
		var hrng: RandomNumberGenerator = RandomNumberGenerator.new()
		hrng.seed = HexLayout.hex_hash(h) * 73 + code.unicode_at(0)

		match code:
			"S":
				# 茂密深秋暗红赭金高粱地（每格 42 簇多茎高粱，格心留极小立足位兼顾班组可读性）
				for i: int in 42:
					var p: Vector2 = _rand_ring(hrng, 0.16, 0.93)
					var wx: float = wp.x + p.x
					var wz: float = wp.z + p.y
					if board.is_near_road(wx, wz, 0.44) or board.sample_slope(wx, wz) > 0.30:
						continue
					var wy: float = board.sample_height(wx, wz)
					var sc: float = hrng.randf_range(0.90, 1.38)
					var yaw: float = hrng.randf() * TAU
					var tilt_x: float = hrng.randf_range(-0.11, 0.11)
					var tilt_z: float = hrng.randf_range(-0.11, 0.11)
					var b: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, tilt_x) * Basis(Vector3.FORWARD, tilt_z) * Basis.from_scale(Vector3(sc, sc * hrng.randf_range(0.92, 1.24), sc))
					sorghum_xforms.append(Transform3D(b, Vector3(wx, wy - 0.025, wz)))
					sorghum_cols.append(Color(hrng.randf_range(0.92, 1.14), hrng.randf_range(0.82, 1.02), hrng.randf_range(0.72, 0.92)))
				# 田畔枯草与偶见灌木/秋树
				for i2: int in 12:
					var p2: Vector2 = _rand_ring(hrng, 0.32, 0.95)
					_add_grass(board, wp.x + p2.x, wp.z + p2.y, hrng, grass_xforms, grass_cols, 1.08)
				if hrng.randf() < 0.45:
					var sp: Vector2 = _rand_ring(hrng, 0.72, 0.96)
					_add_shrub(board, wp.x + sp.x, wp.z + sp.y, hrng, shrub_xforms, shrub_cols, 0.85)
				if hrng.randf() < 0.14:
					var tp: Vector2 = _rand_ring(hrng, 0.82, 0.96)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, hrng.randi_range(0, 2))
			"L":
				# 黄土塬地：枯草簇 + 崖边灌木 + 散落黄土碎石
				for i: int in hrng.randi_range(9, 14):
					var p: Vector2 = _rand_ring(hrng, 0.18, 0.94)
					_add_grass(board, wp.x + p.x, wp.z + p.y, hrng, grass_xforms, grass_cols, 0.92)
				for s: int in hrng.randi_range(1, 3):
					var sp: Vector2 = _rand_ring(hrng, 0.35, 0.94)
					var swx: float = wp.x + sp.x
					var swz: float = wp.z + sp.y
					if board.sample_slope(swx, swz) > 0.07 or hrng.randf() < 0.55:
						_add_shrub(board, swx, swz, hrng, shrub_xforms, shrub_cols, hrng.randf_range(0.75, 1.15))
				for j: int in hrng.randi_range(6, 10):
					var p2: Vector2 = _rand_ring(hrng, 0.20, 0.94)
					_add_rock(board, wp.x + p2.x, wp.z + p2.y, hrng, rock_xforms, rock_cols, 0.90)
				if hrng.randf() < 0.12:
					var tp: Vector2 = _rand_ring(hrng, 0.80, 0.95)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, hrng.randi_range(0, 2))
			"H":
				# 黄土高地：崖缘碎石堆积 + 旱生灌木 + 干草 + 偶见山柏/秋榆
				for j: int in hrng.randi_range(10, 16):
					var p: Vector2 = _rand_ring(hrng, 0.20, 0.95)
					_add_rock(board, wp.x + p.x, wp.z + p.y, hrng, rock_xforms, rock_cols, 1.25)
				for i: int in hrng.randi_range(7, 11):
					var p2: Vector2 = _rand_ring(hrng, 0.22, 0.94)
					_add_grass(board, wp.x + p2.x, wp.z + p2.y, hrng, grass_xforms, grass_cols, 0.85)
				for s: int in hrng.randi_range(2, 4):
					var sp: Vector2 = _rand_ring(hrng, 0.42, 0.94)
					_add_shrub(board, wp.x + sp.x, wp.z + sp.y, hrng, shrub_xforms, shrub_cols, hrng.randf_range(0.80, 1.18))
				if hrng.randf() < 0.34:
					var tp: Vector2 = _rand_ring(hrng, 0.78, 0.95)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, 2 if hrng.randf() < 0.55 else 0)
			"G":
				# 冲沟河谷：崖脚滚落碎石 + 沟底耐旱枯灌木 + 浓密荒草
				for i: int in hrng.randi_range(12, 18):
					var p: Vector2 = _rand_ring(hrng, 0.16, 0.94)
					_add_grass(board, wp.x + p.x, wp.z + p.y, hrng, grass_xforms, grass_cols, 1.18)
				for s: int in hrng.randi_range(2, 4):
					var sp: Vector2 = _rand_ring(hrng, 0.22, 0.92)
					_add_shrub(board, wp.x + sp.x, wp.z + sp.y, hrng, shrub_xforms, shrub_cols, hrng.randf_range(0.90, 1.32))
				for j: int in hrng.randi_range(9, 15):
					var p2: Vector2 = _rand_ring(hrng, 0.15, 0.94)
					_add_rock(board, wp.x + p2.x, wp.z + p2.y, hrng, rock_xforms, rock_cols, 1.12)
				if hrng.randf() < 0.20:
					var tp: Vector2 = _rand_ring(hrng, 0.80, 0.96)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, hrng.randi_range(0, 1))
			"V":
				# 村院：院角秋榆/老槐 + 风化木栅栏 + 院边干草碎石
				var tp: Vector2 = _rand_ring(hrng, 0.76, 0.94)
				_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, 0 if hrng.randf() < 0.65 else 1)
				for f: int in 2:
					var fa: float = hrng.randf() * TAU
					var fx: float = wp.x + cos(fa) * 0.72
					var fz: float = wp.z + sin(fa) * 0.72
					if not board.is_near_road(fx, fz, 0.45):
						var fy: float = board.sample_height(fx, fz)
						fence_xforms.append(Transform3D(Basis(Vector3.UP, fa + PI * 0.5), Vector3(fx, fy, fz)))
						fence_cols.append(Color(hrng.randf_range(0.76, 0.94), hrng.randf_range(0.72, 0.90), hrng.randf_range(0.66, 0.84)))
				for j: int in 6:
					var p: Vector2 = _rand_ring(hrng, 0.52, 0.92)
					_add_rock(board, wp.x + p.x, wp.z + p.y, hrng, rock_xforms, rock_cols, 0.82)
				for i: int in 5:
					var pg: Vector2 = _rand_ring(hrng, 0.55, 0.92)
					_add_grass(board, wp.x + pg.x, wp.z + pg.y, hrng, grass_xforms, grass_cols, 0.85)
			"R", "R_BROKEN":
				# 公路两侧路肩：紧贴路缘的干草、小灌木与路肩砾石（严格避开路面与双车辙）
				for i: int in 10:
					var p: Vector2 = _rand_ring(hrng, 0.48, 0.96)
					_add_grass(board, wp.x + p.x, wp.z + p.y, hrng, grass_xforms, grass_cols, 0.88)
				for j: int in 9:
					var p2: Vector2 = _rand_ring(hrng, 0.46, 0.96)
					_add_rock(board, wp.x + p2.x, wp.z + p2.y, hrng, rock_xforms, rock_cols, 0.74)
				for s: int in hrng.randi_range(1, 2):
					var sp: Vector2 = _rand_ring(hrng, 0.58, 0.96)
					_add_shrub(board, wp.x + sp.x, wp.z + sp.y, hrng, shrub_xforms, shrub_cols, hrng.randf_range(0.72, 1.08))
				if hrng.randf() < 0.12:
					var tp: Vector2 = _rand_ring(hrng, 0.84, 0.98)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, hrng.randi_range(0, 1))
			"V_RUIN", "B":
				for j: int in 12:
					var p: Vector2 = _rand_ring(hrng, 0.30, 0.92)
					_add_rock(board, wp.x + p.x, wp.z + p.y, hrng, rock_xforms, rock_cols, 1.12)
				for i: int in 6:
					var pg: Vector2 = _rand_ring(hrng, 0.46, 0.92)
					_add_grass(board, wp.x + pg.x, wp.z + pg.y, hrng, grass_xforms, grass_cols, 0.80)
				if hrng.randf() < 0.65:
					var sp: Vector2 = _rand_ring(hrng, 0.64, 0.94)
					_add_shrub(board, wp.x + sp.x, wp.z + sp.y, hrng, shrub_xforms, shrub_cols, 0.88)

	# 战区外围环带散落秋树、灌木与荒草（延伸晋北黄土高原视野层次，绝不遮挡战术格）
	var center: Vector3 = board.board_center()
	var ext: Vector3 = board.board_extent()
	var rx: float = ext.x * 0.5 + 2.0
	var rz: float = ext.z * 0.5 + 2.0
	for i: int in 54:
		var a: float = TAU * float(i) / 54.0 + rng.randf_range(-0.05, 0.05)
		var dist_mul: float = rng.randf_range(1.04, 1.38)
		var wx: float = center.x + cos(a) * rx * dist_mul
		var wz: float = center.z + sin(a) * rz * dist_mul
		_add_tree(board, wx, wz, rng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, rng.randi_range(0, 2))
		for s: int in 2:
			_add_shrub(board, wx + rng.randf_range(-1.4, 1.4), wz + rng.randf_range(-1.4, 1.4), rng, shrub_xforms, shrub_cols, rng.randf_range(0.85, 1.25))
		for g: int in 4:
			_add_grass(board, wx + rng.randf_range(-1.3, 1.3), wz + rng.randf_range(-1.3, 1.3), rng, grass_xforms, grass_cols, 1.15)

	_mm_sorghum = _spawn_multimesh("SorghumClumps", _build_sorghum_mesh(), _build_wind_foliage_material(0.052, Vector3(0.42, 0.28, 0.12), 0.0), sorghum_xforms, sorghum_cols, true)
	_mm_grass = _spawn_multimesh("AutumnGrass", _build_grass_mesh(), _build_wind_foliage_material(0.032, Vector3(0.32, 0.26, 0.14), 0.0), grass_xforms, grass_cols, false)
	_mm_shrubs = _spawn_multimesh("DryShrubs", _build_shrub_mesh(), _build_wind_foliage_material(0.018, Vector3(0.26, 0.16, 0.08), 0.0), shrub_xforms, shrub_cols, true)
	_mm_trunks = _spawn_multimesh("TreeTrunks", _build_trunk_mesh(), MeshKit.vertex_material(0.95), trunk_xforms, trunk_cols, true)
	_mm_canopies = _spawn_multimesh("TreeCanopies", _build_canopy_mesh(), _build_wind_foliage_material(0.022, Vector3(0.38, 0.28, 0.10), 0.65), canopy_xforms, canopy_cols, true)
	_mm_rocks = _spawn_multimesh("GroundRocks", _build_rock_mesh(), MeshKit.vertex_material(0.93), rock_xforms, rock_cols, true)
	_mm_fences = _spawn_multimesh("WoodFences", _build_fence_mesh(), MeshKit.vertex_material(0.94), fence_xforms, fence_cols, true)


func _rand_ring(rng: RandomNumberGenerator, r_min: float, r_max: float) -> Vector2:
	var a: float = rng.randf() * TAU
	var r: float = sqrt(lerpf(r_min * r_min, r_max * r_max, rng.randf()))
	return Vector2(cos(a) * r, sin(a) * r)


func _add_grass(board: HexBoard, wx: float, wz: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], cols: Array[Color], scale_mul: float) -> void:
	if board.is_near_road(wx, wz, 0.40) or board.sample_slope(wx, wz) > 0.36:
		return
	var wy: float = board.sample_height(wx, wz)
	var sc: float = rng.randf_range(0.70, 1.32) * scale_mul
	var b: Basis = Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(sc, sc * rng.randf_range(0.78, 1.25), sc))
	xforms.append(Transform3D(b, Vector3(wx, wy - 0.018, wz)))
	cols.append(Color(rng.randf_range(0.88, 1.12), rng.randf_range(0.82, 1.05), rng.randf_range(0.64, 0.86)))


func _add_shrub(board: HexBoard, wx: float, wz: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], cols: Array[Color], scale_mul: float) -> void:
	if board.is_near_road(wx, wz, 0.46) or board.sample_slope(wx, wz) > 0.42:
		return
	var wy: float = board.sample_height(wx, wz)
	var sc: float = rng.randf_range(0.76, 1.24) * scale_mul
	var b: Basis = Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.14, 0.14)) * Basis.from_scale(Vector3(sc, sc * rng.randf_range(0.75, 1.15), sc))
	xforms.append(Transform3D(b, Vector3(wx, wy - 0.02, wz)))
	# 深秋锈褐/枯赭/灰褐旱生灌木色
	var palette: int = rng.randi_range(0, 2)
	if palette == 0:
		cols.append(Color(rng.randf_range(0.88, 1.10), rng.randf_range(0.72, 0.90), rng.randf_range(0.56, 0.72)))
	elif palette == 1:
		cols.append(Color(rng.randf_range(0.78, 0.98), rng.randf_range(0.74, 0.92), rng.randf_range(0.54, 0.70)))
	else:
		cols.append(Color(rng.randf_range(0.92, 1.14), rng.randf_range(0.64, 0.82), rng.randf_range(0.46, 0.62)))


func _add_rock(board: HexBoard, wx: float, wz: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], cols: Array[Color], scale_mul: float) -> void:
	if board.is_near_road(wx, wz, 0.36):
		return
	var wy: float = board.sample_height(wx, wz)
	var slope: float = board.sample_slope(wx, wz)
	var slope_boost: float = 1.0 + slope * 0.65
	var sx: float = rng.randf_range(0.038, 0.125) * scale_mul * slope_boost
	var sy: float = rng.randf_range(0.026, 0.085) * scale_mul * slope_boost
	var sz: float = rng.randf_range(0.038, 0.125) * scale_mul * slope_boost
	var b: Basis = Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.45, 0.45)) * Basis(Vector3.FORWARD, rng.randf_range(-0.45, 0.45)) * Basis.from_scale(Vector3(sx, sy, sz))
	xforms.append(Transform3D(b, Vector3(wx, wy - sy * 0.28, wz)))
	var v: float = rng.randf_range(0.76, 1.14)
	# 黄土色土块与灰褐砾石自然混杂
	if rng.randf() < 0.55:
		cols.append(Color(v * 1.06, v * 0.96, v * 0.78))
	else:
		cols.append(Color(v * 0.92, v * 0.90, v * 0.86))


## style: 0 = 金秋榆/杨, 1 = 赭红秋树, 2 = 暗榄绿山柏/槐树
func _add_tree(board: HexBoard, wx: float, wz: float, rng: RandomNumberGenerator, trunk_x: Array[Transform3D], trunk_c: Array[Color], can_x: Array[Transform3D], can_c: Array[Color], style: int) -> void:
	if board.is_near_road(wx, wz, 0.58) or board.sample_slope(wx, wz) > 0.34:
		return
	var wy: float = board.sample_height(wx, wz)
	var h_sc: float = rng.randf_range(0.92, 1.42)
	var w_sc: float = rng.randf_range(0.80, 1.14)
	var yaw: float = rng.randf() * TAU
	var lean_x: float = rng.randf_range(-0.08, 0.08)
	var lean_z: float = rng.randf_range(-0.08, 0.08)
	var tb: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, lean_x) * Basis(Vector3.FORWARD, lean_z) * Basis.from_scale(Vector3(w_sc, h_sc, w_sc))
	trunk_x.append(Transform3D(tb, Vector3(wx, wy - 0.05, wz)))
	trunk_c.append(Color(rng.randf_range(0.62, 0.82), rng.randf_range(0.56, 0.74), rng.randf_range(0.48, 0.64)))

	# 9-11 簇错落锯齿秋叶团（模仿华北真实秋树透气多层次树冠，绝非光滑塑料球）
	var puffs: int = 10 if style != 2 else 9
	for t: int in puffs:
		var frac: float = float(t) / float(maxi(1, puffs - 1))
		var cy: float = wy + h_sc * lerpf(0.54, 1.18, frac) + rng.randf_range(-0.06, 0.06)
		var spread_r: float = w_sc * lerpf(0.32, 0.06, frac) * (1.20 if style != 2 else 0.88)
		var ang: float = yaw + float(t) * 2.39996 + rng.randf_range(-0.2, 0.2) # 黄金角分布
		var ox: float = cos(ang) * spread_r
		var oz: float = sin(ang) * spread_r
		var cr: float = w_sc * lerpf(0.28, 0.16, frac) * rng.randf_range(0.82, 1.20)
		var ch: float = cr * rng.randf_range(0.68, 1.02)
		var cb: Basis = Basis(Vector3.UP, ang) * Basis(Vector3.RIGHT, rng.randf_range(-0.35, 0.35)) * Basis(Vector3.FORWARD, rng.randf_range(-0.35, 0.35)) * Basis.from_scale(Vector3(cr, ch, cr))
		can_x.append(Transform3D(cb, Vector3(wx + ox, cy, wz + oz)))
		var shade: float = lerpf(0.74, 1.08, frac)
		if style == 0:
			# 金秋枯金/琥珀黄榆杨
			can_c.append(Color(rng.randf_range(0.48, 0.64) * shade, rng.randf_range(0.34, 0.48) * shade, rng.randf_range(0.10, 0.17) * shade))
		elif style == 1:
			# 深秋锈红/赭橙秋叶
			can_c.append(Color(rng.randf_range(0.44, 0.58) * shade, rng.randf_range(0.22, 0.34) * shade, rng.randf_range(0.09, 0.15) * shade))
		else:
			# 苍劲秋日暗榄绿/松柏绿
			can_c.append(Color(rng.randf_range(0.18, 0.28) * shade, rng.randf_range(0.24, 0.34) * shade, rng.randf_range(0.11, 0.17) * shade))


func _spawn_multimesh(node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D], cols: Array[Color], cast_shadow: bool) -> MultiMeshInstance3D:
	if xforms.is_empty():
		return null
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i: int in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, cols[i])
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


func _build_wind_foliage_material(sway_amp: float, backlight_tint: Vector3, sway_base_offset: float = 0.0) -> ShaderMaterial:
	var sh: Shader = Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform float sway_amp = 0.04;
uniform float sway_base_offset = 0.0;
uniform vec3 backlight_tint = vec3(0.35, 0.25, 0.10);
void vertex() {
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = max(VERTEX.y + sway_base_offset, 0.0);
	float wave = sin(TIME * 2.0 + wpos.x * 0.72 + wpos.z * 0.54) * 0.68 + sin(TIME * 3.5 + wpos.x * 1.35 - wpos.z * 0.9) * 0.32;
	vec3 local_wind = transpose(mat3(MODEL_MATRIX)) * vec3(1.0, 0.0, 0.45);
	float lw_len = max(length(local_wind), 0.0001);
	VERTEX += (local_wind / lw_len) * (wave * sway_amp * h);
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.86;
	SPECULAR = 0.22;
	BACKLIGHT = COLOR.rgb * backlight_tint;
}
"""
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("sway_amp", sway_amp)
	mat.set_shader_parameter("sway_base_offset", sway_base_offset)
	mat.set_shader_parameter("backlight_tint", backlight_tint)
	return mat


## 丰满 5 茎深秋暗红赭金高粱丛（高耸错落茎秆 + 弧垂枯黄宽叶 + 饱满深红褐高粱穗）
func _build_sorghum_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	var offsets: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.068, 0.0, 0.042),
		Vector3(-0.062, 0.0, 0.052),
		Vector3(0.025, 0.0, -0.065),
		Vector3(-0.055, 0.0, -0.042),
	]
	var heights: Array[float] = [0.54, 0.49, 0.45, 0.51, 0.42]
	var head_palette: Array[Color] = [
		Color(0.56, 0.17, 0.09), # 深暗红高粱穗
		Color(0.62, 0.26, 0.11), # 赭红秋穗
		Color(0.48, 0.14, 0.08), # 紫红熟穗
		Color(0.64, 0.34, 0.13), # 铜金高粱穗
		Color(0.54, 0.20, 0.10),
	]
	for idx: int in offsets.size():
		var o: Vector3 = offsets[idx]
		var h: float = heights[idx]
		var stalk_bot: Color = Color(0.36, 0.30, 0.15)
		var stalk_top: Color = Color(0.58, 0.46, 0.22) if idx % 2 == 0 else Color(0.50, 0.39, 0.19)
		var head_col: Color = head_palette[idx]
		# 细长茎秆（底暗顶亮模拟株丛底部自阴影）
		kit.add_box(o + Vector3(0, h * 0.26, 0), Vector3(0.018, h * 0.52, 0.018), stalk_bot, float(idx) * 0.8)
		kit.add_box(o + Vector3(0, h * 0.74, 0), Vector3(0.015, h * 0.50, 0.015), stalk_top, float(idx) * 0.8 + 0.3)
		# 3 片长弧形下垂秋叶
		for li: int in 3:
			var a: float = float(li) * TAU / 3.0 + float(idx) * 1.15
			var dir: Vector3 = Vector3(cos(a), 0, sin(a))
			var perp: Vector3 = Vector3(-dir.z, 0, dir.x)
			var y0: float = h * (0.24 + float(li) * 0.23)
			var p0: Vector3 = o + Vector3(0, y0, 0)
			var p1: Vector3 = p0 + dir * 0.095 + Vector3(0, 0.052, 0)
			var p2: Vector3 = p1 + dir * 0.092 - Vector3(0, 0.055, 0)
			var leaf_col: Color = Color(0.56, 0.44, 0.20) if li % 2 == 0 else Color(0.46, 0.35, 0.16)
			var tip_col: Color = Color(0.52, 0.30, 0.14)
			kit.add_quad(p0 - perp * 0.015, p0 + perp * 0.015, p1 + perp * 0.019, p1 - perp * 0.019, leaf_col, Vector3.UP)
			kit.add_tri(p1 - perp * 0.019, p1 + perp * 0.019, p2, tip_col, Vector3.UP)
		# 双层饱满深红赭金高粱穗（纺锤状穗头）
		kit.add_prism(o + Vector3(0, h - 0.015, 0), 0.028, 0.068, 5, head_col, head_col.darkened(0.20), float(idx) * 0.7)
		kit.add_prism(o + Vector3(0, h + 0.048, 0), 0.019, 0.052, 5, head_col.lightened(0.08), head_col.darkened(0.10), float(idx) * 0.7 + 0.5)
	return kit.commit()


## 秋季干枯野草簇（9 片长短错落弧垂枯黄草叶）
func _build_grass_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	for i: int in 9:
		var a: float = TAU * float(i) / 9.0 + float(i % 3) * 0.18
		var dir: Vector3 = Vector3(cos(a), 0, sin(a))
		var perp: Vector3 = Vector3(-dir.z, 0, dir.x)
		var base_c: Color = Color(0.32, 0.27, 0.15)
		var tip_c: Color = Color(0.62, 0.53, 0.31) if i % 2 == 0 else Color(0.52, 0.44, 0.24)
		var h_mid: float = 0.11 + float(i % 3) * 0.042
		var reach: float = 0.08 + float(i % 2) * 0.035
		var p0: Vector3 = dir * 0.014
		var p1: Vector3 = dir * reach + Vector3(0, h_mid, 0)
		var p2: Vector3 = dir * (reach + 0.075) + Vector3(0, h_mid - 0.045, 0)
		kit.add_quad(p0 - perp * 0.014, p0 + perp * 0.014, p1 + perp * 0.011, p1 - perp * 0.011, base_c, Vector3.UP)
		kit.add_tri(p1 - perp * 0.011, p1 + perp * 0.011, p2, tip_c, Vector3.UP)
	return kit.commit()


## 华北崖边/路肩干枯旱生灌木丛（盘曲细枝 + 锈褐枯叶簇）
func _build_shrub_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	var twig_c: Color = Color(0.24, 0.18, 0.13)
	var leaf_a: Color = Color(0.46, 0.30, 0.16)
	var leaf_b: Color = Color(0.38, 0.25, 0.14)
	var leaf_c: Color = Color(0.54, 0.39, 0.20)
	for i: int in 9:
		var a: float = TAU * float(i) / 9.0 + float(i % 2) * 0.22
		var dir: Vector3 = Vector3(cos(a), 0.0, sin(a))
		var perp: Vector3 = Vector3(-dir.z, 0.0, dir.x)
		var h_len: float = 0.18 + float(i % 3) * 0.065
		var tip: Vector3 = dir * (0.14 + float(i % 3) * 0.05) + Vector3(0, h_len, 0)
		kit.add_cylinder(Vector3(0, 0.01, 0), tip, 0.011, 4, twig_c)
		# 每根枝条挂 2 簇枯叶小片
		for k: int in 2:
			var frac: float = 0.58 if k == 0 else 0.92
			var lp: Vector3 = tip * frac + perp * (0.032 if k == 0 else -0.026)
			var lc: Color = leaf_a if (i + k) % 3 == 0 else (leaf_b if (i + k) % 3 == 1 else leaf_c)
			var p0: Vector3 = lp - dir * 0.045 - perp * 0.042
			var p1: Vector3 = lp + dir * 0.048 - perp * 0.036 + Vector3(0, 0.035, 0)
			var p2: Vector3 = lp + dir * 0.042 + perp * 0.048 + Vector3(0, 0.025, 0)
			var p3: Vector3 = lp - dir * 0.040 + perp * 0.040 - Vector3(0, 0.015, 0)
			kit.add_quad(p0, p1, p2, p3, lc, Vector3.UP)
	return kit.commit()


## 盘曲多枝华北秋树主干（喇叭根部 + 微曲粗干 + 3 条伸展主枝）
func _build_trunk_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	var bark_dark: Color = Color(0.22, 0.17, 0.13)
	var bark_mid: Color = Color(0.30, 0.23, 0.17)
	# 根座与下干
	kit.add_prism(Vector3.ZERO, 0.105, 0.18, 6, bark_dark, bark_dark, 0.0)
	kit.add_cylinder(Vector3(0, 0.10, 0), Vector3(0.03, 0.56, 0.02), 0.074, 6, bark_mid, bark_dark)
	kit.add_cylinder(Vector3(0.03, 0.52, 0.02), Vector3(-0.02, 0.92, -0.02), 0.046, 6, bark_mid, bark_dark)
	# 3 条分叉主枝
	kit.add_cylinder(Vector3(0.02, 0.52, 0.01), Vector3(0.24, 0.88, 0.14), 0.032, 5, bark_dark)
	kit.add_cylinder(Vector3(0.01, 0.58, 0.01), Vector3(-0.22, 0.94, 0.16), 0.030, 5, bark_dark)
	kit.add_cylinder(Vector3(0.0, 0.62, 0.0), Vector3(0.04, 0.98, -0.24), 0.028, 5, bark_dark)
	return kit.commit()


## 锯齿多瓣秋叶团簇（强高低凹凸 + 底部深度自阴影，色相由 MultiMesh instance_color 驱动）
func _build_canopy_mesh() -> ArrayMesh:
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.88
	sm.height = 1.32
	sm.radial_segments = 12
	sm.rings = 6
	var st: SurfaceTool = SurfaceTool.new()
	st.create_from(sm, 0)
	var mdt: MeshDataTool = MeshDataTool.new()
	mdt.create_from_surface(st.commit(), 0)
	for i: int in mdt.get_vertex_count():
		var v: Vector3 = mdt.get_vertex(i)
		var lobe1: float = sin(v.x * 5.8 + v.y * 4.7) * cos(v.z * 5.4 - v.y * 2.1)
		var lobe2: float = sin(v.x * 11.3 - v.z * 9.7) * 0.5
		var bump: float = 0.78 + 0.34 * lobe1 + 0.14 * lobe2
		mdt.set_vertex(i, v * bump)
		var ao: float = clampf(0.56 + v.y * 0.44 + lobe1 * 0.12, 0.42, 1.04)
		mdt.set_vertex_color(i, Color(ao, ao, ao))
	var out: ArrayMesh = ArrayMesh.new()
	mdt.commit_to_surface(out)
	return out


## 风化棱角碎石与黄土块（不规则切削多面体，绝非平整圆柱）
func _build_rock_mesh() -> ArrayMesh:
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.95
	sm.height = 1.35
	sm.radial_segments = 7
	sm.rings = 3
	var st: SurfaceTool = SurfaceTool.new()
	st.create_from(sm, 0)
	var mdt: MeshDataTool = MeshDataTool.new()
	mdt.create_from_surface(st.commit(), 0)
	for i: int in mdt.get_vertex_count():
		var v: Vector3 = mdt.get_vertex(i)
		var facet: float = 0.76 + 0.36 * sin(v.x * 4.3 + v.z * 3.7) * cos(v.y * 5.1)
		var nv: Vector3 = Vector3(v.x * facet, maxf(v.y * facet, -0.35), v.z * facet)
		mdt.set_vertex(i, nv)
		var ao: float = clampf(0.36 + (nv.y + 0.4) * 0.24, 0.28, 0.56)
		mdt.set_vertex_color(i, Color(ao * 1.02, ao * 0.96, ao * 0.86))
	var out: ArrayMesh = ArrayMesh.new()
	mdt.commit_to_surface(out)
	return out


## 村口风化木栅栏（两柱两横杠）
func _build_fence_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	var w1: Color = Color(0.38, 0.29, 0.20)
	var w2: Color = Color(0.30, 0.23, 0.16)
	kit.add_box(Vector3(-0.22, 0.13, 0.0), Vector3(0.042, 0.26, 0.042), w2)
	kit.add_box(Vector3(0.22, 0.13, 0.0), Vector3(0.042, 0.26, 0.042), w2)
	kit.add_box(Vector3(0.0, 0.20, 0.0), Vector3(0.56, 0.032, 0.025), w1)
	kit.add_box(Vector3(0.0, 0.10, 0.0), Vector3(0.56, 0.032, 0.025), w1)
	return kit.commit()
