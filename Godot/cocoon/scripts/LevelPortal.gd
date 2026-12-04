class_name LevelPortal
extends Area3D

const UI = preload("res://scripts/CocoonUI.gd")
const GOLD_ACCENT: Color = Color(1.0, 0.84, 0.28)

@export_file("*.tscn") var target_scene: String = ""
@export var portal_title: String = "挑战入口"
@export var portal_subtitle: String = ""
@export var accent_color: Color = Color(0.28, 0.88, 0.95)

var is_completed: bool = false
var _grace_timer: float = 0.6
var _triggered: bool = false
var _veil_mat: StandardMaterial3D
var _crown_mesh: MeshInstance3D


func _ready() -> void:
	collision_layer = 0
	collision_mask = 4
	monitoring = true
	monitorable = false

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and not target_scene.is_empty():
		is_completed = gs.is_challenge_completed(target_scene)

	_build_visuals_and_trigger()
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if _grace_timer > 0.0:
		_grace_timer = maxf(_grace_timer - delta, 0.0)
	var col: Color = GOLD_ACCENT if is_completed else accent_color
	if _veil_mat != null:
		var pulse: float = 0.48 + 0.14 * sin(Time.get_ticks_msec() * 0.004)
		_veil_mat.albedo_color = Color(col.r, col.g, col.b, pulse)
	if _crown_mesh != null:
		_crown_mesh.rotate_y(2.0 * delta)
		_crown_mesh.position.y = 4.05 + sin(Time.get_ticks_msec() * 0.004) * 0.08


func _build_visuals_and_trigger() -> void:
	var active_col: Color = GOLD_ACCENT if is_completed else accent_color

	var trigger_shape: CollisionShape3D = CollisionShape3D.new()
	var box_shape: BoxShape3D = BoxShape3D.new()
	box_shape.size = Vector3(2.8, 3.2, 1.4)
	trigger_shape.shape = box_shape
	trigger_shape.position = Vector3(0.0, 1.6, 0.0)
	add_child(trigger_shape)

	var frame_mat: StandardMaterial3D = StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.14, 0.17, 0.21)
	frame_mat.metallic = 0.65
	frame_mat.roughness = 0.45

	for side_x: float in [-1.55, 1.55]:
		var pillar: MeshInstance3D = MeshInstance3D.new()
		var p_mesh: BoxMesh = BoxMesh.new()
		p_mesh.size = Vector3(0.32, 3.6, 0.45)
		p_mesh.material = frame_mat
		pillar.mesh = p_mesh
		pillar.position = Vector3(side_x, 1.8, 0.0)
		add_child(pillar)

	var lintel: MeshInstance3D = MeshInstance3D.new()
	var l_mesh: BoxMesh = BoxMesh.new()
	l_mesh.size = Vector3(3.6, 0.36, 0.55)
	l_mesh.material = frame_mat
	lintel.mesh = l_mesh
	lintel.position = Vector3(0.0, 3.6, 0.0)
	add_child(lintel)

	var glow_bar: MeshInstance3D = MeshInstance3D.new()
	var g_mesh: BoxMesh = BoxMesh.new()
	g_mesh.size = Vector3(2.8, 0.12, 0.62)
	var g_mat: StandardMaterial3D = StandardMaterial3D.new()
	g_mat.albedo_color = active_col
	g_mat.emission_enabled = true
	g_mat.emission = active_col
	g_mat.emission_energy_multiplier = 2.8 if is_completed else 2.6
	g_mesh.material = g_mat
	glow_bar.mesh = g_mesh
	glow_bar.position = Vector3(0.0, 3.45, 0.0)
	add_child(glow_bar)

	var pad: MeshInstance3D = MeshInstance3D.new()
	var pad_mesh: BoxMesh = BoxMesh.new()
	pad_mesh.size = Vector3(3.1, 0.08, 1.8)
	var pad_mat: StandardMaterial3D = StandardMaterial3D.new()
	pad_mat.albedo_color = Color(active_col.r * 0.45, active_col.g * 0.45, active_col.b * 0.45)
	pad_mat.emission_enabled = true
	pad_mat.emission = active_col
	pad_mat.emission_energy_multiplier = 1.1 if is_completed else 0.85
	pad_mesh.material = pad_mat
	pad.mesh = pad_mesh
	pad.position = Vector3(0.0, 0.04, 0.0)
	add_child(pad)

	_veil_mat = StandardMaterial3D.new()
	_veil_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_veil_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_veil_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_veil_mat.albedo_color = Color(active_col.r, active_col.g, active_col.b, 0.5)

	var veil: MeshInstance3D = MeshInstance3D.new()
	var v_mesh: BoxMesh = BoxMesh.new()
	v_mesh.size = Vector3(2.75, 3.25, 0.08)
	v_mesh.material = _veil_mat
	veil.mesh = v_mesh
	veil.position = Vector3(0.0, 1.7, 0.0)
	add_child(veil)

	if is_completed:
		_crown_mesh = MeshInstance3D.new()
		var d_mesh: BoxMesh = BoxMesh.new()
		d_mesh.size = Vector3(0.32, 0.32, 0.32)
		d_mesh.material = g_mat
		_crown_mesh.mesh = d_mesh
		_crown_mesh.position = Vector3(0.0, 4.05, 0.0)
		_crown_mesh.rotation_degrees = Vector3(45.0, 0.0, 45.0)
		add_child(_crown_mesh)

	var status := "已完成" if is_completed else portal_subtitle
	_add_sign(portal_title, 4.62 if not status.is_empty() else 4.24, 43, UI.TEXT)
	if not status.is_empty():
		_add_sign(status, 4.15 if not is_completed else 5.18, 26, UI.AMBER if is_completed else UI.MUTED)


func _add_sign(value: String, height: float, font_size: int, tint: Color) -> void:
	var sign := Label3D.new()
	sign.position.y = height
	sign.pixel_size = 0.012
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.text = value
	sign.font_size = font_size
	sign.modulate = tint
	UI.world_text(sign)
	add_child(sign)


func _on_body_entered(body: Node3D) -> void:
	if _triggered or _grace_timer > 0.0 or target_scene.is_empty():
		return
	if body is Player:
		_triggered = true
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null:
			gs.transition_to_scene(target_scene, false)
		else:
			get_tree().call_deferred("change_scene_to_file", target_scene)
