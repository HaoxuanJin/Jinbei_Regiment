class_name LootTable
extends RefCounted
## 掉落表抽取器（content）。纯逻辑，随机只走 SimRng。
## 数据：res://data/loot_tables.json（模板 → rolls + 权重表）与 res://data/items.json（物品名称/分类）。
## roll 返回 [{item:String, name:String, weight:String("equipment"/"light"), count:int}]，同物品合并，顺序按首次抽中。

const TABLES_PATH: String = "res://data/loot_tables.json"
const ITEMS_PATH: String = "res://data/items.json"

static var _tables: Dictionary = {}
static var _items: Dictionary = {}


static func _load_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_error("LootTable: 无法解析 %s" % path)
	return {}


static func get_tables() -> Dictionary:
	if _tables.is_empty():
		var d: Dictionary = _load_json(TABLES_PATH)
		var t: Variant = d.get("tables", {})
		_tables = t if t is Dictionary else {}
	return _tables


static func get_items() -> Dictionary:
	if _items.is_empty():
		_items = _load_json(ITEMS_PATH)
	return _items


static func item_name(item_id: String) -> String:
	var it: Variant = get_items().get(item_id, {})
	if it is Dictionary:
		return str((it as Dictionary).get("name", item_id))
	return item_id


static func has_table(enemy_template: StringName) -> bool:
	return get_tables().has(str(enemy_template))


## 击毁一个敌方单位后的掉落。未知模板使用 "default" 表。
static func roll(rng: SimRng, enemy_template: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tables: Dictionary = get_tables()
	var key: String = str(enemy_template)
	if not tables.has(key):
		key = "default"
	var table: Variant = tables.get(key, {})
	if not (table is Dictionary):
		return out
	var rolls: int = int((table as Dictionary).get("rolls", 1))
	var entries: Array = (table as Dictionary).get("entries", []) as Array
	if entries.is_empty():
		return out
	var total: int = 0
	for e: Variant in entries:
		total += int((e as Dictionary).get("weight", 0))
	if total <= 0:
		return out
	var index_of: Dictionary = {}
	for i: int in range(rolls):
		var x: int = rng.randi_range(0, total - 1)
		var chosen: Dictionary = {}
		for e: Variant in entries:
			x -= int((e as Dictionary).get("weight", 0))
			if x < 0:
				chosen = e
				break
		var item_v: Variant = chosen.get("item", null)
		if item_v == null:
			continue
		var item_id: String = str(item_v)
		var count: int = 1
		var cr: Variant = chosen.get("count", [1, 1])
		if cr is Array and (cr as Array).size() >= 2:
			count = rng.randi_range(int((cr as Array)[0]), int((cr as Array)[1]))
		if index_of.has(item_id):
			var idx: int = int(index_of[item_id])
			out[idx]["count"] = int(out[idx]["count"]) + count
		else:
			var it: Variant = get_items().get(item_id, {})
			var weight_class: String = str((it as Dictionary).get("weight", "equipment")) if it is Dictionary else "equipment"
			index_of[item_id] = out.size()
			out.append({"item": item_id, "name": item_name(item_id), "weight": weight_class, "count": count})
	return out
