class_name IronSphere
extends RigidBody3D

@export var sphere_radius: float = 0.95
@export var sphere_mass: float = 80.0

var _sand_terrain: SandTerrain
var _spawn_position: Vector3 = Vector3.ZERO


func _ready() -> void:
	_spawn_position = global_position
	collision_layer = 2
	collision_mask = 15
	mass = sphere_mass
	can_sleep = false
	continuous_cd = true
	linear_damp = 0.18
	angular_damp = 0.22

	var phys_mat: PhysicsMaterial = PhysicsMaterial.new()
	phys_mat.friction = 0.72
	phys_mat.bounce = 0.12
	physics_material_override = phys_mat

	_build_body()


func set_sand_terrain(terrain: SandTerrain) -> void:
	_sand_terrain = terrain


func reset_to_spawn() -> void:
	global_position = _spawn_position
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


func _build_body() -> void:
	var col_shape: CollisionShape3D = CollisionShape3D.new()
	var s_shape: SphereShape3D = SphereShape3D.new()
	s_shape.radius = sphere_radius
	col_shape.shape = s_shape
	add_child(col_shape)

	var body_mesh: MeshInstance3D = MeshInstance3D.new()
	var s_mesh: SphereMesh = SphereMesh.new()
	s_mesh.radius = sphere_radius
	s_mesh.height = sphere_radius * 2.0
	s_mesh.radial_segments = 28
	s_mesh.rings = 16
	var metal_mat: StandardMaterial3D = StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.22, 0.25, 0.29)
	metal_mat.metallic = 0.85
	metal_mat.roughness = 0.34
	s_mesh.material = metal_mat
	body_mesh.mesh = s_mesh
	add_child(body_mesh)

	var ring_mat: StandardMaterial3D = StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1.0, 0.65, 0.22)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(1.0, 0.58, 0.18)
	ring_mat.emission_energy_multiplier = 1.9

	for rot_axis: int in range(2):
		var ring: MeshInstance3D = MeshInstance3D.new()
		var t_mesh: TorusMesh = TorusMesh.new()
		t_mesh.inner_radius = sphere_radius - 0.03
		t_mesh.outer_radius = sphere_radius + 0.04
		t_mesh.material = ring_mat
		ring.mesh = t_mesh
		if rot_axis == 1:
			ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		add_child(ring)


func _physics_process(delta: float) -> void:
	if global_position.y < -8.0:
		reset_to_spawn()
		return

	if _sand_terrain == null or not _sand_terrain.is_within_bounds(global_position):
		return

	var terrain_y: float = _sand_terrain.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand_terrain.get_surface_velocity_at_world_pos(global_position)

	if global_position.y < terrain_y + sphere_radius - 0.02:
		sleeping = false
		global_position.y = terrain_y + sphere_radius + 0.01
		linear_velocity.y = maxf(linear_velocity.y, minf(surf_vel.y, 14.5))

	if surf_vel.y > 0.5 and global_position.y <= terrain_y + sphere_radius + 0.45:
		sleeping = false
		linear_velocity.y = maxf(linear_velocity.y, minf(surf_vel.y, 14.5))

	if global_position.y <= terrain_y + sphere_radius + 0.35:
		var n: Vector3 = _sand_terrain.get_normal_at_world_pos(global_position)
		var slope_xz: Vector3 = Vector3(n.x, 0.0, n.z)
		var slope_mag: float = slope_xz.length()
		if slope_mag > 0.04:
			var slope_dir: Vector3 = slope_xz / slope_mag
			apply_central_force(slope_dir * mass * 16.0 * slope_mag)
			apply_torque(Vector3(slope_dir.z, 0.0, -slope_dir.x) * mass * 5.0 * slope_mag * delta * 60.0)

		var flow_sq: float = surf_vel.x * surf_vel.x + surf_vel.z * surf_vel.z
		if flow_sq > 0.04:
			apply_central_force(Vector3(surf_vel.x, 0.0, surf_vel.z) * mass * 3.8)
			apply_torque(Vector3(-surf_vel.z, 0.0, surf_vel.x) * mass * 0.8 * delta * 60.0)
