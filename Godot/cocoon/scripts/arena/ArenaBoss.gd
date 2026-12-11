extends AnimatableBody3D

signal player_hit(target: Player, damage: float, knockback: Vector3)
signal defeated
signal enraged
signal callout(message: String, color: Color)

enum Attack { IDLE, SHOCKWAVE, AIM_RUSH, RUSH, SALVO }

const BODY_LAYER := 16
const GOLD := Color(1.0, 0.61, 0.11)
const CYAN := Color(0.18, 0.85, 1.0)
const RED := Color(1.0, 0.13, 0.065)
const WAVE_SPEED := 52.0
const WAVE_RADIUS := 175.0
const WAVE_HEIGHT := 4.2
const RUSH_SPEED := 38.0
const ATTACKS := [Attack.SHOCKWAVE, Attack.AIM_RUSH, Attack.SALVO]

var max_hp := 2400.0
var stagger_threshold := 420.0
var stagger_duration := 5.0
var hp := max_hp
var stagger := 0.0
var stagger_left := 0.0
var is_enraged := false
var attack := Attack.IDLE

var player: Player
var terrain: SandTerrain
var sound: SoundManager
var arena_limit := 190.0

var _torso: Node3D
var _core: Node3D
var _torso_collisions: Dictionary[CollisionShape3D, Vector3] = {}
var _shield: MeshInstance3D
var _shield_collider: CollisionShape3D
var _pylons: Array[Node3D] = []
var _core_material: StandardMaterial3D
var _pylon_material: StandardMaterial3D
var _gold_material: StandardMaterial3D
var _red_material: StandardMaterial3D
var _wave_material: StandardMaterial3D
var _telegraph: MeshInstance3D
var _phase_time := 2.4
var _clock := 0.0
var _next_attack := 0
var _rush_direction := Vector3.ZERO
var _rush_hit := false
var _dust_timer := 0.0
var _impact_fx_timer := 0.0
var _previous_player := Vector3.ZERO
var _rush_beam := BoxMesh.new()
var _plasma_mesh := SphereMesh.new()
var _waves: Array[Dictionary] = []
var _orbs: Array[Dictionary] = []


func _ready() -> void:
	add_to_group("arena_boss")
	collision_layer = BODY_LAYER | 8
	collision_mask = 0
	sync_to_physics = false
	hp = max_hp
	_previous_player = player.global_position
	_build_model()


func _physics_process(delta: float) -> void:
	if hp <= 0.0 or not is_instance_valid(player):
		return
	_clock += delta
	_impact_fx_timer = maxf(0.0, _impact_fx_timer - delta)
	if stagger_left > 0.0:
		stagger_left = maxf(0.0, stagger_left - delta)
		if stagger_left <= 0.0:
			_shield.show()
			_shield_collider.set_deferred("disabled", false)
	else:
		_step_attack(delta)
	_step_waves(delta)
	_step_orbs(delta)
	_previous_player = player.global_position
	_torso.rotation.x = move_toward(_torso.rotation.x, 0.62 if stagger_left > 0.0 else 0.0, delta * 2.8)
	for shape: CollisionShape3D in _torso_collisions:
		shape.position = _torso.transform * _torso_collisions[shape]
		shape.rotation.x = _torso.rotation.x
	var pylon_energy := 5.0 if is_enraged else 2.5
	if attack == Attack.SALVO:
		pylon_energy += 2.0 + 2.0 * sin(_clock * 24.0)
	_pylon_material.emission_energy_multiplier = pylon_energy
	_core.rotate_y(delta * (3.4 if is_enraged else 1.7))
	for i in _pylons.size():
		_pylons[i].position.y = 11.2 + sin(_clock * 2.6 + i * PI) * 0.65
		_pylons[i].rotate_y(delta * (1.0 if i == 0 else -1.0))


func take_cannon_hit(hit_pos: Vector3, damage: float, charge: float, is_reflected: bool) -> void:
	_take_weapon_hit(hit_pos, damage, 0.55 + charge * 0.45, is_reflected)


func get_ricochet_target() -> Vector3:
	return _core.global_position


func take_shrapnel_hit(hit_pos: Vector3, damage: float, bounce_count: int) -> void:
	_take_weapon_hit(hit_pos, damage, 0.65, bounce_count > 0)


func take_magnet_explosion(center: Vector3, power: float) -> void:
	var local := to_local(center)
	var nearest := Vector3(clampf(local.x, -4.0, 4.0), clampf(local.y, 0.0, 16.0), clampf(local.z, -3.5, 3.5))
	var distance := local.distance_to(nearest)
	if distance >= 20.0:
		return
	var strength := clampf(power, 0.25, 2.0) * lerpf(1.0, 0.35, distance / 20.0)
	_apply_damage(center, 240.0 * strength, 340.0 * strength, attack == Attack.RUSH, ArenaVFX.DamageType.EXPLOSIVE)


func take_fodder_impact(impact_speed: float, mass: float, hit_pos: Vector3) -> void:
	if impact_speed < 12.0:
		return
	var momentum := impact_speed * mass
	callout.emit("巨像破甲 · 动能撞击", GOLD)
	_apply_damage(hit_pos, minf(momentum * 0.36, 650.0), momentum * 0.52,
		attack == Attack.RUSH, ArenaVFX.DamageType.PHYSICAL)


func _take_weapon_hit(hit_pos: Vector3, damage: float, stagger_scale: float, reflected: bool) -> void:
	var local := to_local(hit_pos)
	var torso_hit := _torso.transform.affine_inverse() * local
	var core_hit := torso_hit.y >= 10.2 and local.z <= 2.2
	var behind := Vector2(local.x, local.z).normalized().y < -0.2
	var vulnerable := core_hit or behind
	var multiplier := 1.0 if stagger_left > 0.0 else (3.0 if vulnerable else 0.30)
	if stagger_left <= 0.0 and not vulnerable and _impact_fx_timer <= 0.0 and is_instance_valid(sound):
		sound.play_harden_ricochet()
	var armor_damage := damage * stagger_scale * (2.25 if vulnerable else 0.22)
	if reflected and core_hit:
		armor_damage *= 1.6
	_apply_damage(hit_pos, damage * multiplier, armor_damage, false, ArenaVFX.DamageType.PHYSICAL)


func _apply_damage(at: Vector3, damage: float, armor_damage: float, instant: bool, damage_type: int) -> void:
	if hp <= 0.0 or damage <= 0.0:
		return
	if stagger_left > 0.0:
		damage *= 2.5
	hp = maxf(0.0, hp - damage)
	if _impact_fx_timer <= 0.0:
		_impact_fx_timer = 0.11
		ArenaVFX.spawn_damage_number(get_parent(), at, damage, damage_type, damage >= 100.0)
		ArenaVFX.spawn_enemy_hit_sparks(get_parent(), at, global_position.direction_to(at), GOLD, 7)
	if hp <= 0.0:
		hide()
		clear_projectiles()
		set_deferred("collision_layer", 0)
		defeated.emit()
		queue_free()
		return
	if stagger_left <= 0.0:
		stagger += armor_damage
		if instant or stagger >= stagger_threshold:
			_enter_stagger()
	if not is_enraged and hp <= max_hp * 0.5:
		is_enraged = true
		_set_emission(_core_material, GOLD, 6.0)
		_set_emission(_pylon_material, RED, 5.0)
		_launch_wave(global_position, 0.0)
		_launch_wave(global_position, 0.9)
		enraged.emit()


func _enter_stagger() -> void:
	stagger = 0.0
	stagger_left = stagger_duration
	_shield.hide()
	_shield_collider.set_deferred("disabled", true)
	_telegraph.hide()
	attack = Attack.IDLE
	_phase_time = 0.75
	callout.emit("破防硬直!", GOLD)
	if is_instance_valid(sound):
		sound.play_armor_break()


func _step_attack(delta: float) -> void:
	_phase_time -= delta
	match attack:
		Attack.IDLE:
			_face_player(delta)
			if _phase_time <= 0.0:
				_begin_attack(ATTACKS[_next_attack])
				_next_attack = (_next_attack + 1) % ATTACKS.size()
		Attack.SHOCKWAVE:
			_telegraph.scale = Vector3.ONE * lerpf(0.5, 1.0, 1.0 - clampf(_phase_time / 1.6, 0.0, 1.0))
			if _phase_time <= 0.0:
				_launch_wave(global_position, 0.0)
				if is_enraged:
					_launch_wave(global_position, 0.9)
				_finish_attack()
		Attack.AIM_RUSH:
			_face_player(delta)
			_update_rush_telegraph()
			if _phase_time <= 0.0:
				attack = Attack.RUSH
				_phase_time = 2.45
				_rush_direction = global_basis.z
				_rush_hit = false
				_dust_timer = 0.0
				_telegraph.hide()
		Attack.RUSH:
			_step_rush(delta)
		Attack.SALVO:
			_face_player(delta)
			if _phase_time <= 0.0:
				_fire_salvo()
				_finish_attack()


func _begin_attack(next: Attack) -> void:
	attack = next
	match attack:
		Attack.SHOCKWAVE:
			_phase_time = 1.6
			_telegraph.mesh = _torus(4.0, 4.8)
			_telegraph.material_override = _gold_material
			_telegraph.position = Vector3.UP * 0.35
			_telegraph.scale = Vector3.ONE * 0.5
			callout.emit("贴地扩张冲击波 · 跳跃越浪", GOLD)
		Attack.AIM_RUSH:
			_phase_time = 2.0
			_update_rush_telegraph()
			callout.emit("红线锁定磁能冲锋", RED)
		Attack.SALVO:
			_phase_time = 1.4
			_telegraph.mesh = _torus(7.7, 8.1)
			_telegraph.material_override = _core_material
			_telegraph.position = Vector3.UP * 12.0
			_telegraph.scale = Vector3.ONE
			callout.emit("磁轨齐射 · 滑行闪避", CYAN)
	_telegraph.show()


func _finish_attack() -> void:
	_telegraph.hide()
	attack = Attack.IDLE
	_phase_time = 0.85 if is_enraged else 1.8


func _face_player(delta: float) -> void:
	var offset := player.global_position - global_position
	if Vector2(offset.x, offset.z).length_squared() > 1.0:
		rotation.y = lerp_angle(rotation.y, atan2(offset.x, offset.z), 1.0 - exp(-4.0 * delta))


func _update_rush_telegraph() -> void:
	var reach := clampf(global_position.distance_to(player.global_position) + 10.0, 20.0, 95.0)
	_telegraph.mesh = _rush_beam
	_telegraph.material_override = _red_material
	_telegraph.position = Vector3(0.0, 3.0, reach * 0.5)
	_telegraph.scale = Vector3(1.0, 1.0, reach)


func _step_rush(delta: float) -> void:
	var from := global_position
	var next := from + _rush_direction * RUSH_SPEED * delta
	next.x = clampf(next.x, -arena_limit, arena_limit)
	next.z = clampf(next.z, -arena_limit, arena_limit)
	next.y = terrain.get_height_at_world_pos(next)
	var query := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 2.0, next + Vector3.UP * 2.0 + _rush_direction * 4.0, 2)
	var obstacle := get_world_3d().direct_space_state.intersect_ray(query)
	if not obstacle.is_empty() and terrain.get_build_magnet_state(obstacle.position, obstacle.collider) == 1:
		_enter_stagger()
		return
	global_position = next
	var relative_from := _previous_player - from
	var relative_to := player.global_position - next
	var horizontal_from := relative_from * Vector3(1, 0, 1)
	var horizontal_to := relative_to * Vector3(1, 0, 1)
	if not _rush_hit and relative_to.y > -2.0 and relative_to.y < 13.0:
		if Geometry3D.get_closest_point_to_segment(Vector3.ZERO, horizontal_from, horizontal_to).length() < 6.0:
			_rush_hit = true
			player_hit.emit(player, 58.0, _rush_direction * 28.0 + Vector3.UP * 12.0)
	_dust_timer -= delta
	if _dust_timer <= 0.0:
		_dust_timer = 0.09
		ArenaVFX.spawn_shockwave_ring(get_parent(), from + Vector3.UP * 0.3, 6.0, GOLD, 0.28)
	if _phase_time <= 0.0 or Vector2(from.x, from.z).distance_to(Vector2(next.x, next.z)) < 0.05:
		_finish_attack()


func _launch_wave(origin: Vector3, delay: float) -> void:
	var visual := _mesh(get_parent(), Vector3.ZERO, ImmediateMesh.new(), _wave_material)
	visual.hide()
	_waves.append({"origin": origin, "delay": delay, "radius": 4.0, "mesh": visual, "hit": false})


func _step_waves(delta: float) -> void:
	for i in range(_waves.size() - 1, -1, -1):
		var wave := _waves[i]
		wave.delay -= delta
		if wave.delay > 0.0:
			continue
		var old_radius: float = wave.radius
		var radius := minf(WAVE_RADIUS, old_radius + WAVE_SPEED * delta)
		wave.radius = radius
		var origin: Vector3 = wave.origin
		var at := player.global_position
		var old_offset := Vector2(_previous_player.x - origin.x, _previous_player.z - origin.z).length() - old_radius
		var offset := Vector2(at.x - origin.x, at.z - origin.z).length() - radius
		if not wave.hit and minf(offset, old_offset) <= 1.2 and maxf(offset, old_offset) >= -1.2:
			var fraction := clampf(old_offset / (old_offset - offset), 0.0, 1.0) if not is_equal_approx(old_offset, offset) else 1.0
			var contact := _previous_player.lerp(at, fraction)
			if contact.y - terrain.get_height_at_world_pos(contact) < WAVE_HEIGHT:
				wave.hit = true
				var outward := Vector3(contact.x - origin.x, 0, contact.z - origin.z).normalized()
				player_hit.emit(player, 38.0, outward * 16.0 + Vector3.UP * 9.0)
		if radius >= WAVE_RADIUS:
			wave.mesh.queue_free()
			_waves.remove_at(i)
		else:
			_draw_wave(wave.mesh, origin, radius)


func _draw_wave(visual: MeshInstance3D, origin: Vector3, radius: float) -> void:
	var strip := visual.mesh as ImmediateMesh
	strip.clear_surfaces()
	strip.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var to_mesh := visual.global_transform.affine_inverse()
	for i in range(161):
		var angle := float(i) * TAU / 160.0
		var outward := Vector3(cos(angle), 0.0, sin(angle))
		var foot := origin + outward * radius
		foot.y = terrain.get_height_at_world_pos(foot) + 0.18
		strip.surface_add_vertex(to_mesh * (foot - outward * 0.7))
		strip.surface_add_vertex(to_mesh * (foot + outward * 0.7 + Vector3.UP * WAVE_HEIGHT))
	strip.surface_end()
	visual.show()


func _fire_salvo() -> void:
	var target := player.global_position + Vector3.UP + (player.velocity * Vector3(1, 0, 1)).limit_length(26.0) * 0.55
	for pylon in _pylons:
		var origin := pylon.global_position
		for angle: float in [-0.16, 0.0, 0.16]:
			var direction := origin.direction_to(target).rotated(Vector3.UP, angle)
			var orb := _mesh(get_parent(), Vector3.ZERO, _plasma_mesh, _pylon_material)
			orb.global_position = origin
			_orbs.append({"mesh": orb, "velocity": direction * (35.0 if is_enraged else 29.0), "life": 5.0})


func _step_orbs(delta: float) -> void:
	for i in range(_orbs.size() - 1, -1, -1):
		var shot := _orbs[i]
		var visual: MeshInstance3D = shot.mesh
		var from := visual.global_position
		var next: Vector3 = from + shot.velocity * delta
		var query := PhysicsRayQueryParameters3D.create(from, next, 3)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var endpoint: Vector3 = hit.get("position", next)
		var relative_from := from - (_previous_player + Vector3.UP)
		var relative_to := endpoint - (player.global_position + Vector3.UP)
		var struck: bool = hit.get("collider") == player
		if hit.is_empty():
			struck = Geometry3D.get_closest_point_to_segment(Vector3.ZERO, relative_from, relative_to).length_squared() < 2.25
		if struck:
			player_hit.emit(player, 23.0, Vector3(shot.velocity).normalized() * 12.0)
		shot.life -= delta
		if struck or not hit.is_empty() or shot.life <= 0.0:
			if struck or not hit.is_empty():
				ArenaVFX.spawn_shockwave_ring(get_parent(), endpoint, 2.2, CYAN, 0.2)
			visual.queue_free()
			_orbs.remove_at(i)
		else:
			visual.global_position = next


func clear_projectiles() -> void:
	for wave in _waves:
		wave.mesh.queue_free()
	for orb in _orbs:
		orb.mesh.queue_free()
	_waves.clear()
	_orbs.clear()


func _build_model() -> void:
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.14, 0.17, 0.20)
	iron.metallic = 0.8
	iron.roughness = 0.36
	var obsidian := iron.duplicate() as StandardMaterial3D
	obsidian.albedo_color = Color(0.035, 0.043, 0.063)
	_core_material = _glow(CYAN, 4.0)
	_pylon_material = _glow(CYAN, 2.5)
	_gold_material = _glow(GOLD, 3.5)
	_red_material = _glow(RED, 3.0)
	_wave_material = _glow(GOLD, 3.8)
	_wave_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_wave_material.albedo_color.a = 0.65
	_wave_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_rush_beam.size = Vector3(1.1, 0.22, 1.0)
	_plasma_mesh.radius = 0.83
	_plasma_mesh.height = 1.66
	_plasma_mesh.radial_segments = 12
	_plasma_mesh.rings = 6

	_mesh(self, Vector3.UP * 2.0, _cylinder(3.4, 5.2, 3.8, 8), iron)
	_mesh(self, Vector3.UP * 1.1, _torus(4.0, 4.8), _gold_material)
	_mesh(self, Vector3.UP * 4.0, _cylinder(3.15, 3.5, 2.8, 8), obsidian)
	_add_box_collision(Vector3(0, 3, 0), Vector3(9.5, 6.0, 8.0))

	_torso = Node3D.new()
	_torso.position.y = 5.0
	add_child(_torso)
	_mesh(_torso, Vector3.UP * 4.7, _cylinder(4.3, 2.7, 8.0, 8), obsidian)
	_add_box_collision(Vector3(0, 10, 0), Vector3(8.0, 10.0, 6.8), true)
	for side: float in [-1.0, 1.0]:
		for depth: float in [-2.75, 2.75]:
			var thruster := _mesh(self, Vector3(side * 3.8, 1.2, depth), _cylinder(0.95, 1.35, 2.2, 6), iron)
			thruster.rotation.z = side * 0.28
			_mesh(thruster, Vector3.DOWN * 0.85, _torus(1.10, 1.27), _gold_material)
		var arm := _mesh(_torso, Vector3(side * 4.15, 5.0, -0.25), _box(Vector3(1.55, 3.6, 1.6)), obsidian)
		arm.rotation.z = side * -0.4
		var plate := _mesh(_torso, Vector3(side * 2.8, 5.6, 2.25), _box(Vector3(2.4, 6.8, 2.6)), iron)
		plate.rotation.z = side * -0.30
		_mesh(plate, Vector3(0, 0, 1.38), _box(Vector3(0.25, 4.8, 0.14)), _gold_material)

		var pylon := Node3D.new()
		pylon.position = Vector3(side * 6.45, 11.2, 0)
		add_child(pylon)
		_pylons.append(pylon)
		_mesh(pylon, Vector3.ZERO, _cylinder(1.3, 1.75, 4.3, 6), iron)
		_mesh(pylon, Vector3.UP * 0.8, _torus(1.55, 1.83), _pylon_material)
		_mesh(pylon, Vector3.DOWN * 2.05, _cylinder(0.9, 0.35, 1.4, 6), _pylon_material)
		_add_box_collision(Vector3(side * 6.45, 11.2, 0), Vector3(2.9, 4.6, 2.9))

	_core = Node3D.new()
	_core.position = Vector3(0, 11.6, -1.75)
	_torso.add_child(_core)
	_mesh(_core, Vector3.ZERO, _cylinder(1.55, 1.95, 4.2, 6), _core_material)
	for i in range(3):
		var band := _mesh(_core, Vector3.UP * (i - 1) * 1.2, _torus(2.0, 2.22), _gold_material)
		band.rotation.z = (i - 1) * 0.27
	var back := _mesh(_torso, Vector3(0, 8.0, -3.5), _torus(1.35, 1.85), _core_material)
	back.rotation.x = PI * 0.5
	_add_box_collision(Vector3(0, 16.8, -1.75), Vector3(4.0, 5.0, 4.0), true)
	_add_box_collision(Vector3(0, 13.0, -3.5), Vector3(3.4, 3.6, 1.0), true)

	var shield_material := _glow(CYAN, 1.5)
	shield_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shield_material.albedo_color.a = 0.23
	shield_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var shield_mesh := ImmediateMesh.new()
	shield_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in range(33):
		var angle := lerpf(-1.42, 1.42, i / 32.0)
		var rim := Vector3(sin(angle) * 7.4, 0, cos(angle) * 6.4)
		shield_mesh.surface_add_vertex(rim + Vector3.UP * 1.0)
		shield_mesh.surface_add_vertex(rim + Vector3.UP * 19.2)
	shield_mesh.surface_end()
	_shield = _mesh(self, Vector3.ZERO, shield_mesh, shield_material)
	_shield_collider = _add_box_collision(Vector3(0.0, 10.1, 5.4), Vector3(13.6, 18.2, 1.4))
	_telegraph = _mesh(self, Vector3.ZERO, _rush_beam, _red_material)
	_telegraph.hide()


func _add_box_collision(at: Vector3, size: Vector3, follows_torso: bool = false) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = at
	add_child(collision)
	if follows_torso:
		_torso_collisions[collision] = at - _torso.position
	return collision


func _mesh(parent: Node3D, at: Vector3, geometry: Mesh, material: Material) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.mesh = geometry
	visual.material_override = material
	visual.position = at
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if geometry is ImmediateMesh else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(visual)
	return visual


func _torus(inner: float, outer: float) -> TorusMesh:
	var geometry := TorusMesh.new()
	geometry.inner_radius = inner
	geometry.outer_radius = outer
	geometry.rings = 40
	geometry.ring_segments = 8
	return geometry


func _cylinder(top: float, bottom: float, height: float, sides: int) -> CylinderMesh:
	var geometry := CylinderMesh.new()
	geometry.top_radius = top
	geometry.bottom_radius = bottom
	geometry.height = height
	geometry.radial_segments = sides
	geometry.rings = 1
	return geometry


func _box(size: Vector3) -> BoxMesh:
	var geometry := BoxMesh.new()
	geometry.size = size
	return geometry


func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_set_emission(material, color, energy)
	return material


func _set_emission(material: StandardMaterial3D, color: Color, energy: float) -> void:
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
