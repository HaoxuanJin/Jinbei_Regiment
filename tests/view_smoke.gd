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
	_test_m28_layout_and_tooltips()
	_test_settings_and_templates()
	_test_battle_controller_replay()
	if _fails.is_empty():
		print("=== VIEW SMOKE PASS ===")
		get_tree().quit(0)
	else:
		printerr("=== VIEW SMOKE FAILED (%d) ===" % _fails.size())
		get_tree().quit(1)


func _test_m28_layout_and_tooltips() -> void:
	_chk(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/title.tscn", "main_scene is title.tscn")
	var hud: BattleHUD = BattleHUD.new()
	add_child(hud)
	_chk(hud.order_bar is HBoxContainer, "M2.8 order_bar is horizontal HBoxContainer at bottom")
	_chk(hud.unit_tabs is VBoxContainer, "M2.8 unit_tabs is vertical VBoxContainer on right edge")
	_chk(hud.skill_frame != null, "M2.8 opaque skill_frame wraps bottom skill bar")
	var sf_sb: StyleBox = hud.skill_frame.get_theme_stylebox("panel")
	_chk(sf_sb is StyleBoxFlat and (sf_sb as StyleBoxFlat).bg_color.a >= 0.96, "M2.8 skill_frame is opaque steel (alpha >= 0.96)")
	remove_child(hud)
	hud.free()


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
		s.execute({"type": "move", "unit": &"e1", "to": HexUtil.offset_to_axial(Vector2i(3, 2))})

	bc._clear_pieces()
	bc.level_data = lv
	bc.sim = sim
	bc._build_from_state(sim.get_state())
	bc._skip_requested = true

	# 1) 掘壕 -> 警戒 + 正向防御 +N 与全局悬浮介绍窗检查
	for ev: Dictionary in sim.execute({"type": "entrench", "unit": &"p1"}):
		bc._play_one_event(ev)
	for ev: Dictionary in sim.execute({"type": "overwatch", "unit": &"p1"}):
		bc._play_one_event(ev)
	_chk(sim.get_state().get_unit(&"p1").entrenched and sim.get_state().get_unit(&"p1").overwatch, "entrench -> overwatch succeeded")
	bc.select_unit(&"p1")
	_chk(bc.hud.unit_card._cover_lb.text.contains("防御+") and not bc.hud.unit_card._cover_lb.text.contains("掩护-"), "UnitCard uses positive +N defense wording")
	bc._on_order_hovered(&"volley", Vector2(400, 700))
	_chk(bc.hud.hover_panel.visible and bc.hud.hover_lb.text.contains("射程 1 格"), "Order hover tooltip shows range/desc")
	bc._on_unit_tab_hovered(&"p1", Vector2(1200, 300))
	_chk(bc.hud.hover_lb.text.contains("防御 +") and bc.hud.hover_lb.text.contains("散兵坑防御+1"), "Friendly unit hover shows +N defense & entrench")
	var terr_tip: String = bc._build_terrain_hover_bubble(HexUtil.offset_to_axial(Vector2i(2, 2)))
	_chk(terr_tip.contains("防御 +") and not terr_tip.contains("掩护 -"), "Terrain hover uses positive +N defense")
	# M2.9 放大头顶兵牌随相机距离动态缩放 [1.05, 1.75] + 多排动态排版校验
	bc.cam_rig.set_view(bc.board.board_center(), 0.0, 42.0, 12.0, true)
	bc.hud.plate_layer.update_plates(bc.cam_rig.camera, sim.get_state(), bc.unit_pieces, bc.board, &"p1")
	if bc.hud.plate_layer._unit_plates.has(&"p1"):
		var pl: Control = bc.hud.plate_layer._unit_plates[&"p1"]
		var sc: float = float(pl.get_meta("last_scale", 1.0))
		_chk(sc >= 1.05 and sc <= 1.75, "UnitPlateLayer M2.9 enlarged zoom scale within [1.05, 1.75]")
		var pb: PipBadgeBar = pl.get_meta("pip_bar")
		_chk(pb.row_count() == 2 and pb.effective_columns() == 3, "5-step PipBadgeBar wraps to 2 rows (3+2)")
	var pb_big: PipBadgeBar = PipBadgeBar.new()
	var steps8: Array = []
	for _i8: int in 8:
		steps8.append({"kind": &"inf", "state": &"active"})
	pb_big.set_steps(steps8, &"player", 14.0, false, -1)
	_chk(pb_big.row_count() == 2 and pb_big.effective_columns() == 4, "8-step PipBadgeBar wraps to 2 rows (4+4)")
	var steps10: Array = []
	for _i10: int in 10:
		steps10.append({"kind": &"inf", "state": &"active"})
	pb_big.set_steps(steps10, &"player", 14.0, false, -1)
	_chk(pb_big.row_count() == 3 and pb_big.effective_columns() == 4, "10-step PipBadgeBar wraps to 3 rows")
	pb_big.free()
	# M2.9 UoC2 图形化战果预测卡检查（战前➜战后兵牌 + 顶损兵比 + 突出百分比）
	var pv_mg: AttackPreview = sim.preview_attack(&"p1", &"mg_suppress", &"e1")
	bc.hud.preview_panel.show_preview_vs("机枪火力覆盖", sim.get_state().get_unit(&"p1"), sim.get_state().get_unit(&"e1"), pv_mg)
	_chk(bc.hud.preview_panel._loss_ratio_lb.text.contains(":"), "CombatPreviewPanel shows UoC2 loss ratio")
	_chk(bc.hud.preview_panel._retreat_pct_lb.text.ends_with("%") and bc.hud.preview_panel._bugle_pct_lb.text.ends_with("%"), "CombatPreviewPanel shows prominent probability cards")
	_chk(bc.hud.preview_panel._def_before_pips.steps.size() == bc.hud.preview_panel._def_after_pips.steps.size(), "CombatPreviewPanel renders before->after pip comparison")
	bc.hud.preview_panel.hide_preview()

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
	bc.hud.settlement.visible = false

	# 5) M2.8 试玩反馈 4 项回归：开局简报弹窗 / ESC 开关设置菜单 / 保存并返回恢复控制 / 返回主标题信号
	bc.start_battle(4242, true)
	_chk(bc.hud.briefing_modal != null and bc.hud.briefing_modal.visible, "start_battle(deploy) auto-opens BriefingModal")
	_chk(bc._is_modal_open(), "BriefingModal counted as open modal")
	bc.handle_escape()
	_chk(not bc.hud.briefing_modal.visible, "ESC closes BriefingModal")
	bc.handle_escape()
	_chk(bc.hud.settings_modal.visible and bc._is_modal_open(), "ESC opens SettingsModal when idle")
	bc._process(0.016)
	_chk(not bc.cam_rig.input_enabled, "camera disabled while SettingsModal open")
	bc.hud.settings_modal._on_save()
	_chk(not bc.hud.settings_modal.visible, "SettingsModal save closes modal")
	bc._process(0.016)
	_chk(bc.cam_rig.input_enabled, "camera restored after SettingsModal save")
	_chk(bc.hud.settings_modal.show_battle_actions, "SettingsModal enables battle actions in battle")
	_chk(bc.hud.settings_modal.title_requested.get_connections().size() >= 1, "SettingsModal title_requested connected to BattleHUD")
	_chk(bc.hud.settings_modal.restart_requested.get_connections().size() >= 1, "SettingsModal restart_requested connected to BattleHUD")

	remove_child(bc)
	bc.free()
