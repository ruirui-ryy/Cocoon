extends Control

const CYAN := Color(0.32, 0.94, 1.0)
const GOLD := Color(1.0, 0.76, 0.28)

var mag_boost_kind: String = "":
	set(value):
		if mag_boost_kind != value:
			mag_boost_kind = value
			queue_redraw()
var explosion_boost_ready: bool = false:
	set(value):
		if explosion_boost_ready != value:
			explosion_boost_ready = value
			queue_redraw()
var _phase := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if not is_visible_in_tree() or (mag_boost_kind.is_empty() and not explosion_boost_ready):
		return
	_phase = fposmod(_phase + delta, 4.0)
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var mag_center := center + Vector2(0.0, 49.0)
	match mag_boost_kind:
		"ramp_up":
			_draw_chevrons(mag_center, -1.0)
		"ramp_down":
			_draw_chevrons(mag_center, 1.0)
		"mag_curve":
			_draw_curve_arrow(mag_center)
	if explosion_boost_ready:
		var pulse := 0.5 + 0.5 * sin(_phase * TAU * 2.0)
		var radius := 14.0 + 2.0 * pulse
		var color := Color(GOLD, 0.62 + 0.38 * pulse)
		draw_arc(center, radius, 0.0, TAU, 40, color, 1.6, true)
		for direction: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
			draw_line(center + direction * (radius + 3.0), center + direction * (radius + 6.0), color, 1.4, true)


func _draw_chevrons(center: Vector2, direction: float) -> void:
	for i in range(3):
		var cycle := fposmod(_phase * 1.5 + float(i) / 3.0, 1.0)
		var tip := center + Vector2(0.0, direction * (cycle - 0.5) * 30.0)
		var edge := tip - Vector2(0.0, direction * 6.0)
		draw_colored_polygon(PackedVector2Array([
			tip, edge + Vector2(-7.0, 0.0),
			edge + Vector2(0.0, direction * 2.4), edge + Vector2(7.0, 0.0),
		]), Color(CYAN, sin(cycle * PI)))


func _draw_curve_arrow(center: Vector2) -> void:
	const RADIUS := 10.0
	var angle := _phase * TAU
	draw_arc(center, RADIUS, 0.0, TAU, 32, Color(CYAN, 0.2), 1.0, true)
	draw_arc(center, RADIUS, angle - PI * 1.45, angle, 28, CYAN, 2.0, true)
	var radial := Vector2.from_angle(angle)
	var tangent := -radial.orthogonal()
	var tip := center + radial * RADIUS
	var base := tip - tangent * 5.0
	draw_colored_polygon(PackedVector2Array([
		tip + tangent * 3.0, base + radial * 3.5, base - radial * 3.5,
	]), CYAN)
