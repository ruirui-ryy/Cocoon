extends Node3D

signal wave_spawned

const Terrain = preload("res://scripts/geo/GeoTerrain.gd")
const LIMIT := 48
const GRAVITY := Vector3(0.0, -25.0, 0.0)

class Boulder:
	var visual: MeshInstance3D
	var material: StandardMaterial3D
	var velocity := Vector3.ZERO
	var spin := Vector3.ZERO
	var orientation := Quaternion.IDENTITY
	var radius := 3.0
	var heat := 0.0
	var breach_cooldown := 0.0
	var grounded := false

var terrain: Terrain
var rocks: Array[Boulder] = []
var _random := RandomNumberGenerator.new()
var _shapes: Array[ArrayMesh] = []


func _ready() -> void:
	_random.seed = 928317
	for variant in range(6):
		_shapes.append(_rock_mesh())
	_random.seed = 928317


func reset() -> void:
	for rock in rocks:
		rock.visual.queue_free()
	rocks.clear()
	_random.seed = 928317


func spawn_wave() -> void:
	for i in range(10):
		var x := -167.0 + i * 37.0 + _random.randf_range(-9.0, 9.0)
		var z := _random.randf_range(-227.0, -205.0)
		var y := terrain.get_height_at_world(x, z)
		_spawn(Vector3(x, y + 8.0, z), Vector3(_random.randf_range(-2.0, 2.0), 0.0, 8.0))
	wave_spawned.emit()


func spawn_above(point: Vector3) -> void:
	for i in range(3):
		var angle := i * TAU / 3.0
		var offset := Vector3(cos(angle) * 5.8, 0.0, sin(angle) * 5.8)
		var p := point + offset
		p.x = clampf(p.x, -248.0, 248.0)
		p.z = clampf(p.z, -248.0, 248.0)
		p.y = maxf(point.y, terrain.get_height_at_world(p.x, p.z)) + 25.0 + 4.0 * i
		_spawn(p, Vector3.ZERO)


func _spawn(point: Vector3, velocity: Vector3) -> void:
	if rocks.size() == LIMIT:
		var oldest: Boulder = rocks.pop_front()
		oldest.visual.queue_free()
	var rock := Boulder.new()
	rock.radius = _random.randf_range(2.5, 4.5)
	rock.velocity = velocity
	rock.visual = MeshInstance3D.new()
	rock.visual.mesh = _shapes[_random.randi_range(0, _shapes.size() - 1)]
	rock.material = StandardMaterial3D.new()
	rock.material.albedo_color = Color("#655249").lerp(Color("#b39371"), _random.randf() * 0.56)
	rock.material.roughness = 0.92
	rock.material.emission_enabled = true
	rock.material.emission = Color("#ff561e")
	rock.material.emission_energy_multiplier = 0.0
	rock.visual.material_override = rock.material
	add_child(rock.visual)
	rock.visual.position = point
	rock.visual.scale = Vector3.ONE * rock.radius
	rocks.append(rock)


func _physics_process(delta: float) -> void:
	var dt := minf(delta, 0.05) * 0.5
	for substep in range(2):
		for rock in rocks:
			_integrate(rock, dt)
		_collide_rocks()
	for rock in rocks:
		var speed_sq := rock.velocity.length_squared()
		if speed_sq < 0.09 and rock.grounded:
			rock.spin = rock.spin.move_toward(Vector3.ZERO, delta * 12.0)
		var rotation_speed := rock.spin.length()
		if rotation_speed > 0.02:
			var step_q := Quaternion(rock.spin / rotation_speed, minf(rotation_speed * delta, 0.7))
			rock.orientation = (step_q * rock.orientation).normalized()
		rock.visual.transform = Transform3D(Basis(rock.orientation).scaled(Vector3.ONE * rock.radius), rock.visual.position)
		rock.material.emission_energy_multiplier = rock.heat * 1.9


func _integrate(rock: Boulder, dt: float) -> void:
	var p := rock.visual.position
	var ground := terrain.get_height_at_world(p.x, p.z)
	var water_depth := terrain.get_water_at_world(p.x, p.z)
	var submerged := clampf((ground + water_depth - p.y + rock.radius) / (rock.radius * 2.0), 0.0, 1.0)
	var current := terrain.get_water_flow_at_world(p.x, p.z)
	var heat_depth := terrain.get_lava_at_world(p.x, p.z)
	var in_lava := heat_depth > 0.08 and p.y - rock.radius < ground + heat_depth
	rock.heat = move_toward(rock.heat, 1.0 if in_lava else 0.0, dt * (1.1 if in_lava else 0.11))
	rock.breach_cooldown = maxf(0.0, rock.breach_cooldown - dt)
	rock.velocity += GRAVITY * dt
	rock.velocity += (Vector3(current.x, 4.3, current.y) - rock.velocity) * submerged * dt * 1.45
	rock.velocity = rock.velocity.limit_length(73.0)
	var next := p + rock.velocity * dt
	var limit := Terrain.EDGE - rock.radius
	if absf(next.x) > limit:
		next.x = clampf(next.x, -limit, limit)
		rock.velocity.x *= -0.52
	if absf(next.z) > limit:
		next.z = clampf(next.z, -limit, limit)
		rock.velocity.z *= -0.52
	var normal := terrain.get_normal_at_world(next.x, next.z)
	var floor_y := terrain.get_height_at_world(next.x, next.z)
	var clearance := (next.y - floor_y) * normal.y
	rock.grounded = false
	if clearance <= rock.radius:
		var incoming := -rock.velocity.dot(normal)
		var glass := terrain.get_obsidian_at_world(next.x, next.z)
		var soft := terrain.get_sand_at_world(next.x, next.z)
		var horizontal := Vector2(rock.velocity.x, rock.velocity.z)
		var slope := Vector2(normal.x, normal.z)
		var head_on := -horizontal.normalized().dot(slope.normalized()) if horizontal.length_squared() > 0.01 and slope.length_squared() > 0.001 else 0.0
		if incoming > 11.0 and horizontal.length() > 14.0 and head_on > 0.65 and normal.y < 0.82 \
				and soft > 0.3 and glass < 0.13 and rock.breach_cooldown <= 0.0:
			var hit := Vector2(next.x, next.z) + horizontal.normalized() * rock.radius * 0.55
			terrain.sculpt(hit, rock.radius * 2.1, -minf(8.5, incoming * 0.40))
			rock.velocity *= 0.76
			rock.breach_cooldown = 0.20
			floor_y = terrain.get_height_at_world(next.x, next.z)
			normal = terrain.get_normal_at_world(next.x, next.z)
			clearance = (next.y - floor_y) * normal.y
			incoming = -rock.velocity.dot(normal)
		if clearance <= rock.radius:
			rock.grounded = true
			var penetration := rock.radius - clearance
			next += normal * penetration
			if incoming > 0.0:
				var bounce := 0.48 if (glass > 0.13 and incoming > 3.5) else (0.20 if incoming > 7.0 else 0.0)
				rock.velocity += normal * incoming * (1.0 + bounce)
			var drag := 0.38 + submerged * 0.75
			rock.velocity *= exp(-dt * drag)
			if normal.y > 0.84 and submerged < 0.15 and rock.velocity.length_squared() < 0.36:
				rock.velocity = rock.velocity.move_toward(Vector3.ZERO, dt * 6.0)
			if rock.velocity.length_squared() > 0.09:
				var rolling := normal.cross(rock.velocity) / rock.radius
				rock.spin = rock.spin.lerp(rolling, minf(dt * 10.0, 1.0))
			else:
				rock.spin = rock.spin.move_toward(Vector3.ZERO, dt * 10.0)
	next.x = clampf(next.x, -limit, limit)
	next.z = clampf(next.z, -limit, limit)
	rock.visual.position = next


func _collide_rocks() -> void:
	for i in range(rocks.size()):
		var a := rocks[i]
		for j in range(i + 1, rocks.size()):
			var b := rocks[j]
			var separation := b.visual.position - a.visual.position
			var spacing := a.radius + b.radius
			var distance_squared := separation.length_squared()
			if distance_squared >= spacing * spacing:
				continue
			var distance := sqrt(distance_squared)
			var axis := separation / distance if distance > 0.001 else Vector3.RIGHT
			var inv_a := 1.0 / pow(a.radius, 3.0)
			var inv_b := 1.0 / pow(b.radius, 3.0)
			var correction := axis * (spacing - distance) * 0.52 / (inv_a + inv_b)
			a.visual.position -= correction * inv_a
			b.visual.position += correction * inv_b
			var closing := (a.velocity - b.velocity).dot(axis)
			if closing > 0.0:
				var restitution := 0.32 if closing > 2.2 else 0.0
				var impulse := axis * closing * (1.0 + restitution) / (inv_a + inv_b)
				a.velocity -= impulse * inv_a
				b.velocity += impulse * inv_b
				if closing < 2.2:
					a.velocity *= 0.94
					b.velocity *= 0.94


func _rock_mesh() -> ArrayMesh:
	var rings: Array[PackedVector3Array] = []
	const SEGMENTS := 9
	const LATITUDES := 6
	for row in range(1, LATITUDES):
		var ring := PackedVector3Array()
		var latitude := PI * row / LATITUDES
		for column in range(SEGMENTS):
			var azimuth := TAU * (column + (row % 2) * 0.5) / SEGMENTS
			var radius := _random.randf_range(0.87, 1.11)
			ring.append(Vector3(sin(latitude) * cos(azimuth), cos(latitude),
				sin(latitude) * sin(azimuth)) * radius)
		rings.append(ring)
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for col in range(SEGMENTS):
		var adjacent := (col + 1) % SEGMENTS
		_triangle(mesh, Vector3.UP, rings[0][col], rings[0][adjacent])
		for row in range(rings.size() - 1):
			_triangle(mesh, rings[row][col], rings[row + 1][col], rings[row][adjacent])
			_triangle(mesh, rings[row][adjacent], rings[row + 1][col], rings[row + 1][adjacent])
		_triangle(mesh, Vector3.DOWN, rings[-1][col], rings[-1][adjacent])
	return mesh.commit()


func _triangle(mesh: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	if normal.dot(a + b + c) < 0.0:
		var temporary := b
		b = c
		c = temporary
		normal = -normal
	mesh.set_normal(normal)
	mesh.add_vertex(a)
	mesh.add_vertex(b)
	mesh.add_vertex(c)
