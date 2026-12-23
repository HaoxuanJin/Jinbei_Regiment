class_name BattleSim
extends RefCounted
## 战斗逻辑唯一入口（规格 §4）。纯逻辑：不引用 Node/场景/Input；随机只走 SimRng。

const ENEMY_AI_PATH: String = "res://core_sim/ai/enemy_ai.gd"
const LOOT_TABLE_PATH: String = "res://core_sim/meta/loot_table.gd"
const MAX_ENEMY_COMMANDS: int = 400
const PRIMARY_OBJECTIVE: StringName = &"capture_gun"
const NO_HEX: Vector2i = Vector2i(-9999, -9999)

var _state: BattleState = BattleState.new()
var _rng: SimRng = SimRng.new(0)
var _seed: int = 0
var _sinks: Array = []                  # 事件收集栈（每层一个 Array[Dictionary]）
var _log: Array[Dictionary] = []        # 全部事件
var _initial_events: Array[Dictionary] = []
var _items: Dictionary = {}
var _rules: Dictionary = {}
var _mods: Dictionary = {}
var _nat12: int = 0
var _nat2: int = 0
var _asset_counter: int = 0
var _enemy_cmds: int = 0
var _loot_drops: Array[String] = []

## 结束时是否自动写 user://reports/（autobattle 可关）
var auto_write_report: bool = true
var report_path: String = ""
## 测试/autobattle 可注入敌方 AI：Callable(sim: BattleSim) -> void；无效时动态加载 EnemyAI，再无则原地待命
var enemy_ai_override: Callable = Callable()


# =====================================================================
# 构造
# =====================================================================

static func create(level: Dictionary, ctx: BaseSupportContext, rng_seed: int) -> BattleSim:
	var sim: BattleSim = BattleSim.new()
	sim._seed = rng_seed
	sim._rng = SimRng.new(rng_seed)
	var lv: Dictionary = LevelLoader.with_data(level)
	var c: BaseSupportContext = ctx if ctx != null else BaseSupportContext.make_default(sim._rng)
	sim._setup(lv, c)
	return sim


func _setup(lv: Dictionary, ctx: BaseSupportContext) -> void:
	var st: BattleState = _state
	st.level_id = str(lv.get("id", ""))
	st.level_name = str(lv.get("name", ""))
	st.width = int(lv.get("width", 14))
	st.height = int(lv.get("height", 10))
	st.turn_limit = int(lv.get("turn_limit", 14))
	st.convoy_speed = int(lv.get("convoy_speed", 3))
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
	# 指令/区间表
	var od: Dictionary = lv.get("orders_data", {})
	st.orders_table = od.get("orders", {})
	_mods = od.get("modifiers", {})
	_rules = od.get("rules", {})
	var raw_bands: Array = od.get("bands", [])
	for b: Variant in raw_bands:
		var bd: Dictionary = b
		st.bands_table.append({
			"band": StringName(str(bd.get("band", ""))), "label": str(bd.get("label", "")),
			"min_total": int(bd.get("min_total", 0)), "damage_mult": float(bd.get("damage_mult", 0.0)),
			"supp": int(bd.get("supp", 0)), "splash": int(bd.get("bugle_splash_supp", bd.get("splash_supp", 0))),
		})
	st.bands_table.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["min_total"]) < int(b["min_total"]))
	_nat12 = st.bands_table.size() - 1
	_nat2 = 0
	for i: int in range(st.bands_table.size()):
		if String(st.bands_table[i]["band"]) == str(od.get("natural_12_band", "critical")):
			_nat12 = i
		if String(st.bands_table[i]["band"]) == str(od.get("natural_2_band", "miss")):
			_nat2 = i
	st.unit_templates = lv.get("unit_templates", {})
	_items = lv.get("items_table", {})
	# 区域
	for p: Variant in lv.get("player_deploy", []):
		st.deploy_hexes.append(_off(p))
	for p: Variant in lv.get("extraction", []):
		st.extraction_hexes.append(_off(p))
	for p: Variant in lv.get("convoy_route", []):
		st.convoy_route.append(_off(p))
	# 敌方单位（先放，避免我方默认部署占位冲突时挪动敌方）
	var enemy_units: Array[UnitState] = []
	for e: Variant in lv.get("enemies", []):
		var ed: Dictionary = e
		var eu: UnitState = _make_unit(StringName(str(ed.get("id", ""))), str(ed.get("name", "")), str(ed.get("template", "")),
			&"enemy", StringName(str(ed.get("role", ""))), _off(ed.get("at", [0, 0])), int(ed.get("strength", -1)), 0, -1, {})
		enemy_units.append(eu)
	# 我方单位（unit_order 中我方在前）
	for lo: UnitLoadout in ctx.units:
		var hex: Vector2i = _pick_deploy_hex(enemy_units)
		var u: UnitState = _make_unit(StringName(lo.id), lo.name, lo.template, &"player", &"", hex, lo.strength, lo.veterancy, lo.ammo, lo.commander)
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
		"arrive_round": int(rf.get("base_round", 9)), "thresholds_crossed": 0,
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
		"cover": int(d.get("cover", 0)), "blocks_los": bool(d.get("blocks_los", false)),
		"concealment": bool(d.get("concealment", false)), "elevation": int(d.get("elevation", 0)),
		"passable": bool(d.get("passable", true)), "road": bool(d.get("road", code == "R")),
		"destroyed_to": str(d.get("destroyed_to", "")), "hard_block": bool(d.get("hard_block", code == "B")),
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
		strength: int, veterancy: int, ammo: int, commander: Dictionary) -> UnitState:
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
	u.mp = float(tpl.get("mp", 4))
	if not bool(tpl.get("immobile", false)) and not u.has_tag(&"static"):
		u.mp = maxf(1.0, u.mp + float(_commander_special(u, "mp_bonus")))
	var ab: int = _commander_special(u, "ammo_bonus")
	if ab != 0 and u.faction == &"player":
		u.ammo_initial = maxi(0, u.ammo_initial + ab)
		u.ammo = maxi(0, u.ammo + ab)
	u.max_ap = int(tpl.get("ap", _rules.get("ap_per_unit", 2)))
	u.ap = u.max_ap
	u.veterancy = veterancy
	u.can_drag = bool(tpl.get("can_drag", false))
	for o: Variant in tpl.get("orders", []):
		u.orders.append(StringName(str(o)))
	u.supp_recovery = int(tpl.get("suppression_recovery", _rules.get("supp_recovery_default", 3)))
	u.immobile = bool(tpl.get("immobile", false)) or u.has_tag(&"static")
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


## 开局事件（round_started / phase_changed / 可能的增援预警），view 初始化时可播放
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


## 不论 AP/钉死/阶段，按当前局面计算移动范围（AI/view 规划用）
func get_reachable_ignoring_ap(unit_id: StringName) -> Dictionary:
	var u: UnitState = _state.get_unit(unit_id)
	if u == null or not u.is_active():
		return {}
	return Pathfinder.reachable(_state, u)


## M1.5 §5：攻击射程与视线覆盖信息 {in_range_los: Array[Vector2i], in_range_blocked: Array[Vector2i], range: int}
func get_attack_range_info(unit_id: StringName, order: StringName = &"") -> Dictionary:
	var los_list: Array[Vector2i] = []
	var blk_list: Array[Vector2i] = []
	return {"in_range_los": los_list, "in_range_blocked": blk_list, "range": 0}


## M1.5 §5：全体敌方有效射界重叠热力图（Vector2i -> int）
func get_enemy_threat_map() -> Dictionary:
	return {}


## M1.5 §5：返回当前剩余 AP 下移动到 to 的折线路径（含首尾）；不可达返回空
func get_move_path(unit_id: StringName, to: Vector2i) -> Array[Vector2i]:
	var u: UnitState = _state.get_unit(unit_id)
	if u == null or not u.is_active():
		return []
	var sr: Dictionary = Pathfinder.search(_state, u)
	return Pathfinder.build_path(sr, u.hex, to)


## M1.5 §3.3 / §5：能否撤销上次纯移动
func can_undo_move() -> bool:
	return false


## M1.5 §3.3 / §5：撤销上次纯移动，返回 move_undone 或 command_rejected 事件
func undo_last_move() -> Array[Dictionary]:
	var rej: Array[Dictionary] = [{"type": "command_rejected", "reason": "无可撤销的移动"}]
	return rej


func get_order_def(order: StringName) -> Dictionary:
	return _state.orders_table.get(String(order), {})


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
			out.append({"order": &"move", "ap": 1, "ammo": 0, "valid_targets": targets, "costs": reach})
	# 攻击
	for o: StringName in u.orders:
		var od: Dictionary = get_order_def(o)
		if od.is_empty() or str(od.get("kind", "attack")) != "attack":
			continue
		var hexes: Array[Vector2i] = []
		var ids: Array[StringName] = []
		for t: UnitState in _state.active_units(BattleState.opposing(u.faction)):
			if _attack_block_reason(u, o, t) == "":
				hexes.append(t.hex)
				ids.append(t.id)
		if not ids.is_empty():
			out.append({"order": o, "ap": int(od.get("ap", 1)), "ammo": int(od.get("ammo", 0)), "valid_targets": hexes, "target_ids": ids})
	# 挂钩拖拽
	var a_hexes: Array[Vector2i] = []
	var a_ids: Array[StringName] = []
	for aid: StringName in _state.map_assets(true):
		if _drag_attach_block_reason(u, aid) == "":
			a_hexes.append(_state.assets[aid]["hex"])
			a_ids.append(aid)
	if not a_ids.is_empty():
		out.append({"order": &"drag_attach", "ap": 1, "ammo": 0, "valid_targets": a_hexes, "asset_ids": a_ids})
	if u.is_dragging() and u.ap >= 1:
		out.append({"order": &"drag_release", "ap": 1, "ammo": 0, "valid_targets": [u.hex]})
	if _extract_block_reason(u) == "":
		out.append({"order": &"extract", "ap": 1, "ammo": 0, "valid_targets": [u.hex]})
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
	p.ap_cost = int(od.get("ap", 0))
	p.ammo_cost = int(od.get("ammo", 0))
	p.attack_range = int(od.get("range", 1))
	if u == null or t == null or od.is_empty():
		p.reason = "无效单位或指令"
		return p
	p.distance = HexUtil.distance(u.hex, t.hex)
	p.reason = _attack_block_reason(u, order, t, true)
	p.valid = p.reason == ""
	p.modifiers = _modifiers(u, order, t)
	var total: int = 0
	for m: Dictionary in p.modifiers:
		total += int(m["value"])
	p.total_modifier = total
	var probs: Array[float] = DiceMath.enumerate(_state.bands_table, total, _nat12, _nat2)
	for i: int in range(_state.bands_table.size()):
		var b: Dictionary = _state.bands_table[i]
		var oc: Dictionary = _outcome(i, u, od)
		p.bands.append({
			"band": b["band"], "label": b["label"], "min_total": b["min_total"], "probability": probs[i],
			"damage": oc["damage"], "suppression": oc["suppression"],
		})
		if i == _nat12:
			p.splash_suppression = int(oc["splash"])
	p.counter_damage = _counter_damage(od, t.strength)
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
		"drag_attach":
			return _cmd_drag_attach(u, StringName(str(cmd.get("asset", ""))))
		"drag_release":
			return _cmd_drag_release(u)
		"extract":
			return _cmd_extract(u)
		"hold":
			u.ap = 0
			return ""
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
	if u.ap < 1:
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
			u.ap -= 1
			var p: Array[Vector2i] = [u.hex, to]
			_emit({"type": "unit_moved", "unit": u.id, "path": p})
			_unit_exits(u)
			return ""
		return "目标格不在地图内"
	var sr: Dictionary = Pathfinder.search(_state, u)
	var path: Array[Vector2i] = Pathfinder.build_path(sr, u.hex, to)
	if path.is_empty():
		return "目标格不可达"
	u.ap -= 1
	u.hex = to
	if u.is_dragging():
		_state.assets[u.dragging]["hex"] = to
	_emit({"type": "unit_moved", "unit": u.id, "path": path})
	if u.faction == &"player":
		_auto_pickup(u)
		# 被发现：移到敌相邻且非隐蔽格
		if _state.alert == 0 and not _state.is_concealing(to) and _state.is_in_enemy_zoc(u.faction, to):
			_add_alert(1)
	return ""


func _auto_pickup(u: UnitState) -> void:
	for aid: StringName in _state.assets_at(u.hex):
		var a: Dictionary = _state.assets[aid]
		if bool(a["heavy"]) or StringName(a["status"]) != &"map":
			continue
		a["status"] = &"carried"
		a["carried_by"] = u.id
		u.carried_loot.append(str(a["kind"]))
		_emit({"type": "loot_picked", "unit": u.id, "item": str(a["kind"]), "asset": aid, "name": str(a["name"])})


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


# ---------------- 攻击 ----------------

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
	if od.is_empty() or str(od.get("kind", "attack")) != "attack":
		return "未知攻击指令"
	if not u.orders.has(order):
		return "该单位不能执行此指令"
	if u.ap < int(od.get("ap", 1)):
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


func _modifiers(u: UnitState, order: StringName, t: UnitState) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var od: Dictionary = get_order_def(order)
	var st: BattleState = _state
	# 目标地形掩护 / 白刃强攻炮楼
	if bool(od.get("ignores_cover", false)):
		if t.has_tag(&"blockhouse") or st.terrain_at(t.hex) == "B":
			var mb: Dictionary = _mod_def("melee_vs_blockhouse", -1, "强攻炮楼")
			out.append({"label": mb["label"], "value": mb["value"]})
	else:
		var cover: int = st.cover_at(t.hex)
		if cover != 0:
			out.append({"label": "%s（%s）" % [str(_mods.get("cover_label", "目标地形掩护")), st.terrain_name(t.hex)], "value": cover})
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
	# 隐蔽地形防守加成（目标连长词条）
	if not bool(od.get("ignores_cover", false)) and st.is_concealing(t.hex):
		var dic: int = _commander_special(t, "defense_in_concealment")
		if dic != 0:
			out.append({"label": "目标连长·隐蔽机动", "value": dic})
	# 伏击隐蔽首击
	if u.faction == &"player" and not u.has_fired and (order == &"ambush" or st.is_concealing(u.hex)):
		var ma: Dictionary = _mod_def("ambush_first_strike", 2, "伏击隐蔽首击")
		out.append({"label": ma["label"], "value": ma["value"]})
	# 自身被压制
	var ms: Dictionary = _mod_def("attacker_suppressed", -1, "自身被压制")
	var thr: int = int(ms["threshold"]) if int(ms["threshold"]) > 0 else 5
	if u.suppression >= thr and _commander_special(u, "ignore_suppressed_penalty") <= 0:
		out.append({"label": ms["label"], "value": ms["value"]})
	# 拖拽中
	if u.is_dragging():
		var md: Dictionary = _mod_def("dragging", -1, "拖拽中")
		out.append({"label": md["label"], "value": md["value"]})
	# 兵种模板修正（大刀连白刃 +2 等）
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
		var me: Dictionary = _mod_def("enemy_accuracy", 1, "日军精度")
		out.append({"label": me["label"], "value": me["value"]})
	# 远距离
	var rng_max: int = int(od.get("range", 1))
	if rng_max > 1 and float(HexUtil.distance(u.hex, t.hex)) > float(rng_max) / 2.0:
		var ml: Dictionary = _mod_def("long_range", -1, "远距离")
		out.append({"label": ml["label"], "value": ml["value"]})
	return out


## 某档对目标造成的效果：{damage, suppression, splash, is_miss}
func _outcome(band_index: int, u: UnitState, od: Dictionary) -> Dictionary:
	var b: Dictionary = _state.bands_table[band_index]
	var is_miss: bool = float(b["damage_mult"]) <= 0.0 and int(b["supp"]) <= 0
	var dmg: int = DiceMath.round_half_up(float(b["damage_mult"]) * float(od.get("damage_scale", 1.0)) * float(u.firepower()))
	var supp: int = 0
	if not is_miss:
		supp = DiceMath.round_half_up(float(b["supp"]) * float(od.get("supp_scale", 1.0))) + int(od.get("supp_add", 0))
	elif bool(od.get("supp_add_on_miss", false)):
		supp = int(od.get("supp_add", 0))
	var splash: int = int(b.get("splash", 0))
	if band_index == _nat12 and splash > 0:
		splash += _commander_special(u, "crit_splash_bonus")
	if not is_miss:
		splash += int(od.get("splash_adjacent_supp", 0))
	return {"damage": dmg, "suppression": supp, "splash": splash, "is_miss": is_miss}


## 白刃反击：目标（按剩余兵力的火力）以 counter_band 档伤害回击
func _counter_damage(od: Dictionary, target_strength: int) -> int:
	var cb: String = str(od.get("counter_band", ""))
	if cb == "" or target_strength <= 0:
		return 0
	var fp: int = ceili(float(target_strength) / 20.0)
	for b: Dictionary in _state.bands_table:
		if String(b["band"]) == cb:
			return DiceMath.round_half_up(float(b["damage_mult"]) * float(fp))
	return 0


func _cmd_attack(u: UnitState, order: StringName, target_id: StringName) -> String:
	var t: UnitState = _state.get_unit(target_id)
	var why: String = _attack_block_reason(u, order, t)
	if why != "":
		return why
	var od: Dictionary = get_order_def(order)
	var mods: Array[Dictionary] = _modifiers(u, order, t)
	var total_mod: int = 0
	for m: Dictionary in mods:
		total_mod += int(m["value"])
	var dice: Array[int] = _rng.roll_2d6()
	var bi: int = DiceMath.band_for_roll(_state.bands_table, dice[0], dice[1], total_mod, _nat12, _nat2)
	var oc: Dictionary = _outcome(bi, u, od)
	u.ap -= int(od.get("ap", 1))
	var ammo_cost: int = int(od.get("ammo", 0))
	var was_unfired: bool = not u.has_fired
	u.has_fired = true
	var dmg: int = int(oc["damage"])
	var supp: int = int(oc["suppression"])
	# 溅射（冲锋号震慑 / 掷弹筒）：目标相邻的其他目标方单位
	var splash_list: Array[Dictionary] = []
	if int(oc["splash"]) > 0:
		for o: UnitState in _state.active_units(t.faction):
			if o != t and HexUtil.distance(o.hex, t.hex) == 1:
				splash_list.append({"unit": o.id, "suppression": int(oc["splash"])})
	var target_left: int = maxi(0, t.strength - dmg)
	var counter: int = _counter_damage(od, target_left)
	var band: Dictionary = _state.bands_table[bi]
	_emit({
		"type": "attack_resolved", "attacker": u.id, "target": t.id, "order": order,
		"dice": [dice[0], dice[1]], "modifier": total_mod, "modifiers": mods, "total": dice[0] + dice[1] + total_mod,
		"band": band["band"], "band_label": band["label"], "damage": dmg, "suppression": supp,
		"splash": splash_list, "counter_damage": counter, "ambush": was_unfired and u.faction == &"player",
	})
	if ammo_cost > 0:
		u.ammo = maxi(0, u.ammo - ammo_cost)
		_emit({"type": "ammo_changed", "unit": u.id, "ammo": u.ammo})
	if dmg > 0:
		t.strength = target_left
		_emit({"type": "unit_damaged", "unit": t.id, "strength": t.strength})
	if supp > 0 and t.strength > 0:
		_apply_suppression(t, supp)
	for s: Dictionary in splash_list:
		_apply_suppression(_state.get_unit(s["unit"]), int(s["suppression"]))
	if counter > 0:
		u.strength = maxi(0, u.strength - counter)
		_emit({"type": "unit_damaged", "unit": u.id, "strength": u.strength})
	# 警戒（先于覆灭结算，保证 battle_ended 是最后的事件）
	if u.faction == &"player":
		_add_alert(int(od.get("alert", 0)))
	elif _state.alert == 0:
		_add_alert(1)
	if t.strength <= 0:
		_destroy_unit(t, "attack", u)
	if u.strength <= 0 and u.is_active():
		_destroy_unit(u, "counter", t)
	return ""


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
	_emit({"type": "unit_destroyed", "unit": t.id, "cause": cause})
	# 掉落拖拽资产与携带战利品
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
	# 歼敌回充弹药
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
		for i: int in range(int(od.get("count", 1))):
			var aid: StringName = _new_asset(str(od["spawn_asset"]), t.hex)
			_emit({"type": "asset_spawned", "asset": aid, "kind": str(od["spawn_asset"]), "hex": t.hex})
	if od.has("terrain_to"):
		var code: String = str(od["terrain_to"])
		if code == "":
			code = str(_state.terrain_info(t.hex).get("destroyed_to", "V"))
		_state.terrain[t.hex] = code
		_emit({"type": "terrain_changed", "hex": t.hex, "code": code})
	if od.has("drop_loot"):
		var lid: StringName = _new_asset(str(od["drop_loot"]), t.hex)
		_emit({"type": "asset_spawned", "asset": lid, "kind": str(od["drop_loot"]), "hex": t.hex})
	# 掉落表（content 的 LootTable）→ 直接进结算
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
	if u.ap < 1:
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
	var a: Dictionary = _state.assets[aid]
	a["status"] = &"carried"
	a["carried_by"] = u.id
	a["hex"] = u.hex
	u.dragging = aid
	u.ap -= 1
	_emit({"type": "drag_started", "unit": u.id, "asset": aid})
	return ""


func _cmd_drag_release(u: UnitState) -> String:
	if not u.is_dragging():
		return "没有在拖拽"
	if u.ap < 1:
		return "行动点不足"
	var aid: StringName = u.dragging
	var a: Dictionary = _state.assets[aid]
	a["status"] = &"map"
	a["carried_by"] = &""
	a["hex"] = u.hex
	u.dragging = &""
	u.ap -= 1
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
	if u.ap < 1:
		return "行动点不足"
	if not _state.extraction_open and not _carries_primary(u):
		return "撤离区尚未开放（需先完成主目标）"
	return ""


func _cmd_extract(u: UnitState) -> String:
	var why: String = _extract_block_reason(u)
	if why != "":
		return why
	u.ap -= 1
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
	u.status = &"extracted"
	_emit({"type": "unit_extracted", "unit": u.id, "carried": carried})
	# 资产类目标进度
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
	var sink: Array[Dictionary] = []
	_sinks.append(sink)
	_state.phase = &"enemy"
	_enemy_cmds = 0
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
	# 否则：原地待命桩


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
			u3.ap = u3.max_ap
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


## 增援调度（规格 §2 / §3.6）：
## 到达回合 = max(基准 - 已越过阈值数, 最早回合)；预警后到达不早于 预警回合 + 最少预警；
## 只在回合开始时（round_start=true）检查到达。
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
	var target: int = maxi(int(r["base_round"]) - crossed, int(r["min_round"]))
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
		var u: UnitState = _make_unit(StringName("reinf_%d" % (i + 1)), "", tid, &"enemy", &"reinforcement", hex, -1, 0, -1, {})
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


## 事件/字典转 JSON 安全（Vector2i → odd-r offset [col,row]，StringName → String）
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
