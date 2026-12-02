class_name PressurePlate
extends Area3D

signal plate_state_changed(is_pressed: bool)

@export var plate_size: Vector2 = Vector2(3.0, 3.0)
@export var center_pull_strength: float = 140.0

var is_pressed: bool = false
var _spheres_on_plate: Array[IronSphere] = []
var _inner_pad: MeshInstance3D
var _pad_mat: StandardMaterial3D


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	monitorable = false

	_build_visuals_and_shape()
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_apply_visual_state()


func _build_visuals_and_shape() -> void:
	var trigger_shape: CollisionShape3D = CollisionShape3D.new()
	var b_shape: BoxShape3D = BoxShape3D.new()
	b_shape.size = Vector3(plate_size.x, 2.2, plate_size.y)
	trigger_shape.shape = b_shape
	trigger_shape.position = Vector3(0.0, 0.9, 0.0)
	add_child(trigger_shape)

	var frame: MeshInstance3D = MeshInstance3D.new()
	var f_mesh: BoxMesh = BoxMesh.new()
	f_mesh.size = Vector3(plate_size.x + 0.45, 0.14, plate_size.y + 0.45)
	var f_mat: StandardMaterial3D = StandardMaterial3D.new()
	f_mat.albedo_color = Color(0.14, 0.17, 0.2)
	f_mat.metallic = 0.7
	f_mat.roughness = 0.45
	f_mesh.material = f_mat
	frame.mesh = f_mesh
	frame.position = Vector3(0.0, 0.07, 0.0)
	add_child(frame)

	_pad_mat = StandardMaterial3D.new()
	_pad_mat.emission_enabled = true

	_inner_pad = MeshInstance3D.new()
	var p_mesh: BoxMesh = BoxMesh.new()
	p_mesh.size = Vector3(plate_size.x - 0.15, 0.16, plate_size.y - 0.15)
	p_mesh.material = _pad_mat
	_inner_pad.mesh = p_mesh
	_inner_pad.position = Vector3(0.0, 0.18, 0.0)
	add_child(_inner_pad)


func _physics_process(delta: float) -> void:
	for i: int in range(_spheres_on_plate.size() - 1, -1, -1):
		var s: IronSphere = _spheres_on_plate[i]
		if s == null or not is_instance_valid(s):
			_spheres_on_plate.remove_at(i)
			continue
		var to_center: Vector3 = global_position - s.global_position
		to_center.y = 0.0
		s.apply_central_force(to_center * center_pull_strength)
		s.linear_velocity.x = lerpf(s.linear_velocity.x, 0.0, clampf(4.0 * delta, 0.0, 1.0))
		s.linear_velocity.z = lerpf(s.linear_velocity.z, 0.0, clampf(4.0 * delta, 0.0, 1.0))

	_refresh_state()

	if _inner_pad != null:
		var target_y: float = 0.06 if is_pressed else 0.18
		_inner_pad.position.y = move_toward(_inner_pad.position.y, target_y, 1.2 * delta)


func _on_body_entered(body: Node3D) -> void:
	if body is IronSphere:
		var sphere: IronSphere = body as IronSphere
		if not _spheres_on_plate.has(sphere):
			_spheres_on_plate.append(sphere)
			_refresh_state()


func _on_body_exited(body: Node3D) -> void:
	if body is IronSphere:
		var sphere: IronSphere = body as IronSphere
		_spheres_on_plate.erase(sphere)
		_refresh_state()


func _refresh_state() -> void:
	var pressed_now: bool = not _spheres_on_plate.is_empty()
	if pressed_now != is_pressed:
		is_pressed = pressed_now
		_apply_visual_state()
		plate_state_changed.emit(is_pressed)


func _apply_visual_state() -> void:
	if _pad_mat == null:
		return
	if is_pressed:
		var col: Color = Color(0.24, 0.96, 0.72)
		_pad_mat.albedo_color = col
		_pad_mat.emission = col
		_pad_mat.emission_energy_multiplier = 2.6
	else:
		var col: Color = Color(0.95, 0.34, 0.24)
		_pad_mat.albedo_color = col
		_pad_mat.emission = col
		_pad_mat.emission_energy_multiplier = 1.8
