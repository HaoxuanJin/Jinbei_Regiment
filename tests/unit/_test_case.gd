class_name TestCase
extends RefCounted
## 单元测试基类（可被 tests/unit/**/test_*.gd 继承，也可不继承直接接收 TestCase 参数或返回错误字符串）。

var _failures: Array[String] = []


func reset_failures() -> void:
	_failures.clear()


func get_failures() -> Array[String]:
	return _failures


func fail(msg: String) -> void:
	_failures.append(msg)


func assert_true(cond: bool, msg: String = "expected true") -> void:
	if not cond:
		_failures.append(msg)


func assert_false(cond: bool, msg: String = "expected false") -> void:
	if cond:
		_failures.append(msg)


func assert_eq(actual: Variant, expected: Variant, msg: String = "") -> void:
	if actual != expected:
		var prefix: String = (msg + ": ") if msg != "" else ""
		_failures.append("%sexpected %s, got %s" % [prefix, str(expected), str(actual)])


func assert_ne(actual: Variant, unexpected: Variant, msg: String = "") -> void:
	if actual == unexpected:
		var prefix: String = (msg + ": ") if msg != "" else ""
		_failures.append("%sexpected != %s" % [prefix, str(unexpected)])


func assert_near(actual: float, expected: float, eps: float = 1e-5, msg: String = "") -> void:
	if absf(actual - expected) > eps:
		var prefix: String = (msg + ": ") if msg != "" else ""
		_failures.append("%sexpected %f (+/- %f), got %f" % [prefix, expected, eps, actual])


func assert_gt(actual: float, bound: float, msg: String = "") -> void:
	if not (actual > bound):
		var prefix: String = (msg + ": ") if msg != "" else ""
		_failures.append("%sexpected %s > %s" % [prefix, str(actual), str(bound)])


func assert_ge(actual: float, bound: float, msg: String = "") -> void:
	if not (actual >= bound):
		var prefix: String = (msg + ": ") if msg != "" else ""
		_failures.append("%sexpected %s >= %s" % [prefix, str(actual), str(bound)])


func assert_has(container: Variant, key: Variant, msg: String = "") -> void:
	var ok: bool = false
	if container is Dictionary:
		ok = (container as Dictionary).has(key)
	elif container is Array:
		ok = (container as Array).has(key)
	if not ok:
		var prefix: String = (msg + ": ") if msg != "" else ""
		_failures.append("%smissing %s" % [prefix, str(key)])
