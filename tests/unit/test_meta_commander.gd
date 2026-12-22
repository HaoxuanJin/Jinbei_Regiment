extends TestCase
## CommanderGenerator 单元测试（content）。


func test_commander_determinism() -> void:
	var r1: SimRng = SimRng.new(12345)
	var r2: SimRng = SimRng.new(12345)
	for tags: Array in [[&"infantry_company"], [&"sword"], [&"mg"]]:
		var c1: Dictionary = CommanderGenerator.generate(r1, tags)
		var c2: Dictionary = CommanderGenerator.generate(r2, tags)
		assert_eq(c1, c2, "同种子连长必须完全一致")


func test_commander_schema_and_blacklist() -> void:
	var rng: SimRng = SimRng.new(99)
	var tag_sets: Array = [[&"infantry_company"], [&"sword"], [&"mg"], []]
	var forbidden: Array[String] = [
		"李云龙", "赵刚", "楚云飞", "孔捷", "丁伟", "张大彪", "魏大勇",
		"平安县", "李家坡", "苍云岭", "意大利炮", "亮剑",
	]
	for i: int in range(120):
		var c: Dictionary = CommanderGenerator.generate(rng, tag_sets[i % tag_sets.size()])
		var nm: String = str(c.get("name", ""))
		var org: String = str(c.get("origin", ""))
		assert_gt(float(nm.length()), 1.0, "姓名非空")
		assert_gt(float(org.length()), 10.0, "出身履历非空")
		assert_false(CommanderGenerator.is_blacklisted(nm), "姓名不应命中黑名单: " + nm)
		assert_false(CommanderGenerator.is_blacklisted(org), "履历不应命中黑名单: " + org)
		for bad: String in forbidden:
			assert_false(nm.contains(bad), "禁用词: " + bad)
			assert_false(org.contains(bad), "禁用词: " + bad)
		var traits: Variant = c.get("traits", [])
		assert_true(traits is Array and (traits as Array).size() >= 1, "至少 1 条词条")
		for tv: Variant in traits as Array:
			var t: Dictionary = tv as Dictionary
			assert_has(t, "id")
			assert_has(t, "label")
			assert_has(t, "desc")
			assert_has(t, "modifiers")
			assert_has(t, "special")


func test_commander_tag_eligibility() -> void:
	var rng: SimRng = SimRng.new(2026)
	var saw_mg_vet: bool = false
	for i: int in range(80):
		var c: Dictionary = CommanderGenerator.generate(rng, [&"mg"])
		assert_eq(str(c.get("rank", "")), "排长", "机枪排军衔应为排长")
		for tv: Variant in c.get("traits", []) as Array:
			var tid: String = str((tv as Dictionary).get("id", ""))
			assert_ne(tid, "marksman", "mg 不应获得神枪手")
			assert_ne(tid, "ox", "mg 不应获得老黄牛")
			if tid == "mg_veteran":
				saw_mg_vet = true
	assert_true(saw_mg_vet, "机枪排应能抽到机枪老把式")

	for i: int in range(40):
		var c2: Dictionary = CommanderGenerator.generate(rng, [&"sword"])
		for tv: Variant in c2.get("traits", []) as Array:
			var tid2: String = str((tv as Dictionary).get("id", ""))
			assert_ne(tid2, "mg_veteran", "大刀连不应获得机枪老把式")
			assert_ne(tid2, "ox", "大刀连不应获得老黄牛")


func test_commander_modifier_helpers() -> void:
	var cmd: Dictionary = {
		"name": "测试连长",
		"origin": "测试",
		"traits": [
			{"id": "bai_ren", "label": "白刃", "desc": "", "modifiers": {"melee": 1}, "special": {}},
			{"id": "hot_temper", "label": "急性子", "desc": "", "modifiers": {"melee": 1, "volley": -1}, "special": {}},
			{"id": "steady", "label": "稳如磐石", "desc": "", "modifiers": {}, "special": {"supp_recovery_bonus": 1}},
		],
	}
	assert_eq(CommanderGenerator.order_modifier(cmd, &"melee"), 2, "melee 修正应累加为 +2")
	assert_eq(CommanderGenerator.order_modifier(cmd, &"volley"), -1, "volley 修正应为 -1")
	assert_eq(CommanderGenerator.order_modifier(cmd, &"feint"), 0, "无修正指令为 0")
	var entries: Array[Dictionary] = CommanderGenerator.order_modifier_entries(cmd, &"melee")
	assert_eq(entries.size(), 2, "melee 应有 2 条修正明细")
	assert_eq(CommanderGenerator.special_value(cmd, "supp_recovery_bonus"), 1, "special 合计应为 1")
	assert_eq(CommanderGenerator.special_value(cmd, "nonexistent"), 0, "缺失 special 为 0")
