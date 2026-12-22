class_name EnemyAI
extends RefCounted
## 日军 AI（规格 §2/§3、GDD「高精度、交叉火力、快速合围」）。
## 规则化效用评分；只读 BattleState、只经 BattleSim.execute 行动；绝不读取 SimRng（不偷看未来骰子）。
##
## 回合流程：
##  · 未惊动：车队沿 convoy_route 东进（最多 convoy_speed 格，前车先走），护卫分队贴着炮车跟进；
##    若开阔地上有我方单位暴露在视线内（被发现），则立即转入交战。
##  · 交战：①机动单位先占位（合围/卡 ZOC/抢掩体/低兵力后撤）→ ②按「炮楼→机枪→掷弹筒/步兵→增援→车辆」
##    顺序集火（同一目标叠压制争取钉死，正在拖拽者优先）→ ③剩余 AP 继续机动并佯攻。

const MAX_COMMANDS: int = 160
const DEFAULT_CONVOY_SPEED: int = 3
const SPOT_RANGE: int = 4

## 调参权重
const W_COVER: float = 1.1
const W_DANGER: float = 0.22
const W_FOCUS_DIST: float = 0.55
const MIN_ATTACK_VALUE_PER_AP: float = 0.35
const MOVE_MIN_GAIN: float = 0.4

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
	var done: Dictionary = {}          # unit id -> true（本回合不再行动）
	var moved: Dictionary = {}         # unit id -> 移动次数
	var ext_field: Dictionary = {}     # 到撤离区的距离场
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
	# ① 机动单位先占位
	for u: UnitState in _sorted_for_moving(enemies):
		if t.state.over:
			return
		if not _alive(t, u.id) or not _is_mobile(t, u) or u.ap <= 0:
			continue
		_maybe_move_first(t, u)
	# ② 集火
	for u: UnitState in _sorted_for_fire(enemies):
		if t.state.over:
			return
		_fire_loop(t, u)
	# ③ 剩余 AP：再机动 + 佯攻
	for u: UnitState in _sorted_for_moving(enemies):
		if t.state.over:
			return
		var guard: int = 0
		while _alive(t, u.id) and u.ap > 0 and not t.done.has(u.id) and guard < 3 and t.can_issue():
			guard += 1
			if _is_mobile(t, u) and int(t.moved.get(u.id, 0)) < 2 and not u.pinned:
				if not _move_best(t, u, 0.05):
					t.done[u.id] = true
					break
				_fire_loop(t, u)
			else:
				break


# ---------------- 未惊动：车队行进 ----------------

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
	# 前车先走，避免堵车
	convoy.sort_custom(func(a: UnitState, b: UnitState) -> bool: return route.find(a.hex) > route.find(b.hex))
	var speed: int = _convoy_speed(state)
	for u: UnitState in convoy:
		if not _alive(t, u.id) or u.ap <= 0 or u.pinned:
			continue
		var idx: int = route.find(u.hex)
		if idx < 0:
			# 偏离路线：回到最近的路线格
			var reach0: Dictionary = t.sim.get_reachable(u.id)
			var best: Vector2i = u.hex
			var best_k: int = -1
			for k: int in range(route.size()):
				if reach0.has(route[k]) and k > best_k:
					best_k = k
					best = route[k]
			if best_k >= 0:
				t.run({"type": "move", "unit": u.id, "to": best})
			continue
		var last: int = route.size() - 1
		var steps_left: int = speed
		if idx < last:
			var target_idx: int = mini(idx + speed, last)
			var reach: Dictionary = t.sim.get_reachable(u.id)
			for k: int in range(target_idx, idx, -1):
				if reach.has(route[k]):
					if t.run({"type": "move", "unit": u.id, "to": route[k]}):
						steps_left -= k - idx
						idx = k
					break
	# 站在路线末格（东缘）且仍有行程 → 出图（主目标失败，由 sim 结算）
		if idx == last and steps_left > 0 and _alive(t, u.id) and u.ap > 0:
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
		if u.role != &"escort" or u.ap <= 0 or u.pinned:
			continue
		var reach: Dictionary = t.sim.get_reachable(u.id)
		reach[u.hex] = 0.0
		var best: Vector2i = u.hex
		var best_s: float = -AIUtil.INF
		for h: Vector2i in reach.keys():
			var ri: int = route.find(h)
			if ri >= 0 and ri >= min_idx:
				continue  # 不挡车队前路
			var d: int = HexUtil.distance(h, anchor.hex)
			var s: float = -absf(float(d) - 1.0) * 2.0 - float(d) * 0.5 - float(state.cover_at(h)) * 0.2
			if s > best_s:
				best_s = s
				best = h
		if best != u.hex:
			t.run({"type": "move", "unit": u.id, "to": best})


# ---------------- 交战：排序 ----------------

static func _fire_rank(u: UnitState) -> int:
	if u.has_tag(&"static"):
		return 0
	if u.has_tag(&"mg"):
		return 1
	if u.has_tag(&"grenadier"):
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
	# 增援/步兵先占位（给后续射击提供夹击修正），机枪其后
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
	if u.has_tag(&"static") or u.mp <= 0.0:
		return false
	if u.has_tag(&"truck") or (u.role == &"convoy" and u.has_tag(&"vehicle") and not u.has_tag(&"motorcycle")):
		return false  # 惊动后卡车停车
	return true


static func _is_low(u: UnitState) -> bool:
	return u.strength <= 12 or float(u.strength) <= 0.3 * float(maxi(1, u.start_strength))


# ---------------- 目标价值 ----------------

static func _target_weight(t: Turn, p: UnitState) -> float:
	var state: BattleState = t.state
	var w: float = 1.0 + 0.15 * float(p.firepower())
	if p.is_dragging():
		w += 1.6
		if AIUtil.asset_kind(state, p.dragging) == "type92_gun":
			w += 0.8
	elif p.can_drag:
		for aid: StringName in state.map_assets(true):
			var a: Dictionary = state.get_asset(aid)
			if HexUtil.distance(p.hex, a.get("hex", Vector2i(-99, -99))) <= 1:
				w += 0.7
				break
	if p.has_tag(&"mg"):
		w += 0.3
	# 贴近我方车辆/步兵的威胁
	for e: UnitState in state.active_units(&"enemy"):
		if HexUtil.distance(e.hex, p.hex) == 1:
			w += 0.25
	# 已经接近撤离区的我方单位：阻止其脱离
	var ed: float = AIUtil.field_value(t.ext_field, p.hex)
	if ed <= 4.0:
		w += 0.3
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
	var v: float = tw * (float(s["e_dmg"]) + 0.45 * float(s["e_supp"]))
	v += float(s["p_kill"]) * (8.0 + 0.25 * float(target.start_strength))
	if not target.pinned:
		var pin_w: float = 5.0
		if target.is_dragging():
			pin_w = 12.0
		v += float(s["p_pin"]) * pin_w
	# 溅射：掷弹筒/冲锋号 → 目标相邻其他我方单位
	var adj: int = 0
	for q: UnitState in t.state.active_units(&"player"):
		if q.id != target.id and HexUtil.distance(q.hex, target.hex) == 1:
			adj += 1
	if opt["order"] == &"grenadier":
		v += float(adj) * 2.0 * 0.6
	v += float(s["p_crit"]) * float(adj) * 3.0 * 0.5
	if opt["order"] == &"melee":
		v -= float(p.counter_damage) * (1.4 if _is_low(u) else 0.8)
	var ap: int = maxi(1, p.ap_cost if p.ap_cost > 0 else int(opt["ap"]))
	return {"valid": true, "value": v, "per_ap": v / float(ap), "ap": ap}


static func _best_attack(t: Turn, u: UnitState) -> Dictionary:
	var best: Dictionary = {}
	var best_v: float = -AIUtil.INF
	for opt: Dictionary in AIUtil.attack_options(t.sim, u.id):
		if int(opt["ap"]) > u.ap:
			continue
		var r: Dictionary = _attack_value(t, u, opt)
		if not bool(r.get("valid", false)):
			continue
		var pv: float = float(r["per_ap"])
		# 满 AP 时的 2AP 指令通常比两次佯攻更集中；1AP 指令保留后续机动余地
		if int(r["ap"]) == 1 and u.ap >= 2:
			pv *= 0.95
		if pv > best_v:
			best_v = pv
			best = opt.duplicate()
			best["per_ap"] = pv
			best["ap_cost"] = int(r["ap"])
	return best


static func _fire_loop(t: Turn, u: UnitState) -> void:
	var guard: int = 0
	while _alive(t, u.id) and u.ap > 0 and guard < 4 and t.can_issue() and not t.state.over:
		guard += 1
		var best: Dictionary = _best_attack(t, u)
		if best.is_empty() or float(best["per_ap"]) < MIN_ATTACK_VALUE_PER_AP:
			return
		var ok: bool = t.run({"type": "attack", "unit": u.id, "order": best["order"], "target": best["target_id"]})
		if not ok:
			return


# ---------------- 机动评分 ----------------

static func _focus_hex(t: Turn, u: UnitState) -> Vector2i:
	var state: BattleState = t.state
	var players: Array[UnitState] = state.active_units(&"player")
	# 1) 拖拽者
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
	# 2) 地图上的重型资产（步兵炮优先）
	for aid: StringName in state.map_assets(true):
		var a: Dictionary = state.get_asset(aid)
		var ah: Vector2i = a.get("hex", Vector2i.ZERO)
		var d2: int = HexUtil.distance(u.hex, ah) - (3 if str(a.get("kind", "")) == "type92_gun" else 0)
		if d2 < best_d:
			best_d = d2
			focus = ah
	if best_d < 999 and u.role == &"reinforcement":
		return focus
	# 3) 护卫：守护车队/炮车
	if u.role == &"escort" or u.role == &"convoy":
		for e: UnitState in state.active_units(&"enemy"):
			if e.template == &"jp_truck_gun":
				return e.hex
		if best_d < 999:
			return focus
	# 4) 最近的我方单位
	for p2: UnitState in players:
		var d3: int = HexUtil.distance(u.hex, p2.hex)
		if d3 < best_d:
			best_d = d3
			focus = p2.hex
	return focus


static func _position_score(t: Turn, u: UnitState, h: Vector2i, focus: Vector2i, ap_after: int) -> float:
	var state: BattleState = t.state
	var players: Array[UnitState] = state.active_units(&"player")
	var low: bool = _is_low(u)
	var s: float = 0.0
	s += -float(state.cover_at(h)) * W_COVER
	if state.elevation_at(h) >= 1:
		s += 0.6
	var threat: float = AIUtil.threat_at(state, h, players)
	s -= threat * W_DANGER * (3.0 if low else 1.0)
	# 下一步可打击的价值（剩余 AP 能做的最好攻击的估计）
	var best_att: float = 0.0
	var order: StringName = &"feint"
	if ap_after >= 2:
		order = &"volley" if u.orders.has(&"volley") else (&"mg_suppress" if u.orders.has(&"mg_suppress") else &"feint")
	for p: UnitState in players:
		if ap_after <= 0:
			break
		if not u.orders.has(order):
			break
		var est: Dictionary = AIUtil.estimate_attack(state, u, h, p, order)
		if not bool(est.get("valid", false)):
			continue
		if not AIUtil.estimate_los(state, h, p.hex):
			continue
		var tw: float = _target_weight(t, p)
		var v: float = tw * (float(est["e_dmg"]) + 0.45 * float(est["e_supp"]))
		best_att = maxf(best_att, v)
	s += best_att * (0.4 if low else 1.0)
	# 合围：贴住拖拽者/接近撤离区者（ZOC 锁死），以及多面夹击
	for p2: UnitState in players:
		var d: int = HexUtil.distance(h, p2.hex)
		if d == 1:
			if low:
				s -= 3.0
				continue
			var mates: int = 0
			for e: UnitState in state.active_units(&"enemy"):
				if e.id != u.id and HexUtil.distance(e.hex, p2.hex) == 1:
					mates += 1
			s += 0.8 + 0.7 * float(mini(mates, 2))
			if p2.is_dragging():
				s += 4.0
			if u.role == &"reinforcement" and AIUtil.field_value(t.ext_field, h) < AIUtil.field_value(t.ext_field, p2.hex):
				s += 1.5  # 抢在其撤离方向一侧
	# 截击：站在拖拽者与撤离区之间
	if u.role == &"reinforcement" or u.role == &"escort":
		for p3: UnitState in players:
			if not p3.is_dragging():
				continue
			var dd: int = HexUtil.distance(h, p3.hex)
			if dd <= 3 and AIUtil.field_value(t.ext_field, h) < AIUtil.field_value(t.ext_field, p3.hex):
				s += 2.0 - 0.4 * float(dd)
	if focus.x > -999:
		var fd: int = HexUtil.distance(h, focus)
		var wf: float = W_FOCUS_DIST * (1.4 if u.role == &"reinforcement" else 1.0)
		if low:
			wf = -0.3
		s -= float(fd) * wf
	if low:
		s += float(AIUtil.nearest_dist(h, players)) * 0.9
		s += float(HexUtil.axial_to_offset(h).x) * 0.25  # 向东（炮楼方向）收缩
	return s


static func _best_move(t: Turn, u: UnitState, ap_after: int) -> Dictionary:
	var reach: Dictionary = t.sim.get_reachable(u.id)
	if reach.is_empty():
		return {}
	var focus: Vector2i = _focus_hex(t, u)
	var cur_s: float = _position_score(t, u, u.hex, focus, ap_after + 1)
	var best_h: Vector2i = u.hex
	var best_s: float = -AIUtil.INF
	var keys: Array = reach.keys()
	keys.sort()  # 确定性
	for hv: Variant in keys:
		var h: Vector2i = hv
		if h == u.hex:
			continue
		if t.state.unit_at(h) != null:
			continue
		var s: float = _position_score(t, u, h, focus, ap_after)
		if s > best_s:
			best_s = s
			best_h = h
	if best_h == u.hex:
		return {}
	return {"hex": best_h, "gain": best_s - cur_s, "score": best_s}


static func _move_best(t: Turn, u: UnitState, min_gain: float) -> bool:
	var m: Dictionary = _best_move(t, u, u.ap - 1)
	if m.is_empty() or float(m["gain"]) < min_gain:
		return false
	var ok: bool = t.run({"type": "move", "unit": u.id, "to": m["hex"]})
	if ok:
		t.moved[u.id] = int(t.moved.get(u.id, 0)) + 1
	return ok


static func _maybe_move_first(t: Turn, u: UnitState) -> void:
	if u.pinned or u.ap <= 0:
		return
	var best_att: Dictionary = _best_attack(t, u)
	var attack_now: float = 0.0
	if not best_att.is_empty():
		attack_now = float(best_att["per_ap"]) * float(u.ap)
	var m: Dictionary = _best_move(t, u, u.ap - 1)
	if m.is_empty():
		return
	var gain: float = float(m["gain"])
	if _is_low(u) and gain > MOVE_MIN_GAIN:
		if t.run({"type": "move", "unit": u.id, "to": m["hex"]}):
			t.moved[u.id] = 1
		return
	# 强 2AP 火力单位（机枪/掷弹筒/步兵齐射）若原地已有高质量 2AP 射击，不轻易花 1AP 挪动而丢掉 2AP 齐射
	if not best_att.is_empty() and int(best_att.get("ap_cost", 1)) >= 2 and attack_now >= 2.2:
		if float(m["gain"]) < 2.8:
			return
	# 移动后的评分已包含「剩余 AP 的打击估计」；与原地全 AP 打击比较
	var cur_focus: Vector2i = _focus_hex(t, u)
	var stay_s: float = _position_score(t, u, u.hex, cur_focus, 0)
	var move_total: float = float(m["score"]) - stay_s
	if attack_now < MIN_ATTACK_VALUE_PER_AP * 2.0 or move_total > attack_now + MOVE_MIN_GAIN:
		if t.run({"type": "move", "unit": u.id, "to": m["hex"]}):
			t.moved[u.id] = 1
