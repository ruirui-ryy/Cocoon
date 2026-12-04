extends Node3D

enum Lesson { MOVEMENT, BRUSH, TERRAIN, LIFT, EXPLORE, ARROWS, HALFPIPE, SPHERE, FOUNDRY, DRAWBRIDGE }

const EXPLORE_SCENE: String = "res://scenes/tutorial/05_Explore.tscn"
const NEXT_SCENES: Array[String] = [
	"res://scenes/tutorial/02_Brush.tscn",
	"res://scenes/tutorial/03_Terrain.tscn",
	"res://scenes/tutorial/04_Lift.tscn",
	EXPLORE_SCENE,
	EXPLORE_SCENE,
	EXPLORE_SCENE,
	EXPLORE_SCENE,
	EXPLORE_SCENE,
	EXPLORE_SCENE,
	EXPLORE_SCENE,
]
const TITLES: Array[String] = [
	"移动",
	"磁化笔刷",
	"地形改造",
	"磁力塑形",
	"自由探索",
	"暗箭长廊",
	"极速碗池",
	"铁球压板",
	"余砂铸坊",
	"回砂船坞",
]
const LOOK_CONTROLS: String = "WASD  移动   ·   鼠标  转动视角"
const MOVE_CONTROLS: String = "\n空格  跳跃   ·   Shift / C / Ctrl  滑铲"
const BRUSH_CONTROLS: String = "\n滚轮  切换 磁墙 / 磁坡 / 细笔刷\n按住左键  塑形抬砂   ·   右键  消磁/挖槽"
const LIFT_CONTROLS: String = "\n按住 E + 鼠标上下拖  拔高 / 压扁铁砂"
const CONTROLS: Array[String] = [
	LOOK_CONTROLS + MOVE_CONTROLS,
	LOOK_CONTROLS + BRUSH_CONTROLS,
	LOOK_CONTROLS + MOVE_CONTROLS + BRUSH_CONTROLS,
	LOOK_CONTROLS + LIFT_CONTROLS,
	LOOK_CONTROLS + BRUSH_CONTROLS,
	LOOK_CONTROLS + MOVE_CONTROLS + BRUSH_CONTROLS + LIFT_CONTROLS,
	LOOK_CONTROLS + MOVE_CONTROLS + BRUSH_CONTROLS + LIFT_CONTROLS,
	LOOK_CONTROLS + MOVE_CONTROLS + BRUSH_CONTROLS + LIFT_CONTROLS,
	LOOK_CONTROLS + "\n右键  释放铁砂   ·   滚轮  调整释放范围",
	LOOK_CONTROLS + BRUSH_CONTROLS + "\n空格  跳上检修台",
]
const WALL_HINT: String = "（如果站在上面拔高的话。。。）"
const PIT_EXIT_Z: float = 3.5
const RAMP_CENTER: Vector3 = Vector3(0, 0, -7.5)
const RAMP_HEIGHT: float = 3.6
const LAUNCH_SPEED: float = 11.3
const LANDING_Z: float = -26.75

@export var lesson: Lesson = Lesson.MOVEMENT

var _step: int = 0
var _scheduled: bool = false
var _practice_spot: Vector3 = Vector3.ZERO
var _pit_has_fill: bool = false
var _slid_on_ramp: bool = false
var _fast_jump: bool = false
var _speed: float = 0.0
var _sliding: bool = false
var _sphere_plate_pressed: bool = false

@onready var sand: SandTerrain = $SandTerrain
@onready var player: Player = $Player
@onready var hud = $TutorialHUD
@onready var sound: SoundManager = $SoundManager


func _ready() -> void:
	player.set_sand_terrain(sand)
	player.set_sound_manager(sound)
	player.brush_enabled = lesson != Lesson.MOVEMENT
	player.lift_enabled = lesson >= Lesson.LIFT
	player.reset_requested.connect(_restart)
	player.speed_changed.connect(_on_speed_changed)
	player.brush_radius_changed.connect(_on_brush_changed)
	player.jumped.connect(_on_jump)
	player.sand_raised.connect(_on_sand_raised)
	player.sand_demagnetized.connect(_on_sand_demagnetized)
	player.sand_lifted.connect(_on_sand_lifted)
	if lesson != Lesson.BRUSH:
		var mag_thresh: float = 0.08 if (lesson == Lesson.LIFT or lesson == Lesson.ARROWS) else INF
		sand.set_height_profile(_initial_height, mag_thresh)

	_setup_lesson_entities()

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.sculpt_shape_changed.connect(_on_sculpt_shape_changed)
		gs.sculpt_mode_changed.connect(_on_sculpt_shape_changed)

	var title_text: String = TITLES[lesson]
	if lesson == Lesson.EXPLORE:
		if gs != null:
			var done: int = gs.get_completed_count()
			var total: int = gs.get_total_challenges()
			if done >= total:
				title_text = "自由探索   ·   全部挑战完成 ✓"
			else:
				title_text = "自由探索 · %d / %d" % [done, total]
		hud.set_help("R 重置沙地  ·  Esc 暂停")
	hud.set_lesson(lesson + 1, TITLES.size(), title_text, player.brush_enabled)
	hud.set_controls(CONTROLS[lesson])
	_on_speed_changed(0.0, false)
	_show_step()


func _setup_lesson_entities() -> void:
	var blocks_container: Node = get_node_or_null("RustyBlocks")
	if blocks_container != null:
		for child: Node in blocks_container.get_children():
			if child is RustyBlock:
				(child as RustyBlock).set_sand_terrain(sand)

	if lesson == Lesson.ARROWS:
		var shooters_node: Node = get_node_or_null("Shooters")
		if shooters_node != null:
			for child: Node in shooters_node.get_children():
				if child is DartShooter:
					var shooter: DartShooter = child as DartShooter
					shooter.set_references(sand, sound)
					shooter.player_hit.connect(_on_arrow_hit)
	elif lesson == Lesson.HALFPIPE:
		var pads_node: Node = get_node_or_null("ReturnPads")
		if pads_node != null:
			for child: Node in pads_node.get_children():
				if child is Node3D:
					var pad: Node3D = child as Node3D
					if sand.is_within_bounds(pad.global_position):
						pad.global_position.y = sand.get_height_at_world_pos(pad.global_position) + 0.04
	elif lesson == Lesson.SPHERE:
		var sphere: IronSphere = get_node_or_null("IronSphere") as IronSphere
		if sphere != null:
			sphere.set_sand_terrain(sand)
		var plate: PressurePlate = get_node_or_null("PressurePlate") as PressurePlate
		if plate != null:
			plate.plate_state_changed.connect(_on_sphere_plate_changed)
		var exit_gate: PowerGate = get_node_or_null("ExitGate") as PowerGate
		if exit_gate != null:
			exit_gate.relic_collected.connect(_finish)


func _unhandled_input(event: InputEvent) -> void:
	if _scheduled:
		return
	if lesson != Lesson.EXPLORE and event.is_action_pressed("continue_tutorial"):
		get_viewport().set_input_as_handled()
		_scheduled = true
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null:
			gs.transition_to_scene(EXPLORE_SCENE, false)
		else:
			get_tree().call_deferred("change_scene_to_file", EXPLORE_SCENE)


func _physics_process(_delta: float) -> void:
	sound.set_avalanche_loop(sand.active_collapse_intensity)
	if _scheduled:
		return
	var pos: Vector3 = player.global_position
	match lesson:
		Lesson.MOVEMENT:
			_check_movement(pos)
		Lesson.BRUSH:
			if _step == 3 and pos.z < -11.0 and player.is_on_floor():
				_finish()
		Lesson.TERRAIN:
			_check_terrain(pos)
		Lesson.ARROWS:
			if pos.z < -12.0 and player.is_on_floor():
				_finish()
		Lesson.HALFPIPE:
			_check_halfpipe(pos)
		Lesson.SPHERE:
			if _sphere_plate_pressed and pos.z < -13.0 and player.is_on_floor():
				_finish()


func _initial_height(x: float, z: float) -> float:
	match lesson:
		Lesson.MOVEMENT:
			return maxf(0.0, 1.9 - absf(z + 4.0) * 0.42)
		Lesson.TERRAIN:
			var pit: float = -2.8 * (1.0 - smoothstep(1.4, 5.25, absf(z - 6.0)))
			var ramp: float = maxf(0.0, 1.2 - absf(z - RAMP_CENTER.z) * 0.16)
			return pit + ramp
		Lesson.LIFT:
			return 1.3 * (1.0 - smoothstep(2.6, 4.7, absf(x))) * (1.0 - smoothstep(0.6, 2.8, absf(z - 2.0)))
		Lesson.EXPLORE:
			var spawn_flat: float = smoothstep(5.5, 9.5, Vector2(x, z - 12.0).length())
			var north_apron: float = smoothstep(-18.5, -13.5, z)
			var east_apron: float = 1.0 - smoothstep(14.5, 19.0, x)
			var mask: float = spawn_flat * north_apron * east_apron
			var point := Vector2(x, z)
			var dune: float = 2.8 * (1.0 - smoothstep(1.2, 6.8, point.distance_to(Vector2(-10.5, -4.5))))
			var basin: float = -1.4 * (1.0 - smoothstep(1.2, 5.0, point.distance_to(Vector2(8.5, 4.5))))
			var ridge: float = 1.35 * (1.0 - smoothstep(2.2, 4.6, absf(x + 11.0))) * (1.0 - smoothstep(0.6, 2.8, absf(z - 9.5)))
			var mound: float = 1.5 * (1.0 - smoothstep(0.8, 3.6, point.distance_to(Vector2(10.0, -5.5))))
			return (dune + basin + ridge + mound) * mask
		Lesson.ARROWS:
			var r1: float = 0.85 * (1.0 - smoothstep(0.55, 1.65, absf(x + 2.2))) * (1.0 - smoothstep(1.4, 2.3, absf(z - 5.5)))
			var r2: float = 0.85 * (1.0 - smoothstep(0.55, 1.65, absf(x + 2.2))) * (1.0 - smoothstep(1.4, 2.3, absf(z + 0.5)))
			return r1 + r2
		Lesson.HALFPIPE:
			var side_curve: float = smoothstep(5.4, 10.5, absf(x))
			var back_mask: float = 1.0 - smoothstep(6.5, 12.5, z)
			var bowl_y: float = lerpf(-2.2, 2.4, side_curve) * back_mask
			var chasm_t: float = smoothstep(-10.5, -13.0, z)
			bowl_y = lerpf(bowl_y, -3.0, chasm_t)
			var lip_hint: float = 0.7 * (1.0 - smoothstep(1.2, 3.6, absf(x))) * (1.0 - smoothstep(0.6, 2.3, absf(z + 9.5)))
			return clampf(bowl_y + lip_hint, -3.0, 1.5)
		Lesson.SPHERE:
			var basin: float = -1.2 * (1.0 - smoothstep(1.4, 4.6, Vector2(x + 9.5, z - 5.0).length()))
			var ditch: float = -1.5 * (1.0 - smoothstep(1.2, 3.8, absf(x - 2.5))) * (1.0 - smoothstep(5.5, 8.5, absf(z + 1.5)))
			return basin + ditch
	return 0.0


func _show_step() -> void:
	match lesson:
		Lesson.MOVEMENT:
			var hints: Array[String] = [
				"WASD 移动，沿标线向前走。",
				"继续向前奔跑，冲向横栏。",
				"靠近横栏时按空格，跳过去。",
				"走上沙坡，沿下坡方向按住 Shift / C / Ctrl 滑铲加速。",
				"继续向前，穿过出口。",
			]
			hud.set_objective(hints[_step])
		Lesson.BRUSH:
			var hints: Array[String] = [
				"把准星对准砂地，滚动滚轮切换【磁墙 / 磁坡 / 细笔刷】。",
				"瞄准标出的练习区，按住左键，磁化并抬起一撮砂。",
				"对着刚才鼓起的砂丘按右键，观察铁砂消磁后散落。",
				"继续向前，穿过出口。",
			]
			hud.set_objective(hints[_step])
		Lesson.TERRAIN:
			var hints: Array[String] = [
				"走到坑沿，滚动滚轮切到【磁坡】或【磁墙】，按住左键瞄准坑中拖出通行砂体，再走过去。",
				"滚动滚轮切到【磁坡】，从前侧地面向高处标柱方向拖出斜坡（抬头拉高至 3.6m 以上）。",
				"跑上砂坡，从坡顶朝断口按住 Shift / C / Ctrl 滑铲加速，到亮线起跳。",
			]
			hud.set_objective(hints[_step])
		Lesson.LIFT:
			if _step == 0:
				hud.set_objective("瞄准这条低矮的砂脊，按住 E，再把鼠标向上拉，把砂脊拔高成墙（也可向下压扁）。")
			else:
				hud.set_controls(CONTROLS[lesson] + "\nEnter  进入自由探索")
				hud.set_objective("砂墙已成形。试试按住 E 向下压扁摊宽。\n" + WALL_HINT)
		Lesson.EXPLORE:
			hud.set_objective("走进任意传送门开始挑战。")
		Lesson.ARROWS:
			hud.set_objective("用磁墙挡住飞箭，穿过长廊。")
		Lesson.HALFPIPE:
			hud.set_objective("沿弧坡滑铲加速，从前方坡沿起跳，落在对面的平台。")
		Lesson.SPHERE:
			hud.set_objective("改变铁球下方的砂地，把铁球引向压板，再穿过出口。")


func _advance() -> void:
	_step += 1
	_show_step()


func _check_movement(pos: Vector3) -> void:
	match _step:
		0:
			if pos.z < 9.5:
				_advance()
		1:
			if _speed > 8.4:
				_advance()
		2:
			if pos.z < 1.7 and player.is_on_floor():
				_advance()
		3:
			if pos.z < -4.25 and _sliding and _speed > 4.0:
				_advance()
		4:
			if pos.z < -12.4 and player.is_on_floor():
				_finish()


func _check_terrain(pos: Vector3) -> void:
	if pos.y < -4.0:
		_retry_gap()
		return
	match _step:
		0:
			if _pit_has_fill and pos.z < PIT_EXIT_Z and player.is_on_floor():
				player.set_checkpoint(Vector3(0, 0.55, 2.0))
				_advance()
		1:
			if sand.get_height_at_world_pos(RAMP_CENTER) >= RAMP_HEIGHT:
				_advance()
		2:
			if pos.z < RAMP_CENTER.z and pos.z > -15.7 and _sliding and _speed > 9.5:
				_slid_on_ramp = true
			if pos.z < LANDING_Z and player.is_on_floor():
				_finish()


func _check_halfpipe(pos: Vector3) -> void:
	if pos.y < -6.0:
		player.respawn()
		return
	if pos.z < -16.2 and pos.y >= 3.2 and player.is_on_floor():
		_finish()


func _retry_gap() -> void:
	player.respawn()
	_slid_on_ramp = false
	_fast_jump = false
	if _step == 2:
		hud.set_objective("再试一次。砂丘还在。先跑上丘顶，再滑到亮线附近起跳。")


func _on_arrow_hit(_shooter_name: String) -> void:
	if _scheduled:
		return
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.flash_hit()
	if sound != null:
		sound.play_hit()
	var shooters_node: Node = get_node_or_null("Shooters")
	if shooters_node != null:
		for child: Node in shooters_node.get_children():
			if child is DartShooter:
				(child as DartShooter).clear_darts()
	player.respawn()


func _on_sphere_plate_changed(pressed: bool) -> void:
	_sphere_plate_pressed = pressed
	var exit_gate: PowerGate = get_node_or_null("ExitGate") as PowerGate
	if exit_gate != null:
		exit_gate.set_powered(pressed)
	if sound != null:
		sound.play_circuit(pressed)


func _on_speed_changed(speed: float, sliding: bool) -> void:
	_speed = speed
	_sliding = sliding
	hud.set_readout(speed, sliding, player.brush_radius)


func _on_sculpt_shape_changed(_val: int) -> void:
	hud.set_readout(_speed, _sliding, player.brush_radius)
	if lesson == Lesson.BRUSH and _step == 0:
		_advance()


func _on_brush_changed(_radius: float) -> void:
	hud.set_readout(_speed, _sliding, player.brush_radius)
	if lesson == Lesson.BRUSH and _step == 0:
		_advance()


func _on_sand_raised(at_position: Vector3) -> void:
	if lesson == Lesson.TERRAIN and _step == 0 and not _pit_has_fill:
		# Check the nearest point inside the pit so a wide stroke from a lip can count.
		var fill: Vector3 = Vector3(clampf(at_position.x, -5.0, 5.0), 0, clampf(at_position.z, 4.5, 8.0))
		_pit_has_fill = sand.get_height_at_world_pos(fill) - _initial_height(fill.x, fill.z) >= 1.0
	if lesson == Lesson.BRUSH and _step == 1 and absf(at_position.x) < 3.25 and absf(at_position.z - 3.0) < 2.5:
		if sand.get_height_at_world_pos(at_position) >= 0.36:
			_practice_spot = at_position
			_advance()


func _on_sand_demagnetized(at_position: Vector3) -> void:
	if lesson == Lesson.BRUSH and _step == 2:
		var offset: Vector2 = Vector2(at_position.x - _practice_spot.x, at_position.z - _practice_spot.z)
		if offset.length() <= player.brush_radius and not sand.is_magnetized_at_world_pos(_practice_spot):
			_advance()


func _on_sand_lifted(anchor: Vector3, peak_height: float) -> void:
	if lesson == Lesson.LIFT and _step == 0 and absf(anchor.x) < 4.0 and absf(anchor.z - 2.0) < 2.0 and peak_height >= 2.15:
		_advance()


func _on_jump(from_position: Vector3, horizontal_speed: float) -> void:
	if lesson == Lesson.TERRAIN and _step == 2:
		_fast_jump = _slid_on_ramp and from_position.z < -11.0 and horizontal_speed >= LAUNCH_SPEED
		_slid_on_ramp = false


func _finish() -> void:
	if _scheduled:
		return
	_scheduled = true
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and lesson >= Lesson.ARROWS:
		gs.mark_challenge_completed(scene_file_path)
	if sound != null:
		sound.play_victory()
	if lesson < Lesson.ARROWS:
		hud.set_objective("通过。")
	await get_tree().create_timer(0.45).timeout
	if gs != null:
		gs.transition_to_scene(NEXT_SCENES[lesson], true)
	else:
		get_tree().change_scene_to_file(NEXT_SCENES[lesson])


func _restart() -> void:
	if _scheduled:
		return
	_scheduled = true
	get_tree().call_deferred("reload_current_scene")
