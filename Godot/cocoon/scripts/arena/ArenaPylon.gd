class_name ArenaPylon
extends StaticBody3D

signal expired(pylon: ArenaPylon)

var is_portable: bool = true
var pylon_id: String = ""
var power_radius: float = 4.2
var max_uses: int = 4
var uses_left: int = 4

var _sand: SandTerrain
var _sound: SoundManager
var _visuals: Dictionary = {}
var _charge_label: Label3D
var _zap_timer: float = 0.85
var _cleaning_up: bool = false


func setup(id_str: String, portable: bool, sand: SandTerrain, sound: SoundManager, start_uses: int = 4) -> void:
	pylon_id = id_str
	is_portable = portable
	_sand = sand
	_sound = sound
	power_radius = 4.2 if is_portable else 4.6
	max_uses = maxi(start_uses, 1)
	uses_left = max_uses

	collision_layer = 2
	collision_mask = 0

	var col: CollisionShape3D = CollisionShape3D.new()
	var cyl: CylinderShape3D = CylinderShape3D.new()
	cyl.radius = 0.45 if is_portable else 0.78
	cyl.height = 2.4 if is_portable else 6.0
	col.shape = cyl
	col.position = Vector3(0.0, cyl.height * 0.5, 0.0)
	add_child(col)

	_visuals = ArenaModels.build_power_pylon(self, is_portable, power_radius)

	_charge_label = Label3D.new()
	_charge_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_charge_label.no_depth_test = false
	_charge_label.position = Vector3(0.0, 2.75 if is_portable else 6.4, 0.0)
	_charge_label.pixel_size = 0.0085
	_charge_label.outline_size = 12
	_charge_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_charge_label)
	_update_charge_visuals()

	add_to_group("arena_pylons")

	if _sand != null and is_instance_valid(_sand):
		_sand.set_extra_power_source(pylon_id, global_position, power_radius)


func _exit_tree() -> void:
	if _sand != null and is_instance_valid(_sand) and not pylon_id.is_empty():
		_sand.remove_extra_power_source(pylon_id)


func _physics_process(delta: float) -> void:
	if _cleaning_up:
		return

	var crown: Node3D = _visuals.get("rot_crown") as Node3D
	if crown != null and is_instance_valid(crown):
		crown.rotate_y((2.8 if is_portable else 1.5) * delta)

	if _sand != null and is_instance_valid(_sand) and _sand.is_within_bounds(global_position):
		var floor_y: float = _sand.get_height_at_world_pos(global_position)
		if absf(global_position.y - floor_y) > 0.08:
			global_position.y = floor_y
			_sand.set_extra_power_source(pylon_id, global_position, power_radius)

	_zap_timer -= delta
	if _zap_timer <= 0.0:
		_zap_timer = 1.55
		_try_active_zap()


func _update_charge_visuals() -> void:
	if _charge_label != null and is_instance_valid(_charge_label):
		if uses_left <= 1:
			_charge_label.text = "⚡ 1/%d 即将报废" % max_uses
			_charge_label.modulate = Color(1.0, 0.34, 0.24)
		elif uses_left == 2:
			_charge_label.text = "⚡ %d/%d" % [uses_left, max_uses]
			_charge_label.modulate = Color(1.0, 0.78, 0.25)
		else:
			_charge_label.text = "⚡ %d/%d" % [uses_left, max_uses]
			_charge_label.modulate = Color(0.32, 0.96, 1.0)

	var e_mat: StandardMaterial3D = _visuals.get("energy_mat") as StandardMaterial3D
	if e_mat != null:
		var ratio: float = float(uses_left) / float(maxi(max_uses, 1))
		e_mat.emission_energy_multiplier = lerpf(1.4, 3.2, ratio)
		e_mat.emission = Color(1.0, 0.42, 0.22) if uses_left <= 1 else Color(0.24, 0.92, 1.0)


func consume_use(amount: int = 1) -> void:
	if _cleaning_up:
		return
	uses_left = maxi(uses_left - maxi(amount, 1), 0)
	_update_charge_visuals()
	if uses_left <= 0:
		_scrap_pylon()


func _fx_parent() -> Node:
	if get_tree() != null and get_tree().current_scene != null:
		return get_tree().current_scene
	return get_parent()


func _try_active_zap() -> void:
	if _cleaning_up:
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var best_enemy: Node3D = null
	var best_d2: float = 3.9 * 3.9
	for e: Node in tree.get_nodes_in_group("arena_enemies"):
		if e is Node3D and is_instance_valid(e) and not e.is_queued_for_deletion():
			var d2: float = global_position.distance_squared_to((e as Node3D).global_position)
			if d2 <= best_d2:
				best_d2 = d2
				best_enemy = e as Node3D

	if best_enemy != null and best_enemy.has_method("take_damage"):
		var arc_start: Vector3 = global_position + Vector3(0.0, 2.0, 0.0)
		var arc_end: Vector3 = best_enemy.global_position + Vector3(0.0, 0.8, 0.0)
		ArenaVFX.spawn_lightning_arc(_fx_parent(), arc_start, arc_end, Color(0.28, 0.94, 1.0), 0.25)
		best_enemy.call("take_damage", 36.0, "电塔电弧击杀", Vector3.ZERO, true)
		ArenaVFX.spawn_floating_label(_fx_parent(), arc_end + Vector3(0.0, 0.6, 0.0), "⚡ 电塔 -36", Color(0.32, 0.94, 1.0), 0.85)
		if _sound != null:
			_sound.play_electric_zap()
		consume_use(1)


func trigger_roller_overload(_roller: Node3D) -> void:
	if _cleaning_up:
		return
	var parent_fx: Node = _fx_parent()
	ArenaVFX.spawn_shockwave_ring(parent_fx, global_position + Vector3(0.0, 0.6, 0.0), 7.2, Color(0.35, 0.94, 1.0), 0.45)
	ArenaVFX.spawn_floating_label(parent_fx, global_position + Vector3(0.0, 3.2, 0.0), "⚡ 电塔过载脉冲!", Color(0.35, 0.96, 1.0), 1.15)
	if _sound != null:
		_sound.play_electric_zap()
		_sound.play_explosion()

	var tree: SceneTree = get_tree()
	if tree != null:
		for e: Node in tree.get_nodes_in_group("arena_enemies"):
			if e is Node3D and is_instance_valid(e) and e != _roller and e.has_method("take_damage"):
				var dist: float = global_position.distance_to((e as Node3D).global_position)
				if dist <= 7.2:
					ArenaVFX.spawn_lightning_arc(parent_fx, global_position + Vector3(0.0, 2.2, 0.0), (e as Node3D).global_position + Vector3(0.0, 0.8, 0.0))
					e.call("take_damage", 72.0, "电塔过载连锁", Vector3.ZERO, true)

	consume_use(2)


func _scrap_pylon() -> void:
	if _cleaning_up:
		return
	_cleaning_up = true
	if _sand != null and is_instance_valid(_sand) and not pylon_id.is_empty():
		_sand.remove_extra_power_source(pylon_id)
	var parent_fx: Node = _fx_parent()
	ArenaVFX.spawn_shockwave_ring(parent_fx, global_position + Vector3(0.0, 0.6, 0.0), 3.2, Color(1.0, 0.52, 0.22), 0.35)
	ArenaVFX.spawn_armor_shatter(parent_fx, global_position + Vector3(0.0, 1.2, 0.0), Vector3.UP)
	ArenaVFX.spawn_floating_label(parent_fx, global_position + Vector3(0.0, 2.8, 0.0), "⚡ 电塔过载报废!", Color(1.0, 0.48, 0.22), 1.1)
	if _sound != null:
		_sound.play_armor_break()
		_sound.play_circuit(false)
	expired.emit(self)
	queue_free()
