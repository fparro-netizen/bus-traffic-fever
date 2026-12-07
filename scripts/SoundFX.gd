extends Node

const SAMPLE_RATE := 22050

var muted: bool = false
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0

var _snd_pop: AudioStreamWAV
var _snd_blocked: AudioStreamWAV
var _snd_dispatch: AudioStreamWAV
var _snd_depart: AudioStreamWAV
var _snd_shuffle: AudioStreamWAV
var _snd_click: AudioStreamWAV
var _snd_win: AudioStreamWAV
var _snd_jam: AudioStreamWAV


func _ready() -> void:
	for i in range(10):
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)

	_snd_pop = _make_tone(520.0, 740.0, 0.085, 0.35, "sine")
	_snd_blocked = _make_tone(190.0, 115.0, 0.14, 0.42, "triangle")
	_snd_dispatch = _make_tone(320.0, 520.0, 0.11, 0.28, "sine")
	_snd_depart = _make_double_honk()
	_snd_shuffle = _make_chord([440.0, 554.37, 659.25, 880.0], 0.24, 0.25, true)
	_snd_click = _make_tone(640.0, 820.0, 0.06, 0.25, "sine")
	_snd_win = _make_chord([523.25, 659.25, 783.99, 1046.5], 0.55, 0.35, true)
	_snd_jam = _make_chord([293.66, 261.63, 220.0], 0.35, 0.30, true)


func _play(stream: AudioStreamWAV, pitch: float = 1.0, vol_db: float = -8.0) -> void:
	if muted or stream == null:
		return
	var p := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = stream
	p.pitch_scale = pitch
	p.volume_db = vol_db
	p.play()


func play_board(step_index: int) -> void:
	var semitones := [0, 2, 4, 5, 7, 9, 11, 12, 14, 16]
	var semi: int = semitones[clampi(step_index, 0, semitones.size() - 1)]
	var pitch := pow(2.0, float(semi) / 12.0)
	_play(_snd_pop, pitch, -9.0)


func play_blocked() -> void:
	_play(_snd_blocked, 1.0, -6.0)


func play_dispatch() -> void:
	_play(_snd_dispatch, 1.0, -9.0)


func play_depart() -> void:
	_play(_snd_depart, 1.0, -7.0)


func play_shuffle() -> void:
	_play(_snd_shuffle, 1.0, -8.0)


func play_click(up: bool = true) -> void:
	_play(_snd_click, 1.12 if up else 0.86, -10.0)


func play_win() -> void:
	_play(_snd_win, 1.0, -5.0)


func play_jam() -> void:
	_play(_snd_jam, 1.0, -7.0)


func _make_tone(f0: float, f1: float, duration: float, amp: float, wave: String) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(max(n - 1, 1))
		var freq := lerpf(f0, f1, t)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env := sin(PI * minf(t * 6.0, 0.5)) * pow(1.0 - t, 1.4)
		var s := 0.0
		if wave == "triangle":
			s = (2.0 / PI) * asin(sin(phase))
		else:
			s = sin(phase)
		var sample := clampi(int(s * env * amp * 32767.0), -32768, 32767)
		data[i * 2] = sample & 0xFF
		data[i * 2 + 1] = (sample >> 8) & 0xFF
	return _wrap_wav(data)


func _make_double_honk() -> AudioStreamWAV:
	var duration := 0.30
	var n := int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(n * 2)
	var p1 := 0.0
	var p2 := 0.0
	for i in range(n):
		var sec := float(i) / float(SAMPLE_RATE)
		var env := 0.0
		if sec < 0.09:
			env = sin(PI * sec / 0.09)
		elif sec >= 0.13 and sec < 0.27:
			env = sin(PI * (sec - 0.13) / 0.14)
		p1 += TAU * 440.0 / float(SAMPLE_RATE)
		p2 += TAU * 554.37 / float(SAMPLE_RATE)
		var s := (sin(p1) * 0.55 + sin(p2) * 0.45) * 0.32 * env
		var sample := clampi(int(s * 32767.0), -32768, 32767)
		data[i * 2] = sample & 0xFF
		data[i * 2 + 1] = (sample >> 8) & 0xFF
	return _wrap_wav(data)


func _make_chord(freqs: Array, duration: float, amp: float, arpeggio: bool) -> AudioStreamWAV:
	var n := int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var sec := float(i) / float(SAMPLE_RATE)
		var sum := 0.0
		for k in range(freqs.size()):
			var start := float(k) * 0.055 if arpeggio else 0.0
			if sec < start:
				continue
			var local_t := (sec - start) / maxf(duration - start, 0.05)
			if local_t > 1.0:
				continue
			var env := minf(local_t * 14.0, 1.0) * pow(1.0 - local_t, 1.5)
			sum += sin(TAU * float(freqs[k]) * (sec - start)) * env
		var s := (sum / float(max(freqs.size(), 1))) * amp * 1.4
		var sample := clampi(int(clampf(s, -1.0, 1.0) * 32767.0), -32768, 32767)
		data[i * 2] = sample & 0xFF
		data[i * 2 + 1] = (sample >> 8) & 0xFF
	return _wrap_wav(data)


func _wrap_wav(data: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav
