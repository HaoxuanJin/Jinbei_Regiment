extends TestCase
## M1.5 拖拽限制（上限 4 AP）、残骸堵路、轻型拾取、撤离开放与全军撤离、车队出图失败单元测试。


func _sim_for_drag() -> BattleSim:
	var rows: Array = [
		"LLLLLLLL",
		"LLLLLLLL",
		"RRRRRRRR",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[0, 0], [1, 1], [2, 1]],
		"extraction": [[0, 0], [1, 0]],
		"enemies": [
			{"id": "truck_gun", "template": "jp_truck_gun", "at": [1, 2], "role": "convoy", "strength": 1, "facing": 0},
		],
		"convoy_route": [[0, 2], [1, 2], [2, 2], [3, 2], [4, 2], [5, 2], [6, 2], [7, 2]],
		"loot": [{"item": "medicine", "at": [1, 0]}],
		"objectives": [
			{"id": "capture_gun", "kind": "primary", "label": "夺炮", "source": "truck_gun", "asset": "type92_gun", "count": 1},
		],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("inf", "一连", "inf_company", 80, 0, 6))
	ctx.units.append(UnitLoadout.make("sw", "大刀连", "sword_company", 70, 0, 4))
	ctx.units.append(UnitLoadout.make("mg", "机枪排", "mg_platoon", 30, 0, 8))
	var sim: BattleSim = BattleSim.create(lv, ctx, 19, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	return sim


func test_drag_rules_light_pickup_and_extraction_flow() -> void:
	var sim: BattleSim = _sim_for_drag()
	var rej_ext: Array[Dictionary] = sim.execute({"type": "extract", "unit": &"inf"})
	assert_eq(str(rej_ext[0]["type"]), "command_rejected", "cannot extract before primary done")
	var med_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(1, 0))
	var mv_evs: Array[Dictionary] = sim.execute({"type": "move", "unit": &"inf", "to": med_hex})
	var picked: bool = false
	for e: Dictionary in mv_evs:
		if str(e["type"]) == "loot_picked" and str(e["item"]) == "medicine":
			picked = true
	assert_true(picked, "auto picked light loot")
	# 击毁炮车生成九二式步兵炮 + 残骸
	var gun_id: StringName = &""
	var wreck_spawned: bool = false
	var evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"sw", "order": &"melee", "target": &"truck_gun"})
	for e2: Dictionary in evs:
		if str(e2["type"]) == "asset_spawned" and str(e2["kind"]) == "type92_gun":
			gun_id = e2["asset"]
		if str(e2["type"]) == "wreck_spawned":
			wreck_spawned = true
	assert_ne(gun_id, &"", "type92_gun spawned")
	assert_true(wreck_spawned, "truck wreck spawned")
	assert_true(sim.get_state().has_wreck(HexUtil.offset_to_axial(Vector2i(1, 2))), "wreck recorded on state")
	# 大刀连与机枪排不可拖拽
	assert_eq(str(sim.execute({"type": "drag_attach", "unit": &"sw", "asset": gun_id})[0]["type"]), "command_rejected", "sword cannot drag")
	assert_eq(str(sim.execute({"type": "drag_attach", "unit": &"mg", "asset": gun_id})[0]["type"]), "command_rejected", "mg cannot drag")
	# 步兵连移动到炮车相邻并挂钩拖拽 -> AP 上限降为 4.0
	sim.end_player_phase()
	var inf: UnitState = sim.get_unit(&"inf")
	sim.execute({"type": "move", "unit": &"inf", "to": HexUtil.offset_to_axial(Vector2i(1, 2))})
	var att: Array[Dictionary] = sim.execute({"type": "drag_attach", "unit": &"inf", "asset": gun_id})
	assert_eq(str(att[0]["type"]), "drag_started", "infantry attached gun")
	assert_near(inf.effective_max_ap(), 4.0, 1e-5, "dragging caps max_ap to 4.0")
	sim.end_player_phase()
	assert_near(inf.ap, 4.0, 1e-5, "next round AP starts at 4.0 while dragging")
	# 拖回撤离区 (1,0) 并撤离（2 AP 移动 + 2 AP 撤离 = 4 AP 一回合完成！）
	var mv_back: Array[Dictionary] = sim.execute({"type": "move", "unit": &"inf", "to": HexUtil.offset_to_axial(Vector2i(1, 0))})
	assert_eq(str(mv_back[0]["type"]), "unit_moved", "moved while dragging")
	assert_eq(sim.get_state().assets[gun_id]["hex"], inf.hex, "asset followed unit")
	var ext: Array[Dictionary] = sim.execute({"type": "extract", "unit": &"inf"})
	var opened: bool = false
	for e3: Dictionary in ext:
		if str(e3["type"]) == "extraction_opened":
			opened = true
	assert_true(opened, "extraction opened after gun extracted")
	assert_eq(sim.get_state().objective_state(&"capture_gun"), &"completed", "primary completed")
	var wd: Array[Dictionary] = sim.execute({"type": "withdraw_all"})
	assert_true(sim.is_over(), "battle over after withdraw_all")
	assert_eq(sim.get_state().result, &"victory", "victory result")
	var enc_count: int = 0
	for e4: Dictionary in wd:
		if str(e4["type"]) == "unit_encircled":
			enc_count += 1
	assert_eq(enc_count, 2, "2 units outside extraction encircled")


func test_convoy_exit_fails_primary_and_opens_extraction() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLLLLLL",
		"RRRRRRRR",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[0, 0]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "truck_gun", "template": "jp_truck_gun", "at": [7, 2], "role": "convoy", "facing": 0}],
		"convoy_route": [[6, 2], [7, 2]],
		"loot": [],
		"objectives": [{"id": "capture_gun", "kind": "primary", "label": "夺炮", "source": "truck_gun", "asset": "type92_gun", "count": 1}],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("inf", "一连", "inf_company", 80))
	var sim: BattleSim = BattleSim.create(lv, ctx, 5, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(s: BattleSim) -> void:
		var exit_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(8, 2))
		s.execute({"type": "move", "unit": &"truck_gun", "to": exit_hex})
	var evs: Array[Dictionary] = sim.end_player_phase()
	var exited: bool = false
	var opened: bool = false
	for e: Dictionary in evs:
		if str(e["type"]) == "unit_exited" and e["unit"] == &"truck_gun":
			exited = true
		if str(e["type"]) == "extraction_opened":
			opened = true
	assert_true(exited, "convoy exited east edge")
	assert_true(opened, "extraction opened on primary failure")
	assert_eq(sim.get_state().objective_state(&"capture_gun"), &"failed", "primary failed")
	sim.execute({"type": "extract", "unit": &"inf"})
	assert_true(sim.is_over(), "battle over after player extracts")
	assert_eq(sim.get_state().result, &"defeat", "defeat when primary failed and no secondary")
