class_name AudioBank
extends Node
## 音效播放接口（content）。全部音效由 SfxSynth 运行时程序化合成为 AudioStreamWAV（首次使用时生成并缓存）。
##
## 用法（view）：
##   var bank: AudioBank = AudioBank.new()
##   add_child(bank)                      # 或在 project.godot 注册为 autoload
##   bank.play(&"rifle")                  # 播放
##   bank.play_for_event(ev)              # 直接喂 BattleSim 事件，自动选择音效（无对应则不响）
##   bank.set_volume_linear(0.8)          # 设置界面音量 0..1
##   AudioBank.preload_all()              # 可选：加载界面里预生成，避免首次播放卡顿
##
## 可用 id 见 IDS。

const IDS: Array[StringName] = [
	&"rifle", &"mg_burst", &"explosion", &"grenade",
	&"dice_roll", &"dice_land", &"piece_place",
	&"bugle_charge", &"victory", &"defeat",
	&"drag_attach", &"drag_release", &"extract", &"loot_pickup",
	&"alert", &"reinforcement_warning", &"turn_start",
	&"ui_click", &"ui_select",
	&"overwatch_set", &"shatter", &"dig",
	&"intro_wind", &"telegraph", &"pow_capture", &"deploy_start",
	&"ui_mech_click", &"ui_bolt_rack", &"ui_stamp_confirm",
]

## 各音效基础音量（dB）
const BASE_DB: Dictionary = {
	&"rifle": -4.0, &"mg_burst": -4.0, &"explosion": -2.0, &"grenade": -3.0,
	&"dice_roll": -6.0, &"dice_land": -6.0, &"piece_place": -10.0,
	&"bugle_charge": -3.0, &"victory": -4.0, &"defeat": -5.0,
	&"drag_attach": -6.0, &"drag_release": -6.0, &"extract": -6.0, &"loot_pickup": -6.0,
	&"alert": -6.0, &"reinforcement_warning": -5.0, &"turn_start": -8.0,
	&"ui_click": -12.0, &"ui_select": -10.0,
	&"overwatch_set": -5.0, &"shatter": -2.0, &"dig": -5.0,
	&"intro_wind": -7.0, &"telegraph": -8.0, &"pow_capture": -5.0, &"deploy_start": -5.0,
	&"ui_mech_click": -8.0, &"ui_bolt_rack": -6.0, &"ui_stamp_confirm": -5.0,
}

## 枪声类每次播放随机微调音高，避免机械重复
const PITCH_JITTER: Dictionary = {
	&"rifle": 0.06, &"mg_burst": 0.04, &"grenade": 0.05, &"explosion": 0.04,
	&"piece_place": 0.08, &"dice_land": 0.05, &"overwatch_set": 0.05, &"dig": 0.06,
	&"ui_mech_click": 0.04, &"ui_bolt_rack": 0.03, &"ui_stamp_confirm": 0.03,
}

const POOL_SIZE: int = 12

static var _cache: Dictionary = {}

var bus: StringName = &"Master"
var volume_db: float = 0.0
var muted: bool = false

var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _jitter_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_jitter_rng.seed = 20391
	for i: int in range(POOL_SIZE):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.bus = bus
		add_child(p)
		_players.append(p)


## 播放音效。未知 id 静默忽略（push_warning）。
func play(id: StringName, volume_offset_db: float = 0.0, pitch_scale: float = 1.0) -> void:
	if muted:
		return
	var stream: AudioStreamWAV = get_stream(id)
	if stream == null:
		push_warning("AudioBank: 未知音效 id %s" % id)
		return
	if _players.is_empty():
		_ready()
	var p: AudioStreamPlayer = _pick_player()
	p.stream = stream
	p.bus = bus
	p.volume_db = float(BASE_DB.get(id, -6.0)) + volume_db + volume_offset_db
	var j: float = float(PITCH_JITTER.get(id, 0.0))
	p.pitch_scale = pitch_scale * (1.0 + _jitter_rng.randf_range(-j, j))
	p.play()


func _pick_player() -> AudioStreamPlayer:
	for i: int in range(_players.size()):
		var idx: int = (_next + i) % _players.size()
		if not _players[idx].playing:
			_next = (idx + 1) % _players.size()
			return _players[idx]
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	return p


func stop_all() -> void:
	for p: AudioStreamPlayer in _players:
		p.stop()


## 0..1 线性音量（设置界面滑条）
func set_volume_linear(v: float) -> void:
	muted = v <= 0.001
	volume_db = linear_to_db(clampf(v, 0.001, 1.0))


## 根据 BattleSim 事件播放合适的音效；返回实际播放的 id（无则 &""）。
func play_for_event(ev: Dictionary) -> StringName:
	var id: StringName = event_sound(ev)
	if id != &"":
		var offset: float = 0.0
		if str(ev.get("type", "")) == "attack_resolved" and str(ev.get("order", "")) == "feint":
			offset = -4.0
		play(id, offset)
	return id


## 事件 → 音效 id 的建议映射（纯函数，view 也可自行决定）。
## attack_resolved 的大成功请另外调用 play(&"bugle_charge")（或用 attack_followup_sound）。
static func event_sound(ev: Dictionary) -> StringName:
	var t: String = str(ev.get("type", ""))
	match t:
		"attack_resolved":
			var order: String = str(ev.get("order", ""))
			match order:
				"mg_suppress":
					return &"mg_burst"
				"grenadier", "melee":
					return &"grenade"
				_:
					return &"rifle"
		"unit_destroyed":
			return &"explosion"
		"terrain_changed":
			return &"dig" if str(ev.get("code", "")) == "R_BROKEN" else &"explosion"
		"overwatch_set":
			return &"overwatch_set"
		"overwatch_fired":
			return &"rifle"
		"overwatch_broken":
			return &"ui_click"
		"unit_shattered":
			return &"shatter"
		"unit_retreated":
			return &"piece_place"
		"unit_entrenched":
			return &"dig"
		"mine_placed":
			return &"dig"
		"mine_triggered":
			return &"explosion"
		"wreck_spawned":
			return &"explosion"
		"reinforcement_delayed":
			return &"loot_pickup"
		"move_undone":
			return &"ui_click"
		"pow_captured":
			return &"pow_capture"
		"straggler_rallied":
			return &"loot_pickup"
		"battle_started":
			return &"deploy_start"
		"drag_started":
			return &"drag_attach"
		"drag_stopped":
			return &"drag_release"
		"unit_extracted":
			return &"extract"
		"loot_picked":
			return &"loot_pickup"
		"alert_changed":
			return &"alert"
		"reinforcement_warning":
			return &"reinforcement_warning"
		"reinforcement_arrived":
			return &"reinforcement_warning"
		"round_started":
			return &"turn_start"
		"unit_moved":
			return &"piece_place"
		"extraction_opened":
			return &"extract"
		"battle_ended":
			return &"victory" if str(ev.get("result", "")) == "victory" else &"defeat"
		"command_rejected":
			return &"ui_click"
	return &""


## attack_resolved 之后的追加音效：大成功 → 冲锋号。
static func attack_followup_sound(ev: Dictionary) -> StringName:
	if str(ev.get("type", "")) == "attack_resolved":
		if bool(ev.get("bugle_shock", false)) or str(ev.get("band", "")) == "critical":
			return &"bugle_charge"
	return &""


static func has_sound(id: StringName) -> bool:
	return IDS.has(id)


## 取得（并缓存）某音效的 AudioStreamWAV。未知 id 返回 null。
static func get_stream(id: StringName) -> AudioStreamWAV:
	if _cache.has(id):
		return _cache[id]
	var samples: PackedFloat32Array = synth(id)
	if samples.is_empty():
		return null
	var s: AudioStreamWAV = to_wav(samples)
	_cache[id] = s
	return s


static func preload_all() -> void:
	for id: StringName in IDS:
		get_stream(id)


## 合成原始采样（-1..1）。
static func synth(id: StringName) -> PackedFloat32Array:
	match id:
		&"rifle": return SfxSynth.rifle()
		&"mg_burst": return SfxSynth.mg_burst()
		&"explosion": return SfxSynth.explosion()
		&"grenade": return SfxSynth.grenade()
		&"dice_roll": return SfxSynth.dice_roll()
		&"dice_land": return SfxSynth.dice_land()
		&"piece_place": return SfxSynth.piece_place()
		&"bugle_charge": return SfxSynth.bugle_charge()
		&"victory": return SfxSynth.victory()
		&"defeat": return SfxSynth.defeat()
		&"drag_attach": return SfxSynth.drag_attach()
		&"drag_release": return SfxSynth.drag_release()
		&"extract": return SfxSynth.extract()
		&"loot_pickup": return SfxSynth.loot_pickup()
		&"alert": return SfxSynth.alert()
		&"reinforcement_warning": return SfxSynth.reinforcement_warning()
		&"turn_start": return SfxSynth.turn_start()
		&"ui_click": return SfxSynth.ui_click()
		&"ui_select": return SfxSynth.ui_select()
		&"overwatch_set": return SfxSynth.overwatch_set()
		&"shatter": return SfxSynth.shatter()
		&"dig": return SfxSynth.dig()
		&"intro_wind": return SfxSynth.intro_wind()
		&"telegraph": return SfxSynth.telegraph()
		&"pow_capture": return SfxSynth.pow_capture()
		&"deploy_start": return SfxSynth.deploy_start()
		&"ui_mech_click": return SfxSynth.ui_mech_click()
		&"ui_bolt_rack": return SfxSynth.ui_bolt_rack()
		&"ui_stamp_confirm": return SfxSynth.ui_stamp_confirm()
	return PackedFloat32Array()


## float 采样 → 16 位单声道 AudioStreamWAV
static func to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		var v: int = int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		bytes.encode_s16(i * 2, v)
	var s: AudioStreamWAV = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = SfxSynth.RATE
	s.stereo = false
	s.loop_mode = AudioStreamWAV.LOOP_DISABLED
	s.data = bytes
	return s


## 调试：把全部音效导出为 .wav（例如 user://sfx/）。返回写出的文件数。
static func export_all(dir_path: String) -> int:
	DirAccess.make_dir_recursive_absolute(dir_path)
	var count: int = 0
	for id: StringName in IDS:
		var s: AudioStreamWAV = get_stream(id)
		if s != null and s.save_to_wav(dir_path.path_join(str(id) + ".wav")) == OK:
			count += 1
	return count
