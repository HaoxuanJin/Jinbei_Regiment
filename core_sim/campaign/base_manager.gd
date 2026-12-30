class_name BaseManager
extends RefCounted
## M3.1 晋西北根据地经营与战后整备纯逻辑管理器（无 UI 依赖，100% 单元测试可验证）。
## 涵盖：每旬口粮结算与缺粮判定、4 核心设施交互（团部电报/操练场整编/军械库造雷/野战医院休整补兵）、
## 设施 Lv1->Lv2 升级、战后 BattleSettlementReport 回写与 BaseSupportContext 构建。

const FACILITIES_PATH: String = "res://data/base_facilities.json"
const EQUIPMENT_PATH: String = "res://data/equipment.json"
const TACTICAL_CARDS_PATH: String = "res://data/tactical_cards.json"

static var _facilities_cache: Dictionary = {}
static var _equipment_cache: Dictionary = {}
static var _cards_cache: Dictionary = {}


static func facilities_data() -> Dictionary:
	if _facilities_cache.is_empty() and FileAccess.file_exists(FACILITIES_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(FACILITIES_PATH))
		if parsed is Dictionary:
			_facilities_cache = (parsed as Dictionary).get("facilities", {}) as Dictionary
	return _facilities_cache


static func equipment_data() -> Dictionary:
	if _equipment_cache.is_empty() and FileAccess.file_exists(EQUIPMENT_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(EQUIPMENT_PATH))
		if parsed is Dictionary:
			_equipment_cache = parsed as Dictionary
	return _equipment_cache


static func tactical_cards_data() -> Dictionary:
	if _cards_cache.is_empty() and FileAccess.file_exists(TACTICAL_CARDS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TACTICAL_CARDS_PATH))
		if parsed is Dictionary:
			_cards_cache = (parsed as Dictionary).get("cards", {}) as Dictionary
	return _cards_cache


static func _ok(msg: String, extra: Dictionary = {}) -> Dictionary:
	var d: Dictionary = {"ok": true, "msg": msg}
	for k: Variant in extra.keys():
		d[k] = extra[k]
	return d


static func _err(msg: String) -> Dictionary:
	return {"ok": false, "msg": msg}


# =====================================================================
# 1. 每旬口粮维护费与设施升级
# =====================================================================

## 按在编总步数计算每旬口粮消耗（每 5 步耗 3 担粮，最少 4 担）
static func grain_upkeep(state: CampaignState) -> int:
	var steps: int = state.total_active_steps()
	return maxi(4, ceili(float(steps) * 0.6))


static func max_deploy_count(state: CampaignState) -> int:
	return 5 if state.facility_level("hq_cave") >= 2 else 4


static func max_equip_slots(state: CampaignState) -> int:
	return 2 if state.facility_level("drill_ground") >= 2 else 1


static func max_card_slots(state: CampaignState) -> int:
	var slots: int = 2
	if state.facility_level("hq_cave") >= 2:
		slots += 1
	if state.facility_level("academy") >= 2:
		slots += 1
	return slots


static func max_hq_cp(state: CampaignState) -> int:
	var cp: int = 1
	if state.facility_level("hq_cave") >= 2:
		cp += 1
	if state.facility_level("academy") >= 2:
		cp += 1
	return cp


# =====================================================================
# M4.2 教导队：稀缺特种兵（[E]工兵 / [AT]反甲组）脱产集训（1 旬结业）
# =====================================================================

static func academy_training_cost(state: CampaignState, kind: String) -> Dictionary:
	var base_steel: int = 8 if kind == "eng" else 10
	var base_prestige: int = 40 if kind == "eng" else 50
	if state.facility_level("academy") >= 2:
		base_steel = maxi(1, roundi(float(base_steel) * 0.8))
		base_prestige = maxi(1, roundi(float(base_prestige) * 0.8))
	return {"steel": base_steel, "prestige": base_prestige}


static func start_academy_training(state: CampaignState, kind: String) -> Dictionary:
	if state.facility_level("academy") <= 0:
		return _err("教导队尚未开放")
	if not state.academy_queue.is_empty():
		return _err("教导队本旬已有在训稀缺特种兵（每旬限训 1 组）")
	if kind != "eng" and kind != "at":
		return _err("教导队仅可集训工兵(eng)或战防枪反甲组(at)")
	var cost: Dictionary = academy_training_cost(state, kind)
	if not state.pay_cost(cost):
		return _err("钢铁或声望不足，无法开班集训")
	var item_id: String = "eng_kit" if kind == "eng" else "at_rifle_kit"
	var cname: String = "工兵爆破具 [E]" if kind == "eng" else "战防枪反甲组 [AT]"
	state.academy_queue.append({
		"kind": kind, "item_id": item_id, "name": cname, "ready_xun": state.turn_xun + 1,
	})
	return _ok("教导队已开班集训 %s（第 %d 旬结业入库）" % [cname, state.turn_xun + 1])


# =====================================================================
# M4.3 团部战术卡：战前资源筹备与携行卡槽装配
# =====================================================================

static func buy_tactical_card(state: CampaignState, card_id: String) -> Dictionary:
	var cards: Dictionary = tactical_cards_data()
	if not cards.has(card_id):
		return _err("未知战术卡：" + card_id)
	var cdef: Dictionary = cards[card_id]
	var cost: Dictionary = cdef.get("cost", {})
	if not state.pay_cost(cost):
		return _err("资源不足，无法筹备该战术卡")
	state.tactical_cards_stock[card_id] = int(state.tactical_cards_stock.get(card_id, 0)) + 1
	return _ok("已筹备团部战术卡《%s》" % str(cdef.get("name", card_id)))


static func toggle_equip_card(state: CampaignState, card_id: String) -> Dictionary:
	var cards: Dictionary = tactical_cards_data()
	if not cards.has(card_id):
		return _err("未知战术卡")
	var cname: String = str((cards[card_id] as Dictionary).get("name", card_id))
	if state.equipped_cards.has(card_id):
		state.equipped_cards.erase(card_id)
		return _ok("已卸下战术卡《%s》" % cname)
	var cap: int = max_card_slots(state)
	if state.equipped_cards.size() >= cap:
		return _err("战术卡槽已满（上限 %d 张，升级团部窑洞/教导队 Lv2 可扩容）" % cap)
	if int(state.tactical_cards_stock.get(card_id, 0)) <= 0:
		return _err("库房无《%s》库存，请先消耗资源筹备" % cname)
	state.equipped_cards.append(card_id)
	return _ok("已携带战术卡《%s》出战" % cname)


static func upgrade_facility(state: CampaignState, fid: String) -> Dictionary:
	var ftable: Dictionary = facilities_data()
	if not ftable.has(fid):
		return _err("未知设施：" + fid)
	var fdef: Dictionary = ftable[fid]
	if not bool(fdef.get("m3_active", false)):
		return _err("该设施将在 M4 开放建设")
	var cur_lv: int = state.facility_level(fid)
	var max_lv: int = int(fdef.get("max_level", 2))
	if cur_lv >= max_lv:
		return _err("已达当前最高等级")
	var next_lv: int = cur_lv + 1
	var costs: Dictionary = fdef.get("upgrade_costs", {})
	var cost: Dictionary = costs.get(str(next_lv), {})
	if cost.is_empty():
		return _err("无升级配方")
	if not state.pay_cost(cost):
		return _err("资源不足，无法升级")
	state.facilities[fid] = next_lv
	return _ok("%s 升级至 Lv%d" % [str(fdef.get("name", fid)), next_lv], {"level": next_lv})


# =====================================================================
# 2. 操练场（特种兵牌编配 / 跨连重组 / 携行配件 / 弹药补给）
# =====================================================================

static func install_specialist(state: CampaignState, unit_id: String, item_id: String, slot_idx: int = -1) -> Dictionary:
	var u: Dictionary = state.get_unit(unit_id)
	if u.is_empty() or str(u.get("status", "")) != "active":
		return _err("无效的现役连队")
	var specs: Dictionary = equipment_data().get("specialist_upgrades", {})
	if not specs.has(item_id):
		return _err("该物品不可编配为特种兵牌")
	if int(state.warehouse.get(item_id, 0)) <= 0:
		return _err("军械库库存不足")
	var steps: Array = u.get("steps", [])
	var target_idx: int = slot_idx
	if target_idx < 0 or target_idx >= steps.size() or str(steps[target_idx]) != "inf":
		target_idx = -1
		for i: int in range(steps.size()):
			if str(steps[i]) == "inf":
				target_idx = i
				break
	if target_idx < 0:
		return _err("该连没有可替换的普通步兵圆点")
	var new_kind: String = str((specs[item_id] as Dictionary).get("step_kind", "mg"))
	state.consume_item(item_id, 1)
	steps[target_idx] = new_kind
	u["steps"] = steps
	return _ok("%s 已将第 %d 步升级为 [%s] 特种兵牌" % [str(u["name"]), target_idx + 1, new_kind], {"slot": target_idx, "kind": new_kind})


static func transfer_specialist(state: CampaignState, from_id: String, to_id: String, kind: String) -> Dictionary:
	if from_id == to_id:
		return _err("不能同连转移")
	var uf: Dictionary = state.get_unit(from_id)
	var ut: Dictionary = state.get_unit(to_id)
	if uf.is_empty() or ut.is_empty():
		return _err("无效连队")
	var sf: Array = uf.get("steps", [])
	var st: Array = ut.get("steps", [])
	var fi: int = sf.find(kind)
	if fi < 0 or kind == "inf":
		return _err("源连队缺少该特种兵牌")
	var ti: int = st.find("inf")
	if ti < 0:
		return _err("目标连队没有普通步兵圆点可承接")
	var free: bool = state.facility_level("drill_ground") >= 2
	if not free:
		if not state.pay_cost({"prestige": 10}):
			return _err("操练场 Lv1 跨连重组需消耗 10 声望")
	sf[fi] = "inf"
	st[ti] = kind
	uf["steps"] = sf
	ut["steps"] = st
	return _ok("已将 [%s] 特种兵牌由 %s 重组调配至 %s" % [kind, str(uf["name"]), str(ut["name"])])


static func equip_accessory(state: CampaignState, unit_id: String, item_id: String) -> Dictionary:
	var u: Dictionary = state.get_unit(unit_id)
	if u.is_empty() or str(u.get("status", "")) != "active":
		return _err("无效连队")
	var accs: Dictionary = equipment_data().get("accessories", {})
	if not accs.has(item_id):
		return _err("该物品不可作为连队携行配件")
	var eq: Array = u.get("equipment", [])
	var cap: int = max_equip_slots(state)
	if eq.size() >= cap:
		return _err("携行槽已满（当前上限 %d，升级操练场 Lv2 可扩至 2 槽）" % cap)
	if not state.consume_item(item_id, 1):
		return _err("军械库库存不足")
	eq.append(item_id)
	u["equipment"] = eq
	return _ok("%s 已携行 %s" % [str(u["name"]), str((accs[item_id] as Dictionary).get("name", item_id))])


static func unequip_accessory(state: CampaignState, unit_id: String, slot_idx: int) -> Dictionary:
	var u: Dictionary = state.get_unit(unit_id)
	if u.is_empty():
		return _err("无效连队")
	var eq: Array = u.get("equipment", [])
	if slot_idx < 0 or slot_idx >= eq.size():
		return _err("无效配件槽位")
	var item_id: String = str(eq[slot_idx])
	eq.remove_at(slot_idx)
	u["equipment"] = eq
	state.add_item(item_id, 1)
	return _ok("已卸下 %s 放回军械库" % item_id)


static func resupply_ammo(state: CampaignState, unit_id: String, amount: int = 1) -> Dictionary:
	var u: Dictionary = state.get_unit(unit_id)
	if u.is_empty() or str(u.get("status", "")) != "active":
		return _err("无效连队")
	var cur: int = int(u.get("ammo", 0))
	var cap: int = int(u.get("max_ammo", 6))
	var need: int = mini(maxi(1, amount), cap - cur)
	if need <= 0:
		return _err("弹药已满")
	if not state.pay_cost({"ammo": need}):
		return _err("根据地弹药库存不足")
	u["ammo"] = cur + need
	return _ok("%s 补充弹药 +%d（当前 %d/%d）" % [str(u["name"]), need, cur + need, cap])


# =====================================================================
# 3. 军械库与土法工坊（土法造雷 / 拆解废械）
# =====================================================================

static func craft_item(state: CampaignState, recipe_id: String) -> Dictionary:
	var recipes: Dictionary = equipment_data().get("craft_recipes", {})
	if not recipes.has(recipe_id):
		return _err("未知制造配方")
	var rec: Dictionary = recipes[recipe_id]
	var req_lv: int = int(rec.get("min_arsenal_level", 1))
	if state.facility_level("arsenal") < req_lv:
		return _err("需要军械库 Lv%d 解锁该配方" % req_lv)
	var cost: Dictionary = (rec.get("cost", {}) as Dictionary).duplicate(true)
	if state.facility_level("arsenal") >= 2 and cost.has("steel"):
		cost["steel"] = maxi(1, int(cost["steel"]) - 1)
	if not state.pay_cost(cost):
		return _err("钢铁工料或弹药不足")
	var out_item: String = str(rec.get("output", recipe_id))
	var out_cnt: int = maxi(1, int(rec.get("count", 1)))
	state.add_item(out_item, out_cnt)
	return _ok("土法工坊打造完成：%s ×%d" % [str(rec.get("name", out_item)), out_cnt], {"item": out_item, "count": out_cnt})


static func dismantle_item(state: CampaignState, item_id: String) -> Dictionary:
	var yields: Dictionary = equipment_data().get("dismantle_yields", {})
	if not yields.has(item_id):
		return _err("该物品无法拆解")
	if not state.consume_item(item_id, 1):
		return _err("库存不足")
	var gain: Dictionary = yields[item_id]
	for k: Variant in gain.keys():
		state.add_resource(str(k), int(gain[k]))
	return _ok("已拆解 %s 回收工料" % item_id, {"yield": gain})


# =====================================================================
# 4. 野战医院（UoC2 人力补员与经验稀释 / 药品紧急消疲劳）
# =====================================================================

static func reinforce_unit(state: CampaignState, unit_id: String, use_medicine: bool = false) -> Dictionary:
	var u: Dictionary = state.get_unit(unit_id)
	if u.is_empty() or str(u.get("status", "")) != "active":
		return _err("无效连队")
	var steps: Array = u.get("steps", [])
	var max_st: int = int(u.get("max_steps", 5))
	if steps.size() >= max_st:
		return _err("该连建制已满编")
	var cost: Dictionary = {"manpower": 4}
	if use_medicine:
		cost["medicine"] = 1
	if not state.pay_cost(cost):
		return _err("人力或药品不足")
	steps.append("inf")
	u["steps"] = steps
	# 参考 UoC2：新兵补入稀释老兵经验（默认 -20 XP；用药 Lv1 仅 -5 XP，Lv2 免稀释）
	var xp: int = int(u.get("xp", 0))
	var xp_loss: int = 20
	if use_medicine:
		xp_loss = 0 if state.facility_level("hospital") >= 2 else 5
	var new_xp: int = maxi(0, xp - xp_loss)
	u["xp"] = new_xp
	u["veterancy"] = clampi(new_xp / 100, 0, 3)
	return _ok("%s 补充新兵 +1 步（当前 %d/%d 步，经验 %d）" % [str(u["name"]), steps.size(), max_st, new_xp], {"xp": new_xp})


static func treat_fatigue(state: CampaignState, unit_id: String) -> Dictionary:
	var u: Dictionary = state.get_unit(unit_id)
	if u.is_empty() or str(u.get("status", "")) != "active":
		return _err("无效连队")
	var fat: int = int(u.get("fatigue", 0))
	if fat <= 0:
		return _err("该连精力充沛，无需救治")
	if not state.pay_cost({"medicine": 1}):
		return _err("药品不足")
	var delta: int = 3 if state.facility_level("hospital") >= 2 else 2
	u["fatigue"] = maxi(0, fat - delta)
	return _ok("%s 经野战医院救治，疲劳降至 %d" % [str(u["name"]), int(u["fatigue"])], {"fatigue": int(u["fatigue"])})


static func recruit_company(state: CampaignState) -> Dictionary:
	if state.active_roster().size() >= 4:
		return _err("现役主力已达 4 连，无需紧急扩编")
	var emergency_free: bool = state.active_roster().is_empty() and state.get_resource("manpower") < 8
	if not emergency_free:
		if not state.pay_cost({"manpower": 8}):
			return _err("人力不足（扩编新连需 8 人力）")
	var new_id: String = "rec_%d_%d" % [state.turn_xun, state.roster.size() + 1]
	var rng: SimRng = SimRng.new(state.rng_seed + state.turn_xun * 97 + state.roster.size() * 17)
	var cname: String = "晋北民兵重建连" if emergency_free else ("补充第%d连" % (state.roster.size() + 1))
	state.roster.append({
		"id": new_id, "name": cname, "template": "inf_company",
		"steps": ["inf", "inf", "inf", "inf"], "max_steps": 5,
		"xp": 0, "veterancy": 0, "ammo": 6, "max_ammo": 6,
		"fatigue": 0, "status": "active",
		"commander": BaseSupportContext.generate_commander(rng, ["infantry_company", "infantry"]),
		"equipment": [],
	})
	return _ok("已整编组建「%s」（4 步满弹）%s" % [cname, "（地方民兵紧急驰援）" if emergency_free else ""], {"id": new_id})


# =====================================================================
# 5. 团部窑洞：旅部电报抉择（重炮/密码本上缴 vs 自留两难）
# =====================================================================

static func resolve_telegram(state: CampaignState, tg_id: String, choice_id: String) -> Dictionary:
	var idx: int = -1
	for i: int in range(state.pending_telegrams.size()):
		if str(state.pending_telegrams[i].get("id", "")) == tg_id:
			idx = i
			break
	if idx < 0:
		return _err("未找到该封旅部电报")
	var tg: Dictionary = state.pending_telegrams[idx]
	var kind: String = str(tg.get("kind", ""))
	var bonus_mult: float = 1.2 if state.facility_level("hq_cave") >= 2 else 1.0
	var msg: String = ""

	if kind == "type92_gun":
		if choice_id == "surrender":
			var p_gain: int = roundi(75.0 * bonus_mult)
			state.add_resource("prestige", p_gain)
			state.add_resource("manpower", 12)
			state.add_resource("grain", 12)
			# 旅部嘉奖扩编新连！
			var new_id: String = "c2_%d" % (state.roster.size() + 1)
			var rng: SimRng = SimRng.new(state.rng_seed + state.turn_xun * 31)
			state.roster.append({
				"id": new_id, "name": "二营新编连", "template": "inf_company",
				"steps": ["inf", "inf", "inf", "inf", "inf"], "max_steps": 5,
				"xp": 50, "veterancy": 0, "ammo": 6, "max_ammo": 6,
				"fatigue": 0, "status": "active",
				"commander": BaseSupportContext.generate_commander(rng, ["infantry_company", "infantry"]),
				"equipment": [],
			})
			msg = "已将九二式步兵炮上缴旅部！获声望 +%d、人力 +12、粮食 +12，旅部批复扩编「二营新编连」！" % p_gain
		elif choice_id == "keep":
			var new_art_id: String = "art_%d" % (state.roster.size() + 1)
			var rng2: SimRng = SimRng.new(state.rng_seed + state.turn_xun * 53)
			state.roster.append({
				"id": new_art_id, "name": "团属步兵炮排", "template": "mg_platoon",
				"steps": ["mortar", "inf", "mortar", "inf"], "max_steps": 4,
				"xp": 100, "veterancy": 1, "ammo": 8, "max_ammo": 8,
				"fatigue": 0, "status": "active",
				"commander": BaseSupportContext.generate_commander(rng2, ["mg", "mortar", "infantry"]),
				"equipment": [],
			})
			msg = "顶着旅长电报自留九二式步兵炮，正式组建「团属步兵炮排」（双 2 格远程免反击重火力）！"
		else:
			return _err("未知电报选项")
	elif kind == "codebook":
		if choice_id == "surrender":
			var p_gain2: int = roundi(45.0 * bonus_mult)
			state.add_resource("prestige", p_gain2)
			state.add_resource("manpower", 6)
			msg = "已将日军密码本上缴军区！获声望 +%d、人力 +6。" % p_gain2
		elif choice_id == "keep":
			state.next_alert_modifier -= 2
			msg = "自留密码本破译日军电台：下一战开局警戒 -2！"
		else:
			return _err("未知电报选项")
	else:
		msg = "已批复旅部电报。"

	state.pending_telegrams.remove_at(idx)
	return _ok(msg)


# =====================================================================
# 6. 出战编队构建（CampaignState -> BaseSupportContext）与战后结算回写
# =====================================================================

static func build_battle_context(state: CampaignState, selected_ids: Array[String]) -> BaseSupportContext:
	var ctx: BaseSupportContext = BaseSupportContext.new()
	ctx.alert_modifier = state.next_alert_modifier
	ctx.starving = state.starving
	ctx.hq_cp_max = max_hq_cp(state)
	var card_cap: int = max_card_slots(state)
	for cid: String in state.equipped_cards:
		if ctx.tactical_cards.size() >= card_cap:
			break
		if int(state.tactical_cards_stock.get(cid, 0)) > 0:
			ctx.tactical_cards.append(cid)
	var cap: int = max_deploy_count(state)
	var added: int = 0
	for uid: String in selected_ids:
		if added >= cap:
			break
		var u: Dictionary = state.get_unit(uid)
		if u.is_empty() or str(u.get("status", "")) != "active":
			continue
		var steps: Array = u.get("steps", [])
		if steps.is_empty():
			continue
		var lo: UnitLoadout = UnitLoadout.make(
			str(u["id"]), str(u["name"]), str(u["template"]),
			steps.size() * 20, int(u.get("veterancy", 0)), int(u.get("ammo", 6)),
			(u.get("commander", {}) as Dictionary).duplicate(true),
			steps, int(u.get("fatigue", 0)), u.get("equipment", [])
		)
		ctx.units.append(lo)
		added += 1
	return ctx


## 将 BattleSettlementReport 回写进 CampaignState，结算战损/经验/疲劳/战利品/旅部电报/每旬口粮并推进旬数
static func apply_battle_settlement(state: CampaignState, report: BattleSettlementReport, deployed_ids: Array[String]) -> Dictionary:
	state.battles_fought += 1
	if report.result == "victory":
		state.victories += 1
	state.next_alert_modifier = 0

	var deployed_set: Dictionary = {}
	for did: String in deployed_ids:
		deployed_set[did] = true

	var rep_by_id: Dictionary = {}
	for ru: Dictionary in report.units:
		rep_by_id[str(ru.get("id", ""))] = ru

	var rest_rec: int = 3 if state.facility_level("hospital") >= 2 else 2
	var summary_notes: Array[String] = []

	for u: Dictionary in state.roster:
		if str(u.get("status", "active")) != "active":
			continue
		var uid: String = str(u["id"])
		if not deployed_set.has(uid):
			# 留守野战医院轮休消疲劳
			u["fatigue"] = maxi(0, int(u.get("fatigue", 0)) - rest_rec)
			continue
		var ru_v: Variant = rep_by_id.get(uid, null)
		if ru_v == null:
			continue
		var ru: Dictionary = ru_v
		var st_str: String = str(ru.get("status", "extracted"))
		var end_str: int = int(ru.get("end_strength", 0))
		if st_str == "destroyed" or st_str == "encircled" or end_str <= 0:
			var fate: String = str(ru.get("commander_fate", "kia"))
			u["status"] = "kia" if fate == "kia" else "captured"
			u["steps"] = []
			var cmd_name: String = str((u.get("commander", {}) as Dictionary).get("name", "无名连长"))
			state.memorial.append({
				"xun": state.turn_xun, "unit_name": str(u["name"]),
				"commander_name": cmd_name, "fate": fate, "level_id": report.level_id,
			})
			summary_notes.append("%s 建制覆灭（%s %s，载入团史碑文）" % [str(u["name"]), cmd_name, "壮烈牺牲" if fate == "kia" else "重伤被俘"])
		else:
			# 按剩余兵力裁剪步数队列（严格从右向左），叠加疲劳与老兵经验
			var steps: Array = u.get("steps", [])
			var keep_n: int = clampi(ceili(float(end_str) / 20.0), 1, steps.size())
			var lost_n: int = steps.size() - keep_n
			while steps.size() > keep_n:
				steps.pop_back()
			u["steps"] = steps
			var fat_add: int = 2 if lost_n >= 2 else 1
			u["fatigue"] = mini(3, int(u.get("fatigue", 0)) + fat_add)
			var xp_gain: int = 35 if report.result == "victory" else 15
			var new_xp: int = mini(400, int(u.get("xp", 0)) + xp_gain)
			u["xp"] = new_xp
			u["veterancy"] = clampi(new_xp / 100, 0, 3)
			if ru.has("ammo"):
				u["ammo"] = clampi(int(ru["ammo"]), 0, int(u.get("max_ammo", 6)))
			if ru.has("mines_left") and ru["mines_left"] is Array:
				var acc_defs: Dictionary = equipment_data().get("accessories", {})
				var rem_mines: Array = (ru["mines_left"] as Array).duplicate()
				var new_eq: Array = []
				for eid: Variant in u.get("equipment", []):
					var eid_s: String = str(eid)
					var adef: Variant = acc_defs.get(eid_s, {})
					if adef is Dictionary and str((adef as Dictionary).get("kind", "")) == "mine":
						var mi_idx: int = rem_mines.find(eid_s)
						if mi_idx >= 0:
							rem_mines.remove_at(mi_idx)
							new_eq.append(eid_s)
					else:
						new_eq.append(eid_s)
				u["equipment"] = new_eq

	# 结算带出的重型战略资产 -> 资源或旅部电报抉择
	for a_v: Variant in report.assets_extracted:
		if not (a_v is Dictionary):
			continue
		var kind: String = str((a_v as Dictionary).get("kind", ""))
		if kind == "type92_gun":
			state.pending_telegrams.append({
				"id": "tg_gun_x%d_%d" % [state.turn_xun, state.pending_telegrams.size() + 1],
				"kind": "type92_gun",
				"title": "旅部急电：关于缴获九二式步兵炮处置",
				"body": "旅长来电祝贺首战告捷，询问缴获的九二式步兵炮是上缴旅部换取扩编与重奖，还是自留组建团属步兵炮排？",
				"choices": [
					{"id": "surrender", "label": "上缴旅部", "desc": "获声望+75、人力+12、粮食+12，并扩编新步兵连"},
					{"id": "keep", "label": "自留组建炮排", "desc": "立即组建「团属步兵炮排」（双 2 格重火力免反击）"},
				],
			})
		elif kind == "supply_crate":
			state.add_resource("grain", 12)
			state.add_resource("ammo", 6)
			state.add_resource("steel", 4)
			summary_notes.append("粮弹箱入库：粮食 +12、弹药 +6、钢铁 +4")

	# 结算轻型战利品与装备掉落
	for l_v: Variant in report.loot:
		var item: String = str(l_v)
		match item:
			"codebook":
				state.pending_telegrams.append({
					"id": "tg_code_x%d_%d" % [state.turn_xun, state.pending_telegrams.size() + 1],
					"kind": "codebook",
					"title": "军区情报处电：日军密码本处置",
					"body": "缴获日军炮楼密码本一份。上缴军区换取声望与兵员，或自留破译降低下战警戒？",
					"choices": [
						{"id": "surrender", "label": "上缴军区", "desc": "获声望+45、人力+6"},
						{"id": "keep", "label": "自留破译", "desc": "下一战开局警戒 -2"},
					],
				})
			"medicine":
				state.add_resource("medicine", 2)
			"rifle_ammo":
				state.add_resource("ammo", 3)
			"field_map":
				state.add_resource("prestige", 15)
			"light_arms":
				state.add_resource("steel", 3)
			_:
				state.add_item(item, 1)

	# 战俘与归建散兵转化为资源
	if report.pows_captured > 0:
		state.add_resource("prestige", report.pows_captured * 10)
	if report.stragglers_rallied > 0:
		state.add_resource("manpower", report.stragglers_rallied * 2)
	if report.result == "victory":
		state.add_resource("prestige", 35)
		state.add_resource("manpower", 6)

	# 扣除本旬全团口粮维护费并推进旬数
	var upkeep: int = grain_upkeep(state)
	var cur_grain: int = state.get_resource("grain")
	if cur_grain >= upkeep:
		state.add_resource("grain", -upkeep)
		state.starving = false
	else:
		state.resources["grain"] = 0
		state.starving = true
		summary_notes.append("【缺粮告警】本旬口粮缺口 %d 担，下一战全团开局将陷入饥疲压制！" % (upkeep - cur_grain))

	# M4.3 结算团部战术卡：已使用卡扣减库存；未使用实体物资卡保留，非实体卡退还 50% 声望并卸下
	var cards_meta: Dictionary = tactical_cards_data()
	var used_counts: Dictionary = {}
	for ucid: String in report.cards_used:
		used_counts[ucid] = int(used_counts.get(ucid, 0)) + 1
	var kept_equipped: Array[String] = []
	for ecid: String in state.equipped_cards:
		var cdef: Dictionary = cards_meta.get(ecid, {})
		var cur_stk: int = int(state.tactical_cards_stock.get(ecid, 0))
		if int(used_counts.get(ecid, 0)) > 0:
			used_counts[ecid] = int(used_counts[ecid]) - 1
			var rem_stk: int = maxi(0, cur_stk - 1)
			if rem_stk <= 0:
				state.tactical_cards_stock.erase(ecid)
			else:
				state.tactical_cards_stock[ecid] = rem_stk
			summary_notes.append("战术卡《%s》已消耗" % str(cdef.get("name", ecid)))
		elif bool(cdef.get("physical", true)):
			if cur_stk > 0:
				kept_equipped.append(ecid)
		else:
			# 非实体情报/动员卡未动用：移除库存并返还 50% 声望
			var rem2: int = maxi(0, cur_stk - 1)
			if rem2 <= 0:
				state.tactical_cards_stock.erase(ecid)
			else:
				state.tactical_cards_stock[ecid] = rem2
			var pc: int = int((cdef.get("cost", {}) as Dictionary).get("prestige", 0))
			if pc > 0:
				state.add_resource("prestige", ceili(float(pc) * 0.5))
	state.equipped_cards = kept_equipped

	state.turn_xun += 1

	# M4.2 教导队结业结算：到期的稀缺特种兵直接入库
	var still_training: Array[Dictionary] = []
	for tr_item: Dictionary in state.academy_queue:
		if int(tr_item.get("ready_xun", 999)) <= state.turn_xun:
			state.add_item(str(tr_item.get("item_id", "eng_kit")), 1)
			summary_notes.append("【教导队结业】稀缺 %s 已入军械库，可前往操练场编配！" % str(tr_item.get("name", "特种兵")))
		else:
			still_training.append(tr_item)
	state.academy_queue = still_training

	state.refresh_mission_board()
	return _ok("第 %d 旬整备开始" % state.turn_xun, {"upkeep": upkeep, "starving": state.starving, "notes": summary_notes})
