class_name UnitPlateLayer
extends Control
## M2.5 屏幕空间 UoC2 悬浮兵牌层：在每个 3D 单位头顶绘制精致的番号 + UoC2 圆点/立体圆角方形特种兵牌 + 状态标签，以及地图溃军标记。

var _unit_plates: Dictionary = {}      # StringName -> PanelContainer
var _straggler_plates: Dictionary = {} # StringName -> PanelContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_plates(cam: Camera3D, state: BattleState, unit_pieces: Dictionary, board: HexBoard, selected_id: StringName) -> void:
	if cam == null or state == null:
		return
	var seen_u: Dictionary = {}
	for id: StringName in state.unit_order:
		var u: UnitState = state.units[id]
		if not u.is_active() or not unit_pieces.has(id):
			continue
		seen_u[id] = true
		var p: Piece = unit_pieces[id]
		var world_p: Vector3 = p.global_position + Vector3(0, p.head_height(), 0)
		var plate: PanelContainer = _get_or_make_unit_plate(id, u.faction)
		if cam.is_position_behind(world_p):
			plate.visible = false
			continue
		var sp: Vector2 = cam.unproject_position(world_p)
		plate.visible = true
		var name_lb: Label = plate.get_meta("name_lb")
		var status_lb: Label = plate.get_meta("status_lb")
		var pip_bar: PipBadgeBar = plate.get_meta("pip_bar")
		var sn: String = Piece.short_name_for(u.name, String(u.template))
		name_lb.text = sn
		var tags: Array[String] = []
		if u.pinned:
			tags.append("钉死")
		if u.overwatch:
			tags.append("警戒")
		if u.is_dragging():
			tags.append("拖拽")
		if u.intel_marked:
			tags.append("弱点+1")
		elif not u.has_fired and u.faction == &"player" and state.is_concealing(u.hex):
			tags.append("隐蔽")
		status_lb.text = " ".join(tags)
		status_lb.visible = not tags.is_empty()
		status_lb.add_theme_color_override("font_color", Color(1.0, 0.35, 0.25) if u.pinned else Color(1.0, 0.85, 0.35))
		pip_bar.set_steps(u.steps, u.faction, 14.0)
		var sb: StyleBoxFlat = plate.get_meta("sb")
		sb.border_color = Color(0.45, 0.95, 1.0) if id == selected_id else (Color(0.36, 0.56, 0.78, 0.9) if u.faction == &"player" else Color(0.78, 0.30, 0.24, 0.9))
		sb.set_border_width_all(2 if id == selected_id else 1)
		var sz: Vector2 = plate.get_combined_minimum_size()
		plate.position = Vector2(sp.x - sz.x * 0.5, sp.y - sz.y - 6.0)
	for old_id: Variant in _unit_plates.keys():
		if not seen_u.has(old_id):
			(_unit_plates[old_id] as Control).visible = false
	# 溃军 / 失散兵标记
	var seen_s: Dictionary = {}
	for sid: Variant in state.stragglers.keys():
		var sd: Dictionary = state.stragglers[sid]
		var h: Vector2i = sd.get("hex", Vector2i.ZERO)
		if not board.has_hex(h):
			continue
		seen_s[sid] = true
		var wp: Vector3 = board.hex_top(h) + Vector3(0, 0.45, 0)
		var sp_plate: PanelContainer = _get_or_make_straggler_plate(StringName(str(sid)), StringName(str(sd.get("faction", "enemy"))))
		if cam.is_position_behind(wp):
			sp_plate.visible = false
			continue
		var sp2: Vector2 = cam.unproject_position(wp)
		sp_plate.visible = true
		var sz2: Vector2 = sp_plate.get_combined_minimum_size()
		sp_plate.position = Vector2(sp2.x - sz2.x * 0.5, sp2.y - sz2.y)
	for old_sid: Variant in _straggler_plates.keys():
		if not seen_s.has(old_sid):
			(_straggler_plates[old_sid] as Control).visible = false


func _get_or_make_unit_plate(id: StringName, faction: StringName) -> PanelContainer:
	if _unit_plates.has(id):
		return _unit_plates[id]
	var p: PanelContainer = PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg: Color = Color(0.08, 0.11, 0.15, 0.88) if faction == &"player" else Color(0.16, 0.08, 0.07, 0.88)
	var bd: Color = Color(0.36, 0.56, 0.78, 0.9) if faction == &"player" else Color(0.78, 0.30, 0.24, 0.9)
	var sb: StyleBoxFlat = ViewSettings.make_box(bg, bd, 1, 4)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(vb)
	var hdr: HBoxContainer = HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 5)
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(hdr)
	var name_lb: Label = Label.new()
	name_lb.add_theme_font_size_override("font_size", 12)
	name_lb.add_theme_color_override("font_color", Color(0.95, 0.93, 0.86))
	name_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(name_lb)
	var status_lb: Label = Label.new()
	status_lb.add_theme_font_size_override("font_size", 11)
	status_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(status_lb)
	var pip_bar: PipBadgeBar = PipBadgeBar.new()
	pip_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(pip_bar)
	p.set_meta("name_lb", name_lb)
	p.set_meta("status_lb", status_lb)
	p.set_meta("pip_bar", pip_bar)
	p.set_meta("sb", sb)
	add_child(p)
	_unit_plates[id] = p
	return p


func _get_or_make_straggler_plate(sid: StringName, faction: StringName) -> PanelContainer:
	if _straggler_plates.has(sid):
		return _straggler_plates[sid]
	var p: PanelContainer = PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var is_e: bool = faction == &"enemy"
	var sb: StyleBoxFlat = ViewSettings.make_box(Color(0.18, 0.10, 0.06, 0.90) if is_e else Color(0.08, 0.16, 0.12, 0.90), Color(1.0, 0.62, 0.25) if is_e else Color(0.45, 0.92, 0.58), 1, 4)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	var lb: Label = Label.new()
	lb.text = "⚑ 敌溃兵（靠拢生擒）" if is_e else "⚑ 我失散兵（靠拢收拢）"
	lb.add_theme_font_size_override("font_size", 11)
	lb.add_theme_color_override("font_color", Color(1.0, 0.82, 0.42) if is_e else Color(0.70, 1.0, 0.72))
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(lb)
	add_child(p)
	_straggler_plates[sid] = p
	return p


func clear_all() -> void:
	for c: Node in get_children():
		c.queue_free()
	_unit_plates.clear()
	_straggler_plates.clear()
