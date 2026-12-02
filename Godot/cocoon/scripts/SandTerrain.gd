class_name SandTerrain
extends StaticBody3D

signal power_circuit_changed(is_powered: bool)

const CELL_SIZE: float = 0.5

const TALUS_ANGLE_DEG: float = 32.0
const EROSION_ITERATIONS: int = 1
const EROSION_RATE: float = 0.24
const AVALANCHE_MAX_SPEED: float = 3.6
const SETTLE_EPSILON: float = 0.0004
const COLLISION_UPDATE_INTERVAL: int = 3
const LIFT_MAX_STRETCH_RATE: float = 3.8
const MAX_SURFACE_RISE_SPEED: float = 14.5
const LIFT_EXPAND_PAD: int = 6

const IRON_SAND_SHADER: Shader = preload("res://shaders/iron_sand.gdshader")

@export var grid_size: int = 64
@export var maximum_height: float = 10.0
@export var power_source_pos: Vector3 = Vector3(-10.0, 0.0, 1.5)
@export var power_receiver_pos: Vector3 = Vector3(8.5, 0.0, -10.5)
@export var power_node_radius: float = 2.6
@export var power_network_enabled: bool = true
@export var minimum_height: float = -0.5

var heights: PackedFloat32Array = PackedFloat32Array()
var magnetized: PackedFloat32Array = PackedFloat32Array()
var powered: PackedByteArray = PackedByteArray()

var is_dirty: bool = false
var has_active_sand: bool = false
var is_gate_powered: bool = false
var active_collapse_intensity: float = 0.0
var avalanche_center: Vector3 = Vector3.ZERO

var _delta_heights: PackedFloat32Array = PackedFloat32Array()
var _height_velocity: PackedFloat32Array = PackedFloat32Array()
var _collision_heights: PackedFloat32Array = PackedFloat32Array()
var _prev_powered: PackedByteArray = PackedByteArray()
var _bfs_queue: PackedInt32Array = PackedInt32Array()
var _lift_mask: PackedByteArray = PackedByteArray()
var _lift_base_heights: PackedFloat32Array = PackedFloat32Array()
var _lift_spine_heights: PackedFloat32Array = PackedFloat32Array()
var _lift_dist: PackedFloat32Array = PackedFloat32Array()
var _lift_local_max_dist: PackedFloat32Array = PackedFloat32Array()
var _lift_u: PackedFloat32Array = PackedFloat32Array()
var _lift_work_g: PackedFloat32Array = PackedFloat32Array()
var _lift_fixed_bg: PackedFloat32Array = PackedFloat32Array()
var _lift_init_mass: PackedFloat32Array = PackedFloat32Array()
var _lift_flat_mass: PackedFloat32Array = PackedFloat32Array()
var _lift_init_mag: PackedFloat32Array = PackedFloat32Array()

var _vertices: PackedVector3Array = PackedVector3Array()
var _normals: PackedVector3Array = PackedVector3Array()
var _colors: PackedColorArray = PackedColorArray()
var _uvs: PackedVector2Array = PackedVector2Array()
var _indices: PackedInt32Array = PackedInt32Array()
var _mesh_arrays: Array = []

var _array_mesh: ArrayMesh = ArrayMesh.new()
var _heightmap_shape: HeightMapShape3D
var _brush_mesh: ImmediateMesh = ImmediateMesh.new()
var _brush_material: StandardMaterial3D = StandardMaterial3D.new()

var _magnetize_particles: CPUParticles3D
var _avalanche_particles: CPUParticles3D
var _demagnetize_particles: CPUParticles3D
var _lift_beam_mesh: ImmediateMesh = ImmediateMesh.new()
var _lift_beam_material: StandardMaterial3D = StandardMaterial3D.new()
var _lift_beam_instance: MeshInstance3D

var _vertex_count: int = 4096
var _lift_active: bool = false
var _lift_min_x: int = 64
var _lift_max_x: int = -1
var _lift_min_z: int = 64
var _lift_max_z: int = -1
var _lift_exp_min_x: int = 64
var _lift_exp_max_x: int = -1
var _lift_exp_min_z: int = 64
var _lift_exp_max_z: int = -1
var _lift_center: Vector3 = Vector3.ZERO
var _lift_peak_height: float = 0.0
var _lift_initial_volume: float = 0.0
var _lift_stretch: float = 0.0

var _talus_ortho: float = 0.0
var _talus_diag: float = 0.0
var _half_span: float = 0.0

# Active erosion bounding rect (inclusive grid coordinates)
var _active_min_x: int = 64
var _active_max_x: int = -1
var _active_min_z: int = 64
var _active_max_z: int = -1

# Dirty mesh bounding rect (inclusive grid coordinates)
var _mesh_dirty_min_x: int = 64
var _mesh_dirty_max_x: int = -1
var _mesh_dirty_min_z: int = 64
var _mesh_dirty_max_z: int = -1

# Throttled Jolt collision sync, power dirty flag & brush indicator cache
var _power_dirty: bool = false
var _just_raised: bool = false
var _collision_dirty: bool = false
var _collision_cooldown: int = 0
var _mesh_version: int = 0
var _last_brush_pos: Vector3 = Vector3(INF, INF, INF)
var _last_brush_radius: float = -1.0
var _last_brush_mode: int = -1
var _last_brush_mesh_version: int = -1

@onready var terrain_mesh: MeshInstance3D = $TerrainMesh
@onready var terrain_collision: CollisionShape3D = $TerrainCollision
@onready var brush_indicator: MeshInstance3D = $BrushIndicator


func _ready() -> void:
	_vertex_count = grid_size * grid_size
	_half_span = float(grid_size - 1) * 0.5 * CELL_SIZE
	_talus_ortho = CELL_SIZE * tan(deg_to_rad(TALUS_ANGLE_DEG))
	_talus_diag = _talus_ortho * 1.41421356
	_lift_min_x = grid_size
	_lift_min_z = grid_size
	_lift_exp_min_x = grid_size
	_lift_exp_min_z = grid_size
	_active_min_x = grid_size
	_active_min_z = grid_size
	_mesh_dirty_min_x = grid_size
	_mesh_dirty_min_z = grid_size

	_allocate_buffers()
	_setup_visuals_and_collision()
	_setup_particles()
	_rebuild_mesh_region(0, grid_size - 1, 0, grid_size - 1, true)
	is_dirty = false
	has_active_sand = false
	_power_dirty = false
	_collision_dirty = false


func _physics_process(delta: float) -> void:
	step_simulation(delta)


func step_simulation(delta: float = 1.0 / 60.0) -> void:
	if _collision_cooldown > 0:
		_collision_cooldown -= 1

	if has_active_sand:
		var max_moved: float = _simulate_sand_collapse(delta)
		if max_moved > SETTLE_EPSILON:
			is_dirty = true
		else:
			has_active_sand = false
			active_collapse_intensity = 0.0
			if not _just_raised:
				_height_velocity.fill(0.0)
			_clear_active_rect()
	else:
		active_collapse_intensity = move_toward(active_collapse_intensity, 0.0, 6.0 * delta)
		if not _just_raised:
			_height_velocity.fill(0.0)

	_just_raised = false

	_update_avalanche_particles()

	if _power_dirty:
		if power_network_enabled:
			_recompute_power_network()
		_power_dirty = false

	if is_dirty:
		if _mesh_dirty_max_x >= _mesh_dirty_min_x and _mesh_dirty_max_z >= _mesh_dirty_min_z:
			_rebuild_mesh_region(_mesh_dirty_min_x, _mesh_dirty_max_x, _mesh_dirty_min_z, _mesh_dirty_max_z, false)
			_clear_mesh_dirty_rect()
		is_dirty = false

	if _collision_dirty and (_collision_cooldown <= 0 or not has_active_sand):
		_heightmap_shape.map_data = _collision_heights
		_collision_dirty = false
		_collision_cooldown = COLLISION_UPDATE_INTERVAL


func _allocate_buffers() -> void:
	heights.resize(_vertex_count)
	heights.fill(0.0)
	magnetized.resize(_vertex_count)
	magnetized.fill(0.0)
	powered.resize(_vertex_count)
	powered.fill(0)
	_prev_powered.resize(_vertex_count)
	_prev_powered.fill(0)
	_bfs_queue.resize(_vertex_count)
	_bfs_queue.fill(0)
	_lift_mask.resize(_vertex_count)
	_lift_mask.fill(0)
	_lift_base_heights.resize(_vertex_count)
	_lift_base_heights.fill(0.0)
	_lift_spine_heights.resize(_vertex_count)
	_lift_spine_heights.fill(0.0)
	_lift_dist.resize(_vertex_count)
	_lift_dist.fill(0.0)
	_lift_local_max_dist.resize(_vertex_count)
	_lift_local_max_dist.fill(0.0)
	_lift_u.resize(_vertex_count)
	_lift_u.fill(0.0)
	_lift_work_g.resize(_vertex_count)
	_lift_work_g.fill(0.0)
	_lift_fixed_bg.resize(_vertex_count)
	_lift_fixed_bg.fill(0.0)
	_lift_init_mass.resize(_vertex_count)
	_lift_init_mass.fill(0.0)
	_lift_flat_mass.resize(_vertex_count)
	_lift_flat_mass.fill(0.0)
	_lift_init_mag.resize(_vertex_count)
	_lift_init_mag.fill(0.0)
	_delta_heights.resize(_vertex_count)
	_delta_heights.fill(0.0)
	_height_velocity.resize(_vertex_count)
	_height_velocity.fill(0.0)
	_collision_heights.resize(_vertex_count)
	_collision_heights.fill(0.0)

	_vertices.resize(_vertex_count)
	_normals.resize(_vertex_count)
	_colors.resize(_vertex_count)
	_uvs.resize(_vertex_count)

	for z: int in range(grid_size):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var v: float = float(z) / float(grid_size - 1)
		for x: int in range(grid_size):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var u: float = float(x) / float(grid_size - 1)
			var idx: int = z * grid_size + x
			_vertices[idx] = Vector3(vx, 0.0, vz)
			_uvs[idx] = Vector2(u, v)
			_normals[idx] = Vector3.UP
			_colors[idx] = Color(0.0, 0.0, 1.0, 0.0)

	var quad_count: int = (grid_size - 1) * (grid_size - 1)
	_indices.resize(quad_count * 6)
	var ptr: int = 0
	for z: int in range(grid_size - 1):
		for x: int in range(grid_size - 1):
			var i00: int = z * grid_size + x
			var i10: int = i00 + 1
			var i01: int = i00 + grid_size
			var i11: int = i01 + 1

			# Clockwise winding in Godot 4 so surface normals point +Y
			_indices[ptr] = i00
			_indices[ptr + 1] = i10
			_indices[ptr + 2] = i11
			_indices[ptr + 3] = i00
			_indices[ptr + 4] = i11
			_indices[ptr + 5] = i01
			ptr += 6

	_mesh_arrays.resize(Mesh.ARRAY_MAX)
	_mesh_arrays[Mesh.ARRAY_VERTEX] = _vertices
	_mesh_arrays[Mesh.ARRAY_NORMAL] = _normals
	_mesh_arrays[Mesh.ARRAY_COLOR] = _colors
	_mesh_arrays[Mesh.ARRAY_TEX_UV] = _uvs
	_mesh_arrays[Mesh.ARRAY_INDEX] = _indices


func _setup_visuals_and_collision() -> void:
	var sand_mat: ShaderMaterial = ShaderMaterial.new()
	sand_mat.shader = IRON_SAND_SHADER
	terrain_mesh.mesh = _array_mesh
	terrain_mesh.material_override = sand_mat

	_heightmap_shape = HeightMapShape3D.new()
	_heightmap_shape.map_width = grid_size
	_heightmap_shape.map_depth = grid_size
	terrain_collision.shape = _heightmap_shape
	# Uniform scale avoids Jolt Physics non-uniform scale warnings; map_data is divided by CELL_SIZE
	terrain_collision.scale = Vector3(CELL_SIZE, CELL_SIZE, CELL_SIZE)

	_brush_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_brush_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_brush_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_brush_material.no_depth_test = false
	_brush_material.albedo_color = Color(0.22, 0.85, 1.0, 0.9)

	brush_indicator.mesh = _brush_mesh
	brush_indicator.material_override = _brush_material
	brush_indicator.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	brush_indicator.visible = false

	_lift_beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lift_beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lift_beam_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_lift_beam_material.albedo_color = Color(0.28, 0.94, 1.0, 0.55)

	_lift_beam_instance = MeshInstance3D.new()
	_lift_beam_instance.name = "LiftBeamIndicator"
	_lift_beam_instance.mesh = _lift_beam_mesh
	_lift_beam_instance.material_override = _lift_beam_material
	_lift_beam_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lift_beam_instance.visible = false
	add_child(_lift_beam_instance)


func _setup_particles() -> void:
	# 1. Cyan-blue EM sparks rising when magnetizing
	_magnetize_particles = CPUParticles3D.new()
	_magnetize_particles.name = "MagnetizeParticles"
	_magnetize_particles.emitting = false
	_magnetize_particles.amount = 28
	_magnetize_particles.lifetime = 0.45
	_magnetize_particles.direction = Vector3.UP
	_magnetize_particles.spread = 35.0
	_magnetize_particles.initial_velocity_min = 2.0
	_magnetize_particles.initial_velocity_max = 4.8
	_magnetize_particles.gravity = Vector3(0.0, 1.5, 0.0)
	_magnetize_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_magnetize_particles.emission_ring_radius = 1.6
	_magnetize_particles.emission_ring_inner_radius = 0.2
	_magnetize_particles.emission_ring_height = 0.2
	var mag_mesh: BoxMesh = BoxMesh.new()
	mag_mesh.size = Vector3(0.09, 0.16, 0.09)
	var mag_mat: StandardMaterial3D = StandardMaterial3D.new()
	mag_mat.albedo_color = Color(0.3, 0.92, 1.0)
	mag_mat.emission_enabled = true
	mag_mat.emission = Color(0.25, 0.88, 1.0)
	mag_mat.emission_energy_multiplier = 2.6
	mag_mesh.material = mag_mat
	_magnetize_particles.mesh = mag_mesh
	add_child(_magnetize_particles)

	# 2. Billowing rust-red sand clouds during avalanche collapse
	_avalanche_particles = CPUParticles3D.new()
	_avalanche_particles.name = "AvalancheParticles"
	_avalanche_particles.emitting = false
	_avalanche_particles.amount = 42
	_avalanche_particles.lifetime = 0.75
	_avalanche_particles.direction = Vector3(0.0, 0.6, 0.0)
	_avalanche_particles.spread = 85.0
	_avalanche_particles.initial_velocity_min = 1.4
	_avalanche_particles.initial_velocity_max = 3.8
	_avalanche_particles.gravity = Vector3(0.0, -7.5, 0.0)
	_avalanche_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_avalanche_particles.emission_sphere_radius = 2.2
	var sand_mesh: BoxMesh = BoxMesh.new()
	sand_mesh.size = Vector3(0.18, 0.18, 0.18)
	var sand_pmat: StandardMaterial3D = StandardMaterial3D.new()
	sand_pmat.albedo_color = Color("#8C3B2B")
	sand_pmat.roughness = 0.95
	sand_mesh.material = sand_pmat
	_avalanche_particles.mesh = sand_mesh
	add_child(_avalanche_particles)

	# 3. One-shot burst when demagnetizing solidified iron
	_demagnetize_particles = CPUParticles3D.new()
	_demagnetize_particles.name = "DemagnetizeParticles"
	_demagnetize_particles.one_shot = true
	_demagnetize_particles.explosiveness = 0.88
	_demagnetize_particles.emitting = false
	_demagnetize_particles.amount = 32
	_demagnetize_particles.lifetime = 0.65
	_demagnetize_particles.direction = Vector3.UP
	_demagnetize_particles.spread = 75.0
	_demagnetize_particles.initial_velocity_min = 2.2
	_demagnetize_particles.initial_velocity_max = 5.2
	_demagnetize_particles.gravity = Vector3(0.0, -9.0, 0.0)
	var demag_mesh: BoxMesh = BoxMesh.new()
	demag_mesh.size = Vector3(0.14, 0.14, 0.14)
	var demag_mat: StandardMaterial3D = StandardMaterial3D.new()
	demag_mat.albedo_color = Color(0.95, 0.42, 0.22)
	demag_mat.emission_enabled = true
	demag_mat.emission = Color(1.0, 0.45, 0.2)
	demag_mat.emission_energy_multiplier = 1.6
	demag_mesh.material = demag_mat
	_demagnetize_particles.mesh = demag_mesh
	add_child(_demagnetize_particles)


func apply_brush_raise(world_pos: Vector3, radius: float, delta: float, raise_speed: float = 5.4) -> void:
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	var safe_delta: float = maxf(delta, 0.001)
	var modified: bool = false

	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var dz: float = vz - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var dx: float = vx - local_pos.x
			var dist_sq: float = dx * dx + dz * dz
			if dist_sq > r_sq:
				continue

			var dist: float = sqrt(dist_sq)
			var t: float = clampf((1.0 - dist / maxf(radius, 0.001)) * 1.35, 0.0, 1.0)
			var falloff: float = t * t * (3.0 - 2.0 * t)
			var idx: int = z * grid_size + x
			var old_h: float = heights[idx]
			var new_h: float = clampf(old_h + raise_speed * falloff * delta, minimum_height, maximum_height)
			heights[idx] = new_h
			_height_velocity[idx] = clampf(maxf(_height_velocity[idx], (new_h - old_h) / safe_delta), 0.0, MAX_SURFACE_RISE_SPEED)
			magnetized[idx] = 1.0
			modified = true

	if modified:
		_just_raised = true
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true


func apply_brush_demagnetize(world_pos: Vector3, radius: float) -> int:
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	var demagnetized_count: int = 0

	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var dz: float = vz - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var dx: float = vx - local_pos.x
			if dx * dx + dz * dz <= r_sq:
				var idx: int = z * grid_size + x
				if magnetized[idx] > 0.0:
					magnetized[idx] = 0.0
					demagnetized_count += 1

	if demagnetized_count > 0:
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true
		emit_demagnetize_burst(world_pos, radius)

	return demagnetized_count


func emit_demagnetize_burst(world_pos: Vector3, radius: float) -> void:
	if _demagnetize_particles == null:
		return
	_demagnetize_particles.global_position = world_pos + Vector3.UP * 0.25
	_demagnetize_particles.emission_sphere_radius = clampf(radius * 0.5, 0.5, 3.0)
	_demagnetize_particles.restart()
	_demagnetize_particles.emitting = true


func add_loose_sand_pile(world_pos: Vector3, radius: float = 2.8, peak_height: float = 2.6) -> void:
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	var modified: bool = false

	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var dz: float = vz - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var dx: float = vx - local_pos.x
			var dist_sq: float = dx * dx + dz * dz
			if dist_sq > r_sq:
				continue

			var dist: float = sqrt(dist_sq)
			var t: float = clampf(1.0 - dist / maxf(radius, 0.001), 0.0, 1.0)
			var add_h: float = peak_height * (t * t * (3.0 - 2.0 * t))
			var idx: int = z * grid_size + x
			heights[idx] = clampf(heights[idx] + add_h, minimum_height, maximum_height)
			magnetized[idx] = 0.0
			modified = true

	if modified:
		_just_raised = true
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true


func set_height_profile(elevation: Callable) -> void:
	for z in range(grid_size):
		for x in range(grid_size):
			var local_x: float = x * CELL_SIZE - _half_span
			var local_z: float = z * CELL_SIZE - _half_span
			heights[z * grid_size + x] = elevation.call(local_x, local_z)
	_rebuild_mesh_region(0, grid_size - 1, 0, grid_size - 1, true)


func reset_terrain() -> void:
	heights.fill(0.0)
	magnetized.fill(0.0)
	powered.fill(0)
	_prev_powered.fill(0)
	_delta_heights.fill(0.0)
	_height_velocity.fill(0.0)
	end_magnetic_lift()
	_clear_active_rect()
	_clear_mesh_dirty_rect()
	has_active_sand = false
	active_collapse_intensity = 0.0
	is_dirty = false
	_power_dirty = false
	_collision_dirty = false
	_collision_cooldown = 0
	if _magnetize_particles != null:
		_magnetize_particles.emitting = false
	if _avalanche_particles != null:
		_avalanche_particles.emitting = false
	if is_gate_powered:
		is_gate_powered = false
		power_circuit_changed.emit(false)
	_rebuild_mesh_region(0, grid_size - 1, 0, grid_size - 1, true)


func is_within_bounds(world_pos: Vector3) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	return absf(local_pos.x) <= _half_span and absf(local_pos.z) <= _half_span


func get_height_at_world_pos(world_pos: Vector3) -> float:
	var local_pos: Vector3 = to_local(world_pos)
	var gx: float = clampf((local_pos.x + _half_span) / CELL_SIZE, 0.0, float(grid_size - 1))
	var gz: float = clampf((local_pos.z + _half_span) / CELL_SIZE, 0.0, float(grid_size - 1))

	var x0: int = int(floor(gx))
	var z0: int = int(floor(gz))
	var x1: int = mini(x0 + 1, grid_size - 1)
	var z1: int = mini(z0 + 1, grid_size - 1)

	var fx: float = gx - float(x0)
	var fz: float = gz - float(z0)

	var h00: float = heights[z0 * grid_size + x0]
	var h10: float = heights[z0 * grid_size + x1]
	var h01: float = heights[z1 * grid_size + x0]
	var h11: float = heights[z1 * grid_size + x1]

	var hx0: float = lerpf(h00, h10, fx)
	var hx1: float = lerpf(h01, h11, fx)
	return global_position.y + lerpf(hx0, hx1, fz)


func get_normal_at_world_pos(world_pos: Vector3) -> Vector3:
	var local_pos: Vector3 = to_local(world_pos)
	var x: int = clampi(int(round((local_pos.x + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var z: int = clampi(int(round((local_pos.z + _half_span) / CELL_SIZE)), 0, grid_size - 1)

	var xm: int = maxi(x - 1, 0)
	var xp: int = mini(x + 1, grid_size - 1)
	var zm: int = maxi(z - 1, 0)
	var zp: int = mini(z + 1, grid_size - 1)

	var h_l: float = heights[z * grid_size + xm]
	var h_r: float = heights[z * grid_size + xp]
	var h_d: float = heights[zm * grid_size + x]
	var h_u: float = heights[zp * grid_size + x]

	var span_x: float = float(maxi(xp - xm, 1)) * CELL_SIZE
	var span_z: float = float(maxi(zp - zm, 1)) * CELL_SIZE
	return Vector3((h_l - h_r) / span_x, 1.0, (h_d - h_u) / span_z).normalized()


func get_surface_velocity_at_world_pos(world_pos: Vector3) -> Vector3:
	var local_pos: Vector3 = to_local(world_pos)
	var x: int = clampi(int(round((local_pos.x + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var z: int = clampi(int(round((local_pos.z + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var idx: int = z * grid_size + x

	var vy: float = _height_velocity[idx]
	var vx: float = 0.0
	var vz: float = 0.0

	if has_active_sand and magnetized[idx] < 0.5:
		if x >= _active_min_x and x <= _active_max_x and z >= _active_min_z and z <= _active_max_z:
			var n: Vector3 = get_normal_at_world_pos(world_pos)
			var slope_len: float = sqrt(n.x * n.x + n.z * n.z)
			if slope_len > 0.08:
				var flow_speed: float = clampf(slope_len * 7.5, 0.0, 4.8)
				vx = (n.x / slope_len) * flow_speed
				vz = (n.z / slope_len) * flow_speed

	return Vector3(vx, vy, vz)


func is_magnetized_at_world_pos(world_pos: Vector3) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	var gx: int = clampi(int(round((local_pos.x + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var gz: int = clampi(int(round((local_pos.z + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	return magnetized[gz * grid_size + gx] >= 0.5


func find_em_target(from_pos: Vector3, max_radius: float) -> Dictionary:
	var local_from: Vector3 = to_local(from_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_from.x, local_from.z, max_radius)
	var r_sq: float = max_radius * max_radius

	var best_score: float = -1.0
	var best_world: Vector3 = Vector3.ZERO
	var best_height: float = 0.0

	var start_z: int = bounds.position.y & ~1
	var start_x: int = bounds.position.x & ~1
	for z: int in range(maxi(start_z, 0), bounds.end.y + 1, 2):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var dz: float = vz - local_from.z
		var row: int = z * grid_size
		for x: int in range(maxi(start_x, 0), bounds.end.x + 1, 2):
			var idx: int = row + x
			if magnetized[idx] < 0.5:
				continue

			var vx: float = float(x) * CELL_SIZE - _half_span
			var dx: float = vx - local_from.x
			var dist_sq: float = dx * dx + dz * dz
			if dist_sq > r_sq:
				continue

			var dist: float = sqrt(dist_sq)
			var h: float = heights[idx]
			var score: float = (1.0 + maxf(h, 0.0) * 0.65 + float(powered[idx]) * 0.5) / (2.0 + dist)
			if score > best_score:
				best_score = score
				best_height = h
				best_world = to_global(Vector3(vx, h, vz))

	return {
		"found": best_score > 0.0,
		"position": best_world,
		"height": best_height,
	}


func disrupt_magnetized_patch(world_pos: Vector3, radius: float = 1.8) -> void:
	apply_brush_demagnetize(world_pos, radius)


func begin_magnetic_lift(world_pos: Vector3, max_cluster_radius: float = 12.0) -> Dictionary:
	var local_pos: Vector3 = to_local(world_pos)
	var gx: int = clampi(int(round((local_pos.x + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var gz: int = clampi(int(round((local_pos.z + _half_span) / CELL_SIZE)), 0, grid_size - 1)

	# Locate nearest sand seed vertex within 2.0m
	var seed_idx: int = -1
	var best_seed_d2: float = 1e9
	var seed_rad_cells: int = 4
	for dz: int in range(-seed_rad_cells, seed_rad_cells + 1):
		var nz: int = gz + dz
		if nz < 0 or nz >= grid_size:
			continue
		for dx: int in range(-seed_rad_cells, seed_rad_cells + 1):
			var nx: int = gx + dx
			if nx < 0 or nx >= grid_size:
				continue
			var idx: int = nz * grid_size + nx
			if heights[idx] > 0.08 or magnetized[idx] >= 0.5:
				var d2: float = float(dx * dx + dz * dz)
				if d2 < best_seed_d2:
					best_seed_d2 = d2
					seed_idx = idx

	if seed_idx == -1:
		return {"ok": false}

	_lift_mask.fill(0)
	var gs: int = grid_size
	var r_sq: float = max_cluster_radius * max_cluster_radius

	var q_head: int = 0
	var q_tail: int = 0
	_lift_mask[seed_idx] = 1
	_bfs_queue[q_tail] = seed_idx
	q_tail += 1

	_lift_min_x = gs
	_lift_max_x = -1
	_lift_min_z = gs
	_lift_max_z = -1
	var weighted_pos: Vector3 = Vector3.ZERO
	var total_w: float = 0.0
	var peak_h: float = 0.0
	var cell_count: int = 0

	while q_head < q_tail:
		var idx: int = _bfs_queue[q_head]
		q_head += 1

		var x: int = idx % gs
		var z: int = idx / gs
		var h: float = heights[idx]
		var vx: float = float(x) * CELL_SIZE - _half_span
		var vz: float = float(z) * CELL_SIZE - _half_span

		if x < _lift_min_x: _lift_min_x = x
		if x > _lift_max_x: _lift_max_x = x
		if z < _lift_min_z: _lift_min_z = z
		if z > _lift_max_z: _lift_max_z = z
		if h > peak_h: peak_h = h

		var w: float = maxf(h, 0.05)
		weighted_pos += Vector3(vx, h, vz) * w
		total_w += w
		cell_count += 1

		if h >= 0.08:
			magnetized[idx] = 1.0

		var has_l: bool = x > 0
		var has_r: bool = x < gs - 1
		var has_d: bool = z > 0
		var has_u: bool = z < gs - 1

		for k: int in range(8):
			var nx: int = x
			var nz: int = z
			match k:
				0:
					if not has_r: continue
					nx += 1
				1:
					if not has_l: continue
					nx -= 1
				2:
					if not has_u: continue
					nz += 1
				3:
					if not has_d: continue
					nz -= 1
				4:
					if not (has_r and has_u): continue
					nx += 1; nz += 1
				5:
					if not (has_l and has_u): continue
					nx -= 1; nz += 1
				6:
					if not (has_r and has_d): continue
					nx += 1; nz -= 1
				7:
					if not (has_l and has_d): continue
					nx -= 1; nz -= 1

			var n_idx: int = nz * gs + nx
			if _lift_mask[n_idx] == 1:
				continue
			if heights[n_idx] <= 0.06 and magnetized[n_idx] < 0.5:
				continue
			var nvx: float = float(nx) * CELL_SIZE - _half_span
			var nvz: float = float(nz) * CELL_SIZE - _half_span
			var ddx: float = nvx - local_pos.x
			var ddz: float = nvz - local_pos.z
			if ddx * ddx + ddz * ddz <= r_sq:
				_lift_mask[n_idx] = 1
				_bfs_queue[q_tail] = n_idx
				q_tail += 1

	_lift_active = cell_count > 0
	if not _lift_active:
		return {"ok": false}

	_lift_center = to_global(weighted_pos / maxf(total_w, 0.001))
	_lift_peak_height = peak_h
	_lift_stretch = 0.0

	_prepare_lift_distance_field()

	_mark_mesh_dirty_rect(_lift_min_x, _lift_max_x, _lift_min_z, _lift_max_z)
	_mark_active_rect(_lift_min_x - 1, _lift_max_x + 1, _lift_min_z - 1, _lift_max_z + 1)
	is_dirty = true
	has_active_sand = true
	_power_dirty = true

	return {
		"ok": true,
		"anchor": _lift_center,
		"peak_height": _lift_peak_height,
		"cell_count": cell_count,
	}


func _prepare_lift_distance_field() -> void:
	var gs: int = grid_size
	var z0: int = maxi(_lift_min_z - 1, 0)
	var z1: int = mini(_lift_max_z + 1, gs - 1)
	var x0: int = maxi(_lift_min_x - 1, 0)
	var x1: int = mini(_lift_max_x + 1, gs - 1)

	_lift_exp_min_x = maxi(_lift_min_x - LIFT_EXPAND_PAD, 0)
	_lift_exp_max_x = mini(_lift_max_x + LIFT_EXPAND_PAD, gs - 1)
	_lift_exp_min_z = maxi(_lift_min_z - LIFT_EXPAND_PAD, 0)
	_lift_exp_max_z = mini(_lift_max_z + LIFT_EXPAND_PAD, gs - 1)

	_lift_initial_volume = 0.0
	for z: int in range(_lift_exp_min_z, _lift_exp_max_z + 1):
		var row: int = z * gs
		for x: int in range(_lift_exp_min_x, _lift_exp_max_x + 1):
			var i: int = row + x
			var h: float = heights[i]
			_lift_base_heights[i] = h
			_lift_spine_heights[i] = h
			_lift_init_mag[i] = magnetized[i]
			if _lift_mask[i] == 1:
				var pos_m: float = maxf(h, 0.0)
				_lift_fixed_bg[i] = h - pos_m
				_lift_init_mass[i] = pos_m
				_lift_flat_mass[i] = pos_m
				_lift_initial_volume += h
				_lift_dist[i] = 999.0
			else:
				_lift_fixed_bg[i] = h
				_lift_init_mass[i] = 0.0
				_lift_flat_mass[i] = 0.0
				_lift_dist[i] = 0.0
				_lift_u[i] = 0.0

	# Exact-sum-conserving 1D separable Neumann diffusion [0.25, 0.5, 0.25] across expanded bbox
	for _diff_pass: int in range(18):
		for z: int in range(_lift_exp_min_z, _lift_exp_max_z + 1):
			var row: int = z * gs
			if _lift_exp_min_x == _lift_exp_max_x:
				var only_i: int = row + _lift_exp_min_x
				_lift_work_g[only_i] = _lift_flat_mass[only_i]
			else:
				for x: int in range(_lift_exp_min_x, _lift_exp_max_x + 1):
					var i: int = row + x
					if x == _lift_exp_min_x:
						_lift_work_g[i] = 0.75 * _lift_flat_mass[i] + 0.25 * _lift_flat_mass[i + 1]
					elif x == _lift_exp_max_x:
						_lift_work_g[i] = 0.25 * _lift_flat_mass[i - 1] + 0.75 * _lift_flat_mass[i]
					else:
						_lift_work_g[i] = 0.25 * _lift_flat_mass[i - 1] + 0.5 * _lift_flat_mass[i] + 0.25 * _lift_flat_mass[i + 1]

		for z: int in range(_lift_exp_min_z, _lift_exp_max_z + 1):
			var row: int = z * gs
			if _lift_exp_min_z == _lift_exp_max_z:
				for x: int in range(_lift_exp_min_x, _lift_exp_max_x + 1):
					var i: int = row + x
					_lift_flat_mass[i] = _lift_work_g[i]
			elif z == _lift_exp_min_z:
				var row_p: int = (z + 1) * gs
				for x: int in range(_lift_exp_min_x, _lift_exp_max_x + 1):
					_lift_flat_mass[row + x] = 0.75 * _lift_work_g[row + x] + 0.25 * _lift_work_g[row_p + x]
			elif z == _lift_exp_max_z:
				var row_m: int = (z - 1) * gs
				for x: int in range(_lift_exp_min_x, _lift_exp_max_x + 1):
					_lift_flat_mass[row + x] = 0.25 * _lift_work_g[row_m + x] + 0.75 * _lift_work_g[row + x]
			else:
				var row_m: int = (z - 1) * gs
				var row_p: int = (z + 1) * gs
				for x: int in range(_lift_exp_min_x, _lift_exp_max_x + 1):
					_lift_flat_mass[row + x] = 0.25 * _lift_work_g[row_m + x] + 0.5 * _lift_work_g[row + x] + 0.25 * _lift_work_g[row_p + x]

	# 2-pass Chamfer distance transform inward from formation boundary
	for z: int in range(_lift_min_z, _lift_max_z + 1):
		var row: int = z * gs
		for x: int in range(_lift_min_x, _lift_max_x + 1):
			var i: int = row + x
			if _lift_mask[i] == 0:
				continue
			var d: float = _lift_dist[i]
			if x > 0: d = minf(d, _lift_dist[i - 1] + 1.0)
			if z > 0: d = minf(d, _lift_dist[i - gs] + 1.0)
			if x > 0 and z > 0: d = minf(d, _lift_dist[i - gs - 1] + 1.4142)
			if x < gs - 1 and z > 0: d = minf(d, _lift_dist[i - gs + 1] + 1.4142)
			_lift_dist[i] = d

	for z: int in range(_lift_max_z, _lift_min_z - 1, -1):
		var row: int = z * gs
		for x: int in range(_lift_max_x, _lift_min_x - 1, -1):
			var i: int = row + x
			if _lift_mask[i] == 0:
				continue
			var d: float = _lift_dist[i]
			if x < gs - 1: d = minf(d, _lift_dist[i + 1] + 1.0)
			if z < gs - 1: d = minf(d, _lift_dist[i + gs] + 1.0)
			if x < gs - 1 and z < gs - 1: d = minf(d, _lift_dist[i + gs + 1] + 1.4142)
			if x > 0 and z < gs - 1: d = minf(d, _lift_dist[i + gs - 1] + 1.4142)
			_lift_dist[i] = d

	# Local half-width via 3 passes of 3x3 max-dilation (ping-pong with _lift_work_g)
	for z: int in range(z0, z1 + 1):
		var row: int = z * gs
		for x: int in range(x0, x1 + 1):
			var i: int = row + x
			_lift_local_max_dist[i] = _lift_dist[i]
			_lift_work_g[i] = _lift_dist[i]

	for pass_i: int in range(3):
		for z: int in range(_lift_min_z, _lift_max_z + 1):
			var row: int = z * gs
			var row_m: int = maxi(z - 1, 0) * gs
			var row_p: int = mini(z + 1, gs - 1) * gs
			for x: int in range(_lift_min_x, _lift_max_x + 1):
				var i: int = row + x
				if _lift_mask[i] == 0:
					continue
				var xm: int = maxi(x - 1, 0)
				var xp: int = mini(x + 1, gs - 1)
				var m: float = _lift_local_max_dist[i]
				m = maxf(m, _lift_local_max_dist[row + xm])
				m = maxf(m, _lift_local_max_dist[row + xp])
				m = maxf(m, _lift_local_max_dist[row_m + x])
				m = maxf(m, _lift_local_max_dist[row_p + x])
				m = maxf(m, _lift_local_max_dist[row_m + xm])
				m = maxf(m, _lift_local_max_dist[row_m + xp])
				m = maxf(m, _lift_local_max_dist[row_p + xm])
				m = maxf(m, _lift_local_max_dist[row_p + xp])
				_lift_work_g[i] = m
		for z: int in range(_lift_min_z, _lift_max_z + 1):
			var row: int = z * gs
			for x: int in range(_lift_min_x, _lift_max_x + 1):
				_lift_local_max_dist[row + x] = _lift_work_g[row + x]

	# Normalized medial coordinate u in [0, 1] + 1 pass Gaussian smoothing
	for z: int in range(_lift_min_z, _lift_max_z + 1):
		var row: int = z * gs
		for x: int in range(_lift_min_x, _lift_max_x + 1):
			var i: int = row + x
			if _lift_mask[i] == 1:
				_lift_work_g[i] = clampf(_lift_dist[i] / maxf(_lift_local_max_dist[i], 1.0), 0.0, 1.0)
			else:
				_lift_work_g[i] = 0.0

	for z: int in range(_lift_min_z, _lift_max_z + 1):
		var row: int = z * gs
		var row_m: int = maxi(z - 1, 0) * gs
		var row_p: int = mini(z + 1, gs - 1) * gs
		for x: int in range(_lift_min_x, _lift_max_x + 1):
			var i: int = row + x
			if _lift_mask[i] == 0:
				_lift_u[i] = 0.0
				continue
			var xm: int = maxi(x - 1, 0)
			var xp: int = mini(x + 1, gs - 1)
			var uc: float = _lift_work_g[i]
			var u_ortho: float = _lift_work_g[row + xm] + _lift_work_g[row + xp] + _lift_work_g[row_m + x] + _lift_work_g[row_p + x]
			var u_diag: float = _lift_work_g[row_m + xm] + _lift_work_g[row_m + xp] + _lift_work_g[row_p + xm] + _lift_work_g[row_p + xp]
			_lift_u[i] = clampf((uc * 4.0 + u_ortho * 2.0 + u_diag) * 0.0625, 0.0, 1.0)

	# 4 passes of core-masked smoothing for _lift_spine_heights (evens accidental hand-drawn bumps)
	for _pass_s: int in range(4):
		for z: int in range(_lift_min_z, _lift_max_z + 1):
			var row: int = z * gs
			var row_m: int = maxi(z - 1, 0) * gs
			var row_p: int = mini(z + 1, gs - 1) * gs
			for x: int in range(_lift_min_x, _lift_max_x + 1):
				var i: int = row + x
				if _lift_mask[i] == 0 or _lift_base_heights[i] <= 0.15 or _lift_u[i] < 0.35:
					_lift_work_g[i] = _lift_spine_heights[i]
					continue
				var xm: int = maxi(x - 1, 0)
				var xp: int = mini(x + 1, gs - 1)
				var sum_h: float = _lift_spine_heights[i] * 2.0
				var sum_w: float = 2.0
				var neighbors: Array[int] = [row + xm, row + xp, row_m + x, row_p + x, row_m + xm, row_m + xp, row_p + xm, row_p + xp]
				for k: int in range(8):
					var ni: int = neighbors[k]
					if _lift_mask[ni] == 1 and _lift_base_heights[ni] > 0.15 and _lift_u[ni] >= 0.35:
						var w: float = 1.0 if k < 4 else 0.7
						sum_h += _lift_spine_heights[ni] * w
						sum_w += w
				_lift_work_g[i] = sum_h / sum_w
		for z: int in range(_lift_min_z, _lift_max_z + 1):
			var row: int = z * gs
			for x: int in range(_lift_min_x, _lift_max_x + 1):
				_lift_spine_heights[row + x] = _lift_work_g[row + x]


func _evaluate_lift_profile(s: float) -> Dictionary:
	var gs: int = grid_size
	var cut: float = s * 0.62
	var inv_denom: float = 1.0 / maxf(1.0 - cut, 0.05)
	var sum_g: float = 0.0
	var max_g: float = 0.0

	for z: int in range(_lift_min_z, _lift_max_z + 1):
		var row: int = z * gs
		for x: int in range(_lift_min_x, _lift_max_x + 1):
			var i: int = row + x
			if _lift_mask[i] == 0:
				_lift_work_g[i] = 0.0
				continue
			var u: float = _lift_u[i]
			var t: float = clampf((u - cut) * inv_denom, 0.0, 1.0)
			var profile: float = t * t * (3.0 - 2.0 * t)
			var factor: float = lerpf(1.0, pow(profile, 1.15), s)
			var base_h: float = lerpf(_lift_base_heights[i], _lift_spine_heights[i], 0.55 * s)
			var g: float = base_h * factor
			_lift_work_g[i] = g
			sum_g += g
			if g > max_g:
				max_g = g

	var k: float = _lift_initial_volume / maxf(sum_g, 0.0001)
	var capped: bool = (max_g * k > maximum_height - 0.2) or (k > 3.2)
	return {"k": k, "max_h": max_g * k, "capped": capped}


func apply_magnetic_lift_step(lift_delta: float, delta: float = 1.0 / 60.0) -> float:
	if not _lift_active or _lift_initial_volume <= 0.001:
		return _lift_peak_height
	if _lift_max_x < _lift_min_x or _lift_max_z < _lift_min_z:
		return _lift_peak_height

	var safe_delta: float = maxf(delta, 0.001)
	var max_ds: float = LIFT_MAX_STRETCH_RATE * safe_delta
	var ds: float = clampf(lift_delta / 2.8, -max_ds, max_ds)
	var target_s: float = clampf(_lift_stretch + ds, -1.0, 1.0)
	if absf(target_s - _lift_stretch) < 0.0002:
		return _lift_peak_height

	var gs: int = grid_size
	var new_peak: float = 0.0

	if target_s >= 0.0:
		if _lift_stretch < 0.0:
			for z: int in range(_lift_exp_min_z, _lift_exp_max_z + 1):
				var row: int = z * gs
				for x: int in range(_lift_exp_min_x, _lift_exp_max_x + 1):
					var i: int = row + x
					if _lift_mask[i] == 0:
						heights[i] = _lift_fixed_bg[i]
						magnetized[i] = _lift_init_mag[i]
						_height_velocity[i] = 0.0
			_mark_mesh_dirty_rect(_lift_exp_min_x, _lift_exp_max_x, _lift_exp_min_z, _lift_exp_max_z)
			_mark_active_rect(_lift_exp_min_x - 1, _lift_exp_max_x + 1, _lift_exp_min_z - 1, _lift_exp_max_z + 1)

		var eval_res: Dictionary = _evaluate_lift_profile(target_s)
		if target_s > _lift_stretch and eval_res.get("capped", false):
			# Binary search largest valid stretch under mass & ceiling cap
			var lo: float = maxf(_lift_stretch, 0.0)
			var hi: float = target_s
			for _b: int in range(6):
				var mid: float = (lo + hi) * 0.5
				var mid_res: Dictionary = _evaluate_lift_profile(mid)
				if mid_res.get("capped", false):
					hi = mid
				else:
					lo = mid
			target_s = lo
			eval_res = _evaluate_lift_profile(target_s)
			if absf(target_s - _lift_stretch) < 0.0002:
				return _lift_peak_height

		var k: float = eval_res.get("k", 1.0)
		for z: int in range(_lift_min_z, _lift_max_z + 1):
			var row: int = z * gs
			for x: int in range(_lift_min_x, _lift_max_x + 1):
				var i: int = row + x
				if _lift_mask[i] == 0:
					continue
				var old_h: float = heights[i]
				var new_h: float = clampf(_lift_work_g[i] * k, minimum_height, maximum_height)
				heights[i] = new_h
				var dh: float = new_h - old_h
				if dh > 0.0:
					_height_velocity[i] = clampf(maxf(_height_velocity[i], dh / safe_delta), 0.0, MAX_SURFACE_RISE_SPEED)
				else:
					_height_velocity[i] = 0.0
				magnetized[i] = 1.0 if new_h >= 0.08 else 0.0
				if new_h > new_peak:
					new_peak = new_h

		_mark_mesh_dirty_rect(_lift_min_x, _lift_max_x, _lift_min_z, _lift_max_z)
		_mark_active_rect(_lift_min_x - 1, _lift_max_x + 1, _lift_min_z - 1, _lift_max_z + 1)
	else:
		var f: float = -target_s
		for z: int in range(_lift_exp_min_z, _lift_exp_max_z + 1):
			var row: int = z * gs
			for x: int in range(_lift_exp_min_x, _lift_exp_max_x + 1):
				var i: int = row + x
				var old_h: float = heights[i]
				var m: float = lerpf(_lift_init_mass[i], _lift_flat_mass[i], f)
				var new_h: float = clampf(_lift_fixed_bg[i] + m, minimum_height, maximum_height)
				heights[i] = new_h
				var dh: float = new_h - old_h
				if dh > 0.0:
					_height_velocity[i] = clampf(maxf(_height_velocity[i], dh / safe_delta), 0.0, MAX_SURFACE_RISE_SPEED)
				else:
					_height_velocity[i] = 0.0
				magnetized[i] = 1.0 if m >= 0.06 else _lift_init_mag[i]
				if new_h > new_peak:
					new_peak = new_h

		_mark_mesh_dirty_rect(_lift_exp_min_x, _lift_exp_max_x, _lift_exp_min_z, _lift_exp_max_z)
		_mark_active_rect(_lift_exp_min_x - 1, _lift_exp_max_x + 1, _lift_exp_min_z - 1, _lift_exp_max_z + 1)

	_lift_stretch = target_s
	_lift_peak_height = new_peak
	_just_raised = true
	is_dirty = true
	has_active_sand = true
	_power_dirty = true
	return _lift_peak_height


func update_lift_visual(active: bool, anchor_world: Vector3, target_y: float) -> void:
	if _lift_beam_instance == null:
		return
	if not active:
		_lift_beam_instance.visible = false
		return

	_lift_beam_instance.visible = true
	var base_y: float = get_height_at_world_pos(anchor_world)
	var is_flattening: bool = target_y < base_y + 0.2
	var top_y: float = (base_y + 0.45) if is_flattening else maxf(target_y, anchor_world.y + 0.5)

	_lift_beam_mesh.clear_surfaces()
	_lift_beam_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var spokes: int = 8
	var r_bot: float = 1.8 if is_flattening else 1.15
	var r_top: float = 0.6 if is_flattening else 0.25
	for i: int in range(spokes):
		var a: float = TAU * float(i) / float(spokes)
		var ca: float = cos(a)
		var sa: float = sin(a)
		_lift_beam_mesh.surface_add_vertex(to_local(Vector3(anchor_world.x + ca * r_bot, base_y + 0.1, anchor_world.z + sa * r_bot)))
		_lift_beam_mesh.surface_add_vertex(to_local(Vector3(anchor_world.x + ca * r_top, top_y, anchor_world.z + sa * r_top)))
	_lift_beam_mesh.surface_end()

	if _magnetize_particles != null:
		_magnetize_particles.global_position = Vector3(anchor_world.x, base_y + 0.3, anchor_world.z)
		_magnetize_particles.emission_ring_radius = 1.4
		_magnetize_particles.emitting = true


func end_magnetic_lift() -> void:
	_lift_active = false
	if _lift_beam_instance != null:
		_lift_beam_instance.visible = false
	if _magnetize_particles != null:
		_magnetize_particles.emitting = false


func update_brush_indicator(visible_flag: bool, world_pos: Vector3, radius: float, mode: int) -> void:
	if not visible_flag:
		brush_indicator.visible = false
		if _magnetize_particles != null:
			_magnetize_particles.emitting = false
		return

	if _magnetize_particles != null:
		if mode == 1:
			_magnetize_particles.global_position = world_pos + Vector3.UP * 0.25
			_magnetize_particles.emission_ring_radius = maxf(0.4, radius * 0.65)
			_magnetize_particles.emitting = true
		else:
			_magnetize_particles.emitting = false

	var pulse: float = 0.85 + 0.15 * sin(Time.get_ticks_msec() * 0.012) if mode == 1 else 1.0
	if mode == 2:
		_brush_material.albedo_color = Color(1.0, 0.42, 0.24, 0.94)
	elif mode == 1:
		_brush_material.albedo_color = Color(0.28, 0.94, 1.0, 0.95 * pulse)
	else:
		_brush_material.albedo_color = Color(0.22, 0.85, 1.0, 0.82)

	if brush_indicator.visible \
		and world_pos.distance_squared_to(_last_brush_pos) < 0.0004 \
		and is_equal_approx(radius, _last_brush_radius) \
		and mode == _last_brush_mode \
		and _mesh_version == _last_brush_mesh_version:
		return

	_last_brush_pos = world_pos
	_last_brush_radius = radius
	_last_brush_mode = mode
	_last_brush_mesh_version = _mesh_version

	brush_indicator.visible = true

	var segments: int = 48
	var half_width: float = 0.095 if mode > 0 else 0.065
	var y_offset: float = 0.08
	var inner_r: float = maxf(0.1, radius - half_width)
	var outer_r: float = radius + half_width

	_brush_mesh.clear_surfaces()
	_brush_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i: int in range(segments + 1):
		var angle: float = TAU * float(i) / float(segments)
		var dir_x: float = cos(angle)
		var dir_z: float = sin(angle)

		var in_world: Vector3 = Vector3(world_pos.x + dir_x * inner_r, 0.0, world_pos.z + dir_z * inner_r)
		var out_world: Vector3 = Vector3(world_pos.x + dir_x * outer_r, 0.0, world_pos.z + dir_z * outer_r)

		in_world.y = get_height_at_world_pos(in_world) + y_offset
		out_world.y = get_height_at_world_pos(out_world) + y_offset

		_brush_mesh.surface_add_vertex(to_local(out_world))
		_brush_mesh.surface_add_vertex(to_local(in_world))
	_brush_mesh.surface_end()

	# Inner center reticle dot for precise slope aiming
	var dot_r: float = 0.16
	_brush_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i: int in range(17):
		var angle: float = TAU * float(i) / 16.0
		var dx: float = cos(angle) * dot_r
		var dz: float = sin(angle) * dot_r
		var p_edge: Vector3 = Vector3(world_pos.x + dx, 0.0, world_pos.z + dz)
		p_edge.y = get_height_at_world_pos(p_edge) + y_offset + 0.02
		var p_center: Vector3 = Vector3(world_pos.x, world_pos.y + y_offset + 0.02, world_pos.z)
		_brush_mesh.surface_add_vertex(to_local(p_edge))
		_brush_mesh.surface_add_vertex(to_local(p_center))
	_brush_mesh.surface_end()


func _update_avalanche_particles() -> void:
	if _avalanche_particles == null:
		return
	if active_collapse_intensity > 0.04:
		_avalanche_particles.global_position = avalanche_center + Vector3.UP * 0.25
		_avalanche_particles.emitting = true
	else:
		_avalanche_particles.emitting = false


func _recompute_power_network() -> void:
	for i: int in range(_vertex_count):
		_prev_powered[i] = powered[i]
		powered[i] = 0

	var local_src: Vector3 = to_local(power_source_pos)
	var src_bounds: Rect2i = _get_brush_grid_bounds(local_src.x, local_src.z, power_node_radius)
	var src_r_sq: float = power_node_radius * power_node_radius

	var q_head: int = 0
	var q_tail: int = 0
	var gs: int = grid_size

	for z: int in range(src_bounds.position.y, src_bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var dz: float = vz - local_src.z
		var row: int = z * gs
		for x: int in range(src_bounds.position.x, src_bounds.end.x + 1):
			var idx: int = row + x
			if magnetized[idx] < 0.5:
				continue
			var vx: float = float(x) * CELL_SIZE - _half_span
			var dx: float = vx - local_src.x
			if dx * dx + dz * dz <= src_r_sq:
				powered[idx] = 1
				_bfs_queue[q_tail] = idx
				q_tail += 1

	while q_head < q_tail:
		var idx: int = _bfs_queue[q_head]
		q_head += 1

		var x: int = idx % gs
		var z: int = idx / gs
		var has_l: bool = x > 0
		var has_r: bool = x < gs - 1
		var has_d: bool = z > 0
		var has_u: bool = z < gs - 1

		if has_r:
			var n0: int = idx + 1
			if powered[n0] == 0 and magnetized[n0] >= 0.5:
				powered[n0] = 1; _bfs_queue[q_tail] = n0; q_tail += 1
		if has_l:
			var n1: int = idx - 1
			if powered[n1] == 0 and magnetized[n1] >= 0.5:
				powered[n1] = 1; _bfs_queue[q_tail] = n1; q_tail += 1
		if has_u:
			var n2: int = idx + gs
			if powered[n2] == 0 and magnetized[n2] >= 0.5:
				powered[n2] = 1; _bfs_queue[q_tail] = n2; q_tail += 1
		if has_d:
			var n3: int = idx - gs
			if powered[n3] == 0 and magnetized[n3] >= 0.5:
				powered[n3] = 1; _bfs_queue[q_tail] = n3; q_tail += 1
		if has_r and has_u:
			var n4: int = idx + gs + 1
			if powered[n4] == 0 and magnetized[n4] >= 0.5:
				powered[n4] = 1; _bfs_queue[q_tail] = n4; q_tail += 1
		if has_l and has_u:
			var n5: int = idx + gs - 1
			if powered[n5] == 0 and magnetized[n5] >= 0.5:
				powered[n5] = 1; _bfs_queue[q_tail] = n5; q_tail += 1
		if has_r and has_d:
			var n6: int = idx - gs + 1
			if powered[n6] == 0 and magnetized[n6] >= 0.5:
				powered[n6] = 1; _bfs_queue[q_tail] = n6; q_tail += 1
		if has_l and has_d:
			var n7: int = idx - gs - 1
			if powered[n7] == 0 and magnetized[n7] >= 0.5:
				powered[n7] = 1; _bfs_queue[q_tail] = n7; q_tail += 1

	var local_dst: Vector3 = to_local(power_receiver_pos)
	var dst_bounds: Rect2i = _get_brush_grid_bounds(local_dst.x, local_dst.z, power_node_radius)
	var dst_r_sq: float = power_node_radius * power_node_radius
	var new_gate_powered: bool = false

	for z: int in range(dst_bounds.position.y, dst_bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var dz: float = vz - local_dst.z
		var row: int = z * gs
		for x: int in range(dst_bounds.position.x, dst_bounds.end.x + 1):
			var idx: int = row + x
			if powered[idx] == 1:
				var vx: float = float(x) * CELL_SIZE - _half_span
				var dx: float = vx - local_dst.x
				if dx * dx + dz * dz <= dst_r_sq:
					new_gate_powered = true
					break
		if new_gate_powered:
			break

	var flip_min_x: int = gs
	var flip_max_x: int = -1
	var flip_min_z: int = gs
	var flip_max_z: int = -1
	for z: int in range(gs):
		var row: int = z * gs
		for x: int in range(gs):
			var idx: int = row + x
			if powered[idx] != _prev_powered[idx]:
				if x < flip_min_x: flip_min_x = x
				if x > flip_max_x: flip_max_x = x
				if z < flip_min_z: flip_min_z = z
				if z > flip_max_z: flip_max_z = z

	if flip_max_x >= flip_min_x:
		_mark_mesh_dirty_rect(flip_min_x, flip_max_x, flip_min_z, flip_max_z)
		is_dirty = true

	if new_gate_powered != is_gate_powered:
		is_gate_powered = new_gate_powered
		power_circuit_changed.emit(is_gate_powered)


func _get_brush_grid_bounds(local_x: float, local_z: float, radius: float) -> Rect2i:
	var min_x: int = clampi(int(floor((local_x - radius + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var max_x: int = clampi(int(ceil((local_x + radius + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var min_z: int = clampi(int(floor((local_z - radius + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var max_z: int = clampi(int(ceil((local_z + radius + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	return Rect2i(min_x, min_z, max_x - min_x, max_z - min_z)


func _mark_active_rect(min_x: int, max_x: int, min_z: int, max_z: int) -> void:
	var cx0: int = clampi(min_x, 0, grid_size - 1)
	var cx1: int = clampi(max_x, 0, grid_size - 1)
	var cz0: int = clampi(min_z, 0, grid_size - 1)
	var cz1: int = clampi(max_z, 0, grid_size - 1)
	if _active_max_x < _active_min_x:
		_active_min_x = cx0
		_active_max_x = cx1
		_active_min_z = cz0
		_active_max_z = cz1
	else:
		if cx0 < _active_min_x: _active_min_x = cx0
		if cx1 > _active_max_x: _active_max_x = cx1
		if cz0 < _active_min_z: _active_min_z = cz0
		if cz1 > _active_max_z: _active_max_z = cz1


func _clear_active_rect() -> void:
	_active_min_x = grid_size
	_active_max_x = -1
	_active_min_z = grid_size
	_active_max_z = -1


func _mark_mesh_dirty_rect(min_x: int, max_x: int, min_z: int, max_z: int) -> void:
	var cx0: int = clampi(min_x, 0, grid_size - 1)
	var cx1: int = clampi(max_x, 0, grid_size - 1)
	var cz0: int = clampi(min_z, 0, grid_size - 1)
	var cz1: int = clampi(max_z, 0, grid_size - 1)
	if _mesh_dirty_max_x < _mesh_dirty_min_x:
		_mesh_dirty_min_x = cx0
		_mesh_dirty_max_x = cx1
		_mesh_dirty_min_z = cz0
		_mesh_dirty_max_z = cz1
	else:
		if cx0 < _mesh_dirty_min_x: _mesh_dirty_min_x = cx0
		if cx1 > _mesh_dirty_max_x: _mesh_dirty_max_x = cx1
		if cz0 < _mesh_dirty_min_z: _mesh_dirty_min_z = cz0
		if cz1 > _mesh_dirty_max_z: _mesh_dirty_max_z = cz1


func _clear_mesh_dirty_rect() -> void:
	_mesh_dirty_min_x = grid_size
	_mesh_dirty_max_x = -1
	_mesh_dirty_min_z = grid_size
	_mesh_dirty_max_z = -1


func _simulate_sand_collapse(delta: float = 1.0 / 60.0) -> float:
	if _active_max_x < _active_min_x or _active_max_z < _active_min_z:
		active_collapse_intensity = move_toward(active_collapse_intensity, 0.0, 6.0 * delta)
		return 0.0

	var max_moved: float = 0.0
	var talus_o: float = _talus_ortho
	var talus_d: float = _talus_diag
	var gs: int = grid_size
	var safe_delta: float = maxf(delta, 0.001)
	var max_step_transfer: float = AVALANCHE_MAX_SPEED * safe_delta

	var total_volume_moved: float = 0.0
	var weighted_pos: Vector3 = Vector3.ZERO
	var total_weight: float = 0.0

	for _iter: int in range(EROSION_ITERATIONS):
		var min_x: int = _active_min_x
		var max_x: int = _active_max_x
		var min_z: int = _active_min_z
		var max_z: int = _active_max_z

		var iter_moved: float = 0.0
		var moved_min_x: int = gs
		var moved_max_x: int = -1
		var moved_min_z: int = gs
		var moved_max_z: int = -1

		for z: int in range(min_z, max_z + 1):
			var row: int = z * gs
			var has_d: bool = z > 0
			var has_u: bool = z < gs - 1
			for x: int in range(min_x, max_x + 1):
				var idx: int = row + x
				if magnetized[idx] >= 0.5:
					continue

				var h: float = heights[idx]
				var has_l: bool = x > 0
				var has_r: bool = x < gs - 1

				var e0: float = 0.0
				var e1: float = 0.0
				var e2: float = 0.0
				var e3: float = 0.0
				var e4: float = 0.0
				var e5: float = 0.0
				var e6: float = 0.0
				var e7: float = 0.0

				var total_excess: float = 0.0
				var max_excess: float = 0.0

				if has_r:
					var n0: int = idx + 1
					if magnetized[n0] < 0.5:
						var diff0: float = h - heights[n0]
						if diff0 > talus_o:
							e0 = diff0 - talus_o
							total_excess += e0
							if e0 > max_excess: max_excess = e0

				if has_l:
					var n1: int = idx - 1
					if magnetized[n1] < 0.5:
						var diff1: float = h - heights[n1]
						if diff1 > talus_o:
							e1 = diff1 - talus_o
							total_excess += e1
							if e1 > max_excess: max_excess = e1

				if has_u:
					var n2: int = idx + gs
					if magnetized[n2] < 0.5:
						var diff2: float = h - heights[n2]
						if diff2 > talus_o:
							e2 = diff2 - talus_o
							total_excess += e2
							if e2 > max_excess: max_excess = e2

				if has_d:
					var n3: int = idx - gs
					if magnetized[n3] < 0.5:
						var diff3: float = h - heights[n3]
						if diff3 > talus_o:
							e3 = diff3 - talus_o
							total_excess += e3
							if e3 > max_excess: max_excess = e3

				if has_r and has_u:
					var n4: int = idx + gs + 1
					if magnetized[n4] < 0.5:
						var diff4: float = h - heights[n4]
						if diff4 > talus_d:
							e4 = diff4 - talus_d
							total_excess += e4
							if e4 > max_excess: max_excess = e4

				if has_l and has_u:
					var n5: int = idx + gs - 1
					if magnetized[n5] < 0.5:
						var diff5: float = h - heights[n5]
						if diff5 > talus_d:
							e5 = diff5 - talus_d
							total_excess += e5
							if e5 > max_excess: max_excess = e5

				if has_r and has_d:
					var n6: int = idx - gs + 1
					if magnetized[n6] < 0.5:
						var diff6: float = h - heights[n6]
						if diff6 > talus_d:
							e6 = diff6 - talus_d
							total_excess += e6
							if e6 > max_excess: max_excess = e6

				if has_l and has_d:
					var n7: int = idx - gs - 1
					if magnetized[n7] < 0.5:
						var diff7: float = h - heights[n7]
						if diff7 > talus_d:
							e7 = diff7 - talus_d
							total_excess += e7
							if e7 > max_excess: max_excess = e7

				if total_excess > 0.0:
					var transfer_total: float = minf(max_excess * EROSION_RATE, max_step_transfer)
					var inv_total: float = transfer_total / total_excess
					_delta_heights[idx] -= transfer_total
					total_volume_moved += transfer_total
					if transfer_total > iter_moved:
						iter_moved = transfer_total

					if e0 > 0.0: _delta_heights[idx + 1] += e0 * inv_total
					if e1 > 0.0: _delta_heights[idx - 1] += e1 * inv_total
					if e2 > 0.0: _delta_heights[idx + gs] += e2 * inv_total
					if e3 > 0.0: _delta_heights[idx - gs] += e3 * inv_total
					if e4 > 0.0: _delta_heights[idx + gs + 1] += e4 * inv_total
					if e5 > 0.0: _delta_heights[idx + gs - 1] += e5 * inv_total
					if e6 > 0.0: _delta_heights[idx - gs + 1] += e6 * inv_total
					if e7 > 0.0: _delta_heights[idx - gs - 1] += e7 * inv_total

		var apply_min_x: int = maxi(min_x - 1, 0)
		var apply_max_x: int = mini(max_x + 1, gs - 1)
		var apply_min_z: int = maxi(min_z - 1, 0)
		var apply_max_z: int = mini(max_z + 1, gs - 1)

		for z: int in range(apply_min_z, apply_max_z + 1):
			var row: int = z * gs
			var vz: float = float(z) * CELL_SIZE - _half_span
			for x: int in range(apply_min_x, apply_max_x + 1):
				var i: int = row + x
				var d: float = _delta_heights[i]
				if d != 0.0:
					_delta_heights[i] = 0.0
					var old_h: float = heights[i]
					var new_h: float = clampf(old_h + d, minimum_height, maximum_height)
					heights[i] = new_h
					if magnetized[i] < 0.5:
						_height_velocity[i] = (new_h - old_h) / safe_delta

					var w: float = absf(d)
					var vx: float = float(x) * CELL_SIZE - _half_span
					weighted_pos += Vector3(vx, new_h, vz) * w
					total_weight += w

					if x < moved_min_x: moved_min_x = x
					if x > moved_max_x: moved_max_x = x
					if z < moved_min_z: moved_min_z = z
					if z > moved_max_z: moved_max_z = z
				else:
					if magnetized[i] < 0.5:
						_height_velocity[i] = 0.0

		if iter_moved <= SETTLE_EPSILON or moved_max_x < moved_min_x:
			break

		if iter_moved > max_moved:
			max_moved = iter_moved

		_mark_mesh_dirty_rect(moved_min_x, moved_max_x, moved_min_z, moved_max_z)
		_active_min_x = maxi(moved_min_x - 1, 0)
		_active_max_x = mini(moved_max_x + 1, gs - 1)
		_active_min_z = maxi(moved_min_z - 1, 0)
		_active_max_z = mini(moved_max_z + 1, gs - 1)

	if total_weight > 0.0:
		avalanche_center = to_global(weighted_pos / total_weight)

	var target_intensity: float = clampf(total_volume_moved / 1.4, 0.0, 1.0)
	active_collapse_intensity = lerpf(active_collapse_intensity, target_intensity, clampf(12.0 * safe_delta, 0.0, 1.0))

	return max_moved


func _rebuild_mesh_region(min_x: int, max_x: int, min_z: int, max_z: int, immediate_collision: bool) -> void:
	var gs: int = grid_size

	for z: int in range(min_z, max_z + 1):
		var row: int = z * gs
		for x: int in range(min_x, max_x + 1):
			var idx: int = row + x
			var h: float = heights[idx]
			_vertices[idx].y = h
			_collision_heights[idx] = h / CELL_SIZE

	var n_min_x: int = maxi(min_x - 1, 0)
	var n_max_x: int = mini(max_x + 1, gs - 1)
	var n_min_z: int = maxi(min_z - 1, 0)
	var n_max_z: int = mini(max_z + 1, gs - 1)
	var two_cell: float = CELL_SIZE * 2.0

	for z: int in range(n_min_z, n_max_z + 1):
		var row: int = z * gs
		var row_m: int = maxi(z - 1, 0) * gs
		var row_p: int = mini(z + 1, gs - 1) * gs
		for x: int in range(n_min_x, n_max_x + 1):
			var xm: int = maxi(x - 1, 0)
			var xp: int = mini(x + 1, gs - 1)
			var idx: int = row + x

			var h_l: float = heights[row + xm]
			var h_r: float = heights[row + xp]
			var h_d: float = heights[row_m + x]
			var h_u: float = heights[row_p + x]

			var normal: Vector3 = Vector3(h_l - h_r, two_cell, h_d - h_u).normalized()
			_normals[idx] = normal

			var mag: float = magnetized[idx]
			var mag_edge: float = 0.0
			if mag >= 0.5:
				var neighbor_min_mag: float = minf(
					minf(magnetized[row + xm], magnetized[row + xp]),
					minf(magnetized[row_m + x], magnetized[row_p + x])
				)
				if neighbor_min_mag < 0.5:
					mag_edge = 1.0
				else:
					mag_edge = clampf((1.0 - normal.y) * 0.85, 0.0, 0.6)

			var slope_shade: float = clampf(0.45 + normal.y * 0.55, 0.25, 1.0)
			_colors[idx] = Color(mag, mag_edge, slope_shade, float(powered[idx]))

	_mesh_arrays[Mesh.ARRAY_VERTEX] = _vertices
	_mesh_arrays[Mesh.ARRAY_NORMAL] = _normals
	_mesh_arrays[Mesh.ARRAY_COLOR] = _colors

	_array_mesh.clear_surfaces()
	_array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _mesh_arrays)
	_mesh_version += 1

	if immediate_collision:
		_heightmap_shape.map_data = _collision_heights
		_collision_dirty = false
	else:
		_collision_dirty = true
