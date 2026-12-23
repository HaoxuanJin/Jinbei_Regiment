extends Node
## M2.5 截图工具（1600×900）：
##   --scene intro|title|briefing|battle
##   --mode deploy|select|closeup|preview|straggler|settlement

var out_path: String = "screenshot.png"
var scene_kind: String = "battle"
var mode: String = "select"
var seed_val: int = 193909


func _ready() -> void:
	_parse_args()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	ViewSettings.anim_speed = 4.0
	ViewSettings.pending_seed = seed_val
	if scene_kind == "intro":
		var isc: PackedScene = load("res://scenes/intro.tscn")
		var ic: IntroController = isc.instantiate()
		add_child(ic)
		await _wait_frames(4)
		ic.show_slide_instant(2)
		await _wait_frames(6)
		_save_shot()
		get_tree().quit()
		return
	if scene_kind == "title" or scene_kind == "briefing":
		var ts: PackedScene = load("res://scenes/title.tscn")
		var tc: TitleController = ts.instantiate()
		add_child(tc)
		await _wait_frames(10)
		if scene_kind == "briefing":
			tc.open_briefing()
			await _wait_frames(6)
		_save_shot()
		get_tree().quit()
		return
	ViewSettings.start_in_deployment = (mode == "deploy")
	var bs: PackedScene = load("res://scenes/battle.tscn")
	var bc: BattleController = bs.instantiate()
	add_child(bc)
	await _wait_frames(10)
	await _apply_mode(bc)
	await _wait_frames(8)
	_save_shot()
	get_tree().quit()


func _parse_args() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--out":
				if i + 1 < args.size():
					out_path = args[i + 1]
					i += 1
			"--scene":
				if i + 1 < args.size():
					scene_kind = args[i + 1]
					i += 1
			"--mode":
				if i + 1 < args.size():
					mode = args[i + 1]
					i += 1
			"--seed":
				if i + 1 < args.size():
					seed_val = int(args[i + 1])
					i += 1
		i += 1


func _apply_mode(bc: BattleController) -> void:
	var state: BattleState = bc.sim.get_state()
	var pids: Array[StringName] = bc.sim.get_unit_ids(&"player")
	match mode:
		"deploy":
			if not pids.is_empty():
				bc.select_unit(pids[0])
		"pure":
			bc.selected_unit = &""
			bc.active_order = &""
			bc.board.clear_highlights()
			bc.hud.hide_hover_bubble()
			bc.hud.banner_lb.visible = false
			bc._refresh_hud()
			var c: Vector3 = bc.board.board_center()
			bc.cam_rig.set_view(c + Vector3(-0.2, 0.0, 0.2), -0.15, 38.0, 17.5, true)
		"select":
			if not pids.is_empty():
				bc.select_unit(pids[0])
			bc.hud.banner_lb.visible = false
		"closeup":
			if not pids.is_empty():
				bc.select_unit(pids[0])
				bc.board.clear_highlights()
				bc.hud.hide_hover_bubble()
				bc.hud.banner_lb.visible = false
				var p0: Piece = bc.unit_pieces[pids[0]]
				bc.cam_rig.set_view(p0.position + Vector3(-0.6, 0.0, 1.2), -0.35, 28.0, 8.2, true)
		"preview":
			if not _try_open_any_preview(bc):
				bc.sim.end_player_phase()
				bc._sync_all_pieces()
				bc._refresh_hud()
				_try_open_any_preview(bc)
		"drawer":
			if not pids.is_empty():
				bc.select_unit(pids[0])
			bc.hud.toggle_log_drawer()
		"straggler":
			_play_until_straggler(bc)
		"settlement":
			_play_to_end(bc)
			var rep: BattleSettlementReport = bc.sim.build_settlement_report()
			var labels: Dictionary = {}
			var unames: Dictionary = {}
			for oid: Variant in state.objectives.keys():
				labels[oid] = str(state.objectives[oid].get("label", str(oid)))
			for uid: StringName in state.units.keys():
				unames[String(uid)] = (state.units[uid] as UnitState).name
			bc.hud.settlement.show_report(rep, labels, "user://reports/preview.json", unames)


func _try_open_any_preview(bc: BattleController) -> bool:
	for uid: StringName in bc.sim.get_unit_ids(&"player"):
		bc.select_unit(uid)
		for entry: Dictionary in bc.legal_orders:
			var oid: StringName = StringName(entry.get("order", &""))
			if oid in BattleController.ATTACK_ORDERS:
				var tids: Array = entry.get("target_ids", [])
				if not tids.is_empty():
					bc._on_order_selected(oid)
					bc._open_attack_preview(uid, oid, tids[0])
					return true
	return false


func _play_until_straggler(bc: BattleController) -> void:
	var bot: Script = load("res://core_sim/ai/player_bot.gd") if ResourceLoader.exists("res://core_sim/ai/player_bot.gd") else null
	var st: BattleState = bc.sim.get_state()
	for _r: int in 6:
		if bc.sim.is_over():
			break
		if bot != null and bot.has_method(&"play_phase"):
			bot.call(&"play_phase", bc.sim, &"careful")
		if not st.stragglers.is_empty() or st.pows_captured > 0:
			break
		bc.sim.end_player_phase()
		if not st.stragglers.is_empty():
			break
	bc._sync_all_pieces()
	for h: Vector2i in st.terrain.keys():
		bc.board.set_terrain(h, str(st.terrain[h]))
	bc._refresh_highlights()
	bc._refresh_hud()
	_try_open_any_preview(bc)


func _play_to_end(bc: BattleController) -> void:
	var bot: Script = load("res://core_sim/ai/player_bot.gd") if ResourceLoader.exists("res://core_sim/ai/player_bot.gd") else null
	for _r: int in 16:
		if bc.sim.is_over():
			break
		if bot != null and bot.has_method(&"play_phase"):
			bot.call(&"play_phase", bc.sim, &"careful")
		if bc.sim.is_over():
			break
		bc.sim.end_player_phase()
	bc._sync_all_pieces()
	bc._refresh_hud()


func _wait_frames(n: int) -> void:
	for _i: int in n:
		await get_tree().process_frame


func _save_shot() -> void:
	var dir: String = out_path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(dir)
	var img: Image = get_viewport().get_texture().get_image()
	var err: Error = img.save_png(out_path)
	if err == OK:
		print("[screenshot] saved: ", out_path)
	else:
		push_error("[screenshot] failed (%d): %s" % [err, out_path])
