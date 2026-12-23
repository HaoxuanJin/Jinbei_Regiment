class_name UnitState
extends RefCounted
## 单位运行时状态（M1.5 6 AP 统一池 + 朝向 + 警戒伏击 + 散兵坑）。表现层只读；修改一律经 BattleSim。

var id: StringName = &""
var name: String = ""
var template: StringName = &""
var faction: StringName = &"player"   # &"player" / &"enemy"
var role: StringName = &""            # 敌方：&"convoy" / &"escort" / &"static" / &"reinforcement"
var tags: Array[StringName] = []
var hex: Vector2i = Vector2i.ZERO
var strength: int = 0
var start_strength: int = 0
var suppression: int = 0
var pinned: bool = false
var ammo: int = 0
var ammo_initial: int = 0
var ap: float = 6.0
var max_ap: float = 6.0
var drag_max_ap: float = 4.0
var mp: float = 6.0                   # 过渡兼容字段，M1.5 统一使用 ap / max_ap
var def_mult: float = 1.0             # UoC2 防御战力系数
var has_facing: bool = false          # 炮楼 / 机枪 / 车辆启用 6 向朝向
var facing: int = 0                   # 0..5 对应 HexUtil.DIRS
var overwatch: bool = false           # 是否处于警戒伏击态
var entrenched: bool = false          # 是否构筑了散兵坑（移动后清除）
var veterancy: int = 0
var commander: Dictionary = {}
var can_drag: bool = false
var orders: Array[StringName] = []
var dragging: StringName = &""        # 正在拖拽的资产 id
var has_fired: bool = false           # 本局是否已开火（伏击隐蔽状态 = 未开火）
var status: StringName = &"active"    # &"active" / &"extracted" / &"destroyed" / &"encircled" / &"exited"
var carried_loot: Array[String] = []  # 轻型战利品
var commander_fate: StringName = &"alive"  # &"alive" / &"kia" / &"captured"
var supp_recovery: int = 3            # 回合结束压制恢复（模板值，连长词条另加）
var immobile: bool = false
var road_only: bool = false
var exerts_zoc: bool = true


## 有效兵力（M1.5 §2.1）：压制折损有效战力，钉死时仅剩 40%
func effective_strength() -> float:
	var factor: float = clampf(1.0 - float(suppression) * 0.06, 0.35, 1.0)
	return maxf(1.0, float(strength) * factor)


func firepower() -> int:
	return ceili(float(strength) / 20.0)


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


## 过渡兼容：返回当前可用移动预算（M1.5 请直接读 ap / effective_max_ap()）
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
	return {
		"id": String(id), "name": name, "template": String(template), "faction": String(faction),
		"role": String(role), "tags": tag_list, "hex": [hex.x, hex.y], "strength": strength,
		"start_strength": start_strength, "suppression": suppression, "pinned": pinned,
		"ammo": ammo, "ammo_initial": ammo_initial, "ap": ap, "max_ap": max_ap,
		"drag_max_ap": drag_max_ap, "def_mult": def_mult, "has_facing": has_facing,
		"facing": facing, "overwatch": overwatch, "entrenched": entrenched,
		"veterancy": veterancy, "commander": commander.duplicate(true), "can_drag": can_drag,
		"orders": order_list, "dragging": String(dragging), "has_fired": has_fired,
		"status": String(status), "carried_loot": carried_loot.duplicate(),
		"commander_fate": String(commander_fate), "supp_recovery": supp_recovery,
		"immobile": immobile, "road_only": road_only, "exerts_zoc": exerts_zoc,
	}
