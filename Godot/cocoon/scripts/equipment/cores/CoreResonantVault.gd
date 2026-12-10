extends RefCounted

const Effects = preload("res://scripts/arena/ArenaVFX.gd")
const id := &"core_resonant_vault"

func get_hooks() -> Array[StringName]:
	return []

func on_core_action(tag: StringName, ctx) -> void:
	if not is_instance_valid(ctx.magnet_body):
		return
	var host: Node = ctx.player.cannon_effects_root if is_instance_valid(ctx.player.cannon_effects_root) else ctx.player.get_parent()
	if tag == &"pike_shockwave":
		ctx.magnet_body.set_resonance(3.0)
		Effects.spawn_shockwave_ring(host, ctx.pos, 5.5, Color(0.95, 0.34, 0.95), 0.48, ctx.normal)
	elif tag == &"magnet_contact" and ctx.magnet_body.resonance_timer > 0.0:
		ctx.magnet_body.set_resonance(0.0)
		var tangent: Vector3 = (-ctx.player.camera.global_basis.z).slide(ctx.normal).normalized()
		var speed := maxf(30.0, ctx.velocity.slide(ctx.normal).length() + maxf(-ctx.velocity.y, 0.0))
		ctx.player.velocity = (tangent * speed + ctx.normal * 12.0).limit_length(ctx.player.movement_config.slide_max_speed_safety)
		Effects.spawn_repulsor_bounce(host, ctx.pos, ctx.normal, Color(0.95, 0.34, 0.95), 0.36)
		Effects.spawn_tangent_jet(host, ctx.pos + ctx.normal * 0.4, -tangent, Color(0.28, 0.94, 1.0), 0.34)
