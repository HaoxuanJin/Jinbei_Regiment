class_name UnitState
extends RefCounted
## 单位运行时状态（M2.5 UoC2 圆点步数制 + 特种穿插消耗 + 6 AP 统一池 + 朝向 + 警戒 + 散兵坑）。
## 表现层只读；修改一律经 BattleSim。

const STEP_WEIGHTS: Dictionary = {
	&"inf": 2.0,
	&"mg": 3.0,
	&"sword": 3.0,
	&"eng": 3.0,
	&"at": 3.0,
	&"mortar": 3.0,
	&"armor": 3.0,
	&"vehicle": 2.0,
}

var id: StringName = &""
var name: String = ""
var template: StringName = &""
var faction: StringName = &"player"   # &"player" / &"enemy"
var role: StringName = &""            # 敌方：&"convoy" / &"escort" / &"static" / &"reinforcement"
var tags: Array[StringName] = []
var hex: Vector2i = Vector2i.ZERO

## M2.5 UoC2 离散步数队列：[{kind: &"inf"|&"mg"|&"sword"|&"eng"|&"mortar"|&"armor"|&"vehicle", state: &"active"|&"suppressed"}]
var steps: Array[Dictionary] = []
var start_steps: int = 0

## 衍生兼容字段（由 sync_derived_fields 维护：strength = steps.size() * 20, suppression = suppressed_steps()）
var strength: int = 0
var start_strength: int = 0
var suppression: int = 0
var pinned: bool = false

var ammo: int = 0
var ammo_initial: int = 0
var ap: float = 6.0
var max_ap: float = 6.0
var drag_max_ap: float = 4.0
var mp: float = 6.0                   # 过渡兼容字段，统一使用 ap / max_ap
var def_mult: float = 1.0             # UoC2 防御战力系数
var has_facing: bool = false          # 炮楼 / 机枪 / 车辆启用 6 向朝向
var facing: int = 0                   # 0..5 对应 HexUtil.DIRS
var overwatch: bool = false           # 是否处于警戒伏击态
var entrenched: bool = false          # 是否构筑了散兵坑（移动后清除）
var intel_marked: bool = false        # 被俘虏审讯标记弱点（下次受击 +1 偏移）
var veterancy: int = 0
var commander: Dictionary = {}
var can_drag: bool = false
var orders: Array[StringName] = []
var dragging: StringName = &""        # 正在拖拽的资产 id
var has_fired: bool = false           # 本局是否已开火（伏击隐蔽状态 = 未开火）
var status: StringName = &"active"    # &"active" / &"extracted" / &"destroyed" / &"encircled" / &"exited"
var carried_loot: Array[String] = []  # 轻型战利品
var commander_fate: StringName = &"alive"  # &"alive" / &"kia" / &"captured"
var supp_recovery: int = 1            # 回合末自然恢复空心步数（默认 1）
var immobile: bool = false
var road_only: bool = false
var exerts_zoc: bool = true
## M3.2 战役状态接入：疲劳档位 / 连队携行配件 / 剩余土造地雷
var fatigue: int = 0
var equipment: Array[String] = []
var mines_left: Array[String] = []
## M4.1 装甲与反甲 + M4.3 团部战术卡本回合临时增益
var armor: int = 0
var anti_tank: int = 0
var card_at_bonus: int = 0
var card_ignore_cover: bool = false
var card_bugle_bonus: int = 0
var card_guide_active: bool = false
## M4.5 方案B：默认每回合 1 次攻击权 + 急行军弃攻换 +2 AP 机动 + 团部协同定点强攻偏移
var max_attacks_per_turn: int = 1
var attacks_left: int = 1
var forced_marched: bool = false
var hq_set_piece_bonus: int = 0


func init_steps(step_kinds: Array) -> void:
	steps.clear()
	for k: Variant in step_kinds:
		steps.append({"kind": StringName(str(k)), "state": &"active"})
	start_steps = steps.size()
	start_strength = start_steps * 20
	sync_derived_fields()


func active_steps() -> int:
	var n: int = 0
	for s: Dictionary in steps:
		if StringName(s.get("state", &"active")) == &"active":
			n += 1
	return n


func suppressed_steps() -> int:
	var n: int = 0
	for s: Dictionary in steps:
		if StringName(s.get("state", &"active")) == &"suppressed":
			n += 1
	return n


func total_steps() -> int:
	return steps.size()


func has_active_step(kind: StringName) -> bool:
	for s: Dictionary in steps:
		if StringName(s.get("kind", &"")) == kind and StringName(s.get("state", &"")) == &"active":
			return true
	return false


func has_step_kind(kind: StringName) -> bool:
	for s: Dictionary in steps:
		if StringName(s.get("kind", &"")) == kind:
			return true
	return false


func sync_derived_fields() -> void:
	strength = steps.size() * 20
	suppression = suppressed_steps()
	pinned = (steps.size() > 0 and active_steps() == 0)


## 严格从右端向左端移除消灭槽位，返回实际消灭数
func apply_step_kills(count: int) -> int:
	var killed: int = mini(maxi(0, count), steps.size())
	for _i: int in range(killed):
		steps.pop_back()
	sync_derived_fields()
	return killed


## 严格从右端向左端压制活跃槽位（active -> suppressed），返回实际压制数
func apply_step_suppressions(count: int) -> int:
	var left: int = maxi(0, count)
	var done: int = 0
	for i: int in range(steps.size() - 1, -1, -1):
		if left <= 0:
			break
		if StringName(steps[i].get("state", &"active")) == &"active":
			steps[i]["state"] = &"suppressed"
			left -= 1
			done += 1
	sync_derived_fields()
	return done


## 严格从左端向右端恢复被压制槽位（suppressed -> active），返回实际恢复数
func recover_steps(count: int) -> int:
	var left: int = maxi(0, count)
	var done: int = 0
	for i: int in range(steps.size()):
		if left <= 0:
			break
		if StringName(steps[i].get("state", &"active")) == &"suppressed":
			steps[i]["state"] = &"active"
			left -= 1
			done += 1
	sync_derived_fields()
	return done


## M4.5 UoC2 整数有效战力：我军步兵每步 2、特种步 3；日军精锐每步 +1（步兵 3 / 特种 4），一眼可心算！
func effective_strength(weights: Dictionary = STEP_WEIGHTS) -> float:
	if steps.is_empty():
		return 0.0
	var total: int = 0
	var elite_bonus: int = 1 if (faction == &"enemy" and not has_tag(&"truck") and not has_tag(&"motorcycle")) else 0
	for s: Dictionary in steps:
		if StringName(s.get("state", &"active")) == &"active":
			var k: StringName = StringName(s.get("kind", &"inf"))
			var base_w: int = roundi(float(weights.get(k, weights.get(String(k), 2.0))))
			total += base_w + elite_bonus
	if total <= 0:
		return 1.0
	return float(total)


func firepower() -> int:
	return maxi(1, active_steps()) if not steps.is_empty() else 0


func is_active() -> bool:
	return status == &"active"


func has_tag(t: StringName) -> bool:
	return tags.has(t)


func ammo_cap() -> int:
	return ammo_initial + 2


func is_dragging() -> bool:
	return dragging != &""


## 当前有效 AP 上限（拖拽时降至 drag_max_ap + 连长 drag_mp_bonus）
func effective_max_ap() -> float:
	if is_dragging():
		var bonus: int = 0
		var traits: Variant = commander.get("traits", [])
		if traits is Array:
			for tr: Variant in traits:
				if tr is Dictionary:
					var sp: Variant = (tr as Dictionary).get("special", {})
					if sp is Dictionary and (sp as Dictionary).has("drag_mp_bonus"):
						bonus += int((sp as Dictionary)["drag_mp_bonus"])
		return maxf(1.0, drag_max_ap + float(bonus))
	return max_ap


## 过渡兼容：返回当前可用移动预算（M1.5/M2.5 请直接读 ap / effective_max_ap()）
func effective_mp() -> float:
	if immobile:
		return 0.0
	return ap


func to_dict() -> Dictionary:
	var tag_list: Array = []
	for t: StringName in tags:
		tag_list.append(String(t))
	var order_list: Array = []
	for o: StringName in orders:
		order_list.append(String(o))
	var step_list: Array = []
	for s: Dictionary in steps:
		step_list.append({"kind": String(s["kind"]), "state": String(s["state"])})
	return {
		"id": String(id), "name": name, "template": String(template), "faction": String(faction),
		"role": String(role), "tags": tag_list, "hex": [hex.x, hex.y],
		"steps": step_list, "start_steps": start_steps,
		"strength": strength, "start_strength": start_strength, "suppression": suppression, "pinned": pinned,
		"ammo": ammo, "ammo_initial": ammo_initial, "ap": ap, "max_ap": max_ap,
		"drag_max_ap": drag_max_ap, "def_mult": def_mult, "has_facing": has_facing,
		"facing": facing, "overwatch": overwatch, "entrenched": entrenched, "intel_marked": intel_marked,
		"veterancy": veterancy, "commander": commander.duplicate(true), "can_drag": can_drag,
		"orders": order_list, "dragging": String(dragging), "has_fired": has_fired,
		"status": String(status), "carried_loot": carried_loot.duplicate(),
		"commander_fate": String(commander_fate), "supp_recovery": supp_recovery,
		"immobile": immobile, "road_only": road_only, "exerts_zoc": exerts_zoc,
		"armor": armor, "anti_tank": anti_tank,
	}
