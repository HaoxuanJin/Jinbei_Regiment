class_name TacticalIcons
extends RefCounted
## M2.6 纯 2D 矢量图标绘制器：零依赖系统 Emoji 字体，彻底消除 ⚔ 缺字红叉方块。

## 绘制特种兵牌符号（用于 PipBadgeBar、单位卡、战报）
static func draw_special_symbol(ci: CanvasItem, rect: Rect2, kind: StringName, col: Color) -> void:
	var c: Vector2 = rect.get_center()
	var s: float = minf(rect.size.x, rect.size.y) * 0.45
	var sw: float = maxf(1.0, s * 0.34)
	match kind:
		&"mg":
			# 锐利矢量 M
			var pts: PackedVector2Array = PackedVector2Array([
				Vector2(c.x - s * 0.9, c.y + s * 0.85),
				Vector2(c.x - s * 0.9, c.y - s * 0.85),
				Vector2(c.x, c.y + s * 0.15),
				Vector2(c.x + s * 0.9, c.y - s * 0.85),
				Vector2(c.x + s * 0.9, c.y + s * 0.85),
			])
			ci.draw_polyline(pts, col, sw, true)
		&"mortar":
			# 实心炮弹圆点
			ci.draw_circle(c, maxf(1.2, s * 0.68), col)
		&"sword":
			# 交叉双大刀（纯矢量，绝不缺字！）
			ci.draw_line(c + Vector2(-s * 0.9, s * 0.85), c + Vector2(s * 0.9, -s * 0.92), col, sw, true)
			ci.draw_line(c + Vector2(s * 0.9, s * 0.85), c + Vector2(-s * 0.9, -s * 0.92), col, sw, true)
			# 刀锷横挡
			ci.draw_line(c + Vector2(-s * 0.65, s * 0.25), c + Vector2(-s * 0.20, s * 0.70), col, maxf(0.9, sw * 0.85), true)
			ci.draw_line(c + Vector2(s * 0.65, s * 0.25), c + Vector2(s * 0.20, s * 0.70), col, maxf(0.9, sw * 0.85), true)
		&"eng":
			# 锐利矢量 E（工兵）
			ci.draw_line(c + Vector2(-s * 0.75, -s * 0.85), c + Vector2(-s * 0.75, s * 0.85), col, sw, true)
			ci.draw_line(c + Vector2(-s * 0.75, -s * 0.85), c + Vector2(s * 0.80, -s * 0.85), col, sw, true)
			ci.draw_line(c + Vector2(-s * 0.75, 0.0), c + Vector2(s * 0.55, 0.0), col, sw, true)
			ci.draw_line(c + Vector2(-s * 0.75, s * 0.85), c + Vector2(s * 0.80, s * 0.85), col, sw, true)
		&"at":
			# 破甲穿刺双箭（AT 反坦克组）
			ci.draw_line(c + Vector2(0, s * 0.90), c + Vector2(0, -s * 0.85), col, sw, true)
			ci.draw_line(c + Vector2(-s * 0.75, -s * 0.15), c + Vector2(0, -s * 0.85), col, sw, true)
			ci.draw_line(c + Vector2(s * 0.75, -s * 0.15), c + Vector2(0, -s * 0.85), col, sw, true)
			ci.draw_line(c + Vector2(-s * 0.70, s * 0.45), c + Vector2(s * 0.70, s * 0.45), col, maxf(0.9, sw * 0.85), true)
		&"armor", &"vehicle":
			# 装甲/车队向上人字徽 ^
			var pts2: PackedVector2Array = PackedVector2Array([
				Vector2(c.x - s * 0.9, c.y + s * 0.45),
				Vector2(c.x, c.y - s * 0.65),
				Vector2(c.x + s * 0.9, c.y + s * 0.45),
			])
			ci.draw_polyline(pts2, col, maxf(1.1, sw * 1.1), true)
		_:
			ci.draw_circle(c, maxf(1.1, s * 0.55), col)


## 绘制技能/工具按钮的纯 2D 矢量图标
static func draw_order_icon(ci: CanvasItem, rect: Rect2, order_id: StringName, col: Color) -> void:
	var c: Vector2 = rect.get_center()
	var r: float = minf(rect.size.x, rect.size.y) * 0.38
	var w: float = maxf(1.8, r * 0.18)
	match order_id:
		&"move":
			# 战术前进箭头
			ci.draw_line(c + Vector2(-r, r * 0.4), c + Vector2(r * 0.7, -r * 0.4), col, w * 1.2, true)
			var head: PackedVector2Array = PackedVector2Array([
				c + Vector2(r * 0.95, -r * 0.52),
				c + Vector2(r * 0.20, -r * 0.65),
				c + Vector2(r * 0.50, r * 0.05),
			])
			ci.draw_colored_polygon(head, col)
			ci.draw_arc(c + Vector2(-r * 0.55, r * 0.55), r * 0.25, 0, TAU, 12, col, w * 0.9, true)
		&"feint":
			# 双虚线牵制箭
			ci.draw_line(c + Vector2(-r * 0.85, -r * 0.35), c + Vector2(r * 0.75, -r * 0.35), col, w, true)
			ci.draw_line(c + Vector2(-r * 0.85, r * 0.35), c + Vector2(r * 0.75, r * 0.35), col, w, true)
			ci.draw_line(c + Vector2(r * 0.35, -r * 0.7), c + Vector2(r * 0.8, -r * 0.35), col, w, true)
			ci.draw_line(c + Vector2(r * 0.35, r * 0.7), c + Vector2(r * 0.8, r * 0.35), col, w, true)
		&"volley":
			# 精准十字准星
			ci.draw_arc(c, r * 0.78, 0, TAU, 24, col, w, true)
			ci.draw_line(c + Vector2(-r * 1.05, 0), c + Vector2(-r * 0.32, 0), col, w, true)
			ci.draw_line(c + Vector2(r * 0.32, 0), c + Vector2(r * 1.05, 0), col, w, true)
			ci.draw_line(c + Vector2(0, -r * 1.05), c + Vector2(0, -r * 0.32), col, w, true)
			ci.draw_line(c + Vector2(0, r * 0.32), c + Vector2(0, r * 1.05), col, w, true)
			ci.draw_circle(c, r * 0.16, col)
		&"mg_suppress":
			# 三发机枪弹道线
			for dy: float in [-0.55, 0.0, 0.55]:
				ci.draw_line(c + Vector2(-r * 0.9, r * dy), c + Vector2(r * 0.55, r * dy), col, w * 1.1, true)
				ci.draw_circle(c + Vector2(r * 0.85, r * dy), r * 0.14, col)
		&"grenadier":
			# 迫击炮抛物线弧 + 落点爆炸星
			var arc_pts: PackedVector2Array = PackedVector2Array()
			for i: int in 10:
				var t: float = float(i) / 9.0
				var x: float = lerpf(-r * 0.9, r * 0.75, t)
				var y: float = lerpf(r * 0.65, r * 0.55, t) - 4.0 * r * 0.95 * t * (1.0 - t)
				arc_pts.append(c + Vector2(x, y))
			ci.draw_polyline(arc_pts, col, w, true)
			ci.draw_circle(c + Vector2(r * 0.78, r * 0.55), r * 0.24, col)
		&"ambush":
			# 伏击鹰眼 + 匕首芒
			ci.draw_arc(c, r * 0.72, deg_to_rad(200), deg_to_rad(340), 14, col, w, true)
			ci.draw_arc(c, r * 0.72, deg_to_rad(20), deg_to_rad(160), 14, col, w, true)
			ci.draw_circle(c, r * 0.26, col)
		&"melee":
			draw_special_symbol(ci, Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0)), &"sword", col)
		&"overwatch":
			# 警戒盾牌 + 居中瞳孔
			var sh: PackedVector2Array = PackedVector2Array([
				c + Vector2(0, -r * 0.95),
				c + Vector2(r * 0.85, -r * 0.55),
				c + Vector2(r * 0.68, r * 0.45),
				c + Vector2(0, r * 0.98),
				c + Vector2(-r * 0.68, r * 0.45),
				c + Vector2(-r * 0.85, -r * 0.55),
				c + Vector2(0, -r * 0.95),
			])
			ci.draw_polyline(sh, col, w, true)
			ci.draw_circle(c, r * 0.24, col)
		&"entrench":
			# 散兵坑沙袋垛
			for row: int in 2:
				var y: float = c.y + (0.35 - float(row) * 0.48) * r
				var cnt: int = 3 - row
				for j: int in cnt:
					var x: float = c.x + (float(j) - float(cnt - 1) * 0.5) * r * 0.65
					ci.draw_rect(Rect2(x - r * 0.26, y - r * 0.16, r * 0.52, r * 0.32), col, false, w * 0.9)
		&"sabotage_road":
			# 工兵十字镐 + 爆破裂纹
			ci.draw_line(c + Vector2(-r * 0.75, r * 0.85), c + Vector2(r * 0.55, -r * 0.55), col, w * 1.15, true)
			ci.draw_arc(c + Vector2(r * 0.2, -r * 0.2), r * 0.72, deg_to_rad(-130), deg_to_rad(-10), 12, col, w * 1.2, true)
		&"place_mine":
			# 土造地雷：雷体圆盘 + 压发触角 + 警戒外环
			ci.draw_circle(c + Vector2(0, r * 0.10), r * 0.50, col)
			ci.draw_arc(c + Vector2(0, r * 0.10), r * 0.84, 0, TAU, 20, col, w * 0.85, true)
			for ang_deg: float in [-135.0, -90.0, -45.0, 0.0, 180.0]:
				var ang: float = deg_to_rad(ang_deg)
				var dir: Vector2 = Vector2(cos(ang), sin(ang))
				ci.draw_line(c + Vector2(0, r * 0.10) + dir * r * 0.48, c + Vector2(0, r * 0.10) + dir * r * 0.96, col, w * 1.05, true)
		&"drag_attach", &"drag_release":
			# 牵引挂钩 + 炮轮
			ci.draw_arc(c + Vector2(-r * 0.35, r * 0.2), r * 0.48, 0, TAU, 16, col, w, true)
			ci.draw_line(c + Vector2(r * 0.1, r * 0.1), c + Vector2(r * 0.9, -r * 0.35), col, w * 1.2, true)
			ci.draw_circle(c + Vector2(-r * 0.35, r * 0.2), r * 0.14, col)
		&"extract":
			# 撤离旗帜 + 箭头
			ci.draw_line(c + Vector2(-r * 0.6, r * 0.85), c + Vector2(-r * 0.6, -r * 0.85), col, w, true)
			var flag: PackedVector2Array = PackedVector2Array([
				c + Vector2(-r * 0.6, -r * 0.85),
				c + Vector2(r * 0.7, -r * 0.45),
				c + Vector2(-r * 0.6, -r * 0.05),
			])
			ci.draw_colored_polygon(flag, col)
		&"hold":
			# 休整双竖条
			ci.draw_rect(Rect2(c.x - r * 0.52, c.y - r * 0.65, r * 0.32, r * 1.3), col, true)
			ci.draw_rect(Rect2(c.x + r * 0.20, c.y - r * 0.65, r * 0.32, r * 1.3), col, true)
		&"undo":
			ci.draw_arc(c + Vector2(0, r * 0.15), r * 0.62, deg_to_rad(200), deg_to_rad(390), 16, col, w, true)
			var ah: PackedVector2Array = PackedVector2Array([
				c + Vector2(-r * 0.88, -r * 0.1),
				c + Vector2(-r * 0.35, -r * 0.45),
				c + Vector2(-r * 0.38, r * 0.18),
			])
			ci.draw_colored_polygon(ah, col)
		_:
			ci.draw_circle(c, r * 0.45, col)


## 敌军单位矢量军徽（用于无肖像的敌军卡片/攻守预览）
static func draw_enemy_emblem(ci: CanvasItem, rect: Rect2, template: StringName) -> void:
	var c: Vector2 = rect.get_center()
	var r: float = minf(rect.size.x, rect.size.y) * 0.42
	ci.draw_rect(rect, Color(0.22, 0.10, 0.09, 0.95), true)
	ci.draw_rect(rect, UiTheme.ALERT_RED, false, 2.0)
	var col: Color = Color(0.95, 0.82, 0.72)
	match template:
		&"jp_blockhouse":
			ci.draw_rect(Rect2(c.x - r * 0.55, c.y - r * 0.3, r * 1.1, r * 0.9), col, false, 2.2)
			ci.draw_rect(Rect2(c.x - r * 0.35, c.y - r * 0.72, r * 0.7, r * 0.42), col, false, 2.0)
		&"jp_truck_gun", &"jp_truck_supply", &"jp_sidecar":
			draw_special_symbol(ci, Rect2(c - Vector2(r, r), Vector2(r * 2, r * 2)), &"armor", col)
		_:
			draw_order_icon(ci, Rect2(c - Vector2(r, r), Vector2(r * 2, r * 2)), &"volley", col)
