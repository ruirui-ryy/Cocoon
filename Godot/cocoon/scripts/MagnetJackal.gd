class_name MagnetJackal
extends CharacterBody3D

signal state_changed(state_name: String, detail: String)
signal player_caught

enum State {
	PATROL,
	HUNT_EM,
	DISRUPT,
	STUNNED,
}

@export var patrol_speed: float = 3.6
@export var hunt_speed: float = 6.8
@export var gravity: float = 18.0
@export var em_sense_range: float = 19.0
@export var stun_duration: float = 4.0
@export var collapse_drop_threshold: float = 0.32

var current_state: State = State.PATROL

var _sand_terrain: SandTerrain
var _player: Player
var _sound_manager: SoundManager
var _spawn_position: Vector3 = Vector3(-2.0, 0.5, -3.5)

var _patrol_points: Array[Vector3] = [
	Vector3(-6.0, 0.0, -5.0),
	Vector3(5.5, 0.0, -4.5),
	Vector3(4.0, 0.0, 3.5),
	Vector3(-4.5, 0.0, 3.0),
]
var _patrol_index: int = 0
var _em_target: Vector3 = Vector3.ZERO
var _sense_timer: float = 0.0
var _state_timer: float = 0.0
var _catch_cooldown: float = 0.0

var _peak_recent_y: float = 0.0
var _peak_decay_timer: float = 0.0

var _accent_mat: StandardMaterial3D

@onready var body_pivot: Node3D = $BodyPivot
@onready var eye_mesh: MeshInstance3D = $BodyPivot/EyeMesh
@onready var spine_1: MeshInstance3D = $BodyPivot/Spine1
@onready var spine_2: MeshInstance3D = $BodyPivot/Spine2
@onready var spine_3: MeshInstance3D = $BodyPivot/Spine3


func _ready() -> void:
	_spawn_position = global_position
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.3
	floor_stop_on_slope = false

	_accent_mat = StandardMaterial3D.new()
	_accent_mat.emission_enabled = true
	eye_mesh.material_override = _accent_mat
	spine_1.material_override = _accent_mat
	spine_2.material_override = _accent_mat
	spine_3.material_override = _accent_mat

	_peak_recent_y = global_position.y
	_update_accent_visuals()
	_emit_state()


func set_references(terrain: SandTerrain, target_player: Player, sound_mgr: SoundManager = null) -> void:
	_sand_terrain = terrain
	_player = target_player
	_sound_manager = sound_mgr


func stun_from_impact(impulse: Vector3) -> void:
	if current_state == State.STUNNED:
		return
	_state_timer = stun_duration
	_set_state(State.STUNNED)
	var knock: Vector3 = Vector3(impulse.x, maxf(impulse.y, 2.5), impulse.z).limit_length(11.0)
	velocity += knock
	if _sound_manager != null:
		_sound_manager.play_jackal_stun()


func reset_jackal() -> void:
	global_position = _spawn_position
	velocity = Vector3.ZERO
	_patrol_index = 0
	_sense_timer = 0.0
	_state_timer = 0.0
	_catch_cooldown = 0.0
	_peak_recent_y = _spawn_position.y
	_peak_decay_timer = 0.0
	body_pivot.rotation = Vector3.ZERO
	_set_state(State.PATROL)


func _physics_process(delta: float) -> void:
	if _catch_cooldown > 0.0:
		_catch_cooldown = maxf(_catch_cooldown - delta, 0.0)

	_handle_terrain_lift_and_collapse_trap(delta)
	_update_state_machine(delta)
	_apply_slope_gravity_and_move(delta)
	_check_player_catch()


func _handle_terrain_lift_and_collapse_trap(delta: float) -> void:
	if _sand_terrain == null or not _sand_terrain.is_within_bounds(global_position):
		return

	var terrain_y: float = _sand_terrain.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand_terrain.get_surface_velocity_at_world_pos(global_position)

	if global_position.y < terrain_y - 0.04:
		global_position.y = terrain_y + 0.02
		velocity.y = maxf(velocity.y, 0.0)

	# Collapsing sand avalanche pushes Jackal downhill
	if (surf_vel.x != 0.0 or surf_vel.z != 0.0) and global_position.y <= terrain_y + 0.55:
		velocity.x += surf_vel.x * 5.0 * delta
		velocity.z += surf_vel.z * 5.0 * delta

	if terrain_y >= _peak_recent_y:
		_peak_recent_y = terrain_y
		_peak_decay_timer = 0.45
	else:
		_peak_decay_timer -= delta
		if _peak_decay_timer <= 0.0:
			_peak_recent_y = terrain_y

	# Quicksand collapse trap: standing on loose sand while terrain beneath drops sharply
	if current_state != State.STUNNED and _sand_terrain.has_active_sand:
		if not _sand_terrain.is_magnetized_at_world_pos(global_position):
			var drop: float = _peak_recent_y - terrain_y
			if drop >= collapse_drop_threshold:
				_trigger_stun()


func _trigger_stun() -> void:
	_state_timer = stun_duration
	_set_state(State.STUNNED)
	if _sound_manager != null:
		_sound_manager.play_jackal_stun()


func _update_state_machine(delta: float) -> void:
	match current_state:
		State.STUNNED:
			_state_timer -= delta
			body_pivot.rotation.z = sin(Time.get_ticks_msec() * 0.03) * 0.35
			velocity.x = move_toward(velocity.x, 0.0, 5.5 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 5.5 * delta)
			_update_accent_visuals()
			_emit_state()
			if _state_timer <= 0.0:
				body_pivot.rotation.z = 0.0
				_sense_timer = 0.6
				_set_state(State.PATROL)
			return

		State.DISRUPT:
			_state_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
			if _state_timer <= 0.0:
				if _sand_terrain != null:
					_sand_terrain.disrupt_magnetized_patch(global_position, 1.8)
					if _sound_manager != null:
						_sound_manager.play_demagnetize()
				_sense_timer = 1.0
				_set_state(State.PATROL)
			return

		State.PATROL:
			_sense_timer -= delta
			if _sense_timer <= 0.0:
				_sense_timer = 0.2
				if _try_acquire_em_target():
					_set_state(State.HUNT_EM)
					if _sound_manager != null:
						_sound_manager.play_jackal_alert()
					return

			var wp: Vector3 = _patrol_points[_patrol_index]
			var to_wp: Vector3 = Vector3(wp.x - global_position.x, 0.0, wp.z - global_position.z)
			if to_wp.length() < 1.2:
				_patrol_index = (_patrol_index + 1) % _patrol_points.size()
				wp = _patrol_points[_patrol_index]
				to_wp = Vector3(wp.x - global_position.x, 0.0, wp.z - global_position.z)

			_steer_towards(to_wp, patrol_speed, delta)

		State.HUNT_EM:
			_sense_timer -= delta
			if _sense_timer <= 0.0:
				_sense_timer = 0.2
				if not _try_acquire_em_target():
					_set_state(State.PATROL)
					return

			var to_target: Vector3 = Vector3(_em_target.x - global_position.x, 0.0, _em_target.z - global_position.z)
			if to_target.length() <= 1.75:
				_state_timer = 0.7
				_set_state(State.DISRUPT)
				return

			_steer_towards(to_target, hunt_speed, delta)


func _try_acquire_em_target() -> bool:
	if _sand_terrain == null:
		return false
	var res: Dictionary = _sand_terrain.find_em_target(global_position, em_sense_range)
	if res.get("found", false):
		_em_target = res.get("position", Vector3.ZERO)
		return true
	return false


func _steer_towards(flat_dir: Vector3, speed: float, delta: float) -> void:
	if flat_dir.length_squared() < 0.001:
		return
	var dir: Vector3 = flat_dir.normalized()
	var accel: float = 22.0 if is_on_floor() else 4.0
	var target_vx: float = dir.x * speed
	var target_vz: float = dir.z * speed
	velocity.x = move_toward(velocity.x, target_vx, accel * delta)
	velocity.z = move_toward(velocity.z, target_vz, accel * delta)

	var target_yaw: float = atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 8.0 * delta)


func _apply_slope_gravity_and_move(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		var n: Vector3 = get_floor_normal()
		var g_vec: Vector3 = Vector3(0.0, -gravity, 0.0)
		var g_slope: Vector3 = g_vec - n * g_vec.dot(n)
		velocity.x += g_slope.x * 0.7 * delta
		velocity.z += g_slope.z * 0.7 * delta
	move_and_slide()


func _check_player_catch() -> void:
	if current_state == State.STUNNED or _player == null or _catch_cooldown > 0.0:
		return
	var dx: float = _player.global_position.x - global_position.x
	var dz: float = _player.global_position.z - global_position.z
	var dy: float = absf(_player.global_position.y - global_position.y)
	if dx * dx + dz * dz <= 1.65 * 1.65 and dy <= 1.8:
		_catch_cooldown = 2.0
		player_caught.emit()


func _set_state(new_state: State) -> void:
	if current_state == new_state:
		return
	current_state = new_state
	_update_accent_visuals()
	_emit_state()


func _update_accent_visuals() -> void:
	if _accent_mat == null:
		return
	match current_state:
		State.PATROL:
			var col: Color = Color(1.0, 0.65, 0.18)
			_accent_mat.albedo_color = col
			_accent_mat.emission = col
			_accent_mat.emission_energy_multiplier = 2.2
		State.HUNT_EM:
			var col: Color = Color(1.0, 0.16, 0.14)
			_accent_mat.albedo_color = col
			_accent_mat.emission = col
			_accent_mat.emission_energy_multiplier = 3.8
		State.DISRUPT:
			var col: Color = Color(1.0, 0.3, 0.85)
			_accent_mat.albedo_color = col
			_accent_mat.emission = col
			_accent_mat.emission_energy_multiplier = 4.2
		State.STUNNED:
			var flicker: bool = int(Time.get_ticks_msec() / 120) % 2 == 0
			var col: Color = Color(0.25, 0.9, 1.0) if flicker else Color(1.0, 0.45, 0.15)
			_accent_mat.albedo_color = col
			_accent_mat.emission = col
			_accent_mat.emission_energy_multiplier = 3.0


func _emit_state() -> void:
	match current_state:
		State.PATROL:
			state_changed.emit("PATROL", "低功耗巡逻 (纯血潜行中)")
		State.HUNT_EM:
			state_changed.emit("HUNT_EM", "警觉! 正循电磁波扑向磁化砂")
		State.DISRUPT:
			state_changed.emit("DISRUPT", "正在撕碎磁化电路!")
		State.STUNNED:
			state_changed.emit("STUNNED", "流沙瘫痪! (%.1fs)" % maxf(_state_timer, 0.0))
