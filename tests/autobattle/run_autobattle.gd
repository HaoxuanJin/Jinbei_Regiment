extends SceneTree
## 自动对战：每个种子 × 风格（careful/greedy/reckless）跑一局 l01。
## 用法：$GODOT --headless --path . -s res://tests/autobattle/run_autobattle.gd -- --seeds 50 [--start 1] [--styles careful,greedy] [--verbose]
## 统计：胜/部分/败、回合数、死锁（单阶段命令上限 / 回合>上限未结束 / 回合不推进）、脚本错误。
## 退出码 0 = 验收通过（存在胜利、存在失败、0 死锁、0 脚本错误、每局 ≤14 回合结束）。

const LEVEL_PATH: String = "res://data/levels/l01_convoy_ambush.json"
const STYLES: Array[StringName] = [&"careful", &"greedy", &"reckless"]
const MAX_ROUNDS: int = 14
const MAX_PHASES: int = 40


class ErrorCounter:
	extends Logger
	var mutex: Mutex = Mutex.new()
	var errors: int = 0
	var warnings: int = 0
	var samples: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		if error_type == Logger.ERROR_TYPE_WARNING:
			warnings += 1
		else:
			errors += 1
			if samples.size() < 12:
				samples.append("%s:%d %s() %s %s" % [file, line, function, code, rationale])
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


var _logger: ErrorCounter = ErrorCounter.new()


func _initialize() -> void:
	OS.add_logger(_logger)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var seeds: int = 50
	var start: int = 1
	var verbose: bool = false
	var styles: Array[StringName] = STYLES.duplicate()
	var i: int = 0
	while i < args.size():
		var a: String = args[i]
		if a == "--seeds" and i + 1 < args.size():
			seeds = int(args[i + 1])
			i += 1
		elif a == "--start" and i + 1 < args.size():
			start = int(args[i + 1])
			i += 1
		elif a == "--styles" and i + 1 < args.size():
			styles.clear()
			for s: String in args[i + 1].split(","):
				styles.append(StringName(s.strip_edges()))
			i += 1
		elif a == "--verbose":
			verbose = true
		i += 1
	var code: int = _run(seeds, start, styles, verbose)
	OS.remove_logger(_logger)
	quit(code)


func _load_level() -> Dictionary:
	var txt: String = FileAccess.get_file_as_string(LEVEL_PATH)
	var v: Variant = JSON.parse_string(txt)
	if v is Dictionary:
		return v
	push_error("autobattle: 关卡 JSON 解析失败 %s" % LEVEL_PATH)
	return {}


func _run(seeds: int, start: int, styles: Array[StringName], verbose: bool) -> int:
	var level: Dictionary = _load_level()
	if level.is_empty():
		return 2
	var t0: int = Time.get_ticks_msec()
	var rows: Array[Dictionary] = []
	for sd: int in range(start, start + seeds):
		for st: StringName in styles:
			var row: Dictionary = play_one(level, sd, st)
			rows.append(row)
			if verbose:
				print(_row_line(row))
	# 确定性复现：首个种子 careful 再跑一次比对终局签名
	var det_ok: bool = true
	if not rows.is_empty():
		var again: Dictionary = play_one(level, int(rows[0]["seed"]), StringName(rows[0]["style"]))
		det_ok = str(again["signature"]) == str(rows[0]["signature"])
	var ok: bool = _report(rows, styles, det_ok, Time.get_ticks_msec() - t0)
	return 0 if ok else 1


## 跑一局，返回统计行（亦供单元测试调用）
func play_one(level: Dictionary, sd: int, style: StringName) -> Dictionary:
	var err_before: int = _logger.errors
	var ctx: BaseSupportContext = BaseSupportContext.make_default(SimRng.new(sd))
	var sim: BattleSim = BattleSim.create(level.duplicate(true), ctx, sd, false)
	sim.auto_write_report = false
	var state: BattleState = sim.get_state()
	var deadlock: String = ""
	var phases: int = 0
	var player_cmds: int = 0
	var enemy_cmds: int = 0
	var rejections: int = 0
	var max_enemy_cmds: int = 0
	while not sim.is_over():
		if state.current_round > MAX_ROUNDS:
			deadlock = "round>%d" % MAX_ROUNDS
			break
		if phases >= MAX_PHASES:
			deadlock = "phases>%d" % MAX_PHASES
			break
		var round_before: int = state.current_round
		PlayerBot.play_phase(sim, style)
		player_cmds += PlayerBot.last_phase_commands
		rejections += PlayerBot.last_phase_rejections
		if PlayerBot.last_phase_hit_cap:
			deadlock = "player_cmd_cap@r%d" % round_before
			break
		if sim.is_over():
			break
		var _ev: Array[Dictionary] = sim.end_player_phase()
		enemy_cmds += EnemyAI.last_turn_commands
		rejections += EnemyAI.last_turn_rejections
		max_enemy_cmds = maxi(max_enemy_cmds, EnemyAI.last_turn_commands)
		if EnemyAI.last_turn_hit_cap:
			deadlock = "enemy_cmd_cap@r%d" % round_before
			break
		phases += 1
		if not sim.is_over() and state.current_round <= round_before:
			deadlock = "round_not_advancing@r%d" % round_before
			break
	var result: String = str(state.result) if sim.is_over() else "none"
	var gun: String = str(state.objective_state(&"capture_gun"))
	var bh: String = str(state.objective_state(&"destroy_blockhouse"))
	var crates: int = 0
	for a: Dictionary in state.assets_extracted:
		if str(a.get("kind", "")) == "supply_crate":
			crates += 1
	var lost: int = 0
	var start_total: int = 0
	var extracted: int = 0
	var destroyed: int = 0
	var encircled: int = 0
	var sig_parts: Array[String] = [result, str(state.current_round), str(state.alert_peak), str(state.pows_captured), str(state.stragglers_rallied)]
	for id: StringName in state.unit_order:
		var u: UnitState = state.units[id]
		sig_parts.append("%s:%s:%d:%d" % [id, u.status, u.total_steps(), u.suppressed_steps()])
		if u.faction != &"player":
			continue
		var st_steps: int = maxi(1, u.start_steps) if u.start_steps > 0 else maxi(1, u.start_strength)
		var cur_steps: int = u.total_steps() if u.start_steps > 0 else u.strength
		start_total += st_steps
		match u.status:
			&"extracted":
				extracted += 1
				lost += st_steps - cur_steps
			&"destroyed":
				destroyed += 1
				lost += st_steps
			&"encircled":
				encircled += 1
				lost += st_steps
			_:
				lost += st_steps - cur_steps
	var errs: int = _logger.errors - err_before
	return {
		"seed": sd, "style": String(style), "result": result, "rounds": state.current_round,
		"deadlock": deadlock, "errors": errs, "gun": gun, "blockhouse": bh, "crates": crates,
		"alert_peak": state.alert_peak, "loss_pct": float(lost) / float(maxi(1, start_total)),
		"pows": state.pows_captured, "rallied": state.stragglers_rallied,
		"extracted": extracted, "destroyed": destroyed, "encircled": encircled,
		"player_cmds": player_cmds, "enemy_cmds": enemy_cmds, "max_enemy_cmds": max_enemy_cmds,
		"rejections": rejections, "signature": "|".join(sig_parts),
	}


func _row_line(r: Dictionary) -> String:
	return "seed=%3d %-8s %-8s r=%2d gun=%-9s bh=%-9s crates=%d alert=%2d loss=%3d%% ext=%d des=%d enc=%d rej=%d %s%s" % [
		int(r["seed"]), r["style"], r["result"], int(r["rounds"]), r["gun"], r["blockhouse"], int(r["crates"]),
		int(r["alert_peak"]), int(round(float(r["loss_pct"]) * 100.0)), int(r["extracted"]), int(r["destroyed"]),
		int(r["encircled"]), int(r["rejections"]),
		("DEADLOCK:" + str(r["deadlock"])) if str(r["deadlock"]) != "" else "",
		(" ERR=%d" % int(r["errors"])) if int(r["errors"]) > 0 else ""]


func _report(rows: Array[Dictionary], styles: Array[StringName], det_ok: bool, ms: int) -> bool:
	print("")
	print("=== 晋北铁流 M2.8 autobattle: l01_convoy_ambush, %d 局 (%.1fs) ===" % [rows.size(), float(ms) / 1000.0])
	print("%-9s %5s %5s %5s %5s %6s %6s %6s %6s %6s %6s %5s %5s" % ["style", "win", "part", "lose", "dead", "rounds", "gun%", "bh%", "crate", "alert", "loss%", "pows", "err"])
	var tot_win: int = 0
	var tot_lose: int = 0
	var tot_dead: int = 0
	var tot_err: int = 0
	var over_limit: int = 0
	var all_styles: Array = []
	for s: StringName in styles:
		all_styles.append(String(s))
	all_styles.append("ALL")
	for s2: String in all_styles:
		var n: int = 0
		var w: int = 0
		var p: int = 0
		var l: int = 0
		var d: int = 0
		var e: int = 0
		var rounds: float = 0.0
		var gun: int = 0
		var bh: int = 0
		var crates: float = 0.0
		var alert: float = 0.0
		var loss: float = 0.0
		var pows: float = 0.0
		for r: Dictionary in rows:
			if s2 != "ALL" and str(r["style"]) != s2:
				continue
			n += 1
			match str(r["result"]):
				"victory":
					w += 1
				"partial":
					p += 1
				_:
					l += 1
			if str(r["deadlock"]) != "":
				d += 1
			e += int(r["errors"])
			rounds += float(r["rounds"])
			if str(r["gun"]) == "completed":
				gun += 1
			if str(r["blockhouse"]) == "completed":
				bh += 1
			crates += float(r["crates"])
			alert += float(r["alert_peak"])
			loss += float(r["loss_pct"])
			pows += float(r.get("pows", 0))
			if s2 == "ALL" and int(r["rounds"]) > MAX_ROUNDS:
				over_limit += 1
		if n == 0:
			continue
		var fn: float = float(n)
		print("%-9s %5d %5d %5d %5d %6.1f %5.0f%% %5.0f%% %6.2f %6.1f %5.0f%% %5.2f %5d" % [s2, w, p, l, d, rounds / fn, 100.0 * gun / fn, 100.0 * bh / fn, crates / fn, alert / fn, 100.0 * loss / fn, pows / fn, e])
		if s2 == "ALL":
			tot_win = w
			tot_lose = l
			tot_dead = d
			tot_err = e
	# 死锁样本
	var shown: int = 0
	for r2: Dictionary in rows:
		if str(r2["deadlock"]) != "" and shown < 8:
			print("  deadlock: " + _row_line(r2))
			shown += 1
	if not _logger.samples.is_empty():
		print("  script errors (samples):")
		for smp: String in _logger.samples:
			print("    " + smp)
	var checks: Array[String] = []
	var ok: bool = true
	if tot_win == 0:
		ok = false
		checks.append("FAIL 无胜利局")
	if tot_lose == 0:
		ok = false
		checks.append("FAIL 无失败局")
	if tot_dead > 0:
		ok = false
		checks.append("FAIL 死锁 %d 局" % tot_dead)
	if tot_err > 0 or _logger.errors > 0:
		ok = false
		checks.append("FAIL 脚本错误 %d" % maxi(tot_err, _logger.errors))
	if over_limit > 0:
		ok = false
		checks.append("FAIL 超过 %d 回合 %d 局" % [MAX_ROUNDS, over_limit])
	if not det_ok:
		ok = false
		checks.append("FAIL 同种子复现不一致")
	print("determinism: %s" % ("OK" if det_ok else "MISMATCH"))
	if ok:
		print("AUTOBATTLE PASS: 存在胜利 %d、存在失败 %d、0 死锁、0 脚本错误" % [tot_win, tot_lose])
	else:
		for c: String in checks:
			print(c)
		print("AUTOBATTLE FAIL")
	return ok
