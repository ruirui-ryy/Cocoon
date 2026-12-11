extends RefCounted

signal loadout_changed()
signal active_weapon_changed(weapon_id: StringName)

const Registry = preload("res://scripts/equipment/EquipmentRegistry.gd")
const MAX_MODIFIERS := Registry.PLACEHOLDER_MODIFIER_SLOTS

var primary_id: StringName = &"kinetic_cannon"
var transmuter_id: StringName = &"hardening_gun"
var throwable_id: StringName = &"magnetic_gun"
var brush_id: StringName = &"brush_smart"
var weapon_cores: Dictionary = {}
var unlocked_cores: Array[StringName] = []
var active_weapon_index: int:
	get:
		return 0
var equipped_weapons: Array[StringName]:
	get:
		var weapons: Array[StringName] = [primary_id]
		if transmuter_id != &"":
			weapons.append(transmuter_id)
		if throwable_id != &"":
			weapons.append(throwable_id)
		return weapons
var equipped_brushes: Array[StringName]:
	get:
		return [brush_id]
var run_stat_multipliers: Dictionary = {}
var equipped_modifiers: Array[StringName] = []


func get_active_core_id(weapon_id: StringName = &"") -> StringName:
	if weapon_id == &"":
		weapon_id = primary_id
	return weapon_cores.get(weapon_id, &"")


func is_core_unlocked(core_id: StringName) -> bool:
	return core_id in unlocked_cores


func unlock_core(core_id: StringName, auto_equip_if_empty: bool = true) -> bool:
	var entry := Registry.get_item(core_id)
	if entry.get("category") != Registry.Category.WEAPON_CORE:
		return false
	if not is_core_unlocked(core_id):
		unlocked_cores.append(core_id)
	var weapon_id: StringName = entry.weapon_id
	if auto_equip_if_empty and get_active_core_id(weapon_id) == &"":
		weapon_cores[weapon_id] = core_id
	loadout_changed.emit()
	return true


func set_weapon_core(weapon_id: StringName, core_id: StringName) -> bool:
	if get_active_core_id(weapon_id) == core_id:
		return false
	if core_id == &"":
		weapon_cores.erase(weapon_id)
	else:
		if not is_core_unlocked(core_id) or Registry.get_item(core_id).get("weapon_id") != weapon_id:
			return false
		weapon_cores[weapon_id] = core_id
	loadout_changed.emit()
	return true


func reset_weapon_cores() -> void:
	weapon_cores.clear()
	unlocked_cores.clear()
	loadout_changed.emit()



func get_listener_script(id: StringName) -> Script:
	return Registry.get_item(id).get("script")


func get_active_weapon_id() -> StringName:
	return primary_id


func select_weapon_slot(slot_idx: int) -> bool:
	var weapons := equipped_weapons
	return slot_idx >= 0 and slot_idx < weapons.size() and select_weapon_by_id(weapons[slot_idx])


func select_weapon_by_id(id: StringName) -> bool:
	return id == primary_id


static func is_primary_weapon(id: StringName) -> bool:
	return Registry.get_item(id).get("slot") == &"primary"


func can_unequip_weapon(id: StringName) -> bool:
	return id != primary_id and id in equipped_weapons


func set_weapon_equipped(id: StringName, equipped: bool) -> bool:
	var slot: StringName = Registry.get_item(id).get("slot", &"")
	if slot == &"" or (id in equipped_weapons) == equipped:
		return false
	if not equipped and not can_unequip_weapon(id):
		return false
	var previous := primary_id
	match slot:
		&"primary":
			primary_id = id
		&"transmuter":
			transmuter_id = id if equipped else &""
		&"throwable":
			throwable_id = id if equipped else &""
	_notify_loadout_changed(previous)
	return true


func select_brush(id: StringName) -> bool:
	if Registry.get_item(id).get("category", -1) != Registry.Category.BRUSH or brush_id == id:
		return false
	brush_id = id
	loadout_changed.emit()
	return true


func set_brush_equipped(id: StringName, equipped: bool) -> bool:
	return equipped and select_brush(id)


func get_active_brush_id() -> StringName:
	return brush_id


func has_modifier(id: StringName) -> bool:
	return id in equipped_modifiers


func set_modifier_equipped(id: StringName, equipped: bool) -> bool:
	if not _set_equipped(equipped_modifiers, Registry.Category.MODIFIER, id, equipped, 0, MAX_MODIFIERS):
		return false
	loadout_changed.emit()
	return true


func get_allowed_sculpt_shapes() -> Array[int]:
	var shapes: Array[int] = []
	for id in equipped_brushes:
		for shape: int in Registry.get_item(id).get("shapes", []):
			shapes.append(shape)
	return shapes


func get_stat_mult(stat_key: String) -> float:
	var multiplier := float(run_stat_multipliers.get(stat_key, 1.0))
	for id in equipped_modifiers:
		var stats: Dictionary = Registry.get_item(id).get("stats", {})
		multiplier *= float(stats.get(stat_key, 1.0))
	return multiplier


func reset_defaults() -> void:
	var previous := get_active_weapon_id()
	primary_id = &"kinetic_cannon"
	transmuter_id = &"hardening_gun"
	throwable_id = &"magnetic_gun"
	brush_id = &"brush_smart"
	weapon_cores.clear()
	unlocked_cores.clear()
	equipped_modifiers.clear()
	_notify_loadout_changed(previous)


func _notify_loadout_changed(previous_weapon: StringName) -> void:
	loadout_changed.emit()
	if get_active_weapon_id() != previous_weapon:
		active_weapon_changed.emit(get_active_weapon_id())


func _set_equipped(items: Array[StringName], category: Registry.Category, id: StringName, equipped: bool, minimum: int, maximum: int) -> bool:
	if Registry.get_item(id).get("category", -1) != category or items.has(id) == equipped:
		return false
	if equipped and items.size() < maximum:
		items.append(id)
		return true
	if not equipped and items.size() > minimum:
		items.erase(id)
		return true
	return false
