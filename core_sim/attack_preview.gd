class_name AttackPreview
extends RefCounted
## 攻击预览（M2.5 纯 UoC2 有效兵力比 + 离散圆点消灭/压制预期）。

var unit_id: StringName = &""
var target_id: StringName = &""
var order: StringName = &""
var valid: bool = false
var reason: String = ""
var ap_cost: float = 0.0
var ammo_cost: int = 0
var distance: int = 0
var attack_range: int = 0

## UoC2 核心字段
var atk_effective: float = 0.0
var def_effective: float = 0.0
var base_odds: float = 0.0
var shifts: Array[Dictionary] = []      # [{label: String, value: int}] 正绿负红
var total_shifts: int = 0
var net_odds: float = 0.0

## M2.5 圆点步数预期
var expected_kills: int = 0
var expected_kills_min: int = 0
var expected_kills_max: int = 0
var expected_suppressions: int = 0
var expected_counter_kills: int = 0
var expected_counter_suppressions: int = 0
var counter_exempt_reason: String = ""  # 如 "远程火力 · 免反击" / "目标已钉死 · 免反击" / ""

## 兼容展示字段（按 1 步 ≈ 20 人映射）
var expected_damage_min: int = 0
var expected_damage_max: int = 0
var expected_damage: int = 0
var expected_suppression: int = 0
var expected_counter_damage: int = 0

var retreat_likely: bool = false
var retreat_prob: int = 0               # 0..100 击退/围歼精确概率（UoC2 风格百分比）
var shatter_risk: bool = false          # 目标无退路时标红「围歼！」
var bugle_likely: bool = false          # 高优势预计触发冲锋号震慑
var bugle_prob: int = 0                 # 0..100 冲锋号震慑精确概率
var att_specialist_bonus: int = 0       # 攻方活跃特种兵牌带来的自身减损偏移
var will_break_overwatch: bool = false
var splash_suppression: int = 0         # 冲锋号 / 掷弹筒溅射压制步数
var armor_blocked: bool = false         # M4.1 敌方有效装甲 >= 2 导致无法击穿（仅压制）
var effective_armor: int = 0            # M4.1 方向+反甲抵消后的有效装甲值

## 过渡兼容字段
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
		"expected_kills": expected_kills, "expected_kills_min": expected_kills_min,
		"expected_kills_max": expected_kills_max, "expected_suppressions": expected_suppressions,
		"expected_counter_kills": expected_counter_kills, "expected_counter_suppressions": expected_counter_suppressions,
		"counter_exempt_reason": counter_exempt_reason,
		"expected_damage_min": expected_damage_min, "expected_damage_max": expected_damage_max,
		"expected_damage": expected_damage, "expected_suppression": expected_suppression,
		"expected_counter_damage": expected_counter_damage,
		"retreat_likely": retreat_likely, "retreat_prob": retreat_prob, "shatter_risk": shatter_risk,
		"bugle_likely": bugle_likely, "bugle_prob": bugle_prob, "att_specialist_bonus": att_specialist_bonus,
		"will_break_overwatch": will_break_overwatch,
		"splash_suppression": splash_suppression,
		"armor_blocked": armor_blocked, "effective_armor": effective_armor,
	}
