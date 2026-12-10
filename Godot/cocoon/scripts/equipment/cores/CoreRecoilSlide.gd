extends RefCounted

const Effects = preload("res://scripts/arena/ArenaVFX.gd")
const id := &"core_recoil_slide"

func get_hooks() -> Array[StringName]:
	return []

func on_core_action(tag: StringName, ctx) -> void:
	if tag != &"cannon_fire":
		return
	var player = ctx.player
	if not is_instance_valid(ctx.sand):
		return
	var near_magnet: bool = ctx.sand.get_magnet_body_at(player.global_position, 1.5) != null
	for index in player.get_slide_collision_count():
		var collision: KinematicCollision3D = player.get_slide_collision(index)
		if collision.get_collider() == ctx.sand and ctx.sand.is_magnetized_at_world_pos(collision.get_position()):
			near_magnet = true
	if not near_magnet:
		return
	var normal := Vector3.UP
	if player.is_on_wall():
		normal = player.get_wall_normal()
	elif player.is_on_floor():
		normal = player.get_floor_normal()
	var recoil: Vector3 = -ctx.normal * 18.0 * lerpf(0.75, 1.25, ctx.charge)
	var tangent := recoil.slide(normal)
	if tangent.length_squared() > 1.0:
		var along: float = player.velocity.dot(tangent.normalized())
		tangent = tangent.normalized() * maxf(tangent.length(), lerpf(30.0, 35.0, ctx.charge) - along)
	player.velocity = (player.velocity + tangent).limit_length(player.movement_config.slide_max_speed_safety)
	var host: Node = player.cannon_effects_root if is_instance_valid(player.cannon_effects_root) else player.get_parent()
	Effects.spawn_tangent_jet(host, player.global_position + Vector3.UP * 0.5, -tangent, Color(0.28, 0.96, 1.0), 0.34)
	ctx.result["prevent_shatter"] = true
