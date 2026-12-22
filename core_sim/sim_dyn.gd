class_name SimDyn
extends RefCounted
## 动态调用其他成员模块的静态函数（避免对尚未交付文件的编译期依赖）。


static func load_script(path: String) -> Script:
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = load(path)
	return res as Script


static func has_static(script: Script, method: String) -> bool:
	if script == null:
		return false
	for m: Dictionary in script.get_script_method_list():
		if str(m.get("name", "")) == method:
			return true
	return false


## 调用 path 脚本上的静态函数；不存在返回 fallback
static func call_static(path: String, method: String, args: Array, fallback: Variant = null) -> Variant:
	var s: Script = load_script(path)
	if not has_static(s, method):
		return fallback
	return s.callv(method, args)
