class_name SettingsModal
extends ColorRect
## M2.8 指挥部设置 / 战斗暂停菜单弹窗：音量/速度/窗口模式 + 战斗内「重新开始 / 返回主标题 / 退出游戏」+ 100% 可靠关闭。

signal closed
signal restart_requested
signal title_requested
signal quit_requested

var show_battle_actions: bool = false

var _master: HSlider
var _sfx: HSlider
var _speed: OptionButton
var _win: OptionButton
var _skip_enemy: CheckBox
var _battle_row: HBoxContainer
var _btn_save: Button
var _btn_cancel: Button
var _btn_restart: Button
var _btn_title: Button
var _btn_quit: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	color = Color(0.02, 0.015, 0.01, 0.78)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	var sb: StyleBoxFlat = ViewSettings.make_box(Color(0.11, 0.11, 0.115, 0.98), UiTheme.STEEL_BORDER_HI, 2, 5)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)
	var title: Label = Label.new()
	title.text = "指挥部菜单与设置" if show_battle_actions else "指挥部设置"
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
	# 战斗内快捷操作行：重新开始 / 返回主标题 / 退出游戏
	_battle_row = HBoxContainer.new()
	_battle_row.add_theme_constant_override("separation", 8)
	_battle_row.visible = show_battle_actions
	_btn_restart = Button.new()
	_btn_restart.text = "重新开始"
	_btn_restart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_restart.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		visible = false
		closed.emit()
		restart_requested.emit()
	)
	_battle_row.add_child(_btn_restart)
	_btn_title = Button.new()
	_btn_title.text = "返回主标题"
	_btn_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_title.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		visible = false
		closed.emit()
		title_requested.emit()
	)
	_battle_row.add_child(_btn_title)
	_btn_quit = Button.new()
	_btn_quit.text = "退出游戏"
	_btn_quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_quit.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		quit_requested.emit()
	)
	_battle_row.add_child(_btn_quit)
	vb.add_child(_battle_row)
	var btns: HBoxContainer = HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	btns.add_theme_constant_override("separation", 10)
	_btn_cancel = Button.new()
	_btn_cancel.text = "取消"
	_btn_cancel.custom_minimum_size = Vector2(90, 38)
	_btn_cancel.pressed.connect(close_modal)
	_btn_save = Button.new()
	_btn_save.text = "保存并返回"
	_btn_save.custom_minimum_size = Vector2(130, 38)
	UiTheme.style_red_stamp_button(_btn_save)
	_btn_save.pressed.connect(_on_save)
	btns.add_child(_btn_cancel)
	btns.add_child(_btn_save)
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


func close_modal() -> void:
	visible = false
	closed.emit()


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
	visible = false
	ViewSettings.master_volume = float(_master.value)
	ViewSettings.sfx_volume = float(_sfx.value)
	ViewSettings.anim_speed = float(_speed.get_selected_id())
	ViewSettings.window_mode = _win.selected
	ViewSettings.skip_enemy_dice = _skip_enemy.button_pressed
	ViewSettings.apply()
	ViewSettings.save()
	closed.emit()
