class_name SoundManager
extends Node

const SAMPLE_RATE: int = 22050

const SILENT_DB: float = -60.0
const MAX_ONESHOTS: int = 4
const CLIP_COOLDOWN_MS: int = 85
const SILENT_LOOP := Vector2(SILENT_DB, 1.0)

var _loop_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _clip_last_played_ms: Dictionary = {}

var _clip_magnetize_loop: AudioStreamWAV
var _clip_avalanche_loop: AudioStreamWAV
var _clip_slide_loop: AudioStreamWAV
var _clip_air_wind_loop: AudioStreamWAV
var _clip_demagnetize: AudioStreamWAV
var _clip_pulverize: AudioStreamWAV
var _clip_launch: AudioStreamWAV
var _clip_jump: AudioStreamWAV
var _clip_land: AudioStreamWAV
var _clip_circuit_on: AudioStreamWAV
var _clip_circuit_off: AudioStreamWAV
var _clip_jackal_alert: AudioStreamWAV
var _clip_jackal_stun: AudioStreamWAV
var _clip_collect: AudioStreamWAV
var _clip_ring_boost: AudioStreamWAV

var _magnetize: Vector2 = SILENT_LOOP
var _vacuum: Vector2 = SILENT_LOOP
var _slide: Vector2 = SILENT_LOOP
var _air_wind: Vector2 = SILENT_LOOP
var _avalanche: Vector2 = SILENT_LOOP

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 424242
	_synthesize_all_clips()
	_setup_players()


func _process(delta: float) -> void:
	var clip: AudioStreamWAV
	var target: Vector2 = SILENT_LOOP
	if _magnetize.x > SILENT_DB:
		clip = _clip_magnetize_loop
		target = _magnetize
	elif _vacuum.x > SILENT_DB:
		clip = _clip_avalanche_loop
		target = _vacuum
	elif _slide.x > SILENT_DB:
		clip = _clip_slide_loop
		target = _slide
	elif _air_wind.x > SILENT_DB:
		clip = _clip_air_wind_loop
		target = _air_wind
	elif _avalanche.x > SILENT_DB:
		clip = _clip_avalanche_loop
		target = _avalanche

	if _loop_player.playing and _loop_player.stream != clip:
		_loop_player.volume_db = move_toward(_loop_player.volume_db, SILENT_DB, 420.0 * delta)
		if _loop_player.volume_db > -43.0:
			return
		_loop_player.stop()
	if clip == null:
		return
	if not _loop_player.playing:
		_loop_player.stream = clip
		_loop_player.volume_db = SILENT_DB
		_loop_player.pitch_scale = target.y
		_loop_player.play()
	for voice: AudioStreamPlayer in _sfx_players:
		if voice.playing:
			target.x -= 9.0
			break
	_loop_player.volume_db = move_toward(_loop_player.volume_db, target.x, 120.0 * delta)
	_loop_player.pitch_scale = lerpf(_loop_player.pitch_scale, target.y, 1.0 - exp(-14.0 * delta))


func set_magnetize_loop(active: bool, intensity: float = 1.0, height_factor: float = 0.0) -> void:
	_magnetize = Vector2(
		lerpf(-31.0, -19.0, clampf(intensity, 0.0, 1.0)),
		lerpf(0.90, 1.35, clampf(height_factor, 0.0, 1.0))
	) if active and intensity > 0.02 else SILENT_LOOP


func set_avalanche_loop(intensity: float) -> void:
	var c: float = clampf(intensity, 0.0, 1.0)
	_avalanche = Vector2(lerpf(-37.0, -26.0, sqrt(c)), lerpf(0.84, 1.22, c)) if c > 0.02 else SILENT_LOOP


func set_slide_loop(intensity: float, speed_norm: float) -> void:
	_slide = Vector2(
		lerpf(-34.0, -22.0, clampf(intensity, 0.0, 1.0)),
		lerpf(0.85, 1.38, clampf(speed_norm, 0.0, 1.0))
	) if intensity > 0.02 else SILENT_LOOP


func set_air_wind_loop(intensity: float, speed_norm: float) -> void:
	var c: float = clampf(intensity, 0.0, 1.0)
	_air_wind = Vector2(
		lerpf(-32.0, -16.0, c * c * (3.0 - 2.0 * c)),
		lerpf(0.84, 1.24, clampf(speed_norm, 0.0, 1.0))
	) if c > 0.02 else SILENT_LOOP


func set_vacuum_loop(active: bool) -> void:
	_vacuum = Vector2(-21.0, 1.45) if active else SILENT_LOOP


func stop_loops() -> void:
	_magnetize = SILENT_LOOP
	_vacuum = SILENT_LOOP
	_slide = SILENT_LOOP
	_air_wind = SILENT_LOOP
	_avalanche = SILENT_LOOP
	if is_instance_valid(_loop_player):
		_loop_player.stop()
		_loop_player.volume_db = SILENT_DB


func reset_mix() -> void:
	stop_loops()
	for voice: AudioStreamPlayer in _sfx_players:
		if is_instance_valid(voice):
			voice.stop()
	_clip_last_played_ms.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		reset_mix()


func _exit_tree() -> void:
	reset_mix()


func play_deploy() -> void:
	_play_oneshot(_clip_jump, -15.0, 0.72)


func play_demagnetize() -> void:
	_play_oneshot(_clip_demagnetize, -14.0, _rng.randf_range(0.95, 1.06))


func play_pulverize() -> void:
	_play_oneshot(_clip_pulverize, -12.0, _rng.randf_range(0.94, 1.05))


func play_jump() -> void:
	_play_oneshot(_clip_jump, -15.0, _rng.randf_range(0.96, 1.06))


func play_launch(speed: float = 15.0) -> void:
	var strength: float = clampf((speed - 10.0) / 22.0, 0.0, 1.0)
	_play_oneshot(_clip_launch, lerpf(-24.0, -17.0, strength), lerpf(0.94, 1.10, strength))


func play_land(impact_speed: float) -> void:
	var strength: float = clampf((impact_speed - 2.5) / 14.0, 0.05, 1.0)
	var db: float = lerpf(-22.0, -12.0, strength)
	var pitch: float = lerpf(1.12, 0.85, strength)
	_play_oneshot(_clip_land, db, pitch)


func play_circuit(is_powered: bool) -> void:
	if is_powered:
		_play_oneshot(_clip_circuit_on, -13.0, 1.0)
	else:
		_play_oneshot(_clip_circuit_off, -14.0, 1.0)


func play_jackal_alert() -> void:
	_play_oneshot(_clip_jackal_alert, -7.0, _rng.randf_range(0.96, 1.05))


func play_jackal_stun() -> void:
	_play_oneshot(_clip_jackal_stun, -6.0, 1.0)


func play_collect(combo: int = 1) -> void:
	var idx: int = clampi(combo - 1, 0, 12)
	var pentatonic: Array[int] = [0, 2, 4, 7, 9]
	var semitones: float = float((idx / 5) * 12 + pentatonic[idx % 5])
	var pitch: float = pow(2.0, semitones / 12.0)
	_play_oneshot(_clip_collect, -13.0, pitch)


func play_ring_boost() -> void:
	_play_oneshot(_clip_ring_boost, -10.0, 1.0)


func _setup_players() -> void:
	_loop_player = AudioStreamPlayer.new()
	_loop_player.volume_db = SILENT_DB
	add_child(_loop_player)

	for _i: int in range(MAX_ONESHOTS):
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_sfx_players.append(voice)


func _play_oneshot(clip: AudioStreamWAV, volume_db: float, pitch: float) -> void:
	if clip == null:
		return
	var clip_id: int = clip.get_instance_id()
	var now: int = Time.get_ticks_msec()
	if now - int(_clip_last_played_ms.get(clip_id, -CLIP_COOLDOWN_MS)) < CLIP_COOLDOWN_MS:
		return
	for voice: AudioStreamPlayer in _sfx_players:
		if voice.playing:
			continue
		voice.stream = clip
		voice.volume_db = volume_db
		voice.pitch_scale = pitch
		voice.play()
		_clip_last_played_ms[clip_id] = now
		return


func _synthesize_all_clips() -> void:
	_clip_magnetize_loop = _make_magnetize_loop(1.0)
	_clip_avalanche_loop = _make_avalanche_loop(1.2)
	_clip_slide_loop = _make_slide_loop(1.6)
	_clip_air_wind_loop = _make_air_wind_loop(2.4)
	_clip_demagnetize = _make_demagnetize_clip(0.32)
	_clip_pulverize = _make_pulverize_clip(0.55)
	_clip_launch = _make_launch_clip(0.32)
	_clip_jump = _make_jump_clip(0.16)
	_clip_land = _make_land_clip(0.20)
	_clip_circuit_on = _make_circuit_clip(true, 0.42)
	_clip_circuit_off = _make_circuit_clip(false, 0.36)
	_clip_jackal_alert = _make_jackal_alert_clip(0.34)
	_clip_jackal_stun = _make_jackal_stun_clip(0.55)
	_clip_collect = _make_collect_clip(0.18)
	_clip_ring_boost = _make_ring_boost_clip(0.36)


func _build_wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var n: int = samples.size()
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i: int in range(n):
		var v: int = clampi(int(round(clampf(samples[i], -1.0, 1.0) * 32767.0)), -32767, 32767)
		data[i * 2] = v & 0xFF
		data[i * 2 + 1] = (v >> 8) & 0xFF

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	return wav


func _make_magnetize_loop(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var lp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		# Integer multiples of 1 Hz for seamless 1.0s loop
		var hum: float = sin(TAU * 95.0 * t) * 0.45 + sin(TAU * 190.0 * t) * 0.25 + sin(TAU * 285.0 * t) * 0.12
		var wobble: float = 0.85 + 0.15 * sin(TAU * 5.0 * t)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.18)
		var crackle: float = (noise - lp) * 0.12
		samples[i] = clampf(hum * wobble * 0.65 + crackle, -0.95, 0.95)
	return _build_wav(samples, true)


func _make_avalanche_loop(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var lp_rumble: float = 0.0
	var lp_grit: float = 0.0
	var prev_grit: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp_rumble = lerpf(lp_rumble, white, 0.045)
		lp_grit = lerpf(lp_grit, white, 0.28)
		var grit: float = lp_grit - prev_grit * 0.65
		prev_grit = lp_grit
		var swell: float = 0.85 + 0.15 * sin(TAU * 2.5 * t)
		samples[i] = clampf((lp_rumble * 1.45 + grit * 0.42) * swell, -0.95, 0.95)
	# Crossfade ends for seamless loop
	var fade: int = mini(600, n / 8)
	for i: int in range(fade):
		var alpha: float = float(i) / float(fade)
		samples[i] = lerpf(samples[n - fade + i], samples[i], alpha)
	return _build_wav(samples, true)


func _make_slide_loop(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	# Warm pink-noise base + resonant Chamberlin SVF bandpass for silky iron-sand carving.
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var svf_lp: float = 0.0
	var svf_bp: float = 0.0
	var sub_lp: float = 0.0
	var q_inv: float = 0.85
	for i: int in range(n):
		var phase_t: float = float(i) / float(n)
		var white: float = _rng.randf_range(-1.0, 1.0)
		p0 = 0.997 * p0 + white * 0.029
		p1 = 0.985 * p1 + white * 0.032
		p2 = 0.950 * p2 + white * 0.048
		var pink: float = p0 + p1 + p2 + white * 0.018

		var cutoff: float = 480.0 + 95.0 * sin(TAU * 2.0 * phase_t)
		var f: float = minf(2.0 * sin(PI * cutoff / float(SAMPLE_RATE)), 0.85)
		var hp: float = pink - svf_lp - q_inv * svf_bp
		svf_bp += f * hp
		svf_lp += f * svf_bp
		sub_lp = lerpf(sub_lp, pink, 0.032)

		var sig: float = svf_bp * 1.15 + sub_lp * 0.65
		samples[i] = clampf(tanh(sig * 1.35) * 0.82, -0.95, 0.95)
	var fade: int = mini(1400, n / 8)
	for i: int in range(fade):
		var alpha: float = 0.5 - 0.5 * cos(PI * float(i) / float(fade))
		samples[i] = lerpf(samples[n - fade + i], samples[i], alpha)
	return _build_wav(samples, true)


func _make_air_wind_loop(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	# Cinematic 3-layer aerodynamic canyon wind:
	# 1) Warm sub-air body (140-210 Hz 2-pole LP)
	# 2) Breathing mid-air whoosh (280-560 Hz resonant SVF bandpass on slow organic LFO)
	# 3) Delicate silky high-air breath (840-1100 Hz soft SVF bandpass)
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
	var body_lp1: float = 0.0
	var body_lp2: float = 0.0
	var mid_lp: float = 0.0
	var mid_bp: float = 0.0
	var air_lp: float = 0.0
	var air_bp: float = 0.0
	for i: int in range(n):
		var phase_t: float = float(i) / float(n)
		var white: float = _rng.randf_range(-1.0, 1.0)
		p0 = 0.997 * p0 + white * 0.029
		p1 = 0.985 * p1 + white * 0.032
		p2 = 0.950 * p2 + white * 0.048
		var pink: float = p0 + p1 + p2 + white * 0.012

		# Integer-cycle swells for a 100% seamless loop
		var gust_slow: float = 0.5 + 0.5 * sin(TAU * 1.0 * phase_t)
		var gust_mid: float = 0.5 + 0.5 * sin(TAU * 2.0 * phase_t + 1.1)
		var gust: float = gust_slow * 0.65 + gust_mid * 0.35

		# Layer 1: Warm sub-air body
		var body_alpha: float = lerpf(0.038, 0.062, gust)
		body_lp1 = lerpf(body_lp1, pink, body_alpha)
		body_lp2 = lerpf(body_lp2, body_lp1, body_alpha * 1.25)

		# Layer 2: Sweeping resonant aerodynamic whoosh
		var mid_freq: float = lerpf(270.0, 560.0, gust)
		var mid_f: float = minf(2.0 * sin(PI * mid_freq / float(SAMPLE_RATE)), 0.85)
		var mid_hp: float = pink - mid_lp - 0.44 * mid_bp
		mid_bp += mid_f * mid_hp
		mid_lp += mid_f * mid_bp

		# Layer 3: Subtle airy high-frequency canyon shimmer
		var air_freq: float = lerpf(820.0, 1120.0, gust_mid)
		var air_f: float = minf(2.0 * sin(PI * air_freq / float(SAMPLE_RATE)), 0.85)
		var air_hp: float = pink - air_lp - 0.36 * air_bp
		air_bp += air_f * air_hp
		air_lp += air_f * air_bp

		var env: float = lerpf(0.74, 1.0, gust)
		var sig: float = (body_lp2 * 2.35 + mid_bp * 0.92 + air_bp * 0.16) * env
		samples[i] = clampf(tanh(sig * 1.15) * 0.88, -0.95, 0.95)

	var fade: int = mini(3200, n / 6)
	for i: int in range(fade):
		var alpha: float = 0.5 - 0.5 * cos(PI * float(i) / float(fade))
		samples[i] = lerpf(samples[n - fade + i], samples[i], alpha)
	return _build_wav(samples, true)


func _make_demagnetize_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(520.0, 72.0, pow(p, 0.65))
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 18.0, 1.0) * pow(1.0 - p, 1.4)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.25)
		var sig: float = (sin(phase) * 0.6 + sin(phase * 1.5) * 0.22 + lp * 0.35) * env
		samples[i] = clampf(sig, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_pulverize_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(180.0, 42.0, pow(p, 0.5))
		phase += TAU * freq / float(SAMPLE_RATE)
		var thump: float = sin(phase) * pow(1.0 - p, 2.2) * 0.75
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.30)
		var scatter: float = lp * pow(1.0 - p, 1.1) * 0.65
		var metallic: float = sin(TAU * 940.0 * float(i) / float(SAMPLE_RATE)) * exp(-p * 12.0) * 0.32
		samples[i] = clampf((thump + scatter + metallic) * minf(p * 40.0, 1.0), -0.95, 0.95)
	return _build_wav(samples, false)


func _make_jump_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(140.0, 360.0, p)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = sin(PI * p) * (1.0 - p * 0.4)
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.25)
		samples[i] = clampf((sin(phase) * 0.45 + lp * 0.35) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_launch_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var filtered: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(n - 1)
		filtered = lerpf(filtered, _rng.randf_range(-1.0, 1.0), lerpf(0.24, 0.06, t))
		var envelope: float = smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.18, 1.0, t))
		samples[i] = filtered * envelope
	return _build_wav(samples, false)


func _make_land_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(135.0, 48.0, p)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 35.0, 1.0) * pow(1.0 - p, 2.0)
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.18)
		samples[i] = clampf((sin(phase) * 0.65 + lp * 0.55) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_circuit_clip(power_on: bool, duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var f0: float = 330.0 if power_on else 440.0
	var f1: float = 660.0 if power_on else 220.0
	var phase: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(f0, f1, smoothstep(0.0, 0.7, p))
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 24.0, 1.0) * pow(1.0 - p, 1.1)
		samples[i] = clampf((sin(phase) * 0.55 + sin(phase * 2.0) * 0.25) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_jackal_alert_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(420.0, 960.0, p) + sin(p * TAU * 6.0) * 45.0
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 22.0, 1.0) * pow(1.0 - p, 1.2)
		samples[i] = clampf((sin(phase) * 0.5 + sin(phase * 1.5) * 0.3) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_jackal_stun_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var sputter: float = 1.0 if int(p * 14.0) % 2 == 0 else 0.35
		var freq: float = lerpf(620.0, 95.0, p) + sin(p * TAU * 18.0) * 60.0
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 25.0, 1.0) * (1.0 - p * 0.85) * sputter
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.3)
		samples[i] = clampf((sin(phase) * 0.55 + lp * 0.35) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_collect_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var p: float = float(i) / float(n)
		var env: float = minf(p * 60.0, 1.0) * exp(-p * 6.5)
		var ping: float = (
			sin(TAU * 880.0 * t) * 0.52
			+ sin(TAU * 1760.0 * t) * 0.30
			+ sin(TAU * 2640.0 * t) * 0.16 * exp(-p * 5.0)
		)
		samples[i] = clampf(ping * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_ring_boost_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(280.0, 840.0, pow(p, 0.72))
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 28.0, 1.0) * pow(1.0 - p, 1.35)
		var chime: float = sin(phase) * 0.45 + sin(phase * 1.5) * 0.28 + sin(phase * 2.0) * 0.16
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, lerpf(0.12, 0.36, p))
		var whoosh: float = (noise - lp) * 0.32 * sin(PI * p)
		samples[i] = clampf((chime + whoosh) * env, -0.95, 0.95)
	return _build_wav(samples, false)
