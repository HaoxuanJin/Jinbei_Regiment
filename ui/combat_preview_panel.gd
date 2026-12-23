class_name CombatPreviewPanel
extends PanelContainer
## M2.6 Headquarters 风格「攻守对决」战果预览卡：带图标一键切换指令 + 左右攻守肖像/圆点 VS 对比 + 绿红优势条 + Shifts 明细 + 醒目大号红色确认开火。

signal order_switched(order_id: StringName)
signal confirmed
signal cancelled

var _tab_bar: HBoxContainer
var _att_portrait: TextureRect
var _att_name: Label
var _att_pips: PipBadgeBar
var _def_badge: Control
var _def_tpl: StringName = &""
var _def_name: Label
var _def_pips: PipBadgeBar
var _power_lb: Label
var _odds_bar: ProgressBar
var _shift_hdr_val: Label
var _shift_box: VBoxContainer
var _res_panel: PanelContainer
var _res_lb: Label
var _counter_lb: Label
var _badges_lb: Label
var _warn_lb: Label
var _btn_ok: Button
var _btn_cancel: Button


func _ready() -> void:
	custom_minimum_size = Vector2(376, 0)
	size_flags_horizontal = Control.SIZE_FILL
	add_theme_stylebox_override("panel", UiTheme.steel_panel(12, 10))
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	add_child(vb)
	# 顶部带图标一键切换指令栏
	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override("separation", 4)
	vb.add_child(_tab_bar)
	# 攻守双栏对决头（左我方肖像+圆点 VS 右敌方徽章+圆点）
	var vs_panel: PanelContainer = PanelContainer.new()
	vs_panel.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(8, 6))
	vb.add_child(vs_panel)
	var vs_hb: HBoxContainer = HBoxContainer.new()
	vs_hb.add_theme_constant_override("separation", 8)
	vs_panel.add_child(vs_hb)
	# 攻方
	var att_col: VBoxContainer = VBoxContainer.new()
	att_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	att_col.add_theme_constant_override("separation", 3)
	vs_hb.add_child(att_col)
	var att_top: HBoxContainer = HBoxContainer.new()
	att_top.add_theme_constant_override("separation", 6)
	_att_portrait = TextureRect.new()
	_att_portrait.custom_minimum_size = Vector2(38, 38)
	_att_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_att_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	att_top.add_child(_att_portrait)
	_att_name = Label.new()
	_att_name.add_theme_font_size_override("font_size", 13)
	_att_name.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_att_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_att_name.clip_text = true
	att_top.add_child(_att_name)
	att_col.add_child(att_top)
	_att_pips = PipBadgeBar.new()
	att_col.add_child(_att_pips)
	# VS 徽标
	var vs_lb: Label = Label.new()
	vs_lb.text = "VS"
	vs_lb.add_theme_font_size_override("font_size", 16)
	vs_lb.add_theme_color_override("font_color", UiTheme.ALERT_RED)
	vs_lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vs_hb.add_child(vs_lb)
	# 守方
	var def_col: VBoxContainer = VBoxContainer.new()
	def_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	def_col.add_theme_constant_override("separation", 3)
	vs_hb.add_child(def_col)
	var def_top: HBoxContainer = HBoxContainer.new()
	def_top.add_theme_constant_override("separation", 6)
	_def_name = Label.new()
	_def_name.add_theme_font_size_override("font_size", 13)
	_def_name.add_theme_color_override("font_color", Color(0.96, 0.55, 0.48))
	_def_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_def_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_def_name.clip_text = true
	def_top.add_child(_def_name)
	_def_badge = Control.new()
	_def_badge.custom_minimum_size = Vector2(38, 38)
	_def_badge.draw.connect(func() -> void:
		TacticalIcons.draw_enemy_emblem(_def_badge, Rect2(Vector2.ZERO, _def_badge.size), _def_tpl)
	)
	def_top.add_child(_def_badge)
	def_col.add_child(def_top)
	_def_pips = PipBadgeBar.new()
	def_col.add_child(_def_pips)
	# 优势进度条
	_power_lb = Label.new()
	_power_lb.add_theme_font_size_override("font_size", 12)
	_power_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	vb.add_child(_power_lb)
	_odds_bar = ProgressBar.new()
	_odds_bar.min_value = -5.0
	_odds_bar.max_value = 6.0
	_odds_bar.show_percentage = false
	_odds_bar.custom_minimum_size = Vector2(0, 11)
	vb.add_child(_odds_bar)
	# Shifts 列表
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
	# 预期战果高亮框
	_res_panel = PanelContainer.new()
	_res_panel.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(8, 6))
	vb.add_child(_res_panel)
	var rvb: VBoxContainer = VBoxContainer.new()
	rvb.add_theme_constant_override("separation", 3)
	_res_panel.add_child(rvb)
	_res_lb = Label.new()
	_res_lb.add_theme_font_size_override("font_size", 14)
	_res_lb.add_theme_color_override("font_color", Color(1.0, 0.93, 0.72))
	rvb.add_child(_res_lb)
	_counter_lb = Label.new()
	_counter_lb.add_theme_font_size_override("font_size", 13)
	_counter_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_counter_lb.custom_minimum_size = Vector2(336, 0)
	rvb.add_child(_counter_lb)
	_badges_lb = Label.new()
	_badges_lb.add_theme_font_size_override("font_size", 13)
	_badges_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_badges_lb.custom_minimum_size = Vector2(336, 0)
	rvb.add_child(_badges_lb)
	_warn_lb = Label.new()
	_warn_lb.add_theme_font_size_override("font_size", 12)
	_warn_lb.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
	_warn_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn_lb.custom_minimum_size = Vector2(336, 0)
	vb.add_child(_warn_lb)
	# 底部醒目红色确认开火 + 取消
	var btns: HBoxContainer = HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	_btn_ok = Button.new()
	_btn_ok.text = "确认开火"
	_btn_ok.custom_minimum_size = Vector2(0, 42)
	_btn_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_ok.add_theme_font_size_override("font_size", 16)
	UiTheme.style_red_stamp_button(_btn_ok)
	_btn_ok.pressed.connect(func() -> void: confirmed.emit())
	_btn_cancel = Button.new()
	_btn_cancel.text = "取消"
	_btn_cancel.custom_minimum_size = Vector2(78, 42)
	_btn_cancel.pressed.connect(func() -> void: cancelled.emit())
	btns.add_child(_btn_ok)
	btns.add_child(_btn_cancel)
	vb.add_child(btns)
	visible = false


func show_preview_vs(order_label: String, att: UnitState, tgt: UnitState, preview: AttackPreview, available_orders: Array[Dictionary] = [], active_order: StringName = &"") -> void:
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
		var tb: TacticalButton = TacticalButton.new()
		tb.custom_minimum_size = Vector2(76, 52)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.icon_id = oid
		tb.label_text = str(entry.get("label", String(oid)))
		tb.toggle_mode = true
		tb.button_pressed = (oid == active_order)
		var id_copy: StringName = oid
		tb.pressed.connect(func() -> void: order_switched.emit(id_copy))
		_tab_bar.add_child(tb)
	if att != null:
		_att_portrait.texture = UiTheme.get_unit_portrait(att.id, att.template)
		_att_name.text = Piece.short_name_for(att.name, String(att.template))
		_att_pips.set_steps(att.steps, att.faction, 14.0, true)
	if tgt != null:
		_def_tpl = tgt.template
		_def_badge.queue_redraw()
		_def_name.text = Piece.short_name_for(tgt.name, String(tgt.template))
		_def_pips.set_steps(tgt.steps, tgt.faction, 14.0, true)
	var b_sign: String = "+" if preview.base_odds >= 0.0 else ""
	var n_sign: String = "+" if preview.net_odds >= 0.0 else ""
	_power_lb.text = "%s（%sAP/%d弹） | 战力 %.1f vs %.1f | 净优势 %s%.1f" % [
		order_label, UnitCard.fmt_ap(preview.ap_cost), preview.ammo_cost, preview.atk_effective, preview.def_effective, n_sign, preview.net_odds
	]
	_odds_bar.value = clampf(preview.net_odds, -5.0, 6.0)
	var bar_col: Color = UiTheme.ALERT_RED if preview.net_odds < -0.5 else (UiTheme.BRONZE_GOLD if preview.net_odds < 1.2 else UiTheme.ARMY_GREEN)
	_odds_bar.add_theme_stylebox_override("fill", ViewSettings.make_box(bar_col, Color(0, 0, 0, 0), 0, 2))
	var s_sign: String = "+" if preview.total_shifts >= 0 else ""
	_shift_hdr_val.text = "%s%d 偏移（基础 %s%.1f）" % [s_sign, preview.total_shifts, b_sign, preview.base_odds]
	_shift_hdr_val.add_theme_color_override("font_color", ViewSettings.COL_GREEN if preview.total_shifts > 0 else (Color(1.0, 0.45, 0.35) if preview.total_shifts < 0 else UiTheme.TEXT_DIM))
	for c: Node in _shift_box.get_children():
		c.queue_free()
	if preview.shifts.is_empty():
		var none_lb: Label = Label.new()
		none_lb.text = "  无额外战术偏移"
		none_lb.add_theme_font_size_override("font_size", 12)
		none_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		_shift_box.add_child(none_lb)
	else:
		for m: Dictionary in preview.shifts:
			var row: HBoxContainer = HBoxContainer.new()
			var k: Label = Label.new()
			k.text = "  " + str(m.get("label", ""))
			k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			k.clip_text = true
			k.add_theme_font_size_override("font_size", 12)
			var val: int = int(m.get("value", 0))
			var v: Label = Label.new()
			v.text = ("+%d" % val) if val >= 0 else str(val)
			v.add_theme_font_size_override("font_size", 12)
			v.add_theme_color_override("font_color", ViewSettings.COL_GREEN if val >= 0 else Color(1.0, 0.42, 0.32))
			row.add_child(k)
			row.add_child(v)
			_shift_box.add_child(row)
	_res_lb.text = "预计敌损：消灭 %d～%d 步（均 %d） | 压制 %d 步" % [
		preview.expected_kills_min, preview.expected_kills_max, preview.expected_kills, preview.expected_suppressions
	]
	if preview.counter_exempt_reason != "":
		_counter_lb.text = "预计我损（反击）：免反击（%s）" % preview.counter_exempt_reason
		_counter_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	elif preview.expected_counter_kills > 0 or preview.expected_counter_suppressions > 0:
		_counter_lb.text = "预计我损（反击）：消灭 %d 步 | 压制 %d 步" % [preview.expected_counter_kills, preview.expected_counter_suppressions]
		_counter_lb.add_theme_color_override("font_color", Color(1.0, 0.42, 0.34))
	else:
		_counter_lb.text = "预计我损（反击）：敌方反击微弱（0 步）"
		_counter_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	var badges: Array[String] = []
	var badge_col: Color = UiTheme.BRONZE_GOLD
	if preview.shatter_risk:
		badges.append("【围歼！无退路额外消灭1步并全压制】")
		badge_col = Color(1.0, 0.32, 0.24)
	elif preview.retreat_likely:
		badges.append("【预计击退】")
	if preview.bugle_likely:
		badges.append("【冲锋号震慑！】")
	if preview.will_break_overwatch:
		badges.append("【打断敌方警戒】")
	_badges_lb.text = " ".join(badges)
	_badges_lb.add_theme_color_override("font_color", badge_col)
	_badges_lb.visible = not badges.is_empty()
	var warns: Array[String] = []
	if not preview.valid and preview.reason != "":
		warns.append("不可执行：%s" % preview.reason)
	_warn_lb.text = "\n".join(warns)
	_warn_lb.visible = not warns.is_empty()
	_btn_ok.disabled = not preview.valid


func hide_preview() -> void:
	visible = false
