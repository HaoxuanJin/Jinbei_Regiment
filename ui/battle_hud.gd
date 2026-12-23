class_name BattleHUD
extends CanvasLayer
## M2.6 Headquarters: WWII 风格战斗主 HUD：
## - 顶部居中紧凑暗铁抬头条（回合/警戒雷达/俘虏 + 4 枚带 6 格 AP 进度条与状态灯的快捷部队卡 + 火力网/倍速/战报[L]/设置）
## - 左上紧凑任务卡 + 2-3 条自动淡出精简战报飘条；完整战报收入可折叠 1939 牛皮纸战报抽屉
## - 底部经典三段式指挥栏：左下肖像单位卡 / 正中 68×66 矢量机械技能槽 / 右下实时战术小地图 + 大号结束回合按钮（全员无 AP 金色呼吸）

signal order_selected(order_id: StringName)
signal preview_order_switched(order_id: StringName)
signal unit_tab_selected(unit_id: StringName)
signal end_turn_pressed
signal start_battle_pressed
signal deploy_rotate_pressed
signal undo_pressed
signal threat_toggled(enabled: bool)
signal minimap_jump(world_pos: Vector3)
signal withdraw_all_confirmed
signal attack_confirmed
signal attack_cancelled
signal skip_pressed
signal settings_pressed
signal restart_pressed
signal title_pressed

const ORDER_NAMES: Dictionary = {
	&"move": "移动",
	&"feint": "佯攻",
	&"volley": "齐射",
	&"mg_suppress": "机枪压制",
	&"grenadier": "迫击炮",
	&"ambush": "奇袭",
	&"melee": "白刃",
	&"overwatch": "警戒",
	&"entrench": "掘壕",
	&"sabotage_road": "破路",
	&"drag_attach": "挂炮",
	&"drag_release": "放下",
	&"extract": "撤离",
	&"hold": "休整",
}

var round_lb: Label
var phase_lb: Label
var warn_lb: Label
var pow_lb: Label
var alert_clock: AlertClock
var unit_tabs: HBoxContainer
var obj_box: VBoxContainer
var toast_box: VBoxContainer
var unit_card: UnitCard
var order_bar: HBoxContainer
var deploy_bar: HBoxContainer
var plate_layer: UnitPlateLayer
var preview_panel: CombatPreviewPanel
var minimap: TacticalMinimap
var hover_panel: PanelContainer
var hover_lb: RichTextLabel
var log_drawer: PanelContainer
var log_rt: RichTextLabel
var tip_lb: Label
var banner_lb: Label
var btn_threat: Button
var btn_log: Button
var btn_end_turn: Button
var btn_start_battle: Button
var btn_deploy_rot: Button
var btn_withdraw: Button
var btn_speed: Button
var btn_skip: Button
var settings_modal: SettingsModal
var settlement: SettlementOverlay
var _withdraw_dialog: ConfirmationDialog
var _hotkey_orders: Array[StringName] = []
var _banner_tween: Tween
var _end_turn_pulse: bool = false
var _pulse_t: float = 0.0


func _ready() -> void:
	layer = 5
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	plate_layer = UnitPlateLayer.new()
	root.add_child(plate_layer)
	_build_top_bar(root)
	_build_top_left_info(root)
	_build_bottom_three_part(root)
	_build_right_preview_and_drawer(root)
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


func _process(delta: float) -> void:
	if _end_turn_pulse and btn_end_turn != null and not btn_end_turn.disabled:
		_pulse_t += delta * 4.5
		var k: float = 0.5 + 0.5 * sin(_pulse_t)
		btn_end_turn.modulate = Color(1.0, 0.92 + 0.08 * k, 0.72 + 0.25 * k)
	elif btn_end_turn != null:
		btn_end_turn.modulate = Color.WHITE


func _build_top_bar(root: Control) -> void:
	var bar: PanelContainer = PanelContainer.new()
	bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	bar.offset_left = -640
	bar.offset_right = 640
	bar.offset_top = 8
	bar.offset_bottom = 72
	bar.add_theme_stylebox_override("panel", UiTheme.steel_panel(12, 6))
	root.add_child(bar)
	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	bar.add_child(hb)
	# 左段：回合 + 警戒雷达 + 俘虏
	var rp: VBoxContainer = VBoxContainer.new()
	rp.custom_minimum_size = Vector2(142, 0)
	round_lb = Label.new()
	round_lb.text = "第 1 / 14 回合"
	round_lb.add_theme_font_size_override("font_size", 17)
	round_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	phase_lb = Label.new()
	phase_lb.text = "我方行动阶段"
	phase_lb.add_theme_font_size_override("font_size", 12)
	phase_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	rp.add_child(round_lb)
	rp.add_child(phase_lb)
	hb.add_child(rp)
	alert_clock = AlertClock.new()
	alert_clock.custom_minimum_size = Vector2(48, 48)
	hb.add_child(alert_clock)
	var avb: VBoxContainer = VBoxContainer.new()
	avb.custom_minimum_size = Vector2(150, 0)
	warn_lb = Label.new()
	warn_lb.text = "车队未惊动"
	warn_lb.add_theme_font_size_override("font_size", 13)
	warn_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	pow_lb = Label.new()
	pow_lb.text = "俘虏 0"
	pow_lb.add_theme_font_size_override("font_size", 12)
	pow_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	avb.add_child(warn_lb)
	avb.add_child(pow_lb)
	hb.add_child(avb)
	# 中段：4 枚带 6 格 AP 进度条与状态灯的紧凑部队快捷卡
	unit_tabs = HBoxContainer.new()
	unit_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unit_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	unit_tabs.add_theme_constant_override("separation", 6)
	hb.add_child(unit_tabs)
	# 右段：工具钮
	btn_threat = Button.new()
	btn_threat.text = "火力网[V]"
	btn_threat.toggle_mode = true
	btn_threat.add_theme_font_size_override("font_size", 13)
	btn_threat.toggled.connect(func(on: bool) -> void: threat_toggled.emit(on))
	hb.add_child(btn_threat)
	btn_speed = Button.new()
	btn_speed.text = _speed_text()
	btn_speed.add_theme_font_size_override("font_size", 13)
	btn_speed.pressed.connect(_cycle_speed)
	hb.add_child(btn_speed)
	btn_log = Button.new()
	btn_log.text = "战报[L]"
	btn_log.toggle_mode = true
	btn_log.add_theme_font_size_override("font_size", 13)
	btn_log.toggled.connect(func(on: bool) -> void:
		Sfx.play(&"ui_mech_click")
		if log_drawer:
			log_drawer.visible = on
	)
	hb.add_child(btn_log)
	btn_skip = Button.new()
	btn_skip.text = "跳过"
	btn_skip.visible = false
	btn_skip.pressed.connect(func() -> void: skip_pressed.emit())
	hb.add_child(btn_skip)
	var btn_set: Button = Button.new()
	btn_set.text = "设置"
	btn_set.add_theme_font_size_override("font_size", 13)
	btn_set.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		settings_modal.visible = true
		settings_pressed.emit()
	)
	hb.add_child(btn_set)


func _build_top_left_info(root: Control) -> void:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.anchor_left = 0.0
	vb.anchor_top = 0.0
	vb.offset_left = 12
	vb.offset_right = 328
	vb.offset_top = 80
	vb.offset_bottom = 340
	vb.add_theme_constant_override("separation", 6)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vb)
	var obj_panel: PanelContainer = PanelContainer.new()
	obj_panel.add_theme_stylebox_override("panel", UiTheme.steel_panel(10, 6))
	vb.add_child(obj_panel)
	var ovb: VBoxContainer = VBoxContainer.new()
	ovb.add_theme_constant_override("separation", 3)
	obj_panel.add_child(ovb)
	var hdr: Label = Label.new()
	hdr.text = "作战目标"
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	ovb.add_child(hdr)
	obj_box = VBoxContainer.new()
	obj_box.add_theme_constant_override("separation", 2)
	ovb.add_child(obj_box)
	# 2-3 条自动淡出的精简战报飘条
	toast_box = VBoxContainer.new()
	toast_box.add_theme_constant_override("separation", 4)
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(toast_box)


func _build_bottom_three_part(root: Control) -> void:
	# 1) 左下：暗铁钢板肖像单位卡
	var bl: VBoxContainer = VBoxContainer.new()
	bl.anchor_left = 0.0
	bl.anchor_right = 0.0
	bl.anchor_top = 1.0
	bl.anchor_bottom = 1.0
	bl.offset_left = 10
	bl.offset_right = 376
	bl.offset_top = -150
	bl.offset_bottom = -10
	bl.alignment = BoxContainer.ALIGNMENT_END
	bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bl)
	unit_card = UnitCard.new()
	bl.add_child(unit_card)
	# 2) 正中：提示条 + 大号 68×66 机械方形技能栏
	var bc: VBoxContainer = VBoxContainer.new()
	bc.anchor_left = 0.5
	bc.anchor_right = 0.5
	bc.anchor_top = 1.0
	bc.anchor_bottom = 1.0
	bc.offset_left = -410
	bc.offset_right = 440
	bc.offset_top = -114
	bc.offset_bottom = -10
	bc.alignment = BoxContainer.ALIGNMENT_END
	bc.add_theme_constant_override("separation", 4)
	bc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bc)
	tip_lb = Label.new()
	tip_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip_lb.add_theme_font_size_override("font_size", 13)
	tip_lb.add_theme_color_override("font_color", Color(0.98, 0.94, 0.80))
	tip_lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.92))
	tip_lb.add_theme_constant_override("outline_size", 5)
	bc.add_child(tip_lb)
	var bar_p: PanelContainer = PanelContainer.new()
	bar_p.add_theme_stylebox_override("panel", UiTheme.steel_panel(8, 6))
	bc.add_child(bar_p)
	var bhb: HBoxContainer = HBoxContainer.new()
	bhb.alignment = BoxContainer.ALIGNMENT_CENTER
	bhb.add_theme_constant_override("separation", 6)
	bar_p.add_child(bhb)
	order_bar = HBoxContainer.new()
	order_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	order_bar.add_theme_constant_override("separation", 5)
	bhb.add_child(order_bar)
	deploy_bar = HBoxContainer.new()
	deploy_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	deploy_bar.add_theme_constant_override("separation", 10)
	deploy_bar.visible = false
	var dh: Label = Label.new()
	dh.text = "战前部署：左键选单位，点绿色部署格换位/摆放"
	dh.add_theme_font_size_override("font_size", 14)
	dh.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	deploy_bar.add_child(dh)
	btn_deploy_rot = Button.new()
	btn_deploy_rot.text = "旋转朝向 [R]"
	btn_deploy_rot.custom_minimum_size = Vector2(115, 42)
	btn_deploy_rot.pressed.connect(func() -> void: deploy_rotate_pressed.emit())
	deploy_bar.add_child(btn_deploy_rot)
	btn_start_battle = Button.new()
	btn_start_battle.text = "伏击就绪 · 开始行动"
	btn_start_battle.custom_minimum_size = Vector2(205, 44)
	btn_start_battle.add_theme_font_size_override("font_size", 16)
	UiTheme.style_red_stamp_button(btn_start_battle)
	btn_start_battle.pressed.connect(func() -> void: start_battle_pressed.emit())
	deploy_bar.add_child(btn_start_battle)
	bhb.add_child(deploy_bar)
	# 3) 右下：实时战术小地图 + 大号结束回合按钮
	var br: PanelContainer = PanelContainer.new()
	br.anchor_left = 1.0
	br.anchor_right = 1.0
	br.anchor_top = 1.0
	br.anchor_bottom = 1.0
	br.offset_left = -224
	br.offset_right = -10
	br.offset_top = -212
	br.offset_bottom = -10
	br.add_theme_stylebox_override("panel", UiTheme.steel_panel(8, 8))
	root.add_child(br)
	var br_vb: VBoxContainer = VBoxContainer.new()
	br_vb.add_theme_constant_override("separation", 6)
	br.add_child(br_vb)
	minimap = TacticalMinimap.new()
	minimap.jump_requested.connect(func(wp: Vector3) -> void: minimap_jump.emit(wp))
	br_vb.add_child(minimap)
	var br_btns: HBoxContainer = HBoxContainer.new()
	br_btns.add_theme_constant_override("separation", 6)
	br_vb.add_child(br_btns)
	btn_withdraw = Button.new()
	btn_withdraw.text = "全军撤离"
	btn_withdraw.visible = false
	btn_withdraw.custom_minimum_size = Vector2(78, 42)
	btn_withdraw.pressed.connect(func() -> void: _withdraw_dialog.popup_centered())
	br_btns.add_child(btn_withdraw)
	btn_end_turn = Button.new()
	btn_end_turn.text = "结束回合"
	btn_end_turn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_end_turn.custom_minimum_size = Vector2(0, 42)
	btn_end_turn.add_theme_font_size_override("font_size", 16)
	UiTheme.style_red_stamp_button(btn_end_turn)
	btn_end_turn.pressed.connect(func() -> void: end_turn_pressed.emit())
	br_btns.add_child(btn_end_turn)


func _build_right_preview_and_drawer(root: Control) -> void:
	# 右侧攻守对决战果预览卡（位于小地图上方）
	var pv_wrap: VBoxContainer = VBoxContainer.new()
	pv_wrap.anchor_left = 1.0
	pv_wrap.anchor_right = 1.0
	pv_wrap.anchor_top = 0.0
	pv_wrap.anchor_bottom = 1.0
	pv_wrap.offset_left = -388
	pv_wrap.offset_right = -10
	pv_wrap.offset_top = 82
	pv_wrap.offset_bottom = -222
	pv_wrap.alignment = BoxContainer.ALIGNMENT_END
	pv_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pv_wrap)
	preview_panel = CombatPreviewPanel.new()
	preview_panel.order_switched.connect(func(oid: StringName) -> void: preview_order_switched.emit(oid))
	preview_panel.confirmed.connect(func() -> void: attack_confirmed.emit())
	preview_panel.cancelled.connect(func() -> void: attack_cancelled.emit())
	pv_wrap.add_child(preview_panel)
	# 1939 做旧战地牛皮纸战报抽屉（按 L 或点顶栏战报按钮展开）
	log_drawer = PanelContainer.new()
	log_drawer.anchor_left = 1.0
	log_drawer.anchor_right = 1.0
	log_drawer.anchor_top = 0.0
	log_drawer.anchor_bottom = 1.0
	log_drawer.offset_left = -410
	log_drawer.offset_right = -12
	log_drawer.offset_top = 82
	log_drawer.offset_bottom = -222
	log_drawer.add_theme_stylebox_override("panel", UiTheme.paper_panel(16, 12))
	log_drawer.visible = false
	root.add_child(log_drawer)
	var dvb: VBoxContainer = VBoxContainer.new()
	dvb.add_theme_constant_override("separation", 6)
	log_drawer.add_child(dvb)
	var dhdr: HBoxContainer = HBoxContainer.new()
	var dt: Label = Label.new()
	dt.text = "战地实录 · 团部电报日志"
	dt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dt.add_theme_font_override("font", ViewSettings.title_font)
	dt.add_theme_font_size_override("font_size", 20)
	dt.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
	dhdr.add_child(dt)
	var dclose: Button = Button.new()
	dclose.text = "收起"
	UiTheme.style_paper_button(dclose)
	dclose.pressed.connect(func() -> void:
		btn_log.button_pressed = false
		log_drawer.visible = false
	)
	dhdr.add_child(dclose)
	dvb.add_child(dhdr)
	var line: ColorRect = ColorRect.new()
	line.custom_minimum_size = Vector2(0, 2)
	line.color = UiTheme.PENCIL_RED
	dvb.add_child(line)
	log_rt = RichTextLabel.new()
	log_rt.bbcode_enabled = true
	log_rt.scroll_following = true
	log_rt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_rt.add_theme_color_override("default_color", UiTheme.PAPER_INK)
	log_rt.add_theme_font_size_override("normal_font_size", 13)
	dvb.add_child(log_rt)


func _build_hover_bubble(root: Control) -> void:
	hover_panel = PanelContainer.new()
	hover_panel.add_theme_stylebox_override("panel", UiTheme.steel_panel(10, 6))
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
	var y: float = clampf(screen_pos.y - 72.0, 84.0, vp.y - 180.0)
	hover_panel.position = Vector2(x, y)


func hide_hover_bubble() -> void:
	hover_panel.visible = false


func _build_banner(root: Control) -> void:
	banner_lb = Label.new()
	banner_lb.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner_lb.offset_left = -360
	banner_lb.offset_right = 360
	banner_lb.offset_top = 82
	banner_lb.offset_bottom = 140
	banner_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_lb.add_theme_font_override("font", ViewSettings.title_font)
	banner_lb.add_theme_font_size_override("font_size", 32)
	banner_lb.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02, 0.95))
	banner_lb.add_theme_constant_override("outline_size", 10)
	banner_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_lb.visible = false
	root.add_child(banner_lb)


func _speed_text() -> String:
	return "%d×" % int(ViewSettings.anim_speed)


func _cycle_speed() -> void:
	Sfx.play(&"ui_mech_click")
	if ViewSettings.anim_speed < 1.5:
		ViewSettings.anim_speed = 2.0
	elif ViewSettings.anim_speed < 3.0:
		ViewSettings.anim_speed = 4.0
	else:
		ViewSettings.anim_speed = 1.0
	ViewSettings.apply()
	btn_speed.text = _speed_text()


func toggle_log_drawer() -> void:
	if btn_log:
		btn_log.button_pressed = not btn_log.button_pressed


func refresh_state(state: BattleState, selected_id: StringName, busy: bool, _can_undo: bool = false) -> void:
	var is_deploy: bool = (state.phase == &"deployment")
	round_lb.text = "战前部署" if is_deploy else ("第 %d / %d 回合" % [state.current_round, state.turn_limit])
	var ph_cn: Dictionary = {&"deployment": "布置北侧伏击阵地", &"player": "我方行动阶段", &"enemy": "敌军行动阶段", &"end": "回合结算", &"over": "战斗结束"}
	phase_lb.text = str(ph_cn.get(state.phase, String(state.phase)))
	phase_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD if is_deploy else (ViewSettings.COL_GREEN if state.phase == &"player" else UiTheme.ALERT_RED))
	alert_clock.set_alert(state.alert)
	pow_lb.text = "俘虏 %d | 收拢 %d" % [state.pows_captured, state.stragglers_rallied]
	pow_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD if state.pows_captured > 0 else UiTheme.TEXT_DIM)
	var reinf_r: int = state.next_reinforcement_round()
	var warned: bool = bool(state.reinforcement.get("warned", false))
	var arrived: bool = bool(state.reinforcement.get("arrived", false))
	if arrived:
		warn_lb.text = "日军增援已抵达！"
		warn_lb.add_theme_color_override("font_color", UiTheme.ALERT_RED)
	elif warned and reinf_r > 0:
		warn_lb.text = "增援第 %d 回合抵达" % reinf_r
		warn_lb.add_theme_color_override("font_color", Color(1.0, 0.42, 0.30))
	elif state.convoy_alerted:
		warn_lb.text = "车队已惊动"
		warn_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	else:
		warn_lb.text = "车队未惊动"
		warn_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	order_bar.visible = not is_deploy
	deploy_bar.visible = is_deploy
	btn_end_turn.visible = not is_deploy
	btn_end_turn.disabled = busy or state.phase != &"player" or state.over
	btn_withdraw.visible = state.extraction_open and not state.over and not is_deploy
	btn_withdraw.disabled = busy or state.phase != &"player"
	btn_skip.visible = busy
	btn_speed.text = _speed_text()
	# 4 枚带 6 格 AP 进度条与状态灯的快捷部队卡
	for c: Node in unit_tabs.get_children():
		c.queue_free()
	var any_ap_left: bool = false
	for u: UnitState in state.active_units(&"player"):
		if u.ap >= 1.0:
			any_ap_left = true
		var card_btn: Button = _make_quick_unit_card(u, u.id == selected_id, busy)
		unit_tabs.add_child(card_btn)
	_end_turn_pulse = (not is_deploy) and (state.phase == &"player") and (not any_ap_left) and (not state.over)
	# 任务小卡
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
		lb.add_theme_font_size_override("font_size", 12)
		lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN if st_v == &"completed" else (UiTheme.ALERT_RED if st_v == &"failed" else UiTheme.TEXT_LIGHT))
		obj_box.add_child(lb)


func _make_quick_unit_card(u: UnitState, is_sel: bool, busy: bool) -> Button:
	var b: Button = Button.new()
	b.toggle_mode = true
	b.button_pressed = is_sel
	b.disabled = busy
	b.custom_minimum_size = Vector2(106, 44)
	var led: String = "●"
	var led_col: Color = ViewSettings.COL_GREEN if u.ap >= 1.0 else UiTheme.TEXT_DIM
	if u.pinned:
		led_col = UiTheme.ALERT_RED
	elif u.overwatch:
		led_col = UiTheme.BRONZE_GOLD
	b.text = "%s %s %sAP" % [led, Piece.short_name_for(u.name, String(u.template)), UnitCard.fmt_ap(u.ap)]
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_color_override("font_color", led_col if not is_sel else Color(1.0, 0.96, 0.80))
	var uid: StringName = u.id
	b.pressed.connect(func() -> void: unit_tab_selected.emit(uid))
	return b


func refresh_orders(legal_orders: Array[Dictionary], active_order: StringName, busy: bool, _unit_orders: Array[StringName] = [], can_undo: bool = false) -> void:
	for c: Node in order_bar.get_children():
		c.queue_free()
	_hotkey_orders.clear()
	if legal_orders.is_empty():
		var hint: Label = Label.new()
		hint.text = "点击我军单位下达指令  |  Tab 切单位  |  V 火力网  |  L 战报"
		hint.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		order_bar.add_child(hint)
		return
	var idx: int = 0
	for entry: Dictionary in legal_orders:
		var oid: StringName = StringName(entry.get("order", &""))
		idx += 1
		var ap_cost: float = float(entry.get("ap", 0.0))
		var ammo_cost: int = int(entry.get("ammo", 0))
		var tb: TacticalButton = TacticalButton.new()
		tb.icon_id = oid
		tb.hotkey_text = str(idx) if idx <= 6 else ""
		tb.label_text = str(ORDER_NAMES.get(oid, String(oid)))
		var cost_parts: Array[String] = []
		if ap_cost > 0.0:
			cost_parts.append("%sAP" % UnitCard.fmt_ap(ap_cost))
		if ammo_cost > 0:
			cost_parts.append("%d弹" % ammo_cost)
		tb.cost_text = "·".join(cost_parts)
		tb.toggle_mode = oid in [&"move", &"feint", &"volley", &"mg_suppress", &"grenadier", &"ambush", &"melee", &"drag_attach", &"sabotage_road"]
		tb.button_pressed = (oid == active_order)
		tb.disabled = busy
		var id_copy: StringName = oid
		tb.pressed.connect(func() -> void: order_selected.emit(id_copy))
		order_bar.add_child(tb)
		if idx <= 6:
			_hotkey_orders.append(oid)
	# 撤销移动机械键（仅可撤销时高亮可用）
	var ub: TacticalButton = TacticalButton.new()
	ub.icon_id = &"undo"
	ub.hotkey_text = "Z"
	ub.label_text = "撤销"
	ub.cost_text = "移动"
	ub.disabled = busy or not can_undo
	ub.pressed.connect(func() -> void: undo_pressed.emit())
	order_bar.add_child(ub)


func hotkey_order(slot_1_based: int) -> StringName:
	if slot_1_based >= 1 and slot_1_based <= _hotkey_orders.size():
		return _hotkey_orders[slot_1_based - 1]
	return &""


func set_tip(t: String) -> void:
	tip_lb.text = t


func push_log(bbcode: String) -> void:
	# 1) 写入 1939 牛皮纸战报抽屉（深墨色适配）
	var paper_bb: String = bbcode.replace("#f2bf52", "#a82820").replace("#ff6644", "#a82820").replace("#70e070", "#1e5c2a").replace("#80d070", "#1e5c2a")
	log_rt.append_text(paper_bb + "\n")
	# 2) 左上飘出最多 3 条自动淡出精简战报
	var p: PanelContainer = PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(8, 4))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rt: RichTextLabel = RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rt.custom_minimum_size = Vector2(296, 0)
	rt.add_theme_font_size_override("normal_font_size", 12)
	rt.text = bbcode
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(rt)
	toast_box.add_child(p)
	while toast_box.get_child_count() > 3:
		toast_box.get_child(0).queue_free()
	var tw: Tween = create_tween()
	tw.tween_interval(5.5)
	tw.tween_property(p, "modulate:a", 0.0, 0.8)
	tw.tween_callback(p.queue_free)


func show_banner(text: String, col: Color = UiTheme.BRONZE_GOLD, dur: float = 1.4) -> void:
	if _banner_tween and _banner_tween.is_valid():
		_banner_tween.kill()
	banner_lb.text = text
	banner_lb.modulate = col
	banner_lb.modulate.a = 1.0
	banner_lb.visible = true
	_banner_tween = create_tween()
	_banner_tween.tween_interval(dur / maxf(ViewSettings.anim_speed, 0.5))
	_banner_tween.tween_property(banner_lb, "modulate:a", 0.0, 0.45)
	_banner_tween.tween_callback(func() -> void: banner_lb.visible = false)
