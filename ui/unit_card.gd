class_name UnitCard
extends PanelContainer
## M1.5 单位详情卡：6 AP 统一池 / 有效兵力 / 压制 / 弹药 / 警戒与散兵坑状态 / 连长与词条。

var _name: Label
var _sub: Label
var _str_bar: ProgressBar
var _str_val: Label
var _sup_bar: ProgressBar
var _sup_val: Label
var _ammo_val: Label
var _ap_val: Label
var _status_lb: Label
var _cmd_box: VBoxContainer


func _ready() -> void:
	custom_minimum_size = Vector2(320, 0)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	add_child(vb)
	var top: HBoxContainer = HBoxContainer.new()
	_name = Label.new()
	_name.add_theme_font_size_override("font_size", 18)
	_name.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_name)
	_ap_val = Label.new()
	_ap_val.add_theme_font_size_override("font_size", 15)
	_ap_val.add_theme_color_override("font_color", ViewSettings.COL_BLUE)
	top.add_child(_ap_val)
	vb.add_child(top)
	_sub = Label.new()
	_sub.add_theme_font_size_override("font_size", 13)
	_sub.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	vb.add_child(_sub)
	var r1: HBoxContainer = _bar_row("兵力", Color(0.4, 0.78, 0.35))
	_str_bar = r1.get_meta("bar")
	_str_val = r1.get_meta("val")
	vb.add_child(r1)
	var r2: HBoxContainer = _bar_row("压制", Color(0.9, 0.42, 0.16))
	_sup_bar = r2.get_meta("bar")
	_sup_bar.max_value = 10.0
	_sup_val = r2.get_meta("val")
	vb.add_child(r2)
	var r3: HBoxContainer = HBoxContainer.new()
	_ammo_val = Label.new()
	_ammo_val.add_theme_font_size_override("font_size", 14)
	_ammo_val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r3.add_child(_ammo_val)
	_status_lb = Label.new()
	_status_lb.add_theme_font_size_override("font_size", 13)
	r3.add_child(_status_lb)
	vb.add_child(r3)
	vb.add_child(HSeparator.new())
	_cmd_box = VBoxContainer.new()
	_cmd_box.add_theme_constant_override("separation", 2)
	vb.add_child(_cmd_box)
	visible = false


func _bar_row(label: String, col: Color) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var lb: Label = Label.new()
	lb.text = label
	lb.custom_minimum_size = Vector2(40, 0)
	lb.add_theme_font_size_override("font_size", 14)
	row.add_child(lb)
	var bar: ProgressBar = ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("fill", ViewSettings.make_box(col, Color(0, 0, 0, 0), 0, 2))
	row.add_child(bar)
	var val: Label = Label.new()
	val.custom_minimum_size = Vector2(76, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.add_theme_font_size_override("font_size", 13)
	row.add_child(val)
	row.set_meta("bar", bar)
	row.set_meta("val", val)
	return row


static func fmt_ap(v: float) -> String:
	return str(int(round(v))) if absf(v - roundf(v)) < 0.05 else ("%.1f" % v)


func show_unit(u: UnitState, terrain_name: String, cover: int, asset_name: String = "") -> void:
	if u == null:
		visible = false
		return
	var was_hidden: bool = not visible
	visible = true
	if was_hidden:
		modulate.a = 0.0
		var tw: Tween = create_tween()
		tw.tween_property(self, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var is_p: bool = u.faction == &"player"
	_name.text = u.name
	_name.add_theme_color_override("font_color", ViewSettings.COL_GOLD if is_p else Color(1.0, 0.55, 0.45))
	var max_a: float = u.effective_max_ap()
	_ap_val.text = "AP %s/%s" % [fmt_ap(u.ap), fmt_ap(max_a)]
	var cov_str: String = "%d" % cover if cover != 0 else "0"
	var eff_s: float = u.effective_strength()
	_sub.text = "%s  |  有效兵力 %.0f  |  %s (掩护 %s)" % [
		"我军" if is_p else "日军", eff_s, terrain_name, cov_str
	]
	_str_bar.max_value = float(maxi(1, u.start_strength))
	_str_bar.value = float(u.strength)
	_str_val.text = "%d/%d" % [u.strength, u.start_strength]
	_sup_bar.value = float(u.suppression)
	_sup_val.text = "%d/10" % u.suppression
	_ammo_val.text = "弹药：%s" % ("充足" if not is_p else ("%d/%d" % [u.ammo, u.ammo_cap()]))
	var tags: Array[String] = []
	if u.pinned:
		tags.append("【钉死】")
	if u.overwatch:
		tags.append("【警戒】")
	if u.entrenched:
		tags.append("散兵坑")
	if u.is_dragging():
		tags.append("拖拽:%s" % (asset_name if asset_name != "" else String(u.dragging)))
	elif not u.has_fired and is_p:
		tags.append("隐蔽")
	if u.can_drag and not u.is_dragging():
		tags.append("可拖拽")
	_status_lb.text = " ".join(tags)
	_status_lb.add_theme_color_override("font_color", ViewSettings.COL_RED if u.pinned else ViewSettings.COL_GOLD)
	for c: Node in _cmd_box.get_children():
		c.queue_free()
	if not u.commander.is_empty():
		var cn: Label = Label.new()
		cn.text = "连长：%s  （老兵 %d）" % [str(u.commander.get("name", "无名")), u.veterancy]
		cn.add_theme_font_size_override("font_size", 14)
		cn.add_theme_color_override("font_color", ViewSettings.COL_TEXT)
		_cmd_box.add_child(cn)
		var orig: String = str(u.commander.get("origin", ""))
		if orig != "":
			var ol: Label = Label.new()
			ol.text = orig
			ol.add_theme_font_size_override("font_size", 12)
			ol.add_theme_color_override("font_color", ViewSettings.COL_DIM)
			ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_cmd_box.add_child(ol)
		var traits: Variant = u.commander.get("traits", [])
		if traits is Array and not (traits as Array).is_empty():
			var parts: Array[String] = []
			for tr: Variant in traits:
				if tr is Dictionary:
					var lbl: String = str((tr as Dictionary).get("label", ""))
					var desc: String = str((tr as Dictionary).get("desc", ""))
					parts.append("【%s】%s" % [lbl, desc])
			var tl: Label = Label.new()
			tl.text = "  ".join(parts)
			tl.add_theme_font_size_override("font_size", 12)
			tl.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
			tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_cmd_box.add_child(tl)
	elif not is_p:
		var rl: Label = Label.new()
		var role_cn: Dictionary = {&"convoy": "运输车队", &"escort": "护卫分队", &"static": "据点守备", &"reinforcement": "增援分队"}
		var extra: String = "  |  侧翼+1 / 背面+2 破防" if u.has_facing else ""
		rl.text = "敌军编制：%s%s" % [str(role_cn.get(u.role, "日军分队")), extra]
		rl.add_theme_font_size_override("font_size", 12)
		rl.add_theme_color_override("font_color", ViewSettings.COL_DIM)
		_cmd_box.add_child(rl)
