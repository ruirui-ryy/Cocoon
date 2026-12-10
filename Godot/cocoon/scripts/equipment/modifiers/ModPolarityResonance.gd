extends RefCounted

const id := &"mod_polarity_resonance"

const Pike = preload("res://scripts/equipment/ResonancePike.gd")
const Effects = preload("res://scripts/arena/ArenaVFX.gd")

func get_hooks() -> Array[StringName]:
	return [&"on_enemy_wall_impact"]

func on_event(_tag: StringName, ctx) -> void:
	if ctx.prev_magnet_state >= 0 and ctx.prev_magnet_state != ctx.magnet_state:
		var host: Node = ctx.player.cannon_effects_root if is_instance_valid(ctx.player.cannon_effects_root) else ctx.player.get_parent()
		Effects.spawn_polarity_detonation(host, ctx.pos, 9.0)
		Pike.pulse(ctx.player, [ctx.pos], 9.0, clampf(ctx.velocity.length(), 12.0, 55.0), ctx.normal, 0)
