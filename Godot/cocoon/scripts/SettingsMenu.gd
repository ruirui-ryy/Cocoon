extends CanvasLayer

signal dismissed

const UI = preload("res://scripts/CocoonUI.gd")
const Options = preload("res://scripts/GameOptions.gd")

var options: Options
var _root: Control
var _tabs: Array[Button] = []
var _pages: Array[VBoxContainer] = []
var _scroll: ScrollContainer
var _notice: Label
var _choice_buttons: Array[OptionButton] = []
var _bind_rows: Dictionary = {}
var _capture_action := ""
var _capture_pad := false
var _capture_button: Button
var _save_timer: Timer
var _window_mode: OptionButton
var _resolution: OptionButton
var _render_resolution: OptionButton
var _window_hint: Label
var _display_verification: Timer
var _display_retried := false
var _display_controls: Control
var _display_confirmation: HBoxContainer
var _keep_display: Button
var _revert_display: Button
var _display_timer: Timer
var _previous_display: Array = []
var _preview_display: Array = []
var _arm_time: int = 0


func _ready() -> void:
	layer = 105
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	_build()
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.25
	add_child(_save_timer)
	_save_timer.timeout.connect(_save)
	_display_timer = Timer.new()
	_display_timer.one_shot = true
	_display_timer.wait_time = 12.0
	add_child(_display_timer)
	_display_timer.timeout.connect(_revert_video)
	_display_verification = Timer.new()
	_display_verification.one_shot = true
	_display_verification.wait_time = 0.28
	add_child(_display_verification)
	_display_verification.timeout.connect(_verify_video)


func open() -> void:
	_load_window_choices()
	_notice.text = ""
	show()
	_select_page(0)
	_tabs[0].grab_focus()


func close() -> void:
	if not _previous_display.is_empty():
		_revert_video()
	if not _capture_action.is_empty():
		_end_capture("")
	flush()
	hide()
	dismissed.emit()


func flush() -> void:
	if not _save_timer.is_stopped():
		_save_timer.stop()
		_save()


func _process(_delta: float) -> void:
	if visible and not _display_timer.is_stopped():
		_notice.text = "保留显示更改？%d 秒后恢复原设置。" % ceili(_display_timer.time_left)


func handle_input(event: InputEvent) -> bool:
	if not _capture_action.is_empty():
		if event.is_echo():
			return true
		if not event is InputEventJoypadMotion and not event.is_pressed():
			return false
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_menu"):
			_end_capture("已取消改键。")
			return true
		if Time.get_ticks_msec() < _arm_time or Options.is_gamepad(event) != _capture_pad:
			return true
		if event is InputEventJoypadMotion and absf(event.axis_value) < 0.72:
			return true
		if not (event is InputEventKey or event is InputEventMouseButton or Options.is_gamepad(event)):
			return true
		var error := options.bind(_capture_action, event)
		if error.is_empty():
			_end_capture("键位已保存。")
		else:
			_notice.text = error
		return true
	if not (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause_menu")):
		return false
	for option: OptionButton in _choice_buttons:
		if option.get_popup().visible:
			option.get_popup().hide()
			return true
	if not _previous_display.is_empty():
		_revert_video()
	else:
		close()
	return true


func _build() -> void:
	_root = UI.root(self)
	var dim := ColorRect.new()
	dim.color = UI.SCRIM
	_root.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var panel := UI.panel(UI.TEAL, 24.0)
	_root.add_child(panel)
	UI.anchor(panel, 0.5, 0.5, 0.5, 0.5, Vector4(-440, -299, 440, 299))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	panel.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var title := UI.label("设置", 34)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := UI.button("返回")
	close_button.custom_minimum_size.x = 110
	close_button.pressed.connect(close)
	header.add_child(close_button)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	content.add_child(tabs)
	var tab_names := ["操作与音量", "键位", "画面", "监测"]
	for i: int in range(tab_names.size()):
		var button := UI.button(tab_names[i])
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(button)
		button.pressed.connect(_select_page.bind(i))
		_tabs.append(button)

	_scroll = ScrollContainer.new()
	_scroll.follow_focus = true
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_scroll)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(pages)
	for tab: Button in _tabs:
		var page := VBoxContainer.new()
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.add_theme_constant_override("separation", 8)
		pages.add_child(page)
		_pages.append(page)

	_notice = UI.label("", 14, UI.AMBER)
	_notice.custom_minimum_size.y = 28.0
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_notice)

	_build_gameplay(_pages[0])
	_build_bindings(_pages[1])
	_build_video(_pages[2])
	_build_diagnostics(_pages[3])
	options.bindings_changed.connect(_refresh_bindings)


func _select_page(index: int) -> void:
	if not _previous_display.is_empty():
		_revert_video()
	for i: int in range(_pages.size()):
		_pages[i].visible = i == index
		_tabs[i].set_pressed_no_signal(i == index)
	_scroll.set_deferred("scroll_vertical", 0)
	_notice.text = ""


func _build_gameplay(page: VBoxContainer) -> void:
	page.add_child(UI.label("瞄准", 19, UI.TEAL))
	_add_slider(page, "鼠标灵敏度", "mouse", 0.35, 2.30, 0.05, "%.2f×")
	_add_slider(page, "右摇杆灵敏度", "stick", 0.35, 2.30, 0.05, "%.2f×")
	_add_slider(page, "右摇杆死区", "deadzone", 0.08, 0.40, 0.01, "%.2f")
	_add_toggle(page, "反转垂直视角", "invert_y")
	page.add_child(UI.label("声音", 19, UI.TEAL))
	_add_slider(page, "主音量", "volume", 0.0, 1.0, 0.05, "%d%%", 100.0)
	_add_toggle(page, "静音", "muted")


func _build_bindings(page: VBoxContainer) -> void:
	var header := _row()
	page.add_child(header)
	var note := UI.label("选中键位后按下新按键。Esc 或手柄 B 取消。", 15, UI.MUTED)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(note)
	var restore := UI.button("恢复默认键位")
	restore.pressed.connect(func() -> void:
		_notice.text = "已恢复默认键位。" if options.reset_bindings() else "无法保存默认键位。"
	)
	header.add_child(restore)
	var columns := _row()
	page.add_child(columns)
	var action_heading := UI.label("动作", 14, UI.TEAL)
	action_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(action_heading)
	for name: String in ["键鼠", "手柄"]:
		var heading := UI.label(name, 14, UI.TEAL)
		heading.custom_minimum_size.x = 190
		columns.add_child(heading)
	for action: String in Options.BINDINGS:
		var row := _row()
		page.add_child(row)
		var caption := UI.label(Options.BINDINGS[action])
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(caption)
		var buttons: Array[Button] = []
		for pad: bool in [false, true]:
			var button := UI.button("")
			button.custom_minimum_size.x = 190
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.pressed.connect(_start_capture.bind(action, pad, button))
			row.add_child(button)
			buttons.append(button)
		_bind_rows[action] = buttons
	_refresh_bindings()


func _start_capture(action: String, pad: bool, button: Button) -> void:
	_capture_action = action
	_capture_pad = pad
	_capture_button = button
	_arm_time = Time.get_ticks_msec() + 160
	button.text = "等待输入…"
	_notice.text = "为「%s」按下新的%s按键。" % [Options.BINDINGS[action], "手柄" if pad else "键鼠"]


func _end_capture(message: String) -> void:
	_capture_action = ""
	_refresh_bindings()
	_notice.text = message
	if is_instance_valid(_capture_button):
		_capture_button.grab_focus()
	_capture_button = null


func _refresh_bindings() -> void:
	for action: String in _bind_rows:
		var buttons: Array = _bind_rows[action]
		for i: int in range(buttons.size()):
			buttons[i].text = Options.binding_hint(action, i == 1)
			buttons[i].tooltip_text = buttons[i].text


func _build_video(page: VBoxContainer) -> void:
	_display_controls = VBoxContainer.new()
	page.add_child(_display_controls)
	_window_mode = _add_choice(_display_controls, "显示模式")
	_window_mode.add_item("窗口化")
	_window_mode.set_item_metadata(0, DisplayServer.WINDOW_MODE_WINDOWED)
	_window_mode.add_item("无边框全屏")
	_window_mode.set_item_metadata(1, DisplayServer.WINDOW_MODE_FULLSCREEN)
	_window_mode.item_selected.connect(func(_index: int) -> void: _update_display_choices())
	_resolution = _add_choice(_display_controls, "窗口分辨率")
	_render_resolution = _add_choice(_display_controls, "3D 渲染目标")
	_window_hint = UI.label("", 14, UI.MUTED)
	_window_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_display_controls.add_child(_window_hint)
	var apply := UI.button("应用显示更改", true)
	apply.pressed.connect(_preview_video)
	_display_controls.add_child(apply)

	_display_confirmation = _row()
	page.add_child(_display_confirmation)
	_keep_display = UI.button("保留更改", true)
	_keep_display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_keep_display.pressed.connect(_confirm_video)
	_display_confirmation.add_child(_keep_display)
	_revert_display = UI.button("恢复原设置")
	_revert_display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_revert_display.pressed.connect(_revert_video)
	_display_confirmation.add_child(_revert_display)
	_display_confirmation.hide()

	_add_slider(page, "3D 渲染比例", "render_scale", 0.50, 1.0, 0.05, "%d%%", 100.0)
	var explanation := UI.label("全屏和编辑器内嵌模式可以单独调低 3D 渲染分辨率，界面仍保持清晰。选择原生目标时使用上面的渲染比例。", 14, UI.MUTED)
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(explanation)
	_add_toggle(page, "垂直同步", "vsync")
	var cap := _add_choice(page, "帧率上限")
	for value: int in Options.FPS_CAPS:
		cap.add_item("%d FPS" % value if value else "不限制")
		cap.set_item_metadata(cap.item_count - 1, value)
		if options.values.fps_cap == value:
			cap.select(cap.item_count - 1)
	cap.item_selected.connect(func(index: int) -> void: _set_option("fps_cap", cap.get_item_metadata(index)))


func _load_window_choices() -> void:
	var mode: int = options.values.window_mode
	var selected_size: Vector2i = options.values.resolution
	if Options.window_controls_available():
		mode = DisplayServer.window_get_mode()
		if mode == DisplayServer.WINDOW_MODE_WINDOWED:
			selected_size = DisplayServer.window_get_size()
	var fullscreen := mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	_window_mode.select(1 if fullscreen else 0)
	_resolution.clear()
	var choices := Options.RESOLUTIONS.duplicate()
	if Options.valid_resolution(selected_size) and selected_size not in choices:
		choices.append(selected_size)
	for size: Vector2i in choices:
		if Options.fitting_window_size(size) == size or size == selected_size:
			_append_resolution(_resolution, size, size == selected_size)
	if _resolution.item_count == 0:
		_append_resolution(_resolution, Options.fitting_window_size(Options.DEFAULTS.resolution), true)

	_render_resolution.clear()
	_render_resolution.add_item("原生（按渲染比例）")
	_render_resolution.set_item_metadata(0, Vector2i.ZERO)
	var target: Vector2i = options.values.render_resolution
	var display := DisplayServer.screen_get_size() if Options.window_controls_available() else DisplayServer.window_get_size()
	for size: Vector2i in [Vector2i(640, 360), Vector2i(854, 480)] + Options.RESOLUTIONS:
		if size.x <= display.x and size.y <= display.y or size == target:
			_append_resolution(_render_resolution, size, size == target)
	_update_display_choices()


func _append_resolution(choice: OptionButton, size: Vector2i, selected: bool) -> void:
	choice.add_item("%d × %d" % [size.x, size.y])
	var index := choice.item_count - 1
	choice.set_item_metadata(index, size)
	if selected:
		choice.select(index)


func _update_display_choices() -> void:
	var native_window := Options.window_controls_available()
	_window_mode.disabled = not native_window
	_resolution.disabled = not native_window or _window_mode.selected != 0
	_render_resolution.disabled = native_window and _window_mode.selected == 0
	_window_hint.text = "" if native_window else "内嵌预览由编辑器管理窗口。可在这里调整 3D 渲染目标，窗口尺寸和全屏请在独立游戏窗口调整。"
	_window_hint.visible = not native_window


func is_previewing_display() -> bool:
	return not _previous_display.is_empty()


func _preview_video() -> void:
	var mode: int = _window_mode.get_item_metadata(_window_mode.selected)
	var resolution: Vector2i = _resolution.get_item_metadata(_resolution.selected)
	var render_target: Vector2i = _render_resolution.get_item_metadata(_render_resolution.selected)
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or not Options.window_controls_available():
		resolution = options.values.resolution
	else:
		resolution = Options.fitting_window_size(resolution)
	_previous_display = [
		DisplayServer.window_get_mode(), DisplayServer.window_get_size(), DisplayServer.window_get_position(),
		DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS), get_tree().root.scaling_3d_scale,
	]
	_preview_display = [mode, resolution, render_target]
	_display_retried = false
	options.apply_window(mode, resolution)
	options.apply_render_scale(get_tree().root, render_target)
	_display_controls.hide()
	_display_confirmation.show()
	_keep_display.disabled = true
	_revert_display.grab_focus()
	_notice.text = "正在应用显示设置…"
	_display_verification.start()


func _verify_video() -> void:
	if not is_previewing_display():
		return
	var mode: int = _preview_display[0]
	var requested: Vector2i = _preview_display[1]
	var matches := true
	if Options.window_controls_available():
		matches = DisplayServer.window_get_mode() == mode
		if mode == DisplayServer.WINDOW_MODE_WINDOWED:
			var difference := (DisplayServer.window_get_size() - requested).abs()
			matches = matches and difference.x <= 2 and difference.y <= 2
	if not matches:
		if not _display_retried:
			_display_retried = true
			options.apply_window(mode, requested)
			_display_verification.start()
		else:
			_revert_video()
			_notice.text = "系统没有应用所选的窗口尺寸或模式，已恢复原设置。"
		return
	options.apply_render_scale(get_tree().root, _preview_display[2])
	_keep_display.disabled = false
	_keep_display.grab_focus()
	_display_timer.start()


func _confirm_video() -> void:
	if _display_timer.is_stopped():
		return
	if Options.window_controls_available():
		options.values.window_mode = _preview_display[0]
		if _preview_display[0] == DisplayServer.WINDOW_MODE_WINDOWED:
			options.values.resolution = DisplayServer.window_get_size()
		options.values.window_custom = true
	options.values.render_resolution = _preview_display[2]
	_finish_video()
	_save()


func _revert_video() -> void:
	if _previous_display.is_empty():
		return
	if Options.window_controls_available():
		DisplayServer.window_set_mode(_previous_display[0])
		if _previous_display[0] == DisplayServer.WINDOW_MODE_WINDOWED:
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, _previous_display[3])
			DisplayServer.window_set_size(_previous_display[1])
			DisplayServer.window_set_position(_previous_display[2])
	get_tree().root.scaling_3d_scale = _previous_display[4]
	_finish_video()
	_notice.text = "已恢复原显示设置。"


func _finish_video() -> void:
	_previous_display.clear()
	_preview_display.clear()
	_display_verification.stop()
	_display_timer.stop()
	_display_confirmation.hide()
	_display_controls.show()
	_load_window_choices()
	if Options.window_controls_available():
		_window_mode.grab_focus()
	else:
		_render_resolution.grab_focus()
	_notice.text = ""


func _build_diagnostics(page: VBoxContainer) -> void:
	_add_toggle(page, "显示 FPS 与帧时间", "show_fps")
	_add_toggle(page, "显示联机延迟、抖动与丢包", "show_network")
	var detail := UI.label("丢包率来自 ENet 的可靠数据包统计。联机时才显示网络数据。", 14, UI.MUTED)
	page.add_child(detail)


func _add_toggle(parent: Control, title: String, key: String) -> void:
	var row := _row()
	parent.add_child(row)
	var caption := UI.label(title)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	var button := UI.button("")
	button.custom_minimum_size.x = 120
	button.toggle_mode = true
	button.button_pressed = options.values[key]
	button.text = "开启" if button.button_pressed else "关闭"
	button.toggled.connect(func(enabled: bool) -> void:
		button.text = "开启" if enabled else "关闭"
		_set_option(key, enabled)
	)
	row.add_child(button)


func _add_slider(parent: Control, title: String, key: String, low: float, high: float, step: float, format: String, scale: float = 1.0) -> void:
	var row := _row()
	parent.add_child(row)
	var caption := UI.label(title)
	caption.custom_minimum_size.x = 180
	row.add_child(caption)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = options.values[key]
	slider.focus_mode = Control.FOCUS_ALL
	slider.custom_minimum_size.y = 35
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var value := UI.label(format % (slider.value * scale), 16, UI.TEAL)
	value.custom_minimum_size.x = 72
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	slider.value_changed.connect(func(next: float) -> void:
		value.text = format % (next * scale)
		_set_option(key, next)
	)


func _add_choice(parent: Control, title: String) -> OptionButton:
	var row := _row()
	parent.add_child(row)
	var caption := UI.label(title)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	var choice := OptionButton.new()
	choice.custom_minimum_size = Vector2(235, 40)
	_choice_buttons.append(choice)
	row.add_child(choice)
	return choice


func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	return row


func _set_option(name: String, value: Variant) -> void:
	options.values[name] = value
	options.apply_option(name, get_tree().root)
	_save_timer.start()


func _save() -> void:
	if options.save() != OK:
		_notice.text = "无法写入设置文件。当前更改只在本次运行有效。"
