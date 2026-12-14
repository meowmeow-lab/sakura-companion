extends Node
## 小樱分路微音效管理器（PRD §4.2.3）
## 程序化合成柔和魔法风铃/互动微音效，零外部杂音，支持 SFX / Timer 独立音量、静音与免打扰自动联动。

const SAMPLE_RATE := 22050

var _cues: Dictionary = {}
var _last_played_ms: Dictionary = {}
var fullscreen_silenced := false


func _ready() -> void:
	_build_sound_bank()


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
