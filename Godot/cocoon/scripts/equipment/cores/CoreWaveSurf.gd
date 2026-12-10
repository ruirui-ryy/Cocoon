extends RefCounted

const id := &"core_wave_surf"

func get_hooks() -> Array[StringName]:
	return []

func on_core_action(tag: StringName, ctx) -> void:
	if tag != &"pike_shockwave" or ctx.player.global_position.distance_to(ctx.pos) > ctx.result["shock_radius"] + 4.5:
		return
	var horizontal: Vector3 = ctx.player.velocity * Vector3(1, 0, 1)
	var forward: Vector3 = -ctx.player.camera.global_basis.z * Vector3(1, 0, 1)
	var direction := horizontal.normalized() if horizontal.length() > 1.0 else forward.normalized()
	var speed := minf(maxf(horizontal.length() + 12.0, 30.0), ctx.player.movement_config.slide_max_speed_safety)
	ctx.player.velocity = (direction * speed + Vector3.UP * ctx.player.velocity.y).limit_length(ctx.player.movement_config.slide_max_speed_safety)
