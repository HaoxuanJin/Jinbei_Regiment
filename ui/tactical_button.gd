class_name TacticalButton
extends BaseButton
## M2.6 Headquarters 56×62 军用机械方形按键：居中矢量图标 + 左上铜色快捷键角标 + 底部 AP/弹药徽章 + 弹性缩放与金色呼吸选态。

var icon_id: StringName = &"move"
var hotkey_text: String = ""
var label_text: String = ""
var cost_text: String = ""
var accent_color: Color = UiTheme.BRONZE_GOLD
var _hovered: bool = false
var _pulse_t: float = 0.0
var _scale_tw: Tween


func _ready() -> void:
	custom_minimum_size = Vector2(68, 66)
	focus_mode = Control.FOCUS_NONE
	mouse_entered.connect(func() -> void:
		_hovered = true
		queue_redraw()
	)
	mouse_exited.connect(func() -> void:
		_hovered = false
		queue_redraw()
	)
	button_down.connect(_on_down)
	button_up.connect(_on_up)


func _on_down() -> void:
	if disabled:
		return
	pivot_offset = size * 0.5
	if _scale_tw and _scale_tw.is_valid():
		_scale_tw.kill()
	_scale_tw = create_tween()
	_scale_tw.tween_property(self, "scale", Vector2(0.93, 0.93), 0.06).set_trans(Tween.TRANS_QUAD)


func _on_up() -> void:
	pivot_offset = size * 0.5
	if _scale_tw and _scale_tw.is_valid():
		_scale_tw.kill()
	_scale_tw = create_tween()
	_scale_tw.tween_property(self, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	if button_pressed and not disabled:
		_pulse_t += delta * 4.2
		queue_redraw()


func _draw() -> void:
	var r: Rect2 = Rect2(Vector2.ZERO, size)
	var active: bool = button_pressed and not disabled
	var bg: Color = UiTheme.STEEL_BG_DARK if disabled else (Color(0.18, 0.16, 0.12, 0.98) if active else (UiTheme.STEEL_BG_LIGHT if _hovered else UiTheme.STEEL_BG))
	var bd: Color = Color(0.20, 0.21, 0.22) if disabled else (UiTheme.BRONZE_GOLD if active else (UiTheme.STEEL_BORDER_HI if _hovered else UiTheme.STEEL_BORDER))
	if active:
		var glow_a: float = 0.45 + 0.35 * sin(_pulse_t)
		draw_rect(r.grow(1.5), Color(UiTheme.BRONZE_GOLD.r, UiTheme.BRONZE_GOLD.g, UiTheme.BRONZE_GOLD.b, glow_a), false, 2.0)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = bd
	sb.set_border_width_all(2 if active else 1)
	sb.set_corner_radius_all(3)
	draw_style_box(sb, r)
	# 顶部 1px 内高光 + 选中状态灯
	if not disabled:
		draw_line(Vector2(3, 2), Vector2(size.x - 3, 2), Color(1, 1, 1, 0.12), 1.0)
	var led_col: Color = UiTheme.BRONZE_GOLD if active else (UiTheme.ARMY_GREEN if _hovered and not disabled else Color(0.22, 0.24, 0.25))
	draw_rect(Rect2(size.x * 0.5 - 8.0, 3.0, 16.0, 3.0), led_col, true)
	# 居中矢量图标
	var icon_col: Color = Color(0.42, 0.44, 0.44) if disabled else (Color(1.0, 0.92, 0.68) if active else UiTheme.TEXT_LIGHT)
	var icon_rect: Rect2 = Rect2(size.x * 0.5 - 14.0, 9.0, 28.0, 26.0)
	TacticalIcons.draw_order_icon(self, icon_rect, icon_id, icon_col)
	var f: Font = get_theme_default_font()
	# 左上铜色快捷键角标
	if hotkey_text != "":
		var hk_bg: Color = Color(0.18, 0.15, 0.10, 0.9) if not disabled else Color(0.12, 0.12, 0.12, 0.7)
		draw_rect(Rect2(3, 3, 14, 14), hk_bg, true)
		var hk_col: Color = UiTheme.BRONZE_GOLD if not disabled else Color(0.42, 0.42, 0.42)
		draw_string(f, Vector2(6, 13), hotkey_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, hk_col)
	# 2-4 字中文名
	if label_text != "":
		var ts: Vector2 = f.get_string_size(label_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 11)
		var tc: Color = Color(0.48, 0.48, 0.48) if disabled else (Color(1.0, 0.95, 0.80) if active else UiTheme.TEXT_LIGHT)
		draw_string(f, Vector2((size.x - ts.x) * 0.5, size.y - 16.0), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, tc)
	# 底部 AP/弹药徽章
	if cost_text != "":
		var cs: Vector2 = f.get_string_size(cost_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
		var cc: Color = Color(0.42, 0.42, 0.42) if disabled else UiTheme.BRONZE_GOLD
		draw_string(f, Vector2((size.x - cs.x) * 0.5, size.y - 4.0), cost_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, cc)
