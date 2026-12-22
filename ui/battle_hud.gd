class_name BattleHUD
extends CanvasLayer
## 战斗主 HUD：顶栏（回合/阶段/警戒时钟/增援预警/速度/设置）、右上目标面板、左下单位卡、底部指令栏、右下骰盘+战报日志、全军撤离确认弹窗。

signal order_selected(order_id: StringName)
signal unit_tab_selected(unit_id: StringName)
signal end_turn_pressed
signal withdraw_all_confirmed
signal attack_confirmed
signal attack_cancelled
signal skip_pressed
signal settings_pressed
signal restart_pressed
signal title_pressed

const ORDER_NAMES: Dictionary = {
	&"move": "移动",
	&"feint": "佯攻牵制",
	&"volley": "精准齐射",
	&"mg_suppress": "机枪压制",
	&"ambush": "沟壑奇袭",
	&"melee": "白刃突袭",
	&"drag_attach": "挂钩拖拽",
	&"drag_release": "放下资产",
	&"extract": "撤离战场",
	&"hold": "原地待命",
}

var round_lb: Label
var phase_lb: Label
var warn_lb: Label
var alert_clock: AlertClock
var unit_tabs: HBoxContainer
var obj_box: VBoxContainer
var unit_card: UnitCard
var order_bar: HBoxContainer
var dice_tray: DiceTray
var preview_panel: DicePreviewPanel
var log_rt: RichTextLabel
var tip_lb: Label
var banner_lb: Label
var btn_end_turn: Button
var btn_withdraw: Button
var btn_speed: Button
var btn_skip: Button
var settings_modal: SettingsModal
var settlement: SettlementOverlay
var _withdraw_dialog: ConfirmationDialog
var _order_buttons: Dictionary = {}
var _banner_tween: Tween


func _ready() -> void:
	layer = 5
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_top_bar(root)
	_build_objectives(root)
	_build_bottom_left(root)
	_build_bottom_center(root)
	_build_bottom_right(root)
	_build_banner(root)
	settings_modal = SettingsModal.new()
	settings_modal.visible = false
	root.add_child(settings_modal)
	settlement = SettlementOverlay.new()
	settlement.restart_requested.connect(func() -> void: restart_pressed.emit())
	settlement.title_requested.connect(func() -> void: title_pressed.emit())
	root.add_child(settlement)
	_withdraw_dialog = ConfirmationDialog.new()
	_withdraw_dialog.title = "全军撤离确认"
	_withdraw_dialog.dialog_text = "确定下达全军撤离命令？\n位于撤离区内的单位将安全撤出；\n仍在撤离区外的单位将被日军合围，建制覆灭！"
	_withdraw_dialog.ok_button_text = "确认撤离"
	_withdraw_dialog.cancel_button_text = "继续作战"
	_withdraw_dialog.confirmed.connect(func() -> void: withdraw_all_confirmed.emit())
	root.add_child(_withdraw_dialog)


func _build_top_bar(root: Control) -> void:
	var bar: PanelContainer = PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 10
	bar.offset_right = -10
	bar.offset_top = 8
	bar.offset_bottom = 76
	root.add_child(bar)
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	bar.add_child(hb)
	# 回合与阶段
	var rp: VBoxContainer = VBoxContainer.new()
	rp.custom_minimum_size = Vector2(180, 0)
	round_lb = Label.new()
	round_lb.text = "第 1 / 14 回合"
	round_lb.add_theme_font_size_override("font_size", 19)
	round_lb.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	phase_lb = Label.new()
	phase_lb.text = "我方行动阶段"
	phase_lb.add_theme_font_size_override("font_size", 13)
	phase_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	rp.add_child(round_lb)
	rp.add_child(phase_lb)
	hb.add_child(rp)
	# 警戒时钟
	var ahb: HBoxContainer = HBoxContainer.new()
	ahb.add_theme_constant_override("separation", 6)
	alert_clock = AlertClock.new()
	ahb.add_child(alert_clock)
	var avb: VBoxContainer = VBoxContainer.new()
	var al: Label = Label.new()
	al.text = "日军警戒"
	al.add_theme_font_size_override("font_size", 13)
	al.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	warn_lb = Label.new()
	warn_lb.text = "车队未惊动"
	warn_lb.add_theme_font_size_override("font_size", 14)
	warn_lb.add_theme_color_override("font_color", Color(0.95, 0.78, 0.45))
	avb.add_child(al)
	avb.add_child(warn_lb)
	ahb.add_child(avb)
	hb.add_child(ahb)
	# 我军快捷切换栏
	unit_tabs = HBoxContainer.new()
	unit_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unit_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	unit_tabs.add_theme_constant_override("separation", 6)
	hb.add_child(unit_tabs)
	# 右侧操作按钮
	btn_speed = Button.new()
	btn_speed.text = _speed_text()
	btn_speed.pressed.connect(_cycle_speed)
	hb.add_child(btn_speed)
	btn_skip = Button.new()
	btn_skip.text = "跳过动画 [Space]"
	btn_skip.visible = false
	btn_skip.pressed.connect(func() -> void: skip_pressed.emit())
	hb.add_child(btn_skip)
	var btn_set: Button = Button.new()
	btn_set.text = "设置"
	btn_set.pressed.connect(func() -> void:
		settings_modal.visible = true
		settings_pressed.emit()
	)
	hb.add_child(btn_set)


func _build_objectives(root: Control) -> void:
	var p: PanelContainer = PanelContainer.new()
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 0.0
	p.anchor_bottom = 0.0
	p.offset_left = -355
	p.offset_right = -10
	p.offset_top = 84
	p.offset_bottom = 250
	root.add_child(p)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	p.add_child(vb)
	var hdr: Label = Label.new()
	hdr.text = "作战任务"
	hdr.add_theme_font_size_override("font_size", 15)
	hdr.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	vb.add_child(hdr)
	obj_box = VBoxContainer.new()
	obj_box.add_theme_constant_override("separation", 4)
	vb.add_child(obj_box)


func _build_bottom_left(root: Control) -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.anchor_left = 0.0
	box.anchor_right = 0.0
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = 10
	box.offset_right = 345
	box.offset_top = -350
	box.offset_bottom = -10
	box.alignment = BoxContainer.ALIGNMENT_END
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	unit_card = UnitCard.new()
	box.add_child(unit_card)


func _build_bottom_center(root: Control) -> void:
	var wrap: VBoxContainer = VBoxContainer.new()
	wrap.anchor_left = 0.5
	wrap.anchor_right = 0.5
	wrap.anchor_top = 1.0
	wrap.anchor_bottom = 1.0
	wrap.offset_left = -430
	wrap.offset_right = 240
	wrap.offset_top = -125
	wrap.offset_bottom = -10
	wrap.alignment = BoxContainer.ALIGNMENT_END
	wrap.add_theme_constant_override("separation", 4)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(wrap)
	tip_lb = Label.new()
	tip_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip_lb.add_theme_font_size_override("font_size", 14)
	tip_lb.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	tip_lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	tip_lb.add_theme_constant_override("outline_size", 5)
	wrap.add_child(tip_lb)
	var p: PanelContainer = PanelContainer.new()
	wrap.add_child(p)
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	p.add_child(hb)
	order_bar = HBoxContainer.new()
	order_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	order_bar.add_theme_constant_override("separation", 5)
	hb.add_child(order_bar)
	btn_withdraw = Button.new()
	btn_withdraw.text = "全军撤离"
	btn_withdraw.visible = false
	btn_withdraw.pressed.connect(func() -> void: _withdraw_dialog.popup_centered())
	hb.add_child(btn_withdraw)
	btn_end_turn = Button.new()
	btn_end_turn.text = "结束回合"
	btn_end_turn.custom_minimum_size = Vector2(96, 38)
	btn_end_turn.pressed.connect(func() -> void: end_turn_pressed.emit())
	hb.add_child(btn_end_turn)


func _build_bottom_right(root: Control) -> void:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.anchor_left = 1.0
	vb.anchor_right = 1.0
	vb.anchor_top = 1.0
	vb.anchor_bottom = 1.0
	vb.offset_left = -375
	vb.offset_right = -10
	vb.offset_top = -635
	vb.offset_bottom = -10
	vb.alignment = BoxContainer.ALIGNMENT_END
	vb.add_theme_constant_override("separation", 6)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vb)
	preview_panel = DicePreviewPanel.new()
	preview_panel.confirmed.connect(func() -> void: attack_confirmed.emit())
	preview_panel.cancelled.connect(func() -> void: attack_cancelled.emit())
	vb.add_child(preview_panel)
	var dp: PanelContainer = PanelContainer.new()
	dp.custom_minimum_size = Vector2(365, 168)
	dice_tray = DiceTray.new()
	dice_tray.custom_minimum_size = Vector2(345, 152)
	dp.add_child(dice_tray)
	vb.add_child(dp)
	var lp: PanelContainer = PanelContainer.new()
	lp.custom_minimum_size = Vector2(365, 145)
	log_rt = RichTextLabel.new()
	log_rt.bbcode_enabled = true
	log_rt.scroll_following = true
	log_rt.custom_minimum_size = Vector2(345, 128)
	log_rt.add_theme_font_size_override("normal_font_size", 13)
	lp.add_child(log_rt)
	vb.add_child(lp)


func _build_banner(root: Control) -> void:
	banner_lb = Label.new()
	banner_lb.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner_lb.offset_left = -340
	banner_lb.offset_right = 340
	banner_lb.offset_top = 92
	banner_lb.offset_bottom = 148
	banner_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_lb.add_theme_font_override("font", ViewSettings.title_font)
	banner_lb.add_theme_font_size_override("font_size", 32)
	banner_lb.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02, 0.95))
	banner_lb.add_theme_constant_override("outline_size", 10)
	banner_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_lb.visible = false
	root.add_child(banner_lb)


func _speed_text() -> String:
	return "速度 %d×" % int(ViewSettings.anim_speed)


func _cycle_speed() -> void:
	if ViewSettings.anim_speed < 1.5:
		ViewSettings.anim_speed = 2.0
	elif ViewSettings.anim_speed < 3.0:
		ViewSettings.anim_speed = 4.0
	else:
		ViewSettings.anim_speed = 1.0
	ViewSettings.apply()
	btn_speed.text = _speed_text()


# ------------------------------------------------------------ 更新接口

func refresh_state(state: BattleState, selected_id: StringName, busy: bool) -> void:
	round_lb.text = "第 %d / %d 回合" % [state.current_round, state.turn_limit]
	var ph_cn: Dictionary = {&"player": "我方行动阶段", &"enemy": "敌军行动阶段", &"end": "回合结算", &"over": "战斗结束"}
	phase_lb.text = String(ph_cn.get(state.phase, String(state.phase)))
	phase_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN if state.phase == &"player" else ViewSettings.COL_RED)
	alert_clock.set_alert(state.alert)
	var reinf_r: int = state.next_reinforcement_round()
	var warned: bool = bool(state.reinforcement.get("warned", false))
	var arrived: bool = bool(state.reinforcement.get("arrived", false))
	if arrived:
		warn_lb.text = "日军增援已抵达！"
		warn_lb.add_theme_color_override("font_color", ViewSettings.COL_RED)
	elif warned and reinf_r > 0:
		var left: int = maxi(0, reinf_r - state.current_round)
		warn_lb.text = "增援预警：第 %d 回合抵达（余 %d 回合）" % [reinf_r, left]
		warn_lb.add_theme_color_override("font_color", Color(1.0, 0.35, 0.25))
	elif state.convoy_alerted:
		warn_lb.text = "车队已惊动，警戒中"
		warn_lb.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	else:
		warn_lb.text = "车队未惊动（伏击良机）"
		warn_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	btn_end_turn.disabled = busy or state.phase != &"player" or state.over
	btn_withdraw.visible = state.extraction_open and not state.over
	btn_withdraw.disabled = busy or state.phase != &"player"
	btn_skip.visible = busy
	btn_speed.text = _speed_text()
	# 我军单位标签
	for c: Node in unit_tabs.get_children():
		c.queue_free()
	for u: UnitState in state.active_units(&"player"):
		var b: Button = Button.new()
		b.text = "%s (%dAP)" % [Piece.short_name_for(u.name, String(u.template)), u.ap]
		b.toggle_mode = true
		b.button_pressed = (u.id == selected_id)
		b.disabled = busy
		var uid: StringName = u.id
		b.pressed.connect(func() -> void: unit_tab_selected.emit(uid))
		unit_tabs.add_child(b)
	# 目标面板
	for c: Node in obj_box.get_children():
		c.queue_free()
	for oid: Variant in state.objectives.keys():
		var o: Dictionary = state.objectives[oid]
		var st_v: StringName = StringName(o.get("state", &"active"))
		var kind_s: String = "【主】" if StringName(o.get("type", o.get("kind", &"secondary"))) == &"primary" else "【次】"
		var mark: String = "✔" if st_v == &"completed" else ("✘" if st_v == &"failed" else "○")
		var lb: Label = Label.new()
		lb.text = "%s %s%s" % [mark, kind_s, String(o.get("label", str(oid)))]
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lb.add_theme_font_size_override("font_size", 13)
		lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN if st_v == &"completed" else (ViewSettings.COL_RED if st_v == &"failed" else ViewSettings.COL_TEXT))
		obj_box.add_child(lb)


func refresh_orders(legal_orders: Array[Dictionary], active_order: StringName, busy: bool, unit_orders: Array[StringName] = []) -> void:
	for c: Node in order_bar.get_children():
		c.queue_free()
	_order_buttons.clear()
	if legal_orders.is_empty() and unit_orders.is_empty():
		var hint: Label = Label.new()
		hint.text = "点击我军棋子选择单位"
		hint.add_theme_color_override("font_color", ViewSettings.COL_DIM)
		order_bar.add_child(hint)
		return
	var legal_map: Dictionary = {}
	for entry: Dictionary in legal_orders:
		legal_map[StringName(entry.get("order", &""))] = entry
	# 先按法律列表渲染可用指令，再把该单位尚未满足条件的进攻指令灰显展示
	var shown: Dictionary = {}
	for entry: Dictionary in legal_orders:
		var oid: StringName = StringName(entry.get("order", &""))
		shown[oid] = true
		var ap_cost: int = int(entry.get("ap", 0))
		var ammo_cost: int = int(entry.get("ammo", 0))
		var b: Button = Button.new()
		var label: String = str(ORDER_NAMES.get(oid, String(oid)))
		if ap_cost > 0:
			label += " %dAP" % ap_cost
		if ammo_cost > 0:
			label += "/%d弹" % ammo_cost
		b.text = label
		b.toggle_mode = oid in [&"move", &"feint", &"volley", &"mg_suppress", &"ambush", &"melee", &"drag_attach"]
		b.button_pressed = (oid == active_order)
		b.disabled = busy
		var id_copy: StringName = oid
		b.pressed.connect(func() -> void: order_selected.emit(id_copy))
		order_bar.add_child(b)
		_order_buttons[oid] = b
	for uo: StringName in unit_orders:
		if shown.has(uo):
			continue
		var db: Button = Button.new()
		db.text = str(ORDER_NAMES.get(uo, String(uo)))
		db.disabled = true
		db.tooltip_text = "当前射程内无有效目标，或 AP/弹药/隐蔽条件不足"
		order_bar.add_child(db)


func set_tip(t: String) -> void:
	tip_lb.text = t


func push_log(bbcode: String) -> void:
	log_rt.append_text(bbcode + "\n")


func show_banner(text: String, col: Color = ViewSettings.COL_GOLD, dur: float = 1.6) -> void:
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	banner_lb.text = text
	banner_lb.modulate = col
	banner_lb.modulate.a = 1.0
	banner_lb.visible = true
	_banner_tween = create_tween()
	_banner_tween.tween_interval(dur / maxf(ViewSettings.anim_speed, 0.5))
	_banner_tween.tween_property(banner_lb, "modulate:a", 0.0, 0.5)
	_banner_tween.tween_callback(func() -> void: banner_lb.visible = false)
