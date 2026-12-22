class_name BattleController
extends Node3D
## 战斗主控制器：通过 BattleSim 公共 API 与事件队列驱动 3D 沙盘、棋子、骰盘、特效与中文 HUD。
## 绝不直接修改 BattleState；在 sim 完整实现到位前若 sim 为空壳则回退本地预览数据，sim 到位后自动切实况。

const LEVEL_PATH: String = "res://data/levels/l01_convoy_ambush.json"
const BAND_LABELS: Dictionary = {
	&"miss": "未命中", &"suppress": "压制", &"hit": "命中", &"heavy": "重创", &"critical": "大成功",
}
const BAND_COLORS: Dictionary = {
	&"miss": Color(0.75, 0.72, 0.65),
	&"suppress": Color(0.95, 0.82, 0.35),
	&"hit": Color(0.55, 0.92, 0.45),
	&"heavy": Color(1.0, 0.58, 0.25),
	&"critical": Color(1.0, 0.28, 0.2),
}

var sim: BattleSim
var level_data: Dictionary = {}
var seed_value: int = 193909
var preview_mode: bool = false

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
	_build_scene_nodes()
	start_battle(seed_value)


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
	add_child(cam_rig)
	hud = BattleHUD.new()
	hud.name = "BattleHUD"
	add_child(hud)
	hud.order_selected.connect(_on_order_selected)
	hud.unit_tab_selected.connect(_on_unit_tab_selected)
	hud.end_turn_pressed.connect(_on_end_turn_pressed)
	hud.withdraw_all_confirmed.connect(_on_withdraw_all)
	hud.attack_confirmed.connect(_on_attack_confirmed)
	hud.attack_cancelled.connect(_on_attack_cancelled)
	hud.skip_pressed.connect(_on_skip_pressed)
	hud.restart_pressed.connect(func() -> void: start_battle(seed_value + 1))
	hud.title_pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/title.tscn"))


func _on_settings_changed() -> void:
	if fx:
		fx.speed = ViewSettings.anim_speed
	Sfx.sync_volume()


func start_battle(p_seed: int) -> void:
	seed_value = p_seed
	selected_unit = &""
	active_order = &""
	pending_target = &""
	pending_order = &""
	busy = false
	_clear_pieces()
	level_data = _load_json(LEVEL_PATH)
	var rng: SimRng = SimRng.new(seed_value)
	var ctx: BaseSupportContext = BaseSupportContext.make_default(rng)
	sim = BattleSim.create(level_data, ctx, seed_value)
	var state: BattleState = sim.get_state()
	preview_mode = state.units.is_empty()
	if preview_mode:
		_build_preview_board()
	else:
		_build_from_state(state)
	var center: Vector3 = board.board_center()
	var extent: Vector3 = board.board_extent()
	for c: Node in table_env.get_children():
		c.queue_free()
	table_env.build(center, extent)
	cam_rig.bounds_min = center - extent * 0.65
	cam_rig.bounds_max = center + extent * 0.65
	cam_rig.set_view(center + Vector3(-0.5, 0, 0.5), 0.0, 50.0, 20.5, true)
	hud.settlement.visible = false
	hud.preview_panel.hide_preview()
	hud.log_rt.clear()
	hud.push_log("[color=#f2bf52]【作战简报】%s[/color]" % String(level_data.get("name", "")))
	hud.push_log(String(level_data.get("briefing", "")))
	if not preview_mode:
		hud.show_banner("第 1 回合 · 我方伏击行动", ViewSettings.COL_GOLD, 1.8)
		var pids: Array[StringName] = sim.get_unit_ids(&"player")
		if not pids.is_empty():
			select_unit(pids[0])
		else:
			_refresh_hud()
	else:
		hud.push_log("[color=#c0a060]（当前为逻辑骨架预览模式，待 BattleSim 实装后自动切换完整实况）[/color]")
		_refresh_preview_hud()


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
	# 若状态地形与关卡初始不同（如炮楼被毁），同步之
	for h: Vector2i in state.terrain.keys():
		board.set_terrain(h, String(state.terrain[h]))
	for id: StringName in state.unit_order:
		var u: UnitState = state.units[id]
		if u.is_active():
			_spawn_unit_piece(u, state)
	for aid: StringName in state.assets.keys():
		var a: Dictionary = state.assets[aid]
		var st_v: StringName = StringName(a.get("status", &"map"))
		if st_v == &"map" or st_v == &"carried":
			_spawn_asset_piece(aid, a)
	_sync_all_pieces()


func _build_preview_board() -> void:
	var rows: Array = level_data.get("terrain", [])
	var ext: Array[Vector2i] = []
	for pt: Variant in level_data.get("extraction", []):
		if pt is Array and (pt as Array).size() >= 2:
			ext.append(HexLayout.offset_to_axial(int(pt[0]), int(pt[1])))
	board.extraction_open = false
	board.build(rows, ext)
	var units_cfg: Dictionary = _load_json("res://data/units.json")
	var roster: Variant = JSON.parse_string(FileAccess.open("res://data/roster_default.json", FileAccess.READ).get_as_text())
	var deploy: Array = level_data.get("player_deploy", [])
	if roster is Array:
		for i: int in mini((roster as Array).size(), deploy.size()):
			var r: Dictionary = roster[i]
			var dp: Array = deploy[i]
			var h: Vector2i = HexLayout.offset_to_axial(int(dp[0]), int(dp[1]))
			var tpl: Dictionary = units_cfg.get(String(r.get("template", "")), {})
			var vh: Dictionary = tpl.get("view", {})
			var p: Piece = Piece.new()
			p.start_strength = int(r.get("strength", 80))
			p.setup(StringName(r["id"]), &"player", String(vh.get("piece", "infantry")), String(r["name"]), Piece.short_name_for(String(r["name"]), String(r["template"])))
			p.hex = h
			p.position = board.hex_top(h)
			p.set_info(p.start_strength, 0, false, false, true)
			p.face_dir(Vector3(0, 0, 1))
			_pieces_root.add_child(p)
			unit_pieces[p.unit_id] = p
	for e: Variant in level_data.get("enemies", []):
		if e is Dictionary:
			var ed: Dictionary = e
			var at: Array = ed["at"]
			var h: Vector2i = HexLayout.offset_to_axial(int(at[0]), int(at[1]))
			var tpl: Dictionary = units_cfg.get(String(ed["template"]), {})
			var vh: Dictionary = tpl.get("view", {})
			var p: Piece = Piece.new()
			p.start_strength = int(tpl.get("strength", 20))
			p.setup(StringName(ed["id"]), &"enemy", String(vh.get("piece", "jp_infantry")), String(tpl.get("name", ed["id"])), Piece.short_name_for(String(tpl.get("name", "")), String(ed["template"])), String(vh.get("cargo", "")))
			p.hex = h
			p.position = board.hex_top(h)
			p.set_info(p.start_strength, 0, false, false, false)
			p.face_dir(Vector3(1, 0, 0))
			_pieces_root.add_child(p)
			unit_pieces[p.unit_id] = p
	var items_cfg: Dictionary = _load_json("res://data/items.json")
	for l: Variant in level_data.get("loot", []):
		if l is Dictionary:
			var ld: Dictionary = l
			var at: Array = ld["at"]
			var h: Vector2i = HexLayout.offset_to_axial(int(at[0]), int(at[1]))
			var it: Dictionary = items_cfg.get(String(ld["item"]), {})
			var vh: Dictionary = it.get("view", {})
			var p: Piece = Piece.new()
			p.setup(StringName("loot_" + String(ld["item"])), &"neutral", String(vh.get("piece", "crate")), String(it.get("name", ld["item"])), String(it.get("name", "")), "", true)
			p.hex = h
			p.position = board.hex_top(h)
			_pieces_root.add_child(p)
			asset_pieces[p.unit_id] = p


func _refresh_preview_hud() -> void:
	var fake: BattleState = BattleState.new()
	fake.current_round = 1
	fake.turn_limit = int(level_data.get("turn_limit", 14))
	for o: Variant in level_data.get("objectives", []):
		if o is Dictionary:
			var od: Dictionary = o
			fake.objectives[StringName(od["id"])] = {"id": od["id"], "label": od["label"], "type": StringName(od.get("kind", "secondary")), "state": &"active"}
	hud.refresh_state(fake, &"", false)
	hud.set_tip("沙盘预览模式 — 右键拖动平移 / 滚轮缩放 / Q E 旋转")


func _spawn_unit_piece(u: UnitState, state: BattleState) -> Piece:
	if unit_pieces.has(u.id):
		return unit_pieces[u.id]
	var tpl: Dictionary = state.unit_templates.get(String(u.template), {})
	var vh: Dictionary = tpl.get("view", {})
	var kind: String = Piece.kind_for(String(u.template), u.tags, vh)
	var cargo: String = String(vh.get("cargo", ""))
	var p: Piece = Piece.new()
	p.start_strength = maxi(1, u.start_strength)
	p.setup(u.id, u.faction, kind, u.name, Piece.short_name_for(u.name, String(u.template)), cargo, false)
	p.hex = u.hex
	p.position = board.hex_top(u.hex)
	p.face_dir(Vector3(0, 0, 1) if u.faction == &"player" else Vector3(1, 0, 0))
	_pieces_root.add_child(p)
	unit_pieces[u.id] = p
	return p


func _spawn_asset_piece(aid: StringName, a: Dictionary) -> Piece:
	if asset_pieces.has(aid):
		return asset_pieces[aid]
	var kind_key: String = String(a.get("kind", "crate"))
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
	p.setup(aid, &"neutral", piece_kind, String(a.get("name", kind_key)), String(a.get("name", kind_key)), "", true)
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
	# 避开同格单位中心
	var state: BattleState = sim.get_state()
	if state.unit_at(h) != null:
		return base + Vector3(0.32, 0.0, 0.28)
	var idx: int = state.assets_at(h).find(aid)
	if idx > 0:
		return base + Vector3(0.28 * float(idx), 0.0, -0.22 * float(idx))
	return base


func _sync_all_pieces() -> void:
	var state: BattleState = sim.get_state()
	for id: StringName in state.unit_order:
		var u: UnitState = state.units[id]
		if u.is_active():
			var p: Piece = _spawn_unit_piece(u, state)
			p.hex = u.hex
			p.position = board.hex_top(u.hex)
			p.visible = true
			p.set_info(u.strength, u.suppression, u.pinned, u.is_dragging(), (not u.has_fired) and u.faction == &"player" and state.is_concealing(u.hex))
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
		if st_v == &"map" or st_v == &"carried":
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
	if carrier == &"" or not unit_pieces.has(carrier) or not asset_pieces.has(aid):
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


# ------------------------------------------------------------ 输入与拾取

func _unhandled_input(event: InputEvent) -> void:
	if preview_mode or hud.settings_modal.visible or hud.settlement.visible:
		return
	if event.is_action_pressed(&"skip_anim") and busy:
		_on_skip_pressed()
		return
	if busy:
		return
	if event.is_action_pressed(&"cancel"):
		if pending_target != &"":
			_on_attack_cancelled()
		elif active_order != &"":
			active_order = &""
			_refresh_highlights()
			_refresh_hud()
		else:
			select_unit(&"")
		return
	if event is InputEventMouseMotion:
		var picked: Dictionary = _pick_under_mouse()
		var h: Vector2i = picked.get("hex", Vector2i(-999, -999))
		if h != hover_hex:
			hover_hex = h
			board.set_hover(h, board.has_hex(h))
			_update_hover_tip(picked)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_handle_left_click()


func _pick_under_mouse() -> Dictionary:
	var cam: Camera3D = cam_rig.camera
	if cam == null:
		return {}
	var mp: Vector2 = get_viewport().get_mouse_position()
	var origin: Vector3 = cam.project_ray_origin(mp)
	var dir: Vector3 = cam.project_ray_normal(mp)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	# 先测棋子层(2)
	var q_unit: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + dir * 120.0, 2)
	var r_unit: Dictionary = space.intersect_ray(q_unit)
	if not r_unit.is_empty():
		var col: Object = r_unit["collider"]
		if col is Node and (col as Node).has_meta("unit_id"):
			var uid: StringName = (col as Node).get_meta("unit_id")
			var u: UnitState = sim.get_state().get_unit(uid)
			if u != null and u.is_active():
				return {"unit_id": uid, "hex": u.hex}
	# 再测地形层(1)
	var q_hex: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + dir * 120.0, 1)
	var r_hex: Dictionary = space.intersect_ray(q_hex)
	if not r_hex.is_empty():
		var col2: Object = r_hex["collider"]
		if col2 is Node and (col2 as Node).has_meta("hex"):
			var h: Vector2i = (col2 as Node).get_meta("hex")
			var u2: UnitState = sim.get_state().unit_at(h)
			return {"hex": h, "unit_id": u2.id if u2 != null else &""}
	return {}


func _update_hover_tip(picked: Dictionary) -> void:
	if not picked.has("hex"):
		return
	var h: Vector2i = picked["hex"]
	var state: BattleState = sim.get_state()
	if not state.in_bounds(h):
		return
	var info: String = "%s（掩护 %d）" % [state.terrain_name(h), state.cover_at(h)]
	if state.is_concealing(h):
		info += " [隐蔽]"
	if state.is_extraction_hex(h):
		info += " [撤离区]"
	if active_order == &"move" and reachable.has(h):
		info += " — 左键移动（消耗 %.1f MP）" % float(reachable[h])
	hud.set_tip(info)


func _handle_left_click() -> void:
	var picked: Dictionary = _pick_under_mouse()
	if picked.is_empty():
		return
	var state: BattleState = sim.get_state()
	var clicked_uid: StringName = picked.get("unit_id", &"")
	var clicked_hex: Vector2i = picked.get("hex", Vector2i(-999, -999))
	# 若当前处于攻击指令待选目标状态
	if active_order in [&"feint", &"volley", &"mg_suppress", &"ambush", &"melee"] and selected_unit != &"":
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
	# 若处于挂钩拖拽选资产状态
	if active_order == &"drag_attach" and selected_unit != &"":
		var entry2: Dictionary = _find_legal_order(&"drag_attach")
		var valid_hexes: Array = entry2.get("valid_targets", [])
		var asset_ids: Array = entry2.get("asset_ids", [])
		var idx2: int = valid_hexes.find(clicked_hex)
		if idx2 >= 0 and idx2 < asset_ids.size():
			_execute_cmd({"type": "drag_attach", "unit": selected_unit, "asset": asset_ids[idx2]})
			return
	# 若处于移动模式且点中可达格
	if active_order == &"move" and selected_unit != &"" and reachable.has(clicked_hex):
		_execute_cmd({"type": "move", "unit": selected_unit, "to": clicked_hex})
		return
	# 选中我方单位，或查看敌方单位卡片
	if clicked_uid != &"":
		var u: UnitState = state.get_unit(clicked_uid)
		if u != null and u.faction == &"player":
			Sfx.play(&"ui_select")
			select_unit(clicked_uid)
			return
		elif u != null:
			# 若当前选中了我方单位且该敌人在默认攻击射程内，直接预览第一个合法攻击？否则先显示敌方卡
			hud.unit_card.show_unit(u, state.terrain_name(u.hex), state.cover_at(u.hex))
			return


# ------------------------------------------------------------ 选中 / 指令 / 高亮

func select_unit(uid: StringName) -> void:
	selected_unit = uid
	active_order = &""
	pending_target = &""
	pending_order = &""
	hud.preview_panel.hide_preview()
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
	# 默认激活 move（若合法）
	if not _find_legal_order(&"move").is_empty():
		active_order = &"move"
	var aname: String = ""
	if u.is_dragging():
		aname = String(state.get_asset(u.dragging).get("name", ""))
	hud.unit_card.show_unit(u, state.terrain_name(u.hex), state.cover_at(u.hex), aname)
	_refresh_highlights()
	_refresh_hud()
	if active_order == &"move":
		hud.set_tip("蓝色为可达格，橙色虚线为敌方控制区(ZOC)；点击蓝格移动，或选择下方指令")


func _find_legal_order(oid: StringName) -> Dictionary:
	for e: Dictionary in legal_orders:
		if StringName(e.get("order", &"")) == oid:
			return e
	return {}


func _on_unit_tab_selected(uid: StringName) -> void:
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
	match oid:
		&"hold":
			_execute_cmd({"type": "hold", "unit": selected_unit})
			return
		&"extract":
			_execute_cmd({"type": "extract", "unit": selected_unit})
			return
		&"drag_release":
			_execute_cmd({"type": "drag_release", "unit": selected_unit})
			return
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
				hud.set_tip("点击蓝色高亮格移动（进入敌方 ZOC 须停下）")
			else:
				hud.set_tip("点击红色高亮的敌军目标预览 2d6 骰盘")
	_refresh_highlights()
	_refresh_hud()


func _open_attack_preview(uid: StringName, order_id: StringName, tid: StringName) -> void:
	var preview: AttackPreview = sim.preview_attack(uid, order_id, tid)
	pending_order = order_id
	pending_target = tid
	var state: BattleState = sim.get_state()
	var att: UnitState = state.get_unit(uid)
	var tgt: UnitState = state.get_unit(tid)
	var olabel: String = String(BattleHUD.ORDER_NAMES.get(order_id, String(order_id)))
	hud.preview_panel.show_preview(olabel, att.name if att else String(uid), tgt.name if tgt else String(tid), preview)


func _on_attack_confirmed() -> void:
	if busy or selected_unit == &"" or pending_order == &"" or pending_target == &"":
		return
	var cmd: Dictionary = {"type": "attack", "unit": selected_unit, "order": pending_order, "target": pending_target}
	hud.preview_panel.hide_preview()
	pending_target = &""
	pending_order = &""
	_execute_cmd(cmd)


func _on_attack_cancelled() -> void:
	hud.preview_panel.hide_preview()
	pending_target = &""
	pending_order = &""


func _on_end_turn_pressed() -> void:
	if busy or preview_mode:
		return
	Sfx.play(&"ui_click")
	hud.preview_panel.hide_preview()
	select_unit(&"")
	var events: Array[Dictionary] = sim.end_player_phase()
	_play_events(events)


func _on_withdraw_all() -> void:
	if busy or preview_mode:
		return
	_execute_cmd({"type": "withdraw_all"})


func _on_skip_pressed() -> void:
	_skip_requested = true
	hud.dice_tray.skip()


func _refresh_highlights() -> void:
	board.clear_highlights()
	if preview_mode or sim == null:
		return
	var state: BattleState = sim.get_state()
	# 增援预警入口高亮
	if bool(state.reinforcement.get("warned", false)) and not bool(state.reinforcement.get("arrived", false)):
		var entry: Array = state.reinforcement.get("entry", [])
		if not entry.is_empty():
			board.show_hexes("warn", entry, "fill", 0.04)
	if selected_unit == &"":
		return
	# 敌方 ZOC（橙色虚线）
	var zoc: Dictionary = state.zoc_hexes_against(&"player")
	if not zoc.is_empty():
		board.show_hexes("zoc", zoc.keys(), "dash", 0.036)
	if active_order == &"move":
		board.show_hexes("reach", reachable.keys(), "fill", 0.032)
	elif active_order == &"drag_attach":
		var e: Dictionary = _find_legal_order(&"drag_attach")
		board.show_hexes("drag", e.get("valid_targets", []), "fill", 0.04)
	elif active_order in [&"feint", &"volley", &"mg_suppress", &"ambush", &"melee"]:
		var e2: Dictionary = _find_legal_order(active_order)
		board.show_hexes("attack", e2.get("valid_targets", []), "fill", 0.042)


func _refresh_hud() -> void:
	if sim == null or preview_mode:
		return
	var state: BattleState = sim.get_state()
	hud.refresh_state(state, selected_unit, busy)
	var u_orders: Array[StringName] = []
	if selected_unit != &"":
		var su: UnitState = state.get_unit(selected_unit)
		if su != null and su.is_active():
			u_orders = su.orders
	hud.refresh_orders(legal_orders if selected_unit != &"" else [], active_order, busy, u_orders)
	if selected_unit != &"":
		var u: UnitState = state.get_unit(selected_unit)
		if u != null and u.is_active():
			var aname: String = String(state.get_asset(u.dragging).get("name", "")) if u.is_dragging() else ""
			hud.unit_card.show_unit(u, state.terrain_name(u.hex), state.cover_at(u.hex), aname)
		else:
			hud.unit_card.visible = false


# ------------------------------------------------------------ 执行与事件播放

func _execute_cmd(cmd: Dictionary) -> void:
	if busy:
		return
	var events: Array[Dictionary] = sim.execute(cmd)
	_play_events(events)


func _play_events(events: Array[Dictionary]) -> void:
	busy = true
	_skip_requested = false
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
	# 保持当前单位选中（若仍活跃）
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
	if _skip_requested:
		return
	await get_tree().create_timer(sec / maxf(ViewSettings.anim_speed, 0.1)).timeout


func _unit_name(uid: StringName) -> String:
	var u: UnitState = sim.get_state().get_unit(uid)
	return u.name if u != null else String(uid)


func _play_one_event(ev: Dictionary) -> void:
	var t: String = String(ev.get("type", ""))
	var state: BattleState = sim.get_state()
	match t:
		"command_rejected":
			var r: String = String(ev.get("reason", "指令无效"))
			hud.push_log("[color=#ff8866]指令被拒：%s[/color]" % r)
			hud.set_tip("无法执行：" + r)
		"round_started":
			var rd: int = int(ev.get("round", state.current_round))
			Sfx.play(&"turn_start")
			hud.push_log("[color=#f2bf52]══ 第 %d 回合开始 ══[/color]" % rd)
			if not _skip_requested:
				hud.show_banner("第 %d 回合 · 我方行动" % rd, ViewSettings.COL_GOLD, 1.3)
				await _wait(0.4)
		"phase_changed":
			var ph: String = String(ev.get("phase", ""))
			if ph == "enemy":
				hud.push_log("[color=#e07060]— 敌军行动阶段 —[/color]")
				if not _skip_requested:
					hud.show_banner("敌军行动阶段", ViewSettings.COL_RED, 1.0)
					await _wait(0.45)
		"unit_moved":
			var uid: StringName = StringName(ev.get("unit", &""))
			var path: Array = ev.get("path", [])
			await _anim_move(uid, path)
		"attack_resolved":
			await _anim_attack(ev)
		"unit_damaged":
			var uid2: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid2):
				var p: Piece = unit_pieces[uid2]
				p.flash_hit()
				var u: UnitState = state.get_unit(uid2)
				if u != null:
					p.set_info(int(ev.get("strength", u.strength)), u.suppression, u.pinned, u.is_dragging(), false)
		"unit_suppressed":
			var uid3: StringName = StringName(ev.get("unit", &""))
			var pinned: bool = bool(ev.get("pinned", false))
			if pinned and unit_pieces.has(uid3):
				fx.popup((unit_pieces[uid3] as Piece).position + Vector3(0, 1.0, 0), "钉死！", Color(1.0, 0.35, 0.25), 54, 1.2)
				hud.push_log("[color=#ff7755]%s 被压制钉死！[/color]" % _unit_name(uid3))
		"unit_destroyed":
			var uid4: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid4):
				var p4: Piece = unit_pieces[uid4]
				if not _skip_requested:
					fx.explosion(p4.position, p4.kind in ["truck", "blockhouse"])
				p4.mark_destroyed()
			hud.push_log("[color=#ff6644]【歼灭】%s 覆灭！[/color]" % _unit_name(uid4))
			await _wait(0.35)
		"terrain_changed":
			var h: Vector2i = HexUtil.from_array(ev.get("hex", Vector2i.ZERO))
			var code: String = String(ev.get("code", "V"))
			board.set_terrain(h, code)
		"ammo_changed":
			var uid5: StringName = StringName(ev.get("unit", &""))
			var ammo: int = int(ev.get("ammo", 0))
			if unit_pieces.has(uid5) and not _skip_requested:
				var u5: UnitState = state.get_unit(uid5)
				if u5 != null and u5.faction == &"player":
					hud.push_log("[color=#aaccff]%s 弹药：%d[/color]" % [_unit_name(uid5), ammo])
		"asset_spawned":
			var aid: StringName = StringName(ev.get("asset", &""))
			var a: Dictionary = state.get_asset(aid)
			if not a.is_empty():
				var ap: Piece = _spawn_asset_piece(aid, a)
				fx.popup(ap.position + Vector3(0, 0.7, 0), "缴获：%s" % String(a.get("name", "")), ViewSettings.COL_GOLD, 52, 1.4)
				hud.push_log("[color=#f2bf52]战利资产出现：%s[/color]" % String(a.get("name", aid)))
		"loot_picked":
			Sfx.play(&"loot")
			var uid6: StringName = StringName(ev.get("unit", &""))
			var item: String = String(ev.get("item", ""))
			hud.push_log("[color=#aadd88]%s 拾取：%s[/color]" % [_unit_name(uid6), item])
		"drag_started":
			Sfx.play(&"drag_attach")
			var uid7: StringName = StringName(ev.get("unit", &""))
			var aid7: StringName = StringName(ev.get("asset", &""))
			var a7: Dictionary = state.get_asset(aid7)
			if not a7.is_empty():
				_update_drag_line(aid7, a7)
			hud.push_log("[color=#f2bf52]%s 挂钩拖拽 %s（移动力减半）[/color]" % [_unit_name(uid7), String(a7.get("name", aid7))])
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
			await _wait(0.3)
		"unit_exited":
			var uid10: StringName = StringName(ev.get("unit", &""))
			if unit_pieces.has(uid10):
				(unit_pieces[uid10] as Piece).visible = false
			hud.push_log("[color=#ff4433]【警报】敌车队 %s 从东端逃脱！[/color]" % _unit_name(uid10))
		"alert_changed":
			hud.alert_clock.set_alert(int(ev.get("alert", state.alert)))
		"convoy_alerted":
			Sfx.play(&"alert")
			hud.push_log("[color=#ffaa44]【警戒】日军车队已惊动，停车就地应战！[/color]")
		"reinforcement_warning":
			Sfx.play(&"reinforcement_warning")
			var arr_r: int = int(ev.get("arrive_round", 0))
			hud.push_log("[color=#ff5533]【增援预警】日军摩托化分队将于第 %d 回合从东端公路抵达！[/color]" % arr_r)
			if not _skip_requested:
				hud.show_banner("日军增援预警 · 第 %d 回合抵达" % arr_r, ViewSettings.COL_RED, 1.6)
			_refresh_highlights()
		"reinforcement_arrived":
			Sfx.play(&"alert")
			hud.push_log("[color=#ff3322]【敌军增援】日军摩托化分队已冲入战场！[/color]")
			if not _skip_requested:
				hud.show_banner("日军增援已抵达！", ViewSettings.COL_RED, 1.6)
			_sync_all_pieces()
			await _wait(0.5)
		"objective_updated":
			var oid: StringName = StringName(ev.get("id", &""))
			var ost: String = String(ev.get("state", ""))
			var label: String = String(state.objectives.get(oid, {}).get("label", String(oid)))
			if ost == "completed":
				hud.push_log("[color=#70e070]【目标达成】%s[/color]" % label)
			elif ost == "failed":
				hud.push_log("[color=#ff4433]【目标失败】%s[/color]" % label)
		"extraction_opened":
			board.set_extraction_open(true)
			hud.push_log("[color=#70e070]【撤离区开放】西北山口已开放，我军单位可随时撤出！[/color]")
			if not _skip_requested:
				hud.show_banner("西北撤离区已开放！", ViewSettings.COL_GREEN, 1.5)
		"unit_encircled":
			var uid11: StringName = StringName(ev.get("unit", &""))
			var fate: String = String(ev.get("fate", ""))
			var fcn: String = "壮烈牺牲" if fate == "kia" else "重伤被俘"
			hud.push_log("[color=#ff4433]【合围】%s 未能撤出，建制覆灭（连长%s）[/color]" % [_unit_name(uid11), fcn])
		"battle_ended":
			var res: String = String(ev.get("result", ""))
			Sfx.play(&"victory" if res == "victory" else &"defeat")
	_refresh_hud()


func _anim_move(uid: StringName, path: Array) -> void:
	if not unit_pieces.has(uid) or path.size() < 2:
		return
	var p: Piece = unit_pieces[uid]
	var u: UnitState = sim.get_state().get_unit(uid)
	var dragged_piece: Piece = null
	var dragged_id: StringName = u.dragging if u != null else &""
	if dragged_id != &"" and asset_pieces.has(dragged_id):
		dragged_piece = asset_pieces[dragged_id]
	Sfx.play(&"move")
	if _skip_requested:
		var last_h: Vector2i = HexUtil.from_array(path[path.size() - 1])
		p.hex = last_h
		p.position = board.hex_top(last_h)
		if dragged_piece != null:
			dragged_piece.position = p.position - p.get_facing() * 0.48
		return
	for i: int in range(1, path.size()):
		var h: Vector2i = HexUtil.from_array(path[i])
		var target: Vector3 = board.hex_top(h)
		var dir: Vector3 = target - p.position
		p.face_dir(dir)
		var tw: Tween = create_tween()
		tw.set_speed_scale(ViewSettings.anim_speed)
		tw.tween_property(p, "position", target, 0.22).set_trans(Tween.TRANS_SINE)
		if dragged_piece != null:
			var dt: Vector3 = target - p.get_facing() * 0.48
			tw.parallel().tween_property(dragged_piece, "position", dt, 0.22).set_trans(Tween.TRANS_SINE)
		await tw.finished
		p.hex = h
		if dragged_id != &"" and drag_lines.has(dragged_id) and dragged_piece != null:
			fx.drag_line(p.position + Vector3(0, 0.14, 0), dragged_piece.position + Vector3(0, 0.14, 0), drag_lines[dragged_id])


func _anim_attack(ev: Dictionary) -> void:
	var att_id: StringName = StringName(ev.get("attacker", &""))
	var tgt_id: StringName = StringName(ev.get("target", &""))
	var order_id: StringName = StringName(ev.get("order", &""))
	var dice: Array = ev.get("dice", [1, 1])
	var d1: int = int(dice[0]) if dice.size() >= 1 else 1
	var d2: int = int(dice[1]) if dice.size() >= 2 else 1
	var mod: int = int(ev.get("modifier", 0))
	var total: int = int(ev.get("total", d1 + d2 + mod))
	var band: StringName = StringName(ev.get("band", &"miss"))
	var dmg: int = int(ev.get("damage", 0))
	var supp: int = int(ev.get("suppression", 0))
	var counter: int = int(ev.get("counter_damage", 0))
	var state: BattleState = sim.get_state()
	var att_u: UnitState = state.get_unit(att_id)
	var is_enemy_att: bool = att_u != null and att_u.faction == &"enemy"
	var from_p: Vector3 = (unit_pieces[att_id] as Piece).position if unit_pieces.has(att_id) else Vector3.ZERO
	var to_p: Vector3 = (unit_pieces[tgt_id] as Piece).position if unit_pieces.has(tgt_id) else Vector3.ZERO
	if unit_pieces.has(att_id) and unit_pieces.has(tgt_id):
		(unit_pieces[att_id] as Piece).face_dir(to_p - from_p)
		if not _skip_requested:
			cam_rig.look_at_point((from_p + to_p) * 0.5)
	# 1) 3D 双骰
	var skip_dice: bool = _skip_requested or (is_enemy_att and ViewSettings.skip_enemy_dice)
	hud.dice_tray.roll(d1, d2, ViewSettings.anim_speed)
	if skip_dice:
		hud.dice_tray.skip()
	else:
		await hud.dice_tray.roll_finished
	var mod_s: String = ("+%d" % mod) if mod >= 0 else str(mod)
	var blabel: String = String(BAND_LABELS.get(band, String(band)))
	var bcol: Color = BAND_COLORS.get(band, Color.WHITE)
	hud.dice_tray.set_result_text("%d+%d %s = %d  【%s】" % [d1, d2, mod_s, total, blabel], bcol)
	# 2) 火力 / 白刃特效
	if not _skip_requested and unit_pieces.has(att_id) and unit_pieces.has(tgt_id):
		if order_id == &"melee":
			await fx.melee_clash(to_p)
		elif order_id == &"mg_suppress":
			await fx.muzzle_burst(from_p, to_p, 8, Color(1.0, 0.8, 0.3))
		else:
			await fx.muzzle_burst(from_p, to_p, 4, Color(1.0, 0.72, 0.35))
		if band == &"heavy" or band == &"critical":
			fx.explosion(to_p, band == &"critical")
		if band == &"critical":
			var sp_pos: Array[Vector3] = []
			for sp: Variant in ev.get("splash", []):
				if sp is Dictionary:
					var sid: StringName = StringName((sp as Dictionary).get("unit", &""))
					if unit_pieces.has(sid):
						sp_pos.append((unit_pieces[sid] as Piece).position)
			fx.bugle(to_p, sp_pos)
		var pop_txt: String = "%s" % blabel
		if dmg > 0:
			pop_txt += " -%d" % dmg
		if supp > 0:
			pop_txt += " 压+%d" % supp
		fx.popup(to_p + Vector3(0, 0.85, 0), pop_txt, bcol, 52, 1.3)
		if counter > 0:
			fx.popup(from_p + Vector3(0, 0.85, 0), "反击 -%d" % counter, Color(1.0, 0.45, 0.35), 46, 1.2)
	var olabel: String = String(BattleHUD.ORDER_NAMES.get(order_id, String(order_id)))
	var msg: String = "%s [%s]→ %s：掷 %d+%d(%s)=%d [color=#%s]【%s】[/color] 伤%d 压+%d" % [
		_unit_name(att_id), olabel, _unit_name(tgt_id), d1, d2, mod_s, total, bcol.to_html(false), blabel, dmg, supp
	]
	if counter > 0:
		msg += "（反击-%d）" % counter
	hud.push_log(msg)
	await _wait(0.35)


func _show_settlement() -> void:
	var report: BattleSettlementReport = sim.build_settlement_report()
	var saved: String = report.save_to_user()
	var labels: Dictionary = {}
	var unames: Dictionary = {}
	var state: BattleState = sim.get_state()
	for oid: Variant in state.objectives.keys():
		labels[oid] = String(state.objectives[oid].get("label", str(oid)))
	for uid: StringName in state.units.keys():
		unames[String(uid)] = (state.units[uid] as UnitState).name
	hud.settlement.show_report(report, labels, saved, unames)
