class_name Piece
extends Node3D
## 微缩棋子：圆形底座（阵营色）+ 程序化图元拼装 + 番号小旗 + 悬浮信息牌。

const PLAYER_BASE: Color = Color(0.17, 0.25, 0.40)
const ENEMY_BASE: Color = Color(0.46, 0.13, 0.10)
const NEUTRAL_BASE: Color = Color(0.45, 0.38, 0.26)
const PLAYER_CLOTH: Color = Color(0.40, 0.45, 0.47)
const ENEMY_CLOTH: Color = Color(0.56, 0.50, 0.30)
const SKIN: Color = Color(0.80, 0.62, 0.45)
const WOOD: Color = Color(0.45, 0.30, 0.16)
const STEEL: Color = Color(0.22, 0.22, 0.22)
const OLIVE: Color = Color(0.36, 0.38, 0.24)

var unit_id: StringName = &""
var faction: StringName = &"player"
var kind: String = "infantry"
var cargo: String = ""
var is_asset: bool = false
var hex: Vector2i = Vector2i.ZERO
var full_name: String = ""
var short_name: String = ""
var start_strength: int = 1

var _visual_root: Node3D
var _body: MeshInstance3D
var _tripo_node: Node3D
var _mat: StandardMaterial3D
var _info: Label3D
var _status: Label3D
var _sel: MeshInstance3D
var _bar_fill: MeshInstance3D
var _bar_ghost: MeshInstance3D
var _bar_root: Node3D
var _flag_root: Node3D
var _facing_arrow: MeshInstance3D
var _trench_ring: MeshInstance3D
var _ow_ring: MeshInstance3D
var _smoke: CPUParticles3D
var _flash_t: float = 0.0
var _shake_t: float = 0.0
var _sel_t: float = 0.0
var _ghost_ratio: float = 1.0
var _target_ratio: float = 1.0
var _lift_tween: Tween
var selected: bool = false
var destroyed: bool = false


func setup(p_id: StringName, p_faction: StringName, p_kind: String, p_name: String, p_short: String, p_cargo: String = "", p_asset: bool = false) -> void:
	unit_id = p_id
	faction = p_faction
	kind = p_kind
	full_name = p_name
	short_name = p_short
	cargo = p_cargo
	is_asset = p_asset
	name = "Piece_%s" % String(p_id)
	_build()


func _build() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)
	var kit: MeshKit = MeshKit.new()
	var base_col: Color = NEUTRAL_BASE
	if not is_asset:
		base_col = PLAYER_BASE if faction == &"player" else ENEMY_BASE
	var base_r: float = 0.44 if not is_asset else 0.32
	if kind == "blockhouse":
		base_r = 0.56
	# 双层精致兵棋底座：胡桃木外倒角 + 暗铜内缘 + 阵营微光顶盘
	var wood_rim: Color = Color(0.24, 0.16, 0.10)
	var brass_rim: Color = Color(0.56, 0.44, 0.24) if faction == &"player" else (Color(0.50, 0.24, 0.18) if not is_asset else Color(0.52, 0.44, 0.30))
	kit.add_prism(Vector3.ZERO, base_r, 0.042, 24, wood_rim.lightened(0.06), wood_rim.darkened(0.22))
	kit.add_prism(Vector3(0, 0.042, 0), base_r - 0.028, 0.016, 24, brass_rim, brass_rim.darkened(0.18))
	kit.add_prism(Vector3(0, 0.058, 0), base_r - 0.052, 0.014, 24, base_col.lightened(0.1), base_col.darkened(0.12))
	var cloth: Color = PLAYER_CLOTH if faction == &"player" else ENEMY_CLOTH
	var y0: float = 0.072
	# 优先加载 M2 Tripo 3D 微缩模型；缺失时无缝回退程序化图元
	var slug: String = ModelLibrary.slug_for_piece(kind)
	if slug != "" and ModelLibrary.has_model(slug):
		_tripo_node = ModelLibrary.instantiate(slug)
		if _tripo_node != null:
			_tripo_node.position = Vector3(0.0, y0, 0.0)
			_visual_root.add_child(_tripo_node)
	if _tripo_node == null:
		match kind:
			"infantry":
				_soldier(kit, Vector3(-0.13, y0, 0.08), cloth, "rifle", 0.2)
				_soldier(kit, Vector3(0.14, y0, 0.1), cloth, "rifle", -0.3)
				_soldier(kit, Vector3(0.0, y0, -0.14), cloth, "rifle", 0.0)
			"sword":
				_soldier(kit, Vector3(-0.14, y0, 0.08), cloth, "sword", 0.3)
				_soldier(kit, Vector3(0.14, y0, 0.08), cloth, "sword", -0.3)
				_soldier(kit, Vector3(0.0, y0, -0.14), cloth, "sword", 0.0)
			"mg":
				_maxim(kit, Vector3(0.0, y0, -0.08))
				_soldier(kit, Vector3(-0.18, y0, 0.1), cloth, "kneel", 0.3)
				_soldier(kit, Vector3(0.17, y0, 0.12), cloth, "rifle", -0.2)
			"jp_infantry":
				_soldier(kit, Vector3(-0.14, y0, 0.06), cloth, "rifle", 0.2)
				_soldier(kit, Vector3(0.14, y0, 0.08), cloth, "rifle", -0.2)
				_soldier(kit, Vector3(0.02, y0, -0.15), cloth, "discharger", 0.0)
			"jp_motor_infantry":
				_mini_truck(kit, Vector3(0.0, y0, 0.12), 0.62)
				_soldier(kit, Vector3(-0.16, y0, -0.18), cloth, "rifle", 0.2)
				_soldier(kit, Vector3(0.14, y0, -0.2), cloth, "rifle", -0.2)
			"truck":
				_truck(kit, Vector3(0, y0, 0), cargo)
			"motorcycle":
				_sidecar(kit, Vector3(0, y0, 0), cloth)
			"blockhouse":
				_blockhouse(kit, Vector3(0, y0, 0))
			"gun":
				_type92(kit, Vector3(0, y0, 0))
			"crate":
				kit.add_box(Vector3(-0.07, y0 + 0.07, 0.02), Vector3(0.22, 0.14, 0.16), Color(0.5, 0.38, 0.2), 0.2)
				kit.add_box(Vector3(0.1, y0 + 0.06, -0.06), Vector3(0.18, 0.12, 0.14), Color(0.46, 0.35, 0.18), -0.3)
				kit.add_box(Vector3(-0.02, y0 + 0.19, 0.0), Vector3(0.18, 0.1, 0.13), Color(0.40, 0.42, 0.28), 0.5)
			"book":
				kit.add_box(Vector3(0, y0 + 0.03, 0), Vector3(0.2, 0.05, 0.26), Color(0.22, 0.18, 0.14), 0.3, Color(0.7, 0.12, 0.1))
			"map":
				kit.add_box(Vector3(0, y0 + 0.012, 0), Vector3(0.26, 0.02, 0.2), Color(0.85, 0.80, 0.62), -0.2)
				kit.add_cylinder(Vector3(-0.12, y0 + 0.03, -0.1), Vector3(0.12, y0 + 0.03, -0.1), 0.025, 6, Color(0.85, 0.80, 0.62))
			"medkit":
				kit.add_box(Vector3(0, y0 + 0.07, 0), Vector3(0.22, 0.14, 0.16), Color(0.92, 0.90, 0.84), 0.2)
				kit.add_box(Vector3(0, y0 + 0.142, 0), Vector3(0.12, 0.006, 0.035), Color(0.8, 0.1, 0.1), 0.2)
				kit.add_box(Vector3(0, y0 + 0.142, 0), Vector3(0.035, 0.006, 0.12), Color(0.8, 0.1, 0.1), 0.2)
			_:
				kit.add_box(Vector3(0, y0 + 0.06, 0), Vector3(0.16, 0.12, 0.16), WOOD)
	_body = MeshInstance3D.new()
	_body.mesh = kit.commit()
	_mat = MeshKit.vertex_material(0.55)
	_mat.albedo_color = Color.WHITE
	_body.material_override = _mat
	_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_visual_root.add_child(_body)
	# 选中环（由内向外扩散呼吸脉动）
	_sel = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = base_r + 0.02
	tm.outer_radius = base_r + 0.075
	tm.rings = 28
	tm.ring_segments = 6
	_sel.mesh = tm
	_sel.material_override = MeshKit.emissive_material(Color(0.45, 0.95, 1.0), 3.2)
	_sel.position = Vector3(0, 0.03, 0)
	_sel.visible = false
	add_child(_sel)
	if is_asset:
		_build_info(0.56)
		return
	_build_flag(base_r)
	_build_bar(base_r)
	_build_tactical_markers(base_r)
	_build_info(1.48 if kind == "blockhouse" else 0.92)
	# 拾取体
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.set_meta("unit_id", unit_id)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var cyl: CylinderShape3D = CylinderShape3D.new()
	cyl.radius = base_r
	cyl.height = 1.1 if kind == "blockhouse" else 0.5
	cs.shape = cyl
	cs.position = Vector3(0, cyl.height * 0.5, 0)
	body.add_child(cs)
	add_child(body)


# ------------------------------------------------------------ 图元

func _soldier(kit: MeshKit, p: Vector3, cloth: Color, pose: String, yaw: float) -> void:
	var saved: Transform3D = kit.xf
	kit.xf = saved * Transform3D(Basis(Vector3.UP, yaw), p)
	var enemy: bool = faction == &"enemy"
	var kneel: bool = pose == "kneel" or pose == "discharger"
	var leg_h: float = 0.08 if kneel else 0.13
	kit.add_box(Vector3(-0.025, leg_h * 0.5, 0), Vector3(0.035, leg_h, 0.045), cloth.darkened(0.2))
	kit.add_box(Vector3(0.025, leg_h * 0.5, 0), Vector3(0.035, leg_h, 0.045), cloth.darkened(0.2))
	if enemy:
		# 绑腿
		kit.add_box(Vector3(0, 0.025, 0), Vector3(0.09, 0.05, 0.05), Color(0.48, 0.44, 0.30))
	var ty: float = leg_h
	kit.add_box(Vector3(0, ty + 0.065, 0), Vector3(0.095, 0.13, 0.06), cloth)
	kit.add_box(Vector3(0, ty + 0.02, 0), Vector3(0.1, 0.02, 0.065), Color(0.30, 0.22, 0.14))   # 腰带
	kit.add_ball(Vector3(0, ty + 0.165, 0), 0.036, SKIN)
	if enemy:
		# 钢盔/战斗帽
		kit.add_prism(Vector3(0, ty + 0.18, 0), 0.042, 0.03, 8, Color(0.42, 0.40, 0.26), Color(0.38, 0.36, 0.23))
		kit.add_box(Vector3(0, ty + 0.16, 0.035), Vector3(0.06, 0.04, 0.01), Color(0.52, 0.48, 0.32))
	else:
		# 八路军布军帽（带帽檐）
		kit.add_prism(Vector3(0, ty + 0.182, 0), 0.04, 0.035, 8, cloth.lightened(0.05), cloth.darkened(0.05))
		kit.add_box(Vector3(0, ty + 0.185, -0.04), Vector3(0.06, 0.008, 0.03), cloth.darkened(0.15))
	match pose:
		"rifle", "kneel":
			kit.add_cylinder(Vector3(0.06, ty + 0.03, 0.02), Vector3(0.07, ty + 0.18, -0.14), 0.009, 4, WOOD)
			kit.add_box(Vector3(0.055, ty + 0.08, -0.02), Vector3(0.025, 0.09, 0.025), cloth.darkened(0.1))
		"sword":
			kit.add_box(Vector3(0.06, ty + 0.11, 0), Vector3(0.03, 0.09, 0.03), cloth.darkened(0.1))
			kit.add_cylinder(Vector3(0.07, ty + 0.15, 0.0), Vector3(0.09, ty + 0.36, -0.04), 0.013, 4, Color(0.82, 0.84, 0.86))
			kit.add_box(Vector3(0.072, ty + 0.15, 0), Vector3(0.05, 0.01, 0.02), Color(0.7, 0.1, 0.08))
		"discharger":
			kit.add_cylinder(Vector3(0.04, ty, -0.05), Vector3(0.07, ty + 0.12, -0.12), 0.016, 6, STEEL)
	kit.xf = saved


func _maxim(kit: MeshKit, p: Vector3) -> void:
	var saved: Transform3D = kit.xf
	kit.xf = saved * Transform3D(Basis.IDENTITY, p)
	kit.add_box(Vector3(0, 0.08, 0.02), Vector3(0.09, 0.07, 0.14), STEEL)
	kit.add_cylinder(Vector3(0, 0.09, -0.04), Vector3(0, 0.09, -0.24), 0.028, 8, Color(0.30, 0.32, 0.24))
	kit.add_cylinder(Vector3(0, 0.09, -0.24), Vector3(0, 0.09, -0.29), 0.01, 5, STEEL)
	kit.add_box(Vector3(0, 0.13, -0.05), Vector3(0.16, 0.1, 0.012), Color(0.32, 0.34, 0.25))   # 护盾
	kit.add_cylinder(Vector3(-0.08, 0.035, 0.03), Vector3(-0.1, 0.035, 0.03), 0.035, 8, STEEL)
	kit.add_cylinder(Vector3(0.08, 0.035, 0.03), Vector3(0.1, 0.035, 0.03), 0.035, 8, STEEL)
	kit.add_box(Vector3(0, 0.03, 0.14), Vector3(0.03, 0.02, 0.18), STEEL)
	kit.xf = saved


func _truck(kit: MeshKit, p: Vector3, cargo_kind: String) -> void:
	var saved: Transform3D = kit.xf
	kit.xf = saved * Transform3D(Basis.IDENTITY, p)
	var body: Color = Color(0.36, 0.37, 0.27)
	kit.add_box(Vector3(0, 0.09, 0), Vector3(0.24, 0.04, 0.74), Color(0.18, 0.18, 0.16))   # 底盘
	kit.add_box(Vector3(0, 0.15, -0.27), Vector3(0.22, 0.1, 0.16), body)                     # 引擎盖
	kit.add_box(Vector3(0, 0.2, -0.13), Vector3(0.26, 0.2, 0.14), body)                      # 驾驶室
	kit.add_box(Vector3(0, 0.25, -0.2), Vector3(0.22, 0.07, 0.01), Color(0.55, 0.65, 0.7))  # 挡风玻璃
	kit.add_box(Vector3(0, 0.14, 0.15), Vector3(0.28, 0.04, 0.44), body.darkened(0.1))       # 车斗底板
	kit.add_box(Vector3(-0.135, 0.19, 0.15), Vector3(0.012, 0.07, 0.44), body)
	kit.add_box(Vector3(0.135, 0.19, 0.15), Vector3(0.012, 0.07, 0.44), body)
	kit.add_box(Vector3(0, 0.19, 0.365), Vector3(0.28, 0.07, 0.012), body)
	for wz: float in [-0.25, 0.08, 0.25]:
		for sx: float in [-1.0, 1.0]:
			kit.add_cylinder(Vector3(sx * 0.12, 0.06, wz), Vector3(sx * 0.15, 0.06, wz), 0.058, 8, Color(0.1, 0.1, 0.1), Color(0.25, 0.25, 0.22))
	if cargo_kind == "gun":
		var saved2: Transform3D = kit.xf
		kit.xf = saved2 * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.62), Vector3(0, 0.16, 0.16))
		_type92(kit, Vector3.ZERO)
		kit.xf = saved2
	elif cargo_kind == "crates":
		kit.add_box(Vector3(-0.05, 0.21, 0.08), Vector3(0.12, 0.1, 0.12), Color(0.5, 0.38, 0.2), 0.1)
		kit.add_box(Vector3(0.06, 0.21, 0.24), Vector3(0.12, 0.1, 0.12), Color(0.46, 0.35, 0.18), -0.1)
		kit.add_box(Vector3(0.05, 0.21, 0.08), Vector3(0.1, 0.1, 0.1), Color(0.48, 0.37, 0.19))
		kit.add_box(Vector3(-0.05, 0.21, 0.24), Vector3(0.12, 0.1, 0.12), Color(0.42, 0.44, 0.30))
		kit.add_box(Vector3(0, 0.29, 0.16), Vector3(0.24, 0.05, 0.36), Color(0.52, 0.50, 0.36))   # 篷布
	kit.xf = saved


func _mini_truck(kit: MeshKit, p: Vector3, s: float) -> void:
	var saved: Transform3D = kit.xf
	kit.xf = saved * Transform3D(Basis(Vector3.UP, PI / 2.0).scaled(Vector3.ONE * s), p)
	_truck(kit, Vector3.ZERO, "")
	kit.xf = saved


func _sidecar(kit: MeshKit, p: Vector3, cloth: Color) -> void:
	var saved: Transform3D = kit.xf
	kit.xf = saved * Transform3D(Basis.IDENTITY, p)
	var body: Color = Color(0.34, 0.35, 0.25)
	kit.add_cylinder(Vector3(-0.05, 0.065, -0.2), Vector3(-0.02, 0.065, -0.2), 0.06, 8, Color(0.1, 0.1, 0.1))
	kit.add_cylinder(Vector3(-0.05, 0.065, 0.18), Vector3(-0.02, 0.065, 0.18), 0.06, 8, Color(0.1, 0.1, 0.1))
	kit.add_box(Vector3(-0.035, 0.13, 0), Vector3(0.06, 0.06, 0.34), body)
	kit.add_box(Vector3(-0.035, 0.17, 0.06), Vector3(0.07, 0.03, 0.12), Color(0.2, 0.15, 0.1))
	kit.add_box(Vector3(0.13, 0.11, 0.04), Vector3(0.15, 0.09, 0.26), body.darkened(0.05))   # 挎斗
	kit.add_cylinder(Vector3(0.21, 0.06, 0.06), Vector3(0.24, 0.06, 0.06), 0.05, 8, Color(0.1, 0.1, 0.1))
	kit.add_cylinder(Vector3(0.13, 0.2, -0.04), Vector3(0.13, 0.22, -0.22), 0.012, 5, STEEL)  # 机枪
	var saved2: Transform3D = kit.xf
	kit.xf = saved2 * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.85), Vector3(-0.035, 0.08, 0.06))
	_soldier(kit, Vector3.ZERO, cloth, "none", 0.0)
	kit.xf = saved2 * Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.8), Vector3(0.13, 0.04, 0.08))
	_soldier(kit, Vector3.ZERO, cloth, "kneel", 0.0)
	kit.xf = saved


func _blockhouse(kit: MeshKit, p: Vector3) -> void:
	var brick: Color = Color(0.52, 0.42, 0.36)
	var dark: Color = Color(0.12, 0.10, 0.09)
	kit.add_prism(p, 0.4, 0.12, 8, brick.darkened(0.1), Color(0.45, 0.43, 0.40), PI / 8.0)
	kit.add_prism(p + Vector3(0, 0.12, 0), 0.33, 0.72, 8, brick, brick.darkened(0.08), PI / 8.0)
	kit.add_prism(p + Vector3(0, 0.84, 0), 0.37, 0.05, 8, brick.darkened(0.2), brick.darkened(0.15), PI / 8.0)
	for i: int in 8:
		var a: float = TAU * float(i) / 8.0 + PI / 8.0
		var d: Vector3 = Vector3(cos(a), 0, sin(a))
		kit.add_box(p + d * 0.34 + Vector3(0, 0.93, 0), Vector3(0.1, 0.1, 0.08), brick, -a + PI / 2.0)
		# 射击孔（两层）
		var yaw: float = -a + PI / 2.0
		kit.add_box(p + d * 0.332 + Vector3(0, 0.62, 0), Vector3(0.1, 0.03, 0.012), dark, yaw)
		if i % 2 == 0:
			kit.add_box(p + d * 0.332 + Vector3(0, 0.36, 0), Vector3(0.08, 0.03, 0.012), dark, yaw)
	# 铁门
	kit.add_box(p + Vector3(0, 0.26, 0.33), Vector3(0.12, 0.24, 0.02), Color(0.25, 0.24, 0.22))
	# 旗杆 + 太阳旗
	kit.add_cylinder(p + Vector3(0.0, 0.88, 0.0), p + Vector3(0.0, 1.35, 0.0), 0.01, 5, WOOD)
	kit.add_box(p + Vector3(0.11, 1.27, 0), Vector3(0.22, 0.14, 0.008), Color(0.92, 0.90, 0.84))
	kit.add_cylinder(p + Vector3(0.11, 1.27, -0.006), p + Vector3(0.11, 1.27, 0.006), 0.04, 10, Color(0.8, 0.1, 0.1))


func _type92(kit: MeshKit, p: Vector3) -> void:
	var saved: Transform3D = kit.xf
	kit.xf = saved * Transform3D(Basis.IDENTITY, p)
	var g: Color = OLIVE
	# 两个木辐车轮
	for sx: float in [-1.0, 1.0]:
		kit.add_cylinder(Vector3(sx * 0.12, 0.1, 0), Vector3(sx * 0.14, 0.1, 0), 0.1, 10, Color(0.35, 0.25, 0.14), Color(0.22, 0.18, 0.12))
	kit.add_cylinder(Vector3(-0.12, 0.1, 0), Vector3(0.12, 0.1, 0), 0.015, 5, STEEL)
	kit.add_box(Vector3(0, 0.16, -0.02), Vector3(0.18, 0.12, 0.012), g)                       # 护盾
	kit.add_box(Vector3(0, 0.12, 0.03), Vector3(0.08, 0.06, 0.1), g.darkened(0.1))             # 炮架
	kit.add_cylinder(Vector3(0, 0.14, 0.05), Vector3(0, 0.17, -0.2), 0.024, 8, g.darkened(0.15))  # 炮管
	kit.add_box(Vector3(-0.05, 0.05, 0.2), Vector3(0.03, 0.025, 0.28), g.darkened(0.2), 0.15)   # 大架
	kit.add_box(Vector3(0.05, 0.05, 0.2), Vector3(0.03, 0.025, 0.28), g.darkened(0.2), -0.15)
	kit.xf = saved


# ------------------------------------------------------------ 旗/信息牌/血条

func _build_flag(base_r: float) -> void:
	_flag_root = Node3D.new()
	_flag_root.position = Vector3(-base_r * 0.72, 0.06, base_r * 0.55)
	add_child(_flag_root)
	var pole: MeshInstance3D = MeshInstance3D.new()
	var pm: CylinderMesh = CylinderMesh.new()
	pm.top_radius = 0.008
	pm.bottom_radius = 0.008
	pm.height = 0.52
	pm.radial_segments = 6
	pole.mesh = pm
	pole.material_override = MeshKit.color_material(WOOD)
	pole.position = Vector3(0, 0.26, 0)
	_flag_root.add_child(pole)
	var cloth_col: Color = Color(0.70, 0.15, 0.12) if faction == &"player" else Color(0.92, 0.90, 0.84)
	var cl: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.3, 0.15, 0.006)
	cl.mesh = bm
	cl.material_override = MeshKit.color_material(cloth_col, 0.9)
	cl.position = Vector3(-0.15, 0.44, 0)
	_flag_root.add_child(cl)
	if faction == &"enemy":
		var disc: MeshInstance3D = MeshInstance3D.new()
		var dm: CylinderMesh = CylinderMesh.new()
		dm.top_radius = 0.035
		dm.bottom_radius = 0.035
		dm.height = 0.01
		disc.mesh = dm
		disc.material_override = MeshKit.color_material(Color(0.78, 0.1, 0.1))
		disc.rotation_degrees = Vector3(90, 0, 0)
		disc.position = Vector3(-0.26, 0.44, 0)
		_flag_root.add_child(disc)
	for side: int in 2:
		var lb: Label3D = Label3D.new()
		lb.text = short_name
		lb.font_size = 56
		lb.pixel_size = 0.0022
		lb.outline_size = 0
		lb.modulate = Color(1.0, 0.95, 0.75) if faction == &"player" else Color(0.15, 0.1, 0.08)
		lb.position = Vector3(-0.13 if faction == &"player" else -0.11, 0.44, 0.005 if side == 0 else -0.005)
		lb.rotation_degrees = Vector3(0, 0 if side == 0 else 180, 0)
		lb.double_sided = false
		_flag_root.add_child(lb)


func _build_tactical_markers(base_r: float) -> void:
	# 朝向正面箭头（车辆/炮楼/机枪）
	var ak: MeshKit = MeshKit.new()
	var tip: Vector3 = Vector3(0, 0.06, -base_r - 0.18)
	var bl: Vector3 = Vector3(-0.11, 0.06, -base_r + 0.01)
	var br: Vector3 = Vector3(0.11, 0.06, -base_r + 0.01)
	ak.add_tri(tip, br, bl, Color.WHITE, Vector3.UP)
	_facing_arrow = MeshInstance3D.new()
	_facing_arrow.mesh = ak.commit()
	_facing_arrow.material_override = MeshKit.emissive_material(Color(1.0, 0.85, 0.35) if faction == &"player" else Color(1.0, 0.38, 0.25), 1.4)
	_facing_arrow.visible = false
	add_child(_facing_arrow)
	# 散兵坑沙袋环（entrenched）
	var tk: MeshKit = MeshKit.new()
	var bag_col: Color = Color(0.62, 0.52, 0.36)
	for i: int in 10:
		var a: float = TAU * float(i) / 10.0
		var p: Vector3 = Vector3(cos(a), 0, sin(a)) * (base_r + 0.05)
		tk.add_box(p + Vector3(0, 0.045, 0), Vector3(0.16, 0.09, 0.09), bag_col, -a + PI / 2.0)
	_trench_ring = MeshInstance3D.new()
	_trench_ring.mesh = tk.commit()
	_trench_ring.material_override = MeshKit.vertex_material(0.92)
	_trench_ring.visible = false
	add_child(_trench_ring)
	# 警戒伏击环（overwatch）
	_ow_ring = MeshInstance3D.new()
	var owm: TorusMesh = TorusMesh.new()
	owm.inner_radius = base_r + 0.08
	owm.outer_radius = base_r + 0.12
	owm.rings = 24
	owm.ring_segments = 4
	_ow_ring.mesh = owm
	_ow_ring.material_override = MeshKit.emissive_material(Color(1.0, 0.62, 0.12), 2.2)
	_ow_ring.position = Vector3(0, 0.04, 0)
	_ow_ring.visible = false
	add_child(_ow_ring)


func set_facing_dir_index(dir_idx: int, show_arrow: bool) -> void:
	if _facing_arrow == null:
		return
	_facing_arrow.visible = show_arrow and not destroyed
	if not show_arrow:
		return
	var d: Vector2i = HexLayout.DIRECTIONS[posmod(dir_idx, 6)]
	var w: Vector3 = HexLayout.axial_to_world(d)
	var yaw: float = atan2(-w.x, -w.z)
	_facing_arrow.rotation.y = yaw
	_visual_root.rotation.y = yaw


func set_entrenched(v: bool, animate: bool = false) -> void:
	if _trench_ring == null:
		return
	var show_it: bool = v and not destroyed
	var was_vis: bool = _trench_ring.visible
	_trench_ring.visible = show_it
	if show_it and animate and not was_vis:
		_trench_ring.scale = Vector3(1.0, 0.05, 1.0)
		var tw: Tween = create_tween()
		tw.tween_property(_trench_ring, "scale", Vector3.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func set_overwatch(v: bool) -> void:
	if _ow_ring:
		_ow_ring.visible = v and not destroyed


func anim_overwatch_sweep(speed: float = 1.0) -> void:
	if _visual_root == null:
		return
	var orig_y: float = _visual_root.rotation.y
	var tw: Tween = create_tween()
	tw.set_speed_scale(speed)
	tw.tween_property(_visual_root, "rotation:y", orig_y + 0.55, 0.16).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_visual_root, "rotation:y", orig_y - 0.55, 0.24).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_visual_root, "rotation:y", orig_y, 0.14).set_trans(Tween.TRANS_SINE)


func turn_toward(dir: Vector3, dur: float = 0.12, speed: float = 1.0) -> void:
	if dir.length_squared() < 1e-6 or _visual_root == null:
		return
	var target_yaw: float = atan2(-dir.x, -dir.z)
	var cur_yaw: float = _visual_root.rotation.y
	var diff: float = wrapf(target_yaw - cur_yaw, -PI, PI)
	if absf(diff) < 0.03 or dur <= 0.0:
		_visual_root.rotation.y = target_yaw
		return
	var tw: Tween = create_tween()
	tw.set_speed_scale(speed)
	tw.tween_property(_visual_root, "rotation:y", cur_yaw + diff, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tw.finished


func anim_recoil(dir: Vector3, speed: float = 1.0) -> void:
	if _visual_root == null or dir.length_squared() < 1e-4:
		return
	var back: Vector3 = -dir.normalized() * 0.15
	back.y = 0.0
	var tw: Tween = create_tween()
	tw.set_speed_scale(speed)
	tw.tween_property(_visual_root, "position", back, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_visual_root, "position", Vector3.ZERO, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func anim_hit_shake() -> void:
	_flash_t = 0.45
	_shake_t = 0.34


## M2 白刃冲锋：微向后蓄力 → 高速前扑撞击 → 弹回原格
func anim_melee_lunge(target_world: Vector3, speed: float = 1.0) -> void:
	var orig: Vector3 = position
	var dir: Vector3 = (target_world - orig).normalized()
	var windup: Vector3 = orig - dir * 0.22
	var impact: Vector3 = orig.lerp(target_world, 0.68) + Vector3(0, 0.18, 0)
	var tw: Tween = create_tween()
	tw.set_speed_scale(speed)
	tw.tween_property(self, "position", windup, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "position", impact, 0.12).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.tween_property(self, "position", orig, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tw.finished


## M2 击退倾斜踉跄滑移
func anim_retreat_stagger(target_world: Vector3, speed: float = 1.0) -> void:
	var tw: Tween = create_tween()
	tw.set_speed_scale(speed)
	tw.tween_property(self, "position", target_world, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_visual_root, "rotation:z", 0.26, 0.12)
	tw.tween_property(_visual_root, "rotation:z", 0.0, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tw.finished


## M2 移动步态/车辆加减速俯仰控制
func set_gait_offset(y_hop: float, tilt_z: float, pitch_x: float = 0.0) -> void:
	if _visual_root == null:
		return
	_visual_root.position.y = y_hop
	_visual_root.rotation.z = tilt_z
	_visual_root.rotation.x = pitch_x


func _build_bar(base_r: float) -> void:
	_bar_root = Node3D.new()
	_bar_root.position = Vector3(0, 0.075, base_r + 0.05)
	add_child(_bar_root)
	var bg: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.62, 0.032, 0.052)
	bg.mesh = bm
	bg.material_override = MeshKit.color_material(Color(0.08, 0.07, 0.06))
	_bar_root.add_child(bg)
	_bar_ghost = MeshInstance3D.new()
	var gm: BoxMesh = BoxMesh.new()
	gm.size = Vector3(0.58, 0.035, 0.036)
	_bar_ghost.mesh = gm
	_bar_ghost.material_override = MeshKit.emissive_material(Color(1.0, 0.96, 0.88), 0.9)
	_bar_root.add_child(_bar_ghost)
	_bar_fill = MeshInstance3D.new()
	var fm: BoxMesh = BoxMesh.new()
	fm.size = Vector3(0.58, 0.038, 0.04)
	_bar_fill.mesh = fm
	_bar_fill.material_override = MeshKit.emissive_material(Color(0.4, 0.85, 0.3), 0.6)
	_bar_root.add_child(_bar_fill)


func _build_info(h: float) -> void:
	_info = Label3D.new()
	_info.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_info.no_depth_test = true
	_info.fixed_size = false
	_info.font_size = 40
	_info.pixel_size = 0.0045
	_info.outline_size = 10
	_info.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	_info.modulate = Color(0.95, 0.92, 0.8) if faction == &"player" else Color(1.0, 0.82, 0.72)
	if is_asset:
		_info.modulate = Color(1.0, 0.9, 0.5)
	_info.position = Vector3(0, h, 0)
	_info.render_priority = 2
	_info.text = full_name
	add_child(_info)
	_status = Label3D.new()
	_status.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status.no_depth_test = true
	_status.font_size = 34
	_status.pixel_size = 0.0045
	_status.outline_size = 8
	_status.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	_status.position = Vector3(0, h + 0.2, 0)
	_status.render_priority = 2
	add_child(_status)


func set_info(strength: int, suppression: int, pinned: bool, dragging: bool, concealed: bool, extra: String = "") -> void:
	if is_asset:
		_info.text = full_name + extra
		return
	var t: String = "%s  %d" % [short_name, strength]
	if suppression > 0:
		t += "  压%d" % suppression
	_info.text = t
	var st: Array[String] = []
	var col: Color = Color(0.6, 1.0, 0.6)
	if pinned:
		st.append("【钉死】")
		col = Color(1.0, 0.35, 0.3)
	if dragging:
		st.append("【拖拽护送】")
		if not pinned:
			col = Color(1.0, 0.85, 0.35)
	if concealed and not pinned and not dragging:
		st.append("隐蔽")
	if extra != "":
		st.append(extra)
	_status.text = " ".join(st)
	_status.modulate = col
	if _bar_fill:
		var f: float = clampf(float(strength) / float(maxi(1, start_strength)), 0.0, 1.0)
		_target_ratio = f
		if f > _ghost_ratio:
			_ghost_ratio = f
		_bar_fill.scale = Vector3(maxf(f, 0.001), 1, 1)
		_bar_fill.position = Vector3(-0.29 * (1.0 - f), 0, 0)
		var m: StandardMaterial3D = _bar_fill.material_override
		var c: Color = Color(0.85, 0.25, 0.15).lerp(Color(0.4, 0.85, 0.3), f)
		m.albedo_color = c
		m.emission = c


func set_label_visible(v: bool) -> void:
	if _info:
		_info.visible = v
	if _status:
		_status.visible = v


func set_selected(v: bool) -> void:
	var changed: bool = (selected != v)
	selected = v
	_sel.visible = v
	if changed and _visual_root != null and not destroyed:
		if _lift_tween and _lift_tween.is_valid():
			_lift_tween.kill()
		_lift_tween = create_tween()
		if v:
			_sel.scale = Vector3.ONE * 0.45
			_lift_tween.tween_property(_sel, "scale", Vector3.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_lift_tween.parallel().tween_property(_visual_root, "position:y", 0.065, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			_lift_tween.tween_property(_visual_root, "position:y", 0.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func face_dir(dir: Vector3) -> void:
	if dir.length_squared() < 1e-6 or _visual_root == null:
		return
	_visual_root.rotation.y = atan2(-dir.x, -dir.z)


func get_facing() -> Vector3:
	var y: float = _visual_root.rotation.y if _visual_root != null else 0.0
	return Vector3(-sin(y), 0, -cos(y))


func flash_hit() -> void:
	_flash_t = 0.45


func mark_destroyed() -> void:
	destroyed = true
	_mat.albedo_color = Color(0.22, 0.2, 0.18)
	_sel.visible = false
	if _flag_root:
		_flag_root.visible = false
	if _bar_root:
		_bar_root.visible = false
	if _facing_arrow:
		_facing_arrow.visible = false
	if _trench_ring:
		_trench_ring.visible = false
	if _ow_ring:
		_ow_ring.visible = false
	_info.visible = false
	_status.visible = false
	for c: Node in get_children():
		if c is StaticBody3D:
			c.queue_free()
	if kind in ["truck", "motorcycle", "blockhouse", "jp_motor_infantry"]:
		_body.rotation.z = 0.12
		_smoke = CPUParticles3D.new()
		_smoke.amount = 24
		_smoke.lifetime = 3.0
		_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_smoke.emission_sphere_radius = 0.1
		_smoke.direction = Vector3(0.2, 1, 0)
		_smoke.spread = 15.0
		_smoke.initial_velocity_min = 0.25
		_smoke.initial_velocity_max = 0.4
		_smoke.gravity = Vector3(0.05, 0.05, 0)
		_smoke.scale_amount_min = 0.6
		_smoke.scale_amount_max = 1.2
		var curve: Curve = Curve.new()
		curve.add_point(Vector2(0, 0.3))
		curve.add_point(Vector2(1, 1.6))
		_smoke.scale_amount_curve = curve
		var sm: SphereMesh = SphereMesh.new()
		sm.radius = 0.08
		sm.height = 0.16
		sm.radial_segments = 6
		sm.rings = 3
		var mm: StandardMaterial3D = StandardMaterial3D.new()
		mm.albedo_color = Color(0.15, 0.14, 0.13, 0.55)
		mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mm.vertex_color_use_as_albedo = true
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.material = mm
		_smoke.mesh = sm
		var grad: Gradient = Gradient.new()
		grad.set_color(0, Color(0.3, 0.28, 0.25, 0.8))
		grad.set_color(1, Color(0.2, 0.2, 0.2, 0.0))
		_smoke.color_ramp = grad
		_smoke.position = Vector3(0, 0.3, 0)
		add_child(_smoke)


func _process(delta: float) -> void:
	if _flash_t > 0.0:
		_flash_t -= delta
		var on: bool = int(_flash_t * 22.0) % 2 == 0
		_mat.albedo_color = Color(1.6, 1.4, 1.3) if on else Color.WHITE
		if _flash_t <= 0.0:
			_mat.albedo_color = Color(0.22, 0.2, 0.18) if destroyed else Color.WHITE
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		var amp: float = (_shake_t / 0.34) * 0.12
		_visual_root.position.x = sin(_shake_t * 95.0) * amp
		_visual_root.position.z = cos(_shake_t * 80.0) * amp
		if _shake_t <= 0.0:
			_visual_root.position.x = 0.0
			_visual_root.position.z = 0.0
	if _bar_ghost != null and _ghost_ratio > _target_ratio:
		_ghost_ratio = move_toward(_ghost_ratio, _target_ratio, delta * 0.65)
		_bar_ghost.scale = Vector3(maxf(_ghost_ratio, 0.001), 1, 1)
		_bar_ghost.position = Vector3(-0.29 * (1.0 - _ghost_ratio), 0, 0)
	if selected:
		_sel_t += delta
		_sel.scale = Vector3.ONE * (1.0 + 0.05 * sin(_sel_t * 5.0))
	if _ow_ring and _ow_ring.visible:
		_ow_ring.scale = Vector3.ONE * (1.0 + 0.05 * sin(Time.get_ticks_msec() * 0.006))


static func short_name_for(full: String, template: String) -> String:
	match template:
		"jp_truck_gun":
			return "炮车"
		"jp_truck_supply":
			return "粮车"
		"jp_sidecar":
			return "摩托"
		"jp_escort_squad":
			return "护卫队"
		"jp_blockhouse":
			return "炮楼"
		"jp_motor_squad":
			return "摩步"
	if full.begins_with("一营") or full.begins_with("二营") or full.begins_with("三营"):
		return full.substr(2)
	if full.length() > 3:
		return full.substr(0, 2) + "连" if full.ends_with("连") else full.substr(0, 3)
	return full


static func kind_for(template: String, tags: Array, view_hint: Dictionary) -> String:
	if view_hint.has("piece"):
		return String(view_hint["piece"])
	if tags.has(&"blockhouse") or tags.has(&"static"):
		return "blockhouse"
	if tags.has(&"truck"):
		return "truck"
	if tags.has(&"motorcycle"):
		return "motorcycle"
	if tags.has(&"sword"):
		return "sword"
	if tags.has(&"mg"):
		return "mg"
	if tags.has(&"enemy_inf"):
		return "jp_infantry"
	return "infantry"
