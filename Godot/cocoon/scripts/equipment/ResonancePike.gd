extends RefCounted

const Context = preload("res://scripts/equipment/BuildEventContext.gd")
const Effects = preload("res://scripts/arena/ArenaVFX.gd")
const TINT := Color(0.26, 0.86, 1.0)
var _cooldown := 0.0

func tick(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)

func fire(player, sand, sound) -> void:
	if _cooldown > 0.0:
		return
	_cooldown = 0.42
	var origin: Vector3 = player.camera.global_position
	var forward: Vector3 = -player.camera.global_basis.z
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * 80.0, player.collision_mask | 2 | 4 | 8, [player.get_rid()])
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	player.trigger_shoulder_recoil(0.55, false)
	if is_instance_valid(sound):
		sound.play_throw()
	Effects.spawn_detonation_beam(player.get_parent(), player.get_shoulder_muzzle_world_pos(), hit.get("position", query.to), TINT)
	if hit.is_empty():
		return
	var collider: Node = hit.collider
	if collider.is_in_group("arena_enemies") and collider.has_method("take_damage"):
		if collider.has_method("apply_magnetic_impulse"):
			collider.apply_magnetic_impulse(forward * 6.0, &"pike")
			collider.take_damage(16.0, "共鸣磁矛")
		else:
			collider.take_damage(16.0, "共鸣磁矛", forward * 6.0)
		return
	var body = sand.get_magnet_body_at(hit.position, 2.4)
	var raised: Vector3 = sand.find_raised_magnet_pos(hit.position, 2.4)
	if body == null and (not raised.is_finite() or raised.distance_to(hit.position) > 2.4):
		return
	var center: Vector3 = raised if body == null else sand.to_global(body.origin_local)
	var state: int = sand.get_build_magnet_state(center, body)
	var scale := clampf(player.velocity.length() / 35.0, 0.0, 1.0)
	var radius := lerpf(10.0, 18.0, scale)
	var centers: Array[Vector3] = [center]
	if body != null:
		var spine: PackedVector2Array = body._spine
		var samples := mini(3, spine.size())
		for i in samples:
			var point := spine[roundi(float(i) * (spine.size() - 1) / maxi(samples - 1, 1))]
			centers.append(sand.to_global(Vector3(point.x, body.sample_height_local(point), point.y)))
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	Effects.spawn_planted_pike(host, hit.position, hit.normal, TINT, 0.65)
	pulse(player, centers, radius, lerpf(28.0, 52.0, scale), hit.normal, state)
	var ctx := Context.new()
	ctx.player = player
	ctx.sand = sand
	ctx.sound = sound
	ctx.pos = center
	ctx.normal = hit.normal
	ctx.magnet_body = body
	ctx.magnet_state = state
	ctx.result["shock_radius"] = radius
	player.get_build_event_bus().dispatch_core_action(&"pike_shockwave", ctx)
	if state == 2:
		var shatter: Dictionary = sand.shatter_magnet_cluster_at_world_pos(center)
		if shatter.get("shattered", false):
			var event := preload("res://scripts/equipment/BuildEventBus.gd")
			player.get_build_event_bus().dispatch(event.HOOK_ON_SHATTER, ctx)

static func pulse(player, centers: Array[Vector3], radius: float, damage: float, normal: Vector3, state: int) -> void:
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	var tint := Color(1.0, 0.66, 0.18) if state == 1 else (Color(0.96, 0.24, 0.90) if state == 3 else TINT)
	Effects.spawn_acoustic_dome(host, centers[0], radius, tint, 0.44)
	for center in centers:
		Effects.spawn_shockwave_ring(host, center, radius, tint, 0.34, normal)
	if state == 1:
		Effects.spawn_shockwave_ring(host, centers[0], radius * 1.15, tint, 0.48, normal)
	elif state == 3:
		Effects.spawn_repulsor_bounce(host, centers[0], normal, tint, 0.36)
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
		var impulse := offset.normalized() * 18.0 + Vector3.UP * 12.0
		if state == 1:
			impulse *= 1.35
		elif state == 3:
			impulse += normal * 18.0
		if enemy.has_method("apply_magnetic_impulse"):
			enemy.apply_magnetic_impulse(impulse, &"resonance")
			enemy.take_damage(damage, "共鸣震荡")
		else:
			enemy.take_damage(damage, "共鸣震荡", impulse)
