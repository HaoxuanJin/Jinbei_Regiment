extends TestCase
## M2.5 新特性单元测试：圆点步数穿插消耗与特种锁技、溃军移动与俘虏情报、战前部署阶段。


func test_pips_right_to_left_consumption_and_specialist_locks() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLBLLLL",
		"RRRRRRRR",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 1], [1, 1]],
		"extraction": [[0, 0]],
		"enemies": [
			{"id": "blockhouse", "template": "jp_blockhouse", "at": [3, 1], "role": "static", "facing": 3},
		],
		"convoy_route": [], "loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	# 一营二连：[inf, inf, eng, inf, inf]（居中 eng）
	ctx.units.append(UnitLoadout.make("c2", "一营二连", "inf_company", 100, 0, 6, {}, ["inf", "inf", "eng", "inf", "inf"]))
	# 团属重火力排：[mg, inf, mortar, inf]
	ctx.units.append(UnitLoadout.make("hmg", "团属重火力排", "mg_platoon", 80, 0, 8, {}, ["mg", "inf", "mortar", "inf"]))
	var sim: BattleSim = BattleSim.create(lv, ctx, 61, false)
	sim.auto_write_report = false
	var c2: UnitState = sim.get_unit(&"c2")
	var hmg: UnitState = sim.get_unit(&"hmg")

	# 工兵活跃时对炮楼有 +3 爆破偏移，且可执行 sabotage_road
	var prev_eng: AttackPreview = sim.preview_attack(&"c2", &"volley", &"blockhouse")
	var has_eng_shift: bool = false
	for s: Dictionary in prev_eng.shifts:
		if int(s["value"]) == 3:
			has_eng_shift = true
	assert_true(has_eng_shift, "active [eng] gives +3 vs blockhouse")

	# 从右向左压制 2 步 -> 压制最右侧两个 inf，居中 eng 仍活跃！
	c2.apply_step_suppressions(2)
	assert_true(c2.has_active_step(&"eng"), "after 2 supp from right, centered [eng] still active")
	# 再压制 1 步 -> 压制到居中 eng -> sabotage_road 被锁定，+3 爆破偏移消失！
	c2.apply_step_suppressions(1)
	assert_false(c2.has_active_step(&"eng"), "after 3rd supp from right, [eng] suppressed")
	var road_h: Vector2i = HexUtil.offset_to_axial(Vector2i(2, 2))
	var rej_sab: Array[Dictionary] = sim.execute({"type": "sabotage_road", "unit": &"c2", "hex": road_h})
	assert_eq(str(rej_sab[0]["type"]), "command_rejected", "sabotage_road locked when [eng] suppressed")

	# 恢复严格从左向右：恢复 1 步先把最左的被压制位（下标 2 即 eng）恢复！
	c2.recover_steps(1)
	assert_true(c2.has_active_step(&"eng"), "left-to-right recovery restored [eng] first")

	# 团属重火力排 [mg, inf, mortar, inf]：从右向左压制 2 步 -> 压制 inf 与 mortar -> grenadier 锁定，相邻格 mg_suppress 仍可用
	hmg.apply_step_suppressions(2)
	assert_false(hmg.has_active_step(&"mortar"), "mortar suppressed")
	assert_true(hmg.has_active_step(&"mg"), "mg still active")
	var rej_gr: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"hmg", "order": &"grenadier", "target": &"blockhouse"})
	assert_eq(str(rej_gr[0]["type"]), "command_rejected", "grenadier locked when [mortar] suppressed")
	hmg.hex = HexUtil.offset_to_axial(Vector2i(3, 2))
	var prev_mg: AttackPreview = sim.preview_attack(&"hmg", &"mg_suppress", &"blockhouse")
	assert_true(prev_mg.valid, "mg_suppress still valid at dist 1 when [mg] active")


func test_stragglers_movement_pow_capture_and_intel() -> void:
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
		"player_deploy": [[1, 2]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "e1", "template": "jp_escort_squad", "at": [6, 2], "role": "escort"}],
		"convoy_route": [], "loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 100, 0, 4))
	var sim: BattleSim = BattleSim.create(lv, ctx, 71, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	var st: BattleState = sim.get_state()
	st.alert = 3
	# 放置 1 个敌溃兵在 (3,2) 与 1 个我方失散兵在 (0,1)（与撤离区 (0,0) 相邻）
	var e_strag_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(3, 2))
	var p_strag_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(0, 1))
	st.stragglers[&"s_enemy"] = {"id": &"s_enemy", "faction": &"enemy", "hex": e_strag_hex, "steps": 1, "source_unit": &"e1"}
	st.stragglers[&"s_player"] = {"id": &"s_player", "faction": &"player", "hex": p_strag_hex, "steps": 1, "source_unit": &"p1"}

	# 回合末：敌溃兵向东移动 1 格，我方失散兵向西北撤离区 (0,0) 移动 1 格
	sim.end_player_phase()
	assert_has(st.stragglers, &"s_enemy", "enemy straggler still on map")
	var e_new_off: Vector2i = HexUtil.axial_to_offset(st.stragglers[&"s_enemy"]["hex"])
	assert_gt(float(e_new_off.x), 3.0, "enemy straggler fled east")
	# 我方失散兵踏入 (0,0) 撤离区后自动安全归建
	assert_false(st.stragglers.has(&"s_player"), "player straggler reached extraction and rallied")
	assert_eq(st.stragglers_rallied, 1, "stragglers_rallied == 1")

	# 玩家移动到敌溃兵相邻格 -> 自动生擒俘虏（0 AP、+1 弹药、-1 警戒、标记最近敌军弱点 +1 偏移）
	var target_s_hex: Vector2i = st.stragglers[&"s_enemy"]["hex"]
	var adj_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(HexUtil.axial_to_offset(target_s_hex).x - 1, HexUtil.axial_to_offset(target_s_hex).y))
	var evs: Array[Dictionary] = sim.execute({"type": "move", "unit": &"p1", "to": adj_hex})
	var captured: bool = false
	for e: Dictionary in evs:
		if str(e["type"]) == "pow_captured":
			captured = true
	assert_true(captured, "pow_captured emitted on adjacent move")
	assert_eq(st.pows_captured, 1, "pows_captured == 1")
	assert_eq(sim.get_unit(&"p1").ammo, 5, "POW capture gave +1 ammo (4 -> 5)")
	assert_eq(st.alert, 2, "POW capture reduced alert by 1 (3 -> 2)")
	assert_true(sim.get_unit(&"e1").intel_marked, "nearest enemy marked by POW intel")
	assert_eq(st.intel_reveals.size(), 1, "intel_reveals recorded")
	# 结算报告序列化往返包含新字段
	var rep: BattleSettlementReport = sim.build_settlement_report()
	var rep2: BattleSettlementReport = BattleSettlementReport.from_json(rep.to_json())
	assert_eq(rep2.pows_captured, 1, "report pows_captured roundtrip")
	assert_eq(rep2.stragglers_rallied, 1, "report stragglers_rallied roundtrip")
	assert_eq(rep2.intel_reveals.size(), 1, "report intel_reveals roundtrip")


func test_deployment_phase_swap_face_and_start_battle() -> void:
	var lv: Dictionary = LevelLoader.load_level()
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(91))
	# 默认 start_in_deployment = true
	var sim: BattleSim = BattleSim.create(lv, ctx, 91, true)
	sim.auto_write_report = false
	var st: BattleState = sim.get_state()
	assert_eq(st.phase, &"deployment", "starts in deployment phase")
	assert_eq(st.current_round, 0, "round 0 during deployment")
	# 非部署命令在部署期被拒
	var rej: Array[Dictionary] = sim.execute({"type": "hold", "unit": &"c1_1"})
	assert_eq(str(rej[0]["type"]), "command_rejected", "non-deploy cmd rejected in deployment")
	# 移动至空格与一键互换
	var u1: UnitState = sim.get_unit(&"c1_1")
	var u2: UnitState = sim.get_unit(&"c1_2")
	var h1: Vector2i = u1.hex
	var h2: Vector2i = u2.hex
	var swap_evs: Array[Dictionary] = sim.execute({"type": "deploy_move", "unit": &"c1_1", "to": h2})
	assert_eq(str(swap_evs[0]["type"]), "unit_moved", "deploy_move swap emitted unit_moved")
	assert_eq(u1.hex, h2, "u1 moved to h2")
	assert_eq(u2.hex, h1, "u2 swapped to h1")
	# 调朝向
	var face_evs: Array[Dictionary] = sim.execute({"type": "deploy_face", "unit": &"hmg", "facing": 4})
	assert_eq(str(face_evs[0]["type"]), "unit_faced", "deploy_face emitted unit_faced")
	assert_eq(sim.get_unit(&"hmg").facing, 4, "hmg facing set to 4")
	# 开始战斗
	var start_evs: Array[Dictionary] = sim.execute({"type": "start_battle"})
	assert_eq(str(start_evs[0]["type"]), "battle_started", "battle_started emitted")
	assert_eq(st.phase, &"player", "phase switched to player")
	assert_eq(st.current_round, 1, "round is now 1")
