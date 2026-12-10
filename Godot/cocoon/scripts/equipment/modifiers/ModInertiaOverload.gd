extends RefCounted

const id := &"mod_inertia_overload"

const Pike = preload("res://scripts/equipment/ResonancePike.gd")
var _next_pulse := 0

func get_hooks() -> Array[StringName]:
	return [&"magnet_slide"]

func on_event(_tag: StringName, ctx) -> void:
	var now := Time.get_ticks_msec()
	if ctx.velocity.length() >= 28.0 and now >= _next_pulse:
		_next_pulse = now + 650
		Pike.pulse(ctx.player, [ctx.pos], 8.5, 18.0, ctx.normal, 0)
