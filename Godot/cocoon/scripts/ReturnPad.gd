class_name ReturnPad
extends Area3D

@export var target_position: Vector3 = Vector3(0.0, 8.2, 16.0)
@export var target_yaw: float = 0.0
@export var pad_label: String = "返回出发高台"

var _cooldown: float = 0.0
var _ring_mesh: MeshInstance3D


func _ready() -> void:
	collision_layer = 0
	collision_mask = 4
	monitoring = true
	monitorable = false

	_build_visuals_and_shape()
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(_cooldown - delta, 0.0)
	if _ring_mesh != null:
		_ring_mesh.position.y = 0.55 + 0.18 * sin(Time.get_ticks_msec() * 0.005)


func _build_visuals_and_shape() -> void:
	var col: CollisionShape3D = CollisionShape3D.new()
	var cyl: CylinderShape3D = CylinderShape3D.new()
	cyl.radius = 1.4
	cyl.height = 1.8
	col.shape = cyl
	col.position = Vector3(0.0, 0.9, 0.0)
	add_child(col)

	var base_mat: StandardMaterial3D = StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.18, 0.76, 0.88)
	base_mat.emission_enabled = true
	base_mat.emission = Color(0.22, 0.88, 1.0)
	base_mat.emission_energy_multiplier = 1.8

	var base: MeshInstance3D = MeshInstance3D.new()
	var b_mesh: CylinderMesh = CylinderMesh.new()
	b_mesh.top_radius = 1.35
	b_mesh.bottom_radius = 1.45
	b_mesh.height = 0.14
	b_mesh.material = base_mat
	base.mesh = b_mesh
	base.position = Vector3(0.0, 0.07, 0.0)
	add_child(base)

	var ring_mat: StandardMaterial3D = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(0.35, 0.96, 1.0, 0.75)

	_ring_mesh = MeshInstance3D.new()
	var t_mesh: TorusMesh = TorusMesh.new()
	t_mesh.inner_radius = 1.15
	t_mesh.outer_radius = 1.28
	t_mesh.material = ring_mat
	_ring_mesh.mesh = t_mesh
	_ring_mesh.position = Vector3(0.0, 0.55, 0.0)
	add_child(_ring_mesh)

	var label: Label3D = Label3D.new()
	label.position = Vector3(0.0, 1.9, 0.0)
	label.pixel_size = 0.012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color(0.84, 0.98, 1.0)
	label.outline_modulate = Color(0.03, 0.06, 0.08)
	label.outline_size = 12
	label.font_size = 40
	label.text = pad_label
	add_child(label)


func _on_body_entered(body: Node3D) -> void:
	if _cooldown > 0.0:
		return
	if body is Player:
		_cooldown = 0.8
		var p: Player = body as Player
		p.global_position = target_position
		p.rotation.y = target_yaw
		p.velocity = Vector3.ZERO
