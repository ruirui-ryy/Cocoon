extends Node

var stage: ArenaStage
var _views: Dictionary = {}
var _chunk_meshes_sent: Dictionary = {}


func clear() -> void:
	for entry: Array in _views.values():
		var view: Node3D = entry[0]
		if is_instance_valid(view):
			view.queue_free()
	_views.clear()
	_chunk_meshes_sent.clear()


func make_snapshot() -> Array:
	var snapshots: Array = []
	for node: Node in stage.enemies_root.get_children():
		if node.is_queued_for_deletion():
			continue
		if node is ArenaJackal:
			snapshots.append([node.get_instance_id(), 0, node.global_transform, node.hp / node.max_hp, node.armor_intact, node.current_state == ArenaJackal.State.WINDUP])
		elif node is ArenaDrone:
			snapshots.append([node.get_instance_id(), 1, node.global_transform, node.hp / node.max_hp, false, node._lock_target_pos if node.current_state == ArenaDrone.State.LOCK_ON else null])
			for dart: Dictionary in node._darts:
				var projectile: Node3D = dart["node"]
				if is_instance_valid(projectile) and not projectile.is_queued_for_deletion():
					snapshots.append([projectile.get_instance_id(), 8, projectile.global_transform])
		elif node is ArenaRoller:
			snapshots.append([node.get_instance_id(), 2, node.global_transform, node.hp / node.max_hp, false, null])
	for node: Node in stage.crystals_root.get_children():
		if node is ArenaCrystal and not node.is_queued_for_deletion():
			snapshots.append([node.get_instance_id(), 3, node.global_transform, node.crystal_tier])
	for node: Node in stage.pylons_root.get_children():
		if node is ArenaPylon and not node.is_queued_for_deletion():
			snapshots.append([node.get_instance_id(), 4, node.global_transform, node.uses_left])
	for node: Node in stage.gadgets_root.get_children():
		if node is ArenaGadget and not node.is_queued_for_deletion():
			snapshots.append([node.get_instance_id(), 5 + int(node.gadget_type), node.global_transform])
	var active_chunks := {}
	for node: Node in stage.sand._chunks_root.get_children():
		if node is MagnetSandChunk and not node.is_queued_for_deletion():
			var id := node.get_instance_id()
			active_chunks[id] = true
			if not _chunk_meshes_sent.has(id):
				_chunk_meshes_sent[id] = true
				stage.send_chunk_mesh(id, node._mesh_instance.mesh.surface_get_arrays(0), node._hull_points)
			snapshots.append([id, 7, node.global_transform, node.absorbed_energy, node.is_sonic_launch and node._is_launched, node._is_held])
	for id: int in _chunk_meshes_sent.keys():
		if not active_chunks.has(id):
			_chunk_meshes_sent.erase(id)
	return snapshots


func apply_snapshot(snapshots: Array) -> void:
	var seen := {}
	for state: Array in snapshots:
		var id: int = state[0]
		var kind: int = state[1]
		seen[id] = true
		if not _views.has(id):
			if kind == 7:
				continue
			_create_view(id, kind, state)
		var entry: Array = _views[id]
		entry[1] = state[2]
		var view: Node3D = entry[0]
		var visuals: Dictionary = entry[3]
		if kind <= 2:
			ArenaModels.update_overhead_bars(visuals, state[3], state[4])
			for plate: MeshInstance3D in visuals.get("armor_plates", []):
				plate.visible = state[4]
			_update_telegraph(entry, state[5])
		elif kind == 4:
			var pylon := view as ArenaPylon
			view.global_transform = state[2]
			if pylon.uses_left > state[3]:
				pylon.consume_use(pylon.uses_left - int(state[3]))
		elif kind == 7:
			if not view.visible:
				view.global_transform = state[2]
				view.show()
			var material: ShaderMaterial = visuals["material"]
			material.set_shader_parameter("chunk_absorbed_charge", state[3])
			material.set_shader_parameter("chunk_sonic_glow", 1.0 if state[4] else 0.0)
			MagnetSandChunk.apply_held_visibility(visuals["model"], state[5])
	for id: int in _views.keys():
		if not seen.has(id):
			var entry: Array = _views[id]
			# A reliably delivered chunk mesh may precede its first pose.
			if entry[2] == 7 and not entry[0].visible:
				entry[4] -= 1
				if entry[4] > 0:
					continue
			entry[0].queue_free()
			_views.erase(id)


func _create_view(id: int, kind: int, state: Array) -> void:
	var view := Node3D.new() if kind != 4 else ArenaPylon.new()
	var transform: Transform3D = state[2]
	add_child(view)
	view.global_transform = transform
	var visuals: Dictionary = {}
	match kind:
		0:
			visuals = ArenaModels.build_charger_jackal(view)
		1:
			visuals = ArenaModels.build_arrow_drone(view)
		2:
			visuals = ArenaModels.build_heavy_roller(view)
		3:
			visuals = ArenaModels.build_crystal(view, state[3])
		4:
			var pylon := view as ArenaPylon
			pylon.setup("replica_%d" % id, true, stage.sand, null)
			pylon.set_physics_process(false)
		5:
			ArenaModels.build_mag_bomb(view)
		6:
			ArenaModels.build_sand_canister(view)
		8:
			var dart := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(0.08, 0.08, 0.58)
			mesh.material = _unshaded(Color(1.0, 0.72, 0.28))
			dart.mesh = mesh
			view.add_child(dart)
	if kind == 0 or kind == 1:
		var beam := MeshInstance3D.new()
		var model := BoxMesh.new()
		model.size = Vector3(1, 1, 1)
		model.material = _unshaded(Color(1.0, 0.23, 0.18, 0.68))
		beam.mesh = model
		beam.hide()
		view.add_child(beam)
		visuals["beam"] = beam
	_views[id] = [view, transform, kind, visuals, 0]


func _update_telegraph(entry: Array, warning: Variant) -> void:
	var kind: int = entry[2]
	if kind == 2:
		return
	var beam: MeshInstance3D = entry[3]["beam"]
	var transform: Transform3D = entry[1]
	if kind == 0:
		beam.visible = warning == true
		beam.position = Vector3(0.0, 0.12, -8.5)
		beam.scale = Vector3(0.45, 0.05, 16.0)
		return
	beam.visible = warning is Vector3
	if beam.visible:
		var target := transform.affine_inverse() * (warning as Vector3)
		var direction := target.normalized()
		if direction.length_squared() > 0.0 and absf(direction.dot(Vector3.UP)) < 0.999:
			beam.transform = Transform3D(Basis.looking_at(direction), target * 0.5).scaled_local(Vector3(0.045, 0.045, target.length()))


func add_chunk(id: int, arrays: Array, hull: PackedVector3Array) -> void:
	if _views.has(id) or arrays.size() != Mesh.ARRAY_MAX or hull.is_empty():
		return
	var view := AnimatableBody3D.new()
	view.collision_layer = 0
	view.collision_mask = 0
	view.sync_to_physics = false
	var shape := CollisionShape3D.new()
	var convex := ConvexPolygonShape3D.new()
	convex.points = hull
	shape.shape = convex
	view.add_child(shape)
	var model := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	model.mesh = mesh
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/iron_sand.gdshader")
	material.set_shader_parameter("use_local_grain", true)
	model.material_override = material
	view.add_child(model)
	view.hide()
	add_child(view)
	_views[id] = [view, Transform3D.IDENTITY, 7, {"material": material, "model": model}, 30]


func interpolate_views(weight: float, delta: float) -> void:
	for entry: Array in _views.values():
		var view: Node3D = entry[0]
		var kind: int = entry[2]
		if kind == 4 or not view.visible:
			continue
		var target: Transform3D = entry[1]
		view.global_transform = view.global_transform.interpolate_with(target, weight)
		if kind == 3:
			var spin: Node3D = entry[3]["spin"]
			spin.rotate_y(delta * 2.4)
		elif kind == 7:
			view.collision_layer = 2


func _unshaded(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	if color.a < 1.0:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material
