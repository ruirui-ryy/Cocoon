extends RefCounted

const Options = preload("res://scripts/GameOptions.gd")

const INK := Color("#10191f")
const TEXT := Color("#edf4f3")
const MUTED := Color("#abbfc7")
const TEAL := Color("#78e3de")
const AMBER := Color("#f1be7d")
const DANGER := Color("#ff9184")
const EDGE := Color("#3c545e")
const SCRIM := Color(0.025, 0.045, 0.055, 0.77)

static var _theme: Theme


static func surface(fill: Color = INK, border: Color = EDGE, pad: float = 14.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(5)
	style.content_margin_left = pad
	style.content_margin_right = pad
	style.content_margin_top = pad * 0.75
	style.content_margin_bottom = pad * 0.75
	return style


static func panel(accent: Color = EDGE, pad: float = 16.0) -> PanelContainer:
	var value := PanelContainer.new()
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value.add_theme_stylebox_override("panel", surface(INK, accent, pad))
	return value


static func label(value: String, font_size: int = 16, tint: Color = TEXT) -> Label:
	var result := Label.new()
	result.text = value
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", tint)
	return result


static func button(value: String, primary: bool = false) -> Button:
	var result := Button.new()
	result.text = value
	result.custom_minimum_size.y = 40.0
	if primary:
		emphasize(result)
	return result


static func emphasize(control: Button) -> void:
	control.add_theme_stylebox_override("normal", surface(Color("#21413f"), TEAL, 12.0))
	control.add_theme_stylebox_override("hover", surface(Color("#2b5450"), TEAL, 12.0))
	control.add_theme_stylebox_override("pressed", surface(Color("#3b605b"), TEAL, 12.0))


static func theme() -> Theme:
	if _theme != null:
		return _theme
	_theme = Theme.new()
	_theme.default_font_size = 16
	_theme.set_color("font_color", "Label", TEXT)
	_theme.set_constant("line_spacing", "Label", 4)
	_theme.set_stylebox("panel", "PanelContainer", surface())
	_theme.set_stylebox("normal", "Button", surface(Color("#192930"), EDGE, 12.0))
	_theme.set_stylebox("hover", "Button", surface(Color("#273e44"), TEAL, 12.0))
	_theme.set_stylebox("pressed", "Button", surface(Color("#1e353a"), TEAL, 12.0))
	_theme.set_stylebox("disabled", "Button", surface(Color("#141e24"), Color("#293a41"), 12.0))
	var focus := surface(Color.TRANSPARENT, TEAL, 0.0)
	focus.set_border_width_all(2)
	_theme.set_stylebox("focus", "Button", focus)
	_theme.set_stylebox("focus", "LineEdit", focus)
	_theme.set_stylebox("normal", "LineEdit", surface(Color("#0a1318"), EDGE, 10.0))
	_theme.set_stylebox("read_only", "LineEdit", surface(Color("#141e24"), EDGE, 10.0))
	_theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	_theme.set_color("font_color", "LineEdit", TEXT)
	_theme.set_color("caret_color", "LineEdit", TEAL)
	for color_name: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		_theme.set_color(color_name, "Button", TEXT)
	_theme.set_color("font_disabled_color", "Button", Color("#80949c"))
	for track: String in ["slider", "grabber_area", "grabber_area_highlight"]:
		var fill := EDGE if track == "slider" else TEAL
		_theme.set_stylebox(track, "HSlider", surface(fill, fill, 3.0))
	return _theme


static func root(parent: Node) -> Control:
	var control := Control.new()
	control.theme = theme()
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return control


static func anchor(control: Control, left: float, top: float, right: float, bottom: float, margins: Vector4) -> void:
	control.set_anchor_and_offset(SIDE_RIGHT, right, margins.z)
	control.set_anchor_and_offset(SIDE_BOTTOM, bottom, margins.w)
	control.set_anchor_and_offset(SIDE_LEFT, left, margins.x)
	control.set_anchor_and_offset(SIDE_TOP, top, margins.y)



static func reticle(parent: Control) -> Control:
	var mark := Control.new()
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(mark)
	anchor(mark, 0.5, 0.5, 0.5, 0.5, Vector4.ZERO)
	for extent: Rect2 in [Rect2(-8, -1, 5, 2), Rect2(3, -1, 5, 2), Rect2(-1, -8, 2, 2), Rect2(-1, 3, 2, 5)]:
		var tick := ColorRect.new()
		tick.color = TEXT
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tick.position = extent.position
		tick.size = extent.size
		mark.add_child(tick)
	return mark


static func shield_meter() -> ProgressBar:
	var meter := ProgressBar.new()
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.show_percentage = false
	meter.custom_minimum_size.y = 10
	meter.value = 100.0
	var track := surface(Color("#233841"), Color("#233841"), 0.0)
	var fill := surface(TEAL, Color.TRANSPARENT, 0.0)
	track.set_corner_radius_all(3)
	fill.set_corner_radius_all(3)
	meter.add_theme_stylebox_override("background", track)
	meter.add_theme_stylebox_override("fill", fill)
	return meter


static func set_shield_meter(meter: ProgressBar, value: float, maximum: float) -> void:
	meter.max_value = maxf(maximum, 1.0)
	meter.value = value
	var fraction := meter.value / meter.max_value
	var fill := meter.get_theme_stylebox("fill") as StyleBoxFlat
	fill.bg_color = DANGER if fraction <= 0.25 else AMBER if fraction <= 0.5 else TEAL


static func world_text(value: Label3D) -> void:
	value.outline_modulate = INK
	value.outline_size = clampi(roundi(value.font_size * 0.25), 6, 14)
	value.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func controls_for_input(value: String, pad: bool) -> String:
	var bindings := {
		"Shift / C / Ctrl": Options.binding_hint("slide", pad),
		"WASD": _movement_hint(pad),
		"空格": Options.binding_hint("jump", pad),
		"鼠标": _aim_hint() if pad else "鼠标",
		"滚动滚轮": Options.binding_hint("brush_decrease", pad) + " / " + Options.binding_hint("brush_increase", pad),
		"滚轮": Options.binding_hint("brush_decrease", pad) + " / " + Options.binding_hint("brush_increase", pad),
		"左键": Options.binding_hint("sculpt_raise", pad),
		"右键 / 1": Options.binding_hint("sculpt_demagnetize", pad) if pad else Options.binding_hint("sculpt_demagnetize", false) + " / " + Options.binding_hint("arena_slot_1", false),
		"右键": Options.binding_hint("sculpt_demagnetize", pad),
		"[E]": "[%s]" % Options.binding_hint("interact", pad),
		" E ": " %s " % Options.binding_hint("interact", pad),
		" Q ": " %s " % Options.binding_hint("slice_sand", pad),
		"Enter": Options.binding_hint("continue_tutorial", pad),
		"Esc": "Menu" if pad else "Esc",
		"R 重": Options.binding_hint("reset_terrain", pad) + " 重",
	}
	var replacements := PackedStringArray()
	for token: String in bindings:
		var placeholder := "%s%d%s" % [char(0xE000), replacements.size(), char(0xE001)]
		value = value.replace(token, placeholder)
		replacements.append(bindings[token])
	for i: int in range(replacements.size()):
		value = value.replace("%s%d%s" % [char(0xE000), i, char(0xE001)], replacements[i])
	return value


static func _movement_hint(pad: bool) -> String:
	var names := PackedStringArray()
	for action: String in ["move_forward", "move_left", "move_back", "move_right"]:
		names.append(Options.binding_hint(action, pad))
	if names == PackedStringArray(["W", "A", "S", "D"]):
		return "WASD"
	if names == PackedStringArray(["左摇杆↑", "左摇杆←", "左摇杆↓", "左摇杆→"]):
		return "左摇杆"
	return " / ".join(names)


static func _aim_hint() -> String:
	var names := PackedStringArray()
	for action: String in ["look_up", "look_left", "look_down", "look_right"]:
		names.append(Options.binding_hint(action, true))
	if names == PackedStringArray(["右摇杆↑", "右摇杆←", "右摇杆↓", "右摇杆→"]):
		return "右摇杆"
	return " / ".join(names)
