class_name TacticalCursor
extends RefCounted
## M2.6 程序化 32×32 高清自定义战术鼠标光标：默认/移动/射击/白刃/警戒/工兵/被挡。

static var _cache: Dictionary = {}
static var _current: StringName = &""


static func apply(kind: StringName) -> void:
	if DisplayServer.get_name() == "headless" or _current == kind:
		return
	_current = kind
	var tex: ImageTexture = _get_tex(kind)
	var hotspot: Vector2 = Vector2(3, 3) if kind == &"default" else Vector2(16, 16)
	Input.set_custom_mouse_cursor(tex, Input.CURSOR_ARROW, hotspot)


static func _get_tex(kind: StringName) -> ImageTexture:
	if _cache.has(kind):
		return _cache[kind]
	var img: Image = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	match kind:
		&"move":
			_ring(img, 16, 16, 10, Color(0.32, 0.88, 0.45, 0.95))
			_line(img, 10, 16, 22, 16, Color(0.85, 1.0, 0.88))
			_line(img, 16, 10, 22, 16, Color(0.85, 1.0, 0.88))
			_line(img, 16, 22, 22, 16, Color(0.85, 1.0, 0.88))
		&"attack":
			_ring(img, 16, 16, 10, Color(0.95, 0.25, 0.18, 0.98))
			_line(img, 16, 2, 16, 11, Color(1.0, 0.45, 0.35))
			_line(img, 16, 21, 16, 30, Color(1.0, 0.45, 0.35))
			_line(img, 2, 16, 11, 16, Color(1.0, 0.45, 0.35))
			_line(img, 21, 16, 30, 16, Color(1.0, 0.45, 0.35))
			_dot(img, 16, 16, 2, Color(1.0, 0.95, 0.85))
		&"melee":
			_line(img, 6, 26, 26, 6, Color(1.0, 0.45, 0.18))
			_line(img, 26, 26, 6, 6, Color(1.0, 0.45, 0.18))
			_ring(img, 16, 16, 11, Color(0.95, 0.28, 0.15, 0.85))
		&"overwatch":
			_ring(img, 16, 16, 11, Color(0.96, 0.76, 0.28, 0.95))
			_dot(img, 16, 16, 3, Color(1.0, 0.92, 0.65))
		&"engineer":
			_ring(img, 16, 16, 10, Color(0.88, 0.68, 0.28, 0.95))
			_line(img, 9, 23, 22, 10, Color(1.0, 0.88, 0.52))
		&"blocked":
			_ring(img, 16, 16, 10, Color(0.60, 0.60, 0.62, 0.90))
			_line(img, 9, 9, 23, 23, Color(0.75, 0.30, 0.25))
		_:
			# 军用锐利箭标
			for y: int in range(3, 24):
				var span: int = mini(y - 3, 14)
				for x: int in range(3, 3 + span):
					var edge: bool = (x == 3 or x == 2 + span or y == 23)
					img.set_pixel(x, y, Color(0.12, 0.10, 0.08, 0.95) if edge else Color(0.92, 0.88, 0.78, 0.96))
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_cache[kind] = tex
	return tex


static func _ring(img: Image, cx: int, cy: int, rad: int, col: Color) -> void:
	for y: int in range(maxi(0, cy - rad - 2), mini(32, cy + rad + 3)):
		for x: int in range(maxi(0, cx - rad - 2), mini(32, cx + rad + 3)):
			var d: float = absf(Vector2(x - cx, y - cy).length() - float(rad))
			if d < 1.35:
				img.set_pixel(x, y, col)


static func _dot(img: Image, cx: int, cy: int, rad: int, col: Color) -> void:
	for y: int in range(maxi(0, cy - rad), mini(32, cy + rad + 1)):
		for x: int in range(maxi(0, cx - rad), mini(32, cx + rad + 1)):
			if Vector2(x - cx, y - cy).length() <= float(rad):
				img.set_pixel(x, y, col)


static func _line(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	var steps: int = maxi(absi(x1 - x0), absi(y1 - y0))
	for i: int in steps + 1:
		var t: float = float(i) / float(maxi(1, steps))
		var px: int = clampi(roundi(lerpf(float(x0), float(x1), t)), 0, 31)
		var py: int = clampi(roundi(lerpf(float(y0), float(y1), t)), 0, 31)
		img.set_pixel(px, py, col)
		if px + 1 < 32:
			img.set_pixel(px + 1, py, col)
