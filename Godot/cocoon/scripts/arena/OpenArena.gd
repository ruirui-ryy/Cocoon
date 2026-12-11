extends Node3D

const HorizonBackdrop = preload("res://scripts/arena/ArenaHorizonBackdrop.gd")
const ProcMap = preload("res://scripts/arena/ArenaProcMapGen.gd")
const Presets = preload("res://scripts/arena/ArenaMapPresets.gd")
const Boss = preload("res://scripts/arena/ArenaBoss.gd")
const RunDirector = preload("res://scripts/arena/ArenaRunDirector.gd")
const TuningPresets = preload("res://scripts/movement/TuningPresets.gd")
const UserSettings = preload("res://scripts/ui/UserSettings.gd")
const SPEED_LINES_SHADER = preload("res://shaders/speed_lines.gdshader")
const BUG_MAX_COUNT := 36
const BUG_INITIAL_COUNT := 12
const BUG_RESPAWN_INTERVAL := 1.4
const BUG_DEFAULT_RATE_SCALE := 3.0
const EXTRACTION_SECONDS := 60.0
const SENTINEL_RANGE := 34.0
const AMBUSH_RANGE := 65.0
const PURSUIT_INTERVAL := 6.0
const MAGNET_PILLAR_RADIUS := 3.8
const MAGNET_PILLAR_HEIGHT := 5.0
const MAGNET_RESPAWN_SEC := 10.0
const GATE_SPEED := 30.0
const GATE_HALF_WIDTH := 5.2 * Presets.HORIZONTAL_SCALE
const GATE_HEIGHT := 6.0
const CHAIN_WINDOW := 5.0
const CHAIN_RESPAWN := 4.0
const CHAIN_RADIUS := 3.4
const GOLD := Color(1.0, 0.74, 0.20)
const CYAN := Color(0.47, 0.92, 1.0)
const AMBER := Color(1.0, 0.28, 0.08)

class Gate:
	var root: Node3D
	var energy: Node3D
	var material: StandardMaterial3D
	var broken := false


var _boss: Boss
var _boss_panel: PanelContainer
var _boss_hp: ProgressBar
var _boss_armor: ProgressBar
var _boss_phase: Label
var _boss_summon: Button
enum PortalState { IDLE, BOSS_ACTIVE, WARP_READY }

var _preset: Presets
var _proc_map: ProcMap
var _proc_stage := 1
var _proc_first_seed: int
var _proc_upgrades: Dictionary = {}
var _relics: Array[RelicTarget] = []
var _arch_zones: Array[Dictionary] = []
var _portal_state := PortalState.IDLE
var _portal_position: Vector3
var _portal_glow: StandardMaterial3D
var _extraction_time_left := 0.0
var _local_bugs: Dictionary = {}
var _warp_pending := false
var _classic_fog: Color
var _classic_sun: Color


class RelicTarget extends StaticBody3D:
	signal collected(relic: RelicTarget)
	var site: Dictionary
	var crystal: MeshInstance3D

	func take_cannon_hit(_point: Vector3, _damage: float, _charge: float, _reflected: bool) -> void:
		collected.emit(self)

var _props: Node3D
var _enemies_root: Node3D
var _kills := 0
var _bug_spawn_timer := 0.0
var _magnet_pads: Array[Dictionary] = []
var _targets: Array[EndlessCollectible] = []
var _gates: Array[Gate] = []
var _chain: Array[MeshInstance3D] = []
var _chain_taken := 0
var _chain_time := 0.0
var _chain_respawn := 0.0
var _rings_taken := 0
var _crystals_taken := 0
var _gates_broken := 0
var _previous_position: Vector3
var _playable_limit: float
var _paused := false
var _run := RunDirector.new()
var _run_toggle: CheckButton
var _run_pill: PanelContainer
var _run_clock: Label
var _run_shield: VBoxContainer
var _run_shield_label: Label
var _run_shield_bar: ProgressBar
var _run_damage_flash: ColorRect
var _run_overlay: Control
var _run_title: Label
var _run_stats: Label
var _run_retry: Button
var _run_endless: Button
var _run_new_seed: Button
var _classic_survival := true
var _capture_before_pause := true
var _slowmo_enabled := true
var _preview_active := false
var _recovery: Tween
var _feedback_time := 0.0
var _stone := StandardMaterial3D.new()
var _chain_glow: StandardMaterial3D
var _console_parts: Dictionary = {}
const EquipmentPanel = preload("res://scripts/ui/EquipmentPanel.gd")
const MagBoostIndicator = preload("res://scripts/arena/MagBoostIndicator.gd")
const EquipmentRegistry = preload("res://scripts/equipment/EquipmentRegistry.gd")
const CANNON_TUNING := {
	"kinetic_max_speed": ["高速满代偿速度", 12.0, 36.0, 1.0, "m/s"],
	"charge_time_min": ["高速满蓄时间", 0.01, 0.40, 0.01, "s"],
	"charge_time_max": ["低速满蓄时间", 0.20, 1.50, 0.05, "s"],
	"shatter_charge_threshold": ["碎磁蓄力阈值", 0.20, 1.00, 0.05, ""],
	"cannon_cooldown": ["动能炮射击冷却", 0.15, 1.20, 0.05, "s"],
}
const MAG_TUNING := {
	"mag_field_radius": ["磁场半径", 4.0, 36.0, 0.5, "m"],
	"mag_field_pull_force": ["磁场拉力", 100.0, 1000.0, 10.0, "N"],
	"mag_gun_capped_speed": ["限速变轨上限", 12.0, 34.0, 0.5, "m/s"],
	"mag_orb_duration": ["磁力球持续时间", 1.0, 10.0, 0.1, "s"],
	"mag_gun_pull_accel": ["牵引加速度", 10.0, 100.0, 1.0, "m/s²"],
	"mag_gun_max_speed": ["径向速度上限", 10.0, 65.0, 1.0, "m/s"],
	"mag_gun_range": ["锁定射程", 15.0, 100.0, 1.0, "m"],
	"mag_gun_detach_distance": ["自动脱离距离", 1.5, 9.0, 0.1, "m"],
}

var _console_open := false
var _tuning_slot := ""
var _macro_controls: Dictionary = {}
var _tuning_feedback: Label
var _console_tab_buttons: Array[Button] = []
var _console_tab_pages: Array[Control] = []
var _console_tab := 0
const SLIDE_FRICTION_TUNING := {
	"slide_friction_magnetized": ["磁化砂滑动摩擦", 0.25],
	"slide_friction_loose": ["散砂滑动摩擦", 0.40],
}

var _slide_friction_controls: Dictionary = {}
var _mag_tuning_controls: Dictionary = {}
var _mag_mode_button: Button
var _cannon_tuning_controls: Dictionary = {}
var _weapon_labels: Array[Label] = []
var _equipment_shortcuts: Label
var _console_anim_time := 0.0
var _bug_max_count: int = BUG_MAX_COUNT
var _bug_max_slider: HSlider
var _bug_max_value_label: Label
var _mag_uphill_slider: HSlider
var _mag_uphill_value_label: Label
var _mag_downhill_slider: HSlider
var _mag_downhill_value_label: Label
var _mag_curve_boost_slider: HSlider
var _mag_curve_boost_value_label: Label
var _mag_soft_cap_slider: HSlider
var _mag_soft_cap_value_label: Label
var _mag_speed_lines_mat: ShaderMaterial
var _mag_speed_lines_intensity: float = 0.0
var _boost_indicator: MagBoostIndicator
var _bug_rate_scale: float = BUG_DEFAULT_RATE_SCALE

var _map_badge: Label
var _speed: Label
var _progress: Label
var _feedback: Label
var _crosshair: Label
var _fade: ColorRect
var _interact_prompt: Label
var _console_hint: Label
var _console_layer: CanvasLayer
var _bug_rate_slider: HSlider
var _bug_rate_value_label: Label
var _explosion_boost_toggle: CheckButton
var _explosion_strength_slider: HSlider
var _explosion_radius_slider: HSlider
var _explosion_strength_label: Label
var _explosion_radius_label: Label
var _explosion_steer_toggle: CheckButton
var _explosion_steer_slider: HSlider
var _explosion_steer_label: Label
var _explosion_control_toggle: CheckButton
var _explosion_control_dur_slider: HSlider
var _explosion_control_dur_label: Label
var _explosion_control_mult_slider: HSlider
var _explosion_control_mult_label: Label

@onready var _sand_terrain: SandTerrain = $SandTerrain
@onready var _player: Player = $Player
@onready var _sound: SoundManager = $SoundManager
@onready var _pause_menu: ScenePauseMenu = $ScenePauseMenu
@onready var _hud: CanvasLayer = $HUD


func _enter_tree() -> void:
	var terrain: SandTerrain = $SandTerrain
	terrain.cell_size = 480.0 / float(terrain.grid_size - 1)


func _ready() -> void:
	HorizonBackdrop.build(self)
	_stone.albedo_color = Color(0.09, 0.10, 0.14)
	_stone.roughness = 0.92
	_chain_glow = _glow(GOLD, 2.4)
	_player.set_sand_terrain(_sand_terrain)
	_player.collision_mask |= Boss.BODY_LAYER
	_sand_terrain.magnet_shattered.connect(_on_magnet_shattered)
	_player.set_sound_manager(_sound)
	_player.sand_sliced.connect(_on_sand_sliced)
	_player.target_prompt_changed.connect(_on_weapon_prompt)
	_player.reset_requested.connect(_restart)
	_player.sculpt_preview_changed.connect(_on_preview_changed)
	_player.hardened_wall_reflected.connect(_on_player_hardened_bounce)
	_pause_menu.resume_requested.connect(_set_pause_open.bind(false))
	_pause_menu.restart_requested.connect(_restart)
	_pause_menu.slowmo_sculpt_toggled.connect(_set_slowmo)
	_pause_menu.set_slowmo_option(true, _slowmo_enabled)
	_build_hud()
	_build_console_panel()
	_refresh_weapon_bar()
	$WorldEnvironment.environment = $WorldEnvironment.environment.duplicate()
	_classic_fog = $WorldEnvironment.environment.fog_light_color
	_classic_sun = $Sun.light_color
	_sound.start_bgm()
	_randomize_proc_map()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _input(event: InputEvent) -> void:
	if _pause_menu.is_capturing_key() or not event.is_pressed() or event.is_echo():
		return
	var key: Key = KEY_NONE
	if event is InputEventKey:
		key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if key in [KEY_N, KEY_F4] and (not _paused or _run_overlay.visible):
		_randomize_proc_map()
		get_viewport().set_input_as_handled()
		return
	if _run_overlay.visible:
		if key == KEY_R:
			_restart()
			get_viewport().set_input_as_handled()
		return
	if _paused and _pause_menu.is_settings_open():
		if key == KEY_ESCAPE:
			_pause_menu.close_settings()
			get_viewport().set_input_as_handled()
		return
	if key == KEY_F7 and not _paused:
		_cycle_mag_gun_mode()
		get_viewport().set_input_as_handled()
		return
	if key == KEY_F8 and not _paused:
		_run_tuning_action("toggle")
		get_viewport().set_input_as_handled()
		return
	var equipment_pressed := event.is_action_pressed("equipment_menu")
	var console_pressed := event.is_action_pressed("arena_console")
	if _console_open:
		if equipment_pressed or key == KEY_ESCAPE or console_pressed:
			_set_console_open(false)
			get_viewport().set_input_as_handled()
		return
	if not _paused and equipment_pressed:
		_select_console_tab(2)
		_set_console_open(true)
		get_viewport().set_input_as_handled()
		return
	if not _paused and console_pressed:
		_select_console_tab(0)
		_set_console_open(true)
		get_viewport().set_input_as_handled()
		return
	if not _paused and event.is_action_pressed("reset_terrain"):
		_restart()
		get_viewport().set_input_as_handled()
		return
	if _paused and key not in [KEY_ESCAPE, KEY_R]:
		return
	if event.is_action_pressed(&"sculpt_slowmo"):
		_set_slowmo(not _slowmo_enabled)
		get_viewport().set_input_as_handled()
		return
	match key:
		KEY_ESCAPE:
			_set_pause_open(not _paused)
		KEY_R:
			if not _paused:
				return
			_restart()
		KEY_F1:
			_switch_map(Presets.MapId.CRATER_BOWL)
		KEY_F2:
			_switch_map(Presets.MapId.SPIRAL_MESA)
		KEY_F3:
			_switch_map(Presets.MapId.TWIN_PEAK)
		KEY_TAB:
			_switch_map(Presets.MapId.CRATER_BOWL if _proc_map else ((int(_preset.id) + 1) % Presets.MapId.size()) as Presets.MapId)
		_:
			return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _paused or get_tree().paused:
		Engine.time_scale = 1.0
		return
	var target := 0.30 if _slowmo_enabled and _preview_active else 1.0
	var real_delta := delta / maxf(Engine.time_scale, 0.05)
	var rate := 16.0 if target < 1.0 else 20.0
	Engine.time_scale = lerpf(Engine.time_scale, target, 1.0 - exp(-rate * real_delta))
	if absf(Engine.time_scale - target) < 0.01:
		Engine.time_scale = target
	_feedback_time = maxf(0.0, _feedback_time - real_delta)
	_run_damage_flash.color.a = move_toward(_run_damage_flash.color.a, 0.0, real_delta * 0.65)
	_feedback.visible = _feedback_time > 0.0
	_tuning_feedback.visible = _feedback_time > 0.0 and not _tuning_feedback.text.is_empty()
	if not _console_parts.is_empty():
		_console_anim_time += real_delta
		var outer_ring: Node3D = _console_parts["outer_ring"]
		var inner_ring: Node3D = _console_parts["inner_ring"]
		var holo_core: Node3D = _console_parts["holo_core"]
		var holo_screen: Node3D = _console_parts["holo_screen"]
		outer_ring.rotate_y(real_delta * 0.68)
		inner_ring.rotate_y(-real_delta * 0.94)
		inner_ring.rotate_x(real_delta * 0.39)
		holo_core.rotate_y(real_delta * 1.35)
		holo_core.position.y = _console_parts["holo_core_base_y"] + sin(_console_anim_time * 2.2) * 0.15
		holo_screen.position.y = _console_parts["holo_screen_base_y"] + sin(_console_anim_time * 1.7) * 0.07
	if _proc_map:
		for relic in _relics:
			relic.crystal.rotate_y(real_delta * 1.65)
		if _portal_state == PortalState.WARP_READY and not _warp_pending:
			_extraction_time_left = maxf(0.0, _extraction_time_left - real_delta)
			if _extraction_time_left == 0.0:
				_run.state = RunDirector.DEFEAT
				_finish_run(false, "撤离超时")
				return
			_portal_glow.emission_energy_multiplier = 3.6 + sin(Time.get_ticks_msec() * 0.005) * 0.8
	_interact_prompt.visible = not _paused and not _console_open
	_update_hud()


func _physics_process(delta: float) -> void:
	if _paused or _console_open or get_tree().paused:
		return
	var survival := _survival_enabled()
	if survival:
		var tick := _run.step(delta, _player.velocity.length())
		if tick.phase_changed and not _proc_map:
			_show_feedback("阶段 %d/3 · %s" % [_run.phase_index + 1, _run.get_phase().name], GOLD)
			for archetype: int in tick.elite_burst:
				_spawn_bug_outer_ring(archetype, 1.55, 1.22)
		if tick.spawn_boss:
			_spawn_boss()
	if _recovery != null and _recovery.is_running():
		return
	var pos := _player.global_position
	var fall_limit := -32.0 if _proc_map else -20.0
	if absf(pos.x) > _playable_limit or absf(pos.z) > _playable_limit or pos.y < fall_limit:
		_recover_at_spawn()
		return
	var contact_offset := Vector3.UP * 0.9
	var from := _previous_position + contact_offset
	var to := pos + contact_offset
	if _proc_map:
		_update_proc_sites(delta, from, to)
		_update_local_bugs(Vector2(pos.x, pos.z))
	_check_gates(from, to)
	_check_pickups(from, to)
	_update_chain(delta, from, to)
	if not _magnet_pads.is_empty():
		_update_magnet_pads(delta)
	if _proc_map and _portal_state == PortalState.WARP_READY and _bug_rate_scale > 0.01:
		_bug_spawn_timer += delta
		if _bug_spawn_timer >= PURSUIT_INTERVAL / _bug_rate_scale:
			_bug_spawn_timer = 0.0
			if _living_bug_count() < _bug_max_count:
				_spawn_bug_outer_ring()
	elif not _proc_map and not _magnet_pads.is_empty() and _bug_rate_scale > 0.01:
		var rate_mult := _run.get_effective_spawn_rate_mult() if survival else 1.0
		var cap := _run.get_effective_max_bugs(_bug_max_count) if survival else _bug_max_count
		if _boss_active() and not _boss.is_enraged:
			cap = maxi(0, cap - 4)
		var interval := BUG_RESPAWN_INTERVAL / (_bug_rate_scale * rate_mult)
		_bug_spawn_timer += delta
		if _bug_spawn_timer >= interval:
			_bug_spawn_timer -= interval
			if _living_bug_count() < cap:
				_spawn_bug_outer_ring()
	_sound.set_avalanche_loop(_sand_terrain.active_collapse_intensity)
	_previous_position = pos


func _switch_map(id: Presets.MapId) -> void:
	if _proc_map or id != _preset.id:
		_proc_map = null
		_proc_upgrades.clear()
		_load_map(id)


func _restart() -> void:
	_proc_upgrades.clear()
	if _proc_map:
		_load_proc_stage(_proc_first_seed, 1)
	else:
		_player.get_equipment_loadout().reset_weapon_cores()
		_load_map(_preset.id)


func _load_map(id: Presets.MapId) -> void:
	if _run_overlay.visible:
		_set_run_ended_pause(false)
	_clear_boss()
	_run.portal_boss = _proc_map != null
	_run.enabled = _run.portal_boss or _classic_survival
	_run_toggle.set_pressed_no_signal(_run.enabled)
	_run_endless.visible = not _run.portal_boss
	_run_new_seed.visible = _proc_map != null
	_apply_proc_upgrades()
	_run.reset()
	_run_damage_flash.color.a = 0.0
	_player.kinetic_cannon_enabled = true
	_player.smart_brush_enabled = true
	_player._sync_equipment_brushes()
	_player.reset_vertical_wall_charges()
	_player.allow_vacuum_input = false
	Engine.time_scale = 1.0
	_set_console_open(false)
	_set_pause_open(false)
	if _recovery != null:
		_recovery.kill()
		_recovery = null
	_fade.color.a = 0.0
	_feedback_time = 0.0
	_feedback.hide()
	_player.set_movement_frozen(false)
	_player.cancel_sculpting()
	_player.set_controls_paused(false)
	_player.set_mouse_captured(true)
	_preview_active = false

	_preset = Presets.new(id)
	# Keep the classic maps' original sampling, sculpt bounds and recovery limits.
	var span := 480.0 if _proc_map else 408.0
	if not is_equal_approx(_sand_terrain._half_span, span * 0.5):
		var scale_ratio := span / (_sand_terrain._half_span * 2.0)
		_sand_terrain.cell_size *= scale_ratio
		_sand_terrain._half_span = span * 0.5
		_sand_terrain._talus_ortho *= scale_ratio
		_sand_terrain._talus_diag *= scale_ratio
		_sand_terrain.terrain_collision.scale = Vector3.ONE * _sand_terrain.cell_size
		for i in _sand_terrain._vertices.size():
			_sand_terrain._vertices[i] *= Vector3(scale_ratio, 1.0, scale_ratio)
	_sand_terrain.minimum_height = -28.0 if _proc_map else -12.0
	_playable_limit = span * 0.5 - 8.0
	$WorldEnvironment.environment.fog_density = 0.0038 if _proc_map else 0.0023
	$WorldEnvironment.environment.fog_aerial_perspective = 0.52 if _proc_map else 0.45
	_sand_terrain.reset_world_origin_offset()
	if _proc_map:
		_sand_terrain.set_terrain_preset(_proc_map.height_at, _proc_map.is_magnetized)
	else:
		_sand_terrain.set_terrain_preset(_preset.height_at, _preset.is_magnetized)
	_respawn(true)
	_rebuild_props()
	_run_toggle.disabled = _proc_map != null or _magnet_pads.is_empty()
	_map_badge.text = Presets.NAMES[id]
	$WorldEnvironment.environment.fog_light_color = _classic_fog
	$Sun.light_color = _classic_sun
	if _proc_map:
		$WorldEnvironment.environment.fog_light_color = ProcMap.FOG[_proc_map.biome]
		$Sun.light_color = ProcMap.SUN[_proc_map.biome]
		_map_badge.text = "STAGE %d" % _proc_stage
	_update_hud()


func _respawn(rolling_start: bool) -> void:
	var point := _proc_map.spawn if _proc_map else _preset.spawn
	var yaw := _proc_map.spawn_yaw if _proc_map else _preset.spawn_yaw
	var spawn := _surface(point.x, point.y, 0.32)
	if not _proc_map and rolling_start and _preset.id == Presets.MapId.CRATER_BOWL:
		spawn.y = maxf(spawn.y, 58.0)
	_player.teleport_to(spawn, yaw)
	_player.reset_physics_interpolation()
	if rolling_start:
		_player.velocity = -_player.global_basis.z * 11.0
	_previous_position = spawn


func _recover_at_spawn() -> void:
	Engine.time_scale = 1.0
	_player.set_controls_paused(true)
	_player.set_movement_frozen(true)
	_player.velocity = Vector3.ZERO
	_sound.stop_loops()
	_recovery = _player.create_tween()
	_recovery.tween_property(_fade, "color:a", 1.0, 0.10)
	_recovery.tween_callback(_respawn.bind(false))
	_recovery.tween_property(_fade, "color:a", 0.0, 0.20)
	_recovery.tween_callback(func() -> void:
		_player.set_movement_frozen(false)
		_player.set_controls_paused(false)
	)


func _set_pause_open(open: bool) -> void:
	if open and _console_open:
		_set_console_open(false)
	if open == _paused:
		return
	Engine.time_scale = 1.0
	if open:
		_capture_before_pause = DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED
		_player.cancel_sculpting()
		_preview_active = false
		_sound.stop_loops()
	_paused = open
	_pause_menu.set_open(open)
	get_tree().paused = open
	_player.set_controls_paused(open or (_recovery != null and _recovery.is_running()))
	_player.set_mouse_captured(not open and _capture_before_pause)
	_crosshair.visible = not open
	_boost_indicator.hide()
	_interact_prompt.hide()
	if not open:
		_refresh_console_shortcuts()


func _refresh_console_shortcuts() -> void:
	var binding := UserSettings.get_action_binding_text(&"arena_console")
	_interact_prompt.text = "[%s] 打开战场控制台" % binding
	var equipment_binding := UserSettings.get_action_binding_text(&"equipment_menu")
	_console_hint.text = "按 [%s]、[%s] 或 [ESC] 关闭" % [binding, equipment_binding]
	_refresh_weapon_bar()


func _set_console_open(open: bool) -> void:
	if open == _console_open:
		return
	if open:
		_set_pause_open(false)
		_capture_before_pause = DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED
		_player.cancel_sculpting()
		_preview_active = false
		_sound.stop_loops()
		_refresh_console_labels()
	_console_open = open
	_console_layer.visible = open
	Engine.time_scale = 1.0
	get_tree().paused = open
	_player.set_controls_paused(open or (_recovery != null and _recovery.is_running()))
	_player.set_mouse_captured(not open and _capture_before_pause)
	_crosshair.visible = not open
	_boost_indicator.hide()
	_interact_prompt.hide()
	if open:
		_console_tab_buttons[_console_tab].grab_focus()


func _on_preview_changed(active: bool) -> void:
	_preview_active = active


func _set_slowmo(enabled: bool) -> void:
	_slowmo_enabled = enabled
	_pause_menu.set_slowmo_option(true, enabled)
	if not enabled:
		Engine.time_scale = 1.0
	_show_feedback("塑形慢放已开启" if enabled else "塑形慢放已关闭", CYAN)


func _surface(x: float, z: float, offset: float = 0.0) -> Vector3:
	var pos := Vector3(x, 0.0, z)
	pos.y = _sand_terrain.get_height_at_world_pos(pos) + offset
	return pos


func _rebuild_props() -> void:
	_console_parts.clear()
	if is_instance_valid(_props):
		remove_child(_props)
		_props.queue_free()
	_props = Node3D.new()
	_props.name = "ArenaProps"
	_props.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_props)
	_player.cannon_effects_root = _props
	_enemies_root = Node3D.new()
	_enemies_root.name = "Enemies"
	_props.add_child(_enemies_root)
	_kills = 0
	_bug_spawn_timer = 0.0
	_magnet_pads.clear()
	_relics.clear()
	_local_bugs.clear()
	_portal_state = PortalState.IDLE
	_portal_glow = null
	_extraction_time_left = 0.0
	_warp_pending = false
	_interact_prompt.text = ""
	_arch_zones.clear()
	var is_crater := not _proc_map and _preset.id == Presets.MapId.CRATER_BOWL
	var pads := _proc_map.magnet_spawns if _proc_map else _preset.magnet_spawns
	for spawn_point: Vector2 in pads:
		_add_magnet_pad(spawn_point)
	if is_crater:
		var crater_center := _surface(0.0, 0.0)
		_sand_terrain.spawn_hardened_spire(crater_center, 21.7, 38.0)
		for bearing: float in [30.0, 150.0, 270.0]:
			_sand_terrain.spawn_hardened_arc_wall(crater_center, deg_to_rad(bearing), 121.0, 1.48, 46.5, 14.5)
	if not _proc_map and not pads.is_empty():
		var console_root := Node3D.new()
		console_root.name = "BattlefieldConsole"
		console_root.position = _surface(0.0, 24.0 if is_crater else 0.0, 0.0)
		console_root.rotation.y = 0.0
		_props.add_child(console_root)
		_console_parts = ArenaModels.build_arena_console(console_root)
	if not _proc_map and not _magnet_pads.is_empty():
		for i in range(BUG_INITIAL_COUNT):
			_spawn_bug_outer_ring()

	_targets.clear()
	_gates.clear()
	_chain.clear()
	_rings_taken = 0
	_crystals_taken = 0
	_gates_broken = 0
	_chain_respawn = 0.0
	_chain_time = 0.0
	_chain_taken = 0
	if _proc_map:
		_build_proc_sites()
		return
	for spec: Vector4 in _preset.monoliths:
		var pos := _surface(spec.x, spec.z, spec.y * 0.5 - 0.65)
		_props.add_child(DesertMonolith.create(pos, Vector3(spec.w, spec.y, spec.w * 0.9), spec.x + spec.z))
	for spec: Presets.StoneBox in _preset.stone_boxes:
		var box := _stone_box(_props, spec.center, spec.size)
		box.rotation.y = spec.yaw
	for i: int in range(_preset.rings.size()):
		var ring := _add_collectible(EndlessCollectible.Kind.SKY_RING, _preset.rings[i])
		ring.rotation = _preset.ring_rotations[i]
		ring.scale = Vector3.ONE * _preset.ring_scale
		ring.pickup_radius *= _preset.ring_scale
	for pos: Vector3 in _preset.crystals:
		_add_collectible(EndlessCollectible.Kind.CRYSTAL, pos)
	for spec: Vector3 in _preset.gates:
		_build_gate(_surface(spec.x, spec.z), spec.y)
	for point: Vector2 in _preset.chain:
		var node := _torus(_props, _surface(point.x, point.y, 1.3), 1.12, 1.55, _chain_glow)
		var core := _box_mesh(node, Vector3.ZERO, Vector3.ONE * 0.74, _chain_glow)
		core.rotation = Vector3(0.67, 0.42, 0.67)
		_chain.append(node)
	if _preset.id == Presets.MapId.TWIN_PEAK:
		_build_figure_eight()
	_restore_chain()


func _spawn_bug_outer_ring(archetype: int = -1, hp_mult: float = 1.0, size_mult: float = 1.0) -> void:
	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	for attempt in range(16):
		var angle := randf_range(0.0, TAU)
		var candidate := (player_xz + Vector2.from_angle(angle) * randf_range(34.0, 77.5)).limit_length(_playable_limit - 12.0)
		if candidate.distance_squared_to(player_xz) < 27.0 * 27.0:
			continue
		if _boss_active() and candidate.distance_to(Vector2(_boss.position.x, _boss.position.z)) < 10.0:
			continue
		_spawn_bug_at(candidate, _next_bug_archetype() if archetype < 0 else archetype, hp_mult, size_mult)
		return


func _spawn_bug_at(point: Vector2, kind: int, hp_mult: float = 1.0, size_mult: float = 1.0, local: bool = false) -> ArenaFodder:
	var bug := ArenaFodder.new()
	var stage_hp := 1.0 + 0.14 * (_proc_stage - 1) if _proc_map else 1.0
	bug.setup(_sand_terrain, null if local else _player, _sound, hp_mult * stage_hp, kind)
	var spawn_height := 0.35 + (bug.flying_hover_height if kind == ArenaFodder.Archetype.FLYING else 0.0)
	bug.position = _enemies_root.to_local(_surface(point.x, point.y, spawn_height))
	bug.died.connect(_on_bug_died)
	bug.player_hit.connect(_on_bug_hit_player)
	_enemies_root.add_child(bug)
	if size_mult != 1.0:
		for child in bug.get_children():
			if child is Node3D and not child is CollisionShape3D:
				child.position *= size_mult
				child.scale *= size_mult
	return bug


func _update_local_bugs(player_xz: Vector2) -> void:
	for bug in _local_bugs.keys():
		if not is_instance_valid(bug) or bug._dead:
			_local_bugs.erase(bug)
			continue
		var patrol: Dictionary = _local_bugs[bug]
		var home: Vector2 = patrol.center
		var radius_squared: float = patrol.radius * patrol.radius
		var bug_xz := Vector2(bug.global_position.x, bug.global_position.z)
		var local_threat: bool = (
			player_xz.distance_squared_to(home) < radius_squared
			and bug_xz.distance_squared_to(home) < radius_squared
			and absf(bug.global_position.y - _player.global_position.y) < patrol.height_range
		)
		bug.set_target(_player if local_threat else null)


func _next_bug_archetype() -> int:
	var counts := [0, 0, 0]
	var total := 0
	for enemy: Node in _enemies_root.get_children():
		if enemy is ArenaFodder and not enemy._dead and not enemy.is_queued_for_deletion():
			counts[enemy.archetype] += 1
			total += 1
	var ratios := _run.get_archetype_ratios() if _survival_enabled() else [0.55, 0.25, 0.20]
	var kind := 0
	var highest_deficit := -INF
	for index: int in range(ratios.size()):
		var deficit: float = (total + 1) * ratios[index] - counts[index]
		if deficit > highest_deficit:
			kind = index
			highest_deficit = deficit
	return kind


func _living_bug_count() -> int:
	var count := 0
	for bug in _enemies_root.get_children():
		if bug is ArenaFodder and not bug._dead and not bug.is_queued_for_deletion():
			count += 1
	return count


func _on_bug_died(enemy: ArenaFodder, _world_pos: Vector3, kill_tag: String, _crystal_value: int, _sand_vol: float) -> void:
	_local_bugs.erase(enemy)
	_kills += 1
	_sound.play_collect()
	if _survival_enabled() and _run.state == RunDirector.ACTIVE:
		var kill := _run.register_kill(kill_tag)
		if kill.is_physics and kill.chain >= 2:
			_show_feedback("⚡ 物理连杀 ×%d · 护盾+%.0f" % [kill.chain, kill.shield_gain], CYAN)
			return
	var names := ["轻型铁螨", "重型铁甲虫", "飞行磁蜂"]
	_show_feedback("%s · %s" % [names[enemy.archetype], kill_tag], GOLD)


func _on_bug_hit_player(target: Player, damage: float, knockback: Vector3) -> void:
	target.velocity += knockback * 0.4
	if not _survival_enabled():
		return
	var hit := _run.apply_hit(damage)
	if not hit.applied:
		return
	_sound.play_impact_slam(0.85)
	_run_damage_flash.color.a = 0.15
	if not hit.overloaded:
		return
	if hit.defeated:
		_finish_run(false)
		return
	var horizontal := Vector3(target.velocity.x, 0.0, target.velocity.z).limit_length(8.0)
	target.velocity = Vector3(horizontal.x, target.velocity.y, horizontal.z)
	var origin := target.global_position
	ArenaVFX.spawn_shockwave_ring(_props, origin + Vector3.UP * 0.6, 14.0, AMBER, 0.5)
	for enemy in _enemies_root.get_children():
		if enemy is ArenaFodder:
			var offset: Vector3 = enemy.global_position - origin
			if offset.length_squared() <= 14.0 * 14.0:
				var outward := Vector3(offset.x, 0.0, offset.z).normalized()
				enemy.apply_magnetic_impulse((outward + Vector3.UP * 0.30).normalized() * 460.0)
	_show_feedback("⚠ 护盾过载！震退敌群 · 速度跌回 T1（剩余核心 %d/%d）" % [_run.integrity, RunDirector.MAX_INTEGRITY], AMBER)


func _on_player_hardened_bounce(contact_pos: Vector3, normal: Vector3, _impact_speed: float) -> void:
	if not _survival_enabled() or _run.state != RunDirector.ACTIVE:
		return
	var gain := _run.register_hardened_bounce()
	ArenaVFX.spawn_enemy_hit_sparks(_props, contact_pos, normal, GOLD)
	_show_feedback("钢墙反弹 · 护盾+%.0f" % gain, GOLD)


func _on_sand_sliced(at_pos: Vector3, _chunk: Node3D) -> void:
	var slice_xz := Vector2(at_pos.x, at_pos.z)
	for pad in _magnet_pads:
		var point: Vector2 = pad.pos_xz
		if pad.active and point.distance_to(slice_xz) <= MAGNET_PILLAR_RADIUS + 4.5:
			pad.active = false
			pad.timer = MAGNET_RESPAWN_SEC


func _add_magnet_pad(point: Vector2) -> void:
	var result := _sand_terrain.spawn_magnet_pillar(_surface(point.x, point.y), MAGNET_PILLAR_RADIUS, MAGNET_PILLAR_HEIGHT)
	if result.ok:
		_magnet_pads.append({"pos_xz": point, "active": true, "timer": 0.0})


func _update_magnet_pads(delta: float) -> void:
	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	for pad in _magnet_pads:
		if pad.active:
			continue
		pad.timer = maxf(0.0, float(pad.timer) - delta)
		var point: Vector2 = pad.pos_xz
		if pad.timer > 0.0 or point.distance_squared_to(player_xz) < 8.0 * 8.0:
			continue
		var center := _surface(point.x, point.y)
		var result := _sand_terrain.spawn_magnet_pillar(center, MAGNET_PILLAR_RADIUS, MAGNET_PILLAR_HEIGHT)
		if result.ok:
			pad.active = true
			ArenaVFX.spawn_shockwave_ring(_props, center, 4.5, CYAN, 0.42)


func _add_collectible(kind: int, pos: Vector3) -> EndlessCollectible:
	var item := EndlessCollectible.new()
	item.setup(kind, pos)
	_props.add_child(item)
	_targets.append(item)
	return item


func _check_pickups(from: Vector3, to: Vector3) -> void:
	for i: int in range(_targets.size() - 1, -1, -1):
		var item := _targets[i]
		if not item.check_segment_pickup(from, to):
			continue
		_targets.remove_at(i)
		if item.kind == EndlessCollectible.Kind.SKY_RING:
			_rings_taken += 1
			_sound.play_ring_boost()
		else:
			_crystals_taken += 1
			_sound.play_collect()


func _build_gate(base: Vector3, yaw: float) -> void:
	var gate := Gate.new()
	gate.root = Node3D.new()
	_props.add_child(gate.root)
	gate.root.position = base
	gate.root.rotation.y = yaw
	gate.energy = Node3D.new()
	gate.root.add_child(gate.energy)
	gate.material = _glow(AMBER, 2.7)
	_gates.append(gate)

	for side: float in [-1.0, 1.0]:
		var x := side * (GATE_HALF_WIDTH + 0.75 * Presets.HORIZONTAL_SCALE)
		var foot := gate.root.to_global(Vector3(x, 0, 0))
		var floor_y := _surface(foot.x, foot.z, -0.55).y - base.y
		var pier_height := maxf(GATE_HEIGHT + 0.85 - floor_y, 2.0)
		_stone_box(gate.root, Vector3(x, floor_y + pier_height * 0.5, 0), Vector3(1.45 * Presets.HORIZONTAL_SCALE, pier_height, 2.4 * Presets.HORIZONTAL_SCALE))
		var lintel := _stone_box(gate.root, Vector3(side * 4.6 * Presets.HORIZONTAL_SCALE, GATE_HEIGHT + 0.54, 0), Vector3(4.0 * Presets.HORIZONTAL_SCALE, 1.05, 2.5 * Presets.HORIZONTAL_SCALE))
		lintel.rotation.z = side * 0.07
		_box_mesh(gate.energy, Vector3(side * GATE_HALF_WIDTH, GATE_HEIGHT * 0.5, 0), Vector3(0.16, GATE_HEIGHT, 0.19), gate.material)
	_box_mesh(gate.energy, Vector3(0, GATE_HEIGHT, 0), Vector3(GATE_HALF_WIDTH * 2.0, 0.16, 0.19), gate.material)
	var field := _glow(Color(1.0, 0.19, 0.04, 0.25), 1.1)
	for i: int in range(1, 6):
		_box_mesh(gate.energy, Vector3(0, float(i), 0), Vector3(GATE_HALF_WIDTH * 2.0, 0.05, 0.11), field)


func _check_gates(from: Vector3, to: Vector3) -> void:
	for gate: Gate in _gates:
		if gate.broken:
			continue
		var start := gate.root.to_local(from)
		var end := gate.root.to_local(to)
		if (start.z < 0.0) == (end.z < 0.0):
			continue
		var crossing := start.lerp(end, start.z / (start.z - end.z))
		if absf(crossing.x) > GATE_HALF_WIDTH or crossing.y < -1.0 or crossing.y > GATE_HEIGHT:
			continue
		if _player.velocity.length() < GATE_SPEED:
			_show_feedback("速度不足 · 需要 30 m/s", AMBER)
			gate.material.emission_energy_multiplier = 6.0
			var flash := gate.energy.create_tween()
			flash.tween_property(gate.material, "emission_energy_multiplier", 2.7, 0.25)
			continue
		gate.broken = true
		gate.energy.hide()
		_gates_broken += 1
		_player.add_speed_boost(5.0)
		_sound.play_ring_boost()
		_pulse(gate.root.to_global(crossing), AMBER, gate.root.rotation.y, true)
		_show_feedback("动能破门 · +5 m/s", AMBER)


func _build_figure_eight() -> void:
	var trail_glow := _glow(Color(0.96, 0.57, 0.16), 0.55)
	for i: int in range(36):
		var angle := TAU * float(i) / 36.0
		var x := 60.45 * sin(angle)
		var z := 23.25 * sin(2.0 * angle)
		_torus(_props, _surface(x, z, 0.14), 0.22, 0.38, trail_glow)


func _restore_chain() -> void:
	_chain_time = 0.0
	_chain_taken = 0
	for node: MeshInstance3D in _chain:
		node.show()


func _update_chain(delta: float, from: Vector3, to: Vector3) -> void:
	if _chain_respawn > 0.0:
		_chain_respawn = maxf(0.0, _chain_respawn - delta)
		if _chain_respawn == 0.0:
			_restore_chain()
		return
	if _chain_time > 0.0:
		_chain_time = maxf(0.0, _chain_time - delta)
		if _chain_time == 0.0:
			_restore_chain()
			_show_feedback("共振中断 · 再触碰任意节点", GOLD)
	var step := to - from
	if step.is_zero_approx():
		return
	for node: MeshInstance3D in _chain:
		var center := node.global_position
		if not node.visible or from.distance_squared_to(center) <= CHAIN_RADIUS * CHAIN_RADIUS:
			continue
		var t := clampf((center - from).dot(step) / step.length_squared(), 0.0, 1.0)
		if from.lerp(to, t).distance_squared_to(center) > CHAIN_RADIUS * CHAIN_RADIUS:
			continue
		node.hide()
		_chain_taken += 1
		_chain_time = CHAIN_WINDOW
		_sound.play_collect(_chain_taken)
		if _chain_taken == _chain.size():
			_chain_time = 0.0
			_chain_respawn = CHAIN_RESPAWN
			for collected: MeshInstance3D in _chain:
				_pulse(collected.global_position, GOLD)
			_sound.play_ring_boost()
			_show_feedback("四点共振完成！", GOLD)
			return


func _pulse(pos: Vector3, color: Color, yaw: float = 0.0, vertical: bool = false) -> void:
	var material := _glow(Color(color, 0.9), 3.0)
	var wave := _torus(_props, pos, 0.65, 1.15, material)
	if vertical:
		wave.rotation = Vector3(PI * 0.5, yaw, 0)
	var tween := wave.create_tween().set_parallel()
	tween.tween_property(wave, "scale", Vector3.ONE * 8.0, 0.44).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.44)
	tween.tween_property(material, "emission_energy_multiplier", 0.0, 0.44)
	tween.chain().tween_callback(wave.queue_free)


func _stone_box(parent: Node3D, pos: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	parent.add_child(body)
	_box_mesh(body, Vector3.ZERO, size, _stone)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	return body


func _box_mesh(parent: Node3D, pos: Vector3, size: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh_instance(parent, pos, mesh, material)


func _torus(parent: Node3D, pos: Vector3, inner: float, outer: float, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 24
	mesh.ring_segments = 8
	return _mesh_instance(parent, pos, mesh, material)


func _mesh_instance(parent: Node3D, pos: Vector3, mesh: Mesh, material: StandardMaterial3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.position = pos
	instance.mesh = mesh
	instance.material_override = material
	if material.emission_enabled:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = Color(color, 1.0)
	material.emission_energy_multiplier = energy
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _build_hud() -> void:
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.add_child(root)

	var speed_lines := ColorRect.new()
	speed_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speed_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mag_speed_lines_mat = ShaderMaterial.new()
	_mag_speed_lines_mat.shader = SPEED_LINES_SHADER
	_mag_speed_lines_mat.set_shader_parameter("intensity", 0.0)
	_mag_speed_lines_mat.set_shader_parameter("line_color", Color(0.32, 0.95, 1.0, 0.58))
	speed_lines.material = _mag_speed_lines_mat
	root.add_child(speed_lines)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.position = Vector2(18, 18)
	panel.custom_minimum_size.x = 318
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.052, 0.062, 0.88)
	style.border_color = Color(CYAN, 0.30)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	panel.add_theme_stylebox_override("panel", style)
	root.add_child(panel)
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(rows)
	_map_badge = _label(rows, "", 21, CYAN)
	_speed = _label(rows, "", 18, Color.WHITE)
	_progress = _label(rows, "", 14, Color(0.86, 0.92, 0.93))
	_run_shield = VBoxContainer.new()
	_run_shield.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(_run_shield)
	_run_shield_label = _label(_run_shield, "", 14, CYAN)
	_run_shield_bar = ProgressBar.new()
	_run_shield_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_run_shield_bar.custom_minimum_size.y = 6
	_run_shield_bar.max_value = RunDirector.MAX_SHIELD
	_run_shield_bar.show_percentage = false
	var shield_fill := StyleBoxFlat.new()
	shield_fill.bg_color = CYAN
	shield_fill.set_corner_radius_all(3)
	_run_shield_bar.add_theme_stylebox_override("fill", shield_fill)
	_run_shield.add_child(_run_shield_bar)

	var clock_row := CenterContainer.new()
	clock_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(clock_row)
	clock_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	clock_row.offset_top = 18.0
	_run_pill = PanelContainer.new()
	_run_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_run_pill.add_theme_stylebox_override("panel", style)
	clock_row.add_child(_run_pill)
	_run_clock = _label(_run_pill, "", 17, CYAN)

	_crosshair = _label(root, "+", 20, Color(0.9, 0.98, 1.0, 0.85))
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_boost_indicator = MagBoostIndicator.new()
	root.add_child(_boost_indicator)
	_boost_indicator.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var feedback_row := CenterContainer.new()
	feedback_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(feedback_row)
	feedback_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	feedback_row.offset_top = 64.0
	feedback_row.offset_bottom = 64.0
	_feedback = _label(feedback_row, "", 14, GOLD)
	_feedback.hide()

	_interact_prompt = _label(root, "", 18, CYAN)
	_interact_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_prompt.add_theme_constant_override("outline_size", 5)
	_interact_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_interact_prompt.offset_left = -180.0
	_interact_prompt.offset_right = 180.0
	_interact_prompt.offset_top = -150.0
	_interact_prompt.offset_bottom = -120.0
	_interact_prompt.hide()

	var gauge := KineticGauge.new()
	root.add_child(gauge)
	gauge.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	gauge.offset_left = -280.0
	gauge.offset_right = 280.0
	gauge.offset_top = -106.0
	gauge.offset_bottom = -42.0
	_player.kinetic_state_changed.connect(
		func(kinetic: float, charge: float, charging: bool, ready: bool, cooldown: float, charge_time: float) -> void:
			gauge.kinetic = kinetic
			gauge.charge = charge
			gauge.charging = charging
			gauge.wave_ready = ready
			gauge.cooldown = cooldown
			gauge.charge_time = charge_time
	)
	var hitmarker := ArenaHitmarker.new()
	root.add_child(hitmarker)
	_player.hitmarker_triggered.connect(hitmarker.trigger)

	var weapon_bar := VBoxContainer.new()
	weapon_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(weapon_bar)
	weapon_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	weapon_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	weapon_bar.position += Vector2(22, -116)
	var slots := HBoxContainer.new()
	slots.add_theme_constant_override("separation", 12)
	weapon_bar.add_child(slots)
	for i in range(EquipmentRegistry.get_ids(EquipmentRegistry.Category.WEAPON).size()):
		_weapon_labels.append(_label(slots, "", 16, Color.WHITE))
	_equipment_shortcuts = _label(weapon_bar, "", 13, Color(0.74, 0.84, 0.86))

	_fade = ColorRect.new()
	_fade.color = Color(0.045, 0.027, 0.024, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_fade)
	_run_damage_flash = ColorRect.new()
	_run_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_run_damage_flash.color = Color(0.8, 0.06, 0.04, 0.0)
	root.add_child(_run_damage_flash)
	_run_damage_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_boss_hud(root)
	_build_run_overlay(root)


func _build_run_overlay(root: Control) -> void:
	var scrim := ColorRect.new()
	scrim.color = Color(0.02, 0.035, 0.045, 0.83)
	scrim.process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	root.add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_run_overlay = scrim
	_run_overlay.hide()
	var center := CenterContainer.new()
	scrim.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var style := _console_tab_style(Color(0.05, 0.08, 0.10), Color(CYAN, 0.45))
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 24
	style.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	panel.add_child(rows)
	_run_title = _label(rows, "", 25, GOLD)
	_run_stats = _label(rows, "", 17, Color.WHITE)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	rows.add_child(actions)
	_run_retry = Button.new()
	_run_retry.text = "再来一局 (R)"
	_run_retry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_run_retry.pressed.connect(_restart)
	actions.add_child(_run_retry)
	_run_endless = Button.new()
	_run_endless.text = "无尽沙盒继续"
	_run_endless.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_run_endless.pressed.connect(_continue_endless)
	actions.add_child(_run_endless)
	_run_new_seed = Button.new()
	_run_new_seed.text = "新种子 (N)"
	_run_new_seed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_run_new_seed.pressed.connect(_randomize_proc_map)
	actions.add_child(_run_new_seed)


func _survival_enabled() -> bool:
	return _run.enabled


func _set_survival_enabled(enabled: bool) -> void:
	if not enabled:
		_clear_boss()
		if _run.state == RunDirector.ACTIVE and _run.boss_spawned:
			_run.reset()
	if enabled and _run.state != RunDirector.ACTIVE:
		_run.reset()
	_classic_survival = enabled
	_run.enabled = enabled
	_run_toggle.set_pressed_no_signal(enabled)
	_update_run_hud()


func _update_run_hud() -> void:
	_update_boss_hud()
	var enabled := _survival_enabled()
	_run_pill.visible = enabled and not _proc_map
	_run_shield_label.text = "动能护盾  %.0f / %.0f" % [_run.shield, _run.max_shield]
	_run_shield_bar.max_value = _run.max_shield
	_run_shield_bar.value = _run.shield
	_run_damage_flash.visible = enabled
	if not enabled:
		_run_damage_flash.color.a = 0.0
		return
	var remaining := _run.elapsed if _run.boss_spawned else _run.get_remaining_time()
	_run_clock.text = "%s   ·   %s" % [_run.get_phase().name, _format_run_time(ceili(remaining))]
	var timer_color := CYAN
	if not _proc_map and not _run.boss_spawned and remaining <= 15.0:
		timer_color = GOLD if remaining > 5.0 else AMBER
	_run_clock.add_theme_color_override("font_color", timer_color)


func _format_run_time(seconds: int) -> String:
	return "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]


func _finish_run(victory: bool, title: String = "") -> void:
	var stats := _run.get_summary()
	_run_title.text = "巨像击破 · 战场胜利" if victory else "核心过载 · 失速陨落"
	if not title.is_empty():
		_run_title.text = title
	_run_title.add_theme_color_override("font_color", GOLD if victory else AMBER)
	_run_stats.text = ("存活时长   %s\n总击杀   %d\n物理连锁击杀   %d（%.0f%%）\n最高物理连杀   ×%d\n最高时速   %.1f km/h\n护盾过载次数   %d" % [
		_format_run_time(floori(stats.elapsed)), stats.total_kills, stats.physics_kills,
		stats.physics_ratio * 100.0, stats.max_chain, stats.peak_speed * 3.6, stats.overload_count,
	])
	_update_run_hud()
	_set_run_ended_pause(true)


func _set_run_ended_pause(ended: bool) -> void:
	Engine.time_scale = 1.0
	if ended:
		_player.cancel_sculpting()
		_preview_active = false
		_sound.stop_loops()
	_run_overlay.visible = ended
	get_tree().paused = ended
	_player.set_controls_paused(ended or (_recovery != null and _recovery.is_running()))
	_player.set_mouse_captured(not ended)
	_crosshair.visible = not ended
	_boost_indicator.hide()
	_interact_prompt.hide()
	if ended:
		_run_retry.grab_focus()


func _continue_endless() -> void:
	_set_survival_enabled(false)
	_set_run_ended_pause(false)


func _build_console_panel() -> void:
	_console_layer = CanvasLayer.new()
	_console_layer.layer = 15
	_console_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_console_layer.hide()
	add_child(_console_layer)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.03, 0.04, 0.52)
	_console_layer.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	backdrop.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(740, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.052, 0.062, 0.98)
	style.border_color = Color(CYAN, 0.55)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	panel.add_child(rows)
	_label(rows, "战场控制台", 22, CYAN)
	_console_hint = _label(rows, "", 13, Color(0.74, 0.84, 0.86))
	_tuning_feedback = _label(rows, "", 14, CYAN)
	_tuning_feedback.hide()
	_refresh_console_shortcuts()
	rows.add_child(HSeparator.new())

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	rows.add_child(tabs)
	var group := ButtonGroup.new()
	for caption: String in ["战场", "武器", "装备"]:
		var button := Button.new()
		button.text = caption
		button.custom_minimum_size.y = 34
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.button_group = group
		button.add_theme_color_override("font_pressed_color", CYAN)
		button.add_theme_stylebox_override("normal", _console_tab_style(Color(0.068, 0.098, 0.120), Color(0.31, 0.41, 0.46)))
		button.add_theme_stylebox_override("hover", _console_tab_style(Color(0.09, 0.15, 0.18), Color(CYAN, 0.55)))
		button.add_theme_stylebox_override("pressed", _console_tab_style(Color(0.10, 0.19, 0.23), Color(CYAN, 0.85)))
		button.add_theme_stylebox_override("hover_pressed", button.get_theme_stylebox("pressed"))
		var focus := _console_tab_style(Color.TRANSPARENT, Color(CYAN, 0.9))
		focus.draw_center = false
		focus.border_width_bottom = 1
		button.add_theme_stylebox_override("focus", focus)
		button.pressed.connect(_select_console_tab.bind(_console_tab_buttons.size()))
		tabs.add_child(button)
		_console_tab_buttons.append(button)

	var pages := MarginContainer.new()
	pages.custom_minimum_size = Vector2(700, 440)
	rows.add_child(pages)
	var battlefield := _add_console_page(pages, true)
	var random_map := Button.new()
	random_map.text = "随机生成新地图 (N)"
	random_map.pressed.connect(_randomize_proc_map)
	battlefield.add_child(random_map)
	_run_toggle = CheckButton.new()
	_run_toggle.text = "巨像挑战模式"
	_run_toggle.set_pressed_no_signal(_run.enabled)
	_run_toggle.toggled.connect(_set_survival_enabled)
	battlefield.add_child(_run_toggle)
	_boss_summon = Button.new()
	_boss_summon.text = "立即召唤 Boss"
	_boss_summon.pressed.connect(_summon_boss_now)
	battlefield.add_child(_boss_summon)
	_bug_rate_value_label = Label.new()
	_bug_rate_slider = _add_console_slider(battlefield, "噬铁虫刷新速率", _bug_rate_value_label, 0.0, 4.0, 0.1)
	_bug_rate_slider.set_value_no_signal(_bug_rate_scale)
	_bug_rate_slider.value_changed.connect(_on_bug_rate_changed)
	_bug_max_value_label = Label.new()
	_bug_max_slider = _add_console_slider(battlefield, "怪物数量上限", _bug_max_value_label, 0, 60, 1)
	_bug_max_slider.set_value_no_signal(_bug_max_count)
	_bug_max_slider.value_changed.connect(func(value: float) -> void:
		_bug_max_count = int(value)
		_refresh_console_labels()
	)
	battlefield.add_child(HSeparator.new())
	_label(battlefield, "预设与 A/B 对比", 16, CYAN)
	TuningPresets.build_preset_buttons(battlefield, _run_tuning_action)
	_label(battlefield, "宏观手感旋钮（联动派生）", 16, CYAN)
	for spec: Array in TuningPresets.MACRO_CONTROLS:
		var value_label := Label.new()
		var slider := _add_console_slider(battlefield, spec[1], value_label, spec[2], spec[3], spec[4])
		_macro_controls[spec[0]] = {"slider": slider, "value_label": value_label}
		slider.value_changed.connect(_set_macro_tuning.bind(spec[0]))
	battlefield.add_child(HSeparator.new())
	_label(battlefield, "地形滑行摩擦", 16, CYAN)
	for stat: String in SLIDE_FRICTION_TUNING:
		var spec: Array = SLIDE_FRICTION_TUNING[stat]
		var value_label := Label.new()
		var slider := _add_console_slider(battlefield, spec[0], value_label, 0.0, spec[1], 0.005)
		_slide_friction_controls[stat] = {"slider": slider, "value_label": value_label}
		slider.value_changed.connect(_set_slide_friction.bind(stat))
	battlefield.add_child(HSeparator.new())
	_label(battlefield, "磁轨加速（磁坡 / 磁弧墙）", 16, CYAN)
	_mag_uphill_value_label = Label.new()
	_mag_uphill_slider = _add_console_slider(battlefield, "磁坡上坡助推", _mag_uphill_value_label, 0.0, 30.0, 0.5)
	_mag_uphill_slider.set_value_no_signal(_player.movement_config.mag_ramp_uphill_boost)
	_mag_uphill_slider.value_changed.connect(func(value: float) -> void:
		_player.movement_config.mag_ramp_uphill_boost = value
		_refresh_console_labels()
	)
	_mag_downhill_value_label = Label.new()
	_mag_downhill_slider = _add_console_slider(battlefield, "磁坡下坡助推", _mag_downhill_value_label, 0.0, 24.0, 0.5)
	_mag_downhill_slider.set_value_no_signal(_player.movement_config.mag_ramp_downhill_boost)
	_mag_downhill_slider.value_changed.connect(func(value: float) -> void:
		_player.movement_config.mag_ramp_downhill_boost = value
		_refresh_console_labels()
	)
	_mag_curve_boost_value_label = Label.new()
	_mag_curve_boost_slider = _add_console_slider(battlefield, "磁弧墙助推", _mag_curve_boost_value_label, 0.0, 26.0, 0.5)
	_mag_curve_boost_slider.set_value_no_signal(_player.movement_config.mag_curve_boost)
	_mag_curve_boost_slider.value_changed.connect(func(value: float) -> void:
		_player.movement_config.mag_curve_boost = value
		_refresh_console_labels()
	)
	_mag_soft_cap_value_label = Label.new()
	_mag_soft_cap_slider = _add_console_slider(battlefield, "磁轨助推软上限", _mag_soft_cap_value_label, 14.0, 42.0, 1.0)
	_mag_soft_cap_slider.set_value_no_signal(_player.movement_config.mag_boost_soft_cap)
	_mag_soft_cap_slider.value_changed.connect(func(value: float) -> void:
		_player.movement_config.mag_boost_soft_cap = value
		_refresh_console_labels()
	)
	_build_weapon_controls(_add_console_page(pages, true))
	_build_equipment_controls(_add_console_page(pages, true))
	_select_console_tab(0)

	rows.add_child(HSeparator.new())

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 10)
	rows.add_child(footer)
	var reset := Button.new()
	reset.text = "恢复默认"
	reset.custom_minimum_size = Vector2(96, 32)
	reset.add_theme_stylebox_override("normal", _console_tab_style(Color(0.06, 0.09, 0.11), Color(0.34, 0.48, 0.54, 0.65)))
	reset.add_theme_stylebox_override("hover", _console_tab_style(Color(0.10, 0.15, 0.18), Color(GOLD, 0.75)))
	reset.add_theme_stylebox_override("pressed", _console_tab_style(Color(0.14, 0.18, 0.20), Color(GOLD, 0.95)))
	reset.pressed.connect(_reset_console_defaults)
	footer.add_child(reset)
	var close := Button.new()
	close.text = "关闭"
	close.custom_minimum_size = Vector2(84, 32)
	close.add_theme_stylebox_override("normal", _console_tab_style(Color(0.08, 0.14, 0.18), Color(CYAN, 0.70)))
	close.add_theme_stylebox_override("hover", _console_tab_style(Color(0.12, 0.21, 0.26), Color(CYAN, 0.95)))
	close.add_theme_stylebox_override("pressed", _console_tab_style(Color(0.14, 0.25, 0.30), Color(CYAN, 1.0)))
	close.add_theme_color_override("font_color", Color(0.90, 0.98, 1.0))
	close.pressed.connect(_set_console_open.bind(false))
	footer.add_child(close)
	_refresh_console_labels()


func _console_tab_style(surface: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = surface
	style.border_color = border
	style.set_corner_radius_all(6)
	style.set_border_width_all(1)
	style.border_width_bottom = 2
	return style


func _add_console_page(pages: Control, scrollable: bool) -> VBoxContainer:
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if scrollable:
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		pages.add_child(scroll)
		scroll.add_child(content)
		_console_tab_pages.append(scroll)
	else:
		pages.add_child(content)
		_console_tab_pages.append(content)
	return content


func _select_console_tab(tab_idx: int) -> void:
	_console_tab = tab_idx
	for i in range(_console_tab_pages.size()):
		_console_tab_pages[i].visible = i == tab_idx
		_console_tab_buttons[i].set_pressed_no_signal(i == tab_idx)


func _build_weapon_controls(weapon_rows: VBoxContainer) -> void:
	_label(weapon_rows, "动能炮", 16, CYAN)
	for stat: String in CANNON_TUNING:
		var spec: Array = CANNON_TUNING[stat]
		var value_label := Label.new()
		var slider := _add_console_slider(weapon_rows, spec[0], value_label, spec[1], spec[2], spec[3])
		_cannon_tuning_controls[stat] = {"slider": slider, "value_label": value_label}
		slider.value_changed.connect(func(value: float) -> void:
			_set_cannon_tuning(stat, value)
			_refresh_console_labels()
		)
	weapon_rows.add_child(HSeparator.new())
	_label(weapon_rows, "爆破推进 (阈值型)", 16, CYAN)
	_explosion_boost_toggle = CheckButton.new()
	_explosion_boost_toggle.text = "启用爆破推进"
	_explosion_boost_toggle.toggled.connect(func(enabled: bool) -> void:
		ArenaPhysicsConfig.explosion_boost_enabled = enabled
	)
	weapon_rows.add_child(_explosion_boost_toggle)

	_explosion_strength_label = Label.new()
	_explosion_strength_slider = _add_console_slider(weapon_rows, "额外推进量 (boost)", _explosion_strength_label, 0.0, 28.0, 0.5)
	_explosion_strength_slider.value_changed.connect(func(value: float) -> void:
		ArenaPhysicsConfig.explosion_boost_strength = value
		_refresh_console_labels()
	)
	_explosion_radius_label = Label.new()
	_explosion_radius_slider = _add_console_slider(weapon_rows, "生效阈值距离 (radius)", _explosion_radius_label, 2.0, 24.0, 0.5)
	_explosion_radius_slider.value_changed.connect(func(value: float) -> void:
		ArenaPhysicsConfig.explosion_boost_radius = value
		_refresh_console_labels()
	)
	weapon_rows.add_child(HSeparator.new())
	_label(weapon_rows, "WASD 意图引导", 16, CYAN)
	_explosion_steer_toggle = CheckButton.new()
	_explosion_steer_toggle.text = "启用 WASD 意图引导"
	_explosion_steer_toggle.toggled.connect(func(enabled: bool) -> void:
		ArenaPhysicsConfig.explosion_boost_steer_enabled = enabled
	)
	weapon_rows.add_child(_explosion_steer_toggle)
	_explosion_steer_label = Label.new()
	_explosion_steer_slider = _add_console_slider(weapon_rows, "意图引导权重", _explosion_steer_label, 0.0, 0.6, 0.02)
	_explosion_steer_slider.value_changed.connect(func(value: float) -> void:
		ArenaPhysicsConfig.explosion_boost_steer_blend = value
		_refresh_console_labels()
	)

	weapon_rows.add_child(HSeparator.new())
	_label(weapon_rows, "爆后高机动窗口", 16, CYAN)
	_explosion_control_toggle = CheckButton.new()
	_explosion_control_toggle.text = "启用爆后高机动窗口"
	_explosion_control_toggle.toggled.connect(func(enabled: bool) -> void:
		ArenaPhysicsConfig.explosion_boost_control_enabled = enabled
	)
	weapon_rows.add_child(_explosion_control_toggle)
	_explosion_control_dur_label = Label.new()
	_explosion_control_dur_slider = _add_console_slider(weapon_rows, "窗口持续时间", _explosion_control_dur_label, 0.10, 1.00, 0.05)
	_explosion_control_dur_slider.value_changed.connect(func(value: float) -> void:
		ArenaPhysicsConfig.explosion_boost_control_duration = value
		_refresh_console_labels()
	)
	_explosion_control_mult_label = Label.new()
	_explosion_control_mult_slider = _add_console_slider(weapon_rows, "转向倍率", _explosion_control_mult_label, 1.0, 4.0, 0.1)
	_explosion_control_mult_slider.value_changed.connect(func(value: float) -> void:
		ArenaPhysicsConfig.explosion_boost_control_mult = value
		_refresh_console_labels()
	)
	_sync_explosion_boost_controls()
	weapon_rows.add_child(HSeparator.new())
	_label(weapon_rows, "磁力枪", 16, CYAN)
	_mag_mode_button = Button.new()
	_mag_mode_button.pressed.connect(_cycle_mag_gun_mode)
	weapon_rows.add_child(_mag_mode_button)
	for stat: String in MAG_TUNING:
		var spec: Array = MAG_TUNING[stat]
		var value_label := Label.new()
		var slider := _add_console_slider(weapon_rows, spec[0], value_label, spec[1], spec[2], spec[3])
		_mag_tuning_controls[stat] = {"slider": slider, "value_label": value_label}
		slider.value_changed.connect(func(value: float) -> void:
			_set_mag_tuning(stat, value)
			_refresh_mag_tuning()
		)
	_refresh_mag_tuning()


func _add_console_slider(parent: VBoxContainer, caption: String, value_label: Label, minimum: float, maximum: float, step: float) -> HSlider:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var title := _label(row, caption, 14, Color(0.74, 0.84, 0.86))
	title.custom_minimum_size.x = 164
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	value_label.custom_minimum_size.x = 68
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.add_theme_font_size_override("font_size", 14)
	value_label.add_theme_color_override("font_color", GOLD)
	row.add_child(value_label)
	return slider


func _reset_console_defaults() -> void:
	_tuning_slot = ""
	_bug_rate_scale = BUG_DEFAULT_RATE_SCALE
	_bug_rate_slider.set_value_no_signal(_bug_rate_scale)
	_bug_max_count = BUG_MAX_COUNT
	_bug_max_slider.set_value_no_signal(_bug_max_count)
	if _console_tab == 2:
		_player.get_equipment_loadout().reset_defaults()
	ArenaPhysicsConfig.reset_defaults()
	TuningPresets.apply_builtin(_player.movement_config, "default")
	_sync_tuning_controls()


func _sync_explosion_boost_controls() -> void:
	_explosion_boost_toggle.set_pressed_no_signal(ArenaPhysicsConfig.explosion_boost_enabled)
	_explosion_strength_slider.set_value_no_signal(ArenaPhysicsConfig.explosion_boost_strength)
	_explosion_radius_slider.set_value_no_signal(ArenaPhysicsConfig.explosion_boost_radius)
	_explosion_steer_toggle.set_pressed_no_signal(ArenaPhysicsConfig.explosion_boost_steer_enabled)
	_explosion_steer_slider.set_value_no_signal(ArenaPhysicsConfig.explosion_boost_steer_blend)
	_explosion_control_toggle.set_pressed_no_signal(ArenaPhysicsConfig.explosion_boost_control_enabled)
	_explosion_control_dur_slider.set_value_no_signal(ArenaPhysicsConfig.explosion_boost_control_duration)
	_explosion_control_mult_slider.set_value_no_signal(ArenaPhysicsConfig.explosion_boost_control_mult)


func _on_bug_rate_changed(value: float) -> void:
	_bug_rate_scale = clampf(value, 0.0, 4.0)
	_refresh_console_labels()


func _set_slide_friction(value: float, stat: String) -> void:
	_player.movement_config.set(stat, value)
	_refresh_slide_friction_controls()


func _refresh_slide_friction_controls() -> void:
	for stat: String in _slide_friction_controls:
		var control: Dictionary = _slide_friction_controls[stat]
		var value: float = _player.movement_config.get(stat)
		control.slider.set_value_no_signal(value)
		control.value_label.text = "%.3f" % value


func _run_tuning_action(action: String) -> void:
	var result := TuningPresets.run_preset_action(_player.movement_config, action, _tuning_slot)
	_tuning_slot = result.slot
	if result.ok:
		_sync_tuning_controls()
	_show_feedback(result.message, CYAN if result.ok else AMBER)
	_tuning_feedback.text = result.message
	_tuning_feedback.show()


func _set_macro_tuning(value: float, key: StringName) -> void:
	_player.movement_config.set(key, value)
	_player.movement_config.apply_macro_tuning(true)
	_sync_tuning_controls()


func _sync_tuning_controls() -> void:
	var cfg = _player.movement_config
	_mag_uphill_slider.set_value_no_signal(cfg.mag_ramp_uphill_boost)
	_mag_downhill_slider.set_value_no_signal(cfg.mag_ramp_downhill_boost)
	_mag_curve_boost_slider.set_value_no_signal(cfg.mag_curve_boost)
	_mag_soft_cap_slider.set_value_no_signal(cfg.mag_boost_soft_cap)
	_refresh_mag_tuning()
	_sync_explosion_boost_controls()
	_refresh_console_labels()


func _refresh_console_labels() -> void:
	for spec: Array in TuningPresets.MACRO_CONTROLS:
		var value: float = _player.movement_config.get(spec[0])
		var control: Dictionary = _macro_controls[spec[0]]
		control.slider.set_value_no_signal(value)
		control.value_label.text = String.num(value, spec[5]).pad_decimals(spec[5])
	_refresh_slide_friction_controls()
	_refresh_cannon_tuning()
	if _bug_rate_scale <= 0.01:
		_bug_rate_value_label.text = "暂停刷新"
	else:
		var interval := PURSUIT_INTERVAL if _proc_map else BUG_RESPAWN_INTERVAL
		_bug_rate_value_label.text = "%.1fx · 每 %.2fs" % [_bug_rate_scale, interval / _bug_rate_scale]
	_bug_max_value_label.text = str(_bug_max_count)
	_mag_uphill_value_label.text = "%.1f" % _player.movement_config.mag_ramp_uphill_boost
	_mag_downhill_value_label.text = "%.1f" % _player.movement_config.mag_ramp_downhill_boost
	_mag_curve_boost_value_label.text = "%.1f" % _player.movement_config.mag_curve_boost
	_mag_soft_cap_value_label.text = "%.0f m/s" % _player.movement_config.mag_boost_soft_cap
	_explosion_strength_label.text = "%.1f m/s" % ArenaPhysicsConfig.explosion_boost_strength
	_explosion_radius_label.text = "%.1f m" % ArenaPhysicsConfig.explosion_boost_radius
	_explosion_steer_label.text = "%.0f%%" % (ArenaPhysicsConfig.explosion_boost_steer_blend * 100.0)
	_explosion_control_dur_label.text = "%.2fs" % ArenaPhysicsConfig.explosion_boost_control_duration
	_explosion_control_mult_label.text = "%.1fx" % ArenaPhysicsConfig.explosion_boost_control_mult


func _set_cannon_tuning(stat: String, value: float) -> void:
	match stat:
		"kinetic_max_speed": ArenaPhysicsConfig.kinetic_max_speed = value
		"cannon_cooldown": ArenaPhysicsConfig.cannon_cooldown = value
		"charge_time_max": ArenaPhysicsConfig.charge_time_max = value
		"charge_time_min": ArenaPhysicsConfig.charge_time_min = value
		"shatter_charge_threshold": ArenaPhysicsConfig.shatter_charge_threshold = value


func _refresh_cannon_tuning() -> void:
	var values := {
		"kinetic_max_speed": ArenaPhysicsConfig.kinetic_max_speed,
		"cannon_cooldown": ArenaPhysicsConfig.cannon_cooldown,
		"charge_time_max": ArenaPhysicsConfig.charge_time_max,
		"charge_time_min": ArenaPhysicsConfig.charge_time_min,
		"shatter_charge_threshold": ArenaPhysicsConfig.shatter_charge_threshold,
	}
	for stat: String in _cannon_tuning_controls:
		var control: Dictionary = _cannon_tuning_controls[stat]
		var value: float = values[stat]
		control.slider.set_value_no_signal(value)
		control.value_label.text = ("%.0f" if CANNON_TUNING[stat][3] == 1.0 else "%.2f") % value
		var unit: String = CANNON_TUNING[stat][4]
		if not unit.is_empty():
			control.value_label.text += " " + unit


func _label(parent: Control, caption: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.04, 0.90))
	label.add_theme_constant_override("outline_size", 4)
	parent.add_child(label)
	return label


func _on_weapon_prompt(message: String) -> void:
	match message:
		"钢化完成 · 持久磁体", "钢化磁体 · 无法摧毁", "磁墙充能中", "钢化区域无法塑形":
			_show_feedback(message, GOLD)
		"解除钢化 · 恢复普通磁体", "反向爆跳":
			_show_feedback(message, CYAN)


func _show_feedback(message: String, color: Color) -> void:
	_tuning_feedback.text = ""
	_tuning_feedback.hide()
	_feedback.text = message
	_feedback.add_theme_color_override("font_color", color)
	_feedback_time = 1.6
	_feedback.show()


func _update_hud() -> void:
	_update_run_hud()
	var aim := _player.get_weapon_aim_hint()
	_crosshair.text = aim.crosshair
	_crosshair.add_theme_color_override("font_color", aim.color)

	var data := _player.get_movement_telemetry()
	var show_boost := _crosshair.visible
	var mag_boost_active := bool(data.get("mag_boost_active", false)) and show_boost
	_boost_indicator.mag_boost_kind = str(data.get("mag_boost_kind", "")) if mag_boost_active else ""
	_boost_indicator.explosion_boost_ready = show_boost and bool(aim.get("boost_ready", false))
	_boost_indicator.visible = show_boost
	var target_lines := 0.68 if mag_boost_active else 0.0
	_mag_speed_lines_intensity = move_toward(_mag_speed_lines_intensity, target_lines, 0.12)
	if _mag_speed_lines_mat != null:
		_mag_speed_lines_mat.set_shader_parameter("intensity", _mag_speed_lines_intensity)

	_speed.text = "速度 %.1f m/s" % _player.velocity.length()
	_speed.add_theme_color_override("font_color", CYAN if mag_boost_active else Color.WHITE)
	if _proc_map:
		_progress.text = "撤离倒计时 %.1fs" % _extraction_time_left if _portal_state == PortalState.WARP_READY else (
			"核心 %d/%d" % [_proc_map.relic_count - _relics.size(), _proc_map.relic_count]
		)
		return
	if not _magnet_pads.is_empty():
		var active_pads := 0
		for pad in _magnet_pads:
			if pad.active:
				active_pads += 1
		_progress.text = "击杀 %d   磁体 %d/%d   噬铁虫 %d" % [
			_kills, active_pads, _magnet_pads.size(), _living_bug_count(),
		]
		return
	var timer := ""
	if _chain_respawn > 0.0:
		timer = " ↻%.1fs" % _chain_respawn
	elif _chain_time > 0.0:
		timer = " %.1fs" % _chain_time
	_progress.text = "星环 %d/%d   信标 %d/%d   门 %d/%d   链 %d/%d%s" % [
		_rings_taken, _preset.rings.size(), _crystals_taken, _preset.crystals.size(),
		_gates_broken, _gates.size(), _chain_taken, _chain.size(), timer,
	]

func _refresh_weapon_bar() -> void:
	var loadout = _player.get_equipment_loadout()
	for slot in range(_weapon_labels.size()):
		var label := _weapon_labels[slot]
		label.visible = slot < loadout.equipped_weapons.size()
		if label.visible:
			var item := EquipmentRegistry.get_item(loadout.equipped_weapons[slot])
			var active: bool = slot == loadout.active_weapon_index
			var quick_slot: bool = item.has("shortcut")
			var binding: String = item.get("shortcut", "4" if loadout.equipped_weapons[slot] == &"kinetic_cannon" else "6")
			label.text = "[%s] %s" % [binding + " / 左键" if active else binding, item.name]
			label.add_theme_color_override("font_color", item.color if active or quick_slot else Color(0.63, 0.70, 0.74))
	var brush_item := EquipmentRegistry.get_item(loadout.get_active_brush_id())
	_equipment_shortcuts.text = "%s  ·  [%s] 装备" % [
		brush_item.name, UserSettings.get_action_binding_text(&"equipment_menu"),
	]
	_equipment_shortcuts.add_theme_color_override("font_color", brush_item.color)


func _build_equipment_controls(items: VBoxContainer) -> void:
	var armory := EquipmentPanel.new()
	armory.size_flags_vertical = Control.SIZE_EXPAND_FILL
	items.add_child(armory)
	armory.bind_loadout(_player.get_equipment_loadout(), _refresh_weapon_bar)


func _cycle_mag_gun_mode() -> void:
	ArenaPhysicsConfig.mag_gun_mode = (ArenaPhysicsConfig.mag_gun_mode + 1) % 3
	_refresh_mag_tuning()
	_show_feedback("磁力枪模式：%s" % ArenaPhysicsConfig.get_mag_gun_mode_name(), CYAN)



func _set_mag_tuning(stat: String, value: float) -> void:
	match stat:
		"mag_field_radius": ArenaPhysicsConfig.mag_field_radius = value
		"mag_field_pull_force": ArenaPhysicsConfig.mag_field_pull_force = value
		"mag_gun_capped_speed": ArenaPhysicsConfig.mag_gun_capped_speed = value
		"mag_orb_duration": ArenaPhysicsConfig.mag_orb_duration = value
		"mag_gun_pull_accel": ArenaPhysicsConfig.mag_gun_pull_accel = value
		"mag_gun_max_speed": ArenaPhysicsConfig.mag_gun_max_speed = value
		"mag_gun_range": ArenaPhysicsConfig.mag_gun_range = value
		"mag_gun_detach_distance": ArenaPhysicsConfig.mag_gun_detach_distance = value


func _refresh_mag_tuning() -> void:
	_mag_mode_button.text = ArenaPhysicsConfig.get_mag_gun_mode_name()
	var values := {
		"mag_field_radius": ArenaPhysicsConfig.mag_field_radius,
		"mag_field_pull_force": ArenaPhysicsConfig.mag_field_pull_force,
		"mag_gun_capped_speed": ArenaPhysicsConfig.mag_gun_capped_speed,
		"mag_orb_duration": ArenaPhysicsConfig.mag_orb_duration,
		"mag_gun_pull_accel": ArenaPhysicsConfig.mag_gun_pull_accel,
		"mag_gun_max_speed": ArenaPhysicsConfig.mag_gun_max_speed,
		"mag_gun_range": ArenaPhysicsConfig.mag_gun_range,
		"mag_gun_detach_distance": ArenaPhysicsConfig.mag_gun_detach_distance,
	}
	for stat: String in _mag_tuning_controls:
		var control: Dictionary = _mag_tuning_controls[stat]
		control.slider.set_value_no_signal(values[stat])
		control.value_label.text = "%.1f %s" % [values[stat], MAG_TUNING[stat][4]]


func _boss_active() -> bool:
	return is_instance_valid(_boss) and not _boss.is_queued_for_deletion() and _boss.hp > 0.0


func _summon_boss_now() -> void:
	if _proc_map:
		_run.trigger_boss_now()
	else:
		_set_survival_enabled(true)
		_run.trigger_boss_now()
	_set_console_open(false)


func _spawn_boss() -> void:
	_boss = Boss.new()
	_boss.player = _player
	_boss.terrain = _sand_terrain
	_boss.sound = _sound
	_boss.arena_limit = _playable_limit - 8.0
	var player_xz := Vector2(_player.position.x, _player.position.z)
	var sites: Array[Vector2] = [Vector2(68, 48), Vector2(-64, 48), Vector2(55, -63), Vector2(-64, -57)]
	var site := sites[0]
	var best_score := INF
	for candidate in sites:
		var distance := candidate.distance_to(player_xz)
		var score := absf(distance - 64.0) + (100.0 if distance < 28.0 else 0.0)
		if score < best_score:
			best_score = score
			site = candidate
	if _proc_map:
		_boss.max_hp *= pow(1.25, _proc_stage - 1)
	_boss.position = _surface(site.x, site.y, 0.05)
	var facing := player_xz - site
	_boss.rotation.y = atan2(facing.x, facing.y)
	_boss.defeated.connect(_on_boss_defeated)
	_boss.enraged.connect(_on_boss_enraged)
	_boss.player_hit.connect(_on_bug_hit_player)
	_boss.callout.connect(_show_feedback)
	_props.add_child(_boss)
	_trim_boss_companions(maxi(0, _run.get_effective_max_bugs(_bug_max_count) - 4))
	_show_feedback("巨像降临 · BOSS 决战", GOLD)
	_sound.set_bgm_mode(&"boss")
	_update_boss_hud()


func _trim_boss_companions(cap: int) -> void:
	var bugs: Array[ArenaFodder] = []
	for child in _enemies_root.get_children():
		if child is ArenaFodder and not child._dead and not child.is_queued_for_deletion():
			bugs.append(child)
	var at := _player.global_position
	bugs.sort_custom(func(a: ArenaFodder, b: ArenaFodder) -> bool:
		return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	for i in range(cap, bugs.size()):
		bugs[i].queue_free()


func _on_boss_enraged() -> void:
	_show_feedback("磁核过载 · 双重冲击波 · 增援抵达", AMBER)
	var cap := _run.get_effective_max_bugs(_bug_max_count)
	for archetype: int in [1, 1, 0, 2]:
		if _living_bug_count() >= cap:
			break
		_spawn_bug_outer_ring(archetype)
	var center := Vector2(_boss.position.x, _boss.position.z)
	var flank := Vector2(_boss.basis.x.x, _boss.basis.x.z)
	var limit := _playable_limit - 8.0
	for side: float in [-1.0, 1.0]:
		var point := (center + flank * 16.0 * side).clamp(Vector2.ONE * -limit, Vector2.ONE * limit)
		_add_magnet_pad(point)
		ArenaVFX.spawn_shockwave_ring(_props, _surface(point.x, point.y), 5.0, AMBER, 0.55)


func _on_boss_defeated() -> void:
	if not _run.register_boss_defeated():
		return
	_sound.set_bgm_mode(&"explore")
	if _proc_map:
		_show_feedback("巨像击破", GOLD)
	else:
		_finish_run(true)


func _on_magnet_shattered(center: Vector3, volume: float) -> void:
	if _boss_active():
		_boss.take_magnet_explosion(center, clampf(sqrt(volume) / 12.0, 0.45, 1.8))


func _clear_boss() -> void:
	if is_instance_valid(_boss) and not _boss.is_queued_for_deletion():
		_boss.clear_projectiles()
		_boss.queue_free()
	_boss = null
	if _sound != null:
		_sound.set_bgm_mode(&"explore")


func _build_boss_hud(root: Control) -> void:
	_boss_panel = PanelContainer.new()
	_boss_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_boss_panel)
	_boss_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_boss_panel.offset_left = -208.0
	_boss_panel.offset_right = 208.0
	_boss_panel.offset_top = 62.0
	var surface := _console_tab_style(Color(0.046, 0.066, 0.091, 0.92), Color(0.29, 0.45, 0.55, 0.8))
	_boss_panel.add_theme_stylebox_override("panel", surface)
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_panel.add_child(rows)
	var title := _label(rows, "磁核巨像 · MAGNET COLOSSUS", 18, GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_phase = _label(rows, "", 14, CYAN)
	_boss_phase.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_hp = _add_boss_bar(rows, AMBER, 12.0)
	_boss_armor = _add_boss_bar(rows, CYAN, 5.0)
	_boss_panel.hide()


func _add_boss_bar(rows: VBoxContainer, color: Color, height: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size.y = height
	bar.show_percentage = false
	bar.add_theme_stylebox_override("fill", _console_tab_style(color, color))
	bar.add_theme_stylebox_override("background", _console_tab_style(Color(0.10, 0.13, 0.17), Color(0.16, 0.21, 0.27)))
	rows.add_child(bar)
	return bar


func _update_boss_hud() -> void:
	var active := _boss_active() and _run.state == RunDirector.ACTIVE
	_boss_panel.visible = active
	if is_instance_valid(_boss_summon):
		_boss_summon.disabled = active or (_proc_map != null and _run.boss_spawned)
	if not active:
		return
	_boss_hp.max_value = _boss.max_hp
	_boss_hp.value = _boss.hp
	var broken := _boss.stagger_left > 0.0
	_boss_armor.max_value = _boss.stagger_duration if broken else _boss.stagger_threshold
	_boss_armor.value = _boss.stagger_left if broken else _boss.stagger
	var phase := "狂暴 II" if _boss.is_enraged else "装甲 I"
	var status := "破防硬直! %.1fs" % _boss.stagger_left if broken else "装甲硬直"
	_boss_phase.text = "%s   ·   %.0f / %.0f HP   ·   %s" % [phase, _boss.hp, _boss.max_hp, status]
	_boss_phase.add_theme_color_override("font_color", GOLD if broken else CYAN)


func _randomize_proc_map() -> void:
	_proc_upgrades.clear()
	_proc_first_seed = _new_proc_seed()
	_load_proc_stage(_proc_first_seed, 1)


func _new_proc_seed() -> int:
	var map_seed := randi()
	while _proc_map and map_seed == _proc_map.seed_value:
		map_seed = randi()
	return map_seed


func _load_proc_stage(map_seed: int, stage: int) -> void:
	if stage == 1:
		_player.get_equipment_loadout().reset_weapon_cores()
	_proc_map = ProcMap.new(map_seed)
	_proc_stage = stage
	_load_map(Presets.MapId.CRATER_BOWL)


func _apply_proc_upgrades() -> void:
	var mag_stacks := int(_proc_upgrades.get("mag_range", 0))
	_player.equipment_loadout.run_stat_multipliers = {
		"cannon_damage_mult": 1.0 + 0.25 * int(_proc_upgrades.get("cannon_dmg", 0)),
		"mag_range_mult": 1.0 + 0.18 * mag_stacks,
		"mag_pull_mult": 1.0 + 0.15 * mag_stacks,
		"sculpt_height_mult": 1.0 + 0.15 * int(_proc_upgrades.get("sculpt_boost", 0)),
	}
	_player.movement_config.run_mag_boost_bonus = 4.0 * int(_proc_upgrades.get("rail_speed", 0))
	_run.max_shield = RunDirector.MAX_SHIELD + 30.0 * int(_proc_upgrades.get("shield_cap", 0))


func _build_proc_sites() -> void:
	for pillar in _proc_map.canyon_pillars:
		var point: Vector2 = pillar.pos
		var floor_pos := _surface(point.x, point.y, -2.0)
		var height: float = pillar.top_y - floor_pos.y
		var width: float = pillar.radius * 2.0
		var body := _stone_box(_props, floor_pos + Vector3.UP * height * 0.5, Vector3(width, height, width))
		body.collision_layer = 1 | 2
		body.add_to_group("arena_setpiece")
	for site in _proc_map.core_sites:
		var point: Vector2 = site.pos
		_build_relic(_surface(point.x, point.y), site)
		for sentinel_pos: Vector2 in site.sentinel_positions:
			if _living_bug_count() >= _bug_max_count:
				break
			var bug := _spawn_bug_at(sentinel_pos, ArenaFodder.Archetype.LIGHT, 1.0, 1.0, true)
			_local_bugs[bug] = {"center": sentinel_pos, "radius": SENTINEL_RANGE, "height_range": 14.0}


func _build_relic(mount: Vector3, site: Dictionary) -> void:
	var color: Color = site.color
	var relic := RelicTarget.new()
	relic.position = _props.to_local(mount)
	relic.collision_layer = ArenaPushPull.RELIC_TARGET_LAYER
	relic.collision_mask = 0
	relic.site = site
	relic.collected.connect(_collect_relic)
	_props.add_child(relic)
	_make_beacon(relic, Vector3.ZERO, 120.0, 1.15, color)
	var pedestal := CylinderMesh.new()
	pedestal.bottom_radius = 2.0
	pedestal.top_radius = 1.1
	pedestal.height = 1.5
	pedestal.radial_segments = 6
	_mesh_instance(relic, Vector3.UP * 0.56, pedestal, _stone)
	_torus(relic, Vector3.UP * 1.1, 1.05, 1.46, _glow(color, 2.8))
	var prism := PrismMesh.new()
	prism.size = Vector3(1.35, 2.25, 1.35)
	relic.crystal = _mesh_instance(relic, Vector3.UP * 2.05, prism, _glow(color, 3.3))
	relic.crystal.rotation.z = 0.24
	var plate := PrismMesh.new()
	plate.size = Vector3(0.8, 2.7, 0.38)
	for i in range(3):
		var angle := i * TAU / 3.0
		var facet := _mesh_instance(relic, Vector3(sin(angle) * 1.0, 1.97, cos(angle) * 1.0), plate, _stone)
		facet.rotation = Vector3(0.19, angle, 0.0)
	var shape := SphereShape3D.new()
	shape.radius = 1.65
	var collider := CollisionShape3D.new()
	collider.position = relic.crystal.position
	collider.shape = shape
	relic.add_child(collider)

	var light := OmniLight3D.new()
	light.position = relic.crystal.position
	light.light_color = color
	light.light_energy = 1.35
	light.omni_range = 8.0
	relic.add_child(light)
	var motes := CPUParticles3D.new()
	motes.amount = 24
	motes.lifetime = 2.5
	motes.preprocess = 2.5
	motes.position = Vector3.UP * 2.0
	motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	motes.emission_sphere_radius = 1.2
	motes.direction = Vector3.UP
	motes.spread = 11.0
	motes.gravity = Vector3.ZERO
	motes.initial_velocity_min = 3.3
	motes.initial_velocity_max = 4.3
	motes.scale_amount_min = 0.5
	motes.scale_amount_max = 1.4
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.22, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.62), Color(1, 1, 1, 0)])
	motes.color_ramp = fade
	var mote := SphereMesh.new()
	mote.radius = 0.085
	mote.height = 0.17
	mote.radial_segments = 5
	mote.rings = 2
	var mote_material := _glow(Color(color, 0.7), 1.5)
	mote_material.vertex_color_use_as_albedo = true
	mote.material = mote_material
	motes.mesh = mote
	relic.add_child(motes)
	_relics.append(relic)


func _make_beacon(parent: Node3D, base: Vector3, height: float, radius: float, color: Color) -> void:
	var material := _glow(color, 1.65)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color.a = 0.23
	material.disable_fog = true
	var beam := CylinderMesh.new()
	beam.height = height
	beam.bottom_radius = radius
	beam.top_radius = radius * 0.42
	beam.radial_segments = 12
	beam.cap_bottom = false
	beam.cap_top = false
	_mesh_instance(parent, base + Vector3.UP * height * 0.5, beam, material)


func _collect_relic(relic: RelicTarget) -> void:
	if not _relics.has(relic):
		return
	_relics.erase(relic)
	var upgrade: Dictionary = relic.site.upgrade
	_proc_upgrades[upgrade.id] = int(_proc_upgrades.get(upgrade.id, 0)) + 1
	_apply_proc_upgrades()
	if upgrade.id == "shield_cap":
		_run.shield = _run.max_shield
	relic.hide()
	relic.queue_free()
	_sound.play_shatter_shotgun(0.4)
	_sound.play_collect()
	_shatter_relic(relic.crystal.global_position, relic.site.color)
	_player.launch_from_relic()
	var feedback := "核心夺取 %d/%d · %s · 警报触发" % [
		_proc_map.relic_count - _relics.size(), _proc_map.relic_count, relic.site.name,
	]
	var loadout := _player.get_equipment_loadout()
	var unlock_id: StringName = &""
	for core_id in EquipmentRegistry.get_ids(EquipmentRegistry.Category.WEAPON_CORE):
		if loadout.is_core_unlocked(core_id):
			continue
		if EquipmentRegistry.get_item(core_id).weapon_id == loadout.primary_id:
			unlock_id = core_id
			break
		if unlock_id == &"":
			unlock_id = core_id
	if unlock_id != &"" and loadout.unlock_core(unlock_id):
		feedback += " · 解锁核心：%s" % EquipmentRegistry.get_item(unlock_id).name
	_show_feedback(feedback, relic.site.color)
	_spawn_core_ambush(relic.site.pos)
	if _relics.is_empty():
		_start_extraction()


func _shatter_relic(world_center: Vector3, color: Color) -> void:
	var center := _props.to_local(world_center)
	_pulse(center, color)
	var prism := PrismMesh.new()
	prism.size = Vector3(0.4, 0.8, 0.29)
	var material := _glow(color, 2.7)
	for i in range(15):
		var angle := i * TAU / 15.0
		var direction := Vector3(cos(angle), randf_range(0.35, 1.25), sin(angle))
		var shard := _mesh_instance(_props, center + direction * 0.65, prism, material if i % 3 != 0 else _stone)
		shard.rotation = direction * 2.0
		var apex := shard.position + direction * randf_range(3.0, 6.0)
		var tween := shard.create_tween()
		tween.tween_property(shard, "position", apex, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(shard, "rotation", shard.rotation + direction * 3.0, 0.24)
		tween.tween_property(shard, "position", apex + direction * 1.8 - Vector3.UP * 3.1, 0.32)
		tween.parallel().tween_property(shard, "scale", Vector3.ZERO, 0.32)
		tween.tween_callback(shard.queue_free)


func _update_arch_zones(delta: float, from: Vector3, to: Vector3) -> void:
	for zone in _arch_zones:
		zone.cooldown = maxf(0.0, zone.cooldown - delta)
		if zone.cooldown > 0.0:
			continue
		var center: Vector3 = zone.center
		var forward: Vector3 = zone.forward
		var from_depth := (from - center).dot(forward)
		var to_depth := (to - center).dot(forward)
		if from_depth * to_depth > 0.0 or is_equal_approx(from_depth, to_depth):
			continue
		var crossing := from.lerp(to, from_depth / (from_depth - to_depth))
		if crossing.distance_squared_to(center) > zone.radius * zone.radius:
			continue
		if absf(_player.velocity.dot(forward)) < 12.0:
			continue
		zone.cooldown = 3.0
		_player.add_speed_boost(10.0)
		_sound.play_ring_boost()
		_pulse(_props.to_local(crossing), CYAN, atan2(forward.x, forward.z), true)
		_show_feedback("跃迁增幅 · +10 m/s", CYAN)


func _spawn_core_ambush(center: Vector2) -> void:
	var bearing := randf_range(0.0, TAU)
	for i in range(6):
		if _living_bug_count() >= _bug_max_count:
			break
		var point := center + Vector2.from_angle(bearing + i * TAU / 6.0) * 23.0
		var kind := ArenaFodder.Archetype.FLYING if i == 0 else ArenaFodder.Archetype.LIGHT
		var bug := _spawn_bug_at(point, kind, 1.0, 1.0, true)
		_local_bugs[bug] = {"center": center, "radius": AMBUSH_RANGE, "height_range": INF}
	_update_local_bugs(Vector2(_player.global_position.x, _player.global_position.z))


func _start_extraction() -> void:
	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	var farthest := _proc_map.extraction_candidates[0]
	for candidate in _proc_map.extraction_candidates:
		if candidate.distance_squared_to(player_xz) > farthest.distance_squared_to(player_xz):
			farthest = candidate
	_portal_position = _surface(farthest.x, farthest.y)
	var emerald := Color("39ffa0")
	var beacon := Node3D.new()
	beacon.name = "ExtractionBeacon"
	_props.add_child(beacon)
	beacon.global_position = _portal_position
	_portal_glow = _glow(emerald, 3.6)
	_make_beacon(beacon, Vector3.ZERO, 140.0, 1.9, emerald)
	_torus(beacon, Vector3.UP * 0.45, 9.8, 10.6, _portal_glow)
	_torus(beacon, Vector3.UP * 0.50, 10.8, 11.0, _glow(emerald, 2.0))
	_portal_state = PortalState.WARP_READY
	_extraction_time_left = EXTRACTION_SECONDS
	_bug_spawn_timer = 0.0
	_interact_prompt.text = "前往翡翠信标 · Stage %d" % (_proc_stage + 1)


func _update_proc_sites(delta: float, from: Vector3, to: Vector3) -> void:
	_update_arch_zones(delta, from, to)
	if _player.velocity.length_squared() >= 12.0 * 12.0:
		for relic: RelicTarget in _relics.duplicate():
			var center := relic.crystal.global_position
			var nearest := Geometry3D.get_closest_point_to_segment(center, from, to)
			if nearest.distance_squared_to(center) <= 2.6 * 2.6:
				_collect_relic(relic)
	if _portal_state != PortalState.WARP_READY or _warp_pending:
		return
	var offset := to - _portal_position
	if absf(offset.y) <= 10.0 and Vector2(offset.x, offset.z).length_squared() <= 11.0 * 11.0:
		_warp_pending = true
		_warp_to_next_stage.call_deferred()


func _warp_to_next_stage() -> void:
	if _proc_map and _warp_pending and _portal_state == PortalState.WARP_READY and _run.state == RunDirector.ACTIVE:
		_load_proc_stage(_new_proc_seed(), _proc_stage + 1)
