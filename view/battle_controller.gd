class_name BattleController
extends Node3D
## M1.5 战斗主控制器：6 AP 统一池 + 纯 UoC2 战果预览与直出打击感 + 敌我射程/视线/火力网/路径预判/快捷键。
## 绝不直接修改 BattleState；全部通过 BattleSim 公共 API 与事件队列驱动。

const LEVEL_PATH: String = "res://data/levels/l01_convoy_ambush.json"
const ATTACK_ORDERS: Array[StringName] = [&"ambush", &"volley", &"mg_suppress", &"grenadier", &"melee", &"feint"]

var sim: BattleSim
var level_data: Dictionary = {}
var _orders_meta: Dictionary = {}
var _units_meta: Dictionary = {}
var _terrain_meta: Dictionary = {}
var seed_value: int = 193909
var start_in_deployment: bool = true

var board: HexBoard
var table_env: TableEnvironment
var cam_rig: CameraRig
var fx: FxLayer
var hud: BattleHUD
var _pieces_root: Node3D
var _lines_root: Node3D

var unit_pieces: Dictionary = {}     # StringName -> Piece
var asset_pieces: Dictionary = {}    # StringName -> Piece
var drag_lines: Dictionary = {}      # StringName -> MeshInstance3D

var selected_unit: StringName = &""
var active_order: StringName = &""
var legal_orders: Array[Dictionary] = []
var reachable: Dictionary = {}
var pending_target: StringName = &""
var pending_order: StringName = &""
var inspected_enemy: StringName = &""
var show_threat_map: bool = false
var hover_hex: Vector2i = Vector2i(-999, -999)
var busy: bool = false
var _skip_requested: bool = false
var _drag_line_mesh: CylinderMesh
var _drag_line_mat: StandardMaterial3D


func _ready() -> void:
	Sfx.reset()
	Sfx.host = self
	ViewSettings.changed.connect(_on_settings_changed)
	_drag_line_mesh = CylinderMesh.new()
	_drag_line_mesh.top_radius = 0.025
	_drag_line_mesh.bottom_radius = 0.025
	_drag_line_mesh.height = 1.0
	_drag_line_mat = MeshKit.emissive_material(Color(1.0, 0.85, 0.35), 1.5)
	_orders_meta = _load_json("res://data/orders.json").get("orders", {}) as Dictionary
	_units_meta = _load_json("res://data/units.json")
	_terrain_meta = _load_json("res://data/terrain.json")
	seed_value = ViewSettings.pending_seed
	start_in_deployment = ViewSettings.start_in_deployment
	_build_scene_nodes()
	start_battle(seed_value, start_in_deployment)


func _exit_tree() -> void:
	if ViewSettings.changed.is_connected(_on_settings_changed):
		ViewSettings.changed.disconnect(_on_settings_changed)


func _process(_delta: float) -> void:
	if cam_rig != null:
		cam_rig.input_enabled = not _is_modal_open()
	if hud != null and board != null and get_viewport() != null:
		var hov_ctrl: Control = get_viewport().gui_get_hovered_control()
		if hov_ctrl != null and hover_hex != Vector2i(-999, -999):
			hover_hex = Vector2i(-999, -999)
			board.set_hover(hover_hex, false)
			board.hide_lock_reticle()
			board.clear_highlights("path")
			if not _is_hover_tooltip_control(hov_ctrl):
				hud.hide_hover_bubble()
	if sim != null and hud != null and cam_rig != null:
		if hud.plate_layer != null:
			hud.plate_layer.update_plates(cam_rig.camera, sim.get_state(), unit_pieces, board, selected_unit)


func _is_hover_tooltip_control(c: Control) -> bool:
	if c == null or hud == null:
		return false
	return (hud.order_bar != null and (c == hud.order_bar or hud.order_bar.is_ancestor_of(c))) \
		or (hud.unit_tabs != null and (c == hud.unit_tabs or hud.unit_tabs.is_ancestor_of(c)))


func _is_modal_open() -> bool:
	if hud == null:
		return false
	return (hud.briefing_modal != null and hud.briefing_modal.visible) \
		or (hud.settings_modal != null and hud.settings_modal.visible) \
		or (hud.settlement != null and hud.settlement.visible) \
		or (hud._withdraw_dialog != null and hud._withdraw_dialog.visible)


func _build_scene_nodes() -> void:
	board = HexBoard.new()
	board.name = "HexBoard"
	add_child(board)
	_pieces_root = Node3D.new()
	_pieces_root.name = "Pieces"
	add_child(_pieces_root)
	_lines_root = Node3D.new()
	_lines_root.name = "DragLines"
	add_child(_lines_root)
	fx = FxLayer.new()
	fx.name = "FxLayer"
	fx.speed = ViewSettings.anim_speed
	add_child(fx)
	table_env = TableEnvironment.new()
	table_env.name = "TableEnvironment"
	add_child(table_env)
	cam_rig = CameraRig.new()
	cam_rig.name = "CameraRig"
	cam_rig.short_right_click.connect(_on_cancel_action)
	add_child(cam_rig)
	hud = BattleHUD.new()
	hud.name = "BattleHUD"
	add_child(hud)
	hud.order_selected.connect(_on_order_selected)
	hud.order_hovered.connect(_on_order_hovered)
	hud.order_unhovered.connect(func() -> void: hud.hide_hover_bubble())
	hud.preview_order_switched.connect(_on_preview_order_switched)
	hud.unit_tab_selected.connect(_on_unit_tab_selected)
	hud.unit_tab_hovered.connect(_on_unit_tab_hovered)
	hud.unit_tab_unhovered.connect(func() -> void: hud.hide_hover_bubble())
	hud.end_turn_pressed.connect(_on_end_turn_pressed)
	hud.start_battle_pressed.connect(_on_start_battle_pressed)
	hud.deploy_rotate_pressed.connect(_on_deploy_rotate_pressed)
	hud.undo_pressed.connect(_on_undo_pressed)
	hud.threat_toggled.connect(_on_threat_toggled)
	hud.withdraw_all_confirmed.connect(_on_withdraw_all)
	hud.attack_confirmed.connect(_on_attack_confirmed)
	hud.attack_cancelled.connect(_on_attack_cancelled)
	hud.skip_pressed.connect(_on_skip_pressed)
	hud.briefing_pressed.connect(func() -> void:
		if sim != null and hud.briefing_modal != null:
			hud.hide_hover_bubble()
			hud.briefing_modal.show_briefing(level_data, sim.get_state())
	)
	hud.restart_pressed.connect(func() -> void: start_battle(seed_value + 1, true))
	hud.title_pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/title.tscn"))
	hud.base_hub_pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/base_hub.tscn"))
	hud.card_selected.connect(_on_card_selected)
	hud.hq_order_selected.connect(_on_hq_order_selected)
	hud.minimap_pan_requested.connect(func(hx: Vector2i) -> void:
		if board != null and cam_rig != null and board.has_hex(hx):
			cam_rig.look_at_point(board.hex_top(hx))
	)


func _on_settings_changed() -> void:
	if fx:
		fx.speed = ViewSettings.anim_speed
	Sfx.sync_volume()


func start_battle(p_seed: int, in_deploy: bool = true) -> void:
	seed_value = p_seed
	start_in_deployment = in_deploy
	selected_unit = &""
	active_order = &""
	pending_target = &""
	pending_order = &""
	inspected_enemy = &""
	busy = false
	_clear_pieces()
	if hud != null and hud.plate_layer != null:
		hud.plate_layer.clear_all()
	var lv_path: String = LevelLoader.level_path_for_id(ViewSettings.active_level_id) if ViewSettings.active_level_id != "" else LEVEL_PATH
	level_data = _load_json(lv_path)
	if level_data.is_empty():
		level_data = _load_json(LEVEL_PATH)
	var rng: SimRng = SimRng.new(seed_value)
	var ctx: BaseSupportContext = null
	if ViewSettings.campaign != null and not ViewSettings.deployed_unit_ids.is_empty():
		ctx = BaseManager.build_battle_context(ViewSettings.campaign, ViewSettings.deployed_unit_ids)
	if ctx == null or ctx.units.is_empty():
		ctx = BaseSupportContext.make_default(rng)
	sim = BattleSim.create(level_data, ctx, seed_value, in_deploy)
	var state: BattleState = sim.get_state()
	_build_from_state(state)
	var center: Vector3 = board.board_center()
	var extent: Vector3 = board.board_extent()
	for c: Node in table_env.get_children():
		c.queue_free()
	table_env.build(center, extent)
	cam_rig.bounds_min = center - extent * 0.65
	cam_rig.bounds_max = center + extent * 0.65
	cam_rig.set_view(center + Vector3(-0.5, 0, 0.5), 0.0, 48.0, 20.5, true)
	hud.settlement.visible = false
	hud.preview_panel.hide_preview()
	hud.hide_hover_bubble()
	hud.log_rt.clear()
	hud.log_rt.append_text("[color=#a82820]【作战简报】%s[/color]\n%s\n" % [str(level_data.get("name", "")), str(level_data.get("briefing", ""))])
	hud.push_log("[color=#f2bf52]【作战开始】%s[/color]" % str(level_data.get("name", "")))
	if state.phase == &"deployment":
		hud.show_banner("战前部署 · 布置北侧伏击阵地", ViewSettings.COL_GOLD, 1.8)
		if hud.briefing_modal != null:
			hud.briefing_modal.show_briefing(level_data, state)
	else:
		if hud.briefing_modal != null:
			hud.briefing_modal.visible = false
		hud.show_banner("第 1 回合 · 我方伏击行动", ViewSettings.COL_GOLD, 1.6)
	var pids: Array[StringName] = sim.get_unit_ids(&"player")
	if not pids.is_empty():
		select_unit(pids[0])
	else:
		_refresh_hud()


func _load_json(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed as Dictionary if parsed is Dictionary else {}


func _clear_pieces() -> void:
	for c: Node in _pieces_root.get_children():
		c.queue_free()
	for c: Node in _lines_root.get_children():
		c.queue_free()
	unit_pieces.clear()
	asset_pieces.clear()
	drag_lines.clear()


func _build_from_state(state: BattleState) -> void:
	var rows: Array = level_data.get("terrain", [])
	board.extraction_open = state.extraction_open
	board.build(rows, state.extraction_hexes)
	for h: Vector2i in state.terrain.keys():
		board.set_terrain(h, str(state.terrain[h]))
	board.sync_wrecks(state.wrecks)
	board.sync_mines(state.mines)
	for id: StringName in state.unit_order:
		var u: UnitState = state.units[id]
		if u.is_active():
			_spawn_unit_piece(u, state)
	for aid: StringName in state.assets.keys():
		var a: Dictionary = state.assets[aid]
		var st_v: StringName = StringName(a.get("status", &"map"))
		if st_v == &"map" or (st_v == &"carried" and bool(a.get("heavy", false))):
			_spawn_asset_piece(aid, a)
	_sync_all_pieces()


func _spawn_unit_piece(u: UnitState, state: BattleState) -> Piece:
	if unit_pieces.has(u.id):
		return unit_pieces[u.id]
	var tpl: Dictionary = state.unit_templates.get(String(u.template), {})
	var vh: Dictionary = tpl.get("view", {})
	var kind: String = Piece.kind_for(String(u.template), u.tags, vh)
	var cargo: String = str(vh.get("cargo", ""))
	var p: Piece = Piece.new()
	p.start_strength = maxi(1, u.start_strength)
	p.setup(u.id, u.faction, kind, u.name, Piece.short_name_for(u.name, String(u.template)), cargo, false)
	p.hex = u.hex
	p.position = board.hex_top(u.hex)
	if u.has_facing:
		p.set_facing_dir_index(u.facing, true)
	else:
		p.face_dir(Vector3(0, 0, 1) if u.faction == &"player" else Vector3(1, 0, 0))
	_pieces_root.add_child(p)
	unit_pieces[u.id] = p
	return p


func _spawn_asset_piece(aid: StringName, a: Dictionary) -> Piece:
	if asset_pieces.has(aid):
		return asset_pieces[aid]
	var kind_key: String = str(a.get("kind", "crate"))
	var piece_kind: String = "crate"
	match kind_key:
		"type92_gun":
			piece_kind = "gun"
		"supply_crate":
			piece_kind = "crate"
		"codebook":
			piece_kind = "book"
		"field_map":
			piece_kind = "map"
		"medicine":
			piece_kind = "medkit"
	var p: Piece = Piece.new()
	p.setup(aid, &"neutral", piece_kind, str(a.get("name", kind_key)), str(a.get("name", kind_key)), "", true)
	var h: Vector2i = a.get("hex", Vector2i.ZERO)
	p.hex = h
	p.position = _asset_world_pos(aid, a)
	_pieces_root.add_child(p)
	asset_pieces[aid] = p
	return p


func _asset_world_pos(aid: StringName, a: Dictionary) -> Vector3:
	var h: Vector2i = a.get("hex", Vector2i.ZERO)
	var base: Vector3 = board.hex_top(h)
	var carrier: StringName = StringName(a.get("carried_by", &""))
	if carrier != &"" and unit_pieces.has(carrier):
		var up: Piece = unit_pieces[carrier]
		return up.position - up.get_facing() * 0.48
	var state: BattleState = sim.get_state()
	if state.unit_at(h) != null:
		return base + Vector3(0.32, 0.0, 0.28)
	var idx: int = state.assets_at(h).find(aid)
	if idx > 0:
		return base + Vector3(0.28 * float(idx), 0.0, -0.22 * float(idx))
	return base


func _sync_all_pieces() -> void:
	var state: BattleState = sim.get_state()
	board.sync_wrecks(state.wrecks)
	board.sync_mines(state.mines)
	for id: StringName in state.unit_order:
		var u: UnitState = state.units[id]
		if u.is_active():
			var p: Piece = _spawn_unit_piece(u, state)
			p.cancel_lunge()
			p.hex = u.hex
			p.position = board.hex_top(u.hex)
			p.visible = true
			if u.has_facing:
				p.set_facing_dir_index(u.facing, true)
			p.sync_steps(u.steps, u.pinned)
			p.ground_squad_to_board(board)
			p.set_entrenched(u.entrenched)
			p.set_overwatch(u.overwatch)
			p.set_selected(id == selected_unit)
		elif unit_pieces.has(id):
			var p2: Piece = unit_pieces[id]
			if u.status == &"extracted" or u.status == &"exited" or u.status == &"encircled":
				p2.visible = false
			elif u.status == &"destroyed" and not p2.destroyed:
				p2.mark_destroyed()
	for aid: StringName in state.assets.keys():
		var a: Dictionary = state.assets[aid]
		var st_v: StringName = StringName(a.get("status", &"map"))
		var is_heavy: bool = bool(a.get("heavy", false))
		if st_v == &"map" or (st_v == &"carried" and is_heavy):
			var ap: Piece = _spawn_asset_piece(aid, a)
			ap.visible = true
			ap.hex = a.get("hex", Vector2i.ZERO)
			ap.position = _asset_world_pos(aid, a)
			_update_drag_line(aid, a)
		else:
			if asset_pieces.has(aid):
				(asset_pieces[aid] as Piece).visible = false
			_remove_drag_line(aid)


func _update_drag_line(aid: StringName, a: Dictionary) -> void:
	var carrier: StringName = StringName(a.get("carried_by", &""))
	if not bool(a.get("heavy", false)) or carrier == &"" or not unit_pieces.has(carrier) or not asset_pieces.has(aid):
		_remove_drag_line(aid)
		return
	var line: MeshInstance3D
	if drag_lines.has(aid):
		line = drag_lines[aid]
	else:
		line = MeshInstance3D.new()
		line.mesh = _drag_line_mesh
		line.material_override = _drag_line_mat
		_lines_root.add_child(line)
		drag_lines[aid] = line
	var up: Piece = unit_pieces[carrier]
	var ap: Piece = asset_pieces[aid]
	fx.drag_line(up.position + Vector3(0, 0.14, 0), ap.position + Vector3(0, 0.14, 0), line)


func _remove_drag_line(aid: StringName) -> void:
	if drag_lines.has(aid):
		(drag_lines[aid] as Node).queue_free()
		drag_lines.erase(aid)


# ------------------------------------------------------------ 输入、快捷键与拾取

func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event
		if ke.pressed and not ke.echo and ke.physical_keycode == KEY_ESCAPE:
			handle_escape()
			if get_viewport() != null:
				get_viewport().set_input_as_handled()


func handle_escape() -> void:
	if hud == null:
		return
	if hud.briefing_modal != null and hud.briefing_modal.visible:
		hud.briefing_modal.close_modal()
		return
	if hud.settings_modal != null and hud.settings_modal.visible:
		hud.settings_modal.close_modal()
		return
	if hud.settlement != null and hud.settlement.visible:
		return
	if hud._withdraw_dialog != null and hud._withdraw_dialog.visible:
		hud._withdraw_dialog.hide()
		return
	if busy:
		return
	if pending_target != &"" or inspected_enemy != &"" or (active_order != &"" and active_order != &"move"):
		_on_cancel_action()
		return
	# 无待取消的瞄准/指令时：ESC 立刻呼出暂停/设置菜单
	Sfx.play(&"ui_mech_click")
	hud.hide_hover_bubble()
	hud.settings_modal.visible = true


func _unhandled_input(event: InputEvent) -> void:
	if _is_modal_open():
		return
	if event.is_action_pressed(&"skip_anim") and busy:
		_on_skip_pressed()
		return
	if busy:
		return
	if event.is_action_pressed(&"cancel"):
		handle_escape()
		return
	if event is InputEventKey:
		var ke: InputEventKey = event
		if ke.pressed and not ke.echo:
			match ke.physical_keycode:
				KEY_TAB:
					_cycle_next_unit()
					get_viewport().set_input_as_handled()
					return
				KEY_V:
					hud.btn_threat.button_pressed = not hud.btn_threat.button_pressed
					get_viewport().set_input_as_handled()
					return
				KEY_L:
					hud.toggle_log_drawer()
					get_viewport().set_input_as_handled()
					return
				KEY_Z:
					_on_undo_pressed()
					get_viewport().set_input_as_handled()
					return
				KEY_R:
					if sim != null and sim.get_state().phase == &"deployment":
						_on_deploy_rotate_pressed()
						get_viewport().set_input_as_handled()
						return
				KEY_M:
					if sim != null and selected_unit != &"" and not _find_legal_order(&"place_mine").is_empty():
						_on_order_selected(&"place_mine")
						get_viewport().set_input_as_handled()
						return
				KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
					var slot: int = ke.physical_keycode - KEY_1 + 1
					var oid: StringName = hud.hotkey_order(slot)
					if oid != &"":
						_on_order_selected(oid)
						get_viewport().set_input_as_handled()
						return
	if event is InputEventMouseMotion:
		if get_viewport() != null and get_viewport().gui_get_hovered_control() != null:
			if hover_hex != Vector2i(-999, -999):
				hover_hex = Vector2i(-999, -999)
				board.set_hover(hover_hex, false)
				board.hide_lock_reticle()
				board.clear_highlights("path")
			if not _is_hover_tooltip_control(get_viewport().gui_get_hovered_control()):
				hud.hide_hover_bubble()
			return
		var picked: Dictionary = _pick_under_mouse()
		var h: Vector2i = picked.get("hex", Vector2i(-999, -999))
		if h != hover_hex:
			hover_hex = h
			board.set_hover(h, board.has_hex(h))
			_on_hover_changed(picked)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_handle_left_click()


func _on_cancel_action() -> void:
	if busy or _is_modal_open():
		return
	if pending_target != &"":
		_on_attack_cancelled()
	elif inspected_enemy != &"":
		inspected_enemy = &""
		_refresh_highlights()
	elif active_order != &"" and active_order != &"move":
		active_order = &"move" if not _find_legal_order(&"move").is_empty() else &""
		_refresh_highlights()
		_refresh_hud()
	else:
		select_unit(&"")


func _cycle_next_unit() -> void:
	var pids: Array[StringName] = sim.get_unit_ids(&"player")
	if pids.is_empty():
		return
	var state: BattleState = sim.get_state()
	var with_ap: Array[StringName] = []
	for uid: StringName in pids:
		var u: UnitState = state.get_unit(uid)
		if u != null and u.ap >= 0.5:
			with_ap.append(uid)
	var pool: Array[StringName] = with_ap if not with_ap.is_empty() else pids
	var idx: int = pool.find(selected_unit)
	var next_id: StringName = pool[(idx + 1) % pool.size()]
	Sfx.play(&"ui_select")
	select_unit(next_id)
	if unit_pieces.has(next_id):
		cam_rig.look_at_point((unit_pieces[next_id] as Piece).position)


func _pick_under_mouse() -> Dictionary:
	var cam: Camera3D = cam_rig.camera
	if cam == null:
		return {}
	var mp: Vector2 = get_viewport().get_mouse_position()
	var origin: Vector3 = cam.project_ray_origin(mp)
	var dir: Vector3 = cam.project_ray_normal(mp)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var q_unit: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + dir * 120.0, 2)
	var r_unit: Dictionary = space.intersect_ray(q_unit)
	if not r_unit.is_empty():
		var col: Object = r_unit["collider"]
		if col is Node and (col as Node).has_meta("unit_id"):
			var uid: StringName = (col as Node).get_meta("unit_id")
			var u: UnitState = sim.get_state().get_unit(uid)
			if u != null and u.is_active():
				return {"unit_id": uid, "hex": u.hex}
	var q_hex: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + dir * 120.0, 1)
	var r_hex: Dictionary = space.intersect_ray(q_hex)
	if not r_hex.is_empty():
		var col2: Object = r_hex["collider"]
		if col2 is Node and (col2 as Node).has_meta("hex"):
			var h: Vector2i = (col2 as Node).get_meta("hex")
			var u2: UnitState = sim.get_state().unit_at(h)
			return {"hex": h, "unit_id": u2.id if u2 != null else &""}
	return {}


func _on_hover_changed(picked: Dictionary) -> void:
	board.clear_highlights("path")
	board.hide_lock_reticle()
	hud.hide_hover_bubble()
	if not picked.has("hex"):
		if inspected_enemy != &"":
			inspected_enemy = &""
			_refresh_enemy_overlay()
		return
	var h: Vector2i = picked["hex"]
	var state: BattleState = sim.get_state()
	if not state.in_bounds(h):
		return
	var uid: StringName = picked.get("unit_id", &"")
	var mp: Vector2 = get_viewport().get_mouse_position()
	# 0) 战前部署期悬停部署格：预览隐蔽性与公路视野
	if state.phase == &"deployment":
		if state.deploy_hexes.has(h):
			var los_road: int = 0
			for rh: Vector2i in state.convoy_route:
				if HexUtil.distance(h, rh) <= 2 and sim.has_los(h, rh):
					los_road += 1
			var def_b: int = absi(state.cover_at(h))
			var btxt: String = "[color=#70e070]伏击部署格[/color] — %s（防御 +%d）%s\n可覆盖公路 %d 格射界  |  左键部署/一键换位" % [
				state.terrain_name(h), def_b, " [隐蔽]" if state.is_concealing(h) else "", los_road
			]
			hud.show_hover_bubble(mp, btxt)
			hud.set_tip("左键将选中部队部署至此格（已有友军则一键互换）")
		else:
			hud.show_hover_bubble(mp, _build_terrain_hover_bubble(h))
		return
	# 1) 悬停敌方/我方 3D 单位：弹出半透明介绍窗
	if uid != &"":
		var u_hov: UnitState = state.get_unit(uid)
		if u_hov != null and u_hov.faction == &"enemy" and u_hov.is_active():
			if inspected_enemy != uid:
				inspected_enemy = uid
				_refresh_enemy_overlay()
			var bubble: String = _build_enemy_hover_bubble(u_hov)
			var can_atk: bool = (selected_unit != &"" and _pick_default_attack_order(selected_unit, u_hov.id) != &"")
			if can_atk:
				board.show_lock_reticle(u_hov.hex)
				TacticalCursor.apply(&"melee" if active_order == &"melee" else &"attack")
			else:
				TacticalCursor.apply(&"default")
			if bubble != "":
				hud.show_hover_bubble(mp, bubble)
			hud.set_tip("%s（活跃 %d/%d 步）— %s" % [u_hov.name, u_hov.active_steps(), u_hov.total_steps(), "左键直接开火预览" if can_atk else "移近至射程内可开火"])
			return
		elif u_hov != null and u_hov.faction == &"player" and u_hov.is_active():
			if inspected_enemy != &"":
				inspected_enemy = &""
				_refresh_enemy_overlay()
			TacticalCursor.apply(&"default")
			hud.show_hover_bubble(mp, _build_friendly_hover_bubble(u_hov))
			hud.set_tip("%s（活跃 %d/%d 步 · 剩余 %s AP）" % [u_hov.name, u_hov.active_steps(), u_hov.total_steps(), UnitCard.fmt_ap(u_hov.ap)])
			return
	if inspected_enemy != &"":
		inspected_enemy = &""
		_refresh_enemy_overlay()
	# 2) 悬停蓝色可达格：绘制折线路径 + AP 消耗 + 落点战术气泡（正向防御 +N）
	if active_order == &"move" and selected_unit != &"" and reachable.has(h):
		TacticalCursor.apply(&"move")
		var path: Array[Vector2i] = sim.get_move_path(selected_unit, h)
		if path.size() >= 2:
			board.show_path(path)
		var bubble2: String = _build_move_hover_bubble(h)
		hud.show_hover_bubble(mp, bubble2)
		var cost: float = float(reachable[h])
		var su: UnitState = state.get_unit(selected_unit)
		var rem: float = maxf(0.0, su.ap - cost) if su != null else 0.0
		var def_b2: int = absi(state.cover_at(h)) + (1 if state.has_wreck(h) else 0)
		hud.set_tip("%s（防御 +%d）— 移动消耗 %s AP，剩余 %s AP" % [state.terrain_name(h), def_b2, UnitCard.fmt_ap(cost), UnitCard.fmt_ap(rem)])
		return
	# 3) 攻击模式下悬停被视线阻挡的格
	if active_order in ATTACK_ORDERS and selected_unit != &"":
		var info: Dictionary = sim.get_attack_range_info(selected_unit, active_order)
		var blocked: Array = info.get("in_range_blocked", [])
		if blocked.has(h):
			TacticalCursor.apply(&"blocked")
			hud.show_hover_bubble(mp, "[color=#ff7755]视线受阻[/color]\n" + _build_terrain_hover_bubble(h))
			hud.set_tip("视线受阻：该格被高粱地/村院或砖石炮楼遮挡")
			return
	TacticalCursor.apply(&"engineer" if (active_order == &"sabotage_road" or active_order == &"place_mine") else &"default")
	var def_b3: int = absi(state.cover_at(h)) + (1 if state.has_wreck(h) else 0)
	var base_info: String = "%s（防御 +%d）" % [state.terrain_name(h), def_b3]
	if state.has_wreck(h):
		base_info += " [残骸防御+1]"
	if state.is_concealing(h):
		base_info += " [隐蔽]"
	if state.is_extraction_hex(h):
		base_info += " [撤离区]"
	hud.show_hover_bubble(mp, _build_terrain_hover_bubble(h))
	hud.set_tip(base_info)


func _on_order_hovered(oid: StringName, screen_pos: Vector2) -> void:
	if sim == null:
		return
	if oid == &"undo":
		hud.show_hover_bubble(screen_pos, "[color=#f2bf52]撤销移动 [Z][/color]\n退回本回合最近一次移动前的原位并返还 AP（仅限未开火、未惊动新敌前可用）。")
		return
	var od: Dictionary = _orders_meta.get(String(oid), {})
	var oname: String = str(od.get("name", BattleHUD.ORDER_NAMES.get(oid, String(oid))))
	var desc: String = str(od.get("desc", ""))
	var ap_v: float = float(od.get("ap", 0.0))
	var ammo_v: int = int(od.get("ammo", 0))
	var rng_v: int = int(od.get("range", 0))
	var has_cnt: bool = bool(od.get("has_counter", false))
	var meta_parts: Array[String] = []
	if ap_v > 0.0:
		meta_parts.append("%s AP" % UnitCard.fmt_ap(ap_v))
	if ammo_v > 0:
		meta_parts.append("%d 弹药" % ammo_v)
	if rng_v > 0:
		meta_parts.append("射程 %d 格" % rng_v)
		meta_parts.append("[color=#ff8866]触发反击[/color]" if has_cnt else "[color=#70e070]远程免反击[/color]")
	var lines: Array[String] = ["[color=#f2bf52]%s[/color]" % oname]
	if not meta_parts.is_empty():
		lines.append(" · ".join(meta_parts))
	if desc != "":
		lines.append("[color=#d8d4c8]%s[/color]" % desc)
	hud.show_hover_bubble(screen_pos, "\n".join(lines))


func _on_unit_tab_hovered(uid: StringName, screen_pos: Vector2) -> void:
	if sim == null:
		return
	var u: UnitState = sim.get_state().get_unit(uid)
	if u != null and u.is_active():
		hud.show_hover_bubble(screen_pos, _build_friendly_hover_bubble(u))


func _build_friendly_hover_bubble(u: UnitState) -> String:
	var state: BattleState = sim.get_state()
	var td: Dictionary = _units_meta.get(String(u.template), {})
	var desc: String = str(td.get("desc", ""))
	var def_b: int = absi(state.cover_at(u.hex)) + (1 if state.has_wreck(u.hex) else 0)
	var ent_s: String = " + 散兵坑防御+1" if u.entrenched else ""
	var st_tags: Array[String] = []
	if u.pinned:
		st_tags.append("[color=#ff5544]钉死[/color]")
	if u.overwatch:
		st_tags.append("[color=#f2bf52]警戒[/color]")
	if u.entrenched:
		st_tags.append("[color=#80d870]掘壕(防+1)[/color]")
	if not u.mines_left.is_empty():
		st_tags.append("[color=#f2bf52]携雷×%d[/color]" % u.mines_left.size())
	if u.is_dragging():
		st_tags.append("[color=#f2bf52]拖拽中[/color]")
	elif not u.has_fired and state.is_concealing(u.hex):
		st_tags.append("[color=#70e070]隐蔽[/color]")
	var lines: Array[String] = []
	lines.append("[color=#70c8ff]%s[/color]  活跃 %d/%d 步 · %s/%s AP · 弹药 %d/%d" % [
		u.name, u.active_steps(), u.total_steps(), UnitCard.fmt_ap(u.ap), UnitCard.fmt_ap(u.effective_max_ap()), u.ammo, u.ammo_cap()
	])
	lines.append("所在：%s（防御 +%d%s）%s" % [state.terrain_name(u.hex), def_b, ent_s, ("  " + " ".join(st_tags)) if not st_tags.is_empty() else ""])
	if desc != "":
		lines.append("[color=#c8c4b8]%s[/color]" % desc)
	return "\n".join(lines)


func _build_enemy_hover_bubble(eu: UnitState) -> String:
	var state: BattleState = sim.get_state()
	var td: Dictionary = _units_meta.get(String(eu.template), {})
	var desc: String = str(td.get("desc", ""))
	var def_b: int = absi(state.cover_at(eu.hex)) + (1 if state.has_wreck(eu.hex) else 0)
	var ent_s: String = "+1壕" if eu.entrenched else ""
	var lines: Array[String] = []
	lines.append("[color=#ff6655]%s[/color]  活跃 %d/%d 步 · 防御 +%d%s%s" % [
		eu.name, eu.active_steps(), eu.total_steps(), def_b, ent_s,
		" [color=#70e070][已钉死·免反击][/color]" if eu.pinned else " [color=#ffaa55][1格交火会反击][/color]"
	])
	if selected_unit != &"":
		var best_order: StringName = _pick_default_attack_order(selected_unit, eu.id)
		if best_order != &"":
			var pv: AttackPreview = sim.preview_attack(selected_unit, best_order, eu.id)
			if pv.valid:
				var olabel: String = str(BattleHUD.ORDER_NAMES.get(best_order, String(best_order)))
				var cnt_str: String = "[color=#70e070]免反击[/color]" if pv.counter_exempt_reason != "" else ("[color=#ff6655]我损 %d灭/%d压[/color]" % [pv.expected_counter_kills, pv.expected_counter_suppressions])
				lines.append("[color=#f2bf52]%s[/color](%sAP)  敌损 [b]%d~%d灭/%d压[/b] | %s" % [
					olabel, UnitCard.fmt_ap(pv.ap_cost), pv.expected_kills_min, pv.expected_kills_max, pv.expected_suppressions, cnt_str
				])
	if desc != "":
		lines.append("[color=#c8c4b8]%s[/color]" % desc)
	return "\n".join(lines)


func _build_terrain_hover_bubble(h: Vector2i) -> String:
	var state: BattleState = sim.get_state()
	var code: String = str(state.terrain.get(h, "L"))
	var td: Dictionary = _terrain_meta.get(code, {})
	var tname: String = state.terrain_name(h)
	var def_b: int = absi(state.cover_at(h))
	var wreck_s: String = " + 残骸防御 +1（阻挡敌车）" if state.has_wreck(h) else ""
	var mv: float = float(td.get("move_cost", 1.0))
	var desc: String = str(td.get("desc", ""))
	var flags: Array[String] = []
	if state.is_concealing(h):
		flags.append("隐蔽")
	if bool(td.get("blocks_los", false)):
		flags.append("阻视线")
	if bool(td.get("entrenchable", false)):
		flags.append("可掘壕(+1防)")
	if state.is_extraction_hex(h):
		flags.append("[color=#70e070]撤离区[/color]")
	if state.mines.has(h):
		var md: Dictionary = state.mines[h] if state.mines[h] is Dictionary else {}
		flags.append("[color=#f2bf52]已埋：%s[/color]" % _mine_kind_label(str(md.get("kind", "stone_mine"))))
	var lines: Array[String] = []
	lines.append("[color=#f2bf52]%s[/color]  防御 +%d%s · 通行 %s AP" % [tname, def_b, wreck_s, UnitCard.fmt_ap(mv)])
	if not flags.is_empty():
		lines.append("[color=#9cc4a0]%s[/color]" % " · ".join(flags))
	if desc != "":
		lines.append("[color=#c8c4b8]%s[/color]" % desc)
	return "\n".join(lines)


func _build_move_hover_bubble(h: Vector2i) -> String:
	var state: BattleState = sim.get_state()
	var su: UnitState = state.get_unit(selected_unit)
	if su == null:
		return ""
	var cost: float = float(reachable.get(h, 0.0))
	var rem: float = maxf(0.0, su.ap - cost)
	var def_b: int = absi(state.cover_at(h)) + (1 if state.has_wreck(h) else 0)
	var code: String = str(state.terrain.get(h, "L"))
	var td: Dictionary = _terrain_meta.get(code, {})
	var lines: Array[String] = []
	lines.append("[color=#f2bf52]%s[/color]  防御 +%d%s" % [state.terrain_name(h), def_b, "  [隐蔽]" if state.is_concealing(h) else ""])
	lines.append("消耗 [b]%s AP[/b]  →  剩余 [b]%s AP[/b]" % [UnitCard.fmt_ap(cost), UnitCard.fmt_ap(rem)])
	var warns: Array[String] = []
	if state.is_in_enemy_zoc(&"player", h):
		warns.append("[color=#ff9933]进入敌 ZOC（须停步）[/color]")
	var threat: Dictionary = sim.get_enemy_threat_map()
	var th_n: int = int(threat.get(h, 0))
	if th_n >= 2:
		warns.append("[color=#ff4433]敌 %d 路交叉火力！[/color]" % th_n)
	elif th_n == 1:
		warns.append("[color=#ff7755]敌 1 队射界内[/color]")
	if not warns.is_empty():
		lines.append("  ".join(warns))
	# 到达后可射界内敌军数 & 夹击数（M2.8 常规射程 1 / 远程重火力射程 2）
	var atk_r: int = 2 if (su.has_tag(&"mg") or su.has_tag(&"mortar")) else 1
	var in_r: int = 0
	var flank_n: int = 0
	for eu: UnitState in state.active_units(&"enemy"):
		var d: int = HexUtil.distance(h, eu.hex)
		if d <= atk_r and sim.has_los(h, eu.hex):
			in_r += 1
		if d == 1:
			flank_n += 1
	if in_r > 0 or flank_n > 0:
		lines.append("[color=#80d870]落点射界内敌军 %d 队%s[/color]" % [in_r, ("（贴身夹击 %d）" % flank_n) if flank_n > 0 else ""])
	var desc: String = str(td.get("desc", ""))
	if desc != "":
		lines.append("[color=#a8a498]%s[/color]" % desc)
	return "\n".join(lines)


func _handle_left_click() -> void:
	var picked: Dictionary = _pick_under_mouse()
	if picked.is_empty():
		return
	var state: BattleState = sim.get_state()
	var clicked_uid: StringName = picked.get("unit_id", &"")
	var clicked_hex: Vector2i = picked.get("hex", Vector2i(-999, -999))
	# 0) 战前部署期点击：若处于埋雷模式则优先埋雷，否则选我方单位或部署/互换到绿色部署格
	if state.phase == &"deployment":
		if active_order == &"place_mine" and selected_unit != &"":
			var em_dep: Dictionary = _find_legal_order(&"place_mine")
			var mhexes_dep: Array = em_dep.get("valid_targets", [])
			if mhexes_dep.has(clicked_hex):
				_execute_cmd({"type": "place_mine", "unit": selected_unit, "hex": [clicked_hex.x, clicked_hex.y]})
				return
		if selected_unit != &"" and state.deploy_hexes.has(clicked_hex):
			var su_d: UnitState = state.get_unit(selected_unit)
			if su_d != null and su_d.hex != clicked_hex:
				Sfx.play(&"move")
				_execute_cmd({"type": "deploy_move", "unit": selected_unit, "to": clicked_hex})
				return
		if clicked_uid != &"":
			var cu: UnitState = state.get_unit(clicked_uid)
			if cu != null and cu.faction == &"player":
				Sfx.play(&"ui_select")
				select_unit(clicked_uid)
				return
			elif cu != null:
				hud.unit_card.show_unit(cu, state.terrain_name(cu.hex), state.cover_at(cu.hex))
		return
	# 1) 若处于特定攻击指令选目标状态
	if active_order in ATTACK_ORDERS and selected_unit != &"":
		var entry: Dictionary = _find_legal_order(active_order)
		var target_ids: Array = entry.get("target_ids", [])
		var target_hexes: Array = entry.get("valid_targets", [])
		var tid: StringName = &""
		if clicked_uid != &"" and target_ids.has(clicked_uid):
			tid = clicked_uid
		else:
			var idx: int = target_hexes.find(clicked_hex)
			if idx >= 0 and idx < target_ids.size():
				tid = target_ids[idx]
		if tid != &"":
			_open_attack_preview(selected_unit, active_order, tid)
			return
	# 2) 若处于破坏公路或埋设土雷选格状态
	if active_order == &"sabotage_road" and selected_unit != &"":
		var es: Dictionary = _find_legal_order(&"sabotage_road")
		var vhexes: Array = es.get("valid_targets", [])
		if vhexes.has(clicked_hex):
			_execute_cmd({"type": "sabotage_road", "unit": selected_unit, "hex": clicked_hex})
			return
	if active_order == &"place_mine" and selected_unit != &"":
		var em: Dictionary = _find_legal_order(&"place_mine")
		var mhexes: Array = em.get("valid_targets", [])
		if mhexes.has(clicked_hex):
			_execute_cmd({"type": "place_mine", "unit": selected_unit, "hex": [clicked_hex.x, clicked_hex.y]})
			return
	# 3) 若处于挂钩拖拽选资产状态
	if active_order == &"drag_attach" and selected_unit != &"":
		var entry2: Dictionary = _find_legal_order(&"drag_attach")
		var valid_hexes: Array = entry2.get("valid_targets", [])
		var asset_ids: Array = entry2.get("asset_ids", [])
		var idx2: int = valid_hexes.find(clicked_hex)
		if idx2 >= 0 and idx2 < asset_ids.size():
			_execute_cmd({"type": "drag_attach", "unit": selected_unit, "asset": asset_ids[idx2]})
			return
	# 4) 选中我方单位时，直接左键点射程内敌人 → 自动挑默认最优攻击指令开 UoC2 预览
	if clicked_uid != &"":
		var u: UnitState = state.get_unit(clicked_uid)
		if u != null and u.faction == &"player":
			Sfx.play(&"ui_select")
			select_unit(clicked_uid)
			return
		elif u != null and u.faction == &"enemy":
			if selected_unit != &"":
				var def_order: StringName = _pick_default_attack_order(selected_unit, clicked_uid)
				if def_order != &"":
					active_order = def_order
					_refresh_highlights()
					_refresh_hud()
					_open_attack_preview(selected_unit, def_order, clicked_uid)
					return
			inspected_enemy = clicked_uid
			_refresh_enemy_overlay()
			hud.unit_card.show_unit(u, state.terrain_name(u.hex), state.cover_at(u.hex))
			return
	# 5) 移动模式且点中可达格（弹出落点确认涟漪）
	if active_order == &"move" and selected_unit != &"" and reachable.has(clicked_hex):
		fx.move_ripple(board.hex_top(clicked_hex))
		_execute_cmd({"type": "move", "unit": selected_unit, "to": clicked_hex})
		return


func _pick_default_attack_order(uid: StringName, tid: StringName) -> StringName:
	for oid: StringName in ATTACK_ORDERS:
		var e: Dictionary = _find_legal_order(oid)
		if not e.is_empty():
			var tids: Array = e.get("target_ids", [])
			if tids.has(tid):
				return oid
	return &""


func _available_orders_for_target(tid: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for oid: StringName in ATTACK_ORDERS:
		var e: Dictionary = _find_legal_order(oid)
		if not e.is_empty() and (e.get("target_ids", []) as Array).has(tid):
			out.append({"order": oid, "label": str(BattleHUD.ORDER_NAMES.get(oid, String(oid)))})
	return out


# ------------------------------------------------------------ 选中 / 指令 / 高亮

func select_unit(uid: StringName) -> void:
	selected_unit = uid
	active_order = &""
	pending_target = &""
	pending_order = &""
	hud.preview_panel.hide_preview()
	hud.hide_hover_bubble()
	board.clear_highlights("path")
	var state: BattleState = sim.get_state()
	for id: StringName in unit_pieces.keys():
		(unit_pieces[id] as Piece).set_selected(id == uid)
	if uid == &"" or state.get_unit(uid) == null or not state.get_unit(uid).is_active():
		legal_orders = []
		reachable = {}
		hud.unit_card.visible = false
		_refresh_highlights()
		_refresh_hud()
		return
	var u: UnitState = state.get_unit(uid)
	legal_orders = sim.get_legal_orders(uid)
	reachable = sim.get_reachable(uid)
	if not _find_legal_order(&"move").is_empty():
		active_order = &"move"
	var aname: String = ""
	if u.is_dragging():
		aname = str(state.get_asset(u.dragging).get("name", ""))
	hud.unit_card.show_unit(u, state.terrain_name(u.hex), state.cover_at(u.hex), aname)
	_refresh_highlights()
	_refresh_hud()
	if active_order == &"move":
		hud.set_tip("蓝格移动，淡青框为射程；直接左键点射程内敌人可开火预览 | Tab 切单位 | V 火力网")


func _find_legal_order(oid: StringName) -> Dictionary:
	for e: Dictionary in legal_orders:
		if StringName(e.get("order", &"")) == oid:
			return e
	return {}


func _on_unit_tab_selected(uid: StringName) -> void:
	if busy:
		return
	Sfx.play(&"ui_select")
	select_unit(uid)
	if unit_pieces.has(uid):
		cam_rig.look_at_point((unit_pieces[uid] as Piece).position)


func _on_order_selected(oid: StringName) -> void:
	if busy or selected_unit == &"":
		return
	Sfx.play(&"ui_click")
	pending_target = &""
	pending_order = &""
	hud.preview_panel.hide_preview()
	board.clear_highlights("path")
	match oid:
		&"hold":
			_execute_cmd({"type": "hold", "unit": selected_unit})
			return
		&"overwatch":
			_execute_cmd({"type": "overwatch", "unit": selected_unit})
			return
		&"entrench":
			_execute_cmd({"type": "entrench", "unit": selected_unit})
			return
		&"extract":
			_execute_cmd({"type": "extract", "unit": selected_unit})
			return
		&"drag_release":
			_execute_cmd({"type": "drag_release", "unit": selected_unit})
			return
		&"forced_march":
			_execute_cmd({"type": "forced_march", "unit": selected_unit})
			return
		&"sabotage_road":
			var es: Dictionary = _find_legal_order(&"sabotage_road")
			var vh: Array = es.get("valid_targets", [])
			if vh.size() == 1:
				_execute_cmd({"type": "sabotage_road", "unit": selected_unit, "hex": vh[0]})
				return
			active_order = oid
			hud.set_tip("点击黄框高亮的公路格执行破坏公路（车辆不可通行）")
		&"place_mine":
			if active_order == &"place_mine":
				active_order = &"move" if not _find_legal_order(&"move").is_empty() else &""
				hud.set_tip("已取消埋雷选格")
			else:
				active_order = oid
				hud.set_tip("点击黄色高亮格埋设土雷（部署阶段 0 AP / 战斗阶段 2 AP）")
		&"drag_attach":
			var entry: Dictionary = _find_legal_order(&"drag_attach")
			var aids: Array = entry.get("asset_ids", [])
			if aids.size() == 1:
				_execute_cmd({"type": "drag_attach", "unit": selected_unit, "asset": aids[0]})
				return
			active_order = oid
			hud.set_tip("请选择黄色高亮格上的重型资产进行挂钩拖拽")
		_:
			active_order = oid
			if oid == &"move":
				hud.set_tip("悬停蓝格查看折线路径与 AP 消耗；左键移动（进入敌 ZOC 须停步）")
			else:
				hud.set_tip("红框有视线、灰虚线被阻挡；点击亮红敌军目标展开战果预览")
	_refresh_highlights()
	_refresh_hud()


func _open_attack_preview(uid: StringName, order_id: StringName, tid: StringName) -> void:
	Sfx.play(&"ui_bolt_rack")
	var preview: AttackPreview = sim.preview_attack(uid, order_id, tid)
	pending_order = order_id
	pending_target = tid
	var state: BattleState = sim.get_state()
	var att: UnitState = state.get_unit(uid)
	var tgt: UnitState = state.get_unit(tid)
	var olabel: String = str(BattleHUD.ORDER_NAMES.get(order_id, String(order_id)))
	var avail: Array[Dictionary] = _available_orders_for_target(tid)
	hud.preview_panel.show_preview_vs(olabel, att, tgt, preview, avail, order_id)


func _on_preview_order_switched(oid: StringName) -> void:
	if busy or selected_unit == &"" or pending_target == &"":
		return
	Sfx.play(&"ui_click")
	active_order = oid
	_refresh_highlights()
	_refresh_hud()
	_open_attack_preview(selected_unit, oid, pending_target)


func _on_attack_confirmed() -> void:
	if busy or selected_unit == &"" or pending_order == &"" or pending_target == &"":
		return
	Sfx.play(&"ui_bolt_rack")
	if unit_pieces.has(pending_target):
		fx.move_ripple((unit_pieces[pending_target] as Piece).position)
	var cmd: Dictionary = {"type": "attack", "unit": selected_unit, "order": pending_order, "target": pending_target}
	hud.preview_panel.hide_preview()
	hud.hide_hover_bubble()
	pending_target = &""
	pending_order = &""
	_execute_cmd(cmd)


func _on_attack_cancelled() -> void:
	hud.preview_panel.hide_preview()
	pending_target = &""
	pending_order = &""


func _on_undo_pressed() -> void:
	if busy or not sim.can_undo_move():
		return
	Sfx.play(&"ui_click")
	var events: Array[Dictionary] = sim.undo_last_move()
	_play_events(events)


func _on_threat_toggled(on: bool) -> void:
	show_threat_map = on
	Sfx.play(&"ui_click")
	_refresh_highlights()


func _on_start_battle_pressed() -> void:
	if busy or sim == null or sim.get_state().phase != &"deployment":
		return
	Sfx.play(&"ui_stamp_confirm")
	_execute_cmd({"type": "start_battle"})


func _on_deploy_rotate_pressed() -> void:
	if busy or sim == null or sim.get_state().phase != &"deployment" or selected_unit == &"":
		return
	var u: UnitState = sim.get_state().get_unit(selected_unit)
	if u == null:
		return
	Sfx.play(&"ui_mech_click")
	_execute_cmd({"type": "deploy_face", "unit": selected_unit, "facing": (u.facing + 1) % 6})


func _on_end_turn_pressed() -> void:
	if busy:
		return
	Sfx.play(&"ui_stamp_confirm")
	hud.preview_panel.hide_preview()
	hud.hide_hover_bubble()
	select_unit(&"")
	var events: Array[Dictionary] = sim.end_player_phase()
	_play_events(events)


func _on_withdraw_all() -> void:
	if busy:
		return
	hud.preview_panel.hide_preview()
	hud.hide_hover_bubble()
	pending_target = &""
	pending_order = &""
	_execute_cmd({"type": "withdraw_all"})


func _on_skip_pressed() -> void:
	_skip_requested = true
	for p: Variant in unit_pieces.values():
		if p is Piece and is_instance_valid(p):
			(p as Piece).cancel_lunge()


func _refresh_highlights() -> void:
	board.clear_highlights()
	if sim == null:
		return
	var state: BattleState = sim.get_state()
	# 0) 战前部署阶段：绿色伏击部署区 + 车队预计路线虚线 + 炮楼正面射界
	if state.phase == &"deployment":
		if not state.deploy_hexes.is_empty():
			board.show_hexes("deploy", state.deploy_hexes, "fill", 0.04)
		if state.convoy_route.size() >= 2:
			board.show_path(state.convoy_route, "convoy_route")
		if state.units.has(&"blockhouse") and (state.units[&"blockhouse"] as UnitState).is_active():
			var bh_r: Dictionary = sim.get_attack_range_info(&"blockhouse", &"mg_suppress")
			var bh_los: Array = bh_r.get("in_range_los", [])
			if not bh_los.is_empty():
				board.show_hexes("enemy_range", bh_los, "fill", 0.03)
		if active_order == &"place_mine" and selected_unit != &"":
			var em_d: Dictionary = _find_legal_order(&"place_mine")
			board.show_hexes("sabotage", em_d.get("valid_targets", []), "fill", 0.045)
		return
	# 1) 敌方火力网热力层（V 开关）
	if show_threat_map:
		var tmap: Dictionary = sim.get_enemy_threat_map()
		var t1: Array[Vector2i] = []
		var t2: Array[Vector2i] = []
		for h: Variant in tmap.keys():
			var cnt: int = int(tmap[h])
			if cnt >= 2:
				t2.append(h)
			elif cnt == 1:
				t1.append(h)
		if not t1.is_empty():
			board.show_hexes("threat_1", t1, "fill", 0.024)
		if not t2.is_empty():
			board.show_hexes("threat_2", t2, "fill", 0.026)
	# 2) 增援预警入口
	if bool(state.reinforcement.get("warned", false)) and not bool(state.reinforcement.get("arrived", false)):
		var entry: Array = state.reinforcement.get("entry", [])
		if not entry.is_empty():
			board.show_hexes("warn", entry, "fill", 0.04)
	# 3) 单个敌方射界/警戒区（悬停/点击敌方时）
	_refresh_enemy_overlay()
	if selected_unit == &"":
		return
	# 4) 敌方 ZOC（橙色虚线）
	var zoc: Dictionary = state.zoc_hexes_against(&"player")
	if not zoc.is_empty():
		board.show_hexes("zoc", zoc.keys(), "dash", 0.036)
	if active_order == &"move":
		board.show_hexes("reach", reachable.keys(), "fill", 0.032)
		# 默认武器最大射程淡青外框
		var su: UnitState = state.get_unit(selected_unit)
		if su != null:
			var def_o: StringName = &"mg_suppress" if su.has_tag(&"mg") else &"volley"
			var rinfo: Dictionary = sim.get_attack_range_info(selected_unit, def_o)
			var los_hexes: Array = rinfo.get("in_range_los", [])
			if not los_hexes.is_empty():
				board.show_hexes("range_los", los_hexes, "ring", 0.034)
	elif active_order == &"drag_attach":
		var e: Dictionary = _find_legal_order(&"drag_attach")
		board.show_hexes("drag", e.get("valid_targets", []), "fill", 0.04)
	elif active_order == &"sabotage_road":
		var es: Dictionary = _find_legal_order(&"sabotage_road")
		board.show_hexes("sabotage", es.get("valid_targets", []), "fill", 0.04)
	elif active_order == &"place_mine":
		var em: Dictionary = _find_legal_order(&"place_mine")
		board.show_hexes("sabotage", em.get("valid_targets", []), "fill", 0.04)
	elif active_order in ATTACK_ORDERS:
		var rinfo2: Dictionary = sim.get_attack_range_info(selected_unit, active_order)
		var los_h: Array = rinfo2.get("in_range_los", [])
		var blk_h: Array = rinfo2.get("in_range_blocked", [])
		if not los_h.is_empty():
			board.show_hexes("range_atk", los_h, "ring", 0.035)
		if not blk_h.is_empty():
			board.show_hexes("range_blocked", blk_h, "dash", 0.034)
		var e2: Dictionary = _find_legal_order(active_order)
		board.show_hexes("attack", e2.get("valid_targets", []), "fill", 0.044)


func _refresh_enemy_overlay() -> void:
	board.clear_highlights("enemy_range")
	board.clear_highlights("overwatch_zone")
	if inspected_enemy == &"" or sim == null:
		return
	var eu: UnitState = sim.get_state().get_unit(inspected_enemy)
	if eu == null or not eu.is_active():
		return
	var o: StringName = &"mg_suppress" if eu.has_tag(&"mg") else (&"grenadier" if eu.has_tag(&"grenadier") else &"volley")
	if not eu.orders.has(o) and not eu.orders.is_empty():
		o = eu.orders[0]
	var rinfo: Dictionary = sim.get_attack_range_info(inspected_enemy, o)
	var los_h: Array = rinfo.get("in_range_los", [])
	if not los_h.is_empty():
		board.show_hexes("enemy_range", los_h, "fill", 0.028)
		if eu.overwatch:
			board.show_hexes("overwatch_zone", los_h, "ring", 0.042)


func _on_card_selected(card_id: String) -> void:
	if busy or sim == null:
		return
	var state: BattleState = sim.get_state()
	if state.phase != &"player":
		return
	var cdef: Dictionary = BaseManager.tactical_cards_data().get(card_id, {})
	var tgt_kind: String = str(cdef.get("target", "global"))
	if tgt_kind == "global":
		_execute_cmd({"type": "use_card", "card": card_id})
	elif tgt_kind == "friendly_unit":
		if selected_unit == &"":
			hud.set_tip("请先选中一个我方连队，再使用《%s》" % str(cdef.get("name", card_id)))
			return
		_execute_cmd({"type": "use_card", "card": card_id, "unit": selected_unit})
	elif tgt_kind == "road_hex":
		# 寻找第一格无敌军占领的完好公路格（或优先靠近选中连队）
		var best_h: Vector2i = Vector2i(-999, -999)
		var best_d: int = 999
		var su: UnitState = state.get_unit(selected_unit)
		for hx: Vector2i in state.all_hexes():
			if state.terrain_at(hx) == "R" and state.unit_at(hx) == null:
				var d: int = HexUtil.distance(su.hex, hx) if su != null else 0
				if d < best_d:
					best_d = d
					best_h = hx
		if best_h != Vector2i(-999, -999):
			_execute_cmd({"type": "use_card", "card": card_id, "hex": [best_h.x, best_h.y]})
		else:
			hud.set_tip("当前无可供民兵破交的空闲公路格")


func _on_hq_order_selected(order_id: String) -> void:
	if busy or sim == null:
		return
	var state: BattleState = sim.get_state()
	if state.phase != &"player":
		return
	if order_id == "set_piece":
		if selected_unit == &"":
			hud.set_tip("请先选中一个我方连队，再下达团部定点强攻")
			return
		_execute_cmd({"type": "use_hq_order", "order": "set_piece", "unit": selected_unit})
	else:
		# 优先锁定当前检视敌军或离选中连队最近的活跃敌军
		var tgt: StringName = inspected_enemy
		if tgt == &"" or state.get_unit(tgt) == null or not state.get_unit(tgt).is_active():
			var su: UnitState = state.get_unit(selected_unit)
			var best_d: int = 999
			for e: UnitState in state.active_units(&"enemy"):
				var d: int = HexUtil.distance(su.hex, e.hex) if su != null else 0
				if d < best_d:
					best_d = d
					tgt = e.id
		if tgt != &"":
			_execute_cmd({"type": "use_hq_order", "order": order_id, "target": tgt})


func _refresh_hud() -> void:
	if sim == null:
		return
	var state: BattleState = sim.get_state()
	hud.refresh_state(state, selected_unit, busy, sim.can_undo_move())
	hud.update_tactical_cards(state.tactical_cards, state.phase == &"player" and not busy, state.hq_cp, state.hq_cp_max)
	hud.update_minimap(state)
	var u_orders: Array[StringName] = []
	if selected_unit != &"":
		var su: UnitState = state.get_unit(selected_unit)
		if su != null and su.is_active():
			u_orders = su.orders
	var empty_orders: Array[Dictionary] = []
	hud.refresh_orders(legal_orders if selected_unit != &"" else empty_orders, active_order, busy, u_orders, sim.can_undo_move())
	if selected_unit != &"":
		var u: UnitState = state.get_unit(selected_unit)
		if u != null and u.is_active():
			var aname: String = str(state.get_asset(u.dragging).get("name", "")) if u.is_dragging() else ""
			hud.unit_card.show_unit(u, state.terrain_name(u.hex), state.cover_at(u.hex), aname)
		else:
			hud.unit_card.visible = false
	else:
		hud.unit_card.visible = false


# ------------------------------------------------------------ 执行与事件播放（无 3D 骰子，强打击感）

func _execute_cmd(cmd: Dictionary) -> void:
	if busy:
		return
	var events: Array[Dictionary] = sim.execute(cmd)
	_play_events(events)


func _play_events(events: Array[Dictionary]) -> void:
	busy = true
	_skip_requested = false
	hud.hide_hover_bubble()
	board.clear_highlights("path")
	_refresh_hud()
	for ev: Dictionary in events:
		await _play_one_event(ev)
	busy = false
	_skip_requested = false
	_sync_all_pieces()
	var state: BattleState = sim.get_state()
	if sim.is_over():
		_show_settlement()
		return
	if selected_unit != &"":
		var u: UnitState = state.get_unit(selected_unit)
		if u != null and u.is_active():
			select_unit(selected_unit)
		else:
			select_unit(&"")
	else:
		_refresh_highlights()
		_refresh_hud()


func _wait(sec: float) -> void:
	if _skip_requested or not is_inside_tree():
		return
	await get_tree().create_timer(sec / maxf(ViewSettings.anim_speed, 0.1)).timeout


func _hitstop(ms: int) -> void:
	if _skip_requested or not is_inside_tree():
		return
	await get_tree().create_timer(float(ms) / 1000.0).timeout


func _unit_name(uid: StringName) -> String:
	var u: UnitState = sim.get_state().get_unit(uid)
	return u.name if u != null else String(uid)


func _mine_kind_label(kind: String) -> String:
	match kind:
		"stone_mine":
			return "土造石雷"
		"tripwire_mine":
			return "绊发破甲雷"
		_:
			return "土造地雷"


func _play_one_event(ev: Dictionary) -> void:
	var t: String = str(ev.get("type", ""))
	var state: BattleState = sim.get_state()
	match t:
		"command_rejected":
			var r: String = str(ev.get("reason", "指令无效"))
			hud.push_log("[color=#ff8866]指令被拒：%s[/color]" % r)
			hud.set_tip("无法执行：" + r)
		"round_started":
			var rd: int = int(ev.get("round", state.current_round))
			Sfx.play(&"turn_start")
			hud.push_log("[color=#f2bf52]══ 第 %d 回合开始 ══[/color]" % rd)
			if not _skip_requested:
				hud.show_banner("第 %d 回合 · 我方行动" % rd, ViewSettings.COL_GOLD, 1.35)
				await _wait(0.55)
		"phase_changed":
			var ph: String = str(ev.get("phase", ""))
			if ph == "enemy":
				hud.push_log("[color=#e07060]— 敌军行动阶段 —[/color]")
				if not _skip_requested:
					hud.show_banner("敌军行动阶段", ViewSettings.COL_RED, 1.1)
					await _wait(0.20 if ViewSettings.skip_enemy_dice else 0.58)
		"unit_moved":
			var uid: StringName = StringName(ev.get("unit", &""))
			var path: Array = ev.get("path", [])
			await _anim_move(uid, path)
		"move_undone":
			var uid_u: StringName = StringName(ev.get("unit", &""))
			var to_h: Vector2i = HexUtil.from_array(ev.get("to", Vector2i.ZERO))
			if unit_pieces.has(uid_u):
				var pu: Piece = unit_pieces[uid_u]
				pu.hex = to_h
				pu.position = board.hex_top(to_h)
			hud.push_log("[color=#aaccff]撤销移动：%s 退回原位[/color]" % _unit_name(uid_u))
		"overwatch_set":
			Sfx.play(&"overwatch_set")
			var uid_ow: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid_ow):
				var pow_p: Piece = unit_pieces[uid_ow]
				pow_p.set_overwatch(true)
				if not _skip_requested:
					pow_p.anim_overwatch_sweep(ViewSettings.anim_speed)
					fx.overwatch_sweep_wave(pow_p.position)
				fx.popup(pow_p.position + Vector3(0, 0.95, 0), "警戒伏击！", Color(1.0, 0.72, 0.2), 52, 1.1)
			hud.push_log("[color=#ffbb44]%s 进入警戒伏击态[/color]" % _unit_name(uid_ow))
		"overwatch_broken":
			var uid_ob: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid_ob):
				(unit_pieces[uid_ob] as Piece).set_overwatch(false)
			hud.push_log("[color=#80d8ff]%s 的警戒伏击被打断！[/color]" % _unit_name(uid_ob))
		"overwatch_fired":
			var sh: StringName = StringName(ev.get("shooter", &""))
			if unit_pieces.has(sh):
				var psh: Piece = unit_pieces[sh]
				psh.set_overwatch(false)
				if not _skip_requested:
					cam_rig.look_at_point(psh.position)
					hud.show_banner("警戒拦截！", Color(1.0, 0.55, 0.15), 0.9)
				fx.popup(psh.position + Vector3(0, 1.0, 0), "警戒拦截！", Color(1.0, 0.45, 0.15), 58, 1.2)
			hud.push_log("[color=#ff8833]【警戒拦截】%s 开火拦截！[/color]" % _unit_name(sh))
			if not _skip_requested:
				await _wait(0.40)
		"unit_entrenched":
			var uid_en: StringName = StringName(ev.get("unit", &""))
			var act: bool = bool(ev.get("active", true))
			if act:
				Sfx.play(&"dig")
			if unit_pieces.has(uid_en):
				var pen: Piece = unit_pieces[uid_en]
				pen.set_entrenched(act, not _skip_requested)
				if act:
					fx.dust_ring(pen.position)
					fx.popup(pen.position + Vector3(0, 0.85, 0), "散兵坑防御 +1", Color(0.85, 0.8, 0.55), 44, 1.1)
			if act:
				hud.push_log("[color=#c8b880]%s 构筑散兵坑（防御 +1，移动后失效）[/color]" % _unit_name(uid_en))
		"attack_resolved":
			await _anim_attack(ev)
		"battle_started":
			Sfx.play(&"deploy_start")
			hud.push_log("[color=#f2bf52]══ 伏击打响！战斗开始 ══[/color]")
		"pow_captured":
			Sfx.play(&"pow_capture")
			var up_id: StringName = StringName(ev.get("unit", &""))
			var ph: Vector2i = HexUtil.from_array(ev.get("hex", Vector2i.ZERO))
			var intel: Dictionary = ev.get("intel", {})
			var summary: String = str(intel.get("summary", "敌军情报已获取（警戒 -1，弹药 +1）"))
			if board.has_hex(ph):
				fx.popup(board.hex_top(ph) + Vector3(0, 1.0, 0), "生擒俘虏！情报+1", ViewSettings.COL_GOLD, 56, 1.5)
			hud.push_log("[color=#f2bf52]【生擒俘虏】%s 俘敌审讯：%s[/color]" % [_unit_name(up_id), summary])
		"straggler_rallied":
			var ur_id: StringName = StringName(ev.get("unit", &""))
			var rh: Vector2i = HexUtil.from_array(ev.get("hex", Vector2i.ZERO))
			if board.has_hex(rh):
				fx.popup(board.hex_top(rh) + Vector3(0, 1.0, 0), "收拢失散兵！", ViewSettings.COL_GREEN, 52, 1.3)
			if ur_id == &"":
				hud.push_log("[color=#70e070]【收拢归建】失散人员自行归建我方部队[/color]")
			else:
				hud.push_log("[color=#70e070]【收拢归建】%s 收拢我方失散人员[/color]" % _unit_name(ur_id))
		"unit_damaged":
			var uid2: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid2):
				var p: Piece = unit_pieces[uid2]
				p.anim_hit_shake()
				var u: UnitState = state.get_unit(uid2)
				if u != null and not u.steps.is_empty():
					p.sync_steps(u.steps, u.pinned)
					p.ground_squad_to_board(board)
		"unit_suppressed":
			var uid3: StringName = StringName(ev.get("unit", &""))
			var pinned: bool = bool(ev.get("pinned", false))
			if unit_pieces.has(uid3):
				var u3: UnitState = state.get_unit(uid3)
				if u3 != null and not u3.steps.is_empty():
					(unit_pieces[uid3] as Piece).sync_steps(u3.steps, u3.pinned)
					(unit_pieces[uid3] as Piece).ground_squad_to_board(board)
				if pinned:
					fx.popup((unit_pieces[uid3] as Piece).position + Vector3(0, 1.0, 0), "钉死！", Color(1.0, 0.35, 0.25), 54, 1.2)
					hud.push_log("[color=#ff7755]%s 被压制钉死！[/color]" % _unit_name(uid3))
		"unit_retreated":
			var uid_r: StringName = StringName(ev.get("unit", &""))
			var to_r: Vector2i = HexUtil.from_array(ev.get("to", Vector2i.ZERO))
			await _anim_retreat(uid_r, to_r)
		"unit_shattered":
			var uid_s: StringName = StringName(ev.get("unit", &""))
			var ex_d: int = int(ev.get("extra_damage", 0))
			if unit_pieces.has(uid_s):
				var ps: Piece = unit_pieces[uid_s]
				cam_rig.add_shake(0.55)
				fx.shatter_fx(ps.position)
				ps.anim_hit_shake()
			hud.push_log("[color=#ff3322]【围歼！】%s 无路可退，额外损失 %d 兵力并钉死！[/color]" % [_unit_name(uid_s), ex_d])
			await _wait(0.58)
		"unit_destroyed":
			var uid4: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid4):
				var p4: Piece = unit_pieces[uid4]
				if not _skip_requested:
					var big: bool = p4.kind in ["truck", "blockhouse"]
					cam_rig.add_shake(0.75 if big else 0.4)
					fx.explosion(p4.position, big)
				p4.mark_destroyed()
			hud.push_log("[color=#ff6644]【歼灭】%s 覆灭！[/color]" % _unit_name(uid4))
			await _wait(0.54)
		"wreck_spawned":
			board.sync_wrecks(state.wrecks)
			hud.push_log("[color=#c0a070]车辆残骸阻断公路，步兵在此获防御 +1[/color]")
		"mine_placed":
			var mp_u: StringName = StringName(ev.get("unit", &""))
			var mp_h: Vector2i = HexUtil.from_array(ev.get("hex", Vector2i.ZERO))
			var mp_kind: String = str(ev.get("kind", "stone_mine"))
			var mp_name: String = _mine_kind_label(mp_kind)
			board.sync_mines(state.mines)
			Sfx.play(&"dig")
			if board.has_hex(mp_h):
				var mp_pos: Vector3 = board.hex_top(mp_h)
				if not _skip_requested:
					fx.dust_ring(mp_pos)
				fx.popup(mp_pos + Vector3(0, 0.80, 0), "埋设%s" % mp_name, Color(0.95, 0.78, 0.30), 46, 1.1)
			hud.push_log("[color=#e0b860]【埋设地雷】%s 在阵地埋设了%s[/color]" % [_unit_name(mp_u), mp_name])
		"hq_order_used":
			var hq_name: String = str(ev.get("name", ev.get("order", "")))
			var hq_sum: String = str(ev.get("summary", ""))
			Sfx.play(&"ui_stamp_confirm")
			hud.show_banner("团部指令 · %s" % hq_name, UiTheme.BRONZE_GOLD, 1.4)
			hud.push_log("[color=#f2bf52]【团部指令】%s[/color]" % (hq_sum if hq_sum != "" else hq_name))
			_sync_all_pieces()
		"forced_march":
			var fm_u: StringName = StringName(ev.get("unit", &""))
			Sfx.play(&"ui_click")
			hud.push_log("[color=#7ac482]【急行军】%s 放弃本回合攻击权，额外获得 +2 AP 机动！[/color]" % _unit_name(fm_u))
			_sync_all_pieces()
		"card_used":
			var cu_name: String = str(ev.get("name", ev.get("card", "")))
			var cu_sum: String = str(ev.get("summary", ""))
			Sfx.play(&"ui_stamp_confirm")
			hud.show_banner("团部战术卡 · %s" % cu_name, UiTheme.BRONZE_GOLD, 1.5)
			hud.push_log("[color=#f2bf52]【团部战术卡】%s[/color]" % (cu_sum if cu_sum != "" else cu_name))
			_sync_all_pieces()
		"mine_triggered":
			var mt_h: Vector2i = HexUtil.from_array(ev.get("hex", Vector2i.ZERO))
			var mt_tgt: StringName = StringName(ev.get("target", &""))
			var mt_kind: String = str(ev.get("kind", "stone_mine"))
			var mt_name: String = _mine_kind_label(mt_kind)
			var mt_k: int = int(ev.get("kills", 0))
			var mt_s: int = int(ev.get("suppressions", 0))
			board.sync_mines(state.mines)
			if board.has_hex(mt_h):
				var mt_pos: Vector3 = board.hex_top(mt_h)
				if not _skip_requested:
					cam_rig.look_at_point(mt_pos)
					cam_rig.add_shake(0.65)
					fx.explosion(mt_pos, true)
				else:
					Sfx.play(&"explosion")
				var pop_txt: String = "踩雷！灭%d 压%d" % [mt_k, mt_s] if (mt_k > 0 or mt_s > 0) else "踩雷引爆！"
				fx.popup(mt_pos + Vector3(0, 1.05, 0), pop_txt, Color(1.0, 0.38, 0.20), 58, 1.35)
			else:
				Sfx.play(&"explosion")
			if unit_pieces.has(mt_tgt):
				(unit_pieces[mt_tgt] as Piece).anim_hit_shake()
			hud.push_log("[color=#ff6644]【地雷引爆】%s 触发%s：消灭 %d 步，压制 %d 步！[/color]" % [_unit_name(mt_tgt), mt_name, mt_k, mt_s])
			await _wait(0.50)
		"terrain_changed":
			var h: Vector2i = HexUtil.from_array(ev.get("hex", Vector2i.ZERO))
			var code: String = str(ev.get("code", "V"))
			board.set_terrain(h, code)
			var tp_w: Vector3 = board.hex_top(h)
			if code == "R_BROKEN":
				Sfx.play(&"dig")
				if not _skip_requested:
					cam_rig.add_shake(0.18)
					fx.dust_ring(tp_w)
				hud.push_log("[color=#e0b860]公路已破坏（敌方车辆无法通行，步兵获防御 +1）[/color]")
			elif code == "S_BURNT":
				if not _skip_requested:
					fx.terrain_burn_fx(tp_w)
				hud.push_log("[color=#cc7744]高粱地起火烧毁为焦土！[/color]")
			elif code == "V_RUIN":
				if not _skip_requested:
					cam_rig.add_shake(0.32)
					fx.terrain_collapse_fx(tp_w)
				hud.push_log("[color=#bb9977]建筑坍塌化为废墟！[/color]")
		"reinforcement_delayed":
			var arr_d: int = int(ev.get("arrive_round", 0))
			hud.push_log("[color=#70e070]【战术反制】敌军增援被推迟至第 %d 回合！[/color]" % arr_d)
			if not _skip_requested:
				hud.show_banner("敌军增援推迟至第 %d 回合！" % arr_d, ViewSettings.COL_GREEN, 1.4)
		"asset_spawned":
			var aid: StringName = StringName(ev.get("asset", &""))
			var a: Dictionary = state.get_asset(aid)
			if not a.is_empty():
				var ap: Piece = _spawn_asset_piece(aid, a)
				fx.popup(ap.position + Vector3(0, 0.7, 0), "缴获：%s" % str(a.get("name", "")), ViewSettings.COL_GOLD, 52, 1.3)
				hud.push_log("[color=#f2bf52]战利资产出现：%s[/color]" % str(a.get("name", aid)))
		"loot_picked":
			Sfx.play(&"loot")
			var uid6: StringName = StringName(ev.get("unit", &""))
			var aid6: StringName = StringName(ev.get("asset", &""))
			if aid6 != &"" and asset_pieces.has(aid6):
				(asset_pieces[aid6] as Piece).visible = false
				_remove_drag_line(aid6)
			hud.push_log("[color=#aadd88]%s 拾取战利品[/color]" % _unit_name(uid6))
		"drag_started":
			Sfx.play(&"drag_attach")
			var uid7: StringName = StringName(ev.get("unit", &""))
			var aid7: StringName = StringName(ev.get("asset", &""))
			var a7: Dictionary = state.get_asset(aid7)
			if not a7.is_empty():
				_update_drag_line(aid7, a7)
			hud.push_log("[color=#f2bf52]%s 挂钩拖拽 %s（AP 上限降为 4）[/color]" % [_unit_name(uid7), str(a7.get("name", aid7))])
		"drag_stopped":
			Sfx.play(&"drag_release")
			var aid8: StringName = StringName(ev.get("asset", &""))
			_remove_drag_line(aid8)
		"unit_extracted":
			Sfx.play(&"extract")
			var uid9: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid9):
				(unit_pieces[uid9] as Piece).visible = false
			hud.push_log("[color=#80d070]【撤离】%s 安全撤出战场！[/color]" % _unit_name(uid9))
			await _wait(0.42)
		"unit_exited":
			var uid10: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid10):
				(unit_pieces[uid10] as Piece).visible = false
			hud.push_log("[color=#ff4433]【警报】敌车队 %s 从东端逃脱！[/color]" % _unit_name(uid10))
		"alert_changed":
			hud.set_alert(int(ev.get("alert", state.alert)))
		"convoy_alerted":
			Sfx.play(&"alert")
			hud.push_log("[color=#ffaa44]【警戒】日军车队已惊动，停车就地应战！[/color]")
		"reinforcement_warning":
			Sfx.play(&"reinforcement_warning")
			var arr_r: int = int(ev.get("arrive_round", 0))
			hud.push_log("[color=#ff5533]【增援预警】日军摩托化分队将于第 %d 回合从东端抵达！[/color]" % arr_r)
			if not _skip_requested:
				hud.show_banner("日军增援预警 · 第 %d 回合抵达" % arr_r, ViewSettings.COL_RED, 1.4)
			_refresh_highlights()
		"reinforcement_arrived":
			Sfx.play(&"alert")
			hud.push_log("[color=#ff3322]【敌军增援】日军摩托化分队已冲入战场！[/color]")
			if not _skip_requested:
				hud.show_banner("日军增援已抵达！", ViewSettings.COL_RED, 1.4)
			_sync_all_pieces()
			await _wait(0.65)
		"objective_updated":
			var oid: StringName = StringName(ev.get("id", &""))
			var ost: String = str(ev.get("state", ""))
			var label: String = str(state.objectives.get(oid, {}).get("label", String(oid)))
			if ost == "completed":
				hud.push_log("[color=#70e070]【目标达成】%s[/color]" % label)
			elif ost == "failed":
				hud.push_log("[color=#ff4433]【目标失败】%s[/color]" % label)
		"extraction_opened":
			board.set_extraction_open(true)
			hud.push_log("[color=#70e070]【撤离区开放】西北山口已开放，我军单位可随时撤出！[/color]")
			if not _skip_requested:
				hud.show_banner("西北撤离区已开放！", ViewSettings.COL_GREEN, 1.4)
		"unit_encircled":
			var uid11: StringName = StringName(ev.get("unit", &""))
			var fate: String = str(ev.get("fate", ""))
			var fcn: String = "壮烈牺牲" if fate == "kia" else "重伤被俘"
			hud.push_log("[color=#ff4433]【合围】%s 未能撤出，建制覆灭（连长%s）[/color]" % [_unit_name(uid11), fcn])
		"battle_ended":
			var res: String = str(ev.get("result", ""))
			Sfx.play(&"victory" if res == "victory" else &"defeat")
	_refresh_hud()


func _anim_move(uid: StringName, path: Array) -> void:
	if not unit_pieces.has(uid) or path.size() < 2:
		return
	var p: Piece = unit_pieces[uid]
	if not is_instance_valid(p):
		return
	var u: UnitState = sim.get_state().get_unit(uid)
	var is_vehicle: bool = p.kind in ["truck", "motorcycle"]
	var dragged_piece: Piece = null
	var dragged_id: StringName = u.dragging if u != null else &""
	if dragged_id != &"" and asset_pieces.has(dragged_id):
		dragged_piece = asset_pieces[dragged_id]
	Sfx.play(&"move")
	if _skip_requested:
		var last_h: Vector2i = HexUtil.from_array(path[path.size() - 1])
		p.hex = last_h
		p.position = board.hex_top(last_h)
		p.set_gait_offset(0.0, 0.0, 0.0)
		if dragged_piece != null:
			dragged_piece.position = p.position - p.get_facing() * 0.48
		return
	var is_enemy: bool = (u != null and u.faction == &"enemy")
	var fast_enemy: bool = is_enemy and ViewSettings.skip_enemy_dice
	var move_speed: float = maxf(ViewSettings.anim_speed, 0.1) * (2.0 if fast_enemy else 1.0)
	if is_enemy:
		cam_rig.look_at_point(board.hex_top(HexUtil.from_array(path[path.size() - 1])), fast_enemy)
	for i: int in range(1, path.size()):
		var h: Vector2i = HexUtil.from_array(path[i])
		var target: Vector3 = board.hex_top(h)
		var start_p: Vector3 = p.position
		var step_dir: Vector3 = target - start_p
		await p.turn_toward(step_dir, 0.15, move_speed)
		var step_dur: float = 0.40 if is_vehicle else 0.44
		var drag_start: Vector3 = dragged_piece.position if dragged_piece != null else Vector3.ZERO
		var drag_end: Vector3 = target - step_dir.normalized() * 0.50 if step_dir.length_squared() > 1e-4 else target
		var tw: Tween = create_tween()
		tw.set_speed_scale(move_speed)
		tw.tween_method(func(t: float) -> void:
			p.position = start_p.lerp(target, t)
			if is_vehicle:
				# 车辆加速抬头、刹车点头
				var pitch_v: float = -0.09 * sin(t * PI * 2.0)
				p.set_gait_offset(0.0, 0.0, pitch_v)
			else:
				# 步兵自然颠簸步态（上下起伏 + 轻微左右摇摆）
				var hop: float = absf(sin(t * PI * 2.0)) * 0.14
				var sway: float = sin(t * PI * 2.0) * 0.09
				p.set_gait_offset(hop, sway, 0.0)
			if dragged_piece != null:
				# 弹簧延迟平滑尾随 + 绳索实时联动
				var lag_t: float = clampf((t - 0.14) / 0.86, 0.0, 1.0)
				var smooth_t: float = lag_t * lag_t * (3.0 - 2.0 * lag_t)
				dragged_piece.position = drag_start.lerp(drag_end, smooth_t)
				if drag_lines.has(dragged_id):
					fx.drag_line(p.position + Vector3(0, 0.14, 0), dragged_piece.position + Vector3(0, 0.14, 0), drag_lines[dragged_id])
		, 0.0, 1.0, step_dur)
		await tw.finished
		p.set_gait_offset(0.0, 0.0, 0.0)
		p.hex = h
		fx.dust_ring(target if i == path.size() - 1 else start_p)
		if dragged_piece != null:
			dragged_piece.position = drag_end
			if drag_lines.has(dragged_id):
				fx.drag_line(p.position + Vector3(0, 0.14, 0), dragged_piece.position + Vector3(0, 0.14, 0), drag_lines[dragged_id])


func _anim_retreat(uid: StringName, to_h: Vector2i) -> void:
	if not unit_pieces.has(uid):
		return
	var p: Piece = unit_pieces[uid]
	if not is_instance_valid(p):
		return
	var target: Vector3 = board.hex_top(to_h)
	fx.popup(p.position + Vector3(0, 0.95, 0), "击退！", Color(1.0, 0.72, 0.25), 52, 1.0)
	if not _skip_requested:
		fx.dust_ring(p.position)
		await p.anim_retreat_stagger(target, ViewSettings.anim_speed)
		fx.dust_ring(target)
	else:
		p.position = target
	p.hex = to_h
	hud.push_log("[color=#ffaa55]%s 被击退后撤 1 格[/color]" % _unit_name(uid))


func _anim_attack(ev: Dictionary) -> void:
	var att_id: StringName = StringName(ev.get("attacker", &""))
	var tgt_id: StringName = StringName(ev.get("target", &""))
	var order_id: StringName = StringName(ev.get("order", &""))
	var sk: int = int(ev.get("steps_killed", 0))
	var ss: int = int(ev.get("steps_suppressed", 0))
	var counter: int = int(ev.get("counter_kills", ev.get("counter_damage", 0)))
	var bugle: bool = bool(ev.get("bugle_shock", false))
	var from_p: Vector3 = (unit_pieces[att_id] as Piece).position if unit_pieces.has(att_id) else Vector3.ZERO
	var to_p: Vector3 = (unit_pieces[tgt_id] as Piece).position if unit_pieces.has(tgt_id) else Vector3.ZERO
	if unit_pieces.has(att_id) and unit_pieces.has(tgt_id):
		var ap: Piece = unit_pieces[att_id]
		var tp: Piece = unit_pieces[tgt_id]
		var dir: Vector3 = to_p - from_p
		var att_u: UnitState = sim.get_state().get_unit(att_id)
		var fast_enemy: bool = (att_u != null and att_u.faction == &"enemy" and ViewSettings.skip_enemy_dice)
		var atk_speed: float = maxf(ViewSettings.anim_speed, 0.1) * (1.8 if fast_enemy else 1.0)
		if not _skip_requested:
			cam_rig.look_at_point((from_p + to_p) * 0.5, fast_enemy)
			await ap.turn_toward(dir, 0.22, atk_speed)
			if order_id == &"melee":
				# 白刃冲锋：蓄力前扑 + 弧形刀光 + 撞击顿帧
				ap.anim_melee_lunge(to_p, ViewSettings.anim_speed)
				await _wait(0.30)
				fx.slash_arc(to_p, dir)
				await fx.melee_clash(to_p)
				cam_rig.add_shake(0.48)
			elif order_id == &"mg_suppress":
				ap.anim_recoil(dir, ViewSettings.anim_speed)
				cam_rig.add_shake(0.32)
				await fx.muzzle_burst(from_p, to_p, 8, Color(1.0, 0.8, 0.3))
			elif order_id == &"grenadier":
				ap.anim_recoil(dir, ViewSettings.anim_speed)
				await fx.projectile_arc(from_p, to_p, 1.7)
				cam_rig.add_shake(0.45)
			else:
				ap.anim_recoil(dir, ViewSettings.anim_speed)
				cam_rig.add_shake(0.20)
				await fx.muzzle_burst(from_p, to_p, 4, Color(1.0, 0.72, 0.35))
			# 50ms 命中顿帧 + 闪白抖动 + 弹着火花
			tp.anim_hit_shake()
			fx.impact_sparks(to_p)
			await _hitstop(50)
			if bugle:
				cam_rig.add_shake(0.68)
				var sp_pos: Array[Vector3] = []
				for sp: Variant in ev.get("splash", []):
					if sp is Dictionary:
						var sid: StringName = StringName((sp as Dictionary).get("unit", &""))
						if unit_pieces.has(sid):
							sp_pos.append((unit_pieces[sid] as Piece).position)
							(unit_pieces[sid] as Piece).anim_hit_shake()
				fx.bugle(to_p, sp_pos)
			var pop_col: Color = Color(1.0, 0.32, 0.22) if bugle else Color(1.0, 0.88, 0.45)
			var pop_parts: Array[String] = []
			if sk > 0:
				pop_parts.append("消灭%d步" % sk)
			if ss > 0:
				pop_parts.append("压制%d步" % ss)
			if pop_parts.is_empty():
				pop_parts.append("压制")
			fx.popup(to_p + Vector3(0, 0.90, 0), " ".join(pop_parts), pop_col, 54, 1.2)
			if counter > 0:
				ap.anim_hit_shake()
				fx.popup(from_p + Vector3(0, 0.90, 0), "反击 -%d步" % counter, Color(1.0, 0.45, 0.35), 46, 1.1)
	var olabel: String = str(BattleHUD.ORDER_NAMES.get(order_id, String(order_id)))
	var tag: String = " [color=#f2bf52]【冲锋号震慑】[/color]" if bugle else ""
	var msg: String = "%s [%s]→ %s%s：消灭%d步 压制%d步" % [_unit_name(att_id), olabel, _unit_name(tgt_id), tag, sk, ss]
	if counter > 0:
		msg += "（反击-%d步）" % counter
	hud.push_log(msg)
	await _wait(0.42)


func _show_settlement() -> void:
	var report: BattleSettlementReport = sim.build_settlement_report()
	var saved: String = report.save_to_user()
	if ViewSettings.campaign != null:
		ViewSettings.last_settlement_summary = BaseManager.apply_battle_settlement(
			ViewSettings.campaign, report, ViewSettings.deployed_unit_ids
		)
		SaveManager.save_campaign(ViewSettings.campaign, "autosave")
	var labels: Dictionary = {}
	var unames: Dictionary = {}
	var state: BattleState = sim.get_state()
	for oid: Variant in state.objectives.keys():
		labels[oid] = str(state.objectives[oid].get("label", str(oid)))
	for uid: StringName in state.units.keys():
		unames[String(uid)] = (state.units[uid] as UnitState).name
	hud.settlement.show_report(report, labels, saved, unames)
