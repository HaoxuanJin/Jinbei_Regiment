extends SceneTree
## 零依赖单元测试运行器：递归发现 tests/unit/**/test_*.gd，执行全部 test_ 前缀方法，汇总结果，失败退出码 1。

const ROOT_DIR: String = "res://tests/unit"


func _init() -> void:
	var files: Array[String] = []
	_discover(ROOT_DIR, files)
	files.sort()

	var total: int = 0
	var passed: int = 0
	var failed: int = 0
	var failed_cases: Array[String] = []

	for path: String in files:
		var res: Resource = load(path)
		if res == null or not (res is Script):
			failed += 1
			total += 1
			var err_msg: String = "%s: 无法加载脚本" % path
			failed_cases.append(err_msg)
			printerr("[FAIL] " + err_msg)
			continue
		var script: Script = res as Script
		var inst: Variant = script.new()
		if inst == null:
			failed += 1
			total += 1
			var err_msg2: String = "%s: 实例化失败" % path
			failed_cases.append(err_msg2)
			printerr("[FAIL] " + err_msg2)
			continue
		var methods: Array[Dictionary] = _find_test_methods(script)
		if methods.is_empty():
			continue
		print("--- %s (%d tests) ---" % [path, methods.size()])
		for m: Dictionary in methods:
			var mname: String = str(m["name"])
			var argc: int = (m["args"] as Array).size()
			total += 1
			var ctx: TestCase = TestCase.new()
			if inst is TestCase:
				(inst as TestCase).reset_failures()
			if inst.has_method("before_each"):
				inst.call("before_each")
			var ret: Variant = null
			if argc == 1:
				ret = inst.call(mname, ctx)
			else:
				ret = inst.call(mname)
			if inst.has_method("after_each"):
				inst.call("after_each")

			var errs: Array[String] = []
			if inst is TestCase:
				for e: String in (inst as TestCase).get_failures():
					errs.append(e)
			for e2: String in ctx.get_failures():
				errs.append(e2)
			if ret is String and str(ret) != "":
				errs.append(str(ret))
			elif ret is bool and not bool(ret):
				errs.append("returned false")
			elif ret is Array and not (ret as Array).is_empty():
				for item: Variant in ret as Array:
					errs.append(str(item))

			if errs.is_empty():
				passed += 1
				print("  [PASS] %s" % mname)
			else:
				failed += 1
				var label: String = "%s::%s" % [path, mname]
				failed_cases.append(label)
				printerr("  [FAIL] %s" % mname)
				for e3: String in errs:
					printerr("         - %s" % e3)

	print("========================================")
	print("Tests: %d total, %d passed, %d failed" % [total, passed, failed])
	if not failed_cases.is_empty():
		print("Failed cases:")
		for fc: String in failed_cases:
			print("  - " + fc)
	quit(0 if failed == 0 and total > 0 else 1)


func _discover(dir_path: String, out: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not fname.begins_with("."):
			var full: String = dir_path.path_join(fname)
			if dir.current_is_dir():
				_discover(full, out)
			elif fname.begins_with("test_") and fname.ends_with(".gd"):
				out.append(full)
		fname = dir.get_next()
	dir.list_dir_end()


func _find_test_methods(script: Script) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m: Dictionary in script.get_script_method_list():
		var mname: String = str(m.get("name", ""))
		if mname.begins_with("test_"):
			out.append(m)
	return out
