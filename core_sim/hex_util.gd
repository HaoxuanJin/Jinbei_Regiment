class_name HexUtil
extends RefCounted
## 尖顶（pointy-top）六角格工具。存储用 axial Vector2i(q, r)；JSON 用 odd-r offset Vector2i(col, row)。

const SQRT3: float = 1.7320508075688772
const DIRECTIONS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
]
const DIRS: Array[Vector2i] = DIRECTIONS


static func neighbors(hex: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d: Vector2i in DIRECTIONS:
		out.append(hex + d)
	return out


static func distance(a: Vector2i, b: Vector2i) -> int:
	var dq: int = a.x - b.x
	var dr: int = a.y - b.y
	return (absi(dq) + absi(dq + dr) + absi(dr)) / 2


static func is_adjacent(a: Vector2i, b: Vector2i) -> bool:
	return distance(a, b) == 1


## odd-r offset (col,row) -> axial (q,r)
static func offset_to_axial(offset: Vector2i) -> Vector2i:
	var col: int = offset.x
	var row: int = offset.y
	var q: int = col - (row - (row & 1)) / 2
	return Vector2i(q, row)


## axial (q,r) -> odd-r offset (col,row)
static func axial_to_offset(hex: Vector2i) -> Vector2i:
	var q: int = hex.x
	var r: int = hex.y
	var col: int = q + (r - (r & 1)) / 2
	return Vector2i(col, r)


static func cube_round(fq: float, fr: float) -> Vector2i:
	var fs: float = -fq - fr
	var q: float = roundf(fq)
	var r: float = roundf(fr)
	var s: float = roundf(fs)
	var dq: float = absf(q - fq)
	var dr: float = absf(r - fr)
	var ds: float = absf(s - fs)
	if dq > dr and dq > ds:
		q = -r - s
	elif dr > ds:
		r = -q - s
	return Vector2i(int(q), int(r))


## 六角直线（含首尾）。nudge 用于边上平局时的偏移方向：+1 / -1。
static func line(a: Vector2i, b: Vector2i, nudge: float = 1.0) -> Array[Vector2i]:
	var n: int = distance(a, b)
	var out: Array[Vector2i] = []
	if n == 0:
		out.append(a)
		return out
	var eps: float = 1e-6 * nudge
	var aq: float = float(a.x) + eps
	var ar: float = float(a.y) + eps
	var bq: float = float(b.x) + eps
	var br: float = float(b.y) + eps
	# 立方坐标 s 方向配合 -2eps，保证 q+r+s=0 且偏向一侧
	for i: int in range(n + 1):
		var t: float = float(i) / float(n)
		out.append(cube_round(lerpf(aq, bq, t), lerpf(ar, br, t)))
	out[0] = a
	out[n] = b
	return out


## 两侧偏移的直线（用于视线平局判定：两条都不阻挡才算通）
static func line_both(a: Vector2i, b: Vector2i) -> Array:
	return [line(a, b, 1.0), line(a, b, -1.0)]


## 尖顶六角中心 -> 世界坐标（XZ 平面，y=0）
static func to_world(hex: Vector2i, size: float = 1.0) -> Vector3:
	var x: float = size * SQRT3 * (float(hex.x) + float(hex.y) / 2.0)
	var z: float = size * 1.5 * float(hex.y)
	return Vector3(x, 0.0, z)


static func from_world(pos: Vector3, size: float = 1.0) -> Vector2i:
	var fq: float = (SQRT3 / 3.0 * pos.x - 1.0 / 3.0 * pos.z) / size
	var fr: float = (2.0 / 3.0 * pos.z) / size
	return cube_round(fq, fr)


## 环形范围（含中心）
static func hexes_in_range(center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dq: int in range(-radius, radius + 1):
		for dr: int in range(maxi(-radius, -dq - radius), mini(radius, -dq + radius) + 1):
			out.append(center + Vector2i(dq, dr))
	return out


static func to_array(hex: Vector2i) -> Array:
	return [hex.x, hex.y]


static func from_array(a: Variant) -> Vector2i:
	if a is Vector2i:
		return a
	if a is Array and (a as Array).size() >= 2:
		var arr: Array = a
		return Vector2i(int(arr[0]), int(arr[1]))
	return Vector2i.ZERO


## 返回从 from 指向 to 的最近六角方向下标 (0..5，对应 DIRS)
static func direction_to(from: Vector2i, to: Vector2i) -> int:
	if from == to:
		return 0
	var dv: Vector3 = to_world(to) - to_world(from)
	var d2: Vector2 = Vector2(dv.x, dv.z).normalized()
	var best_i: int = 0
	var best_dot: float = -2.0
	for i: int in range(6):
		var wv: Vector3 = to_world(DIRS[i])
		var w2: Vector2 = Vector2(wv.x, wv.z).normalized()
		var dot: float = d2.dot(w2)
		if dot > best_dot:
			best_dot = dot
			best_i = i
	return best_i


## 两个六角方向之间的最小夹角步数 (0..3)
static func dir_diff(a: int, b: int) -> int:
	var d: int = posmod(a - b, 6)
	return mini(d, 6 - d)


## target 是否在 origin 朝向 facing 的正面 3 格扇形内（夹角 ≤ 1）
static func in_front_arc(origin: Vector2i, facing: int, target: Vector2i) -> bool:
	if origin == target:
		return true
	return dir_diff(facing, direction_to(origin, target)) <= 1


## 侧后弱点 Shift：正面 3 格扇形内 0，侧翼 +1，正背面 +2
static func flank_shift(defender_hex: Vector2i, defender_facing: int, attacker_hex: Vector2i) -> int:
	if defender_hex == attacker_hex:
		return 0
	var diff: int = dir_diff(defender_facing, direction_to(defender_hex, attacker_hex))
	if diff <= 1:
		return 0
	if diff == 2:
		return 1
	return 2
