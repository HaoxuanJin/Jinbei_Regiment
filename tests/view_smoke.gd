extends Node
## Headless 视图层端到端事件回放烟雾测试（运行方式：godot --headless --path . res://tests/view_smoke.tscn）。
## 因需要 [autoload] ViewSettings，以 Scene 方式运行并在 _ready 末尾自动 quit(0/1)。

var _fails: Array[String] = []


func _chk(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		printerr("  [FAIL] " + msg)
	else:
		print("  [PASS] " + msg)


func _ready() -> void:
	print("=== View Smoke Test (Headless) ===")
	_test_hud_push_log_and_alert()
	_test_settings_and_templates()
	_test_battle_controller_replay()
	if _fails.is_empty():
		print("=== VIEW SMOKE PASS ===")
		get_tree().quit(0)
	else:
		printerr("=== VIEW SMOKE FAILED (%d) ===" % _fails.size())
		get_tree().quit(1)


func _test_hud_push_log_and_alert() -> void:
	var hud: BattleHUD = BattleHUD.new()
	add_child(hud)
	for i: int in 20:
		hud.push_log("[color=#f2bf52]战报第 %d 条[/color]" % i)
	_chk(hud.toast_box.get_child_count() <= 2, "BattleHUD.push_log 20x caps toast_box <= 2 without infinite loop")
	_chk(hud.log_rt.get_parsed_text().contains("战报第 19 条"), "BattleHUD.log_rt contains latest entry")
	hud.set_alert(0, [4, 8, 12])
	_chk(not hud.alert_lb.text.contains("/6"), "alert label does not hardcode /6")
	hud.set_alert(5)
	_chk(hud.alert_lb.text.contains("8"), "alert 5 shows next threshold 8")
	hud.set_alert(12)
	_chk(hud.alert_lb.text.contains("满档"), "alert 12 shows max tier")
	remove_child(hud)
	hud.free()


func _test_settings_and_templates() -> void:
	var orig_speed: float = ViewSettings.anim_speed
	ViewSettings.anim_speed = 0.0
	ViewSettings.apply()
	_chk(ViewSettings.anim_speed >= 0.5, "ViewSettings.anim_speed clamped >= 0.5")
	ViewSettings.anim_speed = 99.0
	ViewSettings.apply()
	_chk(ViewSettings.anim_speed <= 4.0, "ViewSettings.anim_speed clamped <= 4.0")
	var modal: SettingsModal = SettingsModal.new()
	modal.visible = false
	add_child(modal)
	ViewSettings.anim_speed = 2.0
	ViewSettings.apply()
	modal.visible = true
	_chk(modal._speed.get_selected_id() == 2, "SettingsModal synced 2x speed on open")
	remove_child(modal)
	modal.free()
	ViewSettings.anim_speed = orig_speed
	ViewSettings.apply()
	for tpl: StringName in [&"jp_truck_gun", &"jp_truck_supply", &"jp_sidecar", &"jp_blockhouse", &"jp_escort_squad", &"jp_motor_squad"]:
		_chk(UiTheme.THUMB_SLUGS.has(tpl), "UiTheme.THUMB_SLUGS has %s" % String(tpl))


func _test_battle_controller_replay() -> void:
	var bc: BattleController = BattleController.new()
	ViewSettings.start_in_deployment = false
	add_child(bc)
	_chk(bc.sim != null and bc.hud != null and bc.board != null, "BattleController initialized")

	var rows: Array[String] = [
		"LLLLLLLL", "LLLLLLLL", "LLLLLLLL", "LLLLLLLL", "LLLLLLLL", "LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 2], [2, 3]],
		"extraction": [[0, 0]],
		"enemies": [
			{"id": "e1", "template": "jp_escort_squad", "at": [5, 2], "role": "escort", "strength": 1},
		],
		"convoy_route": [],
		"loot": [
			{"item": "field_map", "at": [2, 2]},
			{"item": "type92_gun", "at": [2, 3]},
		],
		"objectives": [{"id": "primary_test", "kind": "primary", "label": "测试目标", "target": "e1"}],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 100, 0, 6, {}, ["inf", "inf", "mg", "inf", "inf"]))
	ctx.units.append(UnitLoadout.make("p2", "二连", "inf_company", 100, 0, 6, {}, ["inf", "inf", "eng", "inf", "inf"]))
	var sim: BattleSim = BattleSim.create(lv, ctx, 4242, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(s: BattleSim) -> void:
		s.execute({"type": "move", "unit": &"e1", "to": HexUtil.offset_to_axial(Vector2i(4, 2))})

	bc._clear_pieces()
	bc.level_data = lv
	bc.sim = sim
	bc._build_from_state(sim.get_state())
	bc._skip_requested = true

	# 1) 掘壕 -> 警戒
	for ev: Dictionary in sim.execute({"type": "entrench", "unit": &"p1"}):
		bc._play_one_event(ev)
	for ev: Dictionary in sim.execute({"type": "overwatch", "unit": &"p1"}):
		bc._play_one_event(ev)
	_chk(sim.get_state().get_unit(&"p1").entrenched and sim.get_state().get_unit(&"p1").overwatch, "entrench -> overwatch succeeded")

	# 2) 重型战利品拖拽 + 轻型战利品不留地面无黄绳
	var heavy_id: StringName = &""
	var light_id: StringName = &""
	for aid: Variant in sim.get_state().assets.keys():
		var ad: Dictionary = sim.get_state().assets[aid]
		if bool(ad.get("heavy", false)):
			heavy_id = StringName(str(aid))
		else:
			light_id = StringName(str(aid))
	_chk(heavy_id != &"" and light_id != &"", "fixture spawned both heavy and light assets")
	for ev: Dictionary in sim.execute({"type": "drag_attach", "unit": &"p2", "asset": heavy_id}):
		bc._play_one_event(ev)
	bc._sync_all_pieces()
	_chk(bc.drag_lines.has(heavy_id), "heavy asset has drag line")
	var light_a: Dictionary = sim.get_state().get_asset(light_id)
	light_a["status"] = &"carried"
	light_a["carried_by"] = &"p2"
	bc._sync_all_pieces()
	_chk(not bc.drag_lines.has(light_id), "light asset has no drag line")
	if bc.asset_pieces.has(light_id):
		_chk(not (bc.asset_pieces[light_id] as Piece).visible, "light asset hidden when carried")

	# 3) 结束回合 -> 警戒拦截（overwatch_fired 先于 attack_resolved）
	var evs_end: Array[Dictionary] = sim.end_player_phase()
	var idx_ow: int = -1
	var idx_atk: int = -1
	for i: int in evs_end.size():
		var tp: String = str(evs_end[i].get("type", ""))
		if tp == "overwatch_fired" and idx_ow < 0:
			idx_ow = i
		elif tp == "attack_resolved" and idx_atk < 0:
			idx_atk = i
	_chk(idx_ow >= 0 and idx_atk >= 0 and idx_ow < idx_atk, "overwatch_fired emitted before attack_resolved")
	for ev: Dictionary in evs_end:
		bc._play_one_event(ev)

	# 4) 失散兵自动归建 + 结算模态框屏蔽相机
	bc._play_one_event({"type": "straggler_rallied", "unit": &"", "hex": HexUtil.offset_to_axial(Vector2i(1, 1))})
	_chk(bc.hud.log_rt.get_parsed_text().contains("失散人员自行归建"), "straggler auto-rally friendly subject")
	bc._play_one_event({"type": "unit_extracted", "unit": &"p1"})
	bc._play_one_event({"type": "battle_ended", "result": "victory"})
	var rep: BattleSettlementReport = sim.build_settlement_report()
	bc.hud.settlement.show_report(rep, {}, "", {})
	_chk(bc.hud.settlement.visible and bc._is_modal_open(), "settlement modal open detected")
	bc._process(0.016)
	_chk(not bc.cam_rig.input_enabled, "camera input disabled while modal open")

	remove_child(bc)
	bc.free()
