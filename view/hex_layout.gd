class_name HexLayout
extends RefCounted
## 表现层六角坐标工具（pointy-top，axial Vector2i(q, r)，XZ 平面）。
## 与 sim 的 HexUtil.to_world 使用相同公式；表现层内部统一用它渲染与拾取。

const SQRT3: float = 1.7320508075688772
const SIZE: float = 1.0

const DIRECTIONS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
]


static func axial_to_world(h: Vector2i, y: float = 0.0) -> Vector3:
	var x: float = SIZE * SQRT3 * (float(h.x) + float(h.y) * 0.5)
	var z: float = SIZE * 1.5 * float(h.y)
	return Vector3(x, y, z)


static func world_to_axial(p: Vector3) -> Vector2i:
	var qf: float = (SQRT3 / 3.0 * p.x - 1.0 / 3.0 * p.z) / SIZE
	var rf: float = (2.0 / 3.0 * p.z) / SIZE
	return cube_round(qf, rf)


static func cube_round(qf: float, rf: float) -> Vector2i:
	var sf: float = -qf - rf
	var q: float = roundf(qf)
	var r: float = roundf(rf)
	var s: float = roundf(sf)
	var dq: float = absf(q - qf)
	var dr: float = absf(r - rf)
	var ds: float = absf(s - sf)
	if dq > dr and dq > ds:
		q = -r - s
	elif dr > ds:
		r = -q - s
	return Vector2i(int(q), int(r))


@warning_ignore("integer_division")
static func offset_to_axial(col: int, row: int) -> Vector2i:
	return Vector2i(col - (row - (row & 1)) / 2, row)


@warning_ignore("integer_division")
static func axial_to_offset(h: Vector2i) -> Vector2i:
	return Vector2i(h.x + (h.y - (h.y & 1)) / 2, h.y)


## 第 i 个角（0..5），pointy-top：角度 60*i - 30 度。
static func corner(i: int, radius: float) -> Vector3:
	var a: float = deg_to_rad(60.0 * float(i) - 30.0)
	return Vector3(radius * cos(a), 0.0, radius * sin(a))


## 第 i 条边（corner i -> corner i+1）的中点方向，单位向量。
static func edge_dir(i: int) -> Vector3:
	var a: float = deg_to_rad(60.0 * float(i))
	return Vector3(cos(a), 0.0, sin(a))


static func neighbors(h: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d: Vector2i in DIRECTIONS:
		out.append(h + d)
	return out


static func distance(a: Vector2i, b: Vector2i) -> int:
	var d: Vector2i = a - b
	return (absi(d.x) + absi(d.y) + absi(d.x + d.y)) / 2


static func hex_hash(h: Vector2i) -> int:
	return absi(h.x * 73856093 ^ h.y * 19349663) % 1000003
