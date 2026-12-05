class_name ArenaSandWave
extends Node3D

## A real terrain sand wave: it carves loose sand from behind its crest and piles
## it into the front, so the wall of sand is actual height-field data instead of
## a sprite. Enemies caught by the crest take one heavy hit and are then shoved
## along; magnetised walls stop the wave and get destabilised.

const SAMPLES: int = 15
const FADE_TIME: float = 0.45

var sand: SandTerrain
var player: Player
var direction: Vector3 = Vector3.FORWARD
var speed: float = 16.0
var distance: float = 14.5
var half_width: float = 3.2
var height: float = 1.15
var damage: float = 48.0
var impulse: float = 1150.0
var charge: float = 1.0

var _travelled: float = 0.0
var _hit_ids: Dictionary = {}
var _energy: float = 1.0
var _fading: float = -1.0
var _front_im: ImmediateMesh
var _back_im: ImmediateMesh
var _front_mesh: MeshInstance3D
var _back_mesh: MeshInstance3D
var _spray: CPUParticles3D
var _base_y: float = 0.0


static func spawn(parent: Node, terrain: SandTerrain, owner_player: Player, origin: Vector3, forward: Vector3, wave_charge: float) -> ArenaSandWave:
	if parent == null or not is_instance_valid(parent) or terrain == null:
		return null
	var wave: ArenaSandWave = ArenaSandWave.new()
	wave.name = "ArenaSandWave"
	wave.sand = terrain
	wave.player = owner_player
	wave.charge = clampf(wave_charge, 0.0, 1.0)
	parent.add_child(wave)

	var flat: Vector3 = Vector3(forward.x, 0.0, forward.z)
	if flat.length_squared() < 0.0001:
		flat = Vector3.FORWARD
	wave.direction = flat.normalized()
	wave.speed = ArenaPhysicsConfig.sand_wave_speed * lerpf(0.85, 1.0, wave.charge)
	wave.distance = ArenaPhysicsConfig.sand_wave_distance * lerpf(0.72, 1.0, wave.charge)
	wave.half_width = ArenaPhysicsConfig.sand_wave_half_width * lerpf(0.82, 1.0, wave.charge)
	wave.height = ArenaPhysicsConfig.sand_wave_height * lerpf(0.72, 1.0, wave.charge)
	wave.damage = ArenaPhysicsConfig.sand_wave_damage * lerpf(0.7, 1.0, wave.charge)
	wave.impulse = ArenaPhysicsConfig.sand_wave_impulse * lerpf(0.7, 1.0, wave.charge)

	var start: Vector3 = origin + wave.direction * 1.6
	start.y = terrain.get_height_at_world_pos(start)
	wave.global_position = start
	wave._base_y = start.y
	return wave


func _ready() -> void:
	_front_im = ImmediateMesh.new()
	_back_im = ImmediateMesh.new()
	var mat: StandardMaterial3D = _make_material(0.86)
	var mat_back: StandardMaterial3D = _make_material(0.38)
	_front_mesh = MeshInstance3D.new()
	_front_mesh.mesh = _front_im
	_front_mesh.material_override = mat
	_front_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_front_mesh)
	_back_mesh = MeshInstance3D.new()
	_back_mesh.mesh = _back_im
	_back_mesh.material_override = mat_back
	_back_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_back_mesh)

	_spray = CPUParticles3D.new()
	_spray.amount = 110
	_spray.lifetime = 0.85
	_spray.explosiveness = 0.0
	_spray.randomness = 0.55
	_spray.local_coords = false
	_spray.direction = direction
	_spray.spread = 22.0
	_spray.initial_velocity_min = 3.5
	_spray.initial_velocity_max = 9.5
	_spray.gravity = Vector3(0.0, -7.5, 0.0)
	_spray.scale_amount_min = 0.05
	_spray.scale_amount_max = 0.17
	_spray.color = Color(0.72, 0.45, 0.24, 0.85)
	_spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_spray.emission_box_extents = Vector3(half_width * 0.9, 0.35, 0.4)
	add_child(_spray)
	_spray.global_position = global_position + Vector3.UP * height * 0.5

	_rebuild_curtains()


func _make_material(alpha: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1.0, 1.0, 1.0, alpha)
	mat.emission_enabled = true
	mat.emission = Color(0.40, 0.22, 0.11)
	mat.emission_energy_multiplier = 0.85
	mat.disable_receive_shadows = true
	return mat


func _physics_process(delta: float) -> void:
	if sand == null or not is_instance_valid(sand):
		queue_free()
		return

	if _fading >= 0.0:
		_fading += delta
		var a: float = clampf(1.0 - _fading / FADE_TIME, 0.0, 1.0)
		_apply_alpha(a)
		if a <= 0.01:
			queue_free()
		return

	var step: float = speed * _energy * delta
	_travelled += step

	sand.apply_sand_wave_step(global_position, direction, half_width, height, delta)
	_sweep_enemies()
	_check_barrier()
	_rebuild_curtains()

	global_position += direction * step
	_spray.global_position = global_position + Vector3.UP * height * 0.5

	if _travelled >= distance or _energy <= 0.02:
		_fading = 0.0
		_spray.emitting = false


func _sweep_enemies() -> void:
	if player == null or not is_instance_valid(player):
		return
	var perp: Vector3 = Vector3(-direction.z, 0.0, direction.x)
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node: Node in tree.get_nodes_in_group("arena_enemies"):
		var enemy := node as Node3D
		if enemy == null or not is_instance_valid(enemy) or enemy.get("_dead") == true:
			continue
		var rel: Vector3 = enemy.global_position - global_position
		var along: float = rel.dot(direction)
		var lateral: float = absf(rel.dot(perp))
		if along < -1.4 or along > 1.6 or lateral > half_width + 0.9:
			continue
		if rel.y > height + 2.2 or rel.y < -1.8:
			continue
		var id: int = enemy.get_instance_id()
		if _hit_ids.has(id):
			# Still shove along while the crest is on top of it.
			if enemy.has_method("apply_magnetic_force"):
				enemy.call("apply_magnetic_force", direction * impulse * 0.35, 0.016, &"push")
			continue
		_hit_ids[id] = true
		_take_hit(enemy)


func _take_hit(enemy: Node3D) -> void:
	var response: float = 1.0
	if enemy.has_method("get_magnetic_response"):
		response = float(enemy.call("get_magnetic_response"))
	var dmg: float = damage * response
	if enemy.has_method("take_damage"):
		enemy.call("take_damage", dmg, "动能沙浪冲杀", direction * 6.0, false, ArenaVFX.DamageType.PHYSICAL, true)
	if enemy.has_method("apply_magnetic_impulse"):
		enemy.call("apply_magnetic_impulse", (direction + Vector3.UP * 0.35) * impulse * response, &"push")
	if enemy.has_method("mark_physics_impact_active"):
		enemy.call("mark_physics_impact_active", 3.0)


func _check_barrier() -> void:
	var ahead: Vector3 = global_position + direction * 1.15
	if not sand.is_within_bounds(ahead):
		return
	if not sand.is_magnetized_at_world_pos(ahead):
		return
	var h: float = sand.get_height_at_world_pos(ahead)
	if h < 0.55:
		return
	sand.mark_magnetized_unstable_at_world_pos(ahead, 1.8)
	_energy = maxf(0.0, _energy - 0.06)
	if randf() < 0.22:
		ArenaVFX.spawn_shockwave_ring(get_parent(), ahead, 1.6, Color(0.62, 0.52, 1.0), 0.3)


func _rebuild_curtains() -> void:
	_build_curtain(_front_im, 0.0, 1.0, Color(0.86, 0.62, 0.38), Color(0.34, 0.20, 0.11))
	_build_curtain(_back_im, -1.15, 0.58, Color(0.72, 0.50, 0.30), Color(0.26, 0.16, 0.09))


func _build_curtain(im: ImmediateMesh, back_offset: float, height_scale: float, top_color: Color, bottom_color: Color) -> void:
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var perp: Vector3 = Vector3(-direction.z, 0.0, direction.x)
	for i: int in range(SAMPLES):
		var u: float = float(i) / float(SAMPLES - 1) * 2.0 - 1.0
		var lateral: float = u * half_width
		var pos: Vector3 = global_position + perp * lateral + direction * back_offset
		var ground: float = sand.get_height_at_world_pos(pos)
		var profile: float = pow(maxf(1.0 - absf(u), 0.0), 1.7)
		var crest: float = ground + height * height_scale * profile * lerpf(0.45, 1.0, _energy)
		var jitter: float = sin(float(i) * 2.7 + _travelled * 5.0) * 0.045
		var local_xz: Vector3 = perp * lateral + direction * back_offset
		im.surface_set_color(bottom_color)
		im.surface_set_uv(Vector2(u * 0.5 + 0.5, 0.0))
		im.surface_add_vertex(Vector3(local_xz.x, ground - 0.25 - global_position.y, local_xz.z))
		im.surface_set_color(top_color)
		im.surface_set_uv(Vector2(u * 0.5 + 0.5, 1.0))
		im.surface_add_vertex(Vector3(local_xz.x, crest + jitter - global_position.y, local_xz.z))
	im.surface_end()


func _apply_alpha(a: float) -> void:
	for mi: MeshInstance3D in [_front_mesh, _back_mesh]:
		if mi != null and mi.material_override is StandardMaterial3D:
			var m: StandardMaterial3D = mi.material_override
			var base: float = 0.86 if mi == _front_mesh else 0.38
			m.albedo_color.a = base * a
