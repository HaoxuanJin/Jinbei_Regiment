class_name PipBadgeBar
extends Control
## M2.7 UoC2 圆点 + 金属斜切微圆角方形特种兵牌绘制控件：
## - 普通步兵圆点：干净利落无刺眼高光/亮框（实心=活跃，空心=压制）
## - 特种兵牌：分层质感——战场（detailed_highlight=false）呈现柔和暗金属 + 1px 微圆角；
##   底部放大单位卡/预览卡（detailed_highlight=true）呈现完整双段拉丝金属斜切 + 2px 微圆角 + 0.8px 压印微影；
## - 符号向内收缩 25%（至少 2px），四周留白呼吸感足，绝不贴边。

const SPECIAL_COLORS: Dictionary = {
	&"mg": Color(0.78, 0.56, 0.18),
	&"mortar": Color(0.76, 0.34, 0.20),
	&"sword": Color(0.78, 0.20, 0.18),
	&"eng": Color(0.28, 0.60, 0.38),
	&"armor": Color(0.50, 0.47, 0.36),
	&"vehicle": Color(0.46, 0.43, 0.34),
}

var steps: Array = []
var faction: StringName = &"player"
var pip_size: float = 15.0
var spacing: float = 4.0
var compact: bool = false
var detailed_highlight: bool = false


func set_steps(p_steps: Array, p_faction: StringName = &"player", p_size: float = 15.0, p_detailed: bool = false) -> void:
	steps = p_steps
	faction = p_faction
	pip_size = p_size
	detailed_highlight = p_detailed
	var count: int = maxi(1, steps.size())
	var pad_x: float = 2.0 if pip_size <= 9.0 else 4.0
	var pad_y: float = 2.0 if pip_size <= 9.0 else 4.0
	var w: float = float(count) * pip_size + float(maxi(0, count - 1)) * spacing + pad_x
	custom_minimum_size = Vector2(w, pip_size + pad_y)
	queue_redraw()


func _draw() -> void:
	if steps.is_empty():
		return
	var x: float = 1.0 if pip_size <= 9.0 else 2.0
	var cy: float = size.y * 0.5
	var base_active: Color = Color(0.40, 0.68, 0.88) if faction == &"player" else Color(0.84, 0.34, 0.26)
	var use_detail: bool = detailed_highlight or pip_size >= 14.0
	var corner_r: int = 2 if use_detail else 1

	for raw: Variant in steps:
		if not (raw is Dictionary):
			continue
		var s: Dictionary = raw
		var kind: StringName = StringName(str(s.get("kind", "inf")))
		var active: bool = StringName(str(s.get("state", "active"))) == &"active"
		if kind == &"inf":
			# 普通步兵圆点：一律去除白色高光点与刺眼亮边框，保持干净利落
			var r: float = pip_size * 0.43
			var c: Vector2 = Vector2(x + pip_size * 0.5, cy)
			draw_circle(c + Vector2(0, 0.8), r + 0.4, Color(0.02, 0.02, 0.02, 0.52))
			if active:
				draw_circle(c, r, base_active)
			else:
				draw_circle(c, r, Color(0.09, 0.09, 0.09, 0.86))
				draw_arc(c, r - 0.5, 0.0, TAU, 16, base_active.darkened(0.22), maxf(1.2, pip_size * 0.14), true)
		else:
			# 金属斜切微圆角方形特种兵牌
			var rect: Rect2 = Rect2(x, cy - pip_size * 0.5, pip_size, pip_size)
			var col: Color = SPECIAL_COLORS.get(kind, base_active)
			draw_rect(Rect2(rect.position + Vector2(0, 1.0), rect.size), Color(0, 0, 0, 0.58), true)
			if active:
				# 底层深沉金属底色
				var base_col: Color = col.darkened(0.18 if use_detail else 0.26)
				var top_col: Color = col.lightened(0.18 if use_detail else 0.06)
				var sb: StyleBoxFlat = StyleBoxFlat.new()
				sb.bg_color = base_col
				sb.border_color = col.darkened(0.45)
				sb.set_border_width_all(1)
				sb.set_corner_radius_all(corner_r)
				draw_style_box(sb, rect)
				# 上半拉丝亮金属双段渐变面
				var half_h: float = maxf(2.0, (rect.size.y - 2.0) * 0.48)
				draw_rect(Rect2(rect.position.x + 1.0, rect.position.y + 1.0, rect.size.x - 2.0, half_h), top_col, true)
				# 上/左亮金属斜切高光线 + 下/右深色暗边线
				var hi_a: float = 0.46 if use_detail else 0.18
				var sh_a: float = 0.55 if use_detail else 0.35
				var p0: Vector2 = rect.position + Vector2(1.0, 1.0)
				var p1: Vector2 = rect.position + Vector2(rect.size.x - 1.0, 1.0)
				var p2: Vector2 = rect.position + Vector2(rect.size.x - 1.0, rect.size.y - 1.0)
				var p3: Vector2 = rect.position + Vector2(1.0, rect.size.y - 1.0)
				draw_line(p0, p1, Color(1.0, 0.98, 0.92, hi_a), 1.0)
				draw_line(p0, p3, Color(1.0, 0.98, 0.92, hi_a * 0.72), 1.0)
				draw_line(p3, p2, Color(0.03, 0.03, 0.03, sh_a), 1.0)
				draw_line(p1, p2, Color(0.03, 0.03, 0.03, sh_a * 0.85), 1.0)
				if use_detail:
					# 放大详情栏额外一道细微顶部拉丝金属反光带
					draw_line(p0 + Vector2(1.0, 1.0), p1 + Vector2(-1.0, 1.0), Color(1.0, 1.0, 0.96, 0.24), 1.0)
			else:
				var sb2: StyleBoxFlat = StyleBoxFlat.new()
				sb2.bg_color = Color(0.10, 0.10, 0.10, 0.90)
				sb2.border_color = col.darkened(0.42)
				sb2.set_border_width_all(1)
				sb2.set_corner_radius_all(corner_r)
				draw_style_box(sb2, rect)
			# 符号向内收缩 25%（至少 2px），留足四周呼吸感
			var inset: float = maxf(2.0, pip_size * 0.25)
			var sym_rect: Rect2 = rect.grow(-inset)
			if sym_rect.size.x >= 2.0 and sym_rect.size.y >= 2.0:
				var tc: Color = Color(0.98, 0.96, 0.90) if active else Color(0.48, 0.47, 0.44)
				if active:
					var sh_rect: Rect2 = Rect2(sym_rect.position + Vector2(0.0, 0.8), sym_rect.size)
					TacticalIcons.draw_special_symbol(self, sh_rect, kind, Color(0.02, 0.02, 0.02, 0.55))
				TacticalIcons.draw_special_symbol(self, sym_rect, kind, tc)
		x += pip_size + spacing
