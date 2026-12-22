class_name LineOfSight
extends RefCounted
## 视线（规格 §3.5）：六角中心线，边上平局取两侧都不阻挡才算通；
## 只看中间格（不含首尾）；攻击方或目标在高地（高程≥1）时忽略中间的软阻挡（S/V），硬阻挡（B）仍挡。

const HARD_BLOCK_CODES: Array[String] = ["B"]


static func has_los(state: BattleState, from: Vector2i, to: Vector2i) -> bool:
	if from == to:
		return true
	var elevated: bool = state.elevation_at(from) >= 1 or state.elevation_at(to) >= 1
	for path: Variant in HexUtil.line_both(from, to):
		if _line_blocked(state, path as Array[Vector2i], elevated):
			return false
	return true


static func _line_blocked(state: BattleState, path: Array[Vector2i], elevated: bool) -> bool:
	for i: int in range(1, path.size() - 1):
		var h: Vector2i = path[i]
		if not state.terrain.has(h):
			continue
		if not state.blocks_los(h):
			continue
		var code: String = state.terrain_at(h)
		var hard: bool = HARD_BLOCK_CODES.has(code) or bool(state.terrain_info(h).get("hard_block", false))
		if elevated and not hard:
			continue
		return true
	return false
