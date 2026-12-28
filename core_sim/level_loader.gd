class_name LevelLoader
extends RefCounted
## 读取 content 的关卡 JSON 与 data/*.json，组装成 BattleSim.create 可用的 level 字典。
## 返回的 level 额外带：terrain_table / unit_templates / orders_data / items_table（缺失时用 SimDefaults 兜底）。

const DATA_DIR: String = "res://data/"
const DEFAULT_LEVEL: String = "res://data/levels/l01_convoy_ambush.json"


static func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text: String = FileAccess.get_file_as_string(path)
	if text.is_empty():
		return null
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		push_error("LevelLoader: JSON 解析失败 %s: %s (行 %d)" % [path, json.get_error_message(), json.get_error_line()])
		return null
	return json.data


static func level_path_for_id(level_id: String) -> String:
	if level_id == "":
		return DEFAULT_LEVEL
	var p: String = "res://data/levels/%s.json" % level_id
	if FileAccess.file_exists(p):
		return p
	return DEFAULT_LEVEL


static func load_level(path: String = DEFAULT_LEVEL) -> Dictionary:
	var data: Variant = read_json(path)
	var level: Dictionary = data if data is Dictionary else SimDefaults.fixture_level()
	return with_data(level)


## 给 level 补齐数据表（已有的不覆盖）
static func with_data(level: Dictionary) -> Dictionary:
	var lv: Dictionary = level.duplicate(true)
	if not lv.has("terrain_table"):
		lv["terrain_table"] = load_terrain_table()
	if not lv.has("unit_templates"):
		lv["unit_templates"] = load_unit_templates()
	if not lv.has("orders_data"):
		lv["orders_data"] = load_orders_data()
	if not lv.has("items_table"):
		lv["items_table"] = load_items_table()
	return lv


static func _dict_or(path: String, fallback: Dictionary) -> Dictionary:
	var d: Variant = read_json(path)
	if d is Dictionary and not (d as Dictionary).is_empty():
		return d
	return fallback


static func load_terrain_table() -> Dictionary:
	return _dict_or(DATA_DIR + "terrain.json", SimDefaults.terrain_table())


static func load_unit_templates() -> Dictionary:
	var d: Dictionary = _dict_or(DATA_DIR + "units.json", SimDefaults.unit_templates())
	if d.has("units") and d["units"] is Dictionary:
		return d["units"]
	return d


static func load_orders_data() -> Dictionary:
	return _dict_or(DATA_DIR + "orders.json", SimDefaults.orders_data())


static func load_items_table() -> Dictionary:
	return _dict_or(DATA_DIR + "items.json", SimDefaults.items_table())


static func load_roster() -> Array:
	var d: Variant = read_json(DATA_DIR + "roster_default.json")
	if d is Array and not (d as Array).is_empty():
		return d
	return SimDefaults.roster()


## 夹具关卡 + 内置数据表（单元测试用，不受 data/ 调参影响）
static func fixture_with_defaults(overrides: Dictionary = {}) -> Dictionary:
	var lv: Dictionary = SimDefaults.fixture_level()
	lv["terrain_table"] = SimDefaults.terrain_table()
	lv["unit_templates"] = SimDefaults.unit_templates()
	lv["orders_data"] = SimDefaults.orders_data()
	lv["items_table"] = SimDefaults.items_table()
	for k: Variant in overrides.keys():
		lv[k] = overrides[k]
	return lv
