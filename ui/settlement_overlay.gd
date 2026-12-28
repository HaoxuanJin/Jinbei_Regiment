class_name SettlementOverlay
extends ColorRect
## M2.6 1939 做旧战地牛皮纸文件风结算画面：深褐墨水字 + 红蓝铅笔批注 + 红色公章按钮。

signal restart_requested
signal title_requested
signal base_hub_requested

var _title: Label
var _sub: Label
var _units_box: VBoxContainer
var _assets_box: VBoxContainer
var _obj_box: VBoxContainer
var _log_box: RichTextLabel
var _save_path_lb: Label
var _btn_primary: Button
var _item_names: Dictionary = {}
var _unit_names: Dictionary = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.02, 0.02, 0.84)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(960, 660)
	panel.add_theme_stylebox_override("panel", UiTheme.paper_panel(26, 20))
	center.add_child(panel)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	var stamp_tag: Label = Label.new()
	stamp_tag.text = "晋西北军区 · 独立团战后总结报告（绝密）"
	stamp_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stamp_tag.add_theme_font_size_override("font_size", 13)
	stamp_tag.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
	vb.add_child(stamp_tag)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_override("font", ViewSettings.title_font)
	_title.add_theme_font_size_override("font_size", 36)
	vb.add_child(_title)
	_sub = Label.new()
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.add_theme_font_size_override("font_size", 15)
	_sub.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM)
	vb.add_child(_sub)
	var rule: ColorRect = ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = UiTheme.PENCIL_RED
	vb.add_child(rule)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 16)
	vb.add_child(cols)
	# 左栏
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.15
	left.add_theme_constant_override("separation", 6)
	cols.add_child(left)
	var lh: Label = Label.new()
	lh.text = "一、我军编制与连长清点"
	lh.add_theme_font_size_override("font_size", 16)
	lh.add_theme_color_override("font_color", UiTheme.PENCIL_BLUE)
	left.add_child(lh)
	var up: PanelContainer = PanelContainer.new()
	up.add_theme_stylebox_override("panel", UiTheme.paper_inner(10, 8))
	left.add_child(up)
	_units_box = VBoxContainer.new()
	_units_box.add_theme_constant_override("separation", 6)
	up.add_child(_units_box)
	var oh: Label = Label.new()
	oh.text = "二、作战目标核验"
	oh.add_theme_font_size_override("font_size", 16)
	oh.add_theme_color_override("font_color", UiTheme.PENCIL_BLUE)
	left.add_child(oh)
	var op: PanelContainer = PanelContainer.new()
	op.add_theme_stylebox_override("panel", UiTheme.paper_inner(10, 8))
	left.add_child(op)
	_obj_box = VBoxContainer.new()
	_obj_box.add_theme_constant_override("separation", 4)
	op.add_child(_obj_box)
	# 右栏
	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	cols.add_child(right)
	var ah: Label = Label.new()
	ah.text = "三、缴获重武器与战利品"
	ah.add_theme_font_size_override("font_size", 16)
	ah.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
	right.add_child(ah)
	var ap: PanelContainer = PanelContainer.new()
	ap.add_theme_stylebox_override("panel", UiTheme.paper_inner(10, 8))
	right.add_child(ap)
	_assets_box = VBoxContainer.new()
	_assets_box.add_theme_constant_override("separation", 4)
	ap.add_child(_assets_box)
	var rh: Label = Label.new()
	rh.text = "四、战地实录摘编"
	rh.add_theme_font_size_override("font_size", 15)
	rh.add_theme_color_override("font_color", UiTheme.PAPER_INK)
	right.add_child(rh)
	var lp: PanelContainer = PanelContainer.new()
	lp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lp.add_theme_stylebox_override("panel", UiTheme.paper_inner(10, 8))
	right.add_child(lp)
	_log_box = RichTextLabel.new()
	_log_box.bbcode_enabled = true
	_log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_box.add_theme_color_override("default_color", UiTheme.PAPER_INK)
	_log_box.add_theme_font_size_override("normal_font_size", 13)
	lp.add_child(_log_box)
	_save_path_lb = Label.new()
	_save_path_lb.add_theme_font_size_override("font_size", 12)
	_save_path_lb.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM)
	vb.add_child(_save_path_lb)
	var btns: HBoxContainer = HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 20)
	_btn_primary = Button.new()
	_btn_primary.text = "再战一局"
	_btn_primary.custom_minimum_size = Vector2(220, 42)
	UiTheme.style_red_stamp_button(_btn_primary)
	_btn_primary.pressed.connect(func() -> void:
		Sfx.play(&"ui_stamp_confirm")
		if ViewSettings.campaign != null:
			base_hub_requested.emit()
		else:
			restart_requested.emit()
	)
	var b2: Button = Button.new()
	b2.text = "返回标题"
	b2.custom_minimum_size = Vector2(165, 42)
	UiTheme.style_paper_button(b2)
	b2.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		title_requested.emit()
	)
	btns.add_child(_btn_primary)
	btns.add_child(b2)
	vb.add_child(btns)
	visible = false


func show_report(report: BattleSettlementReport, objective_labels: Dictionary, saved_path: String = "", all_unit_names: Dictionary = {}) -> void:
	visible = true
	if _btn_primary != null:
		_btn_primary.text = "返回根据地整备（进入下一旬）" if ViewSettings.campaign != null else "再战一局"
	_load_item_names()
	_unit_names = all_unit_names.duplicate()
	for u0: Variant in report.units:
		if u0 is Dictionary:
			_unit_names[str((u0 as Dictionary).get("id", ""))] = str((u0 as Dictionary).get("name", ""))
	match report.result:
		"victory":
			_title.text = "伏击大捷 · 夺炮凯旋"
			_title.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
		"partial":
			_title.text = "突出重围 · 战果有限"
			_title.add_theme_color_override("font_color", UiTheme.PENCIL_BLUE)
		_:
			_title.text = "伏击受挫 · 部队蒙损"
			_title.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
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
		n.add_theme_color_override("font_color", UiTheme.PAPER_INK)
		var st_str: String = str(ud.get("status", ""))
		var fate_str: String = str(ud.get("commander_fate", "alive"))
		var s: Label = Label.new()
		s.text = "兵力 %d/%d | %s" % [int(ud.get("end_strength", 0)), int(ud.get("start_strength", 0)), str(st_cn.get(st_str, st_str))]
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM)
		var f: Label = Label.new()
		f.text = "连长:%s" % str(fate_cn.get(fate_str, fate_str))
		f.add_theme_color_override("font_color", Color(0.14, 0.42, 0.20) if fate_str == "alive" else UiTheme.PENCIL_RED)
		row.add_child(n)
		row.add_child(s)
		row.add_child(f)
		_units_box.add_child(row)
	for c: Node in _obj_box.get_children():
		c.queue_free()
	var ost_cn: Dictionary = {"completed": "【达成】", "failed": "【未成】", "active": "【未完成】"}
	for oid: Variant in report.objectives.keys():
		var raw_o: Variant = report.objectives[oid]
		var st_val: String = str((raw_o as Dictionary).get("state", "active")) if raw_o is Dictionary else str(raw_o)
		var lb: Label = Label.new()
		lb.text = "%s %s" % [str(ost_cn.get(st_val, st_val)), str(objective_labels.get(StringName(str(oid)), str(oid)))]
		lb.add_theme_color_override("font_color", Color(0.14, 0.42, 0.20) if st_val == "completed" else UiTheme.PENCIL_RED)
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_obj_box.add_child(lb)
	for c: Node in _assets_box.get_children():
		c.queue_free()
	if report.assets_extracted.is_empty() and report.loot.is_empty():
		var empty_lb: Label = Label.new()
		empty_lb.text = "无缴获物资撤出。"
		empty_lb.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM)
		_assets_box.add_child(empty_lb)
	else:
		for a: Variant in report.assets_extracted:
			if a is Dictionary:
				var ad: Dictionary = a
				var by_id: String = str(ad.get("by", ""))
				var lb: Label = Label.new()
				lb.text = "★ [重武器] %s（%s 拖回）" % [str(ad.get("name", ad.get("kind", ""))), str(_unit_names.get(by_id, by_id))]
				lb.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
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
			llb.text = "缴获装备：" + "、".join(parts)
			llb.add_theme_color_override("font_color", UiTheme.PAPER_INK)
			llb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_assets_box.add_child(llb)
	_log_box.clear()
	var max_lines: int = mini(report.events.size(), 40)
	for i: int in range(report.events.size() - max_lines, report.events.size()):
		var line: String = _format_event(report.events[i])
		if line != "":
			_log_box.append_text(line + "\n")
	_save_path_lb.text = ("战报归档：%s" % saved_path) if saved_path != "" else ""


func _format_event(ev: Variant) -> String:
	if not (ev is Dictionary):
		return str(ev)
	var d: Dictionary = ev
	match str(d.get("type", "")):
		"round_started":
			return "[color=#244c7a]— 第 %d 回合 —[/color]" % int(d.get("round", 0))
		"attack_resolved":
			var att: String = str(_unit_names.get(str(d.get("attacker", "")), str(d.get("attacker", ""))))
			var tgt: String = str(_unit_names.get(str(d.get("target", "")), str(d.get("target", ""))))
			var tag: String = "【冲锋号震慑】" if bool(d.get("bugle_shock", false)) else ""
			if bool(d.get("overwatch_triggered", false)):
				tag = "【警戒拦截】" + tag
			return "%s 攻击 %s%s：消灭%d步 压制%d步" % [att, tgt, tag, int(d.get("steps_killed", 0)), int(d.get("steps_suppressed", 0))]
		"unit_destroyed":
			var uid: String = str(d.get("unit", ""))
			return "[color=#a82820]歼灭：%s[/color]" % str(_unit_names.get(uid, uid))
		"unit_extracted":
			var uid2: String = str(d.get("unit", ""))
			return "[color=#1e5c2a]撤出：%s[/color]" % str(_unit_names.get(uid2, uid2))
		"pow_captured":
			var up: String = str(d.get("unit", ""))
			return "[color=#a82820]【生擒俘虏】%s 审获情报[/color]" % str(_unit_names.get(up, up))
		"straggler_rallied":
			var ur2: String = str(d.get("unit", ""))
			if ur2 == "":
				return "[color=#1e5c2a]【收拢归建】失散人员自行归建[/color]"
			return "[color=#1e5c2a]【收拢归建】%s 收拢失散兵[/color]" % str(_unit_names.get(ur2, ur2))
		"extraction_opened":
			return "[color=#1e5c2a]西北撤离区开放[/color]"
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
