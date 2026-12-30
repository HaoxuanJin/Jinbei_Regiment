extends TestCase
## M3.1 晋西北根据地纯逻辑单元测试：
## 6 资源与每旬口粮维护、缺粮告警、XCOM 疲劳轮换与野战医院救治、UoC2 补兵经验稀释、
## 操练场特种兵牌与携行配件、军械库土法造雷与升级、旅部电报两难抉择、战损回写与团史碑文、JSON 存档读写。


func test_campaign_init_6_resources_7_facilities_and_upkeep() -> void:
	var st: CampaignState = CampaignState.create_new(193909)
	assert_eq(st.turn_xun, 1, "starts at xun 1")
	assert_eq(st.active_roster().size(), 5, "starts with 5 companies/platoons for rotation")
	for k: String in ["manpower", "grain", "ammo", "steel", "medicine", "prestige"]:
		assert_gt(float(st.get_resource(k)), 0.0, "has initial resource: " + k)
	assert_eq(st.facilities.size(), 7, "all 7 base facilities registered")
	assert_eq(st.facility_level("hq_cave"), 1, "hq_cave starts Lv1")
	assert_eq(st.facility_level("academy"), 1, "academy unlocked Lv1 in M4")
	assert_eq(st.facility_level("coop"), 0, "coop starts Lv0 placeholder")
	assert_true(st.mission_board.size() >= 3, "mission board L01/L02/L03/L04 ready")
	var upkeep: int = BaseManager.grain_upkeep(st)
	assert_gt(float(upkeep), 8.0, "grain upkeep scales with active steps")
	# 未开放占位设施不可升级
	var r_lock: Dictionary = BaseManager.upgrade_facility(st, "coop")
	assert_false(bool(r_lock["ok"]), "placeholder facility coop cannot upgrade yet")


func test_arsenal_craft_dismantle_and_drill_ground_equipment() -> void:
	var st: CampaignState = CampaignState.create_new(2026)
	# Lv1 工坊可造土造石雷，不可造绊发破甲雷
	var r_stone: Dictionary = BaseManager.craft_item(st, "stone_mine")
	assert_true(bool(r_stone["ok"]), "Lv1 arsenal crafts stone_mine")
	var r_trip_fail: Dictionary = BaseManager.craft_item(st, "tripwire_mine")
	assert_false(bool(r_trip_fail["ok"]), "tripwire_mine requires arsenal Lv2")
	# 升级军械库 Lv2 -> 解锁绊发破甲雷且钢铁消耗 -1
	st.add_resource("steel", 20)
	st.add_resource("prestige", 100)
	var r_up: Dictionary = BaseManager.upgrade_facility(st, "arsenal")
	assert_true(bool(r_up["ok"]) and st.facility_level("arsenal") == 2, "arsenal upgraded to Lv2")
	var steel_before: int = st.get_resource("steel")
	var r_trip_ok: Dictionary = BaseManager.craft_item(st, "tripwire_mine")
	assert_true(bool(r_trip_ok["ok"]), "Lv2 arsenal crafts tripwire_mine")
	assert_eq(steel_before - st.get_resource("steel"), 3, "Lv2 discount reduced tripwire steel 4 -> 3")

	# 操练场：特种兵牌编配 + 携行配件槽（Lv1 上限 1，升级 Lv2 扩至 2）
	st.add_item("type11_lmg", 1)
	var r_spec: Dictionary = BaseManager.install_specialist(st, "c2_1", "type11_lmg")
	assert_true(bool(r_spec["ok"]), "installed [mg] specialist into c2_1")
	assert_true((st.get_unit("c2_1")["steps"] as Array).has("mg"), "c2_1 now has [mg] step")

	var r_eq1: Dictionary = BaseManager.equip_accessory(st, "c1_1", "arisaka_rifle")
	assert_true(bool(r_eq1["ok"]), "equipped arisaka_rifle in slot 1")
	var r_eq2_fail: Dictionary = BaseManager.equip_accessory(st, "c1_1", "stone_mine")
	assert_false(bool(r_eq2_fail["ok"]), "Lv1 drill_ground caps equipment at 1 slot")
	var r_drill_up: Dictionary = BaseManager.upgrade_facility(st, "drill_ground")
	assert_true(bool(r_drill_up["ok"]), "drill_ground upgraded to Lv2")
	var r_eq2_ok: Dictionary = BaseManager.equip_accessory(st, "c1_1", "stone_mine")
	assert_true(bool(r_eq2_ok["ok"]), "Lv2 drill_ground allows 2nd accessory slot")

	# 拆解多余武器回收钢铁
	st.add_item("arisaka_rifle", 1)
	var s0: int = st.get_resource("steel")
	var r_dis: Dictionary = BaseManager.dismantle_item(st, "arisaka_rifle")
	assert_true(bool(r_dis["ok"]), "dismantled arisaka_rifle")
	assert_eq(st.get_resource("steel"), s0 + 2, "dismantle yielded +2 steel")


func test_settlement_fatigue_hospital_telegram_starvation_and_save() -> void:
	var st: CampaignState = CampaignState.create_new(3001)
	# 模拟首战结算：一营一连重伤(40人=2步)，一营二连全灭(牺牲)，大刀连轻伤(80人)，重火力排满编；二营一连留守轮休
	st.get_unit("c2_1")["fatigue"] = 2
	var rep: BattleSettlementReport = BattleSettlementReport.new()
	rep.result = "victory"
	rep.level_id = "l01_convoy_ambush"
	rep.pows_captured = 2
	rep.stragglers_rallied = 1
	rep.units = [
		{"id": "c1_1", "name": "一营一连", "start_strength": 100, "end_strength": 40, "status": "extracted", "commander_fate": "alive"},
		{"id": "c1_2", "name": "一营二连", "start_strength": 100, "end_strength": 0, "status": "destroyed", "commander_fate": "kia"},
		{"id": "sword", "name": "大刀突击连", "start_strength": 100, "end_strength": 80, "status": "extracted", "commander_fate": "alive"},
		{"id": "hmg", "name": "团属重火力排", "start_strength": 80, "end_strength": 80, "status": "extracted", "commander_fate": "alive"},
	]
	rep.assets_extracted = [
		{"kind": "type92_gun", "name": "九二式步兵炮"},
		{"kind": "supply_crate", "name": "粮弹箱"},
	]
	rep.loot = ["codebook", "type11_lmg", "medicine"]

	var res: Dictionary = BaseManager.apply_battle_settlement(st, rep, ["c1_1", "c1_2", "sword", "hmg"])
	assert_true(bool(res["ok"]), "settlement applied cleanly")
	assert_eq(st.turn_xun, 2, "advanced to xun 2")
	assert_eq((st.get_unit("c1_1")["steps"] as Array).size(), 2, "c1_1 trimmed to 2 surviving steps")
	assert_eq(int(st.get_unit("c1_1")["fatigue"]), 2, "heavy casualty added +2 fatigue")
	assert_eq(int(st.get_unit("c2_1")["fatigue"]), 0, "resting unit recovered -2 fatigue to 0")
	assert_eq(str(st.get_unit("c1_2")["status"]), "kia", "destroyed unit marked kia")
	assert_eq(st.memorial.size(), 1, "KIA commander engraved in memorial")
	assert_eq(st.pending_telegrams.size(), 2, "type92_gun + codebook generated 2 HQ telegram dilemmas")

	# 野战医院补兵（UoC2 经验稀释：不吃药 -20 XP，吃药 Lv1 仅 -5 XP）
	var xp0: int = int(st.get_unit("c1_1")["xp"])
	var r_re1: Dictionary = BaseManager.reinforce_unit(st, "c1_1", false)
	assert_true(bool(r_re1["ok"]), "reinforced c1_1 without medicine")
	assert_eq(int(st.get_unit("c1_1")["xp"]), maxi(0, xp0 - 20), "plain reinforce diluted -20 XP")
	var xp1: int = int(st.get_unit("c1_1")["xp"])
	var r_re2: Dictionary = BaseManager.reinforce_unit(st, "c1_1", true)
	assert_true(bool(r_re2["ok"]), "reinforced c1_1 with medicine")
	assert_eq(int(st.get_unit("c1_1")["xp"]), maxi(0, xp1 - 5), "medicine reduced XP dilution to -5")

	# 旅部电报两难抉择：自留九二式步兵炮组建炮排 + 自留密码本降下战警戒
	var tg_gun_id: String = str(st.pending_telegrams[0]["id"])
	var r_tg1: Dictionary = BaseManager.resolve_telegram(st, tg_gun_id, "keep")
	assert_true(bool(r_tg1["ok"]), "kept type92_gun to form artillery platoon")
	assert_eq(st.active_roster().size(), 5, "new artillery platoon joined active roster")
	var tg_code_id: String = str(st.pending_telegrams[0]["id"])
	var r_tg2: Dictionary = BaseManager.resolve_telegram(st, tg_code_id, "keep")
	assert_true(bool(r_tg2["ok"]), "kept codebook for intel alert reduction")
	assert_eq(st.next_alert_modifier, -2, "codebook set next_alert_modifier = -2")

	# 缺粮测试 -> 触发 starving 标记并传入 BaseSupportContext
	st.resources["grain"] = 2
	var rep2: BattleSettlementReport = BattleSettlementReport.new()
	rep2.result = "partial"
	rep2.level_id = "l02_night_depot"
	BaseManager.apply_battle_settlement(st, rep2, [])
	assert_true(st.starving, "insufficient grain triggers starving state")
	var ctx: BaseSupportContext = BaseManager.build_battle_context(st, ["c1_1", "c2_1"])
	assert_true(ctx.starving, "BaseSupportContext carries starving flag into battle")
	assert_eq(ctx.units.size(), 2, "BaseSupportContext built 2 selected units")

	# SaveManager JSON 存档/读档往返（隔离临时目录）
	var tmp_dir: String = "user://test_saves_m3"
	assert_true(SaveManager.save_slot(1, st, tmp_dir), "saved slot 1")
	var loaded: CampaignState = SaveManager.load_slot(1, tmp_dir)
	assert_true(loaded != null, "loaded slot 1")
	assert_eq(loaded.turn_xun, st.turn_xun, "turn_xun preserved")
	assert_eq(loaded.starving, st.starving, "starving preserved")
	assert_eq(loaded.memorial.size(), st.memorial.size(), "memorial preserved")
	assert_eq(loaded.get_resource("prestige"), st.get_resource("prestige"), "prestige preserved")
	assert_true(SaveManager.delete_slot(1, tmp_dir), "cleaned up test save slot")


func test_m32_fatigue_starving_accessories_and_landmines() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLGLLLLL",
		"RRRRRRRR",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 1], [3, 1]],
		"extraction": [[0, 0]],
		"enemies": [
			{"id": "truck", "template": "jp_truck_gun", "at": [0, 2], "role": "convoy", "facing": 0},
			{"id": "esc1", "template": "jp_escort_squad", "at": [4, 1], "role": "escort"},
		],
		"convoy_route": [[0, 2], [1, 2], [2, 2], [3, 2], [4, 2]],
		"loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.starving = true
	# p1 疲惫(fatigue=2) + 携行三八枪与绊发破甲雷；p2 力竭(fatigue=3) + 携行电台
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 100, 0, 6, {}, ["inf", "inf", "eng", "inf", "inf"], 2, ["arisaka_rifle", "tripwire_mine"]))
	ctx.units.append(UnitLoadout.make("p2", "二连", "inf_company", 100, 0, 6, {}, ["inf", "inf", "mg", "inf", "inf"], 3, ["radio_set"]))

	var sim: BattleSim = BattleSim.create(lv, ctx, 3201, true)
	sim.auto_write_report = false
	var p1: UnitState = sim.get_unit(&"p1")
	var p2: UnitState = sim.get_unit(&"p2")

	# 1) 疲劳与缺粮生效校验
	assert_near(p1.max_ap, 5.0, 1e-4, "fatigue 2 -> max_ap 5.0")
	assert_near(p2.max_ap, 4.0, 1e-4, "fatigue 3 -> max_ap 4.0")
	assert_eq(p2.supp_recovery, 0, "fatigue 3 -> supp_recovery 0")
	assert_eq(p1.suppressed_steps(), 1, "starving applies 1 initial suppression")

	# 2) 部署阶段 0 AP 提前在公路 (2,2) 埋设绊发破甲雷
	var mine_hex: Vector2i = HexUtil.offset_to_axial(Vector2i(2, 2))
	var mine_evs: Array[Dictionary] = sim.execute({"type": "place_mine", "unit": &"p1", "hex": [mine_hex.x, mine_hex.y]})
	assert_eq(str(mine_evs[0]["type"]), "mine_placed", "tripwire_mine placed in deployment")
	assert_true(sim.get_state().mines.has(mine_hex), "mine registered on BattleState")
	assert_eq(p1.mines_left.size(), 0, "mine charge consumed")
	sim.execute({"type": "start_battle"})

	# 3) 携行三八式步枪提供 volley +1 偏移；携行电台降低开火警戒 -1
	var pv_v: AttackPreview = sim.preview_attack(&"p1", &"volley", &"esc1")
	var has_rifle_shift: bool = false
	for sh: Dictionary in pv_v.shifts:
		if str(sh["label"]).contains("三八式步枪") and int(sh["value"]) == 1:
			has_rifle_shift = true
	assert_true(has_rifle_shift, "carried arisaka_rifle adds +1 volley shift")
	var alert0: int = sim.get_state().alert
	sim.execute({"type": "attack", "unit": &"p2", "order": &"volley", "target": &"esc1"})
	assert_eq(sim.get_state().alert - alert0, 1, "radio_set reduced volley alert from 2 to 1")

	# 4) 敌方阶段卡车沿公路开上 (2,2) 绊发破甲雷 -> 引爆：杀伤 2 步（1基础+1反车）+ 压制 2 步（直接钉死中断！）
	var truck_before: int = sim.get_unit(&"truck").total_steps()
	sim.enemy_ai_override = func(s: BattleSim) -> void:
		s.execute({"type": "move", "unit": &"truck", "to": mine_hex})
	var end_evs: Array[Dictionary] = sim.end_player_phase()
	var triggered: bool = false
	var trig_supp: int = 0
	for e: Dictionary in end_evs:
		if str(e["type"]) == "mine_triggered" and e["target"] == &"truck":
			triggered = true
			trig_supp = int(e.get("suppressions", 0))
	assert_true(triggered, "enemy truck triggered tripwire_mine mid-move")
	assert_eq(trig_supp, 2, "tripwire_mine inflicted 2 suppressions on detonation")
	assert_false(sim.get_state().mines.has(mine_hex), "mine consumed on detonation")
	var truck_after: UnitState = sim.get_unit(&"truck")
	assert_eq(truck_before - truck_after.total_steps(), 2, "tripwire_mine dealt 2 kills to vehicle")
	assert_eq(truck_after.hex, mine_hex, "truck halted on mine hex")


func test_m33_levels_l02_l03_contracts_and_bot() -> void:
	for lid: String in ["l02_night_depot", "l03_counter_sweep"]:
		var path: String = LevelLoader.level_path_for_id(lid)
		assert_true(FileAccess.file_exists(path), "%s json exists" % lid)
		var lv: Dictionary = LevelLoader.load_level(path)
		assert_eq(str(lv.get("id", "")), lid, "%s id matches" % lid)
		var rows: Array = lv.get("terrain", [])
		assert_eq(rows.size(), 10, "%s has 10 rows" % lid)
		for r: Variant in rows:
			assert_eq(str(r).length(), 14, "%s row width 14" % lid)
		var st: CampaignState = CampaignState.create_new(3301)
		var ctx: BaseSupportContext = BaseManager.build_battle_context(st, ["p_1co", "p_2co", "p_sword", "p_mg"])
		var sim: BattleSim = BattleSim.create(lv, ctx, 3301, false)
		sim.auto_write_report = false
		var phases: int = 0
		while not sim.is_over() and phases < 20:
			PlayerBot.play_phase(sim, &"careful")
			assert_false(PlayerBot.last_phase_hit_cap, "%s PlayerBot no command cap" % lid)
			if sim.is_over():
				break
			sim.end_player_phase()
			assert_false(EnemyAI.last_turn_hit_cap, "%s EnemyAI no command cap" % lid)
			phases += 1
		assert_true(sim.is_over(), "%s battle terminates cleanly" % lid)


func test_m3_audit_fixes_economy_alert_ammo_mines_save_recruit() -> void:
	# 1) 密码本自留 alert_modifier = -2 作为开局警戒吸收缓冲
	var lv: Dictionary = LevelLoader.load_level(LevelLoader.level_path_for_id("l02_night_depot"))
	var st: CampaignState = CampaignState.create_new(4101)
	st.next_alert_modifier = -2
	st.get_unit("c1_1")["equipment"] = ["arisaka_rifle", "stone_mine"]
	var ctx: BaseSupportContext = BaseManager.build_battle_context(st, ["c1_1", "c1_2", "sword", "hmg"])
	var sim: BattleSim = BattleSim.create(lv, ctx, 4101, true)
	sim.auto_write_report = false
	var p1: UnitState = sim.get_unit(&"c1_1")
	assert_eq(p1.mines_left.size(), 1, "c1_1 loaded 1 stone_mine")
	# 部署阶段埋设土雷并开战
	var mh: Vector2i = p1.hex
	var m_evs: Array[Dictionary] = sim.execute({"type": "place_mine", "unit": &"c1_1", "hex": [mh.x, mh.y]})
	assert_eq(str(m_evs[0]["type"]), "mine_placed", "placed stone_mine in deployment")
	sim.execute({"type": "start_battle"})
	assert_eq(sim.get_state().alert, 0, "starts at alert 0 with -2 buffer")
	sim._add_alert(2)
	assert_eq(sim.get_state().alert, 0, "negative alert_modifier=-2 absorbed first 2 alert")
	sim._add_alert(1)
	assert_eq(sim.get_state().alert, 1, "3rd alert point raises alert to 1 after buffer spent")

	# 2) 战后回写剩余弹药与已消耗地雷（保留三八式步枪，移除已用石雷）
	p1.ammo = 2
	var rep: BattleSettlementReport = sim.build_settlement_report()
	rep.result = "victory"
	BaseManager.apply_battle_settlement(st, rep, ["c1_1", "c1_2", "sword", "hmg"])
	assert_eq(int(st.get_unit("c1_1")["ammo"]), 2, "post-battle remaining ammo written back to CampaignState")
	var eq_after: Array = st.get_unit("c1_1")["equipment"]
	assert_true(eq_after.has("arisaka_rifle"), "passive accessory preserved after battle")
	assert_false(eq_after.has("stone_mine"), "consumed mine stripped from equipment after battle")

	# 3) SaveManager autosave 与 slot_1 分离 + JSON int 类型还原
	var tmp_dir: String = "user://test_saves_m3_audit"
	st.turn_xun = 5
	st.memorial.append({"xun": 4, "unit_name": "测试连", "commander_name": "测试员", "fate": "kia", "level_id": "l01"})
	assert_true(SaveManager.save_slot(1, st, tmp_dir), "saved manual slot 1")
	st.turn_xun = 9
	var auto_p: String = SaveManager.save_campaign(st, "autosave", tmp_dir)
	assert_true(auto_p.ends_with("autosave.json"), "autosave writes to dedicated autosave.json")
	var loaded_s1: CampaignState = SaveManager.load_slot(1, tmp_dir)
	var loaded_auto: CampaignState = SaveManager.load_campaign("autosave", tmp_dir)
	assert_eq(loaded_s1.turn_xun, 5, "autosave did not overwrite manual slot 1")
	assert_eq(loaded_auto.turn_xun, 9, "autosave loaded xun 9")
	assert_eq(typeof(loaded_auto.warehouse.get("stone_mine", 0)), TYPE_INT, "warehouse count restored as int")
	assert_eq(typeof(loaded_auto.memorial[0]["xun"]), TYPE_INT, "memorial xun restored as int")
	SaveManager.delete_slot(1, tmp_dir)
	if FileAccess.file_exists(auto_p):
		DirAccess.remove_absolute(auto_p)

	# 4) 全灭防软锁：0 人力时仍可免费紧急征召民兵重建连
	for u: Dictionary in st.roster:
		u["status"] = "kia"
	st.resources["manpower"] = 0
	assert_eq(st.active_roster().size(), 0, "all units kia")
	var r_rec: Dictionary = BaseManager.recruit_company(st)
	assert_true(bool(r_rec["ok"]), "emergency recruit succeeds even with 0 manpower")
	assert_eq(st.active_roster().size(), 1, "active roster restored to 1 company")

	# 5) L01 击杀战利品弹药包数量合理化（不再爆炸成数百条 rifle_ammo）
	var lv1: Dictionary = LevelLoader.load_level(LevelLoader.level_path_for_id("l01_convoy_ambush"))
	var st1: CampaignState = CampaignState.create_new(4102)
	var ctx1: BaseSupportContext = BaseManager.build_battle_context(st1, ["c1_1", "c1_2", "sword", "hmg"])
	var sim1: BattleSim = BattleSim.create(lv1, ctx1, 4102, false)
	sim1.auto_write_report = false
	var ph1: int = 0
	while not sim1.is_over() and ph1 < 20:
		PlayerBot.play_phase(sim1, &"careful")
		if sim1.is_over():
			break
		sim1.end_player_phase()
		ph1 += 1
	var rep1: BattleSettlementReport = sim1.build_settlement_report()
	var rifle_ammo_cnt: int = 0
	for l_item: Variant in rep1.loot:
		if str(l_item) == "rifle_ammo":
			rifle_ammo_cnt += 1
	assert_true(rifle_ammo_cnt <= 25, "normalized rifle_ammo loot packs <= 25 (got %d)" % rifle_ammo_cnt)
