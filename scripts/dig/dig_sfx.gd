class_name DigSfx
extends Node
## Procedural dig sounds. Each sound is synthesised once at startup into a 16-bit AudioStreamWAV
## (cheaper on phones than streaming an AudioStreamGenerator every frame) and played from a small
## voice pool with random pitch so repeated hits never sound identical.

const RATE := 22050
var _streams := {}
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 5
	_streams["thunk"] = _synth_thunk()
	_streams["crunch"] = _synth_crunch()
	_streams["clink"] = _synth_clink()
	_streams["chime"] = _synth_chime()
	_streams["fanfare"] = _synth_fanfare()
	_streams["strike"] = _synth_strike()
	_streams["boom"] = _synth_boom()
	_streams["puff"] = _synth_puff()
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)

func play(id: String, pitch := 1.0, db := 0.0) -> void:
	if not _streams.has(id) or _voices.is_empty():
		return
	var p := _voices[_next]
	_next = (_next + 1) % _voices.size()
	p.stream = _streams[id]
	p.pitch_scale = pitch * _rng.randf_range(0.93, 1.07)
	p.volume_db = db
	p.play()

func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w

func _buf(sec: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * RATE))
	return b

## Soft low knock: falling sine + a puff of low-passed noise.
func _synth_thunk() -> AudioStreamWAV:
	var b := _buf(0.12)
	var ph := 0.0
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		var f := lerpf(170.0, 70.0, minf(t / 0.06, 1.0))
		ph += TAU * f / RATE
		lp += (_rng.randf_range(-1, 1) - lp) * 0.12
		b[i] = (sin(ph) * 0.8 + lp * 1.6) * exp(-t * 38.0)
	return _wav(b)

## Earth giving way: thump + crackling grit decaying over a quarter second.
func _synth_crunch() -> AudioStreamWAV:
	var b := _buf(0.32)
	var ph := 0.0
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		ph += TAU * lerpf(120.0, 45.0, minf(t / 0.12, 1.0)) / RATE
		lp += (_rng.randf_range(-1, 1) - lp) * 0.25
		var crackle := _rng.randf_range(-1, 1) if _rng.randf() < 0.03 * exp(-t * 6.0) * 10.0 else 0.0
		b[i] = sin(ph) * 0.7 * exp(-t * 18.0) + lp * 1.2 * exp(-t * 12.0) + crackle * 0.35 * exp(-t * 9.0)
	return _wav(b)

## Mandible on stone: inharmonic metallic partials with a sharp attack.
func _synth_clink() -> AudioStreamWAV:
	var b := _buf(0.4)
	var parts := [[1870.0, 1.0, 14.0], [2710.0, 0.6, 18.0], [4130.0, 0.4, 26.0], [930.0, 0.3, 10.0]]
	for i in b.size():
		var t := float(i) / RATE
		var s := 0.0
		for p in parts:
			s += sin(TAU * p[0] * t) * p[1] * exp(-t * p[2])
		s += _rng.randf_range(-1, 1) * exp(-t * 300.0) * 0.6
		b[i] = s * 0.32
	return _wav(b)

## Ore sparkle: two bright bell tones, second one delayed.
func _synth_chime() -> AudioStreamWAV:
	var b := _buf(0.6)
	for i in b.size():
		var t := float(i) / RATE
		var s := sin(TAU * 1320.0 * t) * exp(-t * 7.0) + sin(TAU * 2640.0 * t) * 0.3 * exp(-t * 12.0)
		if t > 0.08:
			var u := t - 0.08
			s += sin(TAU * 1980.0 * u) * 0.8 * exp(-u * 7.0)
		b[i] = s * 0.22
	return _wav(b)

## Upgrade: rising major arpeggio.
func _synth_fanfare() -> AudioStreamWAV:
	var b := _buf(1.0)
	var notes := [523.25, 659.25, 783.99, 1046.5]
	for i in b.size():
		var t := float(i) / RATE
		var s := 0.0
		for n in notes.size():
			var u := t - n * 0.09
			if u > 0.0:
				var f: float = notes[n]
				s += (sin(TAU * f * u) + 0.3 * sin(TAU * f * 2.0 * u)) * exp(-u * (5.0 if n == 3 else 9.0))
		b[i] = s * 0.18
	return _wav(b)

## Player strike: a hard crack transient on top of a heavy pitched-down body thump (the "weight").
func _synth_strike() -> AudioStreamWAV:
	var b := _buf(0.26)
	var ph := 0.0
	var lp := 0.0
	var hp_prev := 0.0
	for i in b.size():
		var t := float(i) / RATE
		ph += TAU * lerpf(150.0, 48.0, minf(t / 0.09, 1.0)) / RATE
		var n := _rng.randf_range(-1, 1)
		lp += (n - lp) * 0.3
		var crack := (n - hp_prev) * exp(-t * 160.0)   # bright click of mandible on earth
		hp_prev = n
		b[i] = sin(ph) * 1.0 * exp(-t * 20.0) + lp * 0.9 * exp(-t * 30.0) + crack * 0.7
	return _wav(b)

## A hard tile giving way under a strike: deep boom with rumbling grit.
func _synth_boom() -> AudioStreamWAV:
	var b := _buf(0.55)
	var ph := 0.0
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		ph += TAU * lerpf(90.0, 32.0, minf(t / 0.25, 1.0)) / RATE
		lp += (_rng.randf_range(-1, 1) - lp) * 0.08
		var grit := _rng.randf_range(-1, 1) * 0.25 * exp(-t * 7.0) if _rng.randf() < 0.2 else 0.0
		b[i] = sin(ph) * 1.0 * exp(-t * 7.0) + lp * 2.2 * exp(-t * 6.0) + grit
	return _wav(b)

## Out of breath: a soft dull puff (the strike did nothing).
func _synth_puff() -> AudioStreamWAV:
	var b := _buf(0.14)
	var lp := 0.0
	for i in b.size():
		var t := float(i) / RATE
		lp += (_rng.randf_range(-1, 1) - lp) * 0.05
		b[i] = lp * 2.0 * sin(PI * minf(t / 0.14, 1.0))
	return _wav(b)
