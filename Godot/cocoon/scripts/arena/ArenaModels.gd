class_name ArenaModels
extends RefCounted

const UI = preload("res://scripts/CocoonUI.gd")


static func _make_pbr_mat(col: Color, metallic: float = 0.72, roughness: float = 0.36) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metallic
	m.roughness = roughness
	return m


static func _make_emissive_mat(col: Color, energy: float = 2.4, alpha: float = 1.0) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(col.r, col.g, col.b, alpha)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	if alpha < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func _add_cyl(parent: Node3D, top_r: float, bot_r: float, height: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, radial_segs: int = 12) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = height
	cm.radial_segments = radial_segs
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func _add_sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, segs: int = 18) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = segs
	sm.rings = maxi(segs / 2, 8)
	sm.material = mat
	mi.mesh = sm
	mi.position = pos
	parent.add_child(mi)
	return mi


static func _add_torus(parent: Node3D, inner_r: float, outer_r: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = inner_r
	tm.outer_radius = outer_r
	tm.rings = 24
	tm.ring_segments = 10
	tm.material = mat
	mi.mesh = tm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi


static func _attach_overhead_bars(parent: Node3D, y_offset: float, width: float, show_armor: bool) -> Dictionary:
	var rig: Node3D = Node3D.new()
	rig.name = "OverheadBars"
	rig.position = Vector3(0.0, y_offset, 0.0)
	parent.add_child(rig)

	var bg_mat: StandardMaterial3D = StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = UI.INK
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bg_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED

	var hp_bg: MeshInstance3D = MeshInstance3D.new()
	var hp_bgm: QuadMesh = QuadMesh.new()
	hp_bgm.size = Vector2(width + 0.08, 0.14)
	hp_bgm.material = bg_mat
	hp_bg.mesh = hp_bgm
	hp_bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(hp_bg)

	var hp_mat: StandardMaterial3D = StandardMaterial3D.new()
	hp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hp_mat.albedo_color = UI.DANGER
	hp_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED

	var hp_fill: MeshInstance3D = MeshInstance3D.new()
	var hp_fm: QuadMesh = QuadMesh.new()
	hp_fm.size = Vector2(width, 0.09)
	hp_fm.material = hp_mat
	hp_fill.mesh = hp_fm
	hp_fill.position = Vector3(0.0, 0.0, 0.01)
	hp_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(hp_fill)

	var armor_fill: MeshInstance3D = null
	var armor_bg: MeshInstance3D = null
	if show_armor:
		armor_bg = MeshInstance3D.new()
		var ab_m: QuadMesh = QuadMesh.new()
		ab_m.size = Vector2(width + 0.08, 0.10)
		ab_m.material = bg_mat
		armor_bg.mesh = ab_m
		armor_bg.position = Vector3(0.0, 0.15, 0.0)
		armor_bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rig.add_child(armor_bg)

		var armor_mat: StandardMaterial3D = StandardMaterial3D.new()
		armor_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		armor_mat.albedo_color = UI.AMBER
		armor_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED

		armor_fill = MeshInstance3D.new()
		var af_m: QuadMesh = QuadMesh.new()
		af_m.size = Vector2(width, 0.06)
		af_m.material = armor_mat
		armor_fill.mesh = af_m
		armor_fill.position = Vector3(0.0, 0.15, 0.01)
		armor_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rig.add_child(armor_fill)

	return {
		"bar_rig": rig,
		"hp_fill": hp_fill,
		"hp_mat": hp_mat,
		"armor_fill": armor_fill,
		"armor_bg": armor_bg,
		"bar_width": width,
	}


static func update_overhead_bars(bars: Dictionary, hp_ratio: float, armor_intact: bool = false) -> void:
	var hp_fill: MeshInstance3D = bars.get("hp_fill") as MeshInstance3D
	if hp_fill != null and is_instance_valid(hp_fill):
		var r: float = clampf(hp_ratio, 0.0, 1.0)
		hp_fill.scale.x = maxf(r, 0.001)
		hp_fill.visible = r > 0.005
		var w: float = float(bars.get("bar_width", 1.3))
		hp_fill.position.x = -w * 0.5 * (1.0 - r)
	var armor_fill: MeshInstance3D = bars.get("armor_fill") as MeshInstance3D
	var armor_bg: MeshInstance3D = bars.get("armor_bg") as MeshInstance3D
	if armor_fill != null and is_instance_valid(armor_fill):
		armor_fill.visible = armor_intact
	if armor_bg != null and is_instance_valid(armor_bg):
		armor_bg.visible = armor_intact


static func build_charger_jackal(root: Node3D) -> Dictionary:
	var pivot: Node3D = Node3D.new()
	pivot.name = "BodyPivot"
	root.add_child(pivot)

	var chassis_mat: StandardMaterial3D = _make_pbr_mat(Color(0.14, 0.16, 0.19), 0.78, 0.34)
	var trim_mat: StandardMaterial3D = _make_pbr_mat(Color(0.28, 0.31, 0.35), 0.85, 0.28)
	var rust_plate_mat: StandardMaterial3D = _make_pbr_mat(Color(0.42, 0.21, 0.15), 0.52, 0.55)
	var accent_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.58, 0.18), 2.4)

	# Segmented ribcage + thorax + haunches
	_add_box(pivot, Vector3(0.68, 0.44, 0.92), Vector3(0.0, 0.78, -0.20), chassis_mat)
	_add_box(pivot, Vector3(0.54, 0.38, 0.72), Vector3(0.0, 0.72, 0.48), chassis_mat, Vector3(-6.0, 0.0, 0.0))
	_add_box(pivot, Vector3(0.76, 0.14, 0.86), Vector3(0.0, 1.02, -0.18), trim_mat)
	_add_box(pivot, Vector3(0.64, 0.18, 0.16), Vector3(0.0, 0.76, 0.12), trim_mat)

	# Glowing chest magnetic turbine core + containment ring
	_add_sphere(pivot, 0.22, Vector3(0.0, 0.74, -0.56), accent_mat, 16)
	_add_torus(pivot, 0.23, 0.29, Vector3(0.0, 0.74, -0.58), trim_mat, Vector3(90.0, 0.0, 0.0))

	# Sloped shoulder pauldrons & flank vents
	for side: float in [-1.0, 1.0]:
		_add_box(pivot, Vector3(0.18, 0.34, 0.52), Vector3(side * 0.43, 0.86, -0.28), trim_mat, Vector3(8.0, 0.0, side * -18.0))
		_add_box(pivot, Vector3(0.12, 0.18, 0.38), Vector3(side * 0.36, 0.74, 0.46), trim_mat, Vector3(-8.0, 0.0, side * 12.0))
		_add_box(pivot, Vector3(0.05, 0.08, 0.44), Vector3(side * 0.37, 0.84, 0.02), accent_mat)

	# Armored ram-skull head + visor + dual forward ramming horns
	var head_grp: Node3D = Node3D.new()
	head_grp.position = Vector3(0.0, 0.96, -0.82)
	pivot.add_child(head_grp)
	_add_box(head_grp, Vector3(0.46, 0.32, 0.52), Vector3.ZERO, chassis_mat, Vector3(10.0, 0.0, 0.0))
	_add_box(head_grp, Vector3(0.38, 0.07, 0.10), Vector3(0.0, 0.03, -0.25), accent_mat)
	for side: float in [-1.0, 1.0]:
		_add_cyl(head_grp, 0.015, 0.075, 0.58, Vector3(side * 0.18, 0.08, -0.44), accent_mat, Vector3(-76.0, side * -8.0, 0.0), 10)
		_add_box(head_grp, Vector3(0.08, 0.16, 0.26), Vector3(side * 0.25, 0.10, -0.02), trim_mat, Vector3(14.0, 0.0, side * -20.0))

	# Removable heavy front armor plates (hide visually when armor shatters)
	var armor_plates: Array[MeshInstance3D] = []
	armor_plates.append(_add_box(head_grp, Vector3(0.52, 0.16, 0.46), Vector3(0.0, 0.19, -0.06), rust_plate_mat, Vector3(16.0, 0.0, 0.0)))
	armor_plates.append(_add_box(pivot, Vector3(0.58, 0.34, 0.16), Vector3(0.0, 0.74, -0.68), rust_plate_mat, Vector3(-12.0, 0.0, 0.0)))
	armor_plates.append(_add_box(pivot, Vector3(0.84, 0.20, 0.42), Vector3(0.0, 1.07, -0.32), rust_plate_mat, Vector3(8.0, 0.0, 0.0)))

	# 4 Dorsal EM Spine Fins
	for i: int in range(4):
		var z_off: float = -0.36 + float(i) * 0.32
		var h: float = 0.32 - float(i) * 0.04
		_add_box(pivot, Vector3(0.07, h, 0.14), Vector3(0.0, 1.12 + h * 0.35, z_off), accent_mat, Vector3(-18.0, 0.0, 0.0))

	# Segmented whip tail
	for i: int in range(3):
		_add_box(pivot, Vector3(0.11 - float(i) * 0.02, 0.10 - float(i) * 0.02, 0.28), Vector3(0.0, 0.78 + float(i) * 0.09, 0.92 + float(i) * 0.24), trim_mat, Vector3(22.0 + float(i) * 8.0, 0.0, 0.0))

	# 4 Articulated Legs (upper thigh + knee joint + lower shin + foot)
	var legs: Array[Node3D] = []
	var leg_coords: Array[Vector3] = [
		Vector3(-0.42, 0.72, -0.36),
		Vector3(0.42, 0.72, -0.36),
		Vector3(-0.36, 0.68, 0.56),
		Vector3(0.36, 0.68, 0.56),
	]
	for idx: int in range(leg_coords.size()):
		var hip: Node3D = Node3D.new()
		hip.position = leg_coords[idx]
		pivot.add_child(hip)
		_add_sphere(hip, 0.11, Vector3.ZERO, trim_mat, 10)
		_add_box(hip, Vector3(0.13, 0.36, 0.16), Vector3(0.0, -0.18, 0.04), chassis_mat, Vector3(-18.0, 0.0, 0.0))
		_add_sphere(hip, 0.085, Vector3(0.0, -0.34, 0.09), accent_mat, 8)
		_add_box(hip, Vector3(0.10, 0.38, 0.12), Vector3(0.0, -0.52, -0.02), trim_mat, Vector3(16.0, 0.0, 0.0))
		_add_box(hip, Vector3(0.16, 0.09, 0.24), Vector3(0.0, -0.68, -0.08), chassis_mat)
		legs.append(hip)

	var bars: Dictionary = _attach_overhead_bars(root, 1.85, 1.35, true)
	bars["pivot"] = pivot
	bars["head"] = head_grp
	bars["accent_mat"] = accent_mat
	bars["armor_plates"] = armor_plates
	bars["legs"] = legs
	return bars


static func build_arrow_drone(root: Node3D) -> Dictionary:
	var pivot: Node3D = Node3D.new()
	pivot.name = "BodyPivot"
	root.add_child(pivot)

	var hull_mat: StandardMaterial3D = _make_pbr_mat(Color(0.15, 0.18, 0.22), 0.80, 0.30)
	var trim_mat: StandardMaterial3D = _make_pbr_mat(Color(0.32, 0.36, 0.42), 0.88, 0.24)
	var accent_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.24, 0.18), 2.8)
	var thruster_mat: StandardMaterial3D = _make_emissive_mat(Color(0.25, 0.88, 1.0), 2.2)

	# Central faceted octagonal core + dorsal dome + twin sensor antennae
	_add_cyl(pivot, 0.44, 0.52, 0.42, Vector3.ZERO, hull_mat, Vector3.ZERO, 8)
	_add_cyl(pivot, 0.28, 0.42, 0.18, Vector3(0.0, 0.28, 0.0), trim_mat, Vector3.ZERO, 8)
	_add_cyl(pivot, 0.02, 0.03, 0.48, Vector3(-0.14, 0.48, 0.14), trim_mat, Vector3(15.0, 0.0, 10.0), 8)
	_add_cyl(pivot, 0.02, 0.03, 0.48, Vector3(0.14, 0.48, 0.14), trim_mat, Vector3(15.0, 0.0, -10.0), 8)

	# Front recessed crimson sensor optic + iris ring
	_add_sphere(pivot, 0.18, Vector3(0.0, 0.02, -0.44), accent_mat, 14)
	var iris_ring: MeshInstance3D = _add_torus(pivot, 0.18, 0.24, Vector3(0.0, 0.02, -0.46), trim_mat, Vector3(90.0, 0.0, 0.0))

	# Outer gyroscopic stabilizer ring with 4 weighted fin nodes
	var halo_ring: Node3D = Node3D.new()
	halo_ring.position = Vector3(0.0, 0.05, 0.0)
	pivot.add_child(halo_ring)
	_add_torus(halo_ring, 0.88, 0.96, Vector3.ZERO, trim_mat)
	for i: int in range(4):
		var ang: float = float(i) * PI * 0.5
		var p: Vector3 = Vector3(cos(ang) * 0.92, 0.0, sin(ang) * 0.92)
		_add_box(halo_ring, Vector3(0.18, 0.12, 0.26), p, accent_mat, Vector3(0.0, -rad_to_deg(ang), 0.0))

	# 4 Swept Pylon Arms + Thruster Ducts
	for i: int in range(4):
		var ang: float = deg_to_rad(45.0 + float(i) * 90.0)
		var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
		_add_box(pivot, Vector3(0.10, 0.10, 0.72), dir * 0.62 + Vector3(0.0, 0.04, 0.0), hull_mat, Vector3(0.0, -rad_to_deg(ang) + 90.0, 0.0))
		var pod: Node3D = Node3D.new()
		pod.position = dir * 0.96
		pivot.add_child(pod)
		_add_cyl(pod, 0.18, 0.22, 0.28, Vector3.ZERO, trim_mat, Vector3.ZERO, 12)
		_add_cyl(pod, 0.12, 0.06, 0.16, Vector3(0.0, -0.16, 0.0), thruster_mat, Vector3.ZERO, 10)

	# Underslung Twin-Rail Dart Cannon + glowing muzzle ring
	var cannon: Node3D = Node3D.new()
	cannon.position = Vector3(0.0, -0.34, -0.18)
	pivot.add_child(cannon)
	_add_box(cannon, Vector3(0.24, 0.18, 0.58), Vector3.ZERO, hull_mat)
	_add_box(cannon, Vector3(0.05, 0.05, 0.48), Vector3(-0.08, -0.02, -0.32), trim_mat)
	_add_box(cannon, Vector3(0.05, 0.05, 0.48), Vector3(0.08, -0.02, -0.32), trim_mat)
	var muzzle_node: Node3D = Node3D.new()
	muzzle_node.position = Vector3(0.0, -0.02, -0.58)
	cannon.add_child(muzzle_node)
	_add_torus(muzzle_node, 0.08, 0.12, Vector3.ZERO, accent_mat, Vector3(90.0, 0.0, 0.0))

	var bars: Dictionary = _attach_overhead_bars(root, 1.15, 1.25, false)
	bars["pivot"] = pivot
	bars["halo_ring"] = halo_ring
	bars["iris_ring"] = iris_ring
	bars["muzzle_node"] = muzzle_node
	bars["accent_mat"] = accent_mat
	return bars


static func build_heavy_roller(root: Node3D, sphere_radius: float = 1.12) -> Dictionary:
	var spin_root: Node3D = Node3D.new()
	spin_root.name = "SpinRoot"
	root.add_child(spin_root)

	var armor_mat: StandardMaterial3D = _make_pbr_mat(Color(0.16, 0.18, 0.22), 0.86, 0.32)
	var band_mat: StandardMaterial3D = _make_pbr_mat(Color(0.32, 0.35, 0.40), 0.90, 0.25)
	var spike_mat: StandardMaterial3D = _make_pbr_mat(Color(0.55, 0.58, 0.62), 0.92, 0.22)
	var core_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.54, 0.14), 2.5)

	# Forged core sphere
	_add_sphere(spin_root, sphere_radius * 0.94, Vector3.ZERO, armor_mat, 24)

	# 3 Orthogonal heavy riveted armor bands
	_add_torus(spin_root, sphere_radius * 0.88, sphere_radius * 1.02, Vector3.ZERO, band_mat)
	_add_torus(spin_root, sphere_radius * 0.88, sphere_radius * 1.02, Vector3.ZERO, band_mat, Vector3(90.0, 0.0, 0.0))
	_add_torus(spin_root, sphere_radius * 0.88, sphere_radius * 1.02, Vector3.ZERO, band_mat, Vector3(0.0, 0.0, 90.0))

	# Glowing furnace core vents peeking at 6 cardinal faces
	var vents: Array[Vector3] = [
		Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK
	]
	for v_dir: Vector3 in vents:
		_add_sphere(spin_root, 0.22, v_dir * (sphere_radius * 0.84), core_mat, 12)
		_add_torus(spin_root, 0.19, 0.25, v_dir * (sphere_radius * 0.92), band_mat, Vector3(90.0, 0.0, 0.0) if absf(v_dir.y) < 0.5 else Vector3.ZERO)

	# 12 Hardened demolition spikes around diagonal octahedron/cuboctahedron points
	var spike_dirs: Array[Vector3] = [
		Vector3(1, 1, 0).normalized(), Vector3(-1, 1, 0).normalized(),
		Vector3(1, -1, 0).normalized(), Vector3(-1, -1, 0).normalized(),
		Vector3(0, 1, 1).normalized(), Vector3(0, 1, -1).normalized(),
		Vector3(0, -1, 1).normalized(), Vector3(0, -1, -1).normalized(),
		Vector3(1, 0, 1).normalized(), Vector3(-1, 0, 1).normalized(),
		Vector3(1, 0, -1).normalized(), Vector3(-1, 0, -1).normalized(),
	]
	for s_dir: Vector3 in spike_dirs:
		var holder: Node3D = Node3D.new()
		holder.position = s_dir * (sphere_radius * 0.96)
		holder.basis = Basis.looking_at(s_dir, Vector3.UP if absf(s_dir.y) < 0.9 else Vector3.RIGHT)
		spin_root.add_child(holder)
		_add_cyl(holder, 0.14, 0.16, 0.08, Vector3(0.0, 0.0, -0.02), band_mat, Vector3(90.0, 0.0, 0.0), 8)
		_add_cyl(holder, 0.015, 0.11, 0.30, Vector3(0.0, 0.0, -0.18), spike_mat, Vector3(90.0, 0.0, 0.0), 8)

	var bars: Dictionary = _attach_overhead_bars(root, sphere_radius + 0.95, 1.55, false)
	bars["spin_root"] = spin_root
	bars["core_mat"] = core_mat
	return bars


static func build_power_pylon(root: Node3D, is_portable: bool, power_radius: float = 4.6) -> Dictionary:
	var pylon_mat: StandardMaterial3D = _make_pbr_mat(Color(0.15, 0.19, 0.24), 0.78, 0.34)
	var trim_mat: StandardMaterial3D = _make_pbr_mat(Color(0.32, 0.38, 0.44), 0.86, 0.26)
	var energy_mat: StandardMaterial3D = _make_emissive_mat(Color(0.24, 0.92, 1.0), 3.0)
	var gold_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.78, 0.26), 2.4)

	var rot_crown: Node3D = Node3D.new()
	var scale_h: float = 0.48 if is_portable else 1.0

	if not is_portable:
		# Monumental Tesla Obelisk Pylon (~6.4m tall)
		_add_cyl(root, 1.05, 1.28, 0.55, Vector3(0.0, 0.275, 0.0), pylon_mat, Vector3.ZERO, 8)
		_add_cyl(root, 0.92, 1.04, 0.22, Vector3(0.0, 0.66, 0.0), gold_mat, Vector3.ZERO, 8)
		for i: int in range(3):
			var ang: float = float(i) * TAU / 3.0
			var leg_dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
			_add_box(root, Vector3(0.24, 2.2, 0.36), leg_dir * 0.72 + Vector3(0.0, 1.1, 0.0), trim_mat, Vector3(0.0, -rad_to_deg(ang) + 90.0, 20.0))

		_add_cyl(root, 0.38, 0.52, 4.6, Vector3(0.0, 2.75, 0.0), pylon_mat, Vector3.ZERO, 8)
		_add_cyl(root, 0.22, 0.24, 4.3, Vector3(0.0, 3.0, 0.0), energy_mat, Vector3.ZERO, 12)
		for ring_y: float in [1.9, 3.05, 4.2]:
			_add_torus(root, 0.44, 0.56, Vector3(0.0, ring_y, 0.0), energy_mat)

		rot_crown.position = Vector3(0.0, 5.25, 0.0)
		root.add_child(rot_crown)
		_add_torus(rot_crown, 0.68, 0.78, Vector3.ZERO, trim_mat)
		_add_sphere(rot_crown, 0.32, Vector3(0.0, 0.28, 0.0), energy_mat, 14)
		for i: int in range(3):
			var ang: float = float(i) * TAU / 3.0
			_add_box(rot_crown, Vector3(0.12, 0.78, 0.16), Vector3(cos(ang) * 0.62, 0.35, sin(ang) * 0.62), trim_mat, Vector3(0.0, -rad_to_deg(ang), -18.0))
	else:
		# Portable Tripod Field Pylon (~2.4m tall)
		for i: int in range(3):
			var ang: float = float(i) * TAU / 3.0
			var leg_dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
			_add_box(root, Vector3(0.12, 0.95, 0.14), leg_dir * 0.38 + Vector3(0.0, 0.42, 0.0), trim_mat, Vector3(0.0, -rad_to_deg(ang) + 90.0, 24.0))
		_add_cyl(root, 0.24, 0.30, 1.55, Vector3(0.0, 1.10, 0.0), pylon_mat, Vector3.ZERO, 8)
		_add_cyl(root, 0.14, 0.14, 1.35, Vector3(0.0, 1.25, 0.0), energy_mat, Vector3.ZERO, 10)
		_add_torus(root, 0.28, 0.35, Vector3(0.0, 1.0, 0.0), energy_mat)
		_add_torus(root, 0.24, 0.31, Vector3(0.0, 1.5, 0.0), gold_mat)

		rot_crown.position = Vector3(0.0, 2.05, 0.0)
		root.add_child(rot_crown)
		_add_torus(rot_crown, 0.36, 0.43, Vector3.ZERO, energy_mat)
		_add_sphere(rot_crown, 0.18, Vector3.ZERO, energy_mat, 12)

	# Ground radius indicator ring
	var ring_mat: StandardMaterial3D = _make_emissive_mat(Color(0.24, 0.92, 1.0), 1.4, 0.35)
	_add_torus(root, maxf(power_radius - 0.10, 0.5), power_radius, Vector3(0.0, 0.12, 0.0), ring_mat)

	var light: OmniLight3D = OmniLight3D.new()
	light.position = Vector3(0.0, 5.2 * scale_h, 0.0)
	light.light_color = Color(0.28, 0.92, 1.0)
	light.light_energy = 2.6 if not is_portable else 1.8
	light.omni_range = 10.5 if not is_portable else 6.8
	root.add_child(light)

	return {
		"rot_crown": rot_crown,
		"energy_mat": energy_mat,
		"light": light,
	}


static func build_mag_bomb(root: Node3D) -> Dictionary:
	var body_mat: StandardMaterial3D = _make_pbr_mat(Color(0.16, 0.18, 0.22), 0.84, 0.32)
	var core_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.36, 0.16), 3.0)
	_add_cyl(root, 0.26, 0.26, 0.22, Vector3.ZERO, body_mat, Vector3.ZERO, 8)
	_add_sphere(root, 0.17, Vector3.ZERO, core_mat, 12)
	var ring: MeshInstance3D = _add_torus(root, 0.26, 0.32, Vector3.ZERO, core_mat)
	for i: int in range(4):
		var ang: float = float(i) * PI * 0.5 + PI * 0.25
		_add_box(root, Vector3(0.09, 0.26, 0.09), Vector3(cos(ang) * 0.24, 0.0, sin(ang) * 0.24), body_mat)
	return {"ring": ring, "core_mat": core_mat}


static func build_sand_canister(root: Node3D) -> Dictionary:
	var tank_mat: StandardMaterial3D = _make_pbr_mat(Color(0.24, 0.28, 0.33), 0.82, 0.34)
	var seal_mat: StandardMaterial3D = _make_emissive_mat(Color(0.24, 0.90, 1.0), 2.5)
	_add_cyl(root, 0.18, 0.18, 0.52, Vector3.ZERO, tank_mat, Vector3(90.0, 0.0, 0.0), 12)
	_add_torus(root, 0.17, 0.22, Vector3(0.0, 0.0, 0.15), seal_mat, Vector3(90.0, 0.0, 0.0))
	_add_torus(root, 0.17, 0.22, Vector3(0.0, 0.0, -0.15), seal_mat, Vector3(90.0, 0.0, 0.0))
	_add_sphere(root, 0.16, Vector3(0.0, 0.0, -0.25), seal_mat, 10)
	return {"seal_mat": seal_mat}


static func build_crystal(root: Node3D, tier: int = 0) -> Dictionary:
	var shard_col: Color = Color(0.24, 0.92, 1.0)
	var scale_mult: float = 1.0
	if tier == 1:
		shard_col = Color(0.58, 0.48, 1.0)
		scale_mult = 1.18
	elif tier >= 2:
		shard_col = Color(1.0, 0.78, 0.26)
		scale_mult = 1.35

	var ore_mat: StandardMaterial3D = _make_pbr_mat(Color(0.18, 0.20, 0.24), 0.65, 0.55)
	var cry_mat: StandardMaterial3D = _make_emissive_mat(shard_col, 2.5)

	var spin: Node3D = Node3D.new()
	spin.scale = Vector3.ONE * scale_mult
	root.add_child(spin)

	_add_cyl(spin, 0.18, 0.24, 0.12, Vector3(0.0, -0.16, 0.0), ore_mat, Vector3.ZERO, 6)
	_add_cyl(spin, 0.02, 0.13, 0.56, Vector3(0.0, 0.08, 0.0), cry_mat, Vector3.ZERO, 6)
	_add_cyl(spin, 0.015, 0.08, 0.34, Vector3(-0.11, 0.0, 0.06), cry_mat, Vector3(14.0, 0.0, 22.0), 6)
	_add_cyl(spin, 0.015, 0.08, 0.30, Vector3(0.11, -0.02, -0.05), cry_mat, Vector3(-16.0, 0.0, -24.0), 6)
	return {"spin": spin, "mat": cry_mat}


static func build_arena_architecture(root: Node3D) -> void:
	var wall_mat: StandardMaterial3D = _make_pbr_mat(Color(0.13, 0.16, 0.19), 0.58, 0.55)
	var rib_mat: StandardMaterial3D = _make_pbr_mat(Color(0.22, 0.26, 0.30), 0.78, 0.40)
	var beacon_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.48, 0.18), 2.2)
	var cyan_trim: StandardMaterial3D = _make_emissive_mat(Color(0.24, 0.86, 1.0), 1.8)

	# Four perimeter walls with StaticBody3D collision (Layer 1)
	var wall_specs: Array[Dictionary] = [
		{"pos": Vector3(0.0, 1.4, -24.75), "size": Vector3(50.2, 4.2, 0.8), "along_x": true},
		{"pos": Vector3(0.0, 1.4, 24.75), "size": Vector3(50.2, 4.2, 0.8), "along_x": true},
		{"pos": Vector3(-24.75, 1.4, 0.0), "size": Vector3(0.8, 4.2, 50.2), "along_x": false},
		{"pos": Vector3(24.75, 1.4, 0.0), "size": Vector3(0.8, 4.2, 50.2), "along_x": false},
	]
	for spec: Dictionary in wall_specs:
		var pos: Vector3 = spec["pos"]
		var sz: Vector3 = spec["size"]
		var sb: StaticBody3D = StaticBody3D.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		sb.position = pos
		sb.add_to_group("arena_walls")
		root.add_child(sb)

		var col: CollisionShape3D = CollisionShape3D.new()
		var bshape: BoxShape3D = BoxShape3D.new()
		bshape.size = Vector3(sz.x, 8.0, sz.z)
		col.shape = bshape
		col.position = Vector3(0.0, 1.5, 0.0)
		sb.add_child(col)

		_add_box(sb, sz, Vector3.ZERO, wall_mat)
		var trim_sz: Vector3 = Vector3(sz.x, 0.16, sz.z + 0.12) if spec["along_x"] else Vector3(sz.x + 0.12, 0.16, sz.z)
		_add_box(sb, trim_sz, Vector3(0.0, sz.y * 0.44, 0.0), cyan_trim)

		for offset: float in [-16.0, -8.0, 8.0, 16.0]:
			var rib_pos: Vector3 = Vector3(offset, 0.0, 0.0) if spec["along_x"] else Vector3(0.0, 0.0, offset)
			var rib_sz: Vector3 = Vector3(0.75, 4.6, 1.35) if spec["along_x"] else Vector3(1.35, 4.6, 0.75)
			_add_box(sb, rib_sz, rib_pos, rib_mat)

	# 4 Corner Foundry Watch-Towers
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var tower: Node3D = Node3D.new()
			tower.position = Vector3(sx * 25.0, 0.0, sz * 25.0)
			root.add_child(tower)
			_add_box(tower, Vector3(2.8, 10.5, 2.8), Vector3(0.0, 4.6, 0.0), wall_mat)
			_add_box(tower, Vector3(3.1, 0.5, 3.1), Vector3(0.0, 9.5, 0.0), rib_mat)
			_add_box(tower, Vector3(1.8, 0.35, 1.8), Vector3(0.0, 10.2, 0.0), beacon_mat)

	# 4 Cardinal Spawn Gate Arches
	var gates: Array[Dictionary] = [
		{"pos": Vector3(0.0, 0.0, -24.1), "rot": 0.0},
		{"pos": Vector3(0.0, 0.0, 24.1), "rot": 180.0},
		{"pos": Vector3(-24.1, 0.0, 0.0), "rot": 90.0},
		{"pos": Vector3(24.1, 0.0, 0.0), "rot": -90.0},
	]
	for g: Dictionary in gates:
		var gate: Node3D = Node3D.new()
		gate.position = g["pos"]
		gate.rotation_degrees = Vector3(0.0, float(g["rot"]), 0.0)
		root.add_child(gate)
		_add_box(gate, Vector3(0.65, 3.6, 0.75), Vector3(-2.4, 1.8, 0.0), rib_mat)
		_add_box(gate, Vector3(0.65, 3.6, 0.75), Vector3(2.4, 1.8, 0.0), rib_mat)
		_add_box(gate, Vector3(5.6, 0.55, 0.85), Vector3(0.0, 3.7, 0.0), rib_mat)
		_add_box(gate, Vector3(4.2, 0.14, 0.22), Vector3(0.0, 3.45, 0.38), beacon_mat)


static func build_held_item_viewmodel(item_key: String) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Held_" + item_key
	var chassis_mat: StandardMaterial3D = _make_pbr_mat(Color(0.18, 0.22, 0.27), 0.82, 0.32)
	var trim_mat: StandardMaterial3D = _make_pbr_mat(Color(0.35, 0.40, 0.46), 0.88, 0.24)
	var cyan_mat: StandardMaterial3D = _make_emissive_mat(Color(0.24, 0.92, 1.0), 2.6)
	var gold_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.76, 0.24), 2.4)
	var bomb_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.36, 0.16), 2.8)

	match item_key:
		"pylon":
			for i: int in range(3):
				var ang: float = float(i) * TAU / 3.0
				var leg_dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
				_add_box(root, Vector3(0.016, 0.095, 0.018), leg_dir * 0.036 + Vector3(0.0, -0.045, 0.0), trim_mat, Vector3(0.0, -rad_to_deg(ang) + 90.0, 24.0))
			_add_cyl(root, 0.028, 0.034, 0.14, Vector3(0.0, 0.01, 0.0), chassis_mat, Vector3.ZERO, 8)
			_add_torus(root, 0.032, 0.040, Vector3(0.0, 0.01, 0.0), cyan_mat)
			_add_torus(root, 0.028, 0.036, Vector3(0.0, 0.055, 0.0), gold_mat)
			_add_sphere(root, 0.022, Vector3(0.0, 0.095, 0.0), cyan_mat, 10)
			root.rotation_degrees = Vector3(10.0, -18.0, 0.0)
		"bomb":
			_add_cyl(root, 0.072, 0.072, 0.062, Vector3.ZERO, chassis_mat, Vector3(25.0, 0.0, 15.0), 8)
			_add_sphere(root, 0.048, Vector3.ZERO, bomb_mat, 12)
			_add_torus(root, 0.072, 0.088, Vector3.ZERO, bomb_mat, Vector3(38.0, 18.0, 0.0))
			for i: int in range(4):
				var ang: float = float(i) * PI * 0.5 + PI * 0.25
				_add_box(root, Vector3(0.024, 0.072, 0.024), Vector3(cos(ang) * 0.068, 0.0, sin(ang) * 0.068), trim_mat)
		"canister":
			_add_cyl(root, 0.045, 0.045, 0.16, Vector3.ZERO, chassis_mat, Vector3(72.0, -15.0, 0.0), 12)
			_add_torus(root, 0.043, 0.054, Vector3(-0.012, 0.016, -0.045), cyan_mat, Vector3(72.0, -15.0, 0.0))
			_add_torus(root, 0.043, 0.054, Vector3(0.012, -0.016, 0.045), cyan_mat, Vector3(72.0, -15.0, 0.0))
			_add_sphere(root, 0.036, Vector3(-0.020, 0.025, -0.075), cyan_mat, 10)
		"shield":
			_add_cyl(root, 0.052, 0.052, 0.14, Vector3.ZERO, cyan_mat, Vector3(12.0, 0.0, -12.0), 6)
			_add_cyl(root, 0.062, 0.062, 0.032, Vector3(0.012, 0.062, -0.012), trim_mat, Vector3(12.0, 0.0, -12.0), 6)
			_add_cyl(root, 0.062, 0.062, 0.032, Vector3(-0.012, -0.062, 0.012), trim_mat, Vector3(12.0, 0.0, -12.0), 6)
			_add_torus(root, 0.054, 0.066, Vector3.ZERO, gold_mat, Vector3(12.0, 0.0, -12.0))

	return root


static func build_pylon_placement_ghost(power_radius: float = 4.2) -> Node3D:
	var ghost: Node3D = Node3D.new()
	ghost.name = "PylonPlacementGhost"
	var holo_mat: StandardMaterial3D = _make_emissive_mat(Color(0.28, 0.94, 1.0), 2.0, 0.48)
	var col_mi: MeshInstance3D = _add_cyl(ghost, 0.24, 0.30, 1.65, Vector3(0.0, 0.95, 0.0), holo_mat, Vector3.ZERO, 8)
	col_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var orb_mi: MeshInstance3D = _add_sphere(ghost, 0.22, Vector3(0.0, 2.0, 0.0), holo_mat, 12)
	orb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ring_mi: MeshInstance3D = _add_torus(ghost, maxf(power_radius - 0.12, 0.5), power_radius, Vector3(0.0, 0.14, 0.0), holo_mat)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ghost


static func build_fodder_bot(root: Node3D) -> Dictionary:
	var pivot: Node3D = Node3D.new()
	pivot.name = "BodyPivot"
	root.add_child(pivot)

	var chassis_mat: StandardMaterial3D = _make_pbr_mat(Color(0.16, 0.19, 0.23), 0.72, 0.42)
	var trim_mat: StandardMaterial3D = _make_pbr_mat(Color(0.30, 0.34, 0.39), 0.80, 0.34)
	var core_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.62, 0.22), 2.4)

	var shell := _add_sphere(pivot, 0.25, Vector3(0.0, 0.22, 0.0), chassis_mat)
	shell.scale = Vector3(0.84, 0.44, 1.0)
	for z: float in [0.08, 0.15]:
		var plate := _add_sphere(pivot, 0.18, Vector3(0.0, 0.24, z), trim_mat)
		plate.scale = Vector3(1.0, 0.48, 0.42)
	_add_box(pivot, Vector3(0.15, 0.035, 0.035), Vector3(0.0, 0.21, -0.25), core_mat)

	var legs: Array[Node3D] = []
	for side: float in [-1.0, 1.0]:
		_add_box(pivot, Vector3(0.04, 0.05, 0.12), Vector3(side * 0.09, 0.17, -0.25), trim_mat, Vector3(0.0, side * 15.0, 0.0))
		for z: float in [-0.15, 0.0, 0.15]:
			var leg := Node3D.new()
			leg.position = Vector3(side * 0.22, 0.16, z)
			pivot.add_child(leg)
			_add_box(leg, Vector3(0.14, 0.045, 0.045), Vector3(side * 0.025, -0.035, 0.0), trim_mat, Vector3(0.0, 0.0, -side * 32.0))
			_add_box(leg, Vector3(0.045, 0.10, 0.04), Vector3(side * 0.08, -0.10, 0.0), chassis_mat)
			legs.append(leg)

	var bars: Dictionary = _attach_overhead_bars(root, 0.84, 0.56, false)
	bars["pivot"] = pivot
	bars["core_mat"] = core_mat
	bars["legs"] = legs
	return bars


static func build_compact_arena_architecture(root: Node3D, half_size: float = 12.5) -> void:
	var wall_mat: StandardMaterial3D = _make_pbr_mat(Color(0.14, 0.17, 0.20), 0.58, 0.54)
	var rib_mat: StandardMaterial3D = _make_pbr_mat(Color(0.24, 0.28, 0.33), 0.78, 0.38)
	var cyan_trim: StandardMaterial3D = _make_emissive_mat(Color(0.24, 0.88, 1.0), 1.9)
	var beacon_mat: StandardMaterial3D = _make_emissive_mat(Color(1.0, 0.52, 0.18), 2.2)

	var wall_t: float = 0.8
	var offset: float = half_size + wall_t * 0.5
	var span: float = half_size * 2.0 + wall_t * 2.0
	var wall_h: float = 4.4

	var wall_specs: Array[Dictionary] = [
		{"pos": Vector3(0.0, 1.4, -offset), "size": Vector3(span, wall_h, wall_t), "along_x": true},
		{"pos": Vector3(0.0, 1.4, offset), "size": Vector3(span, wall_h, wall_t), "along_x": true},
		{"pos": Vector3(-offset, 1.4, 0.0), "size": Vector3(wall_t, wall_h, span), "along_x": false},
		{"pos": Vector3(offset, 1.4, 0.0), "size": Vector3(wall_t, wall_h, span), "along_x": false},
	]
	for spec: Dictionary in wall_specs:
		var pos: Vector3 = spec["pos"]
		var sz: Vector3 = spec["size"]
		var sb: StaticBody3D = StaticBody3D.new()
		sb.collision_layer = 1
		sb.collision_mask = 0
		sb.position = pos
		sb.add_to_group("arena_walls")
		root.add_child(sb)

		var col: CollisionShape3D = CollisionShape3D.new()
		var bshape: BoxShape3D = BoxShape3D.new()
		bshape.size = Vector3(sz.x, 9.0, sz.z)
		col.shape = bshape
		col.position = Vector3(0.0, 2.0, 0.0)
		sb.add_child(col)

		_add_box(sb, sz, Vector3.ZERO, wall_mat)
		var trim_sz: Vector3 = Vector3(sz.x, 0.14, sz.z + 0.10) if spec["along_x"] else Vector3(sz.x + 0.10, 0.14, sz.z)
		_add_box(sb, trim_sz, Vector3(0.0, sz.y * 0.45, 0.0), cyan_trim)

		var rib_span: float = maxf(half_size - 4.0, 0.0)
		var rib_step_count: int = int(floor(rib_span / 6.0))
		for k: int in range(-rib_step_count, rib_step_count + 1):
			var rib_off: float = float(k) * 6.0
			if absf(rib_off) >= half_size:
				continue
			var rib_pos: Vector3 = Vector3(rib_off, 0.0, 0.0) if spec["along_x"] else Vector3(0.0, 0.0, rib_off)
			var rib_sz: Vector3 = Vector3(0.45, wall_h + 0.25, 1.15) if spec["along_x"] else Vector3(1.15, wall_h + 0.25, 0.45)
			_add_box(sb, rib_sz, rib_pos, rib_mat)

	for sx: float in [-1.0, 1.0]:
		for sz_i: float in [-1.0, 1.0]:
			var tower: Node3D = Node3D.new()
			tower.position = Vector3(sx * offset, 0.0, sz_i * offset)
			root.add_child(tower)
			_add_box(tower, Vector3(1.8, 7.2, 1.8), Vector3(0.0, 2.8, 0.0), wall_mat)
			_add_box(tower, Vector3(2.0, 0.35, 2.0), Vector3(0.0, 6.4, 0.0), rib_mat)
			_add_box(tower, Vector3(1.1, 0.25, 1.1), Vector3(0.0, 6.8, 0.0), beacon_mat)
