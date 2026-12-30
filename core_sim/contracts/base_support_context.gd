class_name BaseSupportContext
extends RefCounted
## 根据地 → 战斗 的输入契约。

const COMMANDER_GENERATOR_PATH: String = "res://core_sim/meta/commander_generator.gd"

var units: Array[UnitLoadout] = []
var supplies: Dictionary = {}
var alert_modifier: int = 0
var starving: bool = false      # M3 根据地缺粮标记：开局全团挂 1 步压制惩罚
var tactical_cards: Array[String] = []  # M4.3 战前筹备带入本局的一次性团部战术卡
var hq_cp_max: int = 1          # M4.5 团部每回合指挥点上限（Lv1=1, Lv2=2, 教导队Lv2=3）


## M1 默认：四个单位 + 程序化连长（CommanderGenerator 由 content 提供；缺失时用占位连长）
static func make_default(rng: SimRng) -> BaseSupportContext:
	var ctx: BaseSupportContext = BaseSupportContext.new()
	var templates: Dictionary = LevelLoader.load_unit_templates()
	for e: Variant in LevelLoader.load_roster():
		if not (e is Dictionary):
			continue
		var d: Dictionary = e
		var tpl: Dictionary = templates.get(str(d.get("template", "")), {})
		var tags: Array = tpl.get("tags", [])
		var lo: UnitLoadout = UnitLoadout.from_dict(d)
		lo.commander = generate_commander(rng, tags)
		ctx.units.append(lo)
	return ctx


static func generate_commander(rng: SimRng, unit_tags: Array) -> Dictionary:
	var typed_tags: Array[StringName] = []
	for t: Variant in unit_tags:
		typed_tags.append(StringName(str(t)))
	var r: Variant = SimDyn.call_static(COMMANDER_GENERATOR_PATH, "generate", [rng, typed_tags], null)
	if r is Dictionary:
		return r
	return {"name": "无名连长", "origin": "老红军骨干，随部队转战晋西北。", "traits": []}


func to_dict() -> Dictionary:
	var arr: Array = []
	for u: UnitLoadout in units:
		arr.append(u.to_dict())
	return {"units": arr, "supplies": supplies.duplicate(true), "alert_modifier": alert_modifier, "starving": starving, "tactical_cards": tactical_cards.duplicate(), "hq_cp_max": hq_cp_max}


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
	ctx.starving = bool(d.get("starving", false))
	ctx.tactical_cards.clear()
	for tc_v: Variant in d.get("tactical_cards", []):
		ctx.tactical_cards.append(str(tc_v))
	ctx.hq_cp_max = maxi(1, int(d.get("hq_cp_max", 1)))
	return ctx
