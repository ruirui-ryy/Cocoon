extends RefCounted

signal bindings_changed

const FILE_PATH := "user://settings.cfg"
const DEFAULTS := {
	"mouse": 1.0, "stick": 1.0, "deadzone": 0.22, "invert_y": false,
	"volume": 0.85, "muted": false, "vsync": true, "fps_cap": 0, "render_scale": 1.0,
	"window_mode": DisplayServer.WINDOW_MODE_WINDOWED, "resolution": Vector2i(1280, 720),
	"window_custom": false, "render_resolution": Vector2i.ZERO, "show_fps": false, "show_network": false,
}
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900),
	Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160),
]
const FPS_CAPS: Array[int] = [0, 30, 60, 120, 144, 165, 240]
const BINDINGS := {
	"move_forward": "前进", "move_back": "后退", "move_left": "左移", "move_right": "右移",
	"look_left": "视角向左", "look_right": "视角向右", "look_up": "视角向上", "look_down": "视角向下",
	"jump": "跳跃", "slide": "滑铲", "sculpt_raise": "塑形 / 使用装备", "sculpt_demagnetize": "消磁 / 切回磁力枪",
	"brush_decrease": "减小笔刷 / 上一形态", "brush_increase": "增大笔刷 / 下一形态",
	"interact": "互动 / 抓举", "slice_sand": "磁切", "reset_terrain": "重置 / 重开", "continue_tutorial": "返回自由探索",
	"sculpt_mode": "切换塑形模式", "arena_shop": "军械库", "arena_next_wave": "开始下一波",
	"arena_previous_slot": "上一装备", "arena_next_slot": "下一装备", "arena_slot_1": "装备槽 1",
	"arena_slot_2": "装备槽 2", "arena_slot_3": "装备槽 3", "arena_slot_4": "装备槽 4",
	"arena_slot_5": "装备槽 5", "leave_duo": "离开联机房间",
}
const EXTRA_KEYS := {
	"slide": [KEY_C, KEY_CTRL, KEY_SHIFT], "sculpt_mode": [KEY_V], "arena_shop": [KEY_B],
	"arena_next_wave": [KEY_N], "leave_duo": [KEY_F10],
	"arena_slot_1": [KEY_1], "arena_slot_2": [KEY_2], "arena_slot_3": [KEY_3],
	"arena_slot_4": [KEY_4], "arena_slot_5": [KEY_5],
}

var config_path := FILE_PATH
var values := DEFAULTS.duplicate()
var _defaults: Dictionary = {}
var _bindings: Dictionary = {}


func load_from_disk() -> void:
	for action: String in EXTRA_KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for code: Key in EXTRA_KEYS[action]:
			var event := InputEventKey.new()
			event.physical_keycode = code
			event.device = -1
			InputMap.action_add_event(action, event)
	for action: String in BINDINGS:
		_defaults[action] = InputMap.action_get_events(action)

	var config := ConfigFile.new()
	if config.load(config_path) != OK:
		return
	for name: String in DEFAULTS:
		var loaded: Variant = config.get_value("options", name, DEFAULTS[name])
		if typeof(loaded) == typeof(DEFAULTS[name]):
			values[name] = loaded
	values.mouse = clampf(values.mouse, 0.35, 2.30)
	values.stick = clampf(values.stick, 0.35, 2.30)
	values.deadzone = clampf(values.deadzone, 0.08, 0.40)
	values.volume = clampf(values.volume, 0.0, 1.0)
	values.render_scale = clampf(values.render_scale, 0.5, 1.0)
	if not valid_resolution(values.render_resolution):
		values.render_resolution = Vector2i.ZERO
	if values.fps_cap not in FPS_CAPS:
		values.fps_cap = 0
	if values.window_mode not in [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN]:
		values.window_mode = DisplayServer.WINDOW_MODE_WINDOWED
	if not valid_resolution(values.resolution):
		values.resolution = DEFAULTS.resolution

	for action: String in BINDINGS:
		for device: String in ["desktop", "gamepad"]:
			var id := "%s/%s" % [action, device]
			var stored: Variant = config.get_value("bindings", id, [])
			if stored is Array:
				var event := _decode(stored)
				if event != null and is_gamepad(event) == (device == "gamepad") and not is_reserved(action, event):
					_bindings[id] = stored
					_replace_events(action, device == "gamepad", [event])


func save() -> Error:
	var config := ConfigFile.new()
	for option: String in values:
		config.set_value("options", option, values[option])
	for id: String in _bindings:
		config.set_value("bindings", id, _bindings[id])
	var destination := ProjectSettings.globalize_path(config_path)
	var staging := destination + ".tmp"
	var error := config.save(staging)
	if error != OK:
		return error
	return DirAccess.rename_absolute(staging, destination)


static func valid_resolution(size: Vector2i) -> bool:
	return size.x >= 640 and size.y >= 360 and size.x <= 7680 and size.y <= 4320


func apply_runtime(window: Window) -> void:
	_apply_volume()
	if not OS.get_cmdline_args().has("--max-fps"):
		Engine.max_fps = values.fps_cap
	apply_render_scale(window)
	_apply_vsync()


static func window_controls_available() -> bool:
	var backend := DisplayServer.get_name().to_lower()
	if backend in ["headless", "embedded"]:
		return false
	# Windows exposes Godot's native editor preview as a child window with no decorations or maximize button.
	if OS.get_name() == "Windows" and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
		var undecorated := DisplayServer.window_get_size_with_decorations() == DisplayServer.window_get_size()
		if undecorated and not DisplayServer.window_is_maximize_allowed():
			return false
	return true


static func fitting_window_size(requested: Vector2i) -> Vector2i:
	if not window_controls_available():
		return requested
	var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var client := DisplayServer.window_get_size()
	var outer := DisplayServer.window_get_size_with_decorations()
	var decorations := (outer - client).max(Vector2i(16, 40))
	var maximum := (area.size - decorations).max(Vector2i(320, 180))
	return requested.min(maximum)


func apply_window(mode: int, resolution: Vector2i) -> void:
	if not window_controls_available():
		return
	if DisplayServer.window_get_mode() != mode:
		DisplayServer.window_set_mode(mode as DisplayServer.WindowMode)
	if mode == DisplayServer.WINDOW_MODE_WINDOWED:
		var target := fitting_window_size(resolution)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		DisplayServer.window_set_size(target)
		var area := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
		DisplayServer.window_set_position(area.position + Vector2i(Vector2(area.size - target) * 0.5))


func apply_render_scale(window: Window, preview_size := Vector2i(-1, -1)) -> void:
	var target: Vector2i = values.render_resolution if preview_size.x < 0 else preview_size
	var actual := DisplayServer.window_get_size()
	var mode := DisplayServer.window_get_mode()
	var use_target := target != Vector2i.ZERO and actual.x > 0 and actual.y > 0
	use_target = use_target and (not window_controls_available() or mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN])
	if use_target:
		var scale := minf(float(target.x) / actual.x, float(target.y) / actual.y)
		window.scaling_3d_scale = clampf(scale, 0.25, 1.0)
	else:
		window.scaling_3d_scale = values.render_scale


func apply_option(name: String, window: Window) -> void:
	match name:
		"volume", "muted":
			_apply_volume()
		"fps_cap":
			Engine.max_fps = values.fps_cap
		"render_scale":
			apply_render_scale(window)
		"vsync":
			_apply_vsync()


func _apply_volume() -> void:
	AudioServer.set_bus_mute(0, values.muted or values.volume < 0.01)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(values.volume, 0.001)))


func _apply_vsync() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if values.vsync else DisplayServer.VSYNC_DISABLED)


func bind(action: String, event: InputEvent) -> String:
	if is_reserved(action, event):
		return "此按键用于菜单导航或系统操作，请选择其他按键。"
	var stored := _encode(event)
	if stored.is_empty():
		return "请按下要绑定的按键。"
	for other: String in BINDINGS:
		if other == action:
			continue
		for existing: InputEvent in InputMap.action_get_events(other):
			if _same_binding(existing, event):
				return "已用于「%s」。请先调整这个动作的键位。" % BINDINGS[other]
	var pad := is_gamepad(event)
	var id := "%s/%s" % [action, "gamepad" if pad else "desktop"]
	var previous: Variant = _bindings.get(id)
	_bindings[id] = stored
	if save() != OK:
		if previous == null:
			_bindings.erase(id)
		else:
			_bindings[id] = previous
		return "无法保存键位。请检查本机设置文件是否可写。"
	_replace_events(action, pad, [_decode(stored)])
	bindings_changed.emit()
	return ""


func reset_bindings() -> bool:
	var previous := _bindings.duplicate()
	_bindings.clear()
	if save() != OK:
		_bindings = previous
		return false
	for action: String in _defaults:
		Input.action_release(action)
		InputMap.action_erase_events(action)
		for event: InputEvent in _defaults[action]:
			InputMap.action_add_event(action, event)
	bindings_changed.emit()
	return true


func _replace_events(action: String, pad: bool, replacement: Array) -> void:
	Input.action_release(action)
	for previous: InputEvent in InputMap.action_get_events(action):
		if is_gamepad(previous) == pad:
			InputMap.action_erase_event(action, previous)
	for event: InputEvent in replacement:
		InputMap.action_add_event(action, event)


static func is_gamepad(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion


static func is_reserved(action: String, event: InputEvent) -> bool:
	if event is InputEventKey:
		var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
		return code in [KEY_NONE, KEY_ESCAPE, KEY_META, KEY_TAB] or (code in [KEY_ENTER, KEY_KP_ENTER] and action != "continue_tutorial")
	if event is InputEventJoypadButton:
		return event.button_index in [JOY_BUTTON_B, JOY_BUTTON_START, JOY_BUTTON_GUIDE]
	if event is InputEventJoypadMotion and event.axis <= JOY_AXIS_RIGHT_Y:
		return not (action.begins_with("move_") or action.begins_with("look_"))
	return false


static func _same_binding(left: InputEvent, right: InputEvent) -> bool:
	var a := _encode(left)
	var b := _encode(right)
	return not a.is_empty() and a == b


static func _encode(event: InputEvent) -> Array:
	if event is InputEventKey:
		return ["key", event.physical_keycode if event.physical_keycode else event.keycode]
	if event is InputEventMouseButton:
		return ["mouse", event.button_index]
	if event is InputEventJoypadButton:
		return ["button", event.button_index]
	if event is InputEventJoypadMotion:
		return ["axis", event.axis, signf(event.axis_value)]
	return []


static func _decode(data: Array) -> InputEvent:
	if data.size() < 2 or data[1] is not int:
		return null
	var index: int = data[1]
	var event: InputEvent
	match data[0]:
		"key":
			if index <= 0 or OS.get_keycode_string(index).is_empty():
				return null
			var key := InputEventKey.new()
			key.physical_keycode = index
			event = key
		"mouse":
			if index < MOUSE_BUTTON_LEFT or index > MOUSE_BUTTON_XBUTTON2:
				return null
			var mouse := InputEventMouseButton.new()
			mouse.button_index = index
			event = mouse
		"button":
			if index < JOY_BUTTON_A or index >= JOY_BUTTON_MAX:
				return null
			var button := InputEventJoypadButton.new()
			button.button_index = index
			event = button
		"axis":
			if data.size() != 3 or index < JOY_AXIS_LEFT_X or index > JOY_AXIS_TRIGGER_RIGHT or data[2] not in [-1.0, 1.0]:
				return null
			var motion := InputEventJoypadMotion.new()
			motion.axis = index
			motion.axis_value = data[2]
			event = motion
		_:
			return null
	event.device = -1
	return event


static func binding_hint(action: String, gamepad: bool, fallback: String = "—") -> String:
	var names := PackedStringArray()
	for event: InputEvent in InputMap.action_get_events(action):
		if is_gamepad(event) == gamepad:
			names.append(event_name(event))
	return " / ".join(names) if not names.is_empty() else fallback


static func event_name(event: InputEvent) -> String:
	var data := _encode(event)
	if data.is_empty():
		return "—"
	var index: int = data[1]
	match data[0]:
		"key":
			var key_names := {KEY_SPACE: "空格", KEY_CTRL: "Ctrl", KEY_SHIFT: "Shift", KEY_KP_ENTER: "小键盘 Enter"}
			return key_names.get(index, OS.get_keycode_string(index))
		"mouse":
			var buttons := ["", "左键", "右键", "中键", "滚轮↑", "滚轮↓", "滚轮←", "滚轮→", "鼠标侧键 1", "鼠标侧键 2"]
			return buttons[index] if index < buttons.size() else event.as_text()
		"button":
			var names := ["A", "B", "X", "Y", "View", "Guide", "Menu", "左摇杆按下", "右摇杆按下", "LB", "RB", "十字键↑", "十字键↓", "十字键←", "十字键→"]
			return names[index] if index < names.size() else event.as_text()
		"axis":
			if index >= JOY_AXIS_TRIGGER_LEFT:
				return "LT" if index == JOY_AXIS_TRIGGER_LEFT else "RT"
			var directions := ["←", "→", "↑", "↓"]
			var direction := (index % 2) * 2 + (1 if data[2] > 0 else 0)
			return ("左摇杆" if index < JOY_AXIS_RIGHT_X else "右摇杆") + directions[direction]
	return event.as_text()
