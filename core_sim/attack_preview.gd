class_name AttackPreview
extends RefCounted
## 攻击预览：修正明细 + 五档精确概率（36 种组合枚举）。

var unit_id: StringName = &""
var target_id: StringName = &""
var order: StringName = &""
var dice_needed: int = 2
var modifiers: Array[Dictionary] = []   # [{label, value}]
var total_modifier: int = 0
var bands: Array[Dictionary] = []       # [{band, label, min_total, probability, damage, suppression}]
var ammo_cost: int = 0
var ap_cost: int = 0
var valid: bool = false
var reason: String = ""
var distance: int = 0
var attack_range: int = 0
var counter_damage: int = 0             # 白刃反击（预计，按目标火力命中档）
var splash_suppression: int = 0         # 大成功冲锋号震慑溅射压制


func probability_of(band_id: StringName) -> float:
	for b: Dictionary in bands:
		if StringName(b.get("band", &"")) == band_id:
			return float(b.get("probability", 0.0))
	return 0.0


func to_dict() -> Dictionary:
	return {
		"unit_id": String(unit_id), "target_id": String(target_id), "order": String(order),
		"dice_needed": dice_needed, "modifiers": modifiers.duplicate(true),
		"total_modifier": total_modifier, "bands": bands.duplicate(true),
		"ammo_cost": ammo_cost, "ap_cost": ap_cost, "valid": valid, "reason": reason,
		"distance": distance, "attack_range": attack_range, "counter_damage": counter_damage,
		"splash_suppression": splash_suppression,
	}
