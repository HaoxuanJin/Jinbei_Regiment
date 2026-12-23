class_name SfxSynth
extends RefCounted
## 程序化音效合成（content）。全部返回单声道 PackedFloat32Array（RATE Hz，范围约 -1..1）。
## 只用数学合成，不依赖任何外部音频素材；噪声用固定种子，保证每次生成完全一致。

const RATE: int = 22050
const TAU_F: float = TAU


static func _len(seconds: float) -> int:
	return int(seconds * RATE)


static func _buf(seconds: float) -> PackedFloat32Array:
	var b: PackedFloat32Array = PackedFloat32Array()
	b.resize(_len(seconds))
	b.fill(0.0)
	return b


static func _lp_coef(fc: float) -> float:
	return 1.0 - exp(-TAU_F * fc / float(RATE))


## 归一化到给定峰值
static func normalize(b: PackedFloat32Array, peak: float = 0.89) -> PackedFloat32Array:
	var m: float = 0.0
	for i: int in range(b.size()):
		m = maxf(m, absf(b[i]))
	if m > 0.0:
		var k: float = peak / m
		for i: int in range(b.size()):
			b[i] *= k
	return b


## 简单回声（山谷回响）
static func add_echo(b: PackedFloat32Array, delay_s: float, gain: float) -> void:
	var d: int = _len(delay_s)
	for i: int in range(b.size() - 1, d - 1, -1):
		b[i] += b[i - d] * gain


## 两端淡入淡出防爆音
static func fade_edges(b: PackedFloat32Array, fade_s: float = 0.004) -> void:
	var n: int = mini(_len(fade_s), b.size() / 2)
	for i: int in range(n):
		var k: float = float(i) / float(maxi(n, 1))
		b[i] *= k
		b[b.size() - 1 - i] *= k


## —— 枪声 ——

## 在 b 的 start 处叠加一发枪声。scale 控制音量，tone 控制明亮度(0.6..1.4)。
static func _shot(b: PackedFloat32Array, start: int, rng: RandomNumberGenerator, scale: float,
		tone: float, crack_tau: float, body_tau: float, tail_tau: float) -> void:
	var n: int = mini(b.size() - start, _len(tail_tau * 6.0 + 0.05))
	var lp_body: float = 0.0
	var lp_tail: float = 0.0
	var prev_x: float = 0.0
	var a_body: float = _lp_coef(1400.0 * tone)
	var a_tail: float = _lp_coef(520.0 * tone)
	var phase: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / RATE
		var x: float = rng.randf() * 2.0 - 1.0
		# 高通的"啪"
		var hp: float = x - prev_x
		prev_x = x
		var crack: float = hp * exp(-t / crack_tau) * 0.9
		lp_body += a_body * (x - lp_body)
		var body: float = lp_body * exp(-t / body_tau) * 2.2
		lp_tail += a_tail * (x - lp_tail)
		var tail: float = lp_tail * exp(-t / tail_tau) * 1.1
		var f: float = lerpf(130.0, 55.0, minf(t / 0.05, 1.0)) * tone
		phase += TAU_F * f / RATE
		var thump: float = sin(phase) * exp(-t / 0.035) * 0.7
		b[start + i] += (crack + body + tail + thump) * scale


static func rifle() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1101
	var b: PackedFloat32Array = _buf(0.9)
	_shot(b, 0, rng, 1.0, 1.0, 0.010, 0.050, 0.16)
	add_echo(b, 0.13, 0.22)
	add_echo(b, 0.29, 0.10)
	fade_edges(b, 0.002)
	return normalize(b)


static func mg_burst() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1201
	var shots: int = 7
	var interval: float = 0.105
	var b: PackedFloat32Array = _buf(interval * shots + 0.9)
	for s: int in range(shots):
		var jitter: int = rng.randi_range(-60, 60)
		var start: int = maxi(0, _len(interval * s) + jitter)
		var sc: float = rng.randf_range(0.8, 1.0)
		var tone: float = rng.randf_range(0.92, 1.08)
		_shot(b, start, rng, sc, tone, 0.007, 0.032, 0.11)
	add_echo(b, 0.15, 0.18)
	add_echo(b, 0.33, 0.08)
	fade_edges(b, 0.002)
	return normalize(b)


## —— 爆炸 ——

static func _boom(seconds: float, seed_v: int, rumble_fc: float, boom_tau: float, debris: int) -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var b: PackedFloat32Array = _buf(seconds)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var prev_x: float = 0.0
	var phase: float = 0.0
	for i: int in range(b.size()):
		var t: float = float(i) / RATE
		var x: float = rng.randf() * 2.0 - 1.0
		var hp: float = x - prev_x
		prev_x = x
		var crack: float = hp * exp(-t / 0.018) * 0.8
		var fc: float = lerpf(rumble_fc, rumble_fc * 0.35, minf(t / seconds, 1.0))
		var a: float = _lp_coef(fc)
		lp1 += a * (x - lp1)
		lp2 += a * (lp1 - lp2)
		var env: float = minf(t / 0.008, 1.0) * exp(-t / boom_tau)
		var rumble: float = lp2 * env * 6.0
		var f: float = lerpf(75.0, 26.0, minf(t / 0.6, 1.0))
		phase += TAU_F * f / RATE
		var low: float = sin(phase) * exp(-t / (boom_tau * 0.7)) * 0.9
		b[i] = crack + rumble + low
	# 碎石落地的零星噼啪
	for k: int in range(debris):
		var st: int = _len(rng.randf_range(0.15, seconds * 0.7))
		var amp: float = rng.randf_range(0.05, 0.16)
		var ln: int = mini(_len(0.012), b.size() - st)
		var pv: float = 0.0
		for j: int in range(ln):
			var x2: float = rng.randf() * 2.0 - 1.0
			b[st + j] += (x2 - pv) * amp * exp(-float(j) / (RATE * 0.003))
			pv = x2
	fade_edges(b, 0.003)
	return normalize(b)


static func explosion() -> PackedFloat32Array:
	var b: PackedFloat32Array = _boom(1.8, 1301, 420.0, 0.42, 22)
	add_echo(b, 0.24, 0.20)
	return normalize(b)


static func grenade() -> PackedFloat32Array:
	return _boom(0.9, 1302, 900.0, 0.18, 10)


## —— 骰子 ——

## 在 start 处叠加一次木桌磕碰
static func _knock(b: PackedFloat32Array, start: int, rng: RandomNumberGenerator, amp: float, pitch: float) -> void:
	var n: int = mini(b.size() - start, _len(0.09))
	var freqs: Array[float] = [820.0 * pitch, 1370.0 * pitch, 2310.0 * pitch, 3650.0 * pitch]
	var amps: Array[float] = [1.0, 0.6, 0.35, 0.2]
	for f_i: int in range(freqs.size()):
		amps[f_i] *= rng.randf_range(0.6, 1.0)
	var prev_x: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / RATE
		var x: float = rng.randf() * 2.0 - 1.0
		var click: float = (x - prev_x) * exp(-t / 0.0025) * 0.7
		prev_x = x
		var res: float = 0.0
		for f_i: int in range(freqs.size()):
			res += sin(TAU_F * freqs[f_i] * t) * amps[f_i] * exp(-t / (0.022 / (1.0 + f_i * 0.5)))
		b[start + i] += (click + res * 0.5) * amp


static func dice_roll() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1401
	var b: PackedFloat32Array = _buf(0.85)
	var times: Array[float] = [0.0, 0.15, 0.27, 0.36, 0.43, 0.48, 0.52, 0.55]
	var amps: Array[float] = [1.0, 0.85, 0.7, 0.55, 0.42, 0.3, 0.22, 0.14]
	for k: int in range(times.size()):
		# 两颗骰子，第二颗略错开
		_knock(b, _len(times[k]), rng, amps[k], 1.0)
		_knock(b, _len(times[k] + rng.randf_range(0.012, 0.035)), rng, amps[k] * 0.8, 1.13)
	fade_edges(b, 0.002)
	return normalize(b, 0.8)


static func dice_land() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1402
	var b: PackedFloat32Array = _buf(0.3)
	_knock(b, 0, rng, 1.0, 0.92)
	_knock(b, _len(0.018), rng, 0.85, 1.08)
	fade_edges(b, 0.002)
	return normalize(b, 0.8)


static func piece_place() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1403
	var b: PackedFloat32Array = _buf(0.2)
	_knock(b, 0, rng, 1.0, 0.62)
	fade_edges(b, 0.002)
	return normalize(b, 0.6)


static func ui_click() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1404
	var b: PackedFloat32Array = _buf(0.08)
	_knock(b, 0, rng, 1.0, 1.9)
	fade_edges(b, 0.002)
	return normalize(b, 0.45)


static func ui_select() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1405
	var b: PackedFloat32Array = _buf(0.18)
	_knock(b, 0, rng, 1.0, 1.45)
	_knock(b, _len(0.06), rng, 0.7, 1.75)
	fade_edges(b, 0.002)
	return normalize(b, 0.5)


static func turn_start() -> PackedFloat32Array:
	# 梆子两声
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1406
	var b: PackedFloat32Array = _buf(0.6)
	_knock(b, 0, rng, 1.0, 1.25)
	_knock(b, _len(0.22), rng, 0.9, 1.25)
	add_echo(b, 0.11, 0.2)
	fade_edges(b, 0.002)
	return normalize(b, 0.6)


## —— 冲锋号（铜管合成） ——

## notes: [[freq, dur], ...]；freq<=0 为休止。
static func _bugle(notes: Array, legato: float, seed_v: int, loudness: float) -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var total: float = 0.0
	for nt: Variant in notes:
		total += float((nt as Array)[1])
	var b: PackedFloat32Array = _buf(total + 0.6)
	var pos: int = 0
	var phase: float = 0.0
	var breath_lp: float = 0.0
	for nt: Variant in notes:
		var f0: float = float((nt as Array)[0])
		var dur: float = float((nt as Array)[1])
		var n: int = _len(dur)
		var sounding: int = int(n * legato)
		if f0 > 0.0:
			for i: int in range(sounding):
				var t: float = float(i) / RATE
				var att: float = minf(t / 0.018, 1.0)
				var rel: float = minf(float(sounding - i) / (RATE * 0.025), 1.0)
				var env: float = att * rel * (0.82 + 0.18 * exp(-t / 0.08))
				# 起音略低再到位（吹号的"挑"音），长音加颤音
				var scoop: float = 1.0 - 0.03 * exp(-t / 0.02)
				var vib: float = 1.0 + (0.0045 * sin(TAU_F * 5.6 * t) * minf(maxf(t - 0.18, 0.0) / 0.15, 1.0))
				phase += TAU_F * f0 * scoop * vib / RATE
				var p: float = 1.75 - 0.85 * env
				var s: float = 0.0
				for k: int in range(1, 9):
					s += sin(phase * k) / pow(float(k), p)
				s = tanh(1.6 * s)
				var x: float = rng.randf() * 2.0 - 1.0
				breath_lp += 0.08 * (x - breath_lp)
				b[pos + i] += (s * env + breath_lp * 0.25 * env) * loudness
		pos += n
	add_echo(b, 0.09, 0.28)
	add_echo(b, 0.23, 0.16)
	fade_edges(b, 0.003)
	return normalize(b)


const G4: float = 392.0
const C5: float = 523.25
const E5: float = 659.26
const G5: float = 783.99
const C6: float = 1046.5
const C4: float = 261.63
const E4: float = 329.63


static func bugle_charge() -> PackedFloat32Array:
	# 原创短句：自然泛音 G-C-E-G 快速吐音上行，落在高音 C 长音
	var notes: Array = [
		[G4, 0.11], [C5, 0.11], [E5, 0.11], [G5, 0.22],
		[G5, 0.11], [G5, 0.11], [E5, 0.11], [C5, 0.11],
		[E5, 0.11], [G5, 0.11], [C6, 0.75],
	]
	return _bugle(notes, 0.86, 1501, 1.0)


static func victory() -> PackedFloat32Array:
	var notes: Array = [
		[C5, 0.24], [E5, 0.24], [G5, 0.24], [C6, 0.36],
		[G5, 0.18], [C6, 0.9],
	]
	return _bugle(notes, 0.92, 1502, 0.9)


static func defeat() -> PackedFloat32Array:
	var notes: Array = [
		[G4, 0.6], [E4, 0.6], [C4, 1.3],
	]
	var b: PackedFloat32Array = _bugle(notes, 0.95, 1503, 0.7)
	return normalize(b, 0.6)


## —— 提示音 ——

## 柔和铃音（正弦+少量泛音、指数衰减）
static func _chime(b: PackedFloat32Array, start: int, f: float, amp: float, tau: float) -> void:
	var n: int = mini(b.size() - start, _len(tau * 5.0))
	for i: int in range(n):
		var t: float = float(i) / RATE
		var env: float = minf(t / 0.004, 1.0) * exp(-t / tau)
		var s: float = sin(TAU_F * f * t) + 0.35 * sin(TAU_F * f * 2.0 * t) * exp(-t / (tau * 0.5)) \
			+ 0.12 * sin(TAU_F * f * 3.01 * t) * exp(-t / (tau * 0.3))
		b[start + i] += s * env * amp


static func extract() -> PackedFloat32Array:
	var b: PackedFloat32Array = _buf(1.0)
	_chime(b, 0, 659.26, 0.8, 0.18)
	_chime(b, _len(0.12), 880.0, 0.8, 0.22)
	_chime(b, _len(0.24), 1318.5, 0.6, 0.3)
	fade_edges(b, 0.002)
	return normalize(b, 0.6)


static func loot_pickup() -> PackedFloat32Array:
	var b: PackedFloat32Array = _buf(0.5)
	_chime(b, 0, 987.77, 0.7, 0.1)
	_chime(b, _len(0.07), 1318.5, 0.7, 0.16)
	fade_edges(b, 0.002)
	return normalize(b, 0.5)


## 低沉的绳索拉紧+木轮吱呀
static func _creak(b: PackedFloat32Array, start: int, f_from: float, f_to: float, dur: float, rng: RandomNumberGenerator) -> void:
	var n: int = mini(b.size() - start, _len(dur))
	var phase: float = 0.0
	var lp: float = 0.0
	var a: float = _lp_coef(1800.0)
	for i: int in range(n):
		var t: float = float(i) / RATE
		var u: float = t / dur
		var f: float = lerpf(f_from, f_to, u) * (1.0 + 0.04 * sin(TAU_F * 23.0 * t))
		phase += f / RATE
		var saw: float = 2.0 * (phase - floor(phase)) - 1.0
		var am: float = 0.6 + 0.4 * sin(TAU_F * 31.0 * t + rng.randf() * 0.3)
		var env: float = sin(PI * u)
		lp += a * (saw * am - lp)
		b[start + i] += lp * env * 0.6


static func _thunk(b: PackedFloat32Array, start: int, f: float, amp: float, rng: RandomNumberGenerator) -> void:
	var n: int = mini(b.size() - start, _len(0.18))
	var prev_x: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / RATE
		var x: float = rng.randf() * 2.0 - 1.0
		var click: float = (x - prev_x) * exp(-t / 0.003) * 0.5
		prev_x = x
		b[start + i] += (sin(TAU_F * f * t) * exp(-t / 0.045) + click) * amp


static func drag_attach() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1601
	var b: PackedFloat32Array = _buf(0.6)
	_thunk(b, 0, 95.0, 1.0, rng)
	_creak(b, _len(0.08), 210.0, 150.0, 0.38, rng)
	fade_edges(b, 0.002)
	return normalize(b, 0.7)


static func drag_release() -> PackedFloat32Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1602
	var b: PackedFloat32Array = _buf(0.45)
	_creak(b, 0, 170.0, 120.0, 0.2, rng)
	_thunk(b, _len(0.18), 70.0, 1.0, rng)
	fade_edges(b, 0.002)
	return normalize(b, 0.7)


static func alert() -> PackedFloat32Array:
	# 两声低沉警示（类似远处敲锣报警）
	var b: PackedFloat32Array = _buf(0.9)
	for k: int in range(2):
		var st: int = _len(0.32 * k)
		var n: int = mini(b.size() - st, _len(0.5))
		for i: int in range(n):
			var t: float = float(i) / RATE
			var env: float = minf(t / 0.003, 1.0) * exp(-t / 0.16)
			var s: float = sin(TAU_F * 210.0 * t) + 0.6 * sin(TAU_F * 317.0 * t) + 0.4 * sin(TAU_F * 451.0 * t) \
				+ 0.25 * sin(TAU_F * 623.0 * t)
			b[st + i] += s * env
	fade_edges(b, 0.002)
	return normalize(b, 0.6)


static func reinforcement_warning() -> PackedFloat32Array:
	# 远处汽车喇叭两短一长 + 发动机低频轰鸣
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1701
	var b: PackedFloat32Array = _buf(1.6)
	var lp: float = 0.0
	var a: float = _lp_coef(140.0)
	for i: int in range(b.size()):
		var t: float = float(i) / RATE
		var x: float = rng.randf() * 2.0 - 1.0
		lp += a * (x - lp)
		var eng: float = lp * (0.6 + 0.4 * sin(TAU_F * 18.0 * t)) * 2.5 * minf(t / 0.4, 1.0)
		b[i] += eng
	var horn: Array = [[0.0, 0.16], [0.24, 0.16], [0.48, 0.5]]
	var hlp: float = 0.0
	var ha: float = _lp_coef(1200.0)
	for h: Variant in horn:
		var st: int = _len(float((h as Array)[0]) + 0.3)
		var dur: float = float((h as Array)[1])
		var n: int = mini(b.size() - st, _len(dur))
		for i: int in range(n):
			var t: float = float(i) / RATE
			var env: float = minf(t / 0.01, 1.0) * minf((dur - t) / 0.02, 1.0)
			var sq: float = signf(sin(TAU_F * 370.0 * t)) * 0.5 + signf(sin(TAU_F * 466.0 * t)) * 0.4
			hlp += ha * (sq - hlp)
			b[st + i] += hlp * env * 0.5
	add_echo(b, 0.2, 0.25)
	fade_edges(b, 0.01)
	return normalize(b, 0.65)


## —— M1.5 新增：架枪上膛 / 围歼崩裂 / 掘壕破路 ——

## 金属拉枪栓/卡笋声（短高频瞬态 + 金属共振）
static func _metal_clack(b: PackedFloat32Array, start: int, rng: RandomNumberGenerator, amp: float, pitch: float) -> void:
	var n: int = mini(b.size() - start, _len(0.065))
	var freqs: Array[float] = [1950.0 * pitch, 3420.0 * pitch, 5180.0 * pitch, 6900.0 * pitch]
	var prev_x: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / RATE
		var x: float = rng.randf() * 2.0 - 1.0
		var click: float = (x - prev_x) * exp(-t / 0.0022) * 0.9
		prev_x = x
		var ring: float = 0.0
		for k: int in range(freqs.size()):
			ring += sin(TAU_F * freqs[k] * t) * exp(-t / (0.014 / (1.0 + 0.45 * k))) * (0.55 / (1.0 + 0.5 * k))
		b[start + i] += (click + ring) * amp


static func overwatch_set() -> PackedFloat32Array:
	# 步枪拉栓上膛 + 枪托落位
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1801
	var b: PackedFloat32Array = _buf(0.45)
	_metal_clack(b, 0, rng, 0.85, 0.95)
	_metal_clack(b, _len(0.095), rng, 1.0, 1.18)
	_metal_clack(b, _len(0.21), rng, 0.75, 0.88)
	_thunk(b, _len(0.23), 135.0, 0.45, rng)
	fade_edges(b, 0.002)
	return normalize(b, 0.72)


static func shatter() -> PackedFloat32Array:
	# 围歼崩裂：沉重撞击 + 碎裂噼啪 + 短促下行铜管断奏
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1802
	var b: PackedFloat32Array = _buf(1.1)
	var lp: float = 0.0
	var a: float = _lp_coef(650.0)
	var phase: float = 0.0
	for i: int in range(b.size()):
		var t: float = float(i) / RATE
		var x: float = rng.randf() * 2.0 - 1.0
		lp += a * (x - lp)
		var impact: float = lp * exp(-t / 0.24) * 3.0
		var f: float = lerpf(160.0, 48.0, minf(t / 0.45, 1.0))
		phase += TAU_F * f / RATE
		var sub: float = sin(phase) * exp(-t / 0.22) * 0.9
		b[i] += impact + sub
	for k: int in range(14):
		var st: int = _len(0.03 + float(k) * 0.032 + rng.randf_range(0.0, 0.015))
		_metal_clack(b, st, rng, rng.randf_range(0.35, 0.85) * exp(-float(k) * 0.12), rng.randf_range(0.7, 1.6))
	add_echo(b, 0.14, 0.22)
	fade_edges(b, 0.003)
	return normalize(b, 0.85)


static func dig() -> PackedFloat32Array:
	# 铁锹/镐头掘壕破路：两下扎土刨石 + 沙土摩擦
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1803
	var b: PackedFloat32Array = _buf(0.78)
	for hit: int in range(2):
		var st: int = _len(0.34 * hit)
		_thunk(b, st, 115.0 - 12.0 * hit, 0.9, rng)
		_metal_clack(b, st + _len(0.015), rng, 0.45, 0.72 + 0.08 * hit)
		# 铲起沙土的带通沙沙声
		var scrape_st: int = st + _len(0.04)
		var n: int = mini(b.size() - scrape_st, _len(0.22))
		var lp: float = 0.0
		var prev_lp: float = 0.0
		var a: float = _lp_coef(2200.0)
		for i: int in range(n):
			var u: float = float(i) / float(maxi(n, 1))
			var x: float = rng.randf() * 2.0 - 1.0
			lp += a * (x - lp)
			var bp: float = lp - prev_lp * 0.6
			prev_lp = lp
			b[scrape_st + i] += bp * sin(PI * u) * 0.75
	fade_edges(b, 0.003)
	return normalize(b, 0.7)


## —— M2.5 新增：开篇秋风 / 电报滴答 / 俘虏情报 / 开战哨音 ——

static func intro_wind() -> PackedFloat32Array:
	# 晋西北秋冬荒原低沉呼啸风声（两层低通+慢速共振扫频）
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2501
	var dur: float = 2.8
	var b: PackedFloat32Array = _buf(dur)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var howl_lp: float = 0.0
	var phase: float = 0.0
	for i: int in range(b.size()):
		var t: float = float(i) / RATE
		var x: float = rng.randf() * 2.0 - 1.0
		var swell: float = 0.55 + 0.45 * sin(TAU_F * 0.35 * t - 0.7)
		var fc: float = lerpf(180.0, 520.0, swell)
		var a: float = _lp_coef(fc)
		lp1 += a * (x - lp1)
		lp2 += a * (lp1 - lp2)
		var hf: float = lerpf(260.0, 410.0, swell)
		phase += TAU_F * hf / RATE
		howl_lp += _lp_coef(900.0) * (x - howl_lp)
		var howl: float = sin(phase) * (0.18 + 0.12 * absf(howl_lp)) * swell
		var env: float = minf(t / 0.45, 1.0) * minf((dur - t) / 0.55, 1.0)
		b[i] = (lp2 * 3.8 + howl * 0.45) * env
	fade_edges(b, 0.02)
	return normalize(b, 0.55)


static func telegraph() -> PackedFloat32Array:
	# 军用电台莫尔斯电报滴答声（780 Hz 短长组合）
	var b: PackedFloat32Array = _buf(1.25)
	var pulses: Array = [
		[0.02, 0.06], [0.12, 0.06], [0.22, 0.17],
		[0.46, 0.06], [0.56, 0.17], [0.78, 0.06], [0.88, 0.06], [0.98, 0.17],
	]
	for pv: Variant in pulses:
		var st: int = _len(float((pv as Array)[0]))
		var dur: float = float((pv as Array)[1])
		var n: int = mini(b.size() - st, _len(dur))
		for i: int in range(n):
			var t: float = float(i) / RATE
			var env: float = minf(t / 0.004, 1.0) * minf((dur - t) / 0.006, 1.0)
			var s: float = sin(TAU_F * 780.0 * t) + 0.12 * sin(TAU_F * 1560.0 * t)
			b[st + i] += s * env * 0.85
	fade_edges(b, 0.002)
	return normalize(b, 0.52)


static func pow_capture() -> PackedFloat32Array:
	# 俘虏审讯情报获取：清脆电报提示两音 + 低沉确认共鸣
	var b: PackedFloat32Array = _buf(0.72)
	_chime(b, 0, 587.33, 0.75, 0.14)
	_chime(b, _len(0.11), 880.0, 0.9, 0.24)
	_chime(b, _len(0.24), 1174.66, 0.65, 0.26)
	fade_edges(b, 0.002)
	return normalize(b, 0.62)


static func deploy_start() -> PackedFloat32Array:
	# 伏击开战：清脆铜哨急促两声（带颤珠调制）
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2504
	var b: PackedFloat32Array = _buf(0.88)
	var blasts: Array = [[0.0, 0.22], [0.30, 0.44]]
	for bv: Variant in blasts:
		var st: int = _len(float((bv as Array)[0]))
		var dur: float = float((bv as Array)[1])
		var n: int = mini(b.size() - st, _len(dur))
		var phase1: float = 0.0
		var phase2: float = 0.0
		for i: int in range(n):
			var t: float = float(i) / RATE
			var env: float = minf(t / 0.012, 1.0) * minf((dur - t) / 0.025, 1.0)
			var trill: float = 0.78 + 0.22 * sin(TAU_F * 34.0 * t)
			phase1 += TAU_F * 2420.0 * (1.0 + 0.015 * sin(TAU_F * 34.0 * t)) / RATE
			phase2 += TAU_F * 2760.0 / RATE
			var breath: float = (rng.randf() * 2.0 - 1.0) * 0.14
			b[st + i] += ((sin(phase1) * 0.75 + sin(phase2) * 0.45) * trill + breath) * env
	add_echo(b, 0.12, 0.22)
	fade_edges(b, 0.002)
	return normalize(b, 0.65)


## —— M2.6 新增：清脆差异化军用 UI 音效 ——

static func ui_mech_click() -> PackedFloat32Array:
	# 军用金属微动开关咔嗒声（触发瞬态 + 14ms 弹簧回弹微响）
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2601
	var b: PackedFloat32Array = _buf(0.068)
	_metal_clack(b, 0, rng, 1.0, 1.38)
	_metal_clack(b, _len(0.014), rng, 0.55, 1.82)
	fade_edges(b, 0.0015)
	return normalize(b, 0.58)


static func ui_bolt_rack() -> PackedFloat32Array:
	# 步枪拉栓上膛声（解锁咔哒 + 金属滑轨摩擦 + 推栓落锁铿锵）
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2602
	var b: PackedFloat32Array = _buf(0.36)
	_metal_clack(b, 0, rng, 0.85, 1.15)
	# 金属拉栓滑轨摩擦（高通金属噪声）
	var st: int = _len(0.035)
	var n: int = mini(b.size() - st, _len(0.11))
	var prev_x: float = 0.0
	for i: int in range(n):
		var u: float = float(i) / float(maxi(n, 1))
		var x: float = rng.randf() * 2.0 - 1.0
		var hp: float = x - prev_x
		prev_x = x
		var f: float = lerpf(2600.0, 4100.0, u)
		var rasp: float = (hp * 0.45 + sin(TAU_F * f * float(i) / RATE) * 0.25) * sin(PI * u)
		b[st + i] += rasp * 0.55
	_metal_clack(b, _len(0.145), rng, 1.0, 1.32)
	_metal_clack(b, _len(0.225), rng, 0.9, 0.92)
	_thunk(b, _len(0.23), 165.0, 0.42, rng)
	fade_edges(b, 0.002)
	return normalize(b, 0.72)


static func ui_stamp_confirm() -> PackedFloat32Array:
	# 厚重军用公章盖印/铜质拨动开关声（低沉木柄撞击 + 纸面压印脆响 + 微弱铜扣锁定）
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2603
	var b: PackedFloat32Array = _buf(0.28)
	_thunk(b, 0, 128.0, 1.0, rng)
	_knock(b, _len(0.006), rng, 0.85, 0.72)
	_metal_clack(b, _len(0.022), rng, 0.45, 0.82)
	fade_edges(b, 0.002)
	return normalize(b, 0.76)
