class_name SoundManager
extends Node

signal shared_cue_requested(cue: int, pitch: float)

enum Cue {
	DEMAGNETIZE, PULVERIZE, JUMP, LAND, CIRCUIT_ON, CIRCUIT_OFF, JACKAL_ALERT,
	JACKAL_STUN, HIT, VICTORY, SLICE, THROW, ELECTRIC_ZAP, EXPLOSION, CRYSTAL,
	ARMOR_BREAK, DEPLOY, SHOP_BUY,
}

const SAMPLE_RATE: int = 22050
const MAX_ONESHOTS := 2
const SILENT_DB := -60.0
const SHARED_CUES: Array[int] = [
	Cue.DEMAGNETIZE, Cue.PULVERIZE, Cue.CIRCUIT_ON, Cue.CIRCUIT_OFF,
	Cue.JACKAL_ALERT, Cue.JACKAL_STUN, Cue.VICTORY, Cue.SLICE, Cue.THROW,
	Cue.ELECTRIC_ZAP, Cue.EXPLOSION, Cue.CRYSTAL, Cue.ARMOR_BREAK, Cue.DEPLOY, Cue.SHOP_BUY,
]

var preferred_tool_source := 0
var _loop_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _cue_clips: Dictionary[int, AudioStreamWAV] = {}
var _cue_last_requested: Dictionary[int, int] = {}
var _cue_last_played: Dictionary[int, int] = {}
var _tools: Dictionary[int, Array] = {}

var _clip_magnetize_loop: AudioStreamWAV
var _clip_avalanche_loop: AudioStreamWAV
var _clip_slide_loop: AudioStreamWAV
var _clip_vacuum_loop: AudioStreamWAV

var _avalanche := Vector2(SILENT_DB, 1.0)
var _slide := Vector2(SILENT_DB, 1.0)

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 424242
	_synthesize_all_clips()
	_setup_players()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED and is_instance_valid(_loop_player):
		reset_mix()


func _exit_tree() -> void:
	if is_instance_valid(_loop_player):
		reset_mix()


func _process(delta: float) -> void:
	var stream: AudioStreamWAV = null
	var target := Vector2(SILENT_DB, 1.0)
	var source := preferred_tool_source
	if _tools.has(source) or (_slide.x == SILENT_DB and not _tools.is_empty()):
		if not _tools.has(source):
			source = _tools.keys()[0]
		var state: Array = _tools[source]
		stream = _clip_vacuum_loop if state[0] == 2 else _clip_magnetize_loop
		target = state[1]
		if source != preferred_tool_source:
			target.x -= 10.0
	elif _slide.x > SILENT_DB:
		stream = _clip_slide_loop
		target = _slide
	elif _avalanche.x > SILENT_DB:
		stream = _clip_avalanche_loop
		target = _avalanche

	for voice: AudioStreamPlayer in _sfx_players:
		if voice.playing:
			target.x -= 9.0
			break

	if stream != _loop_player.stream:
		var next_db := move_toward(_loop_player.volume_db, SILENT_DB, 420.0 * delta)
		_loop_player.volume_db = next_db
		if _loop_player.playing and next_db > -43.0:
			return
		_loop_player.stop()
		_loop_player.stream = stream
		if stream != null:
			_loop_player.volume_db = -44.0
			_loop_player.pitch_scale = target.y
			_loop_player.play()
	elif stream != null:
		if not _loop_player.playing:
			_loop_player.play()
		_loop_player.volume_db = lerpf(_loop_player.volume_db, target.x, minf(1.0, delta * 18.0))
		_loop_player.pitch_scale = lerpf(_loop_player.pitch_scale, target.y, minf(1.0, delta * 14.0))


func set_magnetize_loop(active: bool, intensity: float = 1.0, height_factor: float = 0.0, source: int = 0) -> void:
	var gain := lerpf(-31.0, -19.0, clampf(intensity, 0.0, 1.0))
	_set_tool(source, 1, active and intensity > 0.02, Vector2(gain, lerpf(0.90, 1.30, clampf(height_factor, 0.0, 1.0))))


func set_vacuum_loop(active: bool, intensity: float = 1.0, source: int = 0) -> void:
	var gain := lerpf(-33.0, -19.0, clampf(intensity, 0.0, 1.0))
	_set_tool(source, 2, active and intensity > 0.02, Vector2(gain, lerpf(0.88, 1.20, clampf(intensity, 0.0, 1.0))))


func _set_tool(source: int, kind: int, active: bool, mix: Vector2) -> void:
	if active:
		_tools[source] = [kind, mix]
	elif _tools.has(source) and _tools[source][0] == kind:
		_tools.erase(source)


func tool_mix(source: int) -> Array:
	return _tools.get(source, [])


func apply_tool_mix(source: int, state: Array) -> void:
	if state.is_empty():
		_tools.erase(source)
	else:
		_tools[source] = state


func clear_tool_mix(source: int) -> void:
	_tools.erase(source)


func set_avalanche_loop(intensity: float) -> void:
	var weight := clampf(intensity, 0.0, 1.0)
	_avalanche = Vector2(lerpf(-37.0, -25.0, sqrt(weight)), lerpf(0.84, 1.15, weight)) if weight > 0.05 else Vector2(SILENT_DB, 1.0)


func set_slide_loop(intensity: float, speed_norm: float) -> void:
	var weight := clampf(intensity, 0.0, 1.0)
	_slide = Vector2(lerpf(-34.0, -22.0, weight), lerpf(0.85, 1.28, clampf(speed_norm, 0.0, 1.0))) if weight > 0.04 else Vector2(SILENT_DB, 1.0)


func stop_loops() -> void:
	_tools.clear()
	_avalanche = Vector2(SILENT_DB, 1.0)
	_slide = Vector2(SILENT_DB, 1.0)
	_loop_player.stop()
	_loop_player.stream = null


func reset_mix() -> void:
	stop_loops()
	for voice: AudioStreamPlayer in _sfx_players:
		voice.stop()
		voice.stream = null
	_cue_last_requested.clear()
	_cue_last_played.clear()


func play_demagnetize() -> void:
	_play_cue(Cue.DEMAGNETIZE, _rng.randf_range(0.95, 1.06))


func play_pulverize() -> void:
	_play_cue(Cue.PULVERIZE, _rng.randf_range(0.94, 1.05))


func play_jump() -> void:
	_play_cue(Cue.JUMP, _rng.randf_range(0.96, 1.06))


func play_land(impact_speed: float) -> void:
	var strength: float = clampf((impact_speed - 2.5) / 14.0, 0.05, 1.0)
	var pitch: float = lerpf(1.12, 0.85, strength)
	_play_cue(Cue.LAND, pitch, lerpf(-17.0, -6.0, strength))


func play_circuit(is_powered: bool) -> void:
	if is_powered:
		_play_cue(Cue.CIRCUIT_ON, 1.0)
	else:
		_play_cue(Cue.CIRCUIT_OFF, 1.0)


func play_jackal_alert() -> void:
	_play_cue(Cue.JACKAL_ALERT, _rng.randf_range(0.96, 1.05))


func play_jackal_stun() -> void:
	_play_cue(Cue.JACKAL_STUN, 1.0)


func play_hit() -> void:
	_play_cue(Cue.HIT, _rng.randf_range(0.95, 1.05))


func play_victory() -> void:
	_play_cue(Cue.VICTORY, 1.0)


func play_slice() -> void:
	_play_cue(Cue.SLICE, _rng.randf_range(0.96, 1.04))


func play_throw() -> void:
	_play_cue(Cue.THROW, _rng.randf_range(0.95, 1.05))


func play_electric_zap() -> void:
	_play_cue(Cue.ELECTRIC_ZAP, _rng.randf_range(0.94, 1.08))


func play_explosion() -> void:
	_play_cue(Cue.EXPLOSION, _rng.randf_range(0.93, 1.04))


func play_crystal_pickup(combo_pitch: float = 1.0) -> void:
	_play_cue(Cue.CRYSTAL, clampf(combo_pitch, 0.9, 1.45))


func play_armor_break() -> void:
	_play_cue(Cue.ARMOR_BREAK, _rng.randf_range(0.95, 1.05))


func play_deploy() -> void:
	_play_cue(Cue.DEPLOY, _rng.randf_range(0.97, 1.04))


func play_shop_buy() -> void:
	_play_cue(Cue.SHOP_BUY, 1.0)


func _setup_players() -> void:
	_loop_player = AudioStreamPlayer.new()
	_loop_player.volume_db = SILENT_DB
	add_child(_loop_player)
	for i: int in range(MAX_ONESHOTS):
		var voice := AudioStreamPlayer.new()
		voice.max_polyphony = 1
		_sfx_players.append(voice)
		add_child(voice)


func _play_cue(cue: int, pitch: float, offset_db: float = 0.0) -> void:
	var now := Time.get_ticks_msec()
	if cue in SHARED_CUES and now - _cue_last_requested.get(cue, -1000) >= _cue_interval(cue):
		_cue_last_requested[cue] = now
		shared_cue_requested.emit(cue, pitch)
	_mix_cue(cue, pitch, offset_db, now)


func play_shared_cue(cue: int, pitch: float) -> void:
	if cue in SHARED_CUES:
		_mix_cue(cue, pitch, 0.0, Time.get_ticks_msec())


func _mix_cue(cue: int, pitch: float, offset_db: float, now: int) -> void:
	if now - _cue_last_played.get(cue, -1000) < _cue_interval(cue):
		return
	var priority := _cue_priority(cue)
	var voice: AudioStreamPlayer
	var active := 0
	for candidate: AudioStreamPlayer in _sfx_players:
		if not candidate.playing:
			voice = candidate
		else:
			active += 1
			if candidate.stream == _cue_clips[cue]:
				return
	if voice == null:
		for candidate: AudioStreamPlayer in _sfx_players:
			var existing_priority: int = candidate.get_meta("priority", 0)
			if existing_priority < priority and (voice == null or existing_priority < int(voice.get_meta("priority"))):
				voice = candidate
	if voice == null:
		return
	_cue_last_played[cue] = now
	voice.stop()
	voice.set_meta("priority", priority)
	voice.stream = _cue_clips[cue]
	voice.volume_db = -13.0 + offset_db - (4.0 if active > 0 else 0.0)
	voice.pitch_scale = clampf(pitch, 0.85, 1.50)
	voice.play()


func _cue_interval(cue: int) -> int:
	return 180 if cue in [Cue.CRYSTAL, Cue.ELECTRIC_ZAP, Cue.EXPLOSION, Cue.JACKAL_ALERT] else 100


func _cue_priority(cue: int) -> int:
	if cue in [Cue.HIT, Cue.EXPLOSION, Cue.VICTORY]:
		return 3
	if cue in [Cue.JUMP, Cue.LAND, Cue.CRYSTAL]:
		return 1
	return 2


func _synthesize_all_clips() -> void:
	_clip_magnetize_loop = _make_magnetize_loop(1.0)
	_clip_avalanche_loop = _make_avalanche_loop(1.2)
	_clip_slide_loop = _make_slide_loop(1.0)
	_cue_clips[Cue.DEMAGNETIZE] = _make_demagnetize_clip(0.32)
	_cue_clips[Cue.PULVERIZE] = _make_pulverize_clip(0.55)
	_cue_clips[Cue.JUMP] = _make_jump_clip(0.16)
	_cue_clips[Cue.LAND] = _make_land_clip(0.20)
	_cue_clips[Cue.CIRCUIT_ON] = _make_circuit_clip(true, 0.42)
	_cue_clips[Cue.CIRCUIT_OFF] = _make_circuit_clip(false, 0.36)
	_cue_clips[Cue.JACKAL_ALERT] = _make_jackal_alert_clip(0.34)
	_cue_clips[Cue.JACKAL_STUN] = _make_jackal_stun_clip(0.55)
	_cue_clips[Cue.HIT] = _make_hit_clip(0.24)
	_cue_clips[Cue.VICTORY] = _make_victory_clip(0.62)
	_cue_clips[Cue.SLICE] = _make_slice_clip(0.22)
	_cue_clips[Cue.THROW] = _make_throw_clip(0.24)
	_cue_clips[Cue.ELECTRIC_ZAP] = _make_electric_zap_clip(0.32)
	_cue_clips[Cue.EXPLOSION] = _make_explosion_clip(0.55)
	_cue_clips[Cue.CRYSTAL] = _make_crystal_clip(0.20)
	_cue_clips[Cue.ARMOR_BREAK] = _make_armor_break_clip(0.34)
	_cue_clips[Cue.DEPLOY] = _make_deploy_clip(0.26)
	_cue_clips[Cue.SHOP_BUY] = _make_shop_buy_clip(0.28)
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
