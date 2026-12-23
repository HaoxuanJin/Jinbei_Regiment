class_name AIUtil
extends RefCounted
## EnemyAI / PlayerBot 共用的纯逻辑工具（M2.5：UoC2 圆点步数制 + 6 AP 统一池 + 纯 UoC2 有效兵力比）。
## 只读 BattleState；所有行动经 BattleSim.execute。不读取 SimRng（不偷看未来骰子）。

const INF: float = 1.0e9
const LOG_1_5: float = 0.4054651081081644


## 命令是否被接受（非 command_rejected）
static func accepted(events: Array[Dictionary]) -> bool:
	for e: Dictionary in events:
		if String(e.get("type", "")) == "command_rejected":
			return false
	return true


static func reject_reason(events: Array[Dictionary]) -> String:
	for e: Dictionary in events:
		if String(e.get("type", "")) == "command_rejected":
			return str(e.get("reason", ""))
	return ""


# ---------------- 地形 / 6 AP 移动代价 ----------------

static func _tinfo(state: BattleState, hex: Vector2i) -> Dictionary:
	return state.terrain_info(hex)


static func is_road_hex(state: BattleState, hex: Vector2i) -> bool:
	return state.terrain_at(hex) == "R"


static func is_gully_hex(state: BattleState, hex: Vector2i) -> bool:
	return state.terrain_at(hex) == "G"


## 进入 to 的 AP 代价（from 为相邻格）。沿公路 0.5、步兵沿暗沟 1.0、残骸格步兵 +0.5/车辆禁入。
static func step_cost(state: BattleState, from: Vector2i, to: Vector2i, is_vehicle: bool = false) -> float:
	if not state.is_passable(to):
		return INF
	if is_vehicle and state.is_vehicle_blocked(to):
		return INF
	var info: Dictionary = _tinfo(state, to)
	var c: float = float(info.get("move_cost", 1.0))
	if is_road_hex(state, from) and is_road_hex(state, to):
		c = float(info.get("road_move_cost", info.get("road_cost", 0.5)))
	elif not is_vehicle and is_gully_hex(state, from) and is_gully_hex(state, to):
		c = float(info.get("gully_move_cost", 1.0))
	if not is_vehicle and state.has_wreck(to):
		c += 0.5
	return c


## 有效掩护值（地形掩护 + 残骸 -1）
static func effective_cover(state: BattleState, hex: Vector2i) -> int:
	return state.cover_at(hex) + (-1 if state.has_wreck(hex) else 0)


## 以 goals 为源的 Dijkstra 距离场（AP 代价，忽略单位与 ZOC）。返回 Vector2i -> float。
static func distance_field(state: BattleState, goals: Array[Vector2i], road_only: bool = false, is_vehicle: bool = false) -> Dictionary:
	var dist: Dictionary = {}
	var open: Array[Vector2i] = []
	for g: Vector2i in goals:
		if state.in_bounds(g):
			dist[g] = 0.0
			open.append(g)
	var closed: Dictionary = {}
	while not open.is_empty():
		var best_i: int = 0
		var best_d: float = float(dist[open[0]])
		for i: int in range(1, open.size()):
			var d: float = float(dist[open[i]])
			if d < best_d:
				best_d = d
				best_i = i
		var cur: Vector2i = open[best_i]
		open.remove_at(best_i)
		if closed.has(cur):
			continue
		closed[cur] = true
		for n: Vector2i in HexUtil.neighbors(cur):
			if not state.in_bounds(n) or closed.has(n):
				continue
			if road_only and not is_road_hex(state, n):
				continue
			if is_vehicle and state.is_vehicle_blocked(n):
				continue
			var sc: float = step_cost(state, n, cur, is_vehicle)
			if sc >= INF or not state.is_passable(n):
				continue
			var nd: float = best_d + sc
			if nd < float(dist.get(n, INF)):
				dist[n] = nd
				open.append(n)
	return dist


static func field_value(field: Dictionary, hex: Vector2i) -> float:
	return float(field.get(hex, INF))


# ---------------- 视线（本地估计；真实判定以 sim 为准） ----------------

static func has_los(sim: BattleSim, a: Vector2i, b: Vector2i) -> bool:
	if sim.has_method("has_los"):
		return bool(sim.call("has_los", a, b))
	return estimate_los(sim.get_state(), a, b)


static func estimate_los(state: BattleState, a: Vector2i, b: Vector2i) -> bool:
	if a == b:
		return true
	var high: bool = state.elevation_at(a) >= 1 or state.elevation_at(b) >= 1
	for line_v: Variant in HexUtil.line_both(a, b):
		var line: Array[Vector2i] = line_v
		for i: int in range(1, line.size() - 1):
			var h: Vector2i = line[i]
			if not state.blocks_los(h):
				continue
			var code: String = state.terrain_at(h)
			if high and (code == "S" or code == "V"):
				continue
			return false
	return true


# ---------------- M2.5 圆点步数 UoC2 战果汇总与移动预估 ----------------

## 从 M2.5 AttackPreview 汇总：期望消灭步数、期望压制步数、歼灭倾向、钉死倾向、击退/围歼/冲锋号/破警戒/反击
static func summarize_preview(p: AttackPreview, target: UnitState) -> Dictionary:
	var tot: int = maxi(1, target.total_steps())
	var act: int = target.active_steps()
	var e_kills: float = minf(float(p.expected_kills), float(tot))
	var e_supp: float = minf(float(p.expected_suppressions), float(maxi(0, act - p.expected_kills)))
	var p_kill: float = 0.0
	if p.expected_kills_min >= tot:
		p_kill = 1.0
	elif p.expected_kills >= tot:
		p_kill = 0.7
	elif p.expected_kills_max >= tot:
		p_kill = 0.3
	var p_pin: float = 1.0 if (not target.pinned and act > 0 and p.expected_kills + p.expected_suppressions >= act) else 0.0
	return {
		"e_kills": e_kills,
		"e_supp": e_supp,
		"p_kill": p_kill,
		"p_pin": p_pin,
		"retreat_likely": p.retreat_likely,
		"shatter_risk": p.shatter_risk,
		"bugle_likely": p.bugle_likely,
		"will_break_overwatch": p.will_break_overwatch,
		"counter_kills": float(p.expected_counter_kills),
		"counter_supp": float(p.expected_counter_suppressions),
		"counter_exempt": p.counter_exempt_reason != "",
		"net_odds": p.net_odds,
	}


## 在假想位置 from_hex 用 order 攻击 target 的 M2.8 UoC2 近似步数期望（用于移动规划；真实攻击用 preview_attack）
static func estimate_attack(state: BattleState, attacker: UnitState, from_hex: Vector2i, target: UnitState, order: StringName) -> Dictionary:
	var odef: Dictionary = state.orders_table.get(String(order), state.orders_table.get(order, {}))
	var rng: int = int(odef.get("range", 1))
	var dist: int = HexUtil.distance(from_hex, target.hex)
	if dist > rng or dist == 0:
		return {"valid": false, "e_kills": 0.0, "e_supp": 0.0, "net_odds": -5.0}
	var atk_mult: float = float(odef.get("attack_mult", 1.0))
	var atk_eff: float = attacker.effective_strength() * atk_mult
	var def_eff: float = target.effective_strength() * maxf(0.1, target.def_mult)
	var base_odds: float = clampf(log(maxf(0.1, atk_eff) / maxf(0.1, def_eff)) / LOG_1_5, -4.0, 4.0)
	var shifts: int = 0
	if not bool(odef.get("ignores_cover", false)):
		shifts += effective_cover(state, target.hex)
		if target.entrenched:
			shifts -= 1
	elif target.has_tag(&"blockhouse"):
		shifts -= 1
	if target.has_tag(&"blockhouse") and attacker.has_active_step(&"eng"):
		shifts += 3
	if target.intel_marked:
		shifts += 1
	if state.elevation_at(from_hex) > state.elevation_at(target.hex) and state.elevation_at(from_hex) >= 1:
		shifts += 1
	if attacker.faction == &"enemy":
		shifts += 1
	if attacker.is_dragging():
		shifts -= 1
	if attacker.veterancy >= 2:
		shifts += 1
	if rng > 1 and float(dist) > float(rng) / 2.0:
		shifts -= 1
	if attacker.faction == &"player" and not attacker.has_fired and state.is_concealing(from_hex):
		shifts += 2
	if target.has_facing:
		shifts += HexUtil.flank_shift(target.hex, target.facing, from_hex)
	if order == &"melee" and attacker.has_active_step(&"sword"):
		shifts += 2
	var flank: int = 0
	for u: UnitState in state.active_units(attacker.faction):
		if u.id != attacker.id and HexUtil.distance(u.hex, target.hex) == 1:
			flank += 1
	shifts += mini(flank, 2)
	var net_odds: float = clampf(base_odds + float(shifts) * 0.55, -5.0, 6.0)
	var dmg_scale: float = float(odef.get("damage_scale", 1.0))
	var supp_scale: float = float(odef.get("supp_scale", 1.0))
	var e_kills: float = clampf((0.45 + 0.35 * net_odds) * dmg_scale, 0.0, float(target.total_steps()))
	var e_supp: float = clampf((0.9 + 0.3 * net_odds) * supp_scale, 0.0, float(target.active_steps()))
	return {"valid": true, "e_kills": e_kills, "e_supp": e_supp, "net_odds": net_odds, "shifts": shifts}


# ---------------- 命令/目标辅助 ----------------

## 从 get_legal_orders 取出攻击条目：[{order, ap: float, ammo: int, target_id: StringName}]
static func attack_options(sim: BattleSim, unit_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for o: Dictionary in sim.get_legal_orders(unit_id):
		var ids: Variant = o.get("target_ids", null)
		if not (ids is Array) or (ids as Array).is_empty():
			continue
		for t: Variant in ids:
			out.append({
				"order": StringName(str(o.get("order", ""))),
				"ap": float(o.get("ap", 2.0)),
				"ammo": int(o.get("ammo", 0)),
				"target_id": StringName(str(t)),
			})
	return out


static func legal_order_entry(sim: BattleSim, unit_id: StringName, order: StringName) -> Dictionary:
	for o: Dictionary in sim.get_legal_orders(unit_id):
		if StringName(str(o.get("order", ""))) == order:
			return o
	return {}


static func has_legal_order(sim: BattleSim, unit_id: StringName, order: StringName) -> bool:
	return not legal_order_entry(sim, unit_id, order).is_empty()


static func nearest_dist(hex: Vector2i, units: Array[UnitState]) -> int:
	var best: int = 999
	for u: UnitState in units:
		best = mini(best, HexUtil.distance(hex, u.hex))
	return best


## hex 上的可视/可射击威胁：M2.8 常规射程 1、机枪/迫击炮射程 2，警戒伏击单位额外加成
static func threat_at(state: BattleState, hex: Vector2i, shooters: Array[UnitState], max_range: int = 1) -> float:
	var t: float = 0.0
	for u: UnitState in shooters:
		var d: int = HexUtil.distance(u.hex, hex)
		var r: int = max_range
		var has_mortar: bool = u.has_active_step(&"mortar")
		if u.has_active_step(&"mg") or has_mortar:
			r = 2
		if d <= r and d > 0 and (has_mortar or estimate_los(state, u.hex, hex)):
			var w: float = 1.0 if d > 1 else 1.35
			if u.overwatch and (not u.has_facing or HexUtil.in_front_arc(u.hex, u.facing, hex)):
				w *= 1.5
			t += u.effective_strength() * w
	return t


## 拖拽单位当前携带的资产 kind
static func asset_kind(state: BattleState, asset_id: StringName) -> String:
	return str(state.get_asset(asset_id).get("kind", ""))
