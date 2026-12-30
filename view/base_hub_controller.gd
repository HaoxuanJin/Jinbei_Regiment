class_name BaseHubController
extends Node3D
## M3.4 晋西北根据地战后整备枢纽（Headquarters: WWII 拉丝暗铁 + 1939 牛皮纸电报风）。
## 复刻 title.tscn 真实 3D 华北秋暮战场慢速环绕背景，完全解耦 CampaignState / BaseManager，
## 涵盖 6 资源顶栏、4 核心功能设施 + 3 M4 预告设施、任务板选关、出击编队勾选与存档读档闭环。

const FACILITY_ORDER: Array[String] = [
	"hq_cave", "drill_ground", "arsenal", "hospital",
	"academy", "coop", "militia_tree"
]

var state: CampaignState
var active_tab: String = "hq_cave"
var selected_level_id: String = "l01_convoy_ambush"
var selected_deploy_ids: Array[String] = []

var _board: HexBoard
var _env: TableEnvironment
var _cam: CameraRig
var _top_res_box: HBoxContainer
var _xun_label: Label
var _starve_badge: Label
var _nav_box: VBoxContainer
var _content_box: VBoxContainer
var _toast_label: Label
var _nav_buttons: Dictionary = {}


func _ready() -> void:
	Sfx.reset()
	Sfx.host = self
	if ViewSettings.campaign == null:
		ViewSettings.start_new_campaign(ViewSettings.pending_seed)
	state = ViewSettings.campaign
	if state.mission_board.is_empty():
		state.refresh_mission_board()
	selected_level_id = ViewSettings.active_level_id if ViewSettings.active_level_id != "" else "l01_convoy_ambush"
	_init_default_deploy()
	_build_3d_bg()
	_build_ui()
	_refresh_all()
	if not ViewSettings.last_settlement_summary.is_empty():
		var notes: Variant = ViewSettings.last_settlement_summary.get("notes", [])
		if notes is Array and not (notes as Array).is_empty():
			_show_toast("战后结算：" + "；".join(notes as Array), UiTheme.BRONZE_GOLD)
		else:
			_show_toast(str(ViewSettings.last_settlement_summary.get("msg", "部队已返回根据地整备")), UiTheme.ARMY_GREEN)
		ViewSettings.last_settlement_summary = {}


func _init_default_deploy() -> void:
	selected_deploy_ids.clear()
	var cap: int = BaseManager.max_deploy_count(state)
	for u: Dictionary in state.active_roster():
		if selected_deploy_ids.size() >= cap:
			break
		selected_deploy_ids.append(str(u["id"]))


func _build_3d_bg() -> void:
	_board = HexBoard.new()
	add_child(_board)
	var lv: Dictionary = LevelLoader.load_level(LevelLoader.level_path_for_id(selected_level_id))
	var rows: Array = lv.get("terrain", [])
	var ext: Array[Vector2i] = []
	for pt: Variant in lv.get("extraction", []):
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
	_cam.auto_orbit = 0.045
	add_child(_cam)
	_cam.set_view(center, 0.45, 36.0, 22.0, true)


func _build_ui() -> void:
	var cl: CanvasLayer = CanvasLayer.new()
	add_child(cl)
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cl.add_child(root)

	# 暗色战术暗角遮罩，让前景暗铁与牛皮纸面板对比度极佳
	var veil: ColorRect = ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.03, 0.036, 0.042, 0.62)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(veil)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_vb.offset_left = 18
	main_vb.offset_right = -18
	main_vb.offset_top = 12
	main_vb.offset_bottom = -12
	main_vb.add_theme_constant_override("separation", 10)
	root.add_child(main_vb)

	# 1) 顶部暗铁拉丝资源条
	var top_bar: PanelContainer = PanelContainer.new()
	top_bar.custom_minimum_size = Vector2(0, 52)
	top_bar.add_theme_stylebox_override("panel", UiTheme.top_strip_panel(16, 6))
	main_vb.add_child(top_bar)

	var top_hb: HBoxContainer = HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 14)
	top_bar.add_child(top_hb)

	_xun_label = Label.new()
	_xun_label.add_theme_font_override("font", ViewSettings.title_font)
	_xun_label.add_theme_font_size_override("font_size", 20)
	_xun_label.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	top_hb.add_child(_xun_label)

	_starve_badge = Label.new()
	_starve_badge.text = "【缺粮告警】"
	_starve_badge.add_theme_font_size_override("font_size", 14)
	_starve_badge.add_theme_color_override("font_color", UiTheme.ALERT_RED)
	_starve_badge.visible = false
	top_hb.add_child(_starve_badge)

	var sp_l: Control = Control.new()
	sp_l.custom_minimum_size = Vector2(12, 0)
	top_hb.add_child(sp_l)

	_top_res_box = HBoxContainer.new()
	_top_res_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_res_box.add_theme_constant_override("separation", 14)
	top_hb.add_child(_top_res_box)

	var btn_save: Button = Button.new()
	btn_save.text = "存档"
	btn_save.custom_minimum_size = Vector2(72, 32)
	btn_save.pressed.connect(func() -> void:
		Sfx.play(&"ui_stamp_confirm")
		var path: String = SaveManager.save_campaign(state, "slot_1")
		SaveManager.save_campaign(state, "autosave")
		_show_toast("战役已保存至 " + path.get_file(), UiTheme.ARMY_GREEN)
	)
	top_hb.add_child(btn_save)

	var btn_load: Button = Button.new()
	btn_load.text = "读档"
	btn_load.custom_minimum_size = Vector2(72, 32)
	btn_load.pressed.connect(func() -> void:
		Sfx.play(&"ui_click")
		if ViewSettings.load_campaign_slot("slot_1") or ViewSettings.load_campaign_slot("autosave"):
			state = ViewSettings.campaign
			_init_default_deploy()
			_refresh_all()
			_show_toast("已读取战役存档（第 %d 旬）" % state.turn_xun, UiTheme.BRONZE_GOLD)
		else:
			_show_toast("未找到可读取的存档", UiTheme.ALERT_RED)
	)
	top_hb.add_child(btn_load)

	var btn_title: Button = Button.new()
	btn_title.text = "返回标题"
	btn_title.custom_minimum_size = Vector2(92, 32)
	btn_title.pressed.connect(func() -> void:
		Sfx.play(&"ui_mech_click")
		SaveManager.save_campaign(state, "autosave")
		get_tree().change_scene_to_file("res://scenes/title.tscn")
	)
	top_hb.add_child(btn_title)

	# 2) 中部主工作区（左导航栏 + 右侧设施内容面板）
	var body_hb: HBoxContainer = HBoxContainer.new()
	body_hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hb.add_theme_constant_override("separation", 12)
	main_vb.add_child(body_hb)

	var nav_panel: PanelContainer = PanelContainer.new()
	nav_panel.custom_minimum_size = Vector2(246, 0)
	nav_panel.add_theme_stylebox_override("panel", UiTheme.opaque_steel_frame(10, 12))
	body_hb.add_child(nav_panel)

	var nav_vb_outer: VBoxContainer = VBoxContainer.new()
	nav_vb_outer.add_theme_constant_override("separation", 8)
	nav_panel.add_child(nav_vb_outer)

	var nav_hdr: Label = Label.new()
	nav_hdr.text = "根据地设施编组"
	nav_hdr.add_theme_font_size_override("font_size", 15)
	nav_hdr.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	nav_vb_outer.add_child(nav_hdr)

	_nav_box = VBoxContainer.new()
	_nav_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_nav_box.add_theme_constant_override("separation", 6)
	nav_vb_outer.add_child(_nav_box)

	var work_panel: PanelContainer = PanelContainer.new()
	work_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	work_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	work_panel.add_theme_stylebox_override("panel", UiTheme.opaque_steel_frame(16, 14))
	body_hb.add_child(work_panel)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	work_panel.add_child(scroll)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 12)
	scroll.add_child(_content_box)

	# 3) 底部状态与操作反馈条
	var foot_panel: PanelContainer = PanelContainer.new()
	foot_panel.custom_minimum_size = Vector2(0, 38)
	foot_panel.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(14, 6))
	main_vb.add_child(foot_panel)

	_toast_label = Label.new()
	_toast_label.text = "晋西北独立团整备就绪：先在操练场/军械库/野战医院整编部队，再回团部窑洞选关盖章出击。"
	_toast_label.add_theme_font_size_override("font_size", 14)
	_toast_label.add_theme_color_override("font_color", UiTheme.TEXT_LIGHT)
	foot_panel.add_child(_toast_label)


func _show_toast(msg: String, col: Color = UiTheme.TEXT_LIGHT) -> void:
	if _toast_label != null:
		_toast_label.text = msg
		_toast_label.add_theme_color_override("font_color", col)


func _refresh_all() -> void:
	_refresh_top_bar()
	_refresh_nav()
	_refresh_content()


func _refresh_top_bar() -> void:
	_xun_label.text = "晋西北根据地 · 第 %d 旬（%d胜/%d战）" % [state.turn_xun, state.victories, state.battles_fought]
	_starve_badge.visible = state.starving
	for c: Node in _top_res_box.get_children():
		c.queue_free()
	var upkeep: int = BaseManager.grain_upkeep(state)
	var items: Array = [
		["人力", state.get_resource("manpower"), "人", Color(0.68, 0.86, 0.62)],
		["粮食", state.get_resource("grain"), "担(下旬耗%d)" % upkeep, UiTheme.ALERT_RED if state.get_resource("grain") < upkeep else Color(0.95, 0.80, 0.42)],
		["弹药", state.get_resource("ammo"), "箱", Color(0.92, 0.72, 0.36)],
		["钢铁", state.get_resource("steel"), "料", Color(0.72, 0.78, 0.84)],
		["药品", state.get_resource("medicine"), "包", Color(0.48, 0.86, 0.78)],
		["声望", state.get_resource("prestige"), "点", UiTheme.BRONZE_GOLD],
	]
	for it: Array in items:
		var lb: Label = Label.new()
		lb.text = "%s: %d %s" % [str(it[0]), int(it[1]), str(it[2])]
		lb.add_theme_font_size_override("font_size", 14)
		lb.add_theme_color_override("font_color", it[3] as Color)
		_top_res_box.add_child(lb)


func _refresh_nav() -> void:
	for c: Node in _nav_box.get_children():
		c.queue_free()
	_nav_buttons.clear()
	var ftable: Dictionary = BaseManager.facilities_data()
	for fid: String in FACILITY_ORDER:
		var fdef: Dictionary = ftable.get(fid, {})
		var m3_active: bool = bool(fdef.get("m3_active", false))
		var lv: int = state.facility_level(fid)
		var fname: String = str(fdef.get("name", fid))
		var suffix: String = "Lv%d" % lv if m3_active else "M4预告"
		if fid == "hq_cave" and not state.pending_telegrams.is_empty():
			suffix += " · 急电(%d)" % state.pending_telegrams.size()
		var btn: Button = Button.new()
		btn.text = "%s  [%s]" % [fname, suffix]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 42 if m3_active else 34)
		btn.add_theme_font_size_override("font_size", 15 if m3_active else 13)
		if fid == active_tab:
			UiTheme.style_red_stamp_button(btn)
		elif not m3_active:
			btn.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		btn.pressed.connect(func() -> void:
			Sfx.play(&"ui_click")
			active_tab = fid
			_refresh_all()
		)
		_nav_box.add_child(btn)
		_nav_buttons[fid] = btn


func _refresh_content() -> void:
	for c: Node in _content_box.get_children():
		c.queue_free()
	var ftable: Dictionary = BaseManager.facilities_data()
	var fdef: Dictionary = ftable.get(active_tab, {})
	var m3_active: bool = bool(fdef.get("m3_active", false))
	var lv: int = state.facility_level(active_tab)
	var max_lv: int = int(fdef.get("max_level", 2))

	# 设施抬头 + 扩建升级按钮
	var hdr_panel: PanelContainer = PanelContainer.new()
	hdr_panel.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(14, 10))
	_content_box.add_child(hdr_panel)
	var hdr_hb: HBoxContainer = HBoxContainer.new()
	hdr_hb.add_theme_constant_override("separation", 12)
	hdr_panel.add_child(hdr_hb)
	var title_vb: VBoxContainer = VBoxContainer.new()
	title_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vb.add_theme_constant_override("separation", 4)
	hdr_hb.add_child(title_vb)

	var t_lb: Label = Label.new()
	t_lb.text = "%s  （当前 Lv%d）" % [str(fdef.get("name", active_tab)), lv]
	t_lb.add_theme_font_override("font", ViewSettings.title_font)
	t_lb.add_theme_font_size_override("font_size", 24)
	t_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	title_vb.add_child(t_lb)

	var desc_lb: Label = Label.new()
	var levels_d: Dictionary = fdef.get("levels", {}) if fdef.get("levels", {}) is Dictionary else {}
	var lv_entry: Variant = levels_d.get(str(lv), {})
	var lv_desc: String = str((lv_entry as Dictionary).get("desc", "")) if lv_entry is Dictionary else ""
	desc_lb.text = lv_desc if lv_desc != "" else str(fdef.get("role", ""))
	desc_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lb.add_theme_font_size_override("font_size", 14)
	desc_lb.add_theme_color_override("font_color", UiTheme.TEXT_LIGHT)
	title_vb.add_child(desc_lb)

	if m3_active and lv < max_lv:
		var costs: Dictionary = fdef.get("upgrade_costs", {})
		var cost: Dictionary = costs.get(str(lv + 1), {})
		var up_btn: Button = Button.new()
		up_btn.text = "扩建至 Lv%d\n(%s)" % [lv + 1, _format_cost(cost)]
		up_btn.custom_minimum_size = Vector2(210, 48)
		up_btn.disabled = not state.can_afford(cost)
		if not up_btn.disabled:
			UiTheme.style_end_turn_button(up_btn)
		up_btn.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.upgrade_facility(state, active_tab)
			if bool(res.get("ok", false)):
				Sfx.play(&"ui_stamp_confirm")
				SaveManager.save_campaign(state, "autosave")
				_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN)
			else:
				_show_toast(str(res["msg"]), UiTheme.ALERT_RED)
			_refresh_all()
		)
		hdr_hb.add_child(up_btn)

	if not m3_active:
		_build_m4_preview(fdef)
		return

	match active_tab:
		"hq_cave":
			_build_hq_cave()
		"drill_ground":
			_build_drill_ground()
		"arsenal":
			_build_arsenal()
		"hospital":
			_build_hospital()
		"academy":
			_build_academy()


func _build_m4_preview(fdef: Dictionary) -> void:
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.paper_panel(22, 18))
	_content_box.add_child(card)
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	card.add_child(vb)
	var tag: Label = Label.new()
	tag.text = "晋西北根据地远景扩建蓝图 · M4 里程碑开放"
	tag.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
	tag.add_theme_font_size_override("font_size", 14)
	vb.add_child(tag)
	var desc: Label = Label.new()
	var levels_m4: Dictionary = fdef.get("levels", {}) if fdef.get("levels", {}) is Dictionary else {}
	var lv0_v: Variant = levels_m4.get("0", {})
	var m4_desc: String = str((lv0_v as Dictionary).get("desc", "")) if lv0_v is Dictionary else ""
	desc.text = m4_desc if m4_desc != "" else str(fdef.get("role", "该设施将于下一阶段开放建设。"))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_color_override("font_color", UiTheme.PAPER_INK)
	desc.add_theme_font_size_override("font_size", 16)
	vb.add_child(desc)


# =====================================================================
# 5. M4.2 教导队：稀缺特种兵（[E]工兵 / [AT]反甲组）1 旬脱产集训
# =====================================================================

func _build_academy() -> void:
	var note: Label = Label.new()
	note.text = "特种兵乃全团稀缺宝贝：每旬仅可脱产集训 1 组（历时 1 旬结业入军械库，再前往操练场编配给主力连队；若该连队覆灭则特种兵永久损失！）。"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	note.add_theme_font_size_override("font_size", 13)
	_content_box.add_child(note)

	if not state.academy_queue.is_empty():
		var qp: PanelContainer = PanelContainer.new()
		qp.add_theme_stylebox_override("panel", UiTheme.paper_panel(14, 10))
		_content_box.add_child(qp)
		var qvb: VBoxContainer = VBoxContainer.new()
		qp.add_child(qvb)
		for tr_item: Dictionary in state.academy_queue:
			var ql: Label = Label.new()
			ql.text = "【在训中】%s — 预计第 %d 旬结业入库" % [str(tr_item.get("name", "")), int(tr_item.get("ready_xun", state.turn_xun + 1))]
			ql.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
			ql.add_theme_font_size_override("font_size", 15)
			qvb.add_child(ql)

	var tracks: Array = [
		["eng", "工兵爆破手 [E]", "解锁工兵破路、强攻炮楼 +3 爆破偏移、近战反甲 +1"],
		["at", "战防枪反甲组 [AT]", "极稀缺反装甲骨干：提供 anti_tank +2，正面击穿日军装甲车与豆丁坦克！"],
	]
	for tr_arr: Array in tracks:
		var k: String = str(tr_arr[0])
		var cost: Dictionary = BaseManager.academy_training_cost(state, k)
		var rp: PanelContainer = PanelContainer.new()
		rp.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(12, 10))
		_content_box.add_child(rp)
		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		rp.add_child(hb)
		var ivb: VBoxContainer = VBoxContainer.new()
		ivb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(ivb)
		var nl: Label = Label.new()
		nl.text = "%s  （集训消耗：%s · 历时 1 旬）" % [str(tr_arr[1]), _format_cost(cost)]
		nl.add_theme_font_size_override("font_size", 15)
		ivb.add_child(nl)
		var dl: Label = Label.new()
		dl.text = str(tr_arr[2])
		dl.add_theme_font_size_override("font_size", 13)
		dl.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		ivb.add_child(dl)
		var bt: Button = Button.new()
		bt.text = "本旬已满员" if not state.academy_queue.is_empty() else "开班集训"
		bt.custom_minimum_size = Vector2(128, 38)
		bt.disabled = (not state.academy_queue.is_empty()) or (not state.can_afford(cost))
		if not bt.disabled:
			UiTheme.style_red_stamp_button(bt)
		bt.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.start_academy_training(state, k)
			Sfx.play(&"ui_stamp_confirm")
			_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
			_refresh_all()
		)
		hb.add_child(bt)


# =====================================================================
# 1. 团部窑洞：旅部急电 + 3 选 1 作战任务板 + 出击编队勾选 + 团史碑文
# =====================================================================

func _build_hq_cave() -> void:
	# A) 旅部待批急电（1939 牛皮纸电报卡）
	for tg: Dictionary in state.pending_telegrams:
		var tg_id: String = str(tg.get("id", ""))
		var paper: PanelContainer = PanelContainer.new()
		paper.add_theme_stylebox_override("panel", UiTheme.paper_panel(18, 14))
		_content_box.add_child(paper)
		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 8)
		paper.add_child(vb)
		var th: Label = Label.new()
		th.text = "【加急电报】" + str(tg.get("title", "旅部电报"))
		th.add_theme_font_size_override("font_size", 17)
		th.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
		vb.add_child(th)
		var tb: Label = Label.new()
		tb.text = str(tg.get("body", ""))
		tb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tb.add_theme_color_override("font_color", UiTheme.PAPER_INK)
		vb.add_child(tb)
		var ch_hb: HBoxContainer = HBoxContainer.new()
		ch_hb.add_theme_constant_override("separation", 12)
		vb.add_child(ch_hb)
		for ch: Variant in tg.get("choices", []):
			if ch is Dictionary:
				var chd: Dictionary = ch
				var cid: String = str(chd.get("id", ""))
				var b: Button = Button.new()
				b.text = "%s（%s）" % [str(chd.get("label", cid)), str(chd.get("desc", ""))]
				UiTheme.style_paper_button(b)
				b.pressed.connect(func() -> void:
					var res: Dictionary = BaseManager.resolve_telegram(state, tg_id, cid)
					Sfx.play(&"ui_stamp_confirm")
					SaveManager.save_campaign(state, "autosave")
					_show_toast(str(res.get("msg", "")), UiTheme.BRONZE_GOLD)
					_refresh_all()
				)
				ch_hb.add_child(b)

	# B) 本旬作战任务板（3 选 1）
	var m_hdr: Label = Label.new()
	m_hdr.text = "一、本旬敌后作战任务板（点选目标战区）"
	m_hdr.add_theme_font_size_override("font_size", 16)
	m_hdr.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_content_box.add_child(m_hdr)

	var m_hb: HBoxContainer = HBoxContainer.new()
	m_hb.add_theme_constant_override("separation", 10)
	_content_box.add_child(m_hb)
	for m: Dictionary in state.mission_board:
		var lid: String = str(m.get("level_id", "l01_convoy_ambush"))
		var is_sel: bool = (lid == selected_level_id)
		var card: PanelContainer = PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UiTheme.paper_panel(14, 12) if is_sel else UiTheme.steel_sub_panel(14, 12))
		m_hb.add_child(card)
		var cvb: VBoxContainer = VBoxContainer.new()
		cvb.add_theme_constant_override("separation", 6)
		card.add_child(cvb)
		var m_title: Label = Label.new()
		m_title.text = str(m.get("name", lid))
		m_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		m_title.add_theme_font_size_override("font_size", 16)
		m_title.add_theme_color_override("font_color", UiTheme.PENCIL_RED if is_sel else UiTheme.TEXT_LIGHT)
		cvb.add_child(m_title)
		var m_diff: Label = Label.new()
		m_diff.text = "强度：" + str(m.get("difficulty", "标准"))
		m_diff.add_theme_font_size_override("font_size", 13)
		m_diff.add_theme_color_override("font_color", UiTheme.PENCIL_BLUE if is_sel else UiTheme.BRONZE_GOLD)
		cvb.add_child(m_diff)
		var m_hint: Label = Label.new()
		m_hint.text = str(m.get("reward_hint", ""))
		m_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		m_hint.add_theme_font_size_override("font_size", 13)
		m_hint.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM if is_sel else UiTheme.TEXT_DIM)
		cvb.add_child(m_hint)
		var sel_btn: Button = Button.new()
		sel_btn.text = "✓ 已选定此战区" if is_sel else "选定此战区"
		if is_sel:
			UiTheme.style_red_stamp_button(sel_btn)
		sel_btn.pressed.connect(func() -> void:
			Sfx.play(&"ui_select")
			selected_level_id = lid
			_refresh_content()
		)
		cvb.add_child(sel_btn)

	# C) 出击编队勾选区（轮休机制）
	var cap: int = BaseManager.max_deploy_count(state)
	var rest_rec: int = 3 if state.facility_level("hospital") >= 2 else 2
	var d_hdr: Label = Label.new()
	d_hdr.text = "二、勾选出击连队（已选 %d / %d 连；未选连队留守根据地轮休，战后自动消 %d 点疲劳）" % [selected_deploy_ids.size(), cap, rest_rec]
	d_hdr.add_theme_font_size_override("font_size", 16)
	d_hdr.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_content_box.add_child(d_hdr)

	var d_grid: VBoxContainer = VBoxContainer.new()
	d_grid.add_theme_constant_override("separation", 6)
	_content_box.add_child(d_grid)
	for u: Dictionary in state.active_roster():
		var uid: String = str(u["id"])
		var checked: bool = selected_deploy_ids.has(uid)
		var row_p: PanelContainer = PanelContainer.new()
		row_p.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(10, 6))
		d_grid.add_child(row_p)
		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		row_p.add_child(hb)

		var cb: CheckBox = CheckBox.new()
		cb.button_pressed = checked
		cb.text = "出击" if checked else "留守"
		cb.custom_minimum_size = Vector2(82, 0)
		cb.toggled.connect(func(on: bool) -> void:
			Sfx.play(&"ui_click")
			if on:
				if selected_deploy_ids.size() >= cap:
					_show_toast("最多可出击 %d 个连队（升级团部窑洞 Lv2 可扩编至 5 连）" % cap, UiTheme.ALERT_RED)
					_refresh_content()
					return
				if not selected_deploy_ids.has(uid):
					selected_deploy_ids.append(uid)
			else:
				selected_deploy_ids.erase(uid)
			_refresh_content()
		)
		hb.add_child(cb)

		var thumb: TextureRect = TextureRect.new()
		thumb.custom_minimum_size = Vector2(36, 36)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.texture = UiTheme.get_unit_thumb(StringName(str(u.get("template", ""))), StringName(uid))
		hb.add_child(thumb)

		var nl: Label = Label.new()
		nl.text = "%s（%s）" % [str(u["name"]), str((u.get("commander", {}) as Dictionary).get("name", ""))]
		nl.custom_minimum_size = Vector2(180, 0)
		hb.add_child(nl)

		var pb: PipBadgeBar = PipBadgeBar.new()
		var s_arr: Array = []
		for sk: Variant in u.get("steps", []):
			s_arr.append({"kind": StringName(str(sk)), "state": &"active"})
		pb.set_steps(s_arr, &"player", 16.0)
		hb.add_child(pb)

		var sp: Control = Control.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(sp)

		var fat: int = int(u.get("fatigue", 0))
		var fl: Label = Label.new()
		fl.text = _fatigue_text(fat) if checked else "【留守轮休 -%d 疲劳】" % rest_rec
		fl.add_theme_color_override("font_color", _fatigue_color(fat) if checked else UiTheme.ARMY_GREEN)
		fl.add_theme_font_size_override("font_size", 13)
		hb.add_child(fl)

	# C2) M4.3 战前筹备与携带团部战术卡（一次性消耗制）
	var card_cap: int = BaseManager.max_card_slots(state)
	var c_hdr: Label = Label.new()
	c_hdr.text = "三、团部指挥战术卡（已携带 %d / %d 槽；战前消耗资源筹备，局内 0 AP 一次性释放，未使用实体物资卡战后退库）" % [state.equipped_cards.size(), card_cap]
	c_hdr.add_theme_font_size_override("font_size", 16)
	c_hdr.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_content_box.add_child(c_hdr)
	var cards_meta: Dictionary = BaseManager.tactical_cards_data()
	var c_grid: VBoxContainer = VBoxContainer.new()
	c_grid.add_theme_constant_override("separation", 5)
	_content_box.add_child(c_grid)
	for cid_v: Variant in cards_meta.keys():
		var cid: String = str(cid_v)
		var cdef: Dictionary = cards_meta[cid]
		var stk: int = int(state.tactical_cards_stock.get(cid, 0))
		var is_eq: bool = state.equipped_cards.has(cid)
		var cost: Dictionary = cdef.get("cost", {})
		var crow: PanelContainer = PanelContainer.new()
		crow.add_theme_stylebox_override("panel", UiTheme.paper_inner(10, 6) if is_eq else UiTheme.steel_sub_panel(10, 6))
		c_grid.add_child(crow)
		var chb: HBoxContainer = HBoxContainer.new()
		chb.add_theme_constant_override("separation", 10)
		crow.add_child(chb)
		var cinfo: VBoxContainer = VBoxContainer.new()
		cinfo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chb.add_child(cinfo)
		var cn_lb: Label = Label.new()
		cn_lb.text = "《%s》  库存: %d  |  筹备: %s" % [str(cdef.get("name", cid)), stk, _format_cost(cost)]
		cn_lb.add_theme_font_size_override("font_size", 14)
		cn_lb.add_theme_color_override("font_color", UiTheme.PENCIL_RED if is_eq else UiTheme.TEXT_LIGHT)
		cinfo.add_child(cn_lb)
		var cd_lb: Label = Label.new()
		cd_lb.text = str(cdef.get("desc", ""))
		cd_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cd_lb.add_theme_font_size_override("font_size", 12)
		cd_lb.add_theme_color_override("font_color", UiTheme.PAPER_INK_DIM if is_eq else UiTheme.TEXT_DIM)
		cinfo.add_child(cd_lb)
		var b_buy: Button = Button.new()
		b_buy.text = "筹备 +1"
		b_buy.custom_minimum_size = Vector2(82, 32)
		b_buy.disabled = not state.can_afford(cost)
		b_buy.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.buy_tactical_card(state, cid)
			Sfx.play(&"ui_click")
			_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
			_refresh_all()
		)
		chb.add_child(b_buy)
		var b_eq: Button = Button.new()
		b_eq.text = "✓ 已携带" if is_eq else "携带出战"
		b_eq.custom_minimum_size = Vector2(92, 32)
		b_eq.disabled = (not is_eq) and (stk <= 0 or state.equipped_cards.size() >= card_cap)
		if is_eq:
			UiTheme.style_red_stamp_button(b_eq)
		b_eq.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.toggle_equip_card(state, cid)
			Sfx.play(&"ui_select")
			_show_toast(str(res["msg"]), UiTheme.BRONZE_GOLD if bool(res["ok"]) else UiTheme.ALERT_RED)
			_refresh_all()
		)
		chb.add_child(b_eq)

	# D) 盖章出击按钮（若主力减员至 < 4 连，提供紧急扩编按钮防软锁）
	var launch_hb: HBoxContainer = HBoxContainer.new()
	launch_hb.alignment = BoxContainer.ALIGNMENT_END
	launch_hb.add_theme_constant_override("separation", 12)
	_content_box.add_child(launch_hb)
	if state.active_roster().size() < 4:
		var rec_btn: Button = Button.new()
		var is_emg: bool = state.active_roster().is_empty() and state.get_resource("manpower") < 8
		rec_btn.text = "紧急征召民兵连（免费重建）" if is_emg else "扩编新连（耗 8 人力）"
		rec_btn.custom_minimum_size = Vector2(220, 46)
		rec_btn.disabled = (not is_emg) and state.get_resource("manpower") < 8
		rec_btn.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.recruit_company(state)
			Sfx.play(&"ui_stamp_confirm")
			_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
			_init_default_deploy()
			_refresh_all()
		)
		launch_hb.add_child(rec_btn)
	var go_btn: Button = Button.new()
	go_btn.text = "盖章出击 · 开赴前线（%d 连出战）" % selected_deploy_ids.size()
	go_btn.custom_minimum_size = Vector2(300, 50)
	go_btn.add_theme_font_size_override("font_size", 18)
	go_btn.disabled = selected_deploy_ids.is_empty()
	UiTheme.style_red_stamp_button(go_btn)
	go_btn.pressed.connect(_on_launch_battle)
	launch_hb.add_child(go_btn)

	# E) 团史碑文（若有牺牲/被俘连队）
	if not state.memorial.is_empty():
		var mem_p: PanelContainer = PanelContainer.new()
		mem_p.add_theme_stylebox_override("panel", UiTheme.paper_panel(14, 10))
		_content_box.add_child(mem_p)
		var mvb: VBoxContainer = VBoxContainer.new()
		mem_p.add_child(mvb)
		var mh: Label = Label.new()
		mh.text = "团史英烈碑文（建制覆灭名录）"
		mh.add_theme_color_override("font_color", UiTheme.PENCIL_RED)
		mvb.add_child(mh)
		for entry: Variant in state.memorial:
			if entry is Dictionary:
				var ed: Dictionary = entry
				var el: Label = Label.new()
				el.text = "第 %d 旬 · %s（连长 %s %s）" % [
					int(ed.get("xun", 1)), str(ed.get("unit_name", "")),
					str(ed.get("commander_name", "")), "壮烈牺牲" if str(ed.get("fate", "")) == "kia" else "重伤被俘"
				]
				el.add_theme_color_override("font_color", UiTheme.PAPER_INK)
				mvb.add_child(el)


func _on_launch_battle() -> void:
	if selected_deploy_ids.is_empty():
		_show_toast("请至少勾选 1 个连队出战！", UiTheme.ALERT_RED)
		return
	Sfx.play(&"ui_stamp_confirm")
	ViewSettings.campaign = state
	ViewSettings.active_level_id = selected_level_id
	ViewSettings.deployed_unit_ids = selected_deploy_ids.duplicate()
	ViewSettings.pending_seed = state.rng_seed + state.turn_xun * 37
	ViewSettings.start_in_deployment = true
	SaveManager.save_campaign(state, "autosave")
	get_tree().change_scene_to_file("res://scenes/battle.tscn")


# =====================================================================
# 2. 操练场：特种兵牌编配 + 携行配件/土雷装配 + 弹药补给
# =====================================================================

func _build_drill_ground() -> void:
	var eq_data: Dictionary = BaseManager.equipment_data()
	var specs: Dictionary = eq_data.get("specialist_upgrades", {})
	var accs: Dictionary = eq_data.get("accessories", {})
	var max_slots: int = BaseManager.max_equip_slots(state)
	var active_units: Array[Dictionary] = state.active_roster()
	var free_transfer: bool = state.facility_level("drill_ground") >= 2

	var wh_lb: Label = Label.new()
	wh_lb.text = "当前军械库可用装备：" + _format_warehouse(state.warehouse)
	wh_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wh_lb.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_content_box.add_child(wh_lb)

	for u: Dictionary in state.active_roster():
		var uid: String = str(u["id"])
		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(12, 10))
		_content_box.add_child(card)
		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 8)
		card.add_child(vb)

		var top: HBoxContainer = HBoxContainer.new()
		top.add_theme_constant_override("separation", 12)
		vb.add_child(top)
		var thumb: TextureRect = TextureRect.new()
		thumb.custom_minimum_size = Vector2(40, 40)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.texture = UiTheme.get_unit_thumb(StringName(str(u.get("template", ""))), StringName(uid))
		top.add_child(thumb)

		var info: Label = Label.new()
		var eq_list: Array = u.get("equipment", [])
		var eq_names: Array[String] = []
		for eid: Variant in eq_list:
			var edef: Dictionary = accs.get(str(eid), {})
			eq_names.append(str(edef.get("name", str(eid))))
		info.text = "%s  |  老兵 Lv%d  |  弹药 %d/%d  |  携行(%d/%d): %s" % [
			str(u["name"]), int(u.get("veterancy", 0)), int(u.get("ammo", 0)), int(u.get("max_ammo", 6)),
			eq_list.size(), max_slots, ("无" if eq_names.is_empty() else "、".join(eq_names))
		]
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(info)

		var pb: PipBadgeBar = PipBadgeBar.new()
		var s_arr: Array = []
		for sk: Variant in u.get("steps", []):
			s_arr.append({"kind": StringName(str(sk)), "state": &"active"})
		pb.set_steps(s_arr, &"player", 16.0)
		top.add_child(pb)

		var act: HFlowContainer = HFlowContainer.new()
		act.add_theme_constant_override("h_separation", 8)
		act.add_theme_constant_override("v_separation", 6)
		vb.add_child(act)

		# 补满弹药
		var b_ammo: Button = Button.new()
		b_ammo.text = "补满弹药"
		var need_ammo: int = maxi(1, int(u.get("max_ammo", 6)) - int(u.get("ammo", 0)))
		b_ammo.disabled = int(u.get("ammo", 0)) >= int(u.get("max_ammo", 6)) or state.get_resource("ammo") <= 0
		b_ammo.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.resupply_ammo(state, uid, need_ammo)
			Sfx.play(&"ui_click")
			_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
			_refresh_all()
		)
		act.add_child(b_ammo)

		# 编配特种兵牌按钮
		for sid: Variant in specs.keys():
			var s_str: String = str(sid)
			var cnt: int = int(state.warehouse.get(s_str, 0))
			if cnt > 0:
				var sdef: Dictionary = specs[s_str]
				var bs: Button = Button.new()
				bs.text = "编配[%s] (%d)" % [str(sdef.get("name", s_str)), cnt]
				bs.pressed.connect(func() -> void:
					var res: Dictionary = BaseManager.install_specialist(state, uid, s_str)
					Sfx.play(&"ui_stamp_confirm")
					_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
					_refresh_all()
				)
				act.add_child(bs)

		# 装配携行配件/土雷按钮
		if eq_list.size() < max_slots:
			for aid: Variant in accs.keys():
				var a_str: String = str(aid)
				var cnt2: int = int(state.warehouse.get(a_str, 0))
				if cnt2 > 0:
					var adef: Dictionary = accs[a_str]
					var ba: Button = Button.new()
					ba.text = "装配 %s (%d)" % [str(adef.get("name", a_str)), cnt2]
					ba.pressed.connect(func() -> void:
						var res: Dictionary = BaseManager.equip_accessory(state, uid, a_str)
						Sfx.play(&"ui_click")
						_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
						_refresh_all()
					)
					act.add_child(ba)

		# 卸下已装配配件
		for eq_i: int in range(eq_list.size()):
			var eid_s: String = str(eq_list[eq_i])
			var edef2: Dictionary = accs.get(eid_s, {})
			var bu: Button = Button.new()
			bu.text = "卸下 " + str(edef2.get("name", eid_s))
			bu.pressed.connect(func() -> void:
				var res: Dictionary = BaseManager.unequip_accessory(state, uid, eq_i)
				Sfx.play(&"ui_mech_click")
				_show_toast(str(res["msg"]), UiTheme.TEXT_LIGHT)
				_refresh_all()
			)
			act.add_child(bu)

		# 跨连重组特种兵牌（操练场 Lv1 耗 10 声望 / Lv2 免费）
		var seen_sp: Dictionary = {}
		var sp_cn: Dictionary = {"mg": "机枪", "mortar": "迫击炮", "eng": "工兵", "sword": "大刀"}
		for sk_v: Variant in u.get("steps", []):
			var sk_s: String = str(sk_v)
			if sk_s == "inf" or seen_sp.has(sk_s):
				continue
			seen_sp[sk_s] = true
			for other_u: Dictionary in active_units:
				var oid: String = str(other_u["id"])
				if oid == uid:
					continue
				if not (other_u.get("steps", []) as Array).has("inf"):
					continue
				var bt: Button = Button.new()
				var cost_tag: String = "免费" if free_transfer else "10声望"
				bt.text = "调[%s]→%s(%s)" % [str(sp_cn.get(sk_s, sk_s)), str(other_u["name"]), cost_tag]
				bt.disabled = (not free_transfer) and state.get_resource("prestige") < 10
				bt.pressed.connect(func() -> void:
					var res: Dictionary = BaseManager.transfer_specialist(state, uid, oid, sk_s)
					Sfx.play(&"ui_stamp_confirm")
					_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
					_refresh_all()
				)
				act.add_child(bt)


# =====================================================================
# 3. 军械库与土法工坊：造石雷/绊发雷/急救包 + 拆解缴获装备
# =====================================================================

func _build_arsenal() -> void:
	var eq_data: Dictionary = BaseManager.equipment_data()
	var recipes: Dictionary = eq_data.get("craft_recipes", {})
	var specs: Dictionary = eq_data.get("specialist_upgrades", {})
	var accs: Dictionary = eq_data.get("accessories", {})
	var dismantle_yields: Dictionary = eq_data.get("dismantle_yields", {})
	var arsenal_lv: int = state.facility_level("arsenal")

	var h1: Label = Label.new()
	h1.text = "一、土法工坊制造（Lv2 鼓风铁炉：解锁绊发破甲雷，造雷钢铁消耗 -1）" if arsenal_lv >= 2 else "一、土法工坊制造（升级至 Lv2 可解锁绊发破甲雷并享钢铁消耗 -1）"
	h1.add_theme_font_size_override("font_size", 16)
	h1.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_content_box.add_child(h1)

	for rid: Variant in recipes.keys():
		var r_str: String = str(rid)
		var rdef: Dictionary = recipes[r_str]
		var out_id: String = str(rdef.get("output", r_str))
		var adef: Dictionary = accs.get(out_id, specs.get(out_id, rdef))
		var req_lv: int = int(rdef.get("min_arsenal_level", 1))
		var eff_cost: Dictionary = (rdef.get("cost", {}) as Dictionary).duplicate(true)
		if arsenal_lv >= 2 and eff_cost.has("steel"):
			eff_cost["steel"] = maxi(1, int(eff_cost["steel"]) - 1)
		var row_p: PanelContainer = PanelContainer.new()
		row_p.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(12, 8))
		_content_box.add_child(row_p)
		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		row_p.add_child(hb)
		var info_vb: VBoxContainer = VBoxContainer.new()
		info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(info_vb)
		var nl: Label = Label.new()
		nl.text = "%s（当前库存 %d）" % [str(adef.get("name", rdef.get("name", out_id))), int(state.warehouse.get(out_id, 0))]
		nl.add_theme_font_size_override("font_size", 15)
		info_vb.add_child(nl)
		var dl: Label = Label.new()
		dl.text = str(adef.get("desc", rdef.get("desc", ""))) + "  |  原料：" + _format_cost(eff_cost)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.add_theme_font_size_override("font_size", 13)
		dl.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		info_vb.add_child(dl)
		var bc: Button = Button.new()
		var locked: bool = arsenal_lv < req_lv
		bc.text = ("需工坊 Lv%d" % req_lv) if locked else ("土法制造 ×%d" % maxi(1, int(rdef.get("count", 1))))
		bc.custom_minimum_size = Vector2(140, 38)
		bc.disabled = locked or not state.can_afford(eff_cost)
		bc.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.craft_item(state, r_str)
			Sfx.play(&"ui_stamp_confirm")
			_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
			_refresh_all()
		)
		hb.add_child(bc)

	var h2: Label = Label.new()
	h2.text = "二、军械库库存与回炉拆解"
	h2.add_theme_font_size_override("font_size", 16)
	h2.add_theme_color_override("font_color", UiTheme.BRONZE_GOLD)
	_content_box.add_child(h2)

	if state.warehouse.is_empty():
		var el: Label = Label.new()
		el.text = "军械库暂无多余存货。"
		el.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
		_content_box.add_child(el)
	else:
		for iid: Variant in state.warehouse.keys():
			var i_str: String = str(iid)
			var cnt: int = int(state.warehouse[i_str])
			var row_p2: PanelContainer = PanelContainer.new()
			row_p2.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(12, 6))
			_content_box.add_child(row_p2)
			var hb2: HBoxContainer = HBoxContainer.new()
			row_p2.add_child(hb2)
			var lb2: Label = Label.new()
			lb2.text = "%s ×%d" % [_item_cn_name(i_str), cnt]
			lb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb2.add_child(lb2)
			if dismantle_yields.has(i_str):
				var y_dict: Dictionary = dismantle_yields[i_str]
				var bd: Button = Button.new()
				bd.text = "拆解回炉（得 %s）" % _format_cost(y_dict)
				bd.pressed.connect(func() -> void:
					var res: Dictionary = BaseManager.dismantle_item(state, i_str)
					Sfx.play(&"ui_mech_click")
					_show_toast(str(res["msg"]), UiTheme.BRONZE_GOLD if bool(res["ok"]) else UiTheme.ALERT_RED)
					_refresh_all()
				)
				hb2.add_child(bd)
			else:
				var nd: Label = Label.new()
				nd.text = "不可拆解"
				nd.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
				hb2.add_child(nd)


# =====================================================================
# 4. 野战医院与新兵营：新兵补员（UoC2 经验稀释）+ 急救消疲劳
# =====================================================================

func _build_hospital() -> void:
	var heal_amt: int = 3 if state.facility_level("hospital") >= 2 else 2
	var tip: Label = Label.new()
	tip.text = "轮休规则：留守未出击的连队战后自动消 %d 点疲劳；急救每消耗 1 药品可立即降 %d 点疲劳。新兵补员会按 UoC2 规则稀释老兵经验。" % [heal_amt, heal_amt]
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	tip.add_theme_font_size_override("font_size", 13)
	_content_box.add_child(tip)

	for u: Dictionary in state.active_roster():
		var uid: String = str(u["id"])
		var steps: Array = u.get("steps", [])
		var max_s: int = int(u.get("max_steps", 5))
		var fat: int = int(u.get("fatigue", 0))
		var row_p: PanelContainer = PanelContainer.new()
		row_p.add_theme_stylebox_override("panel", UiTheme.steel_sub_panel(12, 8))
		_content_box.add_child(row_p)
		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 12)
		row_p.add_child(hb)

		var nl: Label = Label.new()
		nl.text = "%s  |  兵力 %d/%d 步  |  老兵 Lv%d (%d XP)" % [str(u["name"]), steps.size(), max_s, int(u.get("veterancy", 0)), int(u.get("xp", 0))]
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(nl)

		var fl: Label = Label.new()
		fl.text = _fatigue_text(fat)
		fl.add_theme_color_override("font_color", _fatigue_color(fat))
		hb.add_child(fl)

		var br: Button = Button.new()
		br.text = "补员 +1步（4人力）"
		br.disabled = steps.size() >= max_s or state.get_resource("manpower") < 4
		br.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.reinforce_unit(state, uid, false)
			Sfx.play(&"ui_stamp_confirm")
			_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
			_refresh_all()
		)
		hb.add_child(br)

		var brm: Button = Button.new()
		var med_xp_tag: String = "免稀释" if state.facility_level("hospital") >= 2 else "减稀释"
		brm.text = "用药补员 +1步（4人力+1药·%s）" % med_xp_tag
		brm.disabled = steps.size() >= max_s or state.get_resource("manpower") < 4 or state.get_resource("medicine") < 1
		brm.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.reinforce_unit(state, uid, true)
			Sfx.play(&"ui_stamp_confirm")
			_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
			_refresh_all()
		)
		hb.add_child(brm)

		var bh: Button = Button.new()
		bh.text = "药品急救 -%d 疲劳（耗 1 药）" % heal_amt
		bh.disabled = fat <= 0 or state.get_resource("medicine") < 1
		bh.pressed.connect(func() -> void:
			var res: Dictionary = BaseManager.treat_fatigue(state, uid)
			Sfx.play(&"ui_click")
			_show_toast(str(res["msg"]), UiTheme.ARMY_GREEN if bool(res["ok"]) else UiTheme.ALERT_RED)
			_refresh_all()
		)
		hb.add_child(bh)


# =====================================================================
# 辅助格式化
# =====================================================================

func _fatigue_text(f: int) -> String:
	match f:
		0: return "精力充沛"
		1: return "轻度疲惫"
		2: return "疲惫（-1 AP）"
		_: return "力竭（-2 AP / 恢复-1）"


func _fatigue_color(f: int) -> Color:
	match f:
		0: return UiTheme.ARMY_GREEN
		1: return UiTheme.TEXT_LIGHT
		2: return UiTheme.BRONZE_GOLD
		_: return UiTheme.ALERT_RED


func _format_cost(cost: Dictionary) -> String:
	var cn: Dictionary = {"manpower": "人力", "grain": "粮食", "ammo": "弹药", "steel": "钢铁", "medicine": "药品", "prestige": "声望"}
	var parts: Array[String] = []
	for k: Variant in cost.keys():
		parts.append("%s %d" % [str(cn.get(str(k), str(k))), int(cost[k])])
	return " · ".join(parts)


func _item_cn_name(iid: String) -> String:
	var eq: Dictionary = BaseManager.equipment_data()
	var specs: Dictionary = eq.get("specialist_upgrades", {})
	if specs.has(iid):
		return str((specs[iid] as Dictionary).get("name", iid))
	var accs: Dictionary = eq.get("accessories", {})
	if accs.has(iid):
		return str((accs[iid] as Dictionary).get("name", iid))
	return iid


func _format_warehouse(wh: Dictionary) -> String:
	if wh.is_empty():
		return "空"
	var parts: Array[String] = []
	for k: Variant in wh.keys():
		parts.append("%s ×%d" % [_item_cn_name(str(k)), int(wh[k])])
	return "、".join(parts)
