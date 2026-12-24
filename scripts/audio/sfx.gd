class_name Sfx
extends Node
## Звуки синтезируются при запуске: стук дерева для ходов, тоны для оценок. Файлов нет.
## Каждый голос — свой AudioStreamGenerator: готовые отсчёты кладутся в его буфер целиком.

const RATE: float = 32_000.0
const VOICES: int = 6
## Буфер генератора вмещает самый длинный звук.
const BUFFER_SECONDS: float = 1.4
const BASE_DB: float = -4.0

## 0..1. Ноль — звука нет.
var volume: float = 0.8

var _sounds: Dictionary[StringName, PackedVector2Array] = {}
var _players: Array[AudioStreamPlayer] = []
## Когда голос доиграет, в миллисекундах. 0 — голос свободен.
var _busy_until: PackedInt64Array = PackedInt64Array()
var _next: int = 0


func _ready() -> void:
	for i: int in VOICES:
		var generator: AudioStreamGenerator = AudioStreamGenerator.new()
		generator.mix_rate = RATE
		generator.buffer_length = BUFFER_SECONDS
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.stream = generator
		add_child(player)
		_players.append(player)
		_busy_until.append(0)
	_sounds = synthesize()
	set_process(false)


static func synthesize() -> Dictionary[StringName, PackedVector2Array]:
	var knock: PackedFloat32Array = _knock(190.0, 0.08, 0.8)
	var low_knock: PackedFloat32Array = _knock(150.0, 0.09, 0.8)
	return {
		&"move": _stereo(knock),
		&"capture": _stereo(_mix(_knock(265.0, 0.12, 1.0), _knock(420.0, 0.06, 0.55), 0.012)),
		&"castle": _stereo(_mix(knock, low_knock, 0.085)),
		&"check": _stereo(_mix(knock, _tones([740.0, 988.0], 0.06, 0.34), 0.01)),
		&"premove": _stereo(_mix(_knock(340.0, 0.045, 0.6), _knock(430.0, 0.045, 0.6), 0.04)),
		&"premove_cancel": _stereo(_glide(330.0, 190.0, 0.09, 0.3)),
		&"good": _stereo(_tones([523.3, 784.0], 0.08, 0.26)),
		&"brilliant": _stereo(_chord([523.3, 659.3, 784.0, 1046.5, 1318.5], 0.026, 0.95, 0.17)),
		&"bad": _stereo(_tones([233.1, 174.6], 0.13, 0.34)),
		&"blunder": _stereo(_mix(_thud(82.0, 0.55, 0.85), _thud(87.0, 0.5, 0.45), 0.0)),
		&"attention": _stereo(_tones([587.3, 587.3], 0.09, 0.28)),
		&"hunt": _stereo(_tones([440.0, 622.3, 440.0], 0.085, 0.3)),
		&"low_time": _stereo(_tones([880.0, 880.0], 0.07, 0.22)),
		&"level": _stereo(_tones([523.3, 659.3, 784.0, 1046.5], 0.1, 0.34)),
		&"end": _stereo(_tones([392.0, 329.6, 261.6], 0.16, 0.3))}


func play(sound: StringName) -> void:
	if volume <= 0.0 or not _sounds.has(sound) or not is_inside_tree():
		return
	var voice: int = _next
	_next = (_next + 1) % VOICES
	var player: AudioStreamPlayer = _players[voice]
	player.stop()
	player.volume_db = linear_to_db(volume) + BASE_DB
	player.play()
	var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
	if playback == null:
		return
	playback.push_buffer(_sounds[sound])
	_busy_until[voice] = Time.get_ticks_msec() + int(float(_sounds[sound].size()) / RATE * 1000.0) + 150
	set_process(true)


## Доигравший генератор молча крутился бы вечно, поэтому голос останавливаем.
func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var active: bool = false
	for i: int in VOICES:
		if _busy_until[i] == 0:
			continue
		if now >= _busy_until[i]:
			_players[i].stop()
			_busy_until[i] = 0
		else:
			active = true
	set_process(active)


func stop_all() -> void:
	for player: AudioStreamPlayer in _players:
		player.stop()


func _exit_tree() -> void:
	stop_all()


# --- Синтез ----------------------------------------------------------------

## Удар фигуры о доску: два затухающих тона и короткий шум в начале.
static func _knock(pitch: float, length: float, power: float) -> PackedFloat32Array:
	var samples: PackedFloat32Array = PackedFloat32Array()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var smooth: float = 0.0
	for i: int in int(length * RATE):
		var t: float = float(i) / RATE
		smooth = lerpf(smooth, rng.randf_range(-1.0, 1.0), 0.42)
		var body: float = sin(TAU * pitch * t) * exp(-t * 60.0) * 0.6 + sin(TAU * pitch * 2.76 * t) * exp(-t * 95.0) * 0.3
		samples.append((body + smooth * exp(-t * 170.0) * 0.8) * power)
	return samples


## Тоны один за другим.
static func _tones(pitches: Array[float], step: float, power: float) -> PackedFloat32Array:
	var samples: PackedFloat32Array = PackedFloat32Array()
	var tail: float = 0.22
	samples.resize(int((step * float(pitches.size()) + tail) * RATE))
	for n: int in pitches.size():
		var start: int = int(step * float(n) * RATE)
		for i: int in mini(int((step + tail) * RATE), samples.size() - start):
			var t: float = float(i) / RATE
			var envelope: float = minf(t / 0.006, 1.0) * exp(-t * 15.0)
			samples[start + i] += (sin(TAU * pitches[n] * t) + 0.22 * sin(TAU * pitches[n] * 2.0 * t)) * envelope * power
	return samples


## Аккорд: ноты вступают почти вместе и долго звенят.
static func _chord(pitches: Array[float], spread: float, length: float, power: float) -> PackedFloat32Array:
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(int(length * RATE))
	for n: int in pitches.size():
		var start: int = int(spread * float(n) * RATE)
		for i: int in samples.size() - start:
			var t: float = float(i) / RATE
			var envelope: float = minf(t / 0.004, 1.0) * exp(-t * 4.6)
			samples[start + i] += (sin(TAU * pitches[n] * t) + 0.3 * sin(TAU * pitches[n] * 2.0 * t) * exp(-t * 6.0)) * envelope * power
	return _fade_out(samples)


## Глухой низкий удар: тон проседает и быстро гаснет.
static func _thud(pitch: float, length: float, power: float) -> PackedFloat32Array:
	var samples: PackedFloat32Array = PackedFloat32Array()
	var phase: float = 0.0
	for i: int in int(length * RATE):
		var t: float = float(i) / RATE
		phase += TAU * pitch * (1.0 + 0.9 * exp(-t * 26.0)) / RATE
		samples.append((sin(phase) + 0.35 * sin(phase * 2.02)) * minf(t / 0.004, 1.0) * exp(-t * 8.0) * power)
	return _fade_out(samples)


static func _glide(from: float, to: float, length: float, power: float) -> PackedFloat32Array:
	var samples: PackedFloat32Array = PackedFloat32Array()
	var phase: float = 0.0
	for i: int in int(length * RATE):
		var t: float = float(i) / RATE
		phase += TAU * lerpf(from, to, t / length) / RATE
		samples.append(sin(phase) * minf(t / 0.004, 1.0) * exp(-t * 22.0) * power)
	return _fade_out(samples)


static func _fade_out(samples: PackedFloat32Array) -> PackedFloat32Array:
	var count: int = mini(int(0.02 * RATE), samples.size())
	for i: int in count:
		samples[samples.size() - 1 - i] *= float(i) / float(count)
	return samples


static func _mix(first: PackedFloat32Array, second: PackedFloat32Array, delay: float) -> PackedFloat32Array:
	var start: int = int(delay * RATE)
	var samples: PackedFloat32Array = first.duplicate()
	samples.resize(maxi(first.size(), start + second.size()))
	for i: int in second.size():
		samples[start + i] += second[i]
	return samples


static func _stereo(samples: PackedFloat32Array) -> PackedVector2Array:
	var frames: PackedVector2Array = PackedVector2Array()
	frames.resize(samples.size())
	for i: int in samples.size():
		frames[i] = Vector2.ONE * clampf(samples[i], -1.0, 1.0)
	return frames
