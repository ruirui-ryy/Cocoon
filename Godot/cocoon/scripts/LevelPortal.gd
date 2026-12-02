class_name LevelPortal
extends Area3D

@export_file("*.tscn") var target_scene: String = ""
@export var portal_title: String = "挑战入口"
@export var portal_subtitle: String = ""
@export var accent_color: Color = Color(0.28, 0.88, 0.95)

var _grace_timer: float = 0.6
var _triggered: bool = false
var _veil_mat: StandardMaterial3D


func _ready() -> void:
	collision_layer = 0
	collision_mask = 4
	monitoring = true
	monitorable = false

	_build_visuals_and_trigger()
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if _grace_timer > 0.0:
		_grace_timer = maxf(_grace_timer - delta, 0.0)
	if _veil_mat != null:
		var pulse: float = 0.48 + 0.14 * sin(Time.get_ticks_msec() * 0.004)
		_veil_mat.albedo_color = Color(accent_color.r, accent_color.g, accent_color.b, pulse)


func _build_visuals_and_trigger() -> void:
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
	g_mat.albedo_color = accent_color
	g_mat.emission_enabled = true
	g_mat.emission = accent_color
	g_mat.emission_energy_multiplier = 2.6
	g_mesh.material = g_mat
	glow_bar.mesh = g_mesh
	glow_bar.position = Vector3(0.0, 3.45, 0.0)
	add_child(glow_bar)

	var pad: MeshInstance3D = MeshInstance3D.new()
	var pad_mesh: BoxMesh = BoxMesh.new()
	pad_mesh.size = Vector3(3.1, 0.08, 1.8)
	var pad_mat: StandardMaterial3D = StandardMaterial3D.new()
	pad_mat.albedo_color = Color(accent_color.r * 0.45, accent_color.g * 0.45, accent_color.b * 0.45)
	pad_mat.emission_enabled = true
	pad_mat.emission = accent_color
	pad_mat.emission_energy_multiplier = 0.85
	pad_mesh.material = pad_mat
	pad.mesh = pad_mesh
	pad.position = Vector3(0.0, 0.04, 0.0)
	add_child(pad)

	_veil_mat = StandardMaterial3D.new()
	_veil_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_veil_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_veil_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_veil_mat.albedo_color = Color(accent_color.r, accent_color.g, accent_color.b, 0.5)

	var veil: MeshInstance3D = MeshInstance3D.new()
	var v_mesh: BoxMesh = BoxMesh.new()
	v_mesh.size = Vector3(2.75, 3.25, 0.08)
	v_mesh.material = _veil_mat
	veil.mesh = v_mesh
	veil.position = Vector3(0.0, 1.7, 0.0)
	add_child(veil)

	var label: Label3D = Label3D.new()
	label.position = Vector3(0.0, 4.35, 0.0)
	label.pixel_size = 0.014
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color(0.92, 0.99, 1.0)
	label.outline_modulate = Color(0.03, 0.06, 0.08)
	label.outline_size = 14
	label.font_size = 44
	label.text = portal_title if portal_subtitle.is_empty() else "%s\n%s" % [portal_title, portal_subtitle]
	add_child(label)


func _on_body_entered(body: Node3D) -> void:
	if _triggered or _grace_timer > 0.0 or target_scene.is_empty():
		return
	if body is Player:
		_triggered = true
		get_tree().call_deferred("change_scene_to_file", target_scene)
