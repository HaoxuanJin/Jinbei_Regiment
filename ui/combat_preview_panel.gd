class_name CombatPreviewPanel
extends PanelContainer
## M2.9 UoC2 图形化「攻守对决」战果预览卡：
## - 顶部 VS 居中大号预计损兵比（我损 : 敌损）；
## - 中段攻守双行图形化对比：原兵牌分布 ➜ 预计战后兵牌（压制暗牌 + 阵亡白✕，自动多排对齐）；
## - 底部两张 UoC2 风格大字突出概率卡：击退/围歼 XX% 与 冲锋号震慑 XX%；
## - 保留极简状态标签（免反击 / 打断警戒 / 特种兵减损）与醒目红色确认开火按钮。

signal order_switched(order_id: StringName)
signal confirmed
signal cancelled

var _tab_bar: HBoxContainer
var _att_portrait: TextureRect
var _att_name: Label
var _loss_ratio_lb: Label
var _def_badge: Control
var _def_tpl: StringName = &""
var _def_name: Label
var _power_lb: Label
var _odds_bar: ProgressBar
var _shift_hdr_val: Label
var _shift_box: VBoxContainer
var _res_panel: PanelContainer
var _def_before_pips: PipBadgeBar
var _def_after_pips: PipBadgeBar
var _att_before_pips: PipBadgeBar
var _att_after_pips: PipBadgeBar
var _counter_status_lb: Label
var _retreat_card: PanelContainer
var _retreat_title_lb: Label
var _retreat_pct_lb: Label
var _bugle_card: PanelContainer
var _bugle_title_lb: Label
var _bugle_pct_lb: Label
var _badges_lb: Label
var _warn_lb: Label
var _btn_ok: Button
var _btn_cancel: Button


func _ready() -> void:
	custom_minimum_size = Vector2(396, 0)
	size_flags_horizontal = Control.SIZE_FILL
	add_theme_stylebox_override("panel", UiTheme.steel_panel(12, 10))
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	add_child(vb)

	# 顶部带图标一键切换指令栏
	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override("separation", 4)
	vb.add_child(_tab_bar)

	# 攻守对决头：左我方肖像番号 | 中大号预计损兵比（我损 : 敌损） | 右敌方番号徽章
	var vs_panel: PanelContainer = PanelContainer.new()
	vs_panel.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(8, 6))
	vb.add_child(vs_panel)
	var vs_hb: HBoxContainer = HBoxContainer.new()
	vs_hb.add_theme_constant_override("separation", 8)
	vs_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	vs_panel.add_child(vs_hb)

	var att_top: HBoxContainer = HBoxContainer.new()
	att_top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	_att_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_att_name.clip_text = true
	att_top.add_child(_att_name)
	vs_hb.add_child(att_top)

	# UoC2 居中大号损兵比
	var ratio_box: VBoxContainer = VBoxContainer.new()
	ratio_box.alignment = BoxContainer.ALIGNMENT_CENTER
	ratio_box.add_theme_constant_override("separation", 0)
	var ratio_cap: Label = Label.new()
	ratio_cap.text = "预计损兵"
	ratio_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ratio_cap.add_theme_font_size_override("font_size", 10)
	ratio_cap.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	ratio_box.add_child(ratio_cap)
	_loss_ratio_lb = Label.new()
	_loss_ratio_lb.text = "0 : 0"
	_loss_ratio_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loss_ratio_lb.add_theme_font_size_override("font_size", 24)
	_loss_ratio_lb.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	ratio_box.add_child(_loss_ratio_lb)
	vs_hb.add_child(ratio_box)

	var def_top: HBoxContainer = HBoxContainer.new()
	def_top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	def_top.add_theme_constant_override("separation", 6)
	_def_name = Label.new()
	_def_name.add_theme_font_size_override("font_size", 13)
	_def_name.add_theme_color_override("font_color", Color(0.96, 0.55, 0.48))
	_def_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_def_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_def_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_def_name.clip_text = true
	def_top.add_child(_def_name)
	_def_badge = Control.new()
	_def_badge.custom_minimum_size = Vector2(38, 38)
	_def_badge.draw.connect(func() -> void:
		TacticalIcons.draw_enemy_emblem(_def_badge, Rect2(Vector2.ZERO, _def_badge.size), _def_tpl)
	)
	def_top.add_child(_def_badge)
	vs_hb.add_child(def_top)

	# 战力与优势进度条
	_power_lb = Label.new()
	_power_lb.add_theme_font_size_override("font_size", 12)
	_power_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	vb.add_child(_power_lb)
	_odds_bar = ProgressBar.new()
	_odds_bar.min_value = -3.0
	_odds_bar.max_value = 9.0
	_odds_bar.show_percentage = false
	_odds_bar.custom_minimum_size = Vector2(0, 10)
	vb.add_child(_odds_bar)

	# Shifts 明细
	var sh_hdr: HBoxContainer = HBoxContainer.new()
	var sh_l: Label = Label.new()
	sh_l.text = "战术偏移 (Shifts)"
	sh_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh_l.add_theme_font_size_override("font_size", 12)
	sh_hdr.add_child(sh_l)
	_shift_hdr_val = Label.new()
	_shift_hdr_val.add_theme_font_size_override("font_size", 13)
	sh_hdr.add_child(_shift_hdr_val)
	vb.add_child(sh_hdr)
	_shift_box = VBoxContainer.new()
	_shift_box.add_theme_constant_override("separation", 2)
	vb.add_child(_shift_box)

	# M2.9 UoC2 图形化战前 ➜ 战后兵牌预测主区
	_res_panel = PanelContainer.new()
	_res_panel.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(10, 8))
	vb.add_child(_res_panel)
	var rvb: VBoxContainer = VBoxContainer.new()
	rvb.add_theme_constant_override("separation", 8)
	_res_panel.add_child(rvb)

	# 图例微提示
	var legend_lb: Label = Label.new()
	legend_lb.text = "兵牌战果推演（暗牌=预计压制 · 白✕=预计阵亡）"
	legend_lb.add_theme_font_size_override("font_size", 11)
	legend_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	rvb.add_child(legend_lb)

	# 敌方：原兵牌 ➜ 战后兵牌
	var def_row: HBoxContainer = _make_pip_transition_row("敌方", Color(0.96, 0.56, 0.48))
	_def_before_pips = def_row.get_meta("before_pips")
	_def_after_pips = def_row.get_meta("after_pips")
	rvb.add_child(def_row)

	# 我方：原兵牌 ➜ 战后兵牌
	var att_row: HBoxContainer = _make_pip_transition_row("我方", Color(0.56, 0.82, 0.98))
	_att_before_pips = att_row.get_meta("before_pips")
	_att_after_pips = att_row.get_meta("after_pips")
	rvb.add_child(att_row)

	# 极简反击/免反击与特种兵减损状态条
	_counter_status_lb = Label.new()
	_counter_status_lb.add_theme_font_size_override("font_size", 12)
	_counter_status_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_counter_status_lb.custom_minimum_size = Vector2(348, 0)
	rvb.add_child(_counter_status_lb)

	# UoC2 底部两张大字突出概率卡（击退/围歼 XX% | 冲锋号震慑 XX%）
	var prob_hb: HBoxContainer = HBoxContainer.new()
	prob_hb.add_theme_constant_override("separation", 8)
	rvb.add_child(prob_hb)

	_retreat_card = _make_prob_card("击退概率")
	_retreat_title_lb = _retreat_card.get_meta("title_lb")
	_retreat_pct_lb = _retreat_card.get_meta("pct_lb")
	prob_hb.add_child(_retreat_card)

	_bugle_card = _make_prob_card("冲锋号震慑")
	_bugle_title_lb = _bugle_card.get_meta("title_lb")
	_bugle_pct_lb = _bugle_card.get_meta("pct_lb")
	prob_hb.add_child(_bugle_card)

	# 额外特殊效果标签（打断警戒等）
	_badges_lb = Label.new()
	_badges_lb.add_theme_font_size_override("font_size", 12)
	_badges_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_badges_lb.custom_minimum_size = Vector2(348, 0)
	rvb.add_child(_badges_lb)

	_warn_lb = Label.new()
	_warn_lb.add_theme_font_size_override("font_size", 12)
	_warn_lb.add_theme_color_override("font_color", Color(1.0, 0.55, 0.35))
	_warn_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn_lb.custom_minimum_size = Vector2(348, 0)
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


func _make_pip_transition_row(tag_text: String, tag_col: Color) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var tag: Label = Label.new()
	tag.text = tag_text
	tag.custom_minimum_size = Vector2(34, 0)
	tag.add_theme_font_size_override("font_size", 13)
	tag.add_theme_color_override("font_color", tag_col)
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(tag)

	var before_box: CenterContainer = CenterContainer.new()
	before_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var before_pips: PipBadgeBar = PipBadgeBar.new()
	before_pips.spacing = 4.0
	before_pips.row_spacing = 4.0
	before_pips.center_rows = true
	before_box.add_child(before_pips)
	row.add_child(before_box)

	var arrow: Label = Label.new()
	arrow.text = "➜"
	arrow.add_theme_font_size_override("font_size", 18)
	arrow.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(arrow)

	var after_box: CenterContainer = CenterContainer.new()
	after_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var after_pips: PipBadgeBar = PipBadgeBar.new()
	after_pips.spacing = 4.0
	after_pips.row_spacing = 4.0
	after_pips.center_rows = true
	after_box.add_child(after_pips)
	row.add_child(after_box)

	row.set_meta("before_pips", before_pips)
	row.set_meta("after_pips", after_pips)
	return row


func _make_prob_card(title: String) -> PanelContainer:
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb: StyleBoxFlat = ViewSettings.make_box(Color(0.09, 0.10, 0.11, 0.94), Color(0.32, 0.34, 0.36, 0.90), 1, 3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	card.add_theme_stylebox_override("panel", sb)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 1)
	card.add_child(vb)
	var t_lb: Label = Label.new()
	t_lb.text = title
	t_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t_lb.add_theme_font_size_override("font_size", 11)
	t_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	vb.add_child(t_lb)
	var p_lb: Label = Label.new()
	p_lb.text = "0%"
	p_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_lb.add_theme_font_size_override("font_size", 22)
	p_lb.add_theme_color_override("font_color", Color(0.95, 0.93, 0.88))
	vb.add_child(p_lb)
	card.set_meta("sb", sb)
	card.set_meta("title_lb", t_lb)
	card.set_meta("pct_lb", p_lb)
	return card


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
		_att_before_pips.set_steps(att.steps, att.faction, 16.0, true, -1)
		var att_pred: Array = PipBadgeBar.build_predicted_steps(att.steps, preview.expected_counter_kills, preview.expected_counter_suppressions)
		_att_after_pips.set_steps(att_pred, att.faction, 16.0, true, -1)
	if tgt != null:
		_def_tpl = tgt.template
		_def_badge.queue_redraw()
		_def_name.text = Piece.short_name_for(tgt.name, String(tgt.template))
		_def_before_pips.set_steps(tgt.steps, tgt.faction, 16.0, true, -1)
		var def_pred: Array = PipBadgeBar.build_predicted_steps(tgt.steps, preview.expected_kills, preview.expected_suppressions)
		_def_after_pips.set_steps(def_pred, tgt.faction, 16.0, true, -1)

	# 顶部大号损兵比（我损 : 敌损）
	_loss_ratio_lb.text = "%d : %d" % [preview.expected_counter_kills, preview.expected_kills]
	if preview.expected_counter_kills == 0 and preview.expected_kills > 0:
		_loss_ratio_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	elif preview.expected_counter_kills > preview.expected_kills:
		_loss_ratio_lb.add_theme_color_override("font_color", Color(1.0, 0.38, 0.30))
	else:
		_loss_ratio_lb.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))

	var b_sign: String = "+" if preview.base_odds >= 0.0 else ""
	var n_sign: String = "+" if preview.net_odds >= 0.0 else ""
	var armor_tag: String = " | 【未击穿仅压制】" if preview.armor_blocked else ""
	_power_lb.text = "%s（%sAP/%d弹） | 战力 %d : %d | 净赔率 %s%.1f%s" % [
		order_label, UnitCard.fmt_ap(preview.ap_cost), preview.ammo_cost,
		roundi(preview.atk_effective), roundi(preview.def_effective), n_sign, preview.net_odds, armor_tag
	]
	_odds_bar.value = clampf(preview.net_odds, -3.0, 9.0)
	var bar_col: Color = UiTheme.ALERT_RED if preview.net_odds < 0.0 else (UiTheme.BRONZE_GOLD if preview.net_odds < 3.0 else UiTheme.ARMY_GREEN)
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

	# 极简反击 / 免反击 / 特种兵减损状态条
	var spec_note: String = (" · 活跃特种兵牌 +%d 减损" % preview.att_specialist_bonus) if preview.att_specialist_bonus > 0 else ""
	if preview.counter_exempt_reason != "":
		_counter_status_lb.text = "✓ %s" % preview.counter_exempt_reason
		_counter_status_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	elif preview.expected_counter_kills > 0:
		_counter_status_lb.text = "⚠ 直接交火我方预计承损（可先炮击/压制拉高赔率）%s" % spec_note
		_counter_status_lb.add_theme_color_override("font_color", Color(1.0, 0.56, 0.40))
	else:
		_counter_status_lb.text = "✓ 优势压制 · 我方预计 0 阵亡%s" % spec_note
		_counter_status_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)

	# 大字突出概率卡 1：击退 / 围歼
	var r_sb: StyleBoxFlat = _retreat_card.get_meta("sb")
	if preview.shatter_risk:
		_retreat_title_lb.text = "围歼概率（无退路！）"
		_retreat_title_lb.add_theme_color_override("font_color", Color(1.0, 0.62, 0.52))
		_retreat_pct_lb.text = "%d%%" % preview.retreat_prob
		_retreat_pct_lb.add_theme_color_override("font_color", Color(1.0, 0.36, 0.28))
		r_sb.border_color = Color(0.95, 0.32, 0.24, 0.95)
	else:
		_retreat_title_lb.text = "击退概率"
		_retreat_title_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		_retreat_pct_lb.text = "%d%%" % preview.retreat_prob
		_retreat_pct_lb.add_theme_color_override("font_color", Color(1.0, 0.92, 0.62) if preview.retreat_prob >= 50 else UiTheme.TEXT_DIM)
		r_sb.border_color = UiTheme.BRONZE_GOLD if preview.retreat_prob >= 50 else Color(0.32, 0.34, 0.36, 0.90)

	# 大字突出概率卡 2：冲锋号震慑
	var b_sb: StyleBoxFlat = _bugle_card.get_meta("sb")
	_bugle_title_lb.text = "冲锋号震慑"
	_bugle_pct_lb.text = "%d%%" % preview.bugle_prob
	if preview.bugle_prob >= 50:
		_bugle_title_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
		_bugle_pct_lb.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36))
		b_sb.border_color = UiTheme.BRONZE_GOLD
	else:
		_bugle_title_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		_bugle_pct_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		b_sb.border_color = Color(0.32, 0.34, 0.36, 0.90)

	var badges: Array[String] = []
	if preview.will_break_overwatch:
		badges.append("【打断敌方警戒】")
	if preview.splash_suppression > 0:
		badges.append("【相邻敌军溅射压制 +%d】" % preview.splash_suppression)
	_badges_lb.text = " ".join(badges)
	_badges_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_badges_lb.visible = not badges.is_empty()

	var warns: Array[String] = []
	if not preview.valid and preview.reason != "":
		warns.append("不可执行：%s" % preview.reason)
	_warn_lb.text = "\n".join(warns)
	_warn_lb.visible = not warns.is_empty()
	_btn_ok.disabled = not preview.valid


func hide_preview() -> void:
	visible = false
