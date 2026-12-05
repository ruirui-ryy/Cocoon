class_name ArenaCollisionPhysics
extends RefCounted

static var _pair_cooldowns: Dictionary = {}
static var last_collision_report: Dictionary = {}


static func clear_cooldowns() -> void:
	_pair_cooldowns.clear()
	last_collision_report.clear()


static func resolve_collision(
	body_a: Node,
	body_b: Node,
	normal_b_to_a: Vector3,
	contact_pos: Vector3,
	sand: SandTerrain = null
) -> Dictionary:
	if body_a == null or body_b == null or body_a == body_b:
		return {"applied": false, "reason": "invalid"}
	if not is_instance_valid(body_a) or not is_instance_valid(body_b):
		return {"applied": false, "reason": "invalid"}
	if body_a.is_queued_for_deletion() or body_b.is_queued_for_deletion():
		return {"applied": false, "reason": "deleting"}
	if body_a is Player or body_b is Player:
		return {"applied": false, "reason": "player"}
	if body_a.get("_dead") == true or body_b.get("_dead") == true:
		return {"applied": false, "reason": "dead"}

	var a_movable: bool = body_a.has_method("get_physics_mass")
	var b_movable: bool = body_b.has_method("get_physics_mass")
	if not a_movable and not b_movable:
		return {"applied": false, "reason": "both_static"}

	var n: Vector3 = normal_b_to_a
	if n.length_squared() < 1e-6:
		if body_a is Node3D and body_b is Node3D:
			n = (body_a as Node3D).global_position - (body_b as Node3D).global_position
		if n.length_squared() < 1e-6:
			n = Vector3.UP
	n = n.normalized()

	# Normalize so body_a is always movable when only one side is movable.
	if not a_movable and b_movable:
		var tmp: Node = body_a
		body_a = body_b
		body_b = tmp
		a_movable = true
		b_movable = false
		n = -n

	if a_movable and b_movable and body_a is Node3D and body_b is Node3D:
		var sep: Vector3 = (body_a as Node3D).global_position - (body_b as Node3D).global_position
		if sep.length_squared() > 1e-5 and n.dot(sep) < 0.0:
			n = -n

	var has_static: bool = not b_movable
	var is_ground: bool = has_static and n.y >= 0.65

	var a_active: bool = _is_impact_active(body_a)
	var b_active: bool = b_movable and _is_impact_active(body_b)
	var player_structure: bool = has_static and _is_player_structure(body_b, contact_pos, sand)

	var id_a: int = body_a.get_instance_id()
	var id_b: int = body_b.get_instance_id()
	var key: String
	var cd: float
	if has_static:
		key = "%d_%s" % [id_a, "ground" if is_ground else "wall"]
		cd = ArenaPhysicsConfig.static_cooldown
	else:
		key = "%d_%d" % [mini(id_a, id_b), maxi(id_a, id_b)]
		cd = ArenaPhysicsConfig.pair_cooldown

	var now: float = Time.get_ticks_msec() * 0.001
	if _pair_cooldowns.has(key):
		var prev_t: float = float(_pair_cooldowns[key])
		if now - prev_t < cd:
			return {"applied": false, "reason": "cooldown"}

	var v_a: Vector3 = body_a.call("get_pre_collision_velocity") if body_a.has_method("get_pre_collision_velocity") else Vector3.ZERO
	var v_b: Vector3 = body_b.call("get_pre_collision_velocity") if (b_movable and body_b.has_method("get_pre_collision_velocity")) else Vector3.ZERO
	var v_rel: Vector3 = v_a - v_b
	var v_n: float = maxf(0.0, -v_rel.dot(n))

	var min_spd: float = ArenaPhysicsConfig.ground_min_impact_speed if (has_static and is_ground) else ArenaPhysicsConfig.min_impact_speed
	if v_n < min_spd:
		return {"applied": false, "reason": "slow", "vn": v_n}

	if has_static and body_b == sand and not is_ground and not player_structure and v_n < ArenaPhysicsConfig.ground_min_impact_speed + 3.5:
		return {"applied": false, "reason": "loose_sand_slope", "vn": v_n}

	var player_triggered: bool = a_active or b_active or player_structure or (is_ground and v_n >= 10.5)
	var damage_scale: float = 1.0 if player_triggered else 0.0
	if not player_triggered and has_static and not is_ground and body_a is ArenaJackal and (body_a as ArenaJackal).current_state == ArenaJackal.State.CHARGE:
		damage_scale = 0.35
	if a_active or b_active:
		if body_a.has_method("mark_physics_impact_active"):
			body_a.call("mark_physics_impact_active", 2.2)
		if b_movable and body_b.has_method("mark_physics_impact_active"):
			body_b.call("mark_physics_impact_active", 2.2)

	var m_a: float = maxf(float(body_a.call("get_physics_mass")), 1.0)
	var m_b: float = maxf(float(body_b.call("get_physics_mass")), 1.0) if b_movable else INF
	var mu: float = m_a if is_inf(m_b) else (m_a * m_b) / (m_a + m_b)
	var energy: float = 0.5 * mu * v_n * v_n

	_pair_cooldowns[key] = now
	if _pair_cooldowns.size() > 512:
		_prune_cooldowns(now)

	# Momentum transfer: j = (1 + e) * mu * v_n along normal from B to A
	var j: float = (1.0 + ArenaPhysicsConfig.restitution) * mu * v_n
	var impulse_a: Vector3 = (j / m_a) * n
	var v_a_post: Vector3 = v_a + impulse_a
	if body_a.has_method("apply_collision_momentum"):
		body_a.call("apply_collision_momentum", v_a_post, impulse_a, b_movable)

	if b_movable:
		var impulse_b: Vector3 = -(j / m_b) * n
		var v_b_post: Vector3 = v_b + impulse_b
		if body_b.has_method("apply_collision_momentum"):
			body_b.call("apply_collision_momentum", v_b_post, impulse_b, true)

	var armor_broken_any: bool = false
	var dmg_a: float = 0.0
	var dmg_b: float = 0.0

	if damage_scale > 0.0:
		var s_a: float = _get_stiffness(body_a, contact_pos, sand)
		var s_b: float = _get_stiffness(body_b, contact_pos, sand)
		var res_a: Dictionary = _apply_body_damage(body_a, body_b, m_a, m_b, s_b, energy, v_n, is_ground, contact_pos, -n, damage_scale)
		dmg_a = float(res_a["damage"])
		armor_broken_any = armor_broken_any or bool(res_a["armor_broken"])

		if b_movable:
			var res_b: Dictionary = _apply_body_damage(body_b, body_a, m_b, m_a, s_a, energy, v_n, false, contact_pos, n, damage_scale)
			dmg_b = float(res_b["damage"])
			armor_broken_any = armor_broken_any or bool(res_b["armor_broken"])

	_apply_synergy_hooks(body_a, body_b, v_n, contact_pos, sand)

	var out: Dictionary = {
		"a_name": _display_name(body_a),
		"b_name": _display_name(body_b, is_ground),
		"vn": v_n,
		"mu": mu,
		"energy": energy,
		"damage_a": dmg_a,
		"damage_b": dmg_b,
		"armor_broken": armor_broken_any,
		"timestamp": now,
	}

	if dmg_a > 0.0 or dmg_b > 0.0:
		last_collision_report = out.duplicate()
		var parent_fx: Node = _resolve_fx_parent(body_a)
		if parent_fx != null and (energy >= 2800.0 or maxf(dmg_a, dmg_b) >= 35.0):
			var ring_col: Color = Color(1.0, 0.56, 0.20) if armor_broken_any else Color(0.95, 0.72, 0.30)
			ArenaVFX.spawn_shockwave_ring(parent_fx, contact_pos, clampf(1.8 + energy * 0.00025, 2.0, 4.4), ring_col, 0.30)

		var snd: SoundManager = _find_sound_manager(body_a)
		if snd != null and (dmg_a >= 8.0 or dmg_b >= 8.0):
			if armor_broken_any:
				snd.play_armor_break()
			else:
				snd.play_land(clampf(v_n, 4.0, 18.0))
	out["applied"] = true
	return out


static func _is_impact_active(node: Node) -> bool:
	return node is MagnetSandChunk or (node.has_method("is_physics_impact_active") and bool(node.call("is_physics_impact_active")))


static func _is_player_structure(node: Node, contact_pos: Vector3, sand: SandTerrain) -> bool:
	return node is MagnetConstruct or node.is_in_group("arena_pylons") or (node == sand and sand != null and is_instance_valid(sand) and sand.is_within_bounds(contact_pos) and _is_magnetized_near(sand, contact_pos))


static func _apply_body_damage(
	target: Node,
	other: Node,
	m_self: float,
	m_other: float,
	s_other: float,
	energy: float,
	_v_n: float,
	is_ground: bool,
	contact_pos: Vector3,
	out_normal: Vector3,
	damage_scale: float = 1.0
) -> Dictionary:
	if damage_scale <= 0.0 or not target.has_method("take_damage"):
		return {"damage": 0.0, "armor_broken": false}

	var s_impact: float = s_other
	var share: float = 1.0
	if not is_inf(m_other):
		var ratio: float = m_other / (m_self + m_other)
		share = clampf(ratio * ratio * 3.2, 0.08, 1.35)
		if other is MagnetSandChunk:
			share = maxf(share, 0.65)
	var vuln: float = float(target.call("get_impact_vulnerability")) if target.has_method("get_impact_vulnerability") else 1.0

	var armor_intact: bool = target.has_method("is_armor_intact") and bool(target.call("is_armor_intact"))
	var broke_armor: bool = false
	var armor_factor: float = 1.0

	if armor_intact:
		if s_impact * energy * damage_scale >= ArenaPhysicsConfig.armor_break_energy:
			if target.has_method("break_armor_from_impact"):
				target.call("break_armor_from_impact", contact_pos, out_normal)
			broke_armor = true
			armor_factor = 0.85
		else:
			armor_factor = ArenaPhysicsConfig.armor_damage_mult

	var eta: float = s_impact * share * vuln * armor_factor
	var dmg: float = ArenaPhysicsConfig.damage_k * eta * energy * damage_scale
	if dmg < 2.0:
		return {"damage": 0.0, "armor_broken": broke_armor}

	var kill_tag: String = _build_kill_tag(other, is_ground)
	target.call("take_damage", dmg, kill_tag, Vector3.ZERO, true, ArenaVFX.DamageType.PHYSICAL)
	return {"damage": dmg, "armor_broken": broke_armor}


static func _apply_synergy_hooks(body_a: Node, body_b: Node, v_n: float, contact_pos: Vector3, sand: SandTerrain) -> void:
	var pair: Array[Node] = [body_a, body_b]
	for i: int in range(2):
		var cur: Node = pair[i]
		var other: Node = pair[1 - i]
		if not is_instance_valid(cur) or cur.is_queued_for_deletion():
			continue
		if cur is MagnetSandChunk:
			var chunk: MagnetSandChunk = cur as MagnetSandChunk
			if chunk.absorbed_energy >= 0.25 and v_n >= 8.0:
				chunk.trigger_absorbed_blast(contact_pos, other if other.is_in_group("arena_enemies") else null)
				return

	if other_is_static(body_b):
		if body_b.is_in_group("arena_pylons") and v_n >= 7.0:
			if body_b.has_method("trigger_roller_overload"):
				body_b.call("trigger_roller_overload", body_a)
			if body_a.has_method("take_damage") and body_a.get("_dead") != true:
				body_a.call("take_damage", 55.0, "撞柱过载电击", Vector3.ZERO, true, ArenaVFX.DamageType.ELECTRIC)
			return

		if sand != null and is_instance_valid(sand):
			var is_sand_or_construct: bool = (body_b == sand or body_b is MagnetConstruct)
			if is_sand_or_construct and v_n >= 8.0 and sand.is_powered_near_world_pos(contact_pos, 1.8):
				_consume_nearest_pylon(body_a, contact_pos)
				var fx_p: Node = _resolve_fx_parent(body_a)
				if fx_p != null and body_a is Node3D:
					ArenaVFX.spawn_lightning_arc(fx_p, contact_pos + Vector3(0.0, 0.8, 0.0), (body_a as Node3D).global_position + Vector3(0.0, 0.8, 0.0), Color(0.28, 0.94, 1.0), 0.30)
				var snd: SoundManager = _find_sound_manager(body_a)
				if snd != null:
					snd.play_electric_zap()
				if body_a.has_method("take_damage") and body_a.get("_dead") != true:
					body_a.call("take_damage", 45.0, "高压电墙撞击", Vector3.ZERO, true, ArenaVFX.DamageType.ELECTRIC)
				if body_a.has_method("enter_shocked_stun"):
					body_a.call("enter_shocked_stun", 2.2)

			var enemy_slam: bool = (body_b == sand and body_a.is_in_group("arena_enemies") and v_n >= 5.0
				and sand.is_within_bounds(contact_pos) and _is_magnetized_near(sand, contact_pos))
			var heated_by_slam: bool = false
			if enemy_slam:
				sand.mark_magnetized_unstable_at_world_pos(contact_pos, 3.4)
				# Hazard mode (high-density test arena): the same hit also heats the
				# wall, so unstable and red-hot always arrive together.
				if sand.magnet_hazard_mode:
					sand.absorb_energy_at_world_pos(contact_pos, 2.0, 0.75)
					heated_by_slam = true
				var fx_parent := _resolve_fx_parent(body_a)
				if fx_parent != null:
					ArenaVFX.spawn_armor_shatter(fx_parent, contact_pos, Vector3.UP * 0.5)
			if not heated_by_slam and body_b == sand and v_n >= 10.0 and sand.is_within_bounds(contact_pos) and _is_magnetized_near(sand, contact_pos):
				sand.absorb_energy_at_world_pos(contact_pos, 2.0, 0.75)


static func other_is_static(node: Node) -> bool:
	return not node.has_method("get_physics_mass")


static func _consume_nearest_pylon(ref_node: Node, pos: Vector3) -> void:
	var tree: SceneTree = ref_node.get_tree()
	if tree == null:
		return
	var best_p: Node = null
	var best_d2: float = 1e9
	for p: Node in tree.get_nodes_in_group("arena_pylons"):
		if p is Node3D and is_instance_valid(p) and not p.is_queued_for_deletion():
			var d2: float = (p as Node3D).global_position.distance_squared_to(pos)
			if d2 < best_d2:
				best_d2 = d2
				best_p = p
	if best_p != null and best_p.has_method("consume_use"):
		best_p.call("consume_use", 1)


static func _get_stiffness(body: Node, contact_pos: Vector3, sand: SandTerrain) -> float:
	if body.has_method("get_collision_stiffness"):
		return float(body.call("get_collision_stiffness"))
	if body == sand and sand != null and is_instance_valid(sand):
		if sand.is_within_bounds(contact_pos) and _is_magnetized_near(sand, contact_pos):
			return ArenaPhysicsConfig.mag_sand_stiffness
		return ArenaPhysicsConfig.loose_sand_stiffness
	if body is MagnetConstruct or body.is_in_group("arena_pylons"):
		return ArenaPhysicsConfig.mag_sand_stiffness
	return ArenaPhysicsConfig.wall_stiffness


static func _is_magnetized_near(sand: SandTerrain, pos: Vector3) -> bool:
	if sand.is_magnetized_at_world_pos(pos):
		return true
	var offsets: Array[Vector3] = [
		Vector3(0.55, 0.0, 0.0), Vector3(-0.55, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.55), Vector3(0.0, 0.0, -0.55),
	]
	for off: Vector3 in offsets:
		var p: Vector3 = pos + off
		if sand.is_within_bounds(p) and sand.is_magnetized_at_world_pos(p):
			return true
	return false


static func _build_kill_tag(other: Node, is_ground: bool) -> String:
	if other is ArenaRoller:
		return "重球撞杀"
	if other is MagnetSandChunk:
		return "磁块砸杀"
	if other is ArenaJackal:
		return "磁豺冲撞"
	if other is ArenaFodder or other is ArenaDrone:
		return "连锁对撞"
	if is_ground:
		return "坠地摔杀"
	if other is MagnetConstruct:
		return "磁墙撞杀"
	return "撞墙击杀"


static func _display_name(node: Node, is_ground: bool = false) -> String:
	if node is ArenaFodder:
		return "噬铁虫"
	if node is ArenaJackal:
		return "磁豺"
	if node is ArenaRoller:
		return "重球"
	if node is ArenaDrone:
		return "无人机"
	if node is MagnetSandChunk:
		return "磁块"
	if node is MagnetConstruct:
		return "磁体结构"
	if node is SandTerrain:
		return "地面" if is_ground else "砂墙"
	return "墙体" if not is_ground else "地面"


static func _resolve_fx_parent(node: Node) -> Node:
	if node == null or not is_instance_valid(node) or not node.is_inside_tree():
		return null
	var scene: Node = node.get_tree().current_scene
	return scene if scene != null else node.get_parent()


static func _find_sound_manager(node: Node) -> SoundManager:
	var scene: Node = node.get_tree().current_scene if (node != null and node.is_inside_tree()) else null
	if scene == null:
		return null
	return scene.get_node_or_null("SoundManager") as SoundManager


static func _prune_cooldowns(now: float) -> void:
	var keep: Dictionary = {}
	for k: Variant in _pair_cooldowns.keys():
		if now - float(_pair_cooldowns[k]) < 1.5:
			keep[k] = _pair_cooldowns[k]
	_pair_cooldowns = keep
