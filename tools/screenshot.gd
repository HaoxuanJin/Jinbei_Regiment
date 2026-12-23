extends Node
## M1.5 截图工具（非 headless 运行，1600×900）：
##   Godot --path . res://tools/screenshot.tscn -- --out <path> [--scene title|battle] [--mode select|threat|path|preview|drag|settlement|settings] [--seed 193909]

var out_path: String = "screenshot.png"
var scene_kind: String = "battle"
var mode: String = "select"
var seed_val: int = 193909


func _ready() -> void:
	_parse_args()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	ViewSettings.anim_speed = 4.0
	if scene_kind == "title":
		var ts: PackedScene = load("res://scenes/title.tscn")
		add_child(ts.instantiate())
		await _wait_frames(12)
		_save_shot()
		get_tree().quit()
		return
	var bs: PackedScene = load("res://scenes/battle.tscn")
	var bc: BattleController = bs.instantiate()
	bc.seed_value = seed_val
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
		"select":
			if not pids.is_empty():
				bc.select_unit(pids[0])
		"threat":
			bc.hud.btn_threat.button_pressed = true
			bc._on_threat_toggled(true)
			var eids: Array[StringName] = bc.sim.get_unit_ids(&"enemy")
			if not eids.is_empty():
				bc.inspected_enemy = &"blockhouse" if eids.has(&"blockhouse") else eids[0]
				bc._refresh_highlights()
		"path":
			if not pids.is_empty():
				bc.select_unit(pids[0])
				var best_h: Vector2i = Vector2i(-999, -999)
				var best_c: float = 0.0
				for h: Variant in bc.reachable.keys():
					var c: float = float(bc.reachable[h])
					if c >= 2.0 and c <= 4.5 and c > best_c:
						best_c = c
						best_h = h
				if best_h != Vector2i(-999, -999):
					var path: Array[Vector2i] = bc.sim.get_move_path(pids[0], best_h)
					bc.board.show_path(path)
					bc.board.set_hover(best_h, true)
					var screen_p: Vector2 = bc.cam_rig.camera.unproject_position(bc.board.hex_top(best_h))
					bc.hud.show_hover_bubble(screen_p, bc._build_move_hover_bubble(best_h))
		"preview":
			if not _try_open_any_preview(bc):
				bc.sim.end_player_phase()
				bc._sync_all_pieces()
				bc._refresh_hud()
				_try_open_any_preview(bc)
		"drag":
			_play_mid_battle(bc)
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
		"settings":
			bc.hud.settings_modal.visible = true
		"closeup":
			# 近景特写：展示我方与敌方 Tripo 微缩模型底座贴地与朝向
			if not pids.is_empty():
				bc.select_unit(pids[0])
				var p0: Piece = bc.unit_pieces[pids[0]]
				bc.cam_rig.set_view(p0.position + Vector3(-1.4, 0.0, 0.6), -0.25, 32.0, 7.6, true)
		"closeup_blockhouse":
			if bc.unit_pieces.has(&"blockhouse"):
				var bh: Piece = bc.unit_pieces[&"blockhouse"]
				bc.cam_rig.set_view(bh.position + Vector3(-0.6, 0.2, 0.0), 0.35, 34.0, 7.8, true)
		"action":
			# 过程动画定格帧：白刃弧形刀光 + 冲锋号金色冲击波 + 警戒波纹
			if not pids.is_empty():
				var p1: Piece = bc.unit_pieces[pids[0]]
				var eids2: Array[StringName] = bc.sim.get_unit_ids(&"enemy")
				if not eids2.is_empty():
					var ep: Piece = bc.unit_pieces[eids2[0]]
					bc.cam_rig.set_view((p1.position + ep.position) * 0.5, 0.0, 38.0, 11.5, true)
					bc.fx.slash_arc(ep.position, ep.position - p1.position)
					bc.fx.bugle(ep.position, [])
					bc.fx.overwatch_sweep_wave(p1.position)
					bc.board.show_lock_reticle(ep.hex)
					await _wait_frames(4)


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


func _play_mid_battle(bc: BattleController) -> void:
	var bot: Script = load("res://core_sim/ai/player_bot.gd") if ResourceLoader.exists("res://core_sim/ai/player_bot.gd") else null
	var st: BattleState = bc.sim.get_state()
	for _r: int in 6:
		if bc.sim.is_over():
			break
		if bot != null and bot.has_method(&"play_phase"):
			bot.call(&"play_phase", bc.sim, &"careful")
		for u: UnitState in st.active_units(&"player"):
			if u.is_dragging() or u.overwatch or u.entrenched:
				bc._sync_all_pieces()
				for h: Vector2i in st.terrain.keys():
					bc.board.set_terrain(h, str(st.terrain[h]))
				bc.board.set_extraction_open(st.extraction_open)
				bc.select_unit(u.id)
				return
		bc.sim.end_player_phase()
	bc._sync_all_pieces()
	for h2: Vector2i in st.terrain.keys():
		bc.board.set_terrain(h2, str(st.terrain[h2]))
	bc._refresh_highlights()
	bc._refresh_hud()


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
