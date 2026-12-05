extends Node3D

const UI = preload("res://scripts/CocoonUI.gd")
const TUTORIAL_START: String = "res://scenes/tutorial/01_Movement.tscn"
const EXPLORE_SCENE: String = "res://scenes/tutorial/05_Explore.tscn"
const TEST_ARENA: String = "res://scenes/tutorial/12_ArenaTest.tscn"
const DUO_ARENA: String = "res://scenes/tutorial/11_ArenaDuo.tscn"

var _orbit_angle: float = 0.45
var _controller_menu: bool = false

@onready var sand: SandTerrain = $SandTerrain
@onready var orbit_cam: Camera3D = $OrbitCamera
@onready var start_btn: Button = $TitleUI/Root/MenuPanel/VBox/StartButton
@onready var explore_btn: Button = $TitleUI/Root/MenuPanel/VBox/ExploreButton
@onready var footer_hint: Label = $TitleUI/Root/FooterHint
@onready var settings_btn: Button = $TitleUI/Root/MenuPanel/VBox/SettingsButton
@onready var quit_btn: Button = $TitleUI/Root/MenuPanel/VBox/QuitButton


func _ready() -> void:
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)
	$TitleUI/Root.theme = UI.theme()
	UI.emphasize(start_btn)
	_sculpt_showcase_terrain()

	start_btn.pressed.connect(func(): _go_to(TUTORIAL_START))
	explore_btn.pressed.connect(func(): _go_to(EXPLORE_SCENE))
	$TitleUI/Root/MenuPanel/VBox/DuoButton.pressed.connect(func(): _go_to(DUO_ARENA))
	$TitleUI/Root/MenuPanel/VBox/TestArenaButton.pressed.connect(func(): _go_to(TEST_ARENA))
	settings_btn.pressed.connect(func(): GameState.open_settings(settings_btn, settings_btn.get_parent()))
	quit_btn.pressed.connect(func(): get_tree().quit())
	start_btn.grab_focus()
	_update_menu_hint()


func _process(delta: float) -> void:
	if _controller_menu != GameState.using_controller:
		_update_menu_hint()
	_orbit_angle += 0.13 * delta
	if orbit_cam != null:
		var r: float = 16.5
		orbit_cam.global_position = Vector3(cos(_orbit_angle) * r, 7.2 + sin(_orbit_angle * 0.6) * 0.8, sin(_orbit_angle) * r)
		orbit_cam.look_at(Vector3(0.0, 1.6, 0.0), Vector3.UP)


func _update_menu_hint() -> void:
	_controller_menu = GameState.using_controller
	footer_hint.text = "方向键 / 左摇杆 选择   ·   A 确认" if _controller_menu else "鼠标 / 方向键 选择   ·   Enter 确认"


func _sculpt_showcase_terrain() -> void:
	if sand == null:
		return
	sand.set_height_profile(func(x: float, z: float) -> float:
		var ridge: float = 3.2 * (1.0 - smoothstep(0.6, 4.0, absf(x - sin(z * 0.25) * 2.2))) * (1.0 - smoothstep(2.0, 10.5, absf(z)))
		var dune_a: float = 2.1 * (1.0 - smoothstep(0.8, 5.5, Vector2(x + 7.0, z - 4.0).length()))
		var dune_b: float = 1.8 * (1.0 - smoothstep(0.8, 5.0, Vector2(x - 7.5, z + 5.0).length()))
		return ridge + dune_a + dune_b
	)
	var gs: int = sand.grid_size
	for z: int in range(gs):
		for x: int in range(gs):
			var vx: float = float(x) * sand.CELL_SIZE - float(gs - 1) * 0.5 * sand.CELL_SIZE
			var vz: float = float(z) * sand.CELL_SIZE - float(gs - 1) * 0.5 * sand.CELL_SIZE
			var idx: int = z * gs + x
			if absf(vx - sin(vz * 0.25) * 2.2) < 2.2 and absf(vz) < 8.5 and sand.heights[idx] > 0.3:
				sand.magnetized[idx] = 1.0
	sand._rebuild_mesh_region(0, gs - 1, 0, gs - 1, true)


func _go_to(scene_path: String) -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.transition_to_scene(scene_path, false)
	else:
		get_tree().change_scene_to_file(scene_path)
