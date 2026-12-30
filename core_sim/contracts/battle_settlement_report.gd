class_name BattleSettlementReport
extends RefCounted
## 战斗 → 根据地 的输出契约。

var result: String = ""                 # "victory" / "partial" / "defeat"
var rounds_used: int = 0
## [{id, name, start_strength, end_strength, status(extracted/destroyed/encircled), commander_fate(alive/kia/captured)}]
var units: Array[Dictionary] = []
var assets_extracted: Array = []        # [{asset, kind, name, by}]
var loot: Array = []                    # 轻型战利品 + 掉落装备（字符串）
var objectives: Dictionary = {}         # id -> state 字符串
var alert_peak: int = 0
var events: Array = []                  # 精简战斗日志（JSON 安全）
var seed_value: int = 0
var level_id: String = ""
var pows_captured: int = 0
var stragglers_rallied: int = 0
var intel_reveals: Array[Dictionary] = []
var cards_used: Array[String] = []      # M4.3 本局已消耗的团部战术卡 ID 列表


func to_dict() -> Dictionary:
	return {
		"result": result, "rounds_used": rounds_used, "units": units.duplicate(true),
		"assets_extracted": assets_extracted.duplicate(true), "loot": loot.duplicate(true),
		"objectives": objectives.duplicate(true), "alert_peak": alert_peak,
		"events": events.duplicate(true), "seed": str(seed_value), "level_id": level_id,
		"pows_captured": pows_captured, "stragglers_rallied": stragglers_rallied,
		"intel_reveals": intel_reveals.duplicate(true),
		"cards_used": cards_used.duplicate(),
	}


static func from_dict(d: Dictionary) -> BattleSettlementReport:
	var r: BattleSettlementReport = BattleSettlementReport.new()
	r.result = str(d.get("result", ""))
	r.rounds_used = int(d.get("rounds_used", 0))
	var us: Variant = d.get("units", [])
	if us is Array:
		for e: Variant in us:
			if e is Dictionary:
				var u: Dictionary = (e as Dictionary).duplicate(true)
				for k: String in ["start_strength", "end_strength"]:
					if u.has(k):
						u[k] = int(u[k])
				r.units.append(u)
	r.assets_extracted = _arr(d.get("assets_extracted", []))
	r.loot = _arr(d.get("loot", []))
	var o: Variant = d.get("objectives", {})
	r.objectives = (o as Dictionary).duplicate(true) if o is Dictionary else {}
	r.alert_peak = int(d.get("alert_peak", 0))
	r.events = _arr(d.get("events", []))
	r.seed_value = int(str(d.get("seed", "0")))
	r.level_id = str(d.get("level_id", ""))
	r.pows_captured = int(d.get("pows_captured", 0))
	r.stragglers_rallied = int(d.get("stragglers_rallied", 0))
	var ir: Variant = d.get("intel_reveals", [])
	if ir is Array:
		for item: Variant in ir:
			if item is Dictionary:
				r.intel_reveals.append((item as Dictionary).duplicate(true))
	r.cards_used.clear()
	for cu: Variant in d.get("cards_used", []):
		r.cards_used.append(str(cu))
	return r


static func _arr(v: Variant) -> Array:
	return (v as Array).duplicate(true) if v is Array else []


func to_json() -> String:
	return JSON.stringify(to_dict(), "\t")


static func from_json(text: String) -> BattleSettlementReport:
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return BattleSettlementReport.from_dict(parsed)
	return BattleSettlementReport.new()


## 写入 user://reports/battle_<timestamp>.json，返回路径（失败返回空串）
func save_to_user(suffix: String = "") -> String:
	DirAccess.make_dir_recursive_absolute("user://reports")
	var stamp: String = Time.get_datetime_string_from_system(false, false).replace(":", "-").replace("T", "_")
	var path: String = "user://reports/battle_%s%s.json" % [stamp, suffix]
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(to_json())
	f.close()
	return path
