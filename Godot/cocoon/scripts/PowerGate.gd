class_name PowerGate
extends Node3D

signal relic_collected

const DOOR_CLOSED_X: float = 0.85
const DOOR_OPEN_X: float = 2.55
const DOOR_SPEED: float = 4.2

var is_powered: bool = false
var is_relic_collected: bool = false

var _beacon_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _relic_mat: StandardMaterial3D

@onready var left_door: AnimatableBody3D = $LeftDoor
@onready var right_door: AnimatableBody3D = $RightDoor
@onready var beacon_mesh: MeshInstance3D = $BeaconMesh
@onready var beacon_light: OmniLight3D = $BeaconLight
@onready var contact_ring: MeshInstance3D = $ContactRing
@onready var relic_goal: Area3D = $RelicGoal
@onready var relic_mesh: MeshInstance3D = $RelicGoal/RelicMesh


func _ready() -> void:
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.emission_enabled = true
	beacon_mesh.material_override = _beacon_mat

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	contact_ring.material_override = _ring_mat

	_relic_mat = StandardMaterial3D.new()
	_relic_mat.albedo_color = Color(0.25, 0.9, 1.0)
	_relic_mat.emission_enabled = true
	_relic_mat.emission = Color(0.25, 0.9, 1.0)
	_relic_mat.emission_energy_multiplier = 2.8
	relic_mesh.material_override = _relic_mat

	relic_goal.body_entered.connect(_on_relic_body_entered)
	_apply_visual_state()


func _physics_process(delta: float) -> void:
	var target_x: float = DOOR_OPEN_X if is_powered else DOOR_CLOSED_X
	left_door.position.x = move_toward(left_door.position.x, -target_x, DOOR_SPEED * delta)
	right_door.position.x = move_toward(right_door.position.x, target_x, DOOR_SPEED * delta)

	if not is_relic_collected and relic_mesh.visible:
		relic_mesh.rotate_y(1.8 * delta)
		relic_mesh.position.y = sin(Time.get_ticks_msec() * 0.004) * 0.12


func set_powered(powered: bool) -> void:
	if is_powered == powered:
		return
	is_powered = powered
	_apply_visual_state()


func reset_gate() -> void:
	is_powered = false
	is_relic_collected = false
	left_door.position.x = -DOOR_CLOSED_X
	right_door.position.x = DOOR_CLOSED_X
	relic_goal.monitoring = true
	relic_mesh.visible = true
	_apply_visual_state()


func _apply_visual_state() -> void:
	if is_powered:
		var on_col: Color = Color(0.22, 0.92, 1.0)
		_beacon_mat.albedo_color = on_col
		_beacon_mat.emission = on_col
		_beacon_mat.emission_energy_multiplier = 3.2
		_ring_mat.albedo_color = Color(1.0, 0.85, 0.3)
		beacon_light.light_color = on_col
		beacon_light.light_energy = 3.5
	else:
		var off_col: Color = Color(1.0, 0.22, 0.18)
		_beacon_mat.albedo_color = off_col
		_beacon_mat.emission = off_col
		_beacon_mat.emission_energy_multiplier = 2.4
		_ring_mat.albedo_color = Color(1.0, 0.28, 0.22)
		beacon_light.light_color = off_col
		beacon_light.light_energy = 2.0


func _on_relic_body_entered(body: Node3D) -> void:
	if is_relic_collected or not is_powered:
		return
	if body is Player:
		is_relic_collected = true
		relic_mesh.visible = false
		relic_goal.set_deferred("monitoring", false)
		relic_collected.emit()
