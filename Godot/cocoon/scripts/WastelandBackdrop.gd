class_name WastelandBackdrop
extends Node3D


func _ready() -> void:
	_build_outer_desert()
	_build_dyson_ring_fragments()
	_build_star_hulk_silhouettes()
	_build_light_leak_shaft()


func _make_matte_rust_mat(col: Color, metallic_val: float = 0.25, rough_val: float = 0.88) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metallic_val
	m.roughness = rough_val
	return m


func _build_outer_desert() -> void:
	var desert: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(700.0, 700.0)
	plane.material = _make_matte_rust_mat(Color(0.24, 0.13, 0.105), 0.05, 0.96)
	desert.mesh = plane
	desert.position = Vector3(0.0, -6.2, 0.0)
	desert.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(desert)


func _build_dyson_ring_fragments() -> void:
	var hull_mat: StandardMaterial3D = _make_matte_rust_mat(Color(0.08, 0.095, 0.12), 0.72, 0.58)
	var leak_mat: StandardMaterial3D = StandardMaterial3D.new()
	leak_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	leak_mat.albedo_color = Color(1.0, 0.82, 0.55)

	var ring_root: Node3D = Node3D.new()
	ring_root.position = Vector3(12.0, 22.0, -145.0)
	ring_root.rotation_degrees = Vector3(16.0, 14.0, -22.0)
	add_child(ring_root)

	var arc_angles: Array[float] = [-0.72, -0.34, 0.08, 0.52]
	var radius: float = 165.0
	for a: float in arc_angles:
		var seg: MeshInstance3D = MeshInstance3D.new()
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(44.0, 9.5, 11.0)
		box.material = hull_mat
		seg.mesh = box
		seg.position = Vector3(sin(a) * radius, cos(a) * radius * 0.42, -absf(a) * 18.0)
		seg.rotation.z = -a * 0.65
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring_root.add_child(seg)

		var trim: MeshInstance3D = MeshInstance3D.new()
		var t_box: BoxMesh = BoxMesh.new()
		t_box.size = Vector3(34.0, 0.9, 1.4)
		t_box.material = leak_mat
		trim.mesh = t_box
		trim.position = seg.position + Vector3(0.0, -4.6, 5.2)
		trim.rotation.z = seg.rotation.z
		trim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring_root.add_child(trim)


func _build_star_hulk_silhouettes() -> void:
	var hulk_mat: StandardMaterial3D = _make_matte_rust_mat(Color(0.11, 0.115, 0.13), 0.55, 0.78)
	var monoliths: Array[Dictionary] = [
		{"pos": Vector3(-86.0, 10.0, -78.0), "size": Vector3(16.0, 56.0, 11.0), "rot": Vector3(8.0, 24.0, -19.0)},
		{"pos": Vector3(-118.0, 4.0, 26.0), "size": Vector3(22.0, 44.0, 14.0), "rot": Vector3(-12.0, 48.0, 14.0)},
		{"pos": Vector3(92.0, 14.0, -84.0), "size": Vector3(18.0, 64.0, 12.0), "rot": Vector3(-10.0, -30.0, 21.0)},
		{"pos": Vector3(122.0, 6.0, 32.0), "size": Vector3(15.0, 46.0, 16.0), "rot": Vector3(14.0, -55.0, -16.0)},
		{"pos": Vector3(18.0, 8.0, -125.0), "size": Vector3(48.0, 24.0, 12.0), "rot": Vector3(24.0, 12.0, -8.0)},
	]
	for spec: Dictionary in monoliths:
		var hulk: MeshInstance3D = MeshInstance3D.new()
		var box: BoxMesh = BoxMesh.new()
		box.size = spec["size"]
		box.material = hulk_mat
		hulk.mesh = box
		hulk.position = spec["pos"]
		hulk.rotation_degrees = spec["rot"]
		hulk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(hulk)


func _build_light_leak_shaft() -> void:
	var shaft_mat: StandardMaterial3D = StandardMaterial3D.new()
	shaft_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shaft_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shaft_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shaft_mat.albedo_color = Color(1.0, 0.78, 0.48, 0.085)

	var shaft: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 6.5
	cyl.bottom_radius = 24.0
	cyl.height = 170.0
	cyl.material = shaft_mat
	shaft.mesh = cyl
	shaft.position = Vector3(-34.0, 56.0, -165.0)
	shaft.rotation_degrees = Vector3(12.0, 0.0, -18.0)
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shaft)
