extends RefCounted

signal loadout_changed()
signal active_weapon_changed(weapon_id: StringName)

const Registry = preload("res://scripts/equipment/EquipmentRegistry.gd")
const DEFAULT_WEAPONS: Array[StringName] = [&"kinetic_cannon", &"hardening_gun", &"magnetic_gun"]
const DEFAULT_BRUSHES: Array[StringName] = [&"brush_smart", &"brush_wall", &"brush_ramp", &"brush_vertical_wall"]
const MAX_MODIFIERS := 2

var equipped_weapons: Array[StringName] = DEFAULT_WEAPONS.duplicate()
var active_weapon_index := 0
var equipped_brushes: Array[StringName] = DEFAULT_BRUSHES.duplicate()
var equipped_modifiers: Array[StringName] = []


func get_active_weapon_id() -> StringName:
	return equipped_weapons[active_weapon_index]


func select_weapon_slot(slot_idx: int) -> bool:
	if slot_idx < 0 or slot_idx >= equipped_weapons.size() or not is_primary_weapon(equipped_weapons[slot_idx]):
		return false
	if slot_idx != active_weapon_index:
		active_weapon_index = slot_idx
		active_weapon_changed.emit(get_active_weapon_id())
	return true


func select_weapon_by_id(id: StringName) -> bool:
	return select_weapon_slot(equipped_weapons.find(id))


static func is_primary_weapon(id: StringName) -> bool:
	var entry := Registry.get_item(id)
	return entry.get("category", -1) == Registry.Category.WEAPON and not entry.has("shortcut")


func can_unequip_weapon(id: StringName) -> bool:
	if not is_primary_weapon(id):
		return true
	for other: StringName in equipped_weapons:
		if other != id and is_primary_weapon(other):
			return true
	return false


func set_weapon_equipped(id: StringName, equipped: bool) -> bool:
	if not equipped and not can_unequip_weapon(id):
		return false
	var previous := get_active_weapon_id()
	if not _set_equipped(equipped_weapons, Registry.Category.WEAPON, id, equipped, 1, 4):
		return false
	active_weapon_index = equipped_weapons.find(previous)
	if active_weapon_index == -1:
		for slot: int in equipped_weapons.size():
			if is_primary_weapon(equipped_weapons[slot]):
				active_weapon_index = slot
				break
	_notify_loadout_changed(previous)
	return true


func set_brush_equipped(id: StringName, equipped: bool) -> bool:
	if not _set_equipped(equipped_brushes, Registry.Category.BRUSH, id, equipped, 1, Registry.CATALOG.size()):
		return false
	loadout_changed.emit()
	return true


func set_modifier_equipped(id: StringName, equipped: bool) -> bool:
	if not _set_equipped(equipped_modifiers, Registry.Category.MODIFIER, id, equipped, 0, MAX_MODIFIERS):
		return false
	loadout_changed.emit()
	return true


func get_allowed_sculpt_shapes() -> Array[int]:
	var shapes: Array[int] = []
	for id in equipped_brushes:
		shapes.append(Registry.get_item(id).shape)
	return shapes


func get_stat_mult(stat_key: String) -> float:
	var multiplier := 1.0
	for id in equipped_modifiers:
		multiplier *= float(Registry.get_item(id).stats.get(stat_key, 1.0))
	return multiplier


func reset_defaults() -> void:
	var previous := get_active_weapon_id()
	equipped_weapons = DEFAULT_WEAPONS.duplicate()
	equipped_brushes = DEFAULT_BRUSHES.duplicate()
	equipped_modifiers.clear()
	active_weapon_index = 0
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
