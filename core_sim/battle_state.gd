class_name BattleState
extends RefCounted
## 战斗全局状态。表现层/AI 只读；修改一律经 BattleSim 公共 API。
## 坐标一律 axial Vector2i(q, r)。

var level_id: String = ""
var level_name: String = ""
var width: int = 14
var height: int = 10
var terrain: Dictionary = {}          # Vector2i -> String 地形 code
var elevation: Dictionary = {}        # Vector2i -> int（仅存覆盖值；默认取地形表 elevation）
var wrecks: Dictionary = {}           # Vector2i -> bool（车辆残骸堵路兼 -1 掩护）
var terrain_table: Dictionary = {}    # code -> {name, move_cost, road_cost, cover, blocks_los, concealment, elevation, passable, destroyed_to}
var orders_table: Dictionary = {}     # order id -> {...}
var bands_table: Array[Dictionary] = []
var unit_templates: Dictionary = {}   # template id -> {...}

var units: Dictionary = {}            # StringName -> UnitState
var unit_order: Array[StringName] = []
## 资产/战利品：StringName -> {id, kind, name, hex:Vector2i, heavy:bool, carried_by:StringName, status:&"map"/&"carried"/&"extracted"/&"lost"}
var assets: Dictionary = {}

var deploy_hexes: Array[Vector2i] = []
var extraction_hexes: Array[Vector2i] = []
var extraction_open: bool = false
var convoy_route: Array[Vector2i] = []
var convoy_alerted: bool = false
var convoy_speed: int = 3            # 未惊动时车队每敌方阶段沿路格数（AI 使用）

var current_round: int = 1
var turn_limit: int = 14
var phase: StringName = &"player"     # &"player" / &"enemy" / &"end" / &"over"
var alert: int = 0
var alert_peak: int = 0
## {base_round, warn_ahead, thresholds:Array[int], entry:Array[Vector2i], composition:Array[String],
##  arrive_round, min_round, min_warn, thresholds_crossed, warned, warn_round, arrived}
var reinforcement: Dictionary = {}
## StringName -> {id, label, type(&"primary"/&"secondary"), state(&"active"/&"completed"/&"failed"), count}
var objectives: Dictionary = {}

var over: bool = false
var result: StringName = &""          # &"victory" / &"partial" / &"defeat"
var assets_extracted: Array[Dictionary] = []  # [{asset, kind, name, by}]
var loot_collected: Array[String] = []        # 已撤出的轻型战利品 + 掉落装备

## M2.5 溃军与俘虏情报系统
var stragglers: Dictionary = {}               # StringName -> {id, faction, hex:Vector2i, steps:int, source_unit:StringName}
var pows_captured: int = 0
var stragglers_rallied: int = 0
var intel_reveals: Array[Dictionary] = []     # [{source, round, kind, target_units, hexes, summary}]
## M3.2 土造地雷（Vector2i -> {kind, faction, kills, suppressions, vehicle_bonus_kills, burns_sorghum}）与缺粮状态
var mines: Dictionary = {}
var starving: bool = false
## M4.3 团部一次性消耗战术卡（剩余可用卡 + 已消耗卡记录）与 M4.5 每回合团部指挥点（HQ CP）
var tactical_cards: Array[String] = []
var cards_used: Array[String] = []
var hq_cp: int = 1
var hq_cp_max: int = 1


# ---------------- 地图查询 ----------------

func in_bounds(hex: Vector2i) -> bool:
	var o: Vector2i = HexUtil.axial_to_offset(hex)
	return o.x >= 0 and o.x < width and o.y >= 0 and o.y < height


func all_hexes() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for row: int in range(height):
		for col: int in range(width):
			out.append(HexUtil.offset_to_axial(Vector2i(col, row)))
	return out


func terrain_at(hex: Vector2i) -> String:
	return String(terrain.get(hex, ""))


func terrain_info(hex: Vector2i) -> Dictionary:
	return terrain_table.get(terrain_at(hex), {})


func terrain_name(hex: Vector2i) -> String:
	return String(terrain_info(hex).get("name", terrain_at(hex)))


func elevation_at(hex: Vector2i) -> int:
	if elevation.has(hex):
		return int(elevation[hex])
	return int(terrain_info(hex).get("elevation", 0))


func cover_at(hex: Vector2i) -> int:
	return int(terrain_info(hex).get("cover", 0))


func blocks_los(hex: Vector2i) -> bool:
	return bool(terrain_info(hex).get("blocks_los", false))


func is_concealing(hex: Vector2i) -> bool:
	return bool(terrain_info(hex).get("concealment", false))


func is_road(hex: Vector2i) -> bool:
	return bool(terrain_info(hex).get("road", false))


func is_gully(hex: Vector2i) -> bool:
	return terrain_at(hex) == "G"


func has_wreck(hex: Vector2i) -> bool:
	return bool(wrecks.get(hex, false))


func is_vehicle_blocked(hex: Vector2i) -> bool:
	return not is_passable(hex) or terrain_at(hex) == "R_BROKEN" or has_wreck(hex)


## 地形本身是否可进入（不考虑单位占据）
func is_passable(hex: Vector2i) -> bool:
	if not in_bounds(hex) or not terrain.has(hex):
		return false
	return bool(terrain_info(hex).get("passable", true))


func is_extraction_hex(hex: Vector2i) -> bool:
	return extraction_hexes.has(hex)


# ---------------- 单位查询 ----------------

func get_unit(id: StringName) -> UnitState:
	return units.get(id, null)


func unit_at(hex: Vector2i) -> UnitState:
	for id: StringName in unit_order:
		var u: UnitState = units[id]
		if u.is_active() and u.hex == hex:
			return u
	return null


func active_units(faction: StringName) -> Array[UnitState]:
	var out: Array[UnitState] = []
	for id: StringName in unit_order:
		var u: UnitState = units[id]
		if u.is_active() and u.faction == faction:
			out.append(u)
	return out


static func opposing(faction: StringName) -> StringName:
	return &"enemy" if faction == &"player" else &"player"


## 对 faction 而言的敌方 ZOC 格集合（Vector2i -> true）
func zoc_hexes_against(faction: StringName) -> Dictionary:
	var out: Dictionary = {}
	for u: UnitState in active_units(opposing(faction)):
		if not u.exerts_zoc:
			continue
		for n: Vector2i in HexUtil.neighbors(u.hex):
			out[n] = true
	return out


func is_in_enemy_zoc(faction: StringName, hex: Vector2i) -> bool:
	for u: UnitState in active_units(opposing(faction)):
		if u.exerts_zoc and HexUtil.distance(u.hex, hex) == 1:
			return true
	return false


# ---------------- 资产查询 ----------------

func get_asset(id: StringName) -> Dictionary:
	return assets.get(id, {})


func assets_at(hex: Vector2i) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in assets.keys():
		var a: Dictionary = assets[id]
		if StringName(a.get("status", &"map")) in [&"map", &"carried"] and a.get("hex") == hex:
			out.append(id)
	return out


func map_assets(heavy_only: bool = false) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in assets.keys():
		var a: Dictionary = assets[id]
		if StringName(a.get("status", &"map")) == &"map" and (not heavy_only or bool(a.get("heavy", false))):
			out.append(id)
	return out


func objective_state(id: StringName) -> StringName:
	if not objectives.has(id):
		return &""
	return StringName(objectives[id].get("state", &"active"))


func next_reinforcement_round() -> int:
	if bool(reinforcement.get("arrived", false)):
		return -1
	return int(reinforcement.get("arrive_round", -1))


func stragglers_at(hex: Vector2i) -> Array[StringName]:
	var out: Array[StringName] = []
	for sid: StringName in stragglers.keys():
		if stragglers[sid].get("hex") == hex:
			out.append(sid)
	return out


func stragglers_near(hex: Vector2i, max_dist: int = 1) -> Array[StringName]:
	var out: Array[StringName] = []
	for sid: StringName in stragglers.keys():
		if HexUtil.distance(stragglers[sid].get("hex", Vector2i.ZERO), hex) <= max_dist:
			out.append(sid)
	return out
