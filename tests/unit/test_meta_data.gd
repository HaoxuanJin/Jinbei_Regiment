extends TestCase
## data/*.json 与关卡 l01_convoy_ambush.json 契约完整性测试（content）。


func _load_dict(path: String) -> Dictionary:
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(v is Dictionary, path + " 应解析为 Dictionary")
	return v as Dictionary if v is Dictionary else {}


func test_level_l01_geometry_and_refs() -> void:
	var terrain: Dictionary = _load_dict("res://data/terrain.json")
	var units: Dictionary = _load_dict("res://data/units.json")
	var items: Dictionary = _load_dict("res://data/items.json")
	var lvl: Dictionary = _load_dict("res://data/levels/l01_convoy_ambush.json")

	var w: int = int(lvl.get("width", 0))
	var h: int = int(lvl.get("height", 0))
	assert_eq(w, 14, "关卡宽度应为 14")
	assert_eq(h, 10, "关卡高度应为 10")

	var rows: Array = lvl.get("terrain", []) as Array
	assert_eq(rows.size(), h, "地形行数应等于 height")
	for r: int in range(h):
		var row_str: String = str(rows[r])
		assert_eq(row_str.length(), w, "第 %d 行长度应为 %d" % [r, w])
		for c: int in range(w):
			assert_has(terrain, row_str.substr(c, 1), "未知地形码")

	# 车队路线：全在公路上、逐步相邻、终点在东缘
	var route: Array = lvl.get("convoy_route", []) as Array
	assert_ge(float(route.size()), 10.0, "车队路线长度合理")
	var prev_axial: Vector2i = Vector2i(999, 999)
	for i: int in range(route.size()):
		var pt: Array = route[i] as Array
		var col: int = int(pt[0])
		var row: int = int(pt[1])
		assert_eq(str(rows[row]).substr(col, 1), "R", "车队路线必须在公路 R 上")
		var ax: Vector2i = HexUtil.offset_to_axial(Vector2i(col, row))
		if i > 0:
			assert_eq(HexUtil.distance(prev_axial, ax), 1, "车队路线相邻格距离应为 1")
		prev_axial = ax
	var last_pt: Array = route[route.size() - 1] as Array
	assert_eq(int(last_pt[0]), w - 1, "车队路线终点应在东边缘")

	# 部署区全在隐蔽地形
	for pt_v: Variant in lvl.get("player_deploy", []) as Array:
		var pt: Array = pt_v as Array
		var code: String = str(rows[int(pt[1])]).substr(int(pt[0]), 1)
		assert_true(bool((terrain[code] as Dictionary).get("concealment", false)), "部署格应在隐蔽地形")

	# 撤离区全可通行
	var ext: Array = lvl.get("extraction", []) as Array
	assert_ge(float(ext.size()), 4.0, "撤离区 4~6 格")
	for pt_v: Variant in ext:
		var pt: Array = pt_v as Array
		var code: String = str(rows[int(pt[1])]).substr(int(pt[0]), 1)
		assert_true(bool((terrain[code] as Dictionary).get("passable", false)), "撤离格应可通行")

	# 敌军与增援模板引用有效
	for e_v: Variant in lvl.get("enemies", []) as Array:
		var e: Dictionary = e_v as Dictionary
		assert_has(units, str(e.get("template", "")), "敌军模板存在")
	var reinf: Dictionary = lvl.get("reinforcement", {}) as Dictionary
	for tpl_v: Variant in reinf.get("composition", []) as Array:
		assert_has(units, str(tpl_v), "增援模板存在")

	# 轻型战利品引用有效
	for l_v: Variant in lvl.get("loot", []) as Array:
		var l: Dictionary = l_v as Dictionary
		assert_has(items, str(l.get("item", "")), "战利品在 items.json 中")

	# 默认编制引用有效
	var roster: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_default.json"))
	assert_true(roster is Array and (roster as Array).size() == 4, "默认编制应为 4 个单位")
	for u_v: Variant in roster as Array:
		assert_has(units, str((u_v as Dictionary).get("template", "")), "默认编制模板存在")


func test_m1_5_data_contracts() -> void:
	var terrain: Dictionary = _load_dict("res://data/terrain.json")
	var units: Dictionary = _load_dict("res://data/units.json")
	var orders_doc: Dictionary = _load_dict("res://data/orders.json")
	var lvl: Dictionary = _load_dict("res://data/levels/l01_convoy_ambush.json")

	# M1.5 新增动态地形与穿插/破路规则
	for code: String in ["S_BURNT", "V_RUIN", "R_BROKEN"]:
		assert_has(terrain, code, "缺少 M1.5 地形: " + code)
	assert_false(bool((terrain["R_BROKEN"] as Dictionary).get("vehicle_passable", true)), "R_BROKEN 车辆不可通行")
	assert_near(float((terrain["G"] as Dictionary).get("gully_move_cost", 0.0)), 1.0, 1e-4, "沿暗沟 1.0 AP")
	assert_near(float((terrain["R"] as Dictionary).get("road_move_cost", 0.0)), 0.5, 1e-4, "沿公路 0.5 AP")

	# M1.5 6 AP 统一池与防御系数/朝向
	for k: Variant in units.keys():
		var u: Dictionary = units[k] as Dictionary
		assert_false(u.has("mp"), "M1.5 应移除旧 mp: " + str(k))
		assert_gt(float(u.get("max_ap", 0.0)), 0.0, "应有 max_ap: " + str(k))
		assert_gt(float(u.get("def_mult", 0.0)), 0.0, "应有 def_mult: " + str(k))
		assert_has(u, "has_facing", "应有 has_facing: " + str(k))
	assert_near(float((units["inf_company"] as Dictionary).get("drag_max_ap", 0.0)), 4.0, 1e-4, "拖拽上限 4 AP")
	assert_near(float((units["jp_truck_gun"] as Dictionary).get("max_ap", 0.0)), 8.0, 1e-4, "卡车 8 AP")

	# M1.5 纯 UoC2 结算与新指令
	assert_false(orders_doc.has("bands"), "M1.5 应移除旧 2d6 区间表")
	assert_has(orders_doc, "uoc2", "应包含 uoc2 结算参数")
	var orders: Dictionary = orders_doc.get("orders", {}) as Dictionary
	for oid: String in ["feint", "volley", "mg_suppress", "ambush", "melee", "grenadier", "overwatch", "entrench", "sabotage_road"]:
		assert_has(orders, oid, "缺少指令: " + oid)
	assert_near(float((orders["feint"] as Dictionary).get("ap", 0.0)), 2.0, 1e-4, "佯攻 2 AP")
	assert_near(float((orders["volley"] as Dictionary).get("ap", 0.0)), 3.0, 1e-4, "齐射 3 AP")
	assert_near(float((orders["overwatch"] as Dictionary).get("ap", 0.0)), 2.0, 1e-4, "警戒 2 AP")

	# 关卡车队与炮楼初始朝向
	var checked_facing: int = 0
	for e_v: Variant in lvl.get("enemies", []) as Array:
		var e: Dictionary = e_v as Dictionary
		var eid: String = str(e.get("id", ""))
		if eid in ["convoy_moto", "truck_gun", "truck_supply", "blockhouse"]:
			assert_has(e, "facing", "敌方单位缺少初始朝向: " + eid)
			var f: int = int(e.get("facing", -1))
			assert_true(f >= 0 and f <= 5, "朝向应在 0..5: " + eid)
			checked_facing += 1
	assert_eq(checked_facing, 4, "车队 3 车与炮楼均应配置初始朝向")


func test_m2_5_steps_and_stragglers_contracts() -> void:
	var units: Dictionary = _load_dict("res://data/units.json")
	var orders_doc: Dictionary = _load_dict("res://data/orders.json")
	var lvl: Dictionary = _load_dict("res://data/levels/l01_convoy_ambush.json")
	var roster: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/roster_default.json")) as Array

	# 全部单位模板与默认编制均有 steps 步数队列
	for k: Variant in units.keys():
		var u: Dictionary = units[k] as Dictionary
		var steps: Variant = u.get("steps", [])
		assert_true(steps is Array and (steps as Array).size() >= 2, "模板应有 >=2 步数: " + str(k))
	assert_eq(roster.size(), 4, "默认编制 4 支部队")
	assert_eq((roster[0] as Dictionary).get("steps", []), ["inf", "inf", "mg", "inf", "inf"])
	assert_eq((roster[1] as Dictionary).get("steps", []), ["inf", "inf", "eng", "inf", "inf"])
	assert_eq((roster[2] as Dictionary).get("steps", []), ["inf", "inf", "sword", "inf", "sword"])
	assert_eq((roster[3] as Dictionary).get("steps", []), ["mg", "inf", "mortar", "inf"])

	# orders.json 特种步数锁、步数战力权重、溃军参数与工兵爆破炮楼
	assert_has(orders_doc, "step_weights", "应有 step_weights")
	assert_has(orders_doc, "stragglers", "应有 stragglers 配置")
	var orders: Dictionary = orders_doc.get("orders", {}) as Dictionary
	assert_eq(str((orders["mg_suppress"] as Dictionary).get("requires_active_step", "")), "mg")
	assert_eq(str((orders["sabotage_road"] as Dictionary).get("requires_active_step", "")), "eng")
	assert_eq(str((orders["grenadier"] as Dictionary).get("requires_active_step", "")), "mortar")
	var mods: Dictionary = orders_doc.get("modifiers", {}) as Dictionary
	assert_eq(int((mods["eng_vs_blockhouse"] as Dictionary).get("value", 0)), 3, "工兵爆破炮楼 +3")

	# 战前部署区 7~8 格
	var deploy: Array = lvl.get("player_deploy", []) as Array
	assert_ge(float(deploy.size()), 7.0, "player_deploy 应至少 7 格")


func test_m2_8_ranges_counter_and_descs() -> void:
	var terrain: Dictionary = _load_dict("res://data/terrain.json")
	var units: Dictionary = _load_dict("res://data/units.json")
	var orders_doc: Dictionary = _load_dict("res://data/orders.json")
	var orders: Dictionary = orders_doc.get("orders", {}) as Dictionary

	# M2.9 射程规则：常规与机枪均为 1 格（按 UoC2 统一赔率表双向结算），仅迫击炮/炮火为 2 格免反击
	for oid: String in ["feint", "volley", "ambush", "melee", "mg_suppress"]:
		var od: Dictionary = orders[oid] as Dictionary
		assert_eq(int(od.get("range", -1)), 1, oid + " 射程应为 1")
		assert_true(bool(od.get("has_counter", false)), oid + " 应标记 has_counter=true")
		assert_gt(float(od.get("counter_scale", 0.0)), 0.0, oid + " 应有 counter_scale > 0")
	for oid2: String in ["grenadier"]:
		var od2: Dictionary = orders[oid2] as Dictionary
		assert_eq(int(od2.get("range", -1)), 2, oid2 + " 射程应为 2")
		assert_false(bool(od2.get("has_counter", true)), oid2 + " 应标记 has_counter=false")

	# M2.8 全部指令、地形、单位模板均有清晰中文 desc 介绍
	for k: Variant in orders.keys():
		var od3: Dictionary = orders[k] as Dictionary
		assert_gt(float(str(od3.get("desc", "")).length()), 8.0, "指令缺少 desc: " + str(k))
	for k2: Variant in terrain.keys():
		var td: Dictionary = terrain[k2] as Dictionary
		assert_gt(float(str(td.get("desc", "")).length()), 10.0, "地形缺少 desc: " + str(k2))
		assert_has(td, "defense_bonus", "地形缺少正向 defense_bonus: " + str(k2))
	for k3: Variant in units.keys():
		var ud: Dictionary = units[k3] as Dictionary
		assert_gt(float(str(ud.get("desc", "")).length()), 10.0, "单位模板缺少 desc: " + str(k3))
