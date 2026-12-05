class_name ArenaPushPull
extends RefCounted

var _q_held: bool = false
var _q_hold_time: float = 0.0
var _q_tap_cd: float = 0.0
var _q_in_area_mode: bool = false
var _e_held: bool = false
var _e_hold_time: float = 0.0
var _e_tap_cd: float = 0.0
var _e_in_area_mode: bool = false
var _e_peel_cd: float = 0.0
var _fx_ring_cd: float = 0.0
var _audio_source: int = 0


func reset(sand: SandTerrain = null, sound: SoundManager = null) -> void:
	_q_held = false
	_q_in_area_mode = false
	_q_hold_time = 0.0
	_q_tap_cd = 0.0
	_end_pull(sand, sound)
	_e_tap_cd = 0.0
	_e_peel_cd = 0.0
	_fx_ring_cd = 0.0
	if sound != null:
		sound.set_magnetize_loop(false, 0.0, 0.0, _audio_source)


func _end_pull(sand: SandTerrain, sound: SoundManager) -> void:
	_e_held = false
	_e_hold_time = 0.0
	_e_in_area_mode = false
	if sand != null:
		sand.update_lift_visual(false, Vector3.ZERO, 0.0)
	if sound != null:
		sound.set_vacuum_loop(false, 0.0, _audio_source)


func step(player: Player, sand: SandTerrain, sound: SoundManager, delta: float) -> Dictionary:
	_audio_source = player.get_instance_id()
	_q_tap_cd = maxf(0.0, _q_tap_cd - delta)
	_e_tap_cd = maxf(0.0, _e_tap_cd - delta)
	_e_peel_cd = maxf(0.0, _e_peel_cd - delta)
	_fx_ring_cd = maxf(0.0, _fx_ring_cd - delta)
	var origin := player.camera.global_position
	var forward := -player.camera.global_transform.basis.z.normalized()
	if player._tool_action_just_pressed(&"slice_sand") and _q_tap_cd <= 0.0:
		_end_pull(sand, sound)
		_q_held = true
		_q_in_area_mode = false
		_q_hold_time = 0.0
		_q_tap_cd = ArenaPhysicsConfig.tap_cooldown
		_tap(player, sand, sound, origin, forward, true)
	if _q_held and player._tool_action_pressed(&"slice_sand"):
		_q_hold_time += delta
		_q_in_area_mode = _q_hold_time >= ArenaPhysicsConfig.hold_threshold
		if _q_in_area_mode:
			_area_push(player, sand, sound, origin, forward, delta)
		return {"consuming_tool": true, "vm_state": 1, "prompt": "[按住 Q] 区域斥力推进" if _q_in_area_mode else "[Q] 推"}
	if _q_held:
		_q_held = false
		_q_in_area_mode = false
		if sound != null:
			sound.set_magnetize_loop(false, 0.0, 0.0, _audio_source)
	if player._tool_action_just_pressed(&"interact") and _e_tap_cd <= 0.0:
		_e_held = true
		_e_in_area_mode = false
		_e_hold_time = 0.0
		_e_tap_cd = ArenaPhysicsConfig.tap_cooldown
		_tap(player, sand, sound, origin, forward, false)
	if _e_held and player._tool_action_pressed(&"interact"):
		_e_hold_time += delta
		_e_in_area_mode = _e_hold_time >= ArenaPhysicsConfig.hold_threshold
		if _e_in_area_mode:
			_area_pull(player, sand, sound, origin, forward, delta)
		return {"consuming_tool": true, "vm_state": 4, "prompt": "[按住 E] 区域吸引聚拢 / 磁砂剥离" if _e_in_area_mode else "[E] 吸"}
	if _e_held:
		_end_pull(sand, sound)
	return {"consuming_tool": false, "vm_state": 0, "prompt": ""}


func _compute_motion_factor(target: Node, dir: Vector3) -> float:
	var factor := 1.0
	if target.has_method("is_airborne") and bool(target.call("is_airborne")):
		factor *= 1.18
	var v: Vector3 = target.call("get_pre_collision_velocity") if target.has_method("get_pre_collision_velocity") else Vector3.ZERO
	if v.length() > 4.5:
		var align := dir.dot(v.normalized())
		if absf(align) < 0.55:
			factor *= 1.22
		elif align < -0.55:
			factor *= 0.85
	return factor


func _grounded(obj: Node) -> bool:
	return obj.has_method("is_airborne") and not bool(obj.call("is_airborne"))


func _ray(player: Player, origin: Vector3, forward: Vector3, reach: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach, 11, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(query)


func _movables(player: Player) -> Array[Node]:
	return player.get_tree().get_nodes_in_group("magnet_sand_chunks") + player.get_tree().get_nodes_in_group("arena_enemies")


func _find_precision_target(player: Player, _sand: SandTerrain, max_range: float, prefer_ready_chunk: bool) -> Dictionary:
	var origin := player.camera.global_position
	var forward := -player.camera.global_transform.basis.z.normalized()
	var hit := _ray(player, origin, forward, max_range)
	var pos: Vector3 = hit.get("position", origin + forward * max_range)
	var collider: Object = hit.get("collider")
	var direct := collider != null and collider.has_method("apply_magnetic_impulse")
	var target: Node3D = collider as Node3D if direct else null
	var ready: MagnetSandChunk
	var ready_dist := INF
	var best_score := -INF
	var hit_dist := origin.distance_to(pos)
	for obj: Node3D in _movables(player):
		if obj.is_queued_for_deletion() or not obj.has_method("apply_magnetic_impulse"):
			continue
		var offset := obj.global_position - origin
		var dist := offset.length()
		var align := forward.dot(offset.normalized())
		if prefer_ready_chunk and obj is MagnetSandChunk and dist <= 6.8 and align >= 0.52 and dist < ready_dist:
			ready = obj
			ready_dist = dist
		if not direct and dist <= hit_dist and align >= cos(deg_to_rad(9.5)):
			var score := align - 0.01 * dist / max_range
			if score > best_score:
				best_score = score
				target = obj
	return {"target": ready if ready != null else target, "hit_pos": pos, "hit_collider": collider}


func _ring(player: Player, pos: Vector3, radius: float) -> void:
	ArenaVFX.spawn_shockwave_ring(player.get_parent(), pos, radius, Color(0.3, 0.9, 1.0, 0.55), 0.24)


func _tap(player: Player, sand: SandTerrain, sound: SoundManager, origin: Vector3, forward: Vector3, push: bool) -> void:
	var hit := _find_precision_target(player, sand, ArenaPhysicsConfig.max_range, push)
	var obj: Node3D = hit.target
	if obj != null:
		var mag := float(obj.call("get_magnetic_response"))
		if push:
			var dir := forward
			if _grounded(obj) and absf(dir.y) < 0.15:
				dir = (dir + Vector3.UP * 0.14).normalized()
			var slide := clampf(player.velocity.dot(dir), 0.0, 18.0) * float(obj.call("get_physics_mass")) * 0.45
			var strength := ArenaPhysicsConfig.push_tap_impulse * mag * _compute_motion_factor(obj, dir)
			if obj is MagnetSandChunk:
				obj.persistent_physics_mode = true
				obj.gravity_scale = 0.72
				obj.linear_damp = 0.08
			obj.call("apply_magnetic_impulse", dir * (strength + slide), &"push")
			_ring(player, obj.global_position, 1.2)
		elif obj is MagnetSandChunk:
			var offset := origin + forward * 4.2 - obj.global_position
			var scale_p := clampf(offset.length() / 4.0, 0.35, 1.25)
			obj.persistent_physics_mode = true
			obj.apply_magnetic_impulse(offset / maxf(offset.length(), 0.001) * ArenaPhysicsConfig.pull_tap_impulse * mag * scale_p, &"pull")
		else:
			var dir := (player.global_position + forward * 3.2 + Vector3.UP * 0.85 - obj.global_position).normalized()
			obj.call("apply_magnetic_impulse", dir * ArenaPhysicsConfig.pull_tap_impulse * mag * _compute_motion_factor(obj, dir), &"pull")
	elif sand != null and hit.hit_collider == sand:
		var pos: Vector3 = hit.hit_pos
		if push:
			sand.apply_loose_sand_push(pos, Vector3(forward.x, 0.0, forward.z), 3.6, 0.20, 2.2)
		elif sand.is_within_bounds(pos) and sand.is_magnetized_at_world_pos(pos) and sand.get_height_at_world_pos(pos) > 0.35:
			if not _peel(player, sand, pos, origin + forward * 4.0):
				return
			_e_peel_cd = 0.45
		else:
			sand.apply_dispersed_sand_pull(pos, player.global_position + forward * 3.5, 4.8, 0.22, 1.4)
	else:
		return
	if sound != null:
		if push:
			sound.play_throw()
		else:
			sound.play_slice()


func _peel(player: Player, sand: SandTerrain, pos: Vector3, pocket: Vector3) -> bool:
	var radius := ArenaPhysicsConfig.chunk_peel_radius
	var preview := sand.preview_sever_bounds(pos, pos.y - 0.45, radius)
	var cut_y := clampf(pos.y - 0.45, 0.0, maxf(float(preview.get("peak_h", pos.y)) - 0.35, 0.0))
	var dir := (pocket - pos).normalized()
	var result := sand.sever_magnetized_cluster(pos, cut_y, dir, radius)
	if not result.get("ok", false):
		return false
	var chunk := result.get("chunk") as MagnetSandChunk
	if chunk != null:
		chunk.persistent_physics_mode = true
		chunk.apply_magnetic_impulse(dir * ArenaPhysicsConfig.pull_tap_impulse * 0.72, &"pull")
	player.sand_sliced.emit(pos, chunk)
	return true


func _area_push(player: Player, sand: SandTerrain, sound: SoundManager, origin: Vector3, forward: Vector3, delta: float) -> void:
	var center := origin + forward * 7.5
	for obj: Node3D in _movables(player):
		if obj.is_queued_for_deletion() or not obj.has_method("apply_magnetic_force"):
			continue
		var offset := obj.global_position - origin
		var radial := offset.normalized()
		if (offset.length() > 15.0 or forward.dot(radial) < 0.62) and obj.global_position.distance_to(center) > ArenaPhysicsConfig.area_field_radius:
			continue
		var dir := (forward * 0.72 + radial * 0.28).normalized()
		if _grounded(obj):
			dir = (dir + Vector3.UP * 0.15).normalized()
		var weight := clampf(1.0 - offset.length() / 15.5, 0.25, 1.0)
		var strength := ArenaPhysicsConfig.push_hold_force * float(obj.call("get_magnetic_response")) * _compute_motion_factor(obj, dir) * weight
		if obj is MagnetSandChunk:
			obj.persistent_physics_mode = true
		obj.call("apply_magnetic_force", dir * strength, delta, &"push")
	var hit := _ray(player, origin, forward, 14.0)
	if sand != null and hit.get("collider") == sand and not sand.is_magnetized_at_world_pos(hit.position):
		sand.apply_loose_sand_push(hit.position, Vector3(forward.x, 0.0, forward.z), 4.2, delta, 1.4)
	if sound != null:
		sound.set_magnetize_loop(true, 0.85, 0.65, _audio_source)
	if _fx_ring_cd <= 0.0:
		_ring(player, center, 2.4)
		_fx_ring_cd = 0.35


func _area_pull(player: Player, sand: SandTerrain, sound: SoundManager, origin: Vector3, forward: Vector3, delta: float) -> void:
	var hit := _ray(player, origin, forward, ArenaPhysicsConfig.max_range)
	var focal: Vector3 = origin + forward * 8.5 if hit.is_empty() else hit.position + Vector3.UP
	var pocket := origin + forward * 4.0
	var radius := ArenaPhysicsConfig.area_field_radius
	for obj: Node3D in _movables(player):
		if obj.is_queued_for_deletion() or not obj.has_method("apply_magnetic_force"):
			continue
		var offset := obj.global_position - origin
		if obj is MagnetSandChunk and offset.length() <= 6.8 and forward.dot(offset.normalized()) >= 0.45:
			obj.persistent_physics_mode = true
			var force: Vector3 = ((pocket - obj.global_position) * 16.0 - obj.linear_velocity * 3.2) * obj.get_physics_mass()
			obj.apply_magnetic_force(force, delta, &"pull")
			continue
		var to_focal := focal - obj.global_position
		var d := to_focal.length()
		if d > radius or d <= 0.05:
			continue
		var to_player := (player.global_position + forward * 3.0 - obj.global_position).normalized()
		var dir := (to_focal / d * 0.75 + to_player * 0.25).normalized()
		if _grounded(obj):
			dir = (dir + Vector3.UP * 0.18).normalized()
		var weight := clampf(d / 0.9, 0.25, 1.0) * clampf(1.15 - d / maxf(radius, 0.1), 0.35, 1.0)
		obj.call("apply_magnetic_force", dir * ArenaPhysicsConfig.pull_hold_force * float(obj.call("get_magnetic_response")) * weight, delta, &"pull")
	if sand != null:
		if hit.get("collider") == sand:
			if sand.is_magnetized_at_world_pos(hit.position):
				if _e_peel_cd <= 0.0:
					_peel(player, sand, hit.position, pocket)
					_e_peel_cd = 0.65
			else:
				sand.apply_dispersed_sand_pull(hit.position, focal, 5.2, delta, 1.25)
		sand.update_lift_visual(true, focal, focal.y + 1.2)
	if sound != null:
		sound.set_vacuum_loop(true, 0.75, _audio_source)
