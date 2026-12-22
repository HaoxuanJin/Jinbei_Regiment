extends TestCase
## HexUtil 与 SimRng 单元测试。


func test_offset_axial_roundtrip() -> void:
	for row: int in range(10):
		for col: int in range(14):
			var off: Vector2i = Vector2i(col, row)
			var ax: Vector2i = HexUtil.offset_to_axial(off)
			var back: Vector2i = HexUtil.axial_to_offset(ax)
			assert_eq(back, off, "roundtrip (%d,%d)" % [col, row])


func test_hex_neighbors_and_distance() -> void:
	var c: Vector2i = Vector2i(3, 4)
	var ns: Array[Vector2i] = HexUtil.neighbors(c)
	assert_eq(ns.size(), 6, "6 neighbors")
	for n: Vector2i in ns:
		assert_eq(HexUtil.distance(c, n), 1, "neighbor distance == 1")
		assert_true(HexUtil.is_adjacent(c, n), "is_adjacent")
	assert_eq(HexUtil.distance(c, c), 0, "self distance == 0")
	assert_eq(HexUtil.distance(Vector2i(0, 0), Vector2i(3, -1)), 3, "distance (0,0)-(3,-1)")


func test_hex_world_roundtrip() -> void:
	for row: int in range(10):
		for col: int in range(14):
			var ax: Vector2i = HexUtil.offset_to_axial(Vector2i(col, row))
			var wp: Vector3 = HexUtil.to_world(ax, 1.2)
			assert_near(wp.y, 0.0, 1e-6, "world y == 0")
			var back: Vector2i = HexUtil.from_world(wp, 1.2)
			assert_eq(back, ax, "world roundtrip %s" % str(ax))


func test_hex_line_endpoints_and_length() -> void:
	var a: Vector2i = HexUtil.offset_to_axial(Vector2i(1, 2))
	var b: Vector2i = HexUtil.offset_to_axial(Vector2i(6, 5))
	var line: Array[Vector2i] = HexUtil.line(a, b)
	assert_eq(line.size(), HexUtil.distance(a, b) + 1, "line length == dist+1")
	assert_eq(line[0], a, "line start")
	assert_eq(line[line.size() - 1], b, "line end")
	for i: int in range(line.size() - 1):
		assert_eq(HexUtil.distance(line[i], line[i + 1]), 1, "line step contiguous")


func test_sim_rng_determinism_and_serialization() -> void:
	var r1: SimRng = SimRng.new(193909)
	var r2: SimRng = SimRng.new(193909)
	for _i: int in range(30):
		assert_eq(r1.roll_2d6(), r2.roll_2d6(), "same seed 2d6")
		assert_near(r1.randf(), r2.randf(), 1e-6, "same seed randf")
	var snap: Dictionary = r1.to_dict()
	var r3: SimRng = SimRng.from_dict(snap)
	for _j: int in range(20):
		assert_eq(r1.roll_2d6(), r3.roll_2d6(), "restored state 2d6")
		assert_eq(r1.randi_range(0, 100), r3.randi_range(0, 100), "restored state randi_range")
