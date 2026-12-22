extends TestCase
## 寻路、ZOC、视线单元测试。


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
	var sim: BattleSim = BattleSim.create(lv, ctx, 42)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	return sim


func test_road_cost_and_impassable() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLLLLLL",
		"RRRRRRRR",
		"LLWBBLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var sim: BattleSim = _make_sim(rows, [], [[0, 2]])
	var reach: Dictionary = sim.get_reachable(&"p1")
	# 步兵连 MP=4，沿公路每格 0.5 → 最远可到 col 7（距离 7，消耗 3.5）
	var far_road: Vector2i = HexUtil.offset_to_axial(Vector2i(7, 2))
	assert_has(reach, far_road, "along road 7 hexes reachable")
	assert_near(float(reach[far_road]), 3.5, 1e-5, "road cost 3.5")
	# W 和 B 不可通行
	assert_false(reach.has(HexUtil.offset_to_axial(Vector2i(2, 3))), "W impassable")
	assert_false(reach.has(HexUtil.offset_to_axial(Vector2i(3, 3))), "B impassable")


func test_zoc_stops_movement_and_forbids_zoc_to_zoc() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	# 敌人在 (3, 2)，玩家从 (1, 2) 出发
	var sim: BattleSim = _make_sim(rows, [{"id": "e1", "template": "jp_escort_squad", "at": [3, 2], "role": "escort"}], [[1, 2]])
	var reach: Dictionary = sim.get_reachable(&"p1")
	var zoc_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(2, 2))
	assert_has(reach, zoc_hex, "can enter ZOC hex (2,2)")
	# (2,2) 是敌 ZOC，进入后必须停下；(4,2) 虽直线距 3 但不能穿敌格，测试从 ZOC (2,2) 出发不能直接进另一 ZOC (3,1)/(3,3)
	var evs: Array[Dictionary] = sim.execute({"type": "move", "unit": &"p1", "to": zoc_hex})
	assert_eq(str(evs[0]["type"]), "unit_moved", "moved into ZOC")
	var reach2: Dictionary = sim.get_reachable(&"p1")
	# (2,2) 的相邻格中，(2,1) 与 (3,2) 是否相邻？检查所有同时相邻 (2,2) 与 (3,2) 的格
	var e_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(3, 2))
	for n: Vector2i in HexUtil.neighbors(zoc_hex):
		if n != e_hex and HexUtil.distance(n, e_hex) == 1:
			# 直接从 ZOC 进 ZOC 应被禁止（除非经非 ZOC 格绕行）
			var sr: Dictionary = Pathfinder.search(sim.get_state(), sim.get_unit(&"p1"))
			if sr["cost"].has(n):
				var path: Array[Vector2i] = Pathfinder.build_path(sr, zoc_hex, n)
				assert_gt(float(path.size()), 2.0, "cannot step directly ZOC->ZOC to %s" % str(n))
	# 可以退回非 ZOC 格 (1,2)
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
	# 高地 (0,5) 越过 S (3,5) 看 (5,5)
	var ha: Vector2i = HexUtil.offset_to_axial(Vector2i(0, 5))
	var hb: Vector2i = HexUtil.offset_to_axial(Vector2i(5, 5))
	assert_true(sim.has_los(ha, hb), "high ground sees over S")
	# 高地仍不能看穿炮楼 B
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
