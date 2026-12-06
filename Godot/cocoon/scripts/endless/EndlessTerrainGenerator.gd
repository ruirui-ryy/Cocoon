class_name EndlessTerrainGenerator
extends RefCounted

enum SegmentType {
	SKY_RINGS,
	CURVE_HIGHLINE,
	OFFSET_HAIRPIN,
	CHASM_BOG,
	ROCK_PILLARS,
}

const BASE_SLOPE_GRADE: float = 0.2034522854 # tan(deg_to_rad(11.5))
const SEGMENT_LENGTH: float = 72.0
const START_SAFE_Z: float = -36.0
const CORRIDOR_HALF_WIDTH: float = 22.0

var _seed: int = 0
var _segments: Dictionary = {}


func reset(seed_value: int = 0) -> void:
	_seed = seed_value
	_segments.clear()


func get_center_x(world_z: float) -> float:
	if world_z >= -20.0:
		return 0.0
	var damp: float = clampf((-world_z - 20.0) / 20.0, 0.0, 1.0)
	damp = damp * damp * (3.0 - 2.0 * damp)
	return (sin(world_z * 0.018) * 10.0 + sin(world_z * 0.0073 + 1.4) * 6.0) * damp


func get_base_height(world_z: float) -> float:
	return world_z * BASE_SLOPE_GRADE


func get_segment(seg_idx: int) -> Dictionary:
	var idx: int = maxi(seg_idx, 0)
	if _segments.has(idx):
		return _segments[idx]

	var seg_type: int = _pick_segment_type(idx)
	var rng := RandomNumberGenerator.new()
	rng.seed = _hash_int(_seed ^ (idx * 73856093 + 19349663))

	var z_start: float = START_SAFE_Z - float(idx) * SEGMENT_LENGTH
	var z_end: float = z_start - SEGMENT_LENGTH
	var curve_side: float = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
	var curve_amp: float = rng.randf_range(12.0, 18.0)
	var chasm_z: float = z_start - SEGMENT_LENGTH * rng.randf_range(0.46, 0.56)
	var chasm_depth: float = -5.2

	var empty_props: Array[Dictionary] = []
	var seg: Dictionary = {
		"index": idx,
		"type": seg_type,
		"z_start": z_start,
		"z_end": z_end,
		"curve_side": curve_side,
		"curve_amp": curve_amp,
		"chasm_z": chasm_z,
		"chasm_depth": chasm_depth,
		"props": empty_props,
	}
	# Store before building props so sample_terrain() can read this segment without recursion.
	_segments[idx] = seg
	seg["props"] = _build_segment_props(seg, rng)
	return seg


func sample_terrain(world_x: float, world_z: float) -> Vector2:
	var cx: float = get_center_x(world_z)
	var dx: float = world_x - cx
	var abs_dx: float = absf(dx)
	var height: float = get_base_height(world_z)
	var magnetized: float = 0.0

	# Gentle rolling dunes, smoothly faded in after the launch pad.
	var dune_damp: float = _smoothstep(10.0, 34.0, maxf(-world_z, 0.0))
	height += 0.65 * sin(world_z * 0.09) * cos(dx * 0.08) * dune_damp

	# Flowing magnetized speed ribbon (~40-50% of corridor) so players keep flow without spamming fine brush.
	var ribbon_x: float = sin(world_z * 0.032 + 0.7) * 5.8
	var on_main_ribbon: bool = absf(dx - ribbon_x) <= 5.5

	# Starter safe magnetized drop-in ramp (first 36m).
	if world_z >= START_SAFE_Z:
		var ramp_t: float = clampf((world_z - START_SAFE_Z) / (-START_SAFE_Z), 0.0, 1.0)
		var corridor_mask: float = 1.0 - _smoothstep(6.5, 13.0, abs_dx)
		height += ramp_t * ramp_t * 3.6 * corridor_mask
		if abs_dx <= 7.5:
			magnetized = 1.0
	else:
		var seg_idx: int = int(floor((START_SAFE_Z - world_z) / SEGMENT_LENGTH))
		var seg: Dictionary = get_segment(seg_idx)
		var local_t: float = clampf((float(seg["z_start"]) - world_z) / SEGMENT_LENGTH, 0.0, 1.0)
		var seg_type: int = int(seg["type"])

		match seg_type:
			SegmentType.SKY_RINGS:
				# Subtle dip before the rings to invite a sculpted ramp launch.
				var dip_env: float = _bell(local_t, 0.12, 0.36)
				var dip_x: float = 1.0 - _smoothstep(8.0, 17.0, abs_dx)
				height -= 1.05 * dip_env * dip_x
				# Magnetized lead-in and generous landing runway; loose pocket in middle for sculpting.
				if (local_t <= 0.20 or local_t >= 0.62) and abs_dx <= 6.5:
					magnetized = 1.0
				elif on_main_ribbon and abs_dx > 7.0:
					magnetized = 1.0

			SegmentType.CURVE_HIGHLINE:
				# Smooth plateau envelope so the banked wall holds full mag-curve angle across the middle 68%.
				var env: float = _smoothstep(0.0, 0.16, local_t) * (1.0 - _smoothstep(0.84, 1.0, local_t))
				var side: float = float(seg["curve_side"])
				var side_dx: float = dx * side
				# Concave magnetized quarter-pipe bank: 0 deg at floor -> ~65 deg at upper wall (triggers MAG CURVE!).
				if side_dx > 2.5 and env > 0.001:
					var bank_u: float = clampf((side_dx - 2.5) / 13.5, 0.0, 1.0)
					var bank_rise: float = 11.2 * pow(bank_u, 2.65)
					# Ease the top lip back to level over 5m so it doesn't spike abruptly.
					var rim_t: float = clampf((side_dx - 16.0) / 5.0, 0.0, 1.0)
					var top_grade: float = 11.2 * 2.65 / 13.5
					var rim_rise: float = 5.0 * top_grade * rim_t * (1.0 - 0.5 * rim_t)
					height += (bank_rise + rim_rise) * env
					if side_dx <= 21.5:
						magnetized = 1.0
				# Keep floor + inner approach magnetized so entry into the banked wall is frictionless.
				if abs_dx <= 7.0 or on_main_ribbon:
					magnetized = 1.0

			SegmentType.OFFSET_HAIRPIN:
				# Sharp lateral lane offset (~19m) with NO natural outer wall:
				# Entry mag runway on -side -> bare loose-sand outer corner -> offset mag exit highway on +side.
				var side_h: float = float(seg["curve_side"])
				var entry_x: float = -side_h * 6.0
				var exit_x: float = side_h * 13.0
				var exit_return_t: float = _smoothstep(0.84, 1.0, local_t)
				var exit_lane_x: float = lerpf(exit_x, 0.0, exit_return_t)
				# Gentle depression in the bare outer runoff so missing the turn feels clearly distinct (slope << talus).
				var corner_env: float = _bell(local_t, 0.26, 0.68)
				var runoff_mask: float = 1.0 - _smoothstep(6.0, 15.0, absf(dx - entry_x))
				height -= 0.85 * corner_env * runoff_mask
				if local_t <= 0.34 and absf(dx - entry_x) <= 5.2:
					magnetized = 1.0
				elif local_t >= 0.48 and absf(dx - exit_lane_x) <= 5.8:
					magnetized = 1.0

			SegmentType.CHASM_BOG:
				var chasm_z: float = float(seg["chasm_z"])
				var chasm_depth: float = float(seg["chasm_depth"])
				var side_b: float = float(seg["curve_side"])
				var side_dx_b: float = dx * side_b
				var dz: float = absf(world_z - chasm_z)
				# Smooth wide transitions keep loose-sand pit walls strictly below the 32 deg talus angle.
				var z_mask: float = 1.0 - _smoothstep(5.5, 17.0, dz)
				var x_mask: float = 1.0 - _smoothstep(8.5, 20.5, abs_dx)
				height += chasm_depth * z_mask * x_mask
				# Slight lip before the chasm for readability.
				var lip_mask: float = _bell(world_z - chasm_z, 13.0, 20.0) * (1.0 - _smoothstep(10.0, 16.0, abs_dx))
				height += 0.45 * lip_mask
				# Magnetized concave wall-ride bypass along one flank of the bog (reaches ~62 deg for MAG CURVE).
				var bypass_env: float = 1.0 - _smoothstep(14.0, 24.0, dz)
				if side_dx_b > 9.5 and bypass_env > 0.001:
					var bu: float = clampf((side_dx_b - 9.5) / 10.5, 0.0, 1.0)
					var brise: float = 8.4 * pow(bu, 2.55)
					var br_t: float = clampf((side_dx_b - 20.0) / 4.0, 0.0, 1.0)
					var bgrade: float = 8.4 * 2.55 / 10.5
					height += (brise + 4.0 * bgrade * br_t * (1.0 - 0.5 * br_t)) * bypass_env
					if side_dx_b <= 23.0:
						magnetized = 1.0
				# Magnetized approach/exit runways + magnetized outer bypass shelves; central bog stays loose sand.
				var in_bog: bool = dz < 13.5 and abs_dx < 14.5
				if not in_bog and (on_main_ribbon or (abs_dx >= 15.0 and abs_dx <= 21.5)):
					magnetized = 1.0

			SegmentType.ROCK_PILLARS:
				var env_p: float = sin(local_t * PI)
				var corridor_w: float = 1.0 - _smoothstep(14.0, 22.0, abs_dx)
				height += 0.75 * env_p * sin(local_t * TAU * 1.5) * cos(dx * 0.11) * corridor_w
				if on_main_ribbon or absf(dx + ribbon_x * 0.6) <= 4.5:
					magnetized = 1.0

	# Canyon side walls: gentle slope strictly below 32 deg talus angle (grade <= 0.36) so sculpting never triggers massive avalanches.
	if abs_dx > CORRIDOR_HALF_WIDTH:
		var wall_t: float = abs_dx - CORRIDOR_HALF_WIDTH
		var ease_t: float = minf(wall_t / 8.0, 1.0)
		height += (0.18 * ease_t * wall_t) + maxf(wall_t - 8.0, 0.0) * 0.18
		magnetized = 0.0

	return Vector2(height, magnetized)


func get_segment_props(seg_idx: int) -> Array[Dictionary]:
	var seg: Dictionary = get_segment(seg_idx)
	var props: Array[Dictionary] = seg["props"]
	return props


func _pick_segment_type(seg_idx: int) -> int:
	# Segment 0 teaches natural MAG CURVE; Segment 1 immediately presents an open hairpin where sculpting a curve wall shines.
	if seg_idx == 0:
		return SegmentType.CURVE_HIGHLINE
	if seg_idx == 1:
		return SegmentType.OFFSET_HAIRPIN
	var shifted_idx: int = seg_idx - 2
	var bag_idx: int = shifted_idx / 5
	var slot_idx: int = shifted_idx % 5
	var bag: Array[int] = [
		SegmentType.SKY_RINGS,
		SegmentType.CURVE_HIGHLINE,
		SegmentType.OFFSET_HAIRPIN,
		SegmentType.CHASM_BOG,
		SegmentType.ROCK_PILLARS,
	]
	var bag_rng := RandomNumberGenerator.new()
	bag_rng.seed = _hash_int(_seed ^ (bag_idx * 2654435761 + 1013904223))
	# Fisher-Yates shuffle guarantees all 4 types appear in every 4-segment block.
	for i: int in range(bag.size() - 1, 0, -1):
		var j: int = bag_rng.randi_range(0, i)
		var tmp: int = bag[i]
		bag[i] = bag[j]
		bag[j] = tmp
	return bag[slot_idx]


func _build_segment_props(seg: Dictionary, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var props: Array[Dictionary] = []
	var seg_type: int = int(seg["type"])
	var z_start: float = float(seg["z_start"])
	var z_end: float = float(seg["z_end"])

	match seg_type:
		SegmentType.SKY_RINGS:
			var ring_count: int = rng.randi_range(3, 4)
			var first_z: float = z_start - 18.0
			var spacing: float = 12.0
			for i: int in range(ring_count):
				var rz: float = first_z - float(i) * spacing
				var rx: float = get_center_x(rz) + rng.randf_range(-1.2, 1.2)
				var ground_y: float = sample_terrain(rx, rz).x
				var arc_t: float = float(i) / maxf(float(ring_count - 1), 1.0)
				var arc_height: float = lerpf(6.8, 12.2, sin(arc_t * PI) * 0.85 + 0.15)
				var yaw: float = _tangent_yaw(rz)
				props.append({
					"kind": "ring",
					"pos": Vector3(rx, ground_y + arc_height, rz),
					"yaw": yaw,
				})
			# Guiding crystal lead-in before the first ring.
			for c: int in range(5):
				var ct: float = float(c) / 4.0
				var cz: float = lerpf(z_start - 5.0, first_z + 3.0, ct)
				var cx: float = get_center_x(cz)
				var cy: float = sample_terrain(cx, cz).x + lerpf(1.6, 5.2, ct)
				props.append({
					"kind": "crystal",
					"pos": Vector3(cx, cy, cz),
				})

		SegmentType.CURVE_HIGHLINE:
			var side: float = float(seg["curve_side"])
			var count: int = rng.randi_range(6, 7)
			for i: int in range(count):
				var t: float = float(i + 1) / float(count + 1)
				var cz: float = lerpf(z_start - 10.0, z_end + 10.0, t)
				var arc: float = sin(t * PI)
				# Place crystals right along the 58-65 deg MAG CURVE sweet spot on the banked wall.
				var offset_x: float = side * lerpf(10.5, 14.8, arc)
				var cx: float = get_center_x(cz) + offset_x
				var ground_y: float = sample_terrain(cx, cz).x
				props.append({
					"kind": "crystal",
					"pos": Vector3(cx, ground_y + 1.35, cz),
				})

		SegmentType.OFFSET_HAIRPIN:
			var side_h: float = float(seg["curve_side"])
			var entry_x: float = -side_h * 6.0
			var exit_x: float = side_h * 13.0
			# Visual corner markers on the outer runoff so the sharp lateral bend reads from 60m away.
			for m: int in range(2):
				var mt: float = 0.43 + float(m) * 0.10
				var mz: float = lerpf(z_start, z_end, mt)
				var mx: float = get_center_x(mz) + entry_x - side_h * (5.5 - float(m) * 2.2)
				var m_size := Vector3(4.2, 8.8, 4.2)
				var m_ground: float = sample_terrain(mx, mz).x
				props.append({
					"kind": "pillar",
					"pos": Vector3(mx, m_ground + m_size.y * 0.5 - 0.8, mz),
					"size": m_size,
				})
			# High-value crystal ribbon tracing the sculpted curve-wall riding arc (2.6-4.3m off ground).
			var c_count: int = 6
			for i: int in range(c_count):
				var u: float = float(i) / float(c_count - 1)
				var lt: float = lerpf(0.28, 0.56, u)
				var cz: float = lerpf(z_start, z_end, lt)
				var apex_x: float = entry_x - side_h * 2.5
				var p0: float = entry_x
				var p1: float = apex_x
				var p2: float = exit_x - side_h * 2.0
				var omt: float = 1.0 - u
				var local_x: float = omt * omt * p0 + 2.0 * omt * u * p1 + u * u * p2
				var cx: float = get_center_x(cz) + local_x
				var cy: float = sample_terrain(cx, cz).x + lerpf(2.6, 4.3, sin(u * PI))
				props.append({
					"kind": "crystal",
					"pos": Vector3(cx, cy, cz),
				})
			# Bonus exit sky ring rewarding a clean wall-ride whip into the offset highway.
			var ring_z: float = lerpf(z_start, z_end, 0.61)
			var ring_x: float = get_center_x(ring_z) + exit_x - side_h * 1.2
			var ring_y: float = sample_terrain(ring_x, ring_z).x + 3.8
			props.append({
				"kind": "ring",
				"pos": Vector3(ring_x, ring_y, ring_z),
				"yaw": _tangent_yaw(ring_z) - side_h * deg_to_rad(18.0),
			})

		SegmentType.CHASM_BOG:
			var chasm_z: float = float(seg["chasm_z"])
			var count: int = rng.randi_range(5, 7)
			for i: int in range(count):
				var t: float = float(i) / maxf(float(count - 1), 1.0)
				var cz: float = lerpf(chasm_z + 13.0, chasm_z - 13.0, t)
				var cx: float = get_center_x(cz)
				var base_y: float = get_base_height(cz)
				var arch: float = sin(t * PI)
				var cy: float = base_y + lerpf(2.8, 8.2, arch)
				props.append({
					"kind": "crystal",
					"pos": Vector3(cx, cy, cz),
				})

		SegmentType.ROCK_PILLARS:
			var pillar_count: int = rng.randi_range(5, 6)
			var side_sign: float = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
			for i: int in range(pillar_count):
				var t: float = (float(i) + 0.5) / float(pillar_count)
				var pz: float = lerpf(z_start - 10.0, z_end + 10.0, t)
				var lane: float = side_sign * rng.randf_range(3.2, 11.5)
				if i % 3 == 1:
					lane = rng.randf_range(-2.6, 2.6)
				side_sign = -side_sign
				var px: float = get_center_x(pz) + lane
				var size := Vector3(
					rng.randf_range(4.0, 5.2),
					rng.randf_range(8.2, 10.6),
					rng.randf_range(4.0, 5.2)
				)
				var ground_y: float = sample_terrain(px, pz).x
				props.append({
					"kind": "pillar",
					"pos": Vector3(px, ground_y + size.y * 0.5 - 0.8, pz),
					"size": size,
				})
				# Reward crystal weaving past or over the monolith.
				var crystal_x: float = px - signf(lane if absf(lane) > 0.5 else 1.0) * 5.2
				crystal_x = clampf(crystal_x, get_center_x(pz) - 15.0, get_center_x(pz) + 15.0)
				var cy: float = sample_terrain(crystal_x, pz).x + rng.randf_range(2.2, 4.2)
				props.append({
					"kind": "crystal",
					"pos": Vector3(crystal_x, cy, pz),
				})

	return props


func _tangent_yaw(world_z: float) -> float:
	var dz: float = 2.0
	var dx: float = get_center_x(world_z - dz) - get_center_x(world_z + dz)
	# Travel direction is (dx, -2*dz). Align ring forward (-Z) along travel vector.
	return atan2(-dx, 2.0 * dz)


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
