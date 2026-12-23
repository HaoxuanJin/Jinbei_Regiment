class_name PipBadgeBar
extends Control
## M2.5 UoC2 圆点 + 立体高光圆角方形特种兵牌绘制控件。
## 实心圆点 ● = 活跃步兵；空心圆点 ○ = 压制步兵；
## 立体圆角方牌 ▣ = 活跃特种（M 机枪 / ● 迫击炮 / ⚔ 大刀 / E 工兵 / ^ 车辆装甲）；暗空框 □ = 压制特种。

const SPECIAL_SYMBOLS: Dictionary = {
	&"mg": "M",
	&"mortar": "●",
	&"sword": "⚔",
	&"eng": "E",
	&"armor": "^",
	&"vehicle": "^",
}

const SPECIAL_COLORS: Dictionary = {
	&"mg": Color(0.86, 0.62, 0.20),
	&"mortar": Color(0.82, 0.36, 0.22),
	&"sword": Color(0.84, 0.20, 0.18),
	&"eng": Color(0.32, 0.68, 0.44),
	&"armor": Color(0.56, 0.52, 0.40),
	&"vehicle": Color(0.52, 0.48, 0.38),
}

var steps: Array = []
var faction: StringName = &"player"
var pip_size: float = 15.0
var spacing: float = 4.0
var compact: bool = false


func set_steps(p_steps: Array, p_faction: StringName = &"player", p_size: float = 15.0) -> void:
	steps = p_steps
	faction = p_faction
	pip_size = p_size
	var count: int = maxi(1, steps.size())
	var w: float = float(count) * pip_size + float(maxi(0, count - 1)) * spacing + 4.0
	custom_minimum_size = Vector2(w, pip_size + 4.0)
	queue_redraw()


func _draw() -> void:
	if steps.is_empty():
		return
	var x: float = 2.0
	var cy: float = size.y * 0.5
	var f: Font = get_theme_default_font()
	var base_active: Color = Color(0.42, 0.72, 0.94) if faction == &"player" else Color(0.88, 0.36, 0.28)
	var base_border: Color = Color(0.85, 0.94, 1.0) if faction == &"player" else Color(1.0, 0.78, 0.70)
	for raw: Variant in steps:
		if not (raw is Dictionary):
			continue
		var s: Dictionary = raw
		var kind: StringName = StringName(str(s.get("kind", "inf")))
		var active: bool = StringName(str(s.get("state", "active"))) == &"active"
		if kind == &"inf":
			var r: float = pip_size * 0.44
			var c: Vector2 = Vector2(x + pip_size * 0.5, cy)
			draw_circle(c + Vector2(0, 1.2), r + 0.8, Color(0.02, 0.02, 0.02, 0.75))
			if active:
				draw_circle(c, r, base_active)
				draw_circle(c + Vector2(-r * 0.25, -r * 0.25), r * 0.32, Color(1, 1, 1, 0.38))
				draw_arc(c, r, 0, TAU, 18, base_border, 1.2, true)
			else:
				draw_circle(c, r, Color(0.10, 0.09, 0.08, 0.88))
				draw_arc(c, r, 0, TAU, 18, base_active.darkened(0.25), 1.8, true)
		else:
			# 立体圆角方形特种兵牌
			var rect: Rect2 = Rect2(x, cy - pip_size * 0.5, pip_size, pip_size)
			var col: Color = SPECIAL_COLORS.get(kind, base_active)
			var sym: String = str(SPECIAL_SYMBOLS.get(kind, "?"))
			# 底部投影
			draw_rect(Rect2(rect.position + Vector2(0, 1.5), rect.size), Color(0, 0, 0, 0.75), true)
			if active:
				var sb: StyleBoxFlat = StyleBoxFlat.new()
				sb.bg_color = col
				sb.border_color = col.lightened(0.45)
				sb.border_width_top = 2
				sb.border_width_left = 1
				sb.border_width_right = 1
				sb.border_width_bottom = 2
				sb.set_corner_radius_all(3)
				draw_style_box(sb, rect)
				# 顶部斜面高光条
				draw_rect(Rect2(rect.position + Vector2(2, 1.5), Vector2(rect.size.x - 4, 2.5)), Color(1, 1, 1, 0.35), true)
			else:
				var sb2: StyleBoxFlat = StyleBoxFlat.new()
				sb2.bg_color = Color(0.12, 0.11, 0.10, 0.9)
				sb2.border_color = col.darkened(0.35)
				sb2.set_border_width_all(1)
				sb2.set_corner_radius_all(3)
				draw_style_box(sb2, rect)
			var fs: int = maxi(10, int(pip_size * 0.72))
			var ts: Vector2 = f.get_string_size(sym, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
			var tc: Color = Color(1.0, 0.98, 0.92) if active else Color(0.52, 0.50, 0.46)
			draw_string(f, Vector2(rect.position.x + (rect.size.x - ts.x) * 0.5, cy + ts.y * 0.32), sym, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tc)
		x += pip_size + spacing
