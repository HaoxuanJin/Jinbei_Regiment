class_name TacticalMinimap
extends Control
## M4.4 大地图（width >= 20）极简可折叠战术线框小地图（按 M 键开关，左键点击直接平移镜头）。

signal pan_requested(hex: Vector2i)

var _state: BattleState = null


func _ready() -> void:
	custom_minimum_size = Vector2(220, 140)
	mouse_filter = Control.MOUSE_FILTER_STOP


func update_state(st: BattleState) -> void:
	_state = st
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if _state == null:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var pad: float = 8.0
			var w: float = maxf(1.0, size.x - pad * 2.0)
			var h: float = maxf(1.0, size.y - pad * 2.0)
			var col: int = clampi(int(((mb.position.x - pad) / w) * float(_state.width)), 0, _state.width - 1)
			var row: int = clampi(int(((mb.position.y - pad) / h) * float(_state.height)), 0, _state.height - 1)
			pan_requested.emit(HexUtil.offset_to_axial(Vector2i(col, row)))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.06, 0.07, 0.90), true)
	draw_rect(Rect2(Vector2.ZERO, size), UiTheme.STEEL_BORDER_HI, false, 1.5)
	if _state == null or _state.width <= 0 or _state.height <= 0:
		return
	var pad: float = 8.0
	var cw: float = (size.x - pad * 2.0) / float(_state.width)
	var ch: float = (size.y - pad * 2.0) / float(_state.height)
	for row: int in range(_state.height):
		for col: int in range(_state.width):
			var hx: Vector2i = HexUtil.offset_to_axial(Vector2i(col, row))
			var code: String = _state.terrain_at(hx)
			var tc: Color = Color(0.28, 0.24, 0.18, 0.72)
			match code:
				"R": tc = Color(0.54, 0.44, 0.30, 0.90)
				"R_BROKEN": tc = Color(0.45, 0.25, 0.16, 0.90)
				"S": tc = Color(0.48, 0.26, 0.16, 0.85)
				"G": tc = Color(0.18, 0.16, 0.13, 0.85)
				"H": tc = Color(0.42, 0.36, 0.25, 0.85)
				"V": tc = Color(0.48, 0.42, 0.34, 0.90)
				"B": tc = Color(0.55, 0.55, 0.58, 0.95)
				"W": tc = Color(0.16, 0.30, 0.44, 0.85)
			var rx: float = pad + float(col) * cw
			var ry: float = pad + float(row) * ch
			draw_rect(Rect2(Vector2(rx, ry), Vector2(maxf(2.0, cw - 1.0), maxf(2.0, ch - 1.0))), tc, true)
	# 撤离区绿框
	for eh: Vector2i in _state.extraction_hexes:
		var eo: Vector2i = HexUtil.axial_to_offset(eh)
		var rx2: float = pad + float(eo.x) * cw
		var ry2: float = pad + float(eo.y) * ch
		draw_rect(Rect2(Vector2(rx2, ry2), Vector2(cw, ch)), Color(0.32, 0.85, 0.44, 0.95), false, 1.5)
	# 活跃敌我单位圆点
	for id: StringName in _state.unit_order:
		var u: UnitState = _state.units[id]
		if not u.is_active():
			continue
		var uo: Vector2i = HexUtil.axial_to_offset(u.hex)
		var pt: Vector2 = Vector2(pad + (float(uo.x) + 0.5) * cw, pad + (float(uo.y) + 0.5) * ch)
		var uc: Color = Color(0.35, 0.78, 1.0) if u.faction == &"player" else Color(0.95, 0.28, 0.22)
		draw_circle(pt, maxf(2.8, minf(cw, ch) * 0.42), uc)
