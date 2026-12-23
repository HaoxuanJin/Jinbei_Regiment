class_name FxLayer
extends Node3D
## 战场特效：枪口火光、曳光、爆炸、冲锋号震慑、伤害飘字。全部自动回收。

var speed: float = 1.0


func _safe_speed() -> float:
	return maxf(speed, 0.1)


func _later(sec: float) -> void:
	if not is_inside_tree():
		return
	await get_tree().create_timer(sec / _safe_speed()).timeout


func muzzle_burst(from: Vector3, to: Vector3, shots: int, color: Color = Color(1.0, 0.75, 0.35)) -> void:
	for i: int in shots:
		var jitter: Vector3 = Vector3(randf_range(-0.14, 0.14), 0, randf_range(-0.14, 0.14))
		_flash(from + Vector3(0, 0.28, 0) + jitter * 0.4, color, 0.12)
		_tracer(from + Vector3(0, 0.28, 0) + jitter * 0.4, to + Vector3(0, 0.22, 0) + jitter, color)
		if i % 2 == 0:
			Sfx.play(&"rifle" if shots < 6 else &"mg")
		await _later(0.11 if shots >= 6 else 0.18)
	await _later(0.24)


func _flash(p: Vector3, color: Color, life: float) -> void:
	var light: OmniLight3D = OmniLight3D.new()
	light.light_color = color
	light.light_energy = 6.0
	light.omni_range = 2.5
	light.position = p
	add_child(light)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.08
	sm.height = 0.16
	sm.radial_segments = 6
	sm.rings = 3
	mi.mesh = sm
	mi.material_override = MeshKit.emissive_material(color, 6.0)
	mi.position = p
	add_child(mi)
	var tw: Tween = create_tween()
	tw.set_speed_scale(_safe_speed())
	tw.tween_property(light, "light_energy", 0.0, life)
	tw.parallel().tween_property(mi, "scale", Vector3.ONE * 1.8, life)
	tw.tween_callback(light.queue_free)
	tw.tween_callback(mi.queue_free)


func _tracer(from: Vector3, to: Vector3, color: Color) -> Tween:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.032, 0.032, 0.42)
	mi.mesh = bm
	mi.material_override = MeshKit.emissive_material(color.lightened(0.25), 6.0)
	add_child(mi)
	mi.position = from
	if from.distance_to(to) > 0.01:
		mi.look_at_from_position(from, to, Vector3.UP)
	var tw: Tween = create_tween()
	tw.set_speed_scale(_safe_speed())
	tw.tween_property(mi, "position", to, 0.24)
	tw.tween_callback(mi.queue_free)
	return tw


func explosion(p: Vector3, big: bool = false) -> void:
	Sfx.play(&"explosion")
	var scale_k: float = 1.6 if big else 1.0
	_flash(p + Vector3(0, 0.3, 0), Color(1.0, 0.55, 0.2), 0.35)
	var fire: CPUParticles3D = _particles(p + Vector3(0, 0.15, 0), 40, 0.6, Color(1.0, 0.6, 0.2), Color(0.3, 0.1, 0.05, 0.0), 1.5 * scale_k, 0.12 * scale_k)
	fire.gravity = Vector3(0, -2.0, 0)
	var smoke: CPUParticles3D = _particles(p + Vector3(0, 0.2, 0), 26, 1.6, Color(0.35, 0.32, 0.28, 0.85), Color(0.2, 0.2, 0.2, 0.0), 0.7 * scale_k, 0.2 * scale_k)
	smoke.gravity = Vector3(0, 0.6, 0)
	var debris: CPUParticles3D = _particles(p + Vector3(0, 0.2, 0), 18, 0.9, Color(0.3, 0.22, 0.14), Color(0.2, 0.15, 0.1, 0.0), 2.6 * scale_k, 0.04)
	debris.gravity = Vector3(0, -8.0, 0)
	_shock_ring(p + Vector3(0, 0.08, 0), Color(1.0, 0.7, 0.35, 0.8), 1.2 * scale_k, 0.4)


func _particles(p: Vector3, amount: int, life: float, c0: Color, c1: Color, vel: float, size: float) -> CPUParticles3D:
	var cp: CPUParticles3D = CPUParticles3D.new()
	cp.one_shot = true
	cp.explosiveness = 0.92
	cp.amount = amount
	cp.lifetime = life
	cp.speed_scale = _safe_speed()
	cp.direction = Vector3.UP
	cp.spread = 70.0
	cp.initial_velocity_min = vel * 0.4
	cp.initial_velocity_max = vel
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = size
	sm.height = size * 2.0
	sm.radial_segments = 6
	sm.rings = 3
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.material = m
	cp.mesh = sm
	var grad: Gradient = Gradient.new()
	grad.set_color(0, c0)
	grad.set_color(1, c1)
	cp.color_ramp = grad
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(1, 1.5))
	cp.scale_amount_curve = curve
	cp.position = p
	add_child(cp)
	cp.emitting = true
	cp.finished.connect(cp.queue_free)
	return cp


func _shock_ring(p: Vector3, color: Color, radius: float, life: float) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 32
	tm.ring_segments = 4
	mi.mesh = tm
	var m: StandardMaterial3D = MeshKit.emissive_material(color, 3.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.position = p
	mi.scale = Vector3(0.1, 0.1, 0.1)
	add_child(mi)
	var tw: Tween = create_tween()
	tw.set_speed_scale(_safe_speed())
	tw.tween_property(mi, "scale", Vector3(radius, 0.4, radius), life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(m, "albedo_color:a", 0.0, life)
	tw.tween_callback(mi.queue_free)


## 冲锋号震慑：金色冲击波 + 号角音 + 飘字；splash 为被溅射压制的单位位置。
func bugle(p: Vector3, splash: Array[Vector3]) -> void:
	Sfx.play(&"bugle")
	for k: int in 3:
		_shock_ring(p + Vector3(0, 0.1 + 0.05 * float(k), 0), Color(1.0, 0.82, 0.3, 0.9), 2.6 + float(k) * 0.8, 0.8 + 0.2 * float(k))
	var light: OmniLight3D = OmniLight3D.new()
	light.light_color = Color(1.0, 0.8, 0.4)
	light.light_energy = 10.0
	light.omni_range = 6.0
	light.position = p + Vector3(0, 1.0, 0)
	add_child(light)
	var tw: Tween = create_tween()
	tw.set_speed_scale(_safe_speed())
	tw.tween_property(light, "light_energy", 0.0, 1.2)
	tw.tween_callback(light.queue_free)
	popup(p + Vector3(0, 1.4, 0), "冲锋号震慑！", Color(1.0, 0.82, 0.3), 84, 1.8)
	# 金色光柱
	var col: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.5
	cm.height = 4.0
	col.mesh = cm
	var cmat: StandardMaterial3D = MeshKit.emissive_material(Color(1.0, 0.8, 0.35, 0.45), 2.5)
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	col.material_override = cmat
	col.position = p + Vector3(0, 2.0, 0)
	add_child(col)
	var tw2: Tween = create_tween()
	tw2.set_speed_scale(_safe_speed())
	tw2.tween_property(cmat, "albedo_color:a", 0.0, 1.4)
	tw2.tween_callback(col.queue_free)
	for s: Vector3 in splash:
		_shock_ring(s + Vector3(0, 0.1, 0), Color(1.0, 0.6, 0.2, 0.9), 1.0, 0.6)
		popup(s + Vector3(0, 0.9, 0), "震慑", Color(1.0, 0.7, 0.3), 48, 1.2)


func popup(p: Vector3, text: String, color: Color, size: int = 56, life: float = 1.3) -> void:
	var lb: Label3D = Label3D.new()
	lb.text = text
	lb.font_size = size
	lb.pixel_size = 0.005
	lb.outline_size = 12
	lb.outline_modulate = Color(0.05, 0.03, 0.02, 0.95)
	lb.modulate = color
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.render_priority = 5
	lb.position = p
	add_child(lb)
	var tw: Tween = create_tween()
	tw.set_speed_scale(_safe_speed())
	tw.tween_property(lb, "position", p + Vector3(0, 0.7, 0), life).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lb, "modulate:a", 0.0, life).set_delay(life * 0.5)
	tw.tween_callback(lb.queue_free)


func melee_clash(p: Vector3) -> void:
	Sfx.play(&"melee")
	for i: int in 5:
		_flash(p + Vector3(randf_range(-0.3, 0.3), 0.3, randf_range(-0.3, 0.3)), Color(1.0, 0.9, 0.7), 0.14)
		await _later(0.13)
	explosion(p, false)


func drag_line(a: Vector3, b: Vector3, mi: MeshInstance3D) -> void:
	# 拖拽连线：更新已存在的细圆柱
	var mid: Vector3 = (a + b) * 0.5
	var d: float = a.distance_to(b)
	mi.visible = d > 0.05
	if not mi.visible:
		return
	mi.position = mid
	mi.look_at_from_position(mid, b, Vector3.UP if absf((b - a).normalized().y) < 0.95 else Vector3.RIGHT)
	mi.rotate_object_local(Vector3.RIGHT, PI / 2.0)
	mi.scale = Vector3(1, d, 1)


## 落子/击退黄土尘圈
func dust_ring(p: Vector3) -> void:
	_shock_ring(p + Vector3(0, 0.04, 0), Color(0.76, 0.64, 0.44, 0.65), 0.72, 0.32)
	var dust: CPUParticles3D = _particles(p + Vector3(0, 0.06, 0), 10, 0.45, Color(0.76, 0.64, 0.44, 0.7), Color(0.6, 0.5, 0.35, 0.0), 0.9, 0.05)
	dust.gravity = Vector3(0, -1.5, 0)


## 弹着点火花与土屑
func impact_sparks(p: Vector3) -> void:
	var sp: CPUParticles3D = _particles(p + Vector3(0, 0.2, 0), 14, 0.38, Color(1.0, 0.85, 0.35), Color(0.9, 0.3, 0.1, 0.0), 2.2, 0.035)
	sp.gravity = Vector3(0, -6.5, 0)
	var dirt: CPUParticles3D = _particles(p + Vector3(0, 0.12, 0), 10, 0.55, Color(0.55, 0.42, 0.26, 0.85), Color(0.4, 0.32, 0.2, 0.0), 1.6, 0.055)
	dirt.gravity = Vector3(0, -7.0, 0)


## 围歼 Shatter 碎裂特效
func shatter_fx(p: Vector3) -> void:
	Sfx.play(&"shatter")
	_shock_ring(p + Vector3(0, 0.1, 0), Color(1.0, 0.22, 0.15, 0.95), 1.8, 0.55)
	_shock_ring(p + Vector3(0, 0.14, 0), Color(1.0, 0.75, 0.25, 0.9), 1.3, 0.42)
	var shards: CPUParticles3D = _particles(p + Vector3(0, 0.25, 0), 28, 0.75, Color(1.0, 0.32, 0.2), Color(0.25, 0.12, 0.08, 0.0), 3.2, 0.06)
	shards.gravity = Vector3(0, -8.0, 0)
	popup(p + Vector3(0, 1.35, 0), "围歼重创！", Color(1.0, 0.25, 0.18), 76, 1.6)


## M2 手榴弹 / 掷弹筒 3D 抛物线弹道，飞抵目标落地爆炸
func projectile_arc(from: Vector3, to: Vector3, arc_height: float = 1.6) -> void:
	var shell: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 0.065
	sm.height = 0.13
	shell.mesh = sm
	shell.material_override = MeshKit.emissive_material(Color(1.0, 0.65, 0.2), 4.0)
	shell.position = from + Vector3(0, 0.35, 0)
	add_child(shell)
	var trail: CPUParticles3D = _particles(Vector3.ZERO, 16, 0.35, Color(0.8, 0.75, 0.65, 0.7), Color(0.4, 0.38, 0.35, 0.0), 0.2, 0.04)
	trail.one_shot = false
	trail.explosiveness = 0.0
	trail.gravity = Vector3(0, 0.3, 0)
	trail.reparent(shell, false)
	trail.position = Vector3.ZERO
	var p0: Vector3 = from + Vector3(0, 0.35, 0)
	var p1: Vector3 = to + Vector3(0, 0.15, 0)
	var dur: float = 0.62
	var tw: Tween = create_tween()
	tw.set_speed_scale(_safe_speed())
	tw.tween_method(func(t: float) -> void:
		var pos: Vector3 = p0.lerp(p1, t)
		pos.y += 4.0 * arc_height * t * (1.0 - t)
		shell.position = pos
	, 0.0, 1.0, dur)
	await tw.finished
	if is_instance_valid(shell):
		shell.queue_free()
	explosion(to, false)


## M2 白刃弧形刀光特效
func slash_arc(p: Vector3, dir: Vector3) -> void:
	var kit: MeshKit = MeshKit.new()
	var segs: int = 10
	for i: int in segs:
		var a0: float = -PI * 0.45 + PI * 0.9 * float(i) / float(segs)
		var a1: float = -PI * 0.45 + PI * 0.9 * float(i + 1) / float(segs)
		var r_in: float = 0.32
		var r_out: float = 0.68
		var v0: Vector3 = Vector3(sin(a0) * r_in, 0.0, -cos(a0) * r_in)
		var v1: Vector3 = Vector3(sin(a0) * r_out, 0.04, -cos(a0) * r_out)
		var v2: Vector3 = Vector3(sin(a1) * r_out, 0.04, -cos(a1) * r_out)
		var v3: Vector3 = Vector3(sin(a1) * r_in, 0.0, -cos(a1) * r_in)
		kit.add_quad(v0, v1, v2, v3, Color.WHITE, Vector3.UP)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = kit.commit()
	var m: StandardMaterial3D = MeshKit.emissive_material(Color(1.0, 0.95, 0.78, 0.95), 5.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.position = p + Vector3(0, 0.35, 0)
	if dir.length_squared() > 1e-4:
		mi.rotation.y = atan2(-dir.x, -dir.z)
	mi.scale = Vector3(0.4, 1.0, 0.4)
	add_child(mi)
	var tw: Tween = create_tween()
	tw.set_speed_scale(_safe_speed())
	tw.tween_property(mi, "scale", Vector3(1.25, 1.0, 1.25), 0.16).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(m, "albedo_color:a", 0.0, 0.22)
	tw.tween_callback(mi.queue_free)


## M2.6 点击移动/确认开火双环脉冲确认波纹
func move_ripple(p: Vector3) -> void:
	_shock_ring(p + Vector3(0, 0.05, 0), Color(0.45, 0.92, 1.0, 0.95), 0.92, 0.34)
	_shock_ring(p + Vector3(0, 0.08, 0), Color(0.95, 0.78, 0.35, 0.85), 0.62, 0.26)


## M2 警戒伏击金色扇形扫描波纹
func overwatch_sweep_wave(p: Vector3) -> void:
	_shock_ring(p + Vector3(0, 0.08, 0), Color(1.0, 0.76, 0.22, 0.92), 1.9, 0.55)
	_shock_ring(p + Vector3(0, 0.11, 0), Color(1.0, 0.55, 0.14, 0.75), 1.25, 0.42)


## M2 地形烧毁/崩塌烟火过渡
func terrain_burn_fx(p: Vector3) -> void:
	_flash(p + Vector3(0, 0.2, 0), Color(1.0, 0.45, 0.12), 0.4)
	var fire: CPUParticles3D = _particles(p + Vector3(0, 0.12, 0), 26, 0.8, Color(1.0, 0.52, 0.15), Color(0.2, 0.08, 0.04, 0.0), 1.1, 0.1)
	fire.gravity = Vector3(0, 0.5, 0)
	var smoke: CPUParticles3D = _particles(p + Vector3(0, 0.2, 0), 20, 1.5, Color(0.25, 0.22, 0.2, 0.8), Color(0.15, 0.15, 0.15, 0.0), 0.6, 0.18)
	smoke.gravity = Vector3(0, 0.8, 0)


func terrain_collapse_fx(p: Vector3) -> void:
	explosion(p, false)
	dust_ring(p)
