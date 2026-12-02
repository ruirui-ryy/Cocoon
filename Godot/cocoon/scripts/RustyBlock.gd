class_name RustyBlock
extends RigidBody3D

@export var pile_radius: float = 2.8
@export var pile_height: float = 2.6

var _base_material: StandardMaterial3D
var _is_pulverized: bool = false
var _sand_terrain: SandTerrain

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D


func _ready() -> void:
	collision_layer = 2
	collision_mask = 15
	mass = 35.0
	linear_damp = 0.25
	angular_damp = 0.35
	continuous_cd = true

	var phys_mat: PhysicsMaterial = PhysicsMaterial.new()
	phys_mat.friction = 0.52
	phys_mat.bounce = 0.08
	physics_material_override = phys_mat

	_base_material = StandardMaterial3D.new()
	_base_material.albedo_color = Color("#9E3422")
	_base_material.metallic = 0.55
	_base_material.roughness = 0.72
	_base_material.emission_enabled = false
	_base_material.emission = Color(0.25, 0.85, 1.0)
	_base_material.emission_energy_multiplier = 0.0

	if mesh_instance != null:
		mesh_instance.material_override = _base_material


func set_sand_terrain(terrain: SandTerrain) -> void:
	_sand_terrain = terrain


func _physics_process(delta: float) -> void:
	if _is_pulverized or _sand_terrain == null:
		return
	if not _sand_terrain.is_within_bounds(global_position):
		return

	var terrain_y: float = _sand_terrain.get_height_at_world_pos(global_position)
	var surf_vel: Vector3 = _sand_terrain.get_surface_velocity_at_world_pos(global_position)

	# Keep crate from sinking inside rapidly rising sand and impart real upward momentum
	if global_position.y < terrain_y + 0.52:
		sleeping = false
		global_position.y = terrain_y + 0.54
		linear_velocity.y = maxf(linear_velocity.y, maxf(minf(surf_vel.y, 14.5), 0.5))

	if surf_vel.y > 0.5 and global_position.y <= terrain_y + 1.25:
		sleeping = false
		linear_velocity.y = maxf(linear_velocity.y, minf(surf_vel.y, 14.5))

	# Collapsing avalanche pushes & tumbles crate downslope
	var flow_sq: float = surf_vel.x * surf_vel.x + surf_vel.z * surf_vel.z
	if flow_sq > 0.04 and global_position.y <= terrain_y + 1.4:
		sleeping = false
		apply_central_force(Vector3(surf_vel.x, 0.0, surf_vel.z) * mass * 4.5)
		apply_torque(Vector3(-surf_vel.z, 0.0, surf_vel.x) * mass * 0.45 * delta * 60.0)


func set_highlighted(enabled: bool) -> void:
	if _base_material == null:
		return
	_base_material.emission_enabled = enabled
	_base_material.emission_energy_multiplier = 0.55 if enabled else 0.0


func pulverize(terrain: SandTerrain) -> void:
	if _is_pulverized:
		return
	_is_pulverized = true

	if terrain != null:
		terrain.add_loose_sand_pile(global_position, pile_radius, pile_height)

	_spawn_dust_burst()
	queue_free()


func _spawn_dust_burst() -> void:
	var parent_node: Node = get_tree().current_scene
	if parent_node == null:
		return

	var particles: CPUParticles3D = CPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.amount = 36
	particles.lifetime = 0.9
	particles.emitting = true
	particles.direction = Vector3.UP
	particles.spread = 80.0
	particles.initial_velocity_min = 2.5
	particles.initial_velocity_max = 6.0
	particles.gravity = Vector3(0.0, -9.8, 0.0)
	particles.scale_amount_min = 0.12
	particles.scale_amount_max = 0.28
	particles.color = Color("#8C3B2B")

	var quad: BoxMesh = BoxMesh.new()
	quad.size = Vector3(0.25, 0.25, 0.25)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color("#8C3B2B")
	mat.roughness = 0.95
	quad.material = mat
	particles.mesh = quad

	parent_node.add_child(particles)
	particles.global_position = global_position

	var timer: SceneTreeTimer = get_tree().create_timer(1.2)
	timer.timeout.connect(particles.queue_free)
