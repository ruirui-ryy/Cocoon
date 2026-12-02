class_name Main
extends Node3D

const RUSTY_BLOCK_SCENE: PackedScene = preload("res://scenes/RustyBlock.tscn")
const DEFAULT_BLOCK_POSITIONS: Array[Vector3] = [
	Vector3(-4.0, 0.6, -1.5),
	Vector3(5.5, 0.6, 1.5),
	Vector3(1.0, 0.6, -8.5),
]

const EXPLORE_SCENE: String = "res://scenes/tutorial/05_Explore.tscn"

var _last_jackal_state_name: String = "PATROL"
var _returning_to_hub: bool = false

@onready var sand_terrain: SandTerrain = $SandTerrain
@onready var player: Player = $Player
@onready var hud: DemoHUD = $HUD
@onready var rusty_blocks_container: Node3D = $RustyBlocks
@onready var power_pylon: StaticBody3D = $PowerPylon
@onready var power_gate: PowerGate = $PowerGate
@onready var magnet_jackal: MagnetJackal = $MagnetJackal
@onready var sound_manager: SoundManager = $SoundManager


func _ready() -> void:
	sand_terrain.power_source_pos = power_pylon.global_position
	sand_terrain.power_receiver_pos = power_gate.global_position
	sand_terrain.power_circuit_changed.connect(_on_power_circuit_changed)

	player.set_sand_terrain(sand_terrain)
	player.set_sound_manager(sound_manager)
	player.brush_radius_changed.connect(hud.set_brush_radius)
	player.mouse_capture_changed.connect(hud.set_mouse_captured)
	player.target_prompt_changed.connect(hud.set_target_prompt)
	player.speed_changed.connect(hud.set_speed)
	player.reset_requested.connect(_on_reset_requested)

	power_gate.relic_collected.connect(_on_relic_collected)

	magnet_jackal.set_references(sand_terrain, player, sound_manager)
	magnet_jackal.state_changed.connect(_on_jackal_state_changed)
	magnet_jackal.player_caught.connect(_on_player_caught)

	for child: Node in rusty_blocks_container.get_children():
		if child is RustyBlock:
			(child as RustyBlock).set_sand_terrain(sand_terrain)

	hud.set_brush_radius(player.brush_radius)
	hud.set_mouse_captured(DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED)
	hud.set_power_status(sand_terrain.is_gate_powered)


func _physics_process(_delta: float) -> void:
	if sound_manager != null and sand_terrain != null:
		sound_manager.set_avalanche_loop(sand_terrain.active_collapse_intensity)


func _unhandled_input(event: InputEvent) -> void:
	if not _returning_to_hub and event.is_action_pressed("continue_tutorial"):
		get_viewport().set_input_as_handled()
		_returning_to_hub = true
		get_tree().call_deferred("change_scene_to_file", EXPLORE_SCENE)


func _on_power_circuit_changed(is_powered: bool) -> void:
	power_gate.set_powered(is_powered)
	hud.set_power_status(is_powered)
	if sound_manager != null:
		sound_manager.play_circuit(is_powered)
	if is_powered:
		hud.show_banner("电磁回路导通！遗迹闸门已开启！", Color(0.3, 0.95, 1.0), 3.0)
	else:
		hud.show_banner("电磁回路中断 — 闸门正在关闭", Color(1.0, 0.45, 0.3), 2.2)


func _on_relic_collected() -> void:
	if _returning_to_hub:
		return
	_returning_to_hub = true
	if sound_manager != null:
		sound_manager.play_circuit(true)
	hud.show_banner("已获取前文明遗物！即将返回自由探索。", Color(0.35, 1.0, 0.65), 2.5)
	await get_tree().create_timer(1.2).timeout
	get_tree().change_scene_to_file(EXPLORE_SCENE)


func _on_jackal_state_changed(state_name: String, detail: String) -> void:
	hud.set_jackal_status(detail)
	if state_name == "STUNNED" and _last_jackal_state_name != "STUNNED":
		hud.show_banner("成功触发流沙陷阱！磁感豺已瘫痪 4 秒！", Color(1.0, 0.85, 0.3), 2.8)
	_last_jackal_state_name = state_name


func _on_player_caught() -> void:
	player.respawn()
	hud.show_banner("被磁感豺扑倒！已返回入口处", Color(1.0, 0.25, 0.25), 2.5)


func _on_reset_requested() -> void:
	sand_terrain.reset_terrain()
	power_gate.reset_gate()
	magnet_jackal.reset_jackal()
	player.respawn()
	_respawn_rusty_blocks()
	_last_jackal_state_name = "PATROL"
	hud.set_power_status(false)
	hud.show_banner("关卡已重置", Color(0.85, 0.92, 1.0), 1.5)


func _respawn_rusty_blocks() -> void:
	for child: Node in rusty_blocks_container.get_children():
		child.queue_free()

	for pos: Vector3 in DEFAULT_BLOCK_POSITIONS:
		var block: RustyBlock = RUSTY_BLOCK_SCENE.instantiate() as RustyBlock
		rusty_blocks_container.add_child(block)
		block.set_sand_terrain(sand_terrain)
		block.global_position = pos
