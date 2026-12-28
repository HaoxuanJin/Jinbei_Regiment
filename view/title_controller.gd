class_name TitleController
extends Node3D
## M2.5 主标题：冷峻真实 3D 华北秋暮战场慢速环绕背景 + 开始战役（弹出作战简报与选关/种子弹窗）/设置/退出。

var _board: HexBoard
var _env: TableEnvironment
var _cam: CameraRig
var _settings: SettingsModal
var _briefing_modal: ColorRect
var _seed_edit: LineEdit
var _level_data: Dictionary = {}


func _ready() -> void:
	Sfx.reset()
	Sfx.host = self
	if not ViewSettings.changed.is_connected(_on_settings_changed):
		ViewSettings.changed.connect(_on_settings_changed)
	_build_bg()
	_build_ui()


func _exit_tree() -> void:
	if ViewSettings.changed.is_connected(_on_settings_changed):
		ViewSettings.changed.disconnect(_on_settings_changed)


func _on_settings_changed() -> void:
	Sfx.sync_volume()


func _build_bg() -> void:
	_board = HexBoard.new()
	add_child(_board)
	var f: FileAccess = FileAccess.open("res://data/levels/l01_convoy_ambush.json", FileAccess.READ)
	_level_data = JSON.parse_string(f.get_as_text()) if f != null else {}
	if f != null:
		f.close()
	var rows: Array = _level_data.get("terrain", [])
	var ext: Array[Vector2i] = []
	for pt: Variant in _level_data.get("extraction", []):
		if pt is Array and (pt as Array).size() >= 2:
			ext.append(HexLayout.offset_to_axial(int(pt[0]), int(pt[1])))
	_board.build(rows, ext)
	var center: Vector3 = _board.board_center()
	var extent: Vector3 = _board.board_extent()
	_env = TableEnvironment.new()
	add_child(_env)
	_env.build(center, extent)
	_cam = CameraRig.new()
	_cam.input_enabled = false
	_cam.auto_orbit = 0.06
	add_child(_cam)
	_cam.set_view(center, 0.35, 34.0, 21.5, true)


func _build_ui() -> void:
	var cl: CanvasLayer = CanvasLayer.new()
	add_child(cl)
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cl.add_child(root)
	var veil: ColorRect = ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	veil.offset_right = 560
	veil.color = Color(0.04, 0.045, 0.05, 0.84)
	root.add_child(veil)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.anchor_left = 0.0
	vb.anchor_top = 0.5
	vb.anchor_bottom = 0.5
	vb.offset_left = 70
	vb.offset_right = 490
	vb.offset_top = -220
	vb.offset_bottom = 220
	vb.add_theme_constant_override("separation", 16)
	root.add_child(vb)
	var tag: Label = Label.new()
	tag.text = "民国二十八年秋 · 晋西北抗日根据地"
	tag.add_theme_font_size_override("font_size", 15)
	tag.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	vb.add_child(tag)
	var title: Label = Label.new()
	title.text = "晋 北 铁 流"
	title.add_theme_font_override("font", ViewSettings.title_font)
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(0.96, 0.92, 0.84))
	title.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.05, 0.95))
	title.add_theme_constant_override("outline_size", 8)
	vb.add_child(title)
	var sub: Label = Label.new()
	sub.text = "敌后主力团六角格战棋 × UoC2 步数协同 × 夺炮突围"
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	vb.add_child(sub)
	var sp: Control = Control.new()
	sp.custom_minimum_size = Vector2(0, 18)
	vb.add_child(sp)
	var btn_start: Button = Button.new()
	btn_start.text = "新开始 · 晋西北战役"
	btn_start.custom_minimum_size = Vector2(0, 52)
	btn_start.add_theme_font_size_override("font_size", 20)
	UiTheme.style_end_turn_button(btn_start)
	btn_start.pressed.connect(func() -> void:
		Sfx.play(&"ui_stamp_confirm")
		ViewSettings.start_new_campaign(193909)
		ViewSettings.start_in_deployment = true
		get_tree().change_scene_to_file("res://scenes/intro.tscn")
	)
	vb.add_child(btn_start)
	if ViewSettings.has_saved_campaign():
		var btn_cont: Button = Button.new()
		btn_cont.text = "继续战役（进入根据地）"
		btn_cont.custom_minimum_size = Vector2(0, 46)
		btn_cont.add_theme_font_size_override("font_size", 18)
		UiTheme.style_red_stamp_button(btn_cont)
		btn_cont.pressed.connect(func() -> void:
			Sfx.play(&"ui_stamp_confirm")
			if ViewSettings.load_campaign_slot("autosave") or ViewSettings.load_campaign_slot("slot_1"):
				get_tree().change_scene_to_file("res://scenes/base_hub.tscn")
		)
		vb.add_child(btn_cont)
	var btn_skirmish: Button = Button.new()
	btn_skirmish.text = "快速遭遇战（L01 公路伏击）"
	btn_skirmish.custom_minimum_size = Vector2(0, 42)
	btn_skirmish.add_theme_font_size_override("font_size", 16)
	btn_skirmish.pressed.connect(func() -> void:
		Sfx.play(&"ui_click")
		ViewSettings.campaign = null
		ViewSettings.active_level_id = "l01_convoy_ambush"
		ViewSettings.deployed_unit_ids = []
		open_briefing()
	)
	vb.add_child(btn_skirmish)
	var btn_set: Button = Button.new()
	btn_set.text = "指挥部设置"
	btn_set.custom_minimum_size = Vector2(0, 44)
	btn_set.add_theme_font_size_override("font_size", 17)
	btn_set.pressed.connect(func() -> void:
		Sfx.play(&"ui_click")
		_settings.visible = true
	)
	vb.add_child(btn_set)
	var btn_quit: Button = Button.new()
	btn_quit.text = "退出游戏"
	btn_quit.custom_minimum_size = Vector2(0, 44)
	btn_quit.add_theme_font_size_override("font_size", 17)
	btn_quit.pressed.connect(func() -> void: get_tree().quit())
	vb.add_child(btn_quit)
	var foot: Label = Label.new()
	foot.text = "操作：左键选棋/直点敌人开火 | 右键短按取消/拖动平移 | Tab 切单位 | 1-6 指令 | Z 撤销 | V 火力网"
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.offset_left = 24
	foot.offset_bottom = -16
	foot.offset_top = -40
	foot.offset_right = 880
	foot.add_theme_font_size_override("font_size", 13)
	foot.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	root.add_child(foot)
	_build_briefing_modal(root)
	_settings = SettingsModal.new()
	_settings.visible = false
	root.add_child(_settings)


func open_briefing() -> void:
	if _briefing_modal:
		_briefing_modal.visible = true


func _build_briefing_modal(root: Control) -> void:
	_briefing_modal = ColorRect.new()
	_briefing_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_briefing_modal.color = Color(0.02, 0.025, 0.03, 0.82)
	_briefing_modal.visible = false
	root.add_child(_briefing_modal)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_briefing_modal.add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(900, 580)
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
	var hdr: Label = Label.new()
	hdr.text = "作战命令 · %s" % str(_level_data.get("name", "伏击日军公路运输队与拔除炮楼"))
	hdr.add_theme_font_override("font", ViewSettings.title_font)
	hdr.add_theme_font_size_override("font_size", 28)
	hdr.add_theme_color_override("font_color", UiTheme.PAPER_INK)
	vb.add_child(hdr)
	var brief: Label = Label.new()
	brief.text = str(_level_data.get("briefing", ""))
	brief.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief.add_theme_font_size_override("font_size", 15)
	brief.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM)
	vb.add_child(brief)
	var rule: ColorRect = ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = UiTheme.PENCIL_RED
	vb.add_child(rule)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 18)
	vb.add_child(cols)
	# 左栏：我方参战编制与特种兵牌预览
	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 6)
	cols.add_child(left)
	var lh: Label = Label.new()
	lh.text = "我方出击编制（圆点步数与特种兵牌）"
	lh.add_theme_font_size_override("font_size", 15)
	lh.add_theme_color_override("font_color", UiTheme.PENCIL_BLUE)
	left.add_child(lh)
	var rf: FileAccess = FileAccess.open("res://data/roster_default.json", FileAccess.READ)
	var roster: Variant = JSON.parse_string(rf.get_as_text()) if rf != null else []
	if rf != null:
		rf.close()
	if roster is Array:
		for r: Variant in roster as Array:
			if r is Dictionary:
				var rd: Dictionary = r
				var row: HBoxContainer = HBoxContainer.new()
				row.add_theme_constant_override("separation", 8)
				var pt: TextureRect = TextureRect.new()
				pt.custom_minimum_size = Vector2(36, 36)
				pt.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				pt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
				pt.texture = UiTheme.get_unit_portrait(StringName(str(rd.get("id", ""))), StringName(str(rd.get("template", ""))))
				row.add_child(pt)
				var nl: Label = Label.new()
				nl.text = str(rd.get("name", ""))
				nl.custom_minimum_size = Vector2(110, 0)
				nl.add_theme_color_override("font_color", UiTheme.PAPER_INK)
				row.add_child(nl)
				var pb: PipBadgeBar = PipBadgeBar.new()
				var s_arr: Array = []
				for sk: Variant in rd.get("steps", []):
					s_arr.append({"kind": StringName(str(sk)), "state": &"active"})
				pb.set_steps(s_arr, &"player", 16.0)
				row.add_child(pb)
				left.add_child(row)
	var legend: Label = Label.new()
	legend.text = "图例：实心圆=步兵  [M]机枪  [E]工兵破路/爆破  双刃=大刀白刃  圆弹=迫击炮"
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
	for o: Variant in _level_data.get("objectives", []):
		if o is Dictionary:
			var od: Dictionary = o
			var ol: Label = Label.new()
			var tag_s: String = "【主】" if str(od.get("kind", "")) == "primary" else "【次】"
			ol.text = "%s %s" % [tag_s, str(od.get("label", ""))]
			ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ol.add_theme_font_size_override("font_size", 13)
			ol.add_theme_color_override("font_color", UiTheme.PAPER_INK)
			right.add_child(ol)
	var intel_lb: Label = Label.new()
	intel_lb.text = "敌情：运输车队（炮车/粮车/边三轮）+ 3 支护卫分队 + 东段高地砖石炮楼；东端摩托化增援随时赶到。"
	intel_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intel_lb.add_theme_font_size_override("font_size", 13)
	intel_lb.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
	right.add_child(intel_lb)
	# 底部：种子与红色公章出击按钮
	var bot: HBoxContainer = HBoxContainer.new()
	bot.add_theme_constant_override("separation", 12)
	var sl: Label = Label.new()
	sl.text = "战役随机种子："
	sl.add_theme_color_override("font_color", UiTheme.PAPER_INK)
	bot.add_child(sl)
	_seed_edit = LineEdit.new()
	_seed_edit.text = str(ViewSettings.pending_seed)
	_seed_edit.custom_minimum_size = Vector2(130, 0)
	bot.add_child(_seed_edit)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot.add_child(spacer)
	var b_back: Button = Button.new()
	b_back.text = "返回"
	b_back.custom_minimum_size = Vector2(100, 42)
	UiTheme.style_paper_button(b_back)
	b_back.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		_briefing_modal.visible = false
	)
	bot.add_child(b_back)
	var b_go: Button = Button.new()
	b_go.text = "率部出击 · 进入战前部署"
	b_go.custom_minimum_size = Vector2(235, 44)
	b_go.add_theme_font_size_override("font_size", 17)
	UiTheme.style_red_stamp_button(b_go)
	b_go.pressed.connect(func() -> void:
		Sfx.play(&"ui_stamp_confirm")
		var sv: int = int(_seed_edit.text)
		ViewSettings.pending_seed = sv if sv != 0 else 193909
		ViewSettings.start_in_deployment = true
		get_tree().change_scene_to_file("res://scenes/battle.tscn")
	)
	bot.add_child(b_go)
	vb.add_child(bot)
