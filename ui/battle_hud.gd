class_name BattleHUD
extends CanvasLayer
## M2.7 像素级 Headquarters: WWII 战地 HUD（≥86% 战场净空，彻底移除小地图与全宽顶栏）：
## - 左上：无框极简任务清单（□/☑）+ 最多 2 条自动淡出精简战报飘条
## - 顶部正中：超细单行暗铁抬头细条（top_strip.png：警戒度 / 车队态势 / 俘虏）
## - 右上角：暗铁剩余回合框 + 斜角拉丝暗红「结束回合」大按钮（btn_endturn_*.png）+ 3 枚极简工具小钮（火力网/战报/设置）
## - 屏幕右缘：纵向一列 5-6 枚圆形双环暗铁技能按钮（btn_circle_*.png + 纯白军标剪影）
## - 底部：超薄居中暗铁拉丝栏（panel_steel_9slice.png），左为紧凑活跃单位概要，右为 4 张 Blender 透明底 3D 部队缩略图卡（card_unit_*.png + thumb_*.png）

signal order_selected(order_id: StringName)
signal order_hovered(order_id: StringName, screen_pos: Vector2)
signal order_unhovered
signal preview_order_switched(order_id: StringName)
signal unit_tab_selected(unit_id: StringName)
signal unit_tab_hovered(unit_id: StringName, screen_pos: Vector2)
signal unit_tab_unhovered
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
signal briefing_pressed
signal restart_pressed
signal title_pressed
signal base_hub_pressed
signal card_selected(card_id: String)
signal hq_order_selected(order_id: String)
signal minimap_pan_requested(hex: Vector2i)

const ORDER_NAMES: Dictionary = {
	&"move": "移动",
	&"feint": "佯攻",
	&"volley": "齐射",
	&"mg_suppress": "压制",
	&"grenadier": "迫击",
	&"ambush": "奇袭",
	&"melee": "白刃",
	&"overwatch": "警戒",
	&"entrench": "掘壕",
	&"sabotage_road": "破路",
	&"place_mine": "埋雷",
	&"drag_attach": "挂炮",
	&"drag_release": "放下",
	&"extract": "撤离",
	&"forced_march": "急行军",
	&"hold": "休整",
}

var round_lb: Label
var phase_lb: Label
var alert_lb: Label
var warn_lb: Label
var pow_lb: Label
var unit_tabs: VBoxContainer
var right_unit_frame: PanelContainer
var obj_box: VBoxContainer
var toast_box: VBoxContainer
var unit_card: UnitCard
var skill_frame: PanelContainer
var order_bar: HBoxContainer
var deploy_bar: HBoxContainer
var plate_layer: UnitPlateLayer
var preview_panel: CombatPreviewPanel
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
var btn_deploy_mine: Button
var btn_withdraw: Button
var btn_speed: Button
var btn_skip: Button
var btn_briefing: Button
var briefing_modal: BriefingModal
var settings_modal: SettingsModal
var settlement: SettlementOverlay
var card_frame: PanelContainer
var card_bar: HBoxContainer
var minimap_panel: PanelContainer
var minimap: TacticalMinimap
var _withdraw_dialog: ConfirmationDialog
var _hotkey_orders: Array[StringName] = []
var _banner_tween: Tween
var _end_turn_pulse: bool = false
var _pulse_t: float = 0.0
var _alert_thresholds: Array[int] = [4, 8, 12]


func _ready() -> void:
	layer = 5
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	plate_layer = UnitPlateLayer.new()
	root.add_child(plate_layer)
	_build_top_center_strip(root)
	_build_top_left_objectives(root)
	_build_top_right_turn_cluster(root)
	_build_right_unit_column(root)
	_build_bottom_command_bar(root)
	_build_tactical_card_bar(root)
	_build_minimap(root)
	_build_right_preview_and_drawer(root)
	_build_hover_bubble(root)
	_build_banner(root)
	briefing_modal = BriefingModal.new()
	briefing_modal.visible = false
	root.add_child(briefing_modal)
	settings_modal = SettingsModal.new()
	settings_modal.show_battle_actions = true
	settings_modal.visible = false
	settings_modal.restart_requested.connect(func() -> void: restart_pressed.emit())
	settings_modal.title_requested.connect(func() -> void: title_pressed.emit())
	settings_modal.quit_requested.connect(func() -> void: get_tree().quit())
	root.add_child(settings_modal)
	settlement = SettlementOverlay.new()
	settlement.restart_requested.connect(func() -> void: restart_pressed.emit())
	settlement.title_requested.connect(func() -> void: title_pressed.emit())
	settlement.base_hub_requested.connect(func() -> void: base_hub_pressed.emit())
	root.add_child(settlement)
	_withdraw_dialog = ConfirmationDialog.new()
	_withdraw_dialog.title = "全军撤离确认"
	_withdraw_dialog.dialog_text = "确定下达全军撤离命令？\n位于撤离区内的单位将安全撤出；\n仍在撤离区外的单位将被日军合围，建制覆灭！"
	_withdraw_dialog.ok_button_text = "确认撤离"
	_withdraw_dialog.cancel_button_text = "继续作战"
	_withdraw_dialog.confirmed.connect(func() -> void: withdraw_all_confirmed.emit())
	root.add_child(_withdraw_dialog)
	if not ViewSettings.changed.is_connected(_on_view_settings_changed):
		ViewSettings.changed.connect(_on_view_settings_changed)


func _exit_tree() -> void:
	if ViewSettings.changed.is_connected(_on_view_settings_changed):
		ViewSettings.changed.disconnect(_on_view_settings_changed)


func _on_view_settings_changed() -> void:
	if btn_speed != null:
		btn_speed.text = _speed_text()


func _process(delta: float) -> void:
	if _end_turn_pulse and btn_end_turn != null and not btn_end_turn.disabled:
		_pulse_t += delta * 4.5
		var k: float = 0.5 + 0.5 * sin(_pulse_t)
		btn_end_turn.modulate = Color(1.0, 0.92 + 0.08 * k, 0.72 + 0.25 * k)
	elif btn_end_turn != null:
		btn_end_turn.modulate = Color.WHITE


func _build_tactical_card_bar(root: Control) -> void:
	card_frame = PanelContainer.new()
	card_frame.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	card_frame.offset_left = 14
	card_frame.offset_right = 760
	card_frame.offset_top = -146
	card_frame.offset_bottom = -96
	card_frame.add_theme_stylebox_override("panel", UiTheme.opaque_steel_frame(8, 6))
	card_frame.visible = false
	root.add_child(card_frame)
	card_bar = HBoxContainer.new()
	card_bar.add_theme_constant_override("separation", 6)
	card_frame.add_child(card_bar)


func update_tactical_cards(cards: Array[String], enabled: bool, hq_cp: int = 1, hq_cp_max: int = 1) -> void:
	if card_frame == null or card_bar == null:
		return
	for c: Node in card_bar.get_children():
		c.queue_free()
	card_frame.visible = true
	var can_act: bool = enabled and hq_cp > 0
	var tag: Label = Label.new()
	tag.text = "团部CP %d/%d:" % [hq_cp, hq_cp_max]
	tag.add_theme_font_size_override("font_size", 12)
	tag.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD if hq_cp > 0 else UiTheme.TEXT_DIM)
	card_bar.add_child(tag)
	# M4.5 常驻团部指令（与王牌战术卡共享每回合 CP）
	var hq_defs: Array = [
		["set_piece", "定点+1", "消耗 1 团部 CP：选中连队下次攻击 +1 偏移"],
		["feint_hq", "佯攻破警", "消耗 1 团部 CP：破除就近敌军警戒并压制 1 步"],
		["fire_support", "火力压制", "消耗 1 团部 CP + 重火力 1 弹：压制敌军 2 步"],
	]
	for hd: Array in hq_defs:
		var oid_s: String = str(hd[0])
		var bh: Button = Button.new()
		bh.text = str(hd[1])
		bh.tooltip_text = str(hd[2])
		bh.custom_minimum_size = Vector2(74, 32)
		bh.add_theme_font_size_override("font_size", 12)
		bh.disabled = not can_act
		bh.pressed.connect(func() -> void: hq_order_selected.emit(oid_s))
		card_bar.add_child(bh)
	var meta: Dictionary = BaseManager.tactical_cards_data()
	for cid: String in cards:
		var cdef: Dictionary = meta.get(cid, {})
		var b: Button = Button.new()
		b.text = "★" + str(cdef.get("name", cid))
		b.tooltip_text = str(cdef.get("desc", ""))
		b.custom_minimum_size = Vector2(96, 32)
		b.add_theme_font_size_override("font_size", 12)
		b.disabled = not can_act
		if can_act:
			UiTheme.style_red_stamp_button(b)
		b.pressed.connect(func() -> void: card_selected.emit(cid))
		card_bar.add_child(b)


func _build_minimap(root: Control) -> void:
	minimap_panel = PanelContainer.new()
	minimap_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	minimap_panel.offset_left = 14
	minimap_panel.offset_right = 250
	minimap_panel.offset_top = -308
	minimap_panel.offset_bottom = -152
	minimap_panel.add_theme_stylebox_override("panel", UiTheme.opaque_steel_frame(6, 6))
	minimap_panel.visible = false
	root.add_child(minimap_panel)
	minimap = TacticalMinimap.new()
	minimap.pan_requested.connect(func(hx: Vector2i) -> void: minimap_pan_requested.emit(hx))
	minimap_panel.add_child(minimap)


func update_minimap(st: BattleState) -> void:
	if minimap != null:
		minimap.update_state(st)


func toggle_minimap() -> void:
	if minimap_panel != null:
		minimap_panel.visible = not minimap_panel.visible


func _build_top_center_strip(root: Control) -> void:
	var strip: PanelContainer = PanelContainer.new()
	strip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	strip.offset_left = -250
	strip.offset_right = 250
	strip.offset_top = 8
	strip.offset_bottom = 42
	strip.add_theme_stylebox_override("panel", UiTheme.top_strip_panel(18, 4))
	root.add_child(strip)
	var hb: HBoxContainer = HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 18)
	strip.add_child(hb)
	alert_lb = Label.new()
	alert_lb.text = "警戒 0（下档 4）"
	alert_lb.add_theme_font_size_override("font_size", 13)
	alert_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	hb.add_child(alert_lb)
	warn_lb = Label.new()
	warn_lb.text = "车队未惊动"
	warn_lb.add_theme_font_size_override("font_size", 13)
	warn_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	hb.add_child(warn_lb)
	pow_lb = Label.new()
	pow_lb.text = "俘虏 0"
	pow_lb.add_theme_font_size_override("font_size", 12)
	pow_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	hb.add_child(pow_lb)


func _build_top_left_objectives(root: Control) -> void:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.anchor_left = 0.0
	vb.anchor_top = 0.0
	vb.offset_left = 14
	vb.offset_right = 310
	vb.offset_top = 12
	vb.offset_bottom = 260
	vb.add_theme_constant_override("separation", 5)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vb)
	# 极简半透明无厚框任务清单
	var obj_panel: PanelContainer = PanelContainer.new()
	var ob_sb: StyleBoxFlat = StyleBoxFlat.new()
	ob_sb.bg_color = Color(0.05, 0.06, 0.08, 0.48)
	ob_sb.border_color = Color(0.85, 0.65, 0.29, 0.35)
	ob_sb.border_width_left = 2
	ob_sb.content_margin_left = 8
	ob_sb.content_margin_right = 8
	ob_sb.content_margin_top = 5
	ob_sb.content_margin_bottom = 5
	obj_panel.add_theme_stylebox_override("panel", ob_sb)
	obj_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	vb.add_child(obj_panel)
	var ovb: VBoxContainer = VBoxContainer.new()
	ovb.add_theme_constant_override("separation", 2)
	obj_panel.add_child(ovb)
	var hdr_row: HBoxContainer = HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	ovb.add_child(hdr_row)
	var hdr: Label = Label.new()
	hdr.text = "作战目标"
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	hdr.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	hdr.add_theme_constant_override("outline_size", 3)
	hdr_row.add_child(hdr)
	btn_briefing = Button.new()
	btn_briefing.text = "简报"
	btn_briefing.custom_minimum_size = Vector2(46, 20)
	btn_briefing.add_theme_font_size_override("font_size", 11)
	btn_briefing.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		briefing_pressed.emit()
	)
	hdr_row.add_child(btn_briefing)
	obj_box = VBoxContainer.new()
	obj_box.add_theme_constant_override("separation", 2)
	obj_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ovb.add_child(obj_box)
	# 最多 2 条自动淡出的精简战报飘条
	toast_box = VBoxContainer.new()
	toast_box.add_theme_constant_override("separation", 3)
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(toast_box)


func _build_top_right_turn_cluster(root: Control) -> void:
	var tr: VBoxContainer = VBoxContainer.new()
	tr.anchor_left = 1.0
	tr.anchor_right = 1.0
	tr.anchor_top = 0.0
	tr.anchor_bottom = 0.0
	tr.offset_left = -246
	tr.offset_right = -12
	tr.offset_top = 10
	tr.offset_bottom = 148
	tr.add_theme_constant_override("separation", 6)
	tr.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(tr)
	# 1) 暗铁剩余回合框
	var turn_box: PanelContainer = PanelContainer.new()
	turn_box.add_theme_stylebox_override("panel", UiTheme.steel_panel(12, 5))
	tr.add_child(turn_box)
	var thb: HBoxContainer = HBoxContainer.new()
	thb.add_theme_constant_override("separation", 8)
	turn_box.add_child(thb)
	round_lb = Label.new()
	round_lb.text = "剩余 14 回合"
	round_lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	round_lb.add_theme_font_size_override("font_size", 15)
	round_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	thb.add_child(round_lb)
	phase_lb = Label.new()
	phase_lb.text = "我方行动"
	phase_lb.add_theme_font_size_override("font_size", 12)
	phase_lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	thb.add_child(phase_lb)
	# 2) 斜角拉丝暗红「结束回合」大按钮（btn_endturn_*.png）
	btn_end_turn = Button.new()
	btn_end_turn.text = "结束回合"
	btn_end_turn.custom_minimum_size = Vector2(220, 52)
	btn_end_turn.add_theme_font_size_override("font_size", 17)
	UiTheme.style_end_turn_button(btn_end_turn)
	btn_end_turn.pressed.connect(func() -> void: end_turn_pressed.emit())
	tr.add_child(btn_end_turn)
	# 3) 极简工具小钮行
	var util_hb: HBoxContainer = HBoxContainer.new()
	util_hb.alignment = BoxContainer.ALIGNMENT_END
	util_hb.add_theme_constant_override("separation", 4)
	tr.add_child(util_hb)
	btn_withdraw = Button.new()
	btn_withdraw.text = "撤离"
	btn_withdraw.visible = false
	btn_withdraw.add_theme_font_size_override("font_size", 12)
	UiTheme.style_red_stamp_button(btn_withdraw)
	btn_withdraw.pressed.connect(func() -> void: _withdraw_dialog.popup_centered())
	util_hb.add_child(btn_withdraw)
	btn_threat = Button.new()
	btn_threat.text = "火力[V]"
	btn_threat.toggle_mode = true
	btn_threat.add_theme_font_size_override("font_size", 12)
	btn_threat.toggled.connect(func(on: bool) -> void: threat_toggled.emit(on))
	util_hb.add_child(btn_threat)
	btn_log = Button.new()
	btn_log.text = "战报[L]"
	btn_log.toggle_mode = true
	btn_log.add_theme_font_size_override("font_size", 12)
	btn_log.toggled.connect(func(on: bool) -> void:
		Sfx.play(&"ui_mech_click")
		if log_drawer:
			log_drawer.visible = on
	)
	util_hb.add_child(btn_log)
	btn_speed = Button.new()
	btn_speed.text = _speed_text()
	btn_speed.add_theme_font_size_override("font_size", 12)
	btn_speed.pressed.connect(_cycle_speed)
	util_hb.add_child(btn_speed)
	btn_skip = Button.new()
	btn_skip.text = "跳过"
	btn_skip.visible = false
	btn_skip.add_theme_font_size_override("font_size", 12)
	btn_skip.pressed.connect(func() -> void: skip_pressed.emit())
	util_hb.add_child(btn_skip)
	var btn_set: Button = Button.new()
	btn_set.text = "设置"
	btn_set.add_theme_font_size_override("font_size", 12)
	btn_set.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		settings_modal.visible = true
		settings_pressed.emit()
	)
	util_hb.add_child(btn_set)


func _build_right_unit_column(root: Control) -> void:
	# M2.8 右侧贴边竖排 4 张 3D 部队缩略图卡（包裹于厚重不透明深铁框内）
	right_unit_frame = PanelContainer.new()
	right_unit_frame.anchor_left = 1.0
	right_unit_frame.anchor_right = 1.0
	right_unit_frame.anchor_top = 0.0
	right_unit_frame.anchor_bottom = 0.0
	right_unit_frame.offset_left = -168
	right_unit_frame.offset_right = -10
	right_unit_frame.offset_top = 152
	right_unit_frame.offset_bottom = 528
	right_unit_frame.add_theme_stylebox_override("panel", UiTheme.opaque_steel_frame(6, 6))
	root.add_child(right_unit_frame)
	unit_tabs = VBoxContainer.new()
	unit_tabs.alignment = BoxContainer.ALIGNMENT_BEGIN
	unit_tabs.add_theme_constant_override("separation", 6)
	right_unit_frame.add_child(unit_tabs)


func _build_bottom_command_bar(root: Control) -> void:
	# M2.8 底部居中命令栏：左当前单位卡 + 右横向圆形技能钮（包裹在厚重不透明深炭暗铁钢板框内）
	var wrap: VBoxContainer = VBoxContainer.new()
	wrap.anchor_left = 0.5
	wrap.anchor_right = 0.5
	wrap.anchor_top = 1.0
	wrap.anchor_bottom = 1.0
	wrap.offset_left = -520
	wrap.offset_right = 460
	wrap.offset_top = -140
	wrap.offset_bottom = -8
	wrap.alignment = BoxContainer.ALIGNMENT_END
	wrap.add_theme_constant_override("separation", 4)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(wrap)
	tip_lb = Label.new()
	tip_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip_lb.add_theme_font_size_override("font_size", 13)
	tip_lb.add_theme_color_override("font_color", Color(0.98, 0.94, 0.80))
	tip_lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.92))
	tip_lb.add_theme_constant_override("outline_size", 5)
	wrap.add_child(tip_lb)
	# 厚重不透明深炭暗铁底框（alpha >= 0.98，绝不浮空伤眼）
	skill_frame = PanelContainer.new()
	skill_frame.add_theme_stylebox_override("panel", UiTheme.opaque_steel_frame(12, 8))
	wrap.add_child(skill_frame)
	var bhb: HBoxContainer = HBoxContainer.new()
	bhb.alignment = BoxContainer.ALIGNMENT_CENTER
	bhb.add_theme_constant_override("separation", 12)
	skill_frame.add_child(bhb)
	# 左侧：紧凑活跃单位详情卡
	unit_card = UnitCard.new()
	bhb.add_child(unit_card)
	# 右侧：横向排列的圆形双环暗铁技能按钮栏
	order_bar = HBoxContainer.new()
	order_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	order_bar.add_theme_constant_override("separation", 6)
	bhb.add_child(order_bar)
	# 战前部署条（部署阶段替代技能栏）
	deploy_bar = HBoxContainer.new()
	deploy_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	deploy_bar.add_theme_constant_override("separation", 12)
	deploy_bar.visible = false
	var dh: Label = Label.new()
	dh.text = "战前部署：左键选单位，点绿色部署格换位"
	dh.add_theme_font_size_override("font_size", 14)
	dh.add_theme_color_override("font_color", ViewSettings.COL_GREEN)
	deploy_bar.add_child(dh)
	btn_deploy_rot = Button.new()
	btn_deploy_rot.text = "旋转朝向 [R]"
	btn_deploy_rot.custom_minimum_size = Vector2(115, 42)
	btn_deploy_rot.pressed.connect(func() -> void: deploy_rotate_pressed.emit())
	deploy_bar.add_child(btn_deploy_rot)
	btn_deploy_mine = Button.new()
	btn_deploy_mine.text = "埋设土雷 [M]"
	btn_deploy_mine.toggle_mode = true
	btn_deploy_mine.visible = false
	btn_deploy_mine.custom_minimum_size = Vector2(124, 42)
	btn_deploy_mine.pressed.connect(func() -> void: order_selected.emit(&"place_mine"))
	deploy_bar.add_child(btn_deploy_mine)
	btn_start_battle = Button.new()
	btn_start_battle.text = "伏击就绪 · 开始行动"
	btn_start_battle.custom_minimum_size = Vector2(210, 46)
	btn_start_battle.add_theme_font_size_override("font_size", 16)
	UiTheme.style_end_turn_button(btn_start_battle)
	btn_start_battle.pressed.connect(func() -> void: start_battle_pressed.emit())
	deploy_bar.add_child(btn_start_battle)
	bhb.add_child(deploy_bar)


func _build_right_preview_and_drawer(root: Control) -> void:
	# 右侧攻守对决战果预览卡（位于右侧部队卡左侧，零重叠零截断）
	var pv_wrap: VBoxContainer = VBoxContainer.new()
	pv_wrap.anchor_left = 1.0
	pv_wrap.anchor_right = 1.0
	pv_wrap.anchor_top = 0.0
	pv_wrap.anchor_bottom = 1.0
	pv_wrap.offset_left = -562
	pv_wrap.offset_right = -178
	pv_wrap.offset_top = 152
	pv_wrap.offset_bottom = -142
	pv_wrap.alignment = BoxContainer.ALIGNMENT_END
	pv_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(pv_wrap)
	preview_panel = CombatPreviewPanel.new()
	preview_panel.order_switched.connect(func(oid: StringName) -> void: preview_order_switched.emit(oid))
	preview_panel.confirmed.connect(func() -> void: attack_confirmed.emit())
	preview_panel.cancelled.connect(func() -> void: attack_cancelled.emit())
	pv_wrap.add_child(preview_panel)
	# 1939 做旧战地牛皮纸战报抽屉（按 L 或点右上战报按钮展开）
	log_drawer = PanelContainer.new()
	log_drawer.anchor_left = 1.0
	log_drawer.anchor_right = 1.0
	log_drawer.anchor_top = 0.0
	log_drawer.anchor_bottom = 1.0
	log_drawer.offset_left = -574
	log_drawer.offset_right = -178
	log_drawer.offset_top = 152
	log_drawer.offset_bottom = -142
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
	hover_panel.add_theme_stylebox_override("panel", UiTheme.hover_info_panel(12, 8))
	hover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hover_panel.visible = false
	hover_lb = RichTextLabel.new()
	hover_lb.bbcode_enabled = true
	hover_lb.fit_content = true
	hover_lb.scroll_active = false
	hover_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hover_lb.custom_minimum_size = Vector2(300, 0)
	hover_lb.add_theme_font_size_override("normal_font_size", 12)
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
	var x: float = clampf(screen_pos.x + 18.0, 12.0, vp.x - 340.0)
	var y: float = clampf(screen_pos.y - 110.0, 52.0, vp.y - 190.0)
	hover_panel.position = Vector2(x, y)


func hide_hover_bubble() -> void:
	hover_panel.visible = false


func _build_banner(root: Control) -> void:
	banner_lb = Label.new()
	banner_lb.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner_lb.offset_left = -360
	banner_lb.offset_right = 360
	banner_lb.offset_top = 56
	banner_lb.offset_bottom = 114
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


func set_alert(val: int, thresholds: Array[int] = []) -> void:
	if not thresholds.is_empty():
		_alert_thresholds = thresholds.duplicate()
		_alert_thresholds.sort()
	if alert_lb == null:
		return
	var th: Array[int] = _alert_thresholds
	if th.is_empty():
		alert_lb.text = "警戒 %d" % val
		alert_lb.add_theme_color_override("font_color", UiTheme.ALERT_RED if val >= 8 else (UiTheme.BRONZE_GOLD if val >= 4 else ViewSettings.COL_GREEN))
		return
	var next_t: int = -1
	for t: int in th:
		if val < t:
			next_t = t
			break
	if next_t > 0:
		alert_lb.text = "警戒 %d（下档 %d）" % [val, next_t]
	else:
		alert_lb.text = "警戒 %d（满档）" % val
	var warn_t: int = th[0]
	var high_t: int = th[1] if th.size() >= 2 else th[0]
	alert_lb.add_theme_color_override("font_color", UiTheme.ALERT_RED if val >= high_t else (UiTheme.BRONZE_GOLD if val >= warn_t else ViewSettings.COL_GREEN))


func refresh_state(state: BattleState, selected_id: StringName, busy: bool, _can_undo: bool = false) -> void:
	var is_deploy: bool = (state.phase == &"deployment")
	var turns_left: int = maxi(0, state.turn_limit - state.current_round + 1)
	round_lb.text = "战前部署" if is_deploy else ("剩余 %d 回合" % turns_left)
	var ph_cn: Dictionary = {&"deployment": "布置阵地", &"player": "我方行动", &"enemy": "敌军行动", &"end": "回合结算", &"over": "战斗结束"}
	phase_lb.text = str(ph_cn.get(state.phase, String(state.phase)))
	phase_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD if is_deploy else (ViewSettings.COL_GREEN if state.phase == &"player" else UiTheme.ALERT_RED))
	var raw_th: Variant = state.reinforcement.get("thresholds", [4, 8, 12])
	var th_arr: Array[int] = []
	if raw_th is Array:
		for tv: Variant in raw_th as Array:
			th_arr.append(int(tv))
	set_alert(state.alert, th_arr)
	pow_lb.text = "俘虏 %d · 收拢 %d" % [state.pows_captured, state.stragglers_rallied]
	pow_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD if state.pows_captured > 0 else UiTheme.TEXT_DIM)
	var reinf_r: int = state.next_reinforcement_round()
	var warned: bool = bool(state.reinforcement.get("warned", false))
	var arrived: bool = bool(state.reinforcement.get("arrived", false))
	if arrived:
		warn_lb.text = "日军增援已抵达"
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
	right_unit_frame.visible = not is_deploy
	deploy_bar.visible = is_deploy
	if btn_deploy_mine != null:
		var sel_u_dep: UnitState = state.get_unit(selected_id) if selected_id != &"" else null
		if is_deploy and sel_u_dep != null and not sel_u_dep.mines_left.is_empty():
			btn_deploy_mine.text = "埋雷×%d [M]" % sel_u_dep.mines_left.size()
	btn_end_turn.visible = not is_deploy
	btn_end_turn.disabled = busy or state.phase != &"player" or state.over
	btn_withdraw.visible = state.extraction_open and not state.over and not is_deploy
	btn_withdraw.disabled = busy or state.phase != &"player"
	btn_skip.visible = busy
	btn_speed.text = _speed_text()
	# 底部 4 张 3D 透明部队缩略图卡
	for c: Node in unit_tabs.get_children():
		c.queue_free()
	var any_ap_left: bool = false
	for u: UnitState in state.active_units(&"player"):
		if u.ap >= 1.0:
			any_ap_left = true
		var card_btn: Button = _make_unit_thumb_card(u, u.id == selected_id, busy)
		unit_tabs.add_child(card_btn)
	_end_turn_pulse = (not is_deploy) and (state.phase == &"player") and (not any_ap_left) and (not state.over)
	# 左上任务清单
	for c: Node in obj_box.get_children():
		c.queue_free()
	for oid: Variant in state.objectives.keys():
		var o: Dictionary = state.objectives[oid]
		var st_v: StringName = StringName(o.get("state", &"active"))
		var kind_s: String = "【主】" if StringName(o.get("type", o.get("kind", &"secondary"))) == &"primary" else "【次】"
		var mark: String = "☑" if st_v == &"completed" else ("✘" if st_v == &"failed" else "□")
		var lb: Label = Label.new()
		lb.text = "%s %s%s" % [mark, kind_s, str(o.get("label", str(oid)))]
		lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lb.add_theme_font_size_override("font_size", 12)
		lb.add_theme_color_override("font_color", ViewSettings.COL_GREEN if st_v == &"completed" else (UiTheme.ALERT_RED if st_v == &"failed" else UiTheme.TEXT_LIGHT))
		lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		lb.add_theme_constant_override("outline_size", 3)
		obj_box.add_child(lb)


func _make_unit_thumb_card(u: UnitState, is_sel: bool, busy: bool) -> Button:
	var b: Button = Button.new()
	b.toggle_mode = true
	b.button_pressed = is_sel
	b.disabled = busy
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(144, 84)
	# 应用 HQ 拉丝单位卡 PNG 切图（normal / hover / selected）
	var tn: Texture2D = UiTheme.get_skin_tex("card_unit_selected.png" if is_sel else "card_unit_normal.png")
	var th: Texture2D = UiTheme.get_skin_tex("card_unit_selected.png" if is_sel else "card_unit_hover.png")
	if tn != null and th != null:
		var sbn: StyleBoxTexture = StyleBoxTexture.new()
		sbn.texture = tn
		sbn.texture_margin_left = 10
		sbn.texture_margin_right = 10
		sbn.texture_margin_top = 10
		sbn.texture_margin_bottom = 10
		var sbh: StyleBoxTexture = StyleBoxTexture.new()
		sbh.texture = th
		sbh.texture_margin_left = 10
		sbh.texture_margin_right = 10
		sbh.texture_margin_top = 10
		sbh.texture_margin_bottom = 10
		b.add_theme_stylebox_override("normal", sbn)
		b.add_theme_stylebox_override("hover", sbh)
		b.add_theme_stylebox_override("pressed", sbh)
	else:
		var fb: StyleBoxFlat = ViewSettings.make_box(Color(0.14, 0.13, 0.10, 0.95) if is_sel else UiTheme.STEEL_BG_DARK, UiTheme.BRONZE_GOLD if is_sel else UiTheme.STEEL_BORDER, 2 if is_sel else 1, 3)
		b.add_theme_stylebox_override("normal", fb)
		b.add_theme_stylebox_override("hover", fb)
		b.add_theme_stylebox_override("pressed", fb)

	# 内部布局：透明底 3D 部队缩略图居中 + 左上 AP 状态灯 + 底部番号与微型血点
	var overlay: Control = Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(overlay)

	var thumb_tex: Texture2D = UiTheme.get_unit_thumb(u.template, u.id)
	if thumb_tex != null:
		var tr: TextureRect = TextureRect.new()
		tr.texture = thumb_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.position = Vector2(32, 3)
		tr.size = Vector2(80, 58)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.add_child(tr)

	# 左上角 AP 与状态灯
	var led_col: Color = ViewSettings.COL_GREEN if u.ap >= 1.0 else UiTheme.TEXT_DIM
	if u.pinned:
		led_col = UiTheme.ALERT_RED
	elif u.overwatch:
		led_col = UiTheme.BRONZE_GOLD
	var ap_lb: Label = Label.new()
	ap_lb.text = "● %sAP" % UnitCard.fmt_ap(u.ap)
	ap_lb.position = Vector2(7, 5)
	ap_lb.add_theme_font_size_override("font_size", 11)
	ap_lb.add_theme_color_override("font_color", led_col)
	ap_lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	ap_lb.add_theme_constant_override("outline_size", 3)
	ap_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(ap_lb)

	# 右上角土雷携行徽标
	if not u.mines_left.is_empty():
		var mine_lb: Label = Label.new()
		mine_lb.text = "雷×%d" % u.mines_left.size()
		mine_lb.position = Vector2(96, 5)
		mine_lb.add_theme_font_size_override("font_size", 11)
		mine_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
		mine_lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		mine_lb.add_theme_constant_override("outline_size", 3)
		mine_lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.add_child(mine_lb)

	# 底部番号 + 迷你血点
	var foot: HBoxContainer = HBoxContainer.new()
	foot.position = Vector2(7, 62)
	foot.size = Vector2(130, 18)
	foot.add_theme_constant_override("separation", 4)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(foot)
	var nm: Label = Label.new()
	nm.text = Piece.short_name_for(u.name, String(u.template))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.add_theme_font_size_override("font_size", 11)
	nm.add_theme_color_override("font_color", Color(1.0, 0.95, 0.78) if is_sel else UiTheme.TEXT_LIGHT)
	nm.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	nm.add_theme_constant_override("outline_size", 3)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(nm)
	var pb: PipBadgeBar = PipBadgeBar.new()
	pb.set_steps(u.steps, u.faction, 10.0)
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(pb)

	var uid: StringName = u.id
	b.pressed.connect(func() -> void: unit_tab_selected.emit(uid))
	b.mouse_entered.connect(func() -> void: unit_tab_hovered.emit(uid, b.get_global_rect().position + Vector2(-320.0, 16.0)))
	b.mouse_exited.connect(func() -> void: unit_tab_unhovered.emit())
	return b


func refresh_orders(legal_orders: Array[Dictionary], active_order: StringName, busy: bool, _unit_orders: Array[StringName] = [], can_undo: bool = false) -> void:
	for c: Node in order_bar.get_children():
		c.queue_free()
	_hotkey_orders.clear()
	var has_deploy_mine: bool = false
	for entry_chk: Dictionary in legal_orders:
		if StringName(entry_chk.get("order", &"")) == &"place_mine":
			has_deploy_mine = true
			break
	if btn_deploy_mine != null:
		btn_deploy_mine.visible = has_deploy_mine
		btn_deploy_mine.disabled = busy
		btn_deploy_mine.set_pressed_no_signal(has_deploy_mine and active_order == &"place_mine")
	if legal_orders.is_empty():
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
		tb.cost_text = " ".join(cost_parts)
		tb.tooltip_text = "%s [%s] %s" % [tb.label_text, tb.hotkey_text, tb.cost_text]
		tb.toggle_mode = oid in [&"move", &"feint", &"volley", &"mg_suppress", &"grenadier", &"ambush", &"melee", &"drag_attach", &"sabotage_road", &"place_mine"]
		tb.button_pressed = (oid == active_order)
		tb.disabled = busy
		var id_copy: StringName = oid
		tb.pressed.connect(func() -> void: order_selected.emit(id_copy))
		tb.mouse_entered.connect(func() -> void: order_hovered.emit(id_copy, tb.get_global_rect().position + Vector2(-60.0, -30.0)))
		tb.mouse_exited.connect(func() -> void: order_unhovered.emit())
		order_bar.add_child(tb)
		if idx <= 6:
			_hotkey_orders.append(oid)
	# 撤销移动圆形钮（仅可撤销时出现或灰显）
	var ub: TacticalButton = TacticalButton.new()
	ub.icon_id = &"undo"
	ub.hotkey_text = "Z"
	ub.label_text = "撤销"
	ub.cost_text = ""
	ub.tooltip_text = "撤销上次移动 [Z]"
	ub.disabled = busy or not can_undo
	ub.pressed.connect(func() -> void: undo_pressed.emit())
	ub.mouse_entered.connect(func() -> void: order_hovered.emit(&"undo", ub.get_global_rect().position + Vector2(-60.0, -30.0)))
	ub.mouse_exited.connect(func() -> void: order_unhovered.emit())
	order_bar.add_child(ub)


func hotkey_order(slot_1_based: int) -> StringName:
	if slot_1_based >= 1 and slot_1_based <= _hotkey_orders.size():
		return _hotkey_orders[slot_1_based - 1]
	return &""


func set_tip(t: String) -> void:
	tip_lb.text = t


func push_log(bbcode: String) -> void:
	var paper_bb: String = bbcode.replace("#f2bf52", "#a82820").replace("#ff6644", "#a82820").replace("#70e070", "#1e5c2a").replace("#80d070", "#1e5c2a")
	log_rt.append_text(paper_bb + "\n")
	var p: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.08, 0.62)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rt: RichTextLabel = RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rt.custom_minimum_size = Vector2(280, 0)
	rt.add_theme_font_size_override("normal_font_size", 11)
	rt.text = bbcode
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(rt)
	toast_box.add_child(p)
	while toast_box.get_child_count() > 2:
		var old: Node = toast_box.get_child(0)
		toast_box.remove_child(old)
		old.free()
	var tw: Tween = p.create_tween()
	tw.tween_interval(5.0)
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
