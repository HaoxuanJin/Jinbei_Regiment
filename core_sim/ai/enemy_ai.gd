class_name EnemyAI
extends RefCounted
## 日军 AI（M2.5：UoC2 圆点步数制 + 特种兵牌 + 6 AP 统一池 + 警戒伏击 + 朝向侧翼 + 残骸/断路处理）。
## 规则化效用评分；只读 BattleState、只经 BattleSim.execute 行动；绝不读取 SimRng（不偷看未来骰子）。

const MAX_COMMANDS: int = 180
const DEFAULT_CONVOY_SPEED: int = 4
const SPOT_RANGE: int = 4

## 调参权重
const W_COVER: float = 1.2
const W_DANGER: float = 0.35
const W_FOCUS_DIST: float = 0.6
const MIN_ATTACK_VALUE_PER_AP: float = 0.5
const MOVE_MIN_GAIN: float = 0.45

## 供 autobattle 统计
static var last_turn_commands: int = 0
static var last_turn_rejections: int = 0
static var last_turn_hit_cap: bool = false
static var last_turn_log: Array[String] = []


class Turn:
	extends RefCounted
	var sim: BattleSim
	var state: BattleState
	var commands: int = 0
	var rejections: int = 0
	var done: Dictionary = {}          # unit id -> true
	var moved: Dictionary = {}         # unit id -> 移动次数
	var ext_field: Dictionary = {}
	var log: Array[String] = []

	func _init(p_sim: BattleSim) -> void:
		sim = p_sim
		state = p_sim.get_state()
		ext_field = AIUtil.distance_field(state, state.extraction_hexes)

	func can_issue() -> bool:
		return commands < EnemyAI.MAX_COMMANDS

	func run(cmd: Dictionary) -> bool:
		if not can_issue():
			return false
		commands += 1
		var ev: Array[Dictionary] = sim.execute(cmd)
		var ok: bool = AIUtil.accepted(ev)
		if not ok:
			rejections += 1
			log.append("rejected %s: %s" % [str(cmd), AIUtil.reject_reason(ev)])
		return ok


static func take_turn(sim: BattleSim) -> void:
	var t: Turn = Turn.new(sim)
	if not t.state.over:
		_take_turn(t)
	last_turn_commands = t.commands
	last_turn_rejections = t.rejections
	last_turn_hit_cap = t.commands >= MAX_COMMANDS
	last_turn_log = t.log


static func _take_turn(t: Turn) -> void:
	var state: BattleState = t.state
	var alerted: bool = state.convoy_alerted or state.alert >= 1
	if not alerted and _player_spotted(t):
		alerted = true
	if not alerted:
		_advance_convoy(t)
		_escort_follow(t)
		return

	var enemies: Array[UnitState] = state.active_units(&"enemy")
	# ① 机动单位先占位（6 AP 多段移动+开火组合）
	for u: UnitState in _sorted_for_moving(enemies):
		if t.state.over:
			return
		if not _alive(t, u.id) or not _is_mobile(t, u) or u.ap < 1.0:
			continue
		_maybe_move_first(t, u)
	# ② 集火
	for u: UnitState in _sorted_for_fire(enemies):
		if t.state.over:
			return
		_fire_loop(t, u)
	# ③ 剩余 AP：警戒伏击 / 再机动+佯攻 / 掘壕 / 待命多恢复 1 个空心圆点
	for u: UnitState in _sorted_for_fire(enemies):
		if t.state.over:
			return
		var guard: int = 0
		while _alive(t, u.id) and u.ap >= 1.0 and not t.done.has(u.id) and guard < 4 and t.can_issue():
			guard += 1
			if _should_overwatch(t, u):
				if t.run({"type": "overwatch", "unit": u.id}):
					t.done[u.id] = true
					break
			if _is_mobile(t, u) and int(t.moved.get(u.id, 0)) < 2 and not u.pinned:
				if _move_best(t, u, 0.15):
					_fire_loop(t, u)
					continue
			if _should_entrench(t, u):
				if t.run({"type": "entrench", "unit": u.id}):
					t.done[u.id] = true
					break
			if u.suppressed_steps() >= 1 and u.ap >= 2.0:
				t.run({"type": "hold", "unit": u.id})
			t.done[u.id] = true
			break


# ---------------- 未惊动：车队行进（支持 R_BROKEN/残骸堵路） ----------------

static func _player_spotted(t: Turn) -> bool:
	var state: BattleState = t.state
	for p: UnitState in state.active_units(&"player"):
		if state.is_concealing(p.hex):
			continue
		for e: UnitState in state.active_units(&"enemy"):
			var d: int = HexUtil.distance(p.hex, e.hex)
			if d <= SPOT_RANGE and AIUtil.has_los(t.sim, e.hex, p.hex):
				return true
	return false


static func _convoy_speed(state: BattleState) -> int:
	var v: Variant = state.get("convoy_speed")
	if v == null:
		return DEFAULT_CONVOY_SPEED
	return maxi(1, int(v))


static func _advance_convoy(t: Turn) -> void:
	var state: BattleState = t.state
	var route: Array[Vector2i] = state.convoy_route
	if route.is_empty():
		return
	var convoy: Array[UnitState] = []
	for u: UnitState in state.active_units(&"enemy"):
		if u.role == &"convoy":
			convoy.append(u)
	convoy.sort_custom(func(a: UnitState, b: UnitState) -> bool: return route.find(a.hex) > route.find(b.hex))
	var speed: int = _convoy_speed(state)
	for u: UnitState in convoy:
		if not _alive(t, u.id) or u.ap < 0.5 or u.pinned:
			continue
		var idx: int = route.find(u.hex)
		var reach: Dictionary = t.sim.get_reachable(u.id)
		if idx < 0:
			var best: Vector2i = u.hex
			var best_k: int = -1
			for k: int in range(route.size()):
				if reach.has(route[k]) and k > best_k:
					best_k = k
					best = route[k]
			if best_k >= 0:
				t.run({"type": "move", "unit": u.id, "to": best})
			continue
		var last: int = route.size() - 1
		var steps_left: int = speed
		if idx < last:
			var target_idx: int = mini(idx + speed, last)
			var moved_on_road: bool = false
			for k: int in range(target_idx, idx, -1):
				if reach.has(route[k]):
					if t.run({"type": "move", "unit": u.id, "to": route[k]}):
						steps_left -= k - idx
						idx = k
						moved_on_road = true
					break
			if not moved_on_road and not u.road_only:
				var next_h: Vector2i = route[mini(idx + 1, last)]
				if state.is_vehicle_blocked(next_h):
					var detour: Vector2i = u.hex
					var best_d: int = HexUtil.distance(u.hex, route[last])
					var rkeys: Array = reach.keys()
					rkeys.sort()
					for hv: Variant in rkeys:
						var h: Vector2i = hv
						if h == u.hex or state.unit_at(h) != null:
							continue
						var d_end: int = HexUtil.distance(h, route[last])
						if d_end < best_d:
							best_d = d_end
							detour = h
					if detour != u.hex:
						t.run({"type": "move", "unit": u.id, "to": detour})
						continue
		if idx == last and steps_left > 0 and _alive(t, u.id) and u.ap >= 0.5:
			var exit_hex: Vector2i = route[last] + Vector2i(1, 0)
			for o: Dictionary in t.sim.get_legal_orders(u.id):
				if StringName(str(o.get("order", ""))) == &"move":
					for tv: Variant in o.get("valid_targets", []):
						var th: Vector2i = tv
						if not state.in_bounds(th):
							exit_hex = th
							break
			t.run({"type": "move", "unit": u.id, "to": exit_hex})


static func _escort_follow(t: Turn) -> void:
	var state: BattleState = t.state
	var route: Array[Vector2i] = state.convoy_route
	var anchor: UnitState = null
	var min_idx: int = 999
	for u: UnitState in state.active_units(&"enemy"):
		if u.role != &"convoy":
			continue
		var i: int = route.find(u.hex)
		if i >= 0:
			min_idx = mini(min_idx, i)
		if anchor == null or u.template == &"jp_truck_gun":
			anchor = u
	if anchor == null:
		return
	for u: UnitState in state.active_units(&"enemy"):
		if u.role != &"escort" or u.ap < 1.0 or u.pinned:
			continue
		var reach: Dictionary = t.sim.get_reachable(u.id)
		reach[u.hex] = 0.0
		var best: Vector2i = u.hex
		var best_s: float = -AIUtil.INF
		var rkeys: Array = reach.keys()
		rkeys.sort()
		for hv: Variant in rkeys:
			var h: Vector2i = hv
			var ri: int = route.find(h)
			if ri >= 0 and ri >= min_idx:
				continue
			var d: int = HexUtil.distance(h, anchor.hex)
			var s: float = -absf(float(d) - 1.0) * 2.0 - float(d) * 0.5 - float(AIUtil.effective_cover(state, h)) * 0.25
			if s > best_s:
				best_s = s
				best = h
		if best != u.hex:
			t.run({"type": "move", "unit": u.id, "to": best})


# ---------------- 交战：排序 ----------------

static func _fire_rank(u: UnitState) -> int:
	if u.has_tag(&"static"):
		return 0
	if u.has_active_step(&"mg"):
		return 1
	if u.has_active_step(&"mortar"):
		return 2
	if u.has_tag(&"enemy_inf") and u.role != &"reinforcement":
		return 3
	if u.role == &"reinforcement" or u.has_tag(&"motorized"):
		return 4
	return 5


static func _sorted_for_fire(units: Array[UnitState]) -> Array[UnitState]:
	var out: Array[UnitState] = units.duplicate()
	out.sort_custom(func(a: UnitState, b: UnitState) -> bool:
		var ra: int = _fire_rank(a)
		var rb: int = _fire_rank(b)
		if ra != rb:
			return ra < rb
		return String(a.id) < String(b.id))
	return out


static func _sorted_for_moving(units: Array[UnitState]) -> Array[UnitState]:
	var out: Array[UnitState] = units.duplicate()
	out.sort_custom(func(a: UnitState, b: UnitState) -> bool:
		var ra: int = 5 - _fire_rank(a)
		var rb: int = 5 - _fire_rank(b)
		if ra != rb:
			return ra < rb
		return String(a.id) < String(b.id))
	return out


static func _alive(t: Turn, id: StringName) -> bool:
	var u: UnitState = t.state.get_unit(id)
	return u != null and u.is_active()


static func _is_mobile(t: Turn, u: UnitState) -> bool:
	if u.immobile or u.has_tag(&"static") or u.max_ap <= 0.0:
		return false
	if u.has_tag(&"truck") or (u.role == &"convoy" and u.has_tag(&"vehicle") and not u.has_tag(&"motorcycle")):
		return false
	return true


static func _is_low(u: UnitState) -> bool:
	var tot: int = u.total_steps()
	return tot <= 1 or float(tot) <= 0.35 * float(maxi(1, u.start_steps))


# ---------------- 目标价值与 M2.5 步数制攻击评分 ----------------

static func _target_weight(t: Turn, p: UnitState) -> float:
	var state: BattleState = t.state
	var w: float = 1.0 + 0.12 * p.effective_strength()
	if p.is_dragging():
		w += 2.0
		if AIUtil.asset_kind(state, p.dragging) == "type92_gun":
			w += 1.0
	elif p.can_drag:
		for aid: StringName in state.map_assets(true):
			var a: Dictionary = state.get_asset(aid)
			if HexUtil.distance(p.hex, a.get("hex", Vector2i(-99, -99))) <= 1:
				w += 0.8
				break
	if p.has_active_step(&"mg") or p.has_active_step(&"mortar"):
		w += 0.35
	if p.has_active_step(&"eng"):
		w += 0.3
	for e: UnitState in state.active_units(&"enemy"):
		if HexUtil.distance(e.hex, p.hex) == 1:
			w += 0.25
	var ed: float = AIUtil.field_value(t.ext_field, p.hex)
	if ed <= 4.0:
		w += 0.4
	return w


static func _attack_value(t: Turn, u: UnitState, opt: Dictionary) -> Dictionary:
	var target: UnitState = t.state.get_unit(opt["target_id"])
	if target == null or not target.is_active():
		return {"valid": false}
	var p: AttackPreview = t.sim.preview_attack(u.id, opt["order"], target.id)
	if not p.valid:
		return {"valid": false}
	var s: Dictionary = AIUtil.summarize_preview(p, target)
	var tw: float = _target_weight(t, target)
	var v: float = tw * (float(s["e_kills"]) * 12.0 + float(s["e_supp"]) * 6.0)
	v += float(s["p_kill"]) * (12.0 + 3.0 * float(maxi(1, target.start_steps))) * tw
	if not target.pinned:
		var pin_w: float = 16.0 if target.is_dragging() else 7.5
		v += float(s["p_pin"]) * pin_w
	if bool(s["shatter_risk"]):
		v += 15.0 * tw
	elif bool(s["retreat_likely"]):
		v += (8.0 if target.is_dragging() else 3.5) * tw
	if bool(s["will_break_overwatch"]):
		v += 5.5
	var adj: int = 0
	for q: UnitState in t.state.active_units(&"player"):
		if q.id != target.id and HexUtil.distance(q.hex, target.hex) == 1:
			adj += 1
	if opt["order"] == &"grenadier":
		v += float(adj) * 3.0
	if bool(s["bugle_likely"]):
		v += 4.5 + float(adj) * 3.0
	# M2.8 双向反击代价：所有射程 1 交火均计入预计反击伤亡与压制；远程/打钉死目标免反击加分
	var risk: float = float(s["counter_kills"]) * 11.0 + float(s["counter_supp"]) * 4.0
	if risk > 0.0:
		v -= risk * (1.6 if _is_low(u) else 0.95)
	elif bool(s["counter_exempt"]):
		v += 2.2
	var ap: float = maxf(1.0, p.ap_cost if p.ap_cost > 0.0 else float(opt["ap"]))
	return {"valid": true, "value": v, "per_ap": v / ap, "ap": ap}


static func _best_attack(t: Turn, u: UnitState) -> Dictionary:
	var best: Dictionary = {}
	var best_v: float = -AIUtil.INF
	for opt: Dictionary in AIUtil.attack_options(t.sim, u.id):
		if float(opt["ap"]) > u.ap + 1e-4:
			continue
		var r: Dictionary = _attack_value(t, u, opt)
		if not bool(r.get("valid", false)):
			continue
		var pv: float = float(r["per_ap"])
		if pv > best_v:
			best_v = pv
			best = opt.duplicate()
			best["per_ap"] = pv
			best["ap_cost"] = float(r["ap"])
			best["value"] = float(r["value"])
	return best


static func _fire_loop(t: Turn, u: UnitState) -> void:
	var guard: int = 0
	while _alive(t, u.id) and u.ap >= 2.0 and guard < 4 and t.can_issue() and not t.state.over:
		guard += 1
		var best: Dictionary = _best_attack(t, u)
		if best.is_empty() or float(best["per_ap"]) < MIN_ATTACK_VALUE_PER_AP:
			return
		var ok: bool = t.run({"type": "attack", "unit": u.id, "order": best["order"], "target": best["target_id"]})
		if not ok:
			return


# ---------------- 警戒伏击 & 掘壕 ----------------

static func _should_overwatch(t: Turn, u: UnitState) -> bool:
	if u.overwatch or u.pinned or u.ap < 2.0 or u.ammo < 1:
		return false
	if not AIUtil.has_legal_order(t.sim, u.id, &"overwatch"):
		return false
	var watch_range: int = 2 if (u.has_active_step(&"mg") or u.has_active_step(&"mortar")) else 1
	var players: Array[UnitState] = t.state.active_units(&"player")
	for p: UnitState in players:
		var d: int = HexUtil.distance(u.hex, p.hex)
		if d <= watch_range + 3:
			if not u.has_facing or HexUtil.in_front_arc(u.hex, u.facing, p.hex) or d <= 2:
				return true
	return false


static func _should_entrench(t: Turn, u: UnitState) -> bool:
	if u.entrenched or u.pinned or u.ap < 2.0:
		return false
	if not AIUtil.has_legal_order(t.sim, u.id, &"entrench"):
		return false
	var players: Array[UnitState] = t.state.active_units(&"player")
	return AIUtil.nearest_dist(u.hex, players) <= 5


# ---------------- 机动评分（6 AP 多段组合 + 侧翼/残骸掩体） ----------------

static func _focus_hex(t: Turn, u: UnitState) -> Vector2i:
	var state: BattleState = t.state
	var players: Array[UnitState] = state.active_units(&"player")
	var best_d: int = 999
	var focus: Vector2i = Vector2i(-999, -999)
	for p: UnitState in players:
		if p.is_dragging():
			var d: int = HexUtil.distance(u.hex, p.hex)
			if d < best_d:
				best_d = d
				focus = p.hex
	if best_d < 999:
		return focus
	for aid: StringName in state.map_assets(true):
		var a: Dictionary = state.get_asset(aid)
		var ah: Vector2i = a.get("hex", Vector2i.ZERO)
		var d2: int = HexUtil.distance(u.hex, ah) - (3 if str(a.get("kind", "")) == "type92_gun" else 0)
		if d2 < best_d:
			best_d = d2
			focus = ah
	if best_d < 999 and u.role == &"reinforcement":
		return focus
	if u.role == &"escort" or u.role == &"convoy":
		for e: UnitState in state.active_units(&"enemy"):
			if e.template == &"jp_truck_gun":
				return e.hex
		if best_d < 999:
			return focus
	for p2: UnitState in players:
		var d3: int = HexUtil.distance(u.hex, p2.hex)
		if d3 < best_d:
			best_d = d3
			focus = p2.hex
	return focus


static func _position_score(t: Turn, u: UnitState, h: Vector2i, focus: Vector2i, ap_after: float) -> float:
	var state: BattleState = t.state
	var players: Array[UnitState] = state.active_units(&"player")
	var low: bool = _is_low(u)
	var s: float = 0.0
	s += -float(AIUtil.effective_cover(state, h)) * W_COVER
	if state.elevation_at(h) >= 1:
		s += 0.65
	var threat: float = AIUtil.threat_at(state, h, players)
	s -= threat * W_DANGER * (3.0 if low else 1.0)
	var best_att: float = 0.0
	if ap_after >= 2.0 and u.ammo > 0:
		var order: StringName = &"feint"
		if ap_after >= 3.0:
			if u.orders.has(&"mg_suppress") and u.has_active_step(&"mg"):
				order = &"mg_suppress"
			elif u.orders.has(&"grenadier") and u.has_active_step(&"mortar"):
				order = &"grenadier"
			elif u.orders.has(&"volley"):
				order = &"volley"
		if u.orders.has(order):
			for p: UnitState in players:
				var est: Dictionary = AIUtil.estimate_attack(state, u, h, p, order)
				if not bool(est.get("valid", false)):
					continue
				if order != &"grenadier" and not AIUtil.estimate_los(state, h, p.hex):
					continue
				var tw: float = _target_weight(t, p)
				var v: float = tw * (float(est["e_kills"]) * 5.0 + float(est["e_supp"]) * 2.5)
				best_att = maxf(best_att, v)
	s += best_att * (0.45 if low else 1.0)
	var is_ranged: bool = u.has_active_step(&"mg") or u.has_active_step(&"mortar")
	for p2: UnitState in players:
		var d: int = HexUtil.distance(h, p2.hex)
		if p2.has_facing and d <= 2:
			s += float(HexUtil.flank_shift(p2.hex, p2.facing, h)) * 0.8
		if is_ranged and d == 2 and not p2.pinned:
			s += 2.2  # 2 格远程免反击压制位
		if d == 1:
			if low or (is_ranged and not p2.pinned):
				s -= 2.8 if low else 1.2
				if low:
					continue
			var mates: int = 0
			for e: UnitState in state.active_units(&"enemy"):
				if e.id != u.id and HexUtil.distance(e.hex, p2.hex) == 1:
					mates += 1
			s += 0.9 + 0.8 * float(mini(mates, 2))
			if p2.is_dragging():
				s += 4.5
			if u.role == &"reinforcement" and AIUtil.field_value(t.ext_field, h) < AIUtil.field_value(t.ext_field, p2.hex):
				s += 1.6
	if u.role == &"reinforcement" or u.role == &"escort":
		for p3: UnitState in players:
			if not p3.is_dragging():
				continue
			var dd: int = HexUtil.distance(h, p3.hex)
			if dd <= 3 and AIUtil.field_value(t.ext_field, h) < AIUtil.field_value(t.ext_field, p3.hex):
				s += 2.2 - 0.4 * float(dd)
	if focus.x > -999:
		var fd: int = HexUtil.distance(h, focus)
		var wf: float = W_FOCUS_DIST * (1.45 if u.role == &"reinforcement" else 1.0)
		if low:
			wf = -0.3
		s -= float(fd) * wf
	if low:
		s += float(AIUtil.nearest_dist(h, players)) * 0.9
		s += float(HexUtil.axial_to_offset(h).x) * 0.25
	return s


static func _best_move(t: Turn, u: UnitState) -> Dictionary:
	var reach: Dictionary = t.sim.get_reachable(u.id)
	if reach.is_empty():
		return {}
	var focus: Vector2i = _focus_hex(t, u)
	var cur_s: float = _position_score(t, u, u.hex, focus, u.ap)
	var best_h: Vector2i = u.hex
	var best_s: float = -AIUtil.INF
	var best_cost: float = 0.0
	var keys: Array = reach.keys()
	keys.sort()
	for hv: Variant in keys:
		var h: Vector2i = hv
		if h == u.hex or not t.state.in_bounds(h) or t.state.unit_at(h) != null:
			continue
		var cost: float = float(reach[h])
		var ap_after: float = maxf(0.0, u.ap - cost)
		var s: float = _position_score(t, u, h, focus, ap_after)
		if s > best_s:
			best_s = s
			best_h = h
			best_cost = cost
	if best_h == u.hex:
		return {}
	return {"hex": best_h, "gain": best_s - cur_s, "score": best_s, "ap_after": maxf(0.0, u.ap - best_cost)}


static func _move_best(t: Turn, u: UnitState, min_gain: float) -> bool:
	var m: Dictionary = _best_move(t, u)
	if m.is_empty() or float(m["gain"]) < min_gain:
		return false
	var ok: bool = t.run({"type": "move", "unit": u.id, "to": m["hex"]})
	if ok:
		t.moved[u.id] = int(t.moved.get(u.id, 0)) + 1
	return ok


static func _maybe_move_first(t: Turn, u: UnitState) -> void:
	if u.pinned or u.ap < 1.0:
		return
	var best_att: Dictionary = _best_attack(t, u)
	var attack_now: float = float(best_att.get("value", 0.0)) if not best_att.is_empty() else 0.0
	var m: Dictionary = _best_move(t, u)
	if m.is_empty():
		return
	var gain: float = float(m["gain"])
	var ap_after: float = float(m["ap_after"])
	if _is_low(u) and gain > MOVE_MIN_GAIN:
		if t.run({"type": "move", "unit": u.id, "to": m["hex"]}):
			t.moved[u.id] = 1
		return
	if not best_att.is_empty() and float(best_att.get("ap_cost", 2.0)) >= 3.0 and attack_now >= 12.0 and ap_after < 3.0:
		if gain < 3.5:
			return
	if attack_now < MIN_ATTACK_VALUE_PER_AP * 3.0 or gain > MOVE_MIN_GAIN:
		if t.run({"type": "move", "unit": u.id, "to": m["hex"]}):
			t.moved[u.id] = 1
