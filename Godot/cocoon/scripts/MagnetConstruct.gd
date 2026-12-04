class_name MagnetConstruct
extends StaticBody3D

const IRON_SAND_SHADER: Shader = preload("res://shaders/iron_sand.gdshader")
const RISE_SEC: float = 0.15

enum Kind {
	WALL = 0,
	RAMP = 1,
}

var kind: int = Kind.WALL
var is_powered: bool = false
var is_dissolved: bool = false

var _sand_terrain: SandTerrain
var _shader_mat: ShaderMaterial
var _wall_height: float = 2.2
var _wall_half_thickness: float = 0.52
var _segments: Array[Dictionary] = []
var _ramp_info: Dictionary = {}
var _footprint_cells: PackedInt32Array = PackedInt32Array()
var _power_check_timer: float = 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	add_to_group("magnet_constructs")


func _ensure_materials() -> void:
	if _shader_mat == null:
		_shader_mat = ShaderMaterial.new()
		_shader_mat.shader = IRON_SAND_SHADER
		_shader_mat.set_shader_parameter("use_local_grain", true)
		_shader_mat.set_shader_parameter("em_rim_strength", 1.55)
		_shader_mat.set_shader_parameter("em_edge_strength", 1.45)
		_shader_mat.set_shader_parameter("construct_powered", 0.0)


func setup_wall(terrain: SandTerrain, wall_height: float, half_thickness: float) -> void:
	_sand_terrain = terrain
	kind = Kind.WALL
	_wall_height = clampf(wall_height, 0.4, 5.5)
	_wall_half_thickness = clampf(half_thickness, 0.32, 1.2)
	_ensure_materials()


func setup_wall_polyline(
	terrain: SandTerrain,
	points_world: PackedVector3Array,
	heights_per_point: PackedFloat32Array,
	half_thickness: float,
	immediate: bool = false
) -> void:
	_sand_terrain = terrain
	kind = Kind.WALL
	_wall_half_thickness = clampf(half_thickness, 0.32, 1.2)
	_ensure_materials()
	if _sand_terrain == null or not is_instance_valid(_sand_terrain) or points_world.size() < 2:
		return

	var raw_pts: PackedVector3Array = PackedVector3Array()
	var raw_hts: PackedFloat32Array = PackedFloat32Array()
	var fallback_h: float = 2.2
	if not heights_per_point.is_empty():
		var h_sum: float = 0.0
		for hv: float in heights_per_point:
			h_sum += hv
		fallback_h = clampf(h_sum / float(heights_per_point.size()), 0.25, 5.5)
	_wall_height = fallback_h

	for i: int in range(points_world.size()):
		var pt: Vector3 = points_world[i]
		var h_val: float = clampf(heights_per_point[i] if i < heights_per_point.size() else fallback_h, 0.22, 5.5)
		if raw_pts.is_empty():
			raw_pts.append(pt)
			raw_hts.append(h_val)
		else:
			var prev: Vector3 = raw_pts[raw_pts.size() - 1]
			var d_xz: float = Vector2(pt.x - prev.x, pt.z - prev.z).length()
			if d_xz >= 0.20:
				raw_pts.append(pt)
				raw_hts.append(h_val)
			elif i == points_world.size() - 1:
				if raw_pts.size() >= 2:
					raw_pts[raw_pts.size() - 1] = pt
					raw_hts[raw_hts.size() - 1] = maxf(raw_hts[raw_hts.size() - 1], h_val)
				else:
					raw_pts.append(pt)
					raw_hts.append(h_val)

	if raw_pts.size() < 2:
		return

	var smoothed_pts: PackedVector3Array = raw_pts
	var smoothed_hts: PackedFloat32Array = raw_hts
	if raw_pts.size() >= 3:
		# Find original peak so Chaikin smoothing never clips slope peaks
		var orig_peak_idx: int = 0
		var orig_peak_h: float = raw_hts[0]
		for i: int in range(1, raw_hts.size()):
			if raw_hts[i] > orig_peak_h:
				orig_peak_h = raw_hts[i]
				orig_peak_idx = i
		var orig_peak_pt: Vector3 = raw_pts[orig_peak_idx]

		var next_pts: PackedVector3Array = PackedVector3Array([raw_pts[0]])
		var next_hts: PackedFloat32Array = PackedFloat32Array([raw_hts[0]])
		for i: int in range(raw_pts.size() - 1):
			var p_a: Vector3 = raw_pts[i]
			var p_b: Vector3 = raw_pts[i + 1]
			if Vector2(p_b.x - p_a.x, p_b.z - p_a.z).length() < 0.35:
				next_pts.append(p_a.lerp(p_b, 0.5))
				next_hts.append(lerpf(raw_hts[i], raw_hts[i + 1], 0.5))
			else:
				next_pts.append(p_a.lerp(p_b, 0.25))
				next_hts.append(lerpf(raw_hts[i], raw_hts[i + 1], 0.25))
				next_pts.append(p_a.lerp(p_b, 0.75))
				next_hts.append(lerpf(raw_hts[i], raw_hts[i + 1], 0.75))
		next_pts.append(raw_pts[raw_pts.size() - 1])
		next_hts.append(raw_hts[raw_hts.size() - 1])

		# Restore exact peak height on the sample closest to the original peak
		var best_idx: int = 0
		var best_d2: float = INF
		for i: int in range(next_pts.size()):
			var dx: float = next_pts[i].x - orig_peak_pt.x
			var dz: float = next_pts[i].z - orig_peak_pt.z
			var d2: float = dx * dx + dz * dz
			if d2 < best_d2:
				best_d2 = d2
				best_idx = i
		next_hts[best_idx] = maxf(next_hts[best_idx], orig_peak_h)

		smoothed_pts = next_pts
		smoothed_hts = next_hts

	var count: int = smoothed_pts.size()
	var local_xz: PackedVector2Array = PackedVector2Array()
	var terrain_ys: PackedFloat32Array = PackedFloat32Array()
	for i: int in range(count):
		var loc: Vector3 = to_local(smoothed_pts[i])
		local_xz.append(Vector2(loc.x, loc.z))
		terrain_ys.append(_sand_terrain.get_height_at_world_pos(smoothed_pts[i]) - _sand_terrain.global_position.y)

	var miters: PackedVector2Array = PackedVector2Array()
	for i: int in range(count):
		miters.append(_compute_miter_offset(local_xz, i))

	var bot_hw: float = _wall_half_thickness
	var top_hw: float = _wall_half_thickness * 0.78

	for i: int in range(count - 1):
		var p0_xz: Vector2 = local_xz[i]
		var p1_xz: Vector2 = local_xz[i + 1]
		if p0_xz.distance_to(p1_xz) < 0.08:
			continue
		var m0: Vector2 = miters[i]
		var m1: Vector2 = miters[i + 1]

		var h0: float = clampf(smoothed_hts[i], 0.22, 5.5)
		var h1: float = clampf(smoothed_hts[i + 1], 0.22, 5.5)
		var y_bot_0: float = terrain_ys[i] - 0.38
		var y_bot_1: float = terrain_ys[i + 1] - 0.38
		var y_top_0: float = terrain_ys[i] + h0
		var y_top_1: float = terrain_ys[i + 1] + h1
		var rise_span: float = maxf(maxf(y_top_0, y_top_1) - minf(y_bot_0, y_bot_1), 0.8)

		var bl0: Vector3 = Vector3(p0_xz.x - m0.x * bot_hw, y_bot_0, p0_xz.y - m0.y * bot_hw)
		var br0: Vector3 = Vector3(p0_xz.x + m0.x * bot_hw, y_bot_0, p0_xz.y + m0.y * bot_hw)
		var bl1: Vector3 = Vector3(p1_xz.x - m1.x * bot_hw, y_bot_1, p1_xz.y - m1.y * bot_hw)
		var br1: Vector3 = Vector3(p1_xz.x + m1.x * bot_hw, y_bot_1, p1_xz.y + m1.y * bot_hw)

		var tl0: Vector3 = Vector3(p0_xz.x - m0.x * top_hw, y_top_0, p0_xz.y - m0.y * top_hw)
		var tr0: Vector3 = Vector3(p0_xz.x + m0.x * top_hw, y_top_0, p0_xz.y + m0.y * top_hw)
		var tl1: Vector3 = Vector3(p1_xz.x - m1.x * top_hw, y_top_1, p1_xz.y - m1.y * top_hw)
		var tr1: Vector3 = Vector3(p1_xz.x + m1.x * top_hw, y_top_1, p1_xz.y + m1.y * top_hw)

		_add_prism_segment(
			smoothed_pts[i], smoothed_pts[i + 1],
			h0, h1,
			bl0, br0, bl1, br1, tl0, tr0, tl1, tr1,
			rise_span, immediate
		)

	_refresh_power_state()


func append_wall_segment(
	p0_world: Vector3,
	p1_world: Vector3,
	immediate: bool = false,
	h0_override: float = -1.0,
	h1_override: float = -1.0
) -> bool:
	if _sand_terrain == null or not is_instance_valid(_sand_terrain) or is_dissolved:
		return false

	var p0: Vector3 = to_local(p0_world)
	var p1: Vector3 = to_local(p1_world)
	var ab_xz: Vector2 = Vector2(p1.x - p0.x, p1.z - p0.z)
	var seg_len: float = ab_xz.length()
	if seg_len < 0.25:
		return false

	var dir_xz: Vector2 = ab_xz / seg_len
	var perp_xz: Vector2 = Vector2(-dir_xz.y, dir_xz.x)
	var ext: float = _wall_half_thickness * 0.48
	var s_xz: Vector2 = Vector2(p0.x, p0.z) - dir_xz * ext
	var e_xz: Vector2 = Vector2(p1.x, p1.z) + dir_xz * ext

	var h_terrain_0: float = _sand_terrain.get_height_at_world_pos(p0_world) - _sand_terrain.global_position.y
	var h_terrain_1: float = _sand_terrain.get_height_at_world_pos(p1_world) - _sand_terrain.global_position.y
	var wall_h0: float = _wall_height if h0_override <= 0.0 else clampf(h0_override, 0.22, 5.5)
	var wall_h1: float = _wall_height if h1_override <= 0.0 else clampf(h1_override, 0.22, 5.5)
	var base_min_y: float = minf(h_terrain_0, h_terrain_1) - 0.38
	var top_0: float = h_terrain_0 + wall_h0
	var top_1: float = h_terrain_1 + wall_h1
	var total_span_y: float = maxf(maxf(top_0, top_1) - base_min_y, 0.8)

	var bot_hw: float = _wall_half_thickness
	var top_hw: float = _wall_half_thickness * 0.78

	var bl0: Vector3 = Vector3(s_xz.x - perp_xz.x * bot_hw, base_min_y, s_xz.y - perp_xz.y * bot_hw)
	var br0: Vector3 = Vector3(s_xz.x + perp_xz.x * bot_hw, base_min_y, s_xz.y + perp_xz.y * bot_hw)
	var bl1: Vector3 = Vector3(e_xz.x - perp_xz.x * bot_hw, base_min_y, e_xz.y - perp_xz.y * bot_hw)
	var br1: Vector3 = Vector3(e_xz.x + perp_xz.x * bot_hw, base_min_y, e_xz.y + perp_xz.y * bot_hw)

	var tl0: Vector3 = Vector3(s_xz.x - perp_xz.x * top_hw, top_0, s_xz.y - perp_xz.y * top_hw)
	var tr0: Vector3 = Vector3(s_xz.x + perp_xz.x * top_hw, top_0, s_xz.y + perp_xz.y * top_hw)
	var tl1: Vector3 = Vector3(e_xz.x - perp_xz.x * top_hw, top_1, e_xz.y - perp_xz.y * top_hw)
	var tr1: Vector3 = Vector3(e_xz.x + perp_xz.x * top_hw, top_1, e_xz.y + perp_xz.y * top_hw)

	_add_prism_segment(
		p0_world, p1_world,
		wall_h0, wall_h1,
		bl0, br0, bl1, br1, tl0, tr0, tl1, tr1,
		total_span_y, immediate
	)
	_refresh_power_state()
	return true


func _add_prism_segment(
	p0_world: Vector3, p1_world: Vector3,
	h0: float, h1: float,
	bl0: Vector3, br0: Vector3, bl1: Vector3, br1: Vector3,
	tl0: Vector3, tr0: Vector3, tl1: Vector3, tr1: Vector3,
	total_span_y: float, immediate: bool
) -> void:
	var seg_mesh: ArrayMesh = _build_prism_mesh(bl0, br0, bl1, br1, tl0, tr0, tl1, tr1)
	var col: CollisionShape3D = CollisionShape3D.new()
	var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	hull.points = PackedVector3Array([bl0, br0, bl1, br1, tl0, tr0, tl1, tr1])
	col.shape = hull
	add_child(col)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = seg_mesh
	mi.material_override = _shader_mat
	add_child(mi)

	var init_growth: float = 1.0 if immediate else 0.0
	var init_y: float = 0.0 if immediate else -total_span_y
	mi.position.y = init_y
	col.position.y = init_y
	col.disabled = not immediate

	_segments.append({
		"p0": p0_world,
		"p1": p1_world,
		"h0": h0,
		"h1": h1,
		"height": (h0 + h1) * 0.5,
		"half_thickness": _wall_half_thickness,
		"rise_span": total_span_y,
		"rise_sec": RISE_SEC,
		"elapsed": RISE_SEC if immediate else 0.0,
		"growth": init_growth,
		"mesh_inst": mi,
		"col_shape": col,
	})

	_sand_terrain.register_construct_footprint_segment(p0_world, p1_world, _wall_half_thickness + 0.35, _footprint_cells)


func _compute_miter_offset(path: PackedVector2Array, index: int) -> Vector2:
	var n: int = path.size()
	var before: int = maxi(index - 1, 0)
	var after: int = mini(index + 1, n - 1)
	var incoming: Vector2 = (path[index] - path[before]).normalized() if index > 0 else Vector2.ZERO
	var outgoing: Vector2 = (path[after] - path[index]).normalized() if index < n - 1 else incoming
	if incoming.length_squared() < 1e-6:
		incoming = outgoing
	if outgoing.length_squared() < 1e-6:
		outgoing = Vector2(0.0, -1.0)
		incoming = outgoing
	var out_perp: Vector2 = Vector2(-outgoing.y, outgoing.x)
	var tangent: Vector2 = incoming + outgoing
	if tangent.length_squared() < 1e-6:
		return out_perp
	var miter: Vector2 = Vector2(-tangent.y, tangent.x).normalized()
	var scale: float = clampf(1.0 / maxf(miter.dot(out_perp), 0.625), 1.0, 1.6)
	return miter * scale


func setup_ramp(
	terrain: SandTerrain,
	point_a_world: Vector3,
	point_b_world: Vector3,
	ramp_height: float,
	half_width: float,
	immediate: bool = false
) -> void:
	_sand_terrain = terrain
	kind = Kind.RAMP
	_ensure_materials()

	var a_loc: Vector3 = to_local(point_a_world)
	var b_loc: Vector3 = to_local(point_b_world)
	var ab_xz: Vector2 = Vector2(b_loc.x - a_loc.x, b_loc.z - a_loc.z)
	var seg_len: float = maxf(ab_xz.length(), 1.2)
	var dir_xz: Vector2 = ab_xz / seg_len if ab_xz.length_squared() > 0.0001 else Vector2(0.0, -1.0)
	var perp_xz: Vector2 = Vector2(-dir_xz.y, dir_xz.x)
	var end_xz: Vector2 = Vector2(a_loc.x, a_loc.z) + dir_xz * seg_len
	var lip_len: float = minf(0.32, seg_len * 0.20)
	var crest_xz: Vector2 = end_xz - dir_xz * lip_len
	var a_xz: Vector2 = Vector2(a_loc.x, a_loc.z)

	var h_a: float = _sand_terrain.get_height_at_world_pos(point_a_world) - _sand_terrain.global_position.y
	var eff_h: float = clampf(ramp_height, 0.8, maxf(_sand_terrain.maximum_height - h_a, 1.0))
	var hw: float = clampf(half_width, 0.9, 3.8)
	var y_bot: float = h_a - 0.38
	var y_entry: float = h_a + 0.02
	var y_peak: float = h_a + eff_h
	var rise_span: float = maxf(y_peak - y_bot, 0.8)

	# 10-vertex strictly convex hard-edged wedge (planar deck + short launch lip + vertical back cliff)
	var b_fl: Vector3 = Vector3(a_xz.x - perp_xz.x * hw, y_bot, a_xz.y - perp_xz.y * hw)
	var b_fr: Vector3 = Vector3(a_xz.x + perp_xz.x * hw, y_bot, a_xz.y + perp_xz.y * hw)
	var b_bl: Vector3 = Vector3(end_xz.x - perp_xz.x * hw, y_bot, end_xz.y - perp_xz.y * hw)
	var b_br: Vector3 = Vector3(end_xz.x + perp_xz.x * hw, y_bot, end_xz.y + perp_xz.y * hw)

	var t_fl: Vector3 = Vector3(a_xz.x - perp_xz.x * hw, y_entry, a_xz.y - perp_xz.y * hw)
	var t_fr: Vector3 = Vector3(a_xz.x + perp_xz.x * hw, y_entry, a_xz.y + perp_xz.y * hw)
	var t_cl: Vector3 = Vector3(crest_xz.x - perp_xz.x * hw, y_peak, crest_xz.y - perp_xz.y * hw)
	var t_cr: Vector3 = Vector3(crest_xz.x + perp_xz.x * hw, y_peak, crest_xz.y + perp_xz.y * hw)
	var t_bl: Vector3 = Vector3(end_xz.x - perp_xz.x * hw, y_peak, end_xz.y - perp_xz.y * hw)
	var t_br: Vector3 = Vector3(end_xz.x + perp_xz.x * hw, y_peak, end_xz.y + perp_xz.y * hw)

	var ramp_mesh: ArrayMesh = _build_ramp_wedge_mesh(b_fl, b_fr, b_bl, b_br, t_fl, t_fr, t_cl, t_cr, t_bl, t_br)
	var col: CollisionShape3D = CollisionShape3D.new()
	var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	hull.points = PackedVector3Array([b_fl, b_fr, b_bl, b_br, t_fl, t_fr, t_cl, t_cr, t_bl, t_br])
	col.shape = hull
	add_child(col)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = ramp_mesh
	mi.material_override = _shader_mat
	add_child(mi)

	var init_growth: float = 1.0 if immediate else 0.0
	var init_y: float = 0.0 if immediate else -rise_span * 0.88
	mi.position.y = init_y
	col.position.y = init_y
	col.disabled = not immediate

	var slope_vec: Vector3 = (t_cl - t_fl)
	var side_vec: Vector3 = (t_fr - t_fl)
	var slope_normal: Vector3 = side_vec.cross(slope_vec).normalized()
	if slope_normal.y < 0.0:
		slope_normal = -slope_normal

	_ramp_info = {
		"a": point_a_world,
		"b": point_a_world + Vector3(dir_xz.x, 0.0, dir_xz.y) * seg_len,
		"height": eff_h,
		"half_width": hw,
		"dir": Vector3(dir_xz.x, 0.0, dir_xz.y),
		"normal": slope_normal,
	}

	_segments.append({
		"p0": point_a_world,
		"p1": _ramp_info["b"],
		"h0": 0.25,
		"h1": eff_h,
		"height": eff_h,
		"half_thickness": hw,
		"rise_span": rise_span * 0.88,
		"rise_sec": RISE_SEC,
		"elapsed": RISE_SEC if immediate else 0.0,
		"growth": init_growth,
		"mesh_inst": mi,
		"col_shape": col,
	})

	_sand_terrain.register_construct_footprint_ramp(point_a_world, _ramp_info["b"], hw + 0.35, _footprint_cells)
	_refresh_power_state()


func _physics_process(delta: float) -> void:
	if is_dissolved:
		return

	for seg: Dictionary in _segments:
		var g: float = float(seg["growth"])
		if g < 1.0:
			var rise_sec: float = maxf(float(seg["rise_sec"]), 0.05)
			var elapsed: float = minf(float(seg["elapsed"]) + delta, rise_sec)
			seg["elapsed"] = elapsed
			g = clampf(elapsed / rise_sec, 0.0, 1.0)
			seg["growth"] = g

			var eased: float = 1.0 - pow(1.0 - g, 3.0)
			var y_off: float = lerpf(-float(seg["rise_span"]), 0.0, eased)
			var mi: MeshInstance3D = seg["mesh_inst"] as MeshInstance3D
			var col: CollisionShape3D = seg["col_shape"] as CollisionShape3D
			if mi != null:
				mi.position.y = y_off
			if col != null:
				col.position.y = y_off
				col.disabled = (g < 0.15)

	_power_check_timer -= delta
	if _power_check_timer <= 0.0:
		_power_check_timer = 0.08
		_refresh_power_state()


func _refresh_power_state() -> void:
	if _sand_terrain == null or not is_instance_valid(_sand_terrain):
		return
	var now_powered: bool = false
	for idx: int in _footprint_cells:
		if idx >= 0 and idx < _sand_terrain.powered.size() and _sand_terrain.powered[idx] == 1:
			now_powered = true
			break
	if now_powered != is_powered:
		is_powered = now_powered
		if _shader_mat != null:
			_shader_mat.set_shader_parameter("construct_powered", 1.0 if is_powered else 0.0)


func set_highlighted(enabled: bool) -> void:
	if _shader_mat == null:
		return
	_shader_mat.set_shader_parameter("em_rim_strength", 2.8 if enabled else 1.55)
	_shader_mat.set_shader_parameter("em_edge_strength", 2.4 if enabled else 1.45)


func dissolve_to_sand() -> bool:
	if is_dissolved:
		return false
	is_dissolved = true

	if _sand_terrain != null and is_instance_valid(_sand_terrain):
		_sand_terrain.unregister_construct_footprint(_footprint_cells)
		if kind == Kind.WALL:
			var total_segs: int = _segments.size()
			var drop_step: int = maxi(1, total_segs / 3)
			for i: int in range(total_segs):
				var seg: Dictionary = _segments[i]
				var p0: Vector3 = seg["p0"]
				var p1: Vector3 = seg["p1"]
				var mid: Vector3 = (p0 + p1) * 0.5
				var seg_len: float = Vector2(p1.x - p0.x, p1.z - p0.z).length()
				var substeps: int = maxi(1, int(ceil(seg_len / 1.5)))
				var g: float = maxf(float(seg["growth"]), 0.35)
				var avg_h: float = (float(seg.get("h0", _wall_height)) + float(seg.get("h1", _wall_height))) * 0.5
				var pile_r: float = clampf(_wall_half_thickness * 2.0 + 1.0, 1.6, 2.6)
				var pile_h: float = clampf(avg_h * 0.44 * g, 0.55, 1.60)
				for s: int in range(substeps):
					var sample_pt: Vector3 = p0.lerp(p1, (float(s) + 0.5) / float(substeps))
					_sand_terrain.add_loose_sand_pile(sample_pt, pile_r, pile_h)
				if i % drop_step == 0:
					_sand_terrain.drop_loose_sand(mid + Vector3.UP * (avg_h * 0.65), 1.4, 0.38)
					_sand_terrain.emit_demagnetize_burst(mid, 1.8)
		else:
			var a: Vector3 = _ramp_info.get("a", global_position)
			var b: Vector3 = _ramp_info.get("b", global_position)
			var rh: float = float(_ramp_info.get("height", 2.2))
			var hw: float = float(_ramp_info.get("half_width", 1.8))
			var p_mid: Vector3 = a.lerp(b, 0.55)
			var p_peak: Vector3 = a.lerp(b, 0.85)
			var r_pile: float = clampf(hw * 1.15 + 0.6, 1.8, 3.6)
			_sand_terrain.add_loose_sand_pile(p_mid, r_pile * 0.9, clampf(rh * 0.38, 0.65, 1.5))
			_sand_terrain.add_loose_sand_pile(p_peak, r_pile, clampf(rh * 0.55, 0.9, 2.1))
			_sand_terrain.drop_loose_sand(p_peak + Vector3.UP * (rh * 0.65), 1.7, 0.45)
			_sand_terrain.emit_demagnetize_burst(p_peak, r_pile)

	queue_free()
	return true


func get_construct_kind() -> int:
	return kind


func get_segment_count() -> int:
	return _segments.size()


func get_peak_height() -> float:
	var best: float = 0.0
	for seg: Dictionary in _segments:
		best = maxf(best, maxf(float(seg.get("h0", 0.0)), float(seg.get("h1", 0.0))))
	return best


func get_height_at_endpoint(is_end: bool) -> float:
	if _segments.is_empty():
		return 0.0
	if is_end:
		return float(_segments[_segments.size() - 1].get("h1", _wall_height))
	return float(_segments[0].get("h0", _wall_height))


func is_fully_grown() -> bool:
	for seg: Dictionary in _segments:
		if float(seg["growth"]) < 0.98:
			return false
	return not _segments.is_empty()


func get_ramp_launch_info() -> Dictionary:
	return _ramp_info


func _build_prism_mesh(
	bl0: Vector3, br0: Vector3, bl1: Vector3, br1: Vector3,
	tl0: Vector3, tr0: Vector3, tl1: Vector3, tr1: Vector3
) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	var tris: PackedInt32Array = PackedInt32Array()

	_append_flat_quad(verts, norms, cols, uvs, tris, tl0, tl1, tr1, tr0, 0.92, 0.92)
	_append_flat_quad(verts, norms, cols, uvs, tris, bl0, bl1, tl1, tl0, 0.18, 0.90)
	_append_flat_quad(verts, norms, cols, uvs, tris, br1, br0, tr0, tr1, 0.18, 0.90)
	_append_flat_quad(verts, norms, cols, uvs, tris, br0, bl0, tl0, tr0, 0.18, 0.90)
	_append_flat_quad(verts, norms, cols, uvs, tris, bl1, br1, tr1, tl1, 0.18, 0.90)
	_append_flat_quad(verts, norms, cols, uvs, tris, br0, br1, bl1, bl0, 0.05, 0.05)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = tris
	var am: ArrayMesh = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


func _build_ramp_wedge_mesh(
	b_fl: Vector3, b_fr: Vector3, b_bl: Vector3, b_br: Vector3,
	t_fl: Vector3, t_fr: Vector3, t_cl: Vector3, t_cr: Vector3, t_bl: Vector3, t_br: Vector3
) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	var tris: PackedInt32Array = PackedInt32Array()

	_append_flat_quad(verts, norms, cols, uvs, tris, t_fl, t_cl, t_cr, t_fr, 0.35, 0.95)
	_append_flat_quad(verts, norms, cols, uvs, tris, t_cl, t_bl, t_br, t_cr, 0.95, 0.95)
	_append_flat_quad(verts, norms, cols, uvs, tris, b_fr, b_fl, t_fl, t_fr, 0.10, 0.45)
	_append_flat_quad(verts, norms, cols, uvs, tris, b_bl, b_br, t_br, t_bl, 0.22, 0.95)
	_append_flat_quad(verts, norms, cols, uvs, tris, b_fl, b_bl, t_cl, t_fl, 0.16, 0.88)
	_append_flat_tri(verts, norms, cols, uvs, tris, b_bl, t_bl, t_cl, 0.16, 0.88, 0.88)
	_append_flat_quad(verts, norms, cols, uvs, tris, b_br, b_fr, t_fr, t_cr, 0.16, 0.88)
	_append_flat_tri(verts, norms, cols, uvs, tris, b_br, t_cr, t_br, 0.16, 0.88, 0.88)
	_append_flat_quad(verts, norms, cols, uvs, tris, b_fl, b_fr, b_br, b_bl, 0.05, 0.05)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = tris
	var am: ArrayMesh = ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


func _append_flat_quad(
	verts: PackedVector3Array, norms: PackedVector3Array,
	cols: PackedColorArray, uvs: PackedVector2Array, tris: PackedInt32Array,
	v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3,
	edge_low: float, edge_high: float
) -> void:
	var n: Vector3 = (v2 - v0).cross(v1 - v0)
	if n.length_squared() < 1e-8:
		return
	n = n.normalized()
	var shade: float = clampf(0.45 + n.y * 0.55, 0.28, 1.0)
	var base: int = verts.size()
	verts.append(v0); verts.append(v1); verts.append(v2); verts.append(v3)
	norms.append(n); norms.append(n); norms.append(n); norms.append(n)
	cols.append(Color(1.0, edge_low, shade, 0.0))
	cols.append(Color(1.0, edge_low, shade, 0.0))
	cols.append(Color(1.0, edge_high, shade, 0.0))
	cols.append(Color(1.0, edge_high, shade, 0.0))
	uvs.append(Vector2(0.0, 0.0)); uvs.append(Vector2(1.0, 0.0))
	uvs.append(Vector2(1.0, 1.0)); uvs.append(Vector2(0.0, 1.0))
	tris.append(base); tris.append(base + 1); tris.append(base + 2)
	tris.append(base); tris.append(base + 2); tris.append(base + 3)


func _append_flat_tri(
	verts: PackedVector3Array, norms: PackedVector3Array,
	cols: PackedColorArray, uvs: PackedVector2Array, tris: PackedInt32Array,
	v0: Vector3, v1: Vector3, v2: Vector3,
	e0: float, e1: float, e2: float
) -> void:
	var n: Vector3 = (v2 - v0).cross(v1 - v0)
	if n.length_squared() < 1e-8:
		return
	n = n.normalized()
	var shade: float = clampf(0.45 + n.y * 0.55, 0.28, 1.0)
	var base: int = verts.size()
	verts.append(v0); verts.append(v1); verts.append(v2)
	norms.append(n); norms.append(n); norms.append(n)
	cols.append(Color(1.0, e0, shade, 0.0))
	cols.append(Color(1.0, e1, shade, 0.0))
	cols.append(Color(1.0, e2, shade, 0.0))
	uvs.append(Vector2(0.0, 0.0)); uvs.append(Vector2(1.0, 0.0)); uvs.append(Vector2(0.5, 1.0))
	tris.append(base); tris.append(base + 1); tris.append(base + 2)
