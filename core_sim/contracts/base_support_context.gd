class_name BaseSupportContext
extends RefCounted
## 根据地 → 战斗 的输入契约。

const COMMANDER_GENERATOR_PATH: String = "res://core_sim/meta/commander_generator.gd"

var units: Array[UnitLoadout] = []
var supplies: Dictionary = {}
var alert_modifier: int = 0


## M1 默认：四个单位 + 程序化连长（CommanderGenerator 由 content 提供；缺失时用占位连长）
static func make_default(rng: SimRng) -> BaseSupportContext:
	var ctx: BaseSupportContext = BaseSupportContext.new()
	var specs: Array = [
		["c1_1", "一营一连", "inf_company", 80, ["infantry_company"]],
		["c1_2", "一营二连", "inf_company", 75, ["infantry_company"]],
		["sword", "大刀突击连", "sword_company", 70, ["sword"]],
		["hmg", "重机枪排", "hmg_platoon", 30, ["mg"]],
	]
	for s: Array in specs:
		var tags: Array = s[4]
		var cmd: Dictionary = generate_commander(rng, tags)
		ctx.units.append(UnitLoadout.make(s[0], s[1], s[2], s[3], 0, -1, cmd))
	return ctx


static func generate_commander(rng: SimRng, unit_tags: Array) -> Dictionary:
	if ResourceLoader.exists(COMMANDER_GENERATOR_PATH):
		var script: Script = load(COMMANDER_GENERATOR_PATH)
		if script != null and script.has_method("generate"):
			var typed_tags: Array[StringName] = []
			for t: Variant in unit_tags:
				typed_tags.append(StringName(str(t)))
			var r: Variant = script.call("generate", rng, typed_tags)
			if r is Dictionary:
				return r
	return {"name": "无名连长", "origin": "老红军骨干，随部队转战晋西北。", "traits": []}


func to_dict() -> Dictionary:
	var arr: Array = []
	for u: UnitLoadout in units:
		arr.append(u.to_dict())
	return {"units": arr, "supplies": supplies.duplicate(true), "alert_modifier": alert_modifier}


static func from_dict(d: Dictionary) -> BaseSupportContext:
	var ctx: BaseSupportContext = BaseSupportContext.new()
	var arr: Variant = d.get("units", [])
	if arr is Array:
		for e: Variant in arr:
			if e is Dictionary:
				ctx.units.append(UnitLoadout.from_dict(e))
	var s: Variant = d.get("supplies", {})
	ctx.supplies = (s as Dictionary).duplicate(true) if s is Dictionary else {}
	ctx.alert_modifier = int(d.get("alert_modifier", 0))
	return ctx
