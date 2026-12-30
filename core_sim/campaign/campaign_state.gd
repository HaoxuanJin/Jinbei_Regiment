class_name CampaignState
extends RefCounted
## M3.1 晋西北根据地战役全局状态（纯数据 + JSON 序列化，零 UI/Node 依赖）。
## 包含：旬数、硬核 6 资源（人力/粮食/弹药/钢铁工料/药品/声望）、缺粮标记、7 设施等级、
## 5 支初始常备编制（含疲劳/经验/特种步数/携行配件）、军械仓库、旅部电报队列、团史碑文与任务板。

const RESOURCE_KEYS: Array[String] = ["manpower", "grain", "ammo", "steel", "medicine", "prestige"]

var schema_version: int = 1
var campaign_id: String = "jinbei_1939"
var turn_xun: int = 1                      # 民国二十八年秋 第 N 旬
var rng_seed: int = 193909
var battles_fought: int = 0
var victories: int = 0
var starving: bool = false                 # 上旬口粮不足触发全团饥疲
var next_alert_modifier: int = 0           # 密码本/情报降低下战开局警戒

## 硬核 6 资源
var resources: Dictionary = {
	"manpower": 18,   # 人力（兵员）
	"grain": 32,      # 粮食（担）
	"ammo": 22,       # 弹药（箱）
	"steel": 14,      # 钢铁工料（斤）
	"medicine": 6,    # 药品（份）
	"prestige": 80,   # 边币 / 声望
}

## 7 座根据地设施等级（M4 激活 5 核心 Lv1：团部/操练场/军械库/医院/教导队，其余 2 座 Lv0 占位）
var facilities: Dictionary = {
	"hq_cave": 1,
	"drill_ground": 1,
	"arsenal": 1,
	"hospital": 1,
	"academy": 1,
	"coop": 0,
	"militia_tree": 0,
}

## M4.2 教导队在训稀缺特种兵队列：[{kind, item_id, name, ready_xun}]
var academy_queue: Array[Dictionary] = []

## M4.3 团部战术卡库存与本战携带槽：card_id -> count / Array[String]
var tactical_cards_stock: Dictionary = {}
var equipped_cards: Array[String] = []

## 现役与历史编制池：[{id, name, template, steps, max_steps, xp, veterancy, ammo, max_ammo, fatigue, status, commander, equipment}]
var roster: Array[Dictionary] = []

## 军械仓库：item_id -> count
var warehouse: Dictionary = {}

## 旅部电报队列：[{id, kind, title, body, choices: [{id, label, desc}]}]
var pending_telegrams: Array[Dictionary] = []

## 团史碑文：[{xun, unit_name, commander_name, fate, level_id}]
var memorial: Array[Dictionary] = []

## 本旬作战任务板：[{id, level_id, name, reward_hint, difficulty}]
var mission_board: Array[Dictionary] = []


static func create_new(p_seed: int = 193909) -> CampaignState:
	var st: CampaignState = CampaignState.new()
	st.rng_seed = p_seed
	var rng: SimRng = SimRng.new(p_seed)
	var templates: Dictionary = LevelLoader.load_unit_templates()
	var base_roster: Array = LevelLoader.load_roster()
	# 初始 4 支主力 + 第 5 支「二营一连（新兵步兵连）」天然构成 XCOM 式轮换编制池
	var init_entries: Array = base_roster.duplicate(true)
	init_entries.append({
		"id": "c2_1", "name": "二营一连", "template": "inf_company",
		"strength": 80, "veterancy": 0, "ammo": 5,
		"steps": ["inf", "inf", "inf", "inf"],
	})
	for raw: Variant in init_entries:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var tpl_id: String = str(d.get("template", "inf_company"))
		var tpl: Dictionary = templates.get(tpl_id, {})
		var tags: Array = tpl.get("tags", [])
		var steps_arr: Array[String] = []
		# M4.2 稀缺特种兵初始编制：第 1 旬全团仅留 1 枚 [E]（一营一连）+ 1 枚 [M]（重火力排），0 [AT] / 0 [●]
		var uid_s: String = str(d.get("id", ""))
		if uid_s == "c1_1":
			steps_arr = ["eng", "inf", "inf", "inf", "inf"]
		elif uid_s == "c1_2":
			steps_arr = ["inf", "inf", "inf", "inf", "inf"]
		elif uid_s == "hmg":
			steps_arr = ["mg", "inf", "inf", "inf"]
		elif uid_s == "sword":
			steps_arr = ["sword", "inf", "inf", "inf", "inf"]
		else:
			for s: Variant in d.get("steps", tpl.get("steps", ["inf", "inf", "inf", "inf"])):
				steps_arr.append(str(s))
		var vet: int = int(d.get("veterancy", 0))
		var max_st: int = maxi(steps_arr.size(), (tpl.get("steps", []) as Array).size())
		var max_am: int = int(tpl.get("ammo", 6))
		st.roster.append({
			"id": str(d.get("id", "")),
			"name": str(d.get("name", tpl.get("name", "步兵连"))),
			"template": tpl_id,
			"steps": steps_arr,
			"max_steps": max_st,
			"xp": vet * 100,
			"veterancy": vet,
			"ammo": int(d.get("ammo", max_am)),
			"max_ammo": max_am,
			"fatigue": 0,
			"status": "active",
			"commander": BaseSupportContext.generate_commander(rng, tags),
			"equipment": [],
		})
	# 初始军械仓库（含少量土法起家物资供上手体验）
	st.warehouse = {
		"arisaka_rifle": 1,
		"stone_mine": 1,
		"grenades": 1,
	}
	# M4.3 初始配发 1 张《吹响冲锋号》与 1 张《集束手榴弹》供首战上手体验
	st.tactical_cards_stock = {
		"charge_bugle": 1,
		"bundle_grenade": 1,
	}
	st.equipped_cards = ["charge_bugle", "bundle_grenade"]
	st.refresh_mission_board()
	return st


func get_unit(unit_id: String) -> Dictionary:
	for u: Dictionary in roster:
		if str(u.get("id", "")) == unit_id:
			return u
	return {}


func active_roster() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for u: Dictionary in roster:
		if str(u.get("status", "active")) == "active":
			out.append(u)
	return out


func total_active_steps() -> int:
	var n: int = 0
	for u: Dictionary in active_roster():
		n += (u.get("steps", []) as Array).size()
	return n


func get_resource(key: String) -> int:
	return int(resources.get(key, 0))


func add_resource(key: String, delta: int) -> void:
	if not resources.has(key):
		resources[key] = 0
	resources[key] = maxi(0, int(resources[key]) + delta)


func can_afford(cost: Dictionary) -> bool:
	for k: Variant in cost.keys():
		if get_resource(str(k)) < int(cost[k]):
			return false
	return true


func pay_cost(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for k: Variant in cost.keys():
		add_resource(str(k), -int(cost[k]))
	return true


func add_item(item_id: String, count: int = 1) -> void:
	if item_id == "" or count <= 0:
		return
	warehouse[item_id] = int(warehouse.get(item_id, 0)) + count


func consume_item(item_id: String, count: int = 1) -> bool:
	var cur: int = int(warehouse.get(item_id, 0))
	if cur < count:
		return false
	var rem: int = cur - count
	if rem <= 0:
		warehouse.erase(item_id)
	else:
		warehouse[item_id] = rem
	return true


func facility_level(fid: String) -> int:
	return int(facilities.get(fid, 0))


func refresh_mission_board() -> void:
	mission_board = [
		{
			"id": "m_l01_x%d" % turn_xun,
			"level_id": "l01_convoy_ambush",
			"name": "伏击日军公路运输队与拔除炮楼",
			"reward_hint": "主产：九二式步兵炮 · 弹药 · 粮弹 · 密码本",
			"difficulty": "标准",
		},
		{
			"id": "m_l02_x%d" % turn_xun,
			"level_id": "l02_night_depot",
			"name": "夜袭日伪粮药据点",
			"reward_hint": "主产：粮食 · 药品 · 钢铁工料",
			"difficulty": "潜行夜袭",
		},
		{
			"id": "m_l03_x%d" % turn_xun,
			"level_id": "l03_counter_sweep",
			"name": "反扫荡沟壑阻击与掩护转移",
			"reward_hint": "主产：人力（民兵新兵） · 声望 · 轻武器",
			"difficulty": "高危阻击",
		},
		{
			"id": "m_l04_x%d" % turn_xun,
			"level_id": "l04_armored_column",
			"name": "大地图：伏击日军装甲纵队与村镇营救（22×14）",
			"reward_hint": "主产：九二式步兵炮 · 钢铁 · 药品 · 高额声望（含日军豆丁坦克与装甲车！）",
			"difficulty": "甲级硬仗",
		},
	]


func to_dict() -> Dictionary:
	return {
		"schema_version": schema_version,
		"campaign_id": campaign_id,
		"turn_xun": turn_xun,
		"rng_seed": rng_seed,
		"battles_fought": battles_fought,
		"victories": victories,
		"starving": starving,
		"next_alert_modifier": next_alert_modifier,
		"resources": resources.duplicate(true),
		"facilities": facilities.duplicate(true),
		"roster": roster.duplicate(true),
		"warehouse": warehouse.duplicate(true),
		"pending_telegrams": pending_telegrams.duplicate(true),
		"memorial": memorial.duplicate(true),
		"mission_board": mission_board.duplicate(true),
		"academy_queue": academy_queue.duplicate(true),
		"tactical_cards_stock": tactical_cards_stock.duplicate(true),
		"equipped_cards": equipped_cards.duplicate(),
	}


static func from_dict(d: Dictionary) -> CampaignState:
	var st: CampaignState = CampaignState.new()
	st.schema_version = int(d.get("schema_version", 1))
	st.campaign_id = str(d.get("campaign_id", "jinbei_1939"))
	st.turn_xun = maxi(1, int(d.get("turn_xun", 1)))
	st.rng_seed = int(d.get("rng_seed", 193909))
	st.battles_fought = int(d.get("battles_fought", 0))
	st.victories = int(d.get("victories", 0))
	st.starving = bool(d.get("starving", false))
	st.next_alert_modifier = int(d.get("next_alert_modifier", 0))
	var res: Variant = d.get("resources", {})
	if res is Dictionary:
		for k: String in RESOURCE_KEYS:
			st.resources[k] = int((res as Dictionary).get(k, st.resources.get(k, 0)))
	var fac: Variant = d.get("facilities", {})
	if fac is Dictionary:
		for k2: Variant in (fac as Dictionary).keys():
			st.facilities[str(k2)] = int((fac as Dictionary)[k2])
	st.roster.clear()
	for u_v: Variant in d.get("roster", []):
		if u_v is Dictionary:
			var ud: Dictionary = (u_v as Dictionary).duplicate(true)
			for ik: String in ["max_steps", "xp", "veterancy", "ammo", "max_ammo", "fatigue"]:
				if ud.has(ik):
					ud[ik] = int(ud[ik])
			st.roster.append(ud)
	st.warehouse = {}
	var wh_raw: Variant = d.get("warehouse", {})
	if wh_raw is Dictionary:
		for wk: Variant in (wh_raw as Dictionary).keys():
			st.warehouse[str(wk)] = int((wh_raw as Dictionary)[wk])
	st.pending_telegrams.clear()
	for t_v: Variant in d.get("pending_telegrams", []):
		if t_v is Dictionary:
			st.pending_telegrams.append((t_v as Dictionary).duplicate(true))
	st.memorial.clear()
	for m_v: Variant in d.get("memorial", []):
		if m_v is Dictionary:
			var md: Dictionary = (m_v as Dictionary).duplicate(true)
			if md.has("xun"):
				md["xun"] = int(md["xun"])
			st.memorial.append(md)
	st.mission_board.clear()
	for mb_v: Variant in d.get("mission_board", []):
		if mb_v is Dictionary:
			st.mission_board.append((mb_v as Dictionary).duplicate(true))
	st.academy_queue.clear()
	for aq_v: Variant in d.get("academy_queue", []):
		if aq_v is Dictionary:
			var aqd: Dictionary = (aq_v as Dictionary).duplicate(true)
			if aqd.has("ready_xun"):
				aqd["ready_xun"] = int(aqd["ready_xun"])
			st.academy_queue.append(aqd)
	st.tactical_cards_stock.clear()
	var tcs: Variant = d.get("tactical_cards_stock", {})
	if tcs is Dictionary:
		for ck: Variant in (tcs as Dictionary).keys():
			st.tactical_cards_stock[str(ck)] = int((tcs as Dictionary)[ck])
	st.equipped_cards.clear()
	for ec_v: Variant in d.get("equipped_cards", []):
		st.equipped_cards.append(str(ec_v))
	if st.mission_board.is_empty():
		st.refresh_mission_board()
	return st


func to_json() -> String:
	return JSON.stringify(to_dict(), "\t")


static func from_json(text: String) -> CampaignState:
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return CampaignState.from_dict(parsed as Dictionary)
	return null
