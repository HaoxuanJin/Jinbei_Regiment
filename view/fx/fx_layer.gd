class_name FxLayer
extends Node3D
## 战场特效：枪口火光、曳光、爆炸、冲锋号震慑、伤害飘字。全部自动回收。

var speed: float = 1.0


func _later(sec: float) -> void:
	await get_tree().create_timer(sec / maxf(speed, 0.1)).timeout


func muzzle_burst(from: Vector3, to: Vector3, shots: int, color: Color = Color(1.0, 0.75, 0.35)) -> void:
	for i: int in shots:
		var jitter: Vector3 = Vector3(randf_range(-0.15, 0.15), 0, randf_range(-0.15, 0.15))
		_flash(from + Vector3(0, 0.25, 0) + jitter * 0.5, color, 0.12)
		_tracer(from + Vector3(0, 0.25, 0) + jitter * 0.5, to + Vector3(0, 0.2, 0) + jitter, color)
		if i % 2 == 0:
			Sfx.play(&"rifle" if shots < 6 else &"mg")
		await _later(0.07 if shots >= 6 else 0.14)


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
	tw.set_speed_scale(speed)
	tw.tween_property(light, "light_energy", 0.0, life)
	tw.parallel().tween_property(mi, "scale", Vector3.ONE * 1.8, life)
	tw.tween_callback(light.queue_free)
	tw.tween_callback(mi.queue_free)


func _tracer(from: Vector3, to: Vector3, color: Color) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.025, 0.025, 0.35)
	mi.mesh = bm
	mi.material_override = MeshKit.emissive_material(color.lightened(0.2), 5.0)
	add_child(mi)
	mi.position = from
	if from.distance_to(to) > 0.01:
		mi.look_at_from_position(from, to, Vector3.UP)
	var tw: Tween = create_tween()
	tw.set_speed_scale(speed)
	tw.tween_property(mi, "position", to, 0.18)
	tw.tween_callback(mi.queue_free)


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
	cp.speed_scale = speed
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
	tw.set_speed_scale(speed)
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
	tw.set_speed_scale(speed)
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
	tw2.set_speed_scale(speed)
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
	tw.set_speed_scale(speed)
	tw.tween_property(lb, "position", p + Vector3(0, 0.7, 0), life).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lb, "modulate:a", 0.0, life).set_delay(life * 0.5)
	tw.tween_callback(lb.queue_free)


func melee_clash(p: Vector3) -> void:
	Sfx.play(&"melee")
	for i: int in 5:
		_flash(p + Vector3(randf_range(-0.3, 0.3), 0.3, randf_range(-0.3, 0.3)), Color(1.0, 0.9, 0.7), 0.1)
		await _later(0.08)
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
