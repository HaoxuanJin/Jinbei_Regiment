extends TestCase
## 2d6 概率枚举、修正明细、战斗结算、压制钉死、弹药与炮楼摧毁单元测试。


func test_dice_math_enumeration_and_naturals() -> void:
	var bands: Array[Dictionary] = [
		{"band": &"miss", "min_total": -99},
		{"band": &"suppress", "min_total": 5},
		{"band": &"hit", "min_total": 7},
		{"band": &"heavy", "min_total": 10},
		{"band": &"critical", "min_total": 12},
	]
	var p0: Array[float] = DiceMath.enumerate(bands, 0, 4, 0)
	var sum0: float = 0.0
	for p: float in p0:
		sum0 += p
	assert_near(sum0, 1.0, 1e-6, "prob sum == 1")
	assert_near(p0[0], 6.0 / 36.0, 1e-6, "miss 6/36")
	assert_near(p0[1], 9.0 / 36.0, 1e-6, "suppress 9/36")
	assert_near(p0[2], 15.0 / 36.0, 1e-6, "hit 15/36")
	assert_near(p0[3], 5.0 / 36.0, 1e-6, "heavy 5/36")
	assert_near(p0[4], 1.0 / 36.0, 1e-6, "crit 1/36")
	# 自然 12 必大成功，自然 2 必未命中
	var p_neg: Array[float] = DiceMath.enumerate(bands, -10, 4, 0)
	assert_near(p_neg[4], 1.0 / 36.0, 1e-6, "nat 12 still critical at -10")
	var p_pos: Array[float] = DiceMath.enumerate(bands, 10, 4, 0)
	assert_near(p_pos[0], 1.0 / 36.0, 1e-6, "nat 2 still miss at +10")


func test_attack_modifiers_and_ambush_first_strike() -> void:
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
	# p1 在高地 (2,1) 距离 e1 (4,2) = 2（volley 射程 3，超过一半 1.5 -> 远距离 -1）
	# 目标在 S（掩护 -1），高地俯射 +1，p2 相邻提供多面夹击 +1，老兵 +1，连长 volley +1 => total = +2
	var prev: AttackPreview = sim.preview_attack(&"p1", &"volley", &"e1")
	assert_true(prev.valid, "volley valid")
	assert_eq(prev.total_modifier, 2, "expected modifier sum +2, got %s" % str(prev.modifiers))
	# p2 在暗沟 (3,1) 与 e1 (4,2) 相邻（dist=1），未开火+隐蔽地形 => 伏击首击 +2；大刀连白刃 +2；白刃不吃掩护 => +4
	var prev_m: AttackPreview = sim.preview_attack(&"p2", &"melee", &"e1")
	assert_true(prev_m.valid, "melee valid")
	assert_eq(prev_m.total_modifier, 4, "sword ambush melee +4, got %s" % str(prev_m.modifiers))
	# 开火后失去伏击首击
	var evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p2", "order": &"feint", "target": &"e1"})
	assert_eq(str(evs[0]["type"]), "attack_resolved", "feint executed")
	var prev_after: AttackPreview = sim.preview_attack(&"p2", &"melee", &"e1")
	assert_eq(prev_after.total_modifier, 2, "ambush bonus gone after firing")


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
		"enemies": [{"id": "blockhouse", "template": "jp_blockhouse", "at": [3, 1], "role": "static", "strength": 1}],
		"convoy_route": [], "loot": [],
		"objectives": [{"id": "destroy_blockhouse", "kind": "secondary", "label": "拔炮楼", "target": "blockhouse"}],
	})
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.units.append(UnitLoadout.make("p1", "一连", "inf_company", 80, 0, 6))
	var sim: BattleSim = BattleSim.create(lv, ctx, 100)
	sim.auto_write_report = false
	sim.enemy_ai_override = func(_s: BattleSim) -> void: pass
	var u: UnitState = sim.get_unit(&"p1")
	# 测试钉死：不能移动、不能白刃，只能佯攻/待命
	u.suppression = 10
	u.pinned = true
	var rej_move: Array[Dictionary] = sim.execute({"type": "move", "unit": &"p1", "to": HexUtil.offset_to_axial(Vector2i(1, 1))})
	assert_eq(str(rej_move[0]["type"]), "command_rejected", "pinned cannot move")
	var rej_melee: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"melee", "target": &"blockhouse"})
	assert_eq(str(rej_melee[0]["type"]), "command_rejected", "pinned cannot melee")
	# 结束回合后压制 -3 -> 7 -> 解除钉死
	sim.end_player_phase()
	assert_eq(u.suppression, 7, "suppression recovered by 3")
	assert_false(u.pinned, "unpinned below 10")
	# 弹药 0 时不能佯攻，只能白刃；歼敌后弹药 +2
	u.ammo = 0
	var rej_feint: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"feint", "target": &"blockhouse"})
	assert_eq(str(rej_feint[0]["type"]), "command_rejected", "0 ammo cannot feint")
	# 连续尝试白刃直到击毁（strength=1，命中即毁；给足够回合或直到毁）
	var destroyed: bool = false
	var terrain_changed: bool = false
	var codebook_spawned: bool = false
	for _r: int in range(6):
		var evs: Array[Dictionary] = sim.execute({"type": "attack", "unit": &"p1", "order": &"melee", "target": &"blockhouse"})
		for e: Dictionary in evs:
			if str(e["type"]) == "unit_destroyed" and e["unit"] == &"blockhouse":
				destroyed = true
			if str(e["type"]) == "terrain_changed" and str(e["code"]) == "V":
				terrain_changed = true
			if str(e["type"]) == "asset_spawned" and str(e["kind"]) == "codebook":
				codebook_spawned = true
		if destroyed:
			break
		sim.end_player_phase()
	assert_true(destroyed, "blockhouse destroyed")
	assert_true(terrain_changed, "blockhouse terrain B->V")
	assert_true(codebook_spawned, "blockhouse dropped codebook")
	assert_eq(sim.get_state().terrain_at(HexUtil.offset_to_axial(Vector2i(3, 1))), "V", "terrain is now V")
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
	assert_eq(u.mp, 5.0, "mp_bonus +1 applied")
	assert_eq(u.ammo, 7, "ammo_bonus +1 applied")
	u.suppression = 10
	u.pinned = true
	sim.end_player_phase()
	# 基础恢复 3 + supp_recovery_bonus 1 = 4 -> 剩余 6
	assert_eq(u.suppression, 6, "supp_recovery_bonus +1 applied (10 - 4 = 6)")
	assert_false(u.pinned, "unpinned")
