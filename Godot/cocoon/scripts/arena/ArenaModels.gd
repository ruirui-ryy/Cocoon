class_name ArenaModels
extends RefCounted

const INK := Color(0.035, 0.05, 0.07, 0.85)
const DANGER := Color(1.0, 0.30, 0.22)
const AMBER := Color(1.0, 0.68, 0.28)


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


static func build_arena_console(root: Node3D) -> Dictionary:
	var dark_steel := _make_pbr_mat(Color(0.11, 0.13, 0.16), 0.78, 0.42)
	var mid_steel := _make_pbr_mat(Color(0.24, 0.27, 0.32), 0.85, 0.30)
	var brass_trim := _make_pbr_mat(Color(0.56, 0.38, 0.22), 0.82, 0.34)
	var glass_screen := _make_emissive_mat(Color(0.22, 0.86, 1.0), 1.8, 0.38)
	glass_screen.cull_mode = BaseMaterial3D.CULL_DISABLED
	var cyan_glow := _make_emissive_mat(Color(0.28, 0.92, 1.0), 3.2)
	var amber_glow := _make_emissive_mat(Color(1.0, 0.64, 0.24), 2.8)

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	var plinth := CylinderShape3D.new()
	plinth.radius = 2.5
	plinth.height = 1.2
	var plinth_collision := CollisionShape3D.new()
	plinth_collision.shape = plinth
	plinth_collision.position.y = 0.05
	body.add_child(plinth_collision)
	var pedestal := BoxShape3D.new()
	pedestal.size = Vector3(1.6, 1.6, 1.3)
	var pedestal_collision := CollisionShape3D.new()
	pedestal_collision.shape = pedestal
	pedestal_collision.position.y = 1.4
	body.add_child(pedestal_collision)

	_add_cyl(body, 2.65, 3.2, 1.10, Vector3(0, 0.05, 0), dark_steel, Vector3.ZERO, 8)
	_add_cyl(body, 2.05, 2.25, 0.38, Vector3(0, 0.78, 0), mid_steel, Vector3.ZERO, 8)
	_add_cyl(body, 2.10, 2.15, 0.08, Vector3(0, 0.98, 0), brass_trim, Vector3.ZERO, 8)
	for index in range(4):
		var fin := Node3D.new()
		fin.rotation_degrees.y = 45.0 + index * 90.0
		body.add_child(fin)
		var rib := _add_box(fin, Vector3(0.36, 0.85, 1.15), Vector3(0, 0.50, 2.35), mid_steel, Vector3(-24, 0, 0))
		_add_box(rib, Vector3(0.10, 0.65, 0.06), Vector3(0, 0, 0.58), amber_glow)

	_add_cyl(body, 0.56, 0.89, 1.04, Vector3(0, 1.45, 0), dark_steel, Vector3(0, 45, 0), 4)
	var desk := Node3D.new()
	desk.position = Vector3(0, 1.42, 0.42)
	desk.rotation_degrees.x = -28.0
	body.add_child(desk)
	_add_box(desk, Vector3(1.66, 0.19, 0.94), Vector3.ZERO, dark_steel)
	for side: float in [-1.0, 1.0]:
		_add_box(body, Vector3(0.18, 0.79, 0.70), Vector3(side * 0.59, 1.43, -0.03), mid_steel, Vector3(0, 0, side * 11.0))
		_add_box(body, Vector3(0.045, 0.54, 0.035), Vector3(side * 0.57, 1.45, 0.33), cyan_glow, Vector3(0, 0, side * 11.0))
		_add_cyl(body, 0.10, 0.14, 0.54, Vector3(side * 0.69, 1.27, -0.35), brass_trim)
		_add_cyl(body, 0.065, 0.065, 0.44, Vector3(side * 0.69, 1.66, -0.35), mid_steel)
		_add_box(desk, Vector3(0.07, 0.23, 0.95), Vector3(side * 0.82, 0, 0), brass_trim)
		_add_box(desk, Vector3(1.55, 0.04, 0.06), Vector3(0, 0.11, side * 0.44), brass_trim)
		var prong := _add_box(body, Vector3(0.16, 0.66, 0.20), Vector3(side * 0.92, 1.88, 0.28), mid_steel, Vector3(0, 0, side * 16.0))
		_add_box(prong, Vector3(0.20, 0.12, 0.24), Vector3(0, 0.35, 0), amber_glow)
	for index in range(4):
		_add_box(desk, Vector3(0.15, 0.018, 0.24), Vector3(-0.54 + index * 0.22, 0.105, 0.09), cyan_glow)
	_add_box(desk, Vector3(0.30, 0.018, 0.045), Vector3(0.47, 0.105, -0.22), amber_glow)

	var holo_screen := Node3D.new()
	holo_screen.position = Vector3(0, 2.28, 0.25)
	holo_screen.rotation_degrees.x = -12.0
	root.add_child(holo_screen)
	var quad := QuadMesh.new()
	quad.size = Vector2(1.65, 0.92)
	quad.material = glass_screen
	var screen := MeshInstance3D.new()
	screen.mesh = quad
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo_screen.add_child(screen)
	for side: float in [-1.0, 1.0]:
		_add_box(holo_screen, Vector3(1.69, 0.024, 0.028), Vector3(0, side * 0.46, 0), cyan_glow)
		_add_box(holo_screen, Vector3(0.024, 0.92, 0.028), Vector3(side * 0.825, 0, 0), brass_trim)
	for index in range(3):
		var width := 1.12 - index * 0.23
		_add_box(holo_screen, Vector3(width, 0.026, 0.014), Vector3(-0.66 + width * 0.5, 0.23 - index * 0.19, 0.022), cyan_glow)

	var beacon_center := Vector3(0, 3.65, -0.05)
	var outer_ring := Node3D.new()
	outer_ring.position = beacon_center
	root.add_child(outer_ring)
	var tilted_ring := _add_torus(outer_ring, 1.22, 1.34, Vector3.ZERO, cyan_glow, Vector3(18, 0, 12))
	for index in range(4):
		var angle := index * TAU / 4.0
		var marker_position := Vector3(cos(angle), 0, sin(angle)) * 1.28
		_add_box(tilted_ring, Vector3(0.23, 0.14, 0.23), marker_position, brass_trim, Vector3(0, 45, 0))
	var inner_ring := Node3D.new()
	inner_ring.position = beacon_center
	root.add_child(inner_ring)
	_add_torus(inner_ring, 0.82, 0.92, Vector3.ZERO, amber_glow, Vector3(-24, 0, -18))

	var holo_core := Node3D.new()
	holo_core.position = beacon_center
	root.add_child(holo_core)
	_add_box(holo_core, Vector3(0.42, 0.42, 0.42), Vector3.ZERO, cyan_glow, Vector3(35.26, 0, 45))
	_add_box(holo_core, Vector3(0.21, 0.21, 0.64), Vector3.ZERO, amber_glow, Vector3(35.26, 90, 45))
	var beam_mat := _make_emissive_mat(Color(0.28, 0.92, 1.0), 1.2, 0.18)
	var beam := _add_cyl(root, 0.042, 0.085, 3.4, Vector3(0, 3.5, -0.05), beam_mat)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var beacon_light := OmniLight3D.new()
	beacon_light.position = Vector3(0, 2.8, 0.3)
	beacon_light.light_color = Color(0.32, 0.90, 1.0)
	beacon_light.light_energy = 1.8
	beacon_light.omni_range = 9.0
	root.add_child(beacon_light)
	return {
		"root": root,
		"outer_ring": outer_ring,
		"inner_ring": inner_ring,
		"holo_core": holo_core,
		"holo_screen": holo_screen,
		"holo_core_base_y": 3.65,
		"holo_screen_base_y": 2.28,
		"beacon_light": beacon_light,
	}


static func _attach_overhead_bars(parent: Node3D, y_offset: float, width: float, show_armor: bool) -> Dictionary:
	var rig: Node3D = Node3D.new()
	rig.name = "OverheadBars"
	rig.position = Vector3(0.0, y_offset, 0.0)
	parent.add_child(rig)

	var bg_mat: StandardMaterial3D = StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = INK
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
	hp_mat.albedo_color = DANGER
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
		armor_mat.albedo_color = AMBER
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
		for z: float in [-0.15, 0.15]:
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


static func build_heavy_beetle(root: Node3D) -> Dictionary:
	var frame := _make_pbr_mat(Color(0.13, 0.15, 0.19), 0.83, 0.36)
	var armor := _make_pbr_mat(Color(0.29, 0.055, 0.075), 0.77, 0.29)
	var core := _make_emissive_mat(Color(1.0, 0.28, 0.09), 3.3)
	var hull := _add_sphere(root, 0.49, Vector3(0.0, 0.47, 0.04), frame)
	hull.scale = Vector3(1.08, 0.62, 1.14)
	_add_cyl(root, 0.13, 0.13, 0.09, Vector3(0.0, 0.48, -0.48), core, Vector3(90.0, 0.0, 0.0), 8)

	var legs: Array[Node3D] = []
	for side: float in [-1.0, 1.0]:
		_add_box(root, Vector3(0.39, 0.17, 0.68), Vector3(side * 0.24, 0.68, 0.10), armor, Vector3(8.0, side * 10.0, -side * 18.0))
		_add_box(root, Vector3(0.20, 0.21, 0.46), Vector3(side * 0.29, 0.37, -0.55), frame, Vector3(-8.0, side * 19.0, 0.0))
		for z: float in [-0.29, 0.0, 0.29]:
			var leg := Node3D.new()
			leg.position = Vector3(side * 0.38, 0.32, z)
			root.add_child(leg)
			_add_box(leg, Vector3(0.28, 0.10, 0.12), Vector3(side * 0.09, 0.0, 0.0), armor, Vector3(0.0, 0.0, side * 22.0))
			_add_box(leg, Vector3(0.11, 0.31, 0.11), Vector3(side * 0.19, -0.16, 0.0), frame, Vector3(0.0, 0.0, side * 20.0))
			legs.append(leg)
	var bars := _attach_overhead_bars(root, 1.35, 0.94, false)
	bars["core_mat"] = core
	bars["legs"] = legs
	return bars


static func build_flying_wasp(root: Node3D) -> Dictionary:
	var titanium := _make_pbr_mat(Color(0.12, 0.16, 0.23), 0.83, 0.28)
	var core := _make_emissive_mat(Color(0.35, 0.85, 1.0), 3.0)
	var violet := _make_emissive_mat(Color(0.60, 0.27, 1.0), 2.8)
	var fuselage := _add_cyl(root, 0.12, 0.23, 0.68, Vector3(0.0, 0.34, 0.0), titanium, Vector3(90.0, 0.0, 0.0), 6)
	fuselage.scale = Vector3(0.88, 1.0, 0.74)
	_add_box(root, Vector3(0.21, 0.09, 0.05), Vector3(0.0, 0.35, -0.35), core)
	_add_torus(root, 0.075, 0.13, Vector3(0.0, 0.15, 0.24), violet, Vector3(24.0, 0.0, 0.0))

	var wings: Array[Node3D] = []
	for side: float in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.position = Vector3(side * 0.15, 0.38, 0.04)
		root.add_child(wing)
		var blade := _add_box(wing, Vector3(0.52, 0.035, 0.16), Vector3(side * 0.20, 0.0, 0.12), violet, Vector3(0.0, -side * 29.0, 0.0))
		_add_box(blade, Vector3(0.40, 0.032, 0.025), Vector3(0.025 * side, 0.018, -0.053), core)
		wings.append(wing)
	var bars := _attach_overhead_bars(root, 0.85, 0.60, false)
	bars["core_mat"] = core
	bars["legs"] = wings
	return bars
