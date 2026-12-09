extends RefCounted

const SAVE_PATH := "user://cocoon_tuning_presets.json"
const MACRO_CONTROLS := [
	[&"macro_cruise_speed", "地形巡航速度", 16.0, 38.0, 0.5, 1],
	[&"macro_mag_rail_power", "磁轨助推倍率", 0.0, 2.0, 0.05, 2],
	[&"macro_burst_speed", "技巧爆发上限", 24.0, 50.0, 0.5, 1],
	[&"macro_sand_grip", "散砂抓地摩擦", 0.0, 0.35, 0.005, 3],
]
const BUILTIN_PRESETS := {
	"default": {
		"label": "默认平衡", "macro_cruise_speed": 29.0, "macro_mag_rail_power": 1.0,
		"macro_burst_speed": 36.0, "macro_sand_grip": 0.15,
		"slide_friction_magnetized": 0.0, "slide_carve_rate": 3.0,
	},
	"ice_flow": {
		"label": "极速滑冰", "macro_cruise_speed": 33.0, "macro_mag_rail_power": 1.3,
		"macro_burst_speed": 42.0, "macro_sand_grip": 0.08,
		"slide_friction_magnetized": 0.0, "slide_carve_rate": 2.7,
	},
	"heavy_control": {
		"label": "重型精准", "macro_cruise_speed": 24.0, "macro_mag_rail_power": 0.85,
		"macro_burst_speed": 32.0, "macro_sand_grip": 0.22,
		"slide_friction_magnetized": 0.02, "slide_carve_rate": 3.6,
	},
}
const ARENA_DEFAULTS := {
	"mag_field_radius": 18.0,
	"mag_field_pull_force": 520.0,
	"mag_gun_pull_accel": 56.0,
	"mag_gun_max_speed": 36.0,
	"mag_gun_range": 54.0,
	"mag_gun_detach_distance": 3.2,
	"mag_gun_mode": 1,
	"mag_gun_capped_speed": 22.0,
	"mag_gun_swing_reel_accel": 10.0,
	"mag_orb_duration": 5.0,
	"mag_orb_cooldown": 3.5,
	"mag_grapple_cooldown": 4.5,
	"mag_grapple_slingshot_accel": 28.0,
	"explosion_boost_enabled": true,
	"explosion_boost_strength": 12.0,
	"explosion_boost_radius": 8.0,
	"explosion_boost_steer_enabled": true,
	"explosion_boost_steer_blend": 0.28,
	"explosion_boost_control_enabled": true,
	"explosion_boost_control_duration": 0.40,
	"explosion_boost_control_mult": 2.2,
}


static func capture_snapshot(cfg) -> Dictionary:
	var movement := {}
	for key: String in cfg.DEFAULTS:
		movement[key] = cfg.get(key)
	return {"movement": movement, "arena": _capture_arena()}


static func apply_snapshot(cfg, snapshot: Dictionary) -> void:
	_apply_values(cfg, snapshot.get("movement"), cfg.DEFAULTS)
	_apply_arena(snapshot.get("arena"))


static func _capture_arena() -> Dictionary:
	return {
		"mag_field_radius": ArenaPhysicsConfig.mag_field_radius,
		"mag_field_pull_force": ArenaPhysicsConfig.mag_field_pull_force,
		"mag_gun_pull_accel": ArenaPhysicsConfig.mag_gun_pull_accel,
		"mag_gun_max_speed": ArenaPhysicsConfig.mag_gun_max_speed,
		"mag_gun_range": ArenaPhysicsConfig.mag_gun_range,
		"mag_gun_detach_distance": ArenaPhysicsConfig.mag_gun_detach_distance,
		"mag_gun_mode": ArenaPhysicsConfig.mag_gun_mode,
		"mag_gun_capped_speed": ArenaPhysicsConfig.mag_gun_capped_speed,
		"mag_gun_swing_reel_accel": ArenaPhysicsConfig.mag_gun_swing_reel_accel,
		"mag_orb_duration": ArenaPhysicsConfig.mag_orb_duration,
		"mag_orb_cooldown": ArenaPhysicsConfig.mag_orb_cooldown,
		"mag_grapple_cooldown": ArenaPhysicsConfig.mag_grapple_cooldown,
		"mag_grapple_slingshot_accel": ArenaPhysicsConfig.mag_grapple_slingshot_accel,
		"explosion_boost_enabled": ArenaPhysicsConfig.explosion_boost_enabled,
		"explosion_boost_strength": ArenaPhysicsConfig.explosion_boost_strength,
		"explosion_boost_radius": ArenaPhysicsConfig.explosion_boost_radius,
		"explosion_boost_steer_enabled": ArenaPhysicsConfig.explosion_boost_steer_enabled,
		"explosion_boost_steer_blend": ArenaPhysicsConfig.explosion_boost_steer_blend,
		"explosion_boost_control_enabled": ArenaPhysicsConfig.explosion_boost_control_enabled,
		"explosion_boost_control_duration": ArenaPhysicsConfig.explosion_boost_control_duration,
		"explosion_boost_control_mult": ArenaPhysicsConfig.explosion_boost_control_mult,
	}


static func _apply_arena(values: Variant) -> void:
	if not values is Dictionary:
		return
	var arena := _capture_arena()
	for key: String in ARENA_DEFAULTS:
		var value: Variant = values.get(key)
		if key == "mag_gun_mode" and (not _is_valid_value(value, 0) or value < 0 or value > 2):
			continue
		if _is_valid_value(value, ARENA_DEFAULTS[key]):
			arena[key] = value
	ArenaPhysicsConfig.mag_field_radius = arena.mag_field_radius
	ArenaPhysicsConfig.mag_field_pull_force = arena.mag_field_pull_force
	ArenaPhysicsConfig.mag_gun_pull_accel = arena.mag_gun_pull_accel
	ArenaPhysicsConfig.mag_gun_max_speed = arena.mag_gun_max_speed
	ArenaPhysicsConfig.mag_gun_range = arena.mag_gun_range
	ArenaPhysicsConfig.mag_gun_detach_distance = arena.mag_gun_detach_distance
	ArenaPhysicsConfig.mag_gun_mode = int(arena.mag_gun_mode)
	ArenaPhysicsConfig.mag_gun_capped_speed = arena.mag_gun_capped_speed
	ArenaPhysicsConfig.mag_gun_swing_reel_accel = arena.mag_gun_swing_reel_accel
	ArenaPhysicsConfig.mag_orb_duration = arena.mag_orb_duration
	ArenaPhysicsConfig.mag_orb_cooldown = arena.mag_orb_cooldown
	ArenaPhysicsConfig.mag_grapple_cooldown = arena.mag_grapple_cooldown
	ArenaPhysicsConfig.mag_grapple_slingshot_accel = arena.mag_grapple_slingshot_accel
	ArenaPhysicsConfig.explosion_boost_enabled = arena.explosion_boost_enabled
	ArenaPhysicsConfig.explosion_boost_strength = arena.explosion_boost_strength
	ArenaPhysicsConfig.explosion_boost_radius = arena.explosion_boost_radius
	ArenaPhysicsConfig.explosion_boost_steer_enabled = arena.explosion_boost_steer_enabled
	ArenaPhysicsConfig.explosion_boost_steer_blend = arena.explosion_boost_steer_blend
	ArenaPhysicsConfig.explosion_boost_control_enabled = arena.explosion_boost_control_enabled
	ArenaPhysicsConfig.explosion_boost_control_duration = arena.explosion_boost_control_duration
	ArenaPhysicsConfig.explosion_boost_control_mult = arena.explosion_boost_control_mult


static func _apply_values(target: Object, values: Variant, defaults: Dictionary) -> void:
	if not values is Dictionary:
		return
	for key: String in defaults:
		var value: Variant = values.get(key)
		if _is_valid_value(value, defaults[key]):
			target.set(key, value)


static func _is_valid_value(value: Variant, default_value: Variant) -> bool:
	if default_value is bool:
		return value is bool
	if default_value is int:
		# JSON decodes saved integer values as floats.
		return value is int or (value is float and is_finite(value) and value == floorf(value))
	return (value is float or value is int) and is_finite(float(value))


static func apply_builtin(cfg, preset_id: String) -> String:
	if not BUILTIN_PRESETS.has(preset_id):
		return ""
	var preset: Dictionary = BUILTIN_PRESETS[preset_id]
	cfg.reset_defaults()
	_apply_arena(ARENA_DEFAULTS)
	_apply_values(cfg, preset, cfg.DEFAULTS)
	cfg.apply_macro_tuning(true)
	return preset.label


static func _read_slots() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	return data if data is Dictionary else {}


static func _get_slot(slots: Dictionary, slot_key: String) -> Dictionary:
	if slot_key not in ["A", "B"]:
		return {}
	var slot: Variant = slots.get(slot_key)
	if slot is Dictionary and slot.get("movement") is Dictionary and slot.get("arena") is Dictionary:
		return slot
	return {}


static func save_user_slot(slot_key: String, cfg) -> bool:
	if slot_key not in ["A", "B"]:
		return false
	var slots := _read_slots()
	slots[slot_key] = capture_snapshot(cfg)
	var temp_path := SAVE_PATH + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(JSON.stringify(slots, "\t"))
	file.close()
	return written and DirAccess.rename_absolute(temp_path, SAVE_PATH) == OK


static func load_user_slot(slot_key: String, cfg) -> bool:
	var snapshot := _get_slot(_read_slots(), slot_key)
	if snapshot.is_empty():
		return false
	apply_snapshot(cfg, snapshot)
	return true


static func has_user_slot(slot_key: String) -> bool:
	return not _get_slot(_read_slots(), slot_key).is_empty()


static func toggle_ab(cfg, current_slot: String) -> Dictionary:
	var slots := _read_slots()
	var has_a := not _get_slot(slots, "A").is_empty()
	var has_b := not _get_slot(slots, "B").is_empty()
	if not has_a and not has_b:
		return {"ok": false, "slot": current_slot, "message": "请先保存方案 A 或 B"}
	var next_slot := "A" if has_a else "B"
	if has_a and has_b and current_slot == "A":
		next_slot = "B"
	elif not (has_a and has_b) and current_slot == next_slot:
		return {"ok": true, "slot": "default", "message": apply_builtin(cfg, "default")}
	apply_snapshot(cfg, slots[next_slot])
	return {"ok": true, "slot": next_slot, "message": "方案 " + next_slot}


static func export_text(cfg) -> String:
	var snapshot := capture_snapshot(cfg)
	var lines := PackedStringArray(["Cocoon · 手感配置", "", "宏观手感"])
	for spec: Array in MACRO_CONTROLS:
		lines.append("%s (%s) = %s" % [spec[1], spec[0], snapshot.movement[spec[0]]])
	lines.append_array(["", "移动参数"])
	for key: String in snapshot.movement:
		if not key.begins_with("macro_"):
			lines.append("%s = %s" % [key, snapshot.movement[key]])
	lines.append_array(["", "战场武器"])
	for key: String in snapshot.arena:
		lines.append("%s = %s" % [key, snapshot.arena[key]])
	return "\n".join(lines)


static func build_preset_buttons(parent: Container, action: Callable) -> void:
	var buttons := GridContainer.new()
	buttons.columns = 3
	parent.add_child(buttons)
	for id: String in BUILTIN_PRESETS:
		_add_button(buttons, BUILTIN_PRESETS[id].label, action.bind(id))
	_add_button(buttons, "存为A", action.bind("A"))
	_add_button(buttons, "存为B", action.bind("B"))
	_add_button(buttons, "F8 切A/B", action.bind("toggle"))
	_add_button(buttons, "复制配置", action.bind("copy"))


static func _add_button(parent: Container, caption: String, action: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	parent.add_child(button)


static func run_preset_action(cfg, action: String, current_slot: String) -> Dictionary:
	match action:
		"toggle":
			return toggle_ab(cfg, current_slot)
		"A", "B":
			var saved := save_user_slot(action, cfg)
			var message := "已保存方案 " + action if saved else "保存方案 %s 失败" % action
			return {"ok": saved, "slot": action if saved else current_slot, "message": message}
		"copy":
			DisplayServer.clipboard_set(export_text(cfg))
			return {"ok": true, "slot": current_slot, "message": "配置已复制"}
		_:
			return {"ok": true, "slot": "", "message": apply_builtin(cfg, action)}
