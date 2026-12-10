extends RefCounted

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
			ctx.magnet_body.set_magnet_state(3 if slot == &"repulsor_gun" else 1)
