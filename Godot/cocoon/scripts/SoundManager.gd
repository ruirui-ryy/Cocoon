class_name SoundManager
extends Node

const SAMPLE_RATE: int = 22050

var _magnetize_player: AudioStreamPlayer
var _avalanche_player: AudioStreamPlayer
var _slide_player: AudioStreamPlayer
var _vacuum_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0

var _clip_magnetize_loop: AudioStreamWAV
var _clip_avalanche_loop: AudioStreamWAV
var _clip_slide_loop: AudioStreamWAV
var _clip_vacuum_loop: AudioStreamWAV
var _clip_demagnetize: AudioStreamWAV
var _clip_pulverize: AudioStreamWAV
var _clip_jump: AudioStreamWAV
var _clip_land: AudioStreamWAV
var _clip_circuit_on: AudioStreamWAV
var _clip_circuit_off: AudioStreamWAV
var _clip_jackal_alert: AudioStreamWAV
var _clip_jackal_stun: AudioStreamWAV
var _clip_hit: AudioStreamWAV
var _clip_victory: AudioStreamWAV
var _clip_slice: AudioStreamWAV
var _clip_throw: AudioStreamWAV
var _clip_electric_zap: AudioStreamWAV
var _clip_explosion: AudioStreamWAV
var _clip_crystal: AudioStreamWAV
var _clip_armor_break: AudioStreamWAV
var _clip_deploy: AudioStreamWAV
var _clip_shop_buy: AudioStreamWAV

var _mag_target_db: float = -60.0
var _mag_target_pitch: float = 1.0
var _aval_target_db: float = -60.0
var _aval_target_pitch: float = 1.0
var _slide_target_db: float = -60.0
var _slide_target_pitch: float = 1.0
var _vacuum_target_db: float = -60.0
var _vacuum_target_pitch: float = 1.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 424242
	_synthesize_all_clips()
	_setup_players()


func _process(delta: float) -> void:
	_update_loop_player(_magnetize_player, _mag_target_db, _mag_target_pitch, delta, 16.0)
	_update_loop_player(_avalanche_player, _aval_target_db, _aval_target_pitch, delta, 10.0)
	_update_loop_player(_slide_player, _slide_target_db, _slide_target_pitch, delta, 14.0)
	_update_loop_player(_vacuum_player, _vacuum_target_db, _vacuum_target_pitch, delta, 16.0)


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


func set_vacuum_loop(active: bool, intensity: float = 1.0) -> void:
	var c: float = clampf(intensity, 0.0, 1.0)
	if active and c > 0.02:
		_vacuum_target_db = lerpf(-26.0, -9.0, c)
		_vacuum_target_pitch = lerpf(0.88, 1.24, c)
	else:
		_vacuum_target_db = -60.0


func play_demagnetize() -> void:
	_play_oneshot(_clip_demagnetize, -7.0, _rng.randf_range(0.95, 1.06))


func play_pulverize() -> void:
	_play_oneshot(_clip_pulverize, -4.5, _rng.randf_range(0.94, 1.05))


func play_jump() -> void:
	_play_oneshot(_clip_jump, -10.0, _rng.randf_range(0.96, 1.06))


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


func play_hit() -> void:
	_play_oneshot(_clip_hit, -4.5, _rng.randf_range(0.95, 1.05))


func play_victory() -> void:
	_play_oneshot(_clip_victory, -6.0, 1.0)


func play_slice() -> void:
	_play_oneshot(_clip_slice, -4.5, _rng.randf_range(0.96, 1.04))


func play_throw() -> void:
	_play_oneshot(_clip_throw, -5.0, _rng.randf_range(0.95, 1.05))


func play_electric_zap() -> void:
	_play_oneshot(_clip_electric_zap, -4.0, _rng.randf_range(0.94, 1.08))


func play_explosion() -> void:
	_play_oneshot(_clip_explosion, -3.5, _rng.randf_range(0.93, 1.04))


func play_crystal_pickup(combo_pitch: float = 1.0) -> void:
	_play_oneshot(_clip_crystal, -6.5, clampf(combo_pitch, 0.9, 1.45))


func play_armor_break() -> void:
	_play_oneshot(_clip_armor_break, -4.2, _rng.randf_range(0.95, 1.05))


func play_deploy() -> void:
	_play_oneshot(_clip_deploy, -5.5, _rng.randf_range(0.97, 1.04))


func play_shop_buy() -> void:
	_play_oneshot(_clip_shop_buy, -5.5, 1.0)


func _setup_players() -> void:
	_magnetize_player = AudioStreamPlayer.new()
	_magnetize_player.stream = _clip_magnetize_loop
	_magnetize_player.volume_db = -60.0
	add_child(_magnetize_player)

	_avalanche_player = AudioStreamPlayer.new()
	_avalanche_player.stream = _clip_avalanche_loop
	_avalanche_player.volume_db = -60.0
	add_child(_avalanche_player)

	_slide_player = AudioStreamPlayer.new()
	_slide_player.stream = _clip_slide_loop
	_slide_player.volume_db = -60.0
	add_child(_slide_player)

	_vacuum_player = AudioStreamPlayer.new()
	_vacuum_player.stream = _clip_vacuum_loop
	_vacuum_player.volume_db = -60.0
	_vacuum_player.autoplay = true
	_vacuum_player.bus = &"Master"
	add_child(_vacuum_player)

	for _i: int in range(10):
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
	_clip_jump = _make_jump_clip(0.16)
	_clip_land = _make_land_clip(0.20)
	_clip_circuit_on = _make_circuit_clip(true, 0.42)
	_clip_circuit_off = _make_circuit_clip(false, 0.36)
	_clip_jackal_alert = _make_jackal_alert_clip(0.34)
	_clip_jackal_stun = _make_jackal_stun_clip(0.55)
	_clip_hit = _make_hit_clip(0.24)
	_clip_victory = _make_victory_clip(0.62)
	_clip_slice = _make_slice_clip(0.22)
	_clip_throw = _make_throw_clip(0.24)
	_clip_electric_zap = _make_electric_zap_clip(0.32)
	_clip_explosion = _make_explosion_clip(0.55)
	_clip_crystal = _make_crystal_clip(0.20)
	_clip_armor_break = _make_armor_break_clip(0.34)
	_clip_deploy = _make_deploy_clip(0.26)
	_clip_shop_buy = _make_shop_buy_clip(0.28)
	_clip_vacuum_loop = _make_vacuum_loop(1.4)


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


func _make_vacuum_loop(duration: float) -> AudioStreamWAV:
	var n: int = roundi(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var airflow: float = 0.0
	# Carry the filter state across the loop seam by priming it with the same noise.
	for i: int in range(n):
		samples[i] = _rng.randf_range(-1.0, 1.0)
		airflow = lerpf(airflow, samples[i], 0.16)
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var hum: float = sin(TAU * 105.0 * t) * 0.38 + sin(TAU * 210.0 * t) * 0.18
		airflow = lerpf(airflow, samples[i], 0.16)
		samples[i] = clampf(hum + airflow * 0.65, -0.95, 0.95)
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


func _make_hit_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(210.0, 52.0, p)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 45.0, 1.0) * pow(1.0 - p, 1.7)
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.32)
		samples[i] = clampf((sin(phase) * 0.65 + lp * 0.65) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_victory_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var notes: Array[float] = [440.0, 554.37, 659.25, 880.0]
	var phase: float = 0.0
	var chord_phase: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var step_idx: int = clampi(int(p * 4.0), 0, 3)
		var local_p: float = clampf(p * 4.0 - float(step_idx), 0.0, 1.0)
		var f: float = notes[step_idx]
		phase += TAU * f / float(SAMPLE_RATE)
		chord_phase += TAU * (f * 0.5) / float(SAMPLE_RATE)
		var note_env: float = minf(local_p * 24.0, 1.0) * pow(1.0 - local_p * 0.5, 0.9)
		var master_env: float = 1.0 if p < 0.72 else pow(1.0 - (p - 0.72) / 0.28, 1.2)
		samples[i] = clampf((sin(phase) * 0.52 + sin(chord_phase) * 0.26) * note_env * master_env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_slice_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var sub_phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(1650.0, 210.0, pow(p, 0.6))
		phase += TAU * freq / float(SAMPLE_RATE)
		sub_phase += TAU * (freq * 0.35) / float(SAMPLE_RATE)
		var env: float = minf(p * 60.0, 1.0) * pow(1.0 - p, 1.5)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.28)
		var hiss: float = (noise - lp) * 0.45
		samples[i] = clampf((sin(phase) * 0.5 + sin(sub_phase) * 0.3 + hiss) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_throw_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(110.0, 380.0, sqrt(p))
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 32.0, 1.0) * pow(1.0 - p, 1.4)
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.22)
		samples[i] = clampf((sin(phase) * 0.6 + lp * 0.55) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_electric_zap_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var hp_prev: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var mod_f: float = 110.0 + sin(TAU * 42.0 * p) * 55.0
		var carrier_f: float = lerpf(1180.0, 290.0, pow(p, 0.55)) + sin(TAU * mod_f * p) * 260.0
		phase += TAU * carrier_f / float(SAMPLE_RATE)
		var burst: float = 1.0 if int(p * 18.0) % 3 != 2 else 0.35
		var env: float = minf(p * 55.0, 1.0) * pow(1.0 - p, 1.1) * burst
		var w: float = _rng.randf_range(-1.0, 1.0)
		var sizzle: float = (w - hp_prev) * 0.45
		hp_prev = w
		samples[i] = clampf((sin(phase) * 0.55 + sizzle) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_explosion_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = lerpf(165.0, 32.0, pow(p, 0.45))
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 65.0, 1.0) * pow(1.0 - p, 1.65)
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.14)
		samples[i] = clampf((sin(phase) * 0.72 + lp * 0.85) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_crystal_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var p: float = float(i) / float(n)
		var env: float = minf(p * 70.0, 1.0) * exp(-p * 5.2)
		var sig: float = sin(TAU * 1174.66 * t) * 0.52 + sin(TAU * 1760.0 * t) * 0.34 + sin(TAU * 2349.32 * t) * 0.16
		samples[i] = clampf(sig * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_armor_break_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var p: float = float(i) / float(n)
		var freq: float = lerpf(280.0, 68.0, pow(p, 0.5))
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 50.0, 1.0) * pow(1.0 - p, 1.4)
		var clang: float = sin(TAU * 830.0 * t) * 0.32 + sin(TAU * 1290.0 * t) * 0.24
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.32)
		samples[i] = clampf((sin(phase) * 0.55 + clang * exp(-p * 6.0) + lp * 0.45) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_deploy_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var phase: float = 0.0
	for i: int in range(n):
		var p: float = float(i) / float(n)
		var freq: float = 160.0 if p < 0.35 else lerpf(320.0, 640.0, (p - 0.35) / 0.65)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env: float = minf(p * 40.0, 1.0) * pow(1.0 - p, 1.2)
		samples[i] = clampf((sin(phase) * 0.55 + sin(phase * 1.5) * 0.25) * env, -0.95, 0.95)
	return _build_wav(samples, false)


func _make_shop_buy_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var p: float = float(i) / float(n)
		var f: float = 587.33 if p < 0.45 else 880.0
		var local_p: float = p / 0.45 if p < 0.45 else (p - 0.45) / 0.55
		var env: float = minf(local_p * 30.0, 1.0) * exp(-local_p * 3.8)
		samples[i] = clampf((sin(TAU * f * t) * 0.55 + sin(TAU * f * 2.0 * t) * 0.20) * env, -0.95, 0.95)
	return _build_wav(samples, false)
