extends RefCounted

const Context = preload("res://scripts/equipment/BuildEventContext.gd")
const Effects = preload("res://scripts/arena/ArenaVFX.gd")
const BuildEvents = preload("res://scripts/equipment/BuildEventBus.gd")

const TINT := Color(0.26, 0.90, 1.0)
const SPEAR_SPEED := 92.0
const SPEAR_GRAVITY := 9.0
const SPEAR_LIFETIME := 1.4

var _cooldown := 0.0
var _projectiles: Array[Dictionary] = []
var _aftershocks: Array[Dictionary] = []


func tick(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	_step_projectiles(delta)
	_step_aftershocks(delta)


func fire(player, sand, sound) -> void:
	if _cooldown > 0.0 or not is_instance_valid(player):
		return
	_cooldown = 0.44
	var origin: Vector3 = player.camera.global_position
	var forward: Vector3 = (-player.camera.global_basis.z).normalized()
	var muzzle: Vector3 = player.get_shoulder_muzzle_world_pos() if player.has_method("get_shoulder_muzzle_world_pos") else origin + forward * 0.8
	var aim_query := PhysicsRayQueryParameters3D.create(origin, origin + forward * 110.0, player.collision_mask | 2 | 4 | 8, [player.get_rid()])
	var aim_hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(aim_query)
	var aim_point: Vector3 = aim_hit.get("position", origin + forward * 110.0)
	var launch_dir := (aim_point - muzzle).normalized()
	if launch_dir.is_zero_approx():
		launch_dir = forward
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	var visual := _spawn_spear_visual(host, muzzle, launch_dir)
	var launch_speed := SPEAR_SPEED + maxf(player.velocity.dot(launch_dir), 0.0) * 0.45
	_projectiles.append({
		"player": player,
		"sand": sand,
		"sound": sound,
		"host": host,
		"pos": muzzle,
		"vel": launch_dir * launch_speed,
		"life": SPEAR_LIFETIME,
		"launch_speed": player.velocity.length(),
		"visual": visual,
	})
	player.trigger_shoulder_recoil(0.75, false)
	if is_instance_valid(sound):
		sound.play_throw()
	Effects.spawn_enemy_hit_sparks(host, muzzle, launch_dir, TINT, 6)


func _step_projectiles(delta: float) -> void:
	for i in range(_projectiles.size() - 1, -1, -1):
		var proj: Dictionary = _projectiles[i]
		var player = proj.player
		if not is_instance_valid(player) or not player.is_inside_tree():
			_free_visual(proj.visual)
			_projectiles.remove_at(i)
			continue
		proj.life -= delta
		if proj.life <= 0.0:
			_free_visual(proj.visual)
			_projectiles.remove_at(i)
			continue
		var prev_pos: Vector3 = proj.pos
		var vel: Vector3 = proj.vel
		vel.y -= SPEAR_GRAVITY * delta
		var next_pos := prev_pos + vel * delta
		var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos, player.collision_mask | 2 | 4 | 8, [player.get_rid()])
		var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
		var host: Node = proj.host if is_instance_valid(proj.host) else player.get_parent()
		Effects.spawn_detonation_beam(host, prev_pos, hit.get("position", next_pos), TINT, 0.10)
		if hit.is_empty():
			proj.pos = next_pos
			proj.vel = vel
			if is_instance_valid(proj.visual):
				var visual: Node3D = proj.visual
				visual.global_position = next_pos
				var dir := vel.normalized()
				if not dir.is_zero_approx() and absf(dir.dot(Vector3.UP)) < 0.99:
					visual.look_at(next_pos + dir, Vector3.UP)
			continue
		_free_visual(proj.visual)
		_projectiles.remove_at(i)
		_on_spear_impact(proj, hit, vel.normalized())


func _on_spear_impact(proj: Dictionary, hit: Dictionary, travel_dir: Vector3) -> void:
	var player = proj.player
	var sand = proj.sand
	var sound = proj.sound
	var host: Node = proj.host if is_instance_valid(proj.host) else player.get_parent()
	var hit_pos: Vector3 = hit.position
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP)
	var collider: Object = hit.get("collider")

	if collider != null and collider is Node and collider.is_in_group("arena_enemies") and collider.has_method("take_damage"):
		var knock := travel_dir * 20.0 + Vector3.UP * 5.0
		if collider.has_method("apply_magnetic_impulse"):
			collider.apply_magnetic_impulse(knock, &"pike")
			collider.take_damage(24.0, "雷电磁矛")
		else:
			collider.take_damage(24.0, "雷电磁矛", knock)
		if collider.has_method("mark_physics_impact_active"):
			collider.mark_physics_impact_active(1.8)
		Effects.spawn_shockwave_ring(host, hit_pos, 3.2, TINT, 0.24, hit_normal)
		Effects.spawn_enemy_hit_sparks(host, hit_pos, hit_normal, TINT, 14)
		if is_instance_valid(sound):
			sound.play_harden_ricochet()
		return

	var body = sand.get_magnet_body_at(hit_pos, 2.6) if is_instance_valid(sand) else null
	var raised: Vector3 = sand.find_raised_magnet_pos(hit_pos, 2.6) if is_instance_valid(sand) else Vector3.INF
	if body == null and (not raised.is_finite() or raised.distance_to(hit_pos) > 2.6):
		# Missed magnet (plain sand): small crackle thud so magnet contrast is unmistakable.
		Effects.spawn_planted_pike(host, hit_pos, hit_normal, Color(0.32, 0.62, 0.78), 0.35)
		Effects.spawn_shockwave_ring(host, hit_pos, 3.4, Color(0.35, 0.70, 0.85, 0.65), 0.26, hit_normal)
		Effects.spawn_enemy_hit_sparks(host, hit_pos, hit_normal, TINT, 8)
		return

	var center: Vector3 = raised if body == null else sand.to_global(body.origin_local)
	var state: int = sand.get_build_magnet_state(center, body)
	var speed_scale := clampf(maxf(float(proj.launch_speed), player.velocity.length()) / 35.0, 0.0, 1.0)
	var radius := lerpf(11.0, 18.5, speed_scale)
	var damage := lerpf(30.0, 56.0, speed_scale)
	var centers: Array[Vector3] = [center]
	if body != null:
		var spine: PackedVector2Array = body._spine
		var samples := mini(3, spine.size())
		for s in samples:
			var point := spine[roundi(float(s) * (spine.size() - 1) / maxi(samples - 1, 1))]
			centers.append(sand.to_global(Vector3(point.x, body.sample_height_local(point), point.y)))
	var spear_tint := Color(1.0, 0.66, 0.18) if state == 1 else (Color(0.96, 0.24, 0.90) if state == 3 else TINT)
	Effects.spawn_planted_pike(host, hit_pos, hit_normal, spear_tint, 0.75)
	pulse(player, centers, radius, damage, hit_normal, state)
	if is_instance_valid(sound):
		sound.play_harden_forge()
	if state == 1:
		_aftershocks.append({
			"delay": 0.28,
			"player": player,
			"centers": centers,
			"radius": radius * 1.12,
			"damage": damage * 0.65,
			"normal": hit_normal,
			"state": 1,
		})
	var ctx := Context.new()
	ctx.player = player
	ctx.sand = sand
	ctx.sound = sound
	ctx.pos = center
	ctx.normal = hit_normal
	ctx.magnet_body = body
	ctx.magnet_state = state
	ctx.result["shock_radius"] = radius
	player.get_build_event_bus().dispatch_core_action(&"pike_shockwave", ctx)
	if state == 2:
		var shatter: Dictionary = sand.shatter_magnet_cluster_at_world_pos(center)
		if shatter.get("shattered", false):
			player.get_build_event_bus().dispatch(BuildEvents.HOOK_ON_SHATTER, ctx)


func _step_aftershocks(delta: float) -> void:
	for i in range(_aftershocks.size() - 1, -1, -1):
		var a: Dictionary = _aftershocks[i]
		a.delay -= delta
		if a.delay > 0.0:
			continue
		_aftershocks.remove_at(i)
		if is_instance_valid(a.player) and a.player.is_inside_tree():
			pulse(a.player, a.centers, a.radius, a.damage, a.normal, a.state)


static func pulse(player, centers: Array[Vector3], radius: float, damage: float, normal: Vector3, state: int) -> void:
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	var tint := Color(1.0, 0.66, 0.18) if state == 1 else (Color(0.96, 0.24, 0.90) if state == 3 else TINT)
	Effects.spawn_acoustic_dome(host, centers[0], radius, tint, 0.46)
	for center in centers:
		Effects.spawn_shockwave_ring(host, center, radius, tint, 0.36, normal)
	if state == 1:
		Effects.spawn_shockwave_ring(host, centers[0], radius * 1.15, tint, 0.48, normal)
	elif state == 3:
		Effects.spawn_repulsor_bounce(host, centers[0], normal, tint, 0.38)
	var arc_count := 0
	for enemy in player.get_tree().get_nodes_in_group("arena_enemies"):
		if not enemy is Node3D or not enemy.has_method("take_damage"):
			continue
		var closest := centers[0]
		for center in centers:
			if enemy.global_position.distance_squared_to(center) < enemy.global_position.distance_squared_to(closest):
				closest = center
		var offset: Vector3 = enemy.global_position - closest
		if offset.length_squared() > radius * radius:
			continue
		if arc_count < 8:
			arc_count += 1
			Effects.spawn_lightning_arc(host, closest + Vector3.UP * 0.4, enemy.global_position + Vector3.UP * 0.6, tint, 0.24)
		var dir := offset.normalized() if not offset.is_zero_approx() else Vector3.UP
		var impulse := dir * 18.0 + Vector3.UP * 13.0
		if state == 1:
			impulse *= 1.30
		elif state == 3:
			impulse = normal.normalized() * 26.0 + Vector3.UP * 15.0
		if enemy.has_method("apply_magnetic_impulse"):
			enemy.apply_magnetic_impulse(impulse, &"resonance")
			enemy.take_damage(damage, "雷电共鸣")
		else:
			enemy.take_damage(damage, "雷电共鸣", impulse)
		if enemy.has_method("mark_physics_impact_active"):
			enemy.mark_physics_impact_active(2.0)


func _spawn_spear_visual(host: Node, pos: Vector3, dir: Vector3) -> Node3D:
	if not is_instance_valid(host):
		return null
	var root := Node3D.new()
	host.add_child(root)
	root.global_position = pos
	if absf(dir.dot(Vector3.UP)) < 0.99:
		root.look_at(pos + dir, Vector3.UP)
	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.albedo_color = Color(0.82, 0.98, 1.0)
	core_mat.emission_enabled = true
	core_mat.emission = TINT
	core_mat.emission_energy_multiplier = 5.5
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.015
	shaft.bottom_radius = 0.055
	shaft.height = 2.6
	shaft.radial_segments = 8
	shaft.material = core_mat
	var shaft_mi := MeshInstance3D.new()
	shaft_mi.mesh = shaft
	shaft_mi.rotation_degrees.x = 90.0
	shaft_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shaft_mi)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.14
	ring.outer_radius = 0.19
	ring.rings = 16
	ring.ring_segments = 6
	ring.material = core_mat
	var ring_mi := MeshInstance3D.new()
	ring_mi.mesh = ring
	ring_mi.position.z = -0.55
	ring_mi.rotation_degrees.x = 90.0
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring_mi)
	return root


func _free_visual(visual) -> void:
	if is_instance_valid(visual):
		visual.queue_free()
