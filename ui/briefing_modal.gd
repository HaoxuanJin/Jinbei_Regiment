class_name BriefingModal
extends ColorRect
## M2.8 1939 做旧牛皮纸作战简报与目标说明弹窗：进入战前部署时自动弹出，随时可由左上「简报」钮重新打开，支持 ESC 或红章按钮关闭。

signal closed

var _title_lb: Label
var _brief_lb: Label
var _units_box: VBoxContainer
var _obj_box: VBoxContainer
var _btn_ok: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.022, 0.025, 0.80)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(880, 540)
	panel.add_theme_stylebox_override("panel", UiTheme.paper_panel(26, 20))
	center.add_child(panel)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	var top_tag: Label = Label.new()
	top_tag.text = "晋西北军区司令部 · 机密作战命令（民国二十八年秋）"
	top_tag.add_theme_font_size_override("font_size", 13)
	top_tag.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
	vb.add_child(top_tag)
	_title_lb = Label.new()
	_title_lb.text = "作战命令"
	_title_lb.add_theme_font_override("font", ViewSettings.title_font)
	_title_lb.add_theme_font_size_override("font_size", 28)
	_title_lb.add_theme_color_override("font_color", UiTheme.PAPER_INK)
	vb.add_child(_title_lb)
	_brief_lb = Label.new()
	_brief_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_brief_lb.add_theme_font_size_override("font_size", 15)
	_brief_lb.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM)
	vb.add_child(_brief_lb)
	var rule: ColorRect = ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = UiTheme.PENCIL_RED
	vb.add_child(rule)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 20)
	vb.add_child(cols)
	# 左栏：我方出击编制
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 6)
	cols.add_child(left)
	var lh: Label = Label.new()
	lh.text = "我方参战编制（圆点步数与特种兵牌）"
	lh.add_theme_font_size_override("font_size", 15)
	lh.add_theme_color_override("font_color", UiTheme.PENCIL_BLUE)
	left.add_child(lh)
	_units_box = VBoxContainer.new()
	_units_box.add_theme_constant_override("separation", 6)
	left.add_child(_units_box)
	var legend: Label = Label.new()
	legend.text = "图例：实心圆=步兵  [M]机枪(2格免反击)  [●]迫击炮(2格免反击)  [E]工兵破路  双刃=大刀白刃"
	legend.add_theme_font_size_override("font_size", 12)
	legend.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM)
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(legend)
	# 右栏：作战目标与敌情
	var right: VBoxContainer = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	cols.add_child(right)
	var rh: Label = Label.new()
	rh.text = "作战目标与敌情评估"
	rh.add_theme_font_size_override("font_size", 15)
	rh.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
	right.add_child(rh)
	_obj_box = VBoxContainer.new()
	_obj_box.add_theme_constant_override("separation", 6)
	right.add_child(_obj_box)
	var intel_lb: Label = Label.new()
	intel_lb.text = "敌情预警：日军公路运输车队（九二式炮车/粮车/边三轮）+ 3 支护卫分队 + 东段高地砖石炮楼；开火惊动或警戒升高后，东端摩托化增援将赶来合围。\n战术提示：先用 2 格重机枪/迫击炮远程免反击压制敌军，再派步兵/大刀连 1 格贴脸低损收割！"
	intel_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intel_lb.add_theme_font_size_override("font_size", 13)
	intel_lb.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
	right.add_child(intel_lb)
	# 底部红章确认钮
	var bot: HBoxContainer = HBoxContainer.new()
	bot.alignment = BoxContainer.ALIGNMENT_END
	_btn_ok = Button.new()
	_btn_ok.text = "明白 · 进入部署"
	_btn_ok.custom_minimum_size = Vector2(220, 44)
	_btn_ok.add_theme_font_size_override("font_size", 17)
	UiTheme.style_red_stamp_button(_btn_ok)
	_btn_ok.pressed.connect(close_modal)
	bot.add_child(_btn_ok)
	vb.add_child(bot)
	visible = false


func show_briefing(level_data: Dictionary, state: BattleState) -> void:
	_title_lb.text = "作战命令 · %s" % str(level_data.get("name", "伏击日军公路运输队与拔除炮楼"))
	_brief_lb.text = str(level_data.get("briefing", ""))
	for c: Node in _units_box.get_children():
		_units_box.remove_child(c)
		c.queue_free()
	if state != null:
		for u: UnitState in state.active_units(&"player"):
			var row: HBoxContainer = HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			var pt: TextureRect = TextureRect.new()
			pt.custom_minimum_size = Vector2(34, 34)
			pt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			pt.texture = UiTheme.get_unit_portrait(u.id, u.template)
			row.add_child(pt)
			var nl: Label = Label.new()
			nl.text = u.name
			nl.custom_minimum_size = Vector2(110, 0)
			nl.add_theme_color_override("font_color", UiTheme.PAPER_INK)
			row.add_child(nl)
			var pb: PipBadgeBar = PipBadgeBar.new()
			pb.set_steps(u.steps, &"player", 15.0, true)
			row.add_child(pb)
			_units_box.add_child(row)
	for c2: Node in _obj_box.get_children():
		_obj_box.remove_child(c2)
		c2.queue_free()
	if state != null and not state.objectives.is_empty():
		for oid: Variant in state.objectives.keys():
			var od: Dictionary = state.objectives[oid]
			var ol: Label = Label.new()
			var kind_s: String = "【主】" if StringName(od.get("type", od.get("kind", &"secondary"))) == &"primary" else "【次】"
			var st_v: StringName = StringName(od.get("state", &"active"))
			var mark: String = "☑" if st_v == &"completed" else ("✘" if st_v == &"failed" else "□")
			ol.text = "%s %s%s" % [mark, kind_s, str(od.get("label", str(oid)))]
			ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ol.add_theme_font_size_override("font_size", 14)
			ol.add_theme_color_override("font_color", UiTheme.PAPER_INK)
			_obj_box.add_child(ol)
	_btn_ok.text = "明白 · 进入部署" if (state != null and state.phase == &"deployment") else "返回战场"
	visible = true


func close_modal() -> void:
	if not visible:
		return
	Sfx.play(&"ui_stamp_confirm")
	visible = false
	closed.emit()
