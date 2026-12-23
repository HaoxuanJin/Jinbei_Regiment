class_name BattleSim
extends RefCounted
## M1.5 战斗逻辑唯一入口（6 AP 统一池 + 纯 UoC2 有效兵力比 + 警戒/击退/围歼/地形交互/撤销移动）。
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
var _asset_counter: int = 0
var _enemy_cmds: int = 0
var _loot_drops: Array[String] = []
var _last_move: Dictionary = {}          # 纯移动撤销快照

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


func _setup(lv: Dictionary, ctx: BaseSupportContext, _start_in_deployment: bool = false) -> void:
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
		var eu: UnitState = _make_unit(StringName(str(ed.get("id", ""))), str(ed.get("name", "")), str(ed.get("template", "")),
			&"enemy", StringName(str(ed.get("role", ""))), _off(ed.get("at", [0, 0])), int(ed.get("strength", -1)), 0, -1, {}, facing_ov)
		enemy_units.append(eu)
	# 我方单位
	for lo: UnitLoadout in ctx.units:
		var hex: Vector2i = _pick_deploy_hex(enemy_units)
		var u: UnitState = _make_unit(StringName(lo.id), lo.name, lo.template, &"player", &"", hex, lo.strength, lo.veterancy, lo.ammo, lo.commander, -1)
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
	# 开局
	_sinks.append(_initial_events)
	st.current_round = 1
	st.phase = &"player"
	_emit({"type": "round_started", "round": 1})
	_emit({"type": "phase_changed", "phase": "player"})
	if ctx.alert_modifier > 0:
		_add_alert(ctx.alert_modifier)
	_update_reinforcements(false)
	_sinks.pop_back()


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
		strength: int, veterancy: int, ammo: int, commander: Dictionary, facing_ov: int = -1) -> UnitState:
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
	u.strength = strength if strength > 0 else int(tpl.get("strength", 40))
	u.start_strength = u.strength
	u.commander = commander.duplicate(true)
	u.ammo_initial = int(tpl.get("ammo", 6))
	u.ammo = ammo if ammo >= 0 else u.ammo_initial
	u.immobile = bool(tpl.get("immobile", false)) or u.has_tag(&"static")
	u.max_ap = float(tpl.get("max_ap", _rules.get("default_max_ap", 6.0)))
	if not u.immobile:
		u.max_ap = maxf(1.0, u.max_ap + float(_commander_special(u, "mp_bonus")))
	u.drag_max_ap = float(tpl.get("drag_max_ap", _rules.get("drag_max_ap", 4.0)))
	u.ap = u.effective_max_ap()
	u.mp = 0.0 if u.immobile else u.max_ap
	var ab: int = _commander_special(u, "ammo_bonus")
	if ab != 0 and u.faction == &"player":
		u.ammo_initial = maxi(0, u.ammo_initial + ab)
		u.ammo = maxi(0, u.ammo + ab)
	u.def_mult = float(tpl.get("def_mult", 1.0))
	u.has_facing = bool(tpl.get("has_facing", false))
	u.facing = posmod(facing_ov if facing_ov >= 0 else int(tpl.get("default_facing", 0)), 6)
	u.veterancy = veterancy
	u.can_drag = bool(tpl.get("can_drag", false))
	for o: Variant in tpl.get("orders", []):
		u.orders.append(StringName(str(o)))
	u.supp_recovery = int(tpl.get("suppression_recovery", _rules.get("supp_recovery_default", 3)))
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


## 按满 AP 上限计算移动范围（AI/view 规划用）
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


func _default_ranged_order(u: UnitState) -> StringName:
	for cand: StringName in [&"mg_suppress", &"volley", &"grenadier", &"feint", &"ambush", &"melee"]:
		if u.orders.has(cand):
			return cand
	for o: StringName in u.orders:
		var od: Dictionary = get_order_def(o)
		if str(od.get("kind", "")) == "attack":
			return o
	return &""


## M1.5 §5：{in_range_los: Array[Vector2i], in_range_blocked: Array[Vector2i], range: int}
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


## M1.5 §5：全体敌方有效射界重叠热力图（Vector2i -> int）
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
	var prev_ent: bool = bool(snap["entrenched"])
	if prev_ent and not u.entrenched:
		u.entrenched = true
		_emit({"type": "unit_entrenched", "unit": u.id, "active": true})
	var prev_ow: bool = bool(snap["overwatch"])
	if prev_ow and not u.overwatch:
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
	if u == null or _actor_block_reason(u) != "":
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
	# 警戒伏击
	if _overwatch_block_reason(u) == "":
		var ow_ap: float = float(get_order_def(&"overwatch").get("ap", 2.0))
		out.append({"order": &"overwatch", "ap": ow_ap, "ammo": 0, "valid_targets": [u.hex]})
	# 构筑掩体
	if _entrench_block_reason(u) == "":
		var en_ap: float = float(get_order_def(&"entrench").get("ap", 2.0))
		out.append({"order": &"entrench", "ap": en_ap, "ammo": 0, "valid_targets": [u.hex]})
	# 破坏公路
	var sab_hexes: Array[Vector2i] = _legal_sabotage_hexes(u)
	if not sab_hexes.is_empty():
		var sb_ap: float = float(get_order_def(&"sabotage_road").get("ap", 2.0))
		out.append({"order": &"sabotage_road", "ap": sb_ap, "ammo": 0, "valid_targets": sab_hexes})
	# 挂钩拖拽
	var a_hexes: Array[Vector2i] = []
	var a_ids: Array[StringName] = []
	for aid: StringName in _state.map_assets(true):
		if _drag_attach_block_reason(u, aid) == "":
			a_hexes.append(_state.assets[aid]["hex"])
			a_ids.append(aid)
	if not a_ids.is_empty():
		var da_ap: float = float(get_order_def(&"drag_attach").get("ap", 2.0))
		out.append({"order": &"drag_attach", "ap": da_ap, "ammo": 0, "valid_targets": a_hexes, "asset_ids": a_ids})
	var dr_ap: float = float(get_order_def(&"drag_release").get("ap", 1.0))
	if u.is_dragging() and u.ap + 1e-6 >= dr_ap:
		out.append({"order": &"drag_release", "ap": dr_ap, "ammo": 0, "valid_targets": [u.hex]})
	if _extract_block_reason(u) == "":
		var ex_ap: float = float(get_order_def(&"extract").get("ap", 2.0))
		out.append({"order": &"extract", "ap": ex_ap, "ammo": 0, "valid_targets": [u.hex]})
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
	var ev_min: Dictionary = _eval_uoc2(u, order, t, od, -0.45)
	var ev_max: Dictionary = _eval_uoc2(u, order, t, od, 0.45)
	p.atk_effective = float(ev["atk_effective"])
	p.def_effective = float(ev["def_effective"])
	p.base_odds = float(ev["base_odds"])
	p.shifts = ev["shifts"]
	p.total_shifts = int(ev["total_shifts"])
	p.net_odds = float(ev["net_odds"])
	p.expected_damage = int(ev["damage"])
	p.expected_damage_min = int(ev_min["damage"])
	p.expected_damage_max = int(ev_max["damage"])
	p.expected_suppression = int(ev["suppression"])
	p.expected_counter_damage = _counter_damage(u, od, t, maxi(0, t.strength - p.expected_damage), mini(10, t.suppression + p.expected_suppression))
	p.bugle_likely = bool(ev["bugle_shock"])
	p.splash_suppression = int(ev["splash"])
	var ret_thr: float = float(_uoc2.get("retreat_odds_threshold", 2.2))
	var ret_loss: float = float(_uoc2.get("retreat_loss_ratio", 0.35))
	var pin_at: int = int(_rules.get("pin_threshold", 10))
	var will_pin: bool = t.suppression + p.expected_suppression >= pin_at
	p.retreat_likely = not t.immobile and t.strength > p.expected_damage and (p.net_odds >= ret_thr or will_pin or float(p.expected_damage) >= float(t.strength) * ret_loss)
	p.shatter_risk = p.retreat_likely and _find_retreat_hex(t, u.hex) == NO_HEX
	p.will_break_overwatch = t.overwatch and (bool(od.get("breaks_overwatch", false)) or will_pin or p.retreat_likely)
	# 过渡兼容镜像
	p.modifiers = p.shifts
	p.total_modifier = p.total_shifts
	return p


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
	if _state.phase == &"enemy":
		_enemy_cmds += 1
		if _enemy_cmds > MAX_ENEMY_COMMANDS:
			return "敌方指令次数超限"
	if type != "move":
		_last_move = {}
	if type == "withdraw_all":
		return _cmd_withdraw_all()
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
		"drag_attach":
			return _cmd_drag_attach(u, StringName(str(cmd.get("asset", ""))))
		"drag_release":
			return _cmd_drag_release(u)
		"extract":
			return _cmd_extract(u)
		"hold":
			return _cmd_hold(u)
	return "未知命令类型: %s" % type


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
	# 车队出图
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
	var triggered_event: bool = false
	for i: int in range(1, path.size()):
		var prev_h: Vector2i = path[i - 1]
		var next_h: Vector2i = path[i]
		var step_c: float = Pathfinder.step_cost(_state, u, prev_h, next_h)
		u.ap = maxf(0.0, snappedf(u.ap - step_c, 0.01))
		if u.has_facing:
			u.facing = HexUtil.direction_to(prev_h, next_h)
		u.hex = next_h
		if u.is_dragging():
			_state.assets[u.dragging]["hex"] = next_h
		traversed.append(next_h)
		# 检查对方警戒伏击拦截
		var watchers: Array[UnitState] = _overwatch_watchers_for(u, next_h)
		if not watchers.is_empty():
			_emit({"type": "unit_moved", "unit": u.id, "path": traversed})
			traversed = [next_h]
			triggered_event = true
			var interrupted: bool = false
			for w: UnitState in watchers:
				if not u.is_active() or u.hex != next_h:
					break
				var did_stop: bool = _trigger_overwatch_shot(w, u)
				if did_stop:
					interrupted = true
					break
			if interrupted or not u.is_active() or u.pinned or u.hex != next_h:
				break
	if traversed.size() > 1:
		_emit({"type": "unit_moved", "unit": u.id, "path": traversed})
	if u.is_active() and u.faction == &"player":
		if _auto_pickup(u):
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
		var rng_max: int = int(get_order_def(ord).get("range", 3))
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
	shooter.ammo = maxi(0, shooter.ammo - ammo_cost)
	_emit({"type": "ammo_changed", "unit": shooter.id, "ammo": shooter.ammo})
	var ord_id: StringName = _default_ranged_order(shooter)
	var base_od: Dictionary = get_order_def(ord_id)
	var intercept_od: Dictionary = base_od.duplicate(true)
	intercept_od["attack_mult"] = float(ow_def.get("intercept_attack_mult", 0.9))
	intercept_od["damage_scale"] = float(ow_def.get("intercept_damage_scale", 0.8))
	intercept_od["supp_scale"] = float(ow_def.get("intercept_supp_scale", 1.1))
	intercept_od["supp_add"] = 0
	intercept_od["has_counter"] = false
	var start_hex: Vector2i = target.hex
	_resolve_attack(shooter, ord_id, target, intercept_od, true)
	var interrupted: bool = not target.is_active() or target.pinned or target.hex != start_hex
	_emit({"type": "overwatch_fired", "shooter": shooter.id, "target": target.id, "interrupted": interrupted})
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
	if u.ap + 1e-6 < float(od.get("ap", 2.0)):
		return "行动点不足"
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


func _cmd_hold(u: UnitState) -> String:
	var od: Dictionary = get_order_def(&"hold")
	var min_ap: float = float(od.get("rest_min_ap", 2.0))
	var extra_rec: int = int(od.get("rest_extra_supp_recovery", 1))
	if u.ap + 1e-6 >= min_ap and extra_rec > 0 and u.suppression > 0:
		u.suppression = maxi(0, u.suppression - extra_rec)
		if u.suppression < int(_rules.get("pin_threshold", 10)):
			u.pinned = false
		_emit({"type": "unit_suppressed", "unit": u.id, "suppression": u.suppression, "pinned": u.pinned})
	u.ap = 0.0
	return ""


# ---------------- 纯 UoC2 攻击结算 ----------------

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
	if u.ammo < int(od.get("ammo", 0)):
		return "弹药不足（弹药为 0 时只能白刃）"
	for tag: Variant in od.get("requires_tags", []):
		if not u.has_tag(StringName(str(tag))):
			return "需要 %s 单位" % str(tag)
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
	var ignores_cover: bool = bool(od.get("ignores_cover", false))
	# 地形掩护 / 白刃强攻炮楼
	if ignores_cover:
		if t.has_tag(&"blockhouse") or st.terrain_at(t.hex) == "B":
			var mb: Dictionary = _mod_def("melee_vs_blockhouse", -1, "强攻炮楼")
			out.append({"label": mb["label"], "value": mb["value"]})
	else:
		var cover: int = st.cover_at(t.hex)
		if cover != 0:
			out.append({"label": "%s（%s）" % [str(_mods.get("cover_label", "目标地形掩护")), st.terrain_name(t.hex)], "value": cover})
		if t.entrenched:
			var me: Dictionary = _mod_def("entrenched_cover", -1, "散兵坑掩护")
			out.append({"label": me["label"], "value": me["value"]})
		if st.has_wreck(t.hex):
			var mw: Dictionary = _mod_def("wreck_cover", -1, "残骸掩体")
			out.append({"label": mw["label"], "value": mw["value"]})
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
	# 朝向侧翼/背面破防（炮楼/机枪/车辆）
	if t.has_facing:
		var fs: int = HexUtil.flank_shift(t.hex, t.facing, u.hex)
		if fs == 1:
			var mff: Dictionary = _mod_def("flank_facing", 1, "侧翼打击")
			out.append({"label": mff["label"], "value": mff["value"]})
		elif fs >= 2:
			var mrf: Dictionary = _mod_def("rear_facing", 2, "背面破防")
			out.append({"label": mrf["label"], "value": mrf["value"]})
	# 目标隐蔽地形防守加成（连长词条）
	if not ignores_cover and st.is_concealing(t.hex):
		var dic: int = _commander_special(t, "defense_in_concealment")
		if dic != 0:
			out.append({"label": "目标连长·隐蔽机动", "value": dic})
	# 伏击隐蔽首击
	if u.faction == &"player" and not u.has_fired and (order == &"ambush" or st.is_concealing(u.hex)):
		var ma: Dictionary = _mod_def("ambush_first_strike", 2, "伏击隐蔽首击")
		out.append({"label": ma["label"], "value": ma["value"]})
	# 拖拽中
	if u.is_dragging():
		var md: Dictionary = _mod_def("dragging", -1, "拖拽中")
		out.append({"label": md["label"], "value": md["value"]})
	# 兵种模板修正
	var tpl: Dictionary = _template(String(u.template))
	for m: Variant in tpl.get("modifiers", []):
		if m is Dictionary and str((m as Dictionary).get("order", "")) in [String(order), "all", "*"]:
			out.append({"label": str((m as Dictionary).get("label", "兵种")), "value": int((m as Dictionary).get("value", 0))})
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
	# 老兵
	var mv: Dictionary = _mod_def("veterancy", 1, "老兵")
	var vthr: int = int(mv["threshold"]) if int(mv["threshold"]) > 0 else 2
	if u.veterancy >= vthr:
		out.append({"label": mv["label"], "value": mv["value"]})
	# 日军精度
	if u.faction == &"enemy":
		var mea: Dictionary = _mod_def("enemy_accuracy", 1, "日军精度")
		out.append({"label": mea["label"], "value": mea["value"]})
	# 远距离
	var rng_max: int = int(od.get("range", 1))
	if rng_max > 1 and float(HexUtil.distance(u.hex, t.hex)) > float(rng_max) / 2.0:
		var ml: Dictionary = _mod_def("long_range", -1, "远距离")
		out.append({"label": ml["label"], "value": ml["value"]})
	return out


func _eval_uoc2(u: UnitState, order: StringName, t: UnitState, od: Dictionary, noise: float) -> Dictionary:
	var eff_per: float = float(_uoc2.get("supp_eff_per_point", 0.06))
	var eff_min: float = float(_uoc2.get("supp_eff_min", 0.35))
	var atk_supp_eff: float = 1.0 if _commander_special(u, "ignore_suppressed_penalty") > 0 else clampf(1.0 - float(u.suppression) * eff_per, eff_min, 1.0)
	var atk_eff: float = maxf(1.0, float(u.strength) * atk_supp_eff)
	var def_supp_eff: float = clampf(1.0 - float(t.suppression) * eff_per, eff_min, 1.0)
	var def_eff: float = maxf(1.0, float(t.strength) * def_supp_eff)
	var atk_power: float = atk_eff * float(od.get("attack_mult", 1.0))
	var def_power: float = def_eff * t.def_mult
	var log_base: float = float(_uoc2.get("odds_log_base", 1.5))
	var raw_ratio: float = atk_power / maxf(1.0, def_power)
	var base_odds: float = clampf(log(raw_ratio) / log(log_base), float(_uoc2.get("base_odds_min", -4.0)), float(_uoc2.get("base_odds_max", 4.0)))
	var shift_list: Array[Dictionary] = _shifts(u, order, t, od)
	var total_shifts: int = 0
	for s: Dictionary in shift_list:
		total_shifts += int(s["value"])
	var net_odds: float = clampf(base_odds + float(total_shifts) * float(_uoc2.get("shift_step", 0.55)),
		float(_uoc2.get("net_odds_min", -5.0)), float(_uoc2.get("net_odds_max", 6.0)))
	var final_odds: float = net_odds + noise
	var dmg_ratio: float = clampf(float(_uoc2.get("dmg_base_intercept", 0.16)) + float(_uoc2.get("dmg_base_slope", 0.085)) * final_odds,
		float(_uoc2.get("dmg_ratio_min", 0.04)), float(_uoc2.get("dmg_ratio_max", 0.72))) * float(od.get("damage_scale", 1.0))
	var dmg: int = 0 if final_odds <= float(_uoc2.get("zero_dmg_odds_threshold", -3.5)) else maxi(1, roundi(float(t.strength) * dmg_ratio))
	var supp: int = maxi(1, roundi((float(_uoc2.get("supp_base_intercept", 2.2)) + float(_uoc2.get("supp_base_slope", 0.65)) * final_odds) * float(od.get("supp_scale", 1.0)) + float(od.get("supp_add", 0))))
	var bugle_thr: float = float(_uoc2.get("bugle_melee_odds_threshold", 2.8)) if order == &"melee" else float(_uoc2.get("bugle_odds_threshold", 3.5))
	var bugle: bool = final_odds >= bugle_thr
	var splash: int = int(od.get("splash_adjacent_supp", 0))
	if bugle:
		dmg = maxi(dmg, roundi(float(dmg) * (1.0 + float(_uoc2.get("bugle_damage_bonus", 0.20)))))
		splash += int(_uoc2.get("bugle_splash_supp", 3)) + _commander_special(u, "crit_splash_bonus")
	return {
		"atk_effective": atk_eff, "def_effective": def_eff, "base_odds": base_odds,
		"shifts": shift_list, "total_shifts": total_shifts, "net_odds": net_odds,
		"final_odds": final_odds, "damage": dmg, "suppression": supp,
		"bugle_shock": bugle, "splash": splash,
	}


func _counter_damage(u: UnitState, od: Dictionary, t: UnitState, rem_strength: int, rem_supp: int) -> int:
	if not bool(od.get("has_counter", false)) or rem_strength <= 0:
		return 0
	var eff_per: float = float(_uoc2.get("supp_eff_per_point", 0.06))
	var eff_min: float = float(_uoc2.get("supp_eff_min", 0.35))
	var rem_eff: float = maxf(1.0, float(rem_strength) * clampf(1.0 - float(rem_supp) * eff_per, eff_min, 1.0))
	var ratio: float = clampf(rem_eff / maxf(1.0, u.effective_strength()), 0.2, 2.0)
	return maxi(1, roundi(float(u.strength) * clampf(0.10 * ratio, 0.03, 0.28)))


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
	var strength_before: int = t.strength
	var dmg: int = int(ev["damage"])
	var supp: int = int(ev["suppression"])
	var final_odds: float = float(ev["final_odds"])
	var splash_list: Array[Dictionary] = []
	if int(ev["splash"]) > 0:
		for o: UnitState in _state.active_units(t.faction):
			if o != t and HexUtil.distance(o.hex, t.hex) == 1:
				splash_list.append({"unit": o.id, "suppression": int(ev["splash"])})
	var target_left: int = maxi(0, t.strength - dmg)
	var target_new_supp: int = mini(int(_rules.get("supp_max", 10)), t.suppression + supp)
	var counter: int = _counter_damage(u, od, t, target_left, target_new_supp)
	var target_hex: Vector2i = t.hex
	_emit({
		"type": "attack_resolved", "attacker": u.id, "target": t.id, "order": order,
		"base_odds": float(ev["base_odds"]), "shifts": ev["shifts"], "total_shifts": int(ev["total_shifts"]),
		"net_odds": float(ev["net_odds"]), "final_odds": final_odds,
		"damage": dmg, "suppression": supp, "bugle_shock": bool(ev["bugle_shock"]),
		"splash": splash_list, "counter_damage": counter, "overwatch_triggered": is_overwatch,
		"ambush": was_unfired and u.faction == &"player" and not is_overwatch,
	})
	if ammo_cost > 0:
		u.ammo = maxi(0, u.ammo - ammo_cost)
		_emit({"type": "ammo_changed", "unit": u.id, "ammo": u.ammo})
	if dmg > 0:
		t.strength = target_left
		_emit({"type": "unit_damaged", "unit": t.id, "strength": t.strength})
	var was_pinned: bool = t.pinned
	if supp > 0 and t.strength > 0:
		_apply_suppression(t, supp)
	var became_pinned: bool = (not was_pinned) and t.pinned
	# 打断目标警戒伏击
	if t.strength > 0 and t.overwatch and (bool(od.get("breaks_overwatch", false)) or t.pinned):
		t.overwatch = false
		_emit({"type": "overwatch_broken", "unit": t.id, "reason": String(order)})
	for s: Dictionary in splash_list:
		var su: UnitState = _state.get_unit(s["unit"])
		_apply_suppression(su, int(s["suppression"]))
		if su != null and su.is_active() and su.overwatch and su.pinned:
			su.overwatch = false
			_emit({"type": "overwatch_broken", "unit": su.id, "reason": "pinned"})
	if counter > 0:
		u.strength = maxi(0, u.strength - counter)
		_emit({"type": "unit_damaged", "unit": u.id, "strength": u.strength})
	# 地形动态破坏：高粱地烧毁 / 村院降级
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
			_add_alert(int(od.get("alert", 0)))
		elif _state.alert == 0:
			_add_alert(1)
	# 击毁 or 击退/围歼
	if t.strength <= 0:
		_destroy_unit(t, "attack", u)
	elif not t.immobile:
		var ret_thr: float = float(_uoc2.get("retreat_odds_threshold", 2.2))
		var ret_loss: float = float(_uoc2.get("retreat_loss_ratio", 0.35))
		if final_odds >= ret_thr or became_pinned or float(dmg) >= float(strength_before) * ret_loss:
			_apply_retreat_or_shatter(t, u)
	if u.strength <= 0 and u.is_active():
		_destroy_unit(u, "counter", t)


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
			return ca < cb  # 掩护更负 = 更好
		return a.y < b.y or (a.y == b.y and a.x < b.x))
	return cands[0]


func _apply_retreat_or_shatter(t: UnitState, attacker: UnitState) -> void:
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
		return
	# 无路可退 -> 围歼 Shatter
	var extra_ratio: float = float(_uoc2.get("shatter_extra_loss_ratio", 0.40))
	var extra: int = maxi(1, roundi(float(t.strength) * extra_ratio))
	t.strength = maxi(0, t.strength - extra)
	var cap: int = int(_rules.get("supp_max", 10))
	t.suppression = cap
	t.pinned = true
	if t.overwatch:
		t.overwatch = false
		_emit({"type": "overwatch_broken", "unit": t.id, "reason": "shattered"})
	_emit({"type": "unit_shattered", "unit": t.id, "extra_damage": extra})
	_emit({"type": "unit_damaged", "unit": t.id, "strength": t.strength})
	if t.strength > 0:
		_emit({"type": "unit_suppressed", "unit": t.id, "suppression": t.suppression, "pinned": true})
	else:
		_destroy_unit(t, "shatter", attacker)


func _apply_suppression(t: UnitState, amount: int) -> void:
	if t == null or not t.is_active() or amount <= 0:
		return
	var cap: int = int(_rules.get("supp_max", 10))
	var pin_at: int = int(_rules.get("pin_threshold", 10))
	t.suppression = mini(cap, t.suppression + amount)
	if t.suppression >= pin_at:
		t.pinned = true
	_emit({"type": "unit_suppressed", "unit": t.id, "suppression": t.suppression, "pinned": t.pinned})


func _destroy_unit(t: UnitState, cause: String, killer: UnitState) -> void:
	if not t.is_active():
		return
	t.strength = 0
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
		# 爆炸引燃同格及相邻高粱地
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
	# 推迟增援（摧毁炮楼/边三轮）
	var delay: int = int(od.get("delay_reinforcement", tpl.get("delay_reinforcement", 0)))
	if delay > 0 and not _state.reinforcement.is_empty() and not bool(_state.reinforcement.get("arrived", true)):
		_state.reinforcement["delay_bonus"] = int(_state.reinforcement.get("delay_bonus", 0)) + delay
		_state.reinforcement["arrive_round"] = int(_state.reinforcement["arrive_round"]) + delay
		_emit({"type": "reinforcement_delayed", "delta": delay, "arrive_round": int(_state.reinforcement["arrive_round"])})
	# 掉落表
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
				for _ci: int in range(cnt):
					_loot_drops.append(item)
				var idef: Variant = _items.get(item, {})
				var iname: String = str((idef as Dictionary).get("name", item)) if idef is Dictionary else item
				_emit({"type": "loot_picked", "unit": killer.id, "item": item, "count": cnt, "source": "drop", "name": iname})
	# 目标：歼灭类
	for oid: StringName in _state.objectives.keys():
		var o: Dictionary = _state.objectives[oid]
		if StringName(o["target"]) == t.id and StringName(o["state"]) == &"active":
			o["progress"] = 1
			_set_objective(oid, &"completed")


func _set_objective(oid: StringName, new_state: StringName) -> void:
	var o: Dictionary = _state.objectives.get(oid, {})
	if o.is_empty():
		return
	o["state"] = new_state
	_emit({"type": "objective_updated", "id": oid, "state": new_state, "progress": o["progress"], "count": o["count"]})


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
	var prim: Dictionary = _state.objectives.get(PRIMARY_OBJECTIVE, {})
	if prim.is_empty():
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
	if _state.objective_state(PRIMARY_OBJECTIVE) == &"completed":
		_open_extraction()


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
	# 敌方开始自己的阶段时，清除敌方上回合的警戒态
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
	# 压制恢复
	for id: StringName in st.unit_order:
		var u: UnitState = st.units[id]
		if not u.is_active():
			continue
		var rec: int = u.supp_recovery + _commander_special(u, "supp_recovery_bonus") + _commander_special(u, "suppression_recovery")
		var before: int = u.suppression
		var was_pinned: bool = u.pinned
		u.suppression = maxi(0, u.suppression - maxi(0, rec))
		if u.suppression < int(_rules.get("pin_threshold", 10)):
			u.pinned = false
		if before != u.suppression or was_pinned != u.pinned:
			_emit({"type": "unit_suppressed", "unit": u.id, "suppression": u.suppression, "pinned": u.pinned})
	# 炮楼警戒自增
	if st.alert >= 1 and _alert_tick_source_alive():
		_add_alert(1)
	# 回合上限：合围
	if st.current_round >= st.turn_limit:
		for u2: UnitState in st.active_units(&"player"):
			_encircle(u2)
		_finish()
		return
	st.current_round += 1
	for id2: StringName in st.unit_order:
		var u3: UnitState = st.units[id2]
		if u3.is_active():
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
	if st.objective_state(PRIMARY_OBJECTIVE) == &"completed":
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
	for u: UnitState in _player_units_all():
		r.units.append({
			"id": String(u.id), "name": u.name, "template": String(u.template),
			"start_strength": u.start_strength, "end_strength": u.strength,
			"status": String(u.status), "commander_fate": String(u.commander_fate),
			"commander": str(u.commander.get("name", "")), "ammo": u.ammo,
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
