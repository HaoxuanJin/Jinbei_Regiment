extends TestCase
## AI 模块单元测试：EnemyAI（车队东进/惊动停车/集火拖拽者/钉死无死锁/确定性）与 PlayerBot（完整局流程）。

const LEVEL_PATH: String = "res://data/levels/l01_convoy_ambush.json"


func _load_level() -> Dictionary:
	var txt: String = FileAccess.get_file_as_string(LEVEL_PATH)
	var v: Variant = JSON.parse_string(txt)
	return v if v is Dictionary else {}


func _make_sim(sd: int) -> BattleSim:
	var lv: Dictionary = _load_level()
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(sd))
	var sim: BattleSim = BattleSim.create(lv, ctx, sd)
	sim.auto_write_report = false
	return sim


func test_ai_convoy_advances_unalerted_and_can_exit() -> void:
	var sim: BattleSim = _make_sim(101)
	var st: BattleState = sim.get_state()
	var moto: UnitState = st.get_unit(&"convoy_moto")
	assert_true(moto != null, "convoy_moto exists")
	var start_idx: int = st.convoy_route.find(moto.hex)
	assert_ge(start_idx, 0, "moto starts on convoy_route")
	# 玩家原地不动，第 1 回合结束敌车队应沿 convoy_route 东进
	sim.end_player_phase()
	var idx1: int = st.convoy_route.find(moto.hex)
	assert_gt(idx1, start_idx, "unalerted convoy should advance east")
	assert_true(idx1 - start_idx <= st.convoy_speed, "convoy step <= convoy_speed")
	assert_false(st.convoy_alerted, "convoy stays unalerted while players stay concealed")
	# 持续不动直到车队出图 → 主目标失败
	var guard: int = 0
	while st.objective_state(&"capture_gun") == &"active" and not sim.is_over() and guard < 12:
		sim.end_player_phase()
		guard += 1
	assert_eq(st.objective_state(&"capture_gun"), &"failed", "unmolested convoy should exit and fail primary objective")


func test_ai_convoy_stops_when_alerted() -> void:
	var sim: BattleSim = _make_sim(102)
	var st: BattleState = sim.get_state()
	# 先让车队走 1 回合进伏击圈
	sim.end_player_phase()
	var gun_truck: UnitState = st.get_unit(&"truck_gun")
	var hex_before: Vector2i = gun_truck.hex
	# 模拟警戒触发
	st.alert = 2
	st.convoy_alerted = true
	sim.end_player_phase()
	if gun_truck.is_active():
		assert_eq(gun_truck.hex, hex_before, "alerted truck_gun should stop advancing")
	assert_false(EnemyAI.last_turn_hit_cap, "EnemyAI should not hit command cap")


func test_ai_pinned_enemies_no_deadlock() -> void:
	var sim: BattleSim = _make_sim(103)
	var st: BattleState = sim.get_state()
	st.alert = 3
	st.convoy_alerted = true
	for e: UnitState in st.active_units(&"enemy"):
		e.suppression = 10
		e.pinned = true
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
		assert_eq(ua.strength, ub.strength, "same strength for %s" % id)
		assert_eq(ua.suppression, ub.suppression, "same supp for %s" % id)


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
