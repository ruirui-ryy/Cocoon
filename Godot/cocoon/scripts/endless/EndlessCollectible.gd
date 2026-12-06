class_name EndlessCollectible
extends Node3D

enum Kind {
	CRYSTAL,
	SKY_RING,
}

const CRYSTAL_COLOR := Color(0.45, 0.95, 1.0, 0.92)
const CRYSTAL_CORE_COLOR := Color(1.0, 0.88, 0.45, 1.0)
const RING_COLOR := Color(0.38, 0.93, 1.0, 0.95)
const RING_INNER_COLOR := Color(0.82, 0.98, 1.0, 0.9)

var kind: int = Kind.CRYSTAL
var collected: bool = false
var pickup_radius: float = 2.2

var _visual_root: Node3D
var _spin_node: Node3D
var _materials: Array[StandardMaterial3D] = []
var _time: float = 0.0


func setup(p_kind: int, p_pos: Vector3, p_yaw: float = 0.0) -> void:
	kind = p_kind
	collected = false
	pickup_radius = 2.3 if kind == Kind.CRYSTAL else 4.2

	if is_inside_tree():
		global_position = p_pos
	else:
		position = p_pos
	rotation = Vector3(0.0, p_yaw, 0.0)

	_rebuild_visuals()


func _process(delta: float) -> void:
	if collected or _visual_root == null:
		return
	_time += delta
	if kind == Kind.CRYSTAL:
		_visual_root.position.y = sin(_time * 2.8) * 0.24
		if _spin_node != null:
			_spin_node.rotate_y(delta * 1.9)
	else:
		var pulse: float = 1.0 + sin(_time * 3.2) * 0.035
		_visual_root.scale = Vector3.ONE * pulse
		if _spin_node != null:
			_spin_node.rotate_z(delta * 0.85)


func check_segment_pickup(prev_pos: Vector3, curr_pos: Vector3) -> bool:
	if collected:
		return false

	var center: Vector3 = global_position if is_inside_tree() else position
	var seg: Vector3 = curr_pos - prev_pos
	var seg_len_sq: float = seg.length_squared()
	var t: float = 0.0
	if seg_len_sq > 1e-6:
		t = clampf((center - prev_pos).dot(seg) / seg_len_sq, 0.0, 1.0)
	var closest: Vector3 = prev_pos + seg * t

	if closest.distance_squared_to(center) > pickup_radius * pickup_radius:
		return false

	collected = true
	_play_collect_effect()
	return true


func _rebuild_visuals() -> void:
	if _visual_root != null:
		_visual_root.queue_free()
	_materials.clear()

	_visual_root = Node3D.new()
	add_child(_visual_root)

	_spin_node = Node3D.new()
	_visual_root.add_child(_spin_node)

	if kind == Kind.CRYSTAL:
		_build_crystal_visuals()
	else:
		_build_sky_ring_visuals()


func _build_crystal_visuals() -> void:
	# Faceted glowing outer crystal shell.
	var outer_mesh := BoxMesh.new()
	outer_mesh.size = Vector3(0.72, 1.15, 0.72)

	var outer_mat := _create_glow_material(CRYSTAL_COLOR, 2.2, true)
	var outer := MeshInstance3D.new()
	outer.mesh = outer_mesh
	outer.material_override = outer_mat
	outer.rotation = Vector3(deg_to_rad(35.0), deg_to_rad(45.0), deg_to_rad(35.0))
	outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spin_node.add_child(outer)

	# Bright golden-cyan inner core.
	var core_mesh := BoxMesh.new()
	core_mesh.size = Vector3(0.36, 0.68, 0.36)

	var core_mat := _create_glow_material(CRYSTAL_CORE_COLOR, 3.2, false)
	var core := MeshInstance3D.new()
	core.mesh = core_mesh
	core.material_override = core_mat
	core.rotation = Vector3(deg_to_rad(-35.0), deg_to_rad(45.0), deg_to_rad(-35.0))
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spin_node.add_child(core)


func _build_sky_ring_visuals() -> void:
	# Main cyan torus oriented perpendicular to -Z travel path.
	var torus := TorusMesh.new()
	torus.inner_radius = 3.0
	torus.outer_radius = 3.55
	torus.rings = 32
	torus.ring_segments = 16

	var ring_mat := _create_glow_material(RING_COLOR, 2.6, true)
	var ring_mesh := MeshInstance3D.new()
	ring_mesh.mesh = torus
	ring_mesh.material_override = ring_mat
	ring_mesh.rotation.x = PI * 0.5
	ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spin_node.add_child(ring_mesh)

	# Crisp bright inner rim accent.
	var inner_torus := TorusMesh.new()
	inner_torus.inner_radius = 2.86
	inner_torus.outer_radius = 3.02
	inner_torus.rings = 28
	inner_torus.ring_segments = 12

	var inner_mat := _create_glow_material(RING_INNER_COLOR, 3.4, true)
	var inner_mesh := MeshInstance3D.new()
	inner_mesh.mesh = inner_torus
	inner_mesh.material_override = inner_mat
	inner_mesh.rotation.x = PI * 0.5
	inner_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spin_node.add_child(inner_mesh)


func _create_glow_material(color: Color, emission_energy: float, transparent: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = Color(color.r, color.g, color.b, 1.0)
	mat.emission_energy_multiplier = emission_energy
	if transparent:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_materials.append(mat)
	return mat


func _play_collect_effect() -> void:
	if not is_inside_tree():
		queue_free()
		return
	var tween := create_tween()
	tween.set_parallel(true)
	if _visual_root != null:
		var target_scale: Vector3 = Vector3.ONE * (1.85 if kind == Kind.CRYSTAL else 1.45)
		tween.tween_property(_visual_root, "scale", target_scale, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for mat: StandardMaterial3D in _materials:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var fade_color := mat.albedo_color
		fade_color.a = 0.0
		tween.tween_property(mat, "albedo_color", fade_color, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(mat, "emission_energy_multiplier", 0.0, 0.22)
	tween.set_parallel(false)
	tween.tween_callback(queue_free)
