extends TestCase
## M2.5 纯 UoC2 离散步数战斗、Shifts、朝向侧后弱点、压制钉死、炮楼摧毁与连长 special 单元测试。


func test_uoc2_effective_strength_and_shifts() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLHGLLLL",
		"LLLLSLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 1], [3, 1]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "e1", "template": "jp_escort_squad", "at": [4, 2], "role": "escort"}],
		"convoy_route": [], "loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	var cmd: Dictionary = {"name": "测试连长", "origin": "测试", "traits": [{"id": "sharp", "label": "神枪手", "modifiers": {"volley": 1}}]}
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 100, 2, 6, cmd, ["inf", "inf", "mg", "inf", "inf"]))
	ctx.units.append(UnitLoadout.make("p2", "大刀连", "sword_company", 100, 0, 4, {}, ["inf", "inf", "sword", "inf", "sword"]))
	var sim: BattleSim = BattleSim.create(lv, ctx, 7, false)
	sim.auto_write_report = false
	# p1 在高地 (3,2) 相邻 e1 (4,2) 距 1：使用射程 1 的 mg_suppress（掩护 -1, 高地 +1, p2 夹击 +1, 老兵 +1 => total_shifts = +2）
	sim.get_unit(&"p1").hex = HexUtil.offset_to_axial(Vector2i(3, 2))
	sim.get_state().terrain[HexUtil.offset_to_axial(Vector2i(3, 2))] = "H"
	var prev: AttackPreview = sim.preview_attack(&"p1", &"mg_suppress", &"e1")
	assert_true(prev.valid, "mg_suppress valid at dist 1")
	assert_eq(prev.total_shifts, 2, "expected shift sum +2, got %s" % str(prev.shifts))
	assert_near(prev.atk_effective, 5.35, 1e-4, "unsuppressed atk_effective == 5.35")
	assert_ge(float(prev.expected_kills_max), float(prev.expected_kills_min), "max >= min")
	# 射程 1 的 volley 与 mg_suppress 在距离 2 均不可用
	sim.get_unit(&"p1").hex = HexUtil.offset_to_axial(Vector2i(2, 1))
	var prev_far: AttackPreview = sim.preview_attack(&"p1", &"volley", &"e1")
	assert_false(prev_far.valid, "volley (range 1) invalid at dist 2")
	var prev_mg_far: AttackPreview = sim.preview_attack(&"p1", &"mg_suppress", &"e1")
	assert_false(prev_mg_far.valid, "mg_suppress (range 1) invalid at dist 2")
	sim.get_unit(&"p1").hex = HexUtil.offset_to_axial(Vector2i(3, 2))

	# 压制最右侧 2 个 inf 步数 -> 有效兵力 5.35 - 2.0 = 3.35
	sim.get_unit(&"p1").apply_step_suppressions(2)
	var prev_sup: AttackPreview = sim.preview_attack(&"p1", &"mg_suppress", &"e1")
	assert_near(prev_sup.atk_effective, 3.35, 1e-4, "2 inf suppressed -> 3.35 effective strength")
	# 复位 p1 回 (2,1)，确保下面测 p2 单兵伏击白刃不叠 p1 夹击
	sim.get_unit(&"p1").hex = HexUtil.offset_to_axial(Vector2i(2, 1))

	# p2 在暗沟 (3,1) 相邻 e1 (4,2)，未开火+隐蔽 => 伏击 +2，大刀连白刃 +2 => +4
	var prev_m: AttackPreview = sim.preview_attack(&"p2", &"melee", &"e1")
	assert_true(prev_m.valid, "melee valid")
	assert_eq(prev_m.total_shifts, 4, "sword ambush melee +4")
	var evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p2", "order": &"feint", "target": &"e1"})
	assert_eq(str(evs[0]["type"]), "attack_resolved", "feint resolved")
	assert_true(evs[0].has("steps_killed"), "attack_resolved has steps_killed")
	assert_true(evs[0].has("steps_suppressed"), "attack_resolved has steps_suppressed")
	var prev_after: AttackPreview = sim.preview_attack(&"p2", &"melee", &"e1")
	assert_eq(prev_after.total_shifts, 2, "ambush bonus gone after firing")


func test_facing_flank_and_rear_shifts_on_blockhouse() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLBLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 2], [4, 2]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "blockhouse", "template": "jp_blockhouse", "at": [3, 2], "role": "static", "facing": 3}],
		"convoy_route": [], "loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("front", "正面连", "inf_company", 100, 0, 6))
	ctx.units.append(UnitLoadout.make("rear", "背后连", "inf_company", 100, 0, 6))
	var sim: BattleSim = BattleSim.create(lv, ctx, 15, false)
	sim.auto_write_report = false
	var pf: AttackPreview = sim.preview_attack(&"front", &"volley", &"blockhouse")
	var pr: AttackPreview = sim.preview_attack(&"rear", &"volley", &"blockhouse")
	assert_eq(pr.total_shifts - pf.total_shifts, 2, "rear attack gets +2 shift over front")


func test_pinned_ammo_kill_refill_and_blockhouse_destruction() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLBLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 1]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "blockhouse", "template": "jp_blockhouse", "at": [3, 1], "role": "static", "strength": 1, "facing": 3}],
		"convoy_route": [], "loot": [],
		"objectives": [{"id": "destroy_blockhouse", "kind": "secondary", "label": "拔炮楼", "target": "blockhouse"}],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 100, 0, 6, {}, ["inf", "inf", "eng", "inf", "inf"]))
	var sim: BattleSim = BattleSim.create(lv, ctx, 100, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	var u: UnitState = sim.get_unit(&"p1")
	# 压制全部 5 步 -> 钉死
	u.apply_step_suppressions(5)
	assert_true(u.pinned, "all steps suppressed -> pinned")
	var rej_move: Array[Dictionary] = sim.execute({"type": "move", "unit": &"p1", "to": HexUtil.offset_to_axial(Vector2i(1, 1))})
	assert_eq(str(rej_move[0]["type"]), "command_rejected", "pinned cannot move")
	var rej_melee: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"melee", "target": &"blockhouse"})
	assert_eq(str(rej_melee[0]["type"]), "command_rejected", "pinned cannot melee")
	# 剩余 >=2 AP 待命休整 (+1) + 回合结束自然恢复 (+1) -> 共恢复 2 步，剩 3 步压制，解除钉死
	sim.execute({"type": "hold", "unit": &"p1"})
	sim.end_player_phase()
	assert_eq(u.suppressed_steps(), 3, "hold rest (+1) + round recovery (+1) -> 3 suppressed")
	assert_false(u.pinned, "unpinned when active_steps > 0")
	# 弹药 0 不能佯攻，白刃击毁 1 步炮楼 -> 地形 B->V + 掉落密码本 + 推迟增援 +1 + 弹药回充 +2
	u.ammo = 0
	var rej_feint: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"feint", "target": &"blockhouse"})
	assert_eq(str(rej_feint[0]["type"]), "command_rejected", "0 ammo cannot feint")
	var base_reinf: int = sim.get_state().next_reinforcement_round()
	var evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"melee", "target": &"blockhouse"})
	var destroyed: bool = false
	var terrain_changed: bool = false
	var codebook_spawned: bool = false
	var delayed: bool = false
	for e: Dictionary in evs:
		if str(e["type"]) == "unit_destroyed" and e["unit"] == &"blockhouse":
			destroyed = true
		if str(e["type"]) == "terrain_changed" and str(e["code"]) == "V_RUIN":
			terrain_changed = true
		if str(e["type"]) == "asset_spawned" and str(e["kind"]) == "codebook":
			codebook_spawned = true
		if str(e["type"]) == "reinforcement_delayed":
			delayed = true
	assert_true(destroyed, "blockhouse destroyed")
	assert_true(terrain_changed, "blockhouse terrain B->V_RUIN")
	assert_true(codebook_spawned, "blockhouse dropped codebook")
	assert_true(delayed, "destroying blockhouse delayed reinforcement")
	assert_eq(sim.get_state().next_reinforcement_round(), base_reinf + 1, "reinforcement delayed by +1")
	assert_eq(u.ammo, 2, "kill refilled +2 ammo from 0")
	assert_eq(sim.get_state().objective_state(&"destroy_blockhouse"), &"completed", "secondary objective completed")


func test_commander_special_supp_recovery_bonus() -> void:
	var lv: Dictionary = LevelLoader.fixture_with_defaults({"enemies": []})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	var cmd: Dictionary = {
		"name": "稳重连长",
		"origin": "测试",
		"traits": [{"id": "steady", "label": "稳如磐石", "modifiers": {}, "special": {"supp_recovery_bonus": 1, "mp_bonus": 1, "ammo_bonus": 1}}],
	}
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 100, 0, 6, cmd))
	var sim: BattleSim = BattleSim.create(lv, ctx, 55, false)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	var u: UnitState = sim.get_unit(&"p1")
	assert_near(u.max_ap, 7.0, 1e-5, "mp_bonus +1 applied to max_ap")
	assert_eq(u.ammo, 7, "ammo_bonus +1 applied")
	u.apply_step_suppressions(5)
	assert_true(u.pinned, "pinned")
	sim.end_player_phase()
	# 基础恢复 1 + steady 1 = 2 -> 剩 3 步压制
	assert_eq(u.suppressed_steps(), 3, "steady +1 recovery -> 3 suppressed remaining")
	assert_false(u.pinned, "unpinned")


func test_m28_range12_two_way_counter_and_positive_defense_labels() -> void:
	var rows: Array = [
		"LLLLLLLL",
		"LLLLLLLL",
		"LLVLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
		"LLLLLLLL",
	]
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[1, 2], [0, 2]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "e1", "template": "jp_escort_squad", "at": [2, 2], "role": "escort"}],
		"convoy_route": [], "loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("sw", "大刀连", "sword_company", 100, 0, 4, {}, ["inf", "inf", "sword", "inf", "sword"]))
	ctx.units.append(UnitLoadout.make("hmg", "重火力排", "mg_platoon", 80, 0, 8, {}, ["mg", "inf", "mortar", "inf"]))
	var sim: BattleSim = BattleSim.create(lv, ctx, 28, false)
	sim.auto_write_report = false
	var sw: UnitState = sim.get_unit(&"sw")
	var e1: UnitState = sim.get_unit(&"e1")

	# 1) M2.9 射程校验：常规与机枪 1 格、仅迫击炮 2 格
	assert_eq(int(sim.get_order_def(&"volley")["range"]), 1, "volley range == 1")
	assert_eq(int(sim.get_order_def(&"feint")["range"]), 1, "feint range == 1")
	assert_eq(int(sim.get_order_def(&"ambush")["range"]), 1, "ambush range == 1")
	assert_eq(int(sim.get_order_def(&"melee")["range"]), 1, "melee range == 1")
	assert_eq(int(sim.get_order_def(&"mg_suppress")["range"]), 1, "mg_suppress range == 1")
	assert_eq(int(sim.get_order_def(&"grenadier")["range"]), 2, "grenadier range == 2")

	# 2) 正向防御文案校验：目标在 V（防御 +2）
	var pv_v: AttackPreview = sim.preview_attack(&"sw", &"volley", &"e1")
	var has_pos_def_label: bool = false
	for sh: Dictionary in pv_v.shifts:
		if str(sh["label"]).contains("敌方地形防御 +2"):
			has_pos_def_label = true
	assert_true(has_pos_def_label, "shift label uses positive defense '+2'")

	# 3) 仅 2 格远程迫击炮免反击；1 格机枪在距离 2 不可用
	var pv_mg_far: AttackPreview = sim.preview_attack(&"hmg", &"mg_suppress", &"e1")
	assert_false(pv_mg_far.valid, "mg_suppress invalid at dist 2")
	var pv_gr: AttackPreview = sim.preview_attack(&"hmg", &"grenadier", &"e1")
	assert_true(pv_gr.valid, "grenadier valid at dist 2")
	assert_eq(pv_gr.expected_counter_kills, 0, "range 2 grenadier 0 counter kills")
	assert_eq(pv_gr.expected_counter_suppressions, 0, "range 2 grenadier 0 counter supps")
	assert_true(pv_gr.counter_exempt_reason.contains("免反击"), "range 2 grenadier shows exempt reason")
	assert_true(pv_gr.retreat_prob >= 0 and pv_gr.retreat_prob <= 100, "retreat_prob in 0..100")
	assert_true(pv_gr.bugle_prob >= 0 and pv_gr.bugle_prob <= 100, "bugle_prob in 0..100")

	# 4) 1 格齐射/白刃硬冲满编未压制敌军必须承受反击（kills + supps > 0）
	var pv_melee: AttackPreview = sim.preview_attack(&"sw", &"melee", &"e1")
	assert_eq(pv_melee.counter_exempt_reason, "", "melee vs active enemy not exempt")
	assert_gt(float(pv_melee.expected_counter_kills + pv_melee.expected_counter_suppressions), 0.0, "melee vs full enemy expects counter")
	var sw_steps_before: int = sw.total_steps()
	var sw_active_before: int = sw.active_steps()
	sim.execute({"type": "attack", "unit": &"sw", "order": &"melee", "target": &"e1"})
	assert_true(sw.total_steps() < sw_steps_before or sw.active_steps() < sw_active_before, "attacker actually suffered counter damage/suppression")

	# 5) 敌军被钉死后，1 格交火免反击
	if e1.is_active():
		e1.apply_step_suppressions(e1.active_steps())
		assert_true(e1.pinned, "e1 pinned")
		var pv_pinned: AttackPreview = sim.preview_attack(&"sw", &"volley", &"e1")
		assert_eq(pv_pinned.expected_counter_kills, 0, "pinned target 0 counter kills")
		assert_eq(pv_pinned.expected_counter_suppressions, 0, "pinned target 0 counter supps")
		assert_true(pv_pinned.counter_exempt_reason.contains("钉死"), "pinned target exempt reason")
