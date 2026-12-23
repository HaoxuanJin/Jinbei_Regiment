class_name TacticalButton
extends BaseButton
## M2.7 Headquarters: WWII 右侧贴边圆形双环暗铁金属技能按钮（btn_circle_*.png）+ 纯白军标剪影 + 铜色快捷键角标 + 弹性缩放与金色呼吸选态。

var icon_id: StringName = &"move"
var hotkey_text: String = ""
var label_text: String = ""
var cost_text: String = ""
var accent_color: Color = UiTheme.BRONZE_GOLD
var _hovered: bool = false
var _pulse_t: float = 0.0
var _scale_tw: Tween


func _ready() -> void:
	custom_minimum_size = Vector2(66, 68)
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
	var active: bool = button_pressed and not disabled
	var dia: float = minf(size.x, 52.0)
	var cx: float = size.x * 0.5
	var cy: float = dia * 0.5 + 1.0
	var circle_rect: Rect2 = Rect2(cx - dia * 0.5, cy - dia * 0.5, dia, dia)

	# 选中时金色呼吸外环
	if active:
		var glow_a: float = 0.50 + 0.35 * sin(_pulse_t)
		draw_arc(Vector2(cx, cy), dia * 0.5 + 2.5, 0.0, TAU, 36, Color(UiTheme.BRONZE_GOLD.r, UiTheme.BRONZE_GOLD.g, UiTheme.BRONZE_GOLD.b, glow_a), 2.5, true)

	# 优先绘制 Headquarters 圆形双环暗铁 PNG 切图
	var tex_name: String = "btn_circle_active.png" if active else ("btn_circle_hover.png" if (_hovered and not disabled) else "btn_circle_normal.png")
	var tex: Texture2D = UiTheme.get_skin_tex(tex_name)
	if tex != null:
		var mod: Color = Color(0.55, 0.55, 0.55, 0.72) if disabled else Color.WHITE
		draw_texture_rect(tex, circle_rect, false, mod)
	else:
		var bg: Color = UiTheme.STEEL_BG_DARK if disabled else (Color(0.18, 0.16, 0.12, 0.98) if active else (UiTheme.STEEL_BG_LIGHT if _hovered else UiTheme.STEEL_BG))
		var bd: Color = Color(0.24, 0.25, 0.26) if disabled else (UiTheme.BRONZE_GOLD if active else (UiTheme.STEEL_BORDER_HI if _hovered else UiTheme.STEEL_BORDER))
		draw_circle(Vector2(cx, cy), dia * 0.5, bg)
		draw_arc(Vector2(cx, cy), dia * 0.5 - 1.0, 0.0, TAU, 32, bd, 2.2, true)
		draw_arc(Vector2(cx, cy), dia * 0.5 - 5.0, 0.0, TAU, 32, Color(bd.r, bd.g, bd.b, 0.55), 1.0, true)

	# 居中纯白军标矢量剪影
	var icon_col: Color = Color(0.45, 0.47, 0.48) if disabled else (Color(1.0, 0.94, 0.72) if active else Color(0.95, 0.94, 0.90))
	var icon_rect: Rect2 = Rect2(cx - 13.0, cy - 13.0, 26.0, 26.0)
	TacticalIcons.draw_order_icon(self, icon_rect, icon_id, icon_col)

	var f: Font = get_theme_default_font()
	# 左上小铜色快捷键圆徽章
	if hotkey_text != "":
		var badge_c: Vector2 = Vector2(cx - dia * 0.36, cy - dia * 0.34)
		draw_circle(badge_c, 8.5, Color(0.10, 0.11, 0.13, 0.95))
		draw_arc(badge_c, 8.5, 0.0, TAU, 18, UiTheme.BRONZE_GOLD if not disabled else Color(0.35, 0.35, 0.35), 1.2, true)
		var hk_col: Color = UiTheme.BRONZE_GOLD if not disabled else Color(0.45, 0.45, 0.45)
		var hs: Vector2 = f.get_string_size(hotkey_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 10)
		draw_string(f, Vector2(badge_c.x - hs.x * 0.5, badge_c.y + 3.5), hotkey_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, hk_col)

	# 右下 AP 消耗小胶囊（简洁 1-3 字）
	if cost_text != "":
		var cs: Vector2 = f.get_string_size(cost_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 9)
		var pw: float = cs.x + 8.0
		var pr: Rect2 = Rect2(cx + dia * 0.5 - pw + 2.0, cy + dia * 0.5 - 13.0, pw, 13.0)
		draw_rect(pr, Color(0.08, 0.09, 0.11, 0.92), true)
		draw_rect(pr, UiTheme.BRONZE_GOLD if not disabled else Color(0.3, 0.3, 0.3), false, 1.0)
		var cc: Color = Color(0.45, 0.45, 0.45) if disabled else UiTheme.BRONZE_GOLD
		draw_string(f, Vector2(pr.position.x + 4.0, pr.position.y + 10.0), cost_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, cc)

	# 底部精简中文名（深影描边，不占地）
	if label_text != "":
		var ts: Vector2 = f.get_string_size(label_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 11)
		var tx: float = (size.x - ts.x) * 0.5
		var ty: float = size.y - 2.0
		var tc: Color = Color(0.52, 0.52, 0.52) if disabled else (Color(1.0, 0.94, 0.74) if active else Color(0.95, 0.93, 0.88))
		draw_string(f, Vector2(tx + 1.0, ty + 1.0), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0, 0, 0, 0.88))
		draw_string(f, Vector2(tx, ty), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, tc)
