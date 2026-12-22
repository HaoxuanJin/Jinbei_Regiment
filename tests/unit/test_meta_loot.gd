extends TestCase
## LootTable 单元测试（content）。


func test_loot_determinism() -> void:
	var r1: SimRng = SimRng.new(777)
	var r2: SimRng = SimRng.new(777)
	for tpl: StringName in [&"jp_escort_squad", &"jp_blockhouse", &"jp_sidecar", &"jp_truck_gun"]:
		assert_eq(LootTable.roll(r1, tpl), LootTable.roll(r2, tpl), "同种子掉落必须一致: " + str(tpl))


func test_loot_all_enemy_templates_covered() -> void:
	var units: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/units.json")) as Dictionary
	for k: Variant in units.keys():
		var u: Dictionary = units[k] as Dictionary
		if str(u.get("faction", "")) == "enemy":
			assert_true(LootTable.has_table(StringName(str(k))), "敌军模板缺少掉落表: " + str(k))


func test_loot_items_valid_and_merged() -> void:
	var items: Dictionary = LootTable.get_items()
	var rng: SimRng = SimRng.new(42)
	var templates: Array[StringName] = [
		&"jp_escort_squad", &"jp_motor_squad", &"jp_sidecar",
		&"jp_truck_gun", &"jp_truck_supply", &"jp_blockhouse", &"unknown_tpl",
	]
	var total_dropped: int = 0
	for tpl: StringName in templates:
		for i: int in range(25):
			var drops: Array[Dictionary] = LootTable.roll(rng, tpl)
			var seen: Dictionary = {}
			for d: Dictionary in drops:
				var id: String = str(d.get("item", ""))
				assert_has(items, id, "掉落物品必须在 items.json 中: " + id)
				assert_false(seen.has(id), "同一次掉落不应出现重复 item 键: " + id)
				seen[id] = true
				assert_gt(float(int(d.get("count", 0))), 0.0, "掉落数量必须 > 0")
				assert_gt(float(str(d.get("name", "")).length()), 0.0, "掉落物品名非空")
				total_dropped += 1
	assert_gt(float(total_dropped), 50.0, "多次抽取应产出有效战利品")
