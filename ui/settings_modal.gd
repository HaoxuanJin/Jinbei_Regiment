class_name SettingsModal
extends ColorRect
## 设置弹窗：主音量、音效音量、动画速度、窗口模式、跳过敌方掷骰。

signal closed

var _master: HSlider
var _sfx: HSlider
var _speed: OptionButton
var _win: OptionButton
var _skip_enemy: CheckBox


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.015, 0.01, 0.78)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 0)
	var sb: StyleBoxFlat = ViewSettings.make_box(Color(0.13, 0.10, 0.075, 0.98), ViewSettings.COL_BORDER, 2, 6)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	var title: Label = Label.new()
	title.text = "指挥部设置"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", ViewSettings.COL_GOLD)
	vb.add_child(title)
	vb.add_child(HSeparator.new())
	_master = _slider_row(vb, "主音量", ViewSettings.master_volume)
	_sfx = _slider_row(vb, "音效音量", ViewSettings.sfx_volume)
	var sp_row: HBoxContainer = HBoxContainer.new()
	var sp_lb: Label = Label.new()
	sp_lb.text = "动画速度"
	sp_lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_row.add_child(sp_lb)
	_speed = OptionButton.new()
	_speed.add_item("1×（标准）", 1)
	_speed.add_item("2×（快速）", 2)
	_speed.add_item("4×（极速）", 4)
	_speed.selected = 0 if ViewSettings.anim_speed < 1.5 else (1 if ViewSettings.anim_speed < 3.0 else 2)
	sp_row.add_child(_speed)
	vb.add_child(sp_row)
	var wm_row: HBoxContainer = HBoxContainer.new()
	var wm_lb: Label = Label.new()
	wm_lb.text = "窗口模式"
	wm_lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wm_row.add_child(wm_lb)
	_win = OptionButton.new()
	_win.add_item("窗口（1600×900）", 0)
	_win.add_item("全屏", 1)
	_win.add_item("独占全屏", 2)
	_win.selected = clampi(ViewSettings.window_mode, 0, 2)
	wm_row.add_child(_win)
	vb.add_child(wm_row)
	_skip_enemy = CheckBox.new()
	_skip_enemy.text = "敌方行动时加速镜头过渡"
	_skip_enemy.button_pressed = ViewSettings.skip_enemy_dice
	vb.add_child(_skip_enemy)
	vb.add_child(HSeparator.new())
	var btns: HBoxContainer = HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	btns.add_theme_constant_override("separation", 10)
	var ok: Button = Button.new()
	ok.text = "保存并返回"
	ok.pressed.connect(_on_save)
	var cancel: Button = Button.new()
	cancel.text = "取消"
	cancel.pressed.connect(func() -> void:
		visible = false
		closed.emit()
	)
	btns.add_child(cancel)
	btns.add_child(ok)
	vb.add_child(btns)
	visibility_changed.connect(func() -> void:
		if visible:
			sync_from_settings()
	)


func sync_from_settings() -> void:
	if _master == null:
		return
	_master.value = clampf(ViewSettings.master_volume, 0.0, 1.0)
	_sfx.value = clampf(ViewSettings.sfx_volume, 0.0, 1.0)
	_speed.selected = 0 if ViewSettings.anim_speed < 1.5 else (1 if ViewSettings.anim_speed < 3.0 else 2)
	_win.selected = clampi(ViewSettings.window_mode, 0, 2)
	_skip_enemy.button_pressed = ViewSettings.skip_enemy_dice


func _slider_row(parent: VBoxContainer, label: String, val: float) -> HSlider:
	var row: HBoxContainer = HBoxContainer.new()
	var lb: Label = Label.new()
	lb.text = label
	lb.custom_minimum_size = Vector2(110, 0)
	row.add_child(lb)
	var sl: HSlider = HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = val
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sl)
	var vl: Label = Label.new()
	vl.custom_minimum_size = Vector2(46, 0)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vl.text = "%d%%" % int(round(val * 100.0))
	sl.value_changed.connect(func(v: float) -> void: vl.text = "%d%%" % int(round(v * 100.0)))
	row.add_child(vl)
	parent.add_child(row)
	return sl


func _on_save() -> void:
	ViewSettings.master_volume = float(_master.value)
	ViewSettings.sfx_volume = float(_sfx.value)
	ViewSettings.anim_speed = float(_speed.get_selected_id())
	ViewSettings.window_mode = _win.selected
	ViewSettings.skip_enemy_dice = _skip_enemy.button_pressed
	ViewSettings.apply()
	ViewSettings.save()
	visible = false
	closed.emit()
