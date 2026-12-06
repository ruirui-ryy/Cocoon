extends Node3D

const MovementPlaygroundHUDScript = preload("res://scripts/playground/MovementPlaygroundHUD.gd")

const DROP_IN_POSITION := Vector3(-5.0, 10.3, 25.5)
const ZONE_SPAWNS := [
	DROP_IN_POSITION,
	Vector3(-22.0, 0.0, 20.0),
	Vector3(8.5, 0.0, 14.0),
	Vector3(17.5, 0.0, -14.0),
]
const ZONE_YAWS := [0.0, 0.0, -PI * 0.5, 0.0]

var _capture_before_tuning: bool = true

@onready var _sand_terrain: SandTerrain = $SandTerrain
@onready var _player: Player = $Player
@onready var _hud: MovementPlaygroundHUDScript = $MovementPlaygroundHUD
@onready var _sound: SoundManager = $SoundManager


func _ready() -> void:
	_player.set_sand_terrain(_sand_terrain)
	_player.set_sound_manager(_sound)
	_player.reset_requested.connect(reset_playground_terrain)
	_hud.bind_player(_player)
	_hud.terrain_reset_requested.connect(reset_playground_terrain)
	_hud.zone_requested.connect(teleport_to_zone)
	reset_playground_terrain()


func _physics_process(_delta: float) -> void:
	_sound.set_avalanche_loop(_sand_terrain.active_collapse_intensity)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_terrain"):
		reset_playground_terrain()
	elif event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		match key:
			KEY_TAB:
				_set_tuning_open(not _hud.is_drawer_open())
			KEY_ESCAPE:
				if not _hud.is_drawer_open():
					return
				_set_tuning_open(false)
			KEY_BACKSPACE:
				_player.reset_peak_speed()
			KEY_F1, KEY_F2, KEY_F3, KEY_F4:
				teleport_to_zone(key - KEY_F1)
			_:
				return
	else:
		return
	get_viewport().set_input_as_handled()


func _set_tuning_open(open: bool) -> void:
	if open:
		_capture_before_tuning = DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED
	_hud.set_drawer_open(open)
	_player.set_controls_paused(open)
	_player.set_mouse_captured(not open and _capture_before_tuning)


func reset_playground_terrain() -> void:
	_player.cancel_sculpting()
	_sand_terrain.set_terrain_preset(_preset_elevation, _preset_magnetized)


func teleport_to_zone(zone: int) -> void:
	if zone < 0 or zone >= ZONE_SPAWNS.size():
		return
	var spawn: Vector3 = ZONE_SPAWNS[zone]
	if zone != 0:
		spawn.y = _sand_terrain.get_height_at_world_pos(spawn) + 0.55
	_player.teleport_to(spawn, ZONE_YAWS[zone])


func _preset_elevation(x: float, z: float) -> float:
	var slope_weight: float = _zone_weight(x, -14.0, -13.0, 3.0, 4.0) * _zone_weight(z, -27.0, -25.0, 25.0, 29.0)
	var slope_y: float
	if z >= -2.0:
		var t: float = clampf((z + 2.0) / 26.0, 0.0, 1.0)
		# Cubic Hermite, level at the trough and still sloped at the deck.
		slope_y = -1.5 + 10.5 * t * t * (3.0 - 2.0 * t) + 8.32 * t * t * (t - 1.0)
		slope_y += maxf(z - 24.0, 0.0) * 0.32
	elif z >= -20.0:
		var distance: float = -z - 2.0
		# Ease into a constant 27-degree ramp over the first 8 meters.
		var entry: float = minf(distance, 8.0) / 8.0
		var rise: float = 8.0 * entry * entry * (entry - 0.5 * entry * entry)
		slope_y = -1.5 + tan(deg_to_rad(27.0)) * (rise + maxf(distance - 8.0, 0.0))
	else:
		slope_y = lerpf(5.63, 0.0, smoothstep(20.0, 25.0, -z))

	var roller_weight: float = _zone_weight(x, -29.0, -28.0, -16.0, -15.0) * _zone_weight(z, -28.0, -26.0, 24.0, 26.0)
	var roller_y: float = 2.4 * cos((z - 20.0) * TAU / 16.0)

	var bowl_weight: float = _zone_weight(x, 5.0, 7.0, 28.0, 29.0) * _zone_weight(z, 2.0, 5.0, 23.0, 26.0)
	var bowl_side: float = absf(x - 17.5) / 10.5
	var bowl_y: float = lerpf(-2.0, 6.5, smoothstep(0.0, 1.0, bowl_side))

	# The areas between the slopes are at ground level, including the free sculpt pit.
	return slope_y * slope_weight + roller_y * roller_weight + bowl_y * bowl_weight


func _preset_magnetized(x: float, z: float) -> bool:
	var left_lane: bool = x >= -13.0 and x <= -6.0 and z >= -26.0 and z <= 25.0
	var rollers: bool = x >= -28.0 and x <= -16.0 and z >= -26.0 and z <= 24.0
	var bowl: bool = x >= 7.0 and x <= 28.0 and z >= 2.0 and z <= 26.0
	return left_lane or rollers or bowl


func _zone_weight(value: float, outer_min: float, inner_min: float, inner_max: float, outer_max: float) -> float:
	return smoothstep(outer_min, inner_min, value) * (1.0 - smoothstep(inner_max, outer_max, value))
