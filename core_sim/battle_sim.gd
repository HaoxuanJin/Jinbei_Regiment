class_name BattleSim
extends RefCounted
## M2.5 战斗逻辑唯一入口（UoC2 圆点步数制 + 特种穿插消耗 + 溃军俘虏情报 + 战前部署 + 6 AP 统一池）。
## 纯逻辑：不引用 Node/场景/Input；随机只走 SimRng。

const ENEMY_AI_PATH: String = "res://core_sim/ai/enemy_ai.gd"
const LOOT_TABLE_PATH: String = "res://core_sim/meta/loot_table.gd"
const MAX_ENEMY_COMMANDS: int = 400
const PRIMARY_OBJECTIVE: StringName = &"capture_gun"
const NO_HEX: Vector2i = Vector2i(-9999, -9999)

var _state: BattleState = BattleState.new()
var _rng: SimRng = SimRng.new(0)
var _seed: int = 0
var _sinks: Array = []
var _log: Array[Dictionary] = []
var _initial_events: Array[Dictionary] = []
var _items: Dictionary = {}
var _rules: Dictionary = {}
var _mods: Dictionary = {}
var _uoc2: Dictionary = {}
var _step_weights: Dictionary = {}
var _straggler_cfg: Dictionary = {}
var _pending_alert_mod: int = 0
var _alert_buffer: int = 0
var _asset_counter: int = 0
var _straggler_counter: int = 0
var _enemy_cmds: int = 0
var _loot_drops: Array[String] = []
var _last_move: Dictionary = {}

var auto_write_report: bool = true
var report_path: String = ""
var enemy_ai_override: Callable = Callable()


# =====================================================================
# 构造
# =====================================================================

static func create(level: Dictionary, ctx: BaseSupportContext, rng_seed: int, start_in_deployment: bool = true) -> BattleSim:
	var sim: BattleSim = BattleSim.new()
	sim._seed = rng_seed
	sim._rng = SimRng.new(rng_seed)
	var lv: Dictionary = LevelLoader.with_data(level)
	var c: BaseSupportContext = ctx if ctx != null else BaseSupportContext.make_default(sim._rng)
	sim._setup(lv, c, start_in_deployment)
	return sim


func _setup(lv: Dictionary, ctx: BaseSupportContext, start_in_deployment: bool) -> void:
	var st: BattleState = _state
	st.level_id = str(lv.get("id", ""))
	st.level_name = str(lv.get("name", ""))
	st.width = int(lv.get("width", 14))
	st.height = int(lv.get("height", 10))
	st.turn_limit = int(lv.get("turn_limit", 14))
	st.convoy_speed = int(lv.get("convoy_speed", 4))
	# 地形表
	var tt: Dictionary = lv.get("terrain_table", {})
	for code: Variant in tt.keys():
		st.terrain_table[str(code)] = _normalize_terrain(str(code), tt[code])
	# 地形格
	var rows: Array = lv.get("terrain", [])
	for row: int in range(mini(rows.size(), st.height)):
		var line: String = str(rows[row])
		for col: int in range(mini(line.length(), st.width)):
			st.terrain[HexUtil.offset_to_axial(Vector2i(col, row))] = line[col]
	var eo: Variant = lv.get("elevation_overrides", [])
	if eo is Array:
		for e: Variant in eo:
			if e is Dictionary:
				st.elevation[_off((e as Dictionary).get("at", [0, 0]))] = int((e as Dictionary).get("elevation", 0))
	elif eo is Dictionary:
		for k: Variant in (eo as Dictionary).keys():
			var parts: PackedStringArray = str(k).split(",")
			if parts.size() == 2:
				st.elevation[HexUtil.offset_to_axial(Vector2i(int(parts[0]), int(parts[1])))] = int((eo as Dictionary)[k])
	# 指令与 UoC2 参数
	var od: Dictionary = lv.get("orders_data", {})
	st.orders_table = od.get("orders", {})
	_mods = od.get("modifiers", {})
	_rules = od.get("rules", {})
	_uoc2 = od.get("uoc2", SimDefaults.orders_data()["uoc2"])
	_step_weights = od.get("step_weights", SimDefaults.orders_data()["step_weights"])
	_straggler_cfg = od.get("stragglers", SimDefaults.orders_data()["stragglers"])
	st.unit_templates = lv.get("unit_templates", {})
	_items = lv.get("items_table", {})
	# 区域
	for p: Variant in lv.get("player_deploy", []):
		st.deploy_hexes.append(_off(p))
	for p: Variant in lv.get("extraction", []):
		st.extraction_hexes.append(_off(p))
	for p: Variant in lv.get("convoy_route", []):
		st.convoy_route.append(_off(p))
	# 敌方单位
	var enemy_units: Array[UnitState] = []
	for e: Variant in lv.get("enemies", []):
		var ed: Dictionary = e
		var facing_ov: int = int(ed["facing"]) if ed.has("facing") else -1
		var e_steps: Array = ed.get("steps", []) if ed.get("steps", []) is Array else []
		var eu: UnitState = _make_unit(StringName(str(ed.get("id", ""))), str(ed.get("name", "")), str(ed.get("template", "")),
			&"enemy", StringName(str(ed.get("role", ""))), _off(ed.get("at", [0, 0])), int(ed.get("strength", -1)), 0, -1, {}, facing_ov, e_steps)
		enemy_units.append(eu)
	# 我方单位
	st.starving = ctx.starving
	st.tactical_cards = ctx.tactical_cards.duplicate()
	st.hq_cp_max = maxi(1, ctx.hq_cp_max)
	st.hq_cp = st.hq_cp_max
	for lo: UnitLoadout in ctx.units:
		var hex: Vector2i = _pick_deploy_hex(enemy_units)
		var u: UnitState = _make_unit(StringName(lo.id), lo.name, lo.template, &"player", &"", hex, lo.strength, lo.veterancy, lo.ammo, lo.commander, -1, lo.steps, lo.fatigue, lo.equipment)
		if ctx.starving and u.active_steps() > 1:
			u.apply_step_suppressions(1)
		_add_unit(u)
	for eu2: UnitState in enemy_units:
		_add_unit(eu2)
	# 战利品
	for l: Variant in lv.get("loot", []):
		var ld: Dictionary = l
		_new_asset(str(ld.get("item", "light_arms")), _off(ld.get("at", [0, 0])))
	# 增援
	var rf: Dictionary = lv.get("reinforcement", {})
	var entry: Array[Vector2i] = []
	for p: Variant in rf.get("entry", []):
		entry.append(_off(p))
	var thresholds: Array[int] = []
	for t: Variant in rf.get("thresholds", [4, 8, 12]):
		thresholds.append(int(t))
	var comp: Array[String] = []
	for c: Variant in rf.get("composition", []):
		comp.append(str(c))
	st.reinforcement = {
		"base_round": int(rf.get("base_round", 9)), "warn_ahead": int(rf.get("warn_ahead", 3)),
		"min_warn": int(rf.get("min_warn_ahead", 2)), "min_round": int(rf.get("earliest_round", 5)),
		"thresholds": thresholds, "entry": entry, "composition": comp,
		"arrive_round": int(rf.get("base_round", 9)), "thresholds_crossed": 0, "delay_bonus": 0,
		"warned": false, "warn_round": -1, "arrived": comp.is_empty(),
	}
	# 目标
	for o: Variant in lv.get("objectives", []):
		var odict: Dictionary = o
		var oid: StringName = StringName(str(odict.get("id", "")))
		st.objectives[oid] = {
			"id": oid, "label": str(odict.get("label", oid)),
			"type": StringName(str(odict.get("kind", odict.get("type", "secondary")))),
			"state": &"active", "progress": 0, "count": int(odict.get("count", 1)),
			"source": StringName(str(odict.get("source", ""))), "asset": str(odict.get("asset", "")),
			"target": StringName(str(odict.get("target", ""))),
		}
	# 开局阶段
	_pending_alert_mod = ctx.alert_modifier
	_sinks.append(_initial_events)
	if start_in_deployment:
		st.current_round = 0
		st.phase = &"deployment"
		_emit({"type": "phase_changed", "phase": "deployment"})
	else:
		_begin_battle_phase()
	_sinks.pop_back()


func _begin_battle_phase() -> void:
	_state.current_round = 1
	_state.phase = &"player"
	_emit({"type": "round_started", "round": 1})
	_emit({"type": "phase_changed", "phase": "player"})
	if _pending_alert_mod > 0:
		_add_alert(_pending_alert_mod)
	elif _pending_alert_mod < 0:
		_alert_buffer += absi(_pending_alert_mod)
	_pending_alert_mod = 0
	_update_reinforcements(false)


func _normalize_terrain(code: String, raw: Variant) -> Dictionary:
	var d: Dictionary = raw if raw is Dictionary else {}
	var move_cost: float = float(d.get("move_cost", 1.0))
	return {
		"code": code, "name": str(d.get("name", code)), "move_cost": move_cost,
		"road_move_cost": float(d.get("road_move_cost", d.get("road_cost", move_cost))),
		"gully_move_cost": float(d.get("gully_move_cost", 1.0 if code == "G" else move_cost)),
		"cover": int(d.get("cover", 0)), "blocks_los": bool(d.get("blocks_los", false)),
		"concealment": bool(d.get("concealment", false)), "elevation": int(d.get("elevation", 0)),
		"passable": bool(d.get("passable", true)),
		"vehicle_passable": bool(d.get("vehicle_passable", code != "R_BROKEN" and code != "B" and code != "W")),
		"entrenchable": bool(d.get("entrenchable", code in ["L", "G", "S", "H", "S_BURNT"])),
		"road": bool(d.get("road", code == "R")),
		"destroyed_to": str(d.get("destroyed_to", "")),
		"burnt_to": str(d.get("burnt_to", "S_BURNT" if code == "S" else "")),
		"ruined_to": str(d.get("ruined_to", "V_RUIN" if code == "V" else "")),
		"sabotage_to": str(d.get("sabotage_to", "R_BROKEN" if code == "R" else "")),
		"hard_block": bool(d.get("hard_block", code == "B")),
	}


func _pick_deploy_hex(extra_blockers: Array[UnitState]) -> Vector2i:
	for h: Vector2i in _state.deploy_hexes:
		var taken: bool = _state.unit_at(h) != null
		for b: UnitState in extra_blockers:
			if b.hex == h:
				taken = true
		if not taken and _state.is_passable(h):
			return h
	var origin: Vector2i = _state.deploy_hexes[0] if not _state.deploy_hexes.is_empty() else Vector2i.ZERO
	return _nearest_free(origin, false)


func _nearest_free(origin: Vector2i, road_pref: bool) -> Vector2i:
	for radius: int in range(0, 20):
		var ring: Array[Vector2i] = HexUtil.hexes_in_range(origin, radius)
		ring.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
		if road_pref:
			for h: Vector2i in ring:
				if _state.is_passable(h) and _state.is_road(h) and _state.unit_at(h) == null:
					return h
		for h: Vector2i in ring:
			if _state.is_passable(h) and _state.unit_at(h) == null:
				return h
	return origin


func _template(tid: String) -> Dictionary:
	if _state.unit_templates.has(tid):
		return _state.unit_templates[tid]
	var aliases: Dictionary = {"hmg_platoon": "mg_platoon", "infantry_company": "inf_company"}
	if aliases.has(tid) and _state.unit_templates.has(aliases[tid]):
		return _state.unit_templates[aliases[tid]]
	return {}


func _make_unit(id: StringName, uname: String, tid: String, faction: StringName, role: StringName, hex: Vector2i,
		strength: int, veterancy: int, ammo: int, commander: Dictionary, facing_ov: int = -1, steps_ov: Array = [],
		fatigue_lv: int = 0, equip_list: Array = []) -> UnitState:
	var tpl: Dictionary = _template(tid)
	var u: UnitState = UnitState.new()
	u.id = id
	u.name = uname if uname != "" else str(tpl.get("name", String(id)))
	u.template = StringName(tid)
	u.faction = faction
	u.role = role
	for t: Variant in tpl.get("tags", []):
		u.tags.append(StringName(str(t)))
	u.hex = hex
	# 初始化离散步数队列
	var step_kinds: Array = []
	if not steps_ov.is_empty():
		step_kinds = steps_ov.duplicate()
	elif tpl.has("steps") and tpl["steps"] is Array and not (tpl["steps"] as Array).is_empty():
		step_kinds = (tpl["steps"] as Array).duplicate()
	else:
		var def_str: int = strength if strength > 0 else int(tpl.get("strength", 60))
		var cnt: int = maxi(1, ceili(float(def_str) / 20.0))
		var def_kind: String = "vehicle" if u.has_tag(&"vehicle") else "inf"
		for _i: int in range(cnt):
			step_kinds.append(def_kind)
	# 测试夹具显式传入极低 strength（如 strength: 1）时缩减为 1 步便于单次击毁测试
	if strength > 0 and strength < 20 and steps_ov.is_empty():
		step_kinds = [step_kinds[0]]
	u.init_steps(step_kinds)
	u.commander = commander.duplicate(true)
	u.ammo_initial = int(tpl.get("ammo", 6))
	u.ammo = ammo if ammo >= 0 else u.ammo_initial
	u.immobile = bool(tpl.get("immobile", false)) or u.has_tag(&"static")
	u.max_ap = float(tpl.get("max_ap", _rules.get("default_max_ap", 6.0)))
	if not u.immobile:
		u.max_ap = maxf(1.0, u.max_ap + float(_commander_special(u, "mp_bonus")))
	# M3.2 疲劳惩罚（2 级疲惫 -1 AP；3+ 级力竭 -2 AP 且恢复 -1）
	u.fatigue = maxi(0, fatigue_lv)
	if not u.immobile and u.fatigue >= 2:
		u.max_ap = maxf(2.0, u.max_ap - (2.0 if u.fatigue >= 3 else 1.0))
	u.drag_max_ap = float(tpl.get("drag_max_ap", _rules.get("drag_max_ap", 4.0)))
	u.ap = u.effective_max_ap()
	u.mp = 0.0 if u.immobile else u.max_ap
	# M3.2 连队携行配件与土造地雷初始化
	var acc_defs: Dictionary = BaseManager.equipment_data().get("accessories", {})
	for eq_v: Variant in equip_list:
		var eq_id: String = str(eq_v)
		u.equipment.append(eq_id)
		var adef: Variant = acc_defs.get(eq_id, null)
		if adef is Dictionary and str((adef as Dictionary).get("kind", "")) == "mine":
			var ch: int = maxi(1, int((adef as Dictionary).get("charges", 1)))
			for _ci: int in range(ch):
				u.mines_left.append(eq_id)
	var ab: int = _commander_special(u, "ammo_bonus")
	if ab != 0 and u.faction == &"player":
		u.ammo_initial = maxi(0, u.ammo_initial + ab)
		u.ammo = maxi(0, u.ammo + ab)
	u.def_mult = float(tpl.get("def_mult", 1.0))
	u.armor = int(tpl.get("armor", 0))
	u.anti_tank = int(tpl.get("anti_tank", 0))
	u.has_facing = bool(tpl.get("has_facing", false))
	u.facing = posmod(facing_ov if facing_ov >= 0 else int(tpl.get("default_facing", 0)), 6)
	u.veterancy = veterancy
	u.can_drag = bool(tpl.get("can_drag", false))
	for o: Variant in tpl.get("orders", []):
		var os: StringName = StringName(str(o))
		if not u.orders.has(os):
			u.orders.append(os)
	# 步数槽位自带的特种技能自动纳入指令池（是否可用仍由 requires_active_step 控制）
	if u.has_step_kind(&"mg") and not u.orders.has(&"mg_suppress"):
		u.orders.append(&"mg_suppress")
	if u.has_step_kind(&"eng") and not u.orders.has(&"sabotage_road"):
		u.orders.append(&"sabotage_road")
	if u.has_step_kind(&"mortar") and not u.orders.has(&"grenadier"):
		u.orders.append(&"grenadier")
	u.supp_recovery = int(tpl.get("suppression_recovery", _rules.get("step_recovery_default", 1)))
	if u.fatigue >= 3:
		u.supp_recovery = maxi(0, u.supp_recovery - 1)
	u.road_only = bool(tpl.get("road_only", false))
	u.exerts_zoc = bool(tpl.get("zoc", true))
	return u


func _add_unit(u: UnitState) -> void:
	var base: StringName = u.id if u.id != &"" else StringName(String(u.template))
	var id: StringName = base
	var n: int = 2
	while _state.units.has(id):
		id = StringName("%s_%d" % [base, n])
		n += 1
	u.id = id
	_state.units[id] = u
	_state.unit_order.append(id)


func _new_asset(kind: String, hex: Vector2i) -> StringName:
	_asset_counter += 1
	var item: Dictionary = _items.get(kind, {})
	var id: StringName = StringName("%s_%d" % [kind, _asset_counter])
	var drag_tags: Array[StringName] = []
	for t: Variant in item.get("draggable_by_tags", ["infantry_company"]):
		drag_tags.append(StringName(str(t)))
	_state.assets[id] = {
		"id": id, "kind": kind, "name": str(item.get("name", kind)), "hex": hex,
		"heavy": str(item.get("weight", "light")) == "heavy", "carried_by": &"", "status": &"map",
		"draggable_by_tags": drag_tags,
	}
	return id


func _off(v: Variant) -> Vector2i:
	return HexUtil.offset_to_axial(HexUtil.from_array(v))


# =====================================================================
# 公共查询
# =====================================================================

func get_state() -> BattleState:
	return _state


func get_rng() -> SimRng:
	return _rng


func get_seed() -> int:
	return _seed


func get_initial_events() -> Array[Dictionary]:
	return _initial_events.duplicate(true)


func get_event_log() -> Array[Dictionary]:
	return _log


func get_unit(unit_id: StringName) -> UnitState:
	return _state.get_unit(unit_id)


func get_unit_ids(faction: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _state.unit_order:
		var u: UnitState = _state.units[id]
		if u.faction == faction and u.is_active():
			out.append(id)
	return out


func has_los(from: Vector2i, to: Vector2i) -> bool:
	return LineOfSight.has_los(_state, from, to)


func is_over() -> bool:
	return _state.over


func get_reachable(unit_id: StringName) -> Dictionary:
	var u: UnitState = _state.get_unit(unit_id)
	if u == null or _move_block_reason(u) != "":
		return {}
	return Pathfinder.reachable(_state, u)


func get_reachable_ignoring_ap(unit_id: StringName) -> Dictionary:
	var u: UnitState = _state.get_unit(unit_id)
	if u == null or not u.is_active():
		return {}
	return Pathfinder.reachable(_state, u, u.effective_max_ap())


func get_move_path(unit_id: StringName, to: Vector2i) -> Array[Vector2i]:
	var u: UnitState = _state.get_unit(unit_id)
	if u == null or _move_block_reason(u) != "":
		return []
	var sr: Dictionary = Pathfinder.search(_state, u)
	return Pathfinder.build_path(sr, u.hex, to)


func get_order_def(order: StringName) -> Dictionary:
	return _state.orders_table.get(String(order), {})


func _has_required_step(u: UnitState, step_kind: String) -> bool:
	if step_kind == "":
		return true
	var sk: StringName = StringName(step_kind)
	if u.has_active_step(sk):
		return true
	# 边三轮车载机枪：[armor] 活跃即可发射机枪压制
	if sk == &"mg" and u.has_tag(&"mg") and u.has_active_step(&"armor"):
		return true
	return false


func _default_ranged_order(u: UnitState) -> StringName:
	for cand: StringName in [&"mg_suppress", &"volley", &"grenadier", &"feint", &"ambush", &"melee"]:
		if not u.orders.has(cand):
			continue
		var od: Dictionary = get_order_def(cand)
		var req: String = str(od.get("requires_active_step", ""))
		if req != "" and not _has_required_step(u, req):
			continue
		return cand
	for o: StringName in u.orders:
		var od2: Dictionary = get_order_def(o)
		if str(od2.get("kind", "")) == "attack":
			return o
	return &""


func get_attack_range_info(unit_id: StringName, order: StringName = &"") -> Dictionary:
	var los_list: Array[Vector2i] = []
	var blk_list: Array[Vector2i] = []
	var u: UnitState = _state.get_unit(unit_id)
	if u == null or not u.is_active():
		return {"in_range_los": los_list, "in_range_blocked": blk_list, "range": 0}
	var ord: StringName = order if order != &"" else _default_ranged_order(u)
	var od: Dictionary = get_order_def(ord)
	if od.is_empty() or str(od.get("kind", "")) != "attack":
		return {"in_range_los": los_list, "in_range_blocked": blk_list, "range": 0}
	var rng_max: int = int(od.get("range", 1))
	var indirect: bool = bool(od.get("indirect", false))
	var check_arc: bool = u.has_facing and (u.immobile or u.overwatch)
	for h: Vector2i in HexUtil.hexes_in_range(u.hex, rng_max):
		if h == u.hex or not _state.in_bounds(h):
			continue
		if check_arc and not HexUtil.in_front_arc(u.hex, u.facing, h):
			continue
		if rng_max <= 1 or indirect or has_los(u.hex, h):
			los_list.append(h)
		else:
			blk_list.append(h)
	return {"in_range_los": los_list, "in_range_blocked": blk_list, "range": rng_max}


func get_enemy_threat_map() -> Dictionary:
	var threat: Dictionary = {}
	for e: UnitState in _state.active_units(&"enemy"):
		if e.ammo <= 0:
			continue
		var info: Dictionary = get_attack_range_info(e.id, &"")
		for h: Vector2i in info["in_range_los"]:
			threat[h] = int(threat.get(h, 0)) + 1
	return threat


func can_undo_move() -> bool:
	return _state.phase == &"player" and not _state.over and not _last_move.is_empty()


func undo_last_move() -> Array[Dictionary]:
	if not can_undo_move():
		var rej: Array[Dictionary] = [{"type": "command_rejected", "reason": "无可撤销的移动"}]
		return rej
	var snap: Dictionary = _last_move
	_last_move = {}
	var u: UnitState = _state.get_unit(snap["unit"])
	if u == null or not u.is_active():
		var rej2: Array[Dictionary] = [{"type": "command_rejected", "reason": "单位状态已变化"}]
		return rej2
	var sink: Array[Dictionary] = []
	_sinks.append(sink)
	u.hex = snap["hex"]
	u.ap = float(snap["ap"])
	u.facing = int(snap["facing"])
	if bool(snap["entrenched"]) and not u.entrenched:
		u.entrenched = true
		_emit({"type": "unit_entrenched", "unit": u.id, "active": true})
	if bool(snap["overwatch"]) and not u.overwatch:
		u.overwatch = true
		_emit({"type": "overwatch_set", "unit": u.id})
	if u.is_dragging() and _state.assets.has(u.dragging):
		_state.assets[u.dragging]["hex"] = u.hex
	_emit({"type": "move_undone", "unit": u.id, "to": u.hex, "ap": u.ap})
	_sinks.pop_back()
	return sink


func get_legal_orders(unit_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var u: UnitState = _state.get_unit(unit_id)
	if u == null:
		return out
	if _state.phase == &"deployment":
		if not _state.over and u.is_active() and u.faction == &"player":
			var dep_mines: Array[Vector2i] = _legal_mine_hexes(u, true)
			if not dep_mines.is_empty():
				out.append({"order": &"place_mine", "ap": 0.0, "ammo": 0, "valid_targets": dep_mines})
		return out
	if _actor_block_reason(u) != "":
		return out
	# 移动
	if _move_block_reason(u) == "":
		var reach: Dictionary = Pathfinder.reachable(_state, u)
		var targets: Array[Vector2i] = []
		for h: Variant in reach.keys():
			targets.append(h)
		var exit_hex: Vector2i = _convoy_exit_hex(u)
		if exit_hex != NO_HEX:
			targets.append(exit_hex)
		if not targets.is_empty():
			out.append({"order": &"move", "ap": 0.0, "ammo": 0, "valid_targets": targets, "costs": reach})
	# 攻击
	for o: StringName in u.orders:
		var od: Dictionary = get_order_def(o)
		if od.is_empty() or str(od.get("kind", "")) != "attack":
			continue
		var hexes: Array[Vector2i] = []
		var ids: Array[StringName] = []
		for t: UnitState in _state.active_units(BattleState.opposing(u.faction)):
			if _attack_block_reason(u, o, t) == "":
				hexes.append(t.hex)
				ids.append(t.id)
		if not ids.is_empty():
			out.append({"order": o, "ap": float(od.get("ap", 2.0)), "ammo": int(od.get("ammo", 0)), "valid_targets": hexes, "target_ids": ids})
	if _overwatch_block_reason(u) == "":
		out.append({"order": &"overwatch", "ap": float(get_order_def(&"overwatch").get("ap", 2.0)), "ammo": 0, "valid_targets": [u.hex]})
	if _entrench_block_reason(u) == "":
		out.append({"order": &"entrench", "ap": float(get_order_def(&"entrench").get("ap", 2.0)), "ammo": 0, "valid_targets": [u.hex]})
	var sab_hexes: Array[Vector2i] = _legal_sabotage_hexes(u)
	if not sab_hexes.is_empty():
		out.append({"order": &"sabotage_road", "ap": float(get_order_def(&"sabotage_road").get("ap", 2.0)), "ammo": 0, "valid_targets": sab_hexes})
	var mine_hexes: Array[Vector2i] = _legal_mine_hexes(u)
	if not mine_hexes.is_empty():
		out.append({"order": &"place_mine", "ap": 2.0, "ammo": 0, "valid_targets": mine_hexes})
	var a_hexes: Array[Vector2i] = []
	var a_ids: Array[StringName] = []
	for aid: StringName in _state.map_assets(true):
		if _drag_attach_block_reason(u, aid) == "":
			a_hexes.append(_state.assets[aid]["hex"])
			a_ids.append(aid)
	if not a_ids.is_empty():
		out.append({"order": &"drag_attach", "ap": float(get_order_def(&"drag_attach").get("ap", 2.0)), "ammo": 0, "valid_targets": a_hexes, "asset_ids": a_ids})
	var dr_ap: float = float(get_order_def(&"drag_release").get("ap", 1.0))
	if u.is_dragging() and u.ap + 1e-6 >= dr_ap:
		out.append({"order": &"drag_release", "ap": dr_ap, "ammo": 0, "valid_targets": [u.hex]})
	if _extract_block_reason(u) == "":
		out.append({"order": &"extract", "ap": float(get_order_def(&"extract").get("ap", 2.0)), "ammo": 0, "valid_targets": [u.hex]})
	if _forced_march_block_reason(u) == "":
		out.append({"order": &"forced_march", "ap": 0.0, "ammo": 0, "valid_targets": [u.hex]})
	out.append({"order": &"hold", "ap": u.ap, "ammo": 0, "valid_targets": []})
	return out


func preview_attack(unit_id: StringName, order: StringName, target_id: StringName) -> AttackPreview:
	var p: AttackPreview = AttackPreview.new()
	p.unit_id = unit_id
	p.order = order
	p.target_id = target_id
	var u: UnitState = _state.get_unit(unit_id)
	var t: UnitState = _state.get_unit(target_id)
	var od: Dictionary = get_order_def(order)
	p.ap_cost = float(od.get("ap", 0.0))
	p.ammo_cost = int(od.get("ammo", 0))
	p.attack_range = int(od.get("range", 1))
	if u == null or t == null or od.is_empty():
		p.reason = "无效单位或指令"
		return p
	p.distance = HexUtil.distance(u.hex, t.hex)
	p.reason = _attack_block_reason(u, order, t, true)
	p.valid = p.reason == ""
	var ev: Dictionary = _eval_uoc2(u, order, t, od, 0.0)
	var v_scale: float = float(_uoc2.get("variance_scale", 0.75))
	var ev_min: Dictionary = _eval_uoc2(u, order, t, od, -v_scale)
	var ev_max: Dictionary = _eval_uoc2(u, order, t, od, v_scale)
	p.atk_effective = float(ev["atk_effective"])
	p.def_effective = float(ev["def_effective"])
	p.base_odds = float(ev["base_odds"])
	p.shifts = ev["shifts"]
	p.total_shifts = int(ev["total_shifts"])
	p.net_odds = float(ev["net_odds"])
	p.expected_kills = int(ev["steps_killed"])
	p.expected_kills_min = int(ev_min["steps_killed"])
	p.expected_kills_max = int(ev_max["steps_killed"])
	p.expected_suppressions = int(ev["steps_suppressed"])
	var men_per_step: int = int(_rules.get("men_per_step", 20))
	p.expected_damage = p.expected_kills * men_per_step
	p.expected_damage_min = p.expected_kills_min * men_per_step
	p.expected_damage_max = p.expected_kills_max * men_per_step
	p.expected_suppression = p.expected_suppressions
	var counter: Dictionary = _calc_counter(u, od, t, false, p.net_odds)
	p.expected_counter_kills = int(counter["kills"])
	p.expected_counter_suppressions = int(counter["suppressions"])
	p.expected_counter_damage = p.expected_counter_kills * men_per_step
	p.counter_exempt_reason = str(counter["exempt_reason"])
	p.att_specialist_bonus = _active_specialist_count(u)
	# 按实际随机分布（Irwin-Hall 3 抽样加权）精确计算击退/围歼概率与冲锋号震慑概率
	var probs: Dictionary = _calc_outcome_probs(u, order, t, od, p.net_odds)
	p.retreat_prob = int(probs["retreat_prob"])
	p.bugle_prob = int(probs["bugle_prob"])
	p.bugle_likely = p.bugle_prob >= 50
	p.splash_suppression = int(ev["splash"])
	p.armor_blocked = bool(ev.get("armor_blocked", false))
	p.effective_armor = int(ev.get("effective_armor", 0))
	var rem_steps: int = maxi(0, t.total_steps() - p.expected_kills)
	var rem_active: int = maxi(0, _preview_remaining_active(t, p.expected_kills, p.expected_suppressions))
	var will_pin: bool = rem_steps > 0 and rem_active == 0
	p.retreat_likely = not t.immobile and rem_steps > 0 and p.retreat_prob >= 50
	p.shatter_risk = not t.immobile and rem_steps > 0 and p.retreat_prob > 0 and _find_retreat_hex(t, u.hex) == NO_HEX
	p.will_break_overwatch = t.overwatch and (bool(od.get("breaks_overwatch", false)) or will_pin or p.retreat_likely)
	p.modifiers = p.shifts
	p.total_modifier = p.total_shifts
	return p


func _irwin_hall3_pdf(x: float) -> float:
	## 3 个 U(0,1) 之和减 1.5 的概率密度（支撑 [-1.5, 1.5]）
	var y: float = x + 1.5
	if y <= 0.0 or y >= 3.0:
		return 0.0
	if y < 1.0:
		return 0.5 * y * y
	if y < 2.0:
		return 0.75 - (y - 1.5) * (y - 1.5)
	var d: float = 3.0 - y
	return 0.5 * d * d


func _calc_outcome_probs(u: UnitState, order: StringName, t: UnitState, od: Dictionary, net_odds: float) -> Dictionary:
	var v_scale: float = float(_uoc2.get("variance_scale", 0.75))
	var bugle_thr: float = float(_uoc2.get("bugle_melee_odds_threshold", 3.0)) if order == &"melee" else float(_uoc2.get("bugle_odds_threshold", 4.0))
	var ret_loss_ratio: float = float(_uoc2.get("retreat_loss_ratio", 0.35))
	var total_w: float = 0.0
	var ret_w: float = 0.0
	var bugle_w: float = 0.0
	var samples: int = 21
	for i: int in range(samples):
		var z: float = lerpf(-1.4, 1.4, float(i) / float(samples - 1))
		var w: float = _irwin_hall3_pdf(z)
		if w <= 0.0:
			continue
		total_w += w
		var f_odds: float = net_odds + z * v_scale
		if f_odds >= bugle_thr:
			bugle_w += w
		if not t.immobile and t.total_steps() > 0:
			var k: int = _defender_kills_from_odds(t, od, f_odds, f_odds >= bugle_thr)
			var s: int = _defender_supps_from_odds(od, f_odds)
			var rem: int = maxi(0, t.total_steps() - k)
			if rem > 0:
				var rem_act: int = _preview_remaining_active(t, k, s)
				var base_ret: float = float(_lookup_uoc2_table(_uoc2.get("retreat_prob_table", [0, 0, 0, 0, 10, 30, 50, 70, 80, 90, 100, 100, 100]), f_odds)) / 100.0
				if rem_act == 0 or float(k) >= float(t.total_steps()) * ret_loss_ratio:
					base_ret = maxf(base_ret, 0.85)
				ret_w += w * clampf(base_ret, 0.0, 1.0)
	var rp: int = clampi(roundi(100.0 * ret_w / maxf(1e-6, total_w)), 0, 100)
	var bp: int = clampi(roundi(100.0 * bugle_w / maxf(1e-6, total_w)), 0, 100)
	return {"retreat_prob": rp, "bugle_prob": bp}


func _preview_remaining_active(t: UnitState, kills: int, supps: int) -> int:
	var rem_count: int = maxi(0, t.steps.size() - kills)
	var act: int = 0
	for i: int in range(rem_count):
		if StringName(t.steps[i]["state"]) == &"active":
			act += 1
	return maxi(0, act - supps)


# =====================================================================
# 命令
# =====================================================================

func execute(cmd: Dictionary) -> Array[Dictionary]:
	var sink: Array[Dictionary] = []
	_sinks.append(sink)
	var reason: String = _execute_inner(cmd)
	_sinks.pop_back()
	if reason != "":
		var rej: Array[Dictionary] = [{"type": "command_rejected", "reason": reason}]
		return rej
	return sink


func _execute_inner(cmd: Dictionary) -> String:
	if _state.over:
		return "战斗已结束"
	var type: String = str(cmd.get("type", ""))
	# 战前部署阶段专用命令
	if _state.phase == &"deployment":
		match type:
			"deploy_move":
				return _cmd_deploy_move(StringName(str(cmd.get("unit", ""))), HexUtil.from_array(cmd.get("to", [0, 0])))
			"deploy_face":
				return _cmd_deploy_face(StringName(str(cmd.get("unit", ""))), int(cmd.get("facing", 0)))
			"place_mine":
				var du: UnitState = _state.get_unit(StringName(str(cmd.get("unit", ""))))
				if du == null:
					return "未知单位"
				return _cmd_place_mine(du, HexUtil.from_array(cmd.get("hex", [du.hex.x, du.hex.y])), true)
			"start_battle":
				return _cmd_start_battle()
		return "当前处于战前部署阶段，仅允许 deploy_move / deploy_face / place_mine / start_battle"
	if _state.phase == &"enemy":
		_enemy_cmds += 1
		if _enemy_cmds > MAX_ENEMY_COMMANDS:
			return "敌方指令次数超限"
	if type != "move":
		_last_move = {}
	if type == "withdraw_all":
		return _cmd_withdraw_all()
	if type == "use_card":
		return _cmd_use_card(str(cmd.get("card", "")), StringName(str(cmd.get("unit", ""))), cmd.get("hex", null))
	if type == "use_hq_order":
		return _cmd_use_hq_order(str(cmd.get("order", "")), StringName(str(cmd.get("unit", ""))), StringName(str(cmd.get("target", ""))))
	var u: UnitState = _state.get_unit(StringName(str(cmd.get("unit", ""))))
	if u == null:
		return "未知单位"
	var why: String = _actor_block_reason(u)
	if why != "":
		return why
	match type:
		"move":
			return _cmd_move(u, HexUtil.from_array(cmd.get("to", [0, 0])))
		"attack":
			return _cmd_attack(u, StringName(str(cmd.get("order", ""))), StringName(str(cmd.get("target", ""))))
		"overwatch":
			return _cmd_overwatch(u)
		"entrench":
			return _cmd_entrench(u)
		"sabotage_road":
			return _cmd_sabotage_road(u, HexUtil.from_array(cmd.get("hex", [u.hex.x, u.hex.y])))
		"place_mine":
			return _cmd_place_mine(u, HexUtil.from_array(cmd.get("hex", [u.hex.x, u.hex.y])), false)
		"drag_attach":
			return _cmd_drag_attach(u, StringName(str(cmd.get("asset", ""))))
		"drag_release":
			return _cmd_drag_release(u)
		"extract":
			return _cmd_extract(u)
		"forced_march":
			return _cmd_forced_march(u)
		"hold":
			return _cmd_hold(u)
	return "未知命令类型: %s" % type


# ---------------- 战前部署 ----------------

func _cmd_deploy_move(unit_id: StringName, to: Vector2i) -> String:
	var u: UnitState = _state.get_unit(unit_id)
	if u == null or not u.is_active() or u.faction != &"player":
		return "只能部署我方单位"
	if not _state.deploy_hexes.has(to):
		return "目标格不在伏击部署区内"
	if not _state.is_passable(to):
		return "目标格不可通行"
	if u.hex == to:
		return ""
	var other: UnitState = _state.unit_at(to)
	var old_hex: Vector2i = u.hex
	if other != null:
		if other.faction != &"player":
			return "目标格被敌军占据"
		other.hex = old_hex
		u.hex = to
		_emit({"type": "unit_moved", "unit": u.id, "path": [old_hex, to]})
		_emit({"type": "unit_moved", "unit": other.id, "path": [to, old_hex]})
	else:
		u.hex = to
		_emit({"type": "unit_moved", "unit": u.id, "path": [old_hex, to]})
	return ""


func _cmd_deploy_face(unit_id: StringName, facing: int) -> String:
	var u: UnitState = _state.get_unit(unit_id)
	if u == null or not u.is_active() or u.faction != &"player":
		return "只能调整我方单位朝向"
	u.facing = posmod(facing, 6)
	_emit({"type": "unit_faced", "unit": u.id, "facing": u.facing})
	return ""


func _cmd_start_battle() -> String:
	_emit({"type": "battle_started"})
	_begin_battle_phase()
	return ""


func _phase_faction() -> StringName:
	if _state.phase == &"player":
		return &"player"
	if _state.phase == &"enemy":
		return &"enemy"
	return &""


func _actor_block_reason(u: UnitState) -> String:
	if _state.over:
		return "战斗已结束"
	if not u.is_active():
		return "单位不在场"
	if u.faction != _phase_faction():
		return "不是该单位的行动阶段"
	return ""


func _move_block_reason(u: UnitState) -> String:
	if not u.is_active():
		return "单位不在场"
	if u.immobile:
		return "该单位不可移动"
	if u.pinned:
		return "被钉死，不能移动"
	if u.ap < 0.5 - 1e-6:
		return "行动点不足"
	return ""


func _convoy_exit_hex(u: UnitState) -> Vector2i:
	if u.role != &"convoy" or _state.convoy_route.is_empty() or u.hex != _state.convoy_route.back():
		return NO_HEX
	if _move_block_reason(u) != "":
		return NO_HEX
	for n: Vector2i in HexUtil.neighbors(u.hex):
		if not _state.in_bounds(n) and HexUtil.axial_to_offset(n).x >= _state.width:
			return n
	for n: Vector2i in HexUtil.neighbors(u.hex):
		if not _state.in_bounds(n):
			return n
	return NO_HEX


func _cmd_move(u: UnitState, to: Vector2i) -> String:
	var why: String = _move_block_reason(u)
	if why != "":
		return why
	if not _state.in_bounds(to):
		if u.role == &"convoy" and not _state.convoy_route.is_empty() and u.hex == _state.convoy_route.back() and HexUtil.distance(u.hex, to) == 1:
			_last_move = {}
			u.ap = maxf(0.0, snappedf(u.ap - 0.5, 0.01))
			var p: Array[Vector2i] = [u.hex, to]
			_emit({"type": "unit_moved", "unit": u.id, "path": p})
			_unit_exits(u)
			return ""
		return "目标格不在地图内"
	var sr: Dictionary = Pathfinder.search(_state, u)
	var path: Array[Vector2i] = Pathfinder.build_path(sr, u.hex, to)
	if path.is_empty():
		return "目标格不可达"
	var snap: Dictionary = {
		"unit": u.id, "hex": u.hex, "ap": u.ap, "facing": u.facing,
		"entrenched": u.entrenched, "overwatch": u.overwatch, "dragging": u.dragging,
	}
	if u.entrenched:
		u.entrenched = false
		_emit({"type": "unit_entrenched", "unit": u.id, "active": false})
	if u.overwatch:
		u.overwatch = false
		_emit({"type": "overwatch_broken", "unit": u.id, "reason": "moved"})
	var traversed: Array[Vector2i] = [u.hex]
	var last_free_hex: Vector2i = u.hex
	var triggered_event: bool = false
	for i: int in range(1, path.size()):
		var prev_h: Vector2i = path[i - 1]
		var next_h: Vector2i = path[i]
		var next_occupied_by_ally: bool = _state.unit_at(next_h) != null and _state.unit_at(next_h) != u
		var step_c: float = Pathfinder.step_cost(_state, u, prev_h, next_h)
		u.ap = maxf(0.0, snappedf(u.ap - step_c, 0.01))
		if u.has_facing:
			u.facing = HexUtil.direction_to(prev_h, next_h)
		u.hex = next_h
		if not next_occupied_by_ally:
			last_free_hex = next_h
		if u.is_dragging():
			_state.assets[u.dragging]["hex"] = next_h
		traversed.append(next_h)
		# M3.2 敌军踩中土造地雷触发引爆
		if _state.mines.has(next_h):
			var mine_d: Dictionary = _state.mines[next_h]
			if StringName(mine_d.get("faction", &"player")) != u.faction:
				_emit({"type": "unit_moved", "unit": u.id, "path": traversed})
				traversed = [next_h]
				triggered_event = true
				_trigger_mine(next_h, u)
				if not u.is_active() or u.pinned:
					break
		var watchers: Array[UnitState] = _overwatch_watchers_for(u, next_h)
		if not watchers.is_empty():
			_emit({"type": "unit_moved", "unit": u.id, "path": traversed})
			traversed = [next_h]
			triggered_event = true
			var interrupted: bool = false
			for w: UnitState in watchers:
				if not u.is_active() or u.hex != next_h:
					break
				if _trigger_overwatch_shot(w, u):
					interrupted = true
					break
			if interrupted or not u.is_active() or u.pinned or u.hex != next_h:
				# 若在穿过友军格时被中断，退回最近空格避免两单位重叠
				if u.is_active() and u.hex == next_h and next_occupied_by_ally and last_free_hex != next_h:
					u.hex = last_free_hex
					if u.is_dragging():
						_state.assets[u.dragging]["hex"] = last_free_hex
					_emit({"type": "unit_moved", "unit": u.id, "path": [next_h, last_free_hex]})
				break
	if traversed.size() > 1:
		_emit({"type": "unit_moved", "unit": u.id, "path": traversed})
	if u.is_active() and u.faction == &"player":
		if _auto_pickup(u):
			triggered_event = true
		if _auto_interact_stragglers(u):
			triggered_event = true
		if _state.alert == 0 and not _state.is_concealing(u.hex) and _state.is_in_enemy_zoc(u.faction, u.hex):
			_add_alert(1)
			triggered_event = true
	if u.faction == &"player" and not triggered_event and u.is_active():
		_last_move = snap
	else:
		_last_move = {}
	return ""


func _auto_pickup(u: UnitState) -> bool:
	var any: bool = false
	for aid: StringName in _state.assets_at(u.hex):
		var a: Dictionary = _state.assets[aid]
		if bool(a["heavy"]) or StringName(a["status"]) != &"map":
			continue
		a["status"] = &"carried"
		a["carried_by"] = u.id
		u.carried_loot.append(str(a["kind"]))
		_emit({"type": "loot_picked", "unit": u.id, "item": str(a["kind"]), "asset": aid, "name": str(a["name"])})
		any = true
	return any


## M2.5 §2：我方单位踩上或相邻（距离 ≤1，0 AP）自动生擒敌溃兵或收拢我方失散兵
func _auto_interact_stragglers(u: UnitState) -> bool:
	var near: Array[StringName] = _state.stragglers_near(u.hex, 1)
	if near.is_empty():
		return false
	near.sort()
	for sid: StringName in near:
		if not _state.stragglers.has(sid):
			continue
		var s: Dictionary = _state.stragglers[sid]
		var shex: Vector2i = s["hex"]
		var sfaction: StringName = s["faction"]
		_state.stragglers.erase(sid)
		if sfaction == &"enemy":
			_capture_pow(u, shex)
		else:
			_state.stragglers_rallied += 1
			_emit({"type": "straggler_rallied", "unit": u.id, "hex": shex, "rallied_total": _state.stragglers_rallied})
	return true


func _capture_pow(captor: UnitState, hex: Vector2i) -> void:
	_state.pows_captured += 1
	var ammo_bonus: int = int(_straggler_cfg.get("pow_ammo_bonus", 1))
	if captor != null and captor.is_active() and ammo_bonus > 0:
		var na: int = mini(captor.ammo_cap(), captor.ammo + ammo_bonus)
		if na != captor.ammo:
			captor.ammo = na
			_emit({"type": "ammo_changed", "unit": captor.id, "ammo": captor.ammo})
	# 当前警戒 -1
	var alert_delta: int = int(_straggler_cfg.get("pow_alert_delta", -1))
	if alert_delta < 0 and _state.alert > 0:
		_state.alert = maxi(0, _state.alert + alert_delta)
		_emit({"type": "alert_changed", "alert": _state.alert})
	# 标记最近敌军弱点（下次受击 +1 偏移）
	var nearest: UnitState = null
	var best_d: int = 999
	for e: UnitState in _state.active_units(&"enemy"):
		var d: int = HexUtil.distance(hex, e.hex)
		if d < best_d:
			best_d = d
			nearest = e
	var target_units: Array = []
	var intel_hexes: Array = []
	var summary: String = "生擒日军溃兵：警戒 -1，弹药 +1"
	if nearest != null:
		nearest.intel_marked = true
		target_units.append(String(nearest.id))
		intel_hexes.append(nearest.hex)
		summary += "，暴露「%s」防御破绽（下次攻击 +1）" % nearest.name
	var arr_r: int = _state.next_reinforcement_round()
	if arr_r > 0:
		summary += "；审讯得知日军增援预计第 %d 回合抵达" % arr_r
	var intel: Dictionary = {
		"source": "pow_interrogation", "round": _state.current_round, "kind": "pow_intel",
		"target_units": target_units, "hexes": intel_hexes, "reinforce_round": arr_r, "summary": summary,
	}
	_state.intel_reveals.append(intel)
	_emit({
		"type": "pow_captured", "unit": captor.id if captor != null else &"", "hex": hex,
		"pows_total": _state.pows_captured, "intel": intel,
	})


func _try_spawn_straggler(t: UnitState, attacker: UnitState, was_shatter_or_bugle: bool) -> void:
	var prob: float = 0.0
	if t.faction == &"enemy":
		prob = float(_straggler_cfg.get("enemy_shatter_spawn_chance", 0.70)) if was_shatter_or_bugle else float(_straggler_cfg.get("enemy_spawn_chance", 0.35))
	else:
		prob = float(_straggler_cfg.get("player_spawn_chance", 0.25))
	if _rng.randf() >= prob:
		return
	var opp_zoc: Dictionary = _state.zoc_hexes_against(t.faction)
	var cands: Array[Vector2i] = []
	for n: Vector2i in HexUtil.neighbors(t.hex):
		if not _state.in_bounds(n) or not _state.is_passable(n):
			continue
		if _state.unit_at(n) != null:
			continue
		if not _state.stragglers_at(n).is_empty():
			continue
		if t.faction == &"enemy" and opp_zoc.has(n):
			continue
		cands.append(n)
	if cands.is_empty():
		# 敌方被 ZOC 彻底围死：直接就地生擒为俘虏！
		if t.faction == &"enemy" and attacker != null and attacker.faction == &"player":
			_capture_pow(attacker, t.hex)
		return
	cands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: int = HexUtil.distance(a, attacker.hex) if attacker != null else 0
		var db: int = HexUtil.distance(b, attacker.hex) if attacker != null else 0
		if da != db:
			return da > db
		return a.y < b.y or (a.y == b.y and a.x < b.x))
	var dest: Vector2i = cands[0]
	_straggler_counter += 1
	var sid: StringName = StringName("strag_%d" % _straggler_counter)
	_state.stragglers[sid] = {"id": sid, "faction": t.faction, "hex": dest, "steps": 1, "source_unit": t.id}
	_emit({"type": "straggler_spawned", "id": sid, "faction": t.faction, "hex": dest, "source_unit": t.id})


func _move_stragglers_end_of_round() -> void:
	var ids: Array[StringName] = []
	for k: StringName in _state.stragglers.keys():
		ids.append(k)
	ids.sort()
	for sid: StringName in ids:
		if not _state.stragglers.has(sid):
			continue
		var s: Dictionary = _state.stragglers[sid]
		var cur: Vector2i = s["hex"]
		var fac: StringName = s["faction"]
		if fac == &"enemy":
			var off_cur: Vector2i = HexUtil.axial_to_offset(cur)
			if off_cur.x >= _state.width - 1:
				_state.stragglers.erase(sid)
				_emit({"type": "straggler_escaped", "id": sid, "hex": cur})
				continue
			var best_h: Vector2i = NO_HEX
			var best_score: int = -9999
			for n: Vector2i in HexUtil.neighbors(cur):
				if not _state.in_bounds(n) or not _state.is_passable(n):
					continue
				var occ: UnitState = _state.unit_at(n)
				if occ != null and occ.faction == &"player":
					continue
				var noff: Vector2i = HexUtil.axial_to_offset(n)
				var sc: int = noff.x * 10 - (20 if _state.is_in_enemy_zoc(&"enemy", n) else 0)
				if sc > best_score:
					best_score = sc
					best_h = n
			if best_h != NO_HEX and HexUtil.axial_to_offset(best_h).x >= off_cur.x:
				s["hex"] = best_h
				_emit({"type": "straggler_moved", "id": sid, "from": cur, "to": best_h})
		else:
			if _state.is_extraction_hex(cur):
				_state.stragglers.erase(sid)
				_state.stragglers_rallied += 1
				_emit({"type": "straggler_rallied", "unit": &"", "hex": cur, "rallied_total": _state.stragglers_rallied})
				continue
			var best_h2: Vector2i = NO_HEX
			var best_d: int = 9999
			for n2: Vector2i in HexUtil.neighbors(cur):
				if not _state.in_bounds(n2) or not _state.is_passable(n2):
					continue
				var occ2: UnitState = _state.unit_at(n2)
				if occ2 != null and occ2.faction == &"enemy":
					continue
				var dmin: int = _dist_to_extraction(n2)
				if dmin < best_d:
					best_d = dmin
					best_h2 = n2
			if best_h2 != NO_HEX and best_d <= _dist_to_extraction(cur):
				s["hex"] = best_h2
				_emit({"type": "straggler_moved", "id": sid, "from": cur, "to": best_h2})
				if _state.is_extraction_hex(best_h2):
					_state.stragglers.erase(sid)
					_state.stragglers_rallied += 1
					_emit({"type": "straggler_rallied", "unit": &"", "hex": best_h2, "rallied_total": _state.stragglers_rallied})


func _dist_to_extraction(hex: Vector2i) -> int:
	var best: int = 999
	for eh: Vector2i in _state.extraction_hexes:
		best = mini(best, HexUtil.distance(hex, eh))
	return best


func _unit_exits(u: UnitState) -> void:
	u.status = &"exited"
	_emit({"type": "unit_exited", "unit": u.id})
	if u.role == &"convoy":
		if _state.objective_state(PRIMARY_OBJECTIVE) == &"active":
			_set_objective(PRIMARY_OBJECTIVE, &"failed")
		for oid: StringName in _state.objectives.keys():
			var o: Dictionary = _state.objectives[oid]
			if StringName(o["source"]) == u.id and StringName(o["state"]) == &"active":
				_set_objective(oid, &"failed")
		_open_extraction()


# ---------------- 警戒伏击 / 构筑掩体 / 破坏公路 / 待命 ----------------

func _overwatch_block_reason(u: UnitState) -> String:
	if not u.orders.has(&"overwatch"):
		return "该单位不能警戒伏击"
	if u.overwatch:
		return "已处于警戒态"
	if u.pinned:
		return "被钉死，不能警戒"
	if u.is_dragging():
		return "拖拽中不能警戒"
	var od: Dictionary = get_order_def(&"overwatch")
	if u.ap + 1e-6 < float(od.get("ap", 2.0)):
		return "行动点不足"
	if u.attacks_left <= 0:
		return "本回合已急行军，无法攻击" if u.forced_marched else "本回合攻击次数已用完"
	if u.ammo < int(od.get("trigger_ammo", 1)):
		return "弹药不足，无法警戒"
	return ""


func _cmd_overwatch(u: UnitState) -> String:
	var why: String = _overwatch_block_reason(u)
	if why != "":
		return why
	var od: Dictionary = get_order_def(&"overwatch")
	u.ap = maxf(0.0, snappedf(u.ap - float(od.get("ap", 2.0)), 0.01))
	u.overwatch = true
	_emit({"type": "overwatch_set", "unit": u.id})
	return ""


func _overwatch_watchers_for(mover: UnitState, hex: Vector2i) -> Array[UnitState]:
	var out: Array[UnitState] = []
	var ow_def: Dictionary = get_order_def(&"overwatch")
	var need_ammo: int = int(ow_def.get("trigger_ammo", 1))
	for w: UnitState in _state.active_units(BattleState.opposing(mover.faction)):
		if not w.overwatch or w.pinned or w.ammo < need_ammo:
			continue
		var ord: StringName = _default_ranged_order(w)
		var rng_max: int = int(get_order_def(ord).get("range", 1))
		var dist: int = HexUtil.distance(w.hex, hex)
		if dist < 1 or dist > rng_max:
			continue
		if w.has_facing and not HexUtil.in_front_arc(w.hex, w.facing, hex):
			continue
		if not has_los(w.hex, hex):
			continue
		out.append(w)
	return out


func _trigger_overwatch_shot(shooter: UnitState, target: UnitState) -> bool:
	var ow_def: Dictionary = get_order_def(&"overwatch")
	var ammo_cost: int = int(ow_def.get("trigger_ammo", 1))
	shooter.overwatch = false
	var ord_id: StringName = _default_ranged_order(shooter)
	var base_od: Dictionary = get_order_def(ord_id)
	var intercept_od: Dictionary = base_od.duplicate(true)
	intercept_od["attack_mult"] = float(ow_def.get("intercept_attack_mult", 0.9))
	intercept_od["damage_scale"] = float(ow_def.get("intercept_damage_scale", 0.8))
	intercept_od["supp_scale"] = float(ow_def.get("intercept_supp_scale", 1.1))
	intercept_od["supp_add"] = 0
	intercept_od["has_counter"] = false
	var start_hex: Vector2i = target.hex
	var ow_ev: Dictionary = {"type": "overwatch_fired", "shooter": shooter.id, "target": target.id, "interrupted": false}
	_emit(ow_ev)
	_resolve_attack(shooter, ord_id, target, intercept_od, true, ammo_cost)
	var interrupted: bool = not target.is_active() or target.pinned or target.hex != start_hex
	ow_ev["interrupted"] = interrupted
	return interrupted


func _entrench_block_reason(u: UnitState) -> String:
	if not u.orders.has(&"entrench"):
		return "该单位不能构筑掩体"
	if u.entrenched:
		return "已有散兵坑"
	if u.pinned:
		return "被钉死，不能构筑掩体"
	if u.is_dragging():
		return "拖拽中不能构筑掩体"
	if u.has_tag(&"vehicle") or u.has_tag(&"static"):
		return "仅步兵可构筑掩体"
	var od: Dictionary = get_order_def(&"entrench")
	if u.ap + 1e-6 < float(od.get("ap", 2.0)):
		return "行动点不足"
	if u.attacks_left <= 0:
		return "本回合已急行军，无法攻击" if u.forced_marched else "本回合攻击次数已用完"
	if not bool(_state.terrain_info(u.hex).get("entrenchable", false)):
		return "当前地形无法构筑掩体"
	return ""


func _cmd_entrench(u: UnitState) -> String:
	var why: String = _entrench_block_reason(u)
	if why != "":
		return why
	var od: Dictionary = get_order_def(&"entrench")
	u.ap = maxf(0.0, snappedf(u.ap - float(od.get("ap", 2.0)), 0.01))
	u.entrenched = true
	_emit({"type": "unit_entrenched", "unit": u.id, "active": true})
	return ""


func _sabotage_block_reason(u: UnitState, hex: Vector2i) -> String:
	if not u.orders.has(&"sabotage_road"):
		return "该单位不能破坏公路"
	if u.faction != &"player":
		return "仅我方步兵可破坏公路"
	if u.pinned:
		return "被钉死，不能破坏公路"
	if u.is_dragging():
		return "拖拽中不能破坏公路"
	if u.has_tag(&"vehicle") or u.has_tag(&"static"):
		return "仅步兵可破坏公路"
	var od: Dictionary = get_order_def(&"sabotage_road")
	var req_step: String = str(od.get("requires_active_step", "eng"))
	if req_step != "" and not _has_required_step(u, req_step):
		return "需要活跃的工兵班 [E]"
	if u.ap + 1e-6 < float(od.get("ap", 2.0)):
		return "行动点不足"
	if u.attacks_left <= 0:
		return "本回合已急行军，无法攻击" if u.forced_marched else "本回合攻击次数已用完"
	if not _state.in_bounds(hex) or HexUtil.distance(u.hex, hex) > int(od.get("max_distance", 1)):
		return "需在同格或相邻公路"
	if _state.terrain_at(hex) != str(od.get("target_terrain", "R")):
		return "目标格不是完整公路"
	var occ: UnitState = _state.unit_at(hex)
	if occ != null and occ.faction != u.faction:
		return "目标公路上有敌军占据"
	return ""


func _legal_sabotage_hexes(u: UnitState) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not u.orders.has(&"sabotage_road"):
		return out
	for h: Vector2i in HexUtil.hexes_in_range(u.hex, 1):
		if _sabotage_block_reason(u, h) == "":
			out.append(h)
	return out


func _cmd_sabotage_road(u: UnitState, hex: Vector2i) -> String:
	var why: String = _sabotage_block_reason(u, hex)
	if why != "":
		return why
	var od: Dictionary = get_order_def(&"sabotage_road")
	u.ap = maxf(0.0, snappedf(u.ap - float(od.get("ap", 2.0)), 0.01))
	var res_code: String = str(od.get("result_terrain", "R_BROKEN"))
	_state.terrain[hex] = res_code
	_emit({"type": "terrain_changed", "hex": hex, "code": res_code})
	_add_alert(int(od.get("alert", 1)))
	return ""


## M3.2 《抗日地雷战》土造地雷埋设与踩雷引爆
func _mine_block_reason(u: UnitState, hex: Vector2i, in_deploy: bool) -> String:
	if u.faction != &"player":
		return "仅我方连队可埋设土造地雷"
	if u.mines_left.is_empty():
		return "未携行土造地雷或已用尽"
	if not in_deploy:
		if u.pinned:
			return "被钉死，不能埋雷"
		if u.is_dragging():
			return "拖拽中不能埋雷"
		if u.ap + 1e-6 < 2.0:
			return "行动点不足（埋雷需 2 AP）"
	if not _state.in_bounds(hex) or not _state.is_passable(hex):
		return "目标格不可通行，无法埋雷"
	if HexUtil.distance(u.hex, hex) > 1:
		return "需在同格或相邻格埋设地雷"
	if _state.mines.has(hex):
		return "该格已埋设地雷"
	var occ: UnitState = _state.unit_at(hex)
	if occ != null and occ.faction != u.faction:
		return "目标格有敌军占据"
	return ""


func _legal_mine_hexes(u: UnitState, in_deploy: bool = false) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if u.mines_left.is_empty():
		return out
	for h: Vector2i in HexUtil.hexes_in_range(u.hex, 1):
		if _mine_block_reason(u, h, in_deploy) == "":
			out.append(h)
	return out


func _cmd_place_mine(u: UnitState, hex: Vector2i, in_deploy: bool) -> String:
	var why: String = _mine_block_reason(u, hex, in_deploy)
	if why != "":
		return why
	if not in_deploy:
		u.ap = maxf(0.0, snappedf(u.ap - 2.0, 0.01))
	var kind: String = str(u.mines_left.pop_front())
	var acc_defs: Dictionary = BaseManager.equipment_data().get("accessories", {})
	var mdef: Dictionary = acc_defs.get(kind, {}) if acc_defs.get(kind, {}) is Dictionary else {}
	_state.mines[hex] = {
		"kind": kind,
		"faction": u.faction,
		"kills": int(mdef.get("kills", 1)),
		"suppressions": int(mdef.get("suppressions", 2)),
		"vehicle_bonus_kills": int(mdef.get("vehicle_bonus_kills", 0)),
		"burns_sorghum": bool(mdef.get("burns_sorghum", false)),
	}
	_emit({"type": "mine_placed", "unit": u.id, "hex": hex, "kind": kind})
	return ""


func _trigger_mine(hex: Vector2i, victim: UnitState) -> void:
	if not _state.mines.has(hex):
		return
	var m: Dictionary = _state.mines[hex]
	_state.mines.erase(hex)
	var k_req: int = int(m.get("kills", 1))
	if victim.has_tag(&"vehicle"):
		k_req += int(m.get("vehicle_bonus_kills", 0))
	var s_req: int = int(m.get("suppressions", 2))
	var actual_k: int = victim.apply_step_kills(k_req)
	if actual_k > 0:
		_emit({"type": "unit_damaged", "unit": victim.id, "strength": victim.strength, "steps_killed": actual_k})
	if s_req > 0 and victim.total_steps() > 0:
		_apply_step_suppression(victim, s_req)
	if bool(m.get("burns_sorghum", false)) and _state.terrain_at(hex) == "S":
		var burnt: String = str(_state.terrain_info(hex).get("burnt_to", "S_BURNT"))
		_state.terrain[hex] = burnt
		_emit({"type": "terrain_changed", "hex": hex, "code": burnt})
	_emit({"type": "mine_triggered", "hex": hex, "target": victim.id, "kind": str(m.get("kind", "stone_mine")), "kills": actual_k, "suppressions": s_req})
	if _state.alert == 0:
		_add_alert(1)
	if victim.total_steps() <= 0:
		_destroy_unit(victim, "mine", null)


func _cmd_hold(u: UnitState) -> String:
	var od: Dictionary = get_order_def(&"hold")
	var min_ap: float = float(od.get("rest_min_ap", 2.0))
	var extra_rec: int = int(od.get("rest_extra_supp_recovery", _rules.get("rest_extra_step_recovery", 1)))
	if u.ap + 1e-6 >= min_ap and extra_rec > 0 and u.suppressed_steps() > 0:
		if u.recover_steps(extra_rec) > 0:
			_emit({"type": "unit_suppressed", "unit": u.id, "suppression": u.suppression, "pinned": u.pinned})
	u.ap = 0.0
	return ""


# ---------------- 纯 UoC2 圆点步数战斗结算 ----------------

func _attack_block_reason(u: UnitState, order: StringName, t: UnitState, skip_phase: bool = false) -> String:
	if not skip_phase:
		var why: String = _actor_block_reason(u)
		if why != "":
			return why
	if not u.is_active():
		return "单位不在场"
	if t == null or not t.is_active():
		return "目标不在场"
	if t.faction == u.faction:
		return "不能攻击友军"
	var od: Dictionary = get_order_def(order)
	if od.is_empty() or str(od.get("kind", "")) != "attack":
		return "未知攻击指令"
	if not u.orders.has(order):
		return "该单位不能执行此指令"
	if u.ap + 1e-6 < float(od.get("ap", 2.0)):
		return "行动点不足"
	if u.attacks_left <= 0:
		return "本回合已急行军，无法攻击" if u.forced_marched else "本回合攻击次数已用完"
	if u.ammo < int(od.get("ammo", 0)):
		return "弹药不足（弹药为 0 时只能白刃）"
	for tag: Variant in od.get("requires_tags", []):
		if not u.has_tag(StringName(str(tag))):
			return "需要 %s 单位" % str(tag)
	var req_step: String = str(od.get("requires_active_step", ""))
	if req_step != "" and not _has_required_step(u, req_step):
		return "需要活跃的 [%s] 特种兵牌" % req_step
	if u.is_dragging() and bool(od.get("forbid_dragging", false)):
		return "拖拽护送中只能佯攻"
	if u.pinned and not bool(od.get("allowed_when_pinned", order == &"feint")):
		return "被钉死，只能佯攻或待命"
	if bool(od.get("requires_concealed_terrain", false)) and not _state.is_concealing(u.hex):
		return "需在隐蔽地形中发动"
	if bool(od.get("requires_unfired", false)) and u.has_fired:
		return "本局已开火，失去伏击隐蔽"
	var dist: int = HexUtil.distance(u.hex, t.hex)
	var rng_max: int = int(od.get("range", 1))
	if dist < 1 or dist > rng_max:
		return "超出射程"
	if rng_max > 1 and not bool(od.get("indirect", false)) and not has_los(u.hex, t.hex):
		return "无视线"
	return ""


func _mod_def(key: String, default_value: int, default_label: String) -> Dictionary:
	var d: Variant = _mods.get(key, {})
	var dd: Dictionary = d if d is Dictionary else {}
	return {"value": int(dd.get("value", default_value)), "label": str(dd.get("label", default_label)),
		"threshold": int(dd.get("threshold", 0)), "max": int(dd.get("max", 0))}


func _shifts(u: UnitState, order: StringName, t: UnitState, od: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var st: BattleState = _state
	var ignores_cover: bool = bool(od.get("ignores_cover", false)) or u.card_ignore_cover
	var is_blockhouse: bool = t.has_tag(&"blockhouse") or st.terrain_at(t.hex) == "B"
	if ignores_cover:
		if is_blockhouse:
			var mb: Dictionary = _mod_def("melee_vs_blockhouse", -1, "强攻炮楼")
			var mb_v: int = int(mb["value"])
			out.append({"label": "敌方炮楼工事防御 +%d（我方 %d 偏移）" % [absi(mb_v), mb_v], "value": mb_v})
	else:
		var cover: int = st.cover_at(t.hex)
		if cover != 0:
			out.append({"label": "敌方地形防御 +%d（%s，我方 %d 偏移）" % [absi(cover), st.terrain_name(t.hex), cover], "value": cover})
		if t.entrenched:
			var me: Dictionary = _mod_def("entrenched_cover", -1, "散兵坑防御")
			var me_v: int = int(me["value"])
			out.append({"label": "敌方散兵坑防御 +%d（我方 %d 偏移）" % [absi(me_v), me_v], "value": me_v})
		if st.has_wreck(t.hex):
			var mw: Dictionary = _mod_def("wreck_cover", -1, "残骸防御")
			var mw_v: int = int(mw["value"])
			out.append({"label": "敌方残骸防御 +%d（我方 %d 偏移）" % [absi(mw_v), mw_v], "value": mw_v})
	# 工兵班对炮楼爆破 +3 偏移
	if is_blockhouse and u.has_active_step(&"eng"):
		var meng: Dictionary = _mod_def("eng_vs_blockhouse", 3, "工兵爆破炮楼")
		out.append({"label": meng["label"], "value": meng["value"]})
	# 俘虏审讯标记弱点 +1 偏移
	if t.intel_marked and u.faction == &"player":
		var mintel: Dictionary = _mod_def("pow_intel", 1, "俘虏情报破绽")
		out.append({"label": mintel["label"], "value": mintel["value"]})
	# M4.1 UoC2 装甲与反装甲偏移（含侧翼/背面破甲）
	if t.armor > 0:
		var ar: Dictionary = _calc_effective_armor(u, order, t)
		var eff_ar: int = int(ar["eff"])
		var dir_ar: int = int(ar["dir_armor"])
		var atk_at: int = int(ar["at"])
		if eff_ar > 0:
			var block_tag: String = " · 未击穿仅压制" if eff_ar >= 2 else ""
			out.append({"label": "敌方装甲 +%d（反甲 %d%s）" % [dir_ar, atk_at, block_tag], "value": -eff_ar})
		elif dir_ar > 0 and atk_at > 0:
			out.append({"label": "反甲击穿（破甲 %d ≥ 装甲 %d）" % [atk_at, dir_ar], "value": 0})
	# M4.3 团部战术卡本回合进攻增益 & M4.5 团部协同定点强攻
	if u.card_bugle_bonus > 0 and (order == &"melee" or order == &"ambush"):
		out.append({"label": "团部战术卡·冲锋号", "value": u.card_bugle_bonus})
	if u.hq_set_piece_bonus > 0:
		out.append({"label": "团部指令·定点强攻", "value": u.hq_set_piece_bonus})
	# 高地俯射
	var ea: int = st.elevation_at(u.hex)
	if ea >= 1 and ea > st.elevation_at(t.hex):
		var mh: Dictionary = _mod_def("high_ground", 1, "高地俯射")
		out.append({"label": mh["label"], "value": mh["value"]})
	# 多面夹击
	var flank: int = 0
	for o: UnitState in st.active_units(u.faction):
		if o != u and HexUtil.distance(o.hex, t.hex) == 1:
			flank += 1
	if flank > 0:
		var mf: Dictionary = _mod_def("flank_per_unit", 1, "多面夹击")
		var cap: int = (int(mf["max"]) if int(mf["max"]) > 0 else 2) + _commander_special(u, "flank_max_bonus")
		out.append({"label": "%s×%d" % [mf["label"], mini(flank, cap)], "value": int(mf["value"]) * mini(flank, cap)})
	# 朝向侧翼/背面破防
	if t.has_facing:
		var fs: int = HexUtil.flank_shift(t.hex, t.facing, u.hex)
		if fs == 1:
			var mff: Dictionary = _mod_def("flank_facing", 1, "侧翼打击")
			out.append({"label": mff["label"], "value": mff["value"]})
		elif fs >= 2:
			var mrf: Dictionary = _mod_def("rear_facing", 2, "背面破防")
			out.append({"label": mrf["label"], "value": mrf["value"]})
	if not ignores_cover and st.is_concealing(t.hex):
		var dic: int = _commander_special(t, "defense_in_concealment")
		if dic != 0:
			out.append({"label": "目标连长·隐蔽机动", "value": dic})
	if u.faction == &"player" and not u.has_fired and (order == &"ambush" or st.is_concealing(u.hex)):
		var ma: Dictionary = _mod_def("ambush_first_strike", 2, "伏击隐蔽首击")
		out.append({"label": ma["label"], "value": ma["value"]})
	if u.is_dragging():
		var md: Dictionary = _mod_def("dragging", -1, "拖拽中")
		out.append({"label": md["label"], "value": md["value"]})
	# 兵种模板修正（支持 requires_active_step，例如大刀连白刃需活跃 sword 兵牌）
	var tpl: Dictionary = _template(String(u.template))
	for m: Variant in tpl.get("modifiers", []):
		if m is Dictionary:
			var md2: Dictionary = m
			if str(md2.get("order", "")) in [String(order), "all", "*"]:
				var req: String = str(md2.get("requires_active_step", ""))
				if req == "" or _has_required_step(u, req):
					out.append({"label": str(md2.get("label", "兵种")), "value": int(md2.get("value", 0))})
	# 连长词条
	var traits: Variant = u.commander.get("traits", [])
	if traits is Array:
		for tr: Variant in traits:
			if not (tr is Dictionary):
				continue
			var trd: Dictionary = tr
			var tm: Variant = trd.get("modifiers", {})
			if tm is Dictionary:
				var tmd: Dictionary = tm
				var v: int = 0
				for key: String in [String(order), "all", "*"]:
					if tmd.has(key) and (tmd[key] is int or tmd[key] is float):
						v += int(tmd[key])
				if v != 0:
					out.append({"label": "连长·%s" % str(trd.get("label", trd.get("id", "词条"))), "value": v})
	# M3.2 连队携行配件被动偏移（三八式步枪/佐官刀/望远镜/手榴弹）
	if not u.equipment.is_empty():
		var acc_defs: Dictionary = BaseManager.equipment_data().get("accessories", {})
		for eq_id: String in u.equipment:
			var adef: Variant = acc_defs.get(eq_id, null)
			if not (adef is Dictionary):
				continue
			var ob: Variant = (adef as Dictionary).get("order_bonus", {})
			if ob is Dictionary and (ob as Dictionary).has(String(order)):
				var bv: int = int((ob as Dictionary)[String(order)])
				if bv != 0:
					out.append({"label": "携行·%s" % str((adef as Dictionary).get("name", eq_id)), "value": bv})
	var mv: Dictionary = _mod_def("veterancy", 1, "老兵")
	var vthr: int = int(mv["threshold"]) if int(mv["threshold"]) > 0 else 2
	if u.veterancy >= vthr:
		out.append({"label": mv["label"], "value": mv["value"]})
	if u.faction == &"enemy":
		var mea: Dictionary = _mod_def("enemy_accuracy", 1, "日军精度")
		out.append({"label": mea["label"], "value": mea["value"]})
	var rng_max: int = int(od.get("range", 1))
	if rng_max > 1 and float(HexUtil.distance(u.hex, t.hex)) > float(rng_max) / 2.0:
		var ml: Dictionary = _mod_def("long_range", -1, "远距离")
		out.append({"label": ml["label"], "value": ml["value"]})
	return out


func _lookup_uoc2_table(table: Variant, odds_val: float) -> int:
	var arr: Array = table as Array if table is Array else []
	if arr.is_empty():
		return 0
	var idx: int = clampi(roundi(odds_val) + 3, 0, arr.size() - 1)
	return int(arr[idx])


func _active_specialist_count(u: UnitState) -> int:
	if u == null:
		return 0
	var n: int = 0
	for s: Dictionary in u.steps:
		if StringName(s.get("state", &"active")) == &"active" and StringName(s.get("kind", &"inf")) != &"inf":
			n += 1
	return n


func _defender_kills_from_odds(t: UnitState, od: Dictionary, final_odds: float, bugle: bool) -> int:
	var def_table: Array = _uoc2.get("defender_loss_table", [0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 4, 5])
	var base_k: float = float(_lookup_uoc2_table(def_table, final_odds))
	var dmg_scale: float = float(od.get("damage_scale", 1.0))
	var raw_kills: float = maxf(0.0, base_k * dmg_scale)
	if bugle and raw_kills > 0.0:
		raw_kills = maxf(raw_kills + 0.4, raw_kills * (1.0 + float(_uoc2.get("bugle_damage_bonus", 0.20))))
	return mini(t.total_steps(), roundi(raw_kills))


func _defender_supps_from_odds(od: Dictionary, final_odds: float) -> int:
	var sup_table: Array = _uoc2.get("defender_supp_table", [0, 1, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3])
	var base_s: float = float(_lookup_uoc2_table(sup_table, final_odds))
	var raw_supp: float = maxf(0.0, base_s * float(od.get("supp_scale", 1.0)) * 0.65 + float(od.get("supp_add", 0)) * 0.65)
	return mini(4, roundi(raw_supp))


func _calc_effective_armor(u: UnitState, order: StringName, t: UnitState) -> Dictionary:
	if t == null or t.armor <= 0:
		return {"dir_armor": 0, "at": 0, "eff": 0}
	var dir_red: int = 0
	if t.has_facing:
		var fs: int = HexUtil.flank_shift(t.hex, t.facing, u.hex)
		if fs == 1:
			dir_red += 1
		elif fs >= 2:
			dir_red += 2
	if order == &"melee" and _state.elevation_at(u.hex) > _state.elevation_at(t.hex):
		dir_red += 1
	var dir_armor: int = maxi(0, t.armor - dir_red)
	var atk_at: int = u.anti_tank + u.card_at_bonus
	if u.has_active_step(&"at"):
		atk_at += 2
	if order == &"melee" and u.has_active_step(&"eng"):
		atk_at += 1
	var eff: int = maxi(0, dir_armor - atk_at)
	return {"dir_armor": dir_armor, "at": atk_at, "eff": eff}


func _eval_uoc2(u: UnitState, order: StringName, t: UnitState, od: Dictionary, noise: float) -> Dictionary:
	var atk_eff: float = u.effective_strength(_step_weights)
	var def_eff: float = t.effective_strength(_step_weights)
	var atk_power: float = atk_eff * float(od.get("attack_mult", 1.0))
	var def_power: float = def_eff * t.def_mult
	var log_base: float = float(_uoc2.get("odds_log_base", 1.45))
	var raw_ratio: float = atk_power / maxf(0.1, def_power)
	var base_odds: float = clampf(log(raw_ratio) / log(log_base), float(_uoc2.get("base_odds_min", -3.0)), float(_uoc2.get("base_odds_max", 6.0)))
	var shift_list: Array[Dictionary] = _shifts(u, order, t, od)
	var total_shifts: int = 0
	for s: Dictionary in shift_list:
		total_shifts += int(s["value"])
	var net_odds: float = clampf(base_odds + float(total_shifts) * float(_uoc2.get("shift_step", 0.85)),
		float(_uoc2.get("net_odds_min", -3.0)), float(_uoc2.get("net_odds_max", 9.0)))
	var final_odds: float = net_odds + noise
	var bugle_thr: float = float(_uoc2.get("bugle_melee_odds_threshold", 3.0)) if order == &"melee" else float(_uoc2.get("bugle_odds_threshold", 4.0))
	var bugle: bool = final_odds >= bugle_thr
	var ar: Dictionary = _calc_effective_armor(u, order, t)
	var eff_armor: int = int(ar["eff"])
	var armor_blocked: bool = eff_armor >= 2
	var steps_killed: int = 0 if armor_blocked else _defender_kills_from_odds(t, od, final_odds, bugle)
	var steps_suppressed: int = _defender_supps_from_odds(od, final_odds)
	var splash: int = int(od.get("splash_adjacent_supp", 0))
	if bugle:
		splash += int(_uoc2.get("bugle_splash_supp", 1)) + _commander_special(u, "crit_splash_bonus")
	return {
		"atk_effective": atk_eff, "def_effective": def_eff, "base_odds": base_odds,
		"shifts": shift_list, "total_shifts": total_shifts, "net_odds": net_odds,
		"final_odds": final_odds, "steps_killed": steps_killed, "steps_suppressed": steps_suppressed,
		"bugle_shock": bugle, "splash": splash,
		"armor_blocked": armor_blocked, "effective_armor": eff_armor,
	}


## M2.9 UoC2 统一赔率查表制攻方损兵结算：
## - 仅当警戒拦截、2 格远程炮火（has_counter == false）或目标已钉死（active_steps == 0）时免反击；
## - 其余 1 格交火统一按 final_odds + 攻方活跃特种兵牌数（每张 +1 减损偏移）查 UoC2 attacker_loss_table；
## - 若攻方 0 阵亡，按 UoC2 高赔率压制规则仍可能承受 0~1 点轻度压制；卡车在非劣势赔率下不致高额反杀。
func _calc_counter(u: UnitState, od: Dictionary, t: UnitState, is_overwatch: bool, final_odds: float = 0.0) -> Dictionary:
	if is_overwatch:
		return {"kills": 0, "suppressions": 0, "exempt_reason": "警戒拦截 · 免反击"}
	if not bool(od.get("has_counter", false)):
		return {"kills": 0, "suppressions": 0, "exempt_reason": "远程炮火 · 免反击"}
	if t == null or not t.is_active() or t.pinned or t.active_steps() <= 0:
		return {"kills": 0, "suppressions": 0, "exempt_reason": "目标已钉死 · 免反击"}
	var att_table: Array = _uoc2.get("attacker_loss_table", [5, 4, 3, 2, 1, 1, 1, 0, 0, 0, 0, 0, 0])
	var spec_bonus: int = _active_specialist_count(u)
	var att_odds: float = final_odds + float(spec_bonus)
	var base_ak: int = _lookup_uoc2_table(att_table, att_odds)
	var counter_scale: float = float(od.get("counter_scale", 1.0))
	var ck: int = mini(u.total_steps(), roundi(float(base_ak) * counter_scale))
	if t.has_tag(&"truck") and att_odds >= 0.0:
		ck = mini(ck, 1)
	var cs: int = 0
	if ck == 0:
		# UoC2 高赔率压制：0 阵亡时在中等优势下承受 1 步轻度压制，压倒性优势（>=6）则无损
		cs = 1 if att_odds < 6.0 else 0
	else:
		cs = 1 if att_odds < 2.0 else 0
	return {"kills": ck, "suppressions": cs, "exempt_reason": ""}


func _cmd_attack(u: UnitState, order: StringName, target_id: StringName) -> String:
	var t: UnitState = _state.get_unit(target_id)
	var why: String = _attack_block_reason(u, order, t)
	if why != "":
		return why
	var od: Dictionary = get_order_def(order)
	u.ap = maxf(0.0, snappedf(u.ap - float(od.get("ap", 2.0)), 0.01))
	if u.has_facing and not u.immobile:
		u.facing = HexUtil.direction_to(u.hex, t.hex)
	_resolve_attack(u, order, t, od, false, int(od.get("ammo", 0)))
	return ""


func _resolve_attack(u: UnitState, order: StringName, t: UnitState, od: Dictionary, is_overwatch: bool, ammo_cost: int = 0) -> void:
	var noise: float = (_rng.randf() + _rng.randf() + _rng.randf() - 1.5) * float(_uoc2.get("variance_scale", 0.55))
	var ev: Dictionary = _eval_uoc2(u, order, t, od, noise)
	var was_unfired: bool = not u.has_fired
	u.has_fired = true
	if not is_overwatch:
		u.attacks_left = maxi(0, u.attacks_left - 1)
	if u.card_at_bonus > 0:
		u.card_at_bonus = 0
	if u.card_ignore_cover:
		u.card_ignore_cover = false
	if u.hq_set_piece_bonus > 0:
		u.hq_set_piece_bonus = 0
	if t.intel_marked and u.faction == &"player":
		t.intel_marked = false
	var steps_before: int = t.total_steps()
	var req_kills: int = int(ev["steps_killed"])
	var req_supps: int = int(ev["steps_suppressed"])
	var final_odds: float = float(ev["final_odds"])
	var bugle_shock: bool = bool(ev["bugle_shock"])
	var splash_list: Array[Dictionary] = []
	if int(ev["splash"]) > 0:
		for o: UnitState in _state.active_units(t.faction):
			if o != t and HexUtil.distance(o.hex, t.hex) == 1:
				splash_list.append({"unit": o.id, "suppression": int(ev["splash"])})
	var counter: Dictionary = _calc_counter(u, od, t, is_overwatch, final_odds)
	var c_kills: int = int(counter["kills"])
	var c_supps: int = int(counter["suppressions"])
	var men_per_step: int = int(_rules.get("men_per_step", 20))
	var target_hex: Vector2i = t.hex
	_emit({
		"type": "attack_resolved", "attacker": u.id, "target": t.id, "order": order,
		"base_odds": float(ev["base_odds"]), "shifts": ev["shifts"], "total_shifts": int(ev["total_shifts"]),
		"net_odds": float(ev["net_odds"]), "final_odds": final_odds,
		"steps_killed": req_kills, "steps_suppressed": req_supps,
		"damage": req_kills * men_per_step, "suppression": req_supps,
		"bugle_shock": bugle_shock, "splash": splash_list,
		"counter_kills": c_kills, "counter_suppressions": c_supps,
		"counter_damage": c_kills * men_per_step, "overwatch_triggered": is_overwatch,
		"armor_blocked": bool(ev.get("armor_blocked", false)),
		"effective_armor": int(ev.get("effective_armor", 0)),
		"ambush": was_unfired and u.faction == &"player" and not is_overwatch,
	})
	if ammo_cost > 0:
		u.ammo = maxi(0, u.ammo - ammo_cost)
		_emit({"type": "ammo_changed", "unit": u.id, "ammo": u.ammo})
	var actual_kills: int = 0
	if req_kills > 0:
		actual_kills = t.apply_step_kills(req_kills)
		if actual_kills > 0:
			_emit({"type": "unit_damaged", "unit": t.id, "strength": t.strength, "steps_killed": actual_kills})
	var was_pinned: bool = t.pinned
	if req_supps > 0 and t.total_steps() > 0:
		_apply_step_suppression(t, req_supps)
	var became_pinned: bool = (not was_pinned) and t.pinned
	if t.total_steps() > 0 and t.overwatch and (bool(od.get("breaks_overwatch", false)) or t.pinned):
		t.overwatch = false
		_emit({"type": "overwatch_broken", "unit": t.id, "reason": String(order)})
	for s: Dictionary in splash_list:
		var su: UnitState = _state.get_unit(s["unit"])
		_apply_step_suppression(su, int(s["suppression"]))
		if su != null and su.is_active() and su.overwatch and su.pinned:
			su.overwatch = false
			_emit({"type": "overwatch_broken", "unit": su.id, "reason": "pinned"})
	# 反击
	if c_kills > 0:
		var uk: int = u.apply_step_kills(c_kills)
		if uk > 0:
			_emit({"type": "unit_damaged", "unit": u.id, "strength": u.strength, "steps_killed": uk})
	if c_supps > 0 and u.total_steps() > 0:
		_apply_step_suppression(u, c_supps)
	# 地形动态破坏
	if bool(od.get("burns_sorghum", false)) and _state.terrain_at(target_hex) == "S":
		var burnt: String = str(_state.terrain_info(target_hex).get("burnt_to", "S_BURNT"))
		_state.terrain[target_hex] = burnt
		_emit({"type": "terrain_changed", "hex": target_hex, "code": burnt})
	if _state.terrain_at(target_hex) == "V" and final_odds >= float(_rules.get("village_ruin_odds_threshold", 2.5)):
		var ruined: String = str(_state.terrain_info(target_hex).get("ruined_to", "V_RUIN"))
		_state.terrain[target_hex] = ruined
		_emit({"type": "terrain_changed", "hex": target_hex, "code": ruined})
	# 警戒
	if not is_overwatch:
		if u.faction == &"player":
			var alert_add: int = int(od.get("alert", 0))
			if alert_add > 0 and not u.equipment.is_empty():
				var acc_defs2: Dictionary = BaseManager.equipment_data().get("accessories", {})
				for eq2: String in u.equipment:
					var ad2: Variant = acc_defs2.get(eq2, null)
					if ad2 is Dictionary:
						alert_add = maxi(0, alert_add - int((ad2 as Dictionary).get("alert_reduction", 0)))
			_add_alert(alert_add)
		elif _state.alert == 0:
			_add_alert(1)
	elif _state.alert == 0:
		_add_alert(1)
	# 击毁 or 击退/围歼 + 溃军生成
	var shattered: bool = false
	if t.total_steps() <= 0:
		_destroy_unit(t, "attack", u)
		if actual_kills > 0:
			_try_spawn_straggler(t, u, bugle_shock)
	else:
		if not t.immobile:
			var ret_loss: float = float(_uoc2.get("retreat_loss_ratio", 0.35))
			var base_ret_p: float = float(_lookup_uoc2_table(_uoc2.get("retreat_prob_table", [0, 0, 0, 0, 10, 30, 50, 70, 80, 90, 100, 100, 100]), final_odds)) / 100.0
			if became_pinned or float(actual_kills) >= float(steps_before) * ret_loss:
				base_ret_p = maxf(base_ret_p, 0.85)
			if base_ret_p > 0.0 and _rng.randf() < base_ret_p:
				shattered = _apply_retreat_or_shatter(t, u)
		if actual_kills > 0 or shattered:
			_try_spawn_straggler(t, u, shattered or bugle_shock)
	if u.total_steps() <= 0 and u.is_active():
		_destroy_unit(u, "counter", t)
		if c_kills > 0:
			_try_spawn_straggler(u, t, false)


func _find_retreat_hex(t: UnitState, attacker_hex: Vector2i) -> Vector2i:
	var is_veh: bool = t.has_tag(&"vehicle") or t.road_only
	var opp_zoc: Dictionary = _state.zoc_hexes_against(t.faction)
	var cands: Array[Vector2i] = []
	for n: Vector2i in HexUtil.neighbors(t.hex):
		if not _state.in_bounds(n) or not _state.is_passable(n):
			continue
		if is_veh and (_state.is_vehicle_blocked(n) or not bool(_state.terrain_info(n).get("vehicle_passable", true))):
			continue
		if t.road_only and not _state.is_road(n):
			continue
		if _state.unit_at(n) != null:
			continue
		if opp_zoc.has(n):
			continue
		cands.append(n)
	if cands.is_empty():
		return NO_HEX
	cands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: int = HexUtil.distance(a, attacker_hex)
		var db: int = HexUtil.distance(b, attacker_hex)
		if da != db:
			return da > db
		var ca: int = _state.cover_at(a)
		var cb: int = _state.cover_at(b)
		if ca != cb:
			return ca < cb
		return a.y < b.y or (a.y == b.y and a.x < b.x))
	return cands[0]


## 返回 true 表示触发了围歼 Shatter
func _apply_retreat_or_shatter(t: UnitState, attacker: UnitState) -> bool:
	var dest: Vector2i = _find_retreat_hex(t, attacker.hex)
	if dest != NO_HEX:
		var from_h: Vector2i = t.hex
		if t.entrenched:
			t.entrenched = false
			_emit({"type": "unit_entrenched", "unit": t.id, "active": false})
		if t.overwatch:
			t.overwatch = false
			_emit({"type": "overwatch_broken", "unit": t.id, "reason": "retreated"})
		t.hex = dest
		if t.is_dragging() and _state.assets.has(t.dragging):
			_state.assets[t.dragging]["hex"] = dest
		_emit({"type": "unit_retreated", "unit": t.id, "from": from_h, "to": dest})
		return false
	# 无路可退 -> 围歼 Shatter：额外消灭 1 步并压制全部剩余槽位
	var extra_kills: int = int(_uoc2.get("shatter_extra_kills", 1))
	var actual_extra: int = t.apply_step_kills(extra_kills)
	if t.total_steps() > 0:
		t.apply_step_suppressions(t.active_steps())
	if t.overwatch:
		t.overwatch = false
		_emit({"type": "overwatch_broken", "unit": t.id, "reason": "shattered"})
	var men_per_step: int = int(_rules.get("men_per_step", 20))
	_emit({"type": "unit_shattered", "unit": t.id, "extra_kills": actual_extra, "extra_damage": actual_extra * men_per_step})
	_emit({"type": "unit_damaged", "unit": t.id, "strength": t.strength, "steps_killed": actual_extra})
	if t.total_steps() > 0:
		_emit({"type": "unit_suppressed", "unit": t.id, "suppression": t.suppression, "pinned": t.pinned})
	else:
		_destroy_unit(t, "shatter", attacker)
	return true


func _apply_step_suppression(t: UnitState, count: int) -> void:
	if t == null or not t.is_active() or count <= 0:
		return
	var done: int = t.apply_step_suppressions(count)
	if done > 0 or t.pinned:
		_emit({"type": "unit_suppressed", "unit": t.id, "suppression": t.suppression, "pinned": t.pinned})


func _destroy_unit(t: UnitState, cause: String, killer: UnitState) -> void:
	if not t.is_active():
		return
	t.steps.clear()
	t.sync_derived_fields()
	t.status = &"destroyed"
	t.overwatch = false
	t.entrenched = false
	_emit({"type": "unit_destroyed", "unit": t.id, "cause": cause})
	if t.is_dragging():
		var aid: StringName = t.dragging
		t.dragging = &""
		var a: Dictionary = _state.assets[aid]
		a["status"] = &"map"
		a["carried_by"] = &""
		a["hex"] = t.hex
		_emit({"type": "drag_stopped", "unit": t.id, "asset": aid})
	for aid2: StringName in _state.assets.keys():
		var a2: Dictionary = _state.assets[aid2]
		if StringName(a2["carried_by"]) == t.id and StringName(a2["status"]) == &"carried":
			a2["status"] = &"map"
			a2["carried_by"] = &""
			a2["hex"] = t.hex
			_emit({"type": "asset_spawned", "asset": aid2, "kind": a2["kind"], "hex": t.hex})
	t.carried_loot.clear()
	if t.faction == &"player":
		t.commander_fate = &"kia" if _rng.coin() else &"captured"
	else:
		_on_enemy_destroyed(t, killer)
	if killer != null and killer.is_active() and killer.faction != t.faction:
		var refill: int = int(_rules.get("kill_ammo_refill", 2))
		var cap: int = killer.ammo_initial + int(_rules.get("ammo_cap_bonus", 2))
		var na: int = maxi(killer.ammo, mini(cap, killer.ammo + refill))
		if na != killer.ammo:
			killer.ammo = na
			_emit({"type": "ammo_changed", "unit": killer.id, "ammo": killer.ammo})
	_check_all_player_gone()


func _on_enemy_destroyed(t: UnitState, killer: UnitState) -> void:
	var tpl: Dictionary = _template(String(t.template))
	var od: Dictionary = tpl.get("on_destroyed", {})
	if od.has("spawn_asset"):
		for _i: int in range(int(od.get("count", 1))):
			var aid: StringName = _new_asset(str(od["spawn_asset"]), t.hex)
			_emit({"type": "asset_spawned", "asset": aid, "kind": str(od["spawn_asset"]), "hex": t.hex})
	if bool(od.get("spawn_wreck", tpl.get("spawns_wreck", false))):
		_state.wrecks[t.hex] = true
		_emit({"type": "wreck_spawned", "hex": t.hex})
		for h: Vector2i in HexUtil.hexes_in_range(t.hex, 1):
			if _state.in_bounds(h) and _state.terrain_at(h) == "S":
				var burnt: String = str(_state.terrain_info(h).get("burnt_to", "S_BURNT"))
				_state.terrain[h] = burnt
				_emit({"type": "terrain_changed", "hex": h, "code": burnt})
	if od.has("terrain_to"):
		var code: String = str(od["terrain_to"])
		if code == "":
			code = str(_state.terrain_info(t.hex).get("destroyed_to", "V"))
		_state.terrain[t.hex] = code
		_emit({"type": "terrain_changed", "hex": t.hex, "code": code})
	if od.has("drop_loot"):
		var lid: StringName = _new_asset(str(od["drop_loot"]), t.hex)
		_emit({"type": "asset_spawned", "asset": lid, "kind": str(od["drop_loot"]), "hex": t.hex})
	var delay: int = int(od.get("delay_reinforcement", tpl.get("delay_reinforcement", 0)))
	if delay > 0 and not _state.reinforcement.is_empty() and not bool(_state.reinforcement.get("arrived", true)):
		_state.reinforcement["delay_bonus"] = int(_state.reinforcement.get("delay_bonus", 0)) + delay
		_state.reinforcement["arrive_round"] = int(_state.reinforcement["arrive_round"]) + delay
		_emit({"type": "reinforcement_delayed", "delta": delay, "arrive_round": int(_state.reinforcement["arrive_round"])})
	if killer != null and killer.faction == &"player":
		var drops: Variant = SimDyn.call_static(LOOT_TABLE_PATH, "roll", [_rng, String(t.template)], [])
		if drops is Array:
			for d: Variant in drops:
				var item: String = ""
				var cnt: int = 1
				if d is Dictionary:
					var dd: Dictionary = d
					item = str(dd.get("id", dd.get("item", "")))
					cnt = maxi(1, int(dd.get("count", 1)))
				else:
					item = str(d)
				if item == "":
					continue
				var drop_packs: int = cnt
				if item == "rifle_ammo":
					drop_packs = clampi(ceili(float(cnt) / 150.0), 1, 3)
				elif item == "grenades":
					drop_packs = 1
				for _ci: int in range(drop_packs):
					_loot_drops.append(item)
				var idef: Variant = _items.get(item, {})
				var iname: String = str((idef as Dictionary).get("name", item)) if idef is Dictionary else item
				_emit({"type": "loot_picked", "unit": killer.id, "item": item, "count": cnt, "source": "drop", "name": iname})
	for oid: StringName in _state.objectives.keys():
		var o: Dictionary = _state.objectives[oid]
		if StringName(o["target"]) == t.id and StringName(o["state"]) == &"active":
			o["progress"] = 1
			_set_objective(oid, &"completed")


func _primary_objective_id() -> StringName:
	for oid: StringName in _state.objectives.keys():
		if StringName(_state.objectives[oid].get("type", &"")) == &"primary":
			return oid
	return PRIMARY_OBJECTIVE


func _set_objective(oid: StringName, new_state: StringName) -> void:
	var o: Dictionary = _state.objectives.get(oid, {})
	if o.is_empty():
		return
	o["state"] = new_state
	_emit({"type": "objective_updated", "id": oid, "state": new_state, "progress": o["progress"], "count": o["count"]})
	if oid == _primary_objective_id() and new_state == &"completed":
		_open_extraction()


func _open_extraction() -> void:
	if _state.extraction_open:
		return
	_state.extraction_open = true
	_emit({"type": "extraction_opened"})


# ---------------- 拖拽 ----------------

func _drag_attach_block_reason(u: UnitState, aid: StringName) -> String:
	if not u.can_drag:
		return "只有步兵连能拖拽重型资产"
	if u.pinned:
		return "被钉死，不能开始拖拽"
	if u.is_dragging():
		return "已在拖拽"
	var ap_need: float = float(get_order_def(&"drag_attach").get("ap", 2.0))
	if u.ap + 1e-6 < ap_need:
		return "行动点不足"
	var a: Dictionary = _state.get_asset(aid)
	if a.is_empty():
		return "未知资产"
	if not bool(a["heavy"]):
		return "轻型战利品无需拖拽"
	if StringName(a["status"]) != &"map":
		return "资产不可拖拽"
	var tags: Array = a.get("draggable_by_tags", [])
	if not tags.is_empty():
		var ok: bool = false
		for tg: Variant in tags:
			if u.has_tag(StringName(str(tg))):
				ok = true
		if not ok:
			return "该单位不能拖拽此资产"
	if HexUtil.distance(u.hex, a["hex"]) > 1:
		return "需在资产同格或相邻格"
	return ""


func _cmd_drag_attach(u: UnitState, aid: StringName) -> String:
	var why: String = _drag_attach_block_reason(u, aid)
	if why != "":
		return why
	var ap_need: float = float(get_order_def(&"drag_attach").get("ap", 2.0))
	var a: Dictionary = _state.assets[aid]
	a["status"] = &"carried"
	a["carried_by"] = u.id
	a["hex"] = u.hex
	u.dragging = aid
	u.ap = minf(u.effective_max_ap(), maxf(0.0, snappedf(u.ap - ap_need, 0.01)))
	if u.overwatch:
		u.overwatch = false
		_emit({"type": "overwatch_broken", "unit": u.id, "reason": "drag_attach"})
	_emit({"type": "drag_started", "unit": u.id, "asset": aid})
	return ""


func _cmd_drag_release(u: UnitState) -> String:
	if not u.is_dragging():
		return "没有在拖拽"
	var ap_need: float = float(get_order_def(&"drag_release").get("ap", 1.0))
	if u.ap + 1e-6 < ap_need:
		return "行动点不足"
	var aid: StringName = u.dragging
	var a: Dictionary = _state.assets[aid]
	a["status"] = &"map"
	a["carried_by"] = &""
	a["hex"] = u.hex
	u.dragging = &""
	u.ap = maxf(0.0, snappedf(u.ap - ap_need, 0.01))
	_emit({"type": "drag_stopped", "unit": u.id, "asset": aid})
	return ""


# ---------------- 撤离 ----------------

func _carries_primary(u: UnitState) -> bool:
	if not u.is_dragging():
		return false
	var prim: Dictionary = _state.objectives.get(_primary_objective_id(), {})
	if prim.is_empty() or str(prim.get("asset", "")) == "":
		return false
	return str(_state.assets[u.dragging]["kind"]) == str(prim["asset"])


func _extract_block_reason(u: UnitState) -> String:
	if u.faction != &"player":
		return "敌军不能撤离"
	if not _state.is_extraction_hex(u.hex):
		return "不在撤离区"
	if u.pinned:
		return "被钉死，不能撤离"
	var ap_need: float = float(get_order_def(&"extract").get("ap", 2.0))
	if u.ap + 1e-6 < ap_need:
		return "行动点不足"
	if not _state.extraction_open and not _carries_primary(u):
		return "撤离区尚未开放（需先完成主目标）"
	return ""


func _cmd_extract(u: UnitState) -> String:
	var why: String = _extract_block_reason(u)
	if why != "":
		return why
	var ap_need: float = float(get_order_def(&"extract").get("ap", 2.0))
	u.ap = maxf(0.0, snappedf(u.ap - ap_need, 0.01))
	_do_extract(u)
	_check_all_player_gone()
	return ""


func _do_extract(u: UnitState) -> void:
	var carried: Array = []
	for aid: StringName in _state.assets.keys():
		var a: Dictionary = _state.assets[aid]
		if StringName(a["carried_by"]) == u.id and StringName(a["status"]) == &"carried":
			a["status"] = &"extracted"
			carried.append(aid)
			if bool(a["heavy"]):
				_state.assets_extracted.append({"asset": aid, "kind": a["kind"], "name": a["name"], "by": u.id})
			else:
				_state.loot_collected.append(str(a["kind"]))
	u.dragging = &""
	u.carried_loot.clear()
	u.overwatch = false
	u.entrenched = false
	u.status = &"extracted"
	_emit({"type": "unit_extracted", "unit": u.id, "carried": carried})
	for aid2: Variant in carried:
		var kind: String = str(_state.assets[aid2]["kind"])
		for oid: StringName in _state.objectives.keys():
			var o: Dictionary = _state.objectives[oid]
			if str(o["asset"]) == kind and StringName(o["state"]) == &"active":
				o["progress"] = int(o["progress"]) + 1
				if int(o["progress"]) >= int(o["count"]):
					_set_objective(oid, &"completed")
				else:
					_emit({"type": "objective_updated", "id": oid, "state": o["state"], "progress": o["progress"], "count": o["count"]})
	if _state.objective_state(_primary_objective_id()) == &"completed":
		_open_extraction()


# ---------------- M4.3 团部一次性消耗战术卡 ----------------

func _cmd_use_card(card_id: String, target_uid: StringName = &"", target_hex_raw: Variant = null) -> String:
	if _state.phase != &"player":
		return "只能在玩家阶段使用团部战术卡"
	if _state.hq_cp <= 0:
		return "本回合团部指挥点（CP）已耗尽"
	var idx: int = _state.tactical_cards.find(card_id)
	if idx < 0:
		return "本局未携带或已用完该战术卡"
	var cards_meta: Dictionary = BaseManager.tactical_cards_data()
	var cdef: Dictionary = cards_meta.get(card_id, {})
	var cname: String = str(cdef.get("name", card_id))
	var summary: String = ""
	match card_id:
		"charge_bugle":
			for u: UnitState in _state.active_units(&"player"):
				u.card_bugle_bonus += 1
				u.recover_steps(1)
			summary = "冲锋号吹响！本回合全团白刃/奇袭 +1 偏移，全团各恢复 1 格压制！"
		"local_guide":
			var u: UnitState = _state.get_unit(target_uid)
			if u == null or not u.is_active() or u.faction != &"player":
				return "请选择一个我方活跃连队"
			u.card_guide_active = true
			u.ap = snappedf(u.ap + 2.0, 0.01)
			summary = "老乡带路：%s 本回合额外 +2 AP，穿插暗沟/高地更顺畅！" % u.name
		"commissar_rally":
			var u: UnitState = _state.get_unit(target_uid)
			if u == null or not u.is_active() or u.faction != &"player":
				return "请选择一个我方活跃连队"
			u.recover_steps(2)
			summary = "政委督战：%s 恢复 2 格压制并解除钉死！" % u.name
		"bundle_grenade":
			var u: UnitState = _state.get_unit(target_uid)
			if u == null or not u.is_active() or u.faction != &"player":
				return "请选择一个我方活跃连队"
			u.card_at_bonus += 2
			u.card_ignore_cover = true
			summary = "集束手榴弹配发：%s 下次攻击反甲 +2 且无视工事/掩体！" % u.name
		"guerrilla_delay":
			var rf: Dictionary = _state.reinforcement
			if not rf.is_empty() and not bool(rf.get("arrived", false)):
				rf["arrive_round"] = int(rf.get("arrive_round", 7)) + 2
			summary = "游击袭扰得手：日军东端摩托化增援推迟 +2 回合！"
		"militia_sabotage":
			if target_hex_raw == null:
				return "请选择一个公路格"
			var h: Vector2i = HexUtil.from_array(target_hex_raw) if target_hex_raw is Array else (target_hex_raw as Vector2i)
			if not _state.in_bounds(h) or _state.terrain_at(h) != "R":
				return "只能破坏完好的公路格（R）"
			if _state.unit_at(h) != null:
				return "该公路格上有单位占领，无法破交"
			_state.terrain[h] = "R_BROKEN"
			_emit({"type": "terrain_changed", "hex": h, "from": "R", "to": "R_BROKEN", "code": "R_BROKEN", "by": &"hq_card"})
			summary = "民兵破交成功：目标公路已炸毁为被毁公路，日军车辆无法通行！"
		"stretcher_team":
			var u: UnitState = _state.get_unit(target_uid)
			if u == null or not u.is_active() or u.faction != &"player":
				return "请选择一个我方活跃连队"
			if u.total_steps() >= u.start_steps:
				return "%s 当前未减员，无需抢救" % u.name
			u.steps.append({"kind": &"inf", "state": &"suppressed"})
			u.sync_derived_fields()
			summary = "战地担架队抢救成功：%s 恢复 1 个轻伤步数！" % u.name
		"inside_intel":
			_state.alert = maxi(0, _state.alert - 2)
			for e: UnitState in _state.active_units(&"enemy"):
				e.intel_marked = true
			summary = "内线密报启用：警戒度 -2，全图日军暴露弱点（下次受击 +1 偏移）！"
		_:
			return "未知战术卡：" + card_id

	_state.hq_cp = maxi(0, _state.hq_cp - 1)
	_state.tactical_cards.remove_at(idx)
	_state.cards_used.append(card_id)
	_emit({"type": "card_used", "card": card_id, "name": cname, "unit": target_uid, "summary": summary, "hq_cp": _state.hq_cp})
	return ""


# ---------------- M4.5 常驻团部指挥指令（消耗 1 点每回合 CP）与急行军 ----------------

func _cmd_use_hq_order(order_id: String, unit_id: StringName = &"", target_id: StringName = &"") -> String:
	if _state.phase != &"player":
		return "只能在玩家阶段下达团部指令"
	if _state.hq_cp <= 0:
		return "本回合团部指挥点（CP）已耗尽（%d/%d）" % [_state.hq_cp, _state.hq_cp_max]
	var cname: String = ""
	var summary: String = ""
	match order_id:
		"set_piece":
			var u: UnitState = _state.get_unit(unit_id)
			if u == null or not u.is_active() or u.faction != &"player":
				return "请先选中一个我方活跃连队"
			u.hq_set_piece_bonus += 1
			cname = "协同定点强攻"
			summary = "团部协同定点强攻：%s 下次攻击享 +1 偏移！" % u.name
		"feint_hq":
			var t: UnitState = _state.get_unit(target_id)
			if t == null or not t.is_active() or t.faction != &"enemy":
				return "请指定一个活跃敌军目标"
			if t.overwatch:
				t.overwatch = false
				_emit({"type": "overwatch_broken", "unit": t.id, "reason": "hq_feint"})
			t.apply_step_suppressions(1)
			cname = "团部佯攻牵制"
			summary = "团部佯攻牵制：%s 警戒破除并受 1 步压制！" % t.name
		"fire_support":
			var t2: UnitState = _state.get_unit(target_id)
			if t2 == null or not t2.is_active() or t2.faction != &"enemy":
				return "请指定一个活跃敌军目标"
			var supporter: UnitState = null
			for pu: UnitState in _state.active_units(&"player"):
				if not pu.pinned and pu.ammo >= 1 and (pu.has_active_step(&"mg") or pu.has_active_step(&"mortar")):
					supporter = pu
					break
			if supporter == null:
				return "场上无可用弹药的活跃 [M]机枪 / [●]迫击炮 支援单位"
			supporter.ammo = maxi(0, supporter.ammo - 1)
			t2.apply_step_suppressions(2)
			cname = "团部重火力压制"
			summary = "团部调度 %s 远程火力覆盖：%s 受 2 步压制！" % [supporter.name, t2.name]
		_:
			return "未知团部指令：" + order_id
	_state.hq_cp = maxi(0, _state.hq_cp - 1)
	_emit({"type": "hq_order_used", "order": order_id, "name": cname, "unit": unit_id, "target": target_id, "summary": summary, "hq_cp": _state.hq_cp})
	return ""


func _forced_march_block_reason(u: UnitState) -> String:
	if u.faction != &"player" or not u.is_active():
		return "非活跃我方单位"
	if u.immobile:
		return "固定单位无法急行军"
	if u.pinned:
		return "被钉死，无法急行军"
	if u.is_dragging():
		return "拖拽重型资产时无法急行军"
	if u.forced_marched:
		return "本回合已急行军"
	if u.attacks_left <= 0:
		return "本回合已使用攻击权，无法切换急行军"
	if u.overwatch:
		return "警戒状态无法急行军"
	return ""


func _cmd_forced_march(u: UnitState) -> String:
	var why: String = _forced_march_block_reason(u)
	if why != "":
		return why
	u.attacks_left = 0
	u.forced_marched = true
	u.ap = snappedf(u.ap + 2.0, 0.01)
	_emit({"type": "forced_march", "unit": u.id, "ap": u.ap})
	return ""


func _cmd_withdraw_all() -> String:
	if _state.phase != &"player":
		return "只能在玩家阶段全军撤离"
	if not _state.extraction_open:
		return "撤离区尚未开放（需先完成主目标）"
	for u: UnitState in _state.active_units(&"player"):
		if _state.is_extraction_hex(u.hex):
			_do_extract(u)
		else:
			_encircle(u)
	_finish()
	return ""


func _encircle(u: UnitState) -> void:
	if not u.is_active():
		return
	u.status = &"encircled"
	u.overwatch = false
	u.commander_fate = &"kia" if _rng.coin() else &"captured"
	for aid: StringName in _state.assets.keys():
		var a2: Dictionary = _state.assets[aid]
		if StringName(a2["carried_by"]) == u.id and StringName(a2["status"]) == &"carried":
			a2["status"] = &"lost"
	_emit({"type": "unit_encircled", "unit": u.id, "fate": u.commander_fate})


func _check_all_player_gone() -> void:
	if _state.over:
		return
	if _state.active_units(&"player").is_empty():
		_finish()


# =====================================================================
# 阶段 / 回合
# =====================================================================

func end_player_phase() -> Array[Dictionary]:
	if _state.over or _state.phase != &"player":
		var rej: Array[Dictionary] = [{"type": "command_rejected", "reason": "当前不能结束玩家阶段"}]
		return rej
	_last_move = {}
	var sink: Array[Dictionary] = []
	_sinks.append(sink)
	_state.phase = &"enemy"
	_enemy_cmds = 0
	for eu: UnitState in _state.active_units(&"enemy"):
		if eu.overwatch:
			eu.overwatch = false
			_emit({"type": "overwatch_broken", "unit": eu.id, "reason": "turn_start"})
	_emit({"type": "phase_changed", "phase": "enemy"})
	_run_enemy_ai()
	if not _state.over:
		_end_round()
	_sinks.pop_back()
	return sink


func _run_enemy_ai() -> void:
	if enemy_ai_override.is_valid():
		enemy_ai_override.call(self)
		return
	var s: Script = SimDyn.load_script(ENEMY_AI_PATH)
	if SimDyn.has_static(s, "take_turn"):
		s.call("take_turn", self)


func _end_round() -> void:
	var st: BattleState = _state
	st.phase = &"end"
	_emit({"type": "phase_changed", "phase": "end"})
	# 步数压制恢复（从左向右恢复空心步数）
	for id: StringName in st.unit_order:
		var u: UnitState = st.units[id]
		if not u.is_active():
			continue
		var rec: int = u.supp_recovery + _commander_special(u, "supp_recovery_bonus") + _commander_special(u, "suppression_recovery")
		if rec > 0 and u.suppressed_steps() > 0:
			var recovered: int = u.recover_steps(rec)
			if recovered > 0:
				_emit({"type": "unit_suppressed", "unit": u.id, "suppression": u.suppression, "pinned": u.pinned})
	# 溃军移动
	_move_stragglers_end_of_round()
	# 炮楼警戒自增
	if st.alert >= 1 and _alert_tick_source_alive():
		_add_alert(1)
	if st.current_round >= st.turn_limit:
		for u2: UnitState in st.active_units(&"player"):
			_encircle(u2)
		_finish()
		return
	st.current_round += 1
	st.hq_cp = st.hq_cp_max
	for id2: StringName in st.unit_order:
		var u3: UnitState = st.units[id2]
		if u3.is_active():
			u3.card_bugle_bonus = 0
			u3.card_guide_active = false
			u3.hq_set_piece_bonus = 0
			u3.attacks_left = u3.max_attacks_per_turn
			u3.forced_marched = false
			u3.ap = u3.effective_max_ap()
			if u3.faction == &"player" and u3.overwatch:
				u3.overwatch = false
				_emit({"type": "overwatch_broken", "unit": u3.id, "reason": "turn_start"})
	_emit({"type": "round_started", "round": st.current_round})
	_update_reinforcements(true)
	st.phase = &"player"
	_emit({"type": "phase_changed", "phase": "player"})


func _commander_special(u: UnitState, key: String) -> int:
	var total: int = 0
	var traits: Variant = u.commander.get("traits", [])
	if traits is Array:
		for tr: Variant in traits:
			if not (tr is Dictionary):
				continue
			var trd: Dictionary = tr
			for field: String in ["modifiers", "special"]:
				var m: Variant = trd.get(field, {})
				if m is Dictionary and (m as Dictionary).has(key):
					var val: Variant = (m as Dictionary)[key]
					if val is int or val is float:
						total += int(val)
	return total


func _alert_tick_source_alive() -> bool:
	for u: UnitState in _state.active_units(&"enemy"):
		var od: Dictionary = _template(String(u.template)).get("on_destroyed", {})
		if bool(od.get("stop_alert_tick", false)) or u.has_tag(&"blockhouse"):
			return true
	return false


func _add_alert(n: int) -> void:
	if n <= 0:
		return
	if _alert_buffer > 0:
		var absorbed: int = mini(_alert_buffer, n)
		_alert_buffer -= absorbed
		n -= absorbed
		if n <= 0:
			return
	_state.alert += n
	_state.alert_peak = maxi(_state.alert_peak, _state.alert)
	_emit({"type": "alert_changed", "alert": _state.alert})
	if not _state.convoy_alerted and _state.alert >= 1:
		_state.convoy_alerted = true
		_emit({"type": "convoy_alerted"})
	_update_reinforcements(false)


func _update_reinforcements(round_start: bool) -> void:
	var st: BattleState = _state
	var r: Dictionary = st.reinforcement
	if r.is_empty() or bool(r["arrived"]):
		return
	if round_start and bool(r["warned"]) and st.current_round >= int(r["arrive_round"]):
		_spawn_reinforcements()
		return
	var crossed: int = 0
	for t: int in r["thresholds"]:
		if st.alert >= t:
			crossed += 1
	r["thresholds_crossed"] = crossed
	var delay: int = int(r.get("delay_bonus", 0))
	var target: int = maxi(int(r["base_round"]) - crossed, int(r["min_round"])) + delay
	if bool(r["warned"]):
		target = maxi(target, int(r["warn_round"]) + int(r["min_warn"]))
	target = maxi(target, st.current_round + 1)
	if not bool(r["warned"]):
		if st.current_round >= target - int(r["warn_ahead"]):
			r["warned"] = true
			r["warn_round"] = st.current_round
			r["arrive_round"] = maxi(target, st.current_round + int(r["min_warn"]))
			_emit_warning()
		else:
			r["arrive_round"] = target
	elif target < int(r["arrive_round"]):
		r["arrive_round"] = target
		_emit_warning()


func _emit_warning() -> void:
	var r: Dictionary = _state.reinforcement
	var entry: Array[Vector2i] = []
	for h: Vector2i in r["entry"]:
		entry.append(h)
	var comp: Array = []
	var names: Array = []
	for c: String in r["composition"]:
		comp.append(c)
		names.append(str(_template(c).get("name", c)))
	_emit({"type": "reinforcement_warning", "arrive_round": int(r["arrive_round"]), "entry_hexes": entry,
		"composition": comp, "composition_names": names})


func _spawn_reinforcements() -> void:
	var r: Dictionary = _state.reinforcement
	r["arrived"] = true
	var ids: Array[StringName] = []
	var entry: Array[Vector2i] = r["entry"]
	var i: int = 0
	for tid: String in r["composition"]:
		var want: Vector2i = entry[i % entry.size()] if not entry.is_empty() else Vector2i.ZERO
		var hex: Vector2i = want if (_state.unit_at(want) == null and _state.is_passable(want)) else _nearest_free(want, true)
		var u: UnitState = _make_unit(StringName("reinf_%d" % (i + 1)), "", tid, &"enemy", &"reinforcement", hex, -1, 0, -1, {}, -1)
		_add_unit(u)
		ids.append(u.id)
		i += 1
	_emit({"type": "reinforcement_arrived", "units": ids})


# =====================================================================
# 结束 / 结算
# =====================================================================

func _finish() -> void:
	var st: BattleState = _state
	if st.over:
		return
	st.over = true
	st.phase = &"over"
	_last_move = {}
	for oid: StringName in st.objectives.keys():
		if StringName(st.objectives[oid]["state"]) == &"active":
			_set_objective(oid, &"failed")
	var result: StringName = &"defeat"
	if st.objective_state(_primary_objective_id()) == &"completed":
		result = &"victory"
	else:
		for oid2: StringName in st.objectives.keys():
			var o: Dictionary = st.objectives[oid2]
			if StringName(o["type"]) != &"primary" and int(o["progress"]) > 0:
				result = &"partial"
	st.result = result
	_emit({"type": "battle_ended", "result": result})
	if auto_write_report:
		report_path = build_settlement_report().save_to_user("_s%d_%d" % [_seed, Time.get_ticks_usec() % 1000000])


func build_settlement_report() -> BattleSettlementReport:
	var st: BattleState = _state
	var r: BattleSettlementReport = BattleSettlementReport.new()
	r.level_id = st.level_id
	r.seed_value = _seed
	r.result = String(st.result) if st.over else "ongoing"
	r.rounds_used = st.current_round
	r.pows_captured = st.pows_captured
	r.stragglers_rallied = st.stragglers_rallied
	r.cards_used = st.cards_used.duplicate()
	for ir: Dictionary in st.intel_reveals:
		r.intel_reveals.append(json_safe(ir))
	for u: UnitState in _player_units_all():
		r.units.append({
			"id": String(u.id), "name": u.name, "template": String(u.template),
			"start_strength": u.start_strength, "end_strength": u.strength,
			"start_steps": u.start_steps, "end_steps": u.total_steps(),
			"status": String(u.status), "commander_fate": String(u.commander_fate),
			"commander": str(u.commander.get("name", "")), "ammo": u.ammo,
			"mines_left": u.mines_left.duplicate(),
		})
	for a: Dictionary in st.assets_extracted:
		r.assets_extracted.append({"asset": String(a["asset"]), "kind": str(a["kind"]), "name": str(a["name"]), "by": String(a["by"])})
	for l: String in st.loot_collected:
		r.loot.append(l)
	for d: String in _loot_drops:
		r.loot.append(d)
	for oid: StringName in st.objectives.keys():
		var o: Dictionary = st.objectives[oid]
		r.objectives[String(oid)] = {"state": String(o["state"]), "label": str(o["label"]), "type": String(o["type"]),
			"progress": int(o["progress"]), "count": int(o["count"])}
	r.alert_peak = st.alert_peak
	for e: Dictionary in _log:
		var t: String = str(e.get("type", ""))
		if t in ["phase_changed", "ammo_changed", "unit_suppressed"]:
			continue
		r.events.append(json_safe(e))
	return r


func _player_units_all() -> Array[UnitState]:
	var out: Array[UnitState] = []
	for id: StringName in _state.unit_order:
		var u: UnitState = _state.units[id]
		if u.faction == &"player":
			out.append(u)
	return out


static func json_safe(v: Variant) -> Variant:
	if v is Vector2i:
		var o: Vector2i = HexUtil.axial_to_offset(v)
		return [o.x, o.y]
	if v is StringName:
		return String(v)
	if v is Dictionary:
		var d: Dictionary = {}
		for k: Variant in (v as Dictionary).keys():
			d[str(k)] = json_safe((v as Dictionary)[k])
		return d
	if v is Array:
		var a: Array = []
		for x: Variant in v:
			a.append(json_safe(x))
		return a
	return v


# =====================================================================
# 事件
# =====================================================================

func _emit(ev: Dictionary) -> void:
	_log.append(ev)
	for s: Variant in _sinks:
		(s as Array).append(ev)
