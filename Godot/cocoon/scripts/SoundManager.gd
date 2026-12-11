class_name SoundManager
extends Node

const UserSettings = preload("res://scripts/ui/UserSettings.gd")
const BGM_EXPLORE_PATH := "res://assets/audio/bgm_explore.ogg"
const BGM_BOSS_PATH := "res://assets/audio/bgm_boss.ogg"
const BGM_BASE_DB := -6.0
const BGM_MUTE_DB := -80.0

var _equipment_clips: Dictionary = {}
var _mag_tether_player: AudioStreamPlayer
var _mag_tether_clip: AudioStreamWAV

const SAMPLE_RATE: int = 22050

const SILENT_DB: float = -60.0
const MAX_ONESHOTS: int = 4
const INITIAL_ONESHOTS: int = 2
const CLIP_COOLDOWN_MS: int = 85
const SILENT_LOOP := Vector2(SILENT_DB, 1.0)
const CLIP_FIELDS := [
	&"_clip_magnetize_loop", &"_clip_avalanche_loop", &"_clip_slide_loop", &"_clip_air_wind_loop",
	&"_clip_demagnetize", &"_clip_pulverize", &"_clip_launch", &"_clip_jump", &"_clip_land",
	&"_clip_circuit_on", &"_clip_circuit_off", &"_clip_jackal_alert", &"_clip_jackal_stun",
	&"_clip_collect", &"_clip_ring_boost", &"_clip_cannon_charge_loop", &"_clip_charge_ready",
	&"_clip_shatter_shotgun", &"_mag_tether_clip", &"_clip_armor_break", &"_clip_throw",
	&"_clip_hit_tick", &"_clip_kill_confirm", &"_equipment_clips",
]

static var _shared_clips := {}
static var _shared_bgm_streams := {}

var _bgm_explore_player: AudioStreamPlayer
var _bgm_boss_player: AudioStreamPlayer
var _bgm_mode: StringName = &"explore"
var _bgm_active: bool = false
var _bgm_boss_mix: float = 0.0

var _charge_player: AudioStreamPlayer
var _charge_active: bool = false
var _charge_mix := Vector2(-27.0, 1.0)
var _clip_cannon_charge_loop: AudioStreamWAV
var _hitmarker_player: AudioStreamPlayer
var _clip_hit_tick: AudioStreamWAV
var _clip_kill_confirm: AudioStreamWAV
var _last_hit_tick_ms: int = 0
var _clip_charge_ready: AudioStreamWAV
var _clip_shatter_shotgun: AudioStreamWAV
var _clip_armor_break: AudioStreamWAV
var _clip_throw: AudioStreamWAV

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
	if _shared_clips.is_empty():
		_rng.seed = 424242
		_synthesize_all_clips()
		for field: StringName in CLIP_FIELDS:
			_shared_clips[field] = get(field)
	else:
		for field: StringName in CLIP_FIELDS:
			set(field, _shared_clips[field])
	_setup_players()
	_setup_bgm()


func _process(delta: float) -> void:
	_update_bgm(delta)
	_update_charge_voice(delta)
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


func start_bgm() -> void:
	if _bgm_explore_player == null:
		_setup_bgm()
	_bgm_active = true
	_bgm_mode = &"explore"
	if _bgm_explore_player != null and _bgm_explore_player.stream != null and not _bgm_explore_player.playing:
		_bgm_explore_player.play()
	if _bgm_boss_player != null and _bgm_boss_player.stream != null and not _bgm_boss_player.playing:
		_bgm_boss_player.play()
	_apply_bgm_volumes()


func set_bgm_mode(mode: StringName) -> void:
	_bgm_mode = &"boss" if mode == &"boss" else &"explore"
	if _bgm_active:
		_apply_bgm_volumes()


func _setup_bgm() -> void:
	if _bgm_explore_player != null:
		return
	UserSettings.ensure_loaded()
	_bgm_explore_player = AudioStreamPlayer.new()
	_bgm_explore_player.name = "BgmExplorePlayer"
	_bgm_explore_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_bgm_explore_player.volume_db = BGM_MUTE_DB
	_bgm_explore_player.stream = _load_bgm_stream(BGM_EXPLORE_PATH)
	add_child(_bgm_explore_player)

	_bgm_boss_player = AudioStreamPlayer.new()
	_bgm_boss_player.name = "BgmBossPlayer"
	_bgm_boss_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_bgm_boss_player.volume_db = BGM_MUTE_DB
	_bgm_boss_player.stream = _load_bgm_stream(BGM_BOSS_PATH)
	add_child(_bgm_boss_player)


func _load_bgm_stream(res_path: String) -> AudioStream:
	if _shared_bgm_streams.has(res_path):
		return _shared_bgm_streams[res_path]
	var stream: AudioStream = null
	var global_path := ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(global_path):
		var ogg := AudioStreamOggVorbis.load_from_file(global_path)
		if ogg != null:
			ogg.loop = true
			stream = ogg
	if stream == null and ResourceLoader.exists(res_path):
		var loaded := ResourceLoader.load(res_path)
		if loaded is AudioStream:
			if loaded is AudioStreamOggVorbis:
				(loaded as AudioStreamOggVorbis).loop = true
			elif loaded is AudioStreamMP3:
				(loaded as AudioStreamMP3).loop = true
			stream = loaded
	_shared_bgm_streams[res_path] = stream
	return stream


func _update_bgm(delta: float) -> void:
	if not _bgm_active:
		return
	var target_mix := 1.0 if (_bgm_mode == &"boss" and _bgm_boss_player != null and _bgm_boss_player.stream != null) else 0.0
	_bgm_boss_mix = move_toward(_bgm_boss_mix, target_mix, delta / 1.4)
	_apply_bgm_volumes()


func _apply_bgm_volumes() -> void:
	if _bgm_explore_player == null:
		return
	var master := clampf(UserSettings.bgm_volume, 0.0, 1.0)
	var explore_gain := master * (1.0 - _bgm_boss_mix)
	var boss_gain := master * _bgm_boss_mix
	_bgm_explore_player.volume_db = (BGM_BASE_DB + linear_to_db(explore_gain)) if explore_gain > 0.002 else BGM_MUTE_DB
	if _bgm_boss_player != null:
		_bgm_boss_player.volume_db = (BGM_BASE_DB + linear_to_db(boss_gain)) if boss_gain > 0.002 else BGM_MUTE_DB


func set_air_wind_loop(intensity: float, speed_norm: float) -> void:
	var c: float = clampf(intensity, 0.0, 1.0)
	_air_wind = Vector2(
		lerpf(-36.0, -24.0, c * c * (3.0 - 2.0 * c)),
		lerpf(0.92, 1.24, clampf(speed_norm, 0.0, 1.0))
	) if c > 0.05 else SILENT_LOOP


func set_vacuum_loop(active: bool) -> void:
	_vacuum = Vector2(-21.0, 1.45) if active else SILENT_LOOP


func stop_loops() -> void:
	set_mag_tether_loop(false)
	_charge_active = false
	if is_instance_valid(_charge_player):
		_charge_player.stop()
		_charge_player.volume_db = SILENT_DB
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
	if is_instance_valid(_hitmarker_player):
		_hitmarker_player.stop()
	_clip_last_played_ms.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		reset_mix()


func _exit_tree() -> void:
	reset_mix()
	for child in get_children():
		if child is AudioStreamPlayer:
			child.stream = null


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
	_mag_tether_player = AudioStreamPlayer.new()
	_mag_tether_player.stream = _mag_tether_clip
	_mag_tether_player.volume_db = -25.0
	add_child(_mag_tether_player)
	_charge_player = AudioStreamPlayer.new()
	_charge_player.volume_db = SILENT_DB
	add_child(_charge_player)
	_hitmarker_player = AudioStreamPlayer.new()
	_hitmarker_player.max_polyphony = 3
	_hitmarker_player.volume_db = -4.5
	add_child(_hitmarker_player)
	_loop_player = AudioStreamPlayer.new()
	_loop_player.volume_db = SILENT_DB
	add_child(_loop_player)

	for _i: int in range(INITIAL_ONESHOTS):
		_add_oneshot_voice()


func _add_oneshot_voice() -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	add_child(voice)
	_sfx_players.append(voice)
	return voice


func _play_oneshot(clip: AudioStreamWAV, volume_db: float, pitch: float) -> void:
	if clip == null:
		return
	var clip_id: int = clip.get_instance_id()
	var now: int = Time.get_ticks_msec()
	if now - int(_clip_last_played_ms.get(clip_id, -CLIP_COOLDOWN_MS)) < CLIP_COOLDOWN_MS:
		return
	var available: AudioStreamPlayer
	for voice: AudioStreamPlayer in _sfx_players:
		if not voice.playing:
			available = voice
			break
	if available == null and _sfx_players.size() < MAX_ONESHOTS:
		available = _add_oneshot_voice()
	if available == null:
		return
	available.stream = clip
	available.volume_db = volume_db
	available.pitch_scale = pitch
	available.play()
	_clip_last_played_ms[clip_id] = now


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

	_clip_cannon_charge_loop = _make_cannon_charge_loop(1.0)
	_clip_charge_ready = _make_charge_ready_clip(0.15)
	_clip_shatter_shotgun = _make_shatter_shotgun_clip(0.42)
	_equipment_clips[&"forge"] = _make_equipment_chirp(0.33, 165.0, 330.0, 0.58)
	_equipment_clips[&"cool"] = _make_equipment_chirp(0.27, 580.0, 135.0, 0.16)
	_equipment_clips[&"impact_slam"] = _make_impact_slam_clip()
	_equipment_clips[&"ricochet"] = _make_equipment_chirp(0.23, 960.0, 570.0, 0.77)
	_equipment_clips[&"latch"] = _make_equipment_chirp(0.17, 220.0, 710.0, 0.18)
	_equipment_clips[&"release"] = _make_equipment_chirp(0.16, 390.0, 82.0, 0.09)
	var hum := PackedFloat32Array()
	hum.resize(SAMPLE_RATE)
	for i in range(hum.size()):
		var t := float(i) / SAMPLE_RATE
		var beat := 0.78 + sin(TAU * 11.0 * t) * 0.22
		hum[i] = (sin(TAU * 96.0 * t) * 0.40 + sin(TAU * 248.0 * t) * 0.15) * beat
	_mag_tether_clip = _build_wav(hum, true)
	_clip_armor_break = _make_armor_break_clip(0.34)
	_clip_throw = _make_throw_clip(0.24)
	_clip_hit_tick = _make_hit_tick_clip(0.05)
	_clip_kill_confirm = _make_kill_confirm_clip(0.14)


func _build_wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var n: int = samples.size()
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i: int in range(n):
		var v: int = clampi(int(round(clampf(samples[i], -1.0, 1.0) * 32767.0)), -32767, 32767)
		data.encode_s16(i * 2, v)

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
	# Clean, light, high-passed silky breeze (ZERO muddy low-frequency rumble!).
	var p0: float = 0.0
	var p1: float = 0.0
	var p2: float = 0.0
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
		var pink: float = p0 + p1 + p2 + white * 0.015

		var gust_slow: float = 0.5 + 0.5 * sin(TAU * 1.0 * phase_t)
		var gust_mid: float = 0.5 + 0.5 * sin(TAU * 2.0 * phase_t + 1.1)
		var gust: float = gust_slow * 0.65 + gust_mid * 0.35

		# Silky mid-high breeze (520-860 Hz)
		var mid_freq: float = lerpf(520.0, 860.0, gust)
		var mid_f: float = minf(2.0 * sin(PI * mid_freq / float(SAMPLE_RATE)), 0.85)
		var mid_hp: float = pink - mid_lp - 0.62 * mid_bp
		mid_bp += mid_f * mid_hp
		mid_lp += mid_f * mid_bp

		# Delicate airy shimmer (1150-1650 Hz)
		var air_freq: float = lerpf(1150.0, 1650.0, gust_mid)
		var air_f: float = minf(2.0 * sin(PI * air_freq / float(SAMPLE_RATE)), 0.85)
		var air_hp: float = pink - air_lp - 0.55 * air_bp
		air_bp += air_f * air_hp
		air_lp += air_f * air_bp

		var env: float = lerpf(0.76, 1.0, gust)
		var sig: float = (mid_bp * 0.85 + air_bp * 0.32) * env
		samples[i] = clampf(tanh(sig * 1.1) * 0.72, -0.95, 0.95)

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
	# Crisp upward airy whoosh + soft harmonic shimmer (no low-frequency thump).
	var svf_lp: float = 0.0
	var svf_bp: float = 0.0
	var phase: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(n - 1)
		var white: float = _rng.randf_range(-1.0, 1.0)
		var cutoff: float = lerpf(600.0, 1800.0, t)
		var f: float = minf(2.0 * sin(PI * cutoff / float(SAMPLE_RATE)), 0.85)
		var hp: float = white - svf_lp - 0.55 * svf_bp
		svf_bp += f * hp
		svf_lp += f * svf_bp
		var tone_freq: float = lerpf(380.0, 760.0, t * t)
		phase += TAU * tone_freq / float(SAMPLE_RATE)
		var envelope: float = smoothstep(0.0, 0.12, t) * pow(1.0 - t, 1.5)
		samples[i] = clampf((svf_bp * 0.55 + sin(phase) * 0.16) * envelope, -0.95, 0.95)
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

func play_charge_ready() -> void:
	_play_oneshot(_clip_charge_ready, -9.0, _rng.randf_range(0.99, 1.01))


func play_shatter_shotgun(power: float = 1.0) -> void:
	var ratio := clampf(power, 0.0, 1.0)
	_play_oneshot(_clip_shatter_shotgun, lerpf(-8.0, -4.0, ratio), lerpf(0.94, 1.06, ratio))


func play_armor_break() -> void:
	_play_oneshot(_clip_armor_break, -9.0, _rng.randf_range(0.95, 1.05))


func play_throw() -> void:
	_play_oneshot(_clip_throw, -8.0, _rng.randf_range(0.95, 1.05))


func set_cannon_charge_loop(active: bool, charge_ratio: float = 0.0, kinetic_ratio: float = 0.0) -> void:
	_charge_active = active
	var c := clampf(charge_ratio, 0.0, 1.0)
	_charge_mix = Vector2(
		lerpf(-28.0, -11.0, c * c),
		lerpf(0.78, 1.88, c) + clampf(kinetic_ratio, 0.0, 1.0) * 0.06
	)


func _update_charge_voice(delta: float) -> void:
	if not is_instance_valid(_charge_player):
		return
	if _charge_active:
		if not _charge_player.playing:
			_charge_player.stream = _clip_cannon_charge_loop
			_charge_player.volume_db = SILENT_DB
			_charge_player.pitch_scale = _charge_mix.y
			_charge_player.play()
		_charge_player.volume_db = lerpf(_charge_player.volume_db, _charge_mix.x, minf(1.0, delta * 20.0))
		_charge_player.pitch_scale = lerpf(_charge_player.pitch_scale, _charge_mix.y, minf(1.0, delta * 12.0))
	elif _charge_player.playing:
		_charge_player.volume_db = move_toward(_charge_player.volume_db, SILENT_DB, 260.0 * delta)
		if _charge_player.volume_db <= -45.0:
			_charge_player.stop()

func play_hit_confirm(combo_count: int = 1, armored: bool = false, killed: bool = false) -> void:
	if not is_instance_valid(_hitmarker_player):
		return
	var now := Time.get_ticks_msec()
	if not killed and now - _last_hit_tick_ms < 24:
		return
	_last_hit_tick_ms = now
	var pitch := clampf(0.96 + float(maxi(combo_count - 1, 0)) * 0.055, 0.96, 1.30)
	if armored and not killed:
		pitch = clampf(pitch + 0.10, 0.96, 1.38)
	_hitmarker_player.stream = _clip_kill_confirm if killed else _clip_hit_tick
	_hitmarker_player.volume_db = -2.0 if killed else -4.5
	_hitmarker_player.pitch_scale = pitch
	_hitmarker_player.play()

## Integer-cycle partials keep the one-second charge loop seamless.
func _make_cannon_charge_loop(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var base := 110.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var saw := 0.0
		for h: int in range(1, 9):
			var sign_flip := 1.0 if h % 2 == 1 else -1.0
			saw += sin(TAU * base * float(h) * t) / float(h) * sign_flip
		var whine_phase: float = TAU * 1320.0 * t + 0.8 * sin(TAU * 5.0 * t)
		var whine: float = sin(whine_phase) * 0.18 + sin(whine_phase * 0.5) * 0.10
		var rumble: float = sin(TAU * 55.0 * t) * 0.22
		var tremolo: float = 0.72 + 0.28 * sin(TAU * 4.0 * t)
		samples[i] = clampf((saw * 0.17 + whine + rumble) * tremolo * 0.52, -0.9, 0.9)
	return _build_wav(samples, true)

func _make_hit_tick_clip(duration: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(roundi(duration * SAMPLE_RATE))
	var previous := 0.0
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var noise := _rng.randf_range(-1.0, 1.0)
		var snap := (noise - previous) * 0.13 * exp(-320.0 * t)
		previous = noise
		samples[i] = (0.38 * sin(TAU * 2600 * t) + 0.23 * sin(TAU * 4100 * t)) * exp(-145 * t) + 0.16 * sin(TAU * 580 * t) * exp(-300 * t) + snap
	return _build_wav(samples, false)

func _make_kill_confirm_clip(duration: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(roundi(duration * SAMPLE_RATE))
	for i in samples.size():
		var t := float(i) / SAMPLE_RATE
		var ding := 0.40 * sin(TAU * 1760 * t) + 0.24 * sin(TAU * 2637 * t) + 0.08 * sin(TAU * 3520 * t)
		samples[i] = ding * exp(-52 * t) + 0.22 * sin(TAU * 145 * t) * exp(-145 * t)
	return _build_wav(samples, false)

func _make_charge_ready_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var second_hit := 0.052
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var sig := 0.0
		sig += sin(TAU * 2637.0 * t) * 0.40 * exp(-t * 42.0)
		sig += sin(TAU * 1975.5 * t) * 0.26 * exp(-t * 30.0)
		sig += sin(TAU * 3951.0 * t) * 0.14 * exp(-t * 60.0)
		var t2: float = t - second_hit
		if t2 > 0.0:
			sig += sin(TAU * 3520.0 * t2) * 0.34 * exp(-t2 * 52.0)
			sig += sin(TAU * 5274.0 * t2) * 0.12 * exp(-t2 * 70.0)
		var click: float = _rng.randf_range(-1.0, 1.0) * exp(-t * 190.0) * 0.30
		samples[i] = clampf((sig + click) * 0.85, -0.95, 0.95)
	return _build_wav(samples, false)

func _make_shatter_shotgun_clip(duration: float) -> AudioStreamWAV:
	var n: int = int(duration * SAMPLE_RATE)
	var samples: PackedFloat32Array = PackedFloat32Array()
	samples.resize(n)
	var shards: Array[Vector3] = []  # start_time, freq, gain
	for k: int in range(7):
		shards.append(Vector3(_rng.randf_range(0.008, 0.10), _rng.randf_range(1750.0, 4300.0), _rng.randf_range(0.10, 0.26)))
	var phase: float = 0.0
	var lp: float = 0.0
	for i: int in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var p: float = float(i) / float(n)
		var freq: float = lerpf(190.0, 34.0, pow(minf(p * 2.4, 1.0), 0.45))
		phase += TAU * freq / float(SAMPLE_RATE)
		var thump: float = sin(phase) * exp(-t * 10.5) * 0.78
		var noise: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.42)
		var crack: float = (noise - lp * 0.35) * exp(-t * 34.0) * 0.55
		var grit: float = lp * exp(-t * 7.0) * 0.38
		var ring := 0.0
		for shard: Vector3 in shards:
			var st: float = t - shard.x
			if st > 0.0:
				ring += sin(TAU * shard.y * st) * shard.z * exp(-st * 21.0)
		samples[i] = clampf((thump + crack + grit + ring) * 0.82, -0.95, 0.95)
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

func play_harden_forge() -> void:
	_play_oneshot(_equipment_clips.get(&"forge"), -8.0, 1.0)


func play_harden_release() -> void:
	_play_oneshot(_equipment_clips.get(&"cool"), -10.0, 1.0)


func _make_impact_slam_clip() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(roundi(0.24 * SAMPLE_RATE))
	var phase := 0.0
	var previous_noise := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7291
	for i: int in range(samples.size()):
		var time := float(i) / SAMPLE_RATE
		phase += TAU * (44.0 + 104.0 * exp(-time * 29.0)) / SAMPLE_RATE
		var noise := rng.randf_range(-1.0, 1.0)
		var crunch := (noise - previous_noise) * exp(-time * 65.0) * 0.20
		var ring := (sin(TAU * 312.0 * time) + sin(TAU * 793.0 * time) * 0.45) * exp(-time * 28.0) * 0.21
		samples[i] = (sin(phase) * exp(-time * 20.0) * 0.62 + crunch + ring) * minf(time * 900.0, 1.0)
		previous_noise = noise
	return _build_wav(samples, false)


func play_impact_slam(intensity: float = 1.0) -> void:
	var strength := clampf(intensity, 0.0, 1.0)
	_play_oneshot(_equipment_clips.get(&"impact_slam"), lerpf(-15.0, -5.0, strength), lerpf(1.12, 0.88, strength))


func play_harden_ricochet() -> void:
	_play_oneshot(_equipment_clips.get(&"ricochet"), -7.0, 1.0)


func play_mag_latch() -> void:
	_play_oneshot(_equipment_clips.get(&"latch"), -9.0, 1.0)


func play_mag_release() -> void:
	_play_oneshot(_equipment_clips.get(&"release"), -12.0, 1.0)


func set_mag_tether_loop(active: bool, tension: float = 0.5) -> void:
	if not is_instance_valid(_mag_tether_player):
		return
	if not active:
		if _mag_tether_player.playing:
			_mag_tether_player.stop()
		return
	var load := clampf(tension, 0.0, 1.0)
	_mag_tether_player.volume_db = lerpf(-28.0, -19.0, load)
	_mag_tether_player.pitch_scale = lerpf(0.82, 1.24, load)
	if not _mag_tether_player.playing:
		_mag_tether_player.play()


func _make_equipment_chirp(duration: float, start_hz: float, end_hz: float, metal: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(roundi(duration * SAMPLE_RATE))
	var phase := 0.0
	for i in range(samples.size()):
		var t := float(i) / SAMPLE_RATE
		var progress := t / duration
		phase += TAU * lerpf(start_hz, end_hz, progress) / SAMPLE_RATE
		var envelope := minf(t * 330.0, 1.0) * exp(-progress * 5.0) * (1.0 - progress)
		var harmonics := sin(phase * 2.47) * 0.32 + sin(phase * 4.19) * 0.21
		samples[i] = (sin(phase) * 0.73 + harmonics * metal) * envelope
	return _build_wav(samples, false)
