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
	ModelLibrary.clear_cache()
	Sfx.reset()
	await get_tree().process_frame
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

	# 4b) M3.2 土造地雷 3D 渲染、部署/战斗按钮、事件回放与 HUD 计数
	_chk(BattleHUD.ORDER_NAMES.get(&"place_mine", "") == "埋雷", "BattleHUD.ORDER_NAMES has place_mine")
	_chk(AudioBank.event_sound({"type": "mine_placed"}) == &"dig", "AudioBank maps mine_placed -> dig")
	_chk(AudioBank.event_sound({"type": "mine_triggered"}) == &"explosion", "AudioBank maps mine_triggered -> explosion")
	# 4c) M3.5/M3.6 深秋明朗晴空 + 贴地六角网格 + 侵蚀黄土高差/车辙/生态植被 + 3-4 人步兵班组校验
	_chk(bc.board._grid_mi != null and bc.board._grid_mi.visible, "HexBoard ground-conforming hex grid visible by default")
	_chk(bool(bc.board._mat_terrain.get_shader_parameter("show_hex_grid")), "Terrain shader show_hex_grid synced true by default")
	bc.board.set_grid_visible(false)
	_chk(not bc.board._grid_mi.visible and not bool(bc.board._mat_terrain.get_shader_parameter("show_hex_grid")), "set_grid_visible(false) syncs _grid_mi and shader uniform")
	bc.board.set_grid_visible(true)
	# 在真实 l01_convoy_ambush 地形上验证高差层次、弯曲公路车辙、切线/UV2 与 7 层生态 MultiMesh
	var l01_board: HexBoard = HexBoard.new()
	add_child(l01_board)
	var l01_data: Dictionary = LevelLoader.load_level("res://data/levels/l01_convoy_ambush.json")
	l01_board.build(l01_data["terrain"], [])
	var h_high: float = l01_board.top_y(HexLayout.offset_to_axial(12, 6))   # B (炮楼高地)
	var h_loess: float = l01_board.top_y(HexLayout.offset_to_axial(4, 1))   # L (黄土塬)
	var h_road: float = l01_board.top_y(HexLayout.offset_to_axial(4, 6))    # R (公路)
	var h_gully: float = l01_board.top_y(HexLayout.offset_to_axial(5, 3))   # G (冲沟)
	var h_cliff: float = l01_board.top_y(HexLayout.offset_to_axial(3, 0))   # W (陡崖/河谷)
	_chk(h_high > h_loess + 0.45 and h_loess > h_gully + 0.35 and h_gully > h_cliff, "Loess relief hierarchy H/B > L > G > W verified on l01")
	_chk(not l01_board._road_segments.is_empty(), "Curving road network segments built on l01")
	var road_p: Vector3 = HexLayout.axial_to_world(HexLayout.offset_to_axial(4, 6))
	_chk(l01_board.is_near_road(road_p.x, road_p.z), "is_near_road detects road centerline")
	var t_arrays: Array = (l01_board._terrain_mi.mesh as ArrayMesh).surface_get_arrays(0)
	var uv2_arr: PackedVector2Array = t_arrays[Mesh.ARRAY_TEX_UV2] as PackedVector2Array
	_chk(uv2_arr != null and uv2_arr.size() > 0, "Terrain mesh exports UV2 road coordinates")
	var bad_uv2: int = 0
	for uv2_v: Vector2 in uv2_arr:
		if uv2_v.x < 0.0 or uv2_v.x > 2.01:
			bad_uv2 += 1
	_chk(bad_uv2 == 0, "Road UV2.x strictly non-negative and continuous (zero phantom road tris)")
	_chk(t_arrays[Mesh.ARRAY_TANGENT] != null and (t_arrays[Mesh.ARRAY_TANGENT] as PackedFloat32Array).size() > 0, "Terrain mesh exports analytic tangents")
	_chk(l01_board._foliage._mm_sorghum != null and l01_board._foliage._mm_shrubs != null and l01_board._foliage._mm_canopies != null and l01_board._foliage._mm_rocks != null, "FoliageLayer spawns sorghum, dry shrubs, autumn canopies, and scree rocks")
	var canopy_mat: ShaderMaterial = l01_board._foliage._mm_canopies.material_override as ShaderMaterial
	_chk(canopy_mat != null and canopy_mat.shader != null and canopy_mat.shader.code.contains("local_wind") and canopy_mat.shader.code.contains("sway_base_offset"), "Wind foliage shader uses cohesive world wind and non-shearing canopy sway")
	l01_board.set_terrain(HexLayout.offset_to_axial(4, 6), "R_BROKEN")
	l01_board.set_terrain(HexLayout.offset_to_axial(5, 0), "S_BURNT")
	_chk(l01_board.code_at(HexLayout.offset_to_axial(4, 6)) == "R_BROKEN" and l01_board.code_at(HexLayout.offset_to_axial(5, 0)) == "S_BURNT", "Dynamic set_terrain R_BROKEN & S_BURNT rebuilds cleanly")
	for extra_lvl: String in ["l02_night_depot", "l03_counter_sweep"]:
		var edata: Dictionary = LevelLoader.load_level("res://data/levels/%s.json" % extra_lvl)
		l01_board.build(edata["terrain"], [])
		_chk(l01_board._terrain_mi != null and not l01_board._road_segments.is_empty(), "%s terrain and curving road build cleanly" % extra_lvl)
	remove_child(l01_board)
	l01_board.free()
	if bc.unit_pieces.has(&"p1"):
		var p1_piece: Piece = bc.unit_pieces[&"p1"]
		_chk(p1_piece.is_squad and p1_piece._squad_nodes.size() == 4, "5-step infantry squad capped at 4 realistic soldiers")
		p1_piece.sync_steps([{"kind": &"inf", "state": &"active"}, {"kind": &"inf", "state": &"suppressed"}], false)
		_chk(p1_piece._squad_nodes.size() == 2, "squad soldier count tracks surviving steps dynamically")
		_chk(p1_piece._squad_nodes[1].scale.y < 0.75, "suppressed soldier lowers into crouch posture")
		p1_piece.sync_steps([{"kind": &"inf", "state": &"suppressed"}, {"kind": &"inf", "state": &"suppressed"}], true)
		_chk(p1_piece._squad_nodes[0].scale.y < 0.75 and p1_piece._squad_nodes[1].scale.y < 0.75, "pinned squad crouches all soldiers")
	var u_mine: UnitState = sim.get_state().get_unit(&"p1")
	if u_mine != null:
		u_mine.mines_left = ["stone_mine"]
		u_mine.ap = 6.0
		u_mine.pinned = false
		u_mine.overwatch = false
		bc.select_unit(&"p1")
		_chk(bc.hud.unit_card._ammo_lb.text.contains("雷×1"), "UnitCard displays mine count badge")
		_chk(bc._build_friendly_hover_bubble(u_mine).contains("携雷×1"), "Friendly hover bubble shows mine count")
		var m_hex: Vector2i = u_mine.hex
		var m_evs: Array[Dictionary] = sim.execute({"type": "place_mine", "unit": &"p1", "hex": [m_hex.x, m_hex.y]})
		for mev: Dictionary in m_evs:
			bc._play_one_event(mev)
		_chk(bc.board._mine_nodes.has(m_hex), "HexBoard renders 3D mine node after mine_placed")
		_chk(bc.hud.log_rt.get_parsed_text().contains("埋设地雷"), "mine_placed logs Chinese battle message")
		_chk(bc._build_terrain_hover_bubble(m_hex).contains("土造石雷"), "Terrain hover bubble shows placed mine")
		sim.get_state().mines.erase(m_hex)
		bc._play_one_event({"type": "mine_triggered", "hex": m_hex, "target": &"e1", "kind": "stone_mine", "kills": 1, "suppressions": 2})
		_chk(not bc.board._mine_nodes.has(m_hex), "HexBoard removes 3D mine node after mine_triggered")
		_chk(bc.hud.log_rt.get_parsed_text().contains("地雷引爆"), "mine_triggered logs Chinese battle message")

	# 5) M2.8 试玩反馈 4 项回归：开局简报弹窗 / ESC 开关设置菜单 / 保存并返回恢复控制 / 返回主标题信号
	bc.start_battle(4242, true)
	var dep_u0: UnitState = bc.sim.get_state().get_unit(bc.selected_unit)
	if dep_u0 != null:
		dep_u0.mines_left = ["stone_mine"]
		bc.select_unit(dep_u0.id)
		_chk(bc.hud.btn_deploy_mine.visible and bc.hud.btn_deploy_mine.text.contains("埋雷×1"), "Deployment bar shows place_mine button for unit carrying mines")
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

	# 6) M3.4 晋西北根据地整备枢纽（BaseHubController）无头冒烟回归
	ViewSettings.start_new_campaign(193909)
	var hub: BaseHubController = BaseHubController.new()
	add_child(hub)
	_chk(hub.state != null and hub.state.turn_xun == 1, "BaseHub initialized CampaignState xun 1")
	_chk(hub._nav_buttons.size() == 7, "BaseHub renders all 7 facility tabs (4 M3 + 3 M4)")
	for tab: String in ["hq_cave", "drill_ground", "arsenal", "hospital", "academy"]:
		hub.active_tab = tab
		hub._refresh_all()
	# 回归校验：操练场 accessories 装配按钮 + 军械库 Lv2 门禁 + 野战医院用药补员 + 中文设施描述
	hub.active_tab = "drill_ground"
	hub._refresh_all()
	var dg_texts: String = _collect_texts(hub._content_box)
	_chk(dg_texts.contains("装配") and dg_texts.contains("土造石雷"), "Drill Ground renders accessory/mine equip buttons")
	_chk(dg_texts.contains("调["), "Drill Ground renders specialist transfer buttons")
	hub.active_tab = "arsenal"
	hub._refresh_all()
	var ar_texts: String = _collect_texts(hub._content_box)
	_chk(ar_texts.contains("需工坊 Lv2"), "Arsenal gates Lv2 recipes at Lv1")
	_chk(ar_texts.contains("不可拆解"), "Arsenal guards non-dismantlable items")
	hub.active_tab = "hospital"
	hub._refresh_all()
	var hp_texts: String = _collect_texts(hub._content_box)
	_chk(hp_texts.contains("用药补员"), "Hospital renders medicine-assisted reinforce button")
	hub.active_tab = "hq_cave"
	hub._refresh_all()
	var hq_texts: String = _collect_texts(hub._content_box)
	_chk(hq_texts.contains("最多 4 支连队"), "BaseHub renders facility level desc from levels[lv].desc")
	_chk(hub.selected_deploy_ids.size() == 4, "BaseHub selects 4 default deploy units at Lv1")
	# M4.2/M4.3 BaseHub 教导队与团部战术卡回归
	hub.active_tab = "academy"
	hub._refresh_all()
	_chk(hub.state.facility_level("academy") == 1, "BaseHub academy unlocked Lv1")
	_chk(hub.state.equipped_cards.size() == 2, "BaseHub starts with 2 equipped HQ tactical cards")
	remove_child(hub)
	hub.free()
	ViewSettings.campaign = null

	# 7) M4.4 22x14 大地图 HexBoard 自适应网格 + TacticalMinimap 回归
	var big_lv: Dictionary = LevelLoader.load_level(LevelLoader.level_path_for_id("l04_armored_column"))
	var big_board: HexBoard = HexBoard.new()
	add_child(big_board)
	big_board.build(big_lv.get("terrain", []), [])
	_chk(big_board.has_hex(HexUtil.offset_to_axial(Vector2i(21, 13))), "l04 22x14 HexBoard builds corner (21,13)")
	var mm: TacticalMinimap = TacticalMinimap.new()
	add_child(mm)
	mm.free()
	remove_child(big_board)
	big_board.free()


func _collect_texts(n: Node) -> String:
	var out: String = ""
	if n is Label:
		out += (n as Label).text + "\n"
	elif n is Button:
		out += (n as Button).text + "\n"
	for c: Node in n.get_children():
		out += _collect_texts(c)
	return out
