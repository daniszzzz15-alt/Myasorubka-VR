class_name Sfx
extends Node3D
## All sounds are synthesised here at start-up, there are no audio files.

const RATE := 22050

var streams := {}
var pool: Array[AudioStreamPlayer3D] = []
var next := 0
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.seed = 7
	streams["pistol"] = _shot(0.28, 26.0, 110.0, 0.75)
	streams["revolver"] = _shot(0.42, 17.0, 80.0, 0.9)
	streams["shotgun"] = _shot(0.6, 11.0, 62.0, 1.0)
	streams["rifle"] = _shot(0.24, 30.0, 140.0, 0.8)
	streams["smg"] = _shot(0.16, 40.0, 170.0, 0.6)
	streams["rocket"] = _whoosh(0.7, 0.04, 0.9)
	streams["boom"] = _boom()
	streams["splat"] = _splat(0.35, 0.22)
	streams["splat2"] = _splat(0.5, 0.12)
	streams["slash"] = _slash()
	streams["whoosh"] = _whoosh(0.22, 0.25, 0.5)
	streams["crunch"] = _crunch()
	streams["thud"] = _thud()
	streams["click"] = _clicks(0.06, 2)
	streams["pump"] = _clicks(0.22, 5)
	streams["clang"] = _clang()
	streams["scream"] = _voice(0.95, 430.0, 300.0, 820.0, 1350.0, 0.8)
	streams["scream2"] = _voice(0.75, 340.0, 470.0, 650.0, 1100.0, 0.8)
	streams["pain"] = _voice(0.34, 230.0, 150.0, 700.0, 1150.0, 0.7)
	streams["grunt"] = _voice(0.2, 135.0, 95.0, 500.0, 900.0, 0.7)
	streams["die"] = _voice(1.1, 210.0, 70.0, 560.0, 950.0, 0.8)
	streams["saw"] = _saw()
	for i in 20:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 4.0
		p.max_distance = 45.0
		add_child(p)
		pool.append(p)


func play(id: String, pos: Vector3, volume := 0.0, pitch := 1.0) -> void:
	if not streams.has(id) or pool.is_empty():
		return
	var p := pool[next]
	next = (next + 1) % pool.size()
	p.stream = streams[id]
	p.global_position = pos
	p.volume_db = volume
	p.pitch_scale = pitch * randf_range(0.93, 1.07)
	p.play()


func looped(id: String) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = streams[id]
	p.unit_size = 3.0
	return p


func _wav(s: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var peak := 0.001
	for x in s:
		peak = maxf(peak, absf(x))
	var data := PackedByteArray()
	data.resize(s.size() * 2)
	var k := 29000.0 / peak
	for i in s.size():
		data.encode_s16(i * 2, int(s[i] * k))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = s.size()
	return w


func _buf(seconds: float) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	s.resize(int(seconds * RATE))
	return s


func _shot(dur: float, decay: float, thump: float, bright: float) -> AudioStreamWAV:
	var s := _buf(dur)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * bright
		s[i] = clampf(lp * exp(-t * decay) * 1.6 + sin(TAU * thump * t * (1.0 - t)) * exp(-t * decay * 0.55), -1.0, 1.0)
	return _wav(s)


func _boom() -> AudioStreamWAV:
	var s := _buf(1.6)
	var lp := 0.0
	var lp2 := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * (0.02 + 0.4 * exp(-t * 14.0))
		lp2 += (lp - lp2) * 0.4
		s[i] = clampf(lp2 * exp(-t * 2.6) * 5.0 + sin(TAU * 42.0 * t) * exp(-t * 3.5) * 0.8, -1.0, 1.0)
	return _wav(s)


func _splat(dur: float, smooth: float) -> AudioStreamWAV:
	var s := _buf(dur)
	var lp := 0.0
	var gain := 1.0
	for i in s.size():
		var t := float(i) / RATE
		if i % 420 == 0:
			gain = rng.randf_range(0.2, 1.0)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * smooth
		s[i] = lp * gain * exp(-t * 9.0) * minf(1.0, t * 300.0) + sin(TAU * 95.0 * t) * exp(-t * 30.0) * 0.25
	return _wav(s)


func _slash() -> AudioStreamWAV:
	var s := _buf(0.4)
	var lp := 0.0
	var hp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var x := rng.randf_range(-1.0, 1.0)
		lp += (x - lp) * 0.5
		hp += (x - hp) * 0.08
		var swish := (lp - hp) * exp(-pow((t - 0.05) * 30.0, 2.0))
		var wet := hp * 3.0 * exp(-maxf(0.0, t - 0.09) * 14.0) * (1.0 if t > 0.08 else 0.0)
		s[i] = swish + wet * 0.7
	return _wav(s)


func _whoosh(dur: float, smooth: float, level: float) -> AudioStreamWAV:
	var s := _buf(dur)
	var lp := 0.0
	for i in s.size():
		var u := float(i) / s.size()
		lp += (rng.randf_range(-1.0, 1.0) - lp) * (smooth + u * 0.1)
		s[i] = lp * pow(sin(PI * u), 2.0) * level
	return _wav(s)


func _crunch() -> AudioStreamWAV:
	var s := _buf(0.3)
	var lp := 0.0
	var next_click := 0
	var amp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		if i >= next_click:
			amp = rng.randf_range(0.4, 1.0)
			next_click = i + rng.randi_range(200, 900)
		amp *= 0.99
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.6
		s[i] = lp * amp * exp(-t * 8.0) + sin(TAU * 70.0 * t) * exp(-t * 18.0) * 0.4
	return _wav(s)


func _thud() -> AudioStreamWAV:
	var s := _buf(0.22)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.07
		s[i] = sin(TAU * 85.0 * t * (1.0 - t * 1.4)) * exp(-t * 20.0) + lp * exp(-t * 28.0) * 2.0
	return _wav(s)


func _clicks(dur: float, count: int) -> AudioStreamWAV:
	var s := _buf(dur)
	var step := maxi(1, int(float(s.size()) / count))
	for i in s.size():
		var k := float(i % step) / RATE
		s[i] = rng.randf_range(-1.0, 1.0) * exp(-k * 380.0) + sin(TAU * 2100.0 * k) * exp(-k * 200.0) * 0.4
	return _wav(s)


func _clang() -> AudioStreamWAV:
	var s := _buf(0.5)
	for i in s.size():
		var t := float(i) / RATE
		s[i] = (sin(TAU * 820.0 * t) + sin(TAU * 1337.0 * t) * 0.7 + sin(TAU * 2213.0 * t) * 0.5 + sin(TAU * 3391.0 * t) * 0.3) * exp(-t * 11.0)
	return _wav(s)


## A crude human voice: buzzing vocal cords through two mouth resonances.
func _voice(dur: float, f_from: float, f_to: float, form1: float, form2: float, rough: float) -> AudioStreamWAV:
	var s := _buf(dur)
	var phase := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	var r := 0.975
	var c1 := 2.0 * r * cos(TAU * form1 / RATE)
	var c2 := 2.0 * r * cos(TAU * form2 / RATE)
	for i in s.size():
		var t := float(i) / RATE
		var u := float(i) / s.size()
		var f := lerpf(f_from, f_to, u) * (1.0 + 0.035 * sin(TAU * 6.5 * t) + rng.randf_range(-0.03, 0.03) * rough)
		phase = fposmod(phase + f / RATE, 1.0)
		var x := (phase * 2.0 - 1.0) * 0.8 + rng.randf_range(-0.25, 0.25) * rough
		var y1 := x + c1 * a1 - r * r * a2
		a2 = a1
		a1 = y1
		var y2 := x + c2 * b1 - r * r * b2
		b2 = b1
		b1 = y2
		s[i] = (y1 + y2 * 0.6) * minf(1.0, t * 40.0) * minf(1.0, (dur - t) * 9.0)
	return _wav(s)


func _saw() -> AudioStreamWAV:
	var s := _buf(0.5)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.35
		var motor := fposmod(t * 92.0, 1.0) * 2.0 - 1.0
		s[i] = (motor * 0.7 + lp * 0.8) * (0.7 + 0.3 * sin(TAU * 30.0 * t))
	return _wav(s, true)
