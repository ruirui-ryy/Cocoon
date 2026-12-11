class_name DesertMonolith
extends RefCounted

static var _stone_mat: StandardMaterial3D
static var _accent_mat: StandardMaterial3D


static func _ensure_materials() -> void:
	if _stone_mat == null:
		_stone_mat = StandardMaterial3D.new()
		_stone_mat.albedo_color = Color(0.14, 0.16, 0.22, 1.0)
		_stone_mat.metallic = 0.18
		_stone_mat.metallic_specular = 0.22
		_stone_mat.roughness = 0.84
		_stone_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		_stone_mat.normal_scale = 1.25
		_stone_mat.ao_light_affect = 0.55
		_stone_mat.uv1_triplanar = true
		_stone_mat.uv1_world_triplanar = true
		_stone_mat.uv1_scale = Vector3(0.18, 0.18, 0.18)

		const BASALT_PATH := "res://assets/textures/basalt/Rock058_2K-JPG_"
		var albedo_path := BASALT_PATH + "Color.jpg"
		var normal_path := BASALT_PATH + "NormalGL.jpg"
		var roughness_path := BASALT_PATH + "Roughness.jpg"
		var ao_path := BASALT_PATH + "AmbientOcclusion.jpg"
		if ResourceLoader.exists(albedo_path):
			_stone_mat.albedo_texture = load(albedo_path) as Texture2D
		if ResourceLoader.exists(normal_path):
			_stone_mat.normal_texture = load(normal_path) as Texture2D
			_stone_mat.normal_enabled = _stone_mat.normal_texture != null
		if ResourceLoader.exists(roughness_path):
			_stone_mat.roughness_texture = load(roughness_path) as Texture2D
		if ResourceLoader.exists(ao_path):
			_stone_mat.ao_texture = load(ao_path) as Texture2D
			_stone_mat.ao_enabled = _stone_mat.ao_texture != null

	if _accent_mat == null:
		_accent_mat = StandardMaterial3D.new()
		_accent_mat.albedo_color = Color(0.24, 0.88, 1.0, 1.0)
		_accent_mat.emission_enabled = true
		_accent_mat.emission = Color(0.20, 0.86, 1.0, 1.0)
		_accent_mat.emission_energy_multiplier = 3.2
		_accent_mat.roughness = 0.35


static func create(local_pos: Vector3, size: Vector3, seed_hint: float = 0.0) -> StaticBody3D:
	_ensure_materials()
	var body := StaticBody3D.new()
	body.position = local_pos

	# Slight weathered lean & rotation so monoliths feel like ancient half-buried basalt ruins, not gray boxes.
	var tilt_x: float = sin(seed_hint * 1.7) * 0.11
	var tilt_z: float = cos(seed_hint * 2.3) * 0.11
	var yaw: float = sin(seed_hint * 0.9) * 0.85

	var visual_root := Node3D.new()
	visual_root.rotation = Vector3(tilt_x, yaw, tilt_z)
	body.add_child(visual_root)

	# Tapered hexagonal basalt obelisk shaft
	var shaft := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.radial_segments = 6
	cyl.top_radius = minf(size.x, size.z) * 0.36
	cyl.bottom_radius = maxf(size.x, size.z) * 0.56
	cyl.height = size.y * 1.06
	shaft.mesh = cyl
	shaft.material_override = _stone_mat
	visual_root.add_child(shaft)

	# Secondary fractured shoulder slab for silhouette complexity
	var shard := MeshInstance3D.new()
	var shard_mesh := CylinderMesh.new()
	shard_mesh.radial_segments = 5
	shard_mesh.top_radius = cyl.top_radius * 0.45
	shard_mesh.bottom_radius = cyl.bottom_radius * 0.62
	shard_mesh.height = size.y * 0.62
	shard.mesh = shard_mesh
	shard.material_override = _stone_mat
	shard.position = Vector3(cyl.bottom_radius * 0.55, -size.y * 0.22, cyl.bottom_radius * 0.2)
	shard.rotation = Vector3(0.18, 0.6, -0.22)
	visual_root.add_child(shard)

	# Faint glowing ancient magnetic ring collar near the upper third
	var collar := MeshInstance3D.new()
	var collar_mesh := CylinderMesh.new()
	collar_mesh.radial_segments = 6
	collar_mesh.top_radius = lerpf(cyl.bottom_radius, cyl.top_radius, 0.72) + 0.08
	collar_mesh.bottom_radius = collar_mesh.top_radius + 0.04
	collar_mesh.height = 0.28
	collar.mesh = collar_mesh
	collar.material_override = _accent_mat
	collar.position = Vector3(0.0, size.y * 0.22, 0.0)
	collar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual_root.add_child(collar)

	var col := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size * Vector3(0.88, 1.0, 0.88)
	col.shape = box_shape
	body.add_child(col)
	return body
