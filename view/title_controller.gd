class_name TitleController
extends Node3D
## 标题界面：窑洞沙盘 3D 实时慢速环绕背景 + 汉字标题与开始战斗/设置/退出按钮。

var _board: HexBoard
var _env: TableEnvironment
var _cam: CameraRig
var _settings: SettingsModal


func _ready() -> void:
	Sfx.reset()
	Sfx.host = self
	_build_bg()
	_build_ui()


func _build_bg() -> void:
	_board = HexBoard.new()
	add_child(_board)
	var f: FileAccess = FileAccess.open("res://data/levels/l01_convoy_ambush.json", FileAccess.READ)
	var lvl: Dictionary = JSON.parse_string(f.get_as_text()) if f != null else {}
	if f != null:
		f.close()
	var rows: Array = lvl.get("terrain", [])
	var ext: Array[Vector2i] = []
	for pt: Variant in lvl.get("extraction", []):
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
	_cam.auto_orbit = 0.08
	add_child(_cam)
	_cam.set_view(center, 0.35, 38.0, 21.0, true)


func _build_ui() -> void:
	var cl: CanvasLayer = CanvasLayer.new()
	add_child(cl)
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	cl.add_child(root)
	# 左侧暗色渐变遮罩
	var veil: ColorRect = ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	veil.offset_right = 560
	veil.color = Color(0.05, 0.035, 0.025, 0.82)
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
	title.add_theme_color_override("font_color", Color(0.98, 0.92, 0.78))
	title.add_theme_color_override("font_outline_color", Color(0.15, 0.05, 0.03, 0.95))
	title.add_theme_constant_override("outline_size", 8)
	vb.add_child(title)
	var sub: Label = Label.new()
	sub.text = "敌后主力团六角格战棋 × 6 AP 战术协同 × 夺炮突围"
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	vb.add_child(sub)
	var sp: Control = Control.new()
	sp.custom_minimum_size = Vector2(0, 18)
	vb.add_child(sp)
	var btn_start: Button = Button.new()
	btn_start.text = "开始战斗 — 伏击日军公路运输队"
	btn_start.custom_minimum_size = Vector2(0, 50)
	btn_start.add_theme_font_size_override("font_size", 19)
	btn_start.pressed.connect(func() -> void:
		Sfx.play(&"ui_click")
		get_tree().change_scene_to_file("res://scenes/battle.tscn")
	)
	vb.add_child(btn_start)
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
	foot.text = "操作：左键选棋/直点敌人开火 | 右键短按取消/拖动平移 | Tab 切单位 | 1-6 指令 | Z 撤销移动 | V 火力网"
	foot.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	foot.offset_left = 24
	foot.offset_bottom = -16
	foot.offset_top = -40
	foot.offset_right = 800
	foot.add_theme_font_size_override("font_size", 13)
	foot.add_theme_color_override("font_color", ViewSettings.COL_DIM)
	root.add_child(foot)
	_settings = SettingsModal.new()
	_settings.visible = false
	root.add_child(_settings)
