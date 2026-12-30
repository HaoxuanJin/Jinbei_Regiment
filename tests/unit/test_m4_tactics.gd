extends TestCase
## M4 深度战术规则单元测试：
## M4.1 装甲/反甲与方向破甲（正面未击穿仅压制 / 侧背降甲 / [AT]反甲组击穿）
## M4.2 稀缺特种兵初始编制 + 教导队 1 旬脱产集训结业入库
## M4.3 全部 8 张一次性团部战术卡实战触发 + 战后未用实体卡退库 / 非实体卡退 50% 声望
## M4.4 22x14 装甲纵队大地图契约与 PlayerBot 无死锁跑通


func test_m41_armor_directional_penetration_and_at_specialist() -> void:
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
		"player_deploy": [[4, 2], [2, 2], [4, 1]],
		"extraction": [[0, 0]],
		"enemies": [
			{"id": "tank", "template": "jp_tankette", "at": [3, 2], "role": "escort", "facing": 0},
		],
		"convoy_route": [],
		"loot": [],
	})
	# Ensure jp_tankette is loaded from real units.json
	lv["unit_templates"] = LevelLoader.load_unit_templates()
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.tactical_cards = ["bundle_grenade"]
	# p_front 在 (4,2) 位于朝东(facing=0)豆丁坦克正前方；p_rear 在 (2,2) 位于正后方；p_at 在 (4,1) 携带稀缺 [AT] 兵牌
	ctx.units.append(UnitLoadout.make("p_front", "正面步兵连", "inf_company", 100, 2, 6, {}, ["inf", "inf", "inf", "inf", "inf"]))
	ctx.units.append(UnitLoadout.make("p_rear", "绕后步兵连", "inf_company", 100, 2, 6, {}, ["inf", "inf", "inf", "inf", "inf"]))
	ctx.units.append(UnitLoadout.make("p_at", "反甲精锐连", "inf_company", 100, 2, 6, {}, ["at", "inf", "inf", "inf", "inf"]))

	var sim: BattleSim = BattleSim.create(lv, ctx, 4101, false)
	sim.auto_write_report = false
	var tank: UnitState = sim.get_unit(&"tank")
	assert_eq(tank.armor, 2, "jp_tankette has armor 2")

	# 1) 普通步兵正面齐射豆丁坦克 -> 有效装甲 2 >= 2，无法击穿（杀伤强制为 0，仅压制）
	var pv_front: AttackPreview = sim.preview_attack(&"p_front", &"volley", &"tank")
	assert_true(pv_front.armor_blocked, "ordinary riflemen front attack blocked by armor 2")
	assert_eq(pv_front.expected_kills, 0, "armor_blocked caps expected kills at 0")

	# 2) 绕后步兵从正背面攻击 -> 背面破甲 -2，有效装甲归 0，可正常击穿杀伤
	var pv_rear: AttackPreview = sim.preview_attack(&"p_rear", &"volley", &"tank")
	assert_false(pv_rear.armor_blocked, "rear attack reduces armor 2 -> 0")
	assert_gt(float(pv_rear.expected_kills), 0.0, "rear attack deals real kills to tankette")

	# 3) 稀缺 [AT] 战防枪兵牌从正前方/侧翼直接破甲
	var pv_at: AttackPreview = sim.preview_attack(&"p_at", &"volley", &"tank")
	assert_false(pv_at.armor_blocked, "[AT] specialist penetrates armor 2")
	assert_eq(pv_at.effective_armor, 0, "[AT] +2 anti_tank zeroes armor 2")

	# 4) 给正面步兵连使用《集束手榴弹》卡 -> 临时 anti_tank +2，正面也能击穿！
	var cevs: Array[Dictionary] = sim.execute({"type": "use_card", "card": "bundle_grenade", "unit": &"p_front"})
	assert_eq(str(cevs[0]["type"]), "card_used", "bundle_grenade card used")
	var pv_front_card: AttackPreview = sim.preview_attack(&"p_front", &"melee", &"tank")
	assert_false(pv_front_card.armor_blocked, "bundle_grenade lets front infantry penetrate tankette")


func test_m42_rare_specialists_and_academy_training() -> void:
	var st: CampaignState = CampaignState.create_new(4201)
	var eng_n: int = 0
	var mg_n: int = 0
	var at_n: int = 0
	var mortar_n: int = 0
	for u: Dictionary in st.active_roster():
		for sk: Variant in u.get("steps", []):
			match str(sk):
				"eng": eng_n += 1
				"mg": mg_n += 1
				"at": at_n += 1
				"mortar": mortar_n += 1
	assert_eq(eng_n, 1, "xun 1 starts with strictly 1 rare [E] engineer")
	assert_eq(mg_n, 1, "xun 1 starts with strictly 1 [M] MG")
	assert_eq(at_n, 0, "xun 1 starts with 0 [AT] specialists")
	assert_eq(mortar_n, 0, "xun 1 starts with 0 [mortar] specialists")

	# 教导队开班集训 [AT] 反甲组（历时 1 旬，同旬不可重复开班）
	var r1: Dictionary = BaseManager.start_academy_training(st, "at")
	assert_true(bool(r1["ok"]), "academy started [AT] training")
	var r2: Dictionary = BaseManager.start_academy_training(st, "eng")
	assert_false(bool(r2["ok"]), "academy limits 1 training slot per xun")

	# 结算进入第 2 旬 -> 教导队结业，at_rifle_kit 自动入库并可编配给连队
	var rep: BattleSettlementReport = BattleSettlementReport.new()
	rep.result = "victory"
	rep.level_id = "l01_convoy_ambush"
	BaseManager.apply_battle_settlement(st, rep, [])
	assert_eq(int(st.warehouse.get("at_rifle_kit", 0)), 1, "at_rifle_kit graduated into warehouse on xun 2")
	var r_inst: Dictionary = BaseManager.install_specialist(st, "c1_2", "at_rifle_kit")
	assert_true(bool(r_inst["ok"]), "installed rare [AT] specialist into c1_2")
	assert_true((st.get_unit("c1_2")["steps"] as Array).has("at"), "c1_2 now carries [AT] step")


func test_m43_hq_tactical_cards_all_8_and_refund() -> void:
	var st: CampaignState = CampaignState.create_new(4301)
	st.add_resource("prestige", 200)
	st.add_resource("steel", 30)
	st.add_resource("grain", 30)
	st.add_resource("ammo", 30)
	st.add_resource("medicine", 10)
	st.add_resource("manpower", 20)

	var all_cards: Array[String] = [
		"charge_bugle", "local_guide", "commissar_rally", "bundle_grenade",
		"guerrilla_delay", "militia_sabotage", "stretcher_team", "inside_intel"
	]
	var lv: Dictionary = LevelLoader.load_level(LevelLoader.level_path_for_id("l01_convoy_ambush"))
	var ctx: BaseSupportContext = BaseManager.build_battle_context(st, ["c1_1", "c1_2", "sword", "hmg"])
	ctx.tactical_cards = all_cards.duplicate()
	ctx.hq_cp_max = 10
	var sim: BattleSim = BattleSim.create(lv, ctx, 4302, false)
	sim.auto_write_report = false

	# 准备状态：让 c1_1 吃 1 步损兵 + 压制以测试 stretcher_team / commissar_rally
	var c1: UnitState = sim.get_unit(&"c1_1")
	c1.apply_step_kills(1)
	c1.apply_step_suppressions(3)
	var ap0: float = c1.ap
	var rf0: int = int(sim.get_state().reinforcement.get("arrive_round", 7))

	assert_eq(str(sim.execute({"type": "use_card", "card": "charge_bugle"})[0]["type"]), "card_used", "charge_bugle ok")
	assert_eq(str(sim.execute({"type": "use_card", "card": "local_guide", "unit": &"c1_1"})[0]["type"]), "card_used", "local_guide ok")
	assert_near(c1.ap, ap0 + 2.0, 1e-4, "local_guide granted +2 AP")
	assert_eq(str(sim.execute({"type": "use_card", "card": "commissar_rally", "unit": &"c1_1"})[0]["type"]), "card_used", "commissar_rally ok")
	assert_eq(str(sim.execute({"type": "use_card", "card": "bundle_grenade", "unit": &"c1_1"})[0]["type"]), "card_used", "bundle_grenade ok")
	assert_eq(str(sim.execute({"type": "use_card", "card": "guerrilla_delay"})[0]["type"]), "card_used", "guerrilla_delay ok")
	assert_eq(int(sim.get_state().reinforcement.get("arrive_round", 7)), rf0 + 2, "guerrilla_delay pushed reinforcement +2")
	var road_h: Vector2i = HexUtil.offset_to_axial(Vector2i(5, 6))
	var sab_evs: Array[Dictionary] = sim.execute({"type": "use_card", "card": "militia_sabotage", "hex": [road_h.x, road_h.y]})
	assert_eq(str(sab_evs[0]["type"]), "terrain_changed", "militia_sabotage emitted terrain_changed")
	assert_eq(str(sab_evs.back()["type"]), "card_used", "militia_sabotage emitted card_used")
	assert_eq(sim.get_state().terrain_at(road_h), "R_BROKEN", "militia_sabotage broke road hex")
	assert_eq(str(sim.execute({"type": "use_card", "card": "stretcher_team", "unit": &"c1_1"})[0]["type"]), "card_used", "stretcher_team ok")
	assert_eq(c1.total_steps(), c1.start_steps, "stretcher_team restored 1 lost step")
	assert_eq(str(sim.execute({"type": "use_card", "card": "inside_intel"})[0]["type"]), "card_used", "inside_intel ok")
	assert_eq(sim.get_state().cards_used.size(), 8, "all 8 cards recorded in cards_used")

	# 战后未用实体物资卡退库 & 非实体卡退 50% 声望验证
	var st2: CampaignState = CampaignState.create_new(4303)
	var p0: int = st2.get_resource("prestige")
	var rep2: BattleSettlementReport = BattleSettlementReport.new()
	rep2.result = "partial"
	rep2.cards_used = []  # 两张初始携带卡（charge_bugle 非实体 + bundle_grenade 实体）均未用
	BaseManager.apply_battle_settlement(st2, rep2, [])
	assert_eq(int(st2.tactical_cards_stock.get("bundle_grenade", 0)), 1, "unused physical bundle_grenade returned to stock")
	assert_eq(int(st2.tactical_cards_stock.get("charge_bugle", 0)), 0, "unused non-physical charge_bugle expired")
	assert_gt(float(st2.get_resource("prestige")), float(p0), "unused non-physical card refunded 50% prestige")


func test_m44_large_22x14_armored_column_and_bot() -> void:
	var path: String = LevelLoader.level_path_for_id("l04_armored_column")
	assert_true(FileAccess.file_exists(path), "l04_armored_column.json exists")
	var lv: Dictionary = LevelLoader.load_level(path)
	assert_eq(int(lv.get("width", 0)), 22, "l04 width is 22")
	assert_eq(int(lv.get("height", 0)), 14, "l04 height is 14")
	var rows: Array = lv.get("terrain", [])
	assert_eq(rows.size(), 14, "l04 has 14 terrain rows")
	for r: Variant in rows:
		assert_eq(str(r).length(), 22, "l04 each terrain row width 22")

	var st: CampaignState = CampaignState.create_new(4401)
	var ctx: BaseSupportContext = BaseManager.build_battle_context(st, ["c1_1", "c1_2", "sword", "hmg"])
	var sim: BattleSim = BattleSim.create(lv, ctx, 4401, false)
	sim.auto_write_report = false
	var phases: int = 0
	while not sim.is_over() and phases < 24:
		PlayerBot.play_phase(sim, &"careful")
		assert_false(PlayerBot.last_phase_hit_cap, "l04 PlayerBot no command cap")
		if sim.is_over():
			break
		sim.end_player_phase()
		assert_false(EnemyAI.last_turn_hit_cap, "l04 EnemyAI no command cap")
		phases += 1
	assert_true(sim.is_over(), "l04 22x14 armored column battle terminates cleanly")


func test_m45_uoc2_integer_power_hq_cp_and_forced_march() -> void:
	# 1) 团部 CP 成长曲线：Lv1=1, hq Lv2=2, hq Lv2 + academy Lv2=3
	var st: CampaignState = CampaignState.create_new(4501)
	assert_eq(BaseManager.max_hq_cp(st), 1, "Lv1 hq_cave -> 1 HQ CP/turn")
	st.facilities["hq_cave"] = 2
	assert_eq(BaseManager.max_hq_cp(st), 2, "Lv2 hq_cave -> 2 HQ CP/turn")
	st.facilities["academy"] = 2
	assert_eq(BaseManager.max_hq_cp(st), 3, "Lv2 hq_cave + Lv2 academy -> 3 HQ CP/turn")

	# 2) 整数战力校验 + 单回合 1 次攻击上限 + 急行军 (+2 AP) + 团部 CP 消耗与每回合刷新
	var rows: Array = ["LLLLLLLL", "LLLLLLLL", "RRRRRRRR", "LLLLLLLL", "LLLLLLLL", "LLLLLLLL"]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 1], [3, 1]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "e1", "template": "jp_escort_squad", "at": [2, 2], "role": "escort"}],
		"convoy_route": [], "loot": [],
	})
	lv["unit_templates"] = LevelLoader.load_unit_templates()
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.hq_cp_max = 1
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 100, 0, 6, {}, ["inf", "inf", "inf", "inf", "inf"]))
	ctx.units.append(UnitLoadout.make("p2", "二连", "inf_company", 100, 0, 6, {}, ["mg", "inf", "inf", "inf", "inf"]))
	var sim: BattleSim = BattleSim.create(lv, ctx, 4502, false)
	sim.auto_write_report = false

	var p1: UnitState = sim.get_unit(&"p1")
	var p2: UnitState = sim.get_unit(&"p2")
	var e1: UnitState = sim.get_unit(&"e1")
	# 我方 5 步纯步兵 = 10；带 1 [M] = 11；日军 4 步精锐 = 12
	assert_near(p1.effective_strength(), 10.0, 1e-4, "player 5 inf steps = integer 10")
	assert_near(p2.effective_strength(), 11.0, 1e-4, "player 4 inf + 1 mg = integer 11")
	assert_near(e1.effective_strength(), 12.0, 1e-4, "IJA 4 elite inf steps = integer 12")

	# 团部指令消耗 1 CP 后本回合耗尽
	var hq1: Array[Dictionary] = sim.execute({"type": "use_hq_order", "order": "set_piece", "unit": &"p1"})
	assert_eq(str(hq1[0]["type"]), "hq_order_used", "HQ set_piece succeeded with 1 CP")
	assert_eq(sim.get_state().hq_cp, 0, "HQ CP decremented to 0")
	var hq2: Array[Dictionary] = sim.execute({"type": "use_hq_order", "order": "feint_hq", "target": &"e1"})
	assert_eq(str(hq2[0]["type"]), "command_rejected", "2nd HQ order blocked when CP == 0")

	# p2 急行军：放弃攻击权，立刻 +2 AP
	var ap_before: float = p2.ap
	var fm_evs: Array[Dictionary] = sim.execute({"type": "forced_march", "unit": &"p2"})
	assert_eq(str(fm_evs[0]["type"]), "forced_march", "p2 forced_march succeeded")
	assert_near(p2.ap, ap_before + 2.0, 1e-4, "forced_march granted +2.0 AP")
	assert_eq(p2.attacks_left, 0, "forced_march consumed attack allowance")
	var atk_after_fm: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p2", "order": &"volley", "target": &"e1"})
	assert_eq(str(atk_after_fm[0]["type"]), "command_rejected", "forced_marched unit cannot attack this turn")

	# p1 攻击 1 次后，同回合第 2 次攻击被拦截（默认每回合 1 次攻击）
	sim.execute({"type": "attack", "unit": &"p1", "order": &"volley", "target": &"e1"})
	assert_eq(p1.attacks_left, 0, "p1 used its 1 attack allowance")
	var atk2: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"feint", "target": &"e1"})
	assert_eq(str(atk2[0]["type"]), "command_rejected", "2nd attack in same turn blocked by default 1-attack cap")
