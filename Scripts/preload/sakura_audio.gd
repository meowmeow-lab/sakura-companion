extends Node
## 小樱分路微音效管理器（PRD §4.2.3）
## 程序化合成柔和魔法风铃/互动微音效，零外部杂音，支持 SFX / Timer 独立音量、静音与免打扰自动联动。

const SAMPLE_RATE := 22050
const AMBIENCE_DURATION_SEC := 4.0

var _cues: Dictionary = {}
var _ambience_streams: Dictionary = {}
var _ambience_player: AudioStreamPlayer
var current_ambience := "off"
var _tts_voice_id := ""
var _last_played_ms: Dictionary = {}
var fullscreen_silenced := false:
	set(value):
		if fullscreen_silenced == value:
			return
		fullscreen_silenced = value
		_sync_ambience_volume()


func _ready() -> void:
	_build_sound_bank()
	_init_tts_voice()
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "AmbiencePlayer"
	add_child(_ambience_player)
	SakuraSettings.setting_changed.connect(_on_audio_setting_changed)


func _build_sound_bank() -> void:
	# 柔和正弦+泛音合成微音效：[频率Hz, 时长s, 振幅]
	_cues["click"] = _synth_sequence([[880.0, 0.045, 0.16]])
	_cues["bubble"] = _synth_sequence([[784.0, 0.04, 0.12], [1046.5, 0.05, 0.10]])
	_cues["pet"] = _synth_sequence([[523.25, 0.08, 0.20], [659.25, 0.12, 0.22]])
	_cues["eat"] = _synth_sequence([[587.33, 0.07, 0.20], [783.99, 0.08, 0.22], [1046.5, 0.14, 0.22]])
	_cues["sleep"] = _synth_sequence([[659.25, 0.12, 0.18], [523.25, 0.18, 0.16]])
	_cues["wake"] = _synth_sequence([[523.25, 0.09, 0.18], [783.99, 0.16, 0.20]])
	_cues["outfit"] = _synth_sequence([[659.25, 0.06, 0.18], [783.99, 0.06, 0.20], [987.77, 0.08, 0.20], [1318.5, 0.14, 0.22]])
	_cues["timer_done"] = _synth_sequence([
		[523.25, 0.11, 0.22],
		[659.25, 0.11, 0.22],
		[783.99, 0.11, 0.24],
		[1046.50, 0.24, 0.25],
	])


func play_sfx(cue_name: String, cooldown_ms: int = 80) -> void:
	if _is_silenced():
		return
	var vol := float(SakuraSettings.get_value("audio", "sfx_volume", 0.8))
	if vol <= 0.01:
		return
	_play_cue(cue_name, vol, cooldown_ms)


func play_bubble_tick() -> void:
	if _is_silenced():
		return
	if not bool(SakuraSettings.get_value("audio", "bubble_sound_enabled", false)):
		return
	var vol := float(SakuraSettings.get_value("audio", "sfx_volume", 0.8)) * 0.75
	if vol <= 0.01:
		return
	_play_cue("bubble", vol, 180)


func play_timer_chime() -> void:
	if _is_silenced():
		return
	var vol := float(SakuraSettings.get_value("audio", "timer_volume", 0.85))
	if vol <= 0.01:
		return
	_play_cue("timer_done", vol, 200)


## 供设置中心「试听音效」按钮调用（不受免打扰拦截，仅受静音与音量滑块影响）
func preview_chime() -> void:
	if bool(SakuraSettings.get_value("audio", "mute_all", false)):
		return
	var vol := maxf(0.15, float(SakuraSettings.get_value("audio", "sfx_volume", 0.8)))
	_play_cue("outfit", vol, 50)


# ── v1.2 中文语音朗读（Windows 原生 TTS） ──

func _init_tts_voice() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var zh_voices := DisplayServer.tts_get_voices_for_language("zh")
	if zh_voices.is_empty():
		zh_voices = DisplayServer.tts_get_voices_for_language("zh-CN")
	if not zh_voices.is_empty():
		_tts_voice_id = zh_voices[0]


func is_tts_available() -> bool:
	return DisplayServer.get_name() != "headless" and _tts_voice_id != ""


func speak_bubble(raw_text: String, force_preview: bool = false) -> void:
	if DisplayServer.get_name() == "headless" or _tts_voice_id == "":
		return
	if not force_preview:
		if _is_silenced():
			return
		if not bool(SakuraSettings.get_value("audio", "tts_enabled", false)):
			return
	elif bool(SakuraSettings.get_value("audio", "mute_all", false)):
		return

	var cleaned := _clean_text_for_tts(raw_text)
	if cleaned == "":
		return
	var vol_pct := clampi(int(round(float(SakuraSettings.get_value("audio", "voice_volume", 0.9)) * 100.0)), 10, 100)
	DisplayServer.tts_stop()
	DisplayServer.tts_speak(cleaned, _tts_voice_id, vol_pct, 1.18, 1.05, 0, true)


func stop_tts() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.tts_stop()


func _clean_text_for_tts(raw: String) -> String:
	var s := raw
	for sym in ["✦", "♡", "○", "●", "🌸", "🎉", "⚡", "🎯", "🧹", "📝", "🍰", "💬", "☾", "☀", "⚙", "✨"]:
		s = s.replace(sym, "")
	return s.strip_edges()


# ── v1.2 陪读专注白噪音氛围器（纯本地程序化无缝循环合成） ──

func set_ambience(mode: String) -> void:
	if DisplayServer.get_name() == "headless":
		current_ambience = mode
		return
	if mode == "off" or mode == "":
		current_ambience = "off"
		if _ambience_player and _ambience_player.playing:
			_ambience_player.stop()
		return
	current_ambience = mode
	if not _ambience_streams.has(mode):
		_ambience_streams[mode] = _synth_ambience_loop(mode)
	var stream := _ambience_streams.get(mode) as AudioStreamWAV
	if stream == null or _ambience_player == null:
		return
	_ambience_player.stream = stream
	_sync_ambience_volume()
	if not _ambience_player.playing:
		_ambience_player.play()


func _on_audio_setting_changed(section: String, _key: String, _value: Variant) -> void:
	if section == "audio" or section == "window":
		_sync_ambience_volume()


func _sync_ambience_volume() -> void:
	if _ambience_player == null:
		return
	var muted := bool(SakuraSettings.get_value("audio", "mute_all", false)) or (fullscreen_silenced and bool(SakuraSettings.get_value("window", "auto_dnd_fullscreen", true)))
	if muted or current_ambience == "off":
		_ambience_player.volume_db = -80.0
		return
	var vol := clampf(float(SakuraSettings.get_value("audio", "ambience_volume", 0.45)), 0.0, 1.0)
	_ambience_player.volume_db = linear_to_db(maxf(0.001, vol * 0.45))


func _synth_ambience_loop(mode: String) -> AudioStreamWAV:
	var count := int(AMBIENCE_DURATION_SEC * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(mode) + 42

	var lp1 := 0.0
	var lp2 := 0.0
	for i in count:
		var white := rng.randf_range(-1.0, 1.0)
		var t := float(i) / float(SAMPLE_RATE)
		if mode == "rain":
			# 温柔窗外细雨：一阶+二阶柔和低通粉红噪声
			lp1 = lp1 * 0.86 + white * 0.14
			lp2 = lp2 * 0.72 + lp1 * 0.28
			samples[i] = lp2 * 0.55
		elif mode == "waves":
			# 缓慢呼吸感海浪轻拍（4 秒一个完整潮汐包络）
			lp1 = lp1 * 0.93 + white * 0.07
			var tide := 0.45 + 0.55 * (0.5 - 0.5 * cos(TAU * t / AMBIENCE_DURATION_SEC))
			samples[i] = lp1 * tide * 0.75
		else:
			# 暖炉柴火：低沉温暖底噪 + 轻柔偶发木炭轻响
			lp1 = lp1 * 0.95 + white * 0.05
			var crackle := 0.0
			if rng.randf() < 0.0018:
				crackle = rng.randf_range(-0.45, 0.45)
			samples[i] = clampf(lp1 * 0.7 + crackle, -0.95, 0.95)

	# 末尾 0.25 秒与开头平滑交叉淡入淡出，彻底消除循环接缝咔哒声
	var fade := mini(int(0.25 * SAMPLE_RATE), count / 4)
	for i in fade:
		var w := float(i) / float(fade)
		samples[count - fade + i] = samples[count - fade + i] * (1.0 - w) + samples[i] * w

	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	for i in count:
		var s16 := clampi(int(round(samples[i] * 32767.0)), -32767, 32767)
		pcm.encode_s16(i * 2, s16)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	wav.data = pcm
	return wav


func _is_silenced() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	if bool(SakuraSettings.get_value("audio", "mute_all", false)):
		return true
	if bool(SakuraSettings.get_value("window", "dnd_enabled", false)):
		return true
	if fullscreen_silenced and bool(SakuraSettings.get_value("window", "auto_dnd_fullscreen", true)):
		return true
	return false


func _play_cue(cue_name: String, linear_vol: float, cooldown_ms: int) -> void:
	var stream := _cues.get(cue_name) as AudioStreamWAV
	if stream == null or DisplayServer.get_name() == "headless":
		return
	var now := Time.get_ticks_msec()
	if _last_played_ms.has(cue_name) and now - int(_last_played_ms[cue_name]) < cooldown_ms:
		return
	_last_played_ms[cue_name] = now

	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = linear_to_db(clampf(linear_vol, 0.001, 1.5))
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


func _synth_sequence(notes: Array) -> AudioStreamWAV:
	var total_samples := 0
	for n in notes:
		total_samples += maxi(1, int(float(n[1]) * SAMPLE_RATE))

	var pcm := PackedByteArray()
	pcm.resize(total_samples * 2)
	var write_idx := 0

	for n in notes:
		var freq := float(n[0])
		var dur := maxf(0.01, float(n[1]))
		var amp := float(n[2])
		var count := maxi(1, int(dur * SAMPLE_RATE))
		var attack := maxf(0.004, minf(0.012, dur * 0.2))
		for i in count:
			var t := float(i) / float(SAMPLE_RATE)
			var env := 1.0
			if t < attack:
				env = t / attack
			else:
				env = exp(-4.2 * (t - attack) / dur)
			# 基频 + 柔和八度泛音，形成清澈的八音盒/风铃质感
			var wave := sin(TAU * freq * t) * 0.82 + sin(TAU * freq * 2.0 * t) * 0.18
			var sample := clampi(int(round(wave * amp * env * 32767.0)), -32767, 32767)
			pcm.encode_s16(write_idx, sample)
			write_idx += 2

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	return wav
