class_name Pathfinder
extends RefCounted
## 移动寻路（Dijkstra，含 ZOC）。规格 §3.3：
## - 地形消耗；公路→公路 用 road_move_cost（0.5）；不可通行地形/图外/敌占格不可进入；
## - 友军格可穿过不可停留；
## - 进入敌 ZOC 格必须停下；起点在敌 ZOC 时，不能直接移入另一个敌 ZOC 格；
## - road_only 单位只能走公路；immobile 单位不可移动。


## 返回 {"cost": {Vector2i: float}, "prev": {Vector2i: Vector2i}}；cost 只含可停留的终点（不含起点）
static func search(state: BattleState, unit: UnitState, mp_override: float = -1.0) -> Dictionary:
	var result_cost: Dictionary = {}
	var prev: Dictionary = {}
	if unit.immobile:
		return {"cost": result_cost, "prev": prev}
	var mp: float = unit.effective_mp() if mp_override < 0.0 else mp_override
	var zoc: Dictionary = state.zoc_hexes_against(unit.faction)
	var enemy_faction: StringName = BattleState.opposing(unit.faction)
	var occupied: Dictionary = {}  # Vector2i -> faction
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
		# 取最小代价（地图很小，线性扫描即可；平局按坐标稳定排序保证确定性）
		var bi: int = 0
		for i: int in range(1, open.size()):
			var ci: float = best[open[i]]
			var cb: float = best[open[bi]]
			if ci < cb - 1e-9 or (absf(ci - cb) <= 1e-9 and _less(open[i], open[bi])):
				bi = i
		var cur: Vector2i = open[bi]
		open.remove_at(bi)
		if closed.has(cur):
			continue
		closed[cur] = true
		if cur != start and zoc.has(cur):
			continue  # 进入 ZOC 必须停下
		var cur_cost: float = best[cur]
		for n: Vector2i in HexUtil.neighbors(cur):
			if closed.has(n):
				continue
			if not state.is_passable(n):
				continue
			if unit.road_only and not state.is_road(n):
				continue
			if occupied.get(n, &"") == enemy_faction:
				continue
			if cur == start and start_in_zoc and zoc.has(n):
				continue
			var step: float = step_cost(state, cur, n)
			var nc: float = cur_cost + step
			if nc > mp + 1e-6:
				continue
			if not best.has(n) or nc < float(best[n]) - 1e-9:
				best[n] = nc
				prev[n] = cur
				open.append(n)
	for h: Variant in best.keys():
		var hv: Vector2i = h
		if hv == start or occupied.has(hv):
			continue
		result_cost[hv] = best[hv]
	return {"cost": result_cost, "prev": prev}


static func step_cost(state: BattleState, from: Vector2i, to: Vector2i) -> float:
	var info: Dictionary = state.terrain_info(to)
	if state.is_road(from) and state.is_road(to):
		return float(info.get("road_move_cost", info.get("move_cost", 1.0)))
	return float(info.get("move_cost", 1.0))


static func reachable(state: BattleState, unit: UnitState) -> Dictionary:
	return search(state, unit)["cost"]


## 从 search 结果重建路径（含起点与终点）；不可达返回空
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
