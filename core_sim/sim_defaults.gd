class_name SimDefaults
extends RefCounted
## 内置默认数据（与规格 §2–§3 初值一致）。data/*.json 缺失时兜底，也供单元测试做稳定夹具。


static func terrain_table() -> Dictionary:
	return {
		"L": {"name": "黄土塬地", "move_cost": 1.0, "cover": 0, "blocks_los": false, "concealment": false, "elevation": 0, "passable": true},
		"S": {"name": "高粱地", "move_cost": 2.0, "cover": -1, "blocks_los": true, "concealment": true, "elevation": 0, "passable": true},
		"G": {"name": "暗沟河谷", "move_cost": 2.0, "cover": -2, "blocks_los": false, "concealment": true, "elevation": -1, "passable": true},
		"V": {"name": "土坯村院", "move_cost": 2.0, "cover": -2, "blocks_los": true, "concealment": true, "elevation": 0, "passable": true},
		"H": {"name": "高地", "move_cost": 2.0, "cover": -1, "blocks_los": false, "concealment": false, "elevation": 1, "passable": true},
		"R": {"name": "公路", "move_cost": 1.0, "road_move_cost": 0.5, "cover": 0, "blocks_los": false, "concealment": false, "elevation": 0, "passable": true},
		"B": {"name": "砖石炮楼", "move_cost": 99.0, "cover": -3, "blocks_los": true, "concealment": false, "elevation": 0, "passable": false, "destroyed_to": "V"},
		"W": {"name": "河/陡崖", "move_cost": 99.0, "cover": 0, "blocks_los": false, "concealment": false, "elevation": 0, "passable": false},
	}


static func orders_data() -> Dictionary:
	return {
		"bands": [
			{"band": "miss", "label": "未命中", "min_total": -99, "damage_mult": 0.0, "supp": 0},
			{"band": "suppress", "label": "压制", "min_total": 5, "damage_mult": 0.0, "supp": 3},
			{"band": "hit", "label": "命中", "min_total": 7, "damage_mult": 2.0, "supp": 2},
			{"band": "heavy", "label": "重创", "min_total": 10, "damage_mult": 4.0, "supp": 4},
			{"band": "critical", "label": "大成功", "min_total": 12, "damage_mult": 6.0, "supp": 6, "bugle_splash_supp": 3},
		],
		"natural_12_band": "critical",
		"natural_2_band": "miss",
		"orders": {
			"feint": {"name": "佯攻牵制", "kind": "attack", "ap": 1, "ammo": 1, "range": 3, "alert": 1, "damage_scale": 0.5, "supp_scale": 1.0, "supp_add": 2, "supp_add_on_miss": false, "requires_tags": [], "forbid_dragging": false},
			"volley": {"name": "精准齐射", "kind": "attack", "ap": 2, "ammo": 2, "range": 3, "alert": 2, "damage_scale": 1.0, "supp_scale": 1.0, "supp_add": 0, "requires_tags": [], "forbid_dragging": true},
			"mg_suppress": {"name": "机枪压制", "kind": "attack", "ap": 2, "ammo": 2, "range": 5, "alert": 3, "damage_scale": 0.5, "supp_scale": 1.5, "supp_add": 0, "requires_tags": ["mg"], "forbid_dragging": true},
			"ambush": {"name": "沟壑奇袭", "kind": "attack", "ap": 2, "ammo": 1, "range": 2, "alert": 1, "damage_scale": 1.0, "supp_scale": 1.0, "supp_add": 0, "requires_tags": [], "forbid_dragging": true, "requires_concealed_terrain": true, "requires_unfired": true},
			"melee": {"name": "手榴弹突袭+白刃", "kind": "attack", "ap": 2, "ammo": 0, "range": 1, "alert": 1, "damage_scale": 1.5, "supp_scale": 1.0, "supp_add": 0, "requires_tags": [], "forbid_dragging": true, "forbid_pinned": true, "ignores_cover": true, "counter_band": "hit"},
			"grenadier": {"name": "掷弹筒压制", "kind": "attack", "ap": 2, "ammo": 1, "range": 4, "alert": 0, "damage_scale": 0.5, "supp_scale": 1.0, "supp_add": 1, "requires_tags": ["grenadier"], "forbid_dragging": true, "indirect": true, "splash_adjacent_supp": 2},
			"move": {"name": "移动", "kind": "move", "ap": 1, "ammo": 0, "alert": 0},
			"drag_attach": {"name": "挂钩拖拽", "kind": "drag", "ap": 1, "ammo": 0, "alert": 0},
			"drag_release": {"name": "放下", "kind": "drag", "ap": 1, "ammo": 0, "alert": 0},
			"extract": {"name": "撤离", "kind": "extract", "ap": 1, "ammo": 0, "alert": 0},
			"hold": {"name": "待命", "kind": "hold", "ap": -1, "ammo": 0, "alert": 0},
		},
		"modifiers": {
			"high_ground": {"value": 1, "label": "高地俯射"},
			"flank_per_unit": {"value": 1, "max": 2, "label": "多面夹击"},
			"ambush_first_strike": {"value": 2, "label": "伏击隐蔽首击"},
			"attacker_suppressed": {"value": -1, "threshold": 5, "label": "自身被压制"},
			"dragging": {"value": -1, "label": "拖拽中"},
			"veterancy": {"value": 1, "threshold": 2, "label": "老兵"},
			"enemy_accuracy": {"value": 1, "label": "日军精度"},
			"long_range": {"value": -1, "label": "远距离"},
			"melee_vs_blockhouse": {"value": -1, "label": "强攻炮楼"},
			"cover_label": "目标地形掩护",
		},
		"rules": {
			"ap_per_unit": 2, "supp_max": 10, "pin_threshold": 10, "supp_recovery_default": 3,
			"kill_ammo_refill": 2, "ammo_cap_bonus": 2, "drag_mp_divisor": 2, "drag_mp_min": 1,
			"firepower_divisor": 20.0,
		},
	}


static func unit_templates() -> Dictionary:
	return {
		"inf_company": {"name": "步兵连", "faction": "player", "tags": ["infantry_company", "infantry"], "strength": 80, "mp": 4, "ap": 2, "ammo": 6, "can_drag": true, "orders": ["feint", "volley", "ambush", "melee"], "modifiers": [], "suppression_recovery": 3},
		"sword_company": {"name": "大刀突击连", "faction": "player", "tags": ["sword", "infantry"], "strength": 70, "mp": 4, "ap": 2, "ammo": 4, "can_drag": false, "orders": ["feint", "volley", "ambush", "melee"], "modifiers": [{"order": "melee", "value": 2, "label": "大刀连白刃"}], "suppression_recovery": 3},
		"mg_platoon": {"name": "重机枪排", "faction": "player", "tags": ["mg", "infantry"], "strength": 30, "mp": 3, "ap": 2, "ammo": 8, "can_drag": false, "orders": ["feint", "mg_suppress", "ambush", "melee"], "modifiers": [{"order": "melee", "value": -1, "label": "机枪排白刃弱"}], "suppression_recovery": 3},
		"jp_truck_gun": {"name": "炮车（载九二式步兵炮）", "faction": "enemy", "tags": ["vehicle", "truck", "convoy"], "strength": 20, "mp": 4, "ap": 2, "ammo": 99, "road_only": true, "orders": ["feint"], "on_destroyed": {"spawn_asset": "type92_gun", "count": 1}},
		"jp_truck_supply": {"name": "粮弹卡车", "faction": "enemy", "tags": ["vehicle", "truck", "convoy"], "strength": 20, "mp": 4, "ap": 2, "ammo": 99, "road_only": true, "orders": ["feint"], "on_destroyed": {"spawn_asset": "supply_crate", "count": 2}},
		"jp_sidecar": {"name": "边三轮摩托（机枪）", "faction": "enemy", "tags": ["vehicle", "motorcycle", "convoy", "mg"], "strength": 15, "mp": 6, "ap": 2, "ammo": 99, "orders": ["feint", "mg_suppress"]},
		"jp_escort_squad": {"name": "护卫步兵分队（带掷弹筒）", "faction": "enemy", "tags": ["enemy_inf", "infantry", "grenadier", "escort"], "strength": 40, "mp": 4, "ap": 2, "ammo": 99, "orders": ["feint", "volley", "melee", "grenadier"]},
		"jp_blockhouse": {"name": "砖石炮楼守备队", "faction": "enemy", "tags": ["static", "blockhouse", "mg"], "strength": 40, "mp": 0, "ap": 2, "ammo": 99, "immobile": true, "orders": ["feint", "mg_suppress"], "suppression_recovery": 4, "on_destroyed": {"terrain_to": "V", "drop_loot": "codebook", "stop_alert_tick": true}},
		"jp_motor_squad": {"name": "摩托化步兵分队", "faction": "enemy", "tags": ["enemy_inf", "infantry", "motorized", "reinforcement"], "strength": 40, "mp": 6, "ap": 2, "ammo": 99, "orders": ["feint", "volley", "melee"]},
	}


static func items_table() -> Dictionary:
	return {
		"type92_gun": {"name": "九二式步兵炮", "weight": "heavy", "draggable_by_tags": ["infantry_company"]},
		"supply_crate": {"name": "粮弹箱", "weight": "heavy", "draggable_by_tags": ["infantry_company"]},
		"codebook": {"name": "密码本", "weight": "light"},
		"field_map": {"name": "作战地图", "weight": "light"},
		"medicine": {"name": "药品", "weight": "light"},
		"light_arms": {"name": "轻武器", "weight": "light"},
	}


static func roster() -> Array:
	return [
		{"id": "c1_1", "name": "一营一连", "template": "inf_company", "strength": 80, "veterancy": 0, "ammo": 6},
		{"id": "c1_2", "name": "一营二连", "template": "inf_company", "strength": 75, "veterancy": 0, "ammo": 6},
		{"id": "sword", "name": "大刀突击连", "template": "sword_company", "strength": 70, "veterancy": 0, "ammo": 4},
		{"id": "hmg", "name": "重机枪排", "template": "mg_platoon", "strength": 30, "veterancy": 0, "ammo": 8},
	]


## 内置关卡夹具（与 l01 布局意图一致的简化版）
static func fixture_level() -> Dictionary:
	return {
		"id": "fixture_l01", "name": "测试夹具关卡", "width": 14, "height": 10,
		"terrain": [
			"HHLLLSLLLLLLLL",
			"HLLSGGLLWLLHLL",
			"LLSSGGSLLLLHHL",
			"LLGGSSGGSLLHLL",
			"LSGGSSLGGSLHHL",
			"LLSLLSLLSLLHBL",
			"RRRRRRRRRRRRRR",
			"LLVVLLLSSLLLLL",
			"LLVLLLLLLLLVLL",
			"LLLLLWWLLLLLLL",
		],
		"player_deploy": [[4, 4], [5, 4], [7, 4], [8, 4], [3, 3], [6, 3]],
		"extraction": [[0, 0], [1, 0], [2, 0], [0, 1], [1, 1]],
		"turn_limit": 14,
		"reinforcement": {"base_round": 9, "warn_ahead": 3, "min_warn_ahead": 2, "earliest_round": 5, "thresholds": [4, 8, 12], "entry": [[13, 6]], "composition": ["jp_motor_squad", "jp_motor_squad"]},
		"enemies": [
			{"id": "convoy_moto", "template": "jp_sidecar", "at": [2, 6], "role": "convoy"},
			{"id": "truck_gun", "template": "jp_truck_gun", "at": [1, 6], "role": "convoy"},
			{"id": "truck_supply", "template": "jp_truck_supply", "at": [0, 6], "role": "convoy"},
			{"id": "escort_1", "template": "jp_escort_squad", "at": [1, 7], "role": "escort"},
			{"id": "blockhouse", "template": "jp_blockhouse", "at": [12, 5], "role": "static"},
		],
		"convoy_route": [[0, 6], [1, 6], [2, 6], [3, 6], [4, 6], [5, 6], [6, 6], [7, 6], [8, 6], [9, 6], [10, 6], [11, 6], [12, 6], [13, 6]],
		"loot": [{"item": "medicine", "at": [4, 7]}],
		"objectives": [
			{"id": "capture_gun", "kind": "primary", "label": "缴获九二式步兵炮", "source": "truck_gun", "asset": "type92_gun", "count": 1},
			{"id": "destroy_blockhouse", "kind": "secondary", "label": "拔除炮楼", "target": "blockhouse"},
			{"id": "extract_supplies", "kind": "secondary", "label": "拖回粮弹箱", "source": "truck_supply", "asset": "supply_crate", "count": 2},
		],
	}
