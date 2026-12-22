class_name DiceMath
extends RefCounted
## 2d6 骰盘：结果档判定与 36 种组合精确枚举。
## bands 已按 min_total 升序；nat12_index / nat2_index 为自然 12 / 自然 2 强制结果档。


static func band_for_total(bands: Array[Dictionary], total: int) -> int:
	var idx: int = 0
	for i: int in range(bands.size()):
		if total >= int(bands[i]["min_total"]):
			idx = i
	return idx


static func band_for_roll(bands: Array[Dictionary], d1: int, d2: int, modifier: int, nat12_index: int, nat2_index: int) -> int:
	var nat: int = d1 + d2
	if nat == 12:
		return nat12_index
	if nat == 2:
		return nat2_index
	return band_for_total(bands, nat + modifier)


## 返回每档概率（与 bands 同序），总和 = 1
static func enumerate(bands: Array[Dictionary], modifier: int, nat12_index: int, nat2_index: int) -> Array[float]:
	var counts: Array[int] = []
	counts.resize(bands.size())
	counts.fill(0)
	for d1: int in range(1, 7):
		for d2: int in range(1, 7):
			counts[band_for_roll(bands, d1, d2, modifier, nat12_index, nat2_index)] += 1
	var out: Array[float] = []
	for c: int in counts:
		out.append(float(c) / 36.0)
	return out


static func round_half_up(x: float) -> int:
	return int(floorf(x + 0.5))
