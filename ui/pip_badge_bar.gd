class_name PipBadgeBar
extends Control
## M2.9 UoC2 圆点 + 金属斜切微圆角方形特种兵牌绘制控件：
## - 支持动态多排网格排版（max_per_row = -1 时自动按步数分排：≤4 单排、5-6 为 3/排、7-12 为 4/排、13+ 为 5/排）；
## - 支持战斗预测叠加渲染（preview="suppressed" 显示压制暗牌；preview="killed" 保留原兵牌压暗并叠加醒目白色粗叉号 ✕）；
## - 符号向内收缩 25%（至少 2px），四周留白呼吸感足，绝不贴边。

const SPECIAL_COLORS: Dictionary = {
	&"mg": Color(0.78, 0.56, 0.18),
	&"mortar": Color(0.76, 0.34, 0.20),
	&"sword": Color(0.78, 0.20, 0.18),
	&"eng": Color(0.28, 0.60, 0.38),
	&"at": Color(0.20, 0.44, 0.74),
	&"armor": Color(0.50, 0.47, 0.36),
	&"vehicle": Color(0.46, 0.43, 0.34),
}

var steps: Array = []
var faction: StringName = &"player"
var pip_size: float = 15.0
var spacing: float = 4.0
var row_spacing: float = 3.0
var compact: bool = false
var detailed_highlight: bool = false
var max_per_row: int = 0   # 0 = 单排；-1 = 自动多排（UoC2 网格）；>0 = 固定每排上限
var center_rows: bool = true


static func auto_columns_for(count: int) -> int:
	if count <= 4:
		return maxi(1, count)
	if count <= 6:
		return 3
	if count <= 12:
		return 4
	return 5


## 严格按 UnitState 右向左消耗顺序生成战后预测兵牌数组（供 UoC2 图形化战果预览使用）
static func build_predicted_steps(src_steps: Array, kills: int, supps: int) -> Array:
	var out: Array = []
	for raw: Variant in src_steps:
		if raw is Dictionary:
			out.append((raw as Dictionary).duplicate())
	var n: int = out.size()
	var k: int = clampi(kills, 0, n)
	# 1) 最右侧 k 步标记为预计阵亡（原位压暗 + 白色 ✕）
	for i: int in range(n - k, n):
		out[i]["preview"] = &"killed"
	# 2) 剩余槽位从右向左压制最多 supps 个活跃步
	var s_left: int = maxi(0, supps)
	for j: int in range(n - k - 1, -1, -1):
		if s_left <= 0:
			break
		if StringName(out[j].get("state", &"active")) == &"active":
			out[j]["state"] = &"suppressed"
			out[j]["preview"] = &"suppressed"
			s_left -= 1
	return out


func effective_columns() -> int:
	var count: int = maxi(1, steps.size())
	if max_per_row < 0:
		return auto_columns_for(count)
	if max_per_row > 0:
		return mini(count, max_per_row)
	return count


func row_count() -> int:
	var count: int = maxi(1, steps.size())
	var cols: int = effective_columns()
	return ceili(float(count) / float(maxi(1, cols)))


func set_steps(p_steps: Array, p_faction: StringName = &"player", p_size: float = 15.0, p_detailed: bool = false, p_max_per_row: int = 0) -> void:
	steps = p_steps
	faction = p_faction
	pip_size = p_size
	detailed_highlight = p_detailed
	max_per_row = p_max_per_row
	var count: int = maxi(1, steps.size())
	var cols: int = effective_columns()
	var rows: int = ceili(float(count) / float(maxi(1, cols)))
	var pad_x: float = 2.0 if pip_size <= 9.0 else 4.0
	var pad_y: float = 2.0 if pip_size <= 9.0 else 4.0
	var w: float = float(cols) * pip_size + float(maxi(0, cols - 1)) * spacing + pad_x
	var h: float = float(rows) * pip_size + float(maxi(0, rows - 1)) * row_spacing + pad_y
	custom_minimum_size = Vector2(w, h)
	queue_redraw()


func _draw() -> void:
	if steps.is_empty():
		return
	var cols: int = effective_columns()
	var rows: int = ceili(float(steps.size()) / float(maxi(1, cols)))
	var pad_x: float = 1.0 if pip_size <= 9.0 else 2.0
	var total_h: float = float(rows) * pip_size + float(maxi(0, rows - 1)) * row_spacing
	var start_y: float = maxf(1.0, (size.y - total_h) * 0.5)
	var base_active: Color = Color(0.40, 0.68, 0.88) if faction == &"player" else Color(0.84, 0.34, 0.26)
	var use_detail: bool = detailed_highlight or pip_size >= 14.0
	var corner_r: int = 2 if use_detail else 1

	for idx: int in range(steps.size()):
		var raw: Variant = steps[idx]
		if not (raw is Dictionary):
			continue
		var s: Dictionary = raw
		var row_i: int = idx / cols
		var col_i: int = idx % cols
		var items_in_row: int = mini(cols, steps.size() - row_i * cols)
		var row_w: float = float(items_in_row) * pip_size + float(maxi(0, items_in_row - 1)) * spacing
		var row_x0: float = (size.x - row_w) * 0.5 if center_rows else pad_x
		var x: float = row_x0 + float(col_i) * (pip_size + spacing)
		var y: float = start_y + float(row_i) * (pip_size + row_spacing)
		var cy: float = y + pip_size * 0.5

		var kind: StringName = StringName(str(s.get("kind", "inf")))
		var preview_tag: StringName = StringName(str(s.get("preview", "")))
		var is_killed: bool = (preview_tag == &"killed")
		var active: bool = (StringName(str(s.get("state", "active"))) == &"active") and not is_killed
		var rect: Rect2 = Rect2(x, y, pip_size, pip_size)

		if kind == &"inf":
			var r: float = pip_size * 0.44
			var c: Vector2 = Vector2(x + pip_size * 0.5, cy)
			var ring_w: float = 1.8 if use_detail else 1.4
			draw_circle(c + Vector2(0, 0.9), r + 0.5, Color(0.02, 0.02, 0.02, 0.62))
			if active:
				var base_col: Color = base_active.darkened(0.20 if use_detail else 0.24)
				var top_col: Color = base_active.lightened(0.18 if use_detail else 0.10)
				draw_circle(c, r, base_col)
				var inner_r: float = maxf(1.2, r - ring_w * 0.65)
				var pts: PackedVector2Array = PackedVector2Array()
				var segs: int = 14
				for si: int in segs + 1:
					var ang: float = lerpf(PI, TAU, float(si) / float(segs))
					pts.append(c + Vector2(cos(ang), sin(ang)) * inner_r)
				draw_colored_polygon(pts, top_col)
				draw_arc(c, r - ring_w * 0.35, 0.0, TAU, 24, base_active.darkened(0.48), ring_w, true)
				var hi_a: float = 0.62 if use_detail else 0.28
				var sh_a: float = 0.58 if use_detail else 0.38
				draw_arc(c, r - ring_w * 0.55, PI * 1.06, PI * 1.94, 16, Color(0.96, 0.98, 1.0, hi_a), 1.15 if use_detail else 0.9, true)
				draw_arc(c, r - ring_w * 0.55, PI * 0.08, PI * 0.92, 16, Color(0.02, 0.03, 0.04, sh_a), 1.15 if use_detail else 0.9, true)
				if use_detail:
					draw_arc(c, r * 0.62, PI * 1.18, PI * 1.82, 12, Color(1.0, 1.0, 0.98, 0.26), 1.1, true)
			else:
				# 压制暗牌或预计阵亡底牌
				var dim_fill: Color = Color(0.14, 0.09, 0.09, 0.92) if is_killed else Color(0.08, 0.09, 0.10, 0.92)
				var dim_ring: Color = base_active.darkened(0.38) if is_killed else base_active.darkened(0.16)
				draw_circle(c, r, dim_fill)
				draw_arc(c, r - ring_w * 0.4, 0.0, TAU, 22, dim_ring, ring_w, true)
				if use_detail and not is_killed:
					draw_arc(c, r - ring_w * 0.6, PI * 1.12, PI * 1.88, 12, Color(0.92, 0.95, 1.0, 0.22), 0.9, true)
		else:
			var col: Color = SPECIAL_COLORS.get(kind, base_active)
			draw_rect(Rect2(rect.position + Vector2(0, 1.0), rect.size), Color(0, 0, 0, 0.60), true)
			if active:
				var base_col2: Color = col.darkened(0.18 if use_detail else 0.24)
				var top_col2: Color = col.lightened(0.18 if use_detail else 0.08)
				var sb: StyleBoxFlat = StyleBoxFlat.new()
				sb.bg_color = base_col2
				sb.border_color = col.darkened(0.45)
				sb.set_border_width_all(1)
				sb.set_corner_radius_all(corner_r)
				draw_style_box(sb, rect)
				var half_h: float = maxf(2.0, (rect.size.y - 2.0) * 0.48)
				draw_rect(Rect2(rect.position.x + 1.0, rect.position.y + 1.0, rect.size.x - 2.0, half_h), top_col2, true)
				var hi_a2: float = 0.46 if use_detail else 0.22
				var sh_a2: float = 0.55 if use_detail else 0.36
				var p0: Vector2 = rect.position + Vector2(1.0, 1.0)
				var p1: Vector2 = rect.position + Vector2(rect.size.x - 1.0, 1.0)
				var p2: Vector2 = rect.position + Vector2(rect.size.x - 1.0, rect.size.y - 1.0)
				var p3: Vector2 = rect.position + Vector2(1.0, rect.size.y - 1.0)
				draw_line(p0, p1, Color(1.0, 0.98, 0.92, hi_a2), 1.0)
				draw_line(p0, p3, Color(1.0, 0.98, 0.92, hi_a2 * 0.72), 1.0)
				draw_line(p3, p2, Color(0.03, 0.03, 0.03, sh_a2), 1.0)
				draw_line(p1, p2, Color(0.03, 0.03, 0.03, sh_a2 * 0.85), 1.0)
				if use_detail:
					draw_line(p0 + Vector2(1.0, 1.0), p1 + Vector2(-1.0, 1.0), Color(1.0, 1.0, 0.96, 0.24), 1.0)
			else:
				var sb2: StyleBoxFlat = StyleBoxFlat.new()
				sb2.bg_color = Color(0.14, 0.09, 0.09, 0.92) if is_killed else Color(0.10, 0.10, 0.10, 0.92)
				sb2.border_color = col.darkened(0.46)
				sb2.set_border_width_all(1)
				sb2.set_corner_radius_all(corner_r)
				draw_style_box(sb2, rect)
			var inset: float = maxf(2.0, pip_size * 0.25)
			var sym_rect: Rect2 = rect.grow(-inset)
			if sym_rect.size.x >= 2.0 and sym_rect.size.y >= 2.0:
				var tc: Color = Color(0.98, 0.96, 0.90) if active else Color(0.44, 0.43, 0.40, 0.75 if is_killed else 1.0)
				if active:
					var sh_rect: Rect2 = Rect2(sym_rect.position + Vector2(0.0, 0.8), sym_rect.size)
					TacticalIcons.draw_special_symbol(self, sh_rect, kind, Color(0.02, 0.02, 0.02, 0.55))
				TacticalIcons.draw_special_symbol(self, sym_rect, kind, tc)

		if is_killed or preview_tag == &"suppressed":
			# M4.5 UoC2 视觉语义：预计阵亡/打散 = 醒目红色 ✕；预计压制 = 醒目白色 ✕（均带暗底描边保证清晰）
			var pad_c: float = maxf(1.8, pip_size * 0.16)
			var a0: Vector2 = rect.position + Vector2(pad_c, pad_c)
			var a1: Vector2 = rect.position + Vector2(pip_size - pad_c, pip_size - pad_c)
			var b0: Vector2 = rect.position + Vector2(pip_size - pad_c, pad_c)
			var b1: Vector2 = rect.position + Vector2(pad_c, pip_size - pad_c)
			var w_bg: float = maxf(3.0, pip_size * 0.22)
			var w_fg: float = maxf(1.8, pip_size * 0.13)
			var fg_col: Color = Color(0.98, 0.24, 0.20, 0.98) if is_killed else Color(0.98, 0.98, 0.98, 0.95)
			draw_line(a0, a1, Color(0.04, 0.02, 0.02, 0.92), w_bg, true)
			draw_line(b0, b1, Color(0.04, 0.02, 0.02, 0.92), w_bg, true)
			draw_line(a0, a1, fg_col, w_fg, true)
			draw_line(b0, b1, fg_col, w_fg, true)
