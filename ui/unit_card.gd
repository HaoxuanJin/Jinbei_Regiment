class_name UnitCard
extends PanelContainer
## M2.6 Headquarters 暗铁钢板单位指挥卡：左侧 76×76 写实肖像 + 地形掩护盾牌 + UoC2 圆点方牌 + 6 格发光 AP 能量格 + 弹药计数 + 紧凑连长词条（悬停看完整履历）。

var _portrait: TextureRect
var _enemy_badge: Control
var _enemy_tpl: StringName = &""
var _name: Label
var _cover_lb: Label
var _pip_bar: PipBadgeBar
var _ap_bar: Control
var _ap_cur: float = 6.0
var _ap_max: float = 6.0
var _ammo_lb: Label
var _status_lb: Label
var _cmd_lb: Label


func _ready() -> void:
	custom_minimum_size = Vector2(304, 96)
	add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(8, 6))
	var root_hb: HBoxContainer = HBoxContainer.new()
	root_hb.add_theme_constant_override("separation", 8)
	add_child(root_hb)
	# 左侧 64×64 写实肖像框（我军照片 / 敌军矢量徽章）
	var p_frame: PanelContainer = PanelContainer.new()
	p_frame.custom_minimum_size = Vector2(68, 68)
	p_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p_frame.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(2, 2))
	root_hb.add_child(p_frame)
	_portrait = TextureRect.new()
	_portrait.custom_minimum_size = Vector2(62, 62)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	p_frame.add_child(_portrait)
	_enemy_badge = Control.new()
	_enemy_badge.custom_minimum_size = Vector2(62, 62)
	_enemy_badge.visible = false
	_enemy_badge.draw.connect(func() -> void:
		TacticalIcons.draw_enemy_emblem(_enemy_badge, Rect2(Vector2.ZERO, _enemy_badge.size), _enemy_tpl)
	)
	p_frame.add_child(_enemy_badge)
	# 右侧信息列
	var vb: VBoxContainer = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 4)
	root_hb.add_child(vb)
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	_name = Label.new()
	_name.add_theme_font_size_override("font_size", 15)
	_name.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_name)
	_cover_lb = Label.new()
	_cover_lb.add_theme_font_size_override("font_size", 11)
	_cover_lb.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	top.add_child(_cover_lb)
	vb.add_child(top)
	# UoC2 圆点与立体圆角方牌 + 状态
	var pip_row: HBoxContainer = HBoxContainer.new()
	pip_row.add_theme_constant_override("separation", 5)
	_pip_bar = PipBadgeBar.new()
	pip_row.add_child(_pip_bar)
	_status_lb = Label.new()
	_status_lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_lb.add_theme_font_size_override("font_size", 11)
	pip_row.add_child(_status_lb)
	vb.add_child(pip_row)
	# 6 格分节发光 AP 能量格 + 弹药计数
	var ap_row: HBoxContainer = HBoxContainer.new()
	ap_row.add_theme_constant_override("separation", 6)
	_ap_bar = Control.new()
	_ap_bar.custom_minimum_size = Vector2(126, 15)
	_ap_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ap_bar.draw.connect(_draw_ap_segments)
	ap_row.add_child(_ap_bar)
	_ammo_lb = Label.new()
	_ammo_lb.add_theme_font_size_override("font_size", 12)
	_ammo_lb.add_theme_color_override("font_color", UiTheme.TEXT_LIGHT)
	ap_row.add_child(_ammo_lb)
	vb.add_child(ap_row)
	# 紧凑连长与词条（悬停看完整履历）
	_cmd_lb = Label.new()
	_cmd_lb.add_theme_font_size_override("font_size", 11)
	_cmd_lb.add_theme_color_override("font_color", Color(0.68, 0.85, 0.66))
	_cmd_lb.clip_text = true
	vb.add_child(_cmd_lb)
	visible = false


func _draw_ap_segments() -> void:
	var segs: int = maxi(1, int(round(_ap_max)))
	var gap: float = 3.0
	var sw: float = (_ap_bar.size.x - gap * float(segs - 1) - 34.0) / float(segs)
	for i: int in segs:
		var x: float = float(i) * (sw + gap)
		var rect: Rect2 = Rect2(x, 3.0, sw, 10.0)
		var fill: float = clampf(_ap_cur - float(i), 0.0, 1.0)
		_ap_bar.draw_rect(rect, Color(0.05, 0.06, 0.07, 0.95), true)
		if fill > 0.05:
			var fcol: Color = Color(0.32, 0.78, 0.44) if _ap_cur >= 2.0 else UiTheme.BRONZE_GOLD
			_ap_bar.draw_rect(Rect2(x, 3.0, sw * fill, 10.0), fcol, true)
			_ap_bar.draw_line(Vector2(x, 4.0), Vector2(x + sw * fill, 4.0), Color(1, 1, 1, 0.35), 1.0)
		_ap_bar.draw_rect(rect, UiTheme.STEEL_BORDER_HI, false, 1.0)
	var f: Font = get_theme_default_font()
	var ap_txt: String = "%s/%s" % [fmt_ap(_ap_cur), fmt_ap(_ap_max)]
	_ap_bar.draw_string(f, Vector2(_ap_bar.size.x - 30.0, 12.0), ap_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.BRONZE_GOLD)


static func fmt_ap(v: float) -> String:
	return str(int(round(v))) if absf(v - roundf(v)) < 0.05 else ("%.1f" % v)


func show_unit(u: UnitState, terrain_name: String, cover: int, asset_name: String = "") -> void:
	if u == null:
		visible = false
		return
	var was_hidden: bool = not visible
	visible = true
	if was_hidden:
		modulate.a = 0.0
		var tw: Tween = create_tween()
		tw.tween_property(self, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var is_p: bool = u.faction == &"player"
	var ptex: Texture2D = UiTheme.get_unit_portrait(u.id, u.template) if is_p else null
	if ptex != null:
		_portrait.texture = ptex
		_portrait.visible = true
		_enemy_badge.visible = false
	else:
		_portrait.visible = false
		_enemy_tpl = u.template
		_enemy_badge.visible = true
		_enemy_badge.queue_redraw()
	_name.text = u.name
	_name.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD if is_p else Color(0.95, 0.48, 0.40))
	var def_bonus: int = absi(cover)
	var ent_str: String = "+1壕" if u.entrenched else ""
	_cover_lb.text = "%s 防御+%d%s" % [terrain_name, def_bonus, ent_str]
	_pip_bar.set_steps(u.steps, u.faction, 16.0, true)
	_ap_cur = u.ap
	_ap_max = u.effective_max_ap()
	_ap_bar.queue_redraw()
	var mine_str: String = (" · 雷×%d" % u.mines_left.size()) if (is_p and not u.mines_left.is_empty()) else ""
	_ammo_lb.text = "弹药 %s%s" % [("充足" if not is_p else ("%d/%d" % [u.ammo, u.ammo_cap()])), mine_str]
	var tags: Array[String] = []
	if u.pinned:
		tags.append("钉死")
	if u.overwatch:
		tags.append("警戒")
	if u.entrenched:
		tags.append("散兵坑防御+1")
	if u.intel_marked:
		tags.append("弱点+1")
	if u.is_dragging():
		tags.append("拖:%s" % (asset_name if asset_name != "" else String(u.dragging)))
	elif not u.has_fired and is_p:
		tags.append("隐蔽")
	_status_lb.text = " ".join(tags)
	_status_lb.add_theme_color_override("font_color", UiTheme.ALERT_RED if u.pinned else UiTheme.BRONZE_GOLD)
	if not u.commander.is_empty():
		var cname: String = str(u.commander.get("name", "无名"))
		var origin: String = str(u.commander.get("origin", ""))
		var t_names: Array[String] = []
		var t_tips: Array[String] = []
		var traits: Variant = u.commander.get("traits", [])
		if traits is Array:
			for tr: Variant in traits as Array:
				if tr is Dictionary:
					var lbl: String = str((tr as Dictionary).get("label", ""))
					t_names.append("【%s】" % lbl)
					t_tips.append("【%s】%s" % [lbl, str((tr as Dictionary).get("desc", ""))])
		_cmd_lb.text = "连长:%s(★%d) %s" % [cname, u.veterancy, "".join(t_names)]
		tooltip_text = "连长：%s（老兵 %d）\n%s\n%s" % [cname, u.veterancy, origin, "\n".join(t_tips)]
	else:
		var role_cn: Dictionary = {&"convoy": "运输车队", &"escort": "护卫分队", &"static": "据点守备", &"reinforcement": "增援分队"}
		_cmd_lb.text = "敌军：%s%s" % [str(role_cn.get(u.role, "日军分队")), " | 侧+1/背+2" if u.has_facing else ""]
		tooltip_text = _cmd_lb.text
