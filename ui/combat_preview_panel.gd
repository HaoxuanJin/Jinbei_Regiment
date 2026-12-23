class_name CombatPreviewPanel
extends PanelContainer
## M1.5 纯 UoC2 战果预览面板：顶部一键指令切换栏 + 有效兵力比 + 绿/红战术偏移 Shifts + 预期战损/压制/击退/围歼/冲锋号。

signal order_switched(order_id: StringName)
signal confirmed
signal cancelled

var _tab_bar: HBoxContainer
var _title: Label
var _sub: Label
var _power_lb: Label
var _odds_bar: ProgressBar
var _shift_hdr_val: Label
var _shift_box: VBoxContainer
var _result_box: VBoxContainer
var _badges_lb: Label
var _warn_lb: Label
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
	# 顶部指令快速切换标签栏
	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override("separation", 4)
	vb.add_child(_tab_bar)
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
	# 有效兵力与净优势条
	_power_lb = Label.new()
	_power_lb.add_theme_font_size_override("font_size", 13)
	_power_lb.add_theme_color_override("font_color", ViewSettings.COL_TEXT)
	vb.add_child(_power_lb)
	_odds_bar = ProgressBar.new()
	_odds_bar.min_value = -5.0
	_odds_bar.max_value = 6.0
	_odds_bar.show_percentage = false
	_odds_bar.custom_minimum_size = Vector2(0, 12)
	vb.add_child(_odds_bar)
	# 绿/红战术偏移 Shifts
	var sh_hdr: HBoxContainer = HBoxContainer.new()
	var sh_l: Label = Label.new()
	sh_l.text = "战术偏移 (Shifts)"
	sh_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh_l.add_theme_font_size_override("font_size", 13)
	sh_hdr.add_child(sh_l)
	_shift_hdr_val = Label.new()
	_shift_hdr_val.add_theme_font_size_override("font_size", 14)
	sh_hdr.add_child(_shift_hdr_val)
	vb.add_child(sh_hdr)
	_shift_box = VBoxContainer.new()
	_shift_box.add_theme_constant_override("separation", 2)
	vb.add_child(_shift_box)
	vb.add_child(HSeparator.new())
	# 预期战果
	_result_box = VBoxContainer.new()
	_result_box.add_theme_constant_override("separation", 3)
	vb.add_child(_result_box)
	_badges_lb = Label.new()
	_badges_lb.add_theme_font_size_override("font_size", 14)
	_badges_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_badges_lb.custom_minimum_size = Vector2(335, 0)
	vb.add_child(_badges_lb)
	_warn_lb = Label.new()
	_warn_lb.add_theme_font_size_override("font_size", 13)
	_warn_lb.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
	_warn_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn_lb.custom_minimum_size = Vector2(335, 0)
	vb.add_child(_warn_lb)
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


func show_preview(order_label: String, attacker_name: String, target_name: String, preview: AttackPreview, available_orders: Array[Dictionary] = [], active_order: StringName = &"") -> void:
	var was_hidden: bool = not visible
	visible = true
	if was_hidden:
		modulate.a = 0.0
		var tw: Tween = create_tween()
		tw.tween_property(self, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for c: Node in _tab_bar.get_children():
		c.queue_free()
	_tab_bar.visible = available_orders.size() > 1
	for entry: Dictionary in available_orders:
		var oid: StringName = StringName(entry.get("order", &""))
		var b: Button = Button.new()
		b.text = str(entry.get("label", String(oid)))
		b.toggle_mode = true
		b.button_pressed = (oid == active_order)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 13)
		var id_copy: StringName = oid
		b.pressed.connect(func() -> void: order_switched.emit(id_copy))
		_tab_bar.add_child(b)
	_title.text = "%s：%s → %s" % [order_label, attacker_name, target_name]
	_sub.text = "消耗 %.0f AP / %d 弹药  |  距离 %d / 射程 %d" % [float(preview.ap_cost), preview.ammo_cost, preview.distance, preview.attack_range]
	var atk_eff: float = float(preview.get("atk_effective")) if preview.get("atk_effective") != null else 0.0
	var def_eff: float = float(preview.get("def_effective")) if preview.get("def_effective") != null else 0.0
	var base_odds: float = float(preview.get("base_odds")) if preview.get("base_odds") != null else 0.0
	var net_odds: float = float(preview.get("net_odds")) if preview.get("net_odds") != null else 0.0
	var total_shifts: int = int(preview.get("total_shifts")) if preview.get("total_shifts") != null else 0
	var b_sign: String = "+" if base_odds >= 0.0 else ""
	var n_sign: String = "+" if net_odds >= 0.0 else ""
	_power_lb.text = "有效兵力 %.0f vs %.0f  |  基础 %s%.1f → 净优势 %s%.1f" % [atk_eff, def_eff, b_sign, base_odds, n_sign, net_odds]
	_odds_bar.value = clampf(net_odds, -5.0, 6.0)
	var bar_col: Color = Color(0.85, 0.25, 0.18) if net_odds < -0.5 else (Color(0.85, 0.72, 0.28) if net_odds < 1.2 else Color(0.38, 0.82, 0.42))
	_odds_bar.add_theme_stylebox_override("fill", ViewSettings.make_box(bar_col, Color(0, 0, 0, 0), 0, 2))
	var s_sign: String = "+" if total_shifts >= 0 else ""
	_shift_hdr_val.text = "%s%d 偏移" % [s_sign, total_shifts]
	_shift_hdr_val.add_theme_color_override("font_color", ViewSettings.COL_GREEN if total_shifts > 0 else (Color(1.0, 0.45, 0.35) if total_shifts < 0 else ViewSettings.COL_DIM))
	for c: Node in _shift_box.get_children():
		c.queue_free()
	var shifts: Variant = preview.get("shifts")
	if not (shifts is Array) or (shifts as Array).is_empty():
		var none_lb: Label = Label.new()
		none_lb.text = "  无额外战术偏移"
		none_lb.add_theme_font_size_override("font_size", 13)
		none_lb.add_theme_color_override("font_color", ViewSettings.COL_DIM)
		_shift_box.add_child(none_lb)
	else:
		for m: Variant in shifts as Array:
			if not (m is Dictionary):
				continue
			var md: Dictionary = m
			var row: HBoxContainer = HBoxContainer.new()
			var k: Label = Label.new()
			k.text = "  " + str(md.get("label", ""))
			k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			k.clip_text = true
			k.add_theme_font_size_override("font_size", 13)
			var val: int = int(md.get("value", 0))
			var v: Label = Label.new()
			v.text = ("+%d" % val) if val >= 0 else str(val)
			v.add_theme_font_size_override("font_size", 13)
			v.add_theme_color_override("font_color", ViewSettings.COL_GREEN if val >= 0 else Color(1.0, 0.42, 0.32))
			row.add_child(k)
			row.add_child(v)
			_shift_box.add_child(row)
	for c: Node in _result_box.get_children():
		c.queue_free()
	var d_min: int = int(preview.get("expected_damage_min")) if preview.get("expected_damage_min") != null else 0
	var d_max: int = int(preview.get("expected_damage_max")) if preview.get("expected_damage_max") != null else 0
	var d_exp: int = int(preview.get("expected_damage")) if preview.get("expected_damage") != null else 0
	var s_exp: int = int(preview.get("expected_suppression")) if preview.get("expected_suppression") != null else 0
	var res_lb: Label = Label.new()
	res_lb.text = "预计杀伤：%d～%d 兵力（均值 %d）  |  压制 +%d" % [d_min, d_max, d_exp, s_exp]
	res_lb.add_theme_font_size_override("font_size", 14)
	res_lb.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72))
	_result_box.add_child(res_lb)
	var badges: Array[String] = []
	var badge_col: Color = ViewSettings.COL_GOLD
	if bool(preview.get("shatter_risk")):
		badges.append("【围歼！无退路额外重创】")
		badge_col = Color(1.0, 0.3, 0.22)
	elif bool(preview.get("retreat_likely")):
		badges.append("【预计击退】")
	if bool(preview.get("bugle_likely")):
		badges.append("【冲锋号震慑！+20%伤 溅射+3压】")
	if bool(preview.get("will_break_overwatch")):
		badges.append("【打断敌方警戒】")
	_badges_lb.text = " ".join(badges)
	_badges_lb.add_theme_color_override("font_color", badge_col)
	_badges_lb.visible = not badges.is_empty()
	var warns: Array[String] = []
	var c_dmg: int = int(preview.get("expected_counter_damage")) if preview.get("expected_counter_damage") != null else 0
	if c_dmg > 0:
		warns.append("白刃反击：预计承受约 %d 兵力损失" % c_dmg)
	if not preview.valid and preview.reason != "":
		warns.append("不可执行：%s" % preview.reason)
	_warn_lb.text = "\n".join(warns)
	_warn_lb.visible = not warns.is_empty()
	_btn_ok.disabled = not preview.valid


func hide_preview() -> void:
	visible = false
