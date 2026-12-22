class_name AIUtil
extends RefCounted
## EnemyAI / PlayerBot 共用的纯逻辑工具：距离场、视线估计、命中期望估计、命令结果判断。
## 只读 BattleState；所有行动经 BattleSim.execute。不读取 SimRng（不偷看未来骰子）。

const INF: float = 1.0e9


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


# ---------------- 地形 / 移动代价 ----------------

static func _tinfo(state: BattleState, hex: Vector2i) -> Dictionary:
	return state.terrain_info(hex)


static func is_road_hex(state: BattleState, hex: Vector2i) -> bool:
	return state.terrain_at(hex) == "R"


## 进入 to 的代价（from 为相邻格）。沿路（两格都是公路）用 road cost。
static func step_cost(state: BattleState, from: Vector2i, to: Vector2i) -> float:
	if not state.is_passable(to):
		return INF
	var info: Dictionary = _tinfo(state, to)
	var c: float = float(info.get("move_cost", 1.0))
	if is_road_hex(state, from) and is_road_hex(state, to):
		c = float(info.get("road_move_cost", info.get("road_cost", c)))
	return c


## 以 goals 为源的 Dijkstra 距离场（地形代价，忽略单位与 ZOC）。返回 Vector2i -> float。
## road_only=true 时只走公路格（车辆）。
static func distance_field(state: BattleState, goals: Array[Vector2i], road_only: bool = false) -> Dictionary:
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
			# 反向代价：从 n 走到 cur 的代价 = 进入 cur 的代价
			var sc: float = step_cost(state, n, cur)
			if sc >= INF or not state.is_passable(n):
				continue
			var nd: float = best_d + sc
			if nd < float(dist.get(n, INF)):
				dist[n] = nd
				open.append(n)
	return dist


static func field_value(field: Dictionary, hex: Vector2i) -> float:
	return float(field.get(hex, INF))


# ---------------- 视线（规格 §3.5 的本地估计；真实判定以 sim 为准） ----------------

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


# ---------------- 期望估计 ----------------

## 2d6 点数分布（36 种组合计数）
static func dice_counts() -> Dictionary:
	var out: Dictionary = {}
	for d1: int in range(1, 7):
		for d2: int in range(1, 7):
			var s: int = d1 + d2
			out[s] = int(out.get(s, 0)) + 1
	return out


## 从 AttackPreview 汇总：期望伤害、期望压制、击毁概率、钉死概率
static func summarize_preview(p: AttackPreview, target: UnitState) -> Dictionary:
	var e_dmg: float = 0.0
	var e_supp: float = 0.0
	var p_kill: float = 0.0
	var p_pin: float = 0.0
	var p_crit: float = 0.0
	var p_hit: float = 0.0
	for b: Dictionary in p.bands:
		var pr: float = float(b.get("probability", 0.0))
		var dmg: float = float(b.get("damage", 0))
		var sup: float = float(b.get("suppression", 0))
		e_dmg += pr * minf(dmg, float(target.strength))
		e_supp += pr * minf(sup, maxf(0.0, 10.0 - float(target.suppression)))
		if dmg >= float(target.strength) and dmg > 0.0:
			p_kill += pr
		if float(target.suppression) + sup >= 10.0:
			p_pin += pr
		if dmg > 0.0:
			p_hit += pr
		if StringName(str(b.get("band", ""))) == &"critical":
			p_crit += pr
	return {"e_dmg": e_dmg, "e_supp": e_supp, "p_kill": p_kill, "p_pin": p_pin, "p_crit": p_crit, "p_hit": p_hit}


## 在假想位置 from_hex 用 order 攻击 target 的近似期望伤害（用于移动规划；真实攻击用 preview_attack）
static func estimate_attack(state: BattleState, attacker: UnitState, from_hex: Vector2i, target: UnitState, order: StringName) -> Dictionary:
	var odef: Dictionary = state.orders_table.get(String(order), state.orders_table.get(order, {}))
	var rng: int = int(odef.get("range", 3))
	var dist: int = HexUtil.distance(from_hex, target.hex)
	if dist > rng or dist == 0:
		return {"valid": false, "e_dmg": 0.0, "e_supp": 0.0, "p_hit": 0.0}
	var mod: int = 0
	if not bool(odef.get("ignores_cover", false)):
		mod += state.cover_at(target.hex)
	if state.elevation_at(from_hex) > state.elevation_at(target.hex) and state.elevation_at(from_hex) >= 1:
		mod += 1
	if attacker.faction == &"enemy":
		mod += 1
	if attacker.suppression >= 5:
		mod -= 1
	if attacker.is_dragging():
		mod -= 1
	if attacker.veterancy >= 2:
		mod += 1
	if float(dist) > float(rng) / 2.0:
		mod -= 1
	if attacker.faction == &"player" and not attacker.has_fired:
		mod += 2
	var flank: int = 0
	for u: UnitState in state.active_units(attacker.faction):
		if u.id != attacker.id and HexUtil.distance(u.hex, target.hex) == 1:
			flank += 1
	mod += mini(flank, 2)
	var dmg_scale: float = float(odef.get("damage_scale", 1.0))
	var supp_scale: float = float(odef.get("supp_scale", 1.0))
	var supp_add: float = float(odef.get("supp_add", 0))
	var counts: Dictionary = dice_counts()
	var fp: float = float(attacker.firepower())
	var e_dmg: float = 0.0
	var e_supp: float = 0.0
	var p_hit: float = 0.0
	for s: int in counts.keys():
		var pr: float = float(counts[s]) / 36.0
		var band: Dictionary = band_for_total(state, s, s + mod)
		var mult: float = float(band.get("damage_mult", 0.0))
		var sup: float = float(band.get("supp", 0))
		var dmg: float = roundf(mult * dmg_scale * fp)
		e_dmg += pr * minf(dmg, float(target.strength))
		if mult > 0.0 or sup > 0.0:
			e_supp += pr * (sup * supp_scale + supp_add)
		if mult > 0.0:
			p_hit += pr
	return {"valid": true, "e_dmg": e_dmg, "e_supp": e_supp, "p_hit": p_hit, "modifier": mod}


static func band_for_total(state: BattleState, natural: int, total: int) -> Dictionary:
	var bands: Array[Dictionary] = state.bands_table
	if bands.is_empty():
		return {}
	if natural >= 12:
		return bands[bands.size() - 1]
	if natural <= 2:
		return bands[0]
	var chosen: Dictionary = bands[0]
	for b: Dictionary in bands:
		if total >= int(b.get("min_total", -99)):
			chosen = b
	return chosen


# ---------------- 命令/目标辅助 ----------------

## 从 get_legal_orders 取出攻击条目：[{order, ap, ammo, target_id}]
static func attack_options(sim: BattleSim, unit_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for o: Dictionary in sim.get_legal_orders(unit_id):
		var ids: Variant = o.get("target_ids", null)
		if not (ids is Array) or (ids as Array).is_empty():
			continue
		for t: Variant in ids:
			out.append({"order": StringName(str(o.get("order", ""))), "ap": int(o.get("ap", 1)), "ammo": int(o.get("ammo", 0)), "target_id": StringName(str(t))})
	return out


static func has_legal_order(sim: BattleSim, unit_id: StringName, order: StringName) -> bool:
	for o: Dictionary in sim.get_legal_orders(unit_id):
		if StringName(str(o.get("order", ""))) == order:
			return true
	return false


static func nearest_dist(hex: Vector2i, units: Array[UnitState]) -> int:
	var best: int = 999
	for u: UnitState in units:
		best = mini(best, HexUtil.distance(hex, u.hex))
	return best


## hex 上的可视/可射击威胁：faction 方单位里能在射程(含 LOS 估计)打到 hex 的火力和
static func threat_at(state: BattleState, hex: Vector2i, shooters: Array[UnitState], max_range: int = 3) -> float:
	var t: float = 0.0
	for u: UnitState in shooters:
		var d: int = HexUtil.distance(u.hex, hex)
		var r: int = max_range
		if u.has_tag(&"mg"):
			r = 5
		if d <= r and d > 0 and estimate_los(state, u.hex, hex):
			var w: float = 1.0 if d > 1 else 1.5
			t += float(u.firepower()) * w
	return t


## 拖拽单位当前携带的资产 kind
static func asset_kind(state: BattleState, asset_id: StringName) -> String:
	return str(state.get_asset(asset_id).get("kind", ""))
