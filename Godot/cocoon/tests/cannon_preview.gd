extends Node

## Offline visual check for the shoulder cannon deployment and the shrapnel fan.
## Boots the high-density arena, drives the real code paths, and writes frames to
## %TEMP% so a reviewer can eyeball the timing without a controller in hand.

var _stage: Node
var _player: Player
var _sand: SandTerrain
var _sound: SoundManager
var _dir: String


func _ready() -> void:
	_dir = OS.get_environment("TEMP")
	if _dir.is_empty():
		_dir = "user://"
	_stage = load("res://scenes/tutorial/12_ArenaTest.tscn").instantiate()
	add_child(_stage)
	await get_tree().create_timer(1.0).timeout
	_player = _stage.get_node_or_null("Player")
	_sand = _stage.get_node_or_null("SandTerrain")
	_sound = _stage.get_node_or_null("SoundManager")
	if _player == null or _sand == null:
		push_error("preview: arena nodes missing")
		get_tree().quit(1)
		return

	# 1) Stowed: nothing should be in frame.
	# Freeze the player: the arena's sand leveling otherwise slides the camera
	# around at 10 m/s and every frame becomes a different shot.
	_player.set_physics_process(false)
	# Park the camera on open sand: the arena spawn can put it inside a chunk.
	_player.global_position = Vector3(0.0, 1.2, 12.0)
	_player.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await _shot("cannon_park.png", 0.0)

	# 2) Deployment swing: grab two frames on the way in, one settled.
	_player.trigger_shoulder_recoil(1.0)
	await _shot("cannon_swing_a.png", 0.08)
	await _shot("cannon_swing_b.png", 0.08)
	_player.trigger_shoulder_recoil(1.0)
	await _shot("cannon_deploy.png", 0.30)

	# 3) Shrapnel fan, level with the lens so the shards read against the wall.
	var camera: Camera3D = _player.get_viewport().get_camera_3d()
	var forward: Vector3 = (-camera.global_transform.basis.z).rotated(camera.global_transform.basis.x, 0.08).normalized()
	var origin: Vector3 = camera.global_position + forward * 9.0
	var aim: Vector3 = origin + forward * 22.0 + Vector3.UP * 2.0
	ArenaShrapnelBurst.burst(_stage, _sand, origin, forward, aim, 3.0, 1.1, 0.0, false, 0.95, _player)
	await _shot("shrapnel_a.png", 0.06)
	await _shot("shrapnel_b.png", 0.10)
	await _shot("shrapnel_c.png", 0.17)

	# 4) Red-hot block fired off to the side, so the trail direction is obvious.
	_player.trigger_shoulder_recoil(1.0)
	var origin2: Vector3 = camera.global_position - camera.global_transform.basis.z * 5.0 + camera.global_transform.basis.x * 3.4
	ArenaShrapnelBurst.burst(_stage, _sand, origin2, forward, aim, 2.4, 1.0, 0.85, false, 0.6, _player)
	await _shot("shrapnel_side.png", 0.10)

	await get_tree().create_timer(0.3).timeout
	get_tree().quit(0)


func _shot(file_name: String, delay: float) -> void:
	if delay > 0.0:
		await get_tree().create_timer(delay).timeout
	if DisplayServer.get_name() == "headless":
		print("[preview] skip %s (headless)" % file_name)
		return
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	if image == null:
		push_error("preview: no image")
		return
	var path := _dir.path_join(file_name)
	var err := image.save_png(path)
	print("[preview] %s -> %s (err %d)" % [file_name, path, err])
