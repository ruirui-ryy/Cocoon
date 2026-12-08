extends RefCounted

var bounds: Rect2i
var _mesh := ArrayMesh.new()
var _arrays: Array = []


func _init(parent: MeshInstance3D, vertices: Rect2i, grid_size: int) -> void:
	bounds = vertices
	var surface := MeshInstance3D.new()
	surface.material_override = parent.material_override
	surface.cast_shadow = parent.cast_shadow
	surface.layers = parent.layers
	surface.mesh = _mesh
	parent.add_child(surface)

	var width := bounds.size.x
	var height := bounds.size.y
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	uvs.resize(width * height)
	indices.resize((width - 1) * (height - 1) * 6)
	var uv_scale := 1.0 / float(grid_size - 1)
	var offset := 0
	for z in height:
		for x in width:
			var index := z * width + x
			uvs[index] = Vector2(bounds.position + Vector2i(x, z)) * uv_scale
			if x == width - 1 or z == height - 1:
				continue
			indices[offset] = index
			indices[offset + 1] = index + 1
			indices[offset + 2] = index + width + 1
			indices[offset + 3] = index
			indices[offset + 4] = index + width + 1
			indices[offset + 5] = index + width
			offset += 6
	_arrays.resize(Mesh.ARRAY_MAX)
	_arrays[Mesh.ARRAY_TEX_UV] = uvs
	_arrays[Mesh.ARRAY_INDEX] = indices


func update(grid_size: int, positions: PackedVector3Array, normals: PackedVector3Array,
		colors: PackedColorArray, magnetic_state: PackedVector2Array) -> void:
	var positions_tile := PackedVector3Array()
	var normals_tile := PackedVector3Array()
	var colors_tile := PackedColorArray()
	var magnetic_tile := PackedVector2Array()
	for z in range(bounds.position.y, bounds.end.y):
		var first := z * grid_size + bounds.position.x
		var last := first + bounds.size.x
		positions_tile.append_array(positions.slice(first, last))
		normals_tile.append_array(normals.slice(first, last))
		colors_tile.append_array(colors.slice(first, last))
		magnetic_tile.append_array(magnetic_state.slice(first, last))
	_arrays[Mesh.ARRAY_VERTEX] = positions_tile
	_arrays[Mesh.ARRAY_NORMAL] = normals_tile
	_arrays[Mesh.ARRAY_COLOR] = colors_tile
	_arrays[Mesh.ARRAY_TEX_UV2] = magnetic_tile
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays)
