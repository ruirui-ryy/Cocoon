extends RefCounted

enum Kind { VIADUCT, DISH_BOWL, ENERGY_ARCH, HULL_WRECK, REACTOR_RUIN }

var _body: StaticBody3D
var _steel := _material(Color("242c38"))
var _armor := _material(Color("121721"))
var _rust := _material(Color("3d272a"))
var _cyan := _material(Color("44d8da"), 3.0)
var _amber := _material(Color("ffab4c"), 2.5)


func _init() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 31792
	noise.frequency = 0.085
	var image := noise.get_seamless_image(96, 96)
	image.convert(Image.FORMAT_RGB8)
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var shade := lerpf(0.64, 1.0, image.get_pixel(x, y).r)
			image.set_pixel(x, y, Color(shade, shade, shade))
	image.generate_mipmaps()
	var patina := ImageTexture.create_from_image(image)
	for material in [_steel, _armor, _rust]:
		material.albedo_texture = patina
		material.uv1_triplanar = true
		material.uv1_scale = Vector3.ONE * 0.16


func build(parent: Node3D, site: Dictionary, height_at: Callable) -> Dictionary:
	_body = StaticBody3D.new()
	_body.name = Kind.keys()[site.kind]
	_body.collision_layer = 1 | 2
	_body.collision_mask = 0
	_body.position = Vector3(site.point.x, site.height, site.point.y)
	_body.rotation.y = site.yaw
	parent.add_child(_body)
	_body.add_to_group("arena_setpiece")

	match site.kind:
		Kind.VIADUCT:
			return {"mount": _body.to_global(_viaduct(height_at))}
		Kind.DISH_BOWL:
			return {"mount": _body.to_global(_dish())}
		Kind.ENERGY_ARCH:
			_arch(height_at)
			return {"boost": {
				"center": _body.to_global(Vector3.UP * 2.0),
				"radius": 16.0,
				"forward": _body.global_basis.z,
				"cooldown": 0.0,
			}}
		Kind.HULL_WRECK:
			return {"mount": _body.to_global(_hull())}
		Kind.REACTOR_RUIN:
			return {"mount": _body.to_global(_reactor())}
	return {}


static func _material(color: Color, emission: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.55
	material.roughness = 0.77
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	return material


func _mesh(mesh: Mesh, transform_: Transform3D, material: Material) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.transform = transform_
	instance.material_override = material
	_body.add_child(instance)


func _shape(shape: Shape3D, transform_: Transform3D) -> void:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.transform = transform_
	_body.add_child(collider)


func _box(at: Vector3, size: Vector3, material: Material, solid := false, basis := Basis.IDENTITY) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var pose := Transform3D(basis, at)
	_mesh(mesh, pose, material)
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		_shape(shape, pose)


func _beam(a: Vector3, b: Vector3, width: float, depth: float, material: Material, solid := false) -> void:
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.95 else Vector3.UP).normalized()
	_box((a + b) * 0.5, Vector3(width, a.distance_to(b), depth), material, solid,
		Basis(side, axis, side.cross(axis)))


func _ground(local: Vector3, height_at: Callable) -> float:
	var point := _body.to_global(local)
	return float(height_at.call(point.x, point.z)) - _body.global_position.y


# SurfaceTool uses clockwise front faces. The same triangles drive the visual and physics surfaces.
func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for point: Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(point)


func _surface(surface: SurfaceTool, material: Material, solid := true) -> void:
	surface.generate_normals()
	surface.index()
	var mesh := surface.commit()
	_mesh(mesh, Transform3D.IDENTITY, material)
	if solid:
		var shape := mesh.create_trimesh_shape()
		shape.backface_collision = true
		_shape(shape, Transform3D.IDENTITY)


func _deck(profile: PackedVector3Array, material: Material, offset := Vector3.ZERO) -> void:
	# Each sample stores half-width, surface height, and longitudinal position.
	var down := Vector3.UP * 1.1
	var surface := SurfaceTool.new()
	var shell := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	shell.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(profile.size() - 1):
		var p := profile[i]
		var q := profile[i + 1]
		var a := Vector3(-p.x, p.y, p.z) + offset
		var b := p + offset
		var c := q + offset
		var d := Vector3(-q.x, q.y, q.z) + offset
		_quad(surface, a, b, c, d)
		_quad(surface, b, b - down, c - down, c)
		_quad(surface, a, d, d - down, a - down)
		_quad(shell, d - down, c - down, b - down, a - down)
		if i == 0:
			_quad(shell, a, a - down, b - down, b)
		if i == profile.size() - 2:
			_quad(shell, d, c, c - down, d - down)
		for sign_: float in [-1.0, 1.0]:
			var inset := Vector3(sign_ * 0.32, -0.16, 0.0)
			_beam(Vector3(sign_ * p.x, p.y, p.z) + offset - inset,
				Vector3(sign_ * q.x, q.y, q.z) + offset - inset, 0.25, 0.16, _cyan)
	_surface(surface, material)
	_surface(shell, material, false)


func _viaduct(height_at: Callable) -> Vector3:
	var ramp := PackedVector3Array()
	const RUN := 51.0
	const EASE_LENGTH := 6.0
	var climb_length := RUN - EASE_LENGTH * (1.0 - exp(-RUN / EASE_LENGTH))
	var entry := _ground(Vector3(0.0, 0.0, -53.0), height_at) - 0.6
	for i in range(21):
		var t := float(i) / 20.0
		var z := lerpf(-53.0, -2.0, t)
		var distance := RUN * t
		# Ease out of the sand, then steepen toward the break so there is
		# no intermediate crest to launch the player before the gap.
		var climb := (distance - EASE_LENGTH * (1.0 - exp(-distance / EASE_LENGTH))) / climb_length
		var y := lerpf(entry, 22.5, climb * 0.67 + t * t * 0.33)
		ramp.append(Vector3(lerpf(6.4, 6.2, t), y, z))
	_deck(ramp, _steel)
	_deck(PackedVector3Array([Vector3(5.8, 18.0, 32.0), Vector3(6.4, 18.0, 38.0),
		Vector3(6.4, 18.0, 53.0)]), _steel)
	for z: float in [-28.0, -10.0, 40.0, 51.0]:
		for side: float in [-1.0, 1.0]:
			var foot := Vector3(side * 9.0, 0.0, z - 4.0)
			foot.y = _ground(foot, height_at) - 2.0
			var head := Vector3(side * 4.9, 17.2 if z > 0.0 else (8.0 if z < -12.0 else 16.8), z)
			_beam(foot, head, 3.2, 3.5, _rust, true)
			_beam(foot + Vector3.UP * 2.0, head + Vector3(0.0, -2.4, 4.0), 1.05, 1.2, _armor)
		_box(Vector3(0.0, 16.9 if z > 0.0 else (7.3 if z < -12.0 else 16.3), z),
			Vector3(13.8, 1.1, 2.2), _armor)
	for side: float in [-1.0, 1.0]:
		_beam(Vector3(side * 6.1, 20.0, -2.0), Vector3(side * 5.7, 18.1, 0.0), 0.55, 0.45, _rust)
		_box(Vector3(side * 6.0, 17.6, 32.0), Vector3(0.6, 0.35, 0.55), _amber)
	return Vector3(0.0, 18.0, 46.0)


func _dish_point(radius: float, angle: float) -> Vector3:
	# Cap the slope so the tipped high lip still works as a player floor.
	var rise := 0.5 * (radius - 4.0 * (1.0 - exp(-radius / 4.0)))
	var point := Vector3(cos(angle) * radius, rise, sin(angle) * radius)
	return point.rotated(Vector3.RIGHT, deg_to_rad(24.0)) + Vector3.DOWN * 2.0


func _dish() -> Vector3:
	const SECTORS := 64
	const ROWS := 18
	const SHELL_OFFSET := Vector3.DOWN * 0.85
	var surface := SurfaceTool.new()
	var shell := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	shell.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hub := _dish_point(0.0, 0.0)
	for sector in range(SECTORS):
		var a := TAU * sector / SECTORS
		var b := TAU * ((sector + 1) % SECTORS) / SECTORS
		var first_a := _dish_point(23.0 / ROWS, a)
		var first_b := _dish_point(23.0 / ROWS, b)
		surface.add_vertex(hub)
		surface.add_vertex(first_a)
		surface.add_vertex(first_b)
		shell.add_vertex(hub + SHELL_OFFSET)
		shell.add_vertex(first_b + SHELL_OFFSET)
		shell.add_vertex(first_a + SHELL_OFFSET)
		for row in range(1, ROWS):
			var inner := 23.0 * row / ROWS
			var outer := 23.0 * (row + 1) / ROWS
			var inner_a := _dish_point(inner, a)
			var outer_a := _dish_point(outer, a)
			var outer_b := _dish_point(outer, b)
			var inner_b := _dish_point(inner, b)
			_quad(surface, inner_a, outer_a, outer_b, inner_b)
			_quad(shell, inner_b + SHELL_OFFSET, outer_b + SHELL_OFFSET,
				outer_a + SHELL_OFFSET, inner_a + SHELL_OFFSET)
		var rim_a := _dish_point(23.0, a)
		var rim_b := _dish_point(23.0, b)
		_quad(shell, rim_b, rim_a, rim_a + SHELL_OFFSET, rim_b + SHELL_OFFSET)
		_beam(rim_a + Vector3.DOWN * 0.28,
			rim_b + Vector3.DOWN * 0.28, 0.58, 0.6,
			_cyan if sector % 8 < 3 else _armor)
		if sector % 4 == 0:
			for row in range(4, ROWS):
				var inner := 23.0 * row / ROWS
				var outer := 23.0 * (row + 1) / ROWS
				var rib_depth := Vector3.DOWN * 0.31
				_beam(_dish_point(inner, a) + rib_depth,
					_dish_point(outer, a) + rib_depth, 0.72, 0.76,
					_cyan if row == 8 and sector % 8 == 0 else _rust)
	_surface(surface, _steel)
	_surface(shell, _steel, false)
	_box(hub + Vector3(0.0, 3.1, -1.5), Vector3(0.7, 7.2, 0.7), _armor, true)
	_beam(hub + Vector3(0.0, 5.0, -1.5), hub + Vector3(0.0, 9.0, -1.5), 0.35, 0.35, _cyan)
	var mount := Vector3(0.0, 0.5, 2.4)
	_box(mount - Vector3.UP * 0.35, Vector3(4.8, 0.7, 4.4), _rust, true)
	return mount


func _arch(height_at: Callable) -> void:
	for side: float in [-1.0, 1.0]:
		var foot := Vector3(side * 24.0, 0.0, 0.0)
		foot.y = _ground(foot, height_at) - 3.0
		var crown := Vector3(side * 18.5, 43.0, 0.0)
		_beam(foot, crown, 7.0, 8.0, _armor, true)
		for z: float in [-4.1, 4.1]:
			var start := foot + Vector3(0.0, 1.0, z)
			var end := crown + Vector3(0.0, 0.0, z)
			_beam(start, end, 3.0, 1.1, _rust)
			_beam(start + Vector3(-side * 2.0, 3.0, 0.0),
				end + Vector3(-side * 2.0, 2.0, 0.0), 0.42, 0.6, _cyan)
		for i in range(1, 6):
			_box(foot.lerp(crown, i / 6.0), Vector3(8.6, 1.2, 9.0), _steel, true)
	for y: float in [41.8, 47.0]:
		_box(Vector3(0.0, y, 0.0), Vector3(49.0, 1.7, 7.0), _steel, true)
	for x in range(-24, 24, 6):
		_beam(Vector3(x, 42.0, 2.8), Vector3(x + 6, 47.0, 2.8), 0.95, 1.0, _rust, true)
		_beam(Vector3(x, 47.0, -2.8), Vector3(x + 6, 42.0, -2.8), 0.95, 1.0, _rust, true)
	_box(Vector3(0.0, 41.5, -3.55), Vector3(42.0, 0.36, 0.4), _cyan)
	for x: float in [-12.0, -5.0, 9.0]:
		var elbow := Vector3(x + 0.8, 36.0 + x * 0.2, 0.6)
		_beam(Vector3(x, 42.0, -1.0), elbow, 0.4, 0.5, _armor, true)
		_beam(elbow, elbow + Vector3(2.2, -3.3, 0.8), 0.33, 0.35, _rust, true)
		_box(elbow, Vector3.ONE * 0.6, _amber)


func _hull() -> Vector3:
	var upper := PackedVector3Array()
	var floor_profile := PackedVector3Array()
	for i in range(13):
		var t := i / 12.0
		var z := lerpf(-36.0, 36.0, t)
		var width := 7.5 + 2.8 * sin(t * PI) - 4.0 * pow(t, 5.0)
		var floor_y := lerpf(-2.4, 21.0, t * smoothstep(0.0, 0.22, t))
		var roof_y := 0.3 + 27.7 * t
		upper.append(Vector3(width, roof_y, z))
		floor_profile.append(Vector3(width * 0.92, floor_y, z))
		if i == 0:
			continue
		for side: float in [-1.0, 1.0]:
			var foot := Vector3(side * width * 0.92, floor_y - 0.5, z)
			var elbow := Vector3(side * (width + 1.15), roof_y - 2.4, z)
			var crown := Vector3(side * width * 0.88, roof_y - 0.25, z)
			_beam(foot, elbow, 1.08, 1.3, _rust, true)
			_beam(elbow, crown, 1.15, 1.2, _armor, true)
			var last := upper[i - 1]
			var rail_start := Vector3(side * last.x * 0.96, last.y - 1.45, last.z)
			var rail_end := Vector3(side * width * 0.96, roof_y - 1.45, z)
			_beam(rail_start, rail_end, 0.42, 0.44, _amber if i % 3 == 0 else _steel)
			if i % 4 in [1, 2]:
				var offset := Vector3(side * 0.68, -2.0, 0.0)
				_beam(rail_start + offset, rail_end + offset, 0.72, 2.9, _armor, true)
	_deck(floor_profile, _rust)
	_deck(upper, _steel)
	_deck(PackedVector3Array([Vector3(2.2, -2.8, -45.0), Vector3(2.2, -2.15, -41.0),
		Vector3(2.2, -0.75, -37.5), Vector3(2.2, 0.31, -35.98)]), _steel, Vector3(4.8, 0.0, 0.0))
	var prow := upper[10].lerp(upper[11], 0.5)
	return Vector3(0.0, prow.y, prow.z)


func _reactor() -> Vector3:
	for step in range(4):
		var radius := 17.0 - 3.8 * step
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = radius
		cylinder.bottom_radius = radius
		cylinder.height = 1.25 if step > 0 else 2.6
		cylinder.radial_segments = 32
		var pose := Transform3D(Basis.IDENTITY, Vector3.UP * (1.25 * step - (0.8 if step == 0 else 0.125)))
		_mesh(cylinder, pose, _rust if step % 2 == 0 else _steel)
		var shape := CylinderShape3D.new()
		shape.radius = radius
		shape.height = cylinder.height
		_shape(shape, pose)
	for index in range(4):
		var angle := PI * 0.25 + index * PI * 0.5
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		var foot := outward * 15.3
		var tip := outward * 8.8 + Vector3.UP * 25.0
		_beam(foot, tip, 4.6, 4.7, _armor, true)
		_beam(foot - outward * 2.45 + Vector3.UP, tip - outward * 2.45, 0.46, 0.6, _cyan)
		for t: float in [0.23, 0.55, 0.83]:
			_box(foot.lerp(tip, t), Vector3(5.2, 0.86, 5.2), _rust, true)
	for level in range(2):
		for segment in range(24):
			if segment % 6 in [0, 1]:
				continue
			var a := segment * TAU / 24.0
			var b := (segment + 1) * TAU / 24.0
			var radius := 11.7 - level * 1.5
			var y := 15.7 + level * 5.2
			_beam(Vector3(cos(a) * radius, y, sin(a) * radius),
				Vector3(cos(b) * radius, y, sin(b) * radius), 0.56, 0.64,
				_amber if level == 0 else _cyan)
	for side: float in [-1.0, 1.0]:
		_beam(Vector3(side * 4.8, 3.4, 1.6), Vector3(side * 3.7, 7.6, 2.2), 1.2, 3.1, _rust, true)
	for side: float in [-1.0, 1.0]:
		var approach := PackedVector3Array([
			Vector3(2.7, -0.4, -21.0), Vector3(2.7, 0.56, -17.1),
			Vector3(2.7, 1.81, -13.3), Vector3(2.7, 3.06, -9.5),
			Vector3(2.5, 4.29, -5.7), Vector3(2.5, 4.29, -4.6)])
		if side > 0.0:
			approach.reverse()
			for i in range(approach.size()):
				approach[i].z *= -1.0
		_deck(approach, _steel)
	return Vector3(0.0, 4.25, 0.0)
