class_name SimDefaults
extends RefCounted
## M2.5 内置默认数据（UoC2 离散步数队列 + 6 AP 统一池 + 溃军俘虏）。data/*.json 缺失时兜底，也供单元测试做稳定夹具。


static func terrain_table() -> Dictionary:
	return {
		"L": {"name": "黄土塬地", "move_cost": 1.0, "cover": 0, "blocks_los": false, "concealment": false, "elevation": 0, "passable": true, "vehicle_passable": true, "entrenchable": true},
		"S": {"name": "高粱地", "move_cost": 2.0, "cover": -1, "blocks_los": true, "concealment": true, "elevation": 0, "passable": true, "vehicle_passable": true, "entrenchable": true, "burnt_to": "S_BURNT"},
		"S_BURNT": {"name": "焦土", "move_cost": 1.0, "cover": 0, "blocks_los": false, "concealment": false, "elevation": 0, "passable": true, "vehicle_passable": true, "entrenchable": true},
		"G": {"name": "暗沟河谷", "move_cost": 2.0, "gully_move_cost": 1.0, "cover": -2, "blocks_los": false, "concealment": true, "elevation": -1, "passable": true, "vehicle_passable": true, "entrenchable": true},
		"V": {"name": "土坯村院", "move_cost": 2.0, "cover": -2, "blocks_los": true, "concealment": true, "elevation": 0, "passable": true, "vehicle_passable": true, "entrenchable": false, "ruined_to": "V_RUIN"},
		"V_RUIN": {"name": "村院废墟", "move_cost": 2.0, "cover": -1, "blocks_los": false, "concealment": false, "elevation": 0, "passable": true, "vehicle_passable": true, "entrenchable": false},
		"H": {"name": "高地", "move_cost": 2.0, "cover": -1, "blocks_los": false, "concealment": false, "elevation": 1, "passable": true, "vehicle_passable": true, "entrenchable": true},
		"R": {"name": "公路", "move_cost": 1.0, "road_move_cost": 0.5, "cover": 0, "blocks_los": false, "concealment": false, "elevation": 0, "passable": true, "vehicle_passable": true, "entrenchable": false, "sabotage_to": "R_BROKEN"},
		"R_BROKEN": {"name": "被破坏公路", "move_cost": 1.5, "cover": -1, "blocks_los": false, "concealment": false, "elevation": 0, "passable": true, "vehicle_passable": false, "entrenchable": false},
		"B": {"name": "砖石炮楼", "move_cost": 99.0, "cover": -3, "blocks_los": true, "concealment": false, "elevation": 0, "passable": false, "vehicle_passable": false, "entrenchable": false, "destroyed_to": "V"},
		"W": {"name": "河/陡崖", "move_cost": 99.0, "cover": 0, "blocks_los": false, "concealment": false, "elevation": 0, "passable": false, "vehicle_passable": false, "entrenchable": false},
	}


static func orders_data() -> Dictionary:
	return {
		"step_weights": {"inf": 1.0, "mg": 1.35, "sword": 1.25, "eng": 1.1, "mortar": 1.3, "armor": 1.2, "vehicle": 0.8},
		"stragglers": {"enemy_spawn_chance": 0.35, "player_spawn_chance": 0.25, "enemy_shatter_spawn_chance": 0.70, "pow_ammo_bonus": 1, "pow_alert_delta": -1, "pow_intel_shift": 1},
		"uoc2": {
			"supp_eff_per_point": 0.06, "supp_eff_min": 0.35, "odds_log_base": 1.45,
			"base_odds_min": -3.0, "base_odds_max": 6.0, "shift_step": 0.85,
			"net_odds_min": -3.0, "net_odds_max": 9.0, "variance_scale": 0.75,
			"attacker_loss_table": [5, 4, 3, 2, 1, 1, 1, 0, 0, 0, 0, 0, 0],
			"defender_loss_table": [0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 4, 5],
			"defender_supp_table": [0, 1, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3],
			"retreat_prob_table": [0, 0, 0, 0, 10, 30, 50, 70, 80, 90, 100, 100, 100],
			"dmg_base_intercept": 0.16, "dmg_base_slope": 0.085, "dmg_ratio_min": 0.04, "dmg_ratio_max": 0.72,
			"zero_dmg_odds_threshold": -3.5, "supp_base_intercept": 2.2, "supp_base_slope": 0.65,
			"bugle_odds_threshold": 4.0, "bugle_melee_odds_threshold": 3.0, "bugle_damage_bonus": 0.20,
			"bugle_splash_supp": 1, "retreat_odds_threshold": 2.2, "retreat_loss_ratio": 0.35,
			"shatter_extra_kills": 1,
		},
		"orders": {
			"feint": {"name": "佯攻牵制", "kind": "attack", "ap": 2.0, "ammo": 1, "range": 1, "alert": 1, "attack_mult": 0.75, "damage_scale": 0.45, "supp_scale": 1.0, "supp_add": 1, "breaks_overwatch": true, "has_counter": true, "counter_scale": 0.65, "requires_tags": [], "forbid_dragging": false, "allowed_when_pinned": true},
			"volley": {"name": "精准齐射", "kind": "attack", "ap": 3.0, "ammo": 2, "range": 1, "alert": 2, "attack_mult": 1.0, "damage_scale": 1.0, "supp_scale": 1.0, "supp_add": 0, "has_counter": true, "counter_scale": 1.0, "requires_tags": [], "forbid_dragging": true, "allowed_when_pinned": false},
			"mg_suppress": {"name": "机枪火力覆盖", "kind": "attack", "ap": 3.0, "ammo": 2, "range": 1, "alert": 3, "attack_mult": 1.15, "damage_scale": 0.65, "supp_scale": 1.4, "supp_add": 1, "breaks_overwatch": true, "has_counter": true, "counter_scale": 0.85, "requires_tags": [], "requires_active_step": "mg", "forbid_dragging": true, "allowed_when_pinned": false},
			"ambush": {"name": "沟壑奇袭", "kind": "attack", "ap": 3.0, "ammo": 1, "range": 1, "alert": 1, "attack_mult": 1.15, "damage_scale": 1.15, "supp_scale": 1.1, "supp_add": 1, "has_counter": true, "counter_scale": 0.70, "requires_tags": [], "forbid_dragging": true, "allowed_when_pinned": false, "requires_concealed_terrain": true, "requires_unfired": true},
			"melee": {"name": "手榴弹+白刃", "kind": "attack", "ap": 3.0, "ammo": 0, "range": 1, "alert": 1, "attack_mult": 1.25, "damage_scale": 1.35, "supp_scale": 1.0, "supp_add": 1, "requires_tags": [], "forbid_dragging": true, "allowed_when_pinned": false, "ignores_cover": true, "burns_sorghum": true, "has_counter": true, "counter_scale": 1.15},
			"grenadier": {"name": "迫击炮/掷弹筒曲射", "kind": "attack", "ap": 3.0, "ammo": 2, "range": 2, "alert": 2, "attack_mult": 0.9, "damage_scale": 0.75, "supp_scale": 1.2, "supp_add": 1, "has_counter": false, "counter_scale": 0.0, "requires_tags": [], "requires_active_step": "mortar", "forbid_dragging": true, "allowed_when_pinned": false, "indirect": true, "burns_sorghum": true, "splash_adjacent_supp": 1},
			"overwatch": {"name": "警戒伏击", "kind": "overwatch", "ap": 2.0, "ammo": 0, "trigger_ammo": 1, "alert": 0, "intercept_attack_mult": 0.9, "intercept_damage_scale": 0.8, "intercept_supp_scale": 1.1, "forbid_dragging": true, "allowed_when_pinned": false},
			"entrench": {"name": "构筑掩体", "kind": "entrench", "ap": 2.0, "ammo": 0, "alert": 0, "allowed_terrains": ["L", "G", "S", "H"], "cover_bonus": -1, "forbid_dragging": true, "allowed_when_pinned": false, "forbid_tags": ["vehicle", "static"]},
			"sabotage_road": {"name": "工兵破路", "kind": "sabotage_road", "ap": 2.0, "ammo": 0, "alert": 1, "max_distance": 1, "target_terrain": "R", "result_terrain": "R_BROKEN", "requires_active_step": "eng", "forbid_dragging": true, "allowed_when_pinned": false, "forbid_tags": ["vehicle", "static"]},
			"move": {"name": "移动", "kind": "move", "ap": 0.0, "ammo": 0, "alert": 0, "allowed_when_pinned": false},
			"drag_attach": {"name": "挂钩拖拽", "kind": "drag", "ap": 2.0, "ammo": 0, "alert": 0, "requires_can_drag": true, "allowed_when_pinned": false, "max_distance": 1},
			"drag_release": {"name": "放下", "kind": "drag", "ap": 1.0, "ammo": 0, "alert": 0, "allowed_when_pinned": true},
			"extract": {"name": "撤离", "kind": "extract", "ap": 2.0, "ammo": 0, "alert": 0, "allowed_when_pinned": false},
			"hold": {"name": "待命休整", "kind": "hold", "ap": -1.0, "ammo": 0, "alert": 0, "allowed_when_pinned": true, "rest_min_ap": 2.0, "rest_extra_supp_recovery": 1},
		},
		"modifiers": {
			"high_ground": {"value": 1, "label": "高地俯射"},
			"flank_per_unit": {"value": 1, "max": 2, "label": "多面夹击"},
			"ambush_first_strike": {"value": 2, "label": "伏击隐蔽首击"},
			"flank_facing": {"value": 1, "label": "侧翼打击"},
			"rear_facing": {"value": 2, "label": "背面破防"},
			"eng_vs_blockhouse": {"value": 3, "label": "工兵爆破炮楼"},
			"pow_intel": {"value": 1, "label": "俘虏情报破绽"},
			"dragging": {"value": -1, "label": "拖拽中"},
			"veterancy": {"value": 1, "threshold": 2, "label": "老兵"},
			"enemy_accuracy": {"value": 1, "label": "日军精度"},
			"long_range": {"value": -1, "label": "远距离"},
			"melee_vs_blockhouse": {"value": -1, "label": "强攻炮楼"},
			"entrenched_cover": {"value": -1, "label": "散兵坑掩护"},
			"wreck_cover": {"value": -1, "label": "残骸掩体"},
			"cover_label": "目标地形掩护",
		},
		"rules": {
			"default_max_ap": 6.0, "drag_max_ap": 4.0, "men_per_step": 20,
			"step_recovery_default": 1, "rest_extra_step_recovery": 1, "steady_extra_step_recovery": 1,
			"kill_ammo_refill": 2, "ammo_cap_bonus": 2,
			"wreck_infantry_extra_ap": 0.5, "wreck_cover": -1, "village_ruin_odds_threshold": 2.5,
		},
	}


static func unit_templates() -> Dictionary:
	return {
		"inf_company": {"name": "步兵连", "faction": "player", "tags": ["infantry_company", "infantry"], "strength": 100, "steps": ["inf", "inf", "mg", "inf", "inf"], "max_ap": 6.0, "drag_max_ap": 4.0, "def_mult": 1.0, "has_facing": false, "default_facing": 5, "ammo": 6, "can_drag": true, "orders": ["feint", "volley", "mg_suppress", "ambush", "melee", "overwatch", "entrench", "sabotage_road"], "modifiers": [], "suppression_recovery": 1},
		"sword_company": {"name": "大刀突击连", "faction": "player", "tags": ["sword", "infantry"], "strength": 100, "steps": ["inf", "inf", "sword", "inf", "sword"], "max_ap": 6.0, "def_mult": 1.0, "has_facing": false, "default_facing": 5, "ammo": 4, "can_drag": false, "orders": ["feint", "volley", "ambush", "melee", "overwatch", "entrench"], "modifiers": [{"order": "melee", "value": 2, "label": "大刀连白刃", "requires_active_step": "sword"}], "suppression_recovery": 1},
		"mg_platoon": {"name": "团属重火力排", "faction": "player", "tags": ["mg", "mortar", "infantry"], "strength": 80, "steps": ["mg", "inf", "mortar", "inf"], "max_ap": 6.0, "def_mult": 1.05, "has_facing": true, "default_facing": 5, "ammo": 8, "can_drag": false, "orders": ["feint", "mg_suppress", "grenadier", "ambush", "melee", "overwatch", "entrench"], "modifiers": [{"order": "melee", "value": -1, "label": "重火力排白刃弱"}], "suppression_recovery": 1},
		"jp_truck_gun": {"name": "炮车（载九二式步兵炮）", "faction": "enemy", "tags": ["vehicle", "truck", "convoy"], "strength": 60, "steps": ["vehicle", "vehicle", "vehicle"], "max_ap": 8.0, "def_mult": 1.0, "has_facing": true, "default_facing": 0, "ammo": 99, "road_only": true, "spawns_wreck": true, "orders": ["feint"], "suppression_recovery": 1, "on_destroyed": {"spawn_asset": "type92_gun", "count": 1, "spawn_wreck": true}},
		"jp_truck_supply": {"name": "粮弹卡车", "faction": "enemy", "tags": ["vehicle", "truck", "convoy"], "strength": 60, "steps": ["vehicle", "vehicle", "vehicle"], "max_ap": 8.0, "def_mult": 1.0, "has_facing": true, "default_facing": 0, "ammo": 99, "road_only": true, "spawns_wreck": true, "orders": ["feint"], "suppression_recovery": 1, "on_destroyed": {"spawn_asset": "supply_crate", "count": 2, "spawn_wreck": true}},
		"jp_sidecar": {"name": "边三轮摩托（机枪）", "faction": "enemy", "tags": ["vehicle", "motorcycle", "convoy", "mg"], "strength": 40, "steps": ["armor", "vehicle"], "max_ap": 8.0, "def_mult": 1.05, "has_facing": true, "default_facing": 0, "ammo": 99, "spawns_wreck": true, "delay_reinforcement": 1, "orders": ["feint", "mg_suppress", "overwatch"], "suppression_recovery": 1, "on_destroyed": {"spawn_wreck": true, "delay_reinforcement": 1}},
		"jp_escort_squad": {"name": "护卫步兵分队（带掷弹筒）", "faction": "enemy", "tags": ["enemy_inf", "infantry", "grenadier", "mortar", "escort"], "strength": 80, "steps": ["inf", "inf", "mortar", "inf"], "max_ap": 6.0, "def_mult": 1.2, "has_facing": false, "default_facing": 2, "ammo": 99, "orders": ["feint", "volley", "melee", "grenadier", "overwatch", "entrench"], "suppression_recovery": 1},
		"jp_blockhouse": {"name": "砖石炮楼守备队", "faction": "enemy", "tags": ["static", "blockhouse", "mg"], "strength": 80, "steps": ["mg", "inf", "mg", "inf"], "max_ap": 6.0, "def_mult": 1.5, "has_facing": true, "default_facing": 3, "ammo": 99, "immobile": true, "delay_reinforcement": 1, "orders": ["feint", "mg_suppress", "overwatch"], "suppression_recovery": 2, "on_destroyed": {"terrain_to": "V_RUIN", "drop_loot": "codebook", "stop_alert_tick": true, "delay_reinforcement": 1}},
		"jp_motor_squad": {"name": "摩托化步兵分队", "faction": "enemy", "tags": ["enemy_inf", "infantry", "motorized", "grenadier", "mortar", "reinforcement"], "strength": 80, "steps": ["inf", "inf", "mortar", "inf"], "max_ap": 6.0, "def_mult": 1.2, "has_facing": false, "default_facing": 3, "ammo": 99, "orders": ["feint", "volley", "melee", "grenadier", "overwatch", "entrench"], "suppression_recovery": 1},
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
		{"id": "c1_1", "name": "一营一连", "template": "inf_company", "strength": 100, "veterancy": 1, "ammo": 6, "steps": ["inf", "inf", "mg", "inf", "inf"]},
		{"id": "c1_2", "name": "一营二连", "template": "inf_company", "strength": 100, "veterancy": 0, "ammo": 6, "steps": ["inf", "inf", "eng", "inf", "inf"]},
		{"id": "sword", "name": "大刀突击连", "template": "sword_company", "strength": 100, "veterancy": 2, "ammo": 4, "steps": ["inf", "inf", "sword", "inf", "sword"]},
		{"id": "hmg", "name": "团属重火力排", "template": "mg_platoon", "strength": 80, "veterancy": 1, "ammo": 8, "steps": ["mg", "inf", "mortar", "inf"]},
	]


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
		"player_deploy": [[4, 4], [5, 4], [7, 4], [8, 4], [3, 3], [6, 3], [3, 4], [6, 4]],
		"extraction": [[0, 0], [1, 0], [2, 0], [0, 1], [1, 1]],
		"turn_limit": 14,
		"convoy_speed": 4,
		"reinforcement": {"base_round": 9, "warn_ahead": 3, "min_warn_ahead": 2, "earliest_round": 5, "thresholds": [4, 8, 12], "entry": [[13, 6]], "composition": ["jp_motor_squad", "jp_motor_squad"]},
		"enemies": [
			{"id": "convoy_moto", "template": "jp_sidecar", "at": [2, 6], "role": "convoy", "facing": 0},
			{"id": "truck_gun", "template": "jp_truck_gun", "at": [1, 6], "role": "convoy", "facing": 0},
			{"id": "truck_supply", "template": "jp_truck_supply", "at": [0, 6], "role": "convoy", "facing": 0},
			{"id": "escort_1", "template": "jp_escort_squad", "at": [1, 7], "role": "escort"},
			{"id": "blockhouse", "template": "jp_blockhouse", "at": [12, 5], "role": "static", "facing": 3},
		],
		"convoy_route": [[0, 6], [1, 6], [2, 6], [3, 6], [4, 6], [5, 6], [6, 6], [7, 6], [8, 6], [9, 6], [10, 6], [11, 6], [12, 6], [13, 6]],
		"loot": [{"item": "medicine", "at": [4, 7]}],
		"objectives": [
			{"id": "capture_gun", "kind": "primary", "label": "缴获九二式步兵炮", "source": "truck_gun", "asset": "type92_gun", "count": 1},
			{"id": "destroy_blockhouse", "kind": "secondary", "label": "拔除炮楼", "target": "blockhouse"},
			{"id": "extract_supplies", "kind": "secondary", "label": "拖回粮弹箱", "source": "truck_supply", "asset": "supply_crate", "count": 2},
		],
	}
