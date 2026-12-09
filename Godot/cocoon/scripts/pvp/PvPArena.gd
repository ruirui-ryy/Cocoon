extends Node3D

const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")
const Presets = preload("res://scripts/pvp/PvPMapPresets.gd")
const NetworkTerrain = preload("res://scripts/pvp/PvPTerrainSync.gd")
const SUNSET_PATH := "res://assets/hdri/qwantani_sunset_puresky_2k.hdr"

@export_enum("Severed Ring", "Bipolar Foundry") var mode: int = 0

var preset: Presets
var terrain: NetworkTerrain
var overlook: Camera3D
var core_material: StandardMaterial3D
var authoritative := false
var _render_world := true
var fodder: Array[ArenaFodder] = []
var boost_centers: PackedVector3Array = PackedVector3Array()
var _boost_rings: Array[Node3D] = []
var _fodder_rows: Array = []

var basalt := _material(Color(0.095, 0.075, 0.08), 0.1)
var steel := _material(Color(0.29, 0.20, 0.13), 0.64)
var cyan := _material(Color(0.12, 0.69, 0.83), 0.4, 1.15)


func _ready() -> void:
	preset = Presets.new(mode)
	_render_world = DisplayServer.get_name() != "headless"
	if _render_world:
		_setup_environment()
	terrain = NetworkTerrain.new()
	terrain.name = "SandTerrain"
	terrain.preset = preset
	terrain.grid_size = int(preset.half_size.x * 2.0) + 1
	terrain.mesh_tile_size = 32
	terrain.render_terrain = _render_world
	terrain.cell_size = 1.0
	terrain.minimum_height = -10.0
	terrain.maximum_height = 19.0
	terrain.power_network_enabled = false
	terrain.collision_layer = 2
	terrain.collision_mask = 0
	add_child(terrain)
	terrain.set_physics_process(false)
	terrain.restore_preset(authoritative)
	_make_perimeter()
	_build_boost_points()
	if mode == Presets.RING:
		_build_ring()
	else:
		_build_foundry()
	_build_side_route_cover()
	if _render_world:
		_make_core()


func _build_boost_points() -> void:
	for point in preset.boost_points():
		var at := Vector3(point.x, 0, point.y)
		at.y = preset.elevation(point.x, point.y) + 0.9
		boost_centers.append(at)
		if not _render_world:
			continue
		var ring := MeshInstance3D.new()
		var mesh := TorusMesh.new()
		mesh.inner_radius = 1.86
		mesh.outer_radius = 2.25
		ring.mesh = mesh
		ring.position = at
		ring.material_override = _material(Color(0.30, 1.0, 0.47), 0.25, 2.0)
		add_child(ring)
		_boost_rings.append(ring)


func update_boost_points() -> void:
	for index in boost_centers.size():
		var at := boost_centers[index]
		at.y = terrain.get_height_at_world_pos(at) + 0.9
		boost_centers[index] = at
		if _render_world:
			_boost_rings[index].position = at


func reset_fodder() -> void:
	for bug in fodder:
		if is_instance_valid(bug):
			remove_child(bug)
			bug.queue_free()
	fodder.clear()
	_fodder_rows.clear()
	for point in preset.fodder_points():
		var bug := ArenaFodder.new()
		bug.setup(terrain, null, null)
		bug.position = Vector3(point.x, preset.elevation(point.x, point.y) + 0.12, point.y)
		add_child(bug)
		bug.set_physics_process(false)
		# Leave character collision prediction independent of the neutral mobs.
		bug.collision_mask = 3 if authoritative else 0
		if not authoritative:
			bug.collision_layer = 0
		bug.hide()
		fodder.append(bug)


func advance_fodder(fighters: Array[Fighter], delta: float) -> void:
	for bug in fodder:
		if not is_instance_valid(bug) or bug.is_queued_for_deletion():
			continue
		var target: Fighter
		var nearest := 25.0 * 25.0
		for fighter in fighters:
			if fighter.health <= 0 or not fighter.connected:
				continue
			var distance := bug.global_position.distance_squared_to(fighter.global_position)
			if distance < nearest:
				nearest = distance
				target = fighter
		bug.show()
		bug.set_target(target)
		bug._physics_process(delta)


func fodder_snapshot() -> Array:
	var rows: Array = []
	for bug in fodder:
		if is_instance_valid(bug) and not bug.is_queued_for_deletion() and bug.visible:
			rows.append([bug.position, bug.rotation.y, bug.hp])
		else:
			rows.append([])
	return rows


func apply_fodder_snapshot(rows: Array) -> void:
	for index in mini(rows.size(), fodder.size()):
		var bug := fodder[index]
		var row: Array = rows[index]
		if row.is_empty():
			if bug.visible and _render_world:
				ArenaVFX.spawn_shockwave_ring(self, bug.position, 1.8, Color(1.0, 0.56, 0.22), 0.25)
			bug.hide()
			continue
		if not bug.visible:
			bug.position = row[0]
			bug.rotation.y = row[1]
			bug.show()
		if not is_equal_approx(bug.hp, row[2]):
			bug.hp = row[2]
			bug.refresh_health_display()
	_fodder_rows = rows


func render_fodder(delta: float) -> void:
	if authoritative:
		return
	var blend := 1.0 - exp(-20.0 * delta)
	for index in mini(_fodder_rows.size(), fodder.size()):
		var row: Array = _fodder_rows[index]
		if row.is_empty():
			continue
		var bug := fodder[index]
		bug.position = bug.position.lerp(row[0], blend)
		bug.rotation.y = lerp_angle(bug.rotation.y, row[1], blend)


func _setup_environment() -> void:
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	var panorama := PanoramaSkyMaterial.new()
	panorama.panorama = load(SUNSET_PATH) as Texture2D
	panorama.energy_multiplier = 0.46
	var sky := Sky.new()
	sky.sky_material = panorama
	settings.background_mode = Environment.BG_SKY
	settings.sky = sky
	settings.tonemap_mode = Environment.TONE_MAPPER_ACES
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color(0.78, 0.73, 0.75)
	settings.ambient_light_energy = 0.55
	settings.fog_enabled = true
	settings.fog_light_color = Color(0.55, 0.32, 0.22)
	settings.fog_sky_affect = 0.32
	settings.fog_density = 0.002
	environment.environment = settings
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-28, -47, 0)
	sun.light_color = Color(1.0, 0.69, 0.42)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)
	overlook = Camera3D.new()
	add_child(overlook)
	overlook.position = Vector3(0, preset.half_size.y * 0.9, preset.half_size.y * 0.94)
	overlook.look_at(Vector3(0, 0, -4))
	overlook.make_current()


func _make_perimeter() -> void:
	var half := preset.half_size
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side * (half.x + 0.5), 3.0, 0), Vector3(1, 24, half.y * 2.0), basalt)
		_box(Vector3(0, 3.0, side * (half.y + 0.5)), Vector3(half.x * 2.0 + 2.0, 24, 1), basalt)
		for x in range(-int(half.x) + 6, int(half.x), 12):
			_box(Vector3(x, 5.4, side * (half.y - 0.6)), Vector3(3.4, 0.22, 0.25), cyan, false)
		for z in range(-int(half.y) + 6, int(half.y), 12):
			_box(Vector3(side * (half.x - 0.6), 5.4, z), Vector3(0.25, 0.22, 3.4), cyan, false)


func _build_ring() -> void:
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side * 8.0, 1.8, 4.0), Vector3(3.2, 3.6, 4.5), basalt, true, Vector3(0, side * 0.4, 0))
		_box(Vector3(side * 13.0, 0.95, -8.0), Vector3(3.2, 1.9, 2.2), basalt)
		_bridge_deck(Vector3(side * 11.0, 4.6, -16.0), Vector3(16, 0.8, 4.5))
		_ramp(Vector3(side * 27.0, 0.75, -16), Vector3(side * 19.0, 5, -16), 4.5)
		_box(Vector3(side * 14, 2.0, -16), Vector3(1.8, 4.4, 1.8), steel)
		_box(Vector3(side * 39.0, 8.06, 4), Vector3(7, 0.12, 0.38), cyan, false)


func _build_foundry() -> void:
	for side: float in [-1.0, 1.0]:
		_bridge_deck(Vector3(0, 4.6, side * 24), Vector3(37, 0.8, 5.4))
		for end: float in [-1.0, 1.0]:
			_ramp(Vector3(end * 33, 0.05, side * 24), Vector3(end * 18.5, 5, side * 24), 5.4)
			_box(Vector3(end * 18, -0.25, side * 24), Vector3(1.3, 9.1, 1.4), steel)
		_box(Vector3(side * 12.5, 1.5, -side * 3.5), Vector3(3.3, 3, 4), basalt)
		for z: float in [-11.5, 11.5]:
			_box(Vector3(side * 62, 12.1, z), Vector3(9, 0.16, 0.28), cyan, false)
			_box(Vector3(side * 67, 12.3, z), Vector3(2.2, 4.4, 3.0), steel)


func _build_side_route_cover() -> void:
	var x := 33.0 if mode == Presets.FOUNDRY else 22.0
	var z := preset.side_route_z(x) - (4.9 if mode == Presets.FOUNDRY else 4.2)
	for side: float in [-1.0, 1.0]:
		for lane: float in [-1.0, 1.0]:
			var ground := preset.elevation(side * x, lane * z)
			_box(Vector3(side * x, ground + 1.05, lane * z), Vector3(3.5, 3.1, 1.4), basalt)


func _ramp(start: Vector3, finish: Vector3, width: float) -> void:
	var normal := (finish - start).normalized().cross(Vector3.FORWARD).normalized()
	if normal.y < 0.0:
		normal = -normal
	var angle := atan2(finish.y - start.y, finish.x - start.x)
	_box((start + finish) * 0.5 - normal * 0.3, Vector3(start.distance_to(finish), 0.6, width),
		steel, true, Vector3(0, 0, angle))


func _bridge_deck(center: Vector3, size: Vector3) -> void:
	_box(center, size, steel)
	for side: float in [-1.0, 1.0]:
		_box(center + Vector3(0, size.y * 0.5 + 0.015, side * (size.z * 0.5 - 0.2)),
			Vector3(size.x, 0.03, 0.17), cyan, false)


func _make_core() -> void:
	core_material = _material(Color(0.22, 0.33, 0.36), 0.4, 0.4)
	var marker := MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = Presets.CORE_RADIUS - 0.14
	ring.outer_radius = Presets.CORE_RADIUS
	marker.mesh = ring
	marker.material_override = core_material
	marker.position.y = 0.13
	add_child(marker)


func set_core(active: bool, team: int) -> void:
	var tint := Color(0.22, 0.33, 0.36)
	if active:
		tint = [Color.CYAN, Color(1, 0.44, 0.19), Color(1, 0.87, 0.44)][team if team >= 0 else 2]
	core_material.albedo_color = tint
	core_material.emission = tint
	core_material.emission_energy_multiplier = 1.2 if active else 0.35


func _material(color: Color, metallic: float, glow: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = 0.69
	material.emission_enabled = glow > 0.0
	material.emission = color
	material.emission_energy_multiplier = glow
	return material


func _box(center: Vector3, size: Vector3, material: Material, solid: bool = true,
		angles: Vector3 = Vector3.ZERO) -> void:
	var parent: Node3D = self
	if solid:
		var body := StaticBody3D.new()
		body.position = center
		body.rotation = angles
		var collision := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		collision.shape = box
		body.add_child(collision)
		add_child(body)
		parent = body
	if not _render_world:
		return
	var mesh_node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_node.mesh = mesh
	mesh_node.material_override = material
	if not solid:
		mesh_node.position = center
		mesh_node.rotation = angles
	parent.add_child(mesh_node)
