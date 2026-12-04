class_name ArenaStage
extends Node3D

const EQUIPMENT_KEYS: Array[String] = ["pylon", "bomb", "canister", "shield"]
const EXPLORE_SCENE: String = "res://scenes/tutorial/05_Explore.tscn"
const SPAWN_BAYS: Array[Vector3] = [
	Vector3(0.0, 0.25, -21.5),
	Vector3(0.0, 0.25, 21.5),
	Vector3(-21.5, 0.25, 0.0),
	Vector3(21.5, 0.25, 0.0),
]

var wave: int = 0
var score: int = 0
var combo: int = 0
var combo_timer: float = 0.0
var total_kills: int = 0
var crystals: int = 0
var total_crystals_earned: int = 0

var max_hp: float = 100.0
var hp: float = 100.0
var _invuln_timer: float = 0.0

var inventory: Dictionary = {"pylon": 0, "bomb": 0, "canister": 0, "shield": 0}
var upgrades: Dictionary = {"throw": 0, "brush": 0, "hp": 0, "magnet": 0}
var selected_slot: int = 1
var _pylon_preview: Node3D = null

var _spawn_queue: Array[String] = []
var _spawn_cooldown: float = 0.0
var _intermission_timer: float = -1.0
var _waiting_next_wave: bool = false
var _victory_prompt_shown: bool = false
var _endless_unlocked: bool = false
var _shop_open: bool = false
var _game_over: bool = false
var _returning: bool = false
var _portable_pylons: Array[ArenaPylon] = []
var _pylon_uid: int = 0
var _crystal_combo_pitch: float = 1.0
var _crystal_pitch_timer: float = 0.0

@onready var sand: SandTerrain = $SandTerrain
@onready var player: Player = $Player
@onready var hud: ArenaHUD = $ArenaHUD
@onready var sound: SoundManager = $SoundManager
@onready var arch_root: Node3D = $ArenaArchitecture
@onready var pylons_root: Node3D = $Pylons
@onready var enemies_root: Node3D = $Enemies
@onready var crystals_root: Node3D = $Crystals
@onready var gadgets_root: Node3D = $Gadgets


func _ready() -> void:
	sand.use_primary_power_source = false
	sand.power_network_enabled = true
	sand.set_height_profile(_initial_arena_height)

	ArenaModels.build_arena_architecture(arch_root)
	_pylon_preview = ArenaModels.build_pylon_placement_ghost(4.2)
	_pylon_preview.visible = false
	add_child(_pylon_preview)

	player.set_sand_terrain(sand)
	player.set_sound_manager(sound)
	player.brush_enabled = true
	player.lift_enabled = true
	player.speed_changed.connect(_on_speed_changed)
	player.brush_radius_changed.connect(_on_brush_changed)
	player.target_prompt_changed.connect(hud.set_target_prompt)
	player.reset_requested.connect(restart_arena)
	player.held_item_primary_pressed.connect(use_selected_item)
	player.held_item_secondary_pressed.connect(func() -> void: select_slot(1))

	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		if gs.has_signal("sculpt_shape_changed"):
			gs.sculpt_shape_changed.connect(_on_sculpt_ui_changed)
		if gs.has_signal("sculpt_mode_changed"):
			gs.sculpt_mode_changed.connect(_on_sculpt_ui_changed)

	hud.shop_buy_requested.connect(try_buy_item)
	hud.shop_close_requested.connect(_close_shop)
	hud.restart_requested.connect(restart_arena)
	hud.return_hub_requested.connect(_return_to_explore)
	hud.continue_endless_requested.connect(_continue_endless)

	_apply_upgrades()
	select_slot(1)
	_refresh_all_hud()
	start_wave(1)


func _exit_tree() -> void:
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and gs.active_modal_close_callback == Callable(self, "_close_shop"):
		gs.active_modal_close_callback = Callable()


func _initial_arena_height(x: float, z: float) -> float:
	# 4 off-center loose iron-sand dunes ready for quick wall building / Q-slicing
	var p: Vector2 = Vector2(x, z)
	var mounds: Array[Vector2] = [
		Vector2(-6.5, -5.5),
		Vector2(6.5, -5.5),
		Vector2(-6.5, 4.5),
		Vector2(6.5, 4.5),
	]
	var h: float = 0.0
	for m: Vector2 in mounds:
		var d: float = p.distance_to(m)
		if d < 3.4:
			h = maxf(h, 1.15 * (1.0 - smoothstep(0.6, 3.4, d)))
	return h


func _unhandled_input(event: InputEvent) -> void:
	if _returning:
		return
	if event.is_action_pressed("continue_tutorial"):
		get_viewport().set_input_as_handled()
		_return_to_explore()
		return

	if _shop_open or _game_over or hud._end_dim.visible:
		return
	if event.is_action_pressed("arena_shop"):
		get_viewport().set_input_as_handled()
		_set_shop_open(true)
		return
	if event.is_action_pressed("arena_previous_slot") or event.is_action_pressed("arena_next_slot"):
		var step := 1 if event.is_action_pressed("arena_next_slot") else -1
		_cycle_equipment(step)
		return
	if event.is_action_pressed("arena_next_wave"):
		_start_waiting_wave()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_B:
				_set_shop_open(true)
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				select_slot(int(event.physical_keycode) - KEY_1 + 1)
			KEY_N:
				_start_waiting_wave()


func _cycle_equipment(step: int) -> void:
	for offset: int in range(1, 6):
		var slot := posmod(selected_slot - 1 + offset * step, 5) + 1
		if slot == 1 or int(inventory.get(EQUIPMENT_KEYS[slot - 2], 0)) > 0:
			select_slot(slot)
			return


func _start_waiting_wave() -> void:
	if _waiting_next_wave:
		_waiting_next_wave = false
		_intermission_timer = -1.0
		start_wave(wave + 1)


func _physics_process(delta: float) -> void:
	if sound != null and sand != null:
		sound.set_avalanche_loop(sand.active_collapse_intensity)

	if _invuln_timer > 0.0:
		_invuln_timer = maxf(_invuln_timer - delta, 0.0)
	if _crystal_pitch_timer > 0.0:
		_crystal_pitch_timer -= delta
		if _crystal_pitch_timer <= 0.0:
			_crystal_combo_pitch = 1.0
	if combo > 0:
		combo_timer -= delta
		if combo_timer <= 0.0:
			combo = 0
			hud.set_score_and_combo(score, combo)

	if _game_over:
		if _pylon_preview != null:
			_pylon_preview.visible = false
		return

	if _pylon_preview != null:
		if selected_slot == 2 and not _shop_open and DisplayServer.mouse_get_mode() == DisplayServer.MOUSE_MODE_CAPTURED:
			_pylon_preview.visible = true
			_pylon_preview.global_position = _compute_pylon_deploy_pos()
		else:
			_pylon_preview.visible = false

	if not _spawn_queue.is_empty():
		_spawn_cooldown -= delta
		if _spawn_cooldown <= 0.0:
			_spawn_cooldown = 0.85
			var enemy_type: String = _spawn_queue.pop_front()
			_spawn_enemy_at_bay(enemy_type)

	if _waiting_next_wave:
		hud.set_wave_status(wave, 0, true)
	elif _spawn_queue.is_empty():
		var alive: int = _get_alive_enemy_count()
		hud.set_wave_status(wave, alive, false)
		if alive == 0:
			_on_wave_cleared()


func _get_alive_enemy_count() -> int:
	var count: int = 0
	for child: Node in enemies_root.get_children():
		if is_instance_valid(child) and not child.is_queued_for_deletion():
			count += 1
	return count


func start_wave(wave_num: int) -> void:
	wave = wave_num
	_waiting_next_wave = false
	_intermission_timer = -1.0
	_spawn_queue.clear()

	var n_jackals: int = 3
	var n_drones: int = 0
	var n_rollers: int = 0
	match wave_num:
		1:
			n_jackals = 3; n_drones = 0; n_rollers = 0
		2:
			n_jackals = 2; n_drones = 2; n_rollers = 0
		3:
			n_jackals = 2; n_drones = 2; n_rollers = 1
		4:
			n_jackals = 3; n_drones = 2; n_rollers = 2
		5:
			n_jackals = 4; n_drones = 3; n_rollers = 2
		_:
			n_jackals = 3 + wave_num / 2
			n_drones = 2 + wave_num / 3
			n_rollers = 1 + wave_num / 2

	for _i: int in range(n_jackals):
		_spawn_queue.append("jackal")
	for _i: int in range(n_drones):
		_spawn_queue.append("drone")
	for _i: int in range(n_rollers):
		_spawn_queue.append("roller")

	_spawn_cooldown = 0.25
	var total_wave_enemies: int = _spawn_queue.size()
	hud.set_wave_status(wave, total_wave_enemies)
	hud.show_banner("第 %d 波入侵开始! (%d 名敌人)" % [wave, total_wave_enemies], Color(1.0, 0.72, 0.26), 2.4)
	if sound != null:
		sound.play_jackal_alert()


func _spawn_enemy_at_bay(enemy_type: String) -> void:
	var best_bays: Array[Vector3] = []
	for b: Vector3 in SPAWN_BAYS:
		if player == null or b.distance_to(player.global_position) >= 13.5:
			best_bays.append(b)
	var bay: Vector3 = SPAWN_BAYS[randi() % SPAWN_BAYS.size()] if best_bays.is_empty() else best_bays[randi() % best_bays.size()]
	var jitter: Vector3 = Vector3(randf_range(-2.2, 2.2), 0.0, randf_range(-2.2, 2.2))
	var spawn_pos: Vector3 = Vector3(clampf(bay.x + jitter.x, -21.5, 21.5), 0.3, clampf(bay.z + jitter.z, -21.5, 21.5))
	spawn_pos.y = maxf(sand.get_height_at_world_pos(spawn_pos), 0.0) + 0.35

	var hp_mult: float = 1.0 + maxf(float(wave - 5), 0.0) * 0.12
	var enemy: Node3D = null
	match enemy_type:
		"jackal":
			var j: ArenaJackal = ArenaJackal.new()
			j.setup(sand, player, sound, hp_mult)
			enemy = j
		"drone":
			var d: ArenaDrone = ArenaDrone.new()
			d.setup(sand, player, sound, hp_mult)
			spawn_pos.y += 4.2
			enemy = d
		"roller":
			var r: ArenaRoller = ArenaRoller.new()
			r.setup(sand, player, sound, hp_mult)
			spawn_pos.y += 1.05
			enemy = r

	if enemy != null:
		enemies_root.add_child(enemy)
		enemy.global_position = spawn_pos
		enemy.connect("died", _on_enemy_died)
		enemy.connect("player_hit", _on_player_damaged)


func _on_enemy_died(_enemy: Node3D, world_pos: Vector3, kill_tag: String, crystal_val: int, sand_vol: float) -> void:
	total_kills += 1
	combo += 1
	combo_timer = 6.0
	var pts: int = (100 + crystal_val * 2) * combo
	score += pts
	hud.set_score_and_combo(score, combo)
	hud.push_kill_feed("%s  +%d分 (x%d)" % [kill_tag, pts, combo])

	# Replenish loose iron sand where enemy fell
	if sand.is_within_bounds(world_pos):
		sand.drop_loose_sand(world_pos, 2.3, sand_vol)

	# Drop shimmering mineral crystals
	var total_val: int = int(round(float(crystal_val) * (1.0 + float(upgrades["magnet"]) * 0.2)))
	var drop_count: int = 3 if total_val >= 30 else 2
	var per_val: int = maxi(total_val / drop_count, 5)
	var remainder: int = total_val - per_val * drop_count
	var tier: int = 2 if crystal_val >= 35 else (1 if crystal_val >= 25 else 0)

	for i: int in range(drop_count):
		var c: ArenaCrystal = ArenaCrystal.new()
		var val_i: int = per_val + (remainder if i == 0 else 0)
		var ang: float = randf_range(0.0, TAU)
		var init_v: Vector3 = Vector3(cos(ang) * randf_range(2.2, 4.5), randf_range(5.2, 7.6), sin(ang) * randf_range(2.2, 4.5))
		c.setup(sand, player, sound, self, val_i, tier, init_v)
		crystals_root.add_child(c)
		c.global_position = world_pos + Vector3(0.0, 0.7, 0.0)
		c.collected.connect(_on_crystal_collected)


func _on_crystal_collected(value: int, world_pos: Vector3) -> void:
	crystals += value
	total_crystals_earned += value
	_crystal_combo_pitch = minf(_crystal_combo_pitch + 0.06, 1.45)
	_crystal_pitch_timer = 1.6
	if sound != null:
		sound.play_crystal_pickup(_crystal_combo_pitch)
	hud.set_crystals(crystals)
	ArenaVFX.spawn_floating_label(crystals_root, world_pos + Vector3(0.0, 0.7, 0.0), "+%d ◆" % value, Color(0.32, 0.96, 1.0), 0.9)


func get_crystal_magnet_radius() -> float:
	return 7.5 + float(upgrades["magnet"]) * 3.5


func _on_wave_cleared() -> void:
	_waiting_next_wave = true
	_intermission_timer = -1.0
	hud.set_wave_status(wave, 0, true)
	hud.show_banner("第 %d 波已清空" % wave, Color(0.32, 0.96, 1.0), 4.5)

	if wave == 5 and not _victory_prompt_shown and not _endless_unlocked:
		_victory_prompt_shown = true
		var gs: Node = get_node_or_null("/root/GameState")
		if gs != null:
			gs.mark_challenge_completed("res://scenes/tutorial/11_Arena.tscn")
			gs.active_modal_close_callback = Callable()
		if sound != null:
			sound.play_victory()
		get_tree().paused = true
		DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)
		hud.show_end_screen(true, wave, score, total_kills, total_crystals_earned)
		return

	if sound != null:
		sound.play_victory()


func _continue_endless() -> void:
	_endless_unlocked = true
	hud.hide_end_screen()
	get_tree().paused = false
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED)
	start_wave(wave + 1)


func _on_player_damaged(dmg: float, knockback: Vector3) -> void:
	if _invuln_timer > 0.0 or _game_over:
		return
	_invuln_timer = 0.85
	hp = maxf(hp - dmg, 0.0)
	hud.set_hp(hp, max_hp)
	if player != null:
		player.apply_external_knockback(knockback)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.flash_hit()
	if sound != null:
		sound.play_hit()
	if hp <= 0.0:
		_trigger_defeat()


func _trigger_defeat() -> void:
	_game_over = true
	_set_shop_open(false)
	get_tree().paused = true
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE)
	hud.show_end_screen(false, wave, score, total_kills, total_crystals_earned)


func _compute_pylon_deploy_pos() -> Vector3:
	if player == null:
		return Vector3.ZERO
	var aim: Dictionary = player.get_aim_ray(15.0)
	var deploy_pos: Vector3
	var hit: Dictionary = aim.get("hit", {})
	if not hit.is_empty():
		deploy_pos = hit.get("position", player.global_position)
	else:
		var fwd: Vector3 = aim.get("forward", -player.transform.basis.z)
		var flat_f: Vector3 = Vector3(fwd.x, 0.0, fwd.z)
		var dir: Vector3 = flat_f.normalized() if flat_f.length_squared() > 0.001 else Vector3.FORWARD
		deploy_pos = player.global_position + dir * 4.2
	deploy_pos.x = clampf(deploy_pos.x, -21.5, 21.5)
	deploy_pos.z = clampf(deploy_pos.z, -21.5, 21.5)
	deploy_pos.y = sand.get_height_at_world_pos(deploy_pos)
	return deploy_pos


func select_slot(slot: int) -> bool:
	if _game_over or player == null:
		return false
	if slot == 1:
		selected_slot = 1
		player.set_custom_held_item(false)
		if _pylon_preview != null:
			_pylon_preview.visible = false
		hud.set_selected_slot(1)
		return true

	var key_map: Dictionary = {2: "pylon", 3: "bomb", 4: "canister", 5: "shield"}
	var label_map: Dictionary = {2: "便携电塔", 3: "磁暴炸弹", 4: "磁砂罐", 5: "护盾修复"}
	var prompt_map: Dictionary = {
		2: "[左键] 放置便携电塔 (4次充能后报废) · [右键 / 1] 切回磁力枪",
		3: "[左键] 投掷磁暴炸弹 · [右键 / 1] 切回磁力枪",
		4: "[左键] 投掷磁砂补给罐 · [右键 / 1] 切回磁力枪",
		5: "[左键] 激活护盾修复 (+45) · [右键 / 1] 切回磁力枪",
	}
	if not key_map.has(slot):
		return false

	var key: String = key_map[slot]
	if int(inventory.get(key, 0)) <= 0:
		hud.show_banner("%s 已用完，可在军械库补充" % label_map[slot], Color(1.0, 0.45, 0.3), 1.6)
		return false

	selected_slot = slot
	var prop: Node3D = ArenaModels.build_held_item_viewmodel(key)
	player.set_custom_held_item(true, prop, prompt_map[slot])
	player.set_primary_lockout(0.08)
	hud.set_selected_slot(slot)
	hud.flash_slot(slot - 1)
	return true


func use_selected_item() -> bool:
	if _game_over or _shop_open or player == null or selected_slot <= 1:
		return false

	match selected_slot:
		2:
			if int(inventory["pylon"]) <= 0:
				select_slot(1)
				return false
			var deploy_pos: Vector3 = _compute_pylon_deploy_pos()
			inventory["pylon"] = int(inventory["pylon"]) - 1
			_deploy_portable_pylon(deploy_pos)
			player.play_held_item_use_anim()
			hud.flash_slot(1)
			hud.set_inventory(inventory, upgrades)
			if int(inventory["pylon"]) <= 0:
				select_slot(1)
			return true

		3:
			if int(inventory["bomb"]) <= 0:
				select_slot(1)
				return false
			inventory["bomb"] = int(inventory["bomb"]) - 1
			_throw_gadget(ArenaGadget.Type.MAG_BOMB, 19.0, 4.2)
			player.play_held_item_use_anim()
			hud.flash_slot(2)
			hud.set_inventory(inventory, upgrades)
			if int(inventory["bomb"]) <= 0:
				select_slot(1)
			return true

		4:
			if int(inventory["canister"]) <= 0:
				select_slot(1)
				return false
			inventory["canister"] = int(inventory["canister"]) - 1
			_throw_gadget(ArenaGadget.Type.SAND_CANISTER, 21.5, 2.5)
			player.play_held_item_use_anim()
			hud.flash_slot(3)
			hud.set_inventory(inventory, upgrades)
			if int(inventory["canister"]) <= 0:
				select_slot(1)
			return true

		5:
			if int(inventory["shield"]) <= 0:
				select_slot(1)
				return false
			if hp >= max_hp - 0.1:
				hud.show_banner("护盾已满无需修复", Color(0.75, 0.92, 1.0), 1.4)
				return false
			inventory["shield"] = int(inventory["shield"]) - 1
			hp = minf(hp + 45.0, max_hp)
			hud.set_hp(hp, max_hp)
			player.play_held_item_use_anim()
			hud.flash_slot(4)
			hud.set_inventory(inventory, upgrades)
			if sound != null:
				sound.play_circuit(true)
			hud.show_banner("护盾恢复 +45", Color(0.32, 0.95, 1.0), 1.5)
			if int(inventory["shield"]) <= 0:
				select_slot(1)
			return true

	return false


func _deploy_portable_pylon(world_pos: Vector3) -> ArenaPylon:
	while _portable_pylons.size() >= 4:
		var old_p: ArenaPylon = _portable_pylons.pop_front()
		if is_instance_valid(old_p):
			old_p.queue_free()

	_pylon_uid += 1
	var p: ArenaPylon = ArenaPylon.new()
	p.name = "PortablePylon_%d" % _pylon_uid
	pylons_root.add_child(p)
	p.global_position = world_pos
	p.setup("portable_%d" % _pylon_uid, true, sand, sound, 4)
	p.expired.connect(func(ret_p: ArenaPylon) -> void: _portable_pylons.erase(ret_p))
	_portable_pylons.append(p)
	if sound != null:
		sound.play_deploy()
	ArenaVFX.spawn_shockwave_ring(self, world_pos, 4.2, Color(0.28, 0.92, 1.0), 0.35)
	return p


func _throw_gadget(g_type: ArenaGadget.Type, fwd_speed: float, up_boost: float) -> ArenaGadget:
	var g: ArenaGadget = ArenaGadget.new()
	g.setup(g_type, sand, sound)
	gadgets_root.add_child(g)
	var origin: Vector3 = player.camera.global_position
	var fwd: Vector3 = -player.camera.global_transform.basis.z
	g.global_position = origin + fwd * 1.15
	g.linear_velocity = fwd.normalized() * fwd_speed + Vector3(0.0, up_boost, 0.0)
	if sound != null:
		sound.play_throw()
	return g


func try_buy_item(item_id: String) -> bool:
	var purchased: bool = false
	match item_id:
		"buy_pylon":
			if crystals >= 40:
				crystals -= 40
				inventory["pylon"] = int(inventory["pylon"]) + 1
				purchased = true
		"buy_bomb":
			if crystals >= 35:
				crystals -= 35
				inventory["bomb"] = int(inventory["bomb"]) + 2
				purchased = true
		"buy_canister":
			if crystals >= 25:
				crystals -= 25
				inventory["canister"] = int(inventory["canister"]) + 2
				purchased = true
		"buy_shield":
			if crystals >= 35:
				crystals -= 35
				inventory["shield"] = int(inventory["shield"]) + 1
				purchased = true
		"upg_throw":
			var lv: int = int(upgrades["throw"])
			var costs: Array[int] = [60, 100, 150]
			if lv < 3 and crystals >= costs[lv]:
				crystals -= costs[lv]
				upgrades["throw"] = lv + 1
				purchased = true
		"upg_brush":
			var lv: int = int(upgrades["brush"])
			var costs: Array[int] = [55, 95, 140]
			if lv < 3 and crystals >= costs[lv]:
				crystals -= costs[lv]
				upgrades["brush"] = lv + 1
				purchased = true
		"upg_hp":
			var lv: int = int(upgrades["hp"])
			var costs: Array[int] = [70, 110, 160]
			if lv < 3 and crystals >= costs[lv]:
				crystals -= costs[lv]
				upgrades["hp"] = lv + 1
				hp = minf(hp + 30.0, 100.0 + float(lv + 1) * 30.0)
				purchased = true
		"upg_magnet":
			var lv: int = int(upgrades["magnet"])
			var costs: Array[int] = [50, 85, 130]
			if lv < 3 and crystals >= costs[lv]:
				crystals -= costs[lv]
				upgrades["magnet"] = lv + 1
				purchased = true

	if purchased:
		_apply_upgrades()
		_refresh_all_hud()
		if sound != null:
			sound.play_shop_buy()
	return purchased


func _apply_upgrades() -> void:
	var throw_lv: int = int(upgrades["throw"])
	var brush_lv: int = int(upgrades["brush"])
	var hp_lv: int = int(upgrades["hp"])
	max_hp = 100.0 + float(hp_lv) * 30.0
	hp = minf(hp, max_hp)
	if player != null:
		player.throw_speed_multiplier = 1.0 + float(throw_lv) * 0.25
		player.chunk_damage_multiplier = 1.0 + float(throw_lv) * 0.25
		player.raise_speed_multiplier = 1.0 + float(brush_lv) * 0.28
		player.max_brush_radius = 6.0 + float(brush_lv) * 1.0


func _refresh_all_hud() -> void:
	hud.set_crystals(crystals)
	hud.set_hp(hp, max_hp)
	hud.set_inventory(inventory, upgrades)
	hud.set_score_and_combo(score, combo)
	if player != null:
		hud.set_readout(0.0, false, player.brush_radius)


func _set_shop_open(open: bool) -> void:
	_shop_open = open
	hud.set_shop_visible(open)
	get_tree().paused = open
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_VISIBLE if open else DisplayServer.MOUSE_MODE_CAPTURED)
	if not open and player != null:
		player.set_primary_lockout(0.18)
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.active_modal_close_callback = Callable(self, "_close_shop") if open else Callable()


func _close_shop() -> void:
	if _shop_open:
		_set_shop_open(false)


func restart_arena() -> void:
	_waiting_next_wave = false
	_intermission_timer = -1.0
	_set_shop_open(false)
	hud.hide_end_screen()
	get_tree().paused = false
	DisplayServer.mouse_set_mode(DisplayServer.MOUSE_MODE_CAPTURED)

	for child: Node in enemies_root.get_children():
		child.queue_free()
	for child: Node in crystals_root.get_children():
		child.queue_free()
	for child: Node in gadgets_root.get_children():
		child.queue_free()
	for p: ArenaPylon in _portable_pylons:
		if is_instance_valid(p):
			p.queue_free()
	_portable_pylons.clear()

	sand.reset_terrain()
	sand.set_height_profile(_initial_arena_height)

	player.respawn()
	wave = 0
	score = 0
	combo = 0
	combo_timer = 0.0
	total_kills = 0
	crystals = 0
	total_crystals_earned = 0
	_invuln_timer = 0.0
	_game_over = false
	_victory_prompt_shown = false
	_endless_unlocked = false
	inventory = {"pylon": 0, "bomb": 0, "canister": 0, "shield": 0}
	upgrades = {"throw": 0, "brush": 0, "hp": 0, "magnet": 0}
	hp = 100.0
	max_hp = 100.0
	_apply_upgrades()
	select_slot(1)
	hud.clear_kill_feed()
	_refresh_all_hud()
	start_wave(1)


func _on_speed_changed(speed: float, sliding: bool) -> void:
	hud.set_readout(speed, sliding, player.brush_radius)


func _on_sculpt_ui_changed(_v: int) -> void:
	_on_brush_changed(player.brush_radius)


func _on_brush_changed(_r: float) -> void:
	if player != null:
		var spd: float = Vector2(player.velocity.x, player.velocity.z).length()
		hud.set_readout(spd, false, player.brush_radius)


func _return_to_explore() -> void:
	if _returning:
		return
	_returning = true
	_set_shop_open(false)
	get_tree().paused = false
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null:
		gs.transition_to_scene(EXPLORE_SCENE, false)
	else:
		get_tree().call_deferred("change_scene_to_file", EXPLORE_SCENE)
