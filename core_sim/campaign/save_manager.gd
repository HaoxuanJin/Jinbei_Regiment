class_name SaveManager
extends RefCounted
## M3.1 本地 JSON 存档管理器（支持 user://saves/slot_1..3.json 及单元测试自定义隔离目录）。

const DEFAULT_DIR: String = "user://saves"
const MAX_SLOTS: int = 3


static func slot_path(slot: int, base_dir: String = DEFAULT_DIR) -> String:
	return "%s/slot_%d.json" % [base_dir.rstrip("/"), clampi(slot, 1, MAX_SLOTS)]


static func save_slot(slot: int, state: CampaignState, base_dir: String = DEFAULT_DIR) -> bool:
	if state == null:
		return false
	DirAccess.make_dir_recursive_absolute(base_dir)
	var path: String = slot_path(slot, base_dir)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(state.to_json())
	f.close()
	return true


static func load_slot(slot: int, base_dir: String = DEFAULT_DIR) -> CampaignState:
	var path: String = slot_path(slot, base_dir)
	if not FileAccess.file_exists(path):
		return null
	var text: String = FileAccess.get_file_as_string(path)
	return CampaignState.from_json(text)


static func delete_slot(slot: int, base_dir: String = DEFAULT_DIR) -> bool:
	var path: String = slot_path(slot, base_dir)
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(path) == OK


static func list_slots(base_dir: String = DEFAULT_DIR) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: int in range(1, MAX_SLOTS + 1):
		var st: CampaignState = load_slot(s, base_dir)
		if st == null:
			out.append({"slot": s, "exists": false})
		else:
			out.append({
				"slot": s, "exists": true, "turn_xun": st.turn_xun,
				"battles_fought": st.battles_fought, "victories": st.victories,
				"active_units": st.active_roster().size(), "grain": st.get_resource("grain"),
				"prestige": st.get_resource("prestige"),
			})
	return out


static func autosave_path(base_dir: String = DEFAULT_DIR) -> String:
	return "%s/autosave.json" % base_dir.rstrip("/")


static func _slot_index(slot_name: String) -> int:
	if slot_name == "slot_2":
		return 2
	if slot_name == "slot_3":
		return 3
	return 1


static func save_campaign(state: CampaignState, slot_name: String = "autosave", base_dir: String = DEFAULT_DIR) -> String:
	if state == null:
		return ""
	if slot_name == "autosave":
		DirAccess.make_dir_recursive_absolute(base_dir)
		var path: String = autosave_path(base_dir)
		var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			return ""
		f.store_string(state.to_json())
		f.close()
		return path
	var s: int = _slot_index(slot_name)
	save_slot(s, state, base_dir)
	return slot_path(s, base_dir)


static func load_campaign(slot_name: String = "autosave", base_dir: String = DEFAULT_DIR) -> CampaignState:
	if slot_name == "autosave":
		var path: String = autosave_path(base_dir)
		if FileAccess.file_exists(path):
			return CampaignState.from_json(FileAccess.get_file_as_string(path))
		return load_slot(1, base_dir)
	return load_slot(_slot_index(slot_name), base_dir)


static func list_saves() -> Array[Dictionary]:
	var existing: Array[Dictionary] = []
	for d: Dictionary in list_slots():
		if bool(d.get("exists", false)):
			existing.append(d)
	return existing
