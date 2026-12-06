class_name EndlessTerrainGenerator
extends RefCounted

enum SegmentType {
	SKY_RINGS,
	CURVE_HIGHLINE,
	GRAND_TURN,
	CHASM_BOG,
	ROCK_PILLARS,
}

const BASE_SLOPE_GRADE: float = 0.2034522854 # tan(deg_to_rad(11.5))
const SEGMENT_LENGTH: float = 76.0
const START_SAFE_S: float = 36.0
const CORRIDOR_HALF_WIDTH: float = 23.0
const SPINE_STEP: float = 4.0
const SPINE_START_S: float = -64.0
const MAX_HEADING_RAD: float = 1.2217304764 # 70 deg (keeps Z strictly monotonic while allowing 110+ deg S-sweeps)

var _seed: int = 0
var _segments: Dictionary = {}

var _spine_s: PackedFloat32Array = PackedFloat32Array()
var _spine_pos: PackedVector2Array = PackedVector2Array()
var _spine_heading: PackedFloat32Array = PackedFloat32Array()
var _spine_tangent: PackedVector2Array = PackedVector2Array()
var _spine_right: PackedVector2Array = PackedVector2Array()
var _spine_max_s: float = SPINE_START_S


func reset(seed_value: int = 0) -> void:
	_seed = seed_value
	_segments.clear()
	_spine_s.clear()
	_spine_pos.clear()
	_spine_heading.clear()
	_spine_tangent.clear()
	_spine_right.clear()
	_spine_max_s = SPINE_START_S

	# Anchor s = 0 at world (0, 0) heading straight along -Z (heading = 0).
	# Start spine at SPINE_START_S = -64m behind start: world (0, +64).
	_append_spine_node(SPINE_START_S, Vector2(0.0, -SPINE_START_S), 0.0)
	_ensure_spine_until(260.0)


func ensure_s_coverage(target_s: float) -> void:
	_ensure_spine_until(target_s)


func get_base_height_at_s(s: float) -> float:
	return -s * BASE_SLOPE_GRADE


func get_spine_frame(s: float) -> Dictionary:
	_ensure_spine_until(s + 32.0)
	var n: int = _spine_s.size()
	if n < 2:
		return {
			"pos": Vector2.ZERO,
			"tangent": Vector2(0.0, -1.0),
			"right": Vector2(1.0, 0.0),
			"heading": 0.0,
			"base_y": get_base_height_at_s(s),
		}
	var f_idx: float = clampf((s - SPINE_START_S) / SPINE_STEP, 0.0, float(n - 1) - 0.0001)
	var i0: int = int(floor(f_idx))
	var i1: int = mini(i0 + 1, n - 1)
	var t: float = f_idx - float(i0)
	var pos: Vector2 = _spine_pos[i0].lerp(_spine_pos[i1], t)
	var heading: float = lerpf(_spine_heading[i0], _spine_heading[i1], t)
	var tangent := Vector2(sin(heading), -cos(heading))
	var right := Vector2(cos(heading), sin(heading))
	return {
		"pos": pos,
		"tangent": tangent,
		"right": right,
		"heading": heading,
		"base_y": get_base_height_at_s(s),
	}


func canyon_to_world_xz(s: float, d: float) -> Vector2:
	var frame: Dictionary = get_spine_frame(s)
	return (frame["pos"] as Vector2) + (frame["right"] as Vector2) * d


func project_world_xz(world_x: float, world_z: float) -> Vector2:
	# Ensure spine reaches well past world_z (since Z decreases monotonically with s).
	while _spine_pos.is_empty() or _spine_pos[_spine_pos.size() - 1].y > world_z - 90.0:
		_ensure_spine_until(_spine_max_s + 160.0)

	var n: int = _spine_pos.size()
	# Binary search on monotonically decreasing Z.
	var lo: int = 0
	var hi: int = n - 1
	while lo < hi:
		var mid: int = (lo + hi) >> 1
		if _spine_pos[mid].y > world_z:
			lo = mid + 1
		else:
			hi = mid
	var center_idx: int = clampi(lo, 0, n - 2)
	var search_lo: int = maxi(center_idx - 7, 0)
	var search_hi: int = mini(center_idx + 7, n - 2)

	var p := Vector2(world_x, world_z)
	var best_dist_sq: float = INF
	var best_i: int = center_idx
	var best_t: float = 0.0
	var best_diff := Vector2.ZERO

	for i: int in range(search_lo, search_hi + 1):
		var a: Vector2 = _spine_pos[i]
		var b: Vector2 = _spine_pos[i + 1]
		var ab: Vector2 = b - a
		var len_sq: float = ab.length_squared()
		var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0) if len_sq > 1e-6 else 0.0
		var diff: Vector2 = p - (a + ab * t)
		var dist_sq: float = diff.length_squared()
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best_i = i
			best_t = t
			best_diff = diff

	var best_s: float = _spine_s[best_i] + best_t * SPINE_STEP
	var seg_right: Vector2 = _spine_right[best_i].lerp(_spine_right[best_i + 1], best_t).normalized()
	return Vector2(best_s, best_diff.dot(seg_right))


func get_segment(seg_idx: int) -> Dictionary:
	var idx: int = maxi(seg_idx, 0)
	if _segments.has(idx):
		return _segments[idx]

	# Ensure previous segments exist so heading flows continuously without jumps.
	var prev_heading: float = 0.0
	if idx > 0:
		var prev_seg: Dictionary = get_segment(idx - 1)
		prev_heading = float(prev_seg["end_heading"])

	var seg_type: int = _pick_segment_type(idx)
	var rng := RandomNumberGenerator.new()
	rng.seed = _hash_int(_seed ^ (idx * 73856093 + 19349663))

	var s_start: float = START_SAFE_S + float(idx) * SEGMENT_LENGTH
	var s_end: float = s_start + SEGMENT_LENGTH
	var turn_dir: float = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
	var delta_heading: float = 0.0

	match seg_type:
		SegmentType.GRAND_TURN:
			# Swing dramatically across the horizon (58-74 deg, or 85-105 deg S-sweep if already angled).
			if absf(prev_heading) > deg_to_rad(24.0):
				turn_dir = -signf(prev_heading)
				delta_heading = turn_dir * deg_to_rad(rng.randf_range(78.0, 98.0))
			else:
				delta_heading = turn_dir * deg_to_rad(rng.randf_range(58.0, 68.0))
		SegmentType.CURVE_HIGHLINE:
			if absf(prev_heading) > deg_to_rad(42.0):
				turn_dir = -signf(prev_heading)
			delta_heading = turn_dir * deg_to_rad(rng.randf_range(22.0, 32.0))
		_:
			if absf(prev_heading) > deg_to_rad(48.0):
				turn_dir = -signf(prev_heading)
			delta_heading = turn_dir * deg_to_rad(rng.randf_range(8.0, 16.0))

	var end_heading: float = clampf(prev_heading + delta_heading, -MAX_HEADING_RAD, MAX_HEADING_RAD)
	var actual_delta: float = end_heading - prev_heading
	var actual_turn_dir: float = signf(actual_delta) if absf(actual_delta) > 0.05 else turn_dir
	# Outer side of a right turn (+heading) is LEFT (-1.0); outer side of a left turn (-heading) is RIGHT (+1.0).
	var outer_side: float = -actual_turn_dir

	var chasm_s: float = s_start + SEGMENT_LENGTH * rng.randf_range(0.46, 0.56)
	var empty_props: Array[Dictionary] = []
	var seg: Dictionary = {
		"index": idx,
		"type": seg_type,
		"s_start": s_start,
		"s_end": s_end,
		"start_heading": prev_heading,
		"end_heading": end_heading,
		"turn_dir": actual_turn_dir,
		"outer_side": outer_side,
		"chasm_s": chasm_s,
		"chasm_depth": -5.2,
		"props_built": false,
		"props": empty_props,
	}
	_segments[idx] = seg
	return seg


func get_segment_props(seg_idx: int) -> Array[Dictionary]:
	var seg: Dictionary = get_segment(seg_idx)
	if not bool(seg["props_built"]):
		_ensure_spine_until(float(seg["s_end"]) + 40.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = _hash_int(_seed ^ (seg_idx * 91815541 + 472882049))
		seg["props"] = _build_segment_props(seg, rng)
		seg["props_built"] = true
	return seg["props"]


func sample_terrain(world_x: float, world_z: float) -> Vector2:
	var sd: Vector2 = project_world_xz(world_x, world_z)
	return sample_canyon_sd(sd.x, sd.y)


func sample_canyon_sd(s: float, d: float) -> Vector2:
	var abs_d: float = absf(d)
	var height: float = get_base_height_at_s(s)
	var magnetized: float = 0.0

	# Gentle rolling dunes, smoothly faded in after the launch pad.
	var dune_damp: float = _smoothstep(10.0, 34.0, maxf(s, 0.0))
	height += 0.55 * sin(s * 0.09) * cos(d * 0.08) * dune_damp

	# Flowing magnetized speed ribbon (~40-50% of corridor) for natural high-speed flow.
	var ribbon_d: float = sin(s * 0.032 + 0.7) * 5.2
	var on_main_ribbon: bool = absf(d - ribbon_d) <= 5.5

	if s <= START_SAFE_S:
		var ramp_t: float = clampf((START_SAFE_S - s) / START_SAFE_S, 0.0, 1.0)
		var corridor_mask: float = 1.0 - _smoothstep(6.5, 13.0, abs_d)
		height += ramp_t * ramp_t * 3.6 * corridor_mask
		if abs_d <= 7.5:
			magnetized = 1.0
	else:
		var seg_idx: int = int(floor((s - START_SAFE_S) / SEGMENT_LENGTH))
		var seg: Dictionary = get_segment(seg_idx)
		var local_t: float = clampf((s - float(seg["s_start"])) / SEGMENT_LENGTH, 0.0, 1.0)
		var seg_type: int = int(seg["type"])

		match seg_type:
			SegmentType.SKY_RINGS:
				var dip_env: float = _bell(local_t, 0.12, 0.36)
				var dip_x: float = 1.0 - _smoothstep(8.0, 17.0, abs_d)
				height -= 1.05 * dip_env * dip_x
				if (local_t <= 0.22 or local_t >= 0.62) and abs_d <= 6.5:
					magnetized = 1.0
				elif on_main_ribbon and abs_d > 7.0:
					magnetized = 1.0

			SegmentType.CURVE_HIGHLINE:
				# Pre-generated natural concave magnetized banked wall on the outer bend (teaches MAG CURVE!).
				var env: float = _smoothstep(0.0, 0.16, local_t) * (1.0 - _smoothstep(0.84, 1.0, local_t))
				var side: float = float(seg["outer_side"])
				var side_d: float = d * side
				if side_d > 2.5 and env > 0.001:
					var bank_u: float = clampf((side_d - 2.5) / 13.5, 0.0, 1.0)
					var bank_rise: float = 11.2 * pow(bank_u, 2.65)
					var rim_t: float = clampf((side_d - 16.0) / 5.0, 0.0, 1.0)
					var top_grade: float = 11.2 * 2.65 / 13.5
					var rim_rise: float = 5.0 * top_grade * rim_t * (1.0 - 0.5 * rim_t)
					height += (bank_rise + rim_rise) * env
					if side_d <= 21.5:
						magnetized = 1.0
				if abs_d <= 7.0 or on_main_ribbon:
					magnetized = 1.0

			SegmentType.GRAND_TURN:
				# Massive global 60-95 deg canyon turn with an OPEN loose-sand outer apron (no natural wall!).
				# Entry mag runway feeds straight into the bend; wide exit mag highway opens along the new heading.
				var outer: float = float(seg["outer_side"])
				var outer_d: float = d * outer
				# Slight bowl floor depression on outer runoff (strictly below talus angle) so sculpting a curve wall stands out.
				var turn_env: float = _bell(local_t, 0.14, 0.84)
				var runoff_mask: float = _smoothstep(2.0, 12.0, outer_d) * (1.0 - _smoothstep(18.0, 26.0, outer_d))
				height -= 0.75 * turn_env * runoff_mask
				if local_t <= 0.28 and abs_d <= 6.2:
					magnetized = 1.0
				elif local_t >= 0.62 and abs_d <= 7.2:
					magnetized = 1.0
				elif outer_d < -2.0 and abs_d <= 9.0:
					# Inner low-speed ribbon exists, but taking the outer sculpted curve wall is far faster and packed with rewards.
					magnetized = 1.0

			SegmentType.CHASM_BOG:
				var chasm_s: float = float(seg["chasm_s"])
				var chasm_depth: float = float(seg["chasm_depth"])
				var side_b: float = float(seg["outer_side"])
				var side_d_b: float = d * side_b
				var ds: float = absf(s - chasm_s)
				var s_mask: float = 1.0 - _smoothstep(5.5, 17.0, ds)
				var d_mask: float = 1.0 - _smoothstep(8.5, 20.5, abs_d)
				height += chasm_depth * s_mask * d_mask
				var lip_mask: float = _bell(chasm_s - s, 13.0, 20.0) * (1.0 - _smoothstep(10.0, 16.0, abs_d))
				height += 0.45 * lip_mask
				var bypass_env: float = 1.0 - _smoothstep(14.0, 24.0, ds)
				if side_d_b > 9.5 and bypass_env > 0.001:
					var bu: float = clampf((side_d_b - 9.5) / 10.5, 0.0, 1.0)
					var brise: float = 8.4 * pow(bu, 2.55)
					var br_t: float = clampf((side_d_b - 20.0) / 4.0, 0.0, 1.0)
					var bgrade: float = 8.4 * 2.55 / 10.5
					height += (brise + 4.0 * bgrade * br_t * (1.0 - 0.5 * br_t)) * bypass_env
					if side_d_b <= 22.5:
						magnetized = 1.0
				var in_bog: bool = ds < 13.5 and abs_d < 14.5
				if not in_bog and (on_main_ribbon or (abs_d >= 15.0 and abs_d <= 22.0)):
					magnetized = 1.0

			SegmentType.ROCK_PILLARS:
				var env_p: float = sin(local_t * PI)
				var corridor_w: float = 1.0 - _smoothstep(14.0, 22.0, abs_d)
				height += 0.75 * env_p * sin(local_t * TAU * 1.5) * cos(d * 0.11) * corridor_w
				if on_main_ribbon or absf(d + ribbon_d * 0.6) <= 4.5:
					magnetized = 1.0

	# Gentle canyon side walls strictly below 32 deg talus angle (grade <= 0.34).
	if abs_d > CORRIDOR_HALF_WIDTH:
		var wall_t: float = abs_d - CORRIDOR_HALF_WIDTH
		var ease_t: float = minf(wall_t / 8.0, 1.0)
		height += (0.17 * ease_t * wall_t) + maxf(wall_t - 8.0, 0.0) * 0.17
		magnetized = 0.0

	return Vector2(height, magnetized)


func _ensure_spine_until(target_s: float) -> void:
	while _spine_max_s < target_s:
		var next_s: float = _spine_max_s + SPINE_STEP
		var mid_s: float = _spine_max_s + SPINE_STEP * 0.5
		var mid_heading: float = _heading_at_s(mid_s)
		var end_heading: float = _heading_at_s(next_s)
		var prev_pos: Vector2 = _spine_pos[_spine_pos.size() - 1]
		var step_dir := Vector2(sin(mid_heading), -cos(mid_heading))
		_append_spine_node(next_s, prev_pos + step_dir * SPINE_STEP, end_heading)


func _append_spine_node(s: float, pos: Vector2, heading: float) -> void:
	_spine_s.append(s)
	_spine_pos.append(pos)
	_spine_heading.append(heading)
	_spine_tangent.append(Vector2(sin(heading), -cos(heading)))
	_spine_right.append(Vector2(cos(heading), sin(heading)))
	_spine_max_s = s


func _heading_at_s(s: float) -> float:
	if s <= START_SAFE_S:
		return 0.0
	var seg_idx: int = int(floor((s - START_SAFE_S) / SEGMENT_LENGTH))
	var seg: Dictionary = get_segment(seg_idx)
	var local_t: float = clampf((s - float(seg["s_start"])) / SEGMENT_LENGTH, 0.0, 1.0)
	var seg_type: int = int(seg["type"])
	var blend: float = _smoothstep(0.14, 0.86, local_t) if seg_type == SegmentType.GRAND_TURN else _smoothstep(0.08, 0.92, local_t)
	return lerpf(float(seg["start_heading"]), float(seg["end_heading"]), blend)


func _pick_segment_type(seg_idx: int) -> int:
	# Segment 0 teaches natural MAG CURVE; Segment 1 immediately presents a massive global GRAND_TURN!
	if seg_idx == 0:
		return SegmentType.CURVE_HIGHLINE
	if seg_idx == 1:
		return SegmentType.GRAND_TURN
	var shifted_idx: int = seg_idx - 2
	var bag_idx: int = shifted_idx / 5
	var slot_idx: int = shifted_idx % 5
	var bag: Array[int] = [
		SegmentType.SKY_RINGS,
		SegmentType.CURVE_HIGHLINE,
		SegmentType.GRAND_TURN,
		SegmentType.CHASM_BOG,
		SegmentType.ROCK_PILLARS,
	]
	var bag_rng := RandomNumberGenerator.new()
	bag_rng.seed = _hash_int(_seed ^ (bag_idx * 2654435761 + 1013904223))
	for i: int in range(bag.size() - 1, 0, -1):
		var j: int = bag_rng.randi_range(0, i)
		var tmp: int = bag[i]
		bag[i] = bag[j]
		bag[j] = tmp
	return bag[slot_idx]


func _build_segment_props(seg: Dictionary, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	var seg_type: int = int(seg["type"])
	var s_start: float = float(seg["s_start"])
	var s_end: float = float(seg["s_end"])

	match seg_type:
		SegmentType.SKY_RINGS:
			var ring_count: int = rng.randi_range(3, 4)
			var first_s: float = s_start + 18.0
			var spacing: float = 12.5
			for i: int in range(ring_count):
				var rs: float = first_s + float(i) * spacing
				var rd: float = rng.randf_range(-1.2, 1.2)
				var w_xz: Vector2 = canyon_to_world_xz(rs, rd)
				var ground_y: float = sample_canyon_sd(rs, rd).x
				var arc_t: float = float(i) / maxf(float(ring_count - 1), 1.0)
				var arc_height: float = lerpf(6.8, 12.2, sin(arc_t * PI) * 0.85 + 0.15)
				var frame: Dictionary = get_spine_frame(rs)
				props.append({
					"kind": "ring",
					"pos": Vector3(w_xz.x, ground_y + arc_height, w_xz.y),
					"yaw": -float(frame["heading"]),
				})
			for c: int in range(5):
				var ct: float = float(c) / 4.0
				var cs: float = lerpf(s_start + 5.0, first_s - 3.0, ct)
				var w_xz: Vector2 = canyon_to_world_xz(cs, 0.0)
				var cy: float = sample_canyon_sd(cs, 0.0).x + lerpf(1.6, 5.2, ct)
				props.append({
					"kind": "crystal",
					"pos": Vector3(w_xz.x, cy, w_xz.y),
				})

		SegmentType.CURVE_HIGHLINE:
			var side: float = float(seg["outer_side"])
			var count: int = rng.randi_range(6, 7)
			for i: int in range(count):
				var t: float = float(i + 1) / float(count + 1)
				var cs: float = lerpf(s_start + 10.0, s_end - 10.0, t)
				var arc: float = sin(t * PI)
				var cd: float = side * lerpf(10.5, 14.8, arc)
				var w_xz: Vector2 = canyon_to_world_xz(cs, cd)
				var ground_y: float = sample_canyon_sd(cs, cd).x
				props.append({
					"kind": "crystal",
					"pos": Vector3(w_xz.x, ground_y + 1.35, w_xz.y),
				})

		SegmentType.GRAND_TURN:
			var outer: float = float(seg["outer_side"])
			# Tall dark basalt beacon pillars lining the far outer rim so the grand turn reads from 70m away!
			for m: int in range(3):
				var mt: float = 0.28 + float(m) * 0.18
				var ms: float = lerpf(s_start, s_end, mt)
				var md: float = outer * 20.5
				var m_xz: Vector2 = canyon_to_world_xz(ms, md)
				var m_size := Vector3(4.5, 11.0, 4.5)
				var m_ground: float = sample_canyon_sd(ms, md).x
				props.append({
					"kind": "pillar",
					"pos": Vector3(m_xz.x, m_ground + m_size.y * 0.5 - 0.8, m_xz.y),
					"size": m_size,
				})
			# High-value crystal ribbon hovering along the outer grand-turn wall-ride sweet spot (3.2-5.2m off ground).
			var c_count: int = 7
			for i: int in range(c_count):
				var u: float = float(i) / float(c_count - 1)
				var lt: float = lerpf(0.24, 0.72, u)
				var cs: float = lerpf(s_start, s_end, lt)
				var arc: float = sin(u * PI)
				var cd: float = outer * lerpf(5.5, 11.5, arc)
				var w_xz: Vector2 = canyon_to_world_xz(cs, cd)
				var cy: float = sample_canyon_sd(cs, cd).x + lerpf(2.8, 5.2, arc)
				props.append({
					"kind": "crystal",
					"pos": Vector3(w_xz.x, cy, w_xz.y),
				})
			# Bonus exit sky ring right where a sculpted curve wall launches you down the brand-new canyon heading!
			var ring_s: float = lerpf(s_start, s_end, 0.78)
			var ring_d: float = outer * 3.0
			var r_xz: Vector2 = canyon_to_world_xz(ring_s, ring_d)
			var ring_y: float = sample_canyon_sd(ring_s, ring_d).x + 4.0
			var r_frame: Dictionary = get_spine_frame(ring_s)
			props.append({
				"kind": "ring",
				"pos": Vector3(r_xz.x, ring_y, r_xz.y),
				"yaw": -float(r_frame["heading"]),
			})

		SegmentType.CHASM_BOG:
			var chasm_s: float = float(seg["chasm_s"])
			var count: int = rng.randi_range(5, 7)
			for i: int in range(count):
				var t: float = float(i) / maxf(float(count - 1), 1.0)
				var cs: float = lerpf(chasm_s - 13.0, chasm_s + 13.0, t)
				var w_xz: Vector2 = canyon_to_world_xz(cs, 0.0)
				var base_y: float = get_base_height_at_s(cs)
				var arch: float = sin(t * PI)
				props.append({
					"kind": "crystal",
					"pos": Vector3(w_xz.x, base_y + lerpf(2.8, 8.2, arch), w_xz.y),
				})

		SegmentType.ROCK_PILLARS:
			var pillar_count: int = rng.randi_range(5, 6)
			var side_sign: float = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
			for i: int in range(pillar_count):
				var t: float = (float(i) + 0.5) / float(pillar_count)
				var ps: float = lerpf(s_start + 10.0, s_end - 10.0, t)
				var lane: float = side_sign * rng.randf_range(3.5, 11.5)
				if i % 3 == 1:
					lane = rng.randf_range(-2.6, 2.6)
				side_sign = -side_sign
				var p_xz: Vector2 = canyon_to_world_xz(ps, lane)
				var size := Vector3(
					rng.randf_range(4.0, 5.2),
					rng.randf_range(8.2, 10.6),
					rng.randf_range(4.0, 5.2)
				)
				var ground_y: float = sample_canyon_sd(ps, lane).x
				props.append({
					"kind": "pillar",
					"pos": Vector3(p_xz.x, ground_y + size.y * 0.5 - 0.8, p_xz.y),
					"size": size,
				})
				var crystal_d: float = clampf(lane - signf(lane if absf(lane) > 0.5 else 1.0) * 5.4, -15.0, 15.0)
				var c_xz: Vector2 = canyon_to_world_xz(ps, crystal_d)
				var cy: float = sample_canyon_sd(ps, crystal_d).x + rng.randf_range(2.2, 4.2)
				props.append({
					"kind": "crystal",
					"pos": Vector3(c_xz.x, cy, c_xz.y),
				})

	return props


func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	var t: float = clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _bell(x: float, start_v: float, end_v: float) -> float:
	if x <= start_v or x >= end_v:
		return 0.0
	var t: float = (x - start_v) / (end_v - start_v)
	return sin(t * PI)


func _hash_int(value: int) -> int:
	var x: int = value & 0x7fffffff
	x = (((x >> 16) ^ x) * 0x45d9f3b) & 0x7fffffff
	x = (((x >> 16) ^ x) * 0x45d9f3b) & 0x7fffffff
	x = ((x >> 16) ^ x) & 0x7fffffff
	return x
