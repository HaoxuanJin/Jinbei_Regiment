class_name HexBoard
extends Node3D
## 程序化低多边形六角地形沙盘：带厚度的地形块 + 装饰 + 高亮层 + 拾取碰撞。

const TILE_R: float = 0.985
const PICK_LAYER: int = 1

var width: int = 0
var height: int = 0
var codes: Dictionary = {}          # Vector2i -> String
var tiles: Dictionary = {}          # Vector2i -> Node3D
var extraction: Array[Vector2i] = []
var extraction_open: bool = false

var _mat_terrain: StandardMaterial3D
var _mat_water: StandardMaterial3D
var _overlay_root: Node3D
var _ext_root: Node3D
var _wreck_root: Node3D
var _wreck_nodes: Dictionary = {}   # Vector2i -> Node3D
var _hover: MeshInstance3D
var _lock_reticle: Node3D
var _path_points: Array[Vector3] = []
var _path_dots: Array[MeshInstance3D] = []
var _pools: Dictionary = {}         # name -> Array[MeshInstance3D]
var _pool_used: Dictionary = {}     # name -> int
var _fill_mesh: ArrayMesh
var _ring_mesh: ArrayMesh
var _dash_mesh: ArrayMesh
var _dot_mesh: SphereMesh
var _seg_mesh: BoxMesh
var _mats: Dictionary = {}
var _time: float = 0.0


func _ready() -> void:
	_mat_terrain = MeshKit.vertex_material(0.95)
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.frequency = 0.08
	var tex: NoiseTexture2D = NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.width = 256
	tex.height = 256
	var grad: Gradient = Gradient.new()
	grad.set_color(0, Color(0.82, 0.82, 0.82))
	grad.set_color(1, Color(1.0, 1.0, 1.0))
	tex.color_ramp = grad
	_mat_terrain.albedo_texture = tex
	_mat_terrain.uv1_triplanar = true
	_mat_terrain.uv1_world_triplanar = true
	_mat_terrain.uv1_scale = Vector3(0.6, 0.6, 0.6)
	_mat_water = MeshKit.color_material(Color(0.20, 0.30, 0.34), 0.12, 0.05)
	_mat_water.albedo_color = Color(0.17, 0.27, 0.31)
	_fill_mesh = _make_fill_mesh(0.84)
	_ring_mesh = _make_ring_mesh(0.78, 0.9, false)
	_dash_mesh = _make_ring_mesh(0.80, 0.9, true)
	_dot_mesh = SphereMesh.new()
	_dot_mesh.radius = 0.08
	_dot_mesh.height = 0.16
	_dot_mesh.radial_segments = 8
	_dot_mesh.rings = 4
	_seg_mesh = BoxMesh.new()
	_seg_mesh.size = Vector3(0.085, 0.03, 1.0)
	_mats["reach"] = MeshKit.unshaded_material(Color(0.25, 0.55, 1.0, 0.40))
	_mats["attack"] = MeshKit.unshaded_material(Color(1.0, 0.18, 0.12, 0.58))
	_mats["range_los"] = MeshKit.unshaded_material(Color(0.35, 0.88, 0.95, 0.65))
	_mats["range_atk"] = MeshKit.unshaded_material(Color(1.0, 0.42, 0.35, 0.62))
	_mats["range_blocked"] = MeshKit.unshaded_material(Color(0.55, 0.55, 0.58, 0.55))
	_mats["threat_1"] = MeshKit.unshaded_material(Color(0.95, 0.25, 0.18, 0.24))
	_mats["threat_2"] = MeshKit.unshaded_material(Color(0.88, 0.08, 0.06, 0.46))
	_mats["enemy_range"] = MeshKit.unshaded_material(Color(1.0, 0.35, 0.18, 0.36))
	_mats["overwatch_zone"] = MeshKit.unshaded_material(Color(1.0, 0.52, 0.08, 0.85))
	_mats["sabotage"] = MeshKit.unshaded_material(Color(0.98, 0.72, 0.20, 0.55))
	_mats["zoc"] = MeshKit.unshaded_material(Color(1.0, 0.55, 0.1, 0.85))
	_mats["drag"] = MeshKit.unshaded_material(Color(0.95, 0.85, 0.3, 0.55))
	_mats["path"] = MeshKit.unshaded_material(Color(1.0, 0.94, 0.62, 0.96))
	_mats["hover"] = MeshKit.unshaded_material(Color(1.0, 0.95, 0.7, 0.9))
	_mats["select"] = MeshKit.unshaded_material(Color(0.4, 0.9, 1.0, 0.95))
	_mats["warn"] = MeshKit.unshaded_material(Color(1.0, 0.12, 0.08, 0.6))
	_mats["ext_closed"] = MeshKit.unshaded_material(Color(0.45, 0.85, 0.45, 0.8))
	_mats["ext_open"] = MeshKit.unshaded_material(Color(0.4, 1.0, 0.45, 0.35))
	_overlay_root = Node3D.new()
	_overlay_root.name = "Overlays"
	add_child(_overlay_root)
	_ext_root = Node3D.new()
	_ext_root.name = "Extraction"
	add_child(_ext_root)
	_wreck_root = Node3D.new()
	_wreck_root.name = "Wrecks"
	add_child(_wreck_root)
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
	ring.material_override = MeshKit.emissive_material(Color(1.0, 0.35, 0.2), 2.8)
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
	var m: StandardMaterial3D = _mats["ext_open"]
	m.albedo_color.a = 0.22 + 0.25 * pulse
	var w: StandardMaterial3D = _mats["warn"]
	w.albedo_color.a = 0.25 + 0.45 * pulse
	var a: StandardMaterial3D = _mats["attack"]
	a.albedo_color.a = 0.4 + 0.25 * pulse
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


## terrain_rows：10 个长度 14 的字符串（odd-r 行列）。
func build(terrain_rows: Array, extraction_hexes: Array[Vector2i]) -> void:
	for c: Node in get_children():
		if c != _overlay_root and c != _ext_root and c != _wreck_root:
			c.queue_free()
	for c2: Node in _wreck_root.get_children():
		c2.queue_free()
	_wreck_nodes.clear()
	tiles.clear()
	codes.clear()
	height = terrain_rows.size()
	width = String(terrain_rows[0]).length() if height > 0 else 0
	for row: int in height:
		var line: String = String(terrain_rows[row])
		for col: int in width:
			var h: Vector2i = HexLayout.offset_to_axial(col, row)
			codes[h] = line.substr(col, 1)
	for h: Vector2i in codes.keys():
		_build_tile(h)
	extraction = extraction_hexes
	_build_extraction()
	_build_board_base()


func set_terrain(h: Vector2i, code: String) -> void:
	if not codes.has(h) or codes[h] == code:
		return
	codes[h] = code
	_build_tile(h)
	for n: Vector2i in HexLayout.neighbors(h):
		if codes.has(n) and codes[n] == "R":
			_build_tile(n)


func has_hex(h: Vector2i) -> bool:
	return codes.has(h)


func code_at(h: Vector2i) -> String:
	return String(codes.get(h, "L"))


func top_y(h: Vector2i) -> float:
	return TerrainStyle.height(code_at(h))


func hex_top(h: Vector2i) -> Vector3:
	return HexLayout.axial_to_world(h, top_y(h))


func board_center() -> Vector3:
	var mn: Vector3 = Vector3(INF, 0, INF)
	var mx: Vector3 = Vector3(-INF, 0, -INF)
	for h: Vector2i in codes.keys():
		var p: Vector3 = HexLayout.axial_to_world(h)
		mn = Vector3(minf(mn.x, p.x), 0, minf(mn.z, p.z))
		mx = Vector3(maxf(mx.x, p.x), 0, maxf(mx.z, p.z))
	return (mn + mx) * 0.5


func board_extent() -> Vector3:
	var mn: Vector3 = Vector3(INF, 0, INF)
	var mx: Vector3 = Vector3(-INF, 0, -INF)
	for h: Vector2i in codes.keys():
		var p: Vector3 = HexLayout.axial_to_world(h)
		mn = Vector3(minf(mn.x, p.x), 0, minf(mn.z, p.z))
		mx = Vector3(maxf(mx.x, p.x), 0, maxf(mx.z, p.z))
	return mx - mn


# ---------------------------------------------------------------- tiles

func _build_tile(h: Vector2i) -> void:
	if tiles.has(h):
		var old: Node3D = tiles[h]
		old.queue_free()
	var code: String = codes[h]
	var st: Dictionary = TerrainStyle.style(code)
	var node: Node3D = Node3D.new()
	node.name = "Tile_%d_%d" % [h.x, h.y]
	node.position = HexLayout.axial_to_world(h)
	add_child(node)
	tiles[h] = node
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = HexLayout.hex_hash(h) * 31 + code.unicode_at(0)
	var kit: MeshKit = MeshKit.new()
	var top_h: float = float(st["h"])
	var bump: float = float(st["bump"])
	var top_col: Color = st["top"]
	var side_col: Color = st["side"]
	_add_hex_body(kit, rng, top_h, bump, top_col, side_col, code)
	match code:
		"S":
			_deco_sorghum(kit, rng, top_h)
		"S_BURNT":
			_deco_burnt_sorghum(kit, rng, top_h)
		"V":
			if not ModelLibrary.has_model("loess_village_house"):
				_deco_village(kit, rng, top_h)
		"V_RUIN":
			_deco_ruin(kit, rng, top_h)
		"H":
			_deco_highland(kit, rng, top_h)
		"G":
			_deco_gully(kit, rng, top_h)
		"R":
			_deco_road(kit, rng, top_h, h)
		"R_BROKEN":
			_deco_broken_road(kit, rng, top_h, h)
		"B":
			_deco_tower_base(kit, rng, top_h)
		"L":
			_deco_loess(kit, rng, top_h)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = _mat_terrain
	node.add_child(mi)
	if code == "V" and ModelLibrary.has_model("loess_village_house"):
		var v_yaw: float = float(rng.randi_range(0, 5)) * 60.0
		var v_model: Node3D = ModelLibrary.instantiate("loess_village_house", -1.0, v_yaw)
		if v_model != null:
			v_model.position = Vector3(0.0, top_h, 0.0)
			node.add_child(v_model)
	if code == "W":
		var wk: MeshKit = MeshKit.new()
		var c: Vector3 = Vector3(0, top_h + 0.03, 0)
		for i: int in 6:
			wk.add_tri(c, HexLayout.corner(i, 0.93) + c, HexLayout.corner((i + 1) % 6, 0.93) + c, Color.WHITE, Vector3.UP)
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
	for i: int in 6:
		var cc: Vector3 = HexLayout.corner(i, TILE_R)
		pts.append(cc)
		pts.append(cc + Vector3(0, top_h, 0))
	shape.points = pts
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	node.add_child(body)


func _add_hex_body(kit: MeshKit, rng: RandomNumberGenerator, top_h: float, bump: float, top_col: Color, side_col: Color, code: String) -> void:
	var inner: Array[Vector3] = []
	var outer: Array[Vector3] = []
	var bevel: Array[Vector3] = []
	var center: Vector3 = Vector3(rng.randf_range(-0.05, 0.05), top_h + rng.randf_range(-bump, bump) * 1.4, rng.randf_range(-0.05, 0.05))
	if code == "H" or code == "B":
		center.y += 0.04
	for i: int in 6:
		var ci: Vector3 = HexLayout.corner(i, 0.48)
		ci = ci.rotated(Vector3.UP, deg_to_rad(30.0))
		ci.y = top_h + rng.randf_range(-bump, bump)
		inner.append(ci)
		var co: Vector3 = HexLayout.corner(i, TILE_R - 0.06)
		co.y = top_h + rng.randf_range(-bump, bump) * 0.6
		outer.append(co)
		var cb: Vector3 = HexLayout.corner(i, TILE_R)
		cb.y = top_h - 0.045
		bevel.append(cb)
	var top_dark: Color = top_col.darkened(0.06)
	for i: int in 6:
		var j: int = (i + 1) % 6
		kit.add_tri(center, inner[i], inner[j], MeshKit.jitter(top_col, rng, 0.025), Vector3.UP)
	# inner[i] 位于 corner i 与 corner i+1 之间（旋转了 30 度）
	for i: int in 6:
		var j: int = (i + 1) % 6
		kit.add_tri(inner[i], outer[j], inner[j], MeshKit.jitter(top_col, rng, 0.03), Vector3.UP)
		kit.add_tri(inner[i], outer[i], outer[j], MeshKit.jitter(top_dark, rng, 0.03), Vector3.UP)
	for i: int in 6:
		var j: int = (i + 1) % 6
		var out_dir: Vector3 = HexLayout.edge_dir(i)
		kit.add_quad(outer[i], bevel[i], bevel[j], outer[j], top_col.darkened(0.15), out_dir + Vector3.UP)
		var band_y: float = maxf(top_h - 0.12, 0.02)
		var bi: Vector3 = Vector3(bevel[i].x, band_y, bevel[i].z)
		var bj: Vector3 = Vector3(bevel[j].x, band_y, bevel[j].z)
		var shade: float = 0.08 + 0.14 * (0.5 - 0.5 * out_dir.z)
		kit.add_quad(bevel[i], bi, bj, bevel[j], top_col.darkened(0.25 + shade), out_dir)
		var gi: Vector3 = Vector3(bevel[i].x, 0.0, bevel[i].z)
		var gj: Vector3 = Vector3(bevel[j].x, 0.0, bevel[j].z)
		if band_y > 0.03:
			kit.add_quad(bi, gi, gj, bj, side_col.darkened(shade), out_dir)


func _rand_point(rng: RandomNumberGenerator, max_r: float) -> Vector3:
	var a: float = rng.randf() * TAU
	var r: float = sqrt(rng.randf()) * max_r
	return Vector3(cos(a) * r, 0, sin(a) * r)


func _deco_sorghum(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	var n: int = 26
	for i: int in n:
		var p: Vector3 = _rand_point(rng, 0.74)
		var hh: float = rng.randf_range(0.38, 0.55)
		var stalk: Color = MeshKit.jitter(Color(0.55, 0.55, 0.26), rng, 0.05)
		kit.add_box(p + Vector3(0, top_h + hh * 0.5, 0), Vector3(0.026, hh, 0.026), stalk, rng.randf() * TAU)
		# 叶片
		var leaf_y: float = top_h + hh * rng.randf_range(0.35, 0.7)
		kit.add_box(p + Vector3(0.04, leaf_y, 0), Vector3(0.1, 0.012, 0.03), stalk.darkened(0.1), rng.randf() * TAU)
		var head: Color = MeshKit.jitter(Color(0.55, 0.16, 0.10), rng, 0.05)
		kit.add_box(p + Vector3(0, top_h + hh + 0.04, 0), Vector3(0.055, 0.1, 0.055), head, rng.randf() * TAU)


func _deco_village(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	var wall: Color = Color(0.72, 0.58, 0.40)
	var roof: Color = Color(0.38, 0.33, 0.29)
	var base_yaw: float = float(rng.randi_range(0, 5)) * PI / 3.0
	var spots: Array[Vector3] = [Vector3(-0.26, 0, -0.2), Vector3(0.28, 0, -0.08), Vector3(-0.05, 0, 0.36)]
	var count: int = rng.randi_range(2, 3)
	for i: int in count:
		var p: Vector3 = spots[i].rotated(Vector3.UP, base_yaw)
		var yaw: float = base_yaw + float(rng.randi_range(0, 2)) * PI / 3.0
		var w: float = rng.randf_range(0.34, 0.44)
		var d: float = rng.randf_range(0.22, 0.28)
		var hh: float = rng.randf_range(0.18, 0.24)
		var wc: Color = MeshKit.jitter(wall, rng, 0.04)
		kit.add_box(p + Vector3(0, top_h + hh * 0.5, 0), Vector3(w, hh, d), wc, yaw)
		kit.add_box(p + Vector3(0, top_h + hh + 0.025, 0), Vector3(w + 0.06, 0.05, d + 0.06), MeshKit.jitter(roof, rng, 0.03), yaw)
		# 窑洞式拱门（暗色）
		var door_off: Vector3 = Basis(Vector3.UP, yaw) * Vector3(0, 0, d * 0.5 + 0.004)
		kit.add_box(p + door_off + Vector3(0, top_h + hh * 0.33, 0), Vector3(0.07, hh * 0.62, 0.012), Color(0.16, 0.12, 0.09), yaw)
	# 院墙
	for i: int in 3:
		var a: float = base_yaw + PI / 3.0 * float(i * 2 + 1)
		var c: Vector3 = Vector3(cos(a), 0, sin(a)) * 0.62
		kit.add_box(c + Vector3(0, top_h + 0.05, 0), Vector3(0.5, 0.1, 0.05), wall.darkened(0.1), -a + PI / 2.0)


func _deco_highland(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	for i: int in rng.randi_range(3, 6):
		var p: Vector3 = _rand_point(rng, 0.7)
		var r: float = rng.randf_range(0.05, 0.11)
		kit.add_prism(p + Vector3(0, top_h - 0.01, 0), r, rng.randf_range(0.04, 0.1), 5, Color(0.52, 0.48, 0.42), Color(0.42, 0.38, 0.33), rng.randf() * TAU)
	for i: int in rng.randi_range(1, 3):
		var p2: Vector3 = _rand_point(rng, 0.65)
		kit.add_prism(p2 + Vector3(0, top_h, 0), rng.randf_range(0.06, 0.1), rng.randf_range(0.08, 0.14), 5, Color(0.36, 0.40, 0.22), Color(0.30, 0.33, 0.18), rng.randf() * TAU)


func _deco_gully(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	for i: int in rng.randi_range(4, 7):
		var p: Vector3 = _rand_point(rng, 0.72)
		kit.add_prism(p + Vector3(0, top_h, 0), rng.randf_range(0.06, 0.12), rng.randf_range(0.08, 0.18), 5, MeshKit.jitter(Color(0.30, 0.38, 0.18), rng, 0.04), Color(0.24, 0.30, 0.14), rng.randf() * TAU)
	for i: int in 8:
		var p3: Vector3 = _rand_point(rng, 0.6)
		var hh: float = rng.randf_range(0.12, 0.22)
		kit.add_box(p3 + Vector3(0, top_h + hh * 0.5, 0), Vector3(0.015, hh, 0.015), Color(0.55, 0.52, 0.3), rng.randf())


func _deco_road(kit: MeshKit, rng: RandomNumberGenerator, top_h: float, h: Vector2i) -> void:
	var dirs: Array[int] = []
	for i: int in 6:
		var n: Vector2i = h + HexLayout.DIRECTIONS[i]
		if codes.has(n) and (codes[n] == "R"):
			dirs.append(i)
	var off: Vector2i = HexLayout.axial_to_offset(h)
	if dirs.size() < 2:
		if off.x == 0 and not dirs.has(3):
			dirs.append(3)
		if off.x == width - 1 and not dirs.has(0):
			dirs.append(0)
	var y: float = top_h + 0.006
	var dust: Color = Color(0.78, 0.70, 0.54)
	var rut: Color = Color(0.42, 0.34, 0.24)
	for di: int in dirs:
		# axial 方向 i 对应世界方向
		var w: Vector3 = HexLayout.axial_to_world(HexLayout.DIRECTIONS[di]).normalized()
		var perp: Vector3 = Vector3(-w.z, 0, w.x)
		var a: Vector3 = Vector3(0, y, 0) - w * 0.12
		var b: Vector3 = w * 0.85 + Vector3(0, y, 0)
		kit.add_quad(a + perp * 0.24, b + perp * 0.24, b - perp * 0.24, a - perp * 0.24, dust, Vector3.UP)
		for s: float in [-0.11, 0.11]:
			var a2: Vector3 = a + perp * s + Vector3(0, 0.003, 0)
			var b2: Vector3 = b + perp * s + Vector3(0, 0.003, 0)
			kit.add_quad(a2 + perp * 0.025, b2 + perp * 0.025, b2 - perp * 0.025, a2 - perp * 0.025, rut, Vector3.UP)
	# 路边电线杆 / 里程石
	if rng.randf() < 0.3:
		var p: Vector3 = _rand_point(rng, 0.2) + Vector3(0.6, 0, 0).rotated(Vector3.UP, rng.randf() * TAU)
		kit.add_box(p + Vector3(0, top_h + 0.25, 0), Vector3(0.03, 0.5, 0.03), Color(0.35, 0.27, 0.18))
		kit.add_box(p + Vector3(0, top_h + 0.46, 0), Vector3(0.16, 0.02, 0.02), Color(0.35, 0.27, 0.18))


func _deco_tower_base(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	for i: int in 8:
		var a: float = TAU * float(i) / 8.0
		var p: Vector3 = Vector3(cos(a), 0, sin(a)) * 0.7
		kit.add_box(p + Vector3(0, top_h + 0.04, 0), Vector3(0.16, 0.08, 0.1), MeshKit.jitter(Color(0.45, 0.43, 0.40), rng, 0.05), a)
	# 铁丝网桩
	for i: int in 6:
		var a2: float = TAU * float(i) / 6.0 + 0.3
		var p2: Vector3 = Vector3(cos(a2), 0, sin(a2)) * 0.86
		kit.add_box(p2 + Vector3(0, top_h + 0.08, 0), Vector3(0.02, 0.16, 0.02), Color(0.3, 0.24, 0.18))


func _deco_loess(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	for i: int in rng.randi_range(0, 3):
		var p: Vector3 = _rand_point(rng, 0.7)
		kit.add_prism(p + Vector3(0, top_h, 0), rng.randf_range(0.04, 0.07), rng.randf_range(0.04, 0.08), 5, Color(0.58, 0.55, 0.30), Color(0.5, 0.46, 0.25), rng.randf() * TAU)
	if rng.randf() < 0.35:
		# 塬面裂沟
		var a: float = rng.randf() * TAU
		var dir: Vector3 = Vector3(cos(a), 0, sin(a))
		var perp: Vector3 = Vector3(-dir.z, 0, dir.x)
		var c: Vector3 = _rand_point(rng, 0.3) + Vector3(0, top_h + 0.004, 0)
		kit.add_quad(c - dir * 0.35 + perp * 0.02, c + dir * 0.35 + perp * 0.02, c + dir * 0.35 - perp * 0.02, c - dir * 0.35 - perp * 0.02, Color(0.5, 0.38, 0.24), Vector3.UP)


func _deco_burnt_sorghum(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	for i: int in 14:
		var p: Vector3 = _rand_point(rng, 0.7)
		var hh: float = rng.randf_range(0.05, 0.14)
		kit.add_box(p + Vector3(0, top_h + hh * 0.5, 0), Vector3(0.025, hh, 0.025), MeshKit.jitter(Color(0.14, 0.12, 0.11), rng, 0.03), rng.randf() * TAU)
	for i2: int in 4:
		var p2: Vector3 = _rand_point(rng, 0.5)
		kit.add_prism(p2 + Vector3(0, top_h, 0), rng.randf_range(0.12, 0.22), 0.015, 7, Color(0.16, 0.14, 0.13), Color(0.14, 0.12, 0.11))


func _deco_ruin(kit: MeshKit, rng: RandomNumberGenerator, top_h: float) -> void:
	var wall: Color = Color(0.52, 0.44, 0.35)
	for i: int in 4:
		var p: Vector3 = _rand_point(rng, 0.52)
		var hh: float = rng.randf_range(0.06, 0.14)
		kit.add_box(p + Vector3(0, top_h + hh * 0.5, 0), Vector3(rng.randf_range(0.2, 0.34), hh, 0.06), MeshKit.jitter(wall, rng, 0.05), rng.randf() * TAU)
	for i2: int in 8:
		var p2: Vector3 = _rand_point(rng, 0.65)
		kit.add_box(p2 + Vector3(0, top_h + 0.025, 0), Vector3(0.08, 0.05, 0.08), Color(0.36, 0.32, 0.28), rng.randf() * TAU)


func _deco_broken_road(kit: MeshKit, rng: RandomNumberGenerator, top_h: float, h: Vector2i) -> void:
	_deco_road(kit, rng, top_h, h)
	# 破坏壕沟 + 拒马木桩
	kit.add_box(Vector3(0, top_h + 0.01, 0), Vector3(0.65, 0.03, 0.22), Color(0.24, 0.18, 0.13), 0.4)
	for i: int in 4:
		var a: float = float(i) * 1.1 + 0.3
		var p: Vector3 = Vector3(cos(a) * 0.28, top_h + 0.08, sin(a) * 0.22)
		kit.add_box(p, Vector3(0.28, 0.05, 0.05), Color(0.42, 0.28, 0.14), a)


## 同步车辆残骸（堵路兼掩护）
func sync_wrecks(wrecks: Dictionary) -> void:
	for h: Variant in wrecks.keys():
		var vh: Vector2i = h
		if _wreck_nodes.has(vh) or not codes.has(vh):
			continue
		var node: Node3D = Node3D.new()
		node.position = hex_top(vh)
		var kit: MeshKit = MeshKit.new()
		var charred: Color = Color(0.20, 0.18, 0.16)
		kit.add_box(Vector3(0.18, 0.08, -0.14), Vector3(0.22, 0.12, 0.44), charred, 0.55)
		kit.add_box(Vector3(-0.18, 0.06, 0.16), Vector3(0.16, 0.08, 0.22), charred.darkened(0.1), -0.4)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = kit.commit()
		mi.material_override = MeshKit.vertex_material(0.9)
		node.add_child(mi)
		_wreck_root.add_child(node)
		_wreck_nodes[vh] = node


func _build_board_base() -> void:
	var c: Vector3 = board_center()
	var e: Vector3 = board_extent()
	var base: MeshInstance3D = MeshInstance3D.new()
	base.name = "MapBase"
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(e.x + 3.2, 0.08, e.z + 3.2)
	base.mesh = bm
	var pm: StandardMaterial3D = MeshKit.color_material(Color(0.66, 0.58, 0.42), 0.95)
	base.material_override = pm
	base.position = Vector3(c.x, -0.04, c.z)
	add_child(base)
	# 木框
	var frame_col: Color = Color(0.28, 0.17, 0.09)
	var fm: StandardMaterial3D = MeshKit.color_material(frame_col, 0.7)
	var hw: float = (e.x + 3.2) * 0.5
	var hd: float = (e.z + 3.2) * 0.5
	var bars: Array[Array] = [
		[Vector3(c.x, 0.03, c.z - hd - 0.15), Vector3(e.x + 3.8, 0.18, 0.3)],
		[Vector3(c.x, 0.03, c.z + hd + 0.15), Vector3(e.x + 3.8, 0.18, 0.3)],
		[Vector3(c.x - hw - 0.15, 0.03, c.z), Vector3(0.3, 0.18, e.z + 3.2)],
		[Vector3(c.x + hw + 0.15, 0.03, c.z), Vector3(0.3, 0.18, e.z + 3.2)],
	]
	for b: Array in bars:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var bx: BoxMesh = BoxMesh.new()
		bx.size = b[1]
		mi.mesh = bx
		mi.material_override = fm
		mi.position = b[0]
		add_child(mi)
	# 坐标标注（列号/行号）
	for col: int in width:
		var h0: Vector2i = HexLayout.offset_to_axial(col, 0)
		var p: Vector3 = HexLayout.axial_to_world(h0)
		var lb: Label3D = _make_label(str(col + 1), 26)
		lb.position = Vector3(p.x, 0.01, c.z - hd + 0.45)
		add_child(lb)
	for row: int in height:
		var h1: Vector2i = HexLayout.offset_to_axial(0, row)
		var p1: Vector3 = HexLayout.axial_to_world(h1)
		var lb2: Label3D = _make_label(str(row + 1), 26)
		lb2.position = Vector3(c.x - hw + 0.45, 0.01, p1.z)
		add_child(lb2)
	# 方位
	var n: Label3D = _make_label("北", 40)
	n.position = Vector3(c.x + hw - 0.7, 0.01, c.z - hd + 0.7)
	add_child(n)


func _make_label(t: String, px: int) -> Label3D:
	var lb: Label3D = Label3D.new()
	lb.text = t
	lb.font_size = px
	lb.pixel_size = 0.006
	lb.modulate = Color(0.25, 0.17, 0.1, 0.9)
	lb.outline_size = 0
	lb.rotation_degrees = Vector3(-90, 0, 0)
	lb.double_sided = false
	return lb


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
		mi.position = hex_top(h) + Vector3(0, 0.03, 0)
		_ext_root.add_child(mi)
		sum += hex_top(h)
	var center: Vector3 = sum / float(extraction.size())
	var lb: Label3D = Label3D.new()
	lb.text = "撤离区（已开放）" if extraction_open else "撤离区（主目标完成后开放）"
	lb.font_size = 44
	lb.pixel_size = 0.006
	lb.outline_size = 10
	lb.modulate = Color(0.75, 1.0, 0.7) if extraction_open else Color(0.85, 0.92, 0.8)
	lb.outline_modulate = Color(0.05, 0.1, 0.04, 0.9)
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.position = center + Vector3(0, 1.3, 0)
	_ext_root.add_child(lb)
	# 小红旗
	var flag_hex: Vector2i = extraction[0]
	var fp: Vector3 = hex_top(flag_hex)
	var pole: MeshInstance3D = MeshInstance3D.new()
	var pm: CylinderMesh = CylinderMesh.new()
	pm.top_radius = 0.012
	pm.bottom_radius = 0.012
	pm.height = 0.8
	pole.mesh = pm
	pole.material_override = MeshKit.color_material(Color(0.3, 0.22, 0.14))
	pole.position = fp + Vector3(0.3, 0.4, 0.2)
	_ext_root.add_child(pole)
	var cloth: MeshInstance3D = MeshInstance3D.new()
	var cm: BoxMesh = BoxMesh.new()
	cm.size = Vector3(0.28, 0.18, 0.01)
	cloth.mesh = cm
	cloth.material_override = MeshKit.color_material(Color(0.75, 0.1, 0.08), 0.8)
	cloth.position = fp + Vector3(0.44, 0.7, 0.2)
	_ext_root.add_child(cloth)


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
		# 沿六边形轮廓
		var p0i: Vector3 = _hex_edge_point(a0, r0)
		var p1i: Vector3 = _hex_edge_point(a1, r0)
		var p0o: Vector3 = _hex_edge_point(a0, r1)
		var p1o: Vector3 = _hex_edge_point(a1, r1)
		kit.add_quad(p0i, p0o, p1o, p1i, Color.WHITE, Vector3.UP)
	return kit.commit()


func _hex_edge_point(a: float, r: float) -> Vector3:
	# 极坐标 a 方向与 pointy-top 六边形（外接圆半径 r）边界的交点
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


func show_hexes(kind: String, hexes: Array, style: String = "fill", lift: float = 0.035) -> void:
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


func show_path(path: Array) -> void:
	clear_highlights("path")
	_path_points.clear()
	if path.size() < 2:
		return
	for i: int in path.size():
		var h: Vector2i = path[i]
		var p1: Vector3 = hex_top(h) + Vector3(0, 0.10, 0)
		_path_points.append(p1)
		var dot: MeshInstance3D = _pool_get("path", _dot_mesh)
		dot.material_override = _mats["path"]
		dot.position = p1
		dot.rotation = Vector3.ZERO
		dot.scale = Vector3.ONE * (1.35 if i == path.size() - 1 else 0.75)
		if i + 1 < path.size():
			var p2: Vector3 = hex_top(path[i + 1]) + Vector3(0, 0.10, 0)
			var seg: MeshInstance3D = _pool_get("path", _seg_mesh)
			seg.material_override = _mats["path"]
			var mid: Vector3 = (p1 + p2) * 0.5
			seg.position = mid
			var d: float = p1.distance_to(p2)
			if d > 0.02:
				seg.look_at_from_position(mid, p2, Vector3.UP)
				seg.scale = Vector3(1.0, 1.0, d)


func set_hover(h: Vector2i, visible_flag: bool) -> void:
	_hover.visible = visible_flag and codes.has(h)
	if _hover.visible:
		_hover.position = hex_top(h) + Vector3(0, 0.05, 0)
