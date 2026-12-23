extends TestCase
## AI 模块单元测试（M2.5）：EnemyAI（车队东进/断路停车/惊动停车/警戒伏击/全钉死无死锁/确定性）、
## PlayerBot（步数制完整局）与战前部署阶段（deploy_move + start_battle）。

const LEVEL_PATH: String = "res://data/levels/l01_convoy_ambush.json"


func _load_level() -> Dictionary:
	var txt: String = FileAccess.get_file_as_string(LEVEL_PATH)
	var v: Variant = JSON.parse_string(txt)
	return v if v is Dictionary else {}


func _make_sim(sd: int, start_in_deployment: bool = false) -> BattleSim:
	var lv: Dictionary = _load_level()
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(sd))
	var sim: BattleSim = BattleSim.create(lv, ctx, sd, start_in_deployment)
	sim.auto_write_report = false
	return sim


func test_deployment_phase_deploy_move_and_start_battle() -> void:
	var sim: BattleSim = _make_sim(100, true)
	var st: BattleState = sim.get_state()
	assert_eq(st.phase, &"deployment", "starts in deployment phase")
	var players: Array[UnitState] = st.active_units(&"player")
	assert_gt(players.size(), 1, "has player units")
	var u0: UnitState = players[0]
	var empty_slot: Vector2i = Vector2i(-999, -999)
	for h: Vector2i in st.deploy_hexes:
		if st.unit_at(h) == null:
			empty_slot = h
			break
	assert_true(empty_slot.x > -999, "has free deploy hex")
	var ev_move: Array[Dictionary] = sim.execute({"type": "deploy_move", "unit": u0.id, "to": empty_slot})
	assert_true(AIUtil.accepted(ev_move), "deploy_move to empty slot accepted")
	assert_eq(u0.hex, empty_slot, "unit moved to target deploy hex")
	var ev_start: Array[Dictionary] = sim.execute({"type": "start_battle"})
	assert_true(AIUtil.accepted(ev_start), "start_battle accepted")
	assert_eq(st.phase, &"player", "phase switched to player after start_battle")


func test_ai_convoy_advances_unalerted_and_can_exit() -> void:
	var sim: BattleSim = _make_sim(101)
	var st: BattleState = sim.get_state()
	var moto: UnitState = st.get_unit(&"convoy_moto")
	assert_true(moto != null, "convoy_moto exists")
	var start_idx: int = st.convoy_route.find(moto.hex)
	assert_ge(start_idx, 0, "moto starts on convoy_route")
	sim.end_player_phase()
	var idx1: int = st.convoy_route.find(moto.hex)
	assert_gt(idx1, start_idx, "unalerted convoy should advance east")
	assert_true(idx1 - start_idx <= st.convoy_speed, "convoy step <= convoy_speed")
	assert_false(st.convoy_alerted, "convoy stays unalerted while players stay concealed")
	var guard: int = 0
	while st.objective_state(&"capture_gun") == &"active" and not sim.is_over() and guard < 12:
		sim.end_player_phase()
		guard += 1
	assert_eq(st.objective_state(&"capture_gun"), &"failed", "unmolested convoy should exit and fail primary objective")


func test_ai_convoy_respects_broken_road() -> void:
	var sim: BattleSim = _make_sim(104)
	var st: BattleState = sim.get_state()
	var block_hex: Vector2i = st.convoy_route[3]
	st.terrain[block_hex] = "R_BROKEN"
	sim.end_player_phase()
	var gun_truck: UnitState = st.get_unit(&"truck_gun")
	if gun_truck != null and gun_truck.is_active():
		var gidx: int = st.convoy_route.find(gun_truck.hex)
		assert_true(gidx >= 0 and gidx < 3, "road_only truck must stop before R_BROKEN")
	assert_false(EnemyAI.last_turn_hit_cap, "EnemyAI must not hit cap on blocked road")


func test_ai_convoy_stops_when_alerted() -> void:
	var sim: BattleSim = _make_sim(102)
	var st: BattleState = sim.get_state()
	sim.end_player_phase()
	var gun_truck: UnitState = st.get_unit(&"truck_gun")
	var hex_before: Vector2i = gun_truck.hex
	st.alert = 2
	st.convoy_alerted = true
	sim.end_player_phase()
	if gun_truck.is_active():
		assert_eq(gun_truck.hex, hex_before, "alerted truck_gun should stop advancing")
	assert_false(EnemyAI.last_turn_hit_cap, "EnemyAI should not hit command cap")


func test_ai_uses_overwatch_when_alerted() -> void:
	var sim: BattleSim = _make_sim(105)
	var st: BattleState = sim.get_state()
	st.alert = 2
	st.convoy_alerted = true
	sim.end_player_phase()
	var any_ow_or_acted: bool = EnemyAI.last_turn_commands > 0
	for e: UnitState in st.active_units(&"enemy"):
		if e.overwatch:
			any_ow_or_acted = true
	assert_true(any_ow_or_acted, "alerted EnemyAI should act or set overwatch")
	assert_false(EnemyAI.last_turn_hit_cap, "EnemyAI should not hit cap")


func test_ai_pinned_enemies_no_deadlock() -> void:
	var sim: BattleSim = _make_sim(103)
	var st: BattleState = sim.get_state()
	st.alert = 3
	st.convoy_alerted = true
	for e: UnitState in st.active_units(&"enemy"):
		e.apply_step_suppressions(e.total_steps())
	sim.end_player_phase()
	assert_false(EnemyAI.last_turn_hit_cap, "pinned enemies must not cause deadlock")
	assert_true(EnemyAI.last_turn_commands < 40, "pinned enemies command count bounded")


func test_ai_determinism() -> void:
	var sim_a: BattleSim = _make_sim(202)
	var sim_b: BattleSim = _make_sim(202)
	for _r: int in range(3):
		PlayerBot.play_phase(sim_a, &"careful")
		PlayerBot.play_phase(sim_b, &"careful")
		if sim_a.is_over() or sim_b.is_over():
			break
		sim_a.end_player_phase()
		sim_b.end_player_phase()
	var sa: BattleState = sim_a.get_state()
	var sb: BattleState = sim_b.get_state()
	assert_eq(sa.current_round, sb.current_round, "same round")
	assert_eq(sa.alert, sb.alert, "same alert")
	for id: StringName in sa.unit_order:
		var ua: UnitState = sa.units[id]
		var ub: UnitState = sb.units[id]
		assert_eq(ua.hex, ub.hex, "same hex for %s" % id)
		assert_eq(ua.total_steps(), ub.total_steps(), "same steps for %s" % id)
		assert_eq(ua.suppressed_steps(), ub.suppressed_steps(), "same supp steps for %s" % id)


func test_player_bot_full_battle_no_deadlock() -> void:
	var sim: BattleSim = _make_sim(7)
	var st: BattleState = sim.get_state()
	var phases: int = 0
	while not sim.is_over() and phases < 30:
		PlayerBot.play_phase(sim, &"careful")
		assert_false(PlayerBot.last_phase_hit_cap, "PlayerBot should not hit command cap")
		if sim.is_over():
			break
		sim.end_player_phase()
		assert_false(EnemyAI.last_turn_hit_cap, "EnemyAI should not hit command cap")
		phases += 1
	assert_true(sim.is_over(), "battle should terminate")
	assert_true(st.current_round <= st.turn_limit, "battle ends within turn_limit")
	assert_true(st.result in [&"victory", &"partial", &"defeat"], "valid battle result")
