class_name TacticalMinimap
extends Control
## M2.6 实时战术小地图（196×140）：地形色块 + 我军蓝点（选中白圈）+ 敌军红点 + 炮楼方标 + 撤离区 + 溃兵黄点 + 白色相机视口框；左键点击/拖动瞬移相机。

signal jump_requested(world_pos: Vector3)

var _state: BattleState
var _board: HexBoard
var _cam_focus: Vector3 = Vector3.ZERO
var _cam_dist: float = 20.0
var _selected_id: StringName = &""
var _dragging: bool = false


func _ready() -> void:
	custom_minimum_size = Vector2(196, 136)
	mouse_filter = Control.MOUSE_FILTER_STOP


func update_map(state: BattleState, board: HexBoard, cam_focus: Vector3, cam_dist: float, selected_id: StringName) -> void:
	_state = state
	_board = board
	_cam_focus = cam_focus
	_cam_dist = cam_dist
	_selected_id = selected_id
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if _board == null:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			if mb.pressed:
				_emit_jump(mb.position)
				accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_emit_jump((event as InputEventMouseMotion).position)
		accept_event()


func _emit_jump(local_pos: Vector2) -> void:
	var c: Vector3 = _board.board_center()
	var e: Vector3 = _board.board_extent()
	var pad: float = 6.0
	var u: float = clampf((local_pos.x - pad) / maxf(1.0, size.x - pad * 2.0), 0.0, 1.0)
	var v: float = clampf((local_pos.y - pad) / maxf(1.0, size.y - pad * 2.0), 0.0, 1.0)
	var wx: float = (c.x - e.x * 0.52) + u * (e.x * 1.04)
	var wz: float = (c.z - e.z * 0.52) + v * (e.z * 1.04)
	jump_requested.emit(Vector3(wx, 0.0, wz))


func _world_to_mini(wp: Vector3) -> Vector2:
	var c: Vector3 = _board.board_center()
	var e: Vector3 = _board.board_extent()
	var pad: float = 6.0
	var u: float = (wp.x - (c.x - e.x * 0.52)) / maxf(1.0, e.x * 1.04)
	var v: float = (wp.z - (c.z - e.z * 0.52)) / maxf(1.0, e.z * 1.04)
	return Vector2(pad + u * (size.x - pad * 2.0), pad + v * (size.y - pad * 2.0))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.06, 0.07, 0.96), true)
	draw_rect(Rect2(Vector2.ZERO, size), UiTheme.STEEL_BORDER_HI, false, 2.0)
	if _state == null or _board == null:
		return
	var cell_r: float = clampf((size.x - 14.0) / float(maxi(1, _state.width)) * 0.52, 4.0, 8.0)
	# 地形色块
	for h: Variant in _state.terrain.keys():
		var vh: Vector2i = h
		var code: String = str(_state.terrain[vh])
		var mp: Vector2 = _world_to_mini(HexLayout.axial_to_world(vh))
		var col: Color = Color(0.36, 0.32, 0.25)
		match code:
			"R":
				col = Color(0.56, 0.50, 0.38)
			"R_BROKEN":
				col = Color(0.38, 0.28, 0.20)
			"G":
				col = Color(0.22, 0.28, 0.20)
			"S":
				col = Color(0.32, 0.34, 0.20)
			"S_BURNT":
				col = Color(0.16, 0.14, 0.12)
			"H", "B":
				col = Color(0.46, 0.40, 0.32)
			"V", "V_RUIN":
				col = Color(0.44, 0.36, 0.28)
			"W":
				col = Color(0.14, 0.24, 0.30)
		draw_rect(Rect2(mp - Vector2(cell_r, cell_r * 0.85), Vector2(cell_r * 2.0, cell_r * 1.7)), col, true)
	# 西北撤离区绿框
	for eh: Vector2i in _state.extraction_hexes:
		var ep: Vector2 = _world_to_mini(HexLayout.axial_to_world(eh))
		draw_rect(Rect2(ep - Vector2(cell_r * 0.9, cell_r * 0.75), Vector2(cell_r * 1.8, cell_r * 1.5)), Color(0.35, 0.88, 0.42, 0.85), false, 1.5)
	# 溃兵黄点
	for sid: Variant in _state.stragglers.keys():
		var sd: Dictionary = _state.stragglers[sid]
		var sp: Vector2 = _world_to_mini(HexLayout.axial_to_world(sd.get("hex", Vector2i.ZERO)))
		draw_circle(sp, 3.0, Color(1.0, 0.84, 0.25))
	# 单位点位
	for uid: StringName in _state.unit_order:
		var u: UnitState = _state.units[uid]
		if not u.is_active():
			continue
		var up: Vector2 = _world_to_mini(HexLayout.axial_to_world(u.hex))
		if u.faction == &"player":
			draw_circle(up, 4.2, Color(0.34, 0.72, 1.0))
			if uid == _selected_id:
				draw_arc(up, 6.5, 0, TAU, 16, Color(1.0, 0.98, 0.85), 1.6, true)
		else:
			if u.has_tag(&"blockhouse"):
				draw_rect(Rect2(up - Vector2(4.5, 4.5), Vector2(9, 9)), Color(0.95, 0.26, 0.20), true)
				draw_rect(Rect2(up - Vector2(4.5, 4.5), Vector2(9, 9)), Color(1.0, 0.85, 0.6), false, 1.0)
			else:
				draw_circle(up, 3.8, Color(0.95, 0.26, 0.20))
	# 白色相机视口框
	var cf: Vector2 = _world_to_mini(_cam_focus)
	var vw: float = clampf(_cam_dist * 3.2, 26.0, size.x * 0.85)
	var vh2: float = vw * 0.56
	draw_rect(Rect2(cf - Vector2(vw * 0.5, vh2 * 0.5), Vector2(vw, vh2)), Color(1.0, 0.98, 0.92, 0.85), false, 1.4)
