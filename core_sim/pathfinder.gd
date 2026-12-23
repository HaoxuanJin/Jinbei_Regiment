class_name Pathfinder
extends RefCounted
## M1.5 6 AP 统一池寻路（Dijkstra，含公路 0.5 / 暗沟 1.0 / 残骸堵车 / ZOC）。
## - 移动消耗按 AP 预算（unit.ap，或 budget_override）；
## - R→R 无残骸 = 0.5 AP；G→G = 1.0 AP；残骸格步兵 +0.5 AP、车辆不可入；R_BROKEN 车辆不可入、步兵 1.5 AP；
## - 进入敌 ZOC 必须停下（不清空剩余 AP）；起点在敌 ZOC 不能直接进入另一敌 ZOC；
## - 友军格可穿过不可停留；敌占格不可进入。


## 返回 {"cost": {Vector2i: float}, "prev": {Vector2i: Vector2i}}；cost 只含可停留终点（不含起点）
static func search(state: BattleState, unit: UnitState, budget_override: float = -1.0) -> Dictionary:
	var result_cost: Dictionary = {}
	var prev: Dictionary = {}
	if unit.immobile:
		return {"cost": result_cost, "prev": prev}
	var budget: float = unit.ap if budget_override < 0.0 else budget_override
	if budget <= 1e-6:
		return {"cost": result_cost, "prev": prev}
	var is_vehicle: bool = unit.has_tag(&"vehicle") or unit.road_only
	var zoc: Dictionary = state.zoc_hexes_against(unit.faction)
	var enemy_faction: StringName = BattleState.opposing(unit.faction)
	var occupied: Dictionary = {}
	for id: StringName in state.unit_order:
		var o: UnitState = state.units[id]
		if o.is_active() and o != unit:
			occupied[o.hex] = o.faction
	var start: Vector2i = unit.hex
	var start_in_zoc: bool = zoc.has(start)
	var best: Dictionary = {start: 0.0}
	var open: Array[Vector2i] = [start]
	var closed: Dictionary = {}
	while not open.is_empty():
		var bi: int = 0
		for i: int in range(1, open.size()):
			var ci: float = float(best[open[i]])
			var cb: float = float(best[open[bi]])
			if ci < cb - 1e-9 or (absf(ci - cb) <= 1e-9 and _less(open[i], open[bi])):
				bi = i
		var cur: Vector2i = open[bi]
		open.remove_at(bi)
		if closed.has(cur):
			continue
		closed[cur] = true
		if cur != start and zoc.has(cur):
			continue  # 进入 ZOC 必须停下
		var cur_cost: float = float(best[cur])
		for n: Vector2i in HexUtil.neighbors(cur):
			if closed.has(n):
				continue
			if not state.is_passable(n):
				continue
			if is_vehicle:
				if state.is_vehicle_blocked(n):
					continue
				if not bool(state.terrain_info(n).get("vehicle_passable", true)):
					continue
			if unit.road_only and not state.is_road(n):
				continue
			if occupied.get(n, &"") == enemy_faction:
				continue
			if cur == start and start_in_zoc and zoc.has(n):
				continue
			var step: float = step_cost(state, unit, cur, n)
			var nc: float = cur_cost + step
			if nc > budget + 1e-6:
				continue
			if not best.has(n) or nc < float(best[n]) - 1e-9:
				best[n] = nc
				prev[n] = cur
				open.append(n)
	for h: Variant in best.keys():
		var hv: Vector2i = h
		if hv == start or occupied.has(hv):
			continue
		result_cost[hv] = snappedf(float(best[hv]), 0.01)
	return {"cost": result_cost, "prev": prev}


static func step_cost(state: BattleState, unit: UnitState, from: Vector2i, to: Vector2i) -> float:
	var info: Dictionary = state.terrain_info(to)
	var base: float = float(info.get("move_cost", 1.0))
	if state.is_road(from) and state.is_road(to) and not state.has_wreck(to):
		base = float(info.get("road_move_cost", base))
	elif state.is_gully(from) and state.is_gully(to):
		base = float(info.get("gully_move_cost", 1.0))
	if state.has_wreck(to) and not unit.has_tag(&"vehicle"):
		base += 0.5
	return base


static func reachable(state: BattleState, unit: UnitState, budget_override: float = -1.0) -> Dictionary:
	return search(state, unit, budget_override)["cost"]


static func build_path(search_result: Dictionary, start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var cost: Dictionary = search_result["cost"]
	var prev: Dictionary = search_result["prev"]
	if not cost.has(goal):
		return out
	var cur: Vector2i = goal
	out.append(cur)
	var guard: int = 0
	while cur != start and guard < 512:
		cur = prev[cur]
		out.push_front(cur)
		guard += 1
	return out


static func _less(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y or (a.y == b.y and a.x < b.x)
