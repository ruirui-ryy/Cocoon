extends Node3D

const Terrain = preload("res://scripts/geo/GeoTerrain.gd")
const UserSettings = preload("res://scripts/ui/UserSettings.gd")
const EYE_HEIGHT := 2.05
const MODE_COLORS := [Color("#ffca78"), Color("#72e5ff"), Color("#b6ffa5")]
const CUT_COLOR := Color("#ff928e")

var terrain: Terrain
var camera: Camera3D
var velocity := Vector3.ZERO
var enabled := true
var state := "RUN"
var brush_mode := 0
var radius_target := 10.0
var brush_radius := 10.0
var brush_strength := 12.0
var brush_range := 220.0
var aim: Dictionary = {}

var _grounded := false
var _jump_was_down := false
var _steam_lock := 0.0
var _vault_glide := 0.0
var _action := 0
var _stroke_start := Vector3.ZERO
var _stroke_end := Vector3.ZERO
var _last_stamp := Vector3.ZERO
var _has_last_stamp := false
var _projection := ImmediateMesh.new()
var _projection_material := StandardMaterial3D.new()
var _proj_has_hit := false
var _proj_pos := Vector3.ZERO
var _proj_radius := -1.0
var _proj_mode := -1
var _proj_action := 0
var _proj_edit_version := -1


func _ready() -> void:
	UserSettings.ensure_loaded()
	camera = Camera3D.new()
	camera.position.y = EYE_HEIGHT
	camera.fov = 83.0
	camera.far = 900.0
	add_child(camera)
	camera.make_current()
	var marker := MeshInstance3D.new()
	marker.mesh = _projection
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marker)
	marker.top_level = true
	_projection_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_projection_material.vertex_color_use_as_albedo = true
	_projection_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	reset()


func reset() -> void:
	position = Vector3(0.0, terrain.get_height_at_world(0.0, 35.0), 35.0)
	rotation = Vector3.ZERO
	camera.rotation.x = -0.16
	velocity = Vector3.ZERO
	_grounded = true
	_steam_lock = 0.0
	_vault_glide = 0.0
	_jump_was_down = Input.is_physical_key_pressed(KEY_SPACE)
	state = "RUN"
	cancel_stroke()
	aim.clear()
	_projection.clear_surfaces()


func cancel_stroke() -> void:
	_action = 0
	_has_last_stamp = false


func set_controls(active: bool) -> void:
	enabled = active
	if not enabled:
		cancel_stroke()
		aim.clear()
		_projection.clear_surfaces()
	_jump_was_down = Input.is_physical_key_pressed(KEY_SPACE)


func _unhandled_input(event: InputEvent) -> void:
	if not enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		var sensitivity := UserSettings.mouse_sensitivity
		rotate_y(-event.screen_relative.x * sensitivity)
		var invert := -1.0 if UserSettings.invert_y else 1.0
		camera.rotation.x = clampf(camera.rotation.x - event.screen_relative.y * sensitivity * invert, -1.54, 1.54)
	elif event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var step := 1.0 if radius_target <= 10.0 else 2.0
			var change := step if event.button_index == MOUSE_BUTTON_WHEEL_UP else -step
			radius_target = clampf(radius_target + change, 2.5, 36.0)
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			var action := 1 if event.button_index == MOUSE_BUTTON_LEFT else -1
			_update_aim()
			if event.pressed and _action == 0 and not aim.is_empty():
				_action = action
				_stroke_start = aim["position"]
				_stroke_end = _stroke_start
				_has_last_stamp = false
				if brush_mode != 1:
					_paint_stroke(_stroke_start, 1.0 / 60.0)
			elif not event.pressed and action == _action:
				if not aim.is_empty():
					_stroke_end = aim["position"]
				if brush_mode == 1:
					_finish_grade()
				elif not aim.is_empty() and _has_last_stamp and _last_stamp.distance_to(_stroke_end) > 0.4:
					_paint_stroke(_stroke_end, 1.0 / 60.0)
				cancel_stroke()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1, KEY_2, KEY_3:
				cancel_stroke()
				brush_mode = event.physical_keycode - KEY_1
			KEY_E:
				_vault()


func _vault() -> void:
	velocity.y = maxf(velocity.y, 26.0)
	_grounded = false
	_vault_glide = 4.5


func _process(delta: float) -> void:
	if not enabled:
		return
	brush_radius = lerpf(brush_radius, radius_target, 1.0 - exp(-delta * 18.0))
	_update_aim()
	_draw_projection()


func _physics_process(delta: float) -> void:
	if not enabled:
		return
	var dt := minf(delta, 0.05)
	_move(dt)
	if _action != 0:
		if aim.is_empty():
			_has_last_stamp = false
		else:
			_stroke_end = aim["position"]
			if brush_mode != 1:
				_paint_stroke(_stroke_end, dt)


func _move(dt: float) -> void:
	var keys := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))).limit_length()
	var input := basis * Vector3(keys.x, 0.0, keys.y)
	var shift := Input.is_physical_key_pressed(KEY_SHIFT)
	var jump := Input.is_physical_key_pressed(KEY_SPACE)
	var ground_y := terrain.get_height_at_world(position.x, position.z)
	var normal := terrain.get_normal_at_world(position.x, position.z)
	var depth := terrain.get_water_at_world(position.x, position.z)
	var in_water := depth > 0.25 and position.y < ground_y + depth + 0.7
	var flow := terrain.get_water_flow_at_world(position.x, position.z)
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var was_grounded := _grounded
	_steam_lock = maxf(0.0, _steam_lock - dt)
	_vault_glide = maxf(0.0, _vault_glide - dt)
	var updraft := terrain.get_steam_updraft_at(position)
	var gliding := not _grounded and (jump or _vault_glide > 0.0) and velocity.y <= 0.0
	var surfing := shift and in_water
	state = "RUN"
	if surfing:
		var direction := Vector3(flow.x, 0.0, flow.y) * 0.90 + input * 19.0
		horizontal = horizontal.lerp(direction.limit_length(38.0), 1.0 - exp(-dt * 4.0))
		state = "WATER SURF"
	elif shift and _grounded:
		var slope := Vector3(normal.x, 0.0, normal.z) * normal.y
		horizontal = (horizontal + (slope * 65.0 + input * 13.5) * dt) * exp(-dt * 0.83)
		horizontal = horizontal.limit_length(34.0)
		state = "SLIDE"
	elif _grounded:
		var run_speed := 8.0 if in_water else 13.0
		horizontal = horizontal.move_toward(input * run_speed, 56.0 * dt)
	elif not input.is_zero_approx():
		horizontal = horizontal.move_toward(input * maxf(14.0, horizontal.length()), dt * (15.0 if gliding else 8.0))
	if jump and not _jump_was_down and (_grounded or surfing):
		velocity.y = 10.8 if surfing else 9.6
		_grounded = false
	if updraft > 0.0 and _steam_lock <= 0.0:
		velocity.y = maxf(updraft, velocity.y)
		_steam_lock = 2.6
		_grounded = false
	if updraft > 0.0 and velocity.y > 6.0:
		state = "STEAM"
	elif gliding:
		state = "GLIDE"
	velocity.y -= (6.5 if gliding else 24.0) * dt
	if gliding:
		velocity.y = maxf(velocity.y, -4.1)
	var next := position + Vector3(horizontal.x, velocity.y, horizontal.z) * dt
	next.x = clampf(next.x, -255.0, 255.0)
	next.z = clampf(next.z, -255.0, 255.0)
	var floor_y := terrain.get_height_at_world(next.x, next.z)
	if surfing and depth > 1.0:
		var next_depth := terrain.get_water_at_world(next.x, next.z)
		floor_y += clampf(next_depth - 0.62, 0.0, 30.0)
	if next.y <= floor_y:
		var contact := terrain.get_normal_at_world(next.x, next.z)
		var rise := floor_y - ground_y
		if not surfing and rise > maxf(0.23, horizontal.length() * dt * 1.25) and contact.y < 0.64:
			var outward := Vector3(contact.x, 0.0, contact.z).normalized()
			horizontal -= outward * minf(horizontal.dot(outward), 0.0)
			next.x = clampf(position.x + horizontal.x * dt, -255.0, 255.0)
			next.z = clampf(position.z + horizontal.z * dt, -255.0, 255.0)
			floor_y = terrain.get_height_at_world(next.x, next.z)
		next.y = floor_y
		velocity.y = 0.0
		_grounded = true
	elif was_grounded and _grounded and next.y - floor_y < 0.42:
		next.y = floor_y
		velocity.y = 0.0
	else:
		_grounded = false
	position = next
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	_jump_was_down = jump


func _update_aim() -> void:
	aim = terrain.raycast_terrain(camera.global_position, -camera.global_basis.z, brush_range)


func _paint_stroke(point: Vector3, dt: float) -> void:
	var from := _last_stamp if _has_last_stamp else point
	var gap := Vector2(point.x - from.x, point.z - from.z).length()
	var steps := maxi(1, ceili(gap / maxf(0.75, brush_radius * 0.22)))
	for step in range(1, steps + 1):
		var stamp := from.lerp(point, float(step) / steps)
		var center := Vector2(stamp.x, stamp.z)
		var amount := brush_strength * dt / sqrt(float(steps))
		if brush_mode == 0:
			terrain.sculpt(center, brush_radius, amount * _action)
		elif _action > 0:
			terrain.sculpt(center, brush_radius, amount * 0.25, &"level", _stroke_start.y)
		else:
			terrain.sculpt(center, brush_radius, amount * 0.38, &"smooth")
	_last_stamp = point
	_has_last_stamp = true


func _finish_grade() -> void:
	var a := Vector2(_stroke_start.x, _stroke_start.z)
	var b := Vector2(_stroke_end.x, _stroke_end.z)
	var reach := a.distance_to(b)
	var lift := clampf(reach * 0.16 + 1.5, 2.5, brush_strength * 1.1 + 2.0)
	if _action > 0:
		var end_height := _stroke_end.y
		if absf(end_height - _stroke_start.y) < 3.0:
			end_height = _stroke_start.y + lift
		terrain.sculpt(a, brush_radius, 0.0, &"grade", _stroke_start.y, b, end_height)
	else:
		var depth := 1.5 + brush_strength * 0.48
		terrain.sculpt(a, brush_radius, 0.0, &"trench", _stroke_start.y - depth, b, _stroke_end.y - depth)


func _draw_projection() -> void:
	if aim.is_empty():
		if _proj_has_hit:
			_projection.clear_surfaces()
			_proj_has_hit = false
		return
	var hit: Vector3 = aim["position"]
	var unchanged := (_proj_has_hit
		and hit.distance_squared_to(_proj_pos) < 0.0025
		and absf(brush_radius - _proj_radius) < 0.02
		and brush_mode == _proj_mode
		and _action == _proj_action
		and terrain.edit_version == _proj_edit_version
		and not (brush_mode == 1 and _action != 0))
	if unchanged:
		return
	_proj_has_hit = true
	_proj_pos = hit
	_proj_radius = brush_radius
	_proj_mode = brush_mode
	_proj_action = _action
	_proj_edit_version = terrain.edit_version
	_projection.clear_surfaces()
	var center := Vector2(hit.x, hit.z)
	var color: Color = CUT_COLOR if _action < 0 else MODE_COLORS[brush_mode]
	var line_width := clampf(camera.global_position.distance_to(hit) * 0.0048, 0.16, 0.85)
	var inner_radius := maxf(0.15, brush_radius - line_width)
	const SEGMENTS := 36
	var inner_ring: Array[Vector3] = []
	var outer_ring: Array[Vector3] = []
	inner_ring.resize(SEGMENTS)
	outer_ring.resize(SEGMENTS)
	for i in range(SEGMENTS):
		var dir := Vector2.from_angle(TAU * i / SEGMENTS)
		inner_ring[i] = _projection_vertex(center + dir * inner_radius)
		outer_ring[i] = _projection_vertex(center + dir * brush_radius)
	_projection.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _projection_material)
	_projection.surface_set_color(color)
	for i in range(SEGMENTS):
		var next := (i + 1) % SEGMENTS
		var pa := inner_ring[i]
		var pb := outer_ring[i]
		var pc := outer_ring[next]
		var pd := inner_ring[next]
		_projection.surface_add_vertex(pa)
		_projection.surface_add_vertex(pb)
		_projection.surface_add_vertex(pc)
		_projection.surface_add_vertex(pa)
		_projection.surface_add_vertex(pc)
		_projection.surface_add_vertex(pd)
	_projection_strip(center - Vector2(brush_radius * 0.22, 0), center + Vector2(brush_radius * 0.22, 0), line_width * 0.42)
	_projection_strip(center - Vector2(0, brush_radius * 0.22), center + Vector2(0, brush_radius * 0.22), line_width * 0.42)
	if brush_mode == 1 and _action != 0:
		_projection_strip(Vector2(_stroke_start.x, _stroke_start.z), center, line_width * 0.55)
	_projection.surface_end()


func _projection_strip(a: Vector2, b: Vector2, width: float) -> void:
	var pieces := maxi(1, ceili(a.distance_to(b) / 1.6))
	var normal := (b - a).orthogonal().normalized() * width
	for i in range(pieces):
		var left := a.lerp(b, float(i) / pieces)
		var right := a.lerp(b, float(i + 1) / pieces)
		_projection_quad(left - normal, left + normal, right + normal, right - normal)


func _projection_quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> void:
	var pa := _projection_vertex(a)
	var pb := _projection_vertex(b)
	var pc := _projection_vertex(c)
	var pd := _projection_vertex(d)
	for point: Vector3 in [pa, pb, pc, pa, pc, pd]:
		_projection.surface_add_vertex(point)


func _projection_vertex(p: Vector2) -> Vector3:
	var x := clampf(p.x, -Terrain.EDGE, Terrain.EDGE)
	var z := clampf(p.y, -Terrain.EDGE, Terrain.EDGE)
	return Vector3(x, terrain.get_mesh_height_at_world(x, z) + 0.36, z)
