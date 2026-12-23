extends TestCase
## M1.5 纯 UoC2 有效兵力比结算、Shifts、朝向侧后弱点、压制钉死、炮楼摧毁与连长 special 单元测试。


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
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 80, 2, 6, cmd))
	ctx.units.append(UnitLoadout.make("p2", "大刀连", "sword_company", 70, 0, 4))
	var sim: BattleSim = BattleSim.create(lv, ctx, 7)
	sim.auto_write_report = false
	# p1 在高地 (2,1) 距 e1 (4,2)=2：掩护 -1, 高地 +1, p2 夹击 +1, 连长 +1, 老兵 +1, 远距离 -1 => total_shifts = +2
	var prev: AttackPreview = sim.preview_attack(&"p1", &"volley", &"e1")
	assert_true(prev.valid, "volley valid")
	assert_eq(prev.total_shifts, 2, "expected shift sum +2, got %s" % str(prev.shifts))
	assert_near(prev.atk_effective, 80.0, 1e-4, "unsuppressed atk_effective == 80")
	assert_gt(float(prev.expected_damage), 0.0, "expected_damage > 0")
	assert_ge(float(prev.expected_damage_max), float(prev.expected_damage_min), "max >= min")

	# 压制 5 -> 有效兵力折损 30%（80 * 0.7 = 56）
	sim.get_unit(&"p1").suppression = 5
	var prev_sup: AttackPreview = sim.preview_attack(&"p1", &"volley", &"e1")
	assert_near(prev_sup.atk_effective, 56.0, 1e-4, "supp 5 -> 70% effective strength")

	# p2 在暗沟 (3,1) 相邻 e1 (4,2)，未开火+隐蔽 => 伏击 +2，大刀连白刃 +2 => +4
	var prev_m: AttackPreview = sim.preview_attack(&"p2", &"melee", &"e1")
	assert_true(prev_m.valid, "melee valid")
	assert_eq(prev_m.total_shifts, 4, "sword ambush melee +4")
	var evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p2", "order": &"feint", "target": &"e1"})
	assert_eq(str(evs[0]["type"]), "attack_resolved", "feint resolved")
	assert_true(evs[0].has("final_odds"), "attack_resolved has UoC2 final_odds")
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
	# 炮楼在 (3,2) 朝西 (facing = 3)
	# (2,2) 在其正前方 -> 0；(4,2) 在其正背面 -> +2 背面破防
	var lv: Dictionary = LevelLoader.fixture_with_defaults({
		"width": 8, "height": 6, "terrain": rows,
		"player_deploy": [[2, 2], [4, 2]],
		"extraction": [[0, 0]],
		"enemies": [{"id": "blockhouse", "template": "jp_blockhouse", "at": [3, 2], "role": "static", "facing": 3}],
		"convoy_route": [], "loot": [],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("front", "正面连", "inf_company", 80, 0, 6))
	ctx.units.append(UnitLoadout.make("rear", "背后连", "inf_company", 80, 0, 6))
	var sim: BattleSim = BattleSim.create(lv, ctx, 15)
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
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 80, 0, 6))
	var sim: BattleSim = BattleSim.create(lv, ctx, 100)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	var u: UnitState = sim.get_unit(&"p1")
	u.suppression = 10
	u.pinned = true
	var rej_move: Array[Dictionary] = sim.execute({"type": "move", "unit": &"p1", "to": HexUtil.offset_to_axial(Vector2i(1, 1))})
	assert_eq(str(rej_move[0]["type"]), "command_rejected", "pinned cannot move")
	var rej_melee: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"melee", "target": &"blockhouse"})
	assert_eq(str(rej_melee[0]["type"]), "command_rejected", "pinned cannot melee")
	# 剩余 >=2 AP 待命休整：立即额外恢复 1 压制 + 回合结束恢复 3 -> 10 - 1 - 3 = 6
	sim.execute({"type": "hold", "unit": &"p1"})
	sim.end_player_phase()
	assert_eq(u.suppression, 6, "hold rest (+1) + round recovery (+3) -> 6")
	assert_false(u.pinned, "unpinned below 10")
	# 弹药 0 不能佯攻，白刃击毁炮楼 -> 地形 B->V + 掉落密码本 + 推迟增援 +1 + 弹药回充 +2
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
		if str(e["type"]) == "terrain_changed" and str(e["code"]) == "V":
			terrain_changed = true
		if str(e["type"]) == "asset_spawned" and str(e["kind"]) == "codebook":
			codebook_spawned = true
		if str(e["type"]) == "reinforcement_delayed":
			delayed = true
	assert_true(destroyed, "blockhouse destroyed")
	assert_true(terrain_changed, "blockhouse terrain B->V")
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
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 80, 0, 6, cmd))
	var sim: BattleSim = BattleSim.create(lv, ctx, 55)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	var u: UnitState = sim.get_unit(&"p1")
	assert_near(u.max_ap, 7.0, 1e-5, "mp_bonus +1 applied to max_ap")
	assert_eq(u.ammo, 7, "ammo_bonus +1 applied")
	u.suppression = 10
	u.pinned = true
	sim.end_player_phase()
	assert_eq(u.suppression, 6, "supp_recovery_bonus +1 applied (10 - 4 = 6)")
	assert_false(u.pinned, "unpinned")
