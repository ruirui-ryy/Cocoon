extends RefCounted

const BuildEventBus = preload("res://scripts/equipment/BuildEventBus.gd")
var id := &"core_shatter_boost"


func get_hooks() -> Array[StringName]:
	return [BuildEventBus.HOOK_ON_SHATTER]


func on_event(_hook: StringName, ctx) -> void:
	ctx.result["boost"] = ctx.player.apply_explosion_boost(
		ctx.normal, ctx.closest_surface_dist, ctx.closest_surface_pos)
