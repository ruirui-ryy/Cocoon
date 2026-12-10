extends VBoxContainer

const Registry = preload("res://scripts/equipment/EquipmentRegistry.gd")
const Loadout = preload("res://scripts/equipment/EquipmentLoadout.gd")
const EquipmentIcon = preload("res://scripts/ui/EquipmentIcon.gd")

const SURFACE := Color(0.042, 0.064, 0.080, 0.96)
const CARD_IDLE := Color(0.068, 0.098, 0.120, 0.92)
const CARD_ACTIVE := Color(0.082, 0.132, 0.162, 0.98)
const STEEL := Color(0.45, 0.56, 0.62)
const TEXT := Color(0.72, 0.82, 0.86)

var _loadout: Loadout
var _on_changed := Callable()
var _cards: Dictionary = {}
var _surface_style := StyleBoxFlat.new()
var _core_label: Label
var _title_font := FontVariation.new()


func _init() -> void:
	add_theme_constant_override("separation", 6)
	_surface_style.bg_color = SURFACE
	_surface_style.set_corner_radius_all(8)
	_title_font.base_font = ThemeDB.fallback_font
	_title_font.variation_embolden = 0.45


func _draw() -> void:
	draw_style_box(_surface_style, Rect2(Vector2.ZERO, size))


func bind_loadout(loadout: Loadout, on_changed: Callable = Callable()) -> void:
	if _loadout != null:
		_loadout.loadout_changed.disconnect(_loadout_updated)
		_loadout.active_weapon_changed.disconnect(_active_weapon_updated)
	_loadout = loadout
	_on_changed = on_changed
	if _cards.is_empty():
		_build()
	if _loadout != null:
		_loadout.loadout_changed.connect(_loadout_updated)
		_loadout.active_weapon_changed.connect(_active_weapon_updated)
	refresh()


func refresh() -> void:
	if _loadout == null:
		return
	var core := Registry.get_item(_loadout.get_active_core_id())
	_core_label.text = "主武器 T3 核心  //  %s" % core.get("name", "")
	for id: StringName in _cards:
		var card: Dictionary = _cards[id]
		var item := Registry.get_item(id)
		var accent: Color = item.get("color", STEEL)
		var is_weapon: bool = item.category == Registry.Category.WEAPON
		var equipped: bool = id in _loadout.equipped_weapons if is_weapon else id == _loadout.get_active_brush_id()
		var category: int = item.category
		if category == Registry.Category.WEAPON_CORE:
			card.panel.visible = item.weapon_id == _loadout.primary_id
			equipped = id == _loadout.get_active_core_id()
		elif category == Registry.Category.MODIFIER:
			equipped = _loadout.has_modifier(id)
		var toggle: Button = card.toggle
		if is_weapon:
			toggle.text = "已装备" if equipped else "装备"
			toggle.disabled = equipped and not _loadout.can_unequip_weapon(id)
		elif category == Registry.Category.MODIFIER:
			toggle.text = "卸下" if equipped else "装备"
			toggle.disabled = not equipped and _loadout.equipped_modifiers.size() >= Loadout.MAX_MODIFIERS
		else:
			toggle.text = "当前使用" if equipped else "点击切换"
			toggle.disabled = equipped
		_style_button(toggle, accent, equipped)
		var select: Button = card.select
		if select != null:
			var active := id == _loadout.get_active_weapon_id()
			select.text = "使用中" if active else "设为左键"
			select.disabled = active or not equipped
			_style_button(select, accent, active)
		card.icon.configure(id, accent, equipped)
		_style_card(card.panel, accent, equipped, card.hovered)


func _loadout_updated() -> void:
	refresh()
	if _on_changed.is_valid():
		_on_changed.call()


func _active_weapon_updated(_id: StringName) -> void:
	_loadout_updated()


func _build() -> void:
	_add_weapon_row("主武器 · 左键", &"primary")
	_core_label = _label(self, "", 13, Color(0.78, 0.87, 0.90))
	var cores := _add_row()
	for id in Registry.get_ids(Registry.Category.WEAPON_CORE):
		_add_equipment_card(cores, id, false)
	_add_weapon_row("改态 · Q", &"transmuter")
	_add_weapon_row("投掷 · E", &"throwable")

	_add_header("塑形笔刷  //  SCULPT BRUSH · 二选一", Color(1.0, 0.76, 0.28))
	var brushes := _add_row()
	for id: StringName in Registry.get_ids(Registry.Category.BRUSH):
		_add_equipment_card(brushes, id, false)

	_add_header("模组 · 最多装备 3 个", STEEL)
	var modifiers := GridContainer.new()
	modifiers.columns = 2
	add_child(modifiers)
	for id in Registry.get_ids(Registry.Category.MODIFIER):
		_add_equipment_card(modifiers, id, false)


func _add_weapon_row(caption: String, slot: StringName) -> void:
	_add_header(caption, Color(0.32, 0.94, 1.0))
	var row := _add_row()
	for id in Registry.get_ids(Registry.Category.WEAPON):
		if Registry.get_item(id).slot == slot:
			_add_equipment_card(row, id, true)


func _add_header(caption: String, accent: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	add_child(row)
	var pill := Panel.new()
	pill.custom_minimum_size = Vector2(14, 4)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = accent
	style.set_corner_radius_all(2)
	pill.add_theme_stylebox_override("panel", style)
	row.add_child(pill)
	_label(row, caption, 13, Color(0.78, 0.87, 0.90)).add_theme_font_override("font", _title_font)


func _add_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	return row


func _add_card(parent: Container, height: int) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size.y = height
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)
	return card


func _card_content(card: PanelContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	return row


func _add_equipment_card(parent: Container, id: StringName, is_weapon: bool) -> void:
	var item := Registry.get_item(id)
	var accent: Color = item.get("color", STEEL)
	var panel := _add_card(parent, 88 if is_weapon else 84)
	var row := _card_content(panel)
	var icon := _add_icon(row, id, accent)
	var copy := _copy_column(row)
	var title_row := HFlowContainer.new()
	title_row.add_theme_constant_override("h_separation", 6)
	title_row.add_theme_constant_override("v_separation", 1)
	copy.add_child(title_row)
	_label(title_row, item.name, 15, Color(0.92, 0.97, 1.0)).add_theme_font_override("font", _title_font)
	var role: String = item.get("role", "")
	if not role.is_empty():
		_label(title_row, role, 11, accent.lerp(TEXT, 0.38))
	var description := _label(copy, item.short_desc, 12, TEXT)
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var actions := VBoxContainer.new()
	actions.mouse_filter = Control.MOUSE_FILTER_PASS
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	actions.add_theme_constant_override("separation", 5)
	row.add_child(actions)
	var toggle := _add_action(actions, 68 if is_weapon else 70)
	toggle.pressed.connect(_toggle_item.bind(id, is_weapon))
	var select: Button
	if Loadout.is_primary_weapon(id):
		select = _add_action(actions, 68)
		select.pressed.connect(func() -> void: _loadout.select_weapon_by_id(id))
	_cards[id] = {"panel": panel, "icon": icon, "toggle": toggle, "select": select, "hovered": false}
	panel.mouse_entered.connect(_set_hover.bind(id, true))
	panel.mouse_exited.connect(_set_hover.bind(id, false))


func _toggle_item(id: StringName, is_weapon: bool) -> void:
	if is_weapon:
		_loadout.set_weapon_equipped(id, id not in _loadout.equipped_weapons)
	elif Registry.get_item(id).category == Registry.Category.WEAPON_CORE:
		_loadout.set_weapon_core(_loadout.primary_id, id)
	elif Registry.get_item(id).category == Registry.Category.MODIFIER:
		_loadout.set_modifier_equipped(id, not _loadout.has_modifier(id))
	else:
		_loadout.select_brush(id)


func _set_hover(id: StringName, hovered: bool) -> void:
	var card: Dictionary = _cards[id]
	card.hovered = hovered
	var item := Registry.get_item(id)
	_style_card(card.panel, item.get("color", STEEL), card.icon.active, hovered)


func _add_icon(parent: Container, id: StringName, accent: Color, active: bool = true, extent: int = 46) -> EquipmentIcon:
	var icon := EquipmentIcon.new()
	icon.custom_minimum_size = Vector2(extent, extent)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.configure(id, accent, active)
	parent.add_child(icon)
	return icon


func _copy_column(parent: Container) -> VBoxContainer:
	var copy := VBoxContainer.new()
	copy.mouse_filter = Control.MOUSE_FILTER_PASS
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	copy.add_theme_constant_override("separation", 3)
	parent.add_child(copy)
	return copy


func _label(parent: Container, caption: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _add_action(parent: Container, width: int) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(width, 24)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 12)
	parent.add_child(button)
	return button


func _style_card(panel: PanelContainer, accent: Color, equipped: bool, hovered: bool) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = CARD_ACTIVE if equipped else CARD_IDLE
	if hovered:
		style.bg_color = style.bg_color.lightened(0.055)
	style.set_corner_radius_all(8)
	style.set_border_width_all(1)
	style.border_width_left = 4
	style.border_color = Color(accent, 0.77) if equipped else Color(STEEL, 0.37)
	if equipped:
		style.shadow_color = Color(accent, 0.12)
		style.shadow_size = 3
	style.content_margin_left = 12
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", style)


func _style_button(button: Button, accent: Color, highlighted: bool) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = CARD_IDLE.lerp(accent, 0.16) if highlighted else SURFACE
	style.border_color = Color(accent, 0.6) if highlighted else Color(STEEL, 0.55)
	style.set_corner_radius_all(5)
	style.set_border_width_all(1)
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = CARD_ACTIVE.lerp(accent, 0.23)
	hover.border_color = accent
	var disabled := style.duplicate() as StyleBoxFlat
	if not highlighted:
		disabled.border_color = Color(STEEL, 0.22)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = accent
	focus.set_border_width_all(1)
	focus.set_corner_radius_all(5)
	button.add_theme_stylebox_override("normal", style)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_color_override("font_color", accent if highlighted else TEXT)
	button.add_theme_color_override("font_disabled_color", accent if highlighted else STEEL)
