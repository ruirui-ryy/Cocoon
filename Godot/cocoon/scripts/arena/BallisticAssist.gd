class_name BallisticAssist
extends RefCounted


static func solve_assist_velocity(origin: Vector3, raw_vel: Vector3, gravity: float, launcher: Node3D, sand: SandTerrain, tree: SceneTree, cone_deg: float = 19.0, include_pits: bool = true) -> Dictionary:
	var raw_mag: float = raw_vel.length()
	if raw_mag < 0.1:
		return {"velocity": raw_vel, "assisted": false, "target": null, "target_kind": "", "target_pos": Vector3.ZERO, "angle_deg": 0.0}

	var raw_dir: Vector3 = raw_vel / raw_mag
	var raw_h_spd: float = maxf(Vector2(raw_vel.x, raw_vel.z).length(), 6.0)
	var cos_limit: float = cos(deg_to_rad(cone_deg))
	var candidates: Array[Dictionary] = []

	if tree != null:
		for e: Node in tree.get_nodes_in_group("arena_enemies"):
			if not is_instance_valid(e) or not (e is Node3D) or e == launcher or e.is_queued_for_deletion():
				continue
			if e.get("_dead") == true:
				continue
			var en: Node3D = e as Node3D
			var d: float = en.global_position.distance_to(origin)
			if d < 2.2 or d > 27.0:
				continue
			var en_vel: Vector3 = en.call("get_pre_collision_velocity") if en.has_method("get_pre_collision_velocity") else Vector3.ZERO
			if en is ArenaDrone:
				candidates.append({"pos": en.global_position, "vel": (en as CharacterBody3D).velocity, "node": en, "kind": "drone", "bonus": 0.38})
			else:
				var y_off: float = 0.35 if en is ArenaFodder else 0.95
				candidates.append({"pos": en.global_position + Vector3(0.0, y_off, 0.0), "vel": en_vel, "node": en, "kind": "enemy", "bonus": 0.24})

		for p: Node in tree.get_nodes_in_group("arena_pylons"):
			if not is_instance_valid(p) or not (p is Node3D) or p.is_queued_for_deletion():
				continue
			var pn: Node3D = p as Node3D
			var d: float = pn.global_position.distance_to(origin)
			if d < 2.5 or d > 26.0:
				continue
			candidates.append({"pos": pn.global_position + Vector3(0.0, 1.25, 0.0), "vel": Vector3.ZERO, "node": pn, "kind": "pylon", "bonus": 0.26})

	if include_pits and sand != null and is_instance_valid(sand):
		var pit: Dictionary = _find_pit_candidate(origin, raw_vel, raw_h_spd, gravity, sand)
		if not pit.is_empty():
			candidates.append(pit)

	var best_vel: Vector3 = raw_vel
	var best_align: float = 1.0
	var best_node: Node3D = null
	var best_kind: String = ""
	var best_pos: Vector3 = Vector3.ZERO
	var best_score: float = -INF
	var found: bool = false
	for cand: Dictionary in candidates:
		var base_pos: Vector3 = cand["pos"]
		var lead_vel: Vector3 = cand["vel"]
		var dist_xz: float = Vector2(base_pos.x - origin.x, base_pos.z - origin.z).length()
		var dist_3d: float = origin.distance_to(base_pos)
		var t_nom: float = clampf(dist_xz / raw_h_spd, 0.26, 2.0)
		for sc: float in [0.88, 1.0, 1.15]:
			var t: float = clampf(t_nom * sc, 0.24, 2.25)
			var target: Vector3 = base_pos + lead_vel * (t * 0.45)
			var offset: Vector3 = target - origin
			var v_cand: Vector3 = (offset + Vector3.UP * (0.5 * gravity * t * t)) / t
			var v_mag: float = v_cand.length()
			if v_mag < raw_mag * 0.76 or v_mag > raw_mag * 1.32:
				continue
			var align: float = (v_cand / v_mag).dot(raw_dir)
			if align < cos_limit:
				continue
			var score: float = align + float(cand["bonus"]) - dist_3d * 0.006
			if score > best_score:
				best_score = score
				best_vel = v_cand
				best_align = align
				best_node = cand["node"]
				best_kind = cand["kind"]
				best_pos = target
				found = true

	return {
		"velocity": best_vel,
		"assisted": found,
		"target": best_node,
		"target_kind": best_kind,
		"target_pos": best_pos,
		"angle_deg": rad_to_deg(acos(clampf(best_align, -1.0, 1.0))) if found else 0.0,
	}


static func _find_pit_candidate(origin: Vector3, raw_vel: Vector3, raw_h_spd: float, gravity: float, sand: SandTerrain) -> Dictionary:
	var horiz_raw: Vector2 = Vector2(raw_vel.x, raw_vel.z)
	if horiz_raw.length_squared() <= 0.01:
		return {}

	var f2: Vector2 = horiz_raw.normalized()
	var s2: Vector2 = Vector2(-f2.y, f2.x)
	var origin_xz: Vector2 = Vector2(origin.x, origin.z)
	var g_safe: float = maxf(gravity, 1.0)
	var t_flight: float = clampf((raw_vel.y + sqrt(maxf(raw_vel.y * raw_vel.y + 2.0 * g_safe * maxf(origin.y, 0.5), 0.1))) / g_safe, 0.45, 2.2)
	var best_pit: Vector3 = Vector3.ZERO
	var best_pit_h: float = 0.0
	var best_pit_score: float = -INF
	for frac: float in [0.72, 0.86, 1.0, 1.14, 1.28]:
		var t_s: float = t_flight * frac
		for lat: float in [-3.0, -1.4, 0.0, 1.4, 3.0]:
			var sample_xz: Vector2 = origin_xz + f2 * (raw_h_spd * t_s) + s2 * lat
			var sample_p: Vector3 = Vector3(sample_xz.x, 0.0, sample_xz.y)
			if not sand.is_within_bounds(sample_p) or origin_xz.distance_to(sample_xz) < 2.5:
				continue
			var h: float = sand.get_height_at_world_pos(sample_p)
			var rim_delta: float = get_pit_rim_delta(sand, sample_p, h)
			if h <= -0.55 or rim_delta >= 0.70:
				var pit_score: float = maxf(-h, rim_delta)
				if pit_score > best_pit_score:
					best_pit_score = pit_score
					best_pit = sample_p
					best_pit_h = h

	if best_pit_score == -INF:
		return {}
	return {"pos": Vector3(best_pit.x, best_pit_h + 0.35, best_pit.z), "vel": Vector3.ZERO, "node": null, "kind": "pit", "bonus": 0.12}


static func get_pit_rim_delta(sand: SandTerrain, center: Vector3, center_height: float) -> float:
	if sand == null or not is_instance_valid(sand):
		return 0.0
	var rim_sum: float = 0.0
	var rim_cnt: int = 0
	for offset: Vector3 in [Vector3(2.4, 0.0, 0.0), Vector3(-2.4, 0.0, 0.0), Vector3(0.0, 0.0, 2.4), Vector3(0.0, 0.0, -2.4)]:
		var rim_pos: Vector3 = center + offset
		if sand.is_within_bounds(rim_pos):
			rim_sum += sand.get_height_at_world_pos(rim_pos)
			rim_cnt += 1
	return rim_sum / float(rim_cnt) - center_height if rim_cnt > 0 else 0.0
