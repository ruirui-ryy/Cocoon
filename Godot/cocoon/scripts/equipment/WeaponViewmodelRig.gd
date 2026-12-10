extends Node3D

const KINETIC := &"kinetic_cannon"
const RESONANCE_PIKE := &"resonance_pike"
const HARDENING := &"hardening_gun"
const MAGNETIC := &"magnetic_gun"
const SAND_SCULPTOR := &"sand_sculptor_gun"
const CORE_SHATTER := &"core_shatter_boost"
const CORE_RECOIL := &"core_recoil_slide"
const CORE_WAVE := &"core_wave_surf"
const CORE_VAULT := &"core_resonant_vault"

var sand_spraying := false
var recoil_armed := false
var _active_core := CORE_SHATTER
var _pike_prongs: Array[Node3D] = []
var _pike_rings: Array[Node3D] = []
var _pike_crystal: Node3D
var _pike_core_mat: StandardMaterial3D
var _pike_accent_mat: StandardMaterial3D
var _reflow_pivot: Node3D
var _reflow_shards: Array[MeshInstance3D] = []
var _reflow_mat: StandardMaterial3D
var _anvil_proj: Node3D
var _anvil_ring: MeshInstance3D
var _anvil_core_mat: StandardMaterial3D
var _sand_emitter: StandardMaterial3D
var _sand_nozzle_rings: Array[Node3D] = []
var _sand_nozzle_angle := 0.0
var _storm_orb: Node3D
var _storm_core: MeshInstance3D
var _storm_core_material: StandardMaterial3D
var _storm_rings: Array[MeshInstance3D] = []
var _storm_field_shell: MeshInstance3D
var _storm_field_rings: MeshInstance3D
var _storm_lines := ImmediateMesh.new()
var _storm_line_material: StandardMaterial3D

var _requested_weapon := KINETIC
var _shown_weapon := KINETIC
var _deployment := 0.0
var _time := 0.0
var _pose_action := 0.0
var _coil_speed := 1.0
var _coil_angle := 0.0
var _models: Dictionary = {}
var _muzzles: Dictionary = {}
var _jaws: Array[Node3D] = []
var _mag_coils: Array[Node3D] = []
var _forge_core: StandardMaterial3D
var _mag_core: StandardMaterial3D
var _field: MeshInstance3D
var _beam := ImmediateMesh.new()
var _beam_instance: MeshInstance3D
var _beam_outer: StandardMaterial3D
var _beam_inner: StandardMaterial3D

var _shoulder_rig: Node3D
var _shoulder_barrel: Node3D
var _shoulder_core_mat: StandardMaterial3D
var _shoulder_ring_pivots: Array[Node3D] = []
var _shoulder_fins: Array[MeshInstance3D] = []
var _shoulder_recoil: float = 0.0
var _shoulder_charge_visual: float = 0.0

func _shoulder_part(mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, parent: Node3D = null) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if parent == null:
		_shoulder_rig.add_child(mi)
	else:
		parent.add_child(mi)
	return mi


func _build_shoulder_cannon() -> void:
	_shoulder_rig = Node3D.new()
	_shoulder_rig.name = "ShoulderCannonRig"
	_shoulder_rig.position = Vector3(-0.63, -0.73, -0.38)
	_shoulder_rig.rotation = Vector3(-0.54, 0.30, 0.36)
	_shoulder_rig.scale = Vector3.ONE * 0.62
	_shoulder_rig.visible = false
	add_child(_shoulder_rig)

	var dark: StandardMaterial3D = StandardMaterial3D.new()
	dark.albedo_color = Color(0.075, 0.088, 0.11)
	dark.metallic = 0.88
	dark.roughness = 0.28

	var steel: StandardMaterial3D = StandardMaterial3D.new()
	steel.albedo_color = Color(0.215, 0.245, 0.285)
	steel.metallic = 0.94
	steel.roughness = 0.22

	var rubber: StandardMaterial3D = StandardMaterial3D.new()
	rubber.albedo_color = Color(0.035, 0.04, 0.05)
	rubber.roughness = 0.78

	_shoulder_core_mat = StandardMaterial3D.new()
	_shoulder_core_mat.albedo_color = Color(0.30, 0.88, 1.0)
	_shoulder_core_mat.emission_enabled = true
	_shoulder_core_mat.emission = Color(0.30, 0.88, 1.0)
	_shoulder_core_mat.emission_energy_multiplier = 2.2

	# Hydraulic folding mount, anchored off the left edge of the frame.
	var hub_mesh: CylinderMesh = CylinderMesh.new()
	hub_mesh.top_radius = 0.042
	hub_mesh.bottom_radius = 0.042
	hub_mesh.height = 0.06
	hub_mesh.radial_segments = 18
	_shoulder_part(hub_mesh, steel, Vector3(-0.058, -0.052, 0.09), Vector3(0.0, 0.0, 90.0))

	var arm_mesh: BoxMesh = BoxMesh.new()
	arm_mesh.size = Vector3(0.05, 0.048, 0.22)
	_shoulder_part(arm_mesh, dark, Vector3(-0.048, -0.018, 0.015), Vector3(0.0, 14.0, 0.0))

	var brace_mesh: BoxMesh = BoxMesh.new()
	brace_mesh.size = Vector3(0.02, 0.11, 0.05)
	_shoulder_part(brace_mesh, steel, Vector3(-0.082, -0.062, 0.105), Vector3(0.0, 0.0, -20.0))

	var cable_mesh: CylinderMesh = CylinderMesh.new()
	cable_mesh.top_radius = 0.011
	cable_mesh.bottom_radius = 0.011
	cable_mesh.height = 0.14
	cable_mesh.radial_segments = 10
	_shoulder_part(cable_mesh, rubber, Vector3(-0.072, -0.058, 0.135), Vector3(0.0, 0.0, 68.0))

	# Receivers: two stacked plates read as a heavy breech.
	var receiver_mesh: BoxMesh = BoxMesh.new()
	receiver_mesh.size = Vector3(0.155, 0.125, 0.30)
	_shoulder_part(receiver_mesh, dark, Vector3.ZERO)

	var breech_mesh: BoxMesh = BoxMesh.new()
	breech_mesh.size = Vector3(0.125, 0.098, 0.035)
	_shoulder_part(breech_mesh, steel, Vector3(0.0, 0.0, 0.158))

	var rail_mesh: BoxMesh = BoxMesh.new()
	rail_mesh.size = Vector3(0.05, 0.018, 0.33)
	_shoulder_part(rail_mesh, steel, Vector3(0.0, 0.073, -0.012))

	var sight_mesh: BoxMesh = BoxMesh.new()
	sight_mesh.size = Vector3(0.028, 0.026, 0.05)
	_shoulder_part(sight_mesh, dark, Vector3(0.0, 0.094, -0.12))

	for side: float in [-1.0, 1.0]:
		var plate_mesh: BoxMesh = BoxMesh.new()
		plate_mesh.size = Vector3(0.012, 0.085, 0.235)
		_shoulder_part(plate_mesh, steel, Vector3(0.083 * side, 0.0, -0.012))

	var canister_mesh: CylinderMesh = CylinderMesh.new()
	canister_mesh.top_radius = 0.028
	canister_mesh.bottom_radius = 0.028
	canister_mesh.height = 0.13
	canister_mesh.radial_segments = 14
	_shoulder_part(canister_mesh, rubber, Vector3(0.0, -0.079, -0.145), Vector3(90.0, 0.0, 0.0))

	# Barrel shroud with ribs, then the sliding inner barrel that compresses on charge.
	var shroud_mesh: CylinderMesh = CylinderMesh.new()
	shroud_mesh.top_radius = 0.05
	shroud_mesh.bottom_radius = 0.054
	shroud_mesh.height = 0.29
	shroud_mesh.radial_segments = 20
	_shoulder_part(shroud_mesh, dark, Vector3(0.0, 0.006, -0.31), Vector3(90.0, 0.0, 0.0))

	for i: int in range(3):
		var rib_mesh: BoxMesh = BoxMesh.new()
		rib_mesh.size = Vector3(0.112, 0.014, 0.018)
		_shoulder_part(rib_mesh, steel, Vector3(0.0, 0.006, -0.235 - 0.075 * float(i)))

	_shoulder_barrel = Node3D.new()
	_shoulder_barrel.name = "Barrel"
	_shoulder_barrel.position = Vector3(0.0, 0.006, -0.44)
	_shoulder_rig.add_child(_shoulder_barrel)

	var tube_mesh: CylinderMesh = CylinderMesh.new()
	tube_mesh.top_radius = 0.030
	tube_mesh.bottom_radius = 0.032
	tube_mesh.height = 0.22
	tube_mesh.radial_segments = 18
	_shoulder_part(tube_mesh, steel, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), _shoulder_barrel)

	var brake_mesh: CylinderMesh = CylinderMesh.new()
	brake_mesh.top_radius = 0.058
	brake_mesh.bottom_radius = 0.05
	brake_mesh.height = 0.055
	brake_mesh.radial_segments = 18
	_shoulder_part(brake_mesh, dark, Vector3(0.0, 0.0, -0.115), Vector3(90.0, 0.0, 0.0), _shoulder_barrel)

	for vent: float in [-1.0, 1.0]:
		var vent_mesh: BoxMesh = BoxMesh.new()
		vent_mesh.size = Vector3(0.09, 0.012, 0.03)
		_shoulder_part(vent_mesh, steel, Vector3(0.0, 0.032 * vent, -0.118), Vector3.ZERO, _shoulder_barrel)

	# Segmented accelerator coils: low ring count so the spin actually reads.
	for i: int in range(3):
		var pivot: Node3D = Node3D.new()
		pivot.name = "Coil%d" % i
		pivot.position = Vector3(0.0, 0.006, -0.275 - 0.062 * float(i))
		_shoulder_rig.add_child(pivot)
		var torus: TorusMesh = TorusMesh.new()
		torus.inner_radius = 0.052
		torus.outer_radius = 0.063
		torus.rings = 6
		torus.ring_segments = 10
		_shoulder_part(torus, _shoulder_core_mat, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), pivot)
		_shoulder_ring_pivots.append(pivot)

	# Heat fins: open outward as the capacitors fill.
	for side: float in [-1.0, 1.0]:
		for i: int in range(3):
			var fin_mesh: BoxMesh = BoxMesh.new()
			fin_mesh.size = Vector3(0.011, 0.058, 0.095)
			var fin: MeshInstance3D = _shoulder_part(fin_mesh, steel, Vector3(0.09 * side, -0.004, -0.09 - 0.078 * float(i)))
			fin.set_meta("side", side)
			_shoulder_fins.append(fin)

	# Exposed capacitor core behind the side plate.
	var core_mesh: BoxMesh = BoxMesh.new()
	core_mesh.size = Vector3(0.018, 0.052, 0.12)
	_shoulder_part(core_mesh, _shoulder_core_mat, Vector3(0.086, 0.014, -0.03))

	var core_glow_mesh: BoxMesh = BoxMesh.new()
	core_glow_mesh.size = Vector3(0.006, 0.016, 0.09)
	_shoulder_part(core_glow_mesh, _shoulder_core_mat, Vector3(0.095, 0.014, -0.03))



func _update_kinetic(delta: float, is_sliding: bool, charge_ratio: float, action: float) -> void:
	var d: float = _deployment
	var e: float = d * d * (3.0 - 2.0 * d)

	_shoulder_charge_visual = lerpf(_shoulder_charge_visual, charge_ratio, minf(1.0, 14.0 * delta))
	var c: float = _shoulder_charge_visual

	var jitter_amp: float = 0.014 * pow(c, 1.5) * e
	var jitter: Vector3 = Vector3(
		sin(_time * 97.0), cos(_time * 113.0), sin(_time * 137.0)
	) * jitter_amp

	# Keep the folding motion below the sightline during weapon swaps.
	var p_stow: Vector3 = Vector3(-0.63, -0.73, -0.38)
	var p_ctrl: Vector3 = Vector3(-0.76, -0.48, -0.49)
	var p_front: Vector3 = Vector3(-0.64, -0.26 + 0.13 * action, -0.57)
	var q0: Vector3 = p_stow.lerp(p_ctrl, e)
	var q1: Vector3 = p_ctrl.lerp(p_front, e)
	var target_pos: Vector3 = q0.lerp(q1, e) + jitter
	target_pos.y += sin(_time * 2.8) * 0.009 * e
	target_pos.z += 0.16 * _shoulder_recoil * e
	_shoulder_rig.position = target_pos

	var slide_roll: float = deg_to_rad(-8.0) if is_sliding else 0.0
	var rot_stow := Vector3(-0.54, 0.30, 0.36)
	var rot_front := Vector3(-0.02, -0.20, 0.05)
	var target_rot: Vector3 = rot_stow.lerp(rot_front, e)
	target_rot.x -= 0.18 * _shoulder_recoil * e
	target_rot.z += slide_roll
	_shoulder_rig.rotation = target_rot

	if _shoulder_barrel != null:
		_shoulder_barrel.position.z = lerpf(_shoulder_barrel.position.z, -0.44 + 0.06 * c, minf(1.0, 16.0 * delta))

	var coil_spin: float = (2.0 + 22.0 * c) * delta
	for pivot: Node3D in _shoulder_ring_pivots:
		if is_instance_valid(pivot):
			pivot.rotate_z(coil_spin)

	for fin: MeshInstance3D in _shoulder_fins:
		if not is_instance_valid(fin):
			continue
		var side: float = float(fin.get_meta("side", 1.0))
		fin.rotation.z = lerpf(fin.rotation.z, side * deg_to_rad(30.0) * c, minf(1.0, 12.0 * delta))

	if _shoulder_core_mat != null:
		var is_recoil_core := _active_core == CORE_RECOIL
		var cold: Color = Color(0.24, 0.94, 1.0) if is_recoil_core else Color(1.0, 0.56, 0.14)
		var hot: Color = Color(0.76, 0.98, 1.0) if is_recoil_core else Color(1.0, 0.34, 0.08)
		var over: Color = Color(0.95, 1.0, 1.0) if is_recoil_core else Color(1.0, 0.94, 0.72)
		var col: Color = cold.lerp(hot, clampf(c * 1.35, 0.0, 1.0))
		if c > 0.75:
			col = col.lerp(over, clampf((c - 0.75) / 0.25, 0.0, 1.0))
		var armed_pulse: float = (0.85 + 0.55 * sin(_time * 10.0)) if (is_recoil_core and recoil_armed) else 0.0
		_shoulder_core_mat.albedo_color = col
		_shoulder_core_mat.emission = col
		_shoulder_core_mat.emission_energy_multiplier = lerpf(1.9, 7.6, c) + 1.5 * _shoulder_recoil + armed_pulse
		if is_recoil_core and recoil_armed:
			for pivot: Node3D in _shoulder_ring_pivots:
				if is_instance_valid(pivot):
					pivot.rotate_z(7.0 * delta)



func _ready() -> void:
	_build_shoulder_cannon()
	_models[KINETIC] = _shoulder_rig
	_build_resonance_pike()
	_build_hardening_gun()
	_build_magnetic_gun()
	_build_sand_sculptor()
	_build_reflow_shards()
	_build_storm()
	_build_anvil_projectile()
	_beam_outer = _material(Color(0.54, 0.18, 1.0, 0.62), 0.0, 1.0, 1.9)
	_beam_outer.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_inner = _material(Color(0.86, 0.68, 1.0), 0.0, 1.0, 4.2)
	for material: StandardMaterial3D in [_beam_outer, _beam_inner]:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_instance = MeshInstance3D.new()
	_beam_instance.mesh = _beam
	_beam_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_instance.hide()
	add_child(_beam_instance)
	_beam_instance.top_level = true
	_beam_instance.global_transform = Transform3D.IDENTITY
	_show_weapon(_requested_weapon)


func set_weapon(weapon_id: StringName) -> void:
	if weapon_id in [KINETIC, RESONANCE_PIKE, HARDENING, MAGNETIC, SAND_SCULPTOR]:
		_requested_weapon = weapon_id
		if _deployment <= 0.0 and not _models.is_empty():
			_show_weapon(weapon_id)


func set_weapon_core(core_id: StringName) -> void:
	_active_core = core_id


func trigger_recoil(power: float) -> void:
	if _shown_weapon != _requested_weapon:
		_show_weapon(_requested_weapon)
	_shoulder_recoil = 0.65 + clampf(power, 0.0, 1.0) * 0.65


func get_muzzle_world_pos() -> Vector3:
	if _requested_weapon == KINETIC and _deployment > 0.25:
		return _shoulder_barrel.to_global(Vector3(0.0, 0.0, -0.14))
	var muzzle: Node3D = _muzzles.get(_requested_weapon)
	if muzzle != null and _shown_weapon == _requested_weapon and _deployment > 0.4:
		return muzzle.global_position
	return to_global(Vector3(-0.58, -0.22, -0.96))


func update_rig(delta: float, armed: bool, is_sliding: bool, charge_ratio: float, is_charging: bool, is_tethering: bool, tether_tension: float) -> void:
	_time += delta
	visible = armed
	var deploying := armed and _requested_weapon == _shown_weapon
	_deployment = move_toward(_deployment, 1.0 if deploying else 0.0, delta * (7.8 if deploying else 10.0))
	if _deployment <= 0.0 and _requested_weapon != _shown_weapon:
		_show_weapon(_requested_weapon)
	var action := is_charging or is_tethering or _shoulder_recoil > 0.05
	_pose_action = lerpf(_pose_action, float(action), 1.0 - exp(-12.0 * delta))
	if _shown_weapon == KINETIC:
		_update_kinetic(delta, is_sliding, charge_ratio, _pose_action)
	else:
		_update_special_pose(delta, is_sliding, is_tethering, tether_tension)
	_shoulder_recoil = move_toward(_shoulder_recoil, 0.0, 6.0 * delta)


func _show_weapon(id: StringName) -> void:
	_shown_weapon = id
	_shoulder_charge_visual = 0.0
	_shoulder_recoil = 0.0
	for model_id in _models:
		_models[model_id].visible = model_id == id


func _update_special_pose(delta: float, sliding: bool, pulling: bool, tension: float) -> void:
	var model: Node3D = _models[_shown_weapon]
	var deploy := smoothstep(0.0, 1.0, _deployment)
	model.position = Vector3(-0.63, -0.72, -0.42).lerp(Vector3(-0.56, -0.29 + 0.05 * _pose_action, -0.62), deploy)
	model.position.y += sin(_time * 2.8) * 0.009 * deploy
	model.position.z += _shoulder_recoil * 0.085
	var roll := -0.14 if sliding else 0.025
	model.rotation = Vector3(-0.43, 0.36, 0.27).lerp(Vector3(-0.045, -0.14, roll), deploy)
	if _shown_weapon == RESONANCE_PIKE:
		var is_vault := _active_core == CORE_VAULT
		var base_col := Color(0.95, 0.34, 0.94) if is_vault else Color(0.24, 0.92, 1.0)
		var accent_col := Color(0.26, 0.92, 1.0) if is_vault else Color(0.62, 0.98, 1.0)
		if _pike_core_mat != null:
			var flare := clampf(_shoulder_recoil * 1.4, 0.0, 1.0)
			var col := base_col.lerp(Color(1.0, 0.98, 1.0), flare * 0.55)
			_pike_core_mat.albedo_color = col
			_pike_core_mat.emission = col
			_pike_core_mat.emission_energy_multiplier = 2.6 + 5.2 * flare + 0.45 * sin(_time * 6.5)
		if _pike_accent_mat != null:
			_pike_accent_mat.albedo_color = accent_col
			_pike_accent_mat.emission = accent_col
			_pike_accent_mat.emission_energy_multiplier = 1.8 + 3.0 * _shoulder_recoil
		var vib := sin(_time * 58.0) * 0.018 * _shoulder_recoil
		for i in range(_pike_prongs.size()):
			var side := -1.0 if i == 0 else 1.0
			_pike_prongs[i].position.y = side * (0.072 + 0.036 * _shoulder_recoil + vib)
			_pike_prongs[i].rotation.x = side * deg_to_rad(5.0 * _shoulder_recoil)
		if is_instance_valid(_pike_crystal):
			_pike_crystal.rotation = Vector3(_time * 1.8, _time * (4.6 if is_vault else 2.6), _time * 1.4)
			_pike_crystal.position.y = sin(_time * 5.0) * 0.014
			_pike_crystal.scale = Vector3.ONE * (1.0 + 0.28 * _shoulder_recoil)
		for i in range(_pike_rings.size()):
			var dir := 1.0 if i == 0 else -1.0
			_pike_rings[i].rotation = Vector3(PI * 0.5 + (0.28 if is_vault else 0.08) * dir, _time * 2.2 * dir, _time * (4.5 + 14.0 * _shoulder_recoil) * dir)
	elif _shown_weapon == HARDENING:
		for i in range(_jaws.size()):
			var side := -1.0 if i == 0 else 1.0
			_jaws[i].position.y = side * (0.102 - 0.034 * _shoulder_recoil)
			_jaws[i].position.z = -0.035 * _shoulder_recoil
		_forge_core.emission_energy_multiplier = 2.4 + 4.8 * _shoulder_recoil
	elif _shown_weapon == MAGNETIC:
		_coil_speed = lerpf(_coil_speed, 17.0 if pulling else 1.0, 1.0 - exp(-8.0 * delta))
		_coil_angle = fmod(_coil_angle + _coil_speed * delta, TAU)
		for i in range(_mag_coils.size()):
			var ring := _mag_coils[i]
			var phase := _time * 3.3 + i * 1.8
			ring.position.y = sin(phase) * 0.018
			ring.position.z = -0.18 - i * 0.21 - 0.076 * _pose_action + cos(phase) * 0.013
			ring.rotation = Vector3(PI * 0.5 + sin(phase) * 0.12, 0.0, _coil_angle * (-1.0 if i == 1 else 1.0) + i)
		_field.scale = Vector3(1.0 + 0.28 * _pose_action, 1.0, 3.1 + 0.65 * _pose_action)
		_mag_core.emission_energy_multiplier = 2.0 + _pose_action * (2.8 + tension)

	elif _shown_weapon == SAND_SCULPTOR:
		var spraying := sand_spraying and _requested_weapon == SAND_SCULPTOR
		_sand_nozzle_angle = fposmod(_sand_nozzle_angle + delta * (7.5 if spraying else 0.65), TAU)
		for i in range(_sand_nozzle_rings.size()):
			var ring := _sand_nozzle_rings[i]
			ring.rotation.z = _sand_nozzle_angle * (1.0 if i == 0 else -1.0)
			ring.scale = Vector3.ONE * (1.0 + 0.045 * sin(_time * 21.0 + i) if spraying else 1.0)
		_sand_emitter.emission_energy_multiplier = 2.8 + sin(_time * 29.0) * 0.55 if spraying else 0.65
		if spraying:
			model.position.z += 0.007 * sin(_time * 44.0)


func _build_resonance_pike() -> void:
	var model := Node3D.new()
	model.name = "ResonancePike"
	model.scale = Vector3.ONE * 0.62
	add_child(model)
	_models[RESONANCE_PIKE] = model
	var obsidian := _material(Color(0.065, 0.082, 0.11), 0.90, 0.24)
	var titanium := _material(Color(0.24, 0.30, 0.36), 0.93, 0.20)
	var grip_mat := _material(Color(0.035, 0.042, 0.055), 0.25, 0.78)
	_pike_core_mat = _material(Color(0.24, 0.92, 1.0), 0.12, 0.18, 2.8)
	_pike_accent_mat = _material(Color(0.62, 0.98, 1.0), 0.15, 0.22, 1.8)

	# Sleek industrial receiver & harmonic counterweight
	_box(model, Vector3(0.0, 0.0, 0.10), Vector3(0.14, 0.16, 0.34), obsidian)
	_box(model, Vector3(0.0, -0.14, 0.14), Vector3(0.095, 0.20, 0.14), grip_mat, Vector3(-20.0, 0.0, 0.0))
	_box(model, Vector3(0.0, 0.0, -0.14), Vector3(0.18, 0.11, 0.18), titanium)
	for side in [-1.0, 1.0]:
		_box(model, Vector3(side * 0.095, 0.0, 0.02), Vector3(0.022, 0.11, 0.30), titanium)
		_box(model, Vector3(side * 0.108, 0.0, -0.04), Vector3(0.010, 0.032, 0.22), _pike_accent_mat)

	# Twin split electromagnetic tuning-fork prongs
	for side in [-1.0, 1.0]:
		var prong := Node3D.new()
		prong.position = Vector3(0.0, side * 0.072, -0.22)
		model.add_child(prong)
		_pike_prongs.append(prong)
		_box(prong, Vector3(0.0, 0.0, -0.34), Vector3(0.052, 0.034, 0.72), obsidian)
		_box(prong, Vector3(0.0, side * 0.019, -0.30), Vector3(0.068, 0.016, 0.56), titanium)
		_box(prong, Vector3(0.0, -side * 0.018, -0.40), Vector3(0.022, 0.012, 0.58), _pike_core_mat)
		_box(prong, Vector3(0.0, -side * 0.010, -0.73), Vector3(0.036, 0.026, 0.12), titanium, Vector3(-side * 18.0, 0.0, 0.0))

	# Levitating faceted resonant crystal between the tuning-fork prongs
	_pike_crystal = Node3D.new()
	_pike_crystal.position = Vector3(0.0, 0.0, -0.52)
	model.add_child(_pike_crystal)
	var crystal_mesh := BoxMesh.new()
	crystal_mesh.size = Vector3(0.056, 0.056, 0.056)
	_shoulder_part(crystal_mesh, _pike_core_mat, Vector3.ZERO, Vector3(45.0, 45.0, 0.0), _pike_crystal)
	var needle := CylinderMesh.new()
	needle.top_radius = 0.008
	needle.bottom_radius = 0.022
	needle.height = 0.22
	needle.radial_segments = 6
	_shoulder_part(needle, _pike_accent_mat, Vector3(0.0, 0.0, -0.10), Vector3(90.0, 0.0, 0.0), _pike_crystal)

	# Two counter-rotating harmonic acoustic rings
	for i in range(2):
		var pivot := Node3D.new()
		pivot.position = Vector3(0.0, 0.0, -0.38 - i * 0.24)
		model.add_child(pivot)
		_pike_rings.append(pivot)
		var ring := TorusMesh.new()
		ring.inner_radius = 0.088 - i * 0.014
		ring.outer_radius = ring.inner_radius + 0.014
		ring.rings = 24
		ring.ring_segments = 8
		_shoulder_part(ring, _pike_accent_mat, Vector3.ZERO, Vector3.ZERO, pivot)
	_make_muzzle(model, RESONANCE_PIKE, -0.98)


func _build_reflow_shards() -> void:
	_reflow_pivot = Node3D.new()
	_reflow_pivot.name = "SandReflowShards"
	_reflow_pivot.position = Vector3(-0.46, -0.14, -0.54)
	add_child(_reflow_pivot)
	_reflow_mat = _material(Color(1.0, 0.64, 0.18), 0.35, 0.18, 3.2)
	for i in range(2):
		var shard := BoxMesh.new()
		shard.size = Vector3(0.028, 0.048, 0.028)
		var mi := _shoulder_part(shard, _reflow_mat, Vector3.ZERO, Vector3(35.0, 45.0, 20.0), _reflow_pivot)
		mi.visible = false
		_reflow_shards.append(mi)


func update_reflow_charges(charges: int, tint: Color) -> void:
	if _reflow_pivot == null:
		return
	_reflow_pivot.visible = visible and charges > 0
	if not _reflow_pivot.visible:
		return
	_reflow_mat.albedo_color = tint
	_reflow_mat.emission = tint
	_reflow_mat.emission_energy_multiplier = 2.8 + 0.7 * sin(_time * 9.0)
	for i in range(_reflow_shards.size()):
		var shard := _reflow_shards[i]
		shard.visible = i < charges
		if shard.visible:
			var angle := _time * 3.4 + i * PI
			shard.position = Vector3(cos(angle) * 0.055, sin(angle * 1.3) * 0.035, sin(angle) * 0.055)
			shard.rotation = Vector3(_time * 2.5 + i, _time * 3.8, 0.5)


func _build_anvil_projectile() -> void:
	_anvil_proj = Node3D.new()
	_anvil_proj.name = "IronAnvilProjectile"
	add_child(_anvil_proj)
	_anvil_proj.top_level = true
	_anvil_proj.hide()
	var dark_iron := _material(Color(0.11, 0.11, 0.13), 0.90, 0.34)
	_anvil_core_mat = _material(Color(1.0, 0.46, 0.16), 0.25, 0.20, 4.2)
	var body := CylinderMesh.new()
	body.top_radius = 0.34
	body.bottom_radius = 0.46
	body.height = 0.56
	body.radial_segments = 8
	_shoulder_part(body, dark_iron, Vector3.ZERO, Vector3.ZERO, _anvil_proj)
	var band := CylinderMesh.new()
	band.top_radius = 0.42
	band.bottom_radius = 0.42
	band.height = 0.12
	band.radial_segments = 8
	_shoulder_part(band, _anvil_core_mat, Vector3.ZERO, Vector3.ZERO, _anvil_proj)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.52
	ring.outer_radius = 0.58
	ring.rings = 24
	ring.ring_segments = 8
	_anvil_ring = _shoulder_part(ring, _anvil_core_mat, Vector3.ZERO, Vector3.ZERO, _anvil_proj)


func update_anvil(active: bool, pos: Vector3, vel: Vector3, delta: float) -> void:
	if not is_instance_valid(_anvil_proj):
		return
	_anvil_proj.visible = active
	if not active:
		return
	_anvil_proj.global_position = pos
	_anvil_proj.rotate_y(8.5 * delta)
	_anvil_proj.rotate_x(4.2 * delta)
	if is_instance_valid(_anvil_ring):
		_anvil_ring.rotation = Vector3(_time * 6.0, _time * 9.0, 0.0)
		var pulse := 1.0 + 0.16 * sin(_time * 24.0)
		_anvil_ring.scale = Vector3.ONE * pulse


func _build_hardening_gun() -> void:
	var model := Node3D.new()
	model.name = "HardeningGun"
	model.scale = Vector3.ONE * 0.62
	add_child(model)
	_models[HARDENING] = model
	var cast_steel := _material(Color(0.19, 0.21, 0.24), 0.87, 0.39)
	var bronze := _material(Color(0.34, 0.21, 0.12), 0.82, 0.42)
	var dark := _material(Color(0.055, 0.063, 0.071), 0.55, 0.57)
	_forge_core = _material(Color(1.0, 0.52, 0.10), 0.2, 0.21, 2.4)
	_box(model, Vector3(0, 0, 0.12), Vector3(0.42, 0.32, 0.49), cast_steel)
	_box(model, Vector3(0, -0.18, 0.17), Vector3(0.18, 0.22, 0.28), dark, Vector3(-18, 0, 0))
	_box(model, Vector3(0, 0, -0.15), Vector3(0.34, 0.26, 0.14), bronze)
	for side in [-1.0, 1.0]:
		_box(model, Vector3(side * 0.195, 0, -0.25), Vector3(0.085, 0.19, 0.29), bronze)
		for i in range(5):
			_box(model, Vector3(side * 0.217, 0.035, 0.24 - i * 0.066), Vector3(0.04, 0.18, 0.028), dark, Vector3(24, 0, 0))
		var jaw := Node3D.new()
		model.add_child(jaw)
		_jaws.append(jaw)
		_box(jaw, Vector3(0, side * 0.065, -0.37), Vector3(0.39, 0.09, 0.36), cast_steel)
		_box(jaw, Vector3(0, side * 0.022, -0.53), Vector3(0.35, 0.11, 0.14), bronze, Vector3(side * 16, 0, 0))
		for x in [-0.122, 0.122]:
			var piston := CylinderMesh.new()
			piston.top_radius = 0.038
			piston.bottom_radius = 0.046
			piston.height = 0.31
			_shoulder_part(piston, cast_steel, Vector3(x, side * 0.075, -0.17), Vector3(90, 0, 0), jaw)
	for i in range(4):
		var rod := CylinderMesh.new()
		rod.top_radius = 0.023
		rod.bottom_radius = 0.027
		rod.height = 0.32
		_shoulder_part(rod, _forge_core, Vector3(-0.09 + 0.06 * i, 0, -0.34), Vector3(90, 0, 0), model)
	_make_muzzle(model, HARDENING, -0.62)


func _build_magnetic_gun() -> void:
	var model := Node3D.new()
	model.name = "MagneticGun"
	model.scale = Vector3.ONE * 0.62
	add_child(model)
	_models[MAGNETIC] = model
	var titanium := _material(Color(0.29, 0.39, 0.49), 0.91, 0.26)
	var rail_insert := _material(Color(0.09, 0.14, 0.20), 0.68, 0.35)
	_mag_core = _material(Color(0.66, 0.30, 1.0), 0.14, 0.22, 2.0)
	_box(model, Vector3(0, 0, 0.14), Vector3(0.31, 0.19, 0.27), titanium)
	_box(model, Vector3(0, -0.13, 0.19), Vector3(0.12, 0.22, 0.14), rail_insert, Vector3(-23, 0, 0))
	for side in [-1.0, 1.0]:
		_box(model, Vector3(side * 0.185, 0, -0.32), Vector3(0.061, 0.072, 0.89), titanium)
		_box(model, Vector3(side * 0.185, -0.054, -0.21), Vector3(0.028, 0.037, 0.53), rail_insert)
		_box(model, Vector3(side * 0.185, 0, -0.75), Vector3(0.084, 0.09, 0.10), titanium, Vector3(15, 0, 0))
		for z in [-0.17, -0.36, -0.55]:
			_box(model, Vector3(side * 0.183, 0.038, z), Vector3(0.045, 0.011, 0.055), _mag_core)
	for i in range(3):
		var pivot := Node3D.new()
		model.add_child(pivot)
		_mag_coils.append(pivot)
		var ring := TorusMesh.new()
		ring.inner_radius = 0.100 - i * 0.008
		ring.outer_radius = 0.134 - i * 0.008
		ring.rings = 24
		ring.ring_segments = 12
		_shoulder_part(ring, titanium, Vector3.ZERO, Vector3.ZERO, pivot)
		for n in range(4):
			var angle := n * TAU / 4.0
			var position := Vector3(cos(angle), 0.0, sin(angle)) * (ring.outer_radius - 0.008)
			_box(pivot, position, Vector3(0.032, 0.035, 0.029), _mag_core, Vector3(0, -rad_to_deg(angle), 0))
	var field_mesh := SphereMesh.new()
	field_mesh.radius = 0.062
	field_mesh.height = 0.124
	_field = _shoulder_part(field_mesh, _mag_core, Vector3(0, 0, -0.37), Vector3.ZERO, model)
	_field.scale.z = 3.1
	_make_muzzle(model, MAGNETIC, -0.80)


func _build_sand_sculptor() -> void:
	var model := Node3D.new()
	model.name = "SandSculptorGun"
	model.scale = Vector3.ONE * 0.57
	add_child(model)
	_models[SAND_SCULPTOR] = model
	var steel := _material(Color(0.10, 0.12, 0.14), 0.85, 0.38)
	var bronze := _material(Color(0.54, 0.25, 0.14), 0.66, 0.34)
	var window := _material(Color(0.98, 0.57, 0.15), 0.25, 0.32, 1.25)
	_sand_emitter = _material(Color(1.0, 0.63, 0.20), 0.10, 0.26, 0.65)
	_box(model, Vector3(0, 0, 0.02), Vector3(0.30, 0.21, 0.47), steel)
	_box(model, Vector3(0, -0.14, 0.12), Vector3(0.13, 0.24, 0.16), steel, Vector3(-19, 0, 0))
	for side in [-1.0, 1.0]:
		_box(model, Vector3(side * 0.151, 0.01, 0), Vector3(0.035, 0.14, 0.35), bronze)
		_box(model, Vector3(side * 0.114, 0.206, 0.035), Vector3(0.035, 0.082, 0.23), window)
	var hopper := CylinderMesh.new()
	hopper.top_radius = 0.126
	hopper.bottom_radius = 0.126
	hopper.height = 0.37
	_shoulder_part(hopper, steel, Vector3(0, 0.205, 0.035), Vector3(90, 0, 0), model)
	var cap := CylinderMesh.new()
	cap.top_radius = 0.142
	cap.bottom_radius = 0.142
	cap.height = 0.052
	for z in [-0.15, 0.22]:
		_shoulder_part(cap, bronze, Vector3(0, 0.205, z), Vector3(90, 0, 0), model)
	var barrel := CylinderMesh.new()
	barrel.top_radius = 0.078
	barrel.bottom_radius = 0.106
	barrel.height = 0.32
	_shoulder_part(barrel, steel, Vector3(0, 0, -0.33), Vector3(90, 0, 0), model)
	for i in range(2):
		var pivot := Node3D.new()
		pivot.position.z = -0.39 - 0.115 * i
		model.add_child(pivot)
		_sand_nozzle_rings.append(pivot)
		var ring := TorusMesh.new()
		ring.inner_radius = 0.106 + 0.033 * i
		ring.outer_radius = ring.inner_radius + 0.036
		ring.rings = 24
		ring.ring_segments = 10
		_shoulder_part(ring, bronze, Vector3.ZERO, Vector3(90, 0, 0), pivot)
		for lug in range(3):
			var angle := lug * TAU / 3.0
			var spot := Vector3(cos(angle), sin(angle), 0.0) * (ring.outer_radius - 0.012)
			_box(pivot, spot, Vector3(0.04, 0.045, 0.042), _sand_emitter, Vector3(0, 0, rad_to_deg(angle)))
	var emitter := SphereMesh.new()
	emitter.radius = 0.053
	emitter.height = 0.106
	_shoulder_part(emitter, _sand_emitter, Vector3(0, 0, -0.49), Vector3.ZERO, model)
	_make_muzzle(model, SAND_SCULPTOR, -0.56)


func _build_storm() -> void:
	_storm_orb = Node3D.new()
	_storm_orb.name = "MagneticStormOrb"
	add_child(_storm_orb)
	_storm_orb.top_level = true
	_storm_orb.global_transform = Transform3D.IDENTITY
	_storm_orb.hide()

	_storm_core_material = _material(Color(0.76, 0.44, 1.0), 0.0, 0.3, 4.5)
	var core := SphereMesh.new()
	core.radius = 0.44
	core.height = 0.88
	_storm_core = _shoulder_part(core, _storm_core_material, Vector3.ZERO, Vector3.ZERO, _storm_orb)
	var ring_material := _material(Color(0.64, 0.32, 1.0), 0.0, 0.3, 2.8)
	for i in range(2):
		var torus := TorusMesh.new()
		torus.inner_radius = 0.49 + i * 0.13
		torus.outer_radius = torus.inner_radius + 0.024
		torus.rings = 40
		torus.ring_segments = 8
		_storm_rings.append(_shoulder_part(torus, ring_material, Vector3.ZERO, Vector3.ZERO, _storm_orb))

	_storm_line_material = StandardMaterial3D.new()
	_storm_line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_storm_line_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_storm_line_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_storm_line_material.vertex_color_use_as_albedo = true
	_shoulder_part(_storm_lines, _storm_line_material, Vector3.ZERO, Vector3.ZERO, _storm_orb)

	var shell := SphereMesh.new()
	shell.radius = 1.0
	shell.height = 2.0
	shell.radial_segments = 32
	shell.rings = 16
	var shell_material := StandardMaterial3D.new()
	shell_material.albedo_color = Color(0.54, 0.22, 0.92, 0.12)
	shell_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shell_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shell_material.cull_mode = BaseMaterial3D.CULL_FRONT
	shell_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	shell_material.render_priority = -1
	_storm_field_shell = _shoulder_part(shell, shell_material, Vector3.ZERO, Vector3.ZERO, _storm_orb)

	var ring_mesh := ImmediateMesh.new()
	var field_ring_material := StandardMaterial3D.new()
	field_ring_material.albedo_color = Color(0.74, 0.42, 1.0, 0.48)
	field_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	field_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	field_ring_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_add_storm_field_circle(ring_mesh, field_ring_material, Vector3.RIGHT, Vector3.UP)
	_add_storm_field_circle(ring_mesh, field_ring_material, Vector3.RIGHT, Vector3.BACK)
	_add_storm_field_circle(ring_mesh, field_ring_material, Vector3.UP, Vector3.BACK)
	var latitude_radius := sqrt(0.75)
	for y: float in [-0.5, 0.5]:
		_add_storm_field_circle(ring_mesh, field_ring_material, Vector3.RIGHT * latitude_radius,
			Vector3.BACK * latitude_radius, Vector3.UP * y)
	_storm_field_rings = _shoulder_part(ring_mesh, field_ring_material, Vector3.ZERO, Vector3.ZERO, _storm_orb)


func _add_storm_field_circle(mesh: ImmediateMesh, material: Material, axis_a: Vector3,
		axis_b: Vector3, offset: Vector3 = Vector3.ZERO) -> void:
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, material)
	for i in range(97):
		var angle := TAU * i / 96.0
		mesh.surface_add_vertex(offset + axis_a * cos(angle) + axis_b * sin(angle))
	mesh.surface_end()


func hide_storm() -> void:
	if is_instance_valid(_storm_orb):
		_storm_orb.hide()


func update_storm(active: bool, center: Vector3, radius: float, pulled_enemies: PackedVector3Array, delta: float) -> void:
	if not active:
		hide_storm()
		return
	if _storm_orb.visible:
		_storm_orb.global_position = _storm_orb.global_position.lerp(center, 1.0 - exp(-24.0 * delta))
	else:
		_storm_orb.global_position = center
		_storm_orb.show()

	_storm_core.scale = Vector3.ONE * (1.0 + 0.12 * sin(_time * 20.0))
	_storm_core_material.emission_energy_multiplier = 4.5 + 0.75 * sin(_time * 25.0)
	_storm_rings[0].rotation = Vector3(0.8, _time * 11.0, _time * 5.8)
	_storm_rings[1].rotation = Vector3(-0.7, -_time * 9.0, _time * 4.9)
	_storm_field_shell.scale = Vector3.ONE * radius
	_storm_field_rings.scale = Vector3.ONE * radius
	_storm_field_rings.rotation = Vector3(0.24 + _time * 0.12, _time * 0.18, 0.32 + _time * 0.09)

	_storm_lines.clear_surfaces()
	_storm_lines.surface_begin(Mesh.PRIMITIVE_LINES, _storm_line_material)
	const STREAK_COUNT := 24
	for i in range(STREAK_COUNT):
		var angle := i * 2.399963 + _time * 0.2
		# Even spacing in y and golden-angle azimuth cover the full sphere.
		var y := 1.0 - 2.0 * (i + 0.5) / STREAK_COUNT
		var horizontal := sqrt(1.0 - y * y)
		var radial := Vector3(cos(angle) * horizontal, y, sin(angle) * horizontal)
		var phase := 1.0 - fposmod(_time * 0.85 + i * 0.381, 1.0)
		var distance := lerpf(0.44, radius, phase)
		var tip := radial * distance
		var tail := radial * minf(distance + minf(radius * 0.16, 1.5), radius)
		_storm_line(tail, tip, Color(0.83, 0.64, 1.0, 0.68 * sin(phase * PI)))
	var flicker := floorf(_time * 26.0)
	for i in range(5):
		var angle := i * TAU / 5.0 + flicker * 0.41
		var direction := Vector3(cos(angle), sin(angle * 2.3) * 0.75, sin(angle)).normalized()
		_storm_arc(direction * 0.32, direction * (0.65 + 0.22 * sin(flicker + i)), flicker + i,
			0.15, Color(0.84, 0.56, 1.0, 0.94))
	for i in range(pulled_enemies.size()):
		var target := _storm_orb.to_local(pulled_enemies[i])
		_storm_arc(target.normalized() * 0.55, target, flicker + i, 0.23, Color(0.88, 0.62, 1.0, 0.85))
	_storm_lines.surface_end()


func _storm_line(start: Vector3, end: Vector3, tint: Color) -> void:
	_storm_lines.surface_set_color(tint)
	_storm_lines.surface_add_vertex(start)
	_storm_lines.surface_set_color(tint)
	_storm_lines.surface_add_vertex(end)


func _storm_arc(start: Vector3, end: Vector3, phase: float, jitter: float, tint: Color) -> void:
	var previous := start
	for i in range(1, 7):
		var t := i / 6.0
		var offset := Vector3(sin(phase * 1.7 + i * 5.1), cos(phase + i * 3.8), sin(phase * 0.8 + i * 8.3))
		var point := start.lerp(end, t) + offset * jitter * sin(t * PI)
		_storm_line(previous, point, tint)
		previous = point


func _make_muzzle(model: Node3D, id: StringName, z: float) -> void:
	var muzzle := Marker3D.new()
	muzzle.position.z = z
	model.add_child(muzzle)
	_muzzles[id] = muzzle


func _material(color: Color, metallic: float, roughness: float, emission: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	material.emission_enabled = emission > 0.0
	material.emission = color
	material.emission_energy_multiplier = emission
	return material


func _box(parent: Node3D, pos: Vector3, size: Vector3, material: Material, rotation_deg: Vector3 = Vector3.ZERO) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_shoulder_part(mesh, material, pos, rotation_deg, parent)


func update_tether(active: bool, anchor: Vector3, tension: float) -> void:
	if _beam_instance == null:
		return
	_beam_instance.visible = active and visible
	if not _beam_instance.visible:
		return
	var muzzle := get_muzzle_world_pos()
	var direction := (anchor - muzzle).normalized()
	var side := direction.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		side = Vector3.RIGHT
	var up := direction.cross(side)
	var radius := 0.020 + tension * 0.018 + sin(_time * 38.0) * 0.004
	_beam.clear_surfaces()
	_draw_beam(muzzle, anchor, side, up, radius, _beam_outer)
	_draw_beam(muzzle, anchor, side, up, radius * 0.33, _beam_inner)


func _draw_beam(start: Vector3, end: Vector3, side: Vector3, up: Vector3, radius: float, material: Material) -> void:
	_beam.surface_begin(Mesh.PRIMITIVE_TRIANGLES, material)
	for axis: Vector3 in [side, up]:
		var offset := axis * radius
		for vertex: Vector3 in [start - offset, end - offset, end + offset, start - offset, end + offset, start + offset]:
			_beam.surface_add_vertex(vertex)
	_beam.surface_end()
