class_name CommanderGenerator
extends RefCounted
## 连长程序化生成器（content）。纯逻辑，随机只走 SimRng。
## 数据：res://data/commanders.json（姓名库/籍贯/出身/参军经历/战绩/战术词条，全部原创）。
## 输出：{name, origin, traits:[{id,label,desc,modifiers:{order_id:int},special:{key:int}}],
##        rank, age, hometown, background, nickname}
## 词条映射到 2d6：modifiers 直接作为该指令的骰盘修正；special 键见 data/commanders.json 的 special_keys。

const DATA_PATH: String = "res://data/commanders.json"
const SECOND_TRAIT_CHANCE: int = 45   # 百分比
const NICKNAME_CHANCE: int = 35       # 百分比
const MAX_NAME_TRIES: int = 16

static var _data: Dictionary = {}


static func get_data() -> Dictionary:
	if _data.is_empty():
		var text: String = FileAccess.get_file_as_string(DATA_PATH)
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			_data = parsed
		else:
			push_error("CommanderGenerator: 无法解析 %s" % DATA_PATH)
			_data = {"surnames": ["王"], "given_names": ["守义"], "blacklist": [], "hometowns": ["兴县"],
				"backgrounds": [{"id": "tenant", "text": "佃户出身", "bias": []}],
				"enlistments": ["民国二十六年秋参加游击队"], "deeds": ["作战勇敢"],
				"nickname_formats": ["人称「{n}」"], "traits": []}
	return _data


## 生成一名连长/排长。unit_tags 可为 Array[StringName] / Array[String]。
static func generate(rng: SimRng, unit_tags: Array) -> Dictionary:
	var data: Dictionary = get_data()
	var tags: Array[String] = _norm_tags(unit_tags)

	var name: String = _gen_name(rng, data)
	var bg: Dictionary = _pick(rng, data.get("backgrounds", []) as Array) as Dictionary
	# 出身可限定籍贯/参军经历（如老红军来自南方苏区、东北军旧部来自关外）
	var home_pool: Array = bg.get("hometowns", data.get("hometowns", [])) as Array
	var enlist_pool: Array = bg.get("enlistments", data.get("enlistments", [])) as Array
	var hometown: String = str(_pick(rng, home_pool))
	var enlist: String = str(_pick(rng, enlist_pool))
	var deed: String = str(_pick(rng, data.get("deeds", []) as Array))
	var origin: String = "%s人，%s；%s，%s。" % [hometown, str(bg.get("text", "")), enlist, deed]

	var bias: Array = bg.get("bias", []) as Array
	var traits: Array[Dictionary] = []
	var all_traits: Array = data.get("traits", []) as Array
	# 主词条：只从正面词条中抽
	var first: Dictionary = _pick_trait(rng, all_traits, tags, bias, [], false)
	if not first.is_empty():
		traits.append(_trait_out(first))
	# 副词条：可能是双刃剑
	if rng.randi_range(1, 100) <= SECOND_TRAIT_CHANCE:
		var taken: Array[String] = []
		for t: Dictionary in traits:
			taken.append(str(t["id"]))
		var second: Dictionary = _pick_trait(rng, all_traits, tags, bias, taken, true)
		if not second.is_empty():
			traits.append(_trait_out(second))

	var nickname: String = ""
	if rng.randi_range(1, 100) <= NICKNAME_CHANCE and not first.is_empty():
		var nicks: Array = first.get("nicknames", []) as Array
		if not nicks.is_empty():
			nickname = str(_pick(rng, nicks))

	var rank: String = "排长" if tags.has("mg") else "连长"
	var age: int = rng.randi_range(21, 36)

	var out: Dictionary = {
		"name": name,
		"origin": origin,
		"traits": traits,
		"rank": rank,
		"age": age,
		"hometown": hometown,
		"background": str(bg.get("id", "")),
		"nickname": nickname,
	}
	return out


## —— 供 sim / view 查询的辅助函数 ——

## 连长词条对某指令的骰盘修正总和。
static func order_modifier(commander: Dictionary, order: StringName) -> int:
	var total: int = 0
	for e: Dictionary in order_modifier_entries(commander, order):
		total += int(e["value"])
	return total


## 连长词条对某指令的修正明细：[{label:"连长·神枪手", value:1}]（可直接并入 AttackPreview.modifiers）。
static func order_modifier_entries(commander: Dictionary, order: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var key: String = str(order)
	var traits: Variant = commander.get("traits", [])
	if not (traits is Array):
		return out
	for t: Variant in traits:
		if not (t is Dictionary):
			continue
		var mods: Variant = (t as Dictionary).get("modifiers", {})
		if mods is Dictionary and (mods as Dictionary).has(key):
			var v: int = int((mods as Dictionary)[key])
			if v != 0:
				out.append({"label": "连长·%s" % str((t as Dictionary).get("label", "")), "value": v})
	return out


## 连长词条 special 某键的合计值（缺省 0）。
static func special_value(commander: Dictionary, key: String) -> int:
	var total: int = 0
	var traits: Variant = commander.get("traits", [])
	if not (traits is Array):
		return 0
	for t: Variant in traits:
		if not (t is Dictionary):
			continue
		var sp: Variant = (t as Dictionary).get("special", {})
		if sp is Dictionary and (sp as Dictionary).has(key):
			total += int((sp as Dictionary)[key])
	return total


## 名字是否命中黑名单（含子串）。
static func is_blacklisted(text: String) -> bool:
	for b: Variant in get_data().get("blacklist", []) as Array:
		if text.contains(str(b)):
			return true
	return false


## —— 内部 ——

static func _norm_tags(unit_tags: Array) -> Array[String]:
	var out: Array[String] = []
	for t: Variant in unit_tags:
		out.append(str(t))
	return out


static func _pick(rng: SimRng, arr: Array) -> Variant:
	if arr.is_empty():
		return ""
	return arr[rng.randi_range(0, arr.size() - 1)]


static func _gen_name(rng: SimRng, data: Dictionary) -> String:
	var surnames: Array = data.get("surnames", []) as Array
	var given: Array = data.get("given_names", []) as Array
	var name: String = ""
	for i: int in range(MAX_NAME_TRIES):
		name = str(_pick(rng, surnames)) + str(_pick(rng, given))
		if not is_blacklisted(name):
			return name
	return "王守义"


static func _trait_eligible(t: Dictionary, tags: Array[String]) -> bool:
	var any: Array = t.get("tags_any", []) as Array
	if not any.is_empty():
		var ok: bool = false
		for a: Variant in any:
			if tags.has(str(a)):
				ok = true
				break
		if not ok:
			return false
	for n: Variant in t.get("tags_none", []) as Array:
		if tags.has(str(n)):
			return false
	return true


static func _trait_weight(t: Dictionary, tags: Array[String], bias: Array) -> int:
	var w: int = int(t.get("weight", 1))
	var tw: Variant = t.get("tag_weights", {})
	if tw is Dictionary:
		for k: Variant in (tw as Dictionary).keys():
			if tags.has(str(k)):
				w += int((tw as Dictionary)[k])
	if bias.has(str(t.get("id", ""))):
		w += 12
	return maxi(w, 0)


static func _pick_trait(rng: SimRng, all_traits: Array, tags: Array[String], bias: Array,
		exclude: Array[String], allow_mixed: bool) -> Dictionary:
	var cands: Array[Dictionary] = []
	var weights: Array[int] = []
	var total: int = 0
	for tv: Variant in all_traits:
		if not (tv is Dictionary):
			continue
		var t: Dictionary = tv
		if exclude.has(str(t.get("id", ""))):
			continue
		if bool(t.get("mixed", false)) and not allow_mixed:
			continue
		if not _trait_eligible(t, tags):
			continue
		var w: int = _trait_weight(t, tags, bias)
		if w <= 0:
			continue
		cands.append(t)
		weights.append(w)
		total += w
	if cands.is_empty():
		return {}
	var x: int = rng.randi_range(0, total - 1)
	for i: int in range(cands.size()):
		x -= weights[i]
		if x < 0:
			return cands[i]
	return cands[cands.size() - 1]


static func _trait_out(t: Dictionary) -> Dictionary:
	var mods: Dictionary = {}
	var src_mods: Variant = t.get("modifiers", {})
	if src_mods is Dictionary:
		for k: Variant in (src_mods as Dictionary).keys():
			mods[str(k)] = int((src_mods as Dictionary)[k])
	var special: Dictionary = {}
	var src_sp: Variant = t.get("special", {})
	if src_sp is Dictionary:
		for k: Variant in (src_sp as Dictionary).keys():
			special[str(k)] = int((src_sp as Dictionary)[k])
	return {
		"id": str(t.get("id", "")),
		"label": str(t.get("label", "")),
		"desc": str(t.get("desc", "")),
		"modifiers": mods,
		"special": special,
	}
