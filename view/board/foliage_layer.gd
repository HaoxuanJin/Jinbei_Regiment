class_name FoliageLayer
extends Node3D
## M2.7 高密度 MultiMeshInstance3D 生态植被与战场碎物层：
## 1. 随风微摆的秋日茂密高粱/荒草丛（替代稀疏火柴棍）
## 2. 华北柏树/秋杨树（投射长影、框定村落/高地/沟壑，绝不遮挡格心单位）
## 3. 数百块地面碎石与土块
## 4. 村口/田边风化木栅栏

var _mm_sorghum: MultiMeshInstance3D
var _mm_grass: MultiMeshInstance3D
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
				# 茂密高粱丛（每格 22 簇多叶片高粱，留出极小中心空隙免挡棋子脚）
				for i: int in 22:
					var p: Vector2 = _rand_ring(hrng, 0.16, 0.88)
					var wx: float = wp.x + p.x
					var wz: float = wp.z + p.y
					var wy: float = board.sample_height(wx, wz)
					var sc: float = hrng.randf_range(0.85, 1.32)
					var yaw: float = hrng.randf() * TAU
					var tilt: float = hrng.randf_range(-0.08, 0.08)
					var b: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, tilt) * Basis.from_scale(Vector3(sc, sc * hrng.randf_range(0.9, 1.18), sc))
					sorghum_xforms.append(Transform3D(b, Vector3(wx, wy - 0.02, wz)))
					sorghum_cols.append(Color(hrng.randf_range(0.88, 1.06), hrng.randf_range(0.84, 1.02), hrng.randf_range(0.78, 0.96)))
				# 田边杂草
				for i2: int in 10:
					var p2: Vector2 = _rand_ring(hrng, 0.25, 0.92)
					_add_grass(board, wp.x + p2.x, wp.z + p2.y, hrng, grass_xforms, grass_cols, 1.05)
				# 田畔偶见杨树
				if hrng.randf() < 0.14:
					var tp: Vector2 = _rand_ring(hrng, 0.82, 0.96)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, true)
			"L":
				# 黄土坡零星秋草与土石
				for i: int in hrng.randi_range(6, 10):
					var p: Vector2 = _rand_ring(hrng, 0.18, 0.90)
					_add_grass(board, wp.x + p.x, wp.z + p.y, hrng, grass_xforms, grass_cols, 0.82)
				for j: int in hrng.randi_range(4, 7):
					var p2: Vector2 = _rand_ring(hrng, 0.20, 0.90)
					_add_rock(board, wp.x + p2.x, wp.z + p2.y, hrng, rock_xforms, rock_cols, 0.85)
				if hrng.randf() < 0.10:
					var tp: Vector2 = _rand_ring(hrng, 0.80, 0.95)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, hrng.randf() < 0.45)
			"H":
				# 高地：茂密岩石群 + 山脊古柏 + 干草丛
				for j: int in hrng.randi_range(7, 12):
					var p: Vector2 = _rand_ring(hrng, 0.18, 0.92)
					_add_rock(board, wp.x + p.x, wp.z + p.y, hrng, rock_xforms, rock_cols, 1.25)
				for i: int in hrng.randi_range(5, 8):
					var p2: Vector2 = _rand_ring(hrng, 0.22, 0.90)
					_add_grass(board, wp.x + p2.x, wp.z + p2.y, hrng, grass_xforms, grass_cols, 0.75)
				if hrng.randf() < 0.35:
					var tp: Vector2 = _rand_ring(hrng, 0.78, 0.95)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, false)
			"G":
				# 沟壑：茂密低矮灌草 + 溪边砾石 + 偶见山杨
				for i: int in hrng.randi_range(9, 14):
					var p: Vector2 = _rand_ring(hrng, 0.15, 0.90)
					_add_grass(board, wp.x + p.x, wp.z + p.y, hrng, grass_xforms, grass_cols, 1.15)
				for j: int in hrng.randi_range(5, 9):
					var p2: Vector2 = _rand_ring(hrng, 0.15, 0.90)
					_add_rock(board, wp.x + p2.x, wp.z + p2.y, hrng, rock_xforms, rock_cols, 1.0)
				if hrng.randf() < 0.20:
					var tp: Vector2 = _rand_ring(hrng, 0.80, 0.96)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, true)
			"V":
				# 村院：边角 1 棵柏/杨树 + 风化木栅栏 + 院边草石
				var tp: Vector2 = _rand_ring(hrng, 0.78, 0.95)
				_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, hrng.randf() < 0.5)
				for f: int in 2:
					var fa: float = hrng.randf() * TAU
					var fx: float = wp.x + cos(fa) * 0.72
					var fz: float = wp.z + sin(fa) * 0.72
					var fy: float = board.sample_height(fx, fz)
					fence_xforms.append(Transform3D(Basis(Vector3.UP, fa + PI * 0.5), Vector3(fx, fy, fz)))
					fence_cols.append(Color(hrng.randf_range(0.76, 0.95), hrng.randf_range(0.74, 0.92), hrng.randf_range(0.70, 0.88)))
				for j: int in 4:
					var p: Vector2 = _rand_ring(hrng, 0.50, 0.90)
					_add_rock(board, wp.x + p.x, wp.z + p.y, hrng, rock_xforms, rock_cols, 0.8)
			"R", "R_BROKEN":
				# 道路两旁碎石与路肩杂草（避开路中车辙与水洼）
				for i: int in 6:
					var p: Vector2 = _rand_ring(hrng, 0.58, 0.92)
					_add_grass(board, wp.x + p.x, wp.z + p.y, hrng, grass_xforms, grass_cols, 0.78)
				for j: int in 5:
					var p2: Vector2 = _rand_ring(hrng, 0.52, 0.92)
					_add_rock(board, wp.x + p2.x, wp.z + p2.y, hrng, rock_xforms, rock_cols, 0.72)
				if hrng.randf() < 0.12:
					var tp: Vector2 = _rand_ring(hrng, 0.84, 0.96)
					_add_tree(board, wp.x + tp.x, wp.z + tp.y, hrng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, true)
			"V_RUIN", "B":
				for j: int in 8:
					var p: Vector2 = _rand_ring(hrng, 0.22, 0.88)
					_add_rock(board, wp.x + p.x, wp.z + p.y, hrng, rock_xforms, rock_cols, 1.15)

	# 战区外围环带散落树木与荒草（拉长视距层次与边缘阴影，不挡战术格）
	var center: Vector3 = board.board_center()
	var ext: Vector3 = board.board_extent()
	var rx: float = ext.x * 0.5 + 2.0
	var rz: float = ext.z * 0.5 + 2.0
	for i: int in 42:
		var a: float = TAU * float(i) / 42.0 + rng.randf_range(-0.06, 0.06)
		var dist_mul: float = rng.randf_range(1.02, 1.28)
		var wx: float = center.x + cos(a) * rx * dist_mul
		var wz: float = center.z + sin(a) * rz * dist_mul
		_add_tree(board, wx, wz, rng, trunk_xforms, trunk_cols, canopy_xforms, canopy_cols, rng.randf() < 0.55)
		for g: int in 3:
			_add_grass(board, wx + rng.randf_range(-1.1, 1.1), wz + rng.randf_range(-1.1, 1.1), rng, grass_xforms, grass_cols, 1.1)

	_mm_sorghum = _spawn_multimesh("SorghumClumps", _build_sorghum_mesh(), _build_wind_foliage_material(0.055), sorghum_xforms, sorghum_cols, true)
	_mm_grass = _spawn_multimesh("AutumnGrass", _build_grass_mesh(), _build_wind_foliage_material(0.032), grass_xforms, grass_cols, false)
	_mm_trunks = _spawn_multimesh("TreeTrunks", _build_trunk_mesh(), MeshKit.vertex_material(0.94), trunk_xforms, trunk_cols, true)
	_mm_canopies = _spawn_multimesh("TreeCanopies", _build_canopy_mesh(), _build_wind_foliage_material(0.024), canopy_xforms, canopy_cols, true)
	_mm_rocks = _spawn_multimesh("GroundRocks", _build_rock_mesh(), MeshKit.vertex_material(0.92), rock_xforms, rock_cols, true)
	_mm_fences = _spawn_multimesh("WoodFences", _build_fence_mesh(), MeshKit.vertex_material(0.94), fence_xforms, fence_cols, true)


func _rand_ring(rng: RandomNumberGenerator, r_min: float, r_max: float) -> Vector2:
	var a: float = rng.randf() * TAU
	var r: float = sqrt(lerpf(r_min * r_min, r_max * r_max, rng.randf()))
	return Vector2(cos(a) * r, sin(a) * r)


func _add_grass(board: HexBoard, wx: float, wz: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], cols: Array[Color], scale_mul: float) -> void:
	var wy: float = board.sample_height(wx, wz)
	var sc: float = rng.randf_range(0.65, 1.25) * scale_mul
	var b: Basis = Basis(Vector3.UP, rng.randf() * TAU) * Basis.from_scale(Vector3(sc, sc * rng.randf_range(0.75, 1.2), sc))
	xforms.append(Transform3D(b, Vector3(wx, wy - 0.015, wz)))
	cols.append(Color(rng.randf_range(0.84, 1.08), rng.randf_range(0.80, 1.04), rng.randf_range(0.68, 0.90)))


func _add_rock(board: HexBoard, wx: float, wz: float, rng: RandomNumberGenerator, xforms: Array[Transform3D], cols: Array[Color], scale_mul: float) -> void:
	var wy: float = board.sample_height(wx, wz)
	var sx: float = rng.randf_range(0.045, 0.13) * scale_mul
	var sy: float = rng.randf_range(0.032, 0.095) * scale_mul
	var sz: float = rng.randf_range(0.045, 0.13) * scale_mul
	var b: Basis = Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.3, 0.3)) * Basis.from_scale(Vector3(sx, sy, sz))
	xforms.append(Transform3D(b, Vector3(wx, wy - sy * 0.25, wz)))
	var v: float = rng.randf_range(0.78, 1.12)
	cols.append(Color(v, v * 0.97, v * 0.92))


func _add_tree(board: HexBoard, wx: float, wz: float, rng: RandomNumberGenerator, trunk_x: Array[Transform3D], trunk_c: Array[Color], can_x: Array[Transform3D], can_c: Array[Color], autumn_poplar: bool) -> void:
	var wy: float = board.sample_height(wx, wz)
	var h_sc: float = rng.randf_range(0.88, 1.32)
	var w_sc: float = rng.randf_range(0.75, 1.05)
	var yaw: float = rng.randf() * TAU
	var tb: Basis = Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(w_sc, h_sc, w_sc))
	trunk_x.append(Transform3D(tb, Vector3(wx, wy - 0.04, wz)))
	trunk_c.append(Color(rng.randf_range(0.65, 0.82), rng.randf_range(0.60, 0.76), rng.randf_range(0.52, 0.68)))

	# 5-6 簇错落有机球团叶丛（深沉真实秋日色，与民房和士兵比例协调，绝不发白）
	var puffs: int = 5 if autumn_poplar else 6
	for t: int in puffs:
		var frac: float = float(t) / float(maxi(1, puffs - 1))
		var cy: float = wy + h_sc * lerpf(0.42, 1.02, frac)
		var cr: float = w_sc * lerpf(0.30, 0.14, frac) * (1.12 if autumn_poplar else 0.80)
		var ch: float = cr * rng.randf_range(0.82, 1.18)
		var ang: float = yaw + float(t) * 2.15
		var rad: float = w_sc * lerpf(0.14, 0.02, frac)
		var ox: float = cos(ang) * rad
		var oz: float = sin(ang) * rad
		var cb: Basis = Basis(Vector3.UP, ang) * Basis(Vector3.RIGHT, rng.randf_range(-0.25, 0.25)) * Basis.from_scale(Vector3(cr, ch, cr))
		can_x.append(Transform3D(cb, Vector3(wx + ox, cy, wz + oz)))
		var shade: float = lerpf(0.78, 1.05, frac)
		if autumn_poplar:
			# 深沉华北秋日枯金/锈褐杨树叶（不过曝不发白）
			can_c.append(Color(rng.randf_range(0.34, 0.46) * shade, rng.randf_range(0.24, 0.34) * shade, rng.randf_range(0.09, 0.14) * shade))
		else:
			# 苍劲深青松柏绿
			can_c.append(Color(rng.randf_range(0.11, 0.17) * shade, rng.randf_range(0.19, 0.27) * shade, rng.randf_range(0.10, 0.15) * shade))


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


func _build_wind_foliage_material(sway_amp: float) -> ShaderMaterial:
	var sh: Shader = Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform float sway_amp = 0.04;
void vertex() {
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = max(VERTEX.y, 0.0);
	float wave = sin(TIME * 2.1 + wpos.x * 0.75 + wpos.z * 0.55) * 0.7 + sin(TIME * 3.7 + wpos.x * 1.4) * 0.3;
	VERTEX.x += wave * sway_amp * h;
	VERTEX.z += wave * sway_amp * 0.5 * h;
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.86;
	SPECULAR = 0.25;
}
"""
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("sway_amp", sway_amp)
	return mat


## 丰满多茎秋日高粱丛（3 根错落茎秆 + 宽阔下垂秋叶 + 深红褐穗头）
func _build_sorghum_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	var offsets: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.06, 0.0, 0.04),
		Vector3(-0.05, 0.0, 0.05),
	]
	for idx: int in offsets.size():
		var o: Vector3 = offsets[idx]
		var h: float = 0.42 - float(idx) * 0.045
		var stalk_col: Color = Color(0.34, 0.30, 0.15) if idx == 0 else Color(0.28, 0.26, 0.13)
		var head_col: Color = Color(0.30, 0.12, 0.07)
		# 茎秆
		kit.add_box(o + Vector3(0, h * 0.5, 0), Vector3(0.020, h, 0.020), stalk_col, float(idx) * 0.9)
		# 3 片交叉弧形宽叶
		for li: int in 3:
			var a: float = float(li) * TAU / 3.0 + float(idx) * 0.7
			var dir: Vector3 = Vector3(cos(a), 0, sin(a))
			var perp: Vector3 = Vector3(-dir.z, 0, dir.x)
			var y0: float = h * (0.28 + float(li) * 0.22)
			var p0: Vector3 = o + Vector3(0, y0, 0)
			var p1: Vector3 = p0 + dir * 0.085 + Vector3(0, 0.045, 0)
			var p2: Vector3 = p1 + dir * 0.075 - Vector3(0, 0.04, 0)
			var leaf_col: Color = Color(0.34, 0.31, 0.14) if li % 2 == 0 else Color(0.26, 0.25, 0.12)
			kit.add_quad(p0 - perp * 0.016, p0 + perp * 0.016, p1 + perp * 0.020, p1 - perp * 0.020, leaf_col, Vector3.UP)
			kit.add_tri(p1 - perp * 0.020, p1 + perp * 0.020, p2, leaf_col.darkened(0.12), Vector3.UP)
		# 纤细暗红高粱穗
		kit.add_prism(o + Vector3(0, h - 0.01, 0), 0.026, 0.095, 5, head_col, head_col.darkened(0.18), float(idx) * 0.8)
	return kit.commit()


## 秋季荒草丛（5 片放射状草叶）
func _build_grass_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	for i: int in 5:
		var a: float = TAU * float(i) / 5.0 + 0.2
		var dir: Vector3 = Vector3(cos(a), 0, sin(a))
		var perp: Vector3 = Vector3(-dir.z, 0, dir.x)
		var base_c: Color = Color(0.36, 0.34, 0.18)
		var tip_c: Color = Color(0.55, 0.48, 0.25)
		var p0: Vector3 = dir * 0.015
		var p1: Vector3 = dir * 0.09 + Vector3(0, 0.13 + float(i % 2) * 0.05, 0)
		var p2: Vector3 = dir * 0.15 + Vector3(0, 0.09, 0)
		kit.add_quad(p0 - perp * 0.018, p0 + perp * 0.018, p1 + perp * 0.014, p1 - perp * 0.014, base_c, Vector3.UP)
		kit.add_tri(p1 - perp * 0.014, p1 + perp * 0.014, p2, tip_c, Vector3.UP)
	return kit.commit()


## 粗壮树干
func _build_trunk_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	kit.add_prism(Vector3.ZERO, 0.085, 0.56, 6, Color(0.30, 0.24, 0.18), Color(0.24, 0.19, 0.14), 0.0)
	kit.add_prism(Vector3(0, 0.50, 0), 0.055, 0.44, 6, Color(0.28, 0.22, 0.16), Color(0.22, 0.18, 0.13), 0.4)
	return kit.commit()


## 有机球面团簇树冠（使用低面球体叠加替代硬棱柱，颜色由 MultiMesh instance_color 控制）
func _build_canopy_mesh() -> ArrayMesh:
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.85
	sm.height = 1.45
	sm.radial_segments = 10
	sm.rings = 5
	var st: SurfaceTool = SurfaceTool.new()
	st.create_from(sm, 0)
	var mdt: MeshDataTool = MeshDataTool.new()
	mdt.create_from_surface(st.commit(), 0)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 404
	for i: int in mdt.get_vertex_count():
		var v: Vector3 = mdt.get_vertex(i)
		var bump: float = 0.84 + 0.30 * sin(v.x * 5.2 + v.y * 4.1) * cos(v.z * 4.8)
		mdt.set_vertex(i, v * bump)
		var ao: float = clampf(0.68 + v.y * 0.35, 0.50, 1.0)
		mdt.set_vertex_color(i, Color(ao, ao, ao))
	var out: ArrayMesh = ArrayMesh.new()
	mdt.commit_to_surface(out)
	return out


## 地面不规则碎石
func _build_rock_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	kit.add_prism(Vector3.ZERO, 1.0, 0.78, 6, Color(0.46, 0.43, 0.38), Color(0.34, 0.32, 0.28), 0.2)
	return kit.commit()


## 村口风化木栅栏（两柱两横杠）
func _build_fence_mesh() -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	var w1: Color = Color(0.36, 0.28, 0.20)
	var w2: Color = Color(0.30, 0.23, 0.16)
	kit.add_box(Vector3(-0.22, 0.13, 0.0), Vector3(0.042, 0.26, 0.042), w2)
	kit.add_box(Vector3(0.22, 0.13, 0.0), Vector3(0.042, 0.26, 0.042), w2)
	kit.add_box(Vector3(0.0, 0.20, 0.0), Vector3(0.56, 0.032, 0.025), w1)
	kit.add_box(Vector3(0.0, 0.10, 0.0), Vector3(0.56, 0.032, 0.025), w1)
	return kit.commit()
