extends TestCase
## M1.5 6 AP 统一池寻路（公路 0.5 / 暗沟 1.0 / 残骸堵车 / ZOC 停步不清空 AP）与视线单元测试。


func _make_sim(terrain_rows: Array, enemies: Array = [], player_pos: Array = [[2, 2]]) -> BattleSim:
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8,
		"height": 6,
		"terrain": terrain_rows,
		"player_deploy": player_pos,
		"extraction": [[0, 0]],
		"enemies": enemies,
		"convoy_route": [],
		"loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 80, 0, 6))
	var sim: BattleSim = BattleSim.create(lv, ctx, 42, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	return sim


func test_road_gully_cost_and_impassable() -> void:
	var rows: Array = [
		"GGGGGGGG",
		"LLLLLLLL",
		"RRRRRRRR",
		"LLWBBLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var sim: BattleSim = _make_sim(rows, [], [[0, 2]])
	var reach: Dictionary = sim.get_reachable(&"p1")
	# 6.0 AP 沿公路每格 0.5 -> 到 col 7（7 格 = 3.5 AP），走完剩 2.5 AP
	var far_road: Vector2i = HexUtil.offset_to_axial(Vector2i(7, 2))
	assert_has(reach, far_road, "along road 7 hexes reachable")
	assert_near(float(reach[far_road]), 3.5, 1e-5, "road cost 3.5")
	assert_false(reach.has(HexUtil.offset_to_axial(Vector2i(2, 3))), "W impassable")
	assert_false(reach.has(HexUtil.offset_to_axial(Vector2i(3, 3))), "B impassable")
	sim.execute({"type": "move", "unit": &"p1", "to": far_road})
	assert_near(sim.get_unit(&"p1").ap, 2.5, 1e-5, "remaining AP 2.5 after road move")

	# 沿暗沟 G→G 每格 1.0 AP
	var sim_g: BattleSim = _make_sim(rows, [], [[0, 0]])
	var rg: Dictionary = sim_g.get_reachable(&"p1")
	var g3: Vector2i = HexUtil.offset_to_axial(Vector2i(3, 0))
	assert_has(rg, g3, "along gully 3 hexes reachable")
	assert_near(float(rg[g3]), 3.0, 1e-5, "G->G cost 1.0 per hex")


func test_zoc_stops_without_clearing_ap_and_forbids_zoc_to_zoc() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var sim: BattleSim = _make_sim(rows, [{"id": "e1", "template": "jp_escort_squad", "at": [3, 2], "role": "escort"}], [[1, 2]])
	var zoc_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(2, 2))
	var evs: Array[Dictionary] = sim.execute({"type": "move", "unit": &"p1", "to": zoc_hex})
	assert_eq(str(evs[0]["type"]), "unit_moved", "moved into ZOC")
	# 消耗 1.0 AP，剩余 5.0 AP 不被清空，仍可开火或退离 ZOC
	assert_near(sim.get_unit(&"p1").ap, 5.0, 1e-5, "ZOC stops move without clearing remaining AP")
	var reach2: Dictionary = sim.get_reachable(&"p1")
	var e_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(3, 2))
	for n: Vector2i in HexUtil.neighbors(zoc_hex):
		if n != e_hex and HexUtil.distance(n, e_hex) == 1:
			var sr: Dictionary = Pathfinder.search(sim.get_state(), sim.get_unit(&"p1"))
			if sr["cost"].has(n):
				var path: Array[Vector2i] = Pathfinder.build_path(sr, zoc_hex, n)
				assert_gt(float(path.size()), 2.0, "cannot step directly ZOC->ZOC to %s" % str(n))
	assert_has(reach2, HexUtil.offset_to_axial(Vector2i(1, 2)), "can retreat out of ZOC")


func test_los_sorghum_high_ground_and_blockhouse() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLSLLLL",
		"LLLLLLLL",
		"LLLBLLLL",
		"LLLLLLLL",
		"HLLSLLLL",
	]
	var sim: BattleSim = _make_sim(rows, [], [[0, 1]])
	var a: Vector2i = HexUtil.offset_to_axial(Vector2i(1, 1))
	var mid_s: Vector2i = HexUtil.offset_to_axial(Vector2i(3, 1))
	var b: Vector2i = HexUtil.offset_to_axial(Vector2i(5, 1))
	assert_true(sim.has_los(a, mid_s), "can see INTO sorghum")
	assert_false(sim.has_los(a, b), "cannot see THROUGH sorghum on flat")
	var ha: Vector2i = HexUtil.offset_to_axial(Vector2i(0, 5))
	var hb: Vector2i = HexUtil.offset_to_axial(Vector2i(5, 5))
	assert_true(sim.has_los(ha, hb), "high ground sees over S")
	var rows2: Array = [
		"HLLBLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var sim2: BattleSim = _make_sim(rows2, [], [[0, 0]])
	assert_false(sim2.has_los(HexUtil.offset_to_axial(Vector2i(0, 0)), HexUtil.offset_to_axial(Vector2i(5, 0))), "B blocks even from H")
