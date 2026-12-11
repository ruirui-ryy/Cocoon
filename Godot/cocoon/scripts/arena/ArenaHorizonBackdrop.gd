extends RefCounted

const RING_RADIUS := 470.0
const RING_STEPS := 48
const RING_HALF_WIDTH := 14.0
const RING_HALF_HEIGHT := 2.6
const SKIRT_SECTORS := 72
const SKIRT_BASE := -45.0
const CRIMSON := Color(1.0, 0.30, 0.22)
const CYAN := Color(0.16, 0.92, 1.0)


static func build(parent: Node3D) -> Node3D:
	var backdrop := Node3D.new()
	backdrop.name = "HorizonBackdrop"
	parent.add_child(backdrop)

	var obsidian := StandardMaterial3D.new()
	obsidian.albedo_color = Color(0.032, 0.038, 0.062)
	obsidian.roughness = 0.86
	var hull := StandardMaterial3D.new()
	hull.albedo_color = Color(0.075, 0.088, 0.12)
	hull.metallic = 0.52
	hull.roughness = 0.64
	var crimson := _beacon_material(CRIMSON, 4.2)
	var cyan := _beacon_material(CYAN, 3.8)
	var basalt := StandardMaterial3D.new()
	basalt.albedo_color = Color(0.028, 0.033, 0.055)
	basalt.roughness = 0.94
	_add_mesh(backdrop, _mountain_skirt(), Vector3.ZERO, basalt).name = "ObsidianMountainSkirt"

	var radii := [320.0, 372.0, 285.0, 345.0, 385.0, 305.0, 265.0, 365.0]
	var heights := [122.0, 165.0, 96.0, 142.0, 110.0, 155.0, 75.0, 135.0]
	for i in range(radii.size()):
		var angle := TAU * float(i) / radii.size() + 0.16
		var tower := Node3D.new()
		tower.name = "PerimeterTower%d" % (i + 1)
		tower.position = Vector3(sin(angle) * (radii[i] + 40.0), -20.0, cos(angle) * (radii[i] + 40.0))
		tower.rotation.y = angle
		backdrop.add_child(tower)
		_build_tower(tower, heights[i], obsidian, crimson if i % 2 == 0 else cyan)

	var ring := Node3D.new()
	ring.name = "BrokenOrbitalRing"
	ring.position.y = 125.0
	ring.rotation_degrees.x = 24.0
	backdrop.add_child(ring)
	var trim := _beacon_material(CYAN, 1.25)
	var ribs := StandardMaterial3D.new()
	ribs.albedo_color = Color(0.105, 0.12, 0.16)
	ribs.metallic = 0.52
	ribs.roughness = 0.70
	for i in range(4):
		var start := TAU * float(i) / 4.0 + 0.11
		var sweep := deg_to_rad(68.0 + float(i % 3) * 4.0)
		var lower_inner := Vector2(-RING_HALF_WIDTH, -RING_HALF_HEIGHT)
		var upper_outer := Vector2(RING_HALF_WIDTH, RING_HALF_HEIGHT)
		_add_mesh(ring, _ring_arc(start, sweep, lower_inner, upper_outer), Vector3.ZERO, hull)
		_add_mesh(ring, _ring_arc(start + 0.012, sweep - 0.024,
			lower_inner - Vector2(0.18, 0.16), lower_inner + Vector2(0.26, 0.28)),
			Vector3.ZERO, trim)
		for rib_index in range(9):
			var angle := start + sweep * (float(rib_index) + 0.5) / 9.0
			var position := Vector3(cos(angle) * RING_RADIUS, 0.0, sin(angle) * RING_RADIUS)
			var rib := _box(ring, position,
				Vector3(RING_HALF_WIDTH * 2.0 + 0.20, RING_HALF_HEIGHT * 2.0 + 0.55, 1.35), ribs)
			rib.rotation.y = -angle
	_add_dust(backdrop)
	return backdrop


static func _build_tower(tower: Node3D, height: float, stone: Material, beacon: Material) -> void:
	_column(tower, Vector3(0.0, height * 0.5, 0.0), height, 13.0, 6.0, stone)
	for side in [-1.0, 1.0]:
		_column(tower, Vector3(side * 10.0, height * 0.24, 0.0), height * 0.48, 8.0, 4.0, stone)
		_column(tower, Vector3(side * 7.5, height * 0.36, 0.0), height * 0.72, 5.0, 2.3, stone)
		var slit := _box(tower, Vector3(side * 0.9, height * 0.57, -8.8),
			Vector3(0.65, height * 0.56, 0.65), beacon)
		slit.rotation.x = atan(7.0 / height)
	_box(tower, Vector3(0.0, height + 0.8, 0.0), Vector3(10.4, 1.6, 1.5), beacon)
	_box(tower, Vector3(0.0, height + 2.4, 0.0), Vector3(1.1, 1.6, 5.5), beacon)


static func _mountain_skirt() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4127
	var sections: Array[PackedVector3Array] = []
	for i in range(SKIRT_SECTORS):
		var angle := TAU * float(i) / SKIRT_SECTORS
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var crest_radius := rng.randf_range(319.0, 365.0)
		var crest_height := rng.randf_range(18.0, 62.0)
		sections.append(PackedVector3Array([
			radial * 265.0 + Vector3.UP * SKIRT_BASE,
			radial * 265.0 + Vector3.UP * rng.randf_range(-16.0, -5.0),
			radial * crest_radius + Vector3.UP * crest_height,
			radial * rng.randf_range(398.0, 428.0) + Vector3.UP * rng.randf_range(18.0, 42.0),
			radial * 450.0 + Vector3.UP * SKIRT_BASE,
		]))
	for i in range(SKIRT_SECTORS):
		var current := sections[i]
		var next := sections[(i + 1) % SKIRT_SECTORS]
		for edge in range(current.size() - 1):
			_quad(surface, current[edge], current[edge + 1], next[edge + 1], next[edge])
	surface.generate_normals()
	return surface.commit()


static func _ring_arc(start: float, sweep: float, lower_inner: Vector2, upper_outer: Vector2) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile := [lower_inner, Vector2(upper_outer.x, lower_inner.y),
		upper_outer, Vector2(lower_inner.x, upper_outer.y)]
	var previous := PackedVector3Array()
	for step in range(RING_STEPS + 1):
		var angle := start + sweep * float(step) / RING_STEPS
		var radial := Vector3(cos(angle), 0.0, sin(angle))
		var current := PackedVector3Array()
		for point: Vector2 in profile:
			current.append(radial * (RING_RADIUS + point.x) + Vector3.UP * point.y)
		if step == 0:
			_quad(surface, current[0], current[1], current[2], current[3])
		else:
			for edge in range(profile.size()):
				var next := (edge + 1) % profile.size()
				_quad(surface, previous[edge], current[edge], current[next], previous[next])
		if step == RING_STEPS:
			_quad(surface, current[3], current[2], current[1], current[0])
		previous = current
	surface.generate_normals()
	return surface.commit()


static func _quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	surface.set_smooth_group(-1)
	for vertex: Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(vertex)


static func _column(parent: Node3D, position: Vector3, height: float, base: float, top: float,
		material: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 6
	mesh.rings = 0
	mesh.height = height
	mesh.bottom_radius = base
	mesh.top_radius = top
	var triangles := SurfaceTool.new()
	triangles.create_from(mesh, 0)
	triangles.deindex()
	var flat := SurfaceTool.new()
	flat.begin(Mesh.PRIMITIVE_TRIANGLES)
	flat.set_smooth_group(-1)
	for vertex: Vector3 in triangles.commit_to_arrays()[Mesh.ARRAY_VERTEX]:
		flat.add_vertex(vertex)
	flat.generate_normals()
	_add_mesh(parent, flat.commit(), position, material)


static func _box(parent: Node3D, position: Vector3, size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _add_mesh(parent, mesh, position, material)


static func _add_mesh(parent: Node3D, mesh: Mesh, position: Vector3, material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.position = position
	parent.add_child(instance)
	return instance


static func _beacon_material(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	return material


static func _add_dust(backdrop: Node3D) -> void:
	var dust := GPUParticles3D.new()
	dust.name = "ChargedIronDust"
	dust.position = Vector3(0.0, 22.0, 0.0)
	dust.amount = 220
	dust.lifetime = 9.0
	dust.preprocess = 4.0
	dust.visibility_aabb = AABB(Vector3(-61.0, -20.0, -61.0), Vector3(122.0, 62.0, 122.0))
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(60.0, 19.0, 60.0)
	motion.gravity = Vector3(0.0, 0.45, 0.0)
	var colors := Gradient.new()
	colors.colors = PackedColorArray([Color(0.16, 0.92, 1.0, 0.38), Color(1.0, 0.58, 0.18, 0.38)])
	colors.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	colors.offsets = PackedFloat32Array([0.0, 0.5])
	var palette := GradientTexture1D.new()
	palette.gradient = colors
	motion.color_initial_ramp = palette
	dust.process_material = motion

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	var quad := QuadMesh.new()
	quad.size = Vector2(0.11, 0.11)
	quad.material = material
	dust.draw_pass_1 = quad
	backdrop.add_child(dust)
