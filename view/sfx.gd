class_name Sfx
extends RefCounted
## 音效调用点：转发到 content 的 AudioBank（res://audio/audio_bank.gd）。

const BANK_PATH: String = "res://audio/audio_bank.gd"
const ALIASES: Dictionary = {
	&"mg": &"mg_burst",
	&"bugle": &"bugle_charge",
	&"melee": &"grenade",
	&"move": &"piece_place",
	&"loot": &"loot_pickup",
	&"overwatch_set": &"overwatch_set",
	&"shatter": &"shatter",
	&"dig": &"dig",
}

static var _checked: bool = false
static var _script: Script = null
static var _instance: Node = null
static var host: Node = null


static func _ensure() -> Node:
	if _instance != null and is_instance_valid(_instance):
		return _instance
	if not _checked:
		_checked = true
		if ResourceLoader.exists(BANK_PATH):
			_script = load(BANK_PATH)
	if _script == null or host == null or not is_instance_valid(host):
		return null
	var obj: Object = _script.new()
	if obj is Node:
		_instance = obj as Node
		host.add_child(_instance)
		if _instance.has_method(&"set_volume_linear"):
			_instance.call(&"set_volume_linear", ViewSettings.sfx_volume)
	return _instance


static func play(id: StringName) -> void:
	var inst: Node = _ensure()
	if inst == null:
		return
	var mapped: StringName = ALIASES.get(id, id)
	if inst.has_method(&"play"):
		inst.call(&"play", mapped)


static func play_for_event(ev: Dictionary) -> void:
	var inst: Node = _ensure()
	if inst == null:
		return
	if inst.has_method(&"play_for_event"):
		inst.call(&"play_for_event", ev)


static func sync_volume() -> void:
	if _instance != null and is_instance_valid(_instance) and _instance.has_method(&"set_volume_linear"):
		_instance.call(&"set_volume_linear", ViewSettings.sfx_volume)


static func reset() -> void:
	_instance = null
