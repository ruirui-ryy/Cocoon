class_name SoundManager
extends Node

const SAMPLE_RATE: int = 22050

var _magnetize_player: AudioStreamPlayer
var _avalanche_player: AudioStreamPlayer
var _vacuum_player: AudioStreamPlayer
var _slide_player: AudioStreamPlayer
var _air_wind_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0

var _clip_magnetize_loop: AudioStreamWAV
var _clip_avalanche_loop: AudioStreamWAV
var _clip_slide_loop: AudioStreamWAV
var _clip_demagnetize: AudioStreamWAV
var _clip_pulverize: AudioStreamWAV
var _clip_launch: AudioStreamWAV
var _clip_jump: AudioStreamWAV
var _clip_land: AudioStreamWAV
var _clip_circuit_on: AudioStreamWAV
var _clip_circuit_off: AudioStreamWAV
var _clip_jackal_alert: AudioStreamWAV
var _clip_jackal_stun: AudioStreamWAV

var _mag_target_db: float = -60.0
var _mag_target_pitch: float = 1.0
var _aval_target_db: float = -60.0
var _aval_target_pitch: float = 1.0
var _vacuum_target_db: float = -60.0
var _slide_target_db: float = -60.0
var _slide_target_pitch: float = 1.0
var _air_wind_target_db: float = -60.0
var _air_wind_target_pitch: float = 1.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 424242
	_synthesize_all_clips()
	_setup_players()


func _process(delta: float) -> void:
	_update_loop_player(_magnetize_player, _mag_target_db, _mag_target_pitch, delta, 16.0)
	_update_loop_player(_avalanche_player, _aval_target_db, _aval_target_pitch, delta, 10.0)
	_update_loop_player(_vacuum_player, _vacuum_target_db, 1.45, delta, 24.0)
	_update_loop_player(_slide_player, _slide_target_db, _slide_target_pitch, delta, 14.0)
	_update_loop_player(_air_wind_player, _air_wind_target_db, _air_wind_target_pitch, delta, 10.0)


func set_magnetize_loop(active: bool, intensity: float = 1.0, height_factor: float = 0.0) -> void:
	if active and intensity > 0.02:
		_mag_target_db = lerpf(-22.0, -9.0, clampf(intensity, 0.0, 1.0))
		_mag_target_pitch = lerpf(0.90, 1.35, clampf(height_factor, 0.0, 1.0))
	else:
		_mag_target_db = -60.0


func set_avalanche_loop(intensity: float) -> void:
	var c: float = clampf(intensity, 0.0, 1.0)
	if c > 0.02:
		_aval_target_db = lerpf(-30.0, -5.0, sqrt(c))
		_aval_target_pitch = lerpf(0.84, 1.22, c)
	else:
		_aval_target_db = -60.0


func set_slide_loop(intensity: float, speed_norm: float) -> void:
	var c: float = clampf(intensity, 0.0, 1.0)
	if c > 0.02:
		_slide_target_db = lerpf(-32.0, -10.0, c)
		_slide_target_pitch = lerpf(0.85, 1.38, clampf(speed_norm, 0.0, 1.0))
	else:
		_slide_target_db = -60.0


func set_air_wind_loop(intensity: float, speed_norm: float) -> void:
	if intensity > 0.02:
		_air_wind_target_db = lerpf(-28.0, -11.0, clampf(intensity, 0.0, 1.0))
		_air_wind_target_pitch = lerpf(0.72, 1.35, clampf(speed_norm, 0.0, 1.0))
	else:
		_air_wind_target_db = -60.0


func set_vacuum_loop(active: bool) -> void:
	_vacuum_target_db = -17.0 if active else -60.0


func play_deploy() -> void:
	_play_oneshot(_clip_jump, -9.0, 0.72)


func play_demagnetize() -> void:
	_play_oneshot(_clip_demagnetize, -7.0, _rng.randf_range(0.95, 1.06))


func play_pulverize() -> void:
	_play_oneshot(_clip_pulverize, -4.5, _rng.randf_range(0.94, 1.05))


func play_jump() -> void:
	_play_oneshot(_clip_jump, -10.0, _rng.randf_range(0.96, 1.06))


func play_launch(speed: float = 15.0) -> void:
	var strength: float = clampf((speed - 10.0) / 22.0, 0.0, 1.0)
	_play_oneshot(_clip_launch, lerpf(-22.0, -15.0, strength), lerpf(0.94, 1.10, strength))


func play_land(impact_speed: float) -> void:
	var strength: float = clampf((impact_speed - 2.5) / 14.0, 0.05, 1.0)
	var db: float = lerpf(-22.0, -6.0, strength)
	var pitch: float = lerpf(1.12, 0.85, strength)
	_play_oneshot(_clip_land, db, pitch)


func play_circuit(is_powered: bool) -> void:
	if is_powered:
		_play_oneshot(_clip_circuit_on, -6.0, 1.0)
	else:
		_play_oneshot(_clip_circuit_off, -7.5, 1.0)


func play_jackal_alert() -> void:
	_play_oneshot(_clip_jackal_alert, -7.0, _rng.randf_range(0.96, 1.05))


func play_jackal_stun() -> void:
	_play_oneshot(_clip_jackal_stun, -6.0, 1.0)


func _setup_players() -> void:
	_magnetize_player = AudioStreamPlayer.new()
	_magnetize_player.stream = _clip_magnetize_loop
	_magnetize_player.volume_db = -60.0
	add_child(_magnetize_player)

	_avalanche_player = AudioStreamPlayer.new()
	_avalanche_player.stream = _clip_avalanche_loop
	_avalanche_player.volume_db = -60.0
	add_child(_avalanche_player)

	_vacuum_player = AudioStreamPlayer.new()
	_vacuum_player.stream = _clip_avalanche_loop
	_vacuum_player.volume_db = -60.0
	add_child(_vacuum_player)

	_slide_player = AudioStreamPlayer.new()
	_slide_player.stream = _clip_slide_loop
	_slide_player.volume_db = -60.0
	add_child(_slide_player)

	_air_wind_player = AudioStreamPlayer.new()
	_air_wind_player.stream = _clip_slide_loop
	_air_wind_player.volume_db = -60.0
	add_child(_air_wind_player)

	for _i: int in range(6):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		add_child(p)
		_sfx_players.append(p)


func _update_loop_player(player: AudioStreamPlayer, target_db: float, target_pitch: float, delta: float, rate: float) -> void:
	if player == null:
		return
	if target_db > -55.0:
		if not player.playing:
			player.volume_db = -50.0
			player.play()
		player.volume_db = move_toward(player.volume_db, target_db, rate * 3.0 * delta)
		player.pitch_scale = lerpf(player.pitch_scale, target_pitch, clampf(rate * delta, 0.0, 1.0))
	else:
		if player.playing:
			player.volume_db = move_toward(player.volume_db, -60.0, rate * 4.0 * delta)
			if player.volume_db <= -56.0:
				player.stop()


func _play_oneshot(clip: AudioStreamWAV, volume_db: float, pitch: float) -> void:
	if clip == null or _sfx_players.is_empty():
		return
	var p: AudioStreamPlayer = _sfx_players[_sfx_cursor]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	p.stream = clip
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func _synthesize_all_clips() -> void:
	_clip_magnetize_loop = _make_magnetize_loop(1.0)
	_clip_avalanche_loop = _make_avalanche_loop(1.2)
	_clip_slide_loop = _make_slide_loop(1.0)
	_clip_demagnetize = _make_demagnetize_clip(0.32)
	_clip_pulverize = _make_pulverize_clip(0.55)
	_clip_launch = _make_launch_clip(0.32)
	_clip_jump = _make_jump_clip(0.16)
	_clip_land = _make_land_clip(0.20)
	_clip_circuit_on = _make_circuit_clip(true, 0.42)
	_clip_circuit_off = _make_circuit_clip(false, 0.36)
	_clip_jackal_alert = _make_jackal_alert_clip(0.34)
	_clip_jackal_stun = _make_jackal_stun_clip(0.55)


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
	var lp: float = 0.0
	var hp: float = 0.0
	for i: int in range(n):
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.35)
		hp = lerpf(hp, lp, 0.08)
		samples[i] = clampf((lp - hp) * 1.35, -0.95, 0.95)
	var fade: int = mini(500, n / 8)
	for i: int in range(fade):
		var alpha: float = float(i) / float(fade)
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
