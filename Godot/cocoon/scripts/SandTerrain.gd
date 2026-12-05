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
const LIFT_EXPAND_PAD: int = 6
const MAX_DETACHED_CHUNKS: int = 16
const MAX_CONSTRUCTS: int = 24
const SAND_DROP_COUNT: int = 24
const SAND_DROP_GRAVITY: float = 14.0
const ERUPT_DURATION: float = 0.16
const ABSORBED_ENERGY_DURATION: float = 9.0

const IRON_SAND_SHADER: Shader = preload("res://shaders/iron_sand.gdshader")
const SCULPT_PREVIEW_SHADER: Shader = preload("res://shaders/sculpt_preview.gdshader")

@export var grid_size: int = 64
@export var maximum_height: float = 10.0
@export var power_source_pos: Vector3 = Vector3(-10.0, 0.0, 1.5)
@export var power_receiver_pos: Vector3 = Vector3(8.5, 0.0, -10.5)
@export var power_node_radius: float = 2.6
@export var power_network_enabled: bool = true
@export var use_primary_power_source: bool = true
@export var minimum_height: float = -0.5
@export var gravity_leveling_enabled: bool = false
@export var leveling_slope_threshold_deg: float = 0.15
@export var leveling_flow_speed: float = 0.11
@export var leveling_tick_interval: float = 0.10
@export var leveling_collision_threshold: float = 0.04
@export var leveling_bounds_half_extent: float = 0.0
## High-density test arena rules: impacts destabilise AND heat magnetized walls,
## severed chunks keep the unstable look they were cut from, and E pulls instead
## of launching. Every other level leaves this off and keeps the legacy behaviour.
@export var magnet_hazard_mode: bool = false

var heights: PackedFloat32Array = PackedFloat32Array()
var unstable: PackedFloat32Array = PackedFloat32Array()
var magnetized: PackedFloat32Array = PackedFloat32Array()
var powered: PackedByteArray = PackedByteArray()
var absorbed_energy: PackedFloat32Array = PackedFloat32Array()
var _absorbed_active: bool = false
var _absorbed_min_x: int = 64
var _absorbed_max_x: int = -1
var _absorbed_min_z: int = 64
var _absorbed_max_z: int = -1
var _absorbed_mesh_timer: float = 0.0

var is_dirty: bool = false
var has_active_sand: bool = false
var is_gate_powered: bool = false
var active_collapse_intensity: float = 0.0
var avalanche_center: Vector3 = Vector3.ZERO

var _delta_heights: PackedFloat32Array = PackedFloat32Array()
var _level_delta: PackedFloat32Array = PackedFloat32Array()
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
var _uv2s: PackedVector2Array = PackedVector2Array()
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
var _vacuum_beam_mesh: ImmediateMesh = ImmediateMesh.new()
var _vacuum_beam_mat: StandardMaterial3D = StandardMaterial3D.new()
var _vacuum_beam_instance: MeshInstance3D
var _vacuum_particles: CPUParticles3D
var _chunks_root: Node3D
var _constructs_root: Node3D
var _falling_sand: Array[FallingSand] = []
var _falling_sand_mesh: BoxMesh
var _slice_preview_mesh: ImmediateMesh = ImmediateMesh.new()
var _slice_preview_mat: StandardMaterial3D = StandardMaterial3D.new()
var _slice_preview_instance: MeshInstance3D
var _vector_preview_fill_mesh: ImmediateMesh = ImmediateMesh.new()
var _vector_preview_fill_mat: StandardMaterial3D = StandardMaterial3D.new()
var _vector_preview_fill_inst: MeshInstance3D
var _vector_preview_wire_mesh: ImmediateMesh = ImmediateMesh.new()
var _vector_preview_wire_mat: StandardMaterial3D = StandardMaterial3D.new()
var _vector_preview_wire_inst: MeshInstance3D
var _vector_ruler_mesh: ImmediateMesh = ImmediateMesh.new()
var _vector_ruler_mat: StandardMaterial3D = StandardMaterial3D.new()
var _vector_ruler_inst: MeshInstance3D
var _sever_mask: PackedByteArray = PackedByteArray()
var _construct_footprint_counts: PackedByteArray = PackedByteArray()

var _preview_active: bool = false
var _preview_profile: PackedFloat32Array = PackedFloat32Array()
var _preview_spine: PackedFloat32Array = PackedFloat32Array()
var _preview_coupled: PackedFloat32Array = PackedFloat32Array()
var _preview_add: PackedFloat32Array = PackedFloat32Array()
var _preview_min_x: int = 64
var _preview_max_x: int = -1
var _preview_min_z: int = 64
var _preview_max_z: int = -1
var _preview_mesh: ArrayMesh = ArrayMesh.new()
var _preview_mat: ShaderMaterial
var _preview_mesh_inst: MeshInstance3D

var _erupt_active: bool = false
var _erupt_elapsed: float = 0.0
var _erupt_indices: PackedInt32Array = PackedInt32Array()
var _erupt_start_h: PackedFloat32Array = PackedFloat32Array()
var _erupt_delta_h: PackedFloat32Array = PackedFloat32Array()
var _erupt_min_x: int = 64
var _erupt_max_x: int = -1
var _erupt_min_z: int = 64
var _erupt_max_z: int = -1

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
var _extra_power_sources: Dictionary = {}
var _collision_dirty: bool = false
var _collision_cooldown: int = 0
var _leveling_timer: float = 0.0
var _leveling_collision_drift: float = 0.0
var _leveling_collision_age: float = 0.0
var _leveling_pending_collision: bool = false
var _mesh_only_dirty: bool = false
var collision_sync_count: int = 0
var _mesh_version: int = 0
var _last_brush_pos: Vector3 = Vector3(INF, INF, INF)
var _last_brush_radius: float = -1.0
var _last_brush_mode: int = -1
var _last_brush_mesh_version: int = -1

@onready var terrain_mesh: MeshInstance3D = $TerrainMesh
@onready var terrain_collision: CollisionShape3D = $TerrainCollision
@onready var brush_indicator: MeshInstance3D = $BrushIndicator


class FallingSand:
	var visual: MeshInstance3D
	var velocity: Vector3
	var radius: float
	var peak_height: float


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
	_step_falling_sand(delta)
	_step_sculpt_eruption(delta)
	if _collision_cooldown > 0:
		_collision_cooldown -= 1

	if has_active_sand:
		var max_moved: float = _simulate_sand_collapse(delta)
		if max_moved > SETTLE_EPSILON:
			is_dirty = true
		else:
			has_active_sand = false
			active_collapse_intensity = 0.0
			_clear_active_rect()
	else:
		active_collapse_intensity = move_toward(active_collapse_intensity, 0.0, 6.0 * delta)


	_update_avalanche_particles()

	if _power_dirty:
		if power_network_enabled:
			_recompute_power_network()
		_power_dirty = false

	_step_absorbed_energy(delta)
	if gravity_leveling_enabled:
		_step_gravity_leveling(delta)

	if is_dirty:
		if _mesh_dirty_max_x >= _mesh_dirty_min_x and _mesh_dirty_max_z >= _mesh_dirty_min_z:
			_rebuild_mesh_region(
				_mesh_dirty_min_x, _mesh_dirty_max_x,
				_mesh_dirty_min_z, _mesh_dirty_max_z,
				false, true, not _mesh_only_dirty
			)
			_clear_mesh_dirty_rect()
		is_dirty = false
		_mesh_only_dirty = false

	if _collision_dirty and (_collision_cooldown <= 0 or not has_active_sand):
		_heightmap_shape.map_data = _collision_heights
		_collision_dirty = false
		_collision_cooldown = COLLISION_UPDATE_INTERVAL
		collision_sync_count += 1
		_leveling_collision_drift = 0.0
		_leveling_collision_age = 0.0
		_leveling_pending_collision = false


func _allocate_buffers() -> void:
	heights.resize(_vertex_count)
	heights.fill(0.0)
	unstable.resize(_vertex_count)
	magnetized.resize(_vertex_count)
	magnetized.fill(0.0)
	unstable.fill(0.0)
	powered.resize(_vertex_count)
	powered.fill(0)
	absorbed_energy.resize(_vertex_count)
	_prev_powered.resize(_vertex_count)
	_prev_powered.fill(0)
	_bfs_queue.resize(_vertex_count)
	_bfs_queue.fill(0)
	_sever_mask.resize(_vertex_count)
	_sever_mask.fill(0)
	_construct_footprint_counts.resize(_vertex_count)
	_construct_footprint_counts.fill(0)
	_preview_profile.resize(_vertex_count)
	_preview_profile.fill(0.0)
	_preview_spine.resize(_vertex_count)
	_preview_spine.fill(0.0)
	_preview_coupled.resize(_vertex_count)
	_preview_coupled.fill(0.0)
	_preview_add.resize(_vertex_count)
	_preview_add.fill(0.0)
	_preview_min_x = grid_size
	_preview_max_x = -1
	_preview_min_z = grid_size
	_preview_max_z = -1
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
	_level_delta.resize(_vertex_count)
	_level_delta.fill(0.0)
	_collision_heights.resize(_vertex_count)
	_collision_heights.fill(0.0)

	_vertices.resize(_vertex_count)
	_normals.resize(_vertex_count)
	_colors.resize(_vertex_count)
	_uvs.resize(_vertex_count)
	_uv2s.resize(_vertex_count)
	_clear_absorbed_energy()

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
	_mesh_arrays[Mesh.ARRAY_TEX_UV2] = _uv2s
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

	_vacuum_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_vacuum_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_vacuum_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_vacuum_beam_mat.albedo_color = Color(1.0, 0.56, 0.24, 0.55)
	_vacuum_beam_instance = MeshInstance3D.new()
	_vacuum_beam_instance.mesh = _vacuum_beam_mesh
	_vacuum_beam_instance.material_override = _vacuum_beam_mat
	_vacuum_beam_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vacuum_beam_instance.visible = false
	add_child(_vacuum_beam_instance)

	_vacuum_particles = CPUParticles3D.new()
	_vacuum_particles.emitting = false
	_vacuum_particles.amount = 40
	_vacuum_particles.lifetime = 0.26
	_vacuum_particles.local_coords = false
	_vacuum_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_vacuum_particles.emission_sphere_radius = 1.1
	_vacuum_particles.spread = 14.0
	_vacuum_particles.gravity = Vector3.ZERO
	_vacuum_particles.initial_velocity_min = 6.0
	_vacuum_particles.initial_velocity_max = 9.0
	_vacuum_particles.scale_amount_min = 0.7
	_vacuum_particles.scale_amount_max = 1.4

	var vacuum_particle_mesh: SphereMesh = SphereMesh.new()
	vacuum_particle_mesh.radius = 0.06
	vacuum_particle_mesh.height = 0.12
	vacuum_particle_mesh.radial_segments = 6
	vacuum_particle_mesh.rings = 3
	var vacuum_particle_mat: StandardMaterial3D = StandardMaterial3D.new()
	vacuum_particle_mat.albedo_color = Color(0.65, 0.29, 0.18)
	vacuum_particle_mat.emission_enabled = true
	vacuum_particle_mat.emission = Color(1.0, 0.45, 0.16)
	vacuum_particle_mat.emission_energy_multiplier = 1.1
	vacuum_particle_mesh.material = vacuum_particle_mat
	_vacuum_particles.mesh = vacuum_particle_mesh
	add_child(_vacuum_particles)

	_chunks_root = Node3D.new()
	_chunks_root.name = "DetachedChunks"
	add_child(_chunks_root)

	_constructs_root = Node3D.new()
	_constructs_root.name = "MagnetConstructs"
	add_child(_constructs_root)

	_slice_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_slice_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_slice_preview_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_slice_preview_mat.no_depth_test = false
	_slice_preview_mat.albedo_color = Color(0.32, 0.96, 1.0, 0.85)

	_slice_preview_instance = MeshInstance3D.new()
	_slice_preview_instance.name = "SlicePreviewIndicator"
	_slice_preview_instance.mesh = _slice_preview_mesh
	_slice_preview_instance.material_override = _slice_preview_mat
	_slice_preview_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_slice_preview_instance.visible = false
	add_child(_slice_preview_instance)

	_vector_preview_fill_mat.no_depth_test = false
	_vector_preview_fill_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_vector_preview_fill_mat.albedo_color = Color(0.22, 0.92, 1.0, 0.28)
	_vector_preview_fill_inst = _create_vector_preview_instance(
		"VectorPreviewFill", _vector_preview_fill_mesh, _vector_preview_fill_mat
	)

	_vector_preview_wire_mat.no_depth_test = false
	_vector_preview_wire_mat.albedo_color = Color(0.45, 0.98, 1.0, 0.96)
	_vector_preview_wire_inst = _create_vector_preview_instance(
		"VectorPreviewWire", _vector_preview_wire_mesh, _vector_preview_wire_mat
	)

	_preview_mat = ShaderMaterial.new()
	_preview_mat.shader = SCULPT_PREVIEW_SHADER
	_preview_mesh_inst = MeshInstance3D.new()
	_preview_mesh_inst.name = "SculptPreviewSurface"
	_preview_mesh_inst.mesh = _preview_mesh
	_preview_mesh_inst.material_override = _preview_mat
	_preview_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview_mesh_inst.visible = false
	add_child(_preview_mesh_inst)

	_vector_ruler_mat.no_depth_test = true
	_vector_ruler_mat.albedo_color = Color(1.0, 0.88, 0.30, 0.98)
	_vector_ruler_inst = _create_vector_preview_instance(
		"VectorHeightRuler", _vector_ruler_mesh, _vector_ruler_mat
	)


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


func apply_brush_raise(world_pos: Vector3, radius: float, delta: float, raise_speed: float = 5.4) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	var modified: bool = false
	var raised_any: bool = false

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
			if new_h > old_h + 0.0005:
				raised_any = true
			magnetized[idx] = 1.0
			modified = true

	if modified:
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true
	return raised_any


func apply_vacuum_suction(world_pos: Vector3, radius: float, delta: float, dig_speed: float = 4.8) -> Dictionary:
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	var modified: bool = false
	var demag_count: int = 0
	var vol_removed: float = 0.0
	var cell_area: float = CELL_SIZE * CELL_SIZE

	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var dz: float = float(z) * CELL_SIZE - _half_span - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var dx: float = float(x) * CELL_SIZE - _half_span - local_pos.x
			var dist_sq: float = dx * dx + dz * dz
			if dist_sq > r_sq:
				continue

			var idx: int = z * grid_size + x
			if magnetized[idx] > 0.0:
				magnetized[idx] = 0.0
				unstable[idx] = 0.0
				absorbed_energy[idx] = 0.0
				demag_count += 1
				modified = true

			var dist: float = sqrt(dist_sq)
			var t: float = clampf(1.0 - dist / maxf(radius, 0.001), 0.0, 1.0)
			var falloff: float = t * t * (3.0 - 2.0 * t)
			var old_h: float = heights[idx]
			var new_h: float = clampf(old_h - dig_speed * falloff * delta, minimum_height, maximum_height)
			if new_h < old_h - 0.0001:
				heights[idx] = new_h
				vol_removed += (old_h - new_h) * cell_area
				modified = true

	if modified:
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true
	return {"modified": modified, "demagnetized_count": demag_count, "volume_removed": vol_removed}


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
					unstable[idx] = 0.0
					absorbed_energy[idx] = 0.0
					demagnetized_count += 1

	if demagnetized_count > 0:
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true
		emit_demagnetize_burst(world_pos, radius)

	return demagnetized_count


func _clear_absorbed_energy() -> void:
	absorbed_energy.fill(0.0)
	_uv2s.fill(Vector2.ZERO)
	_absorbed_active = false
	_absorbed_min_x = grid_size
	_absorbed_max_x = -1
	_absorbed_min_z = grid_size
	_absorbed_max_z = -1
	_absorbed_mesh_timer = 0.0


func _step_absorbed_energy(delta: float) -> void:
	if not _absorbed_active:
		return

	var prev_min_x: int = maxi(_absorbed_min_x, 0)
	var prev_max_x: int = mini(_absorbed_max_x, grid_size - 1)
	var prev_min_z: int = maxi(_absorbed_min_z, 0)
	var prev_max_z: int = mini(_absorbed_max_z, grid_size - 1)
	var new_min_x: int = grid_size
	var new_max_x: int = -1
	var new_min_z: int = grid_size
	var new_max_z: int = -1
	var decay: float = delta / ABSORBED_ENERGY_DURATION
	for z: int in range(prev_min_z, prev_max_z + 1):
		for x: int in range(prev_min_x, prev_max_x + 1):
			var idx: int = z * grid_size + x
			if magnetized[idx] < 0.5:
				absorbed_energy[idx] = 0.0
			elif absorbed_energy[idx] > 0.0:
				absorbed_energy[idx] = maxf(absorbed_energy[idx] - decay, 0.0)
			if absorbed_energy[idx] > 0.001:
				new_min_x = mini(new_min_x, x)
				new_max_x = maxi(new_max_x, x)
				new_min_z = mini(new_min_z, z)
				new_max_z = maxi(new_max_z, z)
			else:
				absorbed_energy[idx] = 0.0

	_absorbed_min_x = new_min_x
	_absorbed_max_x = new_max_x
	_absorbed_min_z = new_min_z
	_absorbed_max_z = new_max_z
	if new_max_x < new_min_x:
		_absorbed_active = false
		_absorbed_mesh_timer = 0.0
		_mark_mesh_dirty_rect(prev_min_x, prev_max_x, prev_min_z, prev_max_z)
		is_dirty = true
	else:
		# Keep expired edges in the pending mesh update as the active bounds shrink.
		if new_min_x > prev_min_x or new_max_x < prev_max_x or new_min_z > prev_min_z or new_max_z < prev_max_z:
			_mark_mesh_dirty_rect(prev_min_x, prev_max_x, prev_min_z, prev_max_z)
		_absorbed_mesh_timer += delta
		if _absorbed_mesh_timer >= 0.10:
			_absorbed_mesh_timer = 0.0
			_mark_mesh_dirty_rect(prev_min_x, prev_max_x, prev_min_z, prev_max_z)
			is_dirty = true


func mark_magnetized_unstable_at_world_pos(world_pos: Vector3, radius: float = 3.2) -> int:
	return _scan_unstable_cells(world_pos, radius, true)


func is_unstable_at_world_pos(world_pos: Vector3, search_radius: float = 1.25) -> bool:
	return _scan_unstable_cells(world_pos, search_radius, false) > 0


func _scan_unstable_cells(world_pos: Vector3, radius: float, mark: bool) -> int:
	var local_pos := to_local(world_pos)
	var bounds := _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var count := 0
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var dz := z * CELL_SIZE - _half_span - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var dx := x * CELL_SIZE - _half_span - local_pos.x
			var idx := z * grid_size + x
			if dx * dx + dz * dz > radius * radius or magnetized[idx] < 0.5 or heights[idx] < 0.22:
				continue
			if mark:
				unstable[idx] = 1.0
				count += 1
			elif unstable[idx] >= 0.5:
				return 1
	if count > 0:
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		if not _collision_dirty:
			_mesh_only_dirty = true
		is_dirty = true
	return count


func absorb_energy_at_world_pos(world_pos: Vector3, radius: float = 2.2, amount: float = 0.78) -> int:
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	var count: int = 0
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var dz: float = float(z) * CELL_SIZE - _half_span - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var idx: int = z * grid_size + x
			var dx: float = float(x) * CELL_SIZE - _half_span - local_pos.x
			var dist_sq: float = dx * dx + dz * dz
			if dist_sq > r_sq or magnetized[idx] < 0.5:
				continue
			var dist: float = sqrt(dist_sq)
			var falloff: float = clampf(1.0 - dist / maxf(radius, 0.1), 0.28, 1.0)
			absorbed_energy[idx] = clampf(absorbed_energy[idx] + amount * falloff, 0.0, 1.0)
			count += 1
			_absorbed_min_x = mini(_absorbed_min_x, x)
			_absorbed_max_x = maxi(_absorbed_max_x, x)
			_absorbed_min_z = mini(_absorbed_min_z, z)
			_absorbed_max_z = maxi(_absorbed_max_z, z)
	if count > 0:
		_absorbed_active = true
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
	return count


func get_absorbed_energy_at_world_pos(world_pos: Vector3, search_radius: float = 1.0) -> float:
	if not is_within_bounds(world_pos):
		return 0.0
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, search_radius)
	var r_sq: float = search_radius * search_radius
	var max_absorbed: float = 0.0
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var dz: float = float(z) * CELL_SIZE - _half_span - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var dx: float = float(x) * CELL_SIZE - _half_span - local_pos.x
			if dx * dx + dz * dz <= r_sq:
				max_absorbed = maxf(max_absorbed, absorbed_energy[z * grid_size + x])
	return max_absorbed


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
			unstable[idx] = 0.0
			modified = true

	if modified:
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true


func drop_loose_sand(world_pos: Vector3, radius: float, peak_height: float) -> void:
	if _falling_sand_mesh == null:
		_falling_sand_mesh = BoxMesh.new()
		_falling_sand_mesh.size = Vector3(0.18, 0.18, 0.18)
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_color = Color("#8C3B2B")
		material.roughness = 0.95
		_falling_sand_mesh.material = material

	for i: int in range(SAND_DROP_COUNT):
		var angle: float = float(i) * TAU / float(SAND_DROP_COUNT)
		var direction: Vector3 = Vector3(cos(angle), 0.0, sin(angle))
		var start: Vector3 = world_pos + direction * randf_range(0.0, radius * 0.25)
		var offset_y: float = randf_range(0.35, 1.05)
		start.y = maxf(start.y + offset_y, get_height_at_world_pos(start) + offset_y)

		var drop: FallingSand = FallingSand.new()
		drop.radius = radius
		drop.peak_height = peak_height / float(SAND_DROP_COUNT)
		drop.velocity = direction * randf_range(0.15, 0.65)
		drop.visual = MeshInstance3D.new()
		drop.visual.mesh = _falling_sand_mesh
		drop.visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(drop.visual)
		drop.visual.global_position = start
		drop.visual.rotation = Vector3(randf(), angle, randf())
		drop.visual.scale = Vector3.ONE * randf_range(0.65, 1.55)
		_falling_sand.append(drop)


func _step_falling_sand(delta: float) -> void:
	for i: int in range(_falling_sand.size() - 1, -1, -1):
		var drop: FallingSand = _falling_sand[i]
		drop.velocity.y -= SAND_DROP_GRAVITY * delta
		var next_pos: Vector3 = drop.visual.global_position + drop.velocity * delta
		if not is_within_bounds(next_pos):
			drop.visual.queue_free()
			_falling_sand.remove_at(i)
		elif next_pos.y <= get_height_at_world_pos(next_pos):
			add_loose_sand_pile(next_pos, drop.radius, drop.peak_height)
			drop.visual.queue_free()
			_falling_sand.remove_at(i)
		else:
			drop.visual.global_position = next_pos
			drop.visual.rotate_x(4.0 * delta)


func spawn_magnetized_spire(world_pos: Vector3, radius: float = 3.0, peak_height: float = 3.2) -> void:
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
			var t: float = clampf((1.0 - dist / maxf(radius, 0.001)) * 1.15, 0.0, 1.0)
			var add_h: float = peak_height * (t * t * (3.0 - 2.0 * t))
			var idx: int = z * grid_size + x
			heights[idx] = clampf(heights[idx] + add_h, minimum_height, maximum_height)
			magnetized[idx] = 1.0
			modified = true

	if modified:
		_rebuild_mesh_region(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y, true)
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		has_active_sand = true
		_power_dirty = true


func carve_crater(world_pos: Vector3, radius: float, depth: float, demagnetize: bool = true) -> void:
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
			var falloff: float = t * t * (3.0 - 2.0 * t)
			var idx: int = z * grid_size + x
			heights[idx] = clampf(heights[idx] - depth * falloff, minimum_height, maximum_height)
			if demagnetize:
				magnetized[idx] = 0.0
				unstable[idx] = 0.0
			modified = true

	if modified:
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true
		emit_demagnetize_burst(world_pos, radius)


func crush_loose_sand(world_pos: Vector3, radius: float, max_crushable_height: float = 1.6, crush_rate: float = 6.0, delta: float = 0.016) -> bool:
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
			var idx: int = z * grid_size + x
			if magnetized[idx] >= 0.5:
				continue
			var h: float = heights[idx]
			if h <= 0.02 or h > max_crushable_height:
				continue
			var dist: float = sqrt(dist_sq)
			var t: float = clampf(1.0 - dist / maxf(radius, 0.001), 0.0, 1.0)
			var falloff: float = t * t * (3.0 - 2.0 * t)
			var new_h: float = maxf(0.0, h - crush_rate * falloff * delta)
			if new_h < h - 0.0005:
				heights[idx] = new_h
				modified = true

	if modified:
		_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		has_active_sand = true
	return modified


func set_height_profile(elevation: Callable, magnetize_above: float = INF) -> void:
	unstable.fill(0.0)
	_clear_absorbed_energy()
	_level_delta.fill(0.0)
	_leveling_timer = 0.0
	_leveling_collision_drift = 0.0
	_leveling_collision_age = 0.0
	_leveling_pending_collision = false
	_mesh_only_dirty = false
	for z in range(grid_size):
		for x in range(grid_size):
			var local_x: float = x * CELL_SIZE - _half_span
			var local_z: float = z * CELL_SIZE - _half_span
			var h: float = elevation.call(local_x, local_z)
			var idx: int = z * grid_size + x
			heights[idx] = h
			if h >= magnetize_above:
				magnetized[idx] = 1.0
	_rebuild_mesh_region(0, grid_size - 1, 0, grid_size - 1, true)


func reset_terrain() -> void:
	update_vacuum_visual(false, Vector3.ZERO, Vector3.ZERO, 1.0)
	_clear_absorbed_energy()
	for drop: FallingSand in _falling_sand:
		drop.visual.queue_free()
	_falling_sand.clear()
	heights.fill(0.0)
	magnetized.fill(0.0)
	unstable.fill(0.0)
	powered.fill(0)
	_prev_powered.fill(0)
	_sever_mask.fill(0)
	_construct_footprint_counts.fill(0)
	_preview_profile.fill(0.0)
	_preview_spine.fill(0.0)
	_preview_coupled.fill(0.0)
	_preview_add.fill(0.0)
	_preview_min_x = 0
	_preview_max_x = grid_size - 1
	_preview_min_z = 0
	_preview_max_z = grid_size - 1
	clear_sculpt_preview()
	_erupt_active = false
	_erupt_elapsed = 0.0
	_erupt_indices.clear()
	_erupt_start_h.clear()
	_erupt_delta_h.clear()
	_delta_heights.fill(0.0)
	_level_delta.fill(0.0)
	end_magnetic_lift()
	_clear_active_rect()
	_clear_mesh_dirty_rect()
	has_active_sand = false
	active_collapse_intensity = 0.0
	is_dirty = false
	_power_dirty = false
	_collision_dirty = false
	_collision_cooldown = 0
	_leveling_timer = 0.0
	_leveling_collision_drift = 0.0
	_leveling_collision_age = 0.0
	_leveling_pending_collision = false
	_mesh_only_dirty = false
	if _magnetize_particles != null:
		_magnetize_particles.emitting = false
	if _avalanche_particles != null:
		_avalanche_particles.emitting = false
	if _slice_preview_instance != null:
		_slice_preview_instance.visible = false
	clear_vector_preview()
	if _chunks_root != null:
		for child: Node in _chunks_root.get_children():
			child.queue_free()
	if _constructs_root != null:
		for child: Node in _constructs_root.get_children():
			child.queue_free()
	if is_gate_powered:
		is_gate_powered = false
		power_circuit_changed.emit(false)
	_rebuild_mesh_region(0, grid_size - 1, 0, grid_size - 1, true)


func is_within_bounds(world_pos: Vector3) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	return absf(local_pos.x) <= _half_span and absf(local_pos.z) <= _half_span


func clamp_world_pos_to_bounds(world_pos: Vector3, margin: float = 0.25) -> Vector3:
	var local_pos: Vector3 = to_local(world_pos)
	var limit: float = maxf(_half_span - margin, 0.5)
	local_pos.x = clampf(local_pos.x, -limit, limit)
	local_pos.z = clampf(local_pos.z, -limit, limit)
	return to_global(local_pos)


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

	return Vector3(vx, 0.0, vz)


func is_magnetized_at_world_pos(world_pos: Vector3) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	var gx: int = clampi(int(round((local_pos.x + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var gz: int = clampi(int(round((local_pos.z + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	return magnetized[gz * grid_size + gx] >= 0.5


func is_powered_at_world_pos(world_pos: Vector3) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	var gx: int = clampi(int(round((local_pos.x + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var gz: int = clampi(int(round((local_pos.z + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	return powered[gz * grid_size + gx] == 1


func is_powered_near_world_pos(world_pos: Vector3, radius: float = 1.2) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var dz: float = vz - local_pos.z
		var row: int = z * grid_size
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var idx: int = row + x
			if powered[idx] == 1:
				var vx: float = float(x) * CELL_SIZE - _half_span
				var dx: float = vx - local_pos.x
				if dx * dx + dz * dz <= r_sq:
					return true
	return false


func set_extra_power_source(source_id: String, world_pos: Vector3, radius: float) -> void:
	if source_id.is_empty():
		return
	_extra_power_sources[source_id] = {"pos": world_pos, "radius": radius}
	_power_dirty = true


func remove_extra_power_source(source_id: String) -> void:
	if _extra_power_sources.erase(source_id):
		_power_dirty = true


func clear_extra_power_sources() -> void:
	if not _extra_power_sources.is_empty():
		_extra_power_sources.clear()
		_power_dirty = true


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

	# Locate nearest magnetized sand seed vertex within 2.0m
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
			if magnetized[idx] >= 0.5 and heights[idx] > 0.04:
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
			if magnetized[n_idx] < 0.5:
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
				var new_h: float = clampf(_lift_work_g[i] * k, minimum_height, maximum_height)
				heights[i] = new_h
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
				var m: float = lerpf(_lift_init_mass[i], _lift_flat_mass[i], f)
				var new_h: float = clampf(_lift_fixed_bg[i] + m, minimum_height, maximum_height)
				heights[i] = new_h
				magnetized[i] = 1.0 if m >= 0.06 else _lift_init_mag[i]
				if new_h > new_peak:
					new_peak = new_h

		_mark_mesh_dirty_rect(_lift_exp_min_x, _lift_exp_max_x, _lift_exp_min_z, _lift_exp_max_z)
		_mark_active_rect(_lift_exp_min_x - 1, _lift_exp_max_x + 1, _lift_exp_min_z - 1, _lift_exp_max_z + 1)

	_lift_stretch = target_s
	_lift_peak_height = new_peak
	is_dirty = true
	has_active_sand = true
	_power_dirty = true
	return _lift_peak_height


func update_vacuum_visual(active: bool, target_world: Vector3, nozzle_world: Vector3, radius: float) -> void:
	if not active or _vacuum_beam_instance == null:
		if _vacuum_beam_instance != null:
			_vacuum_beam_instance.visible = false
		if _vacuum_particles != null:
			_vacuum_particles.emitting = false
		return
	if not is_inside_tree():
		return

	_vacuum_beam_mesh.clear_surfaces()
	_vacuum_beam_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var start_world: Vector3 = target_world + Vector3.UP * 0.12
	var end_local: Vector3 = to_local(nozzle_world)
	var base_ring_r: float = clampf(radius * 0.65, 0.75, 2.2)
	var t_spin: float = Time.get_ticks_msec() * 0.007
	for s: int in range(8):
		var start_angle: float = TAU * float(s) / 8.0 + t_spin
		var previous: Vector3 = to_local(start_world + Vector3(cos(start_angle), 0.0, sin(start_angle)) * base_ring_r)
		for k: int in range(1, 7):
			var t: float = float(k) / 6.0
			var r: float = base_ring_r * pow(1.0 - t, 1.35)
			var ang: float = start_angle + t * 2.4
			var center: Vector3 = start_world.lerp(nozzle_world, t) + Vector3.UP * (sin(t * PI) * 0.25)
			var point: Vector3 = end_local if k == 6 else to_local(center + Vector3(cos(ang), 0.0, sin(ang)) * r)
			_vacuum_beam_mesh.surface_add_vertex(previous)
			_vacuum_beam_mesh.surface_add_vertex(point)
			previous = point
	_vacuum_beam_mesh.surface_end()
	_vacuum_beam_instance.visible = true

	var start_p: Vector3 = target_world + Vector3(0.0, 0.16, 0.0)
	var to_nozzle: Vector3 = nozzle_world - start_p
	var dist: float = maxf(to_nozzle.length(), 0.6)
	_vacuum_particles.global_position = start_p
	_vacuum_particles.direction = to_nozzle / dist
	_vacuum_particles.emission_sphere_radius = clampf(radius * 0.55, 0.55, 1.9)
	var speed: float = clampf(dist * 3.1, 7.0, 26.0)
	_vacuum_particles.initial_velocity_min = speed * 0.85
	_vacuum_particles.initial_velocity_max = speed * 1.15
	_vacuum_particles.lifetime = clampf(dist / speed, 0.16, 0.42)
	_vacuum_particles.emitting = true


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


func get_detached_chunk_count() -> int:
	if _chunks_root == null:
		return 0
	var count: int = 0
	for child: Node in _chunks_root.get_children():
		if is_instance_valid(child) and not child.is_queued_for_deletion():
			count += 1
	return count


func update_slice_preview(visible_flag: bool, center_world: Vector3, cut_y: float, radius: float, is_absorbed: bool = false) -> void:
	if _slice_preview_instance == null:
		return
	if not visible_flag:
		_slice_preview_instance.visible = false
		return

	_slice_preview_mat.albedo_color = Color(1.0, 0.44, 0.16, 0.94) if is_absorbed else Color(0.32, 0.96, 1.0, 0.85)
	var local_center: Vector3 = to_local(center_world)
	var r: float = clampf(radius, 0.8, 8.0)
	var r_outer: float = r + 0.16
	var y_cut: float = cut_y + 0.03

	_slice_preview_instance.visible = true
	_slice_preview_mesh.clear_surfaces()
	_slice_preview_mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var segments: int = 32
	for i: int in range(segments):
		var a0: float = TAU * float(i) / float(segments)
		var a1: float = TAU * float(i + 1) / float(segments)
		var c0: float = cos(a0)
		var s0: float = sin(a0)
		var c1: float = cos(a1)
		var s1: float = sin(a1)

		_slice_preview_mesh.surface_add_vertex(Vector3(local_center.x + c0 * r, y_cut, local_center.z + s0 * r))
		_slice_preview_mesh.surface_add_vertex(Vector3(local_center.x + c1 * r, y_cut, local_center.z + s1 * r))

		if i % 2 == 0:
			_slice_preview_mesh.surface_add_vertex(Vector3(local_center.x + c0 * r_outer, y_cut, local_center.z + s0 * r_outer))
			_slice_preview_mesh.surface_add_vertex(Vector3(local_center.x + c1 * r_outer, y_cut, local_center.z + s1 * r_outer))

	_slice_preview_mesh.surface_add_vertex(Vector3(local_center.x - r, y_cut, local_center.z))
	_slice_preview_mesh.surface_add_vertex(Vector3(local_center.x + r, y_cut, local_center.z))
	_slice_preview_mesh.surface_add_vertex(Vector3(local_center.x, y_cut, local_center.z - r))
	_slice_preview_mesh.surface_add_vertex(Vector3(local_center.x, y_cut, local_center.z + r))
	_slice_preview_mesh.surface_end()


func clear_vector_preview() -> void:
	if _vector_preview_fill_inst != null:
		_vector_preview_fill_inst.visible = false
	if _vector_preview_wire_inst != null:
		_vector_preview_wire_inst.visible = false
	if _vector_ruler_inst != null:
		_vector_ruler_inst.visible = false
	_vector_preview_fill_mesh.clear_surfaces()
	_vector_preview_wire_mesh.clear_surfaces()
	_vector_ruler_mesh.clear_surfaces()


func begin_sculpt_preview() -> void:
	if _preview_active or _preview_max_x >= _preview_min_x:
		clear_sculpt_preview()
	_preview_active = true
	_preview_min_x = grid_size
	_preview_max_x = -1
	_preview_min_z = grid_size
	_preview_max_z = -1


func clear_sculpt_preview() -> void:
	_preview_active = false
	var gs: int = grid_size
	if _preview_max_x >= _preview_min_x and _preview_max_z >= _preview_min_z:
		var x0: int = clampi(_preview_min_x, 0, gs - 1)
		var x1: int = clampi(_preview_max_x, 0, gs - 1)
		var z0: int = clampi(_preview_min_z, 0, gs - 1)
		var z1: int = clampi(_preview_max_z, 0, gs - 1)
		for z: int in range(z0, z1 + 1):
			var row: int = z * gs
			for x: int in range(x0, x1 + 1):
				var idx: int = row + x
				_preview_profile[idx] = 0.0
				_preview_spine[idx] = 0.0
				_preview_coupled[idx] = 0.0
				_preview_add[idx] = 0.0
	_preview_min_x = gs
	_preview_max_x = -1
	_preview_min_z = gs
	_preview_max_z = -1
	if _preview_mesh != null:
		_preview_mesh.clear_surfaces()
	if _preview_mesh_inst != null:
		_preview_mesh_inst.visible = false


func get_preview_add_at_world_pos(world_pos: Vector3) -> float:
	if not _preview_active or _preview_add.is_empty():
		return 0.0
	var local_pos: Vector3 = to_local(world_pos)
	var gx: float = clampf((local_pos.x + _half_span) / CELL_SIZE, 0.0, float(grid_size - 1))
	var gz: float = clampf((local_pos.z + _half_span) / CELL_SIZE, 0.0, float(grid_size - 1))
	var x0: int = int(floor(gx))
	var z0: int = int(floor(gz))
	var x1: int = mini(x0 + 1, grid_size - 1)
	var z1: int = mini(z0 + 1, grid_size - 1)
	var tx: float = gx - float(x0)
	var tz: float = gz - float(z0)
	var a00: float = _preview_add[z0 * grid_size + x0]
	var a10: float = _preview_add[z0 * grid_size + x1]
	var a01: float = _preview_add[z1 * grid_size + x0]
	var a11: float = _preview_add[z1 * grid_size + x1]
	return lerpf(lerpf(a00, a10, tx), lerpf(a01, a11, tx), tz)


func _clear_preview_buffers_only() -> void:
	var gs: int = grid_size
	if _preview_max_x >= _preview_min_x and _preview_max_z >= _preview_min_z:
		var x0: int = clampi(_preview_min_x, 0, gs - 1)
		var x1: int = clampi(_preview_max_x, 0, gs - 1)
		var z0: int = clampi(_preview_min_z, 0, gs - 1)
		var z1: int = clampi(_preview_max_z, 0, gs - 1)
		for z: int in range(z0, z1 + 1):
			var row: int = z * gs
			for x: int in range(x0, x1 + 1):
				var idx: int = row + x
				_preview_profile[idx] = 0.0
				_preview_spine[idx] = 0.0
				_preview_coupled[idx] = 0.0
				_preview_add[idx] = 0.0
	_preview_min_x = gs
	_preview_max_x = -1
	_preview_min_z = gs
	_preview_max_z = -1


func _nearest_polyline_dist_and_base(p: Vector2, pts_xz: PackedVector2Array, pt_bases: PackedFloat32Array) -> Vector2:
	if pts_xz.is_empty():
		return Vector2(INF, 0.0)
	if pts_xz.size() == 1:
		return Vector2(p.distance_to(pts_xz[0]), pt_bases[0])

	var nearest_squared: float = INF
	var base_y: float = pt_bases[0]
	for i: int in range(pts_xz.size() - 1):
		var segment: Vector2 = pts_xz[i + 1] - pts_xz[i]
		var length_squared: float = segment.length_squared()
		var offset: Vector2 = p - pts_xz[i]
		var t: float = clampf(offset.dot(segment) / length_squared, 0.0, 1.0) if length_squared > 0.0 else 0.0
		var dist_squared: float = (offset - segment * t).length_squared()
		if dist_squared < nearest_squared:
			nearest_squared = dist_squared
			base_y = lerpf(pt_bases[i], pt_bases[i + 1], t)
	return Vector2(sqrt(nearest_squared), base_y)


func preview_sculpt_wall(points: PackedVector3Array, wall_height: float, half_thickness: float = 0.85, pillar_radius: float = 1.45) -> Dictionary:
	if points.is_empty():
		clear_sculpt_preview()
		return {"ok": false, "peak_add": 0.0, "is_pillar": false, "cell_count": 0}
	if not _preview_active:
		begin_sculpt_preview()
	_clear_preview_buffers_only()

	var total_len: float = 0.0
	for i: int in range(points.size() - 1):
		var segment: Vector3 = points[i + 1] - points[i]
		total_len += Vector2(segment.x, segment.z).length()

	var is_pillar: bool = total_len < 0.75
	var gs: int = grid_size
	var peak_add: float = 0.0
	var touched: int = 0
	if is_pillar:
		var loc: Vector3 = to_local(points[0])
		var r: float = clampf(pillar_radius, 1.0, 2.5)
		var base_y: float = _vector_base_height(points[0])
		var target_h: float = clampf(base_y + clampf(wall_height, 0.8, 5.5), minimum_height, maximum_height)
		var bounds: Rect2i = _get_brush_grid_bounds(loc.x, loc.z, r)
		_preview_min_x = mini(_preview_min_x, bounds.position.x)
		_preview_max_x = maxi(_preview_max_x, bounds.end.x)
		_preview_min_z = mini(_preview_min_z, bounds.position.y)
		_preview_max_z = maxi(_preview_max_z, bounds.end.y)
		for z: int in range(bounds.position.y, bounds.end.y + 1):
			var vz: float = float(z) * CELL_SIZE - _half_span
			var row: int = z * gs
			for x: int in range(bounds.position.x, bounds.end.x + 1):
				var vx: float = float(x) * CELL_SIZE - _half_span
				var idx: int = row + x
				var dist: float = Vector2(vx - loc.x, vz - loc.z).length()
				if dist > r:
					continue
				var w: float = clampf((1.0 - dist / r) / 0.50, 0.0, 1.0)
				var add_h: float = clampf(maxf(target_h - heights[idx], 0.0) * w, 0.0, maxf(maximum_height - heights[idx], 0.0))
				_preview_profile[idx] = w
				_preview_add[idx] = add_h
				if add_h > 0.02:
					touched += 1
					peak_add = maxf(peak_add, add_h)
	else:
		var sm_pts: PackedVector3Array = smooth_polyline_xz(points, 1)
		var pts_xz: PackedVector2Array = PackedVector2Array()
		var pt_bases: PackedFloat32Array = PackedFloat32Array()
		for p: Vector3 in sm_pts:
			pts_xz.append(_vector_local_xz(p))
			pt_bases.append(_vector_base_height(p))
		var crest_hw: float = maxf(half_thickness * 0.48, 0.25)
		var outer_hw: float = maxf(half_thickness * 1.45, crest_hw + 0.35)
		var clamped_rise: float = clampf(wall_height, 0.8, 5.5)
		var bounds: Rect2i = _vector_grid_bounds(pts_xz, outer_hw + CELL_SIZE)
		_preview_min_x = mini(_preview_min_x, bounds.position.x)
		_preview_max_x = maxi(_preview_max_x, bounds.end.x)
		_preview_min_z = mini(_preview_min_z, bounds.position.y)
		_preview_max_z = maxi(_preview_max_z, bounds.end.y)
		for z: int in range(bounds.position.y, bounds.end.y + 1):
			var vz: float = float(z) * CELL_SIZE - _half_span
			var row: int = z * gs
			for x: int in range(bounds.position.x, bounds.end.x + 1):
				var vx: float = float(x) * CELL_SIZE - _half_span
				var idx: int = row + x
				var db: Vector2 = _nearest_polyline_dist_and_base(Vector2(vx, vz), pts_xz, pt_bases)
				if db.x >= outer_hw:
					continue
				var w: float = clampf((outer_hw - db.x) / maxf(outer_hw - crest_hw, 0.05), 0.0, 1.0)
				var target_h: float = clampf(db.y + clamped_rise, minimum_height, maximum_height)
				var add_h: float = clampf(maxf(target_h - heights[idx], 0.0) * w, 0.0, maxf(maximum_height - heights[idx], 0.0))
				_preview_profile[idx] = w
				_preview_add[idx] = add_h
				if add_h > 0.02:
					touched += 1
					peak_add = maxf(peak_add, add_h)

	_rebuild_sculpt_preview_mesh()
	return {"ok": touched > 0, "peak_add": peak_add, "is_pillar": is_pillar, "cell_count": touched}


func preview_sculpt_ramp(point_a: Vector3, point_b: Vector3, target_top_y_world: float, half_width: float = 1.65) -> Dictionary:
	var a_xz: Vector2 = _vector_local_xz(point_a)
	var b_xz: Vector2 = _vector_local_xz(point_b)
	var ab: Vector2 = b_xz - a_xz
	var span: float = ab.length()
	if span < 0.75:
		return preview_sculpt_wall(PackedVector3Array([point_a]), maxf(target_top_y_world - point_a.y, 1.8), 0.85, 1.45)
	if not _preview_active:
		begin_sculpt_preview()
	_clear_preview_buffers_only()

	var dir: Vector2 = ab / span
	var perp: Vector2 = Vector2(-dir.y, dir.x)
	var base_y: float = _vector_base_height(point_a)
	var local_top_y: float = clampf(target_top_y_world - global_position.y, base_y + 0.55, maximum_height)
	var hw: float = clampf(half_width, 0.8, 3.2)
	var outer_lat: float = hw + 0.55
	var flat_lat: float = hw * 0.78
	var crest_start: float = maxf(span - 0.35, span * 0.86)
	var crest_end: float = span + 0.30
	var back_drop: float = 0.75
	var bounds: Rect2i = _vector_grid_bounds(PackedVector2Array([a_xz, b_xz]), outer_lat + back_drop + 0.8)
	var gs: int = grid_size
	var peak_add: float = 0.0
	var touched: int = 0
	_preview_min_x = mini(_preview_min_x, bounds.position.x)
	_preview_max_x = maxi(_preview_max_x, bounds.end.x)
	_preview_min_z = mini(_preview_min_z, bounds.position.y)
	_preview_max_z = maxi(_preview_max_z, bounds.end.y)
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var row: int = z * gs
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var idx: int = row + x
			var rel: Vector2 = Vector2(vx, vz) - a_xz
			var u: float = rel.dot(dir)
			var v: float = absf(rel.dot(perp))
			if u <= 0.0 or u >= crest_end + back_drop or v >= outer_lat:
				continue
			var long_w: float
			if u < crest_start:
				long_w = clampf(u / maxf(crest_start, 0.05), 0.0, 1.0)
			elif u <= crest_end:
				long_w = 1.0
			else:
				long_w = 1.0 - clampf((u - crest_end) / back_drop, 0.0, 1.0)
			var lat_w: float = clampf((outer_lat - v) / maxf(outer_lat - flat_lat, 0.05), 0.0, 1.0)
			var w: float = long_w * lat_w
			var desired_y: float = lerpf(base_y, local_top_y, w)
			var add_h: float = clampf(desired_y - heights[idx], 0.0, maxf(maximum_height - heights[idx], 0.0))
			_preview_profile[idx] = w
			_preview_add[idx] = add_h
			if add_h > 0.02:
				touched += 1
				peak_add = maxf(peak_add, add_h)

	_rebuild_sculpt_preview_mesh()
	return {"ok": touched > 0, "peak_add": peak_add, "rise": local_top_y - base_y, "span": span, "cell_count": touched}


func preview_sculpt_wire(points: PackedVector3Array, wire_height: float = 0.32, half_width: float = 0.62) -> Dictionary:
	if points.is_empty():
		clear_sculpt_preview()
		return {"ok": false, "peak_add": 0.0, "cell_count": 0}
	if not _preview_active:
		begin_sculpt_preview()
	_clear_preview_buffers_only()

	var pts_xz: PackedVector2Array = _vector_local_path(points)
	var crest_hw: float = half_width * 0.50
	var outer_hw: float = half_width * 1.35
	var bounds: Rect2i = _vector_grid_bounds(pts_xz, outer_hw + CELL_SIZE)
	var gs: int = grid_size
	var peak_add: float = 0.0
	var touched: int = 0
	_preview_min_x = mini(_preview_min_x, bounds.position.x)
	_preview_max_x = maxi(_preview_max_x, bounds.end.x)
	_preview_min_z = mini(_preview_min_z, bounds.position.y)
	_preview_max_z = maxi(_preview_max_z, bounds.end.y)
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var row: int = z * gs
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var idx: int = row + x
			var d: float = _dist_point_to_polyline_xz(Vector2(vx, vz), pts_xz)
			if d >= outer_hw:
				continue
			var w: float = clampf((outer_hw - d) / maxf(outer_hw - crest_hw, 0.05), 0.0, 1.0)
			var add_h: float = clampf(wire_height * w, 0.0, maxf(maximum_height - heights[idx], 0.0))
			_preview_profile[idx] = w
			_preview_add[idx] = add_h
			if add_h > 0.02:
				touched += 1
				peak_add = maxf(peak_add, add_h)

	_rebuild_sculpt_preview_mesh()
	return {"ok": touched > 0, "peak_add": peak_add, "cell_count": touched}


func stamp_sculpt_preview_segment(
	p0_world: Vector3,
	p1_world: Vector3,
	radius: float,
	delta: float,
	raise_rate: float = 5.6
) -> Dictionary:
	if not _preview_active:
		begin_sculpt_preview()

	var gs: int = grid_size
	var r: float = clampf(radius, 0.8, 5.5)
	var r_sq: float = r * r
	var core_r: float = r * 0.56
	var safe_delta: float = clampf(delta, 0.001, 0.1)
	var step_spacing: float = maxf(r * 0.22, 0.25)
	var seg_len: float = Vector2(p1_world.x - p0_world.x, p1_world.z - p0_world.z).length()
	var steps: int = clampi(int(ceil(seg_len / step_spacing)), 1, 24) if seg_len >= 0.01 else 1
	var dt_step: float = safe_delta / float(steps)

	for s: int in range(1, steps + 1):
		var frac: float = float(s) / float(steps)
		var sample_w: Vector3 = p1_world if steps == 1 and seg_len < 0.01 else p0_world.lerp(p1_world, frac)
		var loc: Vector3 = to_local(sample_w)
		var bounds: Rect2i = _get_brush_grid_bounds(loc.x, loc.z, r)
		_preview_min_x = mini(_preview_min_x, bounds.position.x)
		_preview_max_x = maxi(_preview_max_x, bounds.end.x)
		_preview_min_z = mini(_preview_min_z, bounds.position.y)
		_preview_max_z = maxi(_preview_max_z, bounds.end.y)

		for z: int in range(bounds.position.y, bounds.end.y + 1):
			var vz: float = float(z) * CELL_SIZE - _half_span
			var dz: float = vz - loc.z
			var row: int = z * gs
			for x: int in range(bounds.position.x, bounds.end.x + 1):
				var vx: float = float(x) * CELL_SIZE - _half_span
				var dx: float = vx - loc.x
				var dist_sq: float = dx * dx + dz * dz
				if dist_sq > r_sq:
					continue
				var dist: float = sqrt(dist_sq)
				var w: float = clampf((1.0 - dist / r) / 0.52, 0.0, 1.0)
				var idx: int = row + x
				if w > _preview_profile[idx]:
					_preview_profile[idx] = w
				if dist <= core_r:
					var cap_h: float = clampf(minf(6.0, maximum_height - heights[idx]), 0.0, maximum_height)
					_preview_spine[idx] = minf(_preview_spine[idx] + raise_rate * dt_step, cap_h)

	if _preview_max_x < _preview_min_x or _preview_max_z < _preview_min_z:
		return {"ok": false, "peak_add": 0.0, "cell_count": 0}

	var min_x: int = maxi(_preview_min_x, 0)
	var max_x: int = mini(_preview_max_x, gs - 1)
	var min_z: int = maxi(_preview_min_z, 0)
	var max_z: int = mini(_preview_max_z, gs - 1)

	# Copy raw accumulated paint height into coupled scratch buffer (prevents bow-wave amplification)
	for z: int in range(min_z, max_z + 1):
		var row: int = z * gs
		for x: int in range(min_x, max_x + 1):
			var idx: int = row + x
			_preview_coupled[idx] = _preview_spine[idx]

	# 1. Core-to-core 2-pass Fast Sweeping magnetic slope coupling (tan 35 deg = 0.70)
	var drop_o: float = 0.70 * CELL_SIZE
	var drop_d: float = drop_o * 1.41421356
	for _pass_c: int in range(2):
		for z: int in range(min_z, max_z + 1):
			var row: int = z * gs
			for x: int in range(min_x, max_x + 1):
				_relax_preview_core_cell(row + x, x, z, gs, drop_o, drop_d)
		for z: int in range(max_z, min_z - 1, -1):
			var row: int = z * gs
			for x: int in range(max_x, min_x - 1, -1):
				_relax_preview_core_cell(row + x, x, z, gs, drop_o, drop_d)
		for z: int in range(min_z, max_z + 1):
			var row: int = z * gs
			for x: int in range(max_x, min_x - 1, -1):
				_relax_preview_core_cell(row + x, x, z, gs, drop_o, drop_d)
		for z: int in range(max_z, min_z - 1, -1):
			var row: int = z * gs
			for x: int in range(min_x, max_x + 1):
				_relax_preview_core_cell(row + x, x, z, gs, drop_o, drop_d)

	# 2. Core-to-skirt propagation: skirt cells inherit spine from strictly higher-profile neighbors
	for _pass_s: int in range(3):
		for z: int in range(min_z, max_z + 1):
			var row: int = z * gs
			var has_d: bool = z > 0
			var has_u: bool = z < gs - 1
			for x: int in range(min_x, max_x + 1):
				var idx: int = row + x
				var p_self: float = _preview_profile[idx]
				if p_self <= 0.001 or p_self >= 0.85:
					continue
				var best_spine: float = _preview_coupled[idx]
				var p_thresh: float = p_self + 0.02
				var has_l: bool = x > 0
				var has_r: bool = x < gs - 1
				if has_r and _preview_profile[idx + 1] > p_thresh:
					best_spine = maxf(best_spine, _preview_coupled[idx + 1])
				if has_l and _preview_profile[idx - 1] > p_thresh:
					best_spine = maxf(best_spine, _preview_coupled[idx - 1])
				if has_u and _preview_profile[idx + gs] > p_thresh:
					best_spine = maxf(best_spine, _preview_coupled[idx + gs])
				if has_d and _preview_profile[idx - gs] > p_thresh:
					best_spine = maxf(best_spine, _preview_coupled[idx - gs])
				if has_r and has_u and _preview_profile[idx + gs + 1] > p_thresh:
					best_spine = maxf(best_spine, _preview_coupled[idx + gs + 1])
				if has_l and has_u and _preview_profile[idx + gs - 1] > p_thresh:
					best_spine = maxf(best_spine, _preview_coupled[idx + gs - 1])
				if has_r and has_d and _preview_profile[idx - gs + 1] > p_thresh:
					best_spine = maxf(best_spine, _preview_coupled[idx - gs + 1])
				if has_l and has_d and _preview_profile[idx - gs - 1] > p_thresh:
					best_spine = maxf(best_spine, _preview_coupled[idx - gs - 1])
				_preview_coupled[idx] = best_spine

	# 3. Final preview elevation above current terrain
	var peak_add: float = 0.0
	var touched_cells: int = 0
	for z: int in range(min_z, max_z + 1):
		var row: int = z * gs
		for x: int in range(min_x, max_x + 1):
			var idx: int = row + x
			var h_add: float = clampf(_preview_coupled[idx] * _preview_profile[idx], 0.0, maxf(maximum_height - heights[idx], 0.0))
			_preview_add[idx] = h_add
			if h_add > 0.02:
				touched_cells += 1
				if h_add > peak_add:
					peak_add = h_add

	_rebuild_sculpt_preview_mesh()
	return {"ok": touched_cells > 0, "peak_add": peak_add, "cell_count": touched_cells}


func _relax_preview_core_cell(idx: int, x: int, z: int, gs: int, drop_o: float, drop_d: float) -> void:
	if _preview_profile[idx] < 0.85:
		return
	var best: float = _preview_coupled[idx]
	var has_l: bool = x > 0
	var has_r: bool = x < gs - 1
	var has_d: bool = z > 0
	var has_u: bool = z < gs - 1
	if has_r and _preview_profile[idx + 1] >= 0.85:
		best = maxf(best, _preview_coupled[idx + 1] - drop_o)
	if has_l and _preview_profile[idx - 1] >= 0.85:
		best = maxf(best, _preview_coupled[idx - 1] - drop_o)
	if has_u and _preview_profile[idx + gs] >= 0.85:
		best = maxf(best, _preview_coupled[idx + gs] - drop_o)
	if has_d and _preview_profile[idx - gs] >= 0.85:
		best = maxf(best, _preview_coupled[idx - gs] - drop_o)
	if has_r and has_u and _preview_profile[idx + gs + 1] >= 0.85:
		best = maxf(best, _preview_coupled[idx + gs + 1] - drop_d)
	if has_l and has_u and _preview_profile[idx + gs - 1] >= 0.85:
		best = maxf(best, _preview_coupled[idx + gs - 1] - drop_d)
	if has_r and has_d and _preview_profile[idx - gs + 1] >= 0.85:
		best = maxf(best, _preview_coupled[idx - gs + 1] - drop_d)
	if has_l and has_d and _preview_profile[idx - gs - 1] >= 0.85:
		best = maxf(best, _preview_coupled[idx - gs - 1] - drop_d)
	_preview_coupled[idx] = best


func _rebuild_sculpt_preview_mesh() -> void:
	if _preview_mesh_inst == null or _preview_max_x < _preview_min_x or _preview_max_z < _preview_min_z:
		if _preview_mesh != null:
			_preview_mesh.clear_surfaces()
		if _preview_mesh_inst != null:
			_preview_mesh_inst.visible = false
		return

	var gs: int = grid_size
	var px0: int = maxi(_preview_min_x - 1, 0)
	var px1: int = mini(_preview_max_x + 1, gs - 1)
	var pz0: int = maxi(_preview_min_z - 1, 0)
	var pz1: int = mini(_preview_max_z + 1, gs - 1)
	var w: int = px1 - px0 + 1
	var h: int = pz1 - pz0 + 1
	if w < 2 or h < 2:
		_preview_mesh.clear_surfaces()
		_preview_mesh_inst.visible = false
		return

	var remap: PackedInt32Array = PackedInt32Array()
	remap.resize(w * h)
	remap.fill(-1)

	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var tris: PackedInt32Array = PackedInt32Array()
	var two_cell: float = CELL_SIZE * 2.0

	for lz: int in range(h - 1):
		var gz: int = pz0 + lz
		var row: int = gz * gs
		for lx: int in range(w - 1):
			var gx: int = px0 + lx
			var i00: int = row + gx
			var i10: int = i00 + 1
			var i01: int = i00 + gs
			var i11: int = i01 + 1
			var max_corner: float = maxf(
				maxf(_preview_add[i00], _preview_add[i10]),
				maxf(_preview_add[i01], _preview_add[i11])
			)
			if max_corner <= 0.012:
				continue

			var corners_gx: Array[int] = [gx, gx + 1, gx, gx + 1]
			var corners_gz: Array[int] = [gz, gz, gz + 1, gz + 1]
			var corners_local: Array[int] = [
				lz * w + lx,
				lz * w + (lx + 1),
				(lz + 1) * w + lx,
				(lz + 1) * w + (lx + 1),
			]
			var v_idx: Array[int] = [0, 0, 0, 0]
			for c: int in range(4):
				var li: int = corners_local[c]
				var mapped: int = remap[li]
				if mapped == -1:
					var cx: int = corners_gx[c]
					var cz: int = corners_gz[c]
					var g_idx: int = cz * gs + cx
					var xm: int = maxi(cx - 1, 0)
					var xp: int = mini(cx + 1, gs - 1)
					var zm: int = maxi(cz - 1, 0)
					var zp: int = mini(cz + 1, gs - 1)
					var hl: float = heights[cz * gs + xm] + _preview_add[cz * gs + xm]
					var hr: float = heights[cz * gs + xp] + _preview_add[cz * gs + xp]
					var hd: float = heights[zm * gs + cx] + _preview_add[zm * gs + cx]
					var hu: float = heights[zp * gs + cx] + _preview_add[zp * gs + cx]
					var n: Vector3 = Vector3(hl - hr, two_cell, hd - hu).normalized()
					var vx: float = float(cx) * CELL_SIZE - _half_span
					var vz: float = float(cz) * CELL_SIZE - _half_span
					var vy: float = heights[g_idx] + _preview_add[g_idx] + 0.015
					mapped = verts.size()
					remap[li] = mapped
					verts.append(Vector3(vx, vy, vz))
					norms.append(n)
					uvs.append(Vector2(_preview_profile[g_idx], _preview_add[g_idx]))
				v_idx[c] = mapped

			# Clockwise winding matching SandTerrain (+Y normal)
			tris.append(v_idx[0]); tris.append(v_idx[1]); tris.append(v_idx[3])
			tris.append(v_idx[0]); tris.append(v_idx[3]); tris.append(v_idx[2])

	_preview_mesh.clear_surfaces()
	if tris.is_empty():
		_preview_mesh_inst.visible = false
		return

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = tris
	_preview_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_preview_mesh_inst.visible = true


func commit_sculpt_preview(immediate: bool = false) -> Dictionary:
	if _erupt_active:
		_finish_sculpt_eruption()

	var gs: int = grid_size
	if _preview_max_x < _preview_min_x or _preview_max_z < _preview_min_z:
		clear_sculpt_preview()
		return {"ok": false, "cell_count": 0, "peak_add": 0.0}

	var x0: int = clampi(_preview_min_x, 0, gs - 1)
	var x1: int = clampi(_preview_max_x, 0, gs - 1)
	var z0: int = clampi(_preview_min_z, 0, gs - 1)
	var z1: int = clampi(_preview_max_z, 0, gs - 1)

	_erupt_indices.clear()
	_erupt_start_h.clear()
	_erupt_delta_h.clear()
	_erupt_min_x = gs
	_erupt_max_x = -1
	_erupt_min_z = gs
	_erupt_max_z = -1

	var peak_add: float = 0.0
	for z: int in range(z0, z1 + 1):
		var row: int = z * gs
		for x: int in range(x0, x1 + 1):
			var idx: int = row + x
			var add_h: float = _preview_add[idx]
			if add_h <= 0.02:
				continue
			magnetized[idx] = 1.0
			_erupt_indices.append(idx)
			_erupt_start_h.append(heights[idx])
			_erupt_delta_h.append(add_h)
			_erupt_min_x = mini(_erupt_min_x, x)
			_erupt_max_x = maxi(_erupt_max_x, x)
			_erupt_min_z = mini(_erupt_min_z, z)
			_erupt_max_z = maxi(_erupt_max_z, z)
			if add_h > peak_add:
				peak_add = add_h

	var cell_count: int = _erupt_indices.size()
	clear_sculpt_preview()

	if cell_count == 0:
		return {"ok": false, "cell_count": 0, "peak_add": 0.0}

	if immediate:
		_finish_sculpt_eruption()
		_rebuild_mesh_region(_erupt_min_x, _erupt_max_x, _erupt_min_z, _erupt_max_z, true)
		_mark_active_rect(_erupt_min_x - 1, _erupt_max_x + 1, _erupt_min_z - 1, _erupt_max_z + 1)
		has_active_sand = true
		_power_dirty = true
		if power_network_enabled:
			_recompute_power_network()
			_power_dirty = false
	else:
		_erupt_active = true
		_erupt_elapsed = 0.0
		_mark_mesh_dirty_rect(_erupt_min_x, _erupt_max_x, _erupt_min_z, _erupt_max_z)
		_mark_active_rect(_erupt_min_x - 1, _erupt_max_x + 1, _erupt_min_z - 1, _erupt_max_z + 1)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true
		_collision_dirty = true
		_collision_cooldown = 0

	return {"ok": true, "cell_count": cell_count, "peak_add": peak_add}


func _step_sculpt_eruption(delta: float) -> void:
	if not _erupt_active:
		return
	if _erupt_indices.is_empty():
		_erupt_active = false
		return

	_erupt_elapsed = minf(_erupt_elapsed + delta, ERUPT_DURATION)
	var t: float = clampf(_erupt_elapsed / ERUPT_DURATION, 0.0, 1.0)
	var eased: float = 1.0 - pow(1.0 - t, 3.0)
	for k: int in range(_erupt_indices.size()):
		var idx: int = _erupt_indices[k]
		heights[idx] = clampf(_erupt_start_h[k] + _erupt_delta_h[k] * eased, minimum_height, maximum_height)

	_mark_mesh_dirty_rect(_erupt_min_x, _erupt_max_x, _erupt_min_z, _erupt_max_z)
	_mark_active_rect(_erupt_min_x - 1, _erupt_max_x + 1, _erupt_min_z - 1, _erupt_max_z + 1)
	is_dirty = true
	has_active_sand = true
	_collision_dirty = true
	_collision_cooldown = 0

	if t >= 1.0:
		_erupt_active = false
		_erupt_indices.clear()
		_erupt_start_h.clear()
		_erupt_delta_h.clear()


func _finish_sculpt_eruption() -> void:
	for k: int in range(_erupt_indices.size()):
		var idx: int = _erupt_indices[k]
		heights[idx] = clampf(_erupt_start_h[k] + _erupt_delta_h[k], minimum_height, maximum_height)
	_erupt_active = false
	_erupt_elapsed = 0.0
	_erupt_indices.clear()
	_erupt_start_h.clear()
	_erupt_delta_h.clear()


static func smooth_polyline_xz(points: PackedVector3Array, iterations: int = 1) -> PackedVector3Array:
	var smoothed: PackedVector3Array = points.duplicate()
	if points.size() < 3:
		return smoothed
	for iteration: int in range(iterations):
		var next_points: PackedVector3Array = PackedVector3Array()
		next_points.append(smoothed[0])
		for i: int in range(smoothed.size() - 1):
			next_points.append(smoothed[i].lerp(smoothed[i + 1], 0.25))
			next_points.append(smoothed[i].lerp(smoothed[i + 1], 0.75))
		next_points.append(smoothed[-1])
		smoothed = next_points
	return smoothed


func rasterize_vector_ramp(
	point_a: Vector3, point_b: Vector3, target_height: float, half_width: float
) -> Dictionary:
	half_width = maxf(half_width, 0.0)
	var a_xz: Vector2 = _vector_local_xz(point_a)
	var b_xz: Vector2 = _vector_local_xz(point_b)
	var ab: Vector2 = b_xz - a_xz
	var span: float = ab.length()
	var length: float = maxf(span, 0.6)
	var direction: Vector2 = ab / length if span > 0.001 else Vector2.UP
	var perpendicular: Vector2 = Vector2(-direction.y, direction.x)
	var base_y: float = _vector_base_height(point_a)
	var peak_y: float = _vector_top_height(base_y, target_height, 0.45)
	var bounds: Rect2i = _vector_grid_bounds(PackedVector2Array([a_xz, b_xz]), half_width + 1.5)
	var modified: bool = false
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var rel: Vector2 = Vector2(vx, vz) - a_xz
			var u: float = rel.dot(direction)
			if u < 0.0 or u > length + 1.0:
				continue
			var long_val: float
			var crest_start: float = maxf(length - 0.15, length * 0.85)
			var crest_end: float = length + 0.20
			if u < crest_start:
				var t: float = clampf(u / maxf(crest_start, 0.05), 0.0, 1.0)
				long_val = lerpf(t, t * t, 0.32)
			elif u <= crest_end:
				long_val = 1.0
			else:
				long_val = 1.0 - _smoothstep(0.0, 0.80, u - crest_end)
			var v: float = absf(rel.dot(perpendicular))
			var lat_val: float = 1.0 - _smoothstep(half_width * 0.72, half_width + 0.6, v)
			var weight: float = long_val * lat_val
			modified = _raise_vector_cell(z * grid_size + x, base_y, peak_y, weight) or modified
	if modified:
		_commit_vector_region(bounds)
	return {"ok": modified, "peak_y": global_position.y + peak_y, "center": (point_a + point_b) * 0.5}


func rasterize_vector_wall(
	points: PackedVector3Array, wall_height: float, half_thickness: float
) -> Dictionary:
	if points.is_empty():
		return {"ok": false}
	half_thickness = maxf(half_thickness, 0.0)
	var pts_xz: PackedVector2Array = _vector_local_path(points)
	var base_y: float = _vector_base_height(points[0])
	var top_y: float = _vector_top_height(base_y, wall_height, 0.5)
	var bounds: Rect2i = _vector_grid_bounds(pts_xz, half_thickness + 1.2)
	var modified: bool = false
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var distance: float = _dist_point_to_polyline_xz(Vector2(vx, vz), pts_xz)
			var weight: float = 1.0 - _smoothstep(half_thickness * 0.55, half_thickness + 0.55, distance)
			modified = _raise_vector_cell(z * grid_size + x, base_y, top_y, weight) or modified
	if modified:
		_commit_vector_region(bounds)
	return {"ok": modified, "top_y": global_position.y + top_y}


func rasterize_vector_spire(world_pos: Vector3, radius: float, height: float) -> Dictionary:
	radius = maxf(radius, 0.0)
	var local_pos: Vector3 = to_local(world_pos)
	var base_y: float = _vector_base_height(world_pos)
	var top_y: float = _vector_top_height(base_y, height, 0.8)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius + 0.8)
	var modified: bool = false
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var distance: float = Vector2(vx - local_pos.x, vz - local_pos.z).length()
			var weight: float = 1.0 - _smoothstep(radius * 0.42, radius + 0.45, distance)
			modified = _raise_vector_cell(z * grid_size + x, base_y, top_y, weight) or modified
	if modified:
		_commit_vector_region(bounds)
	return {"ok": modified, "top_y": global_position.y + top_y}


func rasterize_vector_trench(points: PackedVector3Array, depth: float, half_width: float) -> Dictionary:
	if points.is_empty():
		return {"ok": false}
	half_width = maxf(half_width, 0.0)
	var pts_xz: PackedVector2Array = _vector_local_path(points)
	var bounds: Rect2i = _vector_grid_bounds(pts_xz, half_width + 1.2)
	var modified: bool = false
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			var distance: float = _dist_point_to_polyline_xz(Vector2(vx, vz), pts_xz)
			var weight: float = 1.0 - _smoothstep(half_width * 0.58, half_width + 0.65, distance)
			if weight <= 0.001:
				continue
			var idx: int = z * grid_size + x
			var target_h: float = clampf(heights[idx] - depth * weight, minimum_height, maximum_height)
			if target_h < heights[idx] - 0.001:
				heights[idx] = target_h
				modified = true
			if weight > 0.12 and magnetized[idx] > 0.0:
				magnetized[idx] = 0.0
				unstable[idx] = 0.0
				modified = true
	if modified:
		_commit_vector_region(bounds)
		var middle: int = points.size() >> 1
		emit_demagnetize_burst(points[middle], half_width + 0.6)
	return {"ok": modified}


func _vector_local_xz(world_pos: Vector3) -> Vector2:
	var local_pos: Vector3 = to_local(world_pos)
	return Vector2(local_pos.x, local_pos.z)


func _vector_local_path(points: PackedVector3Array) -> PackedVector2Array:
	var path: PackedVector2Array = PackedVector2Array()
	for point: Vector3 in smooth_polyline_xz(points, 1):
		var point_xz: Vector2 = _vector_local_xz(point)
		if path.is_empty() or point_xz != path[-1]:
			path.append(point_xz)
	return path


func _dist_point_to_polyline_xz(p: Vector2, pts_xz: PackedVector2Array) -> float:
	if pts_xz.is_empty():
		return INF
	var nearest_squared: float = p.distance_squared_to(pts_xz[0])
	for i: int in range(pts_xz.size() - 1):
		var segment: Vector2 = pts_xz[i + 1] - pts_xz[i]
		var length_squared: float = segment.length_squared()
		if length_squared > 0.0:
			var offset: Vector2 = p - pts_xz[i]
			var t: float = clampf(offset.dot(segment) / length_squared, 0.0, 1.0)
			nearest_squared = minf(nearest_squared, (offset - segment * t).length_squared())
	return sqrt(nearest_squared)


func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	if edge1 <= edge0:
		return 1.0 if x >= edge1 else 0.0
	return float(smoothstep(edge0, edge1, x))


func _vector_base_height(world_pos: Vector3) -> float:
	return clampf(get_height_at_world_pos(world_pos) - global_position.y, minimum_height, maximum_height)


func _vector_top_height(base_y: float, rise: float, minimum_rise: float) -> float:
	return minf(base_y + maxf(rise, minimum_rise), maximum_height)


func _vector_grid_bounds(pts_xz: PackedVector2Array, padding: float) -> Rect2i:
	var lower: Vector2 = pts_xz[0]
	var upper: Vector2 = lower
	for point: Vector2 in pts_xz:
		lower = lower.min(point)
		upper = upper.max(point)
	var min_x: int = clampi(floori((lower.x - padding + _half_span) / CELL_SIZE), 0, grid_size - 1)
	var max_x: int = clampi(ceili((upper.x + padding + _half_span) / CELL_SIZE), 0, grid_size - 1)
	var min_z: int = clampi(floori((lower.y - padding + _half_span) / CELL_SIZE), 0, grid_size - 1)
	var max_z: int = clampi(ceili((upper.y + padding + _half_span) / CELL_SIZE), 0, grid_size - 1)
	return Rect2i(min_x, min_z, max_x - min_x, max_z - min_z)


func _raise_vector_cell(idx: int, base_y: float, top_y: float, weight: float) -> bool:
	if weight <= 0.001:
		return false
	var previous_height: float = heights[idx]
	var candidate: float = clampf(lerpf(base_y, top_y, weight), minimum_height, maximum_height)
	heights[idx] = maxf(previous_height, candidate)
	if weight > 0.08 and magnetized[idx] < 1.0:
		magnetized[idx] = 1.0
		return true
	return heights[idx] > previous_height


func _commit_vector_region(bounds: Rect2i) -> void:
	_rebuild_mesh_region(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y, true)
	_mark_active_rect(bounds.position.x - 1, bounds.end.x + 1, bounds.position.y - 1, bounds.end.y + 1)
	has_active_sand = true
	_power_dirty = true


func update_vector_ramp_preview(
	point_a: Vector3, point_b: Vector3, target_height: float, half_width: float,
	show_height_ruler: bool = false
) -> void:
	clear_vector_preview()
	if _vector_preview_fill_inst == null:
		return
	_set_vector_preview_colors(false)
	var a_xz: Vector2 = _vector_local_xz(point_a)
	var b_xz: Vector2 = _vector_local_xz(point_b)
	if a_xz.distance_squared_to(b_xz) <= 0.000001:
		b_xz = a_xz + Vector2.UP * 0.6
	var direction: Vector2 = (b_xz - a_xz).normalized()
	var side: Vector2 = Vector2(-direction.y, direction.x)
	var width_offset: Vector2 = side * maxf(half_width, 0.01)
	var base_y: float = _vector_base_height(point_a)
	var peak_y: float = _vector_top_height(base_y, target_height, 0.45)
	var lower: PackedVector3Array = PackedVector3Array()
	var upper: PackedVector3Array = PackedVector3Array()
	var centerline: PackedVector3Array = PackedVector3Array()
	for i: int in range(11):
		var t: float = float(i) / 10.0
		var center: Vector2 = a_xz.lerp(b_xz, t)
		var y: float = lerpf(base_y, peak_y, t)
		_append_vector_edge_pair(lower, center, width_offset, base_y)
		_append_vector_edge_pair(upper, center, width_offset, y)
		centerline.append(_vector_vertex(center, y + 0.025))
	_begin_vector_preview_surfaces()
	_append_vector_ribbon(lower, upper, true, true)
	for i: int in range(centerline.size() - 1):
		_append_vector_line(_vector_preview_wire_mesh, centerline[i], centerline[i + 1])
	var arrow_back: Vector3 = centerline[9]
	var arrow_width: float = minf(maxf(half_width, 0.01) * 0.5, a_xz.distance_to(b_xz) * 0.12)
	var arrow_side: Vector3 = Vector3(side.x, 0.0, side.y) * arrow_width
	_append_vector_line(_vector_preview_wire_mesh, centerline[10], arrow_back - arrow_side)
	_append_vector_line(_vector_preview_wire_mesh, centerline[10], arrow_back + arrow_side)
	_end_vector_preview_surfaces()
	if show_height_ruler:
		_draw_vector_ruler(b_xz, base_y, peak_y)


func update_vector_wall_preview(
	points: PackedVector3Array, wall_height: float, half_thickness: float, show_height_ruler: bool = false
) -> void:
	clear_vector_preview()
	if _vector_preview_fill_inst == null or points.is_empty():
		return
	_set_vector_preview_colors(false)
	var path: PackedVector2Array = _vector_local_path(points)
	var end_xz: Vector2 = path[-1]
	if path.size() == 1:
		var end_offset: Vector2 = Vector2(0.0, maxf(half_thickness, 0.05))
		path[0] = end_xz - end_offset
		path.append(end_xz + end_offset)
	var base_y: float = _vector_base_height(points[0])
	var top_y: float = _vector_top_height(base_y, wall_height, 0.5)
	var lower: PackedVector3Array = PackedVector3Array()
	var upper: PackedVector3Array = PackedVector3Array()
	for i: int in range(path.size()):
		var offset: Vector2 = _vector_path_side(path, i) * maxf(half_thickness, 0.01)
		_append_vector_edge_pair(lower, path[i], offset, base_y)
		_append_vector_edge_pair(upper, path[i], offset, top_y)
	_begin_vector_preview_surfaces()
	_append_vector_ribbon(lower, upper, true, false)
	_end_vector_preview_surfaces()
	if show_height_ruler:
		_draw_vector_ruler(end_xz, base_y, top_y)


func update_vector_graded_wall_preview(
	points: PackedVector3Array,
	heights_per_pt: PackedFloat32Array,
	half_thickness: float,
	ruler_index: int = -1
) -> void:
	clear_vector_preview()
	if _vector_preview_fill_inst == null or points.is_empty():
		return
	_set_vector_preview_colors(false)

	var pts_xz: PackedVector2Array = PackedVector2Array()
	var hts: PackedFloat32Array = PackedFloat32Array()
	var base_ys: PackedFloat32Array = PackedFloat32Array()
	var mapped_ruler: int = -1

	for i: int in range(points.size()):
		var pt_xz: Vector2 = _vector_local_xz(points[i])
		var h_val: float = heights_per_pt[i] if i < heights_per_pt.size() else 2.2
		var by: float = _vector_base_height(points[i])
		if pts_xz.is_empty() or pt_xz.distance_to(pts_xz[pts_xz.size() - 1]) >= 0.05:
			if i == ruler_index:
				mapped_ruler = pts_xz.size()
			pts_xz.append(pt_xz)
			hts.append(h_val)
			base_ys.append(by)
		elif i == ruler_index:
			mapped_ruler = pts_xz.size() - 1

	if pts_xz.size() == 1:
		var c: Vector2 = pts_xz[0]
		var stub: Vector2 = Vector2(0.0, maxf(half_thickness, 0.05))
		pts_xz[0] = c - stub
		pts_xz.append(c + stub)
		hts.append(hts[0])
		base_ys.append(base_ys[0])

	var lower: PackedVector3Array = PackedVector3Array()
	var upper: PackedVector3Array = PackedVector3Array()
	var top_ys: PackedFloat32Array = PackedFloat32Array()
	for i: int in range(pts_xz.size()):
		var offset: Vector2 = _vector_path_side(pts_xz, i) * maxf(half_thickness, 0.01)
		var by: float = base_ys[i]
		var ty: float = _vector_top_height(by, hts[i], 0.22)
		top_ys.append(ty)
		_append_vector_edge_pair(lower, pts_xz[i], offset, by)
		_append_vector_edge_pair(upper, pts_xz[i], offset, ty)

	_begin_vector_preview_surfaces()
	_append_vector_ribbon(lower, upper, true, true)
	_end_vector_preview_surfaces()

	if mapped_ruler >= 0 and mapped_ruler < pts_xz.size():
		_draw_vector_ruler(pts_xz[mapped_ruler], base_ys[mapped_ruler], top_ys[mapped_ruler])


func update_vector_spire_preview(
	world_pos: Vector3, radius: float, height: float, show_height_ruler: bool = false
) -> void:
	clear_vector_preview()
	if _vector_preview_fill_inst == null:
		return
	_set_vector_preview_colors(false)
	radius = maxf(radius, 0.01)
	var center: Vector2 = _vector_local_xz(world_pos)
	var base_y: float = _vector_base_height(world_pos)
	var top_y: float = _vector_top_height(base_y, height, 0.8)
	_begin_vector_preview_surfaces()
	_append_vector_frustum(center, base_y, top_y, radius, radius * 0.45, true)
	_end_vector_preview_surfaces()
	if show_height_ruler:
		_draw_vector_ruler(center, base_y, top_y)


func update_vector_trench_preview(points: PackedVector3Array, depth: float, half_width: float) -> void:
	clear_vector_preview()
	if _vector_preview_fill_inst == null or points.is_empty():
		return
	_set_vector_preview_colors(true)
	var path: PackedVector2Array = _vector_local_path(points)
	depth = maxf(depth, 0.0)
	half_width = maxf(half_width, 0.01)
	var ground_y: float = _vector_base_height(points[0])
	_begin_vector_preview_surfaces()
	if path.size() == 1:
		var floor_y: float = maxf(ground_y - depth, minimum_height)
		_append_vector_frustum(path[0], floor_y, ground_y + 0.025, half_width, half_width, false)
	else:
		var upper: PackedVector3Array = PackedVector3Array()
		for i: int in range(path.size()):
			var offset: Vector2 = _vector_path_side(path, i) * half_width
			var left: Vector2 = path[i] - offset
			var right: Vector2 = path[i] + offset
			var left_ground: float = _vector_base_height(to_global(_vector_vertex(left, 0.0)))
			var right_ground: float = _vector_base_height(to_global(_vector_vertex(right, 0.0)))
			ground_y = minf(ground_y, minf(left_ground, right_ground))
			upper.append(_vector_vertex(left, left_ground + 0.025))
			upper.append(_vector_vertex(right, right_ground + 0.025))
		var floor_y: float = maxf(ground_y - depth, minimum_height)
		var lower: PackedVector3Array = PackedVector3Array()
		for rim: Vector3 in upper:
			lower.append(Vector3(rim.x, floor_y, rim.z))
		_append_vector_ribbon(lower, upper, false, false)
	_end_vector_preview_surfaces()


func _create_vector_preview_instance(
	node_name: String, preview_mesh: ImmediateMesh, preview_material: StandardMaterial3D
) -> MeshInstance3D:
	preview_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	preview_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	preview_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = preview_mesh
	instance.material_override = preview_material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visible = false
	add_child(instance)
	return instance


func _set_vector_preview_colors(is_trench: bool) -> void:
	if is_trench:
		_vector_preview_fill_mat.albedo_color = Color(1.0, 0.44, 0.22, 0.32)
		_vector_preview_wire_mat.albedo_color = Color(1.0, 0.58, 0.28, 0.96)
	else:
		_vector_preview_fill_mat.albedo_color = Color(0.22, 0.92, 1.0, 0.28)
		_vector_preview_wire_mat.albedo_color = Color(0.45, 0.98, 1.0, 0.96)


func _begin_vector_preview_surfaces() -> void:
	_vector_preview_fill_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_vector_preview_wire_mesh.surface_begin(Mesh.PRIMITIVE_LINES)


func _end_vector_preview_surfaces() -> void:
	_vector_preview_fill_mesh.surface_end()
	_vector_preview_wire_mesh.surface_end()
	_vector_preview_fill_inst.visible = true
	_vector_preview_wire_inst.visible = true


func _vector_vertex(point_xz: Vector2, y: float) -> Vector3:
	return Vector3(point_xz.x, y, point_xz.y)


func _append_vector_edge_pair(
	edge: PackedVector3Array, center: Vector2, offset: Vector2, y: float
) -> void:
	edge.append(_vector_vertex(center - offset, y))
	edge.append(_vector_vertex(center + offset, y))


func _vector_path_side(path: PackedVector2Array, index: int) -> Vector2:
	var before: int = maxi(index - 1, 0)
	var after: int = mini(index + 1, path.size() - 1)
	var incoming: Vector2 = (path[index] - path[before]).normalized()
	var outgoing: Vector2 = (path[after] - path[index]).normalized()
	if index == path.size() - 1:
		outgoing = incoming
	var outgoing_side: Vector2 = Vector2(-outgoing.y, outgoing.x)
	var tangent: Vector2 = incoming + outgoing
	if tangent.length_squared() <= 0.000001:
		return outgoing_side
	var miter: Vector2 = Vector2(-tangent.y, tangent.x).normalized()
	return miter / maxf(miter.dot(outgoing_side), 0.5)


func _append_vector_line(line_mesh: ImmediateMesh, a: Vector3, b: Vector3) -> void:
	line_mesh.surface_add_vertex(a)
	line_mesh.surface_add_vertex(b)


func _append_vector_triangle(a: Vector3, b: Vector3, c: Vector3) -> void:
	_vector_preview_fill_mesh.surface_add_vertex(a)
	_vector_preview_fill_mesh.surface_add_vertex(b)
	_vector_preview_fill_mesh.surface_add_vertex(c)


func _append_vector_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_append_vector_triangle(a, b, c)
	_append_vector_triangle(a, c, d)


func _append_vector_ribbon(
	lower: PackedVector3Array, upper: PackedVector3Array, raised: bool, cross_ribs: bool
) -> void:
	var deck: PackedVector3Array = upper if raised else lower
	var last: int = lower.size() - 2
	var base_wire_lift: Vector3 = Vector3(0.0, 0.02, 0.0) if raised else Vector3.ZERO
	for left: int in range(0, last, 2):
		var right: int = left + 1
		_append_vector_quad(lower[left], lower[left + 2], upper[left + 2], upper[left])
		_append_vector_quad(lower[right], upper[right], upper[right + 2], lower[right + 2])
		_append_vector_quad(deck[left], deck[right], deck[right + 2], deck[left + 2])
		for edge: int in range(left, right + 1):
			_append_vector_line(_vector_preview_wire_mesh, lower[edge] + base_wire_lift, lower[edge + 2] + base_wire_lift)
			_append_vector_line(_vector_preview_wire_mesh, upper[edge], upper[edge + 2])
	for left: int in range(0, last + 1, 2):
		var right: int = left + 1
		if left == 0 or left == last:
			if raised:
				_append_vector_quad(lower[left], lower[right], upper[right], upper[left])
			_append_vector_line(_vector_preview_wire_mesh, lower[left] + base_wire_lift, lower[right] + base_wire_lift)
			_append_vector_line(_vector_preview_wire_mesh, lower[left], upper[left])
			_append_vector_line(_vector_preview_wire_mesh, lower[right], upper[right])
		elif not cross_ribs:
			continue
		_append_vector_line(_vector_preview_wire_mesh, upper[left], upper[right])


func _append_vector_frustum(
	center: Vector2, low_y: float, high_y: float, low_radius: float, high_radius: float,
	cap_top: bool
) -> void:
	var cap_center: Vector3 = _vector_vertex(center, high_y if cap_top else low_y)
	for i: int in range(16):
		var angle: float = TAU * float(i) / 16.0
		var next_angle: float = TAU * float(i + 1) / 16.0
		var radial: Vector2 = Vector2(cos(angle), sin(angle))
		var next_radial: Vector2 = Vector2(cos(next_angle), sin(next_angle))
		var low: Vector3 = _vector_vertex(center + radial * low_radius, low_y)
		var low_next: Vector3 = _vector_vertex(center + next_radial * low_radius, low_y)
		var high: Vector3 = _vector_vertex(center + radial * high_radius, high_y)
		var high_next: Vector3 = _vector_vertex(center + next_radial * high_radius, high_y)
		_append_vector_quad(low, low_next, high_next, high)
		if cap_top:
			_append_vector_triangle(cap_center, high, high_next)
		else:
			_append_vector_triangle(cap_center, low_next, low)
		var rim_offset: Vector3 = Vector3(0.0, 0.02, 0.0) if cap_top else Vector3.ZERO
		_append_vector_line(_vector_preview_wire_mesh, low + rim_offset, low_next + rim_offset)
		_append_vector_line(_vector_preview_wire_mesh, high, high_next)
		if i % 4 == 0:
			_append_vector_line(_vector_preview_wire_mesh, low, high)


func _draw_vector_ruler(center: Vector2, base_y: float, top_y: float) -> void:
	_vector_ruler_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	_append_vector_line(_vector_ruler_mesh, _vector_vertex(center, base_y), _vector_vertex(center, top_y))
	for meter: int in range(floori(top_y - base_y) + 1):
		var tick: Vector3 = _vector_vertex(center, base_y + float(meter))
		var tick_offset: Vector3 = Vector3(0.13, 0.0, 0.0)
		_append_vector_line(_vector_ruler_mesh, tick - tick_offset, tick + tick_offset)
	for i: int in range(16):
		var angle: float = TAU * float(i) / 16.0
		var next_angle: float = TAU * float(i + 1) / 16.0
		var a: Vector2 = center + Vector2(cos(angle), sin(angle)) * 0.45
		var b: Vector2 = center + Vector2(cos(next_angle), sin(next_angle)) * 0.45
		_append_vector_line(_vector_ruler_mesh, _vector_vertex(a, top_y), _vector_vertex(b, top_y))
	_vector_ruler_mesh.surface_end()
	_vector_ruler_inst.visible = true


func get_construct_count() -> int:
	if _constructs_root == null:
		return 0
	var count: int = 0
	for child: Node in _constructs_root.get_children():
		if child is MagnetConstruct and not (child as MagnetConstruct).is_dissolved and not child.is_queued_for_deletion():
			count += 1
	return count


func _enforce_construct_budget() -> void:
	if _constructs_root == null:
		return
	while get_construct_count() >= MAX_CONSTRUCTS:
		var recycled: bool = false
		for child: Node in _constructs_root.get_children():
			if child is MagnetConstruct and not (child as MagnetConstruct).is_dissolved and not child.is_queued_for_deletion():
				if (child as MagnetConstruct).dissolve_to_sand():
					recycled = true
					break
		if not recycled:
			break


func spawn_wall_construct(wall_height: float, half_thickness: float) -> MagnetConstruct:
	_enforce_construct_budget()
	var c: MagnetConstruct = MagnetConstruct.new()
	if _constructs_root != null:
		_constructs_root.add_child(c)
	else:
		add_child(c)
	c.setup_wall(self, wall_height, half_thickness)
	return c


func spawn_polyline_construct(
	points: PackedVector3Array,
	heights_per_pt: PackedFloat32Array,
	half_thickness: float,
	immediate: bool = false
) -> MagnetConstruct:
	_enforce_construct_budget()
	var c: MagnetConstruct = MagnetConstruct.new()
	if _constructs_root != null:
		_constructs_root.add_child(c)
	else:
		add_child(c)
	c.setup_wall_polyline(self, points, heights_per_pt, half_thickness, immediate)
	return c


func spawn_ramp_construct(
	point_a: Vector3, point_b: Vector3, ramp_height: float, half_width: float, immediate: bool = false
) -> MagnetConstruct:
	_enforce_construct_budget()
	var c: MagnetConstruct = MagnetConstruct.new()
	if _constructs_root != null:
		_constructs_root.add_child(c)
	else:
		add_child(c)
	c.setup_ramp(self, point_a, point_b, ramp_height, half_width, immediate)
	return c


func register_construct_footprint_segment(
	p0_world: Vector3, p1_world: Vector3, half_width: float, out_cells: PackedInt32Array
) -> void:
	var pts_xz: PackedVector2Array = PackedVector2Array([_vector_local_xz(p0_world), _vector_local_xz(p1_world)])
	_register_construct_footprint_pts(pts_xz, half_width, out_cells)


func register_construct_footprint_ramp(
	point_a_world: Vector3, point_b_world: Vector3, half_width: float, out_cells: PackedInt32Array
) -> void:
	var pts_xz: PackedVector2Array = PackedVector2Array([_vector_local_xz(point_a_world), _vector_local_xz(point_b_world)])
	_register_construct_footprint_pts(pts_xz, half_width, out_cells)


func _register_construct_footprint_pts(
	pts_xz: PackedVector2Array, half_width: float, out_cells: PackedInt32Array
) -> void:
	var bounds: Rect2i = _vector_grid_bounds(pts_xz, half_width + 0.4)
	var existing: Dictionary = {}
	for idx: int in out_cells:
		existing[idx] = true

	var changed: bool = false
	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * CELL_SIZE - _half_span
		var row: int = z * grid_size
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * CELL_SIZE - _half_span
			if _dist_point_to_polyline_xz(Vector2(vx, vz), pts_xz) <= half_width:
				var idx: int = row + x
				if not existing.has(idx):
					existing[idx] = true
					out_cells.append(idx)
					_construct_footprint_counts[idx] = mini(_construct_footprint_counts[idx] + 1, 250)
					if magnetized[idx] < 1.0:
						magnetized[idx] = 1.0
						changed = true

	if changed:
		_mark_mesh_dirty_rect(bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y)
		is_dirty = true
		_power_dirty = true


func unregister_construct_footprint(cells: PackedInt32Array) -> void:
	if cells.is_empty():
		return
	var gs: int = grid_size
	var min_x: int = gs
	var max_x: int = -1
	var min_z: int = gs
	var max_z: int = -1
	var changed: bool = false

	for idx: int in cells:
		if idx < 0 or idx >= _vertex_count:
			continue
		if _construct_footprint_counts[idx] > 0:
			_construct_footprint_counts[idx] -= 1
		if _construct_footprint_counts[idx] == 0 and magnetized[idx] > 0.0:
			magnetized[idx] = 0.0
			unstable[idx] = 0.0
			changed = true
			var x: int = idx % gs
			var z: int = idx / gs
			min_x = mini(min_x, x); max_x = maxi(max_x, x)
			min_z = mini(min_z, z); max_z = maxi(max_z, z)

	if changed and max_x >= min_x:
		_mark_mesh_dirty_rect(min_x, max_x, min_z, max_z)
		_mark_active_rect(min_x - 1, max_x + 1, min_z - 1, max_z + 1)
		is_dirty = true
		has_active_sand = true
		_power_dirty = true


func _collect_magnetized_cluster(world_pos: Vector3, max_cluster_radius: float) -> Dictionary:
	var local_pos: Vector3 = to_local(world_pos)
	var gx: int = clampi(int(round((local_pos.x + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var gz: int = clampi(int(round((local_pos.z + _half_span) / CELL_SIZE)), 0, grid_size - 1)
	var gs: int = grid_size

	var seed_idx: int = -1
	var best_seed_d2: float = 1e9
	var seed_rad_cells: int = 4
	for dz: int in range(-seed_rad_cells, seed_rad_cells + 1):
		var nz: int = gz + dz
		if nz < 0 or nz >= gs:
			continue
		for dx: int in range(-seed_rad_cells, seed_rad_cells + 1):
			var nx: int = gx + dx
			if nx < 0 or nx >= gs:
				continue
			var idx: int = nz * gs + nx
			if magnetized[idx] >= 0.5 and heights[idx] > 0.08:
				var d2: float = float(dx * dx + dz * dz)
				if d2 < best_seed_d2:
					best_seed_d2 = d2
					seed_idx = idx

	if seed_idx == -1:
		return {"ok": false}

	_sever_mask.fill(0)
	var r_sq: float = max_cluster_radius * max_cluster_radius
	var q_head: int = 0
	var q_tail: int = 0
	_sever_mask[seed_idx] = 1
	_bfs_queue[q_tail] = seed_idx
	q_tail += 1

	var min_x: int = gs
	var max_x: int = -1
	var min_z: int = gs
	var max_z: int = -1
	var peak_h: float = 0.0
	var weighted_pos: Vector3 = Vector3.ZERO
	var total_w: float = 0.0
	var cell_count: int = 0

	while q_head < q_tail:
		var idx: int = _bfs_queue[q_head]
		q_head += 1

		var x: int = idx % gs
		var z: int = idx / gs
		var h: float = heights[idx]
		var vx: float = float(x) * CELL_SIZE - _half_span
		var vz: float = float(z) * CELL_SIZE - _half_span

		if x < min_x: min_x = x
		if x > max_x: max_x = x
		if z < min_z: min_z = z
		if z > max_z: max_z = z
		if h > peak_h: peak_h = h

		var w: float = maxf(h, 0.05)
		weighted_pos += Vector3(vx, h, vz) * w
		total_w += w
		cell_count += 1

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
			if _sever_mask[n_idx] == 1 or magnetized[n_idx] < 0.5:
				continue
			var nvx: float = float(nx) * CELL_SIZE - _half_span
			var nvz: float = float(nz) * CELL_SIZE - _half_span
			var ddx: float = nvx - local_pos.x
			var ddz: float = nvz - local_pos.z
			if ddx * ddx + ddz * ddz <= r_sq:
				_sever_mask[n_idx] = 1
				_bfs_queue[q_tail] = n_idx
				q_tail += 1

	if cell_count == 0:
		return {"ok": false}

	var center_local: Vector3 = weighted_pos / maxf(total_w, 0.001)
	var radius: float = maxf(sqrt(float(cell_count) * CELL_SIZE * CELL_SIZE / PI), 0.85)
	return {
		"ok": true,
		"min_x": min_x,
		"max_x": max_x,
		"min_z": min_z,
		"max_z": max_z,
		"peak_h": peak_h,
		"center_local": center_local,
		"radius": radius,
		"cell_count": cell_count,
	}


func preview_sever_bounds(world_pos: Vector3, cut_y: float, max_cluster_radius: float = 10.0) -> Dictionary:
	var cluster: Dictionary = _collect_magnetized_cluster(world_pos, max_cluster_radius)
	if not cluster.get("ok", false):
		return {"ok": false}
	var peak_h: float = float(cluster.get("peak_h", 0.0))
	if peak_h < 0.45:
		return {"ok": false}
	var eff_cut_y: float = clampf(cut_y, 0.0, peak_h - 0.35)
	var max_absorbed: float = 0.0
	for z: int in range(int(cluster["min_z"]), int(cluster["max_z"]) + 1):
		for x: int in range(int(cluster["min_x"]), int(cluster["max_x"]) + 1):
			var idx: int = z * grid_size + x
			if _sever_mask[idx] > 0 and heights[idx] > eff_cut_y + 0.04:
				max_absorbed = maxf(max_absorbed, absorbed_energy[idx])
	return {
		"ok": true,
		"center": to_global(cluster.get("center_local", Vector3.ZERO)),
		"cut_y": eff_cut_y,
		"radius": float(cluster.get("radius", 1.0)),
		"peak_h": peak_h,
		"has_absorbed_energy": max_absorbed >= 0.18,
		"max_absorbed_energy": max_absorbed,
	}


func sever_magnetized_cluster(
	world_pos: Vector3,
	cut_y: float,
	push_dir: Vector3 = Vector3.ZERO,
	max_cluster_radius: float = 10.0
) -> Dictionary:
	if _lift_active:
		end_magnetic_lift()

	var cluster: Dictionary = _collect_magnetized_cluster(world_pos, max_cluster_radius)
	if not cluster.get("ok", false):
		return {"ok": false}

	var peak_h: float = float(cluster.get("peak_h", 0.0))
	if peak_h < 0.45:
		return {"ok": false}

	var eff_cut_y: float = clampf(cut_y, 0.0, peak_h - 0.35)
	var gs: int = grid_size
	var local_pos: Vector3 = to_local(world_pos)
	var b_min_x: int = int(cluster["min_x"])
	var b_max_x: int = int(cluster["max_x"])
	var b_min_z: int = int(cluster["min_z"])
	var b_max_z: int = int(cluster["max_z"])

	# Filter _sever_mask to connected component above eff_cut_y nearest to aim point (or highest peak)
	var cut_seed_idx: int = -1
	var best_cut_d2: float = 1e9
	var highest_idx: int = -1
	var highest_h: float = -1.0
	for z: int in range(b_min_z, b_max_z + 1):
		var row: int = z * gs
		var vz: float = float(z) * CELL_SIZE - _half_span
		var dz: float = vz - local_pos.z
		for x: int in range(b_min_x, b_max_x + 1):
			var idx: int = row + x
			if _sever_mask[idx] == 0:
				continue
			var h: float = heights[idx]
			if h <= eff_cut_y + 0.04:
				_sever_mask[idx] = 0
				continue
			var vx: float = float(x) * CELL_SIZE - _half_span
			var dx: float = vx - local_pos.x
			var d2: float = dx * dx + dz * dz
			if d2 < best_cut_d2:
				best_cut_d2 = d2
				cut_seed_idx = idx
			if h > highest_h:
				highest_h = h
				highest_idx = idx

	if cut_seed_idx == -1:
		cut_seed_idx = highest_idx
	if cut_seed_idx == -1:
		return {"ok": false}

	# Extract single 8-connected component from candidate cells
	var q_head: int = 0
	var q_tail: int = 0
	_sever_mask[cut_seed_idx] = 2
	_bfs_queue[q_tail] = cut_seed_idx
	q_tail += 1

	var cell_count: int = 0
	var vol_m3: float = 0.0
	var com_accum: Vector3 = Vector3.ZERO
	var c_min_x: int = gs
	var c_max_x: int = -1
	var c_min_z: int = gs
	var c_max_z: int = -1
	var any_powered: bool = false
	var max_dh: float = 0.0
	var cell_area: float = CELL_SIZE * CELL_SIZE
	var max_absorbed: float = 0.0
	var absorbed_sum: float = 0.0
	var any_unstable: bool = false

	while q_head < q_tail:
		var idx: int = _bfs_queue[q_head]
		q_head += 1

		var x: int = idx % gs
		var z: int = idx / gs
		var dh: float = heights[idx] - eff_cut_y
		var cell_vol: float = dh * cell_area
		var vx: float = float(x) * CELL_SIZE - _half_span
		var vz: float = float(z) * CELL_SIZE - _half_span

		cell_count += 1
		max_absorbed = maxf(max_absorbed, absorbed_energy[idx])
		absorbed_sum += absorbed_energy[idx]
		if unstable[idx] >= 0.5:
			any_unstable = true
		vol_m3 += cell_vol
		com_accum += Vector3(vx, eff_cut_y + 0.5 * dh, vz) * cell_vol
		if x < c_min_x: c_min_x = x
		if x > c_max_x: c_max_x = x
		if z < c_min_z: c_min_z = z
		if z > c_max_z: c_max_z = z
		if dh > max_dh: max_dh = dh
		if powered[idx] > 0:
			any_powered = true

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
			if _sever_mask[n_idx] == 1:
				_sever_mask[n_idx] = 2
				_bfs_queue[q_tail] = n_idx
				q_tail += 1

	for z: int in range(b_min_z, b_max_z + 1):
		var row: int = z * gs
		for x: int in range(b_min_x, b_max_x + 1):
			var idx: int = row + x
			_sever_mask[idx] = 1 if _sever_mask[idx] == 2 else 0

	if cell_count < 4 or vol_m3 < 0.12 or max_dh < 0.25:
		return {"ok": false}

	var com_local: Vector3 = com_accum / maxf(vol_m3, 0.0001)
	var base_radius: float = maxf(sqrt(float(cell_count) * cell_area / PI), 0.7)

	# Build watertight ArrayMesh + ConvexPolygonShape3D points in chunk-local space
	var sx0: int = maxi(c_min_x - 1, 0)
	var sx1: int = mini(c_max_x + 1, gs - 1)
	var sz0: int = maxi(c_min_z - 1, 0)
	var sz1: int = mini(c_max_z + 1, gs - 1)
	var sw: int = sx1 - sx0 + 1
	var sh: int = sz1 - sz0 + 1
	if sw < 2 or sh < 2:
		return {"ok": false}

	var top_heights: PackedFloat32Array = PackedFloat32Array()
	top_heights.resize(sw * sh)
	var mask_sub: PackedByteArray = PackedByteArray()
	mask_sub.resize(sw * sh)
	for lz: int in range(sh):
		var gz_i: int = sz0 + lz
		for lx: int in range(sw):
			var gx_i: int = sx0 + lx
			var g_idx: int = gz_i * gs + gx_i
			var s_idx: int = lz * sw + lx
			var m_flag: int = _sever_mask[g_idx]
			mask_sub[s_idx] = m_flag
			top_heights[s_idx] = heights[g_idx] if m_flag == 1 else eff_cut_y

	var qw: int = sw - 1
	var qh: int = sh - 1
	var active_quads: PackedByteArray = PackedByteArray()
	active_quads.resize(qw * qh)
	active_quads.fill(0)
	var any_quad_active: bool = false
	for qz: int in range(qh):
		for qx: int in range(qw):
			var v00: int = qz * sw + qx
			var v10: int = v00 + 1
			var v01: int = v00 + sw
			var v11: int = v01 + 1
			if mask_sub[v00] == 1 or mask_sub[v10] == 1 or mask_sub[v01] == 1 or mask_sub[v11] == 1:
				active_quads[qz * qw + qx] = 1
				any_quad_active = true

	if not any_quad_active:
		return {"ok": false}

	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	var tris: PackedInt32Array = PackedInt32Array()

	var bot_y_local: float = eff_cut_y - com_local.y
	var two_cell: float = CELL_SIZE * 2.0
	var powered_f: float = 1.0 if any_powered else 0.0

	# Top surface grid vertices [0 .. sw*sh - 1]
	for lz: int in range(sh):
		var gz_i: int = sz0 + lz
		var vz: float = float(gz_i) * CELL_SIZE - _half_span - com_local.z
		var lzm: int = maxi(lz - 1, 0)
		var lzp: int = mini(lz + 1, sh - 1)
		for lx: int in range(sw):
			var gx_i: int = sx0 + lx
			var vx: float = float(gx_i) * CELL_SIZE - _half_span - com_local.x
			var lxm: int = maxi(lx - 1, 0)
			var lxp: int = mini(lx + 1, sw - 1)
			var s_idx: int = lz * sw + lx
			var th: float = top_heights[s_idx]
			verts.append(Vector3(vx, th - com_local.y, vz))

			var h_l: float = top_heights[lz * sw + lxm]
			var h_r: float = top_heights[lz * sw + lxp]
			var h_d: float = top_heights[lzm * sw + lx]
			var h_u: float = top_heights[lzp * sw + lx]
			var n: Vector3 = Vector3(h_l - h_r, two_cell, h_d - h_u).normalized()
			norms.append(n)

			var edge: float = 1.0 if mask_sub[s_idx] == 0 else clampf((1.0 - n.y) * 0.85, 0.0, 0.65)
			var slope_shade: float = clampf(0.45 + n.y * 0.55, 0.25, 1.0)
			cols.append(Color(1.0, edge, slope_shade, powered_f))
			uvs.append(Vector2(float(lx) / float(qw), float(lz) / float(qh)))

	# Bottom cap grid vertices [sw*sh .. 2*sw*sh - 1]
	var bot_base_idx: int = sw * sh
	var cut_color: Color = Color(1.0, 0.92, 0.45, powered_f)
	for lz: int in range(sh):
		var gz_i: int = sz0 + lz
		var vz: float = float(gz_i) * CELL_SIZE - _half_span - com_local.z
		for lx: int in range(sw):
			var gx_i: int = sx0 + lx
			var vx: float = float(gx_i) * CELL_SIZE - _half_span - com_local.x
			verts.append(Vector3(vx, bot_y_local, vz))
			norms.append(Vector3.DOWN)
			cols.append(cut_color)
			uvs.append(Vector2(float(lx) / float(qw), float(lz) / float(qh)))

	# Emit Top & Bottom triangles for active quads
	for qz: int in range(qh):
		for qx: int in range(qw):
			if active_quads[qz * qw + qx] == 0:
				continue
			var i00: int = qz * sw + qx
			var i10: int = i00 + 1
			var i01: int = i00 + sw
			var i11: int = i01 + 1

			tris.append(i00); tris.append(i10); tris.append(i11)
			tris.append(i00); tris.append(i11); tris.append(i01)

			var b00: int = bot_base_idx + i00
			var b10: int = bot_base_idx + i10
			var b01: int = bot_base_idx + i01
			var b11: int = bot_base_idx + i11

			tris.append(b00); tris.append(b11); tris.append(b10)
			tris.append(b00); tris.append(b01); tris.append(b11)

	# Emit perimeter vertical skirts where an active quad borders an inactive quad (e.g. map edge)
	for qz: int in range(qh):
		for qx: int in range(qw):
			if active_quads[qz * qw + qx] == 0:
				continue
			var i00: int = qz * sw + qx
			var i10: int = i00 + 1
			var i01: int = i00 + sw
			var i11: int = i01 + 1

			# -Z border
			if (qz == 0 or active_quads[(qz - 1) * qw + qx] == 0) and (top_heights[i00] > eff_cut_y + 0.005 or top_heights[i10] > eff_cut_y + 0.005):
				_append_skirt_quad(verts, norms, cols, uvs, tris, verts[i00], verts[bot_base_idx + i00], verts[bot_base_idx + i10], verts[i10], Vector3.FORWARD, cut_color)
			# +Z border
			if (qz == qh - 1 or active_quads[(qz + 1) * qw + qx] == 0) and (top_heights[i01] > eff_cut_y + 0.005 or top_heights[i11] > eff_cut_y + 0.005):
				_append_skirt_quad(verts, norms, cols, uvs, tris, verts[i11], verts[bot_base_idx + i11], verts[bot_base_idx + i01], verts[i01], Vector3.BACK, cut_color)
			# -X border
			if (qx == 0 or active_quads[qz * qw + (qx - 1)] == 0) and (top_heights[i00] > eff_cut_y + 0.005 or top_heights[i01] > eff_cut_y + 0.005):
				_append_skirt_quad(verts, norms, cols, uvs, tris, verts[i01], verts[bot_base_idx + i01], verts[bot_base_idx + i00], verts[i00], Vector3.LEFT, cut_color)
			# +X border
			if (qx == qw - 1 or active_quads[qz * qw + (qx + 1)] == 0) and (top_heights[i10] > eff_cut_y + 0.005 or top_heights[i11] > eff_cut_y + 0.005):
				_append_skirt_quad(verts, norms, cols, uvs, tris, verts[i10], verts[bot_base_idx + i10], verts[bot_base_idx + i11], verts[i11], Vector3.RIGHT, cut_color)

	var chunk_arrays: Array = []
	chunk_arrays.resize(Mesh.ARRAY_MAX)
	var chunk_absorbed: float = 0.0
	if max_absorbed >= 0.18:
		chunk_absorbed = clampf(maxf(max_absorbed, absorbed_sum / maxf(float(cell_count) * 0.25, 1.0)), 0.35, 1.0)
	var uv2s: PackedVector2Array = PackedVector2Array()
	uv2s.resize(verts.size())
	uv2s.fill(Vector2(chunk_absorbed, 0.0))
	chunk_arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	chunk_arrays[Mesh.ARRAY_VERTEX] = verts
	chunk_arrays[Mesh.ARRAY_NORMAL] = norms
	chunk_arrays[Mesh.ARRAY_COLOR] = cols
	chunk_arrays[Mesh.ARRAY_TEX_UV] = uvs
	chunk_arrays[Mesh.ARRAY_INDEX] = tris

	var chunk_mesh: ArrayMesh = ArrayMesh.new()
	chunk_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, chunk_arrays)

	# Collect non-degenerate 3D convex hull points
	var raw_hull: PackedVector3Array = PackedVector3Array()
	var apex_pt: Vector3 = Vector3.ZERO
	var apex_y: float = -1e9
	for qz: int in range(qh):
		for qx: int in range(qw):
			if active_quads[qz * qw + qx] == 0:
				continue
			var q_corners: Array[int] = [qz * sw + qx, qz * sw + qx + 1, (qz + 1) * sw + qx, (qz + 1) * sw + qx + 1]
			for ci: int in q_corners:
				var top_pt: Vector3 = verts[ci]
				raw_hull.append(top_pt)
				raw_hull.append(verts[bot_base_idx + ci])
				if top_pt.y > apex_y:
					apex_y = top_pt.y
					apex_pt = top_pt

	var hull_points: PackedVector3Array = PackedVector3Array()
	if raw_hull.size() > 140:
		var step: int = maxi(raw_hull.size() / 120, 2)
		for hi: int in range(0, raw_hull.size(), step):
			hull_points.append(raw_hull[hi])
		hull_points.append(apex_pt)
	else:
		hull_points = raw_hull

	# Deduct severed mass from heightfield & sync collision BEFORE spawning RigidBody3D
	for z: int in range(c_min_z, c_max_z + 1):
		var row: int = z * gs
		for x: int in range(c_min_x, c_max_x + 1):
			var idx: int = row + x
			if _sever_mask[idx] == 1:
				unstable[idx] = 0.0
				absorbed_energy[idx] = 0.0
				if eff_cut_y <= 0.12:
					heights[idx] = 0.0
					magnetized[idx] = 0.0
				else:
					heights[idx] = eff_cut_y
					magnetized[idx] = 1.0

	_rebuild_mesh_region(sx0, sx1, sz0, sz1, true)
	_mark_active_rect(sx0 - 1, sx1 + 1, sz0 - 1, sz1 + 1)
	has_active_sand = true
	_power_dirty = true

	if _chunks_root != null:
		while get_detached_chunk_count() >= MAX_DETACHED_CHUNKS:
			var recycled: bool = false
			for child: Node in _chunks_root.get_children():
				if child is MagnetSandChunk and not child.is_queued_for_deletion():
					if (child as MagnetSandChunk).dissolve_to_sand():
						recycled = true
						break
			if not recycled:
				break

	var chunk: MagnetSandChunk = MagnetSandChunk.new()
	chunk.setup(self, chunk_mesh, hull_points, vol_m3, base_radius, maxf(com_local.y - eff_cut_y, 0.25), any_powered, chunk_absorbed, any_unstable and magnet_hazard_mode)
	if _chunks_root != null:
		_chunks_root.add_child(chunk)
	else:
		add_child(chunk)
	chunk.global_position = to_global(com_local) + Vector3(0.0, 0.08, 0.0)

	var horiz_push: Vector3 = Vector3(push_dir.x, 0.0, push_dir.z)
	if horiz_push.length_squared() < 0.01:
		horiz_push = Vector3(0.0, 0.0, -1.0)
	else:
		horiz_push = horiz_push.normalized()
	chunk.linear_velocity = horiz_push * 2.2 + Vector3(0.0, 1.35, 0.0)
	var spin_axis: Vector3 = Vector3.UP.cross(horiz_push)
	if spin_axis.length_squared() > 0.001:
		chunk.angular_velocity = spin_axis.normalized() * 1.65

	emit_demagnetize_burst(to_global(Vector3(com_local.x, eff_cut_y, com_local.z)), clampf(base_radius, 0.8, 3.0))

	return {
		"ok": true,
		"chunk": chunk,
		"absorbed_charge": chunk_absorbed,
		"unstable": any_unstable,
		"volume": vol_m3,
		"cut_y": eff_cut_y,
	}


func _append_skirt_quad(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	uvs: PackedVector2Array,
	tris: PackedInt32Array,
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	p3: Vector3,
	n: Vector3,
	col: Color
) -> void:
	var base: int = verts.size()
	verts.append(p0); verts.append(p1); verts.append(p2); verts.append(p3)
	norms.append(n); norms.append(n); norms.append(n); norms.append(n)
	cols.append(col); cols.append(col); cols.append(col); cols.append(col)
	uvs.append(Vector2(0.0, 0.0)); uvs.append(Vector2(0.0, 1.0)); uvs.append(Vector2(1.0, 1.0)); uvs.append(Vector2(1.0, 0.0))
	tris.append(base); tris.append(base + 1); tris.append(base + 2)
	tris.append(base); tris.append(base + 2); tris.append(base + 3)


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
	elif mode == 3:
		_brush_material.albedo_color = Color(0.95, 0.72, 0.25, 0.65)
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

	var sources: Array[Dictionary] = []
	if use_primary_power_source:
		sources.append({"pos": power_source_pos, "radius": power_node_radius})
	for extra: Dictionary in _extra_power_sources.values():
		sources.append(extra)

	var q_head: int = 0
	var q_tail: int = 0
	var gs: int = grid_size

	for src: Dictionary in sources:
		var src_pos: Vector3 = src.get("pos", Vector3.ZERO)
		var src_rad: float = float(src.get("radius", power_node_radius))
		var local_src: Vector3 = to_local(src_pos)
		var src_bounds: Rect2i = _get_brush_grid_bounds(local_src.x, local_src.z, src_rad)
		var src_r_sq: float = src_rad * src_rad

		for z: int in range(src_bounds.position.y, src_bounds.end.y + 1):
			var vz: float = float(z) * CELL_SIZE - _half_span
			var dz: float = vz - local_src.z
			var row: int = z * gs
			for x: int in range(src_bounds.position.x, src_bounds.end.x + 1):
				var idx: int = row + x
				if powered[idx] == 1 or magnetized[idx] < 0.5:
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
	_mesh_only_dirty = false
	_expand_mesh_dirty_rect(min_x, max_x, min_z, max_z)


func _expand_mesh_dirty_rect(min_x: int, max_x: int, min_z: int, max_z: int) -> void:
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

					var w: float = absf(d)
					var vx: float = float(x) * CELL_SIZE - _half_span
					weighted_pos += Vector3(vx, new_h, vz) * w
					total_weight += w

					if x < moved_min_x: moved_min_x = x
					if x > moved_max_x: moved_max_x = x
					if z < moved_min_z: moved_min_z = z
					if z > moved_max_z: moved_max_z = z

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


func _get_leveling_grid_bounds() -> Rect2i:
	var gs: int = grid_size
	if leveling_bounds_half_extent <= 0.0:
		return Rect2i(0, 0, gs - 1, gs - 1)
	var min_gx: int = clampi(int(ceil((-leveling_bounds_half_extent + _half_span) / CELL_SIZE)), 0, gs - 1)
	var max_gx: int = clampi(int(floor((leveling_bounds_half_extent + _half_span) / CELL_SIZE)), 0, gs - 1)
	return Rect2i(min_gx, min_gx, max_gx, max_gx)


func _step_gravity_leveling(delta: float) -> void:
	_leveling_timer += delta
	var interval: float = maxf(leveling_tick_interval, 0.02)
	if _leveling_timer < interval:
		return
	var step_dt: float = minf(_leveling_timer, 0.25)
	_leveling_timer = 0.0

	if leveling_flow_speed <= 0.0001:
		return

	var gs: int = grid_size
	var bounds: Rect2i = _get_leveling_grid_bounds()
	var min_gx: int = bounds.position.x
	var min_gz: int = bounds.position.y
	var max_gx: int = bounds.size.x
	var max_gz: int = bounds.size.y
	if max_gx <= min_gx or max_gz <= min_gz:
		return

	var thresh_o: float = CELL_SIZE * tan(deg_to_rad(maxf(leveling_slope_threshold_deg, 0.0)))
	var thresh_d: float = thresh_o * 1.41421356
	var rate_o: float = leveling_flow_speed * step_dt
	var rate_d: float = rate_o * 0.70710678

	for z: int in range(min_gz, max_gz + 1):
		var row: int = z * gs
		var has_u: bool = z < max_gz
		for x: int in range(min_gx, max_gx + 1):
			var a: int = row + x
			if magnetized[a] >= 0.5:
				continue
			var ha: float = heights[a]

			if x < max_gx:
				var b0: int = a + 1
				if magnetized[b0] < 0.5:
					var diff0: float = ha - heights[b0]
					var ad0: float = absf(diff0)
					if ad0 > thresh_o:
						var ex0: float = ad0 - thresh_o
						var fl0: float = minf(ex0 * rate_o, ex0 * 0.12)
						if diff0 > 0.0:
							_level_delta[a] -= fl0
							_level_delta[b0] += fl0
						else:
							_level_delta[a] += fl0
							_level_delta[b0] -= fl0

			if has_u:
				var b1: int = a + gs
				if magnetized[b1] < 0.5:
					var diff1: float = ha - heights[b1]
					var ad1: float = absf(diff1)
					if ad1 > thresh_o:
						var ex1: float = ad1 - thresh_o
						var fl1: float = minf(ex1 * rate_o, ex1 * 0.12)
						if diff1 > 0.0:
							_level_delta[a] -= fl1
							_level_delta[b1] += fl1
						else:
							_level_delta[a] += fl1
							_level_delta[b1] -= fl1

				if x < max_gx:
					var b2: int = a + gs + 1
					if magnetized[b2] < 0.5:
						var diff2: float = ha - heights[b2]
						var ad2: float = absf(diff2)
						if ad2 > thresh_d:
							var ex2: float = ad2 - thresh_d
							var fl2: float = minf(ex2 * rate_d, ex2 * 0.12)
							if diff2 > 0.0:
								_level_delta[a] -= fl2
								_level_delta[b2] += fl2
							else:
								_level_delta[a] += fl2
								_level_delta[b2] -= fl2

				if x > min_gx:
					var b3: int = a + gs - 1
					if magnetized[b3] < 0.5:
						var diff3: float = ha - heights[b3]
						var ad3: float = absf(diff3)
						if ad3 > thresh_d:
							var ex3: float = ad3 - thresh_d
							var fl3: float = minf(ex3 * rate_d, ex3 * 0.12)
							if diff3 > 0.0:
								_level_delta[a] -= fl3
								_level_delta[b3] += fl3
							else:
								_level_delta[a] += fl3
								_level_delta[b3] -= fl3

	var max_moved: float = 0.0
	var d_min_x: int = gs
	var d_max_x: int = -1
	var d_min_z: int = gs
	var d_max_z: int = -1

	for z: int in range(min_gz, max_gz + 1):
		var row: int = z * gs
		for x: int in range(min_gx, max_gx + 1):
			var i: int = row + x
			var d: float = _level_delta[i]
			if d != 0.0:
				_level_delta[i] = 0.0
				heights[i] = clampf(heights[i] + d, minimum_height, maximum_height)
				var ad: float = absf(d)
				if ad > max_moved:
					max_moved = ad
				if ad > 0.00005:
					if x < d_min_x: d_min_x = x
					if x > d_max_x: d_max_x = x
					if z < d_min_z: d_min_z = z
					if z > d_max_z: d_max_z = z

	if max_moved > 0.00015 and d_max_x >= d_min_x:
		var was_dirty: bool = is_dirty
		_expand_mesh_dirty_rect(d_min_x, d_max_x, d_min_z, d_max_z)
		if not was_dirty:
			_mesh_only_dirty = true
		is_dirty = true
		_leveling_collision_drift += max_moved
		_leveling_collision_age += step_dt
		_leveling_pending_collision = true
		if _leveling_collision_drift >= leveling_collision_threshold or _leveling_collision_age >= 0.50:
			_collision_dirty = true
	elif _leveling_pending_collision:
		_leveling_collision_age += step_dt
		if _leveling_collision_age >= 0.45:
			_collision_dirty = true


func apply_dispersed_sand_pull(
	center_world: Vector3,
	pull_toward_world: Vector3,
	radius: float,
	delta: float,
	rate: float = 1.4
) -> bool:
	var local_c: Vector3 = to_local(center_world)
	var local_to: Vector3 = to_local(pull_toward_world)
	var bounds: Rect2i = _get_brush_grid_bounds(local_c.x, local_c.z, radius)
	var clamp_b: Rect2i = _get_leveling_grid_bounds()
	var x0: int = maxi(bounds.position.x, clamp_b.position.x)
	var x1: int = mini(bounds.end.x, clamp_b.size.x)
	var z0: int = maxi(bounds.position.y, clamp_b.position.y)
	var z1: int = mini(bounds.end.y, clamp_b.size.y)
	if x1 < x0 or z1 < z0:
		return false

	var r: float = maxf(radius, 0.5)
	var r_sq: float = r * r
	var gs: int = grid_size

	var loose_indices: PackedInt32Array = PackedInt32Array()
	var loose_dists: PackedFloat32Array = PackedFloat32Array()
	var sum_h: float = 0.0
	for z: int in range(z0, z1 + 1):
		var dz: float = float(z) * CELL_SIZE - _half_span - local_c.z
		for x: int in range(x0, x1 + 1):
			var dx: float = float(x) * CELL_SIZE - _half_span - local_c.x
			var d2: float = dx * dx + dz * dz
			if d2 > r_sq:
				continue
			var idx: int = z * gs + x
			if magnetized[idx] >= 0.5:
				continue
			loose_indices.append(idx)
			loose_dists.append(sqrt(d2))
			sum_h += heights[idx]

	if loose_indices.size() < 4:
		return false

	var mean_h: float = sum_h / float(loose_indices.size())
	var floor_limit: float = maxf(minimum_height + 0.08, mean_h - 0.42)
	var toward_dir: Vector2 = Vector2(local_to.x - local_c.x, local_to.z - local_c.z)
	if toward_dir.length_squared() > 0.01:
		toward_dir = toward_dir.normalized()
	else:
		toward_dir = Vector2.ZERO
	var deposit_center: Vector2 = Vector2(local_c.x, local_c.z) + toward_dir * (r * 0.18)

	var taken_per_cell: PackedFloat32Array = PackedFloat32Array()
	taken_per_cell.resize(loose_indices.size())
	taken_per_cell.fill(0.0)
	var total_taken: float = 0.0

	var dep_weights: PackedFloat32Array = PackedFloat32Array()
	dep_weights.resize(loose_indices.size())
	dep_weights.fill(0.0)
	var total_dep_w: float = 0.0

	for k: int in range(loose_indices.size()):
		var idx: int = loose_indices[k]
		var dist: float = loose_dists[k]
		if dist >= r * 0.30:
			var avail: float = maxf(heights[idx] - floor_limit, 0.0)
			if avail > 0.0:
				var outer_t: float = 1.0 - clampf((dist - r * 0.30) / maxf(r * 0.70, 0.01), 0.0, 1.0)
				var take: float = minf(avail, rate * delta * 0.32 * (0.35 + 0.65 * outer_t))
				taken_per_cell[k] = take
				heights[idx] -= take
				total_taken += take

		var gx: int = idx % gs
		var gz: int = idx / gs
		var cell_xz: Vector2 = Vector2(float(gx) * CELL_SIZE - _half_span, float(gz) * CELL_SIZE - _half_span)
		var d_dep: float = cell_xz.distance_to(deposit_center)
		var dep_r: float = r * 0.48
		if d_dep < dep_r and heights[idx] < maximum_height - 0.001:
			var w: float = clampf(1.0 - d_dep / maxf(dep_r, 0.01), 0.05, 1.0)
			dep_weights[k] = w
			total_dep_w += w

	if total_taken <= 0.0001 or total_dep_w <= 0.0001:
		for k: int in range(loose_indices.size()):
			if taken_per_cell[k] > 0.0:
				heights[loose_indices[k]] += taken_per_cell[k]
		return false

	var placed: float = 0.0
	for k: int in range(loose_indices.size()):
		var w: float = dep_weights[k]
		if w <= 0.0:
			continue
		var idx: int = loose_indices[k]
		var add: float = minf(total_taken * (w / total_dep_w), maxf(maximum_height - heights[idx], 0.0))
		heights[idx] += add
		placed += add

	var leftover: float = total_taken - placed
	if leftover > 0.0001:
		var inv_taken: float = leftover / total_taken
		for k: int in range(loose_indices.size()):
			if taken_per_cell[k] > 0.0:
				heights[loose_indices[k]] += taken_per_cell[k] * inv_taken

	_mark_active_rect(x0 - 1, x1 + 1, z0 - 1, z1 + 1)
	_mark_mesh_dirty_rect(x0, x1, z0, z1)
	is_dirty = true
	has_active_sand = true
	_collision_dirty = true
	return true


func apply_loose_sand_push(
	center_world: Vector3,
	push_dir_xz: Vector3,
	radius: float,
	delta: float,
	rate: float = 1.8
) -> bool:
	var dir_2d: Vector2 = Vector2(push_dir_xz.x, push_dir_xz.z)
	if dir_2d.length_squared() < 0.0001:
		return false
	dir_2d = dir_2d.normalized()

	var local_c: Vector3 = to_local(center_world)
	var bounds: Rect2i = _get_brush_grid_bounds(local_c.x, local_c.z, radius)
	var clamp_b: Rect2i = _get_leveling_grid_bounds()
	var x0: int = maxi(bounds.position.x, clamp_b.position.x)
	var x1: int = mini(bounds.end.x, clamp_b.size.x)
	var z0: int = maxi(bounds.position.y, clamp_b.position.y)
	var z1: int = mini(bounds.end.y, clamp_b.size.y)
	if x1 < x0 or z1 < z0:
		return false

	var r: float = maxf(radius, 0.5)
	var r_sq: float = r * r
	var gs: int = grid_size
	var c_xz: Vector2 = Vector2(local_c.x, local_c.z)

	var loose_indices: PackedInt32Array = PackedInt32Array()
	var loose_proj: PackedFloat32Array = PackedFloat32Array()
	var loose_falloff: PackedFloat32Array = PackedFloat32Array()
	var sum_h: float = 0.0

	for z: int in range(z0, z1 + 1):
		var pz: float = float(z) * CELL_SIZE - _half_span
		for x: int in range(x0, x1 + 1):
			var px: float = float(x) * CELL_SIZE - _half_span
			var off: Vector2 = Vector2(px, pz) - c_xz
			var d2: float = off.length_squared()
			if d2 > r_sq:
				continue
			var idx: int = z * gs + x
			if magnetized[idx] >= 0.5:
				continue
			loose_indices.append(idx)
			loose_proj.append(off.dot(dir_2d) / r)
			loose_falloff.append(1.0 - sqrt(d2) / r)
			sum_h += heights[idx]

	if loose_indices.size() < 4:
		return false

	var mean_h: float = sum_h / float(loose_indices.size())
	var floor_limit: float = maxf(minimum_height + 0.08, mean_h - 0.45)

	var taken_per_cell: PackedFloat32Array = PackedFloat32Array()
	taken_per_cell.resize(loose_indices.size())
	taken_per_cell.fill(0.0)
	var total_taken: float = 0.0

	var recv_weights: PackedFloat32Array = PackedFloat32Array()
	recv_weights.resize(loose_indices.size())
	recv_weights.fill(0.0)
	var total_recv_w: float = 0.0

	for k: int in range(loose_indices.size()):
		var idx: int = loose_indices[k]
		var proj: float = loose_proj[k]
		var fall: float = loose_falloff[k]
		if proj < 0.0:
			var avail: float = maxf(heights[idx] - floor_limit, 0.0)
			if avail > 0.0:
				var take: float = minf(avail, rate * delta * 0.40 * fall * clampf(-proj * 1.4, 0.15, 1.0))
				taken_per_cell[k] = take
				heights[idx] -= take
				total_taken += take
		elif proj > 0.0 and heights[idx] < maximum_height - 0.001:
			var w: float = fall * clampf(proj * 1.4, 0.15, 1.0)
			recv_weights[k] = w
			total_recv_w += w

	if total_taken <= 0.0001 or total_recv_w <= 0.0001:
		for k: int in range(loose_indices.size()):
			if taken_per_cell[k] > 0.0:
				heights[loose_indices[k]] += taken_per_cell[k]
		return false

	var placed: float = 0.0
	for k: int in range(loose_indices.size()):
		var w: float = recv_weights[k]
		if w <= 0.0:
			continue
		var idx: int = loose_indices[k]
		var add: float = minf(total_taken * (w / total_recv_w), maxf(maximum_height - heights[idx], 0.0))
		heights[idx] += add
		placed += add

	var leftover: float = total_taken - placed
	if leftover > 0.0001:
		var inv_taken: float = leftover / total_taken
		for k: int in range(loose_indices.size()):
			if taken_per_cell[k] > 0.0:
				heights[loose_indices[k]] += taken_per_cell[k] * inv_taken

	_mark_active_rect(x0 - 1, x1 + 1, z0 - 1, z1 + 1)
	_mark_mesh_dirty_rect(x0, x1, z0, z1)
	is_dirty = true
	has_active_sand = true
	_collision_dirty = true
	return true


## Pushes one step of a travelling sand wave. Loose sand is carved from the band
## behind the front and piled into the crest just ahead of it (mass conserving).
## Magnetised cells are never eroded, so a wave breaks against a sand wall.
func apply_sand_wave_step(
	front_world: Vector3,
	dir_xz: Vector3,
	half_width: float,
	height: float,
	delta: float
) -> float:
	var dir_2d: Vector2 = Vector2(dir_xz.x, dir_xz.z)
	if dir_2d.length_squared() < 0.0001:
		return 0.0
	dir_2d = dir_2d.normalized()
	var perp: Vector2 = Vector2(-dir_2d.y, dir_2d.x)

	var local_front: Vector3 = to_local(front_world)
	var band_back: float = 2.0
	var band_front: float = 1.0
	var reach: float = half_width + band_back + 1.0
	var brush: Rect2i = _get_brush_grid_bounds(local_front.x, local_front.z, reach)
	var bounds: Rect2i = _get_leveling_grid_bounds()
	var x0: int = maxi(brush.position.x, bounds.position.x)
	var x1: int = mini(brush.end.x, bounds.size.x)
	var z0: int = maxi(brush.position.y, bounds.position.y)
	var z1: int = mini(brush.end.y, bounds.size.y)
	if x1 < x0 or z1 < z0:
		return 0.0

	var gs: int = grid_size
	var c: Vector2 = Vector2(local_front.x, local_front.z)
	var carve_rate: float = 7.0 * clampf(height, 0.35, 2.0)
	var taken_total: float = 0.0
	var take_idx := PackedInt32Array()
	var take_amt := PackedFloat32Array()

	var recv_idx: PackedInt32Array = PackedInt32Array()
	var recv_w: PackedFloat32Array = PackedFloat32Array()

	for z: int in range(z0, z1 + 1):
		var pz: float = float(z) * CELL_SIZE - _half_span
		for x: int in range(x0, x1 + 1):
			var px: float = float(x) * CELL_SIZE - _half_span
			var off: Vector2 = Vector2(px, pz) - c
			var along: float = off.dot(dir_2d)
			if along < -band_back or along > band_front:
				continue
			var lateral: float = absf(off.dot(perp))
			if lateral > half_width + 0.8:
				continue
			var idx: int = z * gs + x
			if magnetized[idx] >= 0.5:
				continue
			var lateral_fall: float = clampf(1.0 - lateral / (half_width + 0.8), 0.0, 1.0)
			if along < 0.0:
				var floor_limit: float = maxf(minimum_height + 0.06, heights[idx] - 0.85)
				var avail: float = maxf(heights[idx] - floor_limit, 0.0)
				var take: float = minf(avail, carve_rate * delta * lateral_fall * clampf(-along / band_back, 0.10, 1.0))
				if take > 0.0001:
					take_idx.append(idx)
					take_amt.append(take)
					taken_total += take
			else:
				var w: float = lateral_fall * clampf(1.0 - along / band_front * 0.55, 0.0, 1.0)
				if w > 0.001 and heights[idx] < maximum_height - 0.001:
					recv_idx.append(idx)
					recv_w.append(w)

	if taken_total <= 0.0001 or recv_idx.is_empty():
		return 0.0

	var total_w: float = 0.0
	for k: int in range(recv_idx.size()):
		total_w += recv_w[k]
	if total_w <= 0.0001:
		return 0.0

	var placed: float = 0.0
	var additions := PackedFloat32Array()
	for k: int in range(recv_idx.size()):
		var idx: int = recv_idx[k]
		var add: float = minf(taken_total * (recv_w[k] / total_w), maxf(maximum_height - heights[idx], 0.0))
		additions.append(add)
		placed += add

	if placed <= 0.0001:
		return 0.0
	for k: int in range(recv_idx.size()):
		heights[recv_idx[k]] += additions[k]
	var scale: float = clampf(placed / taken_total, 0.0, 1.0)
	for k: int in range(take_idx.size()):
		heights[take_idx[k]] -= take_amt[k] * scale

	_mark_active_rect(x0 - 1, x1 + 1, z0 - 1, z1 + 1)
	_mark_mesh_dirty_rect(x0, x1, z0, z1)
	is_dirty = true
	has_active_sand = true
	_collision_dirty = true
	return placed


func get_sand_volume_stats(half_extent: float = 0.0) -> Dictionary:
	var gs: int = grid_size
	var min_gx: int = 0
	var max_gx: int = gs - 1
	var min_gz: int = 0
	var max_gz: int = gs - 1
	if half_extent > 0.0:
		min_gx = clampi(int(ceil((-half_extent + _half_span) / CELL_SIZE)), 0, gs - 1)
		max_gx = clampi(int(floor((half_extent + _half_span) / CELL_SIZE)), 0, gs - 1)
		min_gz = min_gx
		max_gz = max_gx

	var cell_area: float = CELL_SIZE * CELL_SIZE
	var sum_h: float = 0.0
	var loose_sum_h: float = 0.0
	var cell_count: int = 0
	var loose_count: int = 0
	var mag_count: int = 0

	for z: int in range(min_gz, max_gz + 1):
		var row: int = z * gs
		for x: int in range(min_gx, max_gx + 1):
			var idx: int = row + x
			var h: float = heights[idx]
			sum_h += h
			cell_count += 1
			if magnetized[idx] >= 0.5:
				mag_count += 1
			else:
				loose_sum_h += h
				loose_count += 1

	var mean_h: float = sum_h / float(maxi(cell_count, 1))
	var loose_mean_h: float = loose_sum_h / float(maxi(loose_count, 1))
	var sq_err: float = 0.0
	var slope_sq: float = 0.0
	var slope_edges: int = 0

	for z: int in range(min_gz, max_gz + 1):
		var row: int = z * gs
		for x: int in range(min_gx, max_gx + 1):
			var idx: int = row + x
			if magnetized[idx] >= 0.5:
				continue
			var dh: float = heights[idx] - loose_mean_h
			sq_err += dh * dh
			if x < max_gx and magnetized[idx + 1] < 0.5:
				var s_x: float = (heights[idx] - heights[idx + 1]) / CELL_SIZE
				slope_sq += s_x * s_x
				slope_edges += 1
			if z < max_gz and magnetized[idx + gs] < 0.5:
				var s_z: float = (heights[idx] - heights[idx + gs]) / CELL_SIZE
				slope_sq += s_z * s_z
				slope_edges += 1

	var rms_h: float = sqrt(sq_err / float(maxi(loose_count, 1)))
	var rms_slope_deg: float = rad_to_deg(atan(sqrt(slope_sq / float(maxi(slope_edges, 1)))))
	return {
		"total_volume": sum_h * cell_area,
		"mean_height": mean_h,
		"rms_height": rms_h,
		"rms_slope_deg": rms_slope_deg,
		"magnetized_cells": mag_count,
		"cell_count": cell_count,
	}


func _rebuild_mesh_region(min_x: int, max_x: int, min_z: int, max_z: int, immediate_collision: bool, update_geometry: bool = true, mark_collision: bool = true) -> void:
	var gs: int = grid_size

	if update_geometry:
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

			var normal: Vector3 = _normals[idx]
			if update_geometry:
				var h_l: float = heights[row + xm]
				var h_r: float = heights[row + xp]
				var h_d: float = heights[row_m + x]
				var h_u: float = heights[row_p + x]
				normal = Vector3(h_l - h_r, two_cell, h_d - h_u).normalized()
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
			_uv2s[idx] = Vector2(absorbed_energy[idx], unstable[idx] if magnetized[idx] >= 0.5 else 0.0)

	_mesh_arrays[Mesh.ARRAY_VERTEX] = _vertices
	_mesh_arrays[Mesh.ARRAY_NORMAL] = _normals
	_mesh_arrays[Mesh.ARRAY_COLOR] = _colors
	_mesh_arrays[Mesh.ARRAY_TEX_UV2] = _uv2s

	_array_mesh.clear_surfaces()
	_array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _mesh_arrays)
	_mesh_version += 1

	if immediate_collision:
		_heightmap_shape.map_data = _collision_heights
		_collision_dirty = false
		collision_sync_count += 1
		_leveling_collision_drift = 0.0
		_leveling_collision_age = 0.0
		_leveling_pending_collision = false
	elif update_geometry and mark_collision:
		_collision_dirty = true
