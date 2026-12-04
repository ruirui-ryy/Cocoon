class_name ArenaCrystal
extends Node3D

signal collected(value: int, world_pos: Vector3)

var crystal_value: int = 12
var crystal_tier: int = 0
var _sand: SandTerrain
var _player: Player
var _sound: SoundManager
var _stage: Node
var _vel: Vector3 = Vector3.ZERO
var _grounded: bool = false
var _collected: bool = false
var _age: float = 0.0
var _spin_node: Node3D
var _bob_phase: float = 0.0


func setup(sand: SandTerrain, player: Player, sound: SoundManager, stage: Node, value: int, tier: int, init_vel: Vector3) -> void:
	_sand = sand
	_player = player
	_sound = sound
	_stage = stage
	crystal_value = value
	crystal_tier = tier
	_vel = init_vel
	_bob_phase = randf_range(0.0, TAU)
	var visuals: Dictionary = ArenaModels.build_crystal(self, tier)
	_spin_node = visuals.get("spin") as Node3D


func _physics_process(delta: float) -> void:
	if _collected:
		return
	_age += delta
	if _age >= 45.0:
		queue_free()
		return
	if _age >= 40.0 and _spin_node != null:
		_spin_node.visible = int(_age * 10.0) % 2 == 0

	if _spin_node != null:
		_spin_node.rotate_y(2.4 * delta)
		_spin_node.position.y = sin(_age * 3.8 + _bob_phase) * 0.08 if _grounded else 0.0

	var magnet_r: float = 7.5
	if _stage != null and _stage.has_method("get_crystal_magnet_radius"):
		magnet_r = float(_stage.call("get_crystal_magnet_radius"))

	if _stage != null and _stage.has_method("get_crystal_target"):
		_player = _stage.get_crystal_target(global_position)
	if _player != null and is_instance_valid(_player):
		var target: Vector3 = _player.global_position + Vector3(0.0, 0.9, 0.0)
		var to_p: Vector3 = target - global_position
		var dist: float = to_p.length()
		if dist <= 1.45:
			_collected = true
			if _sound != null:
				_sound.play_crystal_pickup()
			collected.emit(crystal_value, global_position)
			queue_free()
			return
		elif dist <= magnet_r and _age >= 0.28:
			var pull_speed: float = clampf(16.0 + (magnet_r - dist) * 2.2, 16.0, 32.0)
			global_position += (to_p / maxf(dist, 0.001)) * pull_speed * delta
			return

	if not _grounded:
		_vel.y -= 18.0 * delta
		global_position += _vel * delta
		if _sand != null and is_instance_valid(_sand):
			global_position.x = clampf(global_position.x, -23.4, 23.4)
			global_position.z = clampf(global_position.z, -23.4, 23.4)
			var floor_y: float = _sand.get_height_at_world_pos(global_position) + 0.38
			if global_position.y <= floor_y:
				global_position.y = floor_y
				_vel = Vector3.ZERO
				_grounded = true
		elif global_position.y <= 0.38:
			global_position.y = 0.38
			_vel = Vector3.ZERO
			_grounded = true
	elif _sand != null and is_instance_valid(_sand):
		global_position.y = _sand.get_height_at_world_pos(global_position) + 0.38
