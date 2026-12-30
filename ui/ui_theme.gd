class_name UiTheme
extends RefCounted
## M2.7 Headquarters: WWII 像素级拉丝暗铁 PNG 皮肤 + 3D 透明部队缩略图 + 1939 做旧战地牛皮纸文件风。

const STEEL_BG: Color = Color(0.086, 0.102, 0.118, 0.94)        # #161a1e
const STEEL_BG_LIGHT: Color = Color(0.125, 0.145, 0.168, 0.96)
const STEEL_BG_DARK: Color = Color(0.062, 0.074, 0.086, 0.96)
const STEEL_BORDER: Color = Color(0.32, 0.29, 0.24)
const STEEL_BORDER_HI: Color = Color(0.55, 0.48, 0.35)
const ARMY_GREEN: Color = Color(0.31, 0.56, 0.33)                # #4f8f54
const ALERT_RED: Color = Color(0.77, 0.24, 0.20)                 # #c43e32
const BRONZE_GOLD: Color = Color(0.85, 0.65, 0.29)               # #d9a74a
const TEXT_LIGHT: Color = Color(0.92, 0.90, 0.84)
const TEXT_DIM: Color = Color(0.62, 0.64, 0.62)

const PAPER_BG: Color = Color(0.894, 0.843, 0.737, 0.99)         # #e4d7bc
const PAPER_BG_INNER: Color = Color(0.855, 0.796, 0.678, 0.98)
const PAPER_BORDER: Color = Color(0.42, 0.33, 0.22)
const PAPER_INK: Color = Color(0.141, 0.110, 0.078)              # #241c14
const PAPER_INK_DIM: Color = Color(0.36, 0.30, 0.22)
const PENCIL_RED: Color = Color(0.66, 0.16, 0.12)                # #a82820
const PENCIL_BLUE: Color = Color(0.14, 0.30, 0.48)               # #244c7a

const HQ_SKIN_ROOT: String = "res://assets/ui/hq_skin"
const UNIT_THUMB_ROOT: String = "res://assets/ui/unit_thumbs"

const PORTRAIT_PATHS: Dictionary = {
	&"c1_1": "res://assets/ui/portraits/portrait_inf_1.jpg",
	&"c1_2": "res://assets/ui/portraits/portrait_inf_2.jpg",
	&"sword": "res://assets/ui/portraits/portrait_sword.jpg",
	&"hmg": "res://assets/ui/portraits/portrait_heavy.jpg",
}

const THUMB_SLUGS: Dictionary = {
	&"inf_company": "eighth_route_infantry",
	&"sword_company": "dadao_assault",
	&"mg_platoon": "hmg_team",
	&"jp_escort_squad": "jp_infantry_squad",
	&"jp_motor_squad": "jp_infantry_squad",
	&"jp_truck_supply": "jp_supply_truck",
	&"jp_truck_gun": "type92_infantry_gun",
	&"jp_sidecar": "jp_sidecar_moto",
	&"jp_armored_car": "jp_sidecar_moto",
	&"jp_tankette": "jp_supply_truck",
	&"jp_blockhouse": "jp_brick_blockhouse",
	&"jp_infantry": "jp_infantry_squad",
	&"jp_truck": "jp_supply_truck",
	&"jp_moto": "jp_sidecar_moto",
	&"jp_gun": "type92_infantry_gun",
	&"jp_tower": "jp_brick_blockhouse",
	&"supply_crate": "supply_ammo_crate",
	&"type92_gun": "type92_infantry_gun",
}

static var _portrait_cache: Dictionary = {}
static var _skin_cache: Dictionary = {}
static var _thumb_cache: Dictionary = {}


static func get_skin_tex(filename: String) -> Texture2D:
	if _skin_cache.has(filename):
		return _skin_cache[filename]
	var path: String = "%s/%s" % [HQ_SKIN_ROOT, filename]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = ResourceLoader.load(path) as Texture2D
	_skin_cache[filename] = tex
	return tex


static func get_unit_thumb(template: StringName, uid: StringName = &"") -> Texture2D:
	var key: StringName = template if template != &"" else uid
	if _thumb_cache.has(key):
		return _thumb_cache[key]
	var slug: String = str(THUMB_SLUGS.get(template, ""))
	if slug == "":
		var su: String = String(uid)
		if su.begins_with("sword"):
			slug = "dadao_assault"
		elif su.begins_with("hmg"):
			slug = "hmg_team"
		else:
			slug = "eighth_route_infantry"
	var path: String = "%s/thumb_%s.png" % [UNIT_THUMB_ROOT, slug]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = ResourceLoader.load(path) as Texture2D
	_thumb_cache[key] = tex
	return tex


static func steel_panel(pad_h: int = 10, pad_v: int = 8) -> StyleBox:
	var tex: Texture2D = get_skin_tex("panel_steel_9slice.png")
	if tex != null:
		var sbt: StyleBoxTexture = StyleBoxTexture.new()
		sbt.texture = tex
		sbt.texture_margin_left = 14
		sbt.texture_margin_right = 14
		sbt.texture_margin_top = 14
		sbt.texture_margin_bottom = 14
		sbt.content_margin_left = pad_h
		sbt.content_margin_right = pad_h
		sbt.content_margin_top = pad_v
		sbt.content_margin_bottom = pad_v
		return sbt
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = STEEL_BG
	sb.border_color = STEEL_BORDER
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(3)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 2)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func top_strip_panel(pad_h: int = 16, pad_v: int = 4) -> StyleBox:
	var tex: Texture2D = get_skin_tex("top_strip.png")
	if tex != null:
		var sbt: StyleBoxTexture = StyleBoxTexture.new()
		sbt.texture = tex
		sbt.texture_margin_left = 20
		sbt.texture_margin_right = 20
		sbt.texture_margin_top = 6
		sbt.texture_margin_bottom = 6
		sbt.content_margin_left = pad_h
		sbt.content_margin_right = pad_h
		sbt.content_margin_top = pad_v
		sbt.content_margin_bottom = pad_v
		return sbt
	return steel_panel(pad_h, pad_v)


static func steel_sub_panel(pad_h: int = 8, pad_v: int = 6) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = STEEL_BG_DARK
	sb.border_color = Color(0.24, 0.25, 0.26)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


## M2.8 厚重不透明深炭暗铁钢板框（alpha >= 0.98，包裹底部技能栏与右侧部队栏，杜绝浮空刺眼）
static func opaque_steel_frame(pad_h: int = 12, pad_v: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.068, 0.078, 0.090, 0.98)
	sb.border_color = Color(0.42, 0.38, 0.30, 1.0)
	sb.border_width_top = 2
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(3)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.65)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


## M2.8 全局半透明悬浮介绍窗底框
static func hover_info_panel(pad_h: int = 12, pad_v: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.062, 0.074, 0.088, 0.90)
	sb.border_color = Color(0.56, 0.48, 0.34, 0.92)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 2)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func paper_panel(pad_h: int = 24, pad_v: int = 18) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = PAPER_BG
	sb.border_color = PAPER_BORDER
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func paper_inner(pad_h: int = 10, pad_v: int = 8) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = PAPER_BG_INNER
	sb.border_color = Color(0.55, 0.45, 0.32, 0.85)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func style_end_turn_button(b: Button) -> void:
	var tn: Texture2D = get_skin_tex("btn_endturn_normal.png")
	var th: Texture2D = get_skin_tex("btn_endturn_hover.png")
	var tp: Texture2D = get_skin_tex("btn_endturn_pressed.png")
	if tn != null and th != null and tp != null:
		for pair: Array in [["normal", tn], ["hover", th], ["pressed", tp], ["disabled", tn]]:
			var sbt: StyleBoxTexture = StyleBoxTexture.new()
			sbt.texture = pair[1] as Texture2D
			sbt.texture_margin_left = 18
			sbt.texture_margin_right = 18
			sbt.texture_margin_top = 10
			sbt.texture_margin_bottom = 10
			sbt.content_margin_left = 16
			sbt.content_margin_right = 16
			sbt.content_margin_top = 6
			sbt.content_margin_bottom = 6
			if str(pair[0]) == "disabled":
				sbt.modulate_color = Color(0.55, 0.55, 0.55, 0.78)
			b.add_theme_stylebox_override(str(pair[0]), sbt)
		b.add_theme_color_override("font_color", Color(0.98, 0.94, 0.86))
		b.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.92))
		b.add_theme_color_override("font_pressed_color", Color(0.92, 0.86, 0.74))
		b.add_theme_color_override("font_disabled_color", Color(0.62, 0.58, 0.54))
		return
	style_red_stamp_button(b)


static func style_red_stamp_button(b: Button) -> void:
	var n: StyleBoxFlat = ViewSettings.make_box(Color(0.68, 0.16, 0.12, 0.96), Color(0.92, 0.66, 0.45), 2, 3)
	var h: StyleBoxFlat = ViewSettings.make_box(Color(0.80, 0.20, 0.14, 1.0), Color(1.0, 0.82, 0.55), 2, 3)
	var p: StyleBoxFlat = ViewSettings.make_box(Color(0.52, 0.12, 0.09, 1.0), Color(0.95, 0.72, 0.48), 2, 3)
	for sb: StyleBoxFlat in [n, h, p]:
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 7
		sb.content_margin_bottom = 7
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_color_override("font_color", Color(0.98, 0.94, 0.86))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.92))


static func style_paper_button(b: Button) -> void:
	var n: StyleBoxFlat = ViewSettings.make_box(Color(0.76, 0.69, 0.56, 0.95), PAPER_BORDER, 1, 3)
	var h: StyleBoxFlat = ViewSettings.make_box(Color(0.82, 0.75, 0.62, 1.0), PENCIL_RED, 2, 3)
	var p: StyleBoxFlat = ViewSettings.make_box(Color(0.68, 0.60, 0.48, 1.0), PENCIL_RED, 2, 3)
	for sb: StyleBoxFlat in [n, h, p]:
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_color_override("font_color", PAPER_INK)
	b.add_theme_color_override("font_hover_color", PENCIL_RED)


static func get_unit_portrait(uid: StringName, template: StringName = &"") -> Texture2D:
	if _portrait_cache.has(uid):
		return _portrait_cache[uid]
	var path: String = str(PORTRAIT_PATHS.get(uid, ""))
	if path == "":
		match template:
			&"sword_company":
				path = str(PORTRAIT_PATHS[&"sword"])
			&"mg_platoon":
				path = str(PORTRAIT_PATHS[&"hmg"])
			&"inf_company":
				path = str(PORTRAIT_PATHS[&"c1_1"])
	if path != "" and ResourceLoader.exists(path):
		var tex: Texture2D = ResourceLoader.load(path) as Texture2D
		_portrait_cache[uid] = tex
		return tex
	_portrait_cache[uid] = null
	return null
