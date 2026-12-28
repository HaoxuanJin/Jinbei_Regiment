class_name IntroController
extends Control
## M2.5 开篇过渡场景：纯黑底 + 胶片微噪 + 4 段 1939 晋西北历史氛围字幕缓入缓出 + 风声/电报音 + 可跳过。

const LINES: Array[String] = [
	"民国二十八年秋，晋西北。",
	"日军沿铁路公路织成囚笼，\n据点林立，炮楼相望。",
	"全团不过数百残兵，\n每人五发子弹，老套筒配大刀。",
	"今夜，黄土塬下设伏——\n以弱胜强，以战养战，铁流不绝。"
]

var _label: Label
var _sub_label: Label
var _grain: ColorRect
var _idx: int = 0
var _tween: Tween
var _done: bool = false
var _grain_t: float = 0.0


func _ready() -> void:
	Sfx.reset()
	Sfx.host = self
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.018, 0.016, 0.014, 1.0)
	add_child(bg)
	# 微妙胶片噪点层
	_grain = ColorRect.new()
	_grain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grain.color = Color(1.0, 0.96, 0.88, 0.025)
	_grain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_grain)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 18)
	center.add_child(vb)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", ViewSettings.title_font)
	_label.add_theme_font_size_override("font_size", 38)
	_label.add_theme_color_override("font_color", Color(0.92, 0.88, 0.78))
	_label.modulate.a = 0.0
	vb.add_child(_label)
	_sub_label = Label.new()
	_sub_label.text = "点击或按任意键继续"
	_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub_label.add_theme_font_size_override("font_size", 13)
	_sub_label.add_theme_color_override("font_color", Color(0.55, 0.50, 0.44, 0.75))
	vb.add_child(_sub_label)
	var skip_btn: Button = Button.new()
	skip_btn.text = "跳过 [ESC]"
	skip_btn.anchor_left = 1.0
	skip_btn.anchor_right = 1.0
	skip_btn.anchor_top = 1.0
	skip_btn.anchor_bottom = 1.0
	skip_btn.offset_left = -135
	skip_btn.offset_right = -24
	skip_btn.offset_top = -54
	skip_btn.offset_bottom = -18
	skip_btn.pressed.connect(_go_battle)
	add_child(skip_btn)
	Sfx.play(&"intro_wind")
	_play_slide(0)


func _process(delta: float) -> void:
	_grain_t += delta
	_grain.color.a = 0.018 + 0.014 * absf(sin(_grain_t * 27.0))


func _play_slide(i: int) -> void:
	if _done:
		return
	if i >= LINES.size():
		_go_battle()
		return
	_idx = i
	_label.text = LINES[i]
	_label.modulate.a = 0.0
	if i > 0:
		Sfx.play(&"telegraph")
	if _tween and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_label, "modulate:a", 1.0, 0.85).set_trans(Tween.TRANS_SINE)
	_tween.tween_interval(2.0)
	_tween.tween_property(_label, "modulate:a", 0.0, 0.65).set_trans(Tween.TRANS_SINE)
	_tween.tween_callback(func() -> void: _play_slide(_idx + 1))


func show_slide_instant(i: int) -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	_idx = clampi(i, 0, LINES.size() - 1)
	_label.text = LINES[_idx]
	_label.modulate.a = 1.0


func _unhandled_input(event: InputEvent) -> void:
	if _done:
		return
	if event.is_action_pressed(&"cancel"):
		_go_battle()
		return
	if (event is InputEventMouseButton and (event as InputEventMouseButton).pressed) or (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo):
		_play_slide(_idx + 1)


func _go_battle() -> void:
	if _done:
		return
	_done = true
	if _tween and _tween.is_valid():
		_tween.kill()
	ViewSettings.start_in_deployment = true
	if ViewSettings.campaign != null:
		get_tree().change_scene_to_file("res://scenes/base_hub.tscn")
	else:
		get_tree().change_scene_to_file("res://scenes/battle.tscn")
