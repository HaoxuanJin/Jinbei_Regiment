extends Node
## 截图工具（非 headless 运行）：
##   Godot --path . res://tools/screenshot.tscn -- --out <path> [--scene title|battle] [--mode overview|select|preview|dice|settlement] [--seed 193909] [--steps 0]

var out_path: String = "screenshot.png"
var scene_kind: String = "battle"
var mode: String = "overview"
var seed_val: int = 193909
var steps: int = 0


func _ready() -> void:
	_parse_args()
	DisplayServer.window_set_size(Vector2i(1600, 900))
	ViewSettings.anim_speed = 4.0
	if scene_kind == "title":
		var ts: PackedScene = load("res://scenes/title.tscn")
		var inst: Node = ts.instantiate()
		add_child(inst)
		await _wait_frames(12)
		_save_shot()
		get_tree().quit()
		return
	var bs: PackedScene = load("res://scenes/battle.tscn")
	var bc: BattleController = bs.instantiate()
	bc.seed_value = seed_val
	add_child(bc)
	await _wait_frames(10)
	if not bc.preview_mode:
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
			"--steps":
				if i + 1 < args.size():
					steps = int(args[i + 1])
					i += 1
		i += 1


func _apply_mode(bc: BattleController) -> void:
	var state: BattleState = bc.sim.get_state()
	var pids: Array[StringName] = bc.sim.get_unit_ids(&"player")
	if steps > 0:
		for _s: int in steps:
			if bc.sim.is_over():
				break
			if ResourceLoader.exists("res://core_sim/ai/player_bot.gd"):
				var bot: Script = load("res://core_sim/ai/player_bot.gd")
				if bot != null and bot.has_method(&"play_phase"):
					bot.call(&"play_phase", bc.sim, &"careful")
			bc.sim.end_player_phase()
		bc._sync_all_pieces()
		for h: Vector2i in state.terrain.keys():
			bc.board.set_terrain(h, String(state.terrain[h]))
		bc.board.set_extraction_open(state.extraction_open)
		bc._refresh_highlights()
		bc._refresh_hud()
	match mode:
		"select":
			if not pids.is_empty():
				bc.select_unit(pids[0])
		"preview":
			# 若首回合车队尚未驶入伏击射程，先推进 1 回合让车队沿公路开到阵前
			if not _try_open_any_preview(bc):
				bc.sim.end_player_phase()
				bc._sync_all_pieces()
				bc._refresh_hud()
				_try_open_any_preview(bc)
		"dice":
			bc.hud.dice_tray.roll(6, 5, 4.0)
			await bc.hud.dice_tray.roll_finished
			bc.hud.dice_tray.set_result_text("6+5 +2 = 13  【大成功】", Color(1.0, 0.28, 0.2))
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
		"drag":
			_play_until_drag(bc)


func _play_until_drag(bc: BattleController) -> void:
	var bot: Script = load("res://core_sim/ai/player_bot.gd") if ResourceLoader.exists("res://core_sim/ai/player_bot.gd") else null
	for _r: int in 10:
		if bc.sim.is_over():
			break
		if bot != null and bot.has_method(&"play_phase"):
			bot.call(&"play_phase", bc.sim, &"careful")
		var st: BattleState = bc.sim.get_state()
		var found_drag: StringName = &""
		for u: UnitState in st.active_units(&"player"):
			if u.is_dragging():
				found_drag = u.id
				break
		if found_drag != &"":
			bc._sync_all_pieces()
			for h: Vector2i in st.terrain.keys():
				bc.board.set_terrain(h, String(st.terrain[h]))
			bc.board.set_extraction_open(st.extraction_open)
			bc.select_unit(found_drag)
			return
		bc.sim.end_player_phase()
	bc._sync_all_pieces()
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


func _try_open_any_preview(bc: BattleController) -> bool:
	for uid: StringName in bc.sim.get_unit_ids(&"player"):
		bc.select_unit(uid)
		for entry: Dictionary in bc.legal_orders:
			var oid: StringName = StringName(entry.get("order", &""))
			if oid in [&"ambush", &"volley", &"mg_suppress", &"feint", &"melee"]:
				var tids: Array = entry.get("target_ids", [])
				if not tids.is_empty():
					bc._on_order_selected(oid)
					bc._open_attack_preview(uid, oid, tids[0])
					return true
	return false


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
