extends Control

var icon_id: StringName = &""
var accent_color := Color(0.32, 0.92, 1.0)
var active := true


func _init() -> void:
	custom_minimum_size = Vector2(46, 46)
	mouse_filter = MOUSE_FILTER_IGNORE


func configure(id: StringName, color: Color, is_active: bool = true) -> void:
	icon_id = id
	accent_color = color
	active = is_active
	queue_redraw()


func _draw() -> void:
	draw_set_transform(size * 0.5, 0.0, Vector2.ONE * (minf(size.x, size.y) / 46.0))
	var socket := PackedVector2Array([
		Vector2(-16, -22), Vector2(16, -22), Vector2(22, -16), Vector2(22, 16),
		Vector2(16, 22), Vector2(-16, 22), Vector2(-22, 16), Vector2(-22, -16), Vector2(-16, -22),
	])
	var border := Color(accent_color, 0.65 if active else 0.22)
	draw_colored_polygon(socket, Color(0.055, 0.082, 0.102, 0.95))
	draw_polyline(socket, Color(border, border.a * 0.25), 2.8, true)
	draw_polyline(socket, border, 1.15, true)
	for side: float in [-1.0, 1.0]:
		for edge: float in [-1.0, 1.0]:
			_line([Vector2(side * 13, edge * 18), Vector2(side * 16, edge * 18),
				Vector2(side * 18, edge * 16), Vector2(side * 18, edge * 13)], Color(border, border.a * 0.5), 1.0)

	var ink := Color(accent_color, 1.0 if active else 0.66)
	var bright := ink.lerp(Color(0.91, 0.98, 1.0, ink.a), 0.55)
	match icon_id:
		&"kinetic_cannon", &"resonance_pike":
			_plate([Vector2(-15, 5), Vector2(1, -7), Vector2(6, 0), Vector2(-10, 12)], ink)
			_line([Vector2(-12, 5), Vector2(2, -5)], bright, 1.2)
			_line([Vector2(-10, 12), Vector2(-6, 15), Vector2(-1, 11), Vector2(-4, 7)], ink, 1.6)
			for radius: float in [5.0, 10.0, 15.0]:
				draw_arc(Vector2(1, -3), radius, -1.4, 0.08, 24, Color(ink, ink.a * (1.12 - radius * 0.034)), 1.5, true)
		&"hardening_gun", &"repulsor_gun":
			_plate(_hexagon(10.0), ink)
			_plate([Vector2(0, -7), Vector2(5, 0), Vector2(0, 7), Vector2(-5, 0)], bright)
			for side: float in [-1.0, 1.0]:
				_line([Vector2(side * 11, -10), Vector2(side * 15, -6), Vector2(side * 15, 6),
					Vector2(side * 11, 10)], ink, 1.8)
		&"iron_anvil":
			_plate([Vector2(-16, -8), Vector2(16, -8), Vector2(7, 0), Vector2(5, 6),
				Vector2(11, 9), Vector2(-11, 9), Vector2(-5, 6), Vector2(-7, 0)], ink)
		&"magnetic_gun":
			for tilt: float in [-0.64, 0.64]:
				var orbit := PackedVector2Array()
				for step in range(49):
					var angle := TAU * step / 48.0
					orbit.append(Vector2(cos(angle) * 16.0, sin(angle) * 5.8).rotated(tilt))
				draw_polyline(orbit, ink, 1.4, true)
			draw_circle(Vector2.ZERO, 5.0, Color(ink, ink.a * 0.22), true, -1.0, true)
			draw_circle(Vector2.ZERO, 2.8, bright, true, -1.0, true)
			draw_circle(Vector2(12, -9), 1.8, bright, true, -1.0, true)
			draw_circle(Vector2(-12, -9), 1.4, bright, true, -1.0, true)
		&"sand_sculptor_gun":
			_plate([Vector2(-15, 5), Vector2(-4, -3), Vector2(2, -2), Vector2(0, 4),
				Vector2(-11, 12)], ink)
			_line([Vector2(-12, 6), Vector2(-4, 0), Vector2(-1, 0)], bright, 1.2)
			for grain: Vector2 in [Vector2(5, 0), Vector2(7, -5), Vector2(9, 3), Vector2(11, -2),
				Vector2(12, -10), Vector2(15, -6), Vector2(15, 3), Vector2(16, -13)]:
				draw_circle(grain, 1.2, ink, true, -1.0, true)
			_line([Vector2(5, -7), Vector2(8, -11)], bright, 1.25)
		&"brush_smart":
			draw_arc(Vector2(-7, -8), 21.0, 0.27, 1.93, 32, ink, 1.7, true)
			_line([Vector2(7, 1), Vector2(13, -2), Vector2(16, 4)], ink, 1.7)
			_plate([Vector2(0, -11), Vector2(2, -5), Vector2(8, -3), Vector2(2, -1),
				Vector2(0, 5), Vector2(-2, -1), Vector2(-8, -3), Vector2(-2, -5)], bright)
			_line([Vector2(-14, -7), Vector2(-10, -11), Vector2(-6, -7)], ink, 1.4)
			_line([Vector2(-17, 1), Vector2(-13, 5), Vector2(-9, 1)], ink, 1.4)
		&"brush_manual":
			draw_arc(Vector2(-13, 5), 8.0, -1.65, 0.8, 20, ink, 1.7, true)
			_plate([Vector2(-6, 11), Vector2(5, 1), Vector2(5, 11)], bright)
			_plate([Vector2(10, 11), Vector2(10, -9), Vector2(15, -9), Vector2(15, 11)], ink)
			_line([Vector2(-15, 15), Vector2(15, 15)], Color(ink, ink.a * 0.45), 1.1)
		&"mod_placeholder":
			var slate := Color(0.45, 0.56, 0.62, 0.55)
			_plate(_hexagon(15.0), slate)
			for segment in range(6):
				var angle := TAU * segment / 6.0
				draw_arc(Vector2.ZERO, 9.0, angle + 0.11, angle + 0.74, 8, slate, 1.2, true)
			_line([Vector2(-3, 0), Vector2(3, 0)], slate, 1.2)
			_line([Vector2(0, -3), Vector2(0, 3)], slate, 1.2)


func _line(points: PackedVector2Array, color: Color, width: float) -> void:
	draw_polyline(points, color, width, true)


func _plate(points: PackedVector2Array, color: Color) -> void:
	draw_colored_polygon(points, Color(color, color.a * 0.19))
	points.append(points[0])
	_line(points, color, 1.4)


func _hexagon(radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for side in range(6):
		points.append(Vector2.UP.rotated(TAU * side / 6.0) * radius)
	return points
