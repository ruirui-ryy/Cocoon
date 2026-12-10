extends RefCounted

const id := &"core_resonant_vault"

func get_hooks() -> Array[StringName]:
	return []

func on_core_action(tag: StringName, ctx) -> void:
	if not is_instance_valid(ctx.magnet_body):
		return
	if tag == &"pike_shockwave":
		ctx.magnet_body.resonance_timer = 3.0
	elif tag == &"magnet_contact" and ctx.magnet_body.resonance_timer > 0.0:
		ctx.magnet_body.resonance_timer = 0.0
		var tangent: Vector3 = (-ctx.player.camera.global_basis.z).slide(ctx.normal).normalized()
		var speed := maxf(30.0, ctx.velocity.slide(ctx.normal).length() + maxf(-ctx.velocity.y, 0.0))
		ctx.player.velocity = (tangent * speed + ctx.normal * 12.0).limit_length(ctx.player.movement_config.slide_max_speed_safety)
