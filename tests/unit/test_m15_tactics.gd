extends TestCase
## M1.5 新增战术系统测试：警戒伏击与打断、击退与断路围歼、掘壕、破坏公路、地形破坏、纯移动撤销与查询 API。


func test_overwatch_intercept_and_feint_break() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 2]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "e1", "template": "jp_escort_squad", "at": [6, 2], "role": "escort"}],
		"convoy_route": [], "loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 80, 0, 6))
	var sim: BattleSim = BattleSim.create(lv, ctx, 21, false)
	sim.auto_write_report = false
	# 玩家架设警戒伏击（射程 3）
	var ow_evs: Array[Dictionary] = sim.execute({"type": "overwatch", "unit": &"p1"})
	assert_eq(str(ow_evs[0]["type"]), "overwatch_set", "overwatch set")
	assert_true(sim.get_unit(&"p1").overwatch, "unit.overwatch == true")
	# 敌方在敌方阶段从 (6,2) 走到 (4,2)（进入射程 2）-> 触发警戒拦截射击
	sim.enemy_ai_override = func(s: BattleSim) -> void:
		s.execute({"type": "move", "unit": &"e1", "to": HexUtil.offset_to_axial(Vector2i(4, 2))})
	var phase_evs: Array[Dictionary] = sim.end_player_phase()
	var fired: bool = false
	for e: Dictionary in phase_evs:
		if str(e["type"]) == "overwatch_fired" and e["shooter"] == &"p1":
			fired = true
	assert_true(fired, "overwatch fired on moving enemy")
	assert_false(sim.get_unit(&"p1").overwatch, "overwatch consumed after firing")

	# 佯攻可打断敌方警戒
	sim.get_unit(&"e1").overwatch = true
	var brk_evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"feint", "target": &"e1"})
	var broken: bool = false
	for e2: Dictionary in brk_evs:
		if str(e2["type"]) == "overwatch_broken" and e2["unit"] == &"e1":
			broken = true
	assert_true(broken, "feint broke enemy overwatch")
	assert_false(sim.get_unit(&"e1").overwatch, "enemy overwatch cleared")


func test_retreat_and_zoc_shatter() -> void:
	var rows: Array = [
		"WWWWWWWW",
		"WWLLWWWW",
		"WWLLWWWW",
		"WWWWWWWW",
		"WWWWWWWW",
		"WWWWWWWW",
	]
	# e1 在 (3,2)，周围被悬崖 W + 玩家 (2,2) 的 ZOC 堵死无退路 -> 强攻触发围歼 Shatter
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 2], [2, 1]],
		"extraction": [[2, 1]],
		"enemies": [{"id": "e1", "template": "jp_escort_squad", "at": [3, 2], "role": "escort", "strength": 60}],
		"convoy_route": [], "loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("sw", "大刀连", "sword_company", 70, 2, 4))
	ctx.units.append(UnitLoadout.make("inf", "一连", "inf_company", 80, 0, 6))
	var sim: BattleSim = BattleSim.create(lv, ctx, 33, false)
	sim.auto_write_report = false
	var prev: AttackPreview = sim.preview_attack(&"sw", &"melee", &"e1")
	assert_true(prev.retreat_likely, "strong melee likely triggers retreat")
	assert_true(prev.shatter_risk, "blocked retreat shows shatter_risk")
	var evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"sw", "order": &"melee", "target": &"e1"})
	var shattered: bool = false
	for e: Dictionary in evs:
		if str(e["type"]) == "unit_shattered" and e["unit"] == &"e1":
			shattered = true
	assert_true(shattered, "no retreat route triggered shatter")


func test_entrench_sabotage_road_and_sorghum_burn() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLSLLLLL",
		"RRRRRRRR",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[1, 1]],
		"extraction": [[0, 0]],
		"enemies": [
			{"id": "e1", "template": "jp_escort_squad", "at": [2, 1], "role": "escort"},
			{"id": "truck", "template": "jp_truck_gun", "at": [0, 2], "role": "convoy", "facing": 0},
		],
		"convoy_route": [[0, 2], [1, 2], [2, 2], [3, 2]],
		"loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 100, 0, 6, {}, ["inf", "inf", "eng", "inf", "inf"]))
	var sim: BattleSim = BattleSim.create(lv, ctx, 44, false)
	sim.auto_write_report = false
	# 掘壕（2 AP）
	var ent_evs: Array[Dictionary] = sim.execute({"type": "entrench", "unit": &"p1"})
	assert_eq(str(ent_evs[0]["type"]), "unit_entrenched", "entrenched")
	assert_true(sim.get_unit(&"p1").entrenched, "unit.entrenched == true")
	# 破坏相邻公路 (1,2)（2 AP）
	var road_h: Vector2i = HexUtil.offset_to_axial(Vector2i(1, 2))
	var sab_evs: Array[Dictionary] = sim.execute({"type": "sabotage_road", "unit": &"p1", "hex": road_h})
	assert_eq(str(sab_evs[0]["type"]), "terrain_changed", "road sabotaged")
	assert_eq(sim.get_state().terrain_at(road_h), "R_BROKEN", "terrain is R_BROKEN")
	# 卡车不能进入 R_BROKEN
	var truck_reach: Dictionary = sim.get_reachable_ignoring_ap(&"truck")
	assert_false(truck_reach.has(road_h), "truck blocked by R_BROKEN")
	# 下回合对高粱地 (2,1) 发动手榴弹白刃 -> 高粱地烧成 S_BURNT
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	sim.end_player_phase()
	var m_evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"melee", "target": &"e1"})
	var burnt: bool = false
	for e: Dictionary in m_evs:
		if str(e["type"]) == "terrain_changed" and str(e["code"]) == "S_BURNT":
			burnt = true
	assert_true(burnt, "melee grenade burned sorghum S -> S_BURNT")


func test_undo_move_and_range_threat_queries() -> void:
	var lv: Dictionary = LevelLoader.load_level()
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(88))
	var sim: BattleSim = BattleSim.create(lv, ctx, 88, false)
	sim.auto_write_report = false
	assert_false(sim.can_undo_move(), "cannot undo before moving")
	var u: UnitState = sim.get_unit(&"c1_1")
	var start_hex: Vector2i = u.hex
	var start_ap: float = u.ap
	var reach: Dictionary = sim.get_reachable(&"c1_1")
	var dest: Vector2i = reach.keys()[0]
	var path: Array[Vector2i] = sim.get_move_path(&"c1_1", dest)
	assert_ge(float(path.size()), 2.0, "get_move_path returns path")
	sim.execute({"type": "move", "unit": &"c1_1", "to": dest})
	assert_true(sim.can_undo_move(), "can undo pure move")
	var undo_evs: Array[Dictionary] = sim.undo_last_move()
	assert_eq(str(undo_evs[0]["type"]), "move_undone", "move_undone emitted")
	assert_eq(u.hex, start_hex, "hex restored")
	assert_near(u.ap, start_ap, 1e-5, "ap restored")
	assert_false(sim.can_undo_move(), "cannot undo twice")
	# 射程与敌方火力网查询
	var rng_info: Dictionary = sim.get_attack_range_info(&"c1_1", &"volley")
	assert_eq(int(rng_info["range"]), 3, "volley range 3")
	assert_gt(float((rng_info["in_range_los"] as Array).size()), 0.0, "has hexes in LOS")
	var threat: Dictionary = sim.get_enemy_threat_map()
	assert_gt(float(threat.size()), 0.0, "enemy threat map non-empty")
