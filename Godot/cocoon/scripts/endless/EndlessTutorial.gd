extends Node3D

const SmartSculpt = preload("res://scripts/sculpt/SmartSculptSolver.gd")
const EndlessCollectibleScript = preload("res://scripts/endless/EndlessCollectible.gd")
const DesertMonolithScript = preload("res://scripts/endless/DesertMonolith.gd")
const ScenePauseMenuScript = preload("res://scripts/ui/ScenePauseMenu.gd")

enum Stage {
	APPROACH_SLIDE,
	PAUSE_SLIDE,
	RUN_SLIDE,
	PAUSE_STEER,
	RUN_STEER,
	PAUSE_JUMP,
	RUN_JUMP,
	PAUSE_SCULPT_RAMP,
	FLY_CHASM,
	PAUSE_SCULPT_WALL,
	RIDE_TURN,
	SMART_PRACTICE,
	HARDEN_PRACTICE,
	TETHER_PRACTICE,
	TETHER_RELEASE,
	COMPLETE,
}

const ACCENT_CYAN := Color(0.45, 0.93, 1.0)
const ACCENT_GOLD := Color(1.0, 0.86, 0.36)
const ACCENT_GREEN := Color(0.42, 0.98, 0.66)
const BG_PANEL := Color(0.042, 0.077, 0.106, 0.93)
const TEXT_COLOR := Color(0.90, 0.96, 0.98)
const MUTED_COLOR := Color(0.66, 0.77, 0.82)
const SCULPT_LABELS := ["[1] 磁弧墙", "[2] 磁坡", "[3] 细笔刷"]
const TOOL_START := Vector2(122.0, 96.0)
const TOOL_PILLAR := Vector2(122.0, 81.0)
const SMART_TITLES := ["点按放墙", "向上拖高正坡", "向下拖出反坡", "横向拖出磁弧墙"]
const SMART_HINTS := [
	"按 [~] 或 [0] 切到智能笔刷，瞄准前方砂地，轻点左键生成垂直磁墙。",
	"按住左键向上拖，看到正坡预览后松手成形。",
	"按住左键向下拖，直到预览显示「反坡接落」，再松手。",
	"按住左键向左或向右拖，调整磁弧墙的弯向和弯度，再松手。",
]
const SMART_INTENTS := [
	SmartSculpt.SmartIntent.VERTICAL_WALL,
	SmartSculpt.SmartIntent.LAUNCH_RAMP,
	SmartSculpt.SmartIntent.CATCH_RAMP,
	SmartSculpt.SmartIntent.ARC_WALL,
]

const LANE_X: float = -32.0
const SLOPE_K: float = 0.203
const JUMP_SPEED: float = 26.0
const RAMP_ANCHOR_XZ := Vector2(LANE_X, -48.0)
const RAMP_TARGET_HEIGHT: float = 3.2
const WALL_ANCHOR_XZ := Vector2(LANE_X, -104.0)
const WALL_TARGET_CURVE: float = 0.64
const EXIT_ORIGIN_XZ := Vector2(-20.82, -126.04)
const EXIT_DIR_XZ := Vector2(0.8015, -0.5979)
const FINISH_RING_ALONG: float = 24.0

var _stage: Stage = Stage.APPROACH_SLIDE
var _pause_open: bool = false
var _capture_before_pause: bool = true
var _prev_player_pos: Vector3 = Vector3.ZERO
var _saved_velocity: Vector3 = Vector3.ZERO
var _snapped: bool = false
var _smart_exercise := 0
var _tool_anchor := Vector3.ZERO

var _props_root: Node3D
var _ghost_root: Node3D
var _ghost_mesh_inst: MeshInstance3D
var _anchor_beacon: MeshInstance3D
var _ghost_mat: StandardMaterial3D
var _beacon_mat: StandardMaterial3D
var _collectibles: Array[Node3D] = []
var _finish_ring: Node3D = null

var _hud_layer: CanvasLayer
var _banner_panel: PanelContainer
var _banner_title: Label
var _banner_body: Label
var _speed_label: Label
var _state_label: Label
var _tools: Array[Label] = []
var _toolbar: PanelContainer
var _manual_tools: HBoxContainer
var _tool_hint: Label
var _crosshair: Label
var _complete_overlay: ColorRect

@onready var _sand_terrain: SandTerrain = $SandTerrain
@onready var _player: Player = $Player
@onready var _sound: SoundManager = $SoundManager
@onready var _pause_menu = $ScenePauseMenu


func _ready() -> void:
	_props_root = Node3D.new()
	_props_root.name = "TutorialProps"
	add_child(_props_root)

	_build_ghost_visuals()
	_build_hud()

	_player.set_sand_terrain(_sand_terrain)
	_player.set_sound_manager(_sound)
	_player.auto_slide = false
	_player.enable_fall_respawn = false
	_player.lift_enabled = false
	_player.allow_weapon_fire = false
	_player.ray_length = 80.0
	_player.sculpt_ramp_half_width = 2.8
	_player.sculpt_wall_height = 9.5
	_player.sculpt_wall_length = 36.0

	_player.sculpt_shape_changed.connect(_on_sculpt_shape_changed)
	_player.sculpt_snap_state_changed.connect(_on_sculpt_snap_state_changed)
	_player.sculpt_committed.connect(_on_sculpt_committed)
	_player.smart_sculpt_committed.connect(_on_smart_sculpt_committed)
	_player.reset_requested.connect(_restart_tutorial)

	_pause_menu.resume_requested.connect(func() -> void: _set_pause_open(false))
	_pause_menu.restart_requested.connect(_restart_tutorial)

	_restart_tutorial()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if key == KEY_ESCAPE:
			_set_pause_open(not _pause_open)
			get_viewport().set_input_as_handled()
			return
		if _pause_open:
			return
		if _stage == Stage.COMPLETE and key == KEY_SPACE:
			_go_to_endless()
			get_viewport().set_input_as_handled()
			return
		if key == KEY_R:
			_restart_tutorial()
			get_viewport().set_input_as_handled()
			return

	if _pause_open or event.is_echo():
		return
	if _stage == Stage.PAUSE_JUMP and event.is_action_pressed("jump"):
		_resume_lesson(Stage.RUN_JUMP, "腾空飞跃", "空中可微调方向，平稳落地！")
		_player.trigger_buffered_jump()
	else:
		_check_lesson_input()


func _physics_process(_delta: float) -> void:
	if _pause_open or _stage == Stage.COMPLETE:
		return

	_update_hud_telemetry()
	if _anchor_beacon.visible:
		var pulse: float = 1.0 + 0.14 * sin(Time.get_ticks_msec() * 0.008)
		_anchor_beacon.scale = Vector3(pulse, 1.0, pulse)

	var p: Vector3 = _player.global_position
	if p.y < -72.0:
		_restart_tutorial()
		return

	if _stage in [Stage.PAUSE_SLIDE, Stage.PAUSE_STEER, Stage.PAUSE_JUMP, Stage.PAUSE_SCULPT_RAMP, Stage.PAUSE_SCULPT_WALL]:
		_check_lesson_input()
		return

	if _stage in [Stage.HARDEN_PRACTICE, Stage.TETHER_PRACTICE, Stage.TETHER_RELEASE]:
		_check_equipment_practice()
		return

	_check_collectibles()
	if _stage == Stage.SMART_PRACTICE:
		return
	_sound.set_avalanche_loop(_sand_terrain.active_collapse_intensity)

	match _stage:
		Stage.APPROACH_SLIDE:
			if p.z <= 118.0:
				_pause_lesson(Stage.PAUSE_SLIDE, _player.velocity)
				_set_banner("1/8 · 滑铲加速", "按住 [Shift / Ctrl]，或按一下 [C] 切换滑铲", ACCENT_GOLD)
			elif _player.is_on_floor():
				# Coast to the first prompt even without movement input.
				_player.velocity = _downhill_velocity(7.0)
		Stage.RUN_SLIDE:
			if p.z <= 60.0:
				var speed: float = clampf(_horizontal_speed(), 23.5, 26.5)
				_pause_lesson(Stage.PAUSE_STEER, _downhill_velocity(speed))
				_set_banner("2/8 · 方向控制", "按 [A / W / D] 控制方向，沿金币弧线滑行", ACCENT_GOLD)
		Stage.RUN_STEER:
			if p.z <= 2.0:
				var jump_velocity: Vector3 = _downhill_velocity(JUMP_SPEED)
				jump_velocity.x = (LANE_X - p.x) * 0.6
				_pause_lesson(Stage.PAUSE_JUMP, jump_velocity)
				_set_banner("3/8 · 空格跳跃", "按 [Space] 起跳，飞跃前方红沙沟", ACCENT_GOLD)
		Stage.RUN_JUMP:
			if p.z <= -38.0:
				_enter_sculpt_ramp_lesson()
		Stage.FLY_CHASM:
			if p.z <= -92.0:
				_enter_sculpt_wall_lesson()
		Stage.RIDE_TURN:
			var exit_along: float = (Vector2(p.x, p.z) - EXIT_ORIGIN_XZ).dot(EXIT_DIR_XZ)
			if exit_along >= FINISH_RING_ALONG + 12.0:
				_enter_smart_practice()

	_prev_player_pos = p
	_check_lesson_input()


func _check_lesson_input() -> void:
	match _stage:
		Stage.PAUSE_SLIDE:
			if Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_CTRL) or _player.is_slide_toggled():
				_resume_lesson(Stage.RUN_SLIDE, "保持滑铲", "沿磁砂直线加速，吃光前方金币")
		Stage.PAUSE_STEER:
			if Input.is_action_pressed("move_left") or Input.is_action_pressed("move_right") or Input.is_action_pressed("move_forward"):
				_resume_lesson(Stage.RUN_STEER, "控制方向", "按 [A / W / D] 控制方向，回正对准前方槽道")
		Stage.PAUSE_JUMP:
			if Input.is_action_just_pressed("jump") or Input.is_action_pressed("jump"):
				_resume_lesson(Stage.RUN_JUMP, "腾空飞跃", "空中可微调方向，平稳落地！")
				_player.trigger_buffered_jump()


func _downhill_velocity(speed: float) -> Vector3:
	return Vector3(0.0, -speed * SLOPE_K, -speed)


func _horizontal_speed() -> float:
	return Vector2(_player.velocity.x, _player.velocity.z).length()


func _pause_lesson(stage: Stage, resume_velocity: Vector3) -> void:
	_stage = stage
	_saved_velocity = resume_velocity
	_apply_stage_gates()
	_player.set_movement_frozen(true)


func _resume_lesson(stage: Stage, title: String, body: String) -> void:
	_stage = stage
	_apply_stage_gates()
	_player.velocity = _saved_velocity
	_player.set_movement_frozen(false)
	_set_banner(title, body, ACCENT_CYAN)


func _apply_stage_gates() -> void:
	if _player == null:
		return
	var shapes: Array[int] = []
	match _stage:
		Stage.APPROACH_SLIDE, Stage.COMPLETE:
			_player.allow_slide_input = false
			_player.allow_steer_input = false
			_player.allow_brake_input = false
			_player.allow_jump_input = false
			_player.allow_vacuum_input = false
			_player.brush_enabled = false
		Stage.PAUSE_SLIDE, Stage.RUN_SLIDE:
			_player.allow_slide_input = true
			_player.allow_steer_input = false
			_player.allow_brake_input = false
			_player.allow_jump_input = false
			_player.allow_vacuum_input = false
			_player.brush_enabled = false
		Stage.PAUSE_STEER, Stage.RUN_STEER:
			_player.allow_slide_input = true
			_player.allow_steer_input = true
			_player.allow_brake_input = false
			_player.allow_jump_input = false
			_player.allow_vacuum_input = false
			_player.brush_enabled = false
		Stage.PAUSE_JUMP, Stage.RUN_JUMP, Stage.FLY_CHASM, Stage.RIDE_TURN:
			_player.allow_slide_input = true
			_player.allow_steer_input = true
			_player.allow_brake_input = false
			_player.allow_jump_input = true
			_player.allow_vacuum_input = false
			_player.brush_enabled = false
		Stage.SMART_PRACTICE, Stage.HARDEN_PRACTICE, Stage.TETHER_PRACTICE, Stage.TETHER_RELEASE:
			_player.allow_slide_input = false
			_player.allow_steer_input = false
			_player.allow_brake_input = false
			_player.allow_jump_input = false
			_player.allow_vacuum_input = false
			_player.brush_enabled = _stage == Stage.SMART_PRACTICE
			if _player.brush_enabled:
				shapes.append(Player.SculptShape.SMART)
		Stage.PAUSE_SCULPT_RAMP:
			_player.allow_slide_input = true
			_player.allow_steer_input = true
			_player.allow_brake_input = false
			_player.allow_jump_input = true
			_player.allow_vacuum_input = false
			_player.brush_enabled = true
			shapes = [Player.SculptShape.RAMP]
		Stage.PAUSE_SCULPT_WALL:
			_player.allow_slide_input = true
			_player.allow_steer_input = true
			_player.allow_brake_input = false
			_player.allow_jump_input = true
			_player.allow_vacuum_input = false
			_player.brush_enabled = true
			shapes = [Player.SculptShape.WALL]
	_player.kinetic_cannon_enabled = _stage in [Stage.HARDEN_PRACTICE, Stage.TETHER_PRACTICE, Stage.TETHER_RELEASE]
	_player.smart_brush_enabled = _stage == Stage.SMART_PRACTICE
	_player.allowed_sculpt_shapes = shapes
	_refresh_toolbar_visuals()


func _refresh_toolbar_visuals() -> void:
	if _player == null:
		return
	var shape: int = _player.sculpt_shape
	for i: int in range(_tools.size()):
		var active: bool = i == shape
		var allowed: bool = _player.is_sculpt_shape_allowed(i)
		var lbl: Label = _tools[i]
		var tile := lbl.get_parent() as Control
		lbl.add_theme_color_override("font_color", Color(0.05, 0.17, 0.21) if (active and allowed) else TEXT_COLOR)
		tile.add_theme_stylebox_override("panel", _style(ACCENT_CYAN if (active and allowed) else Color(0.14, 0.23, 0.28), 7, 4))
		tile.modulate = Color.WHITE if allowed else Color(1.0, 1.0, 1.0, 0.35)


func _restart_tutorial() -> void:
	_set_pause_open(false, false)
	_stage = Stage.APPROACH_SLIDE
	_saved_velocity = Vector3.ZERO
	_snapped = false
	_smart_exercise = 0
	_manual_tools.show()
	_tool_hint.text = "1–3 / 滚轮切换 · 左键塑形 · Shift/Ctrl 按住或 C 切换滑铲 · R 重来 · ESC 菜单"
	_complete_overlay.visible = false
	_hide_ghost()

	_sand_terrain.reset_world_origin_offset()
	_sand_terrain.set_terrain_preset(_sample_height, _sample_mag)
	_rebuild_props()

	var spawn := _surface_position(LANE_X, 124.0, 0.9)
	_toolbar.visible = false
	_player.clear_sculpt_snap_guide()
	_player.set_movement_frozen(false)
	_player.teleport_to(spawn, 0.0)
	_player.set_slide_toggled(false)
	_player.set_sculpt_shape(Player.SculptShape.FINE_BRUSH)
	_apply_stage_gates()
	_player.set_controls_paused(false)
	_player.set_mouse_captured(true)
	_player.velocity = Vector3(0.0, 0.0, -7.0)
	_prev_player_pos = _player.global_position
	_crosshair.visible = true

	_set_banner("准备下滑", "即将开始基础滑行教学", ACCENT_CYAN)


func _enter_sculpt_ramp_lesson() -> void:
	_pause_lesson(Stage.PAUSE_SCULPT_RAMP, _downhill_velocity(maxf(_horizontal_speed(), 25.0)))
	_toolbar.visible = true
	_snapped = false

	var anchor: Vector3 = _surface_position(RAMP_ANCHOR_XZ.x, RAMP_ANCHOR_XZ.y)
	_player.set_sculpt_snap_guide({
		"shape": Player.SculptShape.RAMP,
		"anchor": anchor,
		"forward": Vector3.FORWARD,
		"snap_radius": 15.0,
		"target_height": RAMP_TARGET_HEIGHT,
		"height_tol": 0.90,
		"require_snap": true,
	})
	_show_ramp_ghost(anchor, Vector3.FORWARD, RAMP_TARGET_HEIGHT)
	_refresh_lesson_banner()


func _enter_sculpt_wall_lesson() -> void:
	_pause_lesson(Stage.PAUSE_SCULPT_WALL, _downhill_velocity(maxf(_horizontal_speed(), 24.0)))
	_snapped = false

	var anchor: Vector3 = _surface_position(WALL_ANCHOR_XZ.x, WALL_ANCHOR_XZ.y)
	_player.set_sculpt_snap_guide({
		"shape": Player.SculptShape.WALL,
		"anchor": anchor,
		"forward": Vector3.FORWARD,
		"snap_radius": 16.0,
		"target_curve": WALL_TARGET_CURVE,
		"curve_tol": 0.30,
		"require_snap": true,
	})
	_show_wall_ghost(anchor, Vector3.FORWARD, WALL_TARGET_CURVE)
	_refresh_lesson_banner()


func _on_sculpt_shape_changed(_shape: int) -> void:
	_refresh_toolbar_visuals()
	if _stage == Stage.PAUSE_SCULPT_RAMP or _stage == Stage.PAUSE_SCULPT_WALL:
		_refresh_lesson_banner()


func _on_sculpt_snap_state_changed(snapped: bool) -> void:
	_snapped = snapped
	if _ghost_mat != null:
		var col: Color = ACCENT_GREEN if snapped else ACCENT_GOLD
		_ghost_mat.albedo_color = Color(col.r, col.g, col.b, 0.34)
		_ghost_mat.emission = col
	if _stage == Stage.PAUSE_SCULPT_RAMP or _stage == Stage.PAUSE_SCULPT_WALL:
		_refresh_lesson_banner()


func _on_sculpt_committed(shape: int, snapped: bool) -> void:
	match _stage:
		Stage.PAUSE_SCULPT_RAMP:
			if shape != Player.SculptShape.RAMP or not snapped:
				_set_banner("再试一次", "按 [2] 切磁坡，瞄准金圈拖动对齐虚影后松手", ACCENT_GOLD)
				return
			_sound.play_collect(6)
			_resume_lesson(Stage.FLY_CHASM, "飞跃深坑", "保持滑铲，冲上磁坡！")
		Stage.PAUSE_SCULPT_WALL:
			if shape != Player.SculptShape.WALL or not snapped:
				_set_banner("再试一次", "按 [1] 切磁弧墙，瞄准金圈右拖对齐虚影后松手", ACCENT_GOLD)
				return
			_sound.play_collect(8)
			_resume_lesson(Stage.RIDE_TURN, "贴壁过弯", "保持滑铲，贴墙甩过弯道穿过星环！")
		_:
			return
	_hide_ghost()
	_player.clear_sculpt_snap_guide()


func _refresh_lesson_banner() -> void:
	if _stage == Stage.PAUSE_SCULPT_RAMP:
		if _player.sculpt_shape != Player.SculptShape.RAMP:
			_set_banner("4/8 · 磁坡跳台", "按 [2] 切换磁坡", ACCENT_GOLD)
		elif _snapped:
			_set_banner("✓ 已对齐", "松开左键生成磁坡", ACCENT_GREEN)
		else:
			_set_banner("4/8 · 磁坡跳台", "瞄准金圈按住左键上下拖，对齐虚影", ACCENT_CYAN)
	elif _stage == Stage.PAUSE_SCULPT_WALL:
		if _player.sculpt_shape != Player.SculptShape.WALL:
			_set_banner("5/8 · 磁弧墙过弯", "按 [1] 切换磁弧墙", ACCENT_GOLD)
		elif _snapped:
			_set_banner("✓ 已对齐", "松开左键生成磁弧墙", ACCENT_GREEN)
		else:
			_set_banner("5/8 · 磁弧墙过弯", "瞄准金圈按住左键向右拖，对齐虚影", ACCENT_CYAN)


func _enter_smart_practice() -> void:
	_stage = Stage.SMART_PRACTICE
	_smart_exercise = 0
	_apply_stage_gates()
	_toolbar.show()
	_manual_tools.hide()
	_player.set_movement_frozen(true)
	_show_smart_exercise()


func _show_smart_exercise() -> void:
	# Space the stations apart so each gesture starts with fresh terrain.
	_player.teleport_to(_surface_position(22.0 + 25.0 * _smart_exercise, 96.0, 0.2), 0.0)
	if _smart_exercise == 0:
		_player._pitch = -0.25
		_player.head.rotation.x = -0.25
	_set_banner(_smart_exercise_title(), SMART_HINTS[_smart_exercise], ACCENT_CYAN)


func _smart_exercise_title() -> String:
	return "6/8 · 智能笔刷 %d/4 · %s" % [_smart_exercise + 1, SMART_TITLES[_smart_exercise]]


func _on_smart_sculpt_committed(intent: int, adjusted: bool) -> void:
	if _stage != Stage.SMART_PRACTICE:
		return
	if intent != SMART_INTENTS[_smart_exercise] or adjusted != (_smart_exercise > 0):
		_set_banner(_smart_exercise_title(), "再试一次。%s" % SMART_HINTS[_smart_exercise], ACCENT_GOLD)
		return
	_sound.play_collect(8)
	_smart_exercise += 1
	if _smart_exercise == SMART_INTENTS.size():
		_enter_equipment_practice()
	else:
		_show_smart_exercise()


func _enter_equipment_practice() -> void:
	_stage = Stage.HARDEN_PRACTICE
	_apply_stage_gates()
	_player.set_sculpt_shape(Player.SculptShape.FINE_BRUSH)
	_player.teleport_to(_surface_position(TOOL_START.x, TOOL_START.y, 0.12), 0.0)
	_tool_anchor = _surface_position(TOOL_PILLAR.x, TOOL_PILLAR.y)
	_sand_terrain.spawn_magnet_pillar(_tool_anchor, 4.0, 4.8)
	_tool_anchor = _surface_position(TOOL_PILLAR.x, TOOL_PILLAR.y)
	_anchor_beacon.position = _tool_anchor + Vector3.UP * 0.55
	_anchor_beacon.show()
	_tool_hint.text = "Q 钢化 / 解除钢化  ·  E 磁牵引  ·  R 重来  ·  Esc 菜单"
	_set_banner("7/8 · Q 钢化", "转向前方金圈标记的磁砂柱，瞄准柱身按 [Q]。钢化后能保持形状，再按一次可解除。", ACCENT_CYAN)


func _check_equipment_practice() -> void:
	if _stage == Stage.HARDEN_PRACTICE:
		if not _sand_terrain.is_hardened_magnet_cluster(_tool_anchor):
			return
		_stage = Stage.TETHER_PRACTICE
		_player.set_movement_frozen(false)
		_set_banner("8/8 · E 磁牵引", "继续瞄准磁砂柱，按住 [E] 拉向磁体并提速，松开即脱钩。", ACCENT_CYAN)
	elif _stage == Stage.TETHER_PRACTICE and _player.is_mag_tethering() and _horizontal_speed() >= 5.0:
		_stage = Stage.TETHER_RELEASE
		_set_banner("8/8 · E 磁牵引", "已经提速。松开 [E] 脱钩，保留向前的速度。", ACCENT_GREEN)
	elif _stage == Stage.TETHER_RELEASE and not Input.is_action_pressed("arena_magnetic"):
		_enter_complete()


func _enter_complete() -> void:
	_hide_ghost()
	_player.set_movement_frozen(true)
	_stage = Stage.COMPLETE
	_apply_stage_gates()
	_player.set_controls_paused(true)
	_player.set_mouse_captured(false)
	_sound.stop_loops()
	_sound.play_ring_boost()
	_crosshair.visible = false
	_complete_overlay.visible = true


func _go_to_endless() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/endless/EndlessDrift.tscn")


func _sample_height(x: float, z: float) -> float:
	var straight_drop: float = (minf(z, 130.0) - 10.0) * SLOPE_K
	var turn_blend: float = smoothstep(-96.0, -132.0, z)
	var right_drop: float = maxf(x - LANE_X, 0.0) * 0.19 * turn_blend
	var base_y: float = straight_drop - right_drop

	var lane_dist: float = absf(x - LANE_X)
	var dz_ditch: float = absf(z - (-12.0))
	base_y -= 2.4 * (1.0 - smoothstep(3.5, 7.5, dz_ditch)) * (1.0 - smoothstep(9.0, 15.0, lane_dist))
	var dz_chasm: float = absf(z - (-73.0))
	base_y -= 6.5 * (1.0 - smoothstep(5.5, 11.5, dz_chasm)) * (1.0 - smoothstep(10.0, 18.0, lane_dist))

	var dist_left: float = maxf(LANE_X - 26.0 - x, 0.0)
	var dist_back: float = maxf(-156.0 - z, 0.0)
	var practice := smoothstep(1.0, 12.0, x) * (1.0 - smoothstep(131.0, 147.0, x))
	practice *= smoothstep(48.0, 70.0, z) * (1.0 - smoothstep(103.0, 119.0, z))
	return lerpf(base_y + maxf(dist_left, dist_back) * 0.26, 16.0, practice)


func _sample_mag(x: float, z: float) -> bool:
	var lane_dist: float = absf(x - LANE_X)
	var on_slide: bool = lane_dist <= 7.0 and z >= 58.0 and z <= 130.0
	var on_steer: bool = x >= LANE_X - 6.0 and x <= LANE_X + 12.5 and z >= 2.0 and z <= 62.0
	var on_ramp_approach: bool = lane_dist <= 7.5 and z >= -61.5 and z <= -18.0
	var on_wall_approach: bool = lane_dist <= 8.0 and z >= -108.0 and z <= -82.0
	var rel_exit: Vector2 = Vector2(x, z) - EXIT_ORIGIN_XZ
	var exit_along: float = rel_exit.dot(EXIT_DIR_XZ)
	var exit_perp: float = absf(rel_exit.x * (-EXIT_DIR_XZ.y) + rel_exit.y * EXIT_DIR_XZ.x)
	var on_exit: bool = exit_along >= -4.0 and exit_along <= 95.0 and exit_perp <= 9.0
	return on_slide or on_steer or on_ramp_approach or on_wall_approach or on_exit


func _surface_position(x: float, z: float, height_offset: float = 0.0) -> Vector3:
	var pos := Vector3(x, 0.0, z)
	pos.y = _sand_terrain.get_height_at_world_pos(pos) + height_offset
	return pos


func _add_collectible(kind: int, pos: Vector3, yaw: float = 0.0) -> Node3D:
	var item := EndlessCollectibleScript.new()
	item.setup(kind, pos, yaw)
	_props_root.add_child(item)
	_collectibles.append(item)
	return item


func _rebuild_props() -> void:
	for child: Node in _props_root.get_children():
		_props_root.remove_child(child)
		child.queue_free()
	_collectibles.clear()

	for i: int in range(6):
		var z: float = lerpf(110.0, 68.0, float(i) / 5.0)
		_add_collectible(EndlessCollectibleScript.Kind.CRYSTAL, _surface_position(LANE_X, z, 1.15))

	for i: int in range(7):
		var t: float = float(i) / 6.0
		var z: float = lerpf(52.0, 10.0, t)
		var x: float = LANE_X + 6.5 * sin(t * PI)
		_add_collectible(EndlessCollectibleScript.Kind.CRYSTAL, _surface_position(x, z, 1.15))

	var takeoff: Vector3 = _surface_position(LANE_X, 2.0)
	var cfg = _player.movement_config
	var half_gravity: float = 0.5 * cfg.gravity * cfg.air_gravity_scale
	for t: float in [0.18, 0.34, 0.50, 0.66, 0.82]:
		var z: float = takeoff.z - JUMP_SPEED * t
		var y: float = takeoff.y + cfg.jump_velocity * t - half_gravity * t * t + 0.95
		_add_collectible(EndlessCollectibleScript.Kind.CRYSTAL, Vector3(takeoff.x, y, z))

	var monolith_pos: Vector3 = _surface_position(LANE_X - 15.0, -116.0, 4.5)
	var monolith := DesertMonolithScript.create(monolith_pos, Vector3(4.5, 11.0, 4.5), monolith_pos.x + monolith_pos.z)
	_props_root.add_child(monolith)
	var ring_xz: Vector2 = EXIT_ORIGIN_XZ + EXIT_DIR_XZ * FINISH_RING_ALONG
	var ring_yaw: float = atan2(-EXIT_DIR_XZ.x, -EXIT_DIR_XZ.y)
	_finish_ring = _add_collectible(EndlessCollectibleScript.Kind.SKY_RING, _surface_position(ring_xz.x, ring_xz.y, 3.2), ring_yaw)


func _check_collectibles() -> void:
	var curr_pos: Vector3 = _player.global_position + Vector3.UP * 0.9
	var prev_pos: Vector3 = _prev_player_pos + Vector3.UP * 0.9
	var remaining: Array[Node3D] = []
	for item: Node3D in _collectibles:
		if not is_instance_valid(item) or item.collected:
			continue
		if item.check_segment_pickup(prev_pos, curr_pos):
			if item == _finish_ring and _stage == Stage.RIDE_TURN:
				_enter_smart_practice()
				return
			_sound.play_collect(4)
			continue
		remaining.append(item)
	_collectibles = remaining


func _build_ghost_visuals() -> void:
	_ghost_root = Node3D.new()
	_ghost_root.name = "StandardAnswerGhost"
	add_child(_ghost_root)

	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.albedo_color = Color(ACCENT_GOLD.r, ACCENT_GOLD.g, ACCENT_GOLD.b, 0.32)
	_ghost_mat.emission_enabled = true
	_ghost_mat.emission = ACCENT_GOLD
	_ghost_mat.emission_energy_multiplier = 2.0
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_ghost_mesh_inst = MeshInstance3D.new()
	_ghost_mesh_inst.material_override = _ghost_mat
	_ghost_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost_mesh_inst.visible = false
	_ghost_root.add_child(_ghost_mesh_inst)

	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.albedo_color = Color(ACCENT_GOLD.r, ACCENT_GOLD.g, ACCENT_GOLD.b, 0.85)
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = ACCENT_GOLD
	_beacon_mat.emission_energy_multiplier = 3.2
	_beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var torus := TorusMesh.new()
	torus.inner_radius = 1.9
	torus.outer_radius = 2.35
	_anchor_beacon = MeshInstance3D.new()
	_anchor_beacon.mesh = torus
	_anchor_beacon.material_override = _beacon_mat
	_anchor_beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_anchor_beacon.visible = false
	_ghost_root.add_child(_anchor_beacon)


func _show_ramp_ghost(anchor: Vector3, forward: Vector3, rise: float) -> void:
	var span: float = Player.SCULPT_RAMP_LENGTH
	var hw: float = _player.sculpt_ramp_half_width
	var right: Vector3 = forward.cross(Vector3.UP).normalized()
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var steps: int = 12
	var crest_start: float = maxf(span - 0.35, span * 0.86)
	for i: int in range(steps + 1):
		var distance: float = span * float(i) / float(steps)
		var rise_fraction: float = pow(minf(distance / crest_start, 1.0), 1.35)
		var center: Vector3 = anchor + forward * distance + Vector3.UP * (rise_fraction * rise + 0.15)
		mesh.surface_add_vertex(center - right * hw)
		mesh.surface_add_vertex(center + right * hw)
	mesh.surface_end()
	_ghost_mesh_inst.mesh = mesh
	_ghost_mesh_inst.visible = true
	_anchor_beacon.position = anchor + Vector3.UP * 0.35
	_anchor_beacon.visible = true


func _show_wall_ghost(anchor: Vector3, forward: Vector3, curve: float) -> void:
	var pts: PackedVector3Array = Player.build_heading_wall_arc(anchor, forward, curve, _player.sculpt_wall_length, _player.sculpt_wall_height, _sand_terrain, 1.05)
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i: int in range(pts.size()):
		var t: float = float(i) / float(pts.size() - 1)
		var end_env: float = smoothstep(0.0, 0.20, t) * (1.0 - smoothstep(0.80, 1.0, t))
		var h: float = _player.sculpt_wall_height * lerpf(0.24, 1.0, end_env)
		var p: Vector3 = pts[i]
		mesh.surface_add_vertex(p + Vector3.UP * 0.15)
		mesh.surface_add_vertex(p + Vector3.UP * (h + 0.15))
	mesh.surface_end()
	_ghost_mesh_inst.mesh = mesh
	_ghost_mesh_inst.visible = true
	_anchor_beacon.position = anchor + Vector3.UP * 0.35
	_anchor_beacon.visible = true


func _hide_ghost() -> void:
	if _ghost_mesh_inst != null:
		_ghost_mesh_inst.visible = false
	if _anchor_beacon != null:
		_anchor_beacon.visible = false


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 10
	add_child(_hud_layer)

	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud_layer.add_child(root)

	# Top-left speed pill
	var sp_panel := PanelContainer.new()
	sp_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sp_panel.position = Vector2(18.0, 18.0)
	sp_panel.custom_minimum_size.x = 200.0
	sp_panel.add_theme_stylebox_override("panel", _style(BG_PANEL, 12, 8))
	root.add_child(sp_panel)
	var sp_row := HBoxContainer.new()
	sp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sp_panel.add_child(sp_row)
	_speed_label = _label(sp_row, "0.0 m/s", 26, ACCENT_CYAN)
	_speed_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_state_label = _label(sp_row, "RUN", 14, MUTED_COLOR)

	# Top-center tutorial instruction banner
	_banner_panel = PanelContainer.new()
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner_panel.offset_left = -310.0
	_banner_panel.offset_right = 310.0
	_banner_panel.offset_top = 18.0
	_banner_panel.add_theme_stylebox_override("panel", _style(BG_PANEL, 14, 10))
	root.add_child(_banner_panel)
	var bv := VBoxContainer.new()
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bv.add_theme_constant_override("separation", 4)
	_banner_panel.add_child(bv)
	_banner_title = _label(bv, "新手教学", 20, ACCENT_CYAN)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_body = _label(bv, "", 16, TEXT_COLOR)
	_banner_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# Crosshair
	_crosshair = _label(root, "+", 20, Color(0.87, 0.97, 1.0, 0.85))
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)

	# Bottom tool bar
	_toolbar = PanelContainer.new()
	_toolbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toolbar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_toolbar.offset_left = 18.0
	_toolbar.offset_right = -18.0
	_toolbar.offset_bottom = -18.0
	_toolbar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toolbar.add_theme_stylebox_override("panel", _style(BG_PANEL, 11, 8))
	root.add_child(_toolbar)
	var b_vbox := VBoxContainer.new()
	b_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b_vbox.add_theme_constant_override("separation", 5)
	_toolbar.add_child(b_vbox)
	_manual_tools = HBoxContainer.new()
	_manual_tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_manual_tools.alignment = BoxContainer.ALIGNMENT_CENTER
	_manual_tools.add_theme_constant_override("separation", 8)
	b_vbox.add_child(_manual_tools)
	for t_lbl: String in SCULPT_LABELS:
		var tile := PanelContainer.new()
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_manual_tools.add_child(tile)
		_tools.append(_label(tile, t_lbl, 17, TEXT_COLOR))
	_tool_hint = _label(b_vbox, "", 14, MUTED_COLOR)
	_tool_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Completion overlay
	_complete_overlay = ColorRect.new()
	_complete_overlay.color = Color(0.02, 0.04, 0.06, 0.72)
	_complete_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_complete_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_complete_overlay.visible = false
	root.add_child(_complete_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_complete_overlay.add_child(center)
	var c_panel := PanelContainer.new()
	c_panel.custom_minimum_size = Vector2(400.0, 0.0)
	c_panel.add_theme_stylebox_override("panel", _style(BG_PANEL, 24, 10))
	center.add_child(c_panel)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 12)
	c_panel.add_child(cv)
	var ct := _label(cv, "教学完成", 30, ACCENT_GREEN)
	ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var cb := _label(cv, "你已完成移动、塑形、钢化和磁牵引练习。", 16, TEXT_COLOR)
	cb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var go_btn := Button.new()
	go_btn.text = "进入沙海驰骋 (Space)"
	go_btn.custom_minimum_size.y = 42.0
	go_btn.pressed.connect(_go_to_endless)
	cv.add_child(go_btn)
	var replay_btn := Button.new()
	replay_btn.text = "重玩教学 (R)"
	replay_btn.custom_minimum_size.y = 38.0
	replay_btn.pressed.connect(_restart_tutorial)
	cv.add_child(replay_btn)


func _set_banner(title: String, body: String, accent: Color) -> void:
	_banner_title.text = title
	_banner_title.add_theme_color_override("font_color", accent)
	_banner_body.text = body
	var st := _style(BG_PANEL, 14, 10)
	st.border_color = Color(accent.r, accent.g, accent.b, 0.55)
	st.set_border_width_all(2)
	_banner_panel.add_theme_stylebox_override("panel", st)


func _update_hud_telemetry() -> void:
	if _player == null:
		return
	if _stage == Stage.SMART_PRACTICE:
		var smart := _player.get_smart_brush_hud_state()
		var status: String = smart.label if smart.active else "按 [~] 或 [0] 选择智能笔刷"
		_tool_hint.text = "%s  ·  R 重来  ·  ESC 菜单" % status
	var data: Dictionary = _player.get_movement_telemetry()
	_speed_label.text = "%.1f m/s" % float(data.get("speed_3d", 0.0))
	var st_text: String = "SLIDE" if data.get("is_sliding", false) else ("RUN" if data.get("on_floor", false) else "AIR")
	if data.get("on_mag_curve", false):
		st_text = "MAG CURVE"
	elif not data.get("on_floor", false) and str(data.get("air_origin_kind", "")) == "launch":
		st_text = "LAUNCH"
	_state_label.text = st_text


func _set_pause_open(open: bool, restore_mouse: bool = true) -> void:
	if open == _pause_open:
		return
	if open:
		_capture_before_pause = DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED
	_pause_open = open
	_pause_menu.set_open(open)
	get_tree().paused = open
	if _stage != Stage.COMPLETE:
		_player.set_controls_paused(open)
		_crosshair.visible = not open
		if open:
			_player.set_mouse_captured(false)
		elif restore_mouse:
			_player.set_mouse_captured(_capture_before_pause)


func _label(parent: Control, text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _style(bg: Color, pad: int, rad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(rad)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s
