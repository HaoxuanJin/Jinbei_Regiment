class_name DicePreviewPanel
extends PanelContainer
## 骰盘预览面板：攻击指令信息 + 修正明细表 + 五档精确概率横条 + 确认/取消按钮。

signal confirmed
signal cancelled

const BAND_COLORS: Dictionary = {
	&"miss": Color(0.45, 0.42, 0.38),
	&"suppress": Color(0.75, 0.62, 0.25),
	&"hit": Color(0.42, 0.72, 0.38),
	&"heavy": Color(0.9, 0.48, 0.18),
	&"critical": Color(0.95, 0.22, 0.16),
}

var _title: Label
var _sub: Label
var _mod_box: VBoxContainer
var _mod_total: Label
var _bar_box: HBoxContainer
var _band_list: VBoxContainer
var _warn: Label
var _btn_ok: Button
var _btn_cancel: Button


func _ready() -> void:
	custom_minimum_size = Vector2(365, 0)
	size_flags_horizontal = Control.SIZE_FILL
	var sb: StyleBoxFlat = ViewSettings.make_box(Color(0.11, 0.085, 0.065, 0.97), ViewSettings.COL_BORDER, 1, 4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	add_theme_stylebox_override("panel", sb)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	add_child(vb)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 16)
	_title.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.custom_minimum_size = Vector2(335, 0)
	vb.add_child(_title)
	_sub = Label.new()
	_sub.add_theme_font_size_override("font_size", 13)
	_sub.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub.custom_minimum_size = Vector2(335, 0)
	vb.add_child(_sub)
	vb.add_child(HSeparator.new())
	var m_hdr: HBoxContainer = HBoxContainer.new()
	var ml: Label = Label.new()
	ml.text = "2d6 修正明细"
	ml.add_theme_font_size_override("font_size", 14)
	ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_hdr.add_child(ml)
	_mod_total = Label.new()
	_mod_total.add_theme_font_size_override("font_size", 15)
	_mod_total.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	m_hdr.add_child(_mod_total)
	vb.add_child(m_hdr)
	_mod_box = VBoxContainer.new()
	_mod_box.add_theme_constant_override("separation", 2)
	vb.add_child(_mod_box)
	vb.add_child(HSeparator.new())
	var bl: Label = Label.new()
	bl.text = "五档战果概率（2d6 精确枚举）"
	bl.add_theme_font_size_override("font_size", 14)
	vb.add_child(bl)
	_bar_box = HBoxContainer.new()
	_bar_box.custom_minimum_size = Vector2(0, 22)
	_bar_box.add_theme_constant_override("separation", 2)
	vb.add_child(_bar_box)
	_band_list = VBoxContainer.new()
	_band_list.add_theme_constant_override("separation", 3)
	vb.add_child(_band_list)
	_warn = Label.new()
	_warn.add_theme_font_size_override("font_size", 13)
	_warn.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
	_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_warn)
	var btns: HBoxContainer = HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	_btn_ok = Button.new()
	_btn_ok.text = "确认开火"
	_btn_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_ok.pressed.connect(func() -> void: confirmed.emit())
	_btn_cancel = Button.new()
	_btn_cancel.text = "取消"
	_btn_cancel.pressed.connect(func() -> void: cancelled.emit())
	btns.add_child(_btn_ok)
	btns.add_child(_btn_cancel)
	vb.add_child(btns)
	visible = false


func show_preview(order_label: String, attacker_name: String, target_name: String, preview: AttackPreview) -> void:
	visible = true
	_title.text = "%s：%s → %s" % [order_label, attacker_name, target_name]
	_sub.text = "消耗 %d AP / %d 弹药  |  距离 %d / 射程 %d" % [preview.ap_cost, preview.ammo_cost, preview.distance, preview.attack_range]
	var sign_str: String = "+" if preview.total_modifier >= 0 else ""
	_mod_total.text = "合计 %s%d" % [sign_str, preview.total_modifier]
	for c: Node in _mod_box.get_children():
		c.queue_free()
	if preview.modifiers.is_empty():
		var none_lb: Label = Label.new()
		none_lb.text = "  无额外修正（基础 2d6）"
		none_lb.add_theme_font_size_override("font_size", 13)
		none_lb.add_theme_color_override("font_color", ViewSettings.COL_DIM)
		_mod_box.add_child(none_lb)
	else:
		for m: Dictionary in preview.modifiers:
			var row: HBoxContainer = HBoxContainer.new()
			var k: Label = Label.new()
			k.text = "  " + String(m.get("label", ""))
			k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			k.clip_text = true
			k.add_theme_font_size_override("font_size", 13)
			var val: int = int(m.get("value", 0))
			var v: Label = Label.new()
			v.text = ("+%d" % val) if val >= 0 else str(val)
			v.add_theme_font_size_override("font_size", 13)
			v.add_theme_color_override("font_color", ViewSettings.COL_GREEN if val >= 0 else Color(1.0, 0.45, 0.35))
			row.add_child(k)
			row.add_child(v)
			_mod_box.add_child(row)
	for c: Node in _bar_box.get_children():
		c.queue_free()
	for c: Node in _band_list.get_children():
		c.queue_free()
	for b: Dictionary in preview.bands:
		var bid: StringName = StringName(b.get("band", &""))
		var prob: float = float(b.get("probability", 0.0))
		var col: Color = BAND_COLORS.get(bid, Color(0.5, 0.5, 0.5))
		if prob > 0.001:
			var seg: ColorRect = ColorRect.new()
			seg.color = col
			seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			seg.size_flags_stretch_ratio = prob
			seg.tooltip_text = "%s %.0f%%" % [String(b.get("label", "")), prob * 100.0]
			_bar_box.add_child(seg)
		var row: HBoxContainer = HBoxContainer.new()
		var dot: ColorRect = ColorRect.new()
		dot.color = col
		dot.custom_minimum_size = Vector2(10, 14)
		row.add_child(dot)
		var name_lb: Label = Label.new()
		var min_t: int = int(b.get("min_total", 0))
		var range_txt: String = "≤4" if bid == &"miss" else ("≥%d" % min_t)
		name_lb.text = " %s (%s)" % [String(b.get("label", "")), range_txt]
		name_lb.custom_minimum_size = Vector2(115, 0)
		name_lb.add_theme_font_size_override("font_size", 13)
		row.add_child(name_lb)
		var eff_lb: Label = Label.new()
		var dmg: int = int(b.get("damage", 0))
		var supp: int = int(b.get("suppression", 0))
		var eff: String = "伤%d / 压+%d" % [dmg, supp]
		if bid == &"critical" and preview.splash_suppression > 0:
			eff += " 震慑+%d" % preview.splash_suppression
		eff_lb.text = eff
		eff_lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eff_lb.add_theme_font_size_override("font_size", 13)
		eff_lb.add_theme_color_override("font_color", ViewSettings.COL_DIM)
		row.add_child(eff_lb)
		var p_lb: Label = Label.new()
		p_lb.text = "%2.0f%%" % [prob * 100.0]
		p_lb.custom_minimum_size = Vector2(44, 0)
		p_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		p_lb.add_theme_font_size_override("font_size", 14)
		p_lb.add_theme_color_override("font_color", col.lightened(0.25) if prob > 0.0 else ViewSettings.COL_DIM)
		row.add_child(p_lb)
		_band_list.add_child(row)
	var warns: Array[String] = []
	if preview.counter_damage > 0:
		warns.append("白刃反击：预计承受约 %d 兵力损失" % preview.counter_damage)
	if not preview.valid and preview.reason != "":
		warns.append("不可执行：%s" % preview.reason)
	_warn.text = "\n".join(warns)
	_warn.visible = not warns.is_empty()
	_btn_ok.disabled = not preview.valid


func hide_preview() -> void:
	visible = false
