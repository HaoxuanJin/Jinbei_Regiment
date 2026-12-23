class_name BattleHUD
extends CanvasLayer
## M1.5 战斗主 HUD：无 3D 骰子；含 6 AP 统一池、敌方火力网开关(V)、撤销纯移动(Z)、UoC2 战果预览面板、轻量悬停预判条。

signal order_selected(order_id: StringName)
signal preview_order_switched(order_id: StringName)
signal unit_tab_selected(unit_id: StringName)
signal end_turn_pressed
signal start_battle_pressed
signal deploy_rotate_pressed
signal undo_pressed
signal threat_toggled(enabled: bool)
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
	&"grenadier": "迫击炮曲射",
	&"ambush": "沟壑奇袭",
	&"melee": "白刃突袭",
	&"overwatch": "警戒伏击",
	&"entrench": "构筑掩体",
	&"sabotage_road": "破坏公路",
	&"drag_attach": "挂钩拖拽",
	&"drag_release": "放下资产",
	&"extract": "撤离战场",
	&"hold": "待命休整",
}

var round_lb: Label
var phase_lb: Label
var warn_lb: Label
var pow_lb: Label
var alert_clock: AlertClock
var unit_tabs: HBoxContainer
var obj_box: VBoxContainer
var unit_card: UnitCard
var order_bar: HBoxContainer
var deploy_bar: HBoxContainer
var plate_layer: UnitPlateLayer
var preview_panel: CombatPreviewPanel
var hover_panel: PanelContainer
var hover_lb: RichTextLabel
var log_rt: RichTextLabel
var tip_lb: Label
var banner_lb: Label
var btn_threat: Button
var btn_undo: Button
var btn_end_turn: Button
var btn_start_battle: Button
var btn_deploy_rot: Button
var btn_withdraw: Button
var btn_speed: Button
var btn_skip: Button
var settings_modal: SettingsModal
var settlement: SettlementOverlay
var _withdraw_dialog: ConfirmationDialog
var _order_buttons: Dictionary = {}
var _hotkey_orders: Array[StringName] = []
var _banner_tween: Tween


func _ready() -> void:
	layer = 5
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	plate_layer = UnitPlateLayer.new()
	root.add_child(plate_layer)
	_build_top_bar(root)
	_build_objectives(root)
	_build_bottom_left(root)
	_build_bottom_center(root)
	_build_bottom_right(root)
	_build_hover_bubble(root)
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
	hb.add_theme_constant_override("separation", 10)
	bar.add_child(hb)
	var rp: VBoxContainer = VBoxContainer.new()
	rp.custom_minimum_size = Vector2(165, 0)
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
	unit_tabs = HBoxContainer.new()
	unit_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unit_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	unit_tabs.add_theme_constant_override("separation", 6)
	hb.add_child(unit_tabs)
	pow_lb = Label.new()
	pow_lb.visible = false
	pow_lb.add_theme_font_size_override("font_size", 14)
	pow_lb.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	hb.add_child(pow_lb)
	btn_threat = Button.new()
	btn_threat.text = "敌方火力网 [V]"
	btn_threat.toggle_mode = true
	btn_threat.toggled.connect(func(on: bool) -> void: threat_toggled.emit(on))
	hb.add_child(btn_threat)
	btn_speed = Button.new()
	btn_speed.text = _speed_text()
	btn_speed.pressed.connect(_cycle_speed)
	hb.add_child(btn_speed)
	btn_skip = Button.new()
	btn_skip.text = "跳过 [Space]"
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
	p.offset_left = -375
	p.offset_right = -10
	p.offset_top = 84
	p.offset_bottom = 248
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
	box.offset_top = -360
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
	wrap.offset_left = -450
	wrap.offset_right = 415
	wrap.offset_top = -128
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
	hb.add_theme_constant_override("separation", 5)
	p.add_child(hb)
	order_bar = HBoxContainer.new()
	order_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	order_bar.add_theme_constant_override("separation", 4)
	hb.add_child(order_bar)
	deploy_bar = HBoxContainer.new()
	deploy_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deploy_bar.add_theme_constant_override("separation", 10)
	deploy_bar.visible = false
	var d_hint: Label = Label.new()
	d_hint.text = "战前部署：左键选单位，点绿色部署格换位/摆放"
	d_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_hint.add_theme_font_size_override("font_size", 14)
	d_hint.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	deploy_bar.add_child(d_hint)
	btn_deploy_rot = Button.new()
	btn_deploy_rot.text = "旋转朝向 [R]"
	btn_deploy_rot.pressed.connect(func() -> void: deploy_rotate_pressed.emit())
	deploy_bar.add_child(btn_deploy_rot)
	btn_start_battle = Button.new()
	btn_start_battle.text = "伏击就绪 · 开始行动"
	btn_start_battle.custom_minimum_size = Vector2(190, 40)
	btn_start_battle.add_theme_font_size_override("font_size", 16)
	btn_start_battle.pressed.connect(func() -> void: start_battle_pressed.emit())
	deploy_bar.add_child(btn_start_battle)
	hb.add_child(deploy_bar)
	btn_undo = Button.new()
	btn_undo.text = "撤销移动 [Z]"
	btn_undo.disabled = true
	btn_undo.pressed.connect(func() -> void: undo_pressed.emit())
	hb.add_child(btn_undo)
	btn_withdraw = Button.new()
	btn_withdraw.text = "全军撤离"
	btn_withdraw.visible = false
	btn_withdraw.pressed.connect(func() -> void: _withdraw_dialog.popup_centered())
	hb.add_child(btn_withdraw)
	btn_end_turn = Button.new()
	btn_end_turn.text = "结束回合"
	btn_end_turn.custom_minimum_size = Vector2(92, 38)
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
	preview_panel = CombatPreviewPanel.new()
	preview_panel.order_switched.connect(func(oid: StringName) -> void: preview_order_switched.emit(oid))
	preview_panel.confirmed.connect(func() -> void: attack_confirmed.emit())
	preview_panel.cancelled.connect(func() -> void: attack_cancelled.emit())
	vb.add_child(preview_panel)
	var lp: PanelContainer = PanelContainer.new()
	lp.custom_minimum_size = Vector2(365, 195)
	log_rt = RichTextLabel.new()
	log_rt.bbcode_enabled = true
	log_rt.scroll_following = true
	log_rt.custom_minimum_size = Vector2(345, 178)
	log_rt.add_theme_font_size_override("normal_font_size", 13)
	lp.add_child(log_rt)
	vb.add_child(lp)


func _build_hover_bubble(root: Control) -> void:
	hover_panel = PanelContainer.new()
	var sb: StyleBoxFlat = ViewSettings.make_box(Color(0.08, 0.06, 0.045, 0.94), ViewSettings.COL_GOLD, 1, 4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	hover_panel.add_theme_stylebox_override("panel", sb)
	hover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_panel.visible = false
	hover_lb = RichTextLabel.new()
	hover_lb.bbcode_enabled = true
	hover_lb.fit_content = true
	hover_lb.scroll_active = false
	hover_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hover_lb.custom_minimum_size = Vector2(280, 0)
	hover_lb.add_theme_font_size_override("normal_font_size", 13)
	hover_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_panel.add_child(hover_lb)
	root.add_child(hover_panel)


func show_hover_bubble(screen_pos: Vector2, bbcode: String) -> void:
	if bbcode == "":
		hover_panel.visible = false
		return
	hover_lb.text = bbcode
	hover_panel.visible = true
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var x: float = clampf(screen_pos.x + 18.0, 12.0, vp.x - 320.0)
	var y: float = clampf(screen_pos.y - 72.0, 84.0, vp.y - 160.0)
	hover_panel.position = Vector2(x, y)


func hide_hover_bubble() -> void:
	hover_panel.visible = false


func _build_banner(root: Control) -> void:
	banner_lb = Label.new()
	banner_lb.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner_lb.offset_left = -360
	banner_lb.offset_right = 360
	banner_lb.offset_top = 90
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


func refresh_state(state: BattleState, selected_id: StringName, busy: bool, can_undo: bool = false) -> void:
	var is_deploy: bool = (state.phase == &"deployment")
	round_lb.text = "战前部署阶段" if is_deploy else ("第 %d / %d 回合" % [state.current_round, state.turn_limit])
	var ph_cn: Dictionary = {&"deployment": "布置北侧伏击阵地", &"player": "我方行动阶段", &"enemy": "敌军行动阶段", &"end": "回合结算", &"over": "战斗结束"}
	phase_lb.text = str(ph_cn.get(state.phase, String(state.phase)))
	phase_lb.add_theme_color_override("font_color", ViewSettings.COL_GOLD if is_deploy else (ViewSettings.COL_GREEN if state.phase == &"player" else ViewSettings.COL_RED))
	alert_clock.set_alert(state.alert)
	pow_lb.visible = state.pows_captured > 0 or state.stragglers_rallied > 0
	if pow_lb.visible:
		pow_lb.text = "俘虏 %d | 收拢 %d" % [state.pows_captured, state.stragglers_rallied]
	order_bar.visible = not is_deploy
	deploy_bar.visible = is_deploy
	btn_end_turn.visible = not is_deploy
	btn_undo.visible = not is_deploy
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
	btn_undo.disabled = busy or not can_undo or state.phase != &"player" or state.over
	btn_withdraw.visible = state.extraction_open and not state.over
	btn_withdraw.disabled = busy or state.phase != &"player"
	btn_skip.visible = busy
	btn_speed.text = _speed_text()
	for c: Node in unit_tabs.get_children():
		c.queue_free()
	for u: UnitState in state.active_units(&"player"):
		var b: Button = Button.new()
		b.text = "%s (%sAP)" % [Piece.short_name_for(u.name, String(u.template)), UnitCard.fmt_ap(u.ap)]
		b.toggle_mode = true
		b.button_pressed = (u.id == selected_id)
		b.disabled = busy
		var uid: StringName = u.id
		b.pressed.connect(func() -> void: unit_tab_selected.emit(uid))
		unit_tabs.add_child(b)
	for c: Node in obj_box.get_children():
		c.queue_free()
	for oid: Variant in state.objectives.keys():
		var o: Dictionary = state.objectives[oid]
		var st_v: StringName = StringName(o.get("state", &"active"))
		var kind_s: String = "【主】" if StringName(o.get("type", o.get("kind", &"secondary"))) == &"primary" else "【次】"
		var mark: String = "✔" if st_v == &"completed" else ("✘" if st_v == &"failed" else "○")
		var lb: Label = Label.new()
		lb.text = "%s %s%s" % [mark, kind_s, str(o.get("label", str(oid)))]
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lb.add_theme_font_size_override("font_size", 13)
		lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN if st_v == &"completed" else (ViewSettings.COL_RED if st_v == &"failed" else ViewSettings.COL_TEXT))
		obj_box.add_child(lb)


func refresh_orders(legal_orders: Array[Dictionary], active_order: StringName, busy: bool, unit_orders: Array[StringName] = []) -> void:
	for c: Node in order_bar.get_children():
		c.queue_free()
	_order_buttons.clear()
	_hotkey_orders.clear()
	if legal_orders.is_empty() and unit_orders.is_empty():
		var hint: Label = Label.new()
		hint.text = "点击我军棋子选择单位  |  Tab 切单位  |  V 敌方火力网"
		hint.add_theme_color_override("font_color", ViewSettings.COL_DIM)
		order_bar.add_child(hint)
		return
	var shown: Dictionary = {}
	var idx: int = 0
	for entry: Dictionary in legal_orders:
		var oid: StringName = StringName(entry.get("order", &""))
		shown[oid] = true
		idx += 1
		var ap_cost: float = float(entry.get("ap", 0.0))
		var ammo_cost: int = int(entry.get("ammo", 0))
		var b: Button = Button.new()
		var prefix: String = "[%d]" % idx if idx <= 6 else ""
		var label: String = prefix + str(ORDER_NAMES.get(oid, String(oid)))
		if ap_cost > 0.0:
			label += " %sAP" % UnitCard.fmt_ap(ap_cost)
		if ammo_cost > 0:
			label += "/%d弹" % ammo_cost
		b.text = label
		b.add_theme_font_size_override("font_size", 13)
		b.toggle_mode = oid in [&"move", &"feint", &"volley", &"mg_suppress", &"ambush", &"melee", &"drag_attach", &"sabotage_road"]
		b.button_pressed = (oid == active_order)
		b.disabled = busy
		var id_copy: StringName = oid
		b.pressed.connect(func() -> void: order_selected.emit(id_copy))
		order_bar.add_child(b)
		_order_buttons[oid] = b
		if idx <= 6:
			_hotkey_orders.append(oid)
	for uo: StringName in unit_orders:
		if shown.has(uo):
			continue
		var db: Button = Button.new()
		db.text = str(ORDER_NAMES.get(uo, String(uo)))
		db.add_theme_font_size_override("font_size", 13)
		db.disabled = true
		db.tooltip_text = "当前无有效目标或 AP/弹药/地形条件不足"
		order_bar.add_child(db)


func hotkey_order(slot_1_based: int) -> StringName:
	if slot_1_based >= 1 and slot_1_based <= _hotkey_orders.size():
		return _hotkey_orders[slot_1_based - 1]
	return &""


func set_tip(t: String) -> void:
	tip_lb.text = t


func push_log(bbcode: String) -> void:
	log_rt.append_text(bbcode + "\n")


func show_banner(text: String, col: Color = ViewSettings.COL_GOLD, dur: float = 1.5) -> void:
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
