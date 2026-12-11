class_name SandTerrain
extends StaticBody3D

const MeshTile = preload("res://scripts/SandMeshTile.gd")
const SculptedMagnetBody = preload("res://scripts/sculpt/SculptedMagnetBody.gd")
const MAX_SCULPTED_MAGNETS: int = 24

signal magnet_shattered(center: Vector3, volume: float)
signal power_circuit_changed(is_powered: bool)

@export var use_parametric_sculpt_meshes: bool = false
@export var cell_size: float = 0.5
@export_range(0, 128) var mesh_tile_size := 0
var render_terrain := true

const TALUS_ANGLE_DEG: float = 32.0
const EROSION_ITERATIONS: int = 1
const EROSION_RATE: float = 0.24
const AVALANCHE_MAX_SPEED: float = 3.6
const SETTLE_EPSILON: float = 0.0004
const COLLISION_UPDATE_INTERVAL: int = 3
const LIFT_MAX_STRETCH_RATE: float = 3.8
const MAX_SURFACE_RISE_SPEED: float = 14.5
const LIFT_EXPAND_PAD: int = 6

@export var sculpt_erupt_duration: float = 0.24
const SCULPT_PREVIEW_SHADER: Shader = preload("res://shaders/sculpt_preview.gdshader")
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
var hardened: PackedFloat32Array = PackedFloat32Array()
var unstable: PackedFloat32Array = PackedFloat32Array()
var _baseline_heights: PackedFloat32Array = PackedFloat32Array()
var _baseline_magnetized: PackedFloat32Array = PackedFloat32Array()
var _editable_cells := PackedByteArray()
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
var _uv2s: PackedVector2Array = PackedVector2Array()
var _indices: PackedInt32Array = PackedInt32Array()
var _mesh_arrays: Array = []

var _array_mesh: ArrayMesh = ArrayMesh.new()
var _mesh_tiles: Array[MeshTile] = []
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

var _preview_active: bool = false
var _preview_profile: PackedFloat32Array = PackedFloat32Array()
var _preview_add: PackedFloat32Array = PackedFloat32Array()
var _preview_target_h: PackedFloat32Array = PackedFloat32Array()
var _preview_min_x: int = 0
var _preview_max_x: int = -1
var _preview_min_z: int = 0
var _preview_max_z: int = -1
var _preview_mesh: ArrayMesh = ArrayMesh.new()
var _preview_mat: ShaderMaterial
var _sculpted_magnets: Array[SculptedMagnetBody] = []
var _pending_parametric_spec: Dictionary = {}
var _parametric_preview_inst: MeshInstance3D
var _preview_mesh_inst: MeshInstance3D
var _trajectory_mesh := ImmediateMesh.new()
var _trajectory_inst: MeshInstance3D
var _vertical_walls: Array[VerticalMagneticWall] = []

var _erupt_active: bool = false
var _erupt_elapsed: float = 0.0
var _erupt_indices: PackedInt32Array = PackedInt32Array()
var _erupt_start_h: PackedFloat32Array = PackedFloat32Array()
var _erupt_delta_h: PackedFloat32Array = PackedFloat32Array()
var _erupt_min_x: int = 0
var _erupt_max_x: int = -1
var _erupt_min_z: int = 0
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
var _just_raised: bool = false
var _collision_dirty: bool = false
var _collision_cooldown: int = 0
var _mesh_version: int = 0
var _last_brush_pos: Vector3 = Vector3(INF, INF, INF)
var _last_brush_radius: float = -1.0
var _last_brush_mode: int = -1
var _last_brush_mesh_version: int = -1
var _world_origin_offset: Vector3 = Vector3.ZERO
var _vertical_wall_preview: MeshInstance3D

@onready var terrain_mesh: MeshInstance3D = get_node_or_null("TerrainMesh")
@onready var terrain_collision: CollisionShape3D = get_node_or_null("TerrainCollision")
@onready var brush_indicator: MeshInstance3D = get_node_or_null("BrushIndicator")


func _ready() -> void:
	_vertex_count = grid_size * grid_size
	_half_span = float(grid_size - 1) * 0.5 * cell_size
	_talus_ortho = cell_size * tan(deg_to_rad(TALUS_ANGLE_DEG))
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
	if render_terrain:
		var box := BoxMesh.new()
		box.size = VerticalMagneticWall.SIZE
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.emission_enabled = true
		_vertical_wall_preview = MeshInstance3D.new()
		_vertical_wall_preview.mesh = box
		_vertical_wall_preview.material_override = material
		_vertical_wall_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vertical_wall_preview.hide()
		add_child(_vertical_wall_preview)
	if render_terrain and mesh_tile_size >= 2:
		_setup_mesh_tiles()
	_setup_particles()
	_rebuild_mesh_region(0, grid_size - 1, 0, grid_size - 1, true)
	is_dirty = false
	has_active_sand = false
	_power_dirty = false
	_collision_dirty = false


const BuildEvents = preload("res://scripts/equipment/BuildEventBus.gd")
const BuildContext = preload("res://scripts/equipment/BuildEventContext.gd")
var build_player: Node

func _physics_process(delta: float) -> void:
	_step_sculpt_eruption(delta)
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
	cell_size = maxf(cell_size, 0.25)
	_preview_profile.resize(_vertex_count)
	_preview_add.resize(_vertex_count)
	_preview_target_h.resize(_vertex_count)
	heights.resize(_vertex_count)
	heights.fill(0.0)
	magnetized.resize(_vertex_count)
	magnetized.fill(0.0)
	hardened.resize(_vertex_count)
	hardened.fill(0.0)
	unstable.resize(_vertex_count)
	unstable.fill(0.0)
	_baseline_heights.resize(_vertex_count)
	_baseline_heights.fill(0.0)
	_baseline_magnetized.resize(_vertex_count)
	_baseline_magnetized.fill(0.0)
	_uv2s.resize(_vertex_count)
	_uv2s.fill(Vector2.ZERO)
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
	var monolithic_mesh := render_terrain and mesh_tile_size < 2
	if monolithic_mesh:
		_uvs.resize(_vertex_count)

	for z: int in range(grid_size):
		var vz: float = float(z) * cell_size - _half_span
		var v: float = float(z) / float(grid_size - 1)
		for x: int in range(grid_size):
			var vx: float = float(x) * cell_size - _half_span
			var u: float = float(x) / float(grid_size - 1)
			var idx: int = z * grid_size + x
			_vertices[idx] = Vector3(vx, 0.0, vz)
			if monolithic_mesh:
				_uvs[idx] = Vector2(u, v)
			_normals[idx] = Vector3.UP
			_colors[idx] = Color(0.0, 0.0, 1.0, 0.0)

	if not monolithic_mesh:
		return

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
	if brush_indicator == null:
		brush_indicator = MeshInstance3D.new()
		brush_indicator.name = "BrushIndicator"
		add_child(brush_indicator)
	if terrain_collision == null:
		terrain_collision = CollisionShape3D.new()
		terrain_collision.name = "TerrainCollision"
		add_child(terrain_collision)
	if terrain_mesh == null:
		terrain_mesh = MeshInstance3D.new()
		terrain_mesh.name = "TerrainMesh"
		add_child(terrain_mesh)
	var sand_mat: ShaderMaterial = ShaderMaterial.new()
	sand_mat.shader = IRON_SAND_SHADER
	var terrain_textures: Dictionary = {
		"loose_normal_tex": "res://assets/textures/sand/Ground098_2K-JPG_NormalGL.jpg",
		"loose_roughness_tex": "res://assets/textures/sand/Ground098_2K-JPG_Roughness.jpg",
		"loose_albedo_tex": "res://assets/textures/sand/Ground098_2K-JPG_Color.jpg",
		"mag_normal_tex": "res://assets/textures/iron/Metal055A_2K-JPG_NormalGL.jpg",
		"mag_roughness_tex": "res://assets/textures/iron/Metal055A_2K-JPG_Roughness.jpg",
		"mag_albedo_tex": "res://assets/textures/iron/Metal055A_2K-JPG_Color.jpg",
	}
	var loaded_textures: Dictionary = {}
	if render_terrain:
		for parameter: String in terrain_textures:
			var path: String = terrain_textures[parameter]
			if ResourceLoader.exists(path):
				var texture := load(path) as Texture2D
				if texture != null:
					sand_mat.set_shader_parameter(parameter, texture)
					loaded_textures[parameter] = true
	if loaded_textures.has_all(["loose_normal_tex", "mag_normal_tex"]):
		sand_mat.set_shader_parameter("custom_normal_blend", 0.82)
	if loaded_textures.has_all(["loose_albedo_tex", "loose_roughness_tex", "mag_albedo_tex", "mag_roughness_tex"]):
		sand_mat.set_shader_parameter("custom_detail_blend", 0.68)
	sand_mat.set_shader_parameter("custom_tex_scale", 0.13)
	sand_mat.set_shader_parameter("flip_dx_normal_y", false)
	if render_terrain and mesh_tile_size < 2:
		terrain_mesh.mesh = _array_mesh
	terrain_mesh.material_override = sand_mat

	_heightmap_shape = HeightMapShape3D.new()
	_heightmap_shape.map_width = grid_size
	_heightmap_shape.map_depth = grid_size
	terrain_collision.shape = _heightmap_shape
	# Uniform scale avoids Jolt Physics non-uniform scale warnings; map_data is divided by cell_size
	terrain_collision.scale = Vector3(cell_size, cell_size, cell_size)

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

	_preview_mat = ShaderMaterial.new()
	_preview_mat.shader = SCULPT_PREVIEW_SHADER
	_preview_mesh_inst = MeshInstance3D.new()
	_preview_mesh_inst.name = "SculptPreview"
	_preview_mesh_inst.mesh = _preview_mesh
	_preview_mesh_inst.material_override = _preview_mat
	_preview_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview_mesh_inst.hide()
	add_child(_preview_mesh_inst)
	if use_parametric_sculpt_meshes:
		_parametric_preview_inst = MeshInstance3D.new()
		_parametric_preview_inst.name = "ParametricSculptPreview"
		_parametric_preview_inst.material_override = _preview_mat
		_parametric_preview_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_parametric_preview_inst.hide()
		add_child(_parametric_preview_inst)
	if render_terrain:
		var trajectory_material := StandardMaterial3D.new()
		trajectory_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		trajectory_material.vertex_color_use_as_albedo = true
		_trajectory_inst = MeshInstance3D.new()
		_trajectory_inst.name = "SculptTrajectory"
		_trajectory_inst.mesh = _trajectory_mesh
		_trajectory_inst.material_override = trajectory_material
		_trajectory_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_trajectory_inst)

	_vacuum_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_vacuum_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_vacuum_beam_mat.albedo_color = Color(1.0, 0.57, 0.28, 0.65)
	_vacuum_beam_instance = MeshInstance3D.new()
	_vacuum_beam_instance.name = "VacuumBeam"
	_vacuum_beam_instance.mesh = _vacuum_beam_mesh
	_vacuum_beam_instance.material_override = _vacuum_beam_mat
	_vacuum_beam_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vacuum_beam_instance.hide()
	add_child(_vacuum_beam_instance)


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

	_vacuum_particles = CPUParticles3D.new()
	_vacuum_particles.name = "VacuumParticles"
	_vacuum_particles.emitting = false
	_vacuum_particles.amount = 48
	_vacuum_particles.gravity = Vector3.ZERO
	_vacuum_particles.spread = 5.0
	_vacuum_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	var grain: BoxMesh = BoxMesh.new()
	grain.size = Vector3(0.06, 0.06, 0.06)
	var grain_mat: StandardMaterial3D = StandardMaterial3D.new()
	grain_mat.albedo_color = Color(0.91, 0.48, 0.29)
	grain.material = grain_mat
	_vacuum_particles.mesh = grain
	add_child(_vacuum_particles)


func apply_brush_raise(world_pos: Vector3, radius: float, delta: float, raise_speed: float = 5.4) -> void:
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	var safe_delta: float = maxf(delta, 0.001)
	var modified: bool = false

	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var vz: float = float(z) * cell_size - _half_span
		var dz: float = vz - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * cell_size - _half_span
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


func apply_vacuum_suction(world_pos: Vector3, radius: float, delta: float, dig_speed: float = 4.8) -> Dictionary:
	if radius <= 0.0 or delta <= 0.0:
		return {"modified": false, "demagnetized_count": 0, "volume_removed": 0.0}
	var local_pos: Vector3 = to_local(world_pos)
	var bounds: Rect2i = _get_brush_grid_bounds(local_pos.x, local_pos.z, radius)
	var r_sq: float = radius * radius
	var modified: bool = false
	var demag_count: int = 0
	var vol_removed: float = 0.0
	var cell_area: float = cell_size * cell_size

	for z: int in range(bounds.position.y, bounds.end.y + 1):
		var dz: float = float(z) * cell_size - _half_span - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var dx: float = float(x) * cell_size - _half_span - local_pos.x
			var dist_sq: float = dx * dx + dz * dz
			if dist_sq > r_sq:
				continue

			var idx: int = z * grid_size + x
			if hardened[idx] >= 0.5:
				continue
			if magnetized[idx] > 0.0:
				magnetized[idx] = 0.0
				_height_velocity[idx] = 0.0
				demag_count += 1
				modified = true

			var dist: float = sqrt(dist_sq)
			var t: float = clampf(1.0 - dist / maxf(radius, 0.001), 0.0, 1.0)
			var falloff: float = t * t * (3.0 - 2.0 * t)
			var old_h: float = heights[idx]
			var new_h: float = clampf(old_h - maxf(dig_speed, 0.0) * falloff * delta, minimum_height, maximum_height)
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
		var vz: float = float(z) * cell_size - _half_span
		var dz: float = vz - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * cell_size - _half_span
			var dx: float = vx - local_pos.x
			if dx * dx + dz * dz <= r_sq:
				var idx: int = z * grid_size + x
				if _can_edit_cell(idx) and magnetized[idx] > 0.0 and hardened[idx] < 0.5:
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
		var vz: float = float(z) * cell_size - _half_span
		var dz: float = vz - local_pos.z
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * cell_size - _half_span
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
			var local_x: float = x * cell_size - _half_span
			var local_z: float = z * cell_size - _half_span
			heights[z * grid_size + x] = elevation.call(local_x, local_z)
	_baseline_heights = heights.duplicate()
	_rebuild_mesh_region(0, grid_size - 1, 0, grid_size - 1, true)


func set_world_origin_offset(offset: Vector3) -> void:
	_world_origin_offset = offset
	if terrain_mesh != null and terrain_mesh.material_override is ShaderMaterial:
		(terrain_mesh.material_override as ShaderMaterial).set_shader_parameter("world_origin_offset", _world_origin_offset)


func reset_world_origin_offset() -> void:
	set_world_origin_offset(Vector3.ZERO)


func shift_window_z(shift_rows: int, dy_shift: float, sample_row_cell: Callable) -> void:
	shift_window_2d(0, shift_rows, dy_shift, sample_row_cell)


func shift_window_2d(shift_x: int, shift_z: int, dy_shift: float, sample_cell: Callable) -> void:
	var gs: int = grid_size
	shift_x = clampi(shift_x, -gs, gs)
	shift_z = clampi(shift_z, -gs, gs)
	if shift_x == 0 and shift_z == 0:
		return

	var z_start: int = gs - 1 if shift_z > 0 else 0
	var z_end: int = -1 if shift_z > 0 else gs
	var z_step: int = -1 if shift_z > 0 else 1

	var x_start: int = gs - 1 if shift_x > 0 else 0
	var x_end: int = -1 if shift_x > 0 else gs
	var x_step: int = -1 if shift_x > 0 else 1

	var inv_cell: float = 1.0 / cell_size
	var z: int = z_start
	while z != z_end:
		var src_z: int = z - shift_z
		var dst_row: int = z * gs
		var vz: float = float(z) * cell_size - _half_span
		var z_in: bool = src_z >= 0 and src_z < gs
		var src_row: int = src_z * gs
		var x: int = x_start
		while x != x_end:
			var src_x: int = x - shift_x
			var dst: int = dst_row + x
			if z_in and src_x >= 0 and src_x < gs:
				var src: int = src_row + src_x
				var h: float = clampf(heights[src] + dy_shift, minimum_height, maximum_height)
				heights[dst] = h
				magnetized[dst] = magnetized[src]
				hardened[dst] = hardened[src]
				unstable[dst] = unstable[src]
				_uv2s[dst] = _uv2s[src]
				_baseline_heights[dst] = clampf(_baseline_heights[src] + dy_shift, minimum_height, maximum_height)
				_baseline_magnetized[dst] = _baseline_magnetized[src]
				powered[dst] = powered[src]
				_height_velocity[dst] = _height_velocity[src]
				_delta_heights[dst] = 0.0
				_vertices[dst].y = h
				_collision_heights[dst] = h * inv_cell
				_normals[dst] = _normals[src]
				_colors[dst] = _colors[src]
			else:
				var vx: float = float(x) * cell_size - _half_span
				var sample: Vector2 = sample_cell.call(vx, vz)
				var h: float = clampf(sample.x, minimum_height, maximum_height)
				heights[dst] = h
				magnetized[dst] = clampf(sample.y, 0.0, 1.0)
				hardened[dst] = 0.0
				unstable[dst] = 0.0
				_uv2s[dst] = Vector2.ZERO
				_baseline_heights[dst] = h
				_baseline_magnetized[dst] = magnetized[dst]
				powered[dst] = 0
				_height_velocity[dst] = 0.0
				_delta_heights[dst] = 0.0
				_vertices[dst].y = h
				_collision_heights[dst] = h * inv_cell
			x += x_step
		z += z_step

	if _erupt_active:
		var kept_indices := PackedInt32Array()
		var kept_start_h := PackedFloat32Array()
		var kept_delta_h := PackedFloat32Array()
		var min_x: int = gs
		var max_x: int = -1
		var min_z: int = gs
		var max_z: int = -1
		for i: int in range(_erupt_indices.size()):
			var old_idx: int = _erupt_indices[i]
			var new_x: int = (old_idx % gs) + shift_x
			var new_z: int = (old_idx / gs) + shift_z
			if new_x < 0 or new_x >= gs or new_z < 0 or new_z >= gs:
				continue
			kept_indices.append(new_z * gs + new_x)
			kept_start_h.append(_erupt_start_h[i] + dy_shift)
			kept_delta_h.append(_erupt_delta_h[i])
			if new_x < min_x: min_x = new_x
			if new_x > max_x: max_x = new_x
			if new_z < min_z: min_z = new_z
			if new_z > max_z: max_z = new_z
		if kept_indices.is_empty():
			_clear_sculpt_eruption()
		else:
			_erupt_indices = kept_indices
			_erupt_start_h = kept_start_h
			_erupt_delta_h = kept_delta_h
			_erupt_min_x = min_x
			_erupt_max_x = max_x
			_erupt_min_z = min_z
			_erupt_max_z = max_z

	if _active_max_x >= _active_min_x and _active_max_z >= _active_min_z:
		var nx0: int = _active_min_x + shift_x
		var nx1: int = _active_max_x + shift_x
		var nz0: int = _active_min_z + shift_z
		var nz1: int = _active_max_z + shift_z
		if nx1 < 0 or nx0 >= gs or nz1 < 0 or nz0 >= gs:
			_clear_active_rect()
		else:
			_active_min_x = clampi(nx0, 0, gs - 1)
			_active_max_x = clampi(nx1, 0, gs - 1)
			_active_min_z = clampi(nz0, 0, gs - 1)
			_active_max_z = clampi(nz1, 0, gs - 1)

	var shift := Vector3(float(shift_x) * cell_size, dy_shift, float(shift_z) * cell_size)
	apply_world_origin_shift(shift)
	set_world_origin_offset(_world_origin_offset - shift)
	# Only recompute normals & vertex colors on newly exposed edge strips (+1 seam cell), saving ~80% CPU!
	if shift_z > 0:
		_recompute_normals_and_colors_region(0, gs - 1, 0, mini(shift_z + 1, gs - 1))
	elif shift_z < 0:
		_recompute_normals_and_colors_region(0, gs - 1, maxi(gs + shift_z - 2, 0), gs - 1)
	if shift_x > 0:
		_recompute_normals_and_colors_region(0, mini(shift_x + 1, gs - 1), 0, gs - 1)
	elif shift_x < 0:
		_recompute_normals_and_colors_region(maxi(gs + shift_x - 2, 0), gs - 1, 0, gs - 1)

	_refresh_render_mesh(Rect2i(0, 0, gs, gs))
	_mesh_version += 1
	_heightmap_shape.map_data = _collision_heights
	_collision_dirty = false
	_clear_mesh_dirty_rect()
	is_dirty = false


func apply_world_origin_shift(offset: Vector3) -> void:
	if not _pending_parametric_spec.is_empty():
		clear_sculpt_preview()
	var limit := _half_span + 30.0
	for magnet: SculptedMagnetBody in _sculpted_magnets.duplicate():
		magnet.shift_local(offset)
		if magnet.aabb.position.x > limit or magnet.aabb.end.x < -limit \
				or magnet.aabb.position.z > limit or magnet.aabb.end.z < -limit:
			_remove_sculpted_magnet(magnet)


func _recompute_normals_and_colors_region(min_x: int, max_x: int, min_z: int, max_z: int) -> void:
	var gs: int = grid_size
	var two_cell: float = cell_size * 2.0
	var x0: int = clampi(min_x, 0, gs - 1)
	var x1: int = clampi(max_x, 0, gs - 1)
	var z0: int = clampi(min_z, 0, gs - 1)
	var z1: int = clampi(max_z, 0, gs - 1)
	for rz: int in range(z0, z1 + 1):
		var row: int = rz * gs
		var row_m: int = maxi(rz - 1, 0) * gs
		var row_p: int = mini(rz + 1, gs - 1) * gs
		for rx: int in range(x0, x1 + 1):
			var xm: int = maxi(rx - 1, 0)
			var xp: int = mini(rx + 1, gs - 1)
			var idx: int = row + rx
			var h_l: float = heights[row + xm]
			var h_r: float = heights[row + xp]
			var h_d: float = heights[row_m + rx]
			var h_u: float = heights[row_p + rx]
			var normal: Vector3 = Vector3(h_l - h_r, two_cell, h_d - h_u).normalized()
			_normals[idx] = normal
			if not render_terrain:
				continue
			var mag: float = magnetized[idx]
			var mag_edge: float = 0.0
			if mag >= 0.5:
				var neighbor_min_mag: float = minf(
					minf(magnetized[row + xm], magnetized[row + xp]),
					minf(magnetized[row_m + rx], magnetized[row_p + rx])
				)
				if neighbor_min_mag < 0.5:
					mag_edge = 1.0
				else:
					mag_edge = clampf((1.0 - normal.y) * 0.85, 0.0, 0.6)
			var slope_shade: float = clampf(0.45 + normal.y * 0.55, 0.25, 1.0)
			_colors[idx] = Color(mag, mag_edge, slope_shade, float(powered[idx]))
			_uv2s[idx] = Vector2(hardened[idx], clampf(unstable[idx], 0.0, 1.0))


func reset_terrain() -> void:
	clear_vertical_wall_preview()
	heights.fill(0.0)
	magnetized.fill(0.0)
	_finish_terrain_preset(false)


func set_terrain_preset(elevation: Callable, magnetize_fn: Callable = Callable()) -> void:
	var has_magnetization: bool = magnetize_fn.is_valid()
	for z: int in range(grid_size):
		for x: int in range(grid_size):
			var world: Vector3 = to_global(Vector3(x * cell_size - _half_span, 0.0, z * cell_size - _half_span))
			var idx: int = z * grid_size + x
			heights[idx] = clampf(elevation.call(world.x, world.z), minimum_height, maximum_height)
			magnetized[idx] = 1.0 if has_magnetization and bool(magnetize_fn.call(world.x, world.z)) else 0.0
	_finish_terrain_preset(power_network_enabled)


func restore_terrain_preset() -> void:
	heights = _baseline_heights.duplicate()
	magnetized = _baseline_magnetized.duplicate()
	_finish_terrain_preset(power_network_enabled, false)


func _finish_terrain_preset(recompute_power: bool, replace_baseline: bool = true) -> void:
	for magnet: SculptedMagnetBody in _sculpted_magnets.duplicate():
		_remove_sculpted_magnet(magnet)
	for wall: VerticalMagneticWall in _vertical_walls.duplicate():
		_remove_vertical_wall(wall)
	hardened.fill(0.0)
	unstable.fill(0.0)
	_uv2s.fill(Vector2.ZERO)
	if replace_baseline:
		_baseline_heights = heights.duplicate()
		_baseline_magnetized = magnetized.duplicate()
	clear_sculpt_preview()
	_clear_sculpt_eruption()
	end_magnetic_lift()
	update_vacuum_visual(false, Vector3.ZERO, Vector3.ZERO, 0.0)
	update_brush_indicator(false, Vector3.ZERO, 0.0, 0)
	_delta_heights.fill(0.0)
	_height_velocity.fill(0.0)
	_just_raised = false
	_clear_active_rect()
	has_active_sand = false
	active_collapse_intensity = 0.0
	_power_dirty = false
	_collision_cooldown = 0
	_magnetize_particles.emitting = false
	_avalanche_particles.emitting = false
	_demagnetize_particles.emitting = false
	if recompute_power:
		_recompute_power_network()
	else:
		powered.fill(0)
		_prev_powered.fill(0)
		if is_gate_powered:
			is_gate_powered = false
			power_circuit_changed.emit(false)
	_rebuild_mesh_region(0, grid_size - 1, 0, grid_size - 1, true)
	_clear_mesh_dirty_rect()
	is_dirty = false


func is_within_bounds(world_pos: Vector3) -> bool:
	var local_pos: Vector3 = to_local(world_pos)
	return absf(local_pos.x) <= _half_span and absf(local_pos.z) <= _half_span


func get_height_at_world_pos(world_pos: Vector3) -> float:
	if not world_pos.is_finite():
		return global_position.y
	var xz := _vector_local_xz(world_pos)
	var height := _sample_base_height_local(xz)
	for magnet in _sculpted_magnets:
		height = maxf(height, magnet.sample_height_local(xz))
	return global_position.y + height


func get_sculpt_surface_height_at_world_pos(world_pos: Vector3, ref_y: float = INF) -> float:
	var sand_y := get_height_at_world_pos(world_pos)
	if not is_inside_tree() or get_world_3d() == null or not world_pos.is_finite():
		return sand_y
	var ray_top := minf(ref_y + 4.0, sand_y + 80.0) if is_finite(ref_y) else sand_y + 80.0
	if ray_top <= sand_y + 0.05:
		return sand_y
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(world_pos.x, ray_top, world_pos.z),
		Vector3(world_pos.x, sand_y - 0.5, world_pos.z), 1, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var collider := hit.get("collider") as Node
	if collider != null and collider.is_in_group("arena_setpiece") and hit.get("normal", Vector3.ZERO).y >= 0.35:
		return maxf(sand_y, float(hit.position.y))
	return sand_y


func _sample_base_height_local(local_pos: Vector2) -> float:
	if not local_pos.is_finite() or heights.is_empty():
		return 0.0
	var gx: float = clampf((local_pos.x + _half_span) / cell_size, 0.0, float(grid_size - 1))
	var gz: float = clampf((local_pos.y + _half_span) / cell_size, 0.0, float(grid_size - 1))

	var x0: int = clampi(int(floor(gx)), 0, grid_size - 1)
	var z0: int = clampi(int(floor(gz)), 0, grid_size - 1)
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
	return lerpf(hx0, hx1, fz)


func get_normal_at_world_pos(world_pos: Vector3) -> Vector3:
	if not world_pos.is_finite() or heights.is_empty():
		return Vector3.UP
	var local_pos: Vector3 = to_local(world_pos)
	var x: int = clampi(int(round((local_pos.x + _half_span) / cell_size)), 0, grid_size - 1)
	var z: int = clampi(int(round((local_pos.z + _half_span) / cell_size)), 0, grid_size - 1)

	var xm: int = maxi(x - 1, 0)
	var xp: int = mini(x + 1, grid_size - 1)
	var zm: int = maxi(z - 1, 0)
	var zp: int = mini(z + 1, grid_size - 1)

	var h_l: float = heights[z * grid_size + xm]
	var h_r: float = heights[z * grid_size + xp]
	var h_d: float = heights[zm * grid_size + x]
	var h_u: float = heights[zp * grid_size + x]

	var span_x: float = float(maxi(xp - xm, 1)) * cell_size
	var span_z: float = float(maxi(zp - zm, 1)) * cell_size
	return Vector3((h_l - h_r) / span_x, 1.0, (h_d - h_u) / span_z).normalized()


func get_smooth_normal_at_world_pos(world_pos: Vector3, sample_radius: float = 0.55) -> Vector3:
	if not _sculpted_magnets.is_empty():
		var xz := _vector_local_xz(world_pos)
		var best_y := _sample_base_height_local(xz) + 0.05
		var best: SculptedMagnetBody
		for magnet in _sculpted_magnets:
			var y := magnet.sample_height_local(xz)
			if y > best_y:
				best_y = y
				best = magnet
		if best != null:
			return (global_basis * best.sample_normal_local(xz)).normalized()
	var x_offset: Vector3 = Vector3.RIGHT * sample_radius
	var z_offset: Vector3 = Vector3.BACK * sample_radius
	var normal: Vector3 = get_normal_at_world_pos(world_pos) * 2.0
	normal += get_normal_at_world_pos(world_pos + x_offset) + get_normal_at_world_pos(world_pos - x_offset)
	normal += get_normal_at_world_pos(world_pos + z_offset) + get_normal_at_world_pos(world_pos - z_offset)
	return Vector3.UP if normal.is_zero_approx() else normal.normalized()


func get_surface_velocity_at_world_pos(world_pos: Vector3) -> Vector3:
	var local_pos: Vector3 = to_local(world_pos)
	var x: int = clampi(int(round((local_pos.x + _half_span) / cell_size)), 0, grid_size - 1)
	var z: int = clampi(int(round((local_pos.z + _half_span) / cell_size)), 0, grid_size - 1)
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
	if _sculpted_magnet_at(world_pos, 0.85) != null:
		return true
	var local_pos: Vector3 = to_local(world_pos)
	var gx: int = clampi(int(round((local_pos.x + _half_span) / cell_size)), 0, grid_size - 1)
	var gz: int = clampi(int(round((local_pos.z + _half_span) / cell_size)), 0, grid_size - 1)
	return magnetized[gz * grid_size + gx] >= 0.5


func _spawn_preset_magnet_body(spec: Dictionary, state: int) -> SculptedMagnetBody:
	var magnet := SculptedMagnetBody.new()
	magnet.is_preset = true
	magnet.build(spec, self, terrain_mesh.material_override, render_terrain)
	magnet.set_magnet_state(state)
	add_child(magnet)
	_sculpted_magnets.append(magnet)
	return magnet


func spawn_magnet_pillar(world_pos: Vector3, radius: float = 3.8, height: float = 5.0) -> Dictionary:
	var local_pos := to_local(world_pos)
	if absf(local_pos.x) > _half_span or absf(local_pos.z) > _half_span or radius <= 0.0:
		return {"ok": false}
	if use_parametric_sculpt_meshes:
		var center := Vector2(local_pos.x, local_pos.z)
		var base_y := _sample_base_height_local(center)
		_spawn_preset_magnet_body({
			"kind": SculptedMagnetBody.Kind.SPIRE,
			"center_xz": center,
			"base_y": base_y,
			"radius": radius,
			"height": height,
			"power": 1.15,
		}, SculptedMagnetBody.MagnetState.RAW)
		return {"ok": true, "center": world_pos}

	var center := Vector2(local_pos.x, local_pos.z)
	var changed := PackedInt32Array()
	for idx in _cells_in_radius(center, radius):
		var dist := center.distance_to(Vector2(_vertices[idx].x, _vertices[idx].z))
		var t := clampf(dist / maxf(radius, 0.1), 0.0, 1.0)
		var profile := 1.0 - smoothstep(0.42, 1.0, t)
		if profile <= 0.02:
			continue
		var target_h := clampf(_baseline_heights[idx] + height * profile, minimum_height, maximum_height)
		heights[idx] = maxf(heights[idx], target_h)
		magnetized[idx] = 1.0
		hardened[idx] = 0.0
		unstable[idx] = 0.0
		_uv2s[idx] = Vector2.ZERO
		_height_velocity[idx] = 0.0
		_delta_heights[idx] = 0.0
		changed.append(idx)

	if changed.is_empty():
		return {"ok": false}
	_power_dirty = true
	_rebuild_magnet_cells(changed, true)
	return {"ok": true, "center": world_pos}


func spawn_hardened_spire(world_pos: Vector3, radius: float = 12.0, height: float = 28.0) -> Dictionary:
	var local_pos := to_local(world_pos)
	if absf(local_pos.x) > _half_span or absf(local_pos.z) > _half_span or radius <= 0.0 or height <= 0.0:
		return {"ok": false}
	if use_parametric_sculpt_meshes:
		var center := Vector2(local_pos.x, local_pos.z)
		var base_y := _sample_base_height_local(center)
		_spawn_preset_magnet_body({
			"kind": SculptedMagnetBody.Kind.SPIRE,
			"center_xz": center,
			"base_y": base_y,
			"radius": radius,
			"height": height,
			"power": 1.85,
		}, SculptedMagnetBody.MagnetState.HARDENED)
		return {"ok": true, "center": world_pos}
	var center := Vector2(local_pos.x, local_pos.z)
	var changed := PackedInt32Array()
	for idx in _cells_in_radius(center, radius):
		var t := clampf(center.distance_to(Vector2(_vertices[idx].x, _vertices[idx].z)) / radius, 0.0, 1.0)
		var c := 0.5 + 0.5 * cos(t * PI)
		var profile := pow(c, 1.85)
		if profile <= 0.004:
			continue
		_raise_hardened_cell(idx, height * profile)
		changed.append(idx)

	if changed.is_empty():
		return {"ok": false}
	var smoothed := _smooth_hardened_cells(changed, 4)
	_power_dirty = true
	_rebuild_magnet_cells(smoothed, true)
	return {"ok": true, "center": world_pos}


func spawn_hardened_arc_wall(center_pos: Vector3, bearing_rad: float, arc_radius: float = 48.0,
		arc_span_rad: float = 1.32, height: float = 20.0, wall_thickness: float = 10.5) -> Dictionary:
	if arc_radius <= 0.0 or arc_span_rad <= 0.0 or height <= 0.0 or wall_thickness <= 0.0:
		return {"ok": false}
	var local_pos := to_local(center_pos)
	var center := Vector2(local_pos.x, local_pos.z)
	var half_span := minf(arc_span_rad * 0.5, PI)
	if use_parametric_sculpt_meshes:
		var spine_xz := PackedVector2Array()
		var spine_base_y := PackedFloat32Array()
		const PRESET_ARC_POINTS := 18
		for i in range(PRESET_ARC_POINTS + 1):
			var ang := lerpf(bearing_rad - half_span, bearing_rad + half_span, float(i) / float(PRESET_ARC_POINTS))
			var pt := center + Vector2(cos(ang), sin(ang)) * arc_radius
			spine_xz.append(pt)
			spine_base_y.append(_sample_base_height_local(pt))
		_spawn_preset_magnet_body({
			"kind": SculptedMagnetBody.Kind.ARC_WALL,
			"spine_xz": spine_xz,
			"spine_base_y": spine_base_y,
			"wall_height": height,
			"curve_sign": 1.0,
			"half_thickness": wall_thickness * 0.42,
		}, SculptedMagnetBody.MagnetState.HARDENED)
		return {"ok": true, "center": center_pos}
	var changed := PackedInt32Array()
	for idx in _cells_in_radius(center, arc_radius + wall_thickness + cell_size * 2.0):
		var offset := Vector2(_vertices[idx].x, _vertices[idx].z) - center
		var radial_t := absf(offset.length() - arc_radius) / wall_thickness
		var angle := absf(wrapf(offset.angle() - bearing_rad, -PI, PI))
		if radial_t >= 1.0 or angle >= half_span:
			continue
		var end_t := clampf((angle - half_span * 0.55) / maxf(half_span * 0.45, 0.001), 0.0, 1.0)
		var end_taper := pow(0.5 + 0.5 * cos(end_t * PI), 1.35)
		# C2-smooth raised cosine foot so the base blends seamlessly into the bowl floor.
		var radial_profile := pow(0.5 + 0.5 * cos(radial_t * PI), 1.65)
		var profile := end_taper * radial_profile
		if profile <= 0.004:
			continue
		_raise_hardened_cell(idx, height * profile)
		changed.append(idx)

	if changed.is_empty():
		return {"ok": false}
	var smoothed := _smooth_hardened_cells(changed, 5)
	_power_dirty = true
	_rebuild_magnet_cells(smoothed, true)
	return {"ok": true, "center": center_pos}


func _smooth_hardened_cells(cells: PackedInt32Array, passes: int = 3) -> PackedInt32Array:
	if cells.is_empty() or passes <= 0:
		return cells
	var gs: int = grid_size
	var included := PackedByteArray()
	included.resize(_vertex_count)
	var region := PackedInt32Array()
	for idx: int in cells:
		if included[idx] == 0:
			included[idx] = 1
			region.append(idx)
	# Expand 2 border rings so the foot transition onto the crater floor is also smoothed.
	var ring_start := 0
	for _ring in range(2):
		var ring_end := region.size()
		for cursor in range(ring_start, ring_end):
			for nb in _neighbor_cells(region[cursor]):
				if included[nb] == 0:
					included[nb] = 1
					region.append(nb)
		ring_start = ring_end

	var temp_rise := PackedFloat32Array()
	temp_rise.resize(region.size())
	for _pass in range(passes):
		for i: int in range(region.size()):
			var idx: int = region[i]
			var x: int = idx % gs
			var z: int = idx / gs
			var xm: int = maxi(x - 1, 0)
			var xp: int = mini(x + 1, gs - 1)
			var zm: int = maxi(z - 1, 0)
			var zp: int = mini(z + 1, gs - 1)
			var r_c: float = heights[idx] - _baseline_heights[idx]
			var r_l: float = heights[z * gs + xm] - _baseline_heights[z * gs + xm]
			var r_r: float = heights[z * gs + xp] - _baseline_heights[z * gs + xp]
			var r_d: float = heights[zm * gs + x] - _baseline_heights[zm * gs + x]
			var r_u: float = heights[zp * gs + x] - _baseline_heights[zp * gs + x]
			var r_dl: float = heights[zm * gs + xm] - _baseline_heights[zm * gs + xm]
			var r_dr: float = heights[zm * gs + xp] - _baseline_heights[zm * gs + xp]
			var r_ul: float = heights[zp * gs + xm] - _baseline_heights[zp * gs + xm]
			var r_ur: float = heights[zp * gs + xp] - _baseline_heights[zp * gs + xp]
			var avg_rise: float = (r_c * 4.0 + (r_l + r_r + r_d + r_u) * 2.0 + (r_dl + r_dr + r_ul + r_ur)) / 16.0
			temp_rise[i] = maxf(avg_rise, 0.0)
		for i: int in range(region.size()):
			var idx: int = region[i]
			heights[idx] = clampf(_baseline_heights[idx] + temp_rise[i], minimum_height, maximum_height)
	return region


func _raise_hardened_cell(idx: int, rise: float) -> void:
	var target_height := clampf(_baseline_heights[idx] + rise, minimum_height, maximum_height)
	heights[idx] = maxf(heights[idx], target_height)
	magnetized[idx] = 1.0
	hardened[idx] = 1.0
	unstable[idx] = 0.0
	_uv2s[idx] = Vector2(1.0, 0.0)
	_height_velocity[idx] = 0.0
	_delta_heights[idx] = 0.0


func get_magnet_body_at(world_pos: Vector3, search_radius: float = 2.2) -> SculptedMagnetBody:
	return _sculpted_magnet_at(world_pos, search_radius)


func set_magnet_state_at(world_pos: Vector3, state: int, search_radius: float = 2.2) -> bool:
	var magnet := get_magnet_body_at(world_pos, search_radius)
	if magnet == null:
		return false
	var previous := magnet.get_magnet_state()
	magnet.set_magnet_state(state)
	if magnet.get_magnet_state() != previous:
		dispatch_magnet_event(BuildEvents.HOOK_ON_TRANSMUTE, world_pos, magnet, previous)
	return magnet.get_magnet_state() == state


func dispatch_magnet_event(hook: StringName, at: Vector3, magnet: Node, previous: int = 0, state: int = 0) -> void:
	if not is_instance_valid(build_player):
		return
	var ctx := BuildContext.new()
	ctx.player = build_player
	ctx.sand = self
	ctx.pos = at
	ctx.magnet_body = magnet
	ctx.prev_magnet_state = previous
	ctx.magnet_state = magnet.get_magnet_state() if magnet != null else state
	build_player.get_build_event_bus().dispatch(hook, ctx)


func get_build_magnet_state(at: Vector3, body: Object = null) -> int:
	var magnet: SculptedMagnetBody = body as SculptedMagnetBody if body is SculptedMagnetBody else _sculpted_magnet_at(at, 1.8)
	if magnet != null:
		return magnet.get_magnet_state()
	if is_hardened_at_world_pos(at, 1.4):
		return SculptedMagnetBody.MagnetState.HARDENED
	if is_unstable_at_world_pos(at, 1.4):
		return SculptedMagnetBody.MagnetState.VOLATILE
	return SculptedMagnetBody.MagnetState.RAW


func _sculpted_magnet_at(world_pos: Vector3, search_radius: float) -> SculptedMagnetBody:
	if _sculpted_magnets.is_empty():
		return null
	var local := to_local(world_pos)
	var best: SculptedMagnetBody
	var distance := search_radius
	for magnet in _sculpted_magnets:
		var contact := magnet.closest_point_and_normal_local(local, distance)
		if contact.hit:
			best = magnet
			distance = sqrt(contact.dist_sq)
	return best


func _remove_sculpted_magnet(magnet: SculptedMagnetBody) -> void:
	_sculpted_magnets.erase(magnet)
	remove_child(magnet)
	magnet.queue_free()


func find_raised_magnet_pos(hit_pos: Vector3, search_radius: float = 2.6) -> Vector3:
	var wall := _vertical_wall_at(hit_pos)
	if wall != null:
		return wall.closest_point(hit_pos)
	var magnet := _sculpted_magnet_at(hit_pos, search_radius)
	if magnet != null:
		return to_global(magnet.closest_point_and_normal_local(to_local(hit_pos)).point)
	var local_pos := to_local(hit_pos)
	var center := Vector2(local_pos.x, local_pos.z)
	var best := Vector3.INF
	var best_distance := INF
	for idx in _cells_in_radius(center, search_radius):
		if magnetized[idx] < 0.45 or heights[idx] <= _baseline_heights[idx] + 0.25:
			continue
		var surface := to_global(Vector3(_vertices[idx].x, heights[idx], _vertices[idx].z))
		var distance := center.distance_squared_to(Vector2(_vertices[idx].x, _vertices[idx].z))
		if best == Vector3.INF or surface.y > best.y or (surface.y == best.y and distance < best_distance):
			best = surface
			best_distance = distance
	return best


func is_magnet_within_boost_radius(hit_pos: Vector3, ref_world_pos: Vector3, radius: float) -> bool:
	var wall := _vertical_wall_at(hit_pos)
	if wall != null:
		var chest := ref_world_pos + Vector3.UP * 0.8
		return wall.closest_point(chest).distance_squared_to(chest) <= radius * radius
	var magnet := _sculpted_magnet_at(hit_pos, 2.6)
	if magnet != null:
		return magnet.closest_point_and_normal_local(to_local(ref_world_pos + Vector3.UP * 0.8), radius).hit
	var wall_pos := find_raised_magnet_pos(hit_pos)
	if not wall_pos.is_finite():
		return false

	var capsule_top := ref_world_pos + Vector3.UP * 1.6
	var radius_squared := radius * radius
	var closest := Geometry3D.get_closest_point_to_segment(wall_pos, ref_world_pos, capsule_top)
	if wall_pos.distance_squared_to(closest) <= radius_squared:
		return true
	var search_limit := radius + 16.0
	if wall_pos.distance_squared_to(ref_world_pos) > search_limit * search_limit:
		return false

	for idx in _collect_raised_magnet_cluster(wall_pos, 14.0):
		if magnetized[idx] < 0.4 or heights[idx] <= _baseline_heights[idx] + 0.15:
			continue
		var surface := to_global(Vector3(_vertices[idx].x, heights[idx], _vertices[idx].z))
		closest = Geometry3D.get_closest_point_to_segment(surface, ref_world_pos, capsule_top)
		if surface.distance_squared_to(closest) <= radius_squared:
			return true
	return false


func is_unstable_at_world_pos(world_pos: Vector3, search_radius: float = 2.4) -> bool:
	var wall := _vertical_wall_at(world_pos)
	if wall != null:
		return wall.unstable
	var magnet := _sculpted_magnet_at(world_pos, search_radius)
	if magnet != null:
		return magnet.unstable
	var local_pos := to_local(world_pos)
	for idx in _cells_in_radius(Vector2(local_pos.x, local_pos.z), search_radius):
		if unstable[idx] >= 0.5 and magnetized[idx] >= 0.4:
			return true
	return false


func _collect_raised_magnet_cluster(world_pos: Vector3, max_radius: float = 14.0) -> PackedInt32Array:
	var local_pos := to_local(world_pos)
	var center := Vector2(local_pos.x, local_pos.z)
	var seed := -1
	var nearest := INF
	for idx in _cells_in_radius(center, 2.6):
		if magnetized[idx] < 0.4 or heights[idx] <= _baseline_heights[idx] + 0.15:
			continue
		var distance := center.distance_squared_to(Vector2(_vertices[idx].x, _vertices[idx].z))
		if distance < nearest:
			seed = idx
			nearest = distance

	var cluster := PackedInt32Array()
	if seed < 0:
		return cluster

	var visited := PackedByteArray()
	visited.resize(_vertex_count)
	visited[seed] = 1
	cluster.append(seed)
	var seed_xz := Vector2(_vertices[seed].x, _vertices[seed].z)
	var radius_squared := maxf(max_radius, 0.0) ** 2
	var head := 0
	while head < cluster.size():
		var idx := cluster[head]
		head += 1
		for neighbor in _neighbor_cells(idx):
			if visited[neighbor]:
				continue
			visited[neighbor] = 1
			if magnetized[neighbor] < 0.4 or heights[neighbor] <= _baseline_heights[neighbor] + 0.08:
				continue
			var xz := Vector2(_vertices[neighbor].x, _vertices[neighbor].z)
			if xz.distance_squared_to(seed_xz) <= radius_squared:
				cluster.append(neighbor)
	return cluster


func is_hardened_at_world_pos(world_pos: Vector3, search_radius: float = 2.4) -> bool:
	var wall := _vertical_wall_at(world_pos)
	if wall != null:
		return wall.hardened
	var magnet := _sculpted_magnet_at(world_pos, search_radius)
	if magnet != null:
		return magnet.hardened
	var local := to_local(world_pos)
	for idx in _cells_in_radius(Vector2(local.x, local.z), search_radius):
		if hardened[idx] >= 0.5 and magnetized[idx] >= 0.4:
			return true
	return false


func is_hardened_magnet_cluster(world_pos: Vector3, max_radius: float = 14.0) -> bool:
	var wall := _vertical_wall_at(world_pos)
	if wall != null:
		return wall.hardened
	var magnet := _sculpted_magnet_at(world_pos, minf(max_radius, 2.2))
	if magnet != null:
		return magnet.hardened
	return _is_hardened_cluster(_collect_raised_magnet_cluster(world_pos, max_radius))


func _is_hardened_cluster(cluster: PackedInt32Array) -> bool:
	if cluster.is_empty():
		return false
	if hardened[cluster[0]] >= 0.5:
		return true
	var count := 0
	for idx in cluster:
		if hardened[idx] >= 0.5:
			count += 1
	return float(count) >= float(cluster.size()) * 0.35


func set_magnetized_cluster_hardened(world_pos: Vector3, state: bool, max_radius: float = 14.0) -> Dictionary:
	var wall := _vertical_wall_at(world_pos)
	if wall != null:
		wall.hardened = state
		if state:
			wall.unstable = false
		wall.update_magnetic_finish()
		return {"ok": true, "hardened": state, "cell_count": 1, "origin": wall.global_position, "radius": 3.0}
	var magnet := _sculpted_magnet_at(world_pos, minf(max_radius, 2.2))
	if magnet != null:
		magnet.set_magnetic_state(state, magnet.unstable and not state)
		return {"ok": true, "hardened": state, "cell_count": 1,
			"origin": magnet.global_position, "radius": magnet.approx_radius}
	var cluster := _collect_raised_magnet_cluster(world_pos, max_radius)
	if cluster.is_empty():
		return {"ok": false, "hardened": false, "cell_count": 0, "origin": world_pos, "radius": 0.0}
	var origin := to_global(_vertices[cluster[0]])
	var radius := 0.0
	for idx in cluster:
		hardened[idx] = 1.0 if state else 0.0
		_uv2s[idx].x = hardened[idx]
		if state:
			unstable[idx] = 0.0
		var offset := to_global(_vertices[idx]) - origin
		radius = maxf(radius, Vector2(offset.x, offset.z).length())
	_rebuild_magnet_cells(cluster, false, true)
	return {"ok": true, "hardened": state, "cell_count": cluster.size(), "origin": origin, "radius": radius}


func mark_magnetized_cluster_unstable(world_pos: Vector3, max_radius: float = 14.0) -> int:
	var wall := _vertical_wall_at(world_pos)
	if wall != null:
		if wall.hardened:
			return 0
		wall.unstable = true
		wall.update_magnetic_finish()
		return 1
	var magnet := _sculpted_magnet_at(world_pos, minf(max_radius, 2.4))
	if magnet != null:
		if magnet.hardened:
			return 0
		magnet.set_magnetic_state(false, true)
		return 1
	var cluster := _collect_raised_magnet_cluster(world_pos, max_radius)
	if cluster.is_empty():
		var local_pos := to_local(world_pos)
		for idx in _cells_in_radius(Vector2(local_pos.x, local_pos.z), 2.6):
			if magnetized[idx] >= 0.4 and heights[idx] > _baseline_heights[idx] + 0.12:
				cluster.append(idx)
	if cluster.is_empty() or _is_hardened_cluster(cluster):
		return 0

	var marked := 0
	for idx in cluster:
		if hardened[idx] >= 0.5:
			continue
		marked += 1
		unstable[idx] = 1.0
		_uv2s[idx].y = 1.0
	_rebuild_magnet_cells(cluster, false)
	return marked


func shatter_magnet_cluster_at_world_pos(world_pos: Vector3, max_radius: float = 14.0, ref_world_pos: Vector3 = Vector3.INF) -> Dictionary:
	var wall := _vertical_wall_at(world_pos)
	if wall != null:
		return shatter_vertical_magnetic_wall(wall, ref_world_pos)
	var magnet := _sculpted_magnet_at(world_pos, minf(max_radius, 2.4))
	if magnet != null:
		if magnet.hardened:
			return {"shattered": false, "blocked_by_hardened": true}
		var reference := ref_world_pos + Vector3.UP * 0.8 if ref_world_pos.is_finite() else world_pos
		var surface := magnet.closest_point_and_normal_local(to_local(reference))
		var result := {"shattered": true, "origin": magnet.global_position,
			"volume": magnet.approx_volume, "radius": magnet.approx_radius, "cell_count": 24,
			"surface_normal": (global_basis * surface.normal).normalized(),
			"closest_surface_pos": to_global(surface.point), "closest_surface_dist": sqrt(surface.dist_sq)}
		_remove_sculpted_magnet(magnet)
		magnet_shattered.emit(result.origin, result.volume)
		return result
	var cluster := _collect_raised_magnet_cluster(world_pos, max_radius)
	if cluster.is_empty():
		return {"shattered": false}
	if _is_hardened_cluster(cluster):
		return {"shattered": false, "blocked_by_hardened": true}

	var expanded := PackedInt32Array()
	var included := PackedByteArray()
	included.resize(_vertex_count)
	for idx in cluster:
		if hardened[idx] < 0.5:
			expanded.append(idx)
			included[idx] = 1
	var ring_start := 0
	for ring in range(2):
		var ring_end := expanded.size()
		for cursor in range(ring_start, ring_end):
			for neighbor in _neighbor_cells(expanded[cursor]):
				if included[neighbor] or hardened[neighbor] >= 0.5:
					continue
				if (heights[neighbor] > _baseline_heights[neighbor] + 0.005
						or unstable[neighbor] > 0.0
						or magnetized[neighbor] > _baseline_magnetized[neighbor] + 0.05):
					included[neighbor] = 1
					expanded.append(neighbor)
		ring_start = ring_end

	var result := {}
	if ref_world_pos.is_finite():
		result = _get_shatter_surface(expanded, ref_world_pos)

	var volume := 0.0
	var weighted_xz := Vector2.ZERO
	var weight_sum := 0.0
	var max_base_y := -INF
	var peak_rise := 0.0
	for idx in expanded:
		var rise := heights[idx] - _baseline_heights[idx]
		var cell_volume := rise * cell_size * cell_size
		volume += cell_volume
		var base := to_global(Vector3(_vertices[idx].x, _baseline_heights[idx], _vertices[idx].z))
		var weight := maxf(cell_volume, 0.0)
		weighted_xz += Vector2(base.x, base.z) * weight
		weight_sum += weight
		max_base_y = maxf(max_base_y, base.y)
		peak_rise = maxf(peak_rise, rise)

		heights[idx] = _baseline_heights[idx]
		magnetized[idx] = _baseline_magnetized[idx]
		unstable[idx] = 0.0
		_uv2s[idx].y = 0.0
		_height_velocity[idx] = 0.0
		_delta_heights[idx] = 0.0

	var center := weighted_xz / weight_sum
	var origin := Vector3(center.x, max_base_y + peak_rise * 0.55, center.y)
	var radius := 0.0
	for idx in expanded:
		var base := to_global(Vector3(_vertices[idx].x, _baseline_heights[idx], _vertices[idx].z))
		radius = maxf(radius, center.distance_to(Vector2(base.x, base.z)))

	_power_dirty = true
	_rebuild_magnet_cells(expanded, true)
	result.merge({
		"shattered": true,
		"origin": origin,
		"volume": maxf(volume, 0.5),
		"radius": maxf(radius, 1.5),
		"cell_count": expanded.size(),
	})
	magnet_shattered.emit(result.origin, result.volume)
	return result


func _get_shatter_surface(expanded: PackedInt32Array, ref_world_pos: Vector3) -> Dictionary:
	var raised := PackedInt32Array()
	for idx in expanded:
		if magnetized[idx] >= 0.4 and heights[idx] > _baseline_heights[idx] + 0.15:
			raised.append(idx)

	var candidates := expanded if raised.is_empty() else raised
	var nearest_idx := candidates[0]
	var nearest_pos := Vector3.ZERO
	var min_dist_sq := INF
	var seg_low_y := ref_world_pos.y + 0.35
	var seg_high_y := ref_world_pos.y + 1.6
	for idx in candidates:
		var p := to_global(Vector3(_vertices[idx].x, heights[idx], _vertices[idx].z))
		var player_pt := Vector3(ref_world_pos.x, clampf(p.y, seg_low_y, seg_high_y), ref_world_pos.z)
		var dist_sq := p.distance_squared_to(player_pt)
		if dist_sq < min_dist_sq:
			min_dist_sq = dist_sq
			nearest_idx = idx
			nearest_pos = p

	var foot_dist_sq := min_dist_sq
	for idx in candidates:
		var p := to_global(Vector3(_vertices[idx].x, heights[idx], _vertices[idx].z))
		var player_pt := Vector3(ref_world_pos.x, clampf(p.y, ref_world_pos.y, seg_high_y), ref_world_pos.z)
		foot_dist_sq = minf(foot_dist_sq, p.distance_squared_to(player_pt))

	var normal_sum := Vector3.ZERO
	var local_peak_rise := heights[nearest_idx] - _baseline_heights[nearest_idx]
	var basis := global_basis
	var player_center := ref_world_pos + Vector3.UP * 0.9
	var away_dir := (player_center - nearest_pos).normalized()
	if away_dir.is_zero_approx():
		away_dir = Vector3.UP
	var away_horizontal := Vector3(away_dir.x, 0.0, away_dir.z)

	var wall_horiz_normal_sum := Vector3.ZERO
	for idx in candidates:
		var p := to_global(Vector3(_vertices[idx].x, heights[idx], _vertices[idx].z))
		var dist_sq := p.distance_squared_to(nearest_pos)
		var wn := (basis * _normals[idx]).normalized()
		if dist_sq <= 2.0 * 2.0:
			normal_sum += wn / (0.25 + dist_sq)
		if dist_sq <= 6.5 * 6.5:
			local_peak_rise = maxf(local_peak_rise, heights[idx] - _baseline_heights[idx])
		if dist_sq <= 2.8 * 2.8 and heights[idx] > _baseline_heights[idx] + 0.5:
			var wh := Vector3(wn.x, 0.0, wn.z)
			if wh.length_squared() > 0.01 and (away_horizontal.length_squared() <= 0.0001 or wh.dot(away_horizontal) > 0.0):
				wall_horiz_normal_sum += wh / (0.35 + dist_sq)
	var surf_n := normal_sum.normalized()
	if normal_sum.is_zero_approx():
		surf_n = (basis * _normals[nearest_idx]).normalized()
	if surf_n.is_zero_approx():
		surf_n = Vector3.UP
	if surf_n.dot(away_dir) < 0.0:
		surf_n = Vector3(-surf_n.x, surf_n.y, -surf_n.z)
		if surf_n.dot(away_dir) < 0.0:
			surf_n = away_dir

	var nearest_base_y := to_global(Vector3(_vertices[nearest_idx].x, _baseline_heights[nearest_idx], _vertices[nearest_idx].z)).y
	var player_rise := ref_world_pos.y - nearest_base_y
	var horiz_offset := Vector2(ref_world_pos.x - nearest_pos.x, ref_world_pos.z - nearest_pos.z).length()
	var on_top_of_magnet := (player_rise >= local_peak_rise - 1.5) and horiz_offset <= 2.2
	var is_side_of_wall := (not on_top_of_magnet) and ((local_peak_rise > player_rise + 1.5) or (surf_n.y < 0.65))
	var n := surf_n
	if is_side_of_wall:
		var normal_horizontal := wall_horiz_normal_sum if wall_horiz_normal_sum.length_squared() > 0.0001 else Vector3(surf_n.x, 0.0, surf_n.z)
		if normal_horizontal.is_zero_approx():
			normal_horizontal = away_horizontal
		if not normal_horizontal.is_zero_approx():
			n = normal_horizontal.normalized()
			if away_horizontal.length_squared() > 0.0001 and n.dot(away_horizontal) < 0.0:
				n = -n
	elif on_top_of_magnet and away_dir.y >= 0.60:
		n = surf_n.lerp(away_dir, 0.45).normalized()

	return {
		"closest_surface_pos": nearest_pos,
		"closest_surface_dist": sqrt(foot_dist_sq),
		"surface_normal": n,
	}


func _cells_in_radius(center: Vector2, radius: float) -> PackedInt32Array:
	var cells := PackedInt32Array()
	if radius < 0.0:
		return cells
	var bounds := _get_brush_grid_bounds(center.x, center.y, radius)
	var radius_squared := radius * radius
	for z in range(bounds.position.y, bounds.end.y + 1):
		for x in range(bounds.position.x, bounds.end.x + 1):
			var idx := z * grid_size + x
			var xz := Vector2(_vertices[idx].x, _vertices[idx].z)
			if center.distance_squared_to(xz) <= radius_squared:
				cells.append(idx)
	return cells


func _neighbor_cells(idx: int) -> PackedInt32Array:
	var cells := PackedInt32Array()
	var x := idx % grid_size
	@warning_ignore("integer_division")
	var z := idx / grid_size
	for nz in range(maxi(z - 1, 0), mini(z + 2, grid_size)):
		for nx in range(maxi(x - 1, 0), mini(x + 2, grid_size)):
			var neighbor := nz * grid_size + nx
			if neighbor != idx:
				cells.append(neighbor)
	return cells


func _rebuild_magnet_cells(cells: PackedInt32Array, immediate_collision: bool, visual_only: bool = false) -> void:
	var min_x := grid_size
	var max_x := 0
	var min_z := grid_size
	var max_z := 0
	for idx in cells:
		var x := idx % grid_size
		@warning_ignore("integer_division")
		var z := idx / grid_size
		min_x = mini(min_x, x)
		max_x = maxi(max_x, x)
		min_z = mini(min_z, z)
		max_z = maxi(max_z, z)
	_rebuild_mesh_region(maxi(min_x - 2, 0), mini(max_x + 2, grid_size - 1),
		maxi(min_z - 2, 0), mini(max_z + 2, grid_size - 1), immediate_collision, visual_only)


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
		var vz: float = float(z) * cell_size - _half_span
		var dz: float = vz - local_from.z
		var row: int = z * grid_size
		for x: int in range(maxi(start_x, 0), bounds.end.x + 1, 2):
			var idx: int = row + x
			if magnetized[idx] < 0.5:
				continue

			var vx: float = float(x) * cell_size - _half_span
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

	for magnet in _sculpted_magnets:
		var surface := magnet.closest_point_and_normal_local(local_from, max_radius)
		if not surface.hit:
			continue
		var point: Vector3 = surface.point
		var score := (1.0 + maxf(point.y, 0.0) * 0.65) / (2.0 + sqrt(surface.dist_sq))
		if score > best_score:
			best_score = score
			best_height = point.y
			best_world = to_global(point)

	return {
		"found": best_score > 0.0,
		"position": best_world,
		"height": best_height,
	}


func disrupt_magnetized_patch(world_pos: Vector3, radius: float = 1.8) -> void:
	apply_brush_demagnetize(world_pos, radius)


func begin_magnetic_lift(world_pos: Vector3, max_cluster_radius: float = 12.0) -> Dictionary:
	var local_pos: Vector3 = to_local(world_pos)
	var gx: int = clampi(int(round((local_pos.x + _half_span) / cell_size)), 0, grid_size - 1)
	var gz: int = clampi(int(round((local_pos.z + _half_span) / cell_size)), 0, grid_size - 1)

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
		var vx: float = float(x) * cell_size - _half_span
		var vz: float = float(z) * cell_size - _half_span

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
			var nvx: float = float(nx) * cell_size - _half_span
			var nvz: float = float(nz) * cell_size - _half_span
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


func update_vacuum_visual(active: bool, target_world: Vector3, nozzle_world: Vector3, radius: float) -> void:
	if not active or _vacuum_beam_instance == null or _vacuum_particles == null:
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
	_vacuum_particles.direction = (global_transform.basis.inverse() * to_nozzle).normalized()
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
		var vz: float = float(z) * cell_size - _half_span
		var dz: float = vz - local_src.z
		var row: int = z * gs
		for x: int in range(src_bounds.position.x, src_bounds.end.x + 1):
			var idx: int = row + x
			if magnetized[idx] < 0.5:
				continue
			var vx: float = float(x) * cell_size - _half_span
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
		var vz: float = float(z) * cell_size - _half_span
		var dz: float = vz - local_dst.z
		var row: int = z * gs
		for x: int in range(dst_bounds.position.x, dst_bounds.end.x + 1):
			var idx: int = row + x
			if powered[idx] == 1:
				var vx: float = float(x) * cell_size - _half_span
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
	var min_x: int = clampi(int(floor((local_x - radius + _half_span) / cell_size)), 0, grid_size - 1)
	var max_x: int = clampi(int(ceil((local_x + radius + _half_span) / cell_size)), 0, grid_size - 1)
	var min_z: int = clampi(int(floor((local_z - radius + _half_span) / cell_size)), 0, grid_size - 1)
	var max_z: int = clampi(int(ceil((local_z + radius + _half_span) / cell_size)), 0, grid_size - 1)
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
	var use_edit_mask := not _editable_cells.is_empty()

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
				if magnetized[idx] >= 0.5 or (use_edit_mask and _editable_cells[idx] == 0):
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
					if magnetized[n0] < 0.5 and (not use_edit_mask or _editable_cells[n0] != 0):
						var diff0: float = h - heights[n0]
						if diff0 > talus_o:
							e0 = diff0 - talus_o
							total_excess += e0
							if e0 > max_excess: max_excess = e0

				if has_l:
					var n1: int = idx - 1
					if magnetized[n1] < 0.5 and (not use_edit_mask or _editable_cells[n1] != 0):
						var diff1: float = h - heights[n1]
						if diff1 > talus_o:
							e1 = diff1 - talus_o
							total_excess += e1
							if e1 > max_excess: max_excess = e1

				if has_u:
					var n2: int = idx + gs
					if magnetized[n2] < 0.5 and (not use_edit_mask or _editable_cells[n2] != 0):
						var diff2: float = h - heights[n2]
						if diff2 > talus_o:
							e2 = diff2 - talus_o
							total_excess += e2
							if e2 > max_excess: max_excess = e2

				if has_d:
					var n3: int = idx - gs
					if magnetized[n3] < 0.5 and (not use_edit_mask or _editable_cells[n3] != 0):
						var diff3: float = h - heights[n3]
						if diff3 > talus_o:
							e3 = diff3 - talus_o
							total_excess += e3
							if e3 > max_excess: max_excess = e3

				if has_r and has_u:
					var n4: int = idx + gs + 1
					if magnetized[n4] < 0.5 and (not use_edit_mask or _editable_cells[n4] != 0):
						var diff4: float = h - heights[n4]
						if diff4 > talus_d:
							e4 = diff4 - talus_d
							total_excess += e4
							if e4 > max_excess: max_excess = e4

				if has_l and has_u:
					var n5: int = idx + gs - 1
					if magnetized[n5] < 0.5 and (not use_edit_mask or _editable_cells[n5] != 0):
						var diff5: float = h - heights[n5]
						if diff5 > talus_d:
							e5 = diff5 - talus_d
							total_excess += e5
							if e5 > max_excess: max_excess = e5

				if has_r and has_d:
					var n6: int = idx - gs + 1
					if magnetized[n6] < 0.5 and (not use_edit_mask or _editable_cells[n6] != 0):
						var diff6: float = h - heights[n6]
						if diff6 > talus_d:
							e6 = diff6 - talus_d
							total_excess += e6
							if e6 > max_excess: max_excess = e6

				if has_l and has_d:
					var n7: int = idx - gs - 1
					if magnetized[n7] < 0.5 and (not use_edit_mask or _editable_cells[n7] != 0):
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
			var vz: float = float(z) * cell_size - _half_span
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
					var vx: float = float(x) * cell_size - _half_span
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


func _can_edit_cell(index: int) -> bool:
	return _editable_cells.is_empty() or _editable_cells[index] != 0


func _rebuild_mesh_region(min_x: int, max_x: int, min_z: int, max_z: int, immediate_collision: bool, visual_only: bool = false) -> void:
	var gs: int = grid_size

	if not visual_only:
		for z: int in range(min_z, max_z + 1):
			var row: int = z * gs
			for x: int in range(min_x, max_x + 1):
				var idx: int = row + x
				var h: float = heights[idx]
				_vertices[idx].y = h
				_collision_heights[idx] = h / cell_size

	var dirty := Rect2i(min_x, min_z, max_x - min_x + 1, max_z - min_z + 1).grow(1)
	_recompute_normals_and_colors_region(dirty.position.x, dirty.end.x - 1, dirty.position.y, dirty.end.y - 1)
	_refresh_render_mesh(dirty)
	_mesh_version += 1

	if visual_only:
		return
	if immediate_collision:
		_heightmap_shape.map_data = _collision_heights
		_collision_dirty = false
	else:
		_collision_dirty = true


func _setup_mesh_tiles() -> void:
	for z in range(0, grid_size - 1, mesh_tile_size):
		for x in range(0, grid_size - 1, mesh_tile_size):
			# Adjacent tiles share edge vertices and use the same global normals.
			var width := mini(mesh_tile_size + 1, grid_size - x)
			var depth := mini(mesh_tile_size + 1, grid_size - z)
			_mesh_tiles.append(MeshTile.new(terrain_mesh, Rect2i(x, z, width, depth), grid_size))


func _refresh_render_mesh(dirty: Rect2i) -> void:
	if not render_terrain:
		return
	if not _mesh_tiles.is_empty():
		for tile in _mesh_tiles:
			if tile.bounds.intersects(dirty):
				tile.update(grid_size, _vertices, _normals, _colors, _uv2s)
		return
	_mesh_arrays[Mesh.ARRAY_VERTEX] = _vertices
	_mesh_arrays[Mesh.ARRAY_NORMAL] = _normals
	_mesh_arrays[Mesh.ARRAY_COLOR] = _colors
	_mesh_arrays[Mesh.ARRAY_TEX_UV2] = _uv2s
	_array_mesh.clear_surfaces()
	_array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _mesh_arrays)


func begin_sculpt_preview() -> void:
	clear_sculpt_preview()
	_preview_active = true


func set_sculpt_preview_tint(color: Color) -> void:
	if _preview_mat != null:
		_preview_mat.set_shader_parameter("tint_color", color)


func update_sculpt_trajectory(points: PackedVector3Array, color: Color) -> void:
	clear_sculpt_trajectory()
	if _trajectory_inst == null or points.size() < 2:
		return
	_trajectory_mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for point in points:
		_trajectory_mesh.surface_set_color(color)
		_trajectory_mesh.surface_add_vertex(to_local(point))
	_trajectory_mesh.surface_end()


func clear_sculpt_trajectory() -> void:
	_trajectory_mesh.clear_surfaces()


func clear_sculpt_preview() -> void:
	_clear_parametric_preview()
	clear_vertical_wall_preview()
	clear_sculpt_trajectory()
	set_sculpt_preview_tint(Color(0.32, 0.94, 1.0))
	_preview_active = false
	_clear_preview_buffers_only()
	_preview_mesh.clear_surfaces()
	if _preview_mesh_inst != null:
		_preview_mesh_inst.hide()



func _clear_parametric_preview() -> void:
	_pending_parametric_spec.clear()
	if _parametric_preview_inst != null:
		_parametric_preview_inst.hide()
		_parametric_preview_inst.mesh = null


func get_preview_add_at_world_pos(world_pos: Vector3) -> float:
	if not _preview_active or not is_within_bounds(world_pos):
		return 0.0
	var local_pos: Vector3 = to_local(world_pos)
	var gx: float = clampf((local_pos.x + _half_span) / cell_size, 0.0, float(grid_size - 1))
	var gz: float = clampf((local_pos.z + _half_span) / cell_size, 0.0, float(grid_size - 1))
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
				_preview_add[idx] = 0.0
	_preview_min_x = gs
	_preview_max_x = -1
	_preview_min_z = gs
	_preview_max_z = -1


func preview_sculpt_wall(points: PackedVector3Array, wall_height: float, half_thickness: float = 0.85, pillar_radius: float = 1.45, curve_sign: float = 0.0) -> Dictionary:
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
	if use_parametric_sculpt_meshes:
		if not is_pillar:
			var spine := PackedVector2Array()
			var bases := PackedFloat32Array()
			var wall_points := smooth_polyline_xz(points, 2) if is_zero_approx(curve_sign) else points
			for p in wall_points:
				var xz := _vector_local_xz(p)
				if not spine.is_empty() and spine[-1].distance_squared_to(xz) < 0.000001:
					continue
				spine.append(xz)
				bases.append(maxf(_sample_base_height_local(xz), p.y - global_position.y))
			if spine.size() >= 2:
				var rise := clampf(wall_height, 0.8, 15.0)
				return _preview_parametric_sculpt({"kind": SculptedMagnetBody.Kind.ARC_WALL,
					"spine_xz": spine, "spine_base_y": bases, "wall_height": rise,
					"half_thickness": half_thickness, "curve_sign": curve_sign, "peak_add": rise}, spine)
		_clear_parametric_preview()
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
			var vz: float = float(z) * cell_size - _half_span
			var row: int = z * gs
			for x: int in range(bounds.position.x, bounds.end.x + 1):
				var vx: float = float(x) * cell_size - _half_span
				var idx: int = row + x
				if hardened[idx] >= 0.5 or not _can_edit_cell(idx):
					continue
				var dist: float = Vector2(vx - loc.x, vz - loc.z).length()
				if dist > r:
					continue
				var w: float = clampf((1.0 - dist / r) / 0.50, 0.0, 1.0)
				var add_h: float = clampf(maxf(target_h - heights[idx], 0.0) * w, 0.0, maxf(maximum_height - heights[idx], 0.0))
				_preview_profile[idx] = w
				_preview_add[idx] = add_h
				_preview_target_h[idx] = heights[idx] + add_h
				if add_h > 0.02:
					touched += 1
					peak_add = maxf(peak_add, add_h)
	else:
		var sm_pts: PackedVector3Array = smooth_polyline_xz(points, 2)
		var pts_xz: PackedVector2Array = PackedVector2Array()
		var pt_bases: PackedFloat32Array = PackedFloat32Array()
		for p: Vector3 in sm_pts:
			pts_xz.append(_vector_local_xz(p))
			pt_bases.append(_vector_base_height(p))
		var clamped_rise: float = clampf(wall_height, 0.8, 15.0)
		var crest_hw: float = maxf(half_thickness * 0.65, 0.55)
		var slope_run: float = maxf(clamped_rise * 0.58, half_thickness * 2.1)
		var outer_hw: float = crest_hw + slope_run
		var bounds: Rect2i = _vector_grid_bounds(pts_xz, outer_hw + cell_size)
		var samples := _sample_wall_stroke(pts_xz, pt_bases, outer_hw, bounds)
		var sample_width := bounds.size.x + 1
		var blur_x0: int = maxi(bounds.position.x - 2, 0)
		var blur_x1: int = mini(bounds.end.x + 2, gs - 1)
		var blur_z0: int = maxi(bounds.position.y - 2, 0)
		var blur_z1: int = mini(bounds.end.y + 2, gs - 1)
		_preview_min_x = mini(_preview_min_x, blur_x0)
		_preview_max_x = maxi(_preview_max_x, blur_x1)
		_preview_min_z = mini(_preview_min_z, blur_z0)
		_preview_max_z = maxi(_preview_max_z, blur_z1)
		for z: int in range(bounds.position.y, bounds.end.y + 1):
			var row: int = z * gs
			var sample_row := (z - bounds.position.y) * sample_width - bounds.position.x
			for x: int in range(bounds.position.x, bounds.end.x + 1):
				var idx: int = row + x
				if hardened[idx] >= 0.5 or not _can_edit_cell(idx):
					continue
				var db := samples[sample_row + x]
				if not is_finite(db.x):
					continue
				# Taper start/end tips so players enter and exit smoothly, while keeping mid-wall tall to prevent fly-over.
				var end_env: float = smoothstep(0.0, 0.20, db.z) * (1.0 - smoothstep(0.80, 1.0, db.z))
				var local_outer_hw: float = outer_hw * lerpf(0.62, 1.0, end_env)
				if db.x >= local_outer_hw:
					continue
				var local_slope_run: float = slope_run * lerpf(0.62, 1.0, end_env)
				var u: float = clampf((local_outer_hw - db.x) / maxf(local_slope_run, 0.05), 0.0, 1.0)
				var w: float = pow(u, 2.5)
				var local_rise: float = clamped_rise * lerpf(0.24, 1.0, end_env)
				var target_h: float = clampf(db.y + local_rise, minimum_height, maximum_height)
				_preview_add[idx] = clampf(maxf(target_h - heights[idx], 0.0) * w, 0.0, maxf(maximum_height - heights[idx], 0.0))

		var bw: int = blur_x1 - blur_x0 + 1
		var bh: int = blur_z1 - blur_z0 + 1
		var blurred := PackedFloat32Array()
		var horizontal := PackedFloat32Array()
		blurred.resize(bw * bh)
		horizontal.resize(bw * bh)
		for z: int in range(bh):
			var grid_row: int = (blur_z0 + z) * gs + blur_x0
			for x: int in range(bw):
				blurred[z * bw + x] = _preview_add[grid_row + x]

		for pass_index: int in range(2):
			for z: int in range(bh):
				var row: int = z * bw
				for x: int in range(bw):
					var left: float = blurred[row + maxi(x - 1, 0)]
					var right: float = blurred[row + mini(x + 1, bw - 1)]
					horizontal[row + x] = 0.25 * left + 0.5 * blurred[row + x] + 0.25 * right
			for z: int in range(bh):
				var above: int = maxi(z - 1, 0) * bw
				var row: int = z * bw
				var below: int = mini(z + 1, bh - 1) * bw
				for x: int in range(bw):
					blurred[row + x] = 0.25 * horizontal[above + x] + 0.5 * horizontal[row + x] + 0.25 * horizontal[below + x]

		var profile_rise: float = maxf(clamped_rise, 0.05)
		for z: int in range(bh):
			var grid_row: int = (blur_z0 + z) * gs + blur_x0
			for x: int in range(bw):
				var idx: int = grid_row + x
				if hardened[idx] >= 0.5 or not _can_edit_cell(idx):
					continue
				var add_h: float = clampf(blurred[z * bw + x], 0.0, maxf(maximum_height - heights[idx], 0.0))
				_preview_add[idx] = add_h
				_preview_target_h[idx] = heights[idx] + add_h
				_preview_profile[idx] = clampf(add_h / profile_rise, 0.0, 1.0)
				if add_h > 0.02:
					touched += 1
					peak_add = maxf(peak_add, add_h)

	_rebuild_sculpt_preview_mesh()
	return {"ok": touched > 0, "peak_add": peak_add, "is_pillar": is_pillar, "cell_count": touched}


func update_vertical_wall_preview(active: bool, center: Vector3 = Vector3.ZERO, direction: Vector3 = Vector3.RIGHT, tint: Color = Color(0.32, 0.94, 1.0)) -> void:
	if _vertical_wall_preview == null:
		return
	if not active or not is_within_bounds(center) or direction.length_squared() < 0.001:
		clear_vertical_wall_preview()
		return
	_position_vertical_wall(_vertical_wall_preview, center, direction)
	var material := _vertical_wall_preview.material_override as StandardMaterial3D
	material.albedo_color = Color(tint, 0.32)
	material.emission = tint
	_vertical_wall_preview.show()


func clear_vertical_wall_preview() -> void:
	if _vertical_wall_preview != null:
		_vertical_wall_preview.hide()


func _position_vertical_wall(wall: Node3D, center: Vector3, direction: Vector3) -> void:
	var axis := to_local(center + direction) - to_local(center)
	wall.rotation.y = -atan2(axis.z, axis.x)
	wall.position = to_local(center + Vector3.UP * (VerticalMagneticWall.SIZE.y * 0.5 - 0.10))


func place_vertical_magnetic_wall(center: Vector3, direction: Vector3) -> VerticalMagneticWall:
	if not is_within_bounds(center) or direction.length_squared() < 0.001:
		return null
	var wall := VerticalMagneticWall.new()
	_position_vertical_wall(wall, center, direction)
	add_child(wall)
	_vertical_walls.append(wall)
	if render_terrain:
		wall.build_visual(terrain_mesh.material_override)
	return wall


func get_vertical_magnetic_wall(shape_index: int) -> VerticalMagneticWall:
	return shape_owner_get_owner(shape_find_owner(shape_index)) as VerticalMagneticWall


func _vertical_wall_at(world_pos: Vector3) -> VerticalMagneticWall:
	var nearest: VerticalMagneticWall
	var best_distance := 0.30 * 0.30
	for wall: VerticalMagneticWall in _vertical_walls:
		var distance := wall.closest_point(world_pos).distance_squared_to(world_pos)
		if distance < best_distance:
			best_distance = distance
			nearest = wall
	return nearest


func shatter_vertical_magnetic_wall(wall: VerticalMagneticWall, ref_world_pos: Vector3) -> Dictionary:
	if not is_instance_valid(wall) or not _vertical_walls.has(wall):
		return {"shattered": false}
	if wall.hardened:
		return {"shattered": false, "blocked_by_hardened": true}
	var size := VerticalMagneticWall.SIZE
	var result := {"shattered": true, "origin": wall.global_position,
		"volume": size.x * size.y * size.z, "radius": size.x * 0.5, "cell_count": 1}
	if ref_world_pos.is_finite():
		var chest := ref_world_pos + Vector3.UP * 0.8
		var contact := wall.closest_point(chest)
		result.merge({"surface_normal": wall.normal_toward(chest), "closest_surface_pos": contact,
			"closest_surface_dist": contact.distance_to(chest)})
	_remove_vertical_wall(wall)
	magnet_shattered.emit(result.origin, result.volume)
	return result


func _remove_vertical_wall(wall: VerticalMagneticWall) -> void:
	_vertical_walls.erase(wall)
	wall.hide()
	remove_child(wall)
	wall.queue_free()


func preview_sculpt_ramp(point_a: Vector3, point_b: Vector3, target_top_y_world: float, half_width: float = 2.2) -> Dictionary:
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
	var local_top_y: float = clampf(target_top_y_world - global_position.y, minf(base_y + 0.55, maximum_height), maximum_height)
	var hw: float = clampf(half_width, 0.8, 4.4)
	if use_parametric_sculpt_meshes:
		const SAMPLES := 9
		var spine_base_y := PackedFloat32Array()
		var cur_ref_y := point_a.y
		var prev_h := 0.0
		var prev_sand := 0.0
		var max_spine_y := -INF
		for i in range(SAMPLES):
			var point := point_a.lerp(point_b, float(i) / (SAMPLES - 1))
			var h := get_sculpt_surface_height_at_world_pos(point, cur_ref_y)
			var sand := _sample_base_height_local(_vector_local_xz(point)) + global_position.y
			if i > 0 and prev_h > prev_sand + 1.2 and h < prev_h - 4.0:
				h = prev_h
			var local_y := h - global_position.y
			spine_base_y.append(local_y)
			max_spine_y = maxf(max_spine_y, local_y)
			cur_ref_y = h
			prev_h = h
			prev_sand = sand
		base_y = maxf(_sample_base_height_local(a_xz), point_a.y - global_position.y)
		local_top_y = clampf(maxf(target_top_y_world - global_position.y, max_spine_y + 0.65),
			minf(base_y + 0.55, maximum_height), maximum_height)
		return _preview_parametric_sculpt({"kind": SculptedMagnetBody.Kind.RAMP,
			"a_xz": a_xz, "b_xz": b_xz, "base_y": base_y, "top_y": local_top_y,
			"spine_base_y": spine_base_y, "half_width": hw, "peak_add": local_top_y - base_y},
			PackedVector2Array([a_xz, b_xz]))
	var outer_lat: float = hw + 0.55
	var flat_lat: float = hw * 0.84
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
		var vz: float = float(z) * cell_size - _half_span
		var row: int = z * gs
		for x: int in range(bounds.position.x, bounds.end.x + 1):
			var vx: float = float(x) * cell_size - _half_span
			var idx: int = row + x
			if hardened[idx] >= 0.5 or not _can_edit_cell(idx):
				continue
			var rel: Vector2 = Vector2(vx, vz) - a_xz
			var u: float = rel.dot(dir)
			var v: float = absf(rel.dot(perp))
			if u <= 0.0 or u >= crest_end + back_drop or v >= outer_lat:
				continue
			var long_w: float
			if u < crest_start:
				var u_norm: float = clampf(u / maxf(crest_start, 0.05), 0.0, 1.0)
				long_w = SculptedMagnetBody.ramp_profile(u_norm)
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
			_preview_target_h[idx] = heights[idx] + add_h
			if add_h > 0.02:
				touched += 1
				peak_add = maxf(peak_add, add_h)

	_rebuild_sculpt_preview_mesh()
	return {"ok": touched > 0, "peak_add": peak_add, "rise": local_top_y - base_y, "span": span, "cell_count": touched}


func _preview_parametric_sculpt(spec: Dictionary, centerline: PackedVector2Array) -> Dictionary:
	_clear_parametric_preview()
	_preview_mesh_inst.hide()
	if spec.peak_add <= 0.02:
		return {"ok": false, "cell_count": 0, "peak_add": 0.0, "is_pillar": false}
	# Keep placements that extend out of a hardened core available.
	for i in centerline.size():
		var xz := centerline[i]
		var axis := (centerline[mini(i + 1, centerline.size() - 1)] - centerline[maxi(i - 1, 0)]).normalized()
		var width: float = spec.get("half_width", spec.get("half_thickness", 1.0))
		var side := Vector2(-axis.y, axis.x) * width
		for probe: Vector2 in [xz, xz + side, xz - side]:
			if not _inside_hardened_sculpt_core(probe):
				_pending_parametric_spec = spec
				_parametric_preview_inst.mesh = SculptedMagnetBody.build_preview_mesh(spec, self)
				_parametric_preview_inst.show()
				return {"ok": true, "cell_count": 1, "peak_add": spec.peak_add, "is_pillar": false}
	return {"ok": false, "cell_count": 0, "peak_add": 0.0, "is_pillar": false}


func _inside_hardened_sculpt_core(xz: Vector2) -> bool:
	var x := clampi(roundi((xz.x + _half_span) / cell_size), 0, grid_size - 1)
	var z := clampi(roundi((xz.y + _half_span) / cell_size), 0, grid_size - 1)
	if hardened[z * grid_size + x] >= 0.5:
		return true
	var base := _sample_base_height_local(xz)
	for magnet in _sculpted_magnets:
		if magnet.hardened and magnet.sample_height_local(xz) > base + 0.15:
			return true
	return false


func _rebuild_sculpt_preview_mesh() -> void:
	if not render_terrain:
		return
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
	var two_cell: float = cell_size * 2.0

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
			if max_corner <= 0.02:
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
					var vx: float = float(cx) * cell_size - _half_span
					var vz: float = float(cz) * cell_size - _half_span
					var vy: float = heights[g_idx] + _preview_add[g_idx] + 0.015
					mapped = verts.size()
					remap[li] = mapped
					verts.append(Vector3(vx, vy, vz))
					norms.append(n)
					uvs.append(Vector2(_preview_profile[g_idx], _preview_add[g_idx]))
				v_idx[c] = mapped

			# Clockwise winding matching SandTerrain (+Y normal)
			tris.append(v_idx[0])
			tris.append(v_idx[1])
			tris.append(v_idx[3])
			tris.append(v_idx[0])
			tris.append(v_idx[3])
			tris.append(v_idx[2])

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


func clamp_world_pos_to_bounds(world_pos: Vector3, margin: float = 0.25) -> Vector3:
	var local_pos: Vector3 = to_local(world_pos)
	var limit: float = maxf(_half_span - maxf(margin, 0.0), 0.0)
	local_pos.x = clampf(local_pos.x, -limit, limit)
	local_pos.z = clampf(local_pos.z, -limit, limit)
	return to_global(local_pos)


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


func _vector_local_xz(world_pos: Vector3) -> Vector2:
	var local_pos: Vector3 = to_local(world_pos)
	return Vector2(local_pos.x, local_pos.z)


func _vector_base_height(world_pos: Vector3) -> float:
	return clampf(get_height_at_world_pos(world_pos) - global_position.y, minimum_height, maximum_height)


func _vector_grid_bounds(pts_xz: PackedVector2Array, padding: float) -> Rect2i:
	var lower: Vector2 = pts_xz[0]
	var upper: Vector2 = lower
	for point: Vector2 in pts_xz:
		lower = lower.min(point)
		upper = upper.max(point)
	var min_x: int = clampi(floori((lower.x - padding + _half_span) / cell_size), 0, grid_size - 1)
	var max_x: int = clampi(ceili((upper.x + padding + _half_span) / cell_size), 0, grid_size - 1)
	var min_z: int = clampi(floori((lower.y - padding + _half_span) / cell_size), 0, grid_size - 1)
	var max_z: int = clampi(ceili((upper.y + padding + _half_span) / cell_size), 0, grid_size - 1)
	return Rect2i(min_x, min_z, max_x - min_x, max_z - min_z)


func _sample_wall_stroke(points: PackedVector2Array, bases: PackedFloat32Array,
		radius: float, bounds: Rect2i) -> PackedVector3Array:
	var width := bounds.size.x + 1
	var count := width * (bounds.size.y + 1)
	var nearest := PackedFloat64Array()
	var samples := PackedVector3Array()
	nearest.resize(count)
	samples.resize(count)
	nearest.fill(radius * radius)
	samples.fill(Vector3.INF)
	var segments := points.size() - 1
	# A segment can contribute only inside its padded bounding box.
	for i in segments:
		var start := points[i]
		var finish := points[i + 1]
		var segment := finish - start
		var length_squared := segment.length_squared()
		var area := _vector_grid_bounds(PackedVector2Array([start, finish]), radius)
		for z in range(area.position.y, area.end.y + 1):
			var offset_z := float(z) * cell_size - _half_span
			var row := (z - bounds.position.y) * width - bounds.position.x
			for x in range(area.position.x, area.end.x + 1):
				var offset := Vector2(float(x) * cell_size - _half_span, offset_z) - start
				var t := clampf(offset.dot(segment) / length_squared, 0.0, 1.0) if length_squared > 0.0 else 0.0
				var distance := (offset - segment * t).length_squared()
				var index := row + x
				if distance < nearest[index]:
					nearest[index] = distance
					samples[index] = Vector3(sqrt(distance), lerpf(bases[i], bases[i + 1], t), (float(i) + t) / segments)
	return samples


func commit_sculpt_preview(immediate: bool = false) -> Dictionary:
	if use_parametric_sculpt_meshes and not _pending_parametric_spec.is_empty():
		var evict: SculptedMagnetBody
		var player_count := 0
		for candidate in _sculpted_magnets:
			if not candidate.is_preset:
				player_count += 1
		if player_count >= MAX_SCULPTED_MAGNETS:
			for candidate in _sculpted_magnets:
				if not candidate.is_preset and not candidate.hardened:
					evict = candidate
					break
			if evict == null:
				clear_sculpt_preview()
				return {"ok": false, "cell_count": 0, "peak_add": 0.0}
		var peak: float = _pending_parametric_spec.peak_add
		var magnet := SculptedMagnetBody.new()
		magnet.build(_pending_parametric_spec, self, terrain_mesh.material_override, render_terrain)
		add_child(magnet)
		_sculpted_magnets.append(magnet)
		dispatch_magnet_event(BuildEvents.HOOK_ON_SCULPT, magnet.global_position, magnet)
		magnet.begin_erupt(0.0 if immediate else sculpt_erupt_duration)
		if evict != null:
			_remove_sculpted_magnet(evict)
		clear_sculpt_preview()
		return {"ok": true, "cell_count": 1, "peak_add": peak}

	if not _preview_active or _preview_max_x < _preview_min_x:
		clear_sculpt_preview()
		return {"ok": false, "cell_count": 0, "peak_add": 0.0}

	# Finish the previous stroke before queuing the new target heights.
	var erupt_duration: float = maxf(sculpt_erupt_duration, 0.02)
	if _erupt_active:
		_step_sculpt_eruption(erupt_duration)
	_erupt_min_x = _preview_min_x
	_erupt_max_x = _preview_max_x
	_erupt_min_z = _preview_min_z
	_erupt_max_z = _preview_max_z
	var peak_add: float = 0.0
	for z: int in range(_erupt_min_z, _erupt_max_z + 1):
		for x: int in range(_erupt_min_x, _erupt_max_x + 1):
			var idx: int = z * grid_size + x
			if _preview_add[idx] <= 0.02 or hardened[idx] >= 0.5 or not _can_edit_cell(idx):
				continue
			var add: float = _preview_target_h[idx] - heights[idx]
			if add <= 0.02:
				continue
			magnetized[idx] = 1.0
			_erupt_indices.append(idx)
			_erupt_start_h.append(heights[idx])
			_erupt_delta_h.append(add)
			peak_add = maxf(peak_add, add)

	var cell_count: int = _erupt_indices.size()
	clear_sculpt_preview()
	if cell_count == 0:
		return {"ok": false, "cell_count": 0, "peak_add": 0.0}

	_erupt_active = true
	_power_dirty = true
	if immediate:
		_step_sculpt_eruption(erupt_duration)
		if power_network_enabled:
			_recompute_power_network()
		_power_dirty = false
		_rebuild_mesh_region(_mesh_dirty_min_x, _mesh_dirty_max_x, _mesh_dirty_min_z, _mesh_dirty_max_z, true)
		_clear_mesh_dirty_rect()
		is_dirty = false
	return {"ok": true, "cell_count": cell_count, "peak_add": peak_add}


func _step_sculpt_eruption(delta: float) -> void:
	if not _erupt_active:
		return

	var erupt_duration: float = maxf(sculpt_erupt_duration, 0.02)
	_erupt_elapsed = minf(_erupt_elapsed + delta, erupt_duration)
	var progress: float = 1.0 - pow(1.0 - _erupt_elapsed / erupt_duration, 3.0)
	for i: int in range(_erupt_indices.size()):
		var idx: int = _erupt_indices[i]
		if magnetized[idx] < 0.5:
			# Vacuum can interrupt the rise at individual cells.
			_erupt_delta_h[i] = 0.0
			continue
		var target: float = minf(_erupt_start_h[i] + _erupt_delta_h[i] * progress, maximum_height)
		var rise: float = maxf(target - heights[idx], 0.0)
		heights[idx] += rise
		_height_velocity[idx] = minf(rise / maxf(delta, 0.001), MAX_SURFACE_RISE_SPEED)

	_just_raised = true
	_mark_mesh_dirty_rect(_erupt_min_x, _erupt_max_x, _erupt_min_z, _erupt_max_z)
	_mark_active_rect(_erupt_min_x - 1, _erupt_max_x + 1, _erupt_min_z - 1, _erupt_max_z + 1)
	is_dirty = true
	has_active_sand = true
	if _erupt_elapsed >= erupt_duration:
		_collision_cooldown = 0
		_clear_sculpt_eruption()


func _clear_sculpt_eruption() -> void:
	_erupt_active = false
	_erupt_elapsed = 0.0
	_erupt_indices.clear()
	_erupt_start_h.clear()
	_erupt_delta_h.clear()
	_erupt_min_x = grid_size
	_erupt_max_x = -1
	_erupt_min_z = grid_size
	_erupt_max_z = -1
