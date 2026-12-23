class_name SettlementOverlay
extends ColorRect
## 战后结算界面：读取 BattleSettlementReport 展示战果、我军编制损益、缴获资产与战利品、目标完成度。

signal restart_requested
signal title_requested

const BAND_CN: Dictionary = {
	"miss": "未命中", "suppress": "压制", "hit": "命中", "heavy": "重创", "critical": "大成功",
}

var _title: Label
var _sub: Label
var _units_box: VBoxContainer
var _assets_box: VBoxContainer
var _obj_box: VBoxContainer
var _log_box: RichTextLabel
var _save_path_lb: Label
var _item_names: Dictionary = {}
var _unit_names: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.03, 0.02, 0.015, 0.86)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(960, 660)
	var sb: StyleBoxFlat = ViewSettings.make_box(Color(0.12, 0.09, 0.065, 0.98), ViewSettings.COL_BORDER, 2, 6)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_override("font", ViewSettings.title_font)
	_title.add_theme_font_size_override("font_size", 36)
	vb.add_child(_title)
	_sub = Label.new()
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.add_theme_font_size_override("font_size", 15)
	_sub.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	vb.add_child(_sub)
	vb.add_child(HSeparator.new())
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	vb.add_child(cols)
	# 左栏：我军建制与连长命运
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.15
	cols.add_child(left)
	var lh: Label = Label.new()
	lh.text = "我军编制与连长战后清点"
	lh.add_theme_font_size_override("font_size", 16)
	lh.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	left.add_child(lh)
	_units_box = VBoxContainer.new()
	_units_box.add_theme_constant_override("separation", 6)
	left.add_child(_units_box)
	left.add_child(HSeparator.new())
	var oh: Label = Label.new()
	oh.text = "作战目标"
	oh.add_theme_font_size_override("font_size", 16)
	oh.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	left.add_child(oh)
	_obj_box = VBoxContainer.new()
	_obj_box.add_theme_constant_override("separation", 4)
	left.add_child(_obj_box)
	# 右栏：缴获与战报摘录
	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	var ah: Label = Label.new()
	ah.text = "缴获重型资产与战利品"
	ah.add_theme_font_size_override("font_size", 16)
	ah.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	right.add_child(ah)
	_assets_box = VBoxContainer.new()
	_assets_box.add_theme_constant_override("separation", 4)
	right.add_child(_assets_box)
	right.add_child(HSeparator.new())
	var rh: Label = Label.new()
	rh.text = "战报摘录"
	rh.add_theme_font_size_override("font_size", 15)
	rh.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	right.add_child(rh)
	_log_box = RichTextLabel.new()
	_log_box.bbcode_enabled = true
	_log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_box.scroll_following = false
	right.add_child(_log_box)
	_save_path_lb = Label.new()
	_save_path_lb.add_theme_font_size_override("font_size", 12)
	_save_path_lb.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	vb.add_child(_save_path_lb)
	var btns: HBoxContainer = HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 20)
	var b1: Button = Button.new()
	b1.text = "再战一局"
	b1.custom_minimum_size = Vector2(160, 40)
	b1.pressed.connect(func() -> void: restart_requested.emit())
	var b2: Button = Button.new()
	b2.text = "返回标题"
	b2.custom_minimum_size = Vector2(160, 40)
	b2.pressed.connect(func() -> void: title_requested.emit())
	btns.add_child(b1)
	btns.add_child(b2)
	vb.add_child(btns)
	visible = false


func show_report(report: BattleSettlementReport, objective_labels: Dictionary, saved_path: String = "", all_unit_names: Dictionary = {}) -> void:
	visible = true
	_load_item_names()
	_unit_names = all_unit_names.duplicate()
	for u0: Variant in report.units:
		if u0 is Dictionary:
			_unit_names[str((u0 as Dictionary).get("id", ""))] = str((u0 as Dictionary).get("name", ""))
	match report.result:
		"victory":
			_title.text = "伏击大捷 · 夺炮凯旋"
			_title.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
		"partial":
			_title.text = "突出重围 · 战果有限"
			_title.add_theme_color_override("font_color", Color(0.95, 0.72, 0.4))
		_:
			_title.text = "伏击受挫 · 部队蒙损"
			_title.add_theme_color_override("font_color", ViewSettings.COL_RED)
	_sub.text = "用时 %d 回合  |  警戒峰值 %d  |  俘虏 %d  |  收拢失散 %d  |  种子 %d" % [
		report.rounds_used, report.alert_peak, report.pows_captured, report.stragglers_rallied, report.seed_value
	]
	for c: Node in _units_box.get_children():
		c.queue_free()
	var st_cn: Dictionary = {"extracted": "已安全撤出", "destroyed": "建制覆灭", "encircled": "被合围覆灭", "active": "仍在战场"}
	var fate_cn: Dictionary = {"alive": "健在", "kia": "壮烈牺牲", "captured": "重伤被俘"}
	for u: Variant in report.units:
		if not (u is Dictionary):
			continue
		var ud: Dictionary = u
		var row: HBoxContainer = HBoxContainer.new()
		var n: Label = Label.new()
		n.text = str(ud.get("name", ""))
		n.custom_minimum_size = Vector2(115, 0)
		var st_str: String = str(ud.get("status", ""))
		var fate_str: String = str(ud.get("commander_fate", "alive"))
		var s: Label = Label.new()
		s.text = "兵力 %d/%d  |  %s" % [int(ud.get("end_strength", 0)), int(ud.get("start_strength", 0)), str(st_cn.get(st_str, st_str))]
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var f: Label = Label.new()
		f.text = "连长：%s" % str(fate_cn.get(fate_str, fate_str))
		f.add_theme_color_override("font_color", ViewSettings.COL_GREEN if fate_str == "alive" else ViewSettings.COL_RED)
		row.add_child(n)
		row.add_child(s)
		row.add_child(f)
		_units_box.add_child(row)
	for c: Node in _obj_box.get_children():
		c.queue_free()
	var ost_cn: Dictionary = {"completed": "【达成】", "failed": "【失败】", "active": "【未完成】"}
	for oid: Variant in report.objectives.keys():
		var raw_o: Variant = report.objectives[oid]
		var st_val: String = str((raw_o as Dictionary).get("state", "active")) if raw_o is Dictionary else str(raw_o)
		var lb: Label = Label.new()
		lb.text = "%s %s" % [str(ost_cn.get(st_val, st_val)), str(objective_labels.get(StringName(str(oid)), str(oid)))]
		lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN if st_val == "completed" else (ViewSettings.COL_RED if st_val == "failed" else ViewSettings.COL_DIM))
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_obj_box.add_child(lb)
	for c: Node in _assets_box.get_children():
		c.queue_free()
	if report.assets_extracted.is_empty() and report.loot.is_empty():
		var empty_lb: Label = Label.new()
		empty_lb.text = "无缴获物资撤出。"
		empty_lb.add_theme_color_override("font_color", ViewSettings.COL_DIM)
		_assets_box.add_child(empty_lb)
	else:
		for a: Variant in report.assets_extracted:
			if a is Dictionary:
				var ad: Dictionary = a
				var lb: Label = Label.new()
				var by_id: String = str(ad.get("by", ""))
				var by_name: String = str(_unit_names.get(by_id, by_id))
				lb.text = "★ [重型资产] %s（由 %s 拖回）" % [str(ad.get("name", ad.get("kind", ""))), by_name]
				lb.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
				_assets_box.add_child(lb)
		if not report.loot.is_empty():
			var counts: Dictionary = {}
			for item: Variant in report.loot:
				var k: String = str(item)
				counts[k] = int(counts.get(k, 0)) + 1
			var parts: Array[String] = []
			for k: String in counts.keys():
				var cnt: int = int(counts[k])
				var kn: String = str(_item_names.get(k, k))
				parts.append("%s ×%d" % [kn, cnt] if cnt > 1 else kn)
			var llb: Label = Label.new()
			llb.text = "轻型战利品与装备：" + "、".join(parts)
			llb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_assets_box.add_child(llb)
	_log_box.clear()
	var max_lines: int = mini(report.events.size(), 40)
	for i: int in range(report.events.size() - max_lines, report.events.size()):
		var line: String = _format_event(report.events[i])
		if line != "":
			_log_box.append_text(line + "\n")
	_save_path_lb.text = ("战报已归档：%s" % saved_path) if saved_path != "" else ""


func _format_event(ev: Variant) -> String:
	if not (ev is Dictionary):
		return str(ev)
	var d: Dictionary = ev
	var t: String = str(d.get("type", ""))
	match t:
		"round_started":
			return "[color=#f2bf52]— 第 %d 回合 —[/color]" % int(d.get("round", 0))
		"attack_resolved":
			var att: String = str(_unit_names.get(str(d.get("attacker", "")), str(d.get("attacker", ""))))
			var tgt: String = str(_unit_names.get(str(d.get("target", "")), str(d.get("target", ""))))
			var sk: int = int(d.get("steps_killed", 0))
			var ss: int = int(d.get("steps_suppressed", 0))
			var tag: String = "【冲锋号震慑】" if bool(d.get("bugle_shock", false)) else ""
			if bool(d.get("overwatch_triggered", false)):
				tag = "【警戒拦截】" + tag
			return "%s 攻击 %s%s：消灭%d步 压制%d步" % [att, tgt, tag, sk, ss]
		"pow_captured":
			var up: String = str(d.get("unit", ""))
			return "[color=#f2bf52]【生擒俘虏】%s 俘敌审获情报[/color]" % str(_unit_names.get(up, up))
		"straggler_rallied":
			var ur2: String = str(d.get("unit", ""))
			return "[color=#80d070]【收拢归建】%s 收拢我方失散兵[/color]" % str(_unit_names.get(ur2, ur2))
		"unit_retreated":
			var ur: String = str(d.get("unit", ""))
			return "%s 被击退后撤" % str(_unit_names.get(ur, ur))
		"unit_shattered":
			var us: String = str(d.get("unit", ""))
			return "[color=#ff4433]【围歼】%s 无路可退，额外损失 %d 兵力[/color]" % [str(_unit_names.get(us, us)), int(d.get("extra_damage", 0))]
		"reinforcement_delayed":
			return "[color=#80d070]敌增援被推迟至第 %d 回合[/color]" % int(d.get("arrive_round", 0))
		"unit_destroyed":
			var uid: String = str(d.get("unit", ""))
			return "[color=#ff6644]歼灭：%s[/color]" % str(_unit_names.get(uid, uid))
		"unit_extracted":
			var uid2: String = str(d.get("unit", ""))
			return "[color=#80d070]撤出：%s[/color]" % str(_unit_names.get(uid2, uid2))
		"unit_encircled":
			var uid3: String = str(d.get("unit", ""))
			return "[color=#ff4433]被合围：%s（%s）[/color]" % [str(_unit_names.get(uid3, uid3)), str(d.get("fate", ""))]
		"asset_spawned":
			var k2: String = str(d.get("kind", ""))
			return "[color=#f2bf52]战利资产出现：%s[/color]" % str(_item_names.get(k2, k2))
		"drag_started":
			var uid4: String = str(d.get("unit", ""))
			return "%s 开始拖拽重型资产" % str(_unit_names.get(uid4, uid4))
		"extraction_opened":
			return "[color=#80d070]西北撤离区开放[/color]"
		"reinforcement_warning":
			return "[color=#ff7744]增援预警：第 %d 回合抵达[/color]" % int(d.get("arrive_round", 0))
		"reinforcement_arrived":
			return "[color=#ff4433]日军增援抵达战场[/color]"
		"battle_ended":
			return "[color=#f2bf52]战斗结束：%s[/color]" % str(d.get("result", ""))
		_:
			return ""


func _load_item_names() -> void:
	if not _item_names.is_empty():
		return
	var f: FileAccess = FileAccess.open("res://data/items.json", FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		for k: Variant in (parsed as Dictionary).keys():
			var v: Variant = (parsed as Dictionary)[k]
			if v is Dictionary:
				_item_names[str(k)] = str((v as Dictionary).get("name", str(k)))
