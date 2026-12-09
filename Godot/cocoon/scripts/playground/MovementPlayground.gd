extends Node3D

const MovementPlaygroundHUDScript = preload("res://scripts/playground/MovementPlaygroundHUD.gd")
const ScenePauseMenuScript = preload("res://scripts/ui/ScenePauseMenu.gd")

const DROP_IN_POSITION := Vector3(-42.0, 27.4, 108.0)
const ZONE_SPAWNS := [
	DROP_IN_POSITION,
	Vector3(-91.0, 0.0, 96.0),
	Vector3(68.0, 0.0, 100.0),
	Vector3(68.0, 0.0, -28.0),
]
const ZONE_YAWS := [0.0, 0.0, 0.0, 0.0]

var _capture_before_tuning: bool = true
var _pause_menu = null

@onready var _sand_terrain: SandTerrain = $SandTerrain
@onready var _player: Player = $Player
@onready var _hud: MovementPlaygroundHUDScript = $MovementPlaygroundHUD
@onready var _sound: SoundManager = $SoundManager


func _ready() -> void:
	_player.set_sand_terrain(_sand_terrain)
	_player.set_sound_manager(_sound)
	_player.kinetic_cannon_enabled = true
	_player.smart_brush_enabled = true
	_player.set_sculpt_shape(Player.SculptShape.SMART)
	_player.hardened_wall_reflected.connect(_on_hardened_wall_reflected)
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
	teleport_to_zone(0)


func _physics_process(_delta: float) -> void:
	_sound.set_avalanche_loop(_sand_terrain.active_collapse_intensity)


func _input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or _pause_menu.is_capturing_key():
		return
	var key: Key = KEY_NONE
	if event is InputEventKey:
		key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if _pause_menu.is_settings_open():
		if key == KEY_ESCAPE:
			_pause_menu.close_settings()
			get_viewport().set_input_as_handled()
		return
	if _pause_menu.is_open():
		if key == KEY_ESCAPE:
			_set_pause_open(false)
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("equipment_menu"):
		_set_drawer_open(false, not _hud.is_equipment_open())
	elif event.is_action_pressed("reset_terrain"):
		reset_playground_terrain()
	else:
		match key:
			KEY_TAB, KEY_F:
				_set_drawer_open(not _hud.is_drawer_open(), false)
			KEY_F7:
				_hud.cycle_mag_gun_mode()
			KEY_F8:
				_hud.toggle_ab()
			KEY_ESCAPE:
				if _hud.is_drawer_open() or _hud.is_equipment_open():
					_set_drawer_open(false, false)
				else:
					_set_pause_open(true)
			KEY_BACKSPACE:
				_player.reset_peak_speed()
			KEY_F1, KEY_F2, KEY_F3, KEY_F4:
				teleport_to_zone(key - KEY_F1)
			_:
				return
	get_viewport().set_input_as_handled()


func _set_drawer_open(tuning: bool, equipment: bool) -> void:
	var open := tuning or equipment
	if open and not (_hud.is_drawer_open() or _hud.is_equipment_open()):
		_capture_before_tuning = DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED
	_hud.set_drawer_open(tuning)
	_hud.set_equipment_open(equipment)
	_player.set_controls_paused(open)
	_player.set_mouse_captured(not open and _capture_before_tuning)


func _set_pause_open(open: bool) -> void:
	if open:
		_capture_before_tuning = DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED
	_pause_menu.set_open(open)
	_player.set_controls_paused(open)
	_player.set_mouse_captured(not open and _capture_before_tuning)


func _on_hardened_wall_reflected(contact_pos: Vector3, normal: Vector3, impact_speed: float) -> void:
	var radius := clampf(impact_speed * 0.16, 1.5, 6.0)
	ArenaVFX.spawn_shockwave_ring(self, contact_pos + normal * 0.08, radius, Color(1.0, 0.74, 0.26), 0.36, normal)


func reset_playground_terrain() -> void:
	_player.cancel_sculpting()
	_sand_terrain.set_terrain_preset(_preset_elevation, _preset_magnetized)
	_player.reset_vertical_wall_charges()
	_sand_terrain.spawn_hardened_arc_wall(Vector3(68, 0, 52), -PI / 2.0, 25.0, 1.4, 13.0, 5.0)
	_place_reflector(Vector3(61, 0, 68), Vector3(0.55, 0, 1.0))
	_place_reflector(Vector3(75, 0, 60), Vector3(0.95, 0, 1.0))
	for pos: Vector3 in [Vector3(40, 0, 44), Vector3(96, 0, 57), Vector3(48, 0, 86), Vector3(89, 0, 91)]:
		_sand_terrain.spawn_magnet_pillar(pos, 4.5, 7.0)
	for pos: Vector3 in [Vector3(48, 0, -61), Vector3(84, 0, -78)]:
		_sand_terrain.spawn_magnet_pillar(pos, 4.5, 7.0)
	for pos: Vector3 in [Vector3(46, 0, -97), Vector3(98, 0, -51)]:
		_sand_terrain.spawn_hardened_spire(pos, 5.0, 10.0)


func _place_reflector(center: Vector3, direction: Vector3) -> void:
	center.y = _sand_terrain.get_height_at_world_pos(center)
	var wall := _sand_terrain.place_vertical_magnetic_wall(center, direction)
	if wall != null:
		_sand_terrain.set_magnetized_cluster_hardened(wall.global_position, true)


func teleport_to_zone(zone: int) -> void:
	if zone < 0 or zone >= ZONE_SPAWNS.size():
		return
	var spawn: Vector3 = ZONE_SPAWNS[zone]
	if zone != 0:
		spawn.y = _sand_terrain.get_height_at_world_pos(spawn) + 0.55
	_player.teleport_to(spawn, ZONE_YAWS[zone])


func _preset_elevation(x: float, z: float) -> float:
	var slope_weight := _zone_weight(x, -59.0, -56.0, -8.0, -5.0) * _zone_weight(z, -126.0, -108.0, 111.0, 123.0)
	var slope_y: float
	var deck_grade := tan(deg_to_rad(24.0))
	if z >= 101.5:
		slope_y = minf(25.5 + (z - 101.5) * deck_grade, 26.0)
	elif z >= 10.0:
		var t := (z - 10.0) / 91.5
		slope_y = lerpf(-3.0, 25.5, smoothstep(0.0, 1.0, t)) + 91.5 * deck_grade * t * t * (t - 1.0)
	elif z >= -20.0:
		var t := (10.0 - z) / 30.0
		# Hermite profile with a level entrance and a 32-degree exit.
		slope_y = lerpf(-3.0, 5.0, smoothstep(0.0, 1.0, t)) + 30.0 * tan(deg_to_rad(32.0)) * t * t * (t - 1.0)
	else:
		slope_y = lerpf(5.0, -12.0, smoothstep(20.0, 98.0, -z))

	var roller_weight := _zone_weight(x, -124.0, -118.0, -64.0, -60.0) * _zone_weight(z, -124.0, -112.0, 108.0, 120.0)
	var roller_y := 4.7 * cos((z - 96.0) * TAU / 36.0)

	var bowl_weight := _zone_weight(x, 10.0, 18.0, 118.0, 128.0) * _zone_weight(z, 0.0, 8.0, 116.0, 128.0)
	var bowl_radius := Vector2((x - 68.0) / 49.0, (z - 62.0) / 53.0).length()
	var bowl_y := lerpf(-13.0, 22.0, pow(minf(bowl_radius, 1.0), 3.0))

	return slope_y * slope_weight + roller_y * roller_weight + bowl_y * bowl_weight


func _preset_magnetized(x: float, z: float) -> bool:
	var launch_lane := x >= -56.0 and x <= -31.0 and z >= -108.0 and z <= 109.0
	var rollers := x >= -118.0 and x <= -64.0 and z >= -112.0 and z <= 108.0
	var bowl := x >= 18.0 and x <= 118.0 and z >= 8.0 and z <= 116.0
	return launch_lane or rollers or bowl


func _zone_weight(value: float, outer_min: float, inner_min: float, inner_max: float, outer_max: float) -> float:
	return smoothstep(outer_min, inner_min, value) * (1.0 - smoothstep(inner_max, outer_max, value))
