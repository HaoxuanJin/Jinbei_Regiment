class_name UnitPlateLayer
extends Control
## M2.7 极简暗铁微型兵牌层：小巧暗铁方牌 + 迷你纯白兵种符号 + 纤细顶端血点，绝不遮挡地面 3D 士兵与载具本体。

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
		# M4.5 UoC2 风格：兵牌锚定在棋子脚底/腿部正下方，绝不遮挡 4 人写实班组与载具形象
		var world_p: Vector3 = p.global_position + Vector3(0, 0.04, 0)
		var plate: PanelContainer = _get_or_make_unit_plate(id, u.faction)
		if cam.is_position_behind(world_p):
			plate.visible = false
			continue
		var sp: Vector2 = cam.unproject_position(world_p)
		plate.visible = true
		var name_lb: Label = plate.get_meta("name_lb")
		var status_lb: Label = plate.get_meta("status_lb")
		var pip_bar: PipBadgeBar = plate.get_meta("pip_bar")
		var icon_c: Control = plate.get_meta("icon_c")
		icon_c.set_meta("tpl", u.template)
		icon_c.queue_redraw()
		name_lb.text = Piece.short_name_for(u.name, String(u.template))
		var tags: Array[String] = []
		if u.pinned:
			tags.append("钉")
		if u.entrenched:
			tags.append("壕")
		if u.overwatch:
			tags.append("警")
		if u.is_dragging():
			tags.append("拖")
		elif u.intel_marked:
			tags.append("弱")
		var tag: String = "".join(tags)
		status_lb.text = tag
		status_lb.visible = (tag != "")
		status_lb.add_theme_color_override("font_color", Color(1.0, 0.36, 0.26) if u.pinned else Color(1.0, 0.85, 0.35))
		pip_bar.spacing = 3.0
		pip_bar.row_spacing = 3.0
		pip_bar.center_rows = true
		pip_bar.set_steps(u.steps, u.faction, 14.0, false, -1)
		var sb: StyleBoxFlat = plate.get_meta("sb")
		sb.border_color = UiTheme.BRONZE_GOLD if id == selected_id else (Color(0.36, 0.62, 0.42, 0.92) if u.faction == &"player" else Color(0.84, 0.30, 0.24, 0.92))
		sb.set_border_width_all(2 if id == selected_id else 1)
		# M2.9 显著放大头顶兵牌 + 随相机距离平滑动态缩放（拉远 ≥1.05 清晰可读，拉近可达 1.75）
		var dist: float = cam.global_position.distance_to(world_p)
		var scale_k: float = clampf(19.0 / maxf(dist, 6.0), 1.05, 1.75)
		plate.scale = Vector2(scale_k, scale_k)
		plate.set_meta("last_scale", scale_k)
		var sz: Vector2 = plate.get_combined_minimum_size()
		plate.position = Vector2(sp.x - sz.x * scale_k * 0.5, sp.y + 4.0)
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
		var wp: Vector3 = board.hex_top(h) + Vector3(0, 0.48, 0)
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
	var bg: Color = Color(0.06, 0.08, 0.10, 0.62) if faction == &"player" else Color(0.14, 0.06, 0.05, 0.62)
	var bd: Color = Color(0.36, 0.62, 0.42, 0.78) if faction == &"player" else Color(0.82, 0.30, 0.24, 0.78)
	var sb: StyleBoxFlat = ViewSettings.make_box(bg, bd, 1, 3)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(vb)
	var pip_bar: PipBadgeBar = PipBadgeBar.new()
	pip_bar.spacing = 3.0
	pip_bar.row_spacing = 3.0
	pip_bar.center_rows = true
	pip_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pip_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(pip_bar)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(row)
	# 纯白 NATO 兵种符号（17×13 清晰可读）
	var icon_c: Control = Control.new()
	icon_c.custom_minimum_size = Vector2(17, 13)
	icon_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_c.draw.connect(func() -> void:
		var tpl: StringName = StringName(icon_c.get_meta("tpl", &""))
		_draw_mini_nato(icon_c, tpl)
	)
	row.add_child(icon_c)
	var name_lb: Label = Label.new()
	name_lb.add_theme_font_size_override("font_size", 13)
	name_lb.add_theme_color_override("font_color", Color(0.96, 0.94, 0.90))
	name_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_lb)
	var status_lb: Label = Label.new()
	status_lb.add_theme_font_size_override("font_size", 12)
	status_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(status_lb)
	p.set_meta("name_lb", name_lb)
	p.set_meta("status_lb", status_lb)
	p.set_meta("pip_bar", pip_bar)
	p.set_meta("icon_c", icon_c)
	p.set_meta("sb", sb)
	add_child(p)
	_unit_plates[id] = p
	return p


func _draw_mini_nato(c: Control, tpl: StringName) -> void:
	var w: float = c.size.x
	var h: float = c.size.y
	var col: Color = Color(0.95, 0.94, 0.90)
	c.draw_rect(Rect2(1, 1, w - 2, h - 2), col, false, 1.0)
	match tpl:
		&"mg_platoon":
			c.draw_line(Vector2(w * 0.5, 2), Vector2(w * 0.5, h - 2), col, 1.2)
			c.draw_line(Vector2(3, 4), Vector2(w * 0.5, 2), col, 1.1)
			c.draw_line(Vector2(w - 3, 4), Vector2(w * 0.5, 2), col, 1.1)
		&"sword_company":
			c.draw_line(Vector2(2, h - 2), Vector2(w - 2, 2), col, 1.4)
			c.draw_circle(Vector2(w * 0.5, h * 0.5), 2.0, col)
		&"jp_truck_supply", &"jp_sidecar", &"jp_truck", &"jp_moto":
			c.draw_circle(Vector2(4, h - 3), 1.8, col)
			c.draw_circle(Vector2(w - 4, h - 3), 1.8, col)
			c.draw_line(Vector2(2, h * 0.45), Vector2(w - 2, h * 0.45), col, 1.2)
		&"jp_truck_gun", &"jp_gun":
			c.draw_circle(Vector2(w * 0.5, h * 0.5), 2.4, col)
		&"jp_blockhouse", &"jp_tower":
			c.draw_rect(Rect2(4, 3, w - 8, h - 5), col, true)
		&"jp_motor_squad":
			c.draw_line(Vector2(2, 2), Vector2(w - 2, h - 3), col, 1.0)
			c.draw_line(Vector2(w - 2, 2), Vector2(2, h - 3), col, 1.0)
			c.draw_circle(Vector2(4, h - 2), 1.3, col)
			c.draw_circle(Vector2(w - 4, h - 2), 1.3, col)
		_:
			# 标准步兵交叉 X（含 inf_company / jp_escort_squad）
			c.draw_line(Vector2(2, 2), Vector2(w - 2, h - 2), col, 1.1)
			c.draw_line(Vector2(w - 2, 2), Vector2(2, h - 2), col, 1.1)


func _get_or_make_straggler_plate(sid: StringName, faction: StringName) -> PanelContainer:
	if _straggler_plates.has(sid):
		return _straggler_plates[sid]
	var p: PanelContainer = PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var is_e: bool = faction == &"enemy"
	var sb: StyleBoxFlat = ViewSettings.make_box(Color(0.18, 0.10, 0.06, 0.88) if is_e else Color(0.08, 0.16, 0.12, 0.88), Color(1.0, 0.62, 0.25) if is_e else Color(0.45, 0.92, 0.58), 1, 2)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	p.add_theme_stylebox_override("panel", sb)
	var lb: Label = Label.new()
	lb.text = "溃兵·生擒" if is_e else "失散·收拢"
	lb.add_theme_font_size_override("font_size", 10)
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
