class_name DartShooter
extends Node3D

signal player_hit(shooter_name: String)

@export var fire_direction: Vector3 = Vector3.RIGHT
@export var fire_interval: float = 0.55
@export var initial_delay: float = 0.3
@export var dart_speed: float = 32.0
@export var max_range: float = 12.0
@export var alt_height_offset: float = 0.0

var _sand_terrain: SandTerrain
var _sound_manager: SoundManager
var _fire_timer: float = 0.0
var _shot_index: int = 0
var _darts: Array[Dictionary] = []
var _muzzle_glow_mat: StandardMaterial3D
var _dart_mesh_res: BoxMesh


func _ready() -> void:
	_fire_timer = initial_delay
	_build_visuals()


func set_references(terrain: SandTerrain, sound_mgr: SoundManager) -> void:
	_sand_terrain = terrain
	_sound_manager = sound_mgr


func clear_darts() -> void:
	for d: Dictionary in _darts:
		var node: MeshInstance3D = d.get("node") as MeshInstance3D
		if node != null and is_instance_valid(node):
			node.queue_free()
	_darts.clear()


func _build_visuals() -> void:
	var dir_n: Vector3 = fire_direction.normalized()
	if dir_n.length_squared() < 0.001:
		dir_n = Vector3.RIGHT

	var turret_mat: StandardMaterial3D = StandardMaterial3D.new()
	turret_mat.albedo_color = Color(0.16, 0.18, 0.22)
	turret_mat.metallic = 0.72
	turret_mat.roughness = 0.42

	var body: MeshInstance3D = MeshInstance3D.new()
	var b_mesh: BoxMesh = BoxMesh.new()
	b_mesh.size = Vector3(0.55, 0.45, 0.65)
	b_mesh.material = turret_mat
	body.mesh = b_mesh
	add_child(body)

	var barrel: MeshInstance3D = MeshInstance3D.new()
	var br_mesh: CylinderMesh = CylinderMesh.new()
	br_mesh.top_radius = 0.09
	br_mesh.bottom_radius = 0.12
	br_mesh.height = 0.65
	br_mesh.material = turret_mat
	barrel.mesh = br_mesh
	barrel.position = dir_n * 0.35
	barrel.basis = _basis_for_dir(dir_n)
	add_child(barrel)

	_muzzle_glow_mat = StandardMaterial3D.new()
	_muzzle_glow_mat.albedo_color = Color(1.0, 0.32, 0.18)
	_muzzle_glow_mat.emission_enabled = true
	_muzzle_glow_mat.emission = Color(1.0, 0.25, 0.14)
	_muzzle_glow_mat.emission_energy_multiplier = 2.5

	var ring: MeshInstance3D = MeshInstance3D.new()
	var r_mesh: CylinderMesh = CylinderMesh.new()
	r_mesh.top_radius = 0.13
	r_mesh.bottom_radius = 0.13
	r_mesh.height = 0.1
	r_mesh.material = _muzzle_glow_mat
	ring.mesh = r_mesh
	ring.position = dir_n * 0.62
	ring.basis = _basis_for_dir(dir_n)
	add_child(ring)

	var line_mat: StandardMaterial3D = StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.albedo_color = Color(1.0, 0.28, 0.18, 0.26)

	var heights_to_mark: Array[float] = [0.0]
	if alt_height_offset > 0.05:
		heights_to_mark.append(alt_height_offset)

	for h_off: float in heights_to_mark:
		var sight: MeshInstance3D = MeshInstance3D.new()
		var s_mesh: BoxMesh = BoxMesh.new()
		s_mesh.size = Vector3(0.025, 0.025, max_range)
		s_mesh.material = line_mat
		sight.mesh = s_mesh
		sight.position = Vector3(0.0, h_off, 0.0) + dir_n * (max_range * 0.5)
		sight.basis = Basis.looking_at(dir_n, Vector3.UP)
		add_child(sight)

	_dart_mesh_res = BoxMesh.new()
	_dart_mesh_res.size = Vector3(0.075, 0.075, 0.72)
	var d_mat: StandardMaterial3D = StandardMaterial3D.new()
	d_mat.albedo_color = Color(1.0, 0.45, 0.2)
	d_mat.emission_enabled = true
	d_mat.emission = Color(1.0, 0.35, 0.12)
	d_mat.emission_energy_multiplier = 2.8
	_dart_mesh_res.material = d_mat


func _basis_for_dir(dir_n: Vector3) -> Basis:
	var b: Basis = Basis.looking_at(dir_n, Vector3.UP)
	return b.rotated(b.x, PI * 0.5)


func _physics_process(delta: float) -> void:
	_fire_timer -= delta
	if _fire_timer <= 0.0:
		_fire_timer += maxf(fire_interval, 0.2)
		_spawn_dart()

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var i: int = _darts.size() - 1
	while i >= 0:
		if i >= _darts.size():
			i = _darts.size() - 1
			if i < 0:
				break
		var d: Dictionary = _darts[i]
		var node: MeshInstance3D = d["node"] as MeshInstance3D
		if d["stuck"]:
			d["stuck_timer"] = float(d["stuck_timer"]) - delta
			if float(d["stuck_timer"]) <= 0.0:
				if node != null and is_instance_valid(node):
					node.queue_free()
				_darts.remove_at(i)
			i -= 1
			continue

		var prev_pos: Vector3 = d["pos"]
		var dir_v: Vector3 = d["dir"]
		var step_dist: float = dart_speed * delta
		var next_pos: Vector3 = prev_pos + dir_v * step_dist
		d["dist"] = float(d["dist"]) + step_dist

		var hit_detected: bool = false
		var hit_pos: Vector3 = next_pos

		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(prev_pos, next_pos)
		query.collision_mask = 7 # Layers 1 (world/sand) + 2 (rigidbodies/chunks) + 4 (player)
		var ray_hit: Dictionary = space.intersect_ray(query)
		if not ray_hit.is_empty():
			var collider: Object = ray_hit.get("collider")
			hit_pos = ray_hit.get("position", next_pos)
			if collider is Player:
				if node != null and is_instance_valid(node):
					node.queue_free()
				_darts.remove_at(i)
				player_hit.emit(name)
				return
			hit_detected = true

		# Instant 0-frame sand-wall check (before throttled HeightMapShape sync), sampled at mid + end to prevent tunneling
		if not hit_detected and _sand_terrain != null:
			var mid_pos: Vector3 = (prev_pos + next_pos) * 0.5
			if _sand_terrain.is_within_bounds(mid_pos) and _sand_terrain.get_height_at_world_pos(mid_pos) >= mid_pos.y - 0.10:
				hit_detected = true
				hit_pos = mid_pos
			elif _sand_terrain.is_within_bounds(next_pos) and _sand_terrain.get_height_at_world_pos(next_pos) >= next_pos.y - 0.10:
				hit_detected = true
				hit_pos = next_pos

		if hit_detected:
			d["stuck"] = true
			d["stuck_timer"] = 2.0
			d["pos"] = hit_pos
			if node != null and is_instance_valid(node):
				node.global_position = hit_pos - dir_v * 0.18
			_spawn_impact_spark(hit_pos)
			if _sound_manager != null:
				_sound_manager.play_land(5.5)
		elif float(d["dist"]) >= max_range:
			if node != null and is_instance_valid(node):
				node.queue_free()
			_darts.remove_at(i)
		else:
			d["pos"] = next_pos
			if node != null and is_instance_valid(node):
				node.global_position = next_pos

		i -= 1


func _spawn_dart() -> void:
	var dir_n: Vector3 = fire_direction.normalized()
	if dir_n.length_squared() < 0.001:
		dir_n = Vector3.RIGHT

	var y_off: float = 0.0
	if alt_height_offset > 0.05 and (_shot_index % 2 == 1):
		y_off = alt_height_offset
	_shot_index += 1

	var start_pos: Vector3 = global_position + Vector3(0.0, y_off, 0.0) + dir_n * 0.72
	var dart_node: MeshInstance3D = MeshInstance3D.new()
	dart_node.mesh = _dart_mesh_res
	dart_node.top_level = true
	add_child(dart_node)
	dart_node.global_position = start_pos
	dart_node.global_basis = Basis.looking_at(dir_n, Vector3.UP)

	_darts.append({
		"node": dart_node,
		"pos": start_pos,
		"dir": dir_n,
		"dist": 0.0,
		"stuck": false,
		"stuck_timer": 0.0,
	})


func _spawn_impact_spark(world_pos: Vector3) -> void:
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return
	var spark: CPUParticles3D = CPUParticles3D.new()
	spark.one_shot = true
	spark.explosiveness = 0.95
	spark.amount = 10
	spark.lifetime = 0.35
	spark.emitting = true
	spark.direction = -fire_direction.normalized() + Vector3.UP * 0.4
	spark.spread = 55.0
	spark.initial_velocity_min = 2.0
	spark.initial_velocity_max = 4.5
	spark.gravity = Vector3(0.0, -9.8, 0.0)
	var mesh_box: BoxMesh = BoxMesh.new()
	mesh_box.size = Vector3(0.08, 0.08, 0.08)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.55, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.15)
	mat.emission_energy_multiplier = 2.0
	mesh_box.material = mat
	spark.mesh = mesh_box
	scene_root.add_child(spark)
	spark.global_position = world_pos
	get_tree().create_timer(0.55).timeout.connect(spark.queue_free)
