class_name TriominoSounds
extends Node

## Every sound is computed here when the game starts, so there are no audio
## files to license or ship.

const RATE := 22050
const VOICES := 4
const MAX_PEAK := 0.7

var settings: TriominoSettings
var _sounds: Dictionary = {}
var _voices: Array[AudioStreamPlayer] = []


func _init(player_settings: TriominoSettings) -> void:
	settings = player_settings
	# Each note is [frequency, start, length, loudness].
	_sounds = {
		"tap": _render([[660.0, 0.0, 0.06, 0.25]]),
		"turn": _render([[520.0, 0.0, 0.07, 0.25], [700.0, 0.04, 0.08, 0.25]]),
		"place": _render([[150.0, 0.0, 0.13, 0.7], [390.0, 0.0, 0.05, 0.4]], 0.35),
		"draw": _render([[330.0, 0.0, 0.08, 0.3], [440.0, 0.06, 0.09, 0.3]], 0.12),
		"wrong": _render([[210.0, 0.0, 0.12, 0.45], [160.0, 0.1, 0.18, 0.45]]),
		"your_turn": _render([[587.0, 0.0, 0.16, 0.3], [880.0, 0.11, 0.25, 0.3]]),
		"bonus": _render([
			[523.0, 0.0, 0.2, 0.35], [659.0, 0.08, 0.2, 0.35], [784.0, 0.16, 0.2, 0.35], [1047.0, 0.24, 0.4, 0.4],
		]),
		"win": _render([
			[523.0, 0.0, 0.25, 0.35], [659.0, 0.14, 0.25, 0.35], [784.0, 0.28, 0.25, 0.35],
			[1047.0, 0.42, 0.8, 0.4], [784.0, 0.42, 0.8, 0.25], [659.0, 0.42, 0.8, 0.25],
		]),
	}


func _ready() -> void:
	for index in VOICES:
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_voices.append(voice)


func play(sound_name: String) -> void:
	if not settings.sound:
		return
	for voice in _voices:
		if not voice.playing:
			voice.stream = _sounds[sound_name]
			voice.play()
			return


func vibrate(milliseconds: int) -> void:
	if settings.vibration:
		Input.vibrate_handheld(milliseconds)


## Soft mallet notes, with an optional click of noise at the start.
static func _render(notes: Array, click: float = 0.0) -> AudioStreamWAV:
	var seconds := 0.0
	for note in notes:
		seconds = maxf(seconds, note[1] + note[2])
	var mix := PackedFloat32Array()
	mix.resize(int(seconds * RATE) + 1)
	for note in notes:
		var first := int(note[1] * RATE)
		var count := int(note[2] * RATE)
		for index in count:
			var time := float(index) / RATE
			var fade := exp(-5.0 * index / count) * minf(1.0, index / 60.0) * (1.0 - float(index) / count)
			var angle: float = TAU * note[0] * time
			mix[first + index] += (sin(angle) + 0.25 * sin(angle * 2.0) + 0.1 * sin(angle * 4.0)) * fade * note[3]
	var noise := RandomNumberGenerator.new()
	noise.seed = 1
	for index in mini(int(0.02 * RATE), mix.size()):
		mix[index] += noise.randf_range(-1.0, 1.0) * click * exp(-index / 90.0)
	# Overlapping notes may add up to more than full volume.
	var peak := 0.0
	for sample in mix:
		peak = maxf(peak, absf(sample))
	var gain := minf(1.0, MAX_PEAK / peak)
	var data := PackedByteArray()
	data.resize(mix.size() * 2)
	for index in mix.size():
		data.encode_s16(index * 2, int(mix[index] * gain * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	return stream
