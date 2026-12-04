class_name ArenaJackal
extends CharacterBody3D

signal died(enemy: Node3D, world_pos: Vector3, kill_tag: String, crystal_value: int, sand_vol: float)
signal player_hit(damage: float, knockback: Vector3)

enum State {
	APPROACH,
	WINDUP,
	CHARGE,
	RECOVER,
	STUNNED,
	SHOCKED,
	LAUNCHED,
}

@export var max_hp: float = 120.0
@export var approach_speed: float = 6.0
@export var charge_speed: float = 16.0
@export var gravity: float = 18.0

var hp: float = 120.0
var armor_intact: bool = true
var current_state: State = State.APPROACH
var last_launch_info: Dictionary = {}

var _sand: SandTerrain
var _player: Player
var _sound: SoundManager
var _visuals: Dictionary = {}
var _body_pivot: Node3D
var _accent_mat: StandardMaterial3D
var _armor_plates: Array[MeshInstance3D] = []
var _legs: Array[Node3D] = []
var _telegraph_line: MeshInstance3D
var _telegraph_mat: StandardMaterial3D

var _state_timer: float = 0.0
var _charge_dir: Vector3 = Vector3.FORWARD
var _charge_cur_speed: float = 0.0
var _ramp_climb_active: bool = false
var _ramp_start_y: float = 0.0
var _ramp_peak_y: float = 0.0
var _ramp_last_normal: Vector3 = Vector3.UP
var _launched_timer: float = 0.0
var _launch_grace: float = 0.0
var _launched_hit_ids: Dictionary = {}
var _recovering_from_launch: bool = false
var _charge_cooldown: float = 0.8
var _hit_player_cooldown: float = 0.0
var _walk_cycle: float = 0.0
var _peak_recent_y: float = 0.0
var _peak_decay_timer: float = 0.0
var _dead: bool = false
var _hp_scale: float = 1.0


func setup(sand: SandTerrain, player: Player, sound: SoundManager, hp_mult: float = 1.0) -> void:
	_sand = sand
	_player = player
	_sound = sound
	_hp_scale = hp_mult
	max_hp = 120.0 * hp_mult
	hp = max_hp


func _ready() -> void:
	collision_layer = 8
	collision_mask = 7
	floor_max_angle = deg_to_rad(58.0)
	floor_snap_length = 0.45
	floor_stop_on_slope = false

	var col: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.56
	cap.height = 1.45
	col.shape = cap
	col.position = Vector3(0.0, 0.72, 0.0)
	add_child(col)

	_visuals = ArenaModels.build_charger_jackal(self)
	_body_pivot = _visuals.get("pivot") as Node3D
	_accent_mat = _visuals.get("accent_mat") as StandardMaterial3D
	_armor_plates = _visuals.get("armor_plates", [])
	_legs = _visuals.get("legs", [])

	_build_telegraph_beam()
	_peak_recent_y = global_position.y
	add_to_group("arena_enemies")
	_update_visual_state()


func _build_telegraph_beam() -> void:
	_telegraph_mat = StandardMaterial3D.new()
	_telegraph_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_mat.albedo_color = Color(1.0, 0.18, 0.14, 0.65)

	_telegraph_line = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.45, 0.06, 16.0)
	bm.material = _telegraph_mat
	_telegraph_line.mesh = bm
	_telegraph_line.position = Vector3(0.0, 0.12, -8.5)
	_telegraph_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_telegraph_line.visible = false
	add_child(_telegraph_line)


func _physics_process(delta: float) -> void:
	if _dead:
		return
	if global_position.y < -10.0:
		_die("跌出战场")
		return

	if _hit_player_cooldown > 0.0:
		_hit_player_cooldown = maxf(_hit_player_cooldown - delta, 0.0)
	if _charge_cooldown > 0.0:
		_charge_cooldown = maxf(_charge_cooldown - delta, 0.0)

	_handle_terrain_interaction(delta)
	_update_ai(delta)
	_move_body(delta)
	_animate_legs(delta)
	_check_charge_impact()
	_check_launched_impacts()
	_check_player_contact()


func _handle_terrain_interaction(delta: float) -> void:
	# Ramp flight handles terrain contact in _check_launched_impacts().
	if current_state == State.LAUNCHED or (_recovering_from_launch and not is_on_floor()):
		return
	if _sand == null or not is_instance_valid(_sand) or not _sand.is_within_bounds(global_position):
		return

	var terrain_y: float = _sand.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand.get_surface_velocity_at_world_pos(global_position)

	if global_position.y < terrain_y - 0.04:
		global_position.y = terrain_y + 0.02
		velocity.y = maxf(velocity.y, 0.0)

	if (surf_vel.x != 0.0 or surf_vel.z != 0.0) and global_position.y <= terrain_y + 0.55:
		velocity.x += surf_vel.x * 4.2 * delta
		velocity.z += surf_vel.z * 4.2 * delta

	if terrain_y >= _peak_recent_y:
		_peak_recent_y = terrain_y
		_peak_decay_timer = 0.45
	else:
		_peak_decay_timer -= delta
		if _peak_decay_timer <= 0.0:
			_peak_recent_y = terrain_y

	# Collapse quicksand trap & passive floor electrocution
	if current_state != State.STUNNED and current_state != State.SHOCKED and _sand.has_active_sand:
		if not _sand.is_magnetized_at_world_pos(global_position) and (_peak_recent_y - terrain_y) >= 0.38:
			_enter_stunned(3.0)
			take_damage(24.0, "流沙瘫痪", Vector3.ZERO, true)
			return

	if current_state != State.SHOCKED and _sand.is_powered_at_world_pos(global_position):
		take_damage(26.0 * delta, "高压通电砂地", Vector3.ZERO, true)


func _update_ai(delta: float) -> void:
	match current_state:
		State.STUNNED, State.SHOCKED:
			_state_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 9.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 9.0 * delta)
			if _body_pivot != null:
				_body_pivot.rotation.z = sin(Time.get_ticks_msec() * 0.032) * (0.38 if current_state == State.SHOCKED else 0.24)
			if current_state == State.SHOCKED and _accent_mat != null:
				var f: bool = int(Time.get_ticks_msec() / 70) % 2 == 0
				_accent_mat.albedo_color = Color(0.25, 0.96, 1.0) if f else Color(1.0, 0.9, 0.35)
				_accent_mat.emission = _accent_mat.albedo_color
			if _state_timer <= 0.0:
				if _body_pivot != null:
					_body_pivot.rotation = Vector3.ZERO
				_charge_cooldown = 0.65
				_set_state(State.APPROACH)

		State.RECOVER:
			if _recovering_from_launch and not is_on_floor():
				return
			_recovering_from_launch = false
			_state_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
			if _state_timer <= 0.0:
				_charge_cooldown = 0.7
				_set_state(State.APPROACH)

		State.WINDUP:
			_state_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 18.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 18.0 * delta)
			if _body_pivot != null:
				_body_pivot.position.y = -0.14
				_body_pivot.rotation.x = 0.16
			if _telegraph_mat != null:
				var pulse: float = 0.45 + 0.45 * absf(sin(Time.get_ticks_msec() * 0.02))
				_telegraph_mat.albedo_color.a = pulse
			if _state_timer <= 0.0:
				if _body_pivot != null:
					_body_pivot.position.y = 0.0
					_body_pivot.rotation.x = 0.0
				_start_charge()

		State.CHARGE:
			_charge_cur_speed = move_toward(_charge_cur_speed, charge_speed, 58.0 * delta)
			velocity.x = _charge_dir.x * _charge_cur_speed
			velocity.z = _charge_dir.z * _charge_cur_speed
			if _update_charge_ramp_state(delta):
				return
			_state_timer -= delta
			if _state_timer <= 0.0:
				if _body_pivot != null:
					_body_pivot.rotation = Vector3.ZERO
				_state_timer = 0.65
				_set_state(State.RECOVER)

		State.LAUNCHED:
			_launched_timer -= delta
			_launch_grace = maxf(_launch_grace - delta, 0.0)
			floor_snap_length = 0.0
			if _body_pivot != null:
				var h_speed: float = maxf(Vector2(velocity.x, velocity.z).length(), 1.0)
				_body_pivot.rotation.x = clampf(atan2(velocity.y, h_speed) * 0.65, -0.7, 0.7)
			if _launched_timer <= 0.0:
				_state_timer = 0.5
				_set_state(State.RECOVER)

		State.APPROACH:
			if _player == null or not is_instance_valid(_player):
				return
			var to_p: Vector3 = Vector3(_player.global_position.x - global_position.x, 0.0, _player.global_position.z - global_position.z)
			var dist: float = to_p.length()
			if dist > 0.01:
				var dir: Vector3 = to_p / dist
				velocity.x = move_toward(velocity.x, dir.x * approach_speed, 22.0 * delta)
				velocity.z = move_toward(velocity.z, dir.z * approach_speed, 22.0 * delta)
				var yaw: float = atan2(-dir.x, -dir.z)
				rotation.y = lerp_angle(rotation.y, yaw, 9.0 * delta)

			if dist <= 17.5 and dist >= 3.0 and _charge_cooldown <= 0.0 and is_on_floor():
				_charge_dir = to_p.normalized()
				rotation.y = atan2(-_charge_dir.x, -_charge_dir.z)
				_state_timer = 0.82
				_set_state(State.WINDUP)
				if _sound != null:
					_sound.play_jackal_alert()


func begin_telegraphed_charge(dir_flat: Vector3) -> void:
	var d: Vector3 = Vector3(dir_flat.x, 0.0, dir_flat.z)
	if d.length_squared() < 0.001:
		d = Vector3.FORWARD
	_charge_dir = d.normalized()
	rotation.y = atan2(-_charge_dir.x, -_charge_dir.z)
	_start_charge()


func _start_charge() -> void:
	_charge_cur_speed = maxf(Vector2(velocity.x, velocity.z).length(), 9.0)
	_ramp_climb_active = false
	_ramp_start_y = global_position.y
	_ramp_peak_y = global_position.y
	_ramp_last_normal = Vector3.UP
	_state_timer = 1.65
	_set_state(State.CHARGE)


func _update_charge_ramp_state(delta: float) -> bool:
	if _sand == null or not is_instance_valid(_sand):
		return false

	var cur_h: float = _sand.get_height_at_world_pos(global_position)
	var probe_near: Vector3 = global_position + _charge_dir * 0.95
	var probe_far: Vector3 = global_position + _charge_dir * 1.55
	var near_in_bounds: bool = _sand.is_within_bounds(probe_near)
	var h_near: float = _sand.get_height_at_world_pos(probe_near) if near_in_bounds else cur_h
	var h_far: float = _sand.get_height_at_world_pos(probe_far) if _sand.is_within_bounds(probe_far) else h_near
	var n_near: Vector3 = _sand.get_normal_at_world_pos(probe_near) if near_in_bounds else Vector3.UP
	var on_or_near_mag: bool = _sand.is_magnetized_at_world_pos(probe_near) or _sand.is_magnetized_at_world_pos(global_position)
	var climbing_now: bool = (
		on_or_near_mag and n_near.y >= 0.56 and n_near.y <= 0.96
		and n_near.dot(_charge_dir) < -0.14
		and (h_near > cur_h + 0.08 or h_far > cur_h + 0.22)
	)
	if climbing_now:
		if not _ramp_climb_active:
			_ramp_climb_active = true
			_ramp_start_y = cur_h
			_ramp_peak_y = cur_h
		_ramp_peak_y = maxf(_ramp_peak_y, maxf(global_position.y, cur_h))
		_ramp_last_normal = n_near
		if _body_pivot != null:
			var pitch: float = clampf(acos(clampf(n_near.y, 0.5, 1.0)) * 0.75, 0.0, 0.6)
			_body_pivot.rotation.x = lerpf(_body_pivot.rotation.x, pitch, 12.0 * delta)
		return false

	if _ramp_climb_active:
		_ramp_peak_y = maxf(_ramp_peak_y, maxf(global_position.y, cur_h))
		var climbed: float = _ramp_peak_y - _ramp_start_y
		if climbed >= 0.55 and (not is_on_floor() or (h_near <= cur_h + 0.08 and h_far <= cur_h + 0.06) or n_near.y > 0.96):
			_launch_from_ramp()
			return true
	return false


func _launch_from_ramp() -> void:
	var slope_ang: float = clampf(acos(clampf(_ramp_last_normal.y, 0.50, 0.96)), deg_to_rad(24.0), deg_to_rad(46.0))
	var spd: float = maxf(_charge_cur_speed, charge_speed * 0.92)
	var launch_h_speed: float = spd * cos(slope_ang) * 1.06
	var raw_vel: Vector3 = Vector3(_charge_dir.x * launch_h_speed, maxf(spd * sin(slope_ang) * 1.15, 8.2), _charge_dir.z * launch_h_speed)
	var assist: Dictionary = BallisticAssist.solve_assist_velocity(global_position + Vector3(0.0, 0.7, 0.0), raw_vel, gravity, self, _sand, get_tree(), 19.0)
	last_launch_info = assist.duplicate()
	last_launch_info["raw_vel"] = raw_vel
	velocity = assist["velocity"]
	floor_snap_length = 0.0
	_launched_timer = 2.6
	_launch_grace = 0.16
	_launched_hit_ids.clear()
	_ramp_climb_active = false
	_set_state(State.LAUNCHED)

	var label_text: String = "斜坡防空起飞!" if assist.get("target_kind", "") == "drone" else "斜坡抛射!"
	ArenaVFX.spawn_shockwave_ring(get_parent(), global_position, 3.0, Color(1.0, 0.63, 0.22), 0.35)
	ArenaVFX.spawn_floating_label(get_parent(), global_position + Vector3(0.0, 2.2, 0.0), label_text, Color(1.0, 0.72, 0.25), 1.25)
	if _sound != null:
		_sound.play_throw()


func _check_charge_impact() -> void:
	if current_state != State.CHARGE or _dead:
		return

	var hit_wall: bool = false
	var is_electrified: bool = false
	var direct_pylon: Node = null
	var probe: Vector3 = global_position + _charge_dir * 1.15

	# Check raised magnetized terrain wall directly ahead
	if _sand != null and is_instance_valid(_sand) and _sand.is_within_bounds(probe):
		var cur_h: float = _sand.get_height_at_world_pos(global_position)
		var ahead_h: float = _sand.get_height_at_world_pos(probe)
		var n_probe: Vector3 = _sand.get_normal_at_world_pos(probe)
		if _sand.is_magnetized_at_world_pos(probe) and n_probe.y < 0.58 and (ahead_h - cur_h >= 1.25 or ahead_h - global_position.y >= 1.25):
			hit_wall = true
			if _sand.is_powered_near_world_pos(probe, 1.6):
				is_electrified = true

	# Also inspect slide collisions against steep walls, MagnetSandChunks, or PowerPylons
	for i: int in range(get_slide_collision_count()):
		var col: KinematicCollision3D = get_slide_collision(i)
		var collider: Object = col.get_collider()
		var n: Vector3 = col.get_normal()
		if collider is MagnetSandChunk:
			hit_wall = true
			if (collider as MagnetSandChunk).is_powered_chunk:
				is_electrified = true
		elif collider is MagnetConstruct:
			var mc: MagnetConstruct = collider as MagnetConstruct
			if mc.get_construct_kind() == MagnetConstruct.Kind.WALL or n.dot(_charge_dir) < -0.50:
				hit_wall = true
				if mc.is_powered or _sand.is_powered_near_world_pos(col.get_position(), 1.8):
					is_electrified = true
		elif collider is Node and (collider as Node).is_in_group("arena_pylons"):
			hit_wall = true
			is_electrified = true
			direct_pylon = collider as Node
		elif collider == _sand and n.y < 0.55 and n.dot(_charge_dir) < -0.75:
			var cp: Vector3 = col.get_position()
			if _sand.is_magnetized_at_world_pos(cp) or _sand.is_magnetized_at_world_pos(probe):
				hit_wall = true
				if _sand.is_powered_near_world_pos(cp, 1.6) or _sand.is_powered_near_world_pos(probe, 1.6):
					is_electrified = true

	if hit_wall:
		_on_charge_slammed_wall(probe, is_electrified, direct_pylon)


func _check_launched_impacts() -> void:
	if current_state != State.LAUNCHED or _dead:
		return

	var tree: SceneTree = get_tree()
	if tree != null:
		for e: Node in tree.get_nodes_in_group("arena_enemies"):
			if not is_instance_valid(e) or not (e is Node3D) or e == self or e.is_queued_for_deletion() or e.get("_dead") == true:
				continue
			var id: int = e.get_instance_id()
			if _launched_hit_ids.has(id):
				continue
			var en: Node3D = e as Node3D
			var dist: float = global_position.distance_to(en.global_position)
			if en is ArenaDrone:
				if dist <= 2.15:
					_launched_hit_ids[id] = true
					(en as ArenaDrone).on_jackal_impact(velocity)
					_break_armor()
					ArenaVFX.spawn_shockwave_ring(get_parent(), global_position, 3.4, Color(1.0, 0.60, 0.20), 0.35)
					_enter_stunned(2.6)
					take_damage(80.0, "空中撞机坠毁", Vector3(-velocity.x * 0.25, 2.0, -velocity.z * 0.25), true)
					return
			elif dist <= 1.85 and en.has_method("on_jackal_impact"):
				_launched_hit_ids[id] = true
				en.call("on_jackal_impact", velocity)
				_break_armor()
				_enter_stunned(2.5)
				take_damage(65.0, "斜坡连锁撞杀", Vector3(-velocity.x * 0.2, 2.5, -velocity.z * 0.2), true)
				return

		for p: Node in tree.get_nodes_in_group("arena_pylons"):
			if not is_instance_valid(p) or not (p is Node3D) or p.is_queued_for_deletion():
				continue
			var pn: Node3D = p as Node3D
			var d_flat: float = Vector2(global_position.x - pn.global_position.x, global_position.z - pn.global_position.z).length()
			if d_flat <= 2.15 and global_position.y <= pn.global_position.y + 3.2:
				if pn.has_method("trigger_roller_overload"):
					pn.call("trigger_roller_overload", self)
				_on_charge_slammed_wall(pn.global_position, true, pn)
				return

	if _launch_grace <= 0.0 and velocity.y <= 1.2:
		var terrain_y: float = 0.0
		var over_sand: bool = _sand != null and is_instance_valid(_sand) and _sand.is_within_bounds(global_position)
		if over_sand:
			terrain_y = _sand.get_height_at_world_pos(global_position)
		if is_on_floor() or global_position.y <= terrain_y + 0.12:
			_break_armor()
			var rim_delta: float = BallisticAssist.get_pit_rim_delta(_sand, global_position, terrain_y) if over_sand else 0.0
			if terrain_y <= -0.55 or rim_delta >= 0.70:
				ArenaVFX.spawn_floating_label(get_parent(), global_position + Vector3(0.0, 2.2, 0.0), "落坑重摔! -78", Color(1.0, 0.48, 0.18), 1.25)
				_enter_stunned(3.4)
				take_damage(78.0, "斜坡抛坑摔杀", Vector3.ZERO, true)
			else:
				ArenaVFX.spawn_floating_label(get_parent(), global_position + Vector3(0.0, 2.2, 0.0), "高空坠落! -42", Color(1.0, 0.72, 0.25), 1.15)
				_enter_stunned(2.2)
				take_damage(42.0, "斜坡抛摔", Vector3.ZERO, true)


func _on_charge_slammed_wall(impact_pos: Vector3, is_electrified: bool, direct_pylon: Node = null) -> void:
	var was_armored: bool = armor_intact
	_break_armor()
	velocity = -_charge_dir * 7.5 + Vector3(0.0, 3.8, 0.0)

	if _sand != null and is_instance_valid(_sand):
		var charged_cells: int = _sand.absorb_energy_at_world_pos(impact_pos, 2.3, 1.0 if is_electrified else 0.85)
		if charged_cells > 0:
			ArenaVFX.spawn_floating_label(get_parent(), impact_pos + Vector3(0.0, 1.35, 0.0), "🔥 盾墙吸能! [Q 切砖]", Color(1.0, 0.46, 0.18), 0.95)

	if is_electrified:
		var source_pylon: Node = direct_pylon
		if source_pylon == null and get_tree() != null:
			var best_d2: float = 1e9
			for p: Node in get_tree().get_nodes_in_group("arena_pylons"):
				if p is Node3D and is_instance_valid(p) and not p.is_queued_for_deletion():
					var d2: float = (p as Node3D).global_position.distance_squared_to(impact_pos)
					if d2 < best_d2:
						best_d2 = d2
						source_pylon = p
		if source_pylon != null and source_pylon.has_method("consume_use"):
			source_pylon.call("consume_use", 1)

		ArenaVFX.spawn_lightning_arc(get_parent(), impact_pos + Vector3(0.0, 1.2, 0.0), global_position + Vector3(0.0, 0.8, 0.0), Color(0.28, 0.94, 1.0), 0.35)
		ArenaVFX.spawn_shockwave_ring(get_parent(), global_position, 4.2, Color(0.28, 0.94, 1.0), 0.35)
		ArenaVFX.spawn_floating_label(get_parent(), global_position + Vector3(0.0, 2.3, 0.0), "⚡ 高压电击 -135!", Color(0.32, 0.96, 1.0), 1.25)
		if _sound != null:
			_sound.play_electric_zap()
			if was_armored:
				_sound.play_armor_break()
		_enter_shocked(2.6)
		take_damage(135.0, "高压电击秒杀", Vector3.ZERO, true)
	else:
		ArenaVFX.spawn_shockwave_ring(get_parent(), impact_pos + Vector3(0.0, 0.6, 0.0), 2.8, Color(1.0, 0.62, 0.22), 0.3)
		var label_txt: String = "撞墙破甲眩晕! -72" if was_armored else "撞墙眩晕! -72"
		ArenaVFX.spawn_floating_label(get_parent(), global_position + Vector3(0.0, 2.2, 0.0), label_txt, Color(1.0, 0.72, 0.25), 1.15)
		if _sound != null:
			_sound.play_armor_break()
			_sound.play_jackal_stun()
		_enter_stunned(3.8)
		take_damage(72.0, "磁墙撞杀", Vector3.ZERO, true)


func _break_armor() -> void:
	if not armor_intact:
		return
	armor_intact = false
	for p: MeshInstance3D in _armor_plates:
		if p != null and is_instance_valid(p):
			p.visible = false
	ArenaVFX.spawn_armor_shatter(get_parent(), global_position + Vector3(0.0, 0.9, 0.0), -_charge_dir + Vector3.UP * 0.5)
	ArenaModels.update_overhead_bars(_visuals, hp / maxf(max_hp, 1.0), armor_intact)


func _enter_stunned(dur: float) -> void:
	_state_timer = dur
	_set_state(State.STUNNED)


func _enter_shocked(dur: float) -> void:
	_state_timer = dur
	_set_state(State.SHOCKED)


func _move_body(delta: float) -> void:
	if current_state == State.LAUNCHED or not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()


func _animate_legs(delta: float) -> void:
	var hspeed: float = Vector2(velocity.x, velocity.z).length()
	if current_state == State.STUNNED or current_state == State.SHOCKED or hspeed < 0.4:
		return
	_walk_cycle += delta * hspeed * 2.2
	for i: int in range(_legs.size()):
		var leg: Node3D = _legs[i]
		if leg == null:
			continue
		var phase: float = _walk_cycle + (PI if (i == 1 or i == 2) else 0.0)
		leg.rotation.x = sin(phase) * (0.55 if current_state == State.CHARGE else 0.36)


func _check_player_contact() -> void:
	if current_state == State.STUNNED or current_state == State.SHOCKED or _player == null or _hit_player_cooldown > 0.0:
		return
	var dx: float = _player.global_position.x - global_position.x
	var dz: float = _player.global_position.z - global_position.z
	var dy: float = absf(_player.global_position.y - global_position.y)
	if dx * dx + dz * dz <= 1.55 * 1.55 and dy <= 1.75:
		_hit_player_cooldown = 1.15
		var away: Vector3 = Vector3(dx, 0.0, dz).normalized()
		if away.length_squared() < 0.01:
			away = _charge_dir
		var dmg: float = 22.0 if current_state == State.CHARGE else 14.0
		player_hit.emit(dmg, away * 9.0 + Vector3(0.0, 2.8, 0.0))


func on_chunk_impact(_chunk: Node3D, impact_vel: Vector3, is_powered: bool, dmg_mult: float = 1.0) -> void:
	if _dead:
		return
	var chunk_ref: MagnetSandChunk = _chunk as MagnetSandChunk
	var sonic: bool = chunk_ref != null and chunk_ref.is_sonic_launch
	var absorbed: float = chunk_ref.absorbed_energy if chunk_ref != null else 0.0
	var spd: float = impact_vel.length()
	var dmg: float = (46.0 + minf(spd, 35.0) * 1.6 + (36.0 if is_powered else 0.0) + (lerpf(35.0, 65.0, absorbed) if absorbed >= 0.25 else 0.0)) * dmg_mult
	if not armor_intact:
		dmg *= 1.25
	var pierce: bool = is_powered or sonic or absorbed >= 0.25
	if sonic or absorbed >= 0.25:
		_break_armor()
	var knock_lim: float = 13.0 if (sonic or absorbed >= 0.25) else 8.5
	var knock: Vector3 = Vector3(impact_vel.x, 0.0, impact_vel.z).limit_length(knock_lim) + Vector3(0.0, 4.2 if sonic else 3.2, 0.0)
	var tag: String = "⚡ 带电磁体击杀" if is_powered else "磁体砸杀"
	var label_col: Color = Color(0.32, 0.94, 1.0) if is_powered else Color(1.0, 0.72, 0.32)
	if absorbed >= 0.25 and sonic:
		tag = "💥 音爆过载击杀"
		label_col = Color(1.0, 0.52, 0.16)
	elif absorbed >= 0.25:
		tag = "🔥 吸能反击"
		label_col = Color(1.0, 0.42, 0.16)
	elif sonic:
		tag = "⚡ 音爆穿甲击杀"
		label_col = Color(0.45, 0.98, 1.0)
	ArenaVFX.spawn_floating_label(get_parent(), global_position + Vector3(0.0, 2.0, 0.0), "%s -%d" % [tag, int(round(dmg))], label_col)
	if _sound != null:
		if pierce:
			_sound.play_electric_zap()
		else:
			_sound.play_armor_break()
	_enter_stunned(2.4)
	take_damage(dmg, tag, knock, pierce)


func on_roller_impact(roller_vel: Vector3) -> void:
	if _dead:
		return
	_break_armor()
	ArenaVFX.spawn_floating_label(get_parent(), global_position + Vector3(0.0, 2.3, 0.0), "重球连锁撞杀! -125", Color(1.0, 0.58, 0.22), 1.2)
	take_damage(125.0, "重球连锁撞杀", Vector3(roller_vel.x, 4.5, roller_vel.z), true)


func on_jackal_impact(impact_vel: Vector3) -> void:
	if _dead:
		return
	_break_armor()
	ArenaVFX.spawn_floating_label(get_parent(), global_position + Vector3(0.0, 2.3, 0.0), "豺狼对撞! -95", Color(1.0, 0.58, 0.22), 1.2)
	_enter_stunned(2.4)
	take_damage(95.0, "豺狼连锁对撞", Vector3(impact_vel.x * 0.45, 4.0, impact_vel.z * 0.45), true)


func apply_blast_launch(impulse: Vector3) -> void:
	velocity += impulse
	_enter_stunned(2.0)


func take_damage(amount: float, kill_tag: String = "击杀", knockback: Vector3 = Vector3.ZERO, ignore_armor: bool = false) -> void:
	if _dead:
		return
	var actual: float = amount if (ignore_armor or not armor_intact) else amount * 0.55
	hp = maxf(hp - actual, 0.0)
	if knockback.length_squared() > 0.01:
		velocity += knockback
	ArenaModels.update_overhead_bars(_visuals, hp / maxf(max_hp, 1.0), armor_intact)
	if hp <= 0.0:
		_die(kill_tag)


func _die(kill_tag: String) -> void:
	if _dead:
		return
	_dead = true
	ArenaVFX.spawn_shockwave_ring(get_parent(), global_position + Vector3(0.0, 0.4, 0.0), 2.8, Color(1.0, 0.48, 0.18), 0.32)
	died.emit(self, global_position, kill_tag, 22, 1.65)
	queue_free()


func _set_state(new_state: State) -> void:
	if current_state == new_state:
		return
	# Recovery can start at the timeout, but braking must wait for ground contact.
	_recovering_from_launch = current_state == State.LAUNCHED and new_state == State.RECOVER and not is_on_floor()
	if current_state == State.LAUNCHED:
		floor_snap_length = 0.45
		if _body_pivot != null:
			_body_pivot.rotation = Vector3.ZERO
	current_state = new_state
	_update_visual_state()


func _update_visual_state() -> void:
	if _telegraph_line != null:
		_telegraph_line.visible = (current_state == State.WINDUP)
	if _accent_mat == null:
		return
	match current_state:
		State.APPROACH, State.RECOVER:
			_accent_mat.albedo_color = Color(1.0, 0.58, 0.18)
			_accent_mat.emission = Color(1.0, 0.52, 0.14)
			_accent_mat.emission_energy_multiplier = 2.4
		State.WINDUP, State.CHARGE, State.LAUNCHED:
			_accent_mat.albedo_color = Color(1.0, 0.15, 0.12)
			_accent_mat.emission = Color(1.0, 0.14, 0.12)
			_accent_mat.emission_energy_multiplier = 4.2
		State.STUNNED:
			_accent_mat.albedo_color = Color(0.95, 0.78, 0.25)
			_accent_mat.emission = Color(0.95, 0.72, 0.22)
			_accent_mat.emission_energy_multiplier = 1.8
		State.SHOCKED:
			_accent_mat.albedo_color = Color(0.28, 0.94, 1.0)
			_accent_mat.emission = Color(0.28, 0.94, 1.0)
			_accent_mat.emission_energy_multiplier = 4.4
