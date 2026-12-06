extends Node3D

const EndlessCollectibleScript = preload("res://scripts/endless/EndlessCollectible.gd")
const ScenePauseMenuScript = preload("res://scripts/ui/ScenePauseMenu.gd")

enum Stage {
	APPROACH_CHASM,
	PAUSE_SCULPT_RAMP,
	FLY_CHASM,
	PAUSE_SCULPT_WALL,
	RIDE_TURN,
	COMPLETE,
}

const ACCENT_CYAN := Color(0.45, 0.93, 1.0)
const ACCENT_GOLD := Color(1.0, 0.86, 0.36)
const ACCENT_GREEN := Color(0.42, 0.98, 0.66)
const BG_PANEL := Color(0.042, 0.077, 0.106, 0.93)
const TEXT_COLOR := Color(0.90, 0.96, 0.98)
const MUTED_COLOR := Color(0.66, 0.77, 0.82)
const SCULPT_LABELS := ["[1] 磁弧墙", "[2] 磁坡", "[3] 细笔刷"]

const LANE_X: float = -24.0
const RAMP_ANCHOR_XZ := Vector2(LANE_X, 15.0)
const RAMP_TARGET_HEIGHT: float = 3.0
const WALL_ANCHOR_XZ := Vector2(LANE_X - 2.2, -31.0)
const WALL_TARGET_CURVE: float = 0.64 # ~70 deg right bend

var _stage: int = Stage.APPROACH_CHASM
var _pause_open: bool = false
var _capture_before_pause: bool = true
var _prev_player_pos: Vector3 = Vector3.ZERO
var _saved_velocity: Vector3 = Vector3.ZERO
var _snapped: bool = false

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
	_player.ray_length = 80.0
	_player.sculpt_ramp_half_width = 2.8
	_player.sculpt_wall_height = 9.5
	_player.sculpt_wall_length = 36.0

	_player.sculpt_shape_changed.connect(_on_sculpt_shape_changed)
	_player.sculpt_snap_state_changed.connect(_on_sculpt_snap_state_changed)
	_player.sculpt_committed.connect(_on_sculpt_committed)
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
		if _stage == Stage.COMPLETE and key == KEY_SPACE:
			_go_to_endless()
			get_viewport().set_input_as_handled()
			return
		if not _pause_open and key == KEY_R:
			_restart_tutorial()
			get_viewport().set_input_as_handled()
			return


func _physics_process(delta: float) -> void:
	if _pause_open:
		return

	_update_hud_telemetry()
	if _anchor_beacon != null and _anchor_beacon.visible:
		var pulse: float = 1.0 + 0.14 * sin(Time.get_ticks_msec() * 0.008)
		_anchor_beacon.scale = Vector3(pulse, 1.0, pulse)

	if _stage == Stage.COMPLETE:
		return

	if _stage == Stage.PAUSE_SCULPT_RAMP or _stage == Stage.PAUSE_SCULPT_WALL:
		return

	_check_collectibles()
	_sound.set_avalanche_loop(_sand_terrain.active_collapse_intensity)

	var p: Vector3 = _player.global_position
	if _stage == Stage.APPROACH_CHASM and p.z <= 24.5:
		_enter_sculpt_ramp_lesson()
	elif _stage == Stage.FLY_CHASM and p.z <= -21.5:
		_enter_sculpt_wall_lesson()
	elif _stage == Stage.RIDE_TURN and p.x >= 24.0:
		_enter_complete()

	if p.y < -28.0:
		_restart_tutorial()
		return

	_prev_player_pos = p


func _restart_tutorial() -> void:
	_set_pause_open(false, false)
	_stage = Stage.APPROACH_CHASM
	_snapped = false
	_complete_overlay.visible = false
	_hide_ghost()

	_sand_terrain.reset_world_origin_offset()
	_sand_terrain.set_terrain_preset(_sample_height, _sample_mag)
	_rebuild_props()

	var spawn := Vector3(LANE_X, 0.0, 56.0)
	spawn.y = _sand_terrain.get_height_at_world_pos(spawn) + 0.9
	_player.clear_sculpt_snap_guide()
	_player.set_movement_frozen(false)
	_player.teleport_to(spawn, 0.0)
	_player.set_sculpt_shape(Player.SculptShape.FINE_BRUSH)
	_player.set_controls_paused(false)
	_player.set_mouse_captured(true)
	_player.velocity = Vector3(0.0, 0.0, -9.0)
	_prev_player_pos = _player.global_position
	_crosshair.visible = true

	_set_banner(
		"新手教学 · 磁塑驰行",
		"按住 [Shift / C] 沿磁化铁砂加速下滑！即将进入「磁坡」与「磁弧墙」实战教学。",
		ACCENT_CYAN
	)


func _enter_sculpt_ramp_lesson() -> void:
	_stage = Stage.PAUSE_SCULPT_RAMP
	_snapped = false
	_saved_velocity = _player.velocity
	if Vector2(_saved_velocity.x, _saved_velocity.z).length() < 19.0:
		_saved_velocity = Vector3(0.0, 0.0, -21.0)
	_player.set_movement_frozen(true)

	var anchor_y: float = _sand_terrain.get_height_at_world_pos(Vector3(RAMP_ANCHOR_XZ.x, 0.0, RAMP_ANCHOR_XZ.y))
	var anchor := Vector3(RAMP_ANCHOR_XZ.x, anchor_y, RAMP_ANCHOR_XZ.y)
	_player.set_sculpt_snap_guide({
		"shape": Player.SculptShape.RAMP,
		"anchor": anchor,
		"forward": Vector3(0.0, 0.0, -1.0),
		"snap_radius": 14.0,
		"target_height": RAMP_TARGET_HEIGHT,
		"height_tol": 0.85,
	})
	_show_ramp_ghost(anchor, Vector3(0.0, 0.0, -1.0), RAMP_TARGET_HEIGHT)
	_refresh_lesson_banner()


func _enter_sculpt_wall_lesson() -> void:
	_stage = Stage.PAUSE_SCULPT_WALL
	_snapped = false
	_saved_velocity = _player.velocity
	if Vector2(_saved_velocity.x, _saved_velocity.z).length() < 21.0:
		_saved_velocity = Vector3(0.0, 0.0, -23.0)
	_player.set_movement_frozen(true)

	var anchor_y: float = _sand_terrain.get_height_at_world_pos(Vector3(WALL_ANCHOR_XZ.x, 0.0, WALL_ANCHOR_XZ.y))
	var anchor := Vector3(WALL_ANCHOR_XZ.x, anchor_y, WALL_ANCHOR_XZ.y)
	_player.set_sculpt_snap_guide({
		"shape": Player.SculptShape.WALL,
		"anchor": anchor,
		"forward": Vector3(0.0, 0.0, -1.0),
		"snap_radius": 16.0,
		"target_curve": WALL_TARGET_CURVE,
		"curve_tol": 0.30,
	})
	_show_wall_ghost(anchor, Vector3(0.0, 0.0, -1.0), WALL_TARGET_CURVE)
	_refresh_lesson_banner()


func _on_sculpt_shape_changed(shape: int) -> void:
	for i: int in range(_tools.size()):
		var active: bool = i == shape
		var lbl: Label = _tools[i]
		lbl.add_theme_color_override("font_color", Color(0.05, 0.17, 0.21) if active else TEXT_COLOR)
		lbl.get_parent().add_theme_stylebox_override("panel", _style(ACCENT_CYAN if active else Color(0.14, 0.23, 0.28), 7, 4))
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
	if _stage == Stage.PAUSE_SCULPT_RAMP:
		if shape == Player.SculptShape.RAMP and snapped:
			_sound.play_collect(6)
			_hide_ghost()
			_player.clear_sculpt_snap_guide()
			_player.velocity = _saved_velocity
			_player.set_movement_frozen(false)
			_stage = Stage.FLY_CHASM
			_set_banner(
				"完美生成磁坡！",
				"按住 [Shift / C] 冲上磁坡，直接飞越前方深坑！",
				ACCENT_GREEN
			)
		else:
			_set_banner(
				"【教学 1/2 · 磁坡飞跃】再试一次",
				"请先按 [2] 切到「磁坡」，瞄准金色发光圆环按住左键，上下拖动吸附到金色虚影再松手！",
				ACCENT_GOLD
			)
	elif _stage == Stage.PAUSE_SCULPT_WALL:
		if shape == Player.SculptShape.WALL and snapped:
			_sound.play_collect(8)
			_hide_ghost()
			_player.clear_sculpt_snap_guide()
			_player.velocity = _saved_velocity
			_player.set_movement_frozen(false)
			_stage = Stage.RIDE_TURN
			_set_banner(
				"完美生成磁弧墙！",
				"按住 [Shift / C] 扎上左侧弧墙，贴壁甩过右侧超级大弯并穿过终点星环！",
				ACCENT_GREEN
			)
		else:
			_set_banner(
				"【教学 2/2 · 磁弧墙过弯】再试一次",
				"请先按 [1] 切到「磁弧墙」，瞄准金色发光圆环按住左键，向右拖动弯曲吸附到金色虚影再松手！",
				ACCENT_GOLD
			)


func _refresh_lesson_banner() -> void:
	if _stage == Stage.PAUSE_SCULPT_RAMP:
		if _player.sculpt_shape != Player.SculptShape.RAMP:
			_set_banner(
				"【教学 1/2 · 磁坡飞跃】已暂停",
				"前方是宽阔的红沙深坑！请先按 [2] 或滚轮切换到「磁坡」。",
				ACCENT_GOLD
			)
		elif _snapped:
			_set_banner(
				"✓ 已吸附标准答案！",
				"松开鼠标左键生成「磁坡」，继续滑行飞跃深坑！",
				ACCENT_GREEN
			)
		else:
			_set_banner(
				"【教学 1/2 · 磁坡飞跃】绘制低平磁坡",
				"瞄准前方金色圆环，按住左键「向下拖动」调低坡度对齐虚影（靠近自动吸附），松手成型！",
				ACCENT_CYAN
			)
	elif _stage == Stage.PAUSE_SCULPT_WALL:
		if _player.sculpt_shape != Player.SculptShape.WALL:
			_set_banner(
				"【教学 2/2 · 磁弧墙过弯】已暂停",
				"前方是 70° 超级右转大弯！请先按 [1] 或滚轮切换到「磁弧墙」。",
				ACCENT_GOLD
			)
		elif _snapped:
			_set_banner(
				"✓ 已吸附标准答案！",
				"松开鼠标左键生成「磁弧墙」，贴壁高速甩过超级大弯！",
				ACCENT_GREEN
			)
		else:
			_set_banner(
				"【教学 2/2 · 磁弧墙过弯】绘制磁弧墙",
				"瞄准弯前金色圆环，按住左键向右拖动弯曲对齐虚影（靠近会自动吸附），松手成型！",
				ACCENT_CYAN
			)


func _enter_complete() -> void:
	_stage = Stage.COMPLETE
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
	# Smooth downhill valley: starts along -Z at x = LANE_X, then sweeps 75 deg right toward +X after z = -34.
	var base_y: float = 0.0
	if z >= -34.0:
		base_y = (z - 10.0) * 0.21
	else:
		# Continue sloping downhill as the track sweeps toward +X!
		var bend_progress: float = maxf(x - LANE_X, 0.0)
		base_y = (-34.0 - 10.0) * 0.21 - bend_progress * 0.20

	# Lesson 1: Wide red-sand chasm across the runway at z in [-10, +4] (walls < 28 deg talus).
	var dz_pit: float = absf(z - (-3.0))
	var pit_z: float = 1.0 - smoothstep(4.5, 13.5, dz_pit)
	var pit_x: float = 1.0 - smoothstep(10.0, 20.0, absf(x - LANE_X))
	base_y -= 5.8 * pit_z * pit_x

	# Gentle framing canyon walls far outside the playable track (strictly below 32 deg talus).
	var dist_left: float = maxf((LANE_X - 18.0) - x, 0.0)
	var dist_back: float = maxf((-52.0) - z, 0.0)
	var wall_t: float = maxf(dist_left, dist_back)
	if wall_t > 0.0:
		base_y += wall_t * 0.30
	return base_y


func _sample_mag(x: float, z: float) -> bool:
	# Starter runway & post-chasm runway along x = LANE_X
	var on_entry: bool = absf(x - LANE_X) <= 6.5 and z >= 14.0 and z <= 60.0
	var on_landing: bool = absf(x - LANE_X) <= 7.0 and z >= -32.0 and z <= -10.0
	# Rightward exit highway after the 70 deg grand turn (x > -8, z around -38)
	var on_exit: bool = x >= -6.0 and x <= 58.0 and absf(z - (-39.0)) <= 7.0
	return on_entry or on_landing or on_exit


func _rebuild_props() -> void:
	for child: Node in _props_root.get_children():
		child.queue_free()
	_collectibles.clear()
	_finish_ring = null

	# Lesson 1: Exact parabolic trajectory for RAMP_TARGET_HEIGHT = 3.0m (span ~11.8m, crest at z = +3.2m, y = 4.05m,
	# launch v0 ~ 19.5 m/s at 21.8 deg -> vz = -18.1 m/s, vy = +7.24 m/s, g_air = 24.0 m/s^2).
	var z_crest: float = 3.23
	var y_crest: float = 4.05
	for i: int in range(5):
		var cz: float = lerpf(1.0, -13.0, float(i) / 4.0)
		var flight_t: float = maxf((z_crest - cz) / 18.1, 0.0)
		var cy: float = y_crest + 7.24 * flight_t - 12.0 * flight_t * flight_t + 0.9
		var c = EndlessCollectibleScript.new()
		c.setup(EndlessCollectibleScript.Kind.CRYSTAL, Vector3(LANE_X, cy, cz), 0.0)
		_props_root.add_child(c)
		_collectibles.append(c)

	# Lesson 2: Outer-left corner beacon placed well outside the sculpted curve wall (zero overlap!).
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.16, 0.17, 0.20, 1.0)
	pillar_mat.roughness = 0.8
	for pt: Vector2 in [Vector2(LANE_X - 13.5, -43.0)]:
		var body := StaticBody3D.new()
		var py: float = _sand_terrain.get_height_at_world_pos(Vector3(pt.x, 0.0, pt.y))
		body.position = Vector3(pt.x, py + 4.5, pt.y)
		var mesh_inst := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(4.2, 10.0, 4.2)
		mesh_inst.mesh = box
		mesh_inst.material_override = pillar_mat
		body.add_child(mesh_inst)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = box.size
		col.shape = shape
		body.add_child(col)
		_props_root.add_child(body)

	# Lesson 2: Crystals curving right along the sculpted wall-ride arc
	var wall_pts: PackedVector3Array = _compute_wall_arc(
		Vector3(WALL_ANCHOR_XZ.x, 0.0, WALL_ANCHOR_XZ.y),
		Vector3(0.0, 0.0, -1.0),
		WALL_TARGET_CURVE,
		34.0
	)
	for i: int in range(2, wall_pts.size() - 2, 2):
		var wp: Vector3 = wall_pts[i]
		# Offset slightly inward (right of wall) and up along the riding face
		var right_inward := Vector3(1.8, 0.0, 1.2)
		var pos := Vector3(wp.x + right_inward.x, _sand_terrain.get_height_at_world_pos(wp) + 3.6, wp.z + right_inward.z)
		var c = EndlessCollectibleScript.new()
		c.setup(EndlessCollectibleScript.Kind.CRYSTAL, pos, 0.0)
		_props_root.add_child(c)
		_collectibles.append(c)

	# Finish Sky Ring on the rightward exit highway (rotated 90 deg to face +X travel!)
	var ring_pos := Vector3(18.0, _sand_terrain.get_height_at_world_pos(Vector3(18.0, 0.0, -39.0)) + 3.8, -39.0)
	var ring = EndlessCollectibleScript.new()
	ring.setup(EndlessCollectibleScript.Kind.SKY_RING, ring_pos, -PI * 0.5)
	_props_root.add_child(ring)
	_collectibles.append(ring)
	_finish_ring = ring


func _check_collectibles() -> void:
	var curr_pos: Vector3 = _player.global_position + Vector3.UP * 0.9
	var prev_pos: Vector3 = _prev_player_pos + Vector3.UP * 0.9
	var remaining: Array[Node3D] = []
	for item: Node3D in _collectibles:
		if not is_instance_valid(item) or item.collected:
			continue
		if item.check_segment_pickup(prev_pos, curr_pos):
			if item == _finish_ring:
				_enter_complete()
				return
			_sound.play_collect(4)
			_player.add_speed_boost(0.8, -_player.global_basis.z)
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
	var height_t: float = clampf((rise - 2.2) / (9.5 - 2.2), 0.0, 1.0)
	var span: float = lerpf(11.0, 18.0, height_t)
	var hw: float = _player.sculpt_ramp_half_width
	var right: Vector3 = forward.cross(Vector3.UP).normalized()
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var steps: int = 12
	for i: int in range(steps + 1):
		var u: float = float(i) / float(steps)
		var y_off: float = pow(u, 1.35) * rise
		var center: Vector3 = anchor + forward * (u * span) + Vector3.UP * (y_off + 0.15)
		mesh.surface_add_vertex(center - right * hw)
		mesh.surface_add_vertex(center + right * hw)
	mesh.surface_end()
	_ghost_mesh_inst.mesh = mesh
	_ghost_mesh_inst.visible = true
	_anchor_beacon.position = anchor + Vector3.UP * 0.35
	_anchor_beacon.visible = true


func _show_wall_ghost(anchor: Vector3, forward: Vector3, curve: float) -> void:
	var pts: PackedVector3Array = _compute_wall_arc(anchor, forward, curve, _player.sculpt_wall_length)
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i: int in range(pts.size()):
		var t: float = float(i) / float(pts.size() - 1)
		var end_env: float = smoothstep(0.0, 0.20, t) * (1.0 - smoothstep(0.80, 1.0, t))
		var h: float = _player.sculpt_wall_height * lerpf(0.24, 1.0, end_env)
		var p: Vector3 = pts[i]
		p.y = _sand_terrain.get_height_at_world_pos(p)
		mesh.surface_add_vertex(p + Vector3.UP * 0.15)
		mesh.surface_add_vertex(p + Vector3.UP * (h + 0.15))
	mesh.surface_end()
	_ghost_mesh_inst.mesh = mesh
	_ghost_mesh_inst.visible = true
	_anchor_beacon.position = anchor + Vector3.UP * 0.35
	_anchor_beacon.visible = true


func _compute_wall_arc(anchor: Vector3, forward: Vector3, curve: float, total_len: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var steps: int = 18
	var step_len: float = total_len / float(steps)
	var total_turn: float = curve * deg_to_rad(110.0)
	var cursor: Vector3 = anchor
	pts.append(cursor)
	for i: int in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var dir: Vector3 = forward.rotated(Vector3.UP, -total_turn * t)
		cursor = cursor + dir * step_len
		pts.append(cursor)
	return pts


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
	var b_panel := PanelContainer.new()
	b_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	b_panel.offset_left = 18.0
	b_panel.offset_right = -18.0
	b_panel.offset_bottom = -18.0
	b_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	b_panel.add_theme_stylebox_override("panel", _style(BG_PANEL, 11, 8))
	root.add_child(b_panel)
	var b_vbox := VBoxContainer.new()
	b_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b_vbox.add_theme_constant_override("separation", 5)
	b_panel.add_child(b_vbox)
	var tools := HBoxContainer.new()
	tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tools.alignment = BoxContainer.ALIGNMENT_CENTER
	tools.add_theme_constant_override("separation", 8)
	b_vbox.add_child(tools)
	for t_lbl: String in SCULPT_LABELS:
		var tile := PanelContainer.new()
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tools.add_child(tile)
		_tools.append(_label(tile, t_lbl, 17, TEXT_COLOR))
	var hint := _label(b_vbox, "1-3 / 滚轮切换模块 · LMB 对齐虚影塑形 · Shift/C 滑行 · R 重玩教学 · ESC 切换场景", 14, MUTED_COLOR)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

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
	var ct := _label(cv, "教学通关！", 30, ACCENT_GREEN)
	ct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var cb := _label(cv, "你已掌握「磁坡飞跃」与「磁弧墙过弯」两大核心技巧！", 16, TEXT_COLOR)
	cb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var go_btn := Button.new()
	go_btn.text = "进入正式模式 · 沙海驰行 (Space)"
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
