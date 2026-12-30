class_name HexBoard
extends Node3D
## M2.7 电影级 PBR 四层 Splatmap 连续 3D 地形 + MultiMesh 高密度生态植被 + 默认全隐藏六角网格 + 拾取/高亮层。

const TILE_R: float = 0.985
const PICK_LAYER: int = 1
const TERRAIN_SHADER_PATH: String = "res://view/board/terrain_pbr.gdshader"
const PBR_ROOT: String = "res://assets/textures/pbr"

var width: int = 0
var height: int = 0
var codes: Dictionary = {}          # Vector2i -> String
var tiles: Dictionary = {}          # Vector2i -> Node3D（每格装饰与拾取碰撞）
var extraction: Array[Vector2i] = []
var extraction_open: bool = false

var _terrain_mi: MeshInstance3D
var _grid_mi: MeshInstance3D
var _foliage: FoliageLayer
var _mat_terrain: ShaderMaterial
var _mat_deco: StandardMaterial3D
var _mat_water: StandardMaterial3D
var _mat_grid: StandardMaterial3D
var _noise: FastNoiseLite = FastNoiseLite.new()
var _erosion_noise: FastNoiseLite = FastNoiseLite.new()
var _road_segments: Array[Dictionary] = []
var _road_a: PackedVector2Array = PackedVector2Array()
var _road_ab: PackedVector2Array = PackedVector2Array()
var _road_dir: PackedVector2Array = PackedVector2Array()
var _road_l2: PackedFloat32Array = PackedFloat32Array()
var _road_len: PackedFloat32Array = PackedFloat32Array()
var _road_s0: PackedFloat32Array = PackedFloat32Array()
var _road_broken: PackedFloat32Array = PackedFloat32Array()
var _road_min_x: float = INF
var _road_max_x: float = -INF
var _road_min_z: float = INF
var _road_max_z: float = -INF
var _t_verts: PackedVector3Array = PackedVector3Array()
var _t_norms: PackedVector3Array = PackedVector3Array()
var _t_tangents: PackedFloat32Array = PackedFloat32Array()
var _t_colors: PackedColorArray = PackedColorArray()
var _t_uvs: PackedVector2Array = PackedVector2Array()
var _t_uv2s: PackedVector2Array = PackedVector2Array()
var _t_indices: PackedInt32Array = PackedInt32Array()
var _t_x0: float = 0.0
var _t_z0: float = 0.0
var _t_dx: float = 0.22
var _t_dz: float = 0.22
var _t_nx: int = 0
var _t_nz: int = 0

var _overlay_root: Node3D
var _ext_root: Node3D
var _wreck_root: Node3D
var _wreck_nodes: Dictionary = {}   # Vector2i -> Node3D
var _mine_root: Node3D
var _mine_nodes: Dictionary = {}    # Vector2i -> Node3D
var _hover: MeshInstance3D
var _lock_reticle: Node3D
var _path_points: Array[Vector3] = []
var _path_dots: Array[MeshInstance3D] = []
var _pools: Dictionary = {}
var _pool_used: Dictionary = {}
var _fill_mesh: ArrayMesh
var _ring_mesh: ArrayMesh
var _dash_mesh: ArrayMesh
var _dot_mesh: SphereMesh
var _seg_mesh: BoxMesh
var _mats: Dictionary = {}
var _time: float = 0.0
var _bounds_min: Vector3 = Vector3.ZERO
var _bounds_max: Vector3 = Vector3.ZERO


func _ready() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.seed = 1939
	_noise.frequency = 0.22
	_noise.fractal_octaves = 3
	_erosion_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_erosion_noise.seed = 193909
	_erosion_noise.frequency = 0.55
	_erosion_noise.fractal_octaves = 3

	_mat_terrain = _build_terrain_material()
	_mat_deco = MeshKit.vertex_material(0.92)
	_mat_water = MeshKit.color_material(Color(0.14, 0.22, 0.25), 0.12, 0.08)
	_mat_grid = MeshKit.unshaded_material(Color(0.96, 0.92, 0.80, 0.16))

	_fill_mesh = _make_fill_mesh(0.84)
	_ring_mesh = _make_ring_mesh(0.78, 0.90, false)
	_dash_mesh = _make_ring_mesh(0.80, 0.90, true)
	_dot_mesh = SphereMesh.new()
	_dot_mesh.radius = 0.08
	_dot_mesh.height = 0.16
	_dot_mesh.radial_segments = 8
	_dot_mesh.rings = 4
	_seg_mesh = BoxMesh.new()
	_seg_mesh.size = Vector3(0.085, 0.03, 1.0)

	_mats["reach"] = MeshKit.unshaded_material(Color(0.30, 0.64, 0.96, 0.28))
	_mats["deploy"] = MeshKit.unshaded_material(Color(0.32, 0.80, 0.44, 0.34))
	_mats["convoy_route"] = MeshKit.unshaded_material(Color(0.95, 0.48, 0.18, 0.72))
	_mats["attack"] = MeshKit.unshaded_material(Color(1.0, 0.20, 0.14, 0.46))
	_mats["range_los"] = MeshKit.unshaded_material(Color(0.35, 0.88, 0.95, 0.42))
	_mats["range_atk"] = MeshKit.unshaded_material(Color(1.0, 0.42, 0.35, 0.46))
	_mats["range_blocked"] = MeshKit.unshaded_material(Color(0.55, 0.55, 0.58, 0.38))
	_mats["threat_1"] = MeshKit.unshaded_material(Color(0.95, 0.25, 0.18, 0.20))
	_mats["threat_2"] = MeshKit.unshaded_material(Color(0.88, 0.08, 0.06, 0.38))
	_mats["enemy_range"] = MeshKit.unshaded_material(Color(1.0, 0.35, 0.18, 0.28))
	_mats["overwatch_zone"] = MeshKit.unshaded_material(Color(1.0, 0.52, 0.08, 0.72))
	_mats["sabotage"] = MeshKit.unshaded_material(Color(0.98, 0.72, 0.20, 0.48))
	_mats["zoc"] = MeshKit.unshaded_material(Color(1.0, 0.55, 0.10, 0.74))
	_mats["drag"] = MeshKit.unshaded_material(Color(0.95, 0.85, 0.30, 0.48))
	_mats["path"] = MeshKit.unshaded_material(Color(1.0, 0.94, 0.62, 0.92))
	_mats["hover"] = MeshKit.unshaded_material(Color(1.0, 0.95, 0.70, 0.78))
	_mats["select"] = MeshKit.unshaded_material(Color(0.40, 0.90, 1.0, 0.88))
	_mats["warn"] = MeshKit.unshaded_material(Color(1.0, 0.12, 0.08, 0.48))
	_mats["ext_closed"] = MeshKit.unshaded_material(Color(0.45, 0.85, 0.45, 0.65))
	_mats["ext_open"] = MeshKit.unshaded_material(Color(0.40, 1.0, 0.45, 0.28))

	_overlay_root = Node3D.new()
	_overlay_root.name = "Overlays"
	add_child(_overlay_root)
	_ext_root = Node3D.new()
	_ext_root.name = "Extraction"
	add_child(_ext_root)
	_wreck_root = Node3D.new()
	_wreck_root.name = "Wrecks"
	add_child(_wreck_root)
	_mine_root = Node3D.new()
	_mine_root.name = "Mines"
	add_child(_mine_root)
	_hover = MeshInstance3D.new()
	_hover.mesh = _ring_mesh
	_hover.material_override = _mats["hover"]
	_hover.visible = false
	_overlay_root.add_child(_hover)
	_build_lock_reticle()
	for i: int in 4:
		var pd: MeshInstance3D = MeshInstance3D.new()
		pd.mesh = _dot_mesh
		pd.material_override = MeshKit.emissive_material(Color(1.0, 0.96, 0.72), 4.0)
		pd.scale = Vector3.ONE * 1.15
		pd.visible = false
		_overlay_root.add_child(pd)
		_path_dots.append(pd)


func _build_lock_reticle() -> void:
	_lock_reticle = Node3D.new()
	_lock_reticle.visible = false
	var kit: MeshKit = MeshKit.new()
	var r0: float = 0.56
	var r1: float = 0.68
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0
		var dir: Vector3 = Vector3(cos(a), 0, sin(a))
		var perp: Vector3 = Vector3(-dir.z, 0, dir.x)
		kit.add_quad(dir * r0 - perp * 0.04, dir * r1 - perp * 0.04, dir * r1 + perp * 0.04, dir * r0 + perp * 0.04, Color.WHITE, Vector3.UP)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = MeshKit.emissive_material(Color(1.0, 0.28, 0.18), 3.5)
	_lock_reticle.add_child(mi)
	var ring: MeshInstance3D = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = 0.54
	tm.outer_radius = 0.59
	tm.rings = 24
	tm.ring_segments = 4
	ring.mesh = tm
	ring.material_override = MeshKit.emissive_material(Color(1.0, 0.35, 0.20), 2.8)
	_lock_reticle.add_child(ring)
	_overlay_root.add_child(_lock_reticle)


func show_lock_reticle(h: Vector2i) -> void:
	if not codes.has(h):
		hide_lock_reticle()
		return
	_lock_reticle.visible = true
	_lock_reticle.position = hex_top(h) + Vector3(0, 0.08, 0)


func hide_lock_reticle() -> void:
	if _lock_reticle:
		_lock_reticle.visible = false


func _process(delta: float) -> void:
	_time += delta
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.0)
	(_mats["ext_open"] as StandardMaterial3D).albedo_color.a = 0.22 + 0.24 * pulse
	(_mats["warn"] as StandardMaterial3D).albedo_color.a = 0.25 + 0.42 * pulse
	(_mats["attack"] as StandardMaterial3D).albedo_color.a = 0.38 + 0.25 * pulse
	if _lock_reticle and _lock_reticle.visible:
		_lock_reticle.rotation.y += delta * 2.2
		_lock_reticle.scale = Vector3.ONE * (1.0 + 0.06 * sin(_time * 6.0))
	if _path_points.size() >= 2:
		var seg_count: int = _path_points.size() - 1
		for i: int in _path_dots.size():
			var u: float = fposmod(_time * 0.75 + float(i) / float(_path_dots.size()), 1.0)
			var fidx: float = u * float(seg_count)
			var sidx: int = mini(int(fidx), seg_count - 1)
			var frac: float = fidx - float(sidx)
			_path_dots[i].position = _path_points[sidx].lerp(_path_points[sidx + 1], frac) + Vector3(0, 0.04, 0)
			_path_dots[i].visible = true
	else:
		for d: MeshInstance3D in _path_dots:
			d.visible = false


func _build_terrain_material() -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	var sh: Shader = load(TERRAIN_SHADER_PATH) as Shader
	mat.shader = sh
	var layers: Array[Array] = [
		["dry_loess", "tex_loess"],
		["mud_road", "tex_mud"],
		["gravel_rubble", "tex_gravel"],
		["autumn_grass", "tex_grass"],
	]
	var all_ok: bool = true
	for pair: Array in layers:
		var folder: String = str(pair[0])
		var prefix: String = str(pair[1])
		var p_alb: String = "%s/%s/albedo.jpg" % [PBR_ROOT, folder]
		var p_nrm: String = "%s/%s/normal.jpg" % [PBR_ROOT, folder]
		var p_rgh: String = "%s/%s/roughness.jpg" % [PBR_ROOT, folder]
		if ResourceLoader.exists(p_alb) and ResourceLoader.exists(p_nrm) and ResourceLoader.exists(p_rgh):
			mat.set_shader_parameter(prefix + "_albedo", load(p_alb))
			mat.set_shader_parameter(prefix + "_normal", load(p_nrm))
			mat.set_shader_parameter(prefix + "_rough", load(p_rgh))
		else:
			all_ok = false
	mat.set_shader_parameter("has_pbr_textures", all_ok)
	return mat


func build(terrain_rows: Array, extraction_hexes: Array[Vector2i]) -> void:
	for c: Node in get_children():
		if c != _overlay_root and c != _ext_root and c != _wreck_root and c != _mine_root:
			c.queue_free()
	for c2: Node in _wreck_root.get_children():
		c2.queue_free()
	_wreck_nodes.clear()
	for c3: Node in _mine_root.get_children():
		c3.queue_free()
	_mine_nodes.clear()
	_terrain_mi = null
	_grid_mi = null
	_foliage = null
	tiles.clear()
	codes.clear()
	height = terrain_rows.size()
	width = String(terrain_rows[0]).length() if height > 0 else 0
	for row: int in height:
		var line: String = String(terrain_rows[row])
		for col: int in width:
			var h: Vector2i = HexLayout.offset_to_axial(col, row)
			codes[h] = line.substr(col, 1)
	_compute_bounds()
	_rebuild_road_segments()
	_rebuild_continuous_terrain()
	_build_hex_grid_lines()
	for h: Vector2i in codes.keys():
		_build_tile(h)
	_foliage = FoliageLayer.new()
	_foliage.name = "FoliageLayer"
	add_child(_foliage)
	_foliage.build(self)
	extraction = extraction_hexes
	_build_extraction()


func _compute_bounds() -> void:
	var mn: Vector3 = Vector3(INF, 0, INF)
	var mx: Vector3 = Vector3(-INF, 0, -INF)
	for h: Vector2i in codes.keys():
		var p: Vector3 = HexLayout.axial_to_world(h)
		mn = Vector3(minf(mn.x, p.x), 0, minf(mn.z, p.z))
		mx = Vector3(maxf(mx.x, p.x), 0, maxf(mx.z, p.z))
	_bounds_min = mn
	_bounds_max = mx


func set_terrain(h: Vector2i, code: String) -> void:
	if not codes.has(h) or codes[h] == code:
		return
	codes[h] = code
	_rebuild_road_segments()
	var wp: Vector3 = HexLayout.axial_to_world(h)
	_patch_continuous_terrain(wp, 3.4)
	_build_tile(h)
	for n: Vector2i in HexLayout.neighbors(h):
		if codes.has(n) and (codes[n] == "R" or codes[n] == "R_BROKEN"):
			_build_tile(n)
	if _foliage != null and is_instance_valid(_foliage):
		_foliage.build(self)


func has_hex(h: Vector2i) -> bool:
	return codes.has(h)


func code_at(h: Vector2i) -> String:
	return str(codes.get(h, "L"))


## 预计算有机弯曲公路网（供地形车辙雕刻与着色器双车辙精确采样）
func _rebuild_road_segments() -> void:
	_road_segments.clear()
	_road_a.clear()
	_road_ab.clear()
	_road_dir.clear()
	_road_l2.clear()
	_road_len.clear()
	_road_s0.clear()
	_road_broken.clear()
	_road_min_x = INF
	_road_max_x = -INF
	_road_min_z = INF
	_road_max_z = -INF
	var visited: Dictionary = {}
	var arc_cursor: float = 0.0
	for h: Vector2i in codes.keys():
		var c: String = str(codes[h])
		if c != "R" and c != "R_BROKEN":
			continue
		var p0_3: Vector3 = HexLayout.axial_to_world(h)
		var p0: Vector2 = Vector2(p0_3.x, p0_3.z)
		var has_link: bool = false
		for n: Vector2i in HexLayout.neighbors(h):
			if not codes.has(n):
				continue
			var nc: String = str(codes[n])
			if nc != "R" and nc != "R_BROKEN":
				continue
			has_link = true
			# 无向边去重
			var key: String = "%d,%d|%d,%d" % [h.x, h.y, n.x, n.y] if (h.x < n.x or (h.x == n.x and h.y < n.y)) else "%d,%d|%d,%d" % [n.x, n.y, h.x, h.y]
			if visited.has(key):
				continue
			visited[key] = true
			var p1_3: Vector3 = HexLayout.axial_to_world(n)
			var p1: Vector2 = Vector2(p1_3.x, p1_3.z)
			var d: Vector2 = p1 - p0
			var seg_len: float = d.length()
			if seg_len < 1e-4:
				continue
			var perp: Vector2 = Vector2(-d.y, d.x) / seg_len
			var mid_raw: Vector2 = (p0 + p1) * 0.5
			var bend: float = _noise.get_noise_2d(mid_raw.x * 0.45 + 5.1, mid_raw.y * 0.45 - 3.7) * 0.14
			var mid: Vector2 = mid_raw + perp * bend
			var broken: float = 1.0 if (c == "R_BROKEN" or nc == "R_BROKEN") else 0.0
			_append_road_seg(p0, mid, arc_cursor, broken)
			arc_cursor += p0.distance_to(mid)
			_append_road_seg(mid, p1, arc_cursor, broken)
			arc_cursor += mid.distance_to(p1)
		if not has_link:
			var broken_single: float = 1.0 if c == "R_BROKEN" else 0.0
			_append_road_seg(p0 - Vector2(0.45, 0.0), p0 + Vector2(0.45, 0.0), arc_cursor, broken_single)
			arc_cursor += 0.9


func _append_road_seg(a: Vector2, b: Vector2, s0: float, broken: float) -> void:
	var ab: Vector2 = b - a
	var l2: float = ab.length_squared()
	if l2 < 1e-6:
		return
	var seg_len: float = sqrt(l2)
	var dir: Vector2 = ab / seg_len
	_road_segments.append({"a": a, "b": b, "s0": s0, "broken": broken})
	_road_a.append(a)
	_road_ab.append(ab)
	_road_dir.append(dir)
	_road_l2.append(l2)
	_road_len.append(seg_len)
	_road_s0.append(s0)
	_road_broken.append(broken)
	_road_min_x = minf(_road_min_x, minf(a.x, b.x) - 2.0)
	_road_max_x = maxf(_road_max_x, maxf(a.x, b.x) + 2.0)
	_road_min_z = minf(_road_min_z, minf(a.y, b.y) - 2.0)
	_road_max_z = maxf(_road_max_z, maxf(a.y, b.y) + 2.0)


## 返回 Vector3(unsigned_dist_to_road, road_arc_s, broken_flag)，距离平滑钳制在 [0.0, 2.0] 杜绝跨三角形插值伪影
func _sample_road_info(wx: float, wz: float) -> Vector3:
	var count: int = _road_a.size()
	if count == 0 or wx < _road_min_x or wx > _road_max_x or wz < _road_min_z or wz > _road_max_z:
		return Vector3(2.0, 0.0, 0.0)
	var p: Vector2 = Vector2(wx, wz)
	var best_d2: float = 4.0 # 2.0m^2 连续平滑裁剪
	var best_dist: float = 2.0
	var best_arc: float = 0.0
	var best_broken: float = 0.0
	for i: int in count:
		var a: Vector2 = _road_a[i]
		var ab: Vector2 = _road_ab[i]
		var ap: Vector2 = p - a
		var t: float = clampf(ap.dot(ab) / _road_l2[i], 0.0, 1.0)
		var diff: Vector2 = p - (a + ab * t)
		var d2: float = diff.length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best_dist = sqrt(d2)
			best_arc = _road_s0[i] + t * _road_len[i]
			best_broken = _road_broken[i]
	return Vector3(best_dist, best_arc, best_broken)


## 连续侵蚀黄土高原地形高度采样（陡崖锐边 + 冲沟雨水棱沟 + 弯曲土路双车辙）
func sample_height(wx: float, wz: float) -> float:
	return _sample_height_with_road(wx, wz, _sample_road_info(wx, wz))


func _sample_height_with_road(wx: float, wz: float, road_info: Vector3) -> float:
	var hc0: Vector2i = HexLayout.world_to_axial(Vector3(wx, 0.0, wz))
	var c0: Vector3 = HexLayout.axial_to_world(hc0)
	var d_center: float = sqrt((wx - c0.x) * (wx - c0.x) + (wz - c0.z) * (wz - c0.z))
	# 格心保持平整以利单位/建筑落位，格边自然扭曲打破六边形机械感
	var wm_raw: float = clampf((d_center - 0.16) / 0.48, 0.0, 1.0)
	var warp_mask: float = wm_raw * wm_raw * (3.0 - 2.0 * wm_raw)
	var wx_w: float = wx + _noise.get_noise_2d(wx * 0.52 + 17.3, wz * 0.52 - 9.1) * 0.34 * warp_mask
	var wz_w: float = wz + _noise.get_noise_2d(wx * 0.52 - 23.7, wz * 0.52 + 14.2) * 0.34 * warp_mask

	var hc: Vector2i = HexLayout.world_to_axial(Vector3(wx_w, 0.0, wz_w))
	var wsum: float = 0.0
	var hsum: float = 0.0
	var h_min: float = INF
	var h_max: float = -INF
	for i: int in 7:
		var hh: Vector2i = hc if i == 0 else hc + HexLayout.DIRECTIONS[i - 1]
		var wp: Vector3 = HexLayout.axial_to_world(hh)
		var dx: float = wx_w - wp.x
		var dz: float = wz_w - wp.z
		# 较锐高斯核（4.1）：台塬与沟底平坦清晰，高差交界形成陡峭黄土冲沟崖壁
		var w: float = exp(-(dx * dx + dz * dz) * 4.1)
		var th: float = TerrainStyle.height(codes[hh]) if codes.has(hh) else 0.18
		hsum += th * w
		wsum += w
		if th < h_min:
			h_min = th
		if th > h_max:
			h_max = th
	var base_h: float = hsum / maxf(wsum, 1e-5)

	# 陡崖几何冲刷棱沟（仅在显著高差过渡带上雕刻纵向侵蚀凹凸）
	var h_span: float = h_max - h_min
	var cliff_flute: float = 0.0
	if h_span > 0.24:
		var frac: float = clampf((base_h - h_min) / h_span, 0.0, 1.0)
		var wall_mask: float = clampf(4.0 * frac * (1.0 - frac), 0.0, 1.0)
		var ridge: float = 1.0 - absf(_erosion_noise.get_noise_2d(wx * 2.15, wz * 2.15))
		cliff_flute = (ridge - 0.52) * wall_mask * minf(h_span, 1.35) * 0.24

	# 黄土台塬细微起伏（建筑与道路格心放缓）
	var code0: String = str(codes.get(hc0, "L"))
	var micro_amp: float = 0.016 if (code0 == "V" or code0 == "B" or code0 == "R") else 0.036
	var micro: float = _noise.get_noise_2d(wx * 2.4, wz * 2.4) * micro_amp

	# 弯曲土路物理双车辙与路肩土埂雕刻
	var road_offset: float = 0.0
	var rd: float = absf(road_info.x)
	if rd < 0.56:
		var rut_t: float = (rd - 0.175) / 0.068
		var rut: float = exp(-rut_t * rut_t)
		var crown_t: float = rd / 0.095
		var crown: float = exp(-crown_t * crown_t)
		var berm_t: float = (rd - 0.37) / 0.082
		var berm: float = exp(-berm_t * berm_t)
		road_offset = -rut * 0.036 + crown * 0.012 + berm * 0.022
		if road_info.z > 0.5 and rd < 0.36:
			road_offset += _erosion_noise.get_noise_2d(wx * 3.8, wz * 3.8) * 0.055

	return base_h + cliff_flute + micro + road_offset


## 局部地形坡度采样（0 = 平坦，1 = 垂直陡崖，供植被/灌木/碎石分布使用）
func sample_slope(wx: float, wz: float) -> float:
	var eps: float = 0.18
	var hl: float = sample_height(wx - eps, wz)
	var hr: float = sample_height(wx + eps, wz)
	var hd: float = sample_height(wx, wz - eps)
	var hu: float = sample_height(wx, wz + eps)
	var n: Vector3 = Vector3(hl - hr, 2.0 * eps, hd - hu).normalized()
	return clampf(1.0 - n.y, 0.0, 1.0)


func is_near_road(wx: float, wz: float, margin: float = 0.44) -> bool:
	return absf(_sample_road_info(wx, wz).x) < margin


## 4 通道 Splatmap 权重（R=dry_loess, G=mud_road, B=gravel_rubble, A=autumn_grass）
func _code_splat(code: String) -> Color:
	match code:
		"R":
			return Color(0.10, 0.82, 0.08, 0.0)
		"R_BROKEN":
			return Color(0.12, 0.56, 0.32, 0.0)
		"S":
			return Color(0.18, 0.02, 0.0, 0.80)
		"S_BURNT":
			return Color(0.42, 0.28, 0.20, 0.10)
		"H":
			return Color(0.32, 0.0, 0.58, 0.10)
		"G":
			return Color(0.24, 0.34, 0.10, 0.32)
		"V":
			return Color(0.45, 0.10, 0.35, 0.10)
		"V_RUIN", "B":
			return Color(0.22, 0.08, 0.66, 0.04)
		_:
			return Color(0.76, 0.02, 0.08, 0.14)


func _sample_splat(wx: float, wz: float) -> Color:
	var hc: Vector2i = HexLayout.world_to_axial(Vector3(wx, 0.0, wz))
	var wsum: float = 0.0
	var r: float = 0.0
	var g: float = 0.0
	var b: float = 0.0
	var a: float = 0.0
	for i: int in 7:
		var hh: Vector2i = hc if i == 0 else hc + HexLayout.DIRECTIONS[i - 1]
		var wp: Vector3 = HexLayout.axial_to_world(hh)
		var dx: float = wx - wp.x
		var dz: float = wz - wp.z
		var w: float = exp(-(dx * dx + dz * dz) * 2.35)
		var sp: Color = _code_splat(codes[hh]) if codes.has(hh) else Color(0.75, 0.0, 0.15, 0.10)
		r += sp.r * w
		g += sp.g * w
		b += sp.b * w
		a += sp.a * w
		wsum += w
	var inv: float = 1.0 / maxf(wsum, 1e-5)
	var jitter: float = _noise.get_noise_2d(wx * 1.9 + 13.0, wz * 1.9 - 7.0) * 0.10
	r = maxf(0.0, r * inv + jitter)
	g = maxf(0.0, g * inv)
	b = maxf(0.0, b * inv - jitter * 0.5)
	a = maxf(0.0, a * inv + jitter * 0.4)
	var tot: float = maxf(r + g + b + a, 1e-4)
	return Color(r / tot, g / tot, b / tot, a / tot)


func top_y(h: Vector2i) -> float:
	var p: Vector3 = HexLayout.axial_to_world(h)
	return sample_height(p.x, p.z)


func hex_top(h: Vector2i) -> Vector3:
	var p: Vector3 = HexLayout.axial_to_world(h)
	return Vector3(p.x, sample_height(p.x, p.z), p.z)


func board_center() -> Vector3:
	return (_bounds_min + _bounds_max) * 0.5


func board_extent() -> Vector3:
	return _bounds_max - _bounds_min


# ---------------------------------------------------------------- 连续起伏地形网格

func _rebuild_continuous_terrain() -> void:
	if _terrain_mi != null and is_instance_valid(_terrain_mi):
		_terrain_mi.queue_free()
	var pad: float = 7.5
	var x0: float = _bounds_min.x - pad
	var x1: float = _bounds_max.x + pad
	var z0: float = _bounds_min.z - pad
	var z1: float = _bounds_max.z + pad
	var span_w: float = x1 - x0
	var step: float = 0.22
	if span_w >= 48.0:
		step = 0.40
	elif span_w >= 38.0:
		step = 0.34
	var nx: int = maxi(8, int(ceil((x1 - x0) / step)))
	var nz: int = maxi(8, int(ceil((z1 - z0) / step)))
	var dx: float = (x1 - x0) / float(nx)
	var dz: float = (z1 - z0) / float(nz)
	_t_x0 = x0
	_t_z0 = z0
	_t_dx = dx
	_t_dz = dz
	_t_nx = nx
	_t_nz = nz
	var cols: int = nx + 1
	var vcount: int = cols * (nz + 1)
	_t_verts.resize(vcount)
	_t_norms.resize(vcount)
	_t_tangents.resize(vcount * 4)
	_t_colors.resize(vcount)
	_t_uvs.resize(vcount)
	_t_uv2s.resize(vcount)
	_fill_terrain_rect(0, nx, 0, nz)
	_recompute_terrain_normals_rect(0, nx, 0, nz)
	_t_indices.resize(nx * nz * 6)
	var k: int = 0
	for iz: int in nz:
		for ix: int in nx:
			var a: int = iz * cols + ix
			var b: int = a + 1
			var c: int = a + cols
			var d: int = c + 1
			_t_indices[k] = a; _t_indices[k + 1] = b; _t_indices[k + 2] = d
			_t_indices[k + 3] = a; _t_indices[k + 4] = d; _t_indices[k + 5] = c
			k += 6
	_commit_terrain_mesh()


func _patch_continuous_terrain(center_w: Vector3, radius: float) -> void:
	if _t_verts.is_empty() or _t_nx <= 0 or _t_nz <= 0:
		_rebuild_continuous_terrain()
		return
	var ix0: int = clampi(int(floor((center_w.x - radius - _t_x0) / _t_dx)), 0, _t_nx)
	var ix1: int = clampi(int(ceil((center_w.x + radius - _t_x0) / _t_dx)), 0, _t_nx)
	var iz0: int = clampi(int(floor((center_w.z - radius - _t_z0) / _t_dz)), 0, _t_nz)
	var iz1: int = clampi(int(ceil((center_w.z + radius - _t_z0) / _t_dz)), 0, _t_nz)
	_fill_terrain_rect(ix0, ix1, iz0, iz1)
	_recompute_terrain_normals_rect(maxi(0, ix0 - 1), mini(_t_nx, ix1 + 1), maxi(0, iz0 - 1), mini(_t_nz, iz1 + 1))
	_commit_terrain_mesh()


func _fill_terrain_rect(ix0: int, ix1: int, iz0: int, iz1: int) -> void:
	var cols: int = _t_nx + 1
	for iz: int in range(iz0, iz1 + 1):
		var wz: float = _t_z0 + float(iz) * _t_dz
		var ez: float = maxf(0.0, maxf(_bounds_min.z - 1.2 - wz, wz - (_bounds_max.z + 1.2)))
		for ix: int in range(ix0, ix1 + 1):
			var wx: float = _t_x0 + float(ix) * _t_dx
			var idx: int = iz * cols + ix
			var rinfo: Vector3 = _sample_road_info(wx, wz)
			var wy: float = _sample_height_with_road(wx, wz, rinfo)
			# 外围晋北黄土丘陵与冲沟自然延伸裙边
			var ex: float = maxf(0.0, maxf(_bounds_min.x - 1.2 - wx, wx - (_bounds_max.x + 1.2)))
			var edge_d: float = maxf(ex, ez)
			var edge_t: float = clampf(edge_d / 4.2, 0.0, 1.0)
			if edge_t > 0.0:
				var outer_hills: float = 0.12 + _noise.get_noise_2d(wx * 0.38, wz * 0.38) * 1.15 + maxf(0.0, edge_d - 3.5) * 0.09
				wy = lerpf(wy, outer_hills, edge_t * edge_t)
			_t_verts[idx] = Vector3(wx, wy, wz)
			_t_colors[idx] = _sample_splat(wx, wz).lerp(Color(0.76, 0.0, 0.14, 0.10), edge_t)
			_t_uvs[idx] = Vector2(wx, wz)
			_t_uv2s[idx] = Vector2(rinfo.x, rinfo.y)


func _recompute_terrain_normals_rect(ix0: int, ix1: int, iz0: int, iz1: int) -> void:
	var cols: int = _t_nx + 1
	for iz: int in range(iz0, iz1 + 1):
		var iz_d: int = maxi(0, iz - 1)
		var iz_u: int = mini(_t_nz, iz + 1)
		var span_z: float = float(iz_u - iz_d) * _t_dz
		for ix: int in range(ix0, ix1 + 1):
			var ix_l: int = maxi(0, ix - 1)
			var ix_r: int = mini(_t_nx, ix + 1)
			var span_x: float = float(ix_r - ix_l) * _t_dx
			var idx: int = iz * cols + ix
			var hl: float = _t_verts[iz * cols + ix_l].y
			var hr: float = _t_verts[iz * cols + ix_r].y
			var hd: float = _t_verts[iz_d * cols + ix].y
			var hu: float = _t_verts[iz_u * cols + ix].y
			var n: Vector3 = Vector3((hl - hr) / span_x, 1.0, (hd - hu) / span_z).normalized()
			_t_norms[idx] = n
			var t_raw: Vector3 = Vector3(1.0, 0.0, 0.0) - n * n.x
			var t: Vector3 = t_raw.normalized() if t_raw.length_squared() > 1e-6 else Vector3(0.0, 0.0, 1.0)
			var ti: int = idx * 4
			_t_tangents[ti] = t.x
			_t_tangents[ti + 1] = t.y
			_t_tangents[ti + 2] = t.z
			_t_tangents[ti + 3] = -1.0


func _commit_terrain_mesh() -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _t_verts
	arrays[Mesh.ARRAY_NORMAL] = _t_norms
	arrays[Mesh.ARRAY_TANGENT] = _t_tangents
	arrays[Mesh.ARRAY_COLOR] = _t_colors
	arrays[Mesh.ARRAY_TEX_UV] = _t_uvs
	arrays[Mesh.ARRAY_TEX_UV2] = _t_uv2s
	arrays[Mesh.ARRAY_INDEX] = _t_indices
	var am: ArrayMesh = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _mat_terrain != null:
		_mat_terrain.set_shader_parameter("board_width", width)
		_mat_terrain.set_shader_parameter("board_height", height)
	if _terrain_mi == null or not is_instance_valid(_terrain_mi):
		_terrain_mi = MeshInstance3D.new()
		_terrain_mi.name = "ContinuousTerrain"
		_terrain_mi.material_override = _mat_terrain
		_terrain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(_terrain_mi)
	_terrain_mi.mesh = am


func _build_hex_grid_lines() -> void:
	if _grid_mi != null and is_instance_valid(_grid_mi):
		_grid_mi.queue_free()
	# M3.6 像素级抗锯齿贴地六角网格已移入 terrain_pbr.gdshader 直接渲染（零穿模/零悬空），
	# 此处保留 _grid_mi 节点作为显隐开关状态句柄，确保与 set_grid_visible 及冒烟测试 100% 兼容。
	_grid_mi = MeshInstance3D.new()
	_grid_mi.name = "TacticalHexGrid"
	_grid_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grid_mi.visible = true
	if _mat_terrain != null:
		_mat_terrain.set_shader_parameter("show_hex_grid", true)
	add_child(_grid_mi)


func set_grid_visible(v: bool) -> void:
	if _grid_mi != null and is_instance_valid(_grid_mi):
		_grid_mi.visible = v
	if _mat_terrain != null:
		_mat_terrain.set_shader_parameter("show_hex_grid", v)


# ---------------------------------------------------------------- 每格装饰与拾取碰撞

func _build_tile(h: Vector2i) -> void:
	if tiles.has(h):
		var old: Node3D = tiles[h]
		old.queue_free()
	var code: String = codes[h]
	var node: Node3D = Node3D.new()
	node.name = "Tile_%d_%d" % [h.x, h.y]
	var wp: Vector3 = HexLayout.axial_to_world(h)
	var cy: float = sample_height(wp.x, wp.z)
	node.position = Vector3(wp.x, 0.0, wp.z)
	add_child(node)
	tiles[h] = node
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = HexLayout.hex_hash(h) * 31 + code.unicode_at(0)
	var kit: MeshKit = MeshKit.new()
	match code:
		"S":
			pass # M2.7 由 FoliageLayer MultiMesh 茂密秋日高粱丛统一渲染
		"S_BURNT":
			_deco_burnt_sorghum(kit, rng, wp)
		"V":
			if not ModelLibrary.has_model("loess_village_house"):
				_deco_village(kit, rng, cy)
		"V_RUIN":
			_deco_ruin(kit, rng, cy)
		"H":
			pass # M2.7 由 FoliageLayer 碎石与山柏渲染
		"G":
			pass # M2.7 由 FoliageLayer 沟壑灌草与砾石渲染
		"R":
			_deco_road(kit, rng, cy, h)
		"R_BROKEN":
			_deco_broken_road(kit, rng, cy, h)
		"B":
			if not ModelLibrary.has_model("entrench_sandbags"):
				_deco_tower_base(kit, rng, cy)
		"L":
			pass # M2.7 由 FoliageLayer 荒草与土石渲染
	var am: ArrayMesh = kit.commit()
	if am.get_surface_count() > 0:
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = am
		mi.material_override = _mat_deco
		node.add_child(mi)
	if code == "V" and ModelLibrary.has_model("loess_village_house"):
		var v_yaw: float = float(rng.randi_range(0, 5)) * 60.0
		var v_model: Node3D = ModelLibrary.instantiate("loess_village_house", -1.0, v_yaw)
		if v_model != null:
			v_model.position = Vector3(0.0, cy - 0.02, 0.0)
			node.add_child(v_model)
	if code == "B" and ModelLibrary.has_model("entrench_sandbags"):
		for si: int in 3:
			var ang: float = deg_to_rad(135.0 + float(si) * 95.0)
			var sx: float = cos(ang) * 0.76
			var sz: float = sin(ang) * 0.76
			if sample_slope(wp.x + sx, wp.z + sz) > 0.38:
				sx = cos(ang) * 0.62
				sz = sin(ang) * 0.62
			var sy: float = sample_height(wp.x + sx, wp.z + sz)
			var sb: Node3D = ModelLibrary.instantiate("entrench_sandbags", 0.22, rad_to_deg(-ang) + 90.0)
			if sb != null:
				sb.position = Vector3(sx, sy - 0.03, sz)
				node.add_child(sb)
	if code == "W":
		var wk: MeshKit = MeshKit.new()
		var c: Vector3 = Vector3(0, -0.26, 0)
		for i: int in 6:
			wk.add_tri(c, HexLayout.corner(i, 0.96) + c, HexLayout.corner((i + 1) % 6, 0.96) + c, Color.WHITE, Vector3.UP)
		var wm: MeshInstance3D = MeshInstance3D.new()
		wm.mesh = wk.commit()
		wm.material_override = _mat_water
		node.add_child(wm)
	# 拾取碰撞
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = PICK_LAYER
	body.collision_mask = 0
	body.set_meta("hex", h)
	var shape: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	var pts: PackedVector3Array = PackedVector3Array()
	var bot_y: float = minf(-0.9, cy - 0.5)
	for i: int in 6:
		var cc: Vector3 = HexLayout.corner(i, TILE_R)
		pts.append(cc + Vector3(0, bot_y, 0))
		pts.append(cc + Vector3(0, cy + 0.04, 0))
	shape.points = pts
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	node.add_child(body)


func _rand_point(rng: RandomNumberGenerator, max_r: float) -> Vector3:
	var a: float = rng.randf() * TAU
	var r: float = sqrt(rng.randf()) * max_r
	return Vector3(cos(a) * r, 0, sin(a) * r)


func _deco_sorghum(kit: MeshKit, rng: RandomNumberGenerator, wp: Vector3) -> void:
	for i: int in 24:
		var p: Vector3 = _rand_point(rng, 0.78)
		var y: float = sample_height(wp.x + p.x, wp.z + p.z)
		var hh: float = rng.randf_range(0.36, 0.54)
		var stalk: Color = MeshKit.jitter(Color(0.45, 0.42, 0.22), rng, 0.05)
		kit.add_box(p + Vector3(0, y + hh * 0.5, 0), Vector3(0.024, hh, 0.024), stalk, rng.randf() * TAU)
		var head: Color = MeshKit.jitter(Color(0.46, 0.18, 0.12), rng, 0.04)
		kit.add_box(p + Vector3(0, y + hh + 0.035, 0), Vector3(0.05, 0.09, 0.05), head, rng.randf() * TAU)


func _deco_burnt_sorghum(kit: MeshKit, rng: RandomNumberGenerator, wp: Vector3) -> void:
	for i: int in 14:
		var p: Vector3 = _rand_point(rng, 0.72)
		var y: float = sample_height(wp.x + p.x, wp.z + p.z)
		var hh: float = rng.randf_range(0.05, 0.14)
		kit.add_box(p + Vector3(0, y + hh * 0.5, 0), Vector3(0.024, hh, 0.024), MeshKit.jitter(Color(0.14, 0.12, 0.11), rng, 0.03), rng.randf() * TAU)


func _deco_village(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	var wall: Color = Color(0.55, 0.45, 0.34)
	var roof: Color = Color(0.30, 0.28, 0.26)
	var base_yaw: float = float(rng.randi_range(0, 5)) * PI / 3.0
	var spots: Array[Vector3] = [Vector3(-0.24, 0, -0.18), Vector3(0.26, 0, -0.06)]
	for p0: Vector3 in spots:
		var p: Vector3 = p0.rotated(Vector3.UP, base_yaw)
		kit.add_box(p + Vector3(0, top_h + 0.10, 0), Vector3(0.36, 0.20, 0.24), wall, base_yaw)
		kit.add_box(p + Vector3(0, top_h + 0.22, 0), Vector3(0.40, 0.04, 0.28), roof, base_yaw)


func _deco_ruin(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	var wall: Color = Color(0.42, 0.36, 0.30)
	for i: int in 4:
		var p: Vector3 = _rand_point(rng, 0.52)
		var hh: float = rng.randf_range(0.06, 0.14)
		kit.add_box(p + Vector3(0, top_h + hh * 0.5, 0), Vector3(rng.randf_range(0.2, 0.34), hh, 0.06), MeshKit.jitter(wall, rng, 0.04), rng.randf() * TAU)
	for i2: int in 8:
		var p2: Vector3 = _rand_point(rng, 0.65)
		kit.add_box(p2 + Vector3(0, top_h + 0.025, 0), Vector3(0.08, 0.05, 0.08), Color(0.30, 0.28, 0.25), rng.randf() * TAU)


func _deco_highland(kit: MeshKit, rng: RandomNumberGenerator, wp: Vector3) -> void:
	for i: int in rng.randi_range(3, 6):
		var p: Vector3 = _rand_point(rng, 0.72)
		var y: float = sample_height(wp.x + p.x, wp.z + p.z)
		kit.add_prism(p + Vector3(0, y - 0.02, 0), rng.randf_range(0.06, 0.12), rng.randf_range(0.05, 0.12), 5, Color(0.44, 0.41, 0.36), Color(0.35, 0.32, 0.28), rng.randf() * TAU)


func _deco_gully(kit: MeshKit, rng: RandomNumberGenerator, wp: Vector3) -> void:
	for i: int in rng.randi_range(4, 7):
		var p: Vector3 = _rand_point(rng, 0.72)
		var y: float = sample_height(wp.x + p.x, wp.z + p.z)
		kit.add_prism(p + Vector3(0, y - 0.01, 0), rng.randf_range(0.06, 0.11), rng.randf_range(0.07, 0.16), 5, MeshKit.jitter(Color(0.26, 0.30, 0.18), rng, 0.04), Color(0.20, 0.24, 0.14), rng.randf() * TAU)


func _deco_road(kit: MeshKit, rng: RandomNumberGenerator, _top_h: float, h: Vector2i) -> void:
	# 弯曲黄土公路主体由连续网格物理车辙 + PBR 着色器呈现，此处仅在路肩外侧偶置木质电线杆（绝不侵入路面）
	if rng.randf() < 0.28:
		var wp: Vector3 = HexLayout.axial_to_world(h)
		for _try: int in 6:
			var p: Vector3 = Vector3(0.76, 0, 0).rotated(Vector3.UP, rng.randf() * TAU)
			if not is_near_road(wp.x + p.x, wp.z + p.z, 0.50) and sample_slope(wp.x + p.x, wp.z + p.z) < 0.35:
				var py: float = sample_height(wp.x + p.x, wp.z + p.z)
				kit.add_box(p + Vector3(0, py + 0.30, 0), Vector3(0.032, 0.64, 0.032), Color(0.28, 0.22, 0.16))
				kit.add_box(p + Vector3(0, py + 0.56, 0), Vector3(0.20, 0.022, 0.022), Color(0.28, 0.22, 0.16))
				break


func _deco_broken_road(kit: MeshKit, rng: RandomNumberGenerator, top_h: float, h: Vector2i) -> void:
	_deco_road(kit, rng, top_h, h)
	kit.add_box(Vector3(0, top_h + 0.018, 0), Vector3(0.65, 0.03, 0.22), Color(0.20, 0.16, 0.12), 0.4)
	for i: int in 4:
		var a: float = float(i) * 1.1 + 0.3
		var p: Vector3 = Vector3(cos(a) * 0.28, top_h + 0.08, sin(a) * 0.22)
		kit.add_box(p, Vector3(0.28, 0.05, 0.05), Color(0.36, 0.25, 0.14), a)


func _deco_tower_base(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	for i: int in 8:
		var a: float = TAU * float(i) / 8.0
		var p: Vector3 = Vector3(cos(a), 0, sin(a)) * 0.72
		kit.add_box(p + Vector3(0, top_h + 0.04, 0), Vector3(0.16, 0.08, 0.1), MeshKit.jitter(Color(0.38, 0.36, 0.33), rng, 0.04), a)


func _deco_loess(kit: MeshKit, rng: RandomNumberGenerator, wp: Vector3) -> void:
	for i: int in rng.randi_range(1, 3):
		var p: Vector3 = _rand_point(rng, 0.72)
		var y: float = sample_height(wp.x + p.x, wp.z + p.z)
		kit.add_prism(p + Vector3(0, y - 0.01, 0), rng.randf_range(0.04, 0.07), rng.randf_range(0.04, 0.08), 5, Color(0.42, 0.39, 0.24), Color(0.34, 0.32, 0.20), rng.randf() * TAU)


func sync_wrecks(wrecks: Dictionary) -> void:
	for h: Variant in wrecks.keys():
		var vh: Vector2i = h
		if _wreck_nodes.has(vh) or not codes.has(vh):
			continue
		var node: Node3D = Node3D.new()
		node.position = hex_top(vh)
		var kit: MeshKit = MeshKit.new()
		var charred: Color = Color(0.16, 0.15, 0.14)
		kit.add_box(Vector3(0.18, 0.08, -0.14), Vector3(0.24, 0.12, 0.46), charred, 0.55)
		kit.add_box(Vector3(-0.18, 0.06, 0.16), Vector3(0.16, 0.08, 0.22), charred.darkened(0.1), -0.4)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = kit.commit()
		mi.material_override = MeshKit.vertex_material(0.9)
		node.add_child(mi)
		# 燃烧残骸持久黑烟柱（冷峻战场焦点）
		var smoke: CPUParticles3D = CPUParticles3D.new()
		smoke.amount = 22
		smoke.lifetime = 3.2
		smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		smoke.emission_sphere_radius = 0.12
		smoke.direction = Vector3(0.18, 1.0, 0.08)
		smoke.spread = 14.0
		smoke.initial_velocity_min = 0.35
		smoke.initial_velocity_max = 0.55
		smoke.gravity = Vector3(0.08, 0.05, 0.0)
		var sm: SphereMesh = SphereMesh.new()
		sm.radius = 0.10
		sm.height = 0.20
		sm.radial_segments = 6
		sm.rings = 3
		var smat: StandardMaterial3D = StandardMaterial3D.new()
		smat.albedo_color = Color(0.12, 0.11, 0.10, 0.65)
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.material = smat
		smoke.mesh = sm
		smoke.position = Vector3(0, 0.18, 0)
		node.add_child(smoke)
		_wreck_root.add_child(node)
		_wreck_nodes[vh] = node


func sync_mines(mines: Dictionary) -> void:
	# 清理已引爆或已移除的地雷节点
	var to_remove: Array[Vector2i] = []
	for h: Variant in _mine_nodes.keys():
		if not mines.has(h):
			to_remove.append(h)
	for rh: Vector2i in to_remove:
		var old: Node = _mine_nodes[rh]
		if is_instance_valid(old):
			old.queue_free()
		_mine_nodes.erase(rh)
	# 为新埋设的地雷生成 3D 模型（优先 Tripo GLB，缺失时无缝回退战术标记）
	for h: Variant in mines.keys():
		var vh: Vector2i = h
		if _mine_nodes.has(vh) or not codes.has(vh):
			continue
		var m_data: Dictionary = mines[vh] if mines[vh] is Dictionary else {}
		var m_kind: String = str(m_data.get("kind", "stone_mine"))
		var node: Node3D = Node3D.new()
		node.name = "Mine_%d_%d" % [vh.x, vh.y]
		node.position = hex_top(vh)
		var ring_col: Color = Color(1.0, 0.36, 0.16) if m_kind == "tripwire_mine" else Color(0.95, 0.74, 0.22)
		var glb_node: Node3D = ModelLibrary.instantiate("improvised_landmine", 0.24) if ModelLibrary.has_model("improvised_landmine") else null
		if glb_node != null:
			node.add_child(glb_node)
		else:
			var kit: MeshKit = MeshKit.new()
			# 低矮伪装土堆 + 土造石雷/反车雷本体 + 引信触角
			kit.add_prism(Vector3(0, 0.0, 0), 0.22, 0.055, 7, Color(0.46, 0.38, 0.26), Color(0.36, 0.30, 0.20), 0.25)
			var body_col: Color = Color(0.28, 0.26, 0.24) if m_kind == "tripwire_mine" else Color(0.48, 0.46, 0.42)
			kit.add_prism(Vector3(0, 0.045, 0), 0.13, 0.065, 8, body_col, body_col.darkened(0.18), 0.1)
			kit.add_box(Vector3(0, 0.12, 0), Vector3(0.036, 0.045, 0.036), Color(0.65, 0.22, 0.14))
			if m_kind == "tripwire_mine":
				kit.add_box(Vector3(0, 0.08, 0), Vector3(0.36, 0.018, 0.018), Color(0.55, 0.44, 0.28), 0.5)
			var mi: MeshInstance3D = MeshInstance3D.new()
			mi.mesh = kit.commit()
			mi.material_override = MeshKit.vertex_material(0.88)
			node.add_child(mi)
		# 45° 俯视可辨识的己方战术雷区细环
		var ring: MeshInstance3D = MeshInstance3D.new()
		var tm: TorusMesh = TorusMesh.new()
		tm.inner_radius = 0.24
		tm.outer_radius = 0.285
		tm.rings = 20
		tm.ring_segments = 4
		ring.mesh = tm
		var rmat: StandardMaterial3D = MeshKit.emissive_material(ring_col, 2.2)
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.albedo_color.a = 0.85
		ring.material_override = rmat
		ring.position = Vector3(0, 0.03, 0)
		node.add_child(ring)
		_mine_root.add_child(node)
		_mine_nodes[vh] = node


# ---------------------------------------------------------------- 撤离区

func _build_extraction() -> void:
	for c: Node in _ext_root.get_children():
		c.queue_free()
	if extraction.is_empty():
		return
	var sum: Vector3 = Vector3.ZERO
	for h: Vector2i in extraction:
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = _fill_mesh if extraction_open else _dash_mesh
		mi.material_override = _mats["ext_open"] if extraction_open else _mats["ext_closed"]
		mi.position = hex_top(h) + Vector3(0, 0.04, 0)
		_ext_root.add_child(mi)
		sum += hex_top(h)
	var center: Vector3 = sum / float(extraction.size())
	var lb: Label3D = Label3D.new()
	lb.text = "撤离区（已开放）" if extraction_open else "撤离区（主目标完成后开放）"
	lb.font_size = 42
	lb.pixel_size = 0.006
	lb.outline_size = 10
	lb.modulate = Color(0.75, 1.0, 0.70) if extraction_open else Color(0.85, 0.92, 0.80)
	lb.outline_modulate = Color(0.04, 0.08, 0.03, 0.92)
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.position = center + Vector3(0, 1.35, 0)
	_ext_root.add_child(lb)


func set_extraction_open(v: bool) -> void:
	extraction_open = v
	_build_extraction()


# ---------------------------------------------------------------- 高亮

func _make_fill_mesh(r: float) -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	for i: int in 6:
		kit.add_tri(Vector3.ZERO, HexLayout.corner(i, r), HexLayout.corner((i + 1) % 6, r), Color.WHITE, Vector3.UP)
	return kit.commit()


func _make_ring_mesh(r0: float, r1: float, dashed: bool) -> ArrayMesh:
	var kit: MeshKit = MeshKit.new()
	var seg: int = 24
	for i: int in seg:
		if dashed and i % 2 == 1:
			continue
		var a0: float = TAU * float(i) / float(seg) - PI / 6.0
		var a1: float = TAU * float(i + 1) / float(seg) - PI / 6.0
		kit.add_quad(_hex_edge_point(a0, r0), _hex_edge_point(a0, r1), _hex_edge_point(a1, r1), _hex_edge_point(a1, r0), Color.WHITE, Vector3.UP)
	return kit.commit()


func _hex_edge_point(a: float, r: float) -> Vector3:
	var sector: float = fposmod(a + PI / 6.0, PI / 3.0) - PI / 6.0
	var apothem: float = r * cos(PI / 6.0)
	var d: float = apothem / cos(sector)
	return Vector3(cos(a) * d, 0, sin(a) * d)


func _pool_get(kind: String, mesh: Mesh) -> MeshInstance3D:
	if not _pools.has(kind):
		_pools[kind] = []
		_pool_used[kind] = 0
	var arr: Array = _pools[kind]
	var used: int = _pool_used[kind]
	var mi: MeshInstance3D
	if used < arr.size():
		mi = arr[used]
	else:
		mi = MeshInstance3D.new()
		_overlay_root.add_child(mi)
		arr.append(mi)
	mi.mesh = mesh
	mi.visible = true
	mi.scale = Vector3.ONE
	mi.rotation = Vector3.ZERO
	_pool_used[kind] = used + 1
	return mi


func clear_highlights(kind: String = "") -> void:
	if kind == "" or kind == "path":
		_path_points.clear()
	for k: String in _pools.keys():
		if kind != "" and k != kind:
			continue
		for mi: MeshInstance3D in _pools[k]:
			mi.visible = false
		_pool_used[k] = 0


func show_hexes(kind: String, hexes: Array, style: String = "fill", lift: float = 0.045) -> void:
	clear_highlights(kind)
	var mesh: Mesh = _fill_mesh
	if style == "ring":
		mesh = _ring_mesh
	elif style == "dash":
		mesh = _dash_mesh
	for h: Vector2i in hexes:
		if not codes.has(h):
			continue
		var mi: MeshInstance3D = _pool_get(kind, mesh)
		mi.material_override = _mats[kind] if _mats.has(kind) else _mats["reach"]
		mi.position = hex_top(h) + Vector3(0, lift, 0)


func show_path(path: Array, kind: String = "path") -> void:
	clear_highlights(kind)
	if kind == "path":
		_path_points.clear()
	if path.size() < 2:
		return
	for i: int in path.size():
		var h: Vector2i = path[i]
		var p1: Vector3 = hex_top(h) + Vector3(0, 0.11, 0)
		if kind == "path":
			_path_points.append(p1)
		var dot: MeshInstance3D = _pool_get(kind, _dot_mesh)
		dot.material_override = _mats[kind] if _mats.has(kind) else _mats["path"]
		dot.position = p1
		dot.scale = Vector3.ONE * (1.35 if i == path.size() - 1 else 0.72)
		if i + 1 < path.size():
			var p2: Vector3 = hex_top(path[i + 1]) + Vector3(0, 0.11, 0)
			var seg: MeshInstance3D = _pool_get(kind, _seg_mesh)
			seg.material_override = _mats[kind] if _mats.has(kind) else _mats["path"]
			var mid: Vector3 = (p1 + p2) * 0.5
			seg.position = mid
			var d: float = p1.distance_to(p2)
			if d > 0.02:
				seg.look_at_from_position(mid, p2, Vector3.UP)
				seg.scale = Vector3(1.0, 1.0, d)


func set_hover(h: Vector2i, visible_flag: bool) -> void:
	_hover.visible = visible_flag and codes.has(h)
	if _hover.visible:
		_hover.position = hex_top(h) + Vector3(0, 0.055, 0)
