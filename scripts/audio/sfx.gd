class_name Sfx
extends Node
## Звуки синтезируются при запуске: стук дерева для ходов, короткие тоны для оценок. Файлов нет.

const RATE: int = 44_100
const VOICES: int = 5

var enabled: bool = true

var _sounds: Dictionary[StringName, AudioStreamWAV] = {}
var _players: Array[AudioStreamPlayer] = []
var _next: int = 0


func _ready() -> void:
	for i: int in VOICES:
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.volume_db = -7.0
		add_child(player)
		_players.append(player)
	_sounds[&"move"] = _knock(190.0, 0.075, 0.75)
	_sounds[&"capture"] = _knock(260.0, 0.11, 1.0)
	_sounds[&"check"] = _tones([660.0, 880.0], 0.07, 0.35)
	_sounds[&"good"] = _tones([523.3, 784.0], 0.08, 0.26)
	_sounds[&"brilliant"] = _tones([659.3, 880.0, 1318.5], 0.09, 0.34)
	_sounds[&"bad"] = _tones([233.1, 174.6], 0.13, 0.34)
	_sounds[&"attention"] = _tones([587.3, 587.3], 0.09, 0.28)
	_sounds[&"level"] = _tones([523.3, 659.3, 784.0, 1046.5], 0.1, 0.34)
	_sounds[&"end"] = _tones([392.0, 329.6, 261.6], 0.16, 0.3)


func play(sound: StringName) -> void:
	if not enabled or not _sounds.has(sound):
		return
	var player: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % VOICES
	player.stream = _sounds[sound]
	player.play()


## Удар фигуры о доску: два затухающих тона и короткий шум в начале.
static func _knock(pitch: float, length: float, power: float) -> AudioStreamWAV:
	var samples: PackedFloat32Array = PackedFloat32Array()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var smooth: float = 0.0
	for i: int in int(length * RATE):
		var t: float = float(i) / RATE
		smooth = lerpf(smooth, rng.randf_range(-1.0, 1.0), 0.35)
		var body: float = sin(TAU * pitch * t) * exp(-t * 60.0) * 0.6 + sin(TAU * pitch * 2.76 * t) * exp(-t * 95.0) * 0.3
		samples.append((body + smooth * exp(-t * 170.0) * 0.8) * power)
	return _wav(samples)


static func _tones(pitches: Array[float], step: float, power: float) -> AudioStreamWAV:
	var samples: PackedFloat32Array = PackedFloat32Array()
	var tail: float = 0.22
	samples.resize(int((step * float(pitches.size()) + tail) * RATE))
	for n: int in pitches.size():
		var start: int = int(step * float(n) * RATE)
		for i: int in int((step + tail) * RATE):
			if start + i >= samples.size():
				break
			var t: float = float(i) / RATE
			var envelope: float = minf(t / 0.006, 1.0) * exp(-t * 15.0)
			var wave: float = sin(TAU * pitches[n] * t) + 0.22 * sin(TAU * pitches[n] * 2.0 * t)
			samples[start + i] += wave * envelope * power
	return _wav(samples)


static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i: int in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32_000.0))
	var stream: AudioStreamWAV = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	return stream
