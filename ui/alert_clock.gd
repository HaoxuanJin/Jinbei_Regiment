class_name AlertClock
extends Control
## 警戒时钟：环形刻度，阈值 4/8/12 处红色标记，中央显示数值。

var alert: int = 0
var shown: float = 0.0
var thresholds: Array[int] = [4, 8, 12]
var max_value: int = 16


func _ready() -> void:
	custom_minimum_size = Vector2(58, 58)


func set_alert(v: int) -> void:
	alert = v
	if alert > max_value - 2:
		max_value = alert + 4


func _process(delta: float) -> void:
	if absf(shown - float(alert)) > 0.01:
		shown = move_toward(shown, float(alert), delta * 6.0)
		queue_redraw()


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.5 - 3.0
	draw_circle(c, r + 2.0, Color(0.06, 0.05, 0.04, 0.95))
	draw_arc(c, r + 2.0, 0, TAU, 48, Color(0.55, 0.41, 0.24), 1.5, true)
	var n: int = max_value
	for i: int in n:
		var a0: float = -PI / 2.0 + TAU * float(i) / float(n) + 0.03
		var a1: float = -PI / 2.0 + TAU * float(i + 1) / float(n) - 0.03
		var filled: bool = float(i) < shown
		var col: Color = Color(0.25, 0.2, 0.16)
		if filled:
			var k: float = float(i) / float(maxi(1, n - 1))
			col = Color(0.95, 0.75, 0.3).lerp(Color(0.9, 0.15, 0.1), k)
		draw_arc(c, r - 4.0, a0, a1, 6, col, 6.0, true)
	for t: int in thresholds:
		var a: float = -PI / 2.0 + TAU * float(t) / float(n)
		var p0: Vector2 = c + Vector2(cos(a), sin(a)) * (r - 9.0)
		var p1: Vector2 = c + Vector2(cos(a), sin(a)) * (r + 2.0)
		draw_line(p0, p1, Color(1.0, 0.3, 0.2), 2.0, true)
	var f: Font = get_theme_default_font()
	var txt: String = str(alert)
	var fs: int = 20
	var ts: Vector2 = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
	draw_string(f, c + Vector2(-ts.x * 0.5, ts.y * 0.32), txt, HORIZONTAL_ALIGNMENT_CENTER, -1, fs, Color(1, 0.9, 0.7))
