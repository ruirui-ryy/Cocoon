class_name ArenaGadget
extends RigidBody3D

enum Type { MAG_BOMB, SAND_CANISTER }

var gadget_type: Type = Type.MAG_BOMB
var _sand: SandTerrain
var _sound: SoundManager
var _visuals: Dictionary = {}
var _triggered: bool = false
var _ground_fuse: float = -1.0
var _flight_fuse: float = 2.4


func setup(g_type: Type, sand: SandTerrain, sound: SoundManager) -> void:
	gadget_type = g_type
	_sand = sand
	_sound = sound

	collision_layer = 2
	collision_mask = 9
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	mass = 12.0

	var col: CollisionShape3D = CollisionShape3D.new()
	var s: SphereShape3D = SphereShape3D.new()
	s.radius = 0.26
	col.shape = s
	add_child(col)

	if gadget_type == Type.MAG_BOMB:
		_visuals = ArenaModels.build_mag_bomb(self)
	else:
		_visuals = ArenaModels.build_sand_canister(self)

	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
	if _triggered:
		return
	if gadget_type == Type.SAND_CANISTER:
		_activate()
		return
	if body.is_in_group("arena_enemies"):
		_activate()
	elif _ground_fuse < 0.0:
		_ground_fuse = 0.85


func _physics_process(delta: float) -> void:
	if _triggered:
		return

	var ring: Node3D = _visuals.get("ring") as Node3D
	if ring != null:
		ring.rotate_y(6.5 * delta)

	_flight_fuse -= delta
	if _flight_fuse <= 0.0:
		_activate()
		return

	if _sand != null and is_instance_valid(_sand) and _sand.is_within_bounds(global_position):
		var floor_y: float = _sand.get_height_at_world_pos(global_position)
		if global_position.y <= floor_y + 0.30:
			if gadget_type == Type.SAND_CANISTER:
				global_position.y = floor_y
				_activate()
				return
			elif _ground_fuse < 0.0:
				_ground_fuse = 0.75

	if _ground_fuse >= 0.0:
		_ground_fuse -= delta
		if _ground_fuse <= 0.0:
			_activate()


func detonate_now() -> void:
	if not _triggered:
		_activate()


func _activate() -> void:
	if _triggered:
		return
	_triggered = true

	var pos: Vector3 = global_position
	if _sand != null and is_instance_valid(_sand) and _sand.is_within_bounds(pos):
		pos.y = clampf(pos.y, _sand.get_height_at_world_pos(pos), 8.0)

	var parent_fx: Node = get_parent()

	if gadget_type == Type.SAND_CANISTER:
		if _sand != null and is_instance_valid(_sand):
			_sand.spawn_magnetized_spire(pos, 3.1, 3.3)
		ArenaVFX.spawn_shockwave_ring(parent_fx, pos, 3.6, Color(0.24, 0.92, 1.0), 0.35)
		ArenaVFX.spawn_floating_label(parent_fx, pos + Vector3(0.0, 2.2, 0.0), "磁砂壁垒升起!", Color(0.28, 0.94, 1.0))
		if _sound != null:
			_sound.play_deploy()
	else:
		if _sand != null and is_instance_valid(_sand):
			_sand.carve_crater(pos, 3.2, 1.55, true)
		ArenaVFX.spawn_shockwave_ring(parent_fx, pos, 6.5, Color(1.0, 0.45, 0.16), 0.42)
		if _sound != null:
			_sound.play_explosion()

		var tree: SceneTree = get_tree()
		if tree != null:
			for e: Node in tree.get_nodes_in_group("arena_enemies"):
				if e is Node3D and is_instance_valid(e) and not e.is_queued_for_deletion():
					var e_pos: Vector3 = (e as Node3D).global_position
					var diff: Vector3 = e_pos - pos
					var dist: float = diff.length()
					if dist <= 6.6:
						var falloff: float = lerpf(1.0, 0.62, dist / 6.6)
						var dmg: float = 92.0 * falloff
						var horiz: Vector3 = Vector3(diff.x, 0.0, diff.z)
						var dir: Vector3 = horiz.normalized() if horiz.length_squared() > 0.01 else Vector3.FORWARD
						var impulse: Vector3 = dir * (12.0 * falloff) + Vector3(0.0, 7.2 * falloff, 0.0)
						if e.has_method("apply_blast_launch"):
							e.call("apply_blast_launch", impulse)
						if e.has_method("take_damage"):
							e.call("take_damage", dmg, "磁暴炸弹", impulse, true)

	queue_free()
