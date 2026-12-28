class_name PlayerBot
extends RefCounted
## 脚本化玩家 bot（M2.5：UoC2 圆点步数制 + 特种兵牌技能 + 溃军生擒/收拢 + 6 AP 统一池全流程）。
## 仅测试 / autobattle 用；只经 BattleSim 公共 API 行动。

const MAX_COMMANDS: int = 100

static var last_phase_commands: int = 0
static var last_phase_rejections: int = 0
static var last_phase_hit_cap: bool = false
static var last_phase_log: Array[String] = []


class Phase:
	extends RefCounted
	var sim: BattleSim
	var state: BattleState
	var style: StringName
	var commands: int = 0
	var rejections: int = 0
	var failed: Dictionary = {}
	var ext_field: Dictionary = {}
	var roles: Dictionary = {}
	var log: Array[String] = []
	var p: Dictionary = {}

	func _init(p_sim: BattleSim, p_style: StringName) -> void:
		sim = p_sim
		state = p_sim.get_state()
		style = p_style
		ext_field = AIUtil.distance_field(state, state.extraction_hexes)
		p = PlayerBot.style_params(p_style)

	func can_issue() -> bool:
		return commands < PlayerBot.MAX_COMMANDS

	func run(cmd: Dictionary) -> bool:
		if not can_issue():
			return false
		commands += 1
		var ev: Array[Dictionary] = sim.execute(cmd)
		var ok: bool = AIUtil.accepted(ev)
		if not ok:
			rejections += 1
			var uid: StringName = StringName(str(cmd.get("unit", "")))
			failed[uid] = int(failed.get(uid, 0)) + 1
			log.append("rejected %s: %s" % [str(cmd), AIUtil.reject_reason(ev)])
		return ok


static func style_params(style: StringName) -> Dictionary:
	match style:
		&"careful":
			return {
				"w_cover": 1.3, "w_danger": 0.45, "w_ammo": 1.1, "w_alert": 0.4, "w_own_loss": 1.0,
				"w_blockhouse": 0.4, "w_supply": 1.0, "melee_bias": 0.0, "min_attack": 1.0,
				"spring_units": 3, "spring_gun_units": 2, "crates": &"near", "linger_round": 0,
				"use_sabotage": true, "use_overwatch": true, "use_entrench": true, "chase_stragglers": true,
			}
		&"greedy":
			return {
				"w_cover": 0.9, "w_danger": 0.25, "w_ammo": 0.7, "w_alert": 0.2, "w_own_loss": 0.65,
				"w_blockhouse": 0.85, "w_supply": 1.8, "melee_bias": 0.6, "min_attack": 0.7,
				"spring_units": 2, "spring_gun_units": 1, "crates": &"all", "linger_round": 10,
				"use_sabotage": true, "use_overwatch": true, "use_entrench": false, "chase_stragglers": true,
			}
		_:
			return {
				"w_cover": 0.1, "w_danger": 0.0, "w_ammo": 0.1, "w_alert": 0.0, "w_own_loss": 0.05,
				"w_blockhouse": 2.2, "w_supply": 1.4, "melee_bias": 3.0, "min_attack": 0.2,
				"spring_units": 0, "spring_gun_units": 0, "crates": &"none", "linger_round": 13,
				"use_sabotage": false, "use_overwatch": false, "use_entrench": false, "chase_stragglers": false,
			}


static func play_phase(sim: BattleSim, style: StringName) -> void:
	var ph: Phase = Phase.new(sim, style)
	if not ph.state.over:
		_play(ph)
	last_phase_commands = ph.commands
	last_phase_rejections = ph.rejections
	last_phase_hit_cap = ph.commands >= MAX_COMMANDS
	last_phase_log = ph.log


static func _play(ph: Phase) -> void:
	if _ambush_pending(ph) and not _should_spring(ph):
		return
	_assign_roles(ph)
	for _pass: int in range(8):
		var any: bool = false
		for u: UnitState in _ordered_units(ph):
			if ph.state.over or not ph.can_issue():
				return
			if _act_one(ph, u):
				any = true
		if not any:
			break
	for u2: UnitState in _ordered_units(ph):
		if ph.state.over or not ph.can_issue():
			return
		if not u2.is_active() or u2.ap < 2.0 or int(ph.failed.get(u2.id, 0)) >= 3:
			continue
		_finish_unit(ph, u2)


# ---------------- 伏击 ----------------

static func _ambush_pending(ph: Phase) -> bool:
	if ph.state.convoy_route.is_empty():
		return false
	if ph.state.convoy_alerted or ph.state.alert > 0:
		return false
	for u: UnitState in ph.state.active_units(&"player"):
		if u.has_fired:
			return false
	return true


static func _convoy_lead_index(ph: Phase) -> int:
	var lead: int = -1
	for e: UnitState in ph.state.active_units(&"enemy"):
		if e.role == &"convoy":
			lead = maxi(lead, ph.state.convoy_route.find(e.hex))
	return lead


static func _should_spring(ph: Phase) -> bool:
	if ph.style == &"reckless":
		return true
	var units_with_target: int = 0
	var gun_units: int = 0
	var any_target: bool = false
	for u: UnitState in ph.state.active_units(&"player"):
		var has_t: bool = false
		for opt: Dictionary in AIUtil.attack_options(ph.sim, u.id):
			var tgt: UnitState = ph.state.get_unit(opt["target_id"])
			if tgt == null or tgt.role != &"convoy":
				continue
			if opt["order"] != &"ambush" and opt["order"] != &"melee" and opt["order"] != &"volley" and opt["order"] != &"grenadier" and opt["order"] != &"mg_suppress":
				continue
			has_t = true
			if tgt.template == &"jp_truck_gun":
				gun_units += 1
				break
		if has_t:
			units_with_target += 1
			any_target = true
	if not any_target:
		return false
	var lead: int = _convoy_lead_index(ph)
	var route_len: int = ph.state.convoy_route.size()
	if lead >= route_len - 7:
		return true
	if gun_units >= int(ph.p["spring_gun_units"]) and units_with_target >= mini(2, int(ph.p["spring_units"])):
		return true
	return units_with_target >= int(ph.p["spring_units"])


# ---------------- 角色分配（拖拽任务） ----------------

static func _assign_roles(ph: Phase) -> void:
	ph.roles.clear()
	var state: BattleState = ph.state
	var free: Array[UnitState] = []
	for u: UnitState in state.active_units(&"player"):
		if u.is_dragging():
			ph.roles[u.id] = u.dragging
		elif u.can_drag:
			free.append(u)
	var targets: Array[StringName] = []
	var gun_ids: Array[StringName] = []
	var crate_ids: Array[StringName] = []
	for aid: StringName in state.map_assets(true):
		if AIUtil.asset_kind(state, aid) == "type92_gun":
			gun_ids.append(aid)
		else:
			crate_ids.append(aid)
	gun_ids.sort()
	crate_ids.sort()
	targets.append_array(gun_ids)
	var crates_mode: StringName = ph.p["crates"]
	var late: bool = state.current_round >= state.turn_limit - 5
	if crates_mode != &"none" and not late:
		targets.append_array(crate_ids)
	for aid2: StringName in targets:
		if free.is_empty():
			break
		var ah: Vector2i = state.get_asset(aid2).get("hex", Vector2i.ZERO)
		var best: UnitState = null
		var best_d: float = AIUtil.INF
		for u2: UnitState in free:
			var d: float = float(HexUtil.distance(u2.hex, ah)) - float(u2.total_steps()) * 0.2
			if d < best_d:
				best_d = d
				best = u2
		if best == null:
			continue
		if crates_mode == &"near" and not gun_ids.has(aid2) and HexUtil.distance(best.hex, ah) > 3:
			continue
		ph.roles[best.id] = aid2
		free.erase(best)


static func _ordered_units(ph: Phase) -> Array[UnitState]:
	var out: Array[UnitState] = ph.state.active_units(&"player")
	out.sort_custom(func(a: UnitState, b: UnitState) -> bool:
		var ka: int = _order_key(ph, a)
		var kb: int = _order_key(ph, b)
		if ka != kb:
			return ka < kb
		return String(a.id) < String(b.id))
	return out


static func _order_key(ph: Phase, u: UnitState) -> int:
	# M2.8：优先让 2 格重机枪/迫击炮无伤远程压制，再派步兵/大刀连 1 格贴脸收割
	if u.has_active_step(&"mg") or u.has_active_step(&"mortar"):
		return 0
	if not u.has_fired:
		return 1
	if ph.roles.has(u.id):
		return 3
	return 2


# ---------------- 单位单步决策（M2.5 6 AP + 特种技能 + 溃军生擒/收拢） ----------------

static func _act_one(ph: Phase, u: UnitState) -> bool:
	if not u.is_active() or u.ap < 0.5 or int(ph.failed.get(u.id, 0)) >= 3:
		return false
	var state: BattleState = ph.state
	# 1) 撤离（2 AP）
	if state.is_extraction_hex(u.hex) and _wants_extract(ph, u) and not u.pinned and u.ap >= 2.0:
		if ph.run({"type": "extract", "unit": u.id}):
			return true
	# 2) 正在拖拽：向撤离区
	if u.is_dragging():
		return _act_dragger(ph, u)
	# 3) 拖拽任务：去挂钩（2 AP）
	if ph.roles.has(u.id):
		var aid: StringName = ph.roles[u.id]
		var a: Dictionary = state.get_asset(aid)
		var ah: Vector2i = a.get("hex", Vector2i.ZERO)
		if HexUtil.distance(u.hex, ah) <= 1 and not u.pinned and u.ap >= 2.0:
			if ph.run({"type": "drag_attach", "unit": u.id, "asset": aid}):
				return true
		elif not u.pinned and u.ap >= 1.0:
			var goals: Array[Vector2i] = [ah]
			for n: Vector2i in HexUtil.neighbors(ah):
				if state.is_passable(n):
					goals.append(n)
			if _move_toward(ph, u, AIUtil.distance_field(state, goals), true):
				return true
	# 4) 撤出战场
	if _should_head_out(ph, u):
		if state.is_extraction_hex(u.hex):
			return false
		if not u.pinned and u.ap >= 1.0 and _move_toward(ph, u, ph.ext_field, false):
			return true
		return _try_attack(ph, u, 0.5)
	# 5) 顺路生擒附近敌溃兵 / 收拢我方失散兵（距离≤1 自动 0 AP 触发）
	if bool(ph.p["chase_stragglers"]) and not u.pinned and u.ap >= 1.0 and not state.stragglers.is_empty():
		if _try_grab_nearby_straggler(ph, u):
			return true
	# 6) 工兵破坏公路（2 AP）：车队仍在西侧且相邻有公路格 → 阻断车队东逃
	if bool(ph.p["use_sabotage"]) and u.ap >= 2.0 and not u.pinned and u.has_active_step(&"eng"):
		if _try_sabotage_road(ph, u):
			return true
	# 7) 作战：攻击或机动占位
	if u.ap >= 2.0 and _try_attack(ph, u, float(ph.p["min_attack"])):
		return true
	if not u.pinned and u.ap >= 1.0 and _engage_move(ph, u):
		return true
	return false


static func _try_grab_nearby_straggler(ph: Phase, u: UnitState) -> bool:
	var state: BattleState = ph.state
	var reach: Dictionary = ph.sim.get_reachable(u.id)
	if reach.is_empty():
		return false
	var best_h: Vector2i = u.hex
	var best_s: float = -AIUtil.INF
	var keys: Array = reach.keys()
	keys.sort()
	for hv: Variant in keys:
		var h: Vector2i = hv
		if h == u.hex or not state.in_bounds(h) or state.unit_at(h) != null:
			continue
		var cost: float = float(reach[h])
		if cost > 2.5:
			continue  # 仅顺路吃附近溃军，不绕远
		var bonus: float = _straggler_bonus_at(state, h)
		if bonus <= 0.0:
			continue
		var s: float = bonus - cost * 0.8 - float(AIUtil.effective_cover(state, h)) * 0.3
		if s > best_s:
			best_s = s
			best_h = h
	if best_h == u.hex:
		return false
	return ph.run({"type": "move", "unit": u.id, "to": best_h})


static func _straggler_bonus_at(state: BattleState, hex: Vector2i) -> float:
	var bonus: float = 0.0
	for sid: StringName in state.stragglers.keys():
		var st: Dictionary = state.stragglers[sid]
		var sh: Vector2i = st.get("hex", Vector2i(-99, -99))
		if HexUtil.distance(hex, sh) <= 1:
			var fac: StringName = StringName(st.get("faction", &"enemy"))
			bonus += 5.5 if fac == &"enemy" else 4.0
	return bonus


static func _finish_unit(ph: Phase, u: UnitState) -> void:
	if u.ap < 2.0 or u.pinned:
		return
	if bool(ph.p["use_overwatch"]) and not u.overwatch and not u.is_dragging() and u.ammo >= 1:
		if AIUtil.has_legal_order(ph.sim, u.id, &"overwatch"):
			var enemies: Array[UnitState] = ph.state.active_units(&"enemy")
			if AIUtil.nearest_dist(u.hex, enemies) <= 6:
				if ph.run({"type": "overwatch", "unit": u.id}):
					return
	if bool(ph.p["use_entrench"]) and not u.entrenched and not u.is_dragging():
		if AIUtil.has_legal_order(ph.sim, u.id, &"entrench"):
			var enemies2: Array[UnitState] = ph.state.active_units(&"enemy")
			if AIUtil.nearest_dist(u.hex, enemies2) <= 5:
				if ph.run({"type": "entrench", "unit": u.id}):
					return
	if u.suppressed_steps() >= 1:
		ph.run({"type": "hold", "unit": u.id})


static func _try_sabotage_road(ph: Phase, u: UnitState) -> bool:
	var state: BattleState = ph.state
	var entry: Dictionary = AIUtil.legal_order_entry(ph.sim, u.id, &"sabotage_road")
	if entry.is_empty():
		return false
	var lead: int = _convoy_lead_index(ph)
	if lead < 0:
		return false
	var targets: Variant = entry.get("valid_targets", [])
	if not (targets is Array):
		return false
	for tv: Variant in targets:
		var rh: Vector2i = tv
		var ridx: int = state.convoy_route.find(rh)
		if ridx > lead and ridx <= lead + 4:
			return ph.run({"type": "sabotage_road", "unit": u.id, "hex": rh})
	return false


static func _wants_extract(ph: Phase, u: UnitState) -> bool:
	if u.is_dragging():
		if ph.state.extraction_open:
			return true
		return AIUtil.asset_kind(ph.state, u.dragging) == "type92_gun"
	if not ph.state.extraction_open:
		return false
	return _should_head_out(ph, u)


static func _rounds_to_extract(ph: Phase, u: UnitState) -> float:
	var d: float = AIUtil.field_value(ph.ext_field, u.hex)
	var per_round: float = maxf(1.0, u.effective_max_ap())
	return d / per_round


static func _should_head_out(ph: Phase, u: UnitState) -> bool:
	var state: BattleState = ph.state
	var r: int = state.current_round
	var need: float = _rounds_to_extract(ph, u)
	var gun_moving: bool = false
	for q: UnitState in state.active_units(&"player"):
		if q.is_dragging() and AIUtil.asset_kind(state, q.dragging) == "type92_gun":
			gun_moving = true
	if (state.extraction_open or gun_moving) and ph.style != &"reckless" and float(r) + need + 1.0 >= float(state.turn_limit):
		return true
	if not state.extraction_open:
		return false
	if _is_badly_hurt(u) and ph.style != &"reckless":
		return true
	match ph.style:
		&"careful":
			return true
		&"greedy":
			if r >= int(ph.p["linger_round"]):
				return true
			return state.map_assets(true).is_empty()
		_:
			if r >= int(ph.p["linger_round"]):
				return true
			return state.active_units(&"enemy").is_empty()


static func _is_badly_hurt(u: UnitState) -> bool:
	var tot: int = u.total_steps()
	return tot <= 1 or float(tot) <= 0.3 * float(maxi(1, u.start_steps))


static func _act_dragger(ph: Phase, u: UnitState) -> bool:
	var state: BattleState = ph.state
	if state.is_extraction_hex(u.hex):
		if not u.pinned and u.ap >= 2.0 and ph.run({"type": "extract", "unit": u.id}):
			return true
		if u.ap >= 2.0:
			return _try_attack(ph, u, 0.5)
		return false
	if u.pinned:
		return _try_attack(ph, u, 0.3) if u.ap >= 2.0 else false
	if u.ap >= 1.0 and _move_toward(ph, u, ph.ext_field, true):
		return true
	if u.ap >= 2.0:
		return _try_attack(ph, u, 0.3)
	return false


# ---------------- M2.5 步数制 UoC2 攻击评分 ----------------

static func _target_weight(ph: Phase, e: UnitState, attacker: UnitState = null) -> float:
	var state: BattleState = ph.state
	var w: float = 1.0
	match e.template:
		&"jp_truck_gun":
			w = 3.2
			var ridx: int = state.convoy_route.find(e.hex)
			if ridx >= 9:
				w = 5.5
		&"jp_truck_supply":
			w = float(ph.p["w_supply"])
		&"jp_sidecar":
			w = 1.5
		&"jp_escort_squad":
			w = 1.7
		&"jp_blockhouse":
			w = float(ph.p["w_blockhouse"])
			if attacker != null and attacker.has_active_step(&"eng"):
				w += 0.9  # 工兵对炮楼 +3 偏移
		&"jp_motor_squad":
			w = 1.4
	if e.intel_marked:
		w += 0.35
	for oid: Variant in state.objectives.keys():
		var obj: Dictionary = state.objectives[oid]
		if StringName(obj.get("type", &"")) == &"primary" and StringName(obj.get("state", &"")) == &"active" and StringName(obj.get("target", &"")) == e.id:
			w = maxf(w, 3.0)
			break
	for q: UnitState in state.active_units(&"player"):
		if q.is_dragging() and HexUtil.distance(q.hex, e.hex) <= 3:
			w += 0.9
			break
	return w


static func _attack_value(ph: Phase, u: UnitState, opt: Dictionary) -> Dictionary:
	var tgt: UnitState = ph.state.get_unit(opt["target_id"])
	if tgt == null or not tgt.is_active():
		return {"valid": false}
	var pv: AttackPreview = ph.sim.preview_attack(u.id, opt["order"], tgt.id)
	if not pv.valid:
		return {"valid": false}
	var s: Dictionary = AIUtil.summarize_preview(pv, tgt)
	var tw: float = _target_weight(ph, tgt, u)
	var v: float = tw * (float(s["e_kills"]) * 12.0 + float(s["e_supp"]) * 5.5)
	v += float(s["p_kill"]) * (10.0 + 2.5 * float(maxi(1, tgt.start_steps))) * tw
	if not tgt.pinned:
		v += float(s["p_pin"]) * 6.0
	if bool(s["shatter_risk"]):
		v += 14.0 * tw
	elif bool(s["retreat_likely"]):
		v += 3.5 * tw
	if bool(s["bugle_likely"]):
		v += 4.5
	if bool(s["will_break_overwatch"]):
		v += 6.5
	var ammo_cost: int = pv.ammo_cost
	var scarcity: float = 1.0 + (1.0 if u.ammo - ammo_cost <= 1 else 0.0)
	v -= float(ammo_cost) * float(ph.p["w_ammo"]) * scarcity
	var odef: Dictionary = ph.state.orders_table.get(String(opt["order"]), {})
	v -= float(odef.get("alert", 0)) * float(ph.p["w_alert"])
	# M2.8 双向反击代价：所有 1 格直接交火均计入反击风险；2 格远程或打钉死目标免反击加分
	var risk: float = float(s["counter_kills"]) * 11.5 + float(s["counter_supp"]) * 4.0
	if risk > 0.0:
		v -= risk * float(ph.p["w_own_loss"])
	elif bool(s["counter_exempt"]) and ph.style != &"reckless":
		v += 2.8
	if opt["order"] == &"melee":
		v += float(ph.p["melee_bias"])
	var ap: float = maxf(1.0, pv.ap_cost if pv.ap_cost > 0.0 else float(opt["ap"]))
	return {"valid": true, "value": v, "per_ap": v / ap}


static func _try_attack(ph: Phase, u: UnitState, min_per_ap: float) -> bool:
	var best: Dictionary = {}
	var best_v: float = -AIUtil.INF
	for opt: Dictionary in AIUtil.attack_options(ph.sim, u.id):
		if float(opt["ap"]) > u.ap + 1e-4:
			continue
		var r: Dictionary = _attack_value(ph, u, opt)
		if not bool(r.get("valid", false)):
			continue
		var v: float = float(r["per_ap"])
		if v > best_v:
			best_v = v
			best = opt
	if best.is_empty() or best_v < min_per_ap:
		return false
	return ph.run({"type": "attack", "unit": u.id, "order": best["order"], "target": best["target_id"]})


# ---------------- 移动（6 AP 多段组合 + 朝向侧翼 + 溃军顺路） ----------------

static func _move_toward(ph: Phase, u: UnitState, field: Dictionary, careful_of_danger: bool) -> bool:
	var reach: Dictionary = ph.sim.get_reachable(u.id)
	if reach.is_empty():
		return false
	var enemies: Array[UnitState] = ph.state.active_units(&"enemy")
	var cur: float = AIUtil.field_value(field, u.hex)
	var best_h: Vector2i = u.hex
	var best_s: float = -AIUtil.INF
	var keys: Array = reach.keys()
	keys.sort()
	for hv: Variant in keys:
		var h: Vector2i = hv
		if h == u.hex or ph.state.unit_at(h) != null or not ph.state.in_bounds(h):
			continue
		var fv: float = AIUtil.field_value(field, h)
		if fv >= cur:
			continue
		var s: float = (cur - fv) * 2.0 - float(AIUtil.effective_cover(ph.state, h)) * 0.35
		s += _straggler_bonus_at(ph.state, h) * 0.3
		if careful_of_danger:
			s -= AIUtil.threat_at(ph.state, h, enemies) * float(ph.p["w_danger"]) * 0.6
		if s > best_s:
			best_s = s
			best_h = h
	if best_h == u.hex:
		return false
	return ph.run({"type": "move", "unit": u.id, "to": best_h})


static func _focus_enemy(ph: Phase, u: UnitState) -> UnitState:
	var best: UnitState = null
	var best_s: float = -AIUtil.INF
	for e: UnitState in ph.state.active_units(&"enemy"):
		var s: float = _target_weight(ph, e, u) * 3.0 - float(HexUtil.distance(u.hex, e.hex)) * 0.6
		if e.has_tag(&"static") and not u.has_active_step(&"eng"):
			s -= 2.0 if ph.style != &"reckless" else 0.0
		if s > best_s:
			best_s = s
			best = e
	return best


static func _position_score(ph: Phase, u: UnitState, h: Vector2i, focus: UnitState, ap_after: float, dragger: UnitState) -> float:
	var state: BattleState = ph.state
	var enemies: Array[UnitState] = state.active_units(&"enemy")
	var s: float = -float(AIUtil.effective_cover(state, h)) * float(ph.p["w_cover"])
	s -= AIUtil.threat_at(state, h, enemies) * float(ph.p["w_danger"])
	if bool(ph.p["chase_stragglers"]):
		s += _straggler_bonus_at(state, h) * 0.6
	var best_att: float = 0.0
	if ap_after >= 2.0 and u.ammo > 0:
		var order: StringName = &"feint"
		if not u.has_fired and state.is_concealing(h) and ap_after >= 3.0 and u.orders.has(&"ambush"):
			order = &"ambush"
		elif ap_after >= 3.0:
			if u.orders.has(&"grenadier") and u.has_active_step(&"mortar"):
				order = &"grenadier"
			elif u.orders.has(&"mg_suppress") and u.has_active_step(&"mg"):
				order = &"mg_suppress"
			elif u.orders.has(&"volley"):
				order = &"volley"
		if u.orders.has(order):
			for e: UnitState in enemies:
				var est: Dictionary = AIUtil.estimate_attack(state, u, h, e, order)
				if not bool(est.get("valid", false)):
					continue
				if order != &"grenadier" and not AIUtil.estimate_los(state, h, e.hex):
					continue
				best_att = maxf(best_att, _target_weight(ph, e, u) * (float(est["e_kills"]) * 5.0 + float(est["e_supp"]) * 2.5))
	s += best_att
	if focus != null:
		var d: int = HexUtil.distance(h, focus.hex)
		s -= float(d) * 0.5
		if focus.has_facing and d <= 2:
			s += float(HexUtil.flank_shift(focus.hex, focus.facing, h)) * 0.75
		var is_ranged: bool = u.has_active_step(&"mg") or u.has_active_step(&"mortar")
		if is_ranged and d == 2 and not focus.pinned and ph.style != &"reckless":
			s += 2.5  # 保持 2 格无伤远程压制距离
		if d == 1:
			if is_ranged and not focus.pinned and ph.style != &"reckless":
				s -= 1.5
			var mates: int = 0
			for q: UnitState in state.active_units(&"player"):
				if q.id != u.id and HexUtil.distance(q.hex, focus.hex) == 1:
					mates += 1
			s += 0.65 * float(mini(mates, 2)) + float(ph.p["melee_bias"]) * 0.5
	if dragger != null and dragger.id != u.id:
		var dd: int = HexUtil.distance(h, dragger.hex)
		s -= float(maxi(0, dd - 2)) * 0.7
	return s


static func _engage_move(ph: Phase, u: UnitState) -> bool:
	var reach: Dictionary = ph.sim.get_reachable(u.id)
	if reach.is_empty():
		return false
	var focus: UnitState = _focus_enemy(ph, u)
	var dragger: UnitState = null
	for q: UnitState in ph.state.active_units(&"player"):
		if q.is_dragging():
			dragger = q
	var cur_s: float = _position_score(ph, u, u.hex, focus, u.ap, dragger)
	var best_h: Vector2i = u.hex
	var best_s: float = -AIUtil.INF
	var keys: Array = reach.keys()
	keys.sort()
	for hv: Variant in keys:
		var h: Vector2i = hv
		if h == u.hex or ph.state.unit_at(h) != null or not ph.state.in_bounds(h):
			continue
		var cost: float = float(reach[h])
		var ap_after: float = maxf(0.0, u.ap - cost)
		var s: float = _position_score(ph, u, h, focus, ap_after, dragger)
		if s > best_s:
			best_s = s
			best_h = h
	if best_h == u.hex or best_s < cur_s + 0.35:
		return false
	return ph.run({"type": "move", "unit": u.id, "to": best_h})
