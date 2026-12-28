extends Node
## 全局设置与主题（autoload：ViewSettings）。音量 / 动画速度 / 窗口模式；CJK 字体主题。

signal changed

const PATH: String = "user://settings.cfg"
const UI_FONTS: PackedStringArray = ["Microsoft YaHei UI", "Microsoft YaHei", "微软雅黑", "DengXian", "SimHei", "Noto Sans CJK SC", "Source Han Sans SC", "PingFang SC", "WenQuanYi Micro Hei", "sans-serif"]
const TITLE_FONTS: PackedStringArray = ["KaiTi", "楷体", "STKaiti", "SimKai", "Microsoft YaHei", "SimHei", "Noto Serif CJK SC", "serif"]

const COL_BG: Color = Color(0.11, 0.085, 0.065, 0.9)
const COL_BG2: Color = Color(0.17, 0.13, 0.095, 0.94)
const COL_BORDER: Color = Color(0.55, 0.41, 0.24)
const COL_TEXT: Color = Color(0.93, 0.88, 0.76)
const COL_DIM: Color = Color(0.68, 0.62, 0.52)
const COL_RED: Color = Color(0.80, 0.22, 0.16)
const COL_GOLD: Color = Color(0.95, 0.75, 0.32)
const COL_GREEN: Color = Color(0.5, 0.8, 0.45)
const COL_BLUE: Color = Color(0.45, 0.68, 1.0)

var master_volume: float = 0.8
var sfx_volume: float = 0.9
var anim_speed: float = 1.0        # 1 / 2 / 4
var window_mode: int = 0           # 0 窗口 / 1 全屏 / 2 无边框全屏
var skip_enemy_dice: bool = false
var pending_seed: int = 193909
var start_in_deployment: bool = true

# M3 战役模式会话状态（跨 title / base_hub / battle 共享）
var campaign: CampaignState = null
var active_level_id: String = "l01_convoy_ambush"
var deployed_unit_ids: Array[String] = []
var last_settlement_summary: Dictionary = {}


func start_new_campaign(p_seed: int = 193909) -> CampaignState:
	pending_seed = p_seed
	campaign = CampaignState.create_new(p_seed)
	active_level_id = "l01_convoy_ambush"
	deployed_unit_ids = []
	last_settlement_summary = {}
	SaveManager.save_campaign(campaign, "autosave")
	return campaign


func load_campaign_slot(slot_name: String = "autosave") -> bool:
	var loaded: CampaignState = SaveManager.load_campaign(slot_name)
	if loaded == null:
		return false
	campaign = loaded
	pending_seed = campaign.rng_seed
	last_settlement_summary = {}
	return true


func has_saved_campaign() -> bool:
	return not SaveManager.list_saves().is_empty()

var ui_font: SystemFont
var title_font: SystemFont
var theme: Theme


func _ready() -> void:
	_load()
	_build_theme()
	ThemeDB.fallback_font = ui_font
	get_tree().root.theme = theme
	if AudioServer.get_bus_index(&"SFX") == -1:
		AudioServer.add_bus()
		var idx: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, &"SFX")
		AudioServer.set_bus_send(idx, &"Master")
	apply()


func _load() -> void:
	var cf: ConfigFile = ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	master_volume = clampf(float(cf.get_value("audio", "master", master_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cf.get_value("audio", "sfx", sfx_volume)), 0.0, 1.0)
	anim_speed = clampf(float(cf.get_value("game", "anim_speed", anim_speed)), 0.5, 4.0)
	skip_enemy_dice = bool(cf.get_value("game", "skip_enemy_dice", skip_enemy_dice))
	window_mode = clampi(int(cf.get_value("video", "window_mode", window_mode)), 0, 2)


func save() -> void:
	var cf: ConfigFile = ConfigFile.new()
	cf.set_value("audio", "master", master_volume)
	cf.set_value("audio", "sfx", sfx_volume)
	cf.set_value("game", "anim_speed", anim_speed)
	cf.set_value("game", "skip_enemy_dice", skip_enemy_dice)
	cf.set_value("video", "window_mode", window_mode)
	cf.save(PATH)


func apply() -> void:
	master_volume = clampf(master_volume, 0.0, 1.0)
	sfx_volume = clampf(sfx_volume, 0.0, 1.0)
	anim_speed = clampf(anim_speed, 0.5, 4.0)
	window_mode = clampi(window_mode, 0, 2)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))
	var sfx: int = AudioServer.get_bus_index(&"SFX")
	if sfx >= 0:
		AudioServer.set_bus_volume_db(sfx, linear_to_db(maxf(sfx_volume, 0.0001)))
	if DisplayServer.get_name() != "headless":
		match window_mode:
			1:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			2:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
			_:
				if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	changed.emit()


func _build_theme() -> void:
	ui_font = SystemFont.new()
	ui_font.font_names = UI_FONTS
	ui_font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	ui_font.hinting = TextServer.HINTING_LIGHT
	title_font = SystemFont.new()
	title_font.font_names = TITLE_FONTS
	title_font.fallbacks = [ui_font]
	theme = Theme.new()
	theme.default_font = ui_font
	theme.default_font_size = 16
	var panel: StyleBoxFlat = make_box(COL_BG, COL_BORDER, 1, 4)
	panel.content_margin_left = 10
	panel.content_margin_right = 10
	panel.content_margin_top = 8
	panel.content_margin_bottom = 8
	theme.set_stylebox("panel", "PanelContainer", panel)
	theme.set_stylebox("panel", "Panel", panel)
	var btn_n: StyleBoxFlat = make_box(Color(0.24, 0.17, 0.11, 0.95), Color(0.6, 0.45, 0.26), 1, 3)
	var btn_h: StyleBoxFlat = make_box(Color(0.36, 0.25, 0.14, 0.98), COL_GOLD, 1, 3)
	var btn_p: StyleBoxFlat = make_box(Color(0.5, 0.16, 0.1, 1.0), COL_GOLD, 2, 3)
	var btn_d: StyleBoxFlat = make_box(Color(0.16, 0.13, 0.1, 0.8), Color(0.3, 0.25, 0.2), 1, 3)
	for sb: StyleBoxFlat in [btn_n, btn_h, btn_p, btn_d]:
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
	theme.set_stylebox("normal", "Button", btn_n)
	theme.set_stylebox("hover", "Button", btn_h)
	theme.set_stylebox("pressed", "Button", btn_p)
	theme.set_stylebox("hover_pressed", "Button", btn_p)
	theme.set_stylebox("disabled", "Button", btn_d)
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_color("font_color", "Button", COL_TEXT)
	theme.set_color("font_hover_color", "Button", Color(1, 0.95, 0.8))
	theme.set_color("font_pressed_color", "Button", Color(1, 0.95, 0.8))
	theme.set_color("font_hover_pressed_color", "Button", Color(1, 0.95, 0.8))
	theme.set_color("font_disabled_color", "Button", Color(0.45, 0.41, 0.36))
	theme.set_color("font_color", "Label", COL_TEXT)
	theme.set_color("default_color", "RichTextLabel", COL_TEXT)
	theme.set_font("normal_font", "RichTextLabel", ui_font)
	theme.set_font_size("normal_font_size", "RichTextLabel", 15)
	theme.set_font_size("bold_font_size", "RichTextLabel", 15)
	var bold: FontVariation = FontVariation.new()
	bold.base_font = ui_font
	bold.variation_embolden = 0.6
	theme.set_font("bold_font", "RichTextLabel", bold)
	var bar_bg: StyleBoxFlat = make_box(Color(0.06, 0.05, 0.04, 0.9), Color(0.3, 0.24, 0.16), 1, 2)
	var bar_fg: StyleBoxFlat = make_box(COL_GOLD, Color(0, 0, 0, 0), 0, 2)
	theme.set_stylebox("background", "ProgressBar", bar_bg)
	theme.set_stylebox("fill", "ProgressBar", bar_fg)
	theme.set_color("font_color", "ProgressBar", COL_TEXT)
	var tip: StyleBoxFlat = make_box(Color(0.08, 0.06, 0.05, 0.96), COL_BORDER, 1, 3)
	tip.content_margin_left = 8
	tip.content_margin_right = 8
	tip.content_margin_top = 6
	tip.content_margin_bottom = 6
	theme.set_stylebox("panel", "TooltipPanel", tip)
	theme.set_color("font_color", "TooltipLabel", COL_TEXT)
	theme.set_stylebox("slider", "HSlider", make_box(Color(0.1, 0.08, 0.06), COL_BORDER, 1, 2))
	theme.set_stylebox("normal", "OptionButton", btn_n)
	theme.set_stylebox("hover", "OptionButton", btn_h)
	theme.set_stylebox("pressed", "OptionButton", btn_p)
	theme.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	theme.set_stylebox("panel", "PopupMenu", make_box(COL_BG2, COL_BORDER, 1, 3))
	theme.set_stylebox("hover", "PopupMenu", make_box(Color(0.4, 0.28, 0.15), Color(0, 0, 0, 0), 0, 2))
	theme.set_color("font_color", "PopupMenu", COL_TEXT)
	theme.set_stylebox("panel", "AcceptDialog", make_box(COL_BG2, COL_BORDER, 2, 4))
	theme.set_stylebox("embedded_border", "Window", make_box(COL_BG2, COL_BORDER, 2, 4))
	theme.set_color("title_color", "Window", COL_GOLD)
	theme.set_font("title_font", "Window", title_font)


static func make_box(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	return sb
