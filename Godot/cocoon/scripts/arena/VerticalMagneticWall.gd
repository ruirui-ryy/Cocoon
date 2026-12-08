class_name VerticalMagneticWall
extends CollisionShape3D

# Godot uses width, height, depth.
const SIZE := Vector3(6.0, 6.0, 1.0)

var hardened: bool = false
var unstable: bool = false
var _visual: MeshInstance3D


func _init() -> void:
	var box := BoxShape3D.new()
	box.size = SIZE
	shape = box


func build_visual(material: Material) -> void:
	_visual = MeshInstance3D.new()
	_visual.material_override = material
	add_child(_visual)
	update_magnetic_finish()


func update_magnetic_finish() -> void:
	if _visual == null:
		return
	var box := BoxMesh.new()
	box.size = SIZE
	box.subdivide_width = 10
	box.subdivide_height = 10
	box.subdivide_depth = 2
	var arrays := box.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors := PackedColorArray()
	var magnetic_state := PackedVector2Array()
	var half := SIZE * 0.5
	for i: int in vertices.size():
		var v := vertices[i]
		var n := normals[i]
		# Chip the silhouette and leave grain-sized ridges on the compressed magnetic sand.
		var cap := smoothstep(half.y - 0.60, half.y, absf(v.y))
		var side := smoothstep(half.x - 0.52, half.x, absf(v.x))
		var grain := sin(v.x * 8.5 + v.y * 3.7 + v.z * 8.9) * cos(v.y * 7.4 - v.x * 2.8)
		var inset := 0.045 + grain * 0.035 + maxf(cap, side) * 0.08
		v.z -= signf(v.z) * inset * absf(v.z) / half.z
		v.y -= maxf(v.y, 0.0) / half.y * (0.06 + side * 0.14 + grain * 0.055)
		v.x -= signf(v.x) * side * (0.035 + cap * 0.14 + grain * 0.025)
		vertices[i] = v
		colors.append(Color(1.0, lerpf(0.26, 0.72, maxf(cap, side)), clampf(0.45 + n.y * 0.55, 0.25, 1.0), 0.0))
		magnetic_state.append(Vector2(float(hardened), float(unstable)))
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV2] = magnetic_state
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_visual.mesh = mesh


func closest_point(world_pos: Vector3) -> Vector3:
	var half := SIZE * 0.5
	return to_global(to_local(world_pos).clamp(-half, half))


func normal_toward(world_pos: Vector3) -> Vector3:
	return global_basis.z if to_local(world_pos).z >= 0.0 else -global_basis.z
