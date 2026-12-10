class_name ArenaVFX
extends RefCounted



enum DamageType { PHYSICAL = 0, ELECTRIC = 1, EXPLOSIVE = 2 }


static func spawn_lightning_arc(parent: Node, from_pos: Vector3, to_pos: Vector3, color: Color = Color(0.32, 0.94, 1.0), duration: float = 0.28) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var tree: SceneTree = parent.get_tree()
	if tree == null:
		return

	var mesh: ImmediateMesh = ImmediateMesh.new()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 3.5

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

	var span: Vector3 = to_pos - from_pos
	var dist: float = span.length()
	var segs: int = 10
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()

	var pts: Array[Vector3] = []
	for i: int in range(segs + 1):
		var t: float = float(i) / float(segs)
		var base_p: Vector3 = from_pos.lerp(to_pos, t)
		if i > 0 and i < segs:
			var jitter: float = clampf(dist * 0.08, 0.15, 0.55)
			base_p += Vector3(rng.randf_range(-jitter, jitter), rng.randf_range(-jitter * 0.7, jitter), rng.randf_range(-jitter, jitter))
		pts.append(base_p)

	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var cam: Camera3D = parent.get_viewport().get_camera_3d() if parent.get_viewport() != null else null
	var view_dir: Vector3 = -cam.global_transform.basis.z if cam != null else Vector3.UP
	for i: int in range(pts.size()):
		var tang: Vector3 = (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side: Vector3 = tang.cross(view_dir).normalized()
		if side.length_squared() < 0.01:
			side = Vector3.RIGHT
		var w: float = 0.065 if (i > 0 and i < segs) else 0.025
		mesh.surface_add_vertex(pts[i] + side * w)
		mesh.surface_add_vertex(pts[i] - side * w)
	mesh.surface_end()

	_spawn_spark_burst(parent, to_pos, color, 16, 5.5, 0.35)
	var cleanup := mi.create_tween()
	cleanup.tween_interval(duration)
	cleanup.tween_callback(mi.queue_free)


static func spawn_shockwave_ring(parent: Node, pos: Vector3, max_radius: float, color: Color, duration: float = 0.36, normal: Vector3 = Vector3.ZERO) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var tree: SceneTree = parent.get_tree()
	if tree == null:
		return

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, minf(color.a, 0.9))

	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.78
	torus.outer_radius = 1.0
	torus.rings = 32
	torus.ring_segments = 8
	torus.material = mat

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = torus
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	if normal.is_zero_approx():
		mi.global_position = pos + Vector3.UP * 0.15
	else:
		mi.global_position = pos
		mi.global_basis = Basis(Quaternion(Vector3.UP, normal.normalized()))
	mi.scale = Vector3(0.35, 0.35, 0.35)

	var tw: Tween = mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(max_radius, 0.35, max_radius), duration).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(mat, "albedo_color:a", 0.0, duration)
	tw.chain().tween_callback(mi.queue_free)

	_spawn_spark_burst(parent, pos, color, 24, clampf(max_radius * 1.4, 4.0, 9.0), 0.45)


static func spawn_armor_shatter(parent: Node, pos: Vector3, away_dir: Vector3) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	_spawn_spark_burst(parent, pos, Color(0.95, 0.55, 0.22), 20, 7.5, 0.65, away_dir)


static var _hit_flash_materials: Dictionary = {}


static func flash_hit_node(target: Node, color: Color = Color(1.0, 0.96, 0.90), duration: float = 0.08) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree():
		return
	var mat: StandardMaterial3D = _hit_flash_materials.get(color)
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = color
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 2.8
		_hit_flash_materials[color] = mat
	var seq := int(target.get_meta("_hit_flash_seq", 0)) + 1
	target.set_meta("_hit_flash_seq", seq)
	var meshes: Array[MeshInstance3D] = []
	var candidates := target.find_children("*", "MeshInstance3D", true, false)
	if target is MeshInstance3D:
		candidates.append(target)
	for child in candidates:
		var mi := child as MeshInstance3D
		var material := mi.material_override as BaseMaterial3D
		if material != null and (material.no_depth_test or material.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED):
			continue
		mi.material_overlay = mat
		meshes.append(mi)
	await target.get_tree().create_timer(duration).timeout
	if is_instance_valid(target) and target.get_meta("_hit_flash_seq") == seq:
		for mi in meshes:
			if is_instance_valid(mi):
				mi.material_overlay = null


static func spawn_enemy_hit_sparks(parent: Node, pos: Vector3, away_dir: Vector3, color: Color = Color(1.0, 0.85, 0.45), count: int = 7) -> void:
	_spawn_spark_burst(parent, pos, color, count, 8.5, 0.28, away_dir)


static func _spawn_spark_burst(parent: Node, pos: Vector3, color: Color, amount: int, speed: float, lifetime: float, bias_dir: Vector3 = Vector3.UP) -> void:
	var tree: SceneTree = parent.get_tree()
	if tree == null:
		return
	var p: CPUParticles3D = CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.94
	p.amount = amount
	p.lifetime = lifetime
	p.emitting = true
	p.direction = bias_dir.normalized() if bias_dir.length_squared() > 0.01 else Vector3.UP
	p.spread = 85.0
	p.initial_velocity_min = speed * 0.45
	p.initial_velocity_max = speed
	p.gravity = Vector3(0.0, -9.8, 0.0)

	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(0.11, 0.11, 0.11)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.4
	bm.material = mat
	p.mesh = bm

	parent.add_child(p)
	p.global_position = pos
	var cleanup := p.create_tween()
	cleanup.tween_interval(lifetime + 0.2)
	cleanup.tween_callback(p.queue_free)



static func get_damage_color(dmg_type: int) -> Color:
	match dmg_type:
		DamageType.ELECTRIC:
			return Color("#78e3de")
		DamageType.EXPLOSIVE:
			return Color("#ff9184")
		_:
			return Color("#edf4f3")


static func spawn_damage_number(parent: Node, pos: Vector3, amount: float, dmg_type: int = DamageType.PHYSICAL, big_hit: bool = false) -> Label3D:
	if parent == null or not is_instance_valid(parent):
		return null

	var lbl: Label3D = Label3D.new()
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.text = "%d" % maxi(int(round(amount)), 1)
	lbl.font_size = 64
	var is_big: bool = big_hit or amount >= 95.0
	lbl.pixel_size = 0.0195 if is_big else 0.0155
	lbl.modulate = get_damage_color(dmg_type)
	lbl.outline_size = 10
	lbl.outline_modulate = Color(0.03, 0.05, 0.08, 0.92)

	var jitter: Vector3 = Vector3(randf_range(-0.35, 0.35), 0.0, randf_range(-0.35, 0.35))
	parent.add_child(lbl)
	lbl.global_position = pos + jitter
	lbl.scale = Vector3.ONE * (1.55 if is_big else 1.38)

	var tw: Tween = lbl.create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "scale", Vector3.ONE, 0.11).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(lbl, "global_position:y", pos.y + 1.55, 0.85).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.30).set_delay(0.55)
	tw.chain().tween_callback(lbl.queue_free)
	return lbl


static func spawn_floating_label(parent: Node, pos: Vector3, text: String, color: Color, scale_mult: float = 1.0) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var lbl: Label3D = Label3D.new()
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.text = text
	lbl.modulate = color
	lbl.pixel_size = 0.0085 * scale_mult
	lbl.outline_size = 10
	lbl.outline_modulate = Color(0.03, 0.05, 0.08, 0.92)
	parent.add_child(lbl)
	lbl.global_position = pos

	var tw: Tween = lbl.create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "global_position:y", pos.y + 1.35, 0.95).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.95).set_delay(0.25)
	tw.chain().tween_callback(lbl.queue_free)


static func spawn_detonation_beam(parent: Node, from_pos: Vector3, to_pos: Vector3, color: Color = Color(0.38, 0.92, 1.0), duration: float = 0.14) -> void:
	if not is_instance_valid(parent) or from_pos.distance_to(to_pos) < 0.6:
		return
	var tang := from_pos.direction_to(to_pos)
	var cam := parent.get_viewport().get_camera_3d() if parent.get_viewport() != null else null
	var view_dir := cam.global_position.direction_to(from_pos.lerp(to_pos, 0.5)) if cam != null else Vector3.UP
	var side := tang.cross(view_dir)
	if side.length_squared() < 0.001:
		side = tang.cross(Vector3.UP)
	if side.length_squared() < 0.001:
		side = Vector3.RIGHT
	side = side.normalized()

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 4.0
	var im := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for core: bool in [false, true]:
		var start_width := 0.024 if core else 0.075
		var end_width := 0.036 if core else 0.115
		var start_l := mi.to_local(from_pos - side * start_width)
		var start_r := mi.to_local(from_pos + side * start_width)
		var end_l := mi.to_local(to_pos - side * end_width)
		var end_r := mi.to_local(to_pos + side * end_width)
		im.surface_set_color(Color(0.92, 0.99, 1.0, 0.95) if core else Color(color, 0.55))
		for vertex: Vector3 in [start_l, start_r, end_r, start_l, end_r, end_l]:
			im.surface_add_vertex(vertex)
	im.surface_end()
	var tween := mi.create_tween().set_parallel(true)
	tween.tween_property(mat, "albedo_color:a", 0.0, duration)
	tween.tween_property(mat, "emission_energy_multiplier", 0.0, duration)
	tween.chain().tween_callback(mi.queue_free)


static func spawn_acoustic_dome(parent: Node, pos: Vector3, max_radius: float, color: Color = Color(0.26, 0.90, 1.0), duration: float = 0.44) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(color.r, color.g, color.b, 0.24)
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 24
	sphere.rings = 12
	sphere.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = sphere
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * 0.4
	var tw := mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(mi, "scale", Vector3.ONE * max_radius, duration).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_EXPO)
	tw.tween_property(mat, "albedo_color:a", 0.0, duration).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


static func spawn_planted_pike(parent: Node, pos: Vector3, normal: Vector3, color: Color = Color(0.26, 0.92, 1.0), duration: float = 0.65) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = pos
	var up := normal.normalized() if not normal.is_zero_approx() else Vector3.UP
	root.global_basis = Basis(Quaternion(Vector3.UP, up))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(color.r, color.g, color.b, 0.92)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.045
	shaft.bottom_radius = 0.015
	shaft.height = 2.4
	shaft.radial_segments = 8
	shaft.material = mat
	var shaft_mi := MeshInstance3D.new()
	shaft_mi.mesh = shaft
	shaft_mi.position.y = 1.1
	shaft_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shaft_mi)
	for side in [-1.0, 1.0]:
		var tine := BoxMesh.new()
		tine.size = Vector3(0.05, 0.85, 0.05)
		tine.material = mat
		var tine_mi := MeshInstance3D.new()
		tine_mi.mesh = tine
		tine_mi.position = Vector3(side * 0.16, 1.85, 0.0)
		tine_mi.rotation_degrees.z = -side * 10.0
		tine_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(tine_mi)
	var tw := root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(root, "scale", Vector3(1.18, 1.05, 1.18), 0.12).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, duration).set_delay(0.18)
	tw.chain().tween_callback(root.queue_free)


static func spawn_gravity_well(parent: Node, pos: Vector3, radius: float = 11.0, height: float = 15.0, color: Color = Color(1.0, 0.45, 0.18), duration: float = 0.58) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var col_mat := StandardMaterial3D.new()
	col_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	col_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	col_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	col_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	col_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	col_mat.albedo_color = Color(color.r, color.g, color.b, 0.16)
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius * 0.92
	cyl.height = height
	cyl.radial_segments = 28
	cyl.cap_top = false
	cyl.cap_bottom = false
	cyl.material = col_mat
	var col_mi := MeshInstance3D.new()
	col_mi.mesh = cyl
	col_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(col_mi)
	col_mi.global_position = pos + Vector3.UP * (height * 0.5)
	var tw := col_mi.create_tween()
	tw.set_parallel(true)
	tw.tween_property(col_mi, "scale", Vector3(1.06, 0.15, 1.06), duration).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(col_mi, "global_position:y", pos.y + 1.0, duration).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(col_mat, "albedo_color:a", 0.0, duration)
	tw.chain().tween_callback(col_mi.queue_free)

	for i in range(4):
		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ring_mat.albedo_color = Color(color.r, color.g, color.b, 0.78)
		var torus := TorusMesh.new()
		torus.inner_radius = 0.90
		torus.outer_radius = 1.0
		torus.rings = 28
		torus.ring_segments = 6
		torus.material = ring_mat
		var rmi := MeshInstance3D.new()
		rmi.mesh = torus
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(rmi)
		var start_y := pos.y + height * (0.28 + 0.24 * float(i))
		rmi.global_position = Vector3(pos.x, start_y, pos.z)
		rmi.scale = Vector3(radius, 0.35, radius)
		var rtw := rmi.create_tween()
		rtw.set_parallel(true)
		rtw.tween_property(rmi, "global_position:y", pos.y + 0.2, 0.30 + 0.06 * float(i)).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
		rtw.tween_property(rmi, "scale", Vector3(radius * 0.45, 0.25, radius * 0.45), 0.30 + 0.06 * float(i))
		rtw.tween_property(ring_mat, "albedo_color:a", 0.0, 0.34 + 0.06 * float(i))
		rtw.chain().tween_callback(rmi.queue_free)

	spawn_shockwave_ring(parent, pos + Vector3.UP * 0.2, 10.0, Color(1.0, 0.76, 0.28, 0.92), 0.45)


static func spawn_tangent_jet(parent: Node, pos: Vector3, jet_dir: Vector3, color: Color = Color(0.28, 0.94, 1.0), duration: float = 0.32) -> void:
	if parent == null or not is_instance_valid(parent) or jet_dir.is_zero_approx():
		return
	var dir := jet_dir.normalized()
	for i in range(3):
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(color.r, color.g, color.b, 0.85)
		var torus := TorusMesh.new()
		torus.inner_radius = 0.76
		torus.outer_radius = 1.0
		torus.rings = 22
		torus.ring_segments = 6
		torus.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = torus
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		mi.global_position = pos + dir * (0.45 * float(i))
		mi.global_basis = Basis(Quaternion(Vector3.UP, dir))
		mi.scale = Vector3(0.45 + 0.2 * float(i), 0.35, 0.45 + 0.2 * float(i))
		var tw := mi.create_tween()
		tw.set_parallel(true)
		tw.tween_property(mi, "global_position", pos + dir * (3.2 + 1.8 * float(i)), duration).set_ease(Tween.EASE_OUT)
		tw.tween_property(mi, "scale", Vector3(1.8 + 0.55 * float(i), 0.25, 1.8 + 0.55 * float(i)), duration).set_ease(Tween.EASE_OUT)
		tw.tween_property(mat, "albedo_color:a", 0.0, duration)
		tw.chain().tween_callback(mi.queue_free)
	_spawn_spark_burst(parent, pos, color, 16, 12.0, 0.32, dir)


static func spawn_repulsor_bounce(parent: Node, pos: Vector3, normal: Vector3, color: Color = Color(0.96, 0.24, 0.90), duration: float = 0.34) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var dir := normal.normalized() if not normal.is_zero_approx() else Vector3.UP
	for i in range(3):
		var offset := dir * (0.12 + 0.65 * float(i))
		spawn_shockwave_ring(parent, pos + offset, 1.8 + 1.15 * float(i), color, duration + 0.06 * float(i), dir)


static func spawn_polarity_detonation(parent: Node, pos: Vector3, radius: float = 9.0) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var amber := Color(1.0, 0.62, 0.16, 0.95)
	var magenta := Color(0.95, 0.24, 0.92, 0.95)
	spawn_acoustic_dome(parent, pos, radius, magenta, 0.38)
	spawn_shockwave_ring(parent, pos, radius, amber, 0.36, Vector3.UP)
	spawn_shockwave_ring(parent, pos, radius * 0.88, magenta, 0.42, Vector3(0.45, 0.8, 0.35).normalized())
	for i in range(5):
		var ang := TAU * float(i) / 5.0
		var tip := pos + Vector3(cos(ang) * radius * 0.72, 1.2 + sin(ang * 2.0) * 1.1, sin(ang) * radius * 0.72)
		spawn_lightning_arc(parent, pos, tip, amber if i % 2 == 0 else magenta, 0.26)
