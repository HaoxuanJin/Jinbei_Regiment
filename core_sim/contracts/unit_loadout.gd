class_name UnitLoadout
extends RefCounted
## 出战单位配置（根据地 → 战斗），M2.5 支持显式步数队列 steps。

var id: String = ""
var name: String = ""
var template: String = ""
var strength: int = 0
var veterancy: int = 0
var ammo: int = -1            # -1 = 用模板默认
var commander: Dictionary = {}
var steps: Array[String] = [] # 可选：覆盖模板默认 steps（如一营一连带 mg、一营二连带 eng）
var fatigue: int = 0          # M3 XCOM 疲劳档位（0 正常 / 1 轻疲 / 2 疲惫 -1AP / 3+ 力竭 -2AP）
var equipment: Array[String] = [] # M3 连队携行配件槽（三八枪/佐官刀/望远镜/电台/土造石雷等）


static func make(p_id: String, p_name: String, p_template: String, p_strength: int, p_veterancy: int = 0, p_ammo: int = -1, p_commander: Dictionary = {}, p_steps: Array = [], p_fatigue: int = 0, p_equipment: Array = []) -> UnitLoadout:
	var u: UnitLoadout = UnitLoadout.new()
	u.id = p_id
	u.name = p_name
	u.template = p_template
	u.strength = p_strength
	u.veterancy = p_veterancy
	u.ammo = p_ammo
	u.commander = p_commander
	for s: Variant in p_steps:
		u.steps.append(str(s))
	u.fatigue = maxi(0, p_fatigue)
	for eq: Variant in p_equipment:
		u.equipment.append(str(eq))
	return u


func to_dict() -> Dictionary:
	var sl: Array = []
	for s: String in steps:
		sl.append(s)
	var eql: Array = []
	for eq: String in equipment:
		eql.append(eq)
	return {
		"id": id, "name": name, "template": template, "strength": strength,
		"veterancy": veterancy, "ammo": ammo, "commander": commander.duplicate(true),
		"steps": sl, "fatigue": fatigue, "equipment": eql,
	}


static func from_dict(d: Dictionary) -> UnitLoadout:
	var c: Variant = d.get("commander", {})
	var st: Variant = d.get("steps", [])
	var eq: Variant = d.get("equipment", [])
	return UnitLoadout.make(
		str(d.get("id", "")), str(d.get("name", "")), str(d.get("template", "")),
		int(d.get("strength", 0)), int(d.get("veterancy", 0)), int(d.get("ammo", -1)),
		(c as Dictionary).duplicate(true) if c is Dictionary else {},
		st as Array if st is Array else [],
		int(d.get("fatigue", 0)),
		eq as Array if eq is Array else [])
