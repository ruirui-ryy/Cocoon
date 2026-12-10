extends RefCounted

const Effects = preload("res://scripts/arena/ArenaVFX.gd")
const id := &"mod_sand_reflow"

var _charges := 0

func get_hooks() -> Array[StringName]:
	return [&"on_magnet_shatter", &"on_sculpt"]

func on_event(tag: StringName, ctx) -> void:
	if tag == &"on_magnet_shatter":
		_charges = mini(_charges + 1, 2)
	elif _charges > 0 and is_instance_valid(ctx.magnet_body):
		var slot: StringName = ctx.player.get_equipment_loadout().transmuter_id
		if slot != &"":
			_charges -= 1
			var is_repulsor := slot == &"repulsor_gun"
			ctx.magnet_body.set_magnet_state(3 if is_repulsor else 1)
			var host: Node = ctx.player.cannon_effects_root if is_instance_valid(ctx.player.cannon_effects_root) else ctx.player.get_parent()
			Effects.spawn_shockwave_ring(host, ctx.pos, 4.5, Color(0.95, 0.24, 0.88) if is_repulsor else Color(1.0, 0.62, 0.16), 0.36)
