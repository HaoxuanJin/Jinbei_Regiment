extends TestCase
## 警戒阈值、增援预警与到达、14 回合合围、确定性复现、契约往返与关卡加载单元测试。


func test_reinforcement_clock_and_alert_thresholds() -> void:
	var lv: Dictionary = LevelLoader.fixture_with_defaults({"turn_limit": 14})
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(11))
	var sim: BattleSim = BattleSim.create(lv, ctx, 11, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	# 初始警戒 0，基准第 9 回合到达，提前 3 回合（第 6 回合预警）
	var warn_round: int = -1
	var arrive_round: int = -1
	for _i: int in range(10):
		var evs: Array[Dictionary] = sim.end_player_phase()
		for e: Dictionary in evs:
			if str(e["type"]) == "reinforcement_warning" and warn_round == -1:
				warn_round = sim.get_state().current_round
			if str(e["type"]) == "reinforcement_arrived":
				arrive_round = sim.get_state().current_round
	assert_eq(warn_round, 6, "warned at round 6 (9 - 3)")
	assert_eq(arrive_round, 9, "arrived at round 9")

	# 高警戒（开局 alert_modifier = 12 -> 过 3 个阈值 4/8/12 -> 提前 3 回合到第 6 回合；不早于第 5 回合）
	var ctx2: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(12))
	ctx2.alert_modifier = 12
	var sim2: BattleSim = BattleSim.create(lv, ctx2, 12, false)
	sim2.auto_write_report = false
	sim2.enemy_ai_override = func(_s: BattleSim) -> void: pass
	assert_eq(sim2.get_state().next_reinforcement_round(), 6, "3 thresholds -> arrive round 6")
	var arrived2: int = -1
	for _j: int in range(8):
		var evs2: Array[Dictionary] = sim2.end_player_phase()
		for e2: Dictionary in evs2:
			if str(e2["type"]) == "reinforcement_arrived":
				arrived2 = sim2.get_state().current_round
	assert_eq(arrived2, 6, "arrived at accelerated round 6")


func test_turn_limit_14_encirclement() -> void:
	var lv: Dictionary = LevelLoader.fixture_with_defaults({"turn_limit": 14})
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(33))
	var sim: BattleSim = BattleSim.create(lv, ctx, 33, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	var enc: int = 0
	for _r: int in range(14):
		var evs: Array[Dictionary] = sim.end_player_phase()
		for e: Dictionary in evs:
			if str(e["type"]) == "unit_encircled":
				enc += 1
	assert_true(sim.is_over(), "over at end of round 14")
	assert_eq(sim.get_state().current_round, 14, "rounds_used == 14")
	assert_eq(enc, 4, "all 4 player units encircled")
	var rep: BattleSettlementReport = sim.build_settlement_report()
	for u: Dictionary in rep.units:
		assert_eq(str(u["status"]), "encircled", "report status encircled")
		assert_true(str(u["commander_fate"]) in ["kia", "captured"], "commander fate kia or captured")


func test_determinism_same_seed_same_result() -> void:
	var lv: Dictionary = LevelLoader.load_level()
	var run_once: Callable = func(seed_val: int) -> String:
		var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(seed_val))
		var sim: BattleSim = BattleSim.create(lv, ctx, seed_val, false)
		sim.auto_write_report = false
		sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
		for _r: int in range(5):
			for uid: StringName in sim.get_unit_ids(&"player"):
				var orders: Array[Dictionary] = sim.get_legal_orders(uid)
				var acted: bool = false
				for o: Dictionary in orders:
					if o["order"] in [&"ambush", &"volley", &"feint"] and not (o["target_ids"] as Array).is_empty():
						sim.execute({"type": "attack", "unit": uid, "order": o["order"], "target": o["target_ids"][0]})
						acted = true
						break
				if not acted:
					var reach: Dictionary = sim.get_reachable(uid)
					if not reach.is_empty():
						var keys: Array = reach.keys()
						sim.execute({"type": "move", "unit": uid, "to": keys[0]})
			sim.end_player_phase()
		return sim.build_settlement_report().to_json()
	var a: String = run_once.call(2026)
	var b: String = run_once.call(2026)
	assert_eq(a, b, "same seed & commands must produce identical report JSON")


func test_contracts_json_roundtrip_and_level_loader() -> void:
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(77))
	ctx.supplies["grain"] = 12
	ctx.alert_modifier = 1
	var ctx_json: String = JSON.stringify(ctx.to_dict())
	var ctx2: BaseSupportContext = BaseSupportContext.from_dict(JSON.parse_string(ctx_json))
	assert_eq(ctx2.units.size(), ctx.units.size(), "BaseSupportContext units count")
	assert_eq(ctx2.alert_modifier, 1, "alert_modifier roundtrip")
	assert_eq(int(ctx2.supplies["grain"]), 12, "supplies roundtrip")

	var lv: Dictionary = LevelLoader.load_level()
	assert_eq(str(lv["id"]), "l01_convoy_ambush", "loaded l01_convoy_ambush.json")
	var sim: BattleSim = BattleSim.create(lv, ctx, 77, false)
	sim.auto_write_report = false
	var rep: BattleSettlementReport = sim.build_settlement_report()
	var rep2: BattleSettlementReport = BattleSettlementReport.from_json(rep.to_json())
	assert_eq(rep2.level_id, rep.level_id, "report level_id")
	assert_eq(rep2.units.size(), 4, "report has 4 player units")
	assert_eq(rep2.seed_value, 77, "report seed roundtrip")
	var saved: String = rep.save_to_user("_unit_test")
	assert_ne(saved, "", "save_to_user succeeded")
	assert_true(FileAccess.file_exists(saved), "report file exists")
	DirAccess.remove_absolute(saved)


func test_commander_generator_and_enemy_ai_integration() -> void:
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(99))
	assert_eq(ctx.units.size(), 4, "default context has 4 units")
	for lo: UnitLoadout in ctx.units:
		assert_ne(str(lo.commander.get("name", "")), "", "commander has name")
		assert_ne(str(lo.commander.get("name", "")), "无名连长", "CommanderGenerator invoked")
	var lv: Dictionary = LevelLoader.load_level()
	var sim: BattleSim = BattleSim.create(lv, ctx, 99, false)
	sim.auto_write_report = false
	# 不设 enemy_ai_override，直接走动态加载的 EnemyAI.take_turn
	var evs: Array[Dictionary] = sim.end_player_phase()
	assert_gt(float(evs.size()), 0.0, "end_player_phase with EnemyAI produced events")
	assert_eq(sim.get_state().current_round, 2, "advanced to round 2")
