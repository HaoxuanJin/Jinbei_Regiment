class_name AttackPreview
extends RefCounted
## 攻击预览（M1.5 纯 UoC2 有效兵力比 + 绿/红 Shifts，无 2d6 骰盘）。

var unit_id: StringName = &""
var target_id: StringName = &""
var order: StringName = &""
var valid: bool = false
var reason: String = ""
var ap_cost: float = 0.0
var ammo_cost: int = 0
var distance: int = 0
var attack_range: int = 0

## UoC2 核心字段（M1.5 §2.6）
var atk_effective: float = 0.0
var def_effective: float = 0.0
var base_odds: float = 0.0
var shifts: Array[Dictionary] = []      # [{label: String, value: int}] 正绿负红
var total_shifts: int = 0
var net_odds: float = 0.0
var expected_damage_min: int = 0
var expected_damage_max: int = 0
var expected_damage: int = 0
var expected_suppression: int = 0
var expected_counter_damage: int = 0    # 仅白刃
var retreat_likely: bool = false
var shatter_risk: bool = false          # 目标无退路时标红「围歼！」
var bugle_likely: bool = false          # 高优势预计触发冲锋号震慑
var will_break_overwatch: bool = false
var splash_suppression: int = 0         # 冲锋号 / 掷弹筒溅射压制

## 过渡兼容字段（供 ai/view 迁移期间编译通过，M1.5 请用 shifts / total_shifts / expected_*）
var modifiers: Array[Dictionary] = []
var total_modifier: int = 0
var bands: Array[Dictionary] = []


func to_dict() -> Dictionary:
	return {
		"unit_id": String(unit_id), "target_id": String(target_id), "order": String(order),
		"valid": valid, "reason": reason, "ap_cost": ap_cost, "ammo_cost": ammo_cost,
		"distance": distance, "attack_range": attack_range,
		"atk_effective": atk_effective, "def_effective": def_effective, "base_odds": base_odds,
		"shifts": shifts.duplicate(true), "total_shifts": total_shifts, "net_odds": net_odds,
		"expected_damage_min": expected_damage_min, "expected_damage_max": expected_damage_max,
		"expected_damage": expected_damage, "expected_suppression": expected_suppression,
		"expected_counter_damage": expected_counter_damage,
		"retreat_likely": retreat_likely, "shatter_risk": shatter_risk,
		"bugle_likely": bugle_likely, "will_break_overwatch": will_break_overwatch,
		"splash_suppression": splash_suppression,
	}
