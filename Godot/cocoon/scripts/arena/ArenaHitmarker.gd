class_name ArenaHitmarker
extends Control

var _timer := 0.0
var _duration := 0.13
var _strength := 1.0
var _armored := false
var _killed := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(64.0, 64.0)
	size = custom_minimum_size
	offset_left = -32.0
	offset_top = -32.0
	offset_right = 32.0
	offset_bottom = 32.0


func trigger(strength: float = 1.0, armored: bool = false, killed: bool = false) -> void:
	if _timer > 0.0 and _killed and not killed:
		_timer = maxf(_timer, 0.14)
		_strength = maxf(_strength, clampf(strength, 0.7, 2.0))
	else:
		_killed = killed
		_armored = armored
		_duration = 0.20 if killed else (0.14 if armored else 0.13)
		_timer = _duration
		_strength = clampf(strength, 0.7, 2.0)
	queue_redraw()


func _process(delta: float) -> void:
	if _timer > 0.0:
		_timer = maxf(0.0, _timer - delta)
		queue_redraw()


func _draw() -> void:
	if _timer <= 0.0:
		return
	var t := clampf(1.0 - _timer / maxf(_duration, 0.01), 0.0, 1.0)
	var alpha := pow(clampf(_timer / maxf(_duration, 0.01), 0.0, 1.0), 0.65)
	var spread := lerpf(1.0, 0.35, t) * (1.28 if _killed else 1.0) * lerpf(0.9, 1.3, clampf(_strength - 0.8, 0.0, 1.0))
	var inner := 5.5 + 5.5 * spread
	var seg_len := 9.0 if _killed else 7.0
	var color := Color(0.98, 0.99, 1.0, alpha)
	if _killed:
		color = Color(1.0, 0.28, 0.18, alpha)
	elif _armored:
		color = Color(0.42, 0.90, 1.0, alpha)
	var thickness := 2.8 if _killed else 2.0
	for sx: int in [-1, 1]:
		for sy: int in [-1, 1]:
			var dir := Vector2(sx, sy).normalized()
			var start := size * 0.5 + dir * inner
			var end := start + dir * seg_len
			draw_line(start - dir, end + dir, Color(0, 0, 0, alpha * 0.65), thickness + 2.0, true)
			draw_line(start, end, color, thickness, true)
