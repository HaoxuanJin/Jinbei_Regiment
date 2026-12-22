class_name BattleSim
extends RefCounted
## 战斗逻辑唯一入口（规格 §4）。骨架版：签名已定，实现进行中。

var _state: BattleState = BattleState.new()
var _rng: SimRng = SimRng.new(0)


static func create(level: Dictionary, ctx: BaseSupportContext, rng_seed: int) -> BattleSim:
	var sim: BattleSim = BattleSim.new()
	sim._rng = SimRng.new(rng_seed)
	sim._state.level_id = str(level.get("id", ""))
	return sim


func get_state() -> BattleState:
	return _state


func get_rng() -> SimRng:
	return _rng


func get_unit_ids(faction: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _state.unit_order:
		var u: UnitState = _state.units[id]
		if u.faction == faction and u.is_active():
			out.append(id)
	return out


func get_reachable(unit_id: StringName) -> Dictionary:
	return {}


func get_legal_orders(unit_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	return out


func preview_attack(unit_id: StringName, order: StringName, target_id: StringName) -> AttackPreview:
	var p: AttackPreview = AttackPreview.new()
	p.unit_id = unit_id
	p.order = order
	p.target_id = target_id
	p.valid = false
	p.reason = "未实现"
	return p


func execute(cmd: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"type": "command_rejected", "reason": "未实现"}]
	return out


func end_player_phase() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	return out


func is_over() -> bool:
	return _state.over


func build_settlement_report() -> BattleSettlementReport:
	var r: BattleSettlementReport = BattleSettlementReport.new()
	r.level_id = _state.level_id
	return r
