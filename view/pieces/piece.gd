class_name Piece
extends Node3D
## M2.5 真实战场棋子：去厚木铜底座改为极细贴地战术光环；步兵支持 3–5 人多兵人战术班组（与 steps 1:1 联动：站立/蹲伏/阵亡）。

const SQUAD_OFFSETS: Array[Vector3] = [
	Vector3(-0.04, 0.0, -0.22),
	Vector3(-0.30, 0.0, 0.06),
	Vector3(0.28, 0.0, 0.02),
	Vector3(0.06, 0.0, 0.28),
]
const SQUAD_YAWS_DEG: Array[float] = [-6.0, 14.0, -16.0, 9.0]

var unit_id: StringName = &""
var faction: StringName = &"player"
var kind: String = "infantry"
var cargo: String = ""
var is_asset: bool = false
var is_squad: bool = false
var hex: Vector2i = Vector2i.ZERO
var full_name: String = ""
var short_name: String = ""
var start_strength: int = 1

var _visual_root: Node3D
var _squad_root: Node3D
var _squad_nodes: Array[Node3D] = []
var _squad_kinds: Array[StringName] = []
var _single_node: Node3D
var _base_ring: MeshInstance3D
var _info: Label3D
var _sel: MeshInstance3D
var _facing_arrow: MeshInstance3D
var _trench_ring: Node3D
var _ow_ring: MeshInstance3D
var _smoke: CPUParticles3D
var _flash_t: float = 0.0
var _shake_t: float = 0.0
var _sel_t: float = 0.0
var _lift_tween: Tween
var _lunge_tween: Tween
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
	is_squad = (not is_asset) and (kind in ["infantry", "sword", "mg", "jp_infantry", "jp_motor_infantry"])
	name = "Piece_%s" % String(p_id)
	_build()


func _build() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)
	_squad_root = Node3D.new()
	_squad_root.name = "SquadRoot"
	_visual_root.add_child(_squad_root)
	var ring_r: float = 0.48 if not is_asset else 0.30
	if kind == "blockhouse":
		ring_r = 0.62
	# 极细贴地战术光环（彻底去掉厚木铜底座）
	if not is_asset:
		_base_ring = MeshInstance3D.new()
		var btm: TorusMesh = TorusMesh.new()
		btm.inner_radius = ring_r - 0.025
		btm.outer_radius = ring_r
		btm.rings = 28
		btm.ring_segments = 4
		_base_ring.mesh = btm
		var rcol: Color = Color(0.32, 0.66, 0.92, 0.68) if faction == &"player" else Color(0.88, 0.28, 0.22, 0.68)
		_base_ring.material_override = MeshKit.unshaded_material(rcol)
		_base_ring.position = Vector3(0, 0.025, 0)
		add_child(_base_ring)
	# 非班组（车辆/火炮/炮楼/资产）直接落地放置单模型
	if not is_squad:
		var slug: String = ModelLibrary.slug_for_piece(kind)
		if slug != "" and ModelLibrary.has_model(slug):
			_single_node = ModelLibrary.instantiate(slug)
		if _single_node == null:
			_single_node = _fallback_mesh(kind)
		_visual_root.add_child(_single_node)
	# 选中光环
	_sel = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = ring_r + 0.02
	tm.outer_radius = ring_r + 0.07
	tm.rings = 28
	tm.ring_segments = 6
	_sel.mesh = tm
	_sel.material_override = MeshKit.emissive_material(Color(0.45, 0.95, 1.0), 3.0)
	_sel.position = Vector3(0, 0.035, 0)
	_sel.visible = false
	add_child(_sel)
	if is_asset:
		_build_asset_label(0.54)
		return
	_build_tactical_markers(ring_r)
	# 拾取碰撞
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 0
	body.set_meta("unit_id", unit_id)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var cyl: CylinderShape3D = CylinderShape3D.new()
	cyl.radius = ring_r
	cyl.height = 1.2 if kind == "blockhouse" else 0.62
	cs.shape = cyl
	cs.position = Vector3(0, cyl.height * 0.5, 0)
	body.add_child(cs)
	add_child(body)


## 同步步兵 3–4 人真实战术班组（与 UnitState.steps 数量及压制态 1:1 联动：站立/蹲伏/阵亡）
func sync_steps(steps: Array, is_pinned: bool = false) -> void:
	if not is_squad or destroyed or steps.is_empty():
		return
	var target_n: int = clampi(steps.size(), 1, SQUAD_OFFSETS.size())
	var need_rebuild: bool = target_n != _squad_kinds.size()
	if not need_rebuild:
		for i: int in target_n:
			var sk: StringName = StringName(str((steps[i] as Dictionary).get("kind", "inf")))
			if sk != _squad_kinds[i]:
				need_rebuild = true
				break
	if need_rebuild:
		for c: Node in _squad_root.get_children():
			c.queue_free()
		_squad_nodes.clear()
		_squad_kinds.clear()
		for i: int in target_n:
			var sk: StringName = StringName(str((steps[i] as Dictionary).get("kind", "inf")))
			_squad_kinds.append(sk)
			var m_node: Node3D = _spawn_soldier_for_step(sk)
			m_node.position = SQUAD_OFFSETS[i]
			m_node.rotation_degrees.y = SQUAD_YAWS_DEG[i] if i < SQUAD_YAWS_DEG.size() else 0.0
			_squad_root.add_child(m_node)
			_squad_nodes.append(m_node)
	# 活跃=站立，被压制或钉死=明显压低身姿蹲伏/隐蔽掩体姿势
	var supp_total: int = 0
	for s_d: Variant in steps:
		if s_d is Dictionary and StringName(str((s_d as Dictionary).get("state", "active"))) != &"active":
			supp_total += 1
	var crouch_count: int = target_n if is_pinned else mini(target_n, supp_total)
	for i2: int in _squad_nodes.size():
		var st_v: StringName = StringName(str((steps[i2] as Dictionary).get("state", "active"))) if i2 < steps.size() else &"active"
		var should_crouch: bool = is_pinned or (st_v != &"active") or (i2 >= target_n - crouch_count)
		var sn: Node3D = _squad_nodes[i2]
		var base_y: float = float(sn.get_meta("ground_y", 0.0))
		if not should_crouch:
			sn.scale = Vector3.ONE
			sn.position.y = base_y
			sn.rotation.x = 0.0
		else:
			sn.scale = Vector3(1.04, 0.62, 1.04)
			sn.position.y = base_y - 0.03
			sn.rotation.x = -0.28


## 将多兵人班组每位士兵精准贴合连续黄土地形起伏
func ground_squad_to_board(board: HexBoard) -> void:
	if not is_squad or destroyed or board == null or _squad_nodes.is_empty():
		return
	var yaw: float = _visual_root.rotation.y if _visual_root != null else 0.0
	var root_y: float = position.y
	for i: int in _squad_nodes.size():
		var sn: Node3D = _squad_nodes[i]
		if not is_instance_valid(sn):
			continue
		var off: Vector3 = SQUAD_OFFSETS[i].rotated(Vector3.UP, yaw)
		var wy: float = board.sample_height(position.x + off.x, position.z + off.z)
		var local_y: float = wy - root_y
		sn.set_meta("ground_y", local_y)
		sn.position.y = local_y - (0.03 if sn.scale.y < 0.8 else 0.0)


func _spawn_soldier_for_step(step_kind: StringName) -> Node3D:
	var slug: String = ""
	var h: float = 0.50
	match step_kind:
		&"mg":
			slug = "hmg_team"
			h = 0.42
		&"sword":
			slug = "dadao_assault"
			h = 0.52
		&"mortar":
			if faction == &"player" and ModelLibrary.has_model("type92_gun_crew"):
				slug = "type92_gun_crew"
				h = 0.46
			else:
				slug = "hmg_team" if faction == &"player" else "jp_infantry_squad"
				h = 0.44
		_:
			slug = "eighth_route_infantry" if faction == &"player" else "jp_infantry_squad"
			h = 0.50
	if ModelLibrary.has_model(slug):
		var inst: Node3D = ModelLibrary.instantiate(slug, h)
		if inst != null:
			return inst
	return _fallback_mesh("infantry" if faction == &"player" else "jp_infantry")


func _fallback_mesh(k: String) -> Node3D:
	var kit: MeshKit = MeshKit.new()
	var col: Color = Color(0.36, 0.42, 0.46) if faction == &"player" else Color(0.52, 0.46, 0.30)
	if is_asset:
		col = Color(0.55, 0.44, 0.25)
	if k == "blockhouse":
		kit.add_prism(Vector3.ZERO, 0.42, 1.1, 8, Color(0.42, 0.40, 0.38), Color(0.34, 0.32, 0.30))
	elif k == "medkit":
		kit.add_box(Vector3(0, 0.08, 0), Vector3(0.24, 0.16, 0.18), Color(0.88, 0.86, 0.80))
		kit.add_box(Vector3(0, 0.165, 0), Vector3(0.12, 0.01, 0.04), Color(0.8, 0.12, 0.10))
		kit.add_box(Vector3(0, 0.165, 0), Vector3(0.04, 0.01, 0.12), Color(0.8, 0.12, 0.10))
	else:
		kit.add_box(Vector3(0, 0.22, 0), Vector3(0.16, 0.44, 0.14), col)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = MeshKit.vertex_material(0.75)
	return mi


func _build_tactical_markers(ring_r: float) -> void:
	# 贴地朝向微标箭头
	var ak: MeshKit = MeshKit.new()
	var tip: Vector3 = Vector3(0, 0.04, -ring_r - 0.18)
	var bl: Vector3 = Vector3(-0.10, 0.04, -ring_r + 0.01)
	var br: Vector3 = Vector3(0.10, 0.04, -ring_r + 0.01)
	ak.add_tri(tip, br, bl, Color.WHITE, Vector3.UP)
	_facing_arrow = MeshInstance3D.new()
	_facing_arrow.mesh = ak.commit()
	_facing_arrow.material_override = MeshKit.emissive_material(Color(1.0, 0.85, 0.35) if faction == &"player" else Color(1.0, 0.35, 0.22), 1.6)
	_facing_arrow.visible = false
	add_child(_facing_arrow)
	# 散兵坑沙袋环（优先加载 Tripo entrench_sandbags GLB，缺失时回退程序化沙袋垛）
	if ModelLibrary.has_model("entrench_sandbags"):
		_trench_ring = ModelLibrary.instantiate("entrench_sandbags", 0.30)
	if _trench_ring == null:
		var tk: MeshKit = MeshKit.new()
		var bag_col: Color = Color(0.50, 0.44, 0.32)
		for i: int in 10:
			var a: float = TAU * float(i) / 10.0
			var p: Vector3 = Vector3(cos(a), 0, sin(a)) * (ring_r + 0.06)
			tk.add_box(p + Vector3(0, 0.045, 0), Vector3(0.16, 0.09, 0.09), bag_col, -a + PI / 2.0)
		var tr_mi: MeshInstance3D = MeshInstance3D.new()
		tr_mi.mesh = tk.commit()
		tr_mi.material_override = MeshKit.vertex_material(0.95)
		_trench_ring = tr_mi
	_trench_ring.visible = false
	add_child(_trench_ring)
	# 警戒伏击光环
	_ow_ring = MeshInstance3D.new()
	var owm: TorusMesh = TorusMesh.new()
	owm.inner_radius = ring_r + 0.08
	owm.outer_radius = ring_r + 0.12
	owm.rings = 24
	owm.ring_segments = 4
	_ow_ring.mesh = owm
	_ow_ring.material_override = MeshKit.emissive_material(Color(1.0, 0.62, 0.12), 2.2)
	_ow_ring.position = Vector3(0, 0.04, 0)
	_ow_ring.visible = false
	add_child(_ow_ring)


func _build_asset_label(h: float) -> void:
	_info = Label3D.new()
	_info.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_info.no_depth_test = true
	_info.font_size = 38
	_info.pixel_size = 0.0045
	_info.outline_size = 10
	_info.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	_info.modulate = Color(1.0, 0.90, 0.48)
	_info.position = Vector3(0, h, 0)
	_info.render_priority = 2
	_info.text = full_name
	add_child(_info)


func head_height() -> float:
	if kind == "blockhouse":
		return 1.55
	if kind == "truck":
		return 0.95
	return 0.85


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
	tw.set_speed_scale(maxf(speed, 0.1))
	tw.tween_property(_visual_root, "rotation:y", orig_y + 0.55, 0.16).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_visual_root, "rotation:y", orig_y - 0.55, 0.24).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_visual_root, "rotation:y", orig_y, 0.14).set_trans(Tween.TRANS_SINE)


func turn_toward(dir: Vector3, dur: float = 0.12, speed: float = 1.0) -> void:
	if dir.length_squared() < 1e-6 or _visual_root == null or not is_inside_tree():
		return
	var target_yaw: float = atan2(-dir.x, -dir.z)
	var cur_yaw: float = _visual_root.rotation.y
	var diff: float = wrapf(target_yaw - cur_yaw, -PI, PI)
	if absf(diff) < 0.03 or dur <= 0.0:
		_visual_root.rotation.y = target_yaw
		return
	var tw: Tween = create_tween()
	tw.set_speed_scale(maxf(speed, 0.1))
	tw.tween_property(_visual_root, "rotation:y", cur_yaw + diff, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tw.finished


func anim_recoil(dir: Vector3, speed: float = 1.0) -> void:
	if _visual_root == null or dir.length_squared() < 1e-4:
		return
	var back: Vector3 = -dir.normalized() * 0.14
	back.y = 0.0
	var tw: Tween = create_tween()
	tw.set_speed_scale(maxf(speed, 0.1))
	tw.tween_property(_visual_root, "position", back, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(_visual_root, "position", Vector3.ZERO, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func anim_hit_shake() -> void:
	_flash_t = 0.42
	_shake_t = 0.34


func anim_melee_lunge(target_world: Vector3, speed: float = 1.0) -> void:
	if not is_inside_tree():
		return
	cancel_lunge()
	var orig: Vector3 = position
	var dir: Vector3 = (target_world - orig).normalized()
	var windup: Vector3 = orig - dir * 0.22
	var impact: Vector3 = orig.lerp(target_world, 0.68) + Vector3(0, 0.16, 0)
	_lunge_tween = create_tween()
	_lunge_tween.set_speed_scale(maxf(speed, 0.1))
	_lunge_tween.tween_property(self, "position", windup, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_lunge_tween.tween_property(self, "position", impact, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	_lunge_tween.tween_property(self, "position", orig, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await _lunge_tween.finished


func cancel_lunge() -> void:
	if _lunge_tween and _lunge_tween.is_valid():
		_lunge_tween.kill()
	_lunge_tween = null


func anim_retreat_stagger(target_world: Vector3, speed: float = 1.0) -> void:
	if not is_inside_tree() or _visual_root == null:
		position = target_world
		return
	var tw: Tween = create_tween()
	tw.set_speed_scale(maxf(speed, 0.1))
	tw.tween_property(self, "position", target_world, 0.48).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(_visual_root, "rotation:z", 0.26, 0.20)
	tw.tween_property(_visual_root, "rotation:z", 0.0, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await tw.finished


func set_gait_offset(y_hop: float, tilt_z: float, pitch_x: float = 0.0) -> void:
	if _visual_root == null:
		return
	_visual_root.position.y = y_hop
	_visual_root.rotation.z = tilt_z
	_visual_root.rotation.x = pitch_x


func set_selected(v: bool) -> void:
	var changed: bool = (selected != v)
	selected = v
	_sel.visible = v
	if changed and _visual_root != null and not destroyed:
		if _lift_tween and _lift_tween.is_valid():
			_lift_tween.kill()
		_lift_tween = create_tween()
		if v:
			_sel_t = 0.0
			_sel.scale = Vector3.ONE * 0.45
			_lift_tween.tween_property(_sel, "scale", Vector3.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_lift_tween.parallel().tween_property(_visual_root, "position:y", 0.05, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			_lift_tween.tween_property(_visual_root, "position:y", 0.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func face_dir(dir: Vector3) -> void:
	if dir.length_squared() < 1e-6 or _visual_root == null:
		return
	_visual_root.rotation.y = atan2(-dir.x, -dir.z)


func get_facing() -> Vector3:
	var y: float = _visual_root.rotation.y if _visual_root != null else 0.0
	return Vector3(-sin(y), 0, -cos(y))


func mark_destroyed() -> void:
	destroyed = true
	_sel.visible = false
	if _base_ring:
		_base_ring.visible = false
	if _facing_arrow:
		_facing_arrow.visible = false
	if _trench_ring:
		_trench_ring.visible = false
	if _ow_ring:
		_ow_ring.visible = false
	if _info:
		_info.visible = false
	for c: Node in get_children():
		if c is StaticBody3D:
			c.queue_free()
	if is_squad:
		if _squad_nodes.is_empty():
			var fall_n: int = clampi(start_strength / 20, 1, SQUAD_OFFSETS.size())
			for i: int in fall_n:
				var m_node: Node3D = _spawn_soldier_for_step(&"inf")
				m_node.position = SQUAD_OFFSETS[i]
				m_node.rotation_degrees.y = float((i * 19 - 22) % 35)
				_squad_root.add_child(m_node)
				_squad_nodes.append(m_node)
		# 阵亡士兵倒地留痕
		for sn: Node3D in _squad_nodes:
			sn.scale = Vector3.ONE
			sn.rotation.x = PI * 0.48
			sn.position.y = 0.04
	elif kind in ["truck", "motorcycle", "blockhouse"]:
		_visual_root.rotation.z = 0.14
		_smoke = CPUParticles3D.new()
		_smoke.amount = 26
		_smoke.lifetime = 3.2
		_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		_smoke.emission_sphere_radius = 0.12
		_smoke.direction = Vector3(0.2, 1, 0.05)
		_smoke.spread = 15.0
		_smoke.initial_velocity_min = 0.35
		_smoke.initial_velocity_max = 0.55
		_smoke.gravity = Vector3(0.06, 0.05, 0)
		var sm: SphereMesh = SphereMesh.new()
		sm.radius = 0.10
		sm.height = 0.20
		sm.radial_segments = 6
		sm.rings = 3
		var mm: StandardMaterial3D = StandardMaterial3D.new()
		mm.albedo_color = Color(0.11, 0.10, 0.09, 0.68)
		mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.material = mm
		_smoke.mesh = sm
		_smoke.position = Vector3(0, 0.3, 0)
		add_child(_smoke)


func _process(delta: float) -> void:
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		var amp: float = (_shake_t / 0.34) * 0.12
		_visual_root.position.x = sin(_shake_t * 95.0) * amp
		_visual_root.position.z = cos(_shake_t * 80.0) * amp
		if _shake_t <= 0.0:
			_visual_root.position.x = 0.0
			_visual_root.position.z = 0.0
	if selected:
		_sel_t += delta
		if _lift_tween == null or not _lift_tween.is_valid():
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
	if full.begins_with("团属"):
		return full.substr(2)
	if full.length() > 4:
		return full.substr(0, 3)
	return full


static func kind_for(template: String, tags: Array, view_hint: Dictionary) -> String:
	if view_hint.has("piece"):
		return str(view_hint["piece"])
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
