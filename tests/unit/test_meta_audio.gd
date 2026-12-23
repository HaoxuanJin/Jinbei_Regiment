extends TestCase
## AudioBank 与程序化音效 SfxSynth 单元测试（content）。


func test_audio_all_ids_synthesize_non_silent_wav() -> void:
	assert_ge(float(AudioBank.IDS.size()), 10.0, "至少包含核心音效")
	for id: StringName in AudioBank.IDS:
		var wav: AudioStreamWAV = AudioBank.get_stream(id)
		assert_true(wav != null, "音效生成非空: " + str(id))
		assert_eq(wav.format, AudioStreamWAV.FORMAT_16_BITS, "16 位 PCM")
		assert_eq(wav.mix_rate, SfxSynth.RATE, "采样率一致")
		assert_gt(float(wav.data.size()), 100.0, "PCM 字节数 > 100: " + str(id))
		var peak: int = 0
		var n: int = wav.data.size() / 2
		for i: int in range(0, n, 17):
			var v: int = absi(wav.data.decode_s16(i * 2))
			if v > peak:
				peak = v
		assert_gt(float(peak), 500.0, "音效不应全静音: " + str(id))


func test_audio_unknown_id_and_event_mapping() -> void:
	assert_true(AudioBank.get_stream(&"no_such_sound") == null, "未知 id 返回 null")
	assert_eq(AudioBank.event_sound({"type": "attack_resolved", "order": "mg_suppress"}), &"mg_burst")
	assert_eq(AudioBank.event_sound({"type": "attack_resolved", "order": "volley"}), &"rifle")
	assert_eq(AudioBank.event_sound({"type": "attack_resolved", "order": "melee"}), &"grenade")
	assert_eq(AudioBank.attack_followup_sound({"type": "attack_resolved", "band": "critical"}), &"bugle_charge")
	assert_eq(AudioBank.attack_followup_sound({"type": "attack_resolved", "bugle_shock": true}), &"bugle_charge")
	assert_eq(AudioBank.attack_followup_sound({"type": "attack_resolved", "bugle_shock": false}), &"")
	assert_eq(AudioBank.event_sound({"type": "unit_destroyed"}), &"explosion")
	assert_eq(AudioBank.event_sound({"type": "overwatch_set"}), &"overwatch_set")
	assert_eq(AudioBank.event_sound({"type": "unit_shattered"}), &"shatter")
	assert_eq(AudioBank.event_sound({"type": "unit_entrenched"}), &"dig")
	assert_eq(AudioBank.event_sound({"type": "terrain_changed", "code": "R_BROKEN"}), &"dig")
	assert_eq(AudioBank.event_sound({"type": "terrain_changed", "code": "V"}), &"explosion")
	assert_eq(AudioBank.event_sound({"type": "drag_started"}), &"drag_attach")
	assert_eq(AudioBank.event_sound({"type": "pow_captured"}), &"pow_capture")
	assert_eq(AudioBank.event_sound({"type": "straggler_rallied"}), &"loot_pickup")
	assert_eq(AudioBank.event_sound({"type": "battle_started"}), &"deploy_start")
	assert_true(AudioBank.has_sound(&"intro_wind"))
	assert_true(AudioBank.has_sound(&"telegraph"))
	assert_true(AudioBank.has_sound(&"ui_mech_click"))
	assert_true(AudioBank.has_sound(&"ui_bolt_rack"))
	assert_true(AudioBank.has_sound(&"ui_stamp_confirm"))
	assert_eq(AudioBank.event_sound({"type": "unit_extracted"}), &"extract")
	assert_eq(AudioBank.event_sound({"type": "battle_ended", "result": "victory"}), &"victory")
	assert_eq(AudioBank.event_sound({"type": "battle_ended", "result": "defeat"}), &"defeat")
