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
