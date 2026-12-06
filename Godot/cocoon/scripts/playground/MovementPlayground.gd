extends Node3D

const MovementPlaygroundHUDScript = preload("res://scripts/playground/MovementPlaygroundHUD.gd")
const ScenePauseMenuScript = preload("res://scripts/ui/ScenePauseMenu.gd")

const DROP_IN_POSITION := Vector3(-12.0, 19.4, 56.5)
const ZONE_SPAWNS := [
	DROP_IN_POSITION,
	Vector3(-47.0, 0.0, 48.0),
	Vector3(10.8, 23.0, 46.0),
	Vector3(36.0, 0.0, -26.0),
]
const ZONE_YAWS := [0.0, 0.0, -1.25, 0.0]

var _capture_before_tuning: bool = true
var _pause_menu = null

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
	_pause_menu = ScenePauseMenuScript.new()
	_pause_menu.resume_requested.connect(func() -> void: _set_pause_open(false))
	_pause_menu.restart_requested.connect(func() -> void:
		_set_pause_open(false)
		reset_playground_terrain()
	)
	add_child(_pause_menu)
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
				if _pause_menu != null and _pause_menu.is_open():
					_set_pause_open(false)
				_set_tuning_open(not _hud.is_drawer_open())
			KEY_ESCAPE:
				if _hud.is_drawer_open():
					_set_tuning_open(false)
				elif _pause_menu != null:
					_set_pause_open(not _pause_menu.is_open())
				else:
					return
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


func _set_pause_open(open: bool) -> void:
	if _pause_menu == null:
		return
	if open:
		_capture_before_tuning = DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED
	_pause_menu.set_open(open)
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
	var slope_weight: float = _zone_weight(x, -26.0, -24.0, 0.0, 2.0) * _zone_weight(z, -68.0, -62.0, 58.0, 64.0)
	var slope_y: float
	if z >= 6.0:
		var t: float = clampf((z - 6.0) / 48.0, 0.0, 1.0)
		# Match the deck lip's slope at the top and ease into the level trough.
		var drop_in_grade: float = tan(deg_to_rad(24.0))
		slope_y = -2.5 + 20.5 * t * t * (3.0 - 2.0 * t) + 48.0 * drop_in_grade * t * t * (t - 1.0)
		slope_y += clampf(z - 54.0, 0.0, 1.0) * drop_in_grade
	elif z >= -12.0:
		var t: float = (6.0 - z) / 18.0
		# A concave Hermite ramp with a level entrance and a 32-degree exit.
		slope_y = -2.5 + 6.5 * t * t * (3.0 - 2.0 * t) + 18.0 * tan(deg_to_rad(32.0)) * t * t * (t - 1.0)
	elif z >= -22.0:
		slope_y = lerpf(4.0, -0.5, smoothstep(12.0, 22.0, -z))
	else:
		var distance: float = -z - 22.0
		var grade: float = tan(deg_to_rad(22.0))
		# Ramp into the downslope over 4 m, then ease back to level over 12 m.
		var entrance: float = clampf(distance / 4.0, 0.0, 1.0)
		var runout: float = clampf((distance - 16.0) / 12.0, 0.0, 1.0)
		var descent: float = 4.0 * entrance * entrance * (1.0 - 0.5 * entrance)
		descent += clampf(distance - 4.0, 0.0, 12.0)
		descent += 12.0 * runout * (1.0 - runout * runout * (1.0 - 0.5 * runout))
		slope_y = -0.5 - grade * descent

	var roller_weight: float = _zone_weight(x, -66.0, -62.0, -32.0, -28.0) * _zone_weight(z, -61.0, -56.0, 54.0, 59.0)
	var roller_y: float = 3.8 * cos((z - 48.0) * TAU / 28.0)

	var bowl_weight: float = _zone_weight(x, 6.0, 10.0, 62.0, 68.0) * _zone_weight(z, 2.0, 6.0, 58.0, 64.0)
	var bowl_side: float = absf(x - 36.0)
	var u: float = minf(bowl_side / 18.0, 1.0)
	var bowl_y: float = lerpf(-10.0, 9.5, pow(u, 3.2))
	# Ease the upper wall's grade down to zero over the last eight metres.
	var rim: float = clampf((bowl_side - 18.0) / 8.0, 0.0, 1.0)
	var wall_grade: float = (9.5 + 10.0) * 3.2 / 18.0
	bowl_y += 8.0 * wall_grade * rim * (1.0 - 0.5 * rim)

	return slope_y * slope_weight + roller_y * roller_weight + bowl_y * bowl_weight


func _preset_magnetized(x: float, z: float) -> bool:
	var left_lane: bool = x >= -24.0 and x <= -13.0 and z >= -64.0 and z <= 58.0
	var rollers: bool = x >= -62.0 and x <= -32.0 and z >= -56.0 and z <= 54.0
	var bowl: bool = x >= 10.0 and x <= 62.0 and z >= 6.0 and z <= 58.0
	return left_lane or rollers or bowl


func _zone_weight(value: float, outer_min: float, inner_min: float, inner_max: float, outer_max: float) -> float:
	return smoothstep(outer_min, inner_min, value) * (1.0 - smoothstep(inner_max, outer_max, value))
