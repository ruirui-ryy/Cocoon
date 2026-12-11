extends RefCounted

const CONFIG_PATH := "user://settings.cfg"
const DEFAULT_MOUSE_SENSITIVITY := 0.0022
const DEFAULT_BGM_VOLUME := 0.72
const REBINDABLE_ACTIONS := [
	{"action": &"arena_console", "label": "战场控制台"},
	{"action": &"equipment_menu", "label": "装备配置"},
	{"action": &"move_forward", "label": "前进"},
	{"action": &"move_back", "label": "后退"},
	{"action": &"move_left", "label": "左移"},
	{"action": &"move_right", "label": "右移"},
	{"action": &"jump", "label": "跳跃"},
	{"action": &"slide_hold", "label": "按住滑铲"},
	{"action": &"slide_toggle", "label": "切换滑铲"},
	{"action": &"sculpt_raise", "label": "武器开火 / 驰行塑形"},
	{"action": &"sculpt_demagnetize", "label": "笔刷塑形 / 消磁"},
	{"action": &"interact", "label": "交互"},
	{"action": &"reset_terrain", "label": "重新开始 / 重置"},
]

static var mouse_sensitivity: float = DEFAULT_MOUSE_SENSITIVITY
static var invert_y: bool = false
static var bgm_volume: float = DEFAULT_BGM_VOLUME
static var _loaded: bool = false
static var _defaults_captured: bool = false
static var _default_events: Dictionary = {}


static func ensure_loaded() -> void:
	_ensure_key_action(&"slide_hold", [KEY_SHIFT, KEY_CTRL])
	_ensure_key_action(&"slide_toggle", [KEY_C])
	_ensure_key_action(&"arena_console", [KEY_F])
	_ensure_key_action(&"arena_hardening", [KEY_Q])
	_ensure_key_action(&"arena_magnetic", [KEY_E])
	_ensure_key_action(&"sculpt_slowmo", [KEY_P])
	_ensure_key_action(&"equipment_menu", [KEY_B])
	if not _defaults_captured:
		for entry: Dictionary in REBINDABLE_ACTIONS:
			var action: StringName = entry["action"]
			_default_events[action] = InputMap.action_get_events(action)
		_defaults_captured = true
	if _loaded:
		return

	_loaded = true
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		return
	mouse_sensitivity = clampf(float(config.get_value("controls", "mouse_sensitivity", DEFAULT_MOUSE_SENSITIVITY)), 0.0005, 0.0080)
	invert_y = bool(config.get_value("controls", "invert_y", false))
	bgm_volume = clampf(float(config.get_value("audio", "bgm_volume", DEFAULT_BGM_VOLUME)), 0.0, 1.0)
	var default_bindings: Array = config.get_value("controls", "default_bindings", [])
	for entry: Dictionary in REBINDABLE_ACTIONS:
		var action: StringName = entry["action"]
		if action in default_bindings:
			continue
		var binding := _decode_event(str(config.get_value("keybinds", action, "")))
		if binding != null:
			InputMap.action_erase_events(action)
			InputMap.action_add_event(action, binding)


static func save() -> void:
	ensure_loaded()
	var config := ConfigFile.new()
	config.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	config.set_value("controls", "invert_y", invert_y)
	config.set_value("audio", "bgm_volume", bgm_volume)
	# Preserve all original events for actions that still use their defaults.
	var default_bindings: Array[StringName] = []
	for entry: Dictionary in REBINDABLE_ACTIONS:
		var action: StringName = entry["action"]
		var events := InputMap.action_get_events(action)
		if events == _default_events[action]:
			default_bindings.append(action)
		if not events.is_empty():
			config.set_value("keybinds", action, _encode_event(events[0]))
	config.set_value("controls", "default_bindings", default_bindings)
	var error := config.save(CONFIG_PATH)
	if error != OK:
		push_warning("Could not save controls to %s (error %d)." % [CONFIG_PATH, error])


static func set_mouse_sensitivity(value: float) -> void:
	ensure_loaded()
	mouse_sensitivity = clampf(value, 0.0005, 0.0080)
	save()


static func set_invert_y(enabled: bool) -> void:
	ensure_loaded()
	invert_y = enabled
	save()


static func set_bgm_volume(value: float) -> void:
	ensure_loaded()
	bgm_volume = clampf(value, 0.0, 1.0)
	save()


static func rebind_action(action: StringName, event: InputEvent) -> void:
	ensure_loaded()
	if not _default_events.has(action):
		return
	var binding := _decode_event(_encode_event(event))
	if binding == null:
		return
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, binding)
	save()


static func reset_defaults() -> void:
	ensure_loaded()
	mouse_sensitivity = DEFAULT_MOUSE_SENSITIVITY
	invert_y = false
	bgm_volume = DEFAULT_BGM_VOLUME
	for action: StringName in _default_events:
		InputMap.action_erase_events(action)
		for event: InputEvent in _default_events[action]:
			InputMap.action_add_event(action, event)
	save()


static func get_action_binding_text(action: StringName) -> String:
	ensure_loaded()
	var events := InputMap.action_get_events(action)
	if events.is_empty():
		return "未绑定"
	var event := events[0]
	if event is InputEventKey:
		var code := _key_code(event)
		if code == KEY_SPACE:
			return "空格"
		return OS.get_keycode_string(code)
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT: return "鼠标左键"
			MOUSE_BUTTON_RIGHT: return "鼠标右键"
			MOUSE_BUTTON_MIDDLE: return "鼠标中键"
			_: return "鼠标键 %d" % event.button_index
	return event.as_text()


static func _ensure_key_action(action: StringName, keys: Array[Key]) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for code: Key in keys:
		InputMap.action_add_event(action, _physical_key(code))


static func _physical_key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.device = -1
	event.physical_keycode = code
	return event


static func _key_code(event: InputEventKey) -> Key:
	return event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode


static func _encode_event(event: InputEvent) -> String:
	if event is InputEventKey:
		return "key:%d" % _key_code(event)
	if event is InputEventMouseButton:
		return "mouse:%d" % event.button_index
	return ""


static func _decode_event(value: String) -> InputEvent:
	var parts := value.split(":")
	if parts.size() != 2 or not parts[1].is_valid_int():
		return null
	var code := parts[1].to_int()
	if parts[0] == "key" and code > KEY_NONE and code != KEY_ESCAPE:
		return _physical_key(code as Key)
	if parts[0] == "mouse" and code in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2]:
		var event := InputEventMouseButton.new()
		event.device = -1
		event.button_index = code as MouseButton
		return event
	return null
