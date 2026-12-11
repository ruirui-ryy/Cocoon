class_name ScenePauseMenu
extends CanvasLayer

const UserSettings = preload("res://scripts/ui/UserSettings.gd")

signal resume_requested
signal restart_requested
signal slowmo_sculpt_toggled(enabled: bool)

const BG_PANEL := Color(0.042, 0.077, 0.106, 0.94)
const BG_BACKDROP := Color(0.02, 0.04, 0.06, 0.62)
const ACCENT := Color(0.45, 0.93, 1.0)
const TEXT := Color(0.89, 0.95, 0.97)
const MUTED := Color(0.66, 0.77, 0.82)
const BTN_BG := Color(0.11, 0.19, 0.24, 0.95)
const BTN_HOVER := Color(0.17, 0.29, 0.36, 0.98)
const BTN_PRESSED := Color(0.08, 0.15, 0.19, 0.98)
const BTN_ACTIVE_BG := Color(0.14, 0.34, 0.42, 0.96)
const DANGER_BG := Color(0.28, 0.11, 0.13, 0.92)
const DANGER_HOVER := Color(0.40, 0.15, 0.18, 0.96)

const SCENES := [
	["开放竞技场 · Open Arena (3图)", "res://scenes/arena/OpenArena.tscn"],
	["沙海驰行 · Endless Drift", "res://scenes/endless/EndlessDrift.tscn"],
	["新手教学 · Endless Tutorial", "res://scenes/endless/EndlessTutorial.tscn"],
	["运动实验场 · Movement Playground", "res://scenes/playground/MovementPlayground.tscn"],
]

var _backdrop: ColorRect
var _main_panel: PanelContainer
var _settings_panel: PanelContainer
var _sensitivity_slider: HSlider
var _sensitivity_value: Label
var _bgm_slider: HSlider
var _bgm_value: Label
var _invert_y_toggle: CheckButton
var _binding_buttons: Dictionary[StringName, Button] = {}
var _rebinding_action: StringName = &""
var _scene_buttons: Array[Dictionary] = []
var _slowmo_toggle: CheckButton
var _is_open: bool = false


func _init() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	UserSettings.ensure_loaded()
	_build_ui()
	set_open(false)


func is_open() -> bool:
	return _is_open


func set_open(open: bool) -> void:
	_is_open = open
	visible = open
	if _backdrop != null:
		_backdrop.visible = open
	if open:
		_refresh_scene_buttons()
	else:
		close_settings()


func is_capturing_key() -> bool:
	return _rebinding_action != &""


func is_settings_open() -> bool:
	return _settings_panel != null and _settings_panel.visible


func close_settings() -> void:
	if not is_settings_open():
		return
	_finish_rebind()
	_settings_panel.hide()
	_main_panel.show()


func _input(event: InputEvent) -> void:
	if not is_settings_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE:
			if is_capturing_key():
				_finish_rebind()
			else:
				close_settings()
			get_viewport().set_input_as_handled()
			return
		if not is_capturing_key():
			return
	elif not (is_capturing_key() and event is InputEventMouseButton and event.pressed
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]):
		return
	UserSettings.rebind_action(_rebinding_action, event)
	_finish_rebind()
	get_viewport().set_input_as_handled()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = BG_BACKDROP
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.add_child(center)

	_main_panel = _create_panel(center, 360.0)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_main_panel.add_child(vbox)

	var title := _label(vbox, "暂停 / 场景切换", 22, ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var resume_btn := _create_button(vbox, "继续游戏 (ESC)", _on_resume_pressed)
	resume_btn.custom_minimum_size.y = 40.0

	var restart_btn := _create_button(vbox, "重新开始 (R)", _on_restart_pressed)
	restart_btn.custom_minimum_size.y = 40.0

	var settings_btn := _create_button(vbox, "设置 · 灵敏度与键位", _open_settings)
	settings_btn.custom_minimum_size.y = 40.0

	_slowmo_toggle = CheckButton.new()
	_slowmo_toggle.text = "塑形战术慢放 · Bullet-Time (P)"
	_slowmo_toggle.add_theme_font_size_override("font_size", 15)
	_slowmo_toggle.add_theme_color_override("font_color", TEXT)
	_slowmo_toggle.visible = false
	_slowmo_toggle.toggled.connect(func(pressed: bool) -> void: slowmo_sculpt_toggled.emit(pressed))
	vbox.add_child(_slowmo_toggle)

	vbox.add_child(HSeparator.new())

	var switch_label := _label(vbox, "切换场景", 14, MUTED)
	switch_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

	_scene_buttons.clear()
	for entry: Array in SCENES:
		var caption: String = entry[0]
		var path: String = entry[1]
		var btn := _create_button(vbox, caption, _on_scene_selected.bind(path))
		btn.custom_minimum_size.y = 38.0
		_scene_buttons.append({
			"button": btn,
			"caption": caption,
			"path": path,
		})

	vbox.add_child(HSeparator.new())

	var menu_btn := _create_button(vbox, "返回主界面 · Main Menu", _on_scene_selected.bind("res://scenes/ui/MainMenu.tscn"))
	menu_btn.custom_minimum_size.y = 38.0

	var quit_btn := _create_button(vbox, "退出游戏", _on_quit_pressed, true)
	quit_btn.custom_minimum_size.y = 38.0

	_build_settings(center)
	_refresh_scene_buttons()


func _create_panel(center: CenterContainer, min_width: float) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = min_width
	var panel_style := _style(BG_PANEL, 20, 10)
	panel_style.border_color = Color(0.45, 0.93, 1.0, 0.28)
	panel_style.set_border_width_all(1)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)
	return panel


func _build_settings(center: CenterContainer) -> void:
	_settings_panel = _create_panel(center, 460.0)
	_settings_panel.hide()
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	_settings_panel.add_child(rows)
	var title := _label(rows, "设置 · 灵敏度与键位", 22, ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var sensitivity_row := HBoxContainer.new()
	sensitivity_row.add_theme_constant_override("separation", 12)
	rows.add_child(sensitivity_row)
	_label(sensitivity_row, "鼠标灵敏度", 16)
	_sensitivity_slider = HSlider.new()
	_sensitivity_slider.min_value = 0.25
	_sensitivity_slider.max_value = 3.0
	_sensitivity_slider.step = 0.05
	_sensitivity_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sensitivity_slider.custom_minimum_size.y = 26.0
	_sensitivity_slider.value_changed.connect(_on_sensitivity_changed)
	sensitivity_row.add_child(_sensitivity_slider)
	_sensitivity_value = _label(sensitivity_row, "1.00x", 16, ACCENT)
	_sensitivity_value.custom_minimum_size.x = 54.0
	_sensitivity_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	var bgm_row := HBoxContainer.new()
	bgm_row.add_theme_constant_override("separation", 12)
	rows.add_child(bgm_row)
	_label(bgm_row, "BGM 音量", 16)
	_bgm_slider = HSlider.new()
	_bgm_slider.min_value = 0.0
	_bgm_slider.max_value = 100.0
	_bgm_slider.step = 2.0
	_bgm_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bgm_slider.custom_minimum_size.y = 26.0
	_bgm_slider.value_changed.connect(_on_bgm_volume_changed)
	bgm_row.add_child(_bgm_slider)
	_bgm_value = _label(bgm_row, "72%", 16, ACCENT)
	_bgm_value.custom_minimum_size.x = 54.0
	_bgm_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_invert_y_toggle = CheckButton.new()
	_invert_y_toggle.text = "反转 Y 轴视角"
	_invert_y_toggle.toggled.connect(UserSettings.set_invert_y)
	rows.add_child(_invert_y_toggle)
	rows.add_child(HSeparator.new())
	_label(rows, "键位设置（点击按钮后按新键，ESC 取消）", 14, MUTED)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 260
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	rows.add_child(scroll)
	var bindings := VBoxContainer.new()
	bindings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(bindings)
	for entry: Dictionary in UserSettings.REBINDABLE_ACTIONS:
		var action: StringName = entry["action"]
		var row := HBoxContainer.new()
		bindings.add_child(row)
		_label(row, entry["label"], 16).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var button := _create_button(row, "", _begin_rebind.bind(action))
		button.size_flags_horizontal = Control.SIZE_FILL
		button.custom_minimum_size = Vector2(142.0, 34.0)
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_binding_buttons[action] = button

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	rows.add_child(footer)
	_create_button(footer, "恢复默认", _reset_settings)
	_create_button(footer, "返回", close_settings)


func _open_settings() -> void:
	_sync_settings()
	_main_panel.hide()
	_settings_panel.show()


func _sync_settings() -> void:
	var multiplier := UserSettings.mouse_sensitivity / UserSettings.DEFAULT_MOUSE_SENSITIVITY
	_sensitivity_slider.set_value_no_signal(multiplier)
	_sensitivity_value.text = "%.2fx" % multiplier
	var bgm_pct := roundf(UserSettings.bgm_volume * 100.0)
	_bgm_slider.set_value_no_signal(bgm_pct)
	_bgm_value.text = "%d%%" % int(bgm_pct)
	_invert_y_toggle.set_pressed_no_signal(UserSettings.invert_y)
	_finish_rebind()


func _on_sensitivity_changed(multiplier: float) -> void:
	UserSettings.set_mouse_sensitivity(multiplier * UserSettings.DEFAULT_MOUSE_SENSITIVITY)
	_sensitivity_value.text = "%.2fx" % multiplier


func _on_bgm_volume_changed(percent: float) -> void:
	UserSettings.set_bgm_volume(percent / 100.0)
	_bgm_value.text = "%d%%" % int(roundf(percent))


func _reset_settings() -> void:
	UserSettings.reset_defaults()
	_sync_settings()


func _begin_rebind(action: StringName) -> void:
	_finish_rebind()
	_rebinding_action = action
	_binding_buttons[action].text = "请按键..."


func _finish_rebind() -> void:
	_rebinding_action = &""
	for action: StringName in _binding_buttons:
		var binding := UserSettings.get_action_binding_text(action)
		_binding_buttons[action].text = binding
		_binding_buttons[action].tooltip_text = binding


func _refresh_scene_buttons() -> void:
	var current_path: String = ""
	if is_inside_tree():
		var tree := get_tree()
		if tree != null and tree.current_scene != null:
			current_path = tree.current_scene.scene_file_path

	for item: Dictionary in _scene_buttons:
		var btn: Button = item["button"]
		var caption: String = item["caption"]
		var path: String = item["path"]
		var is_current: bool = not current_path.is_empty() and current_path == path
		btn.disabled = is_current
		btn.text = "%s  [当前]" % caption if is_current else caption
		if is_current:
			var active_style := _style(BTN_ACTIVE_BG, 10, 6)
			active_style.border_color = ACCENT
			active_style.set_border_width_all(1)
			btn.add_theme_stylebox_override("disabled", active_style)
			btn.add_theme_color_override("font_disabled_color", ACCENT)
		else:
			btn.remove_theme_stylebox_override("disabled")
			btn.remove_theme_color_override("font_disabled_color")


func _on_resume_pressed() -> void:
	set_open(false)
	resume_requested.emit()


func _on_restart_pressed() -> void:
	set_open(false)
	restart_requested.emit()


func set_slowmo_option(show_option: bool, enabled: bool) -> void:
	if _slowmo_toggle == null:
		return
	_slowmo_toggle.visible = show_option
	_slowmo_toggle.set_pressed_no_signal(enabled)


func _on_scene_selected(path: String) -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	Engine.time_scale = 1.0
	set_open(false)
	tree.paused = false
	tree.change_scene_to_file(path)


func _on_quit_pressed() -> void:
	if is_inside_tree() and get_tree() != null:
		get_tree().quit()


func _label(parent: Control, text_value: String, font_size: int, color: Color = TEXT) -> Label:
	var lbl := Label.new()
	lbl.text = text_value
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	parent.add_child(lbl)
	return lbl


func _create_button(parent: Control, caption: String, action: Callable, danger: bool = false) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", ACCENT if not danger else Color(1.0, 0.85, 0.85))
	btn.add_theme_stylebox_override("normal", _style(DANGER_BG if danger else BTN_BG, 10, 6))
	btn.add_theme_stylebox_override("hover", _style(DANGER_HOVER if danger else BTN_HOVER, 10, 6))
	btn.add_theme_stylebox_override("pressed", _style(DANGER_BG if danger else BTN_PRESSED, 10, 6))
	btn.add_theme_stylebox_override("focus", _style(DANGER_HOVER if danger else BTN_HOVER, 10, 6))
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn


func _style(background: Color, padding: int, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = background
	box.set_corner_radius_all(radius)
	box.content_margin_left = padding
	box.content_margin_right = padding
	box.content_margin_top = padding
	box.content_margin_bottom = padding
	return box
