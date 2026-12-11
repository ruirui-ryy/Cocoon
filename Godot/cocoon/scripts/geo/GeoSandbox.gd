extends Node3D

const Terrain = preload("res://scripts/geo/GeoTerrain.gd")
const GeoPlayerScript = preload("res://scripts/geo/GeoPlayer.gd")
const Boulders = preload("res://scripts/geo/GeoBoulderManager.gd")
const PauseMenu = preload("res://scripts/ui/ScenePauseMenu.gd")
const MODES := ["1  自由塑形", "2  拖拽拉坡", "3  抹平"]
const MOVEMENT_LABELS := {
	"RUN": "奔跑",
	"SLIDE": "滑行",
	"WATER SURF": "踏浪冲浪",
	"GLIDE": "滑翔",
	"STEAM": "蒸汽升空",
}
const INK := Color("#edf6f7")
const ACCENT := Color("#87e9f1")

@onready var terrain: Terrain = $Terrain
@onready var player: GeoPlayerScript = $Player
@onready var boulders: Boulders = $Boulders

var _pause_menu: PauseMenu
var _tuning: PanelContainer
var _readout: Label
var _sand_box: VBoxContainer
var _sand_readout: Label
var _sand_meter: ProgressBar
var _reticle: Control
var _radius: HSlider


func _enter_tree() -> void:
	# Child physics bodies pause independently of this input/UI coordinator.
	process_mode = Node.PROCESS_MODE_ALWAYS
	$Player.terrain = $Terrain
	$Boulders.terrain = $Terrain


func _ready() -> void:
	_build_hud()
	if DisplayServer.get_name() != "headless":
		boulders.wave_spawned.connect(_sound(1.25, 49.0, 0.76).play)
		terrain.flood_released.connect(_sound(0.95, 88.0, 0.20).play)
	_pause_menu = PauseMenu.new()
	add_child(_pause_menu)
	_pause_menu.resume_requested.connect(_set_paused.bind(false))
	_pause_menu.restart_requested.connect(_restart)
	_set_paused(false)


func _sound(duration: float, frequency: float, rumble: float) -> AudioStreamPlayer:
	const RATE := 16000
	var samples := PackedByteArray()
	var frames := int(duration * RATE)
	samples.resize(frames * 2)
	var noise := RandomNumberGenerator.new()
	noise.seed = int(frequency)
	var filtered := 0.0
	for frame in range(frames):
		var time := float(frame) / RATE
		var fade := smoothstep(0.0, 0.13, time) * (1.0 - smoothstep(0.20, duration, time))
		filtered = lerpf(filtered, noise.randf_range(-1.0, 1.0), lerpf(0.32, 0.05, rumble))
		var tone := sin(TAU * frequency * time * (1.0 - time / duration * 0.24))
		var amplitude := fade * (filtered * 0.68 + tone * rumble * 0.23)
		samples.encode_s16(frame * 2, int(amplitude * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = samples
	var speaker := AudioStreamPlayer.new()
	speaker.stream = stream
	speaker.volume_db = -12.0
	add_child(speaker)
	return speaker


func _process(_delta: float) -> void:
	var speed := Vector2(player.velocity.x, player.velocity.z).length()
	_readout.text = "%s    ·    %.1f m\n%s    %.1f m/s    ·    %d / %d 巨石" % [
		MODES[player.brush_mode], player.brush_radius, MOVEMENT_LABELS[player.state],
		speed, boulders.rocks.size(), Boulders.LIMIT]
	_sand_box.visible = terrain.conserve_sand
	if terrain.conserve_sand:
		var volume := terrain.sand_stock * Terrain.CELL_AREA
		_sand_readout.text = "沙量   %.0f m³" % volume
		_sand_meter.value = volume


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_ESCAPE:
		if _pause_menu.is_settings_open():
			_pause_menu.close_settings()
		elif _tuning.visible:
			_set_tuning(false)
		else:
			_set_paused(not get_tree().paused)
	elif event.physical_keycode == KEY_R:
		_restart()
	elif not get_tree().paused:
		match event.physical_keycode:
			KEY_F:
				_set_tuning(not _tuning.visible)
			KEY_B:
				if not _tuning.visible:
					boulders.spawn_wave()
			KEY_V:
				if not _tuning.visible and not player.aim.is_empty():
					boulders.spawn_above(player.aim["position"])


func _restart() -> void:
	terrain.reset_canyon()
	boulders.reset()
	player.reset()
	_set_tuning(false)
	_set_paused(false)


func _set_paused(open: bool) -> void:
	_pause_menu.set_open(open)
	get_tree().paused = open
	_update_controls()


func _set_tuning(open: bool) -> void:
	if open:
		_radius.set_value_no_signal(player.radius_target)
	_tuning.visible = open
	_update_controls()


func _update_controls() -> void:
	var playing := not get_tree().paused and not _tuning.visible
	player.set_controls(playing)
	_reticle.visible = playing
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if playing else Input.MOUSE_MODE_VISIBLE


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var status := _card(root)
	status.position = Vector2(24, 24)
	var stack := VBoxContainer.new()
	status.add_child(stack)
	_readout = _label(stack, "", 17)
	_sand_box = VBoxContainer.new()
	stack.add_child(_sand_box)
	_sand_readout = _label(_sand_box, "", 14)
	_sand_meter = ProgressBar.new()
	_sand_meter.show_percentage = false
	_sand_meter.max_value = 10000.0
	_sand_meter.custom_minimum_size.y = 7.0
	_sand_box.add_child(_sand_meter)
	_sand_box.hide()

	_reticle = Control.new()
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_reticle)
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	for dimensions in [Vector2(16, 2), Vector2(2, 16)]:
		var bar := ColorRect.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.color = INK
		bar.position = -dimensions * 0.5
		bar.size = dimensions
		_reticle.add_child(bar)

	var footer := _card(root)
	footer.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	footer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	footer.offset_top = -24.0
	footer.offset_bottom = -24.0
	var keys := _label(footer, "WASD 移动  ·  Shift 滑行/冲浪  ·  Space 跳跃/滑翔  ·  E 升空\nL/R 塑形  ·  滚轮 半径  ·  B 落石  ·  V 投石  ·  F 调参  ·  R 重置  ·  Esc 暂停", 14)
	keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_tuning = _card(root)
	_tuning.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_tuning.offset_left = -338.0
	_tuning.offset_right = -24.0
	_tuning.offset_top = 24.0
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	_tuning.add_child(rows)
	var title := _label(rows, "地质沙盒 · 调参", 21)
	title.add_theme_color_override("font_color", ACCENT)
	_radius = _slider(rows, "笔刷半径", 2.5, 36.0, 0.5, player.radius_target,
		func(value: float) -> void: player.radius_target = value, " m")
	_slider(rows, "塑形强度", 2.0, 32.0, 0.5, player.brush_strength,
		func(value: float) -> void: player.brush_strength = value)
	_slider(rows, "笔刷射程", 40.0, 220.0, 5.0, player.brush_range,
		func(value: float) -> void: player.brush_range = value, " m")
	_slider(rows, "水源流量", 0.0, 42.0, 0.5, terrain.spring_flow,
		func(value: float) -> void: terrain.spring_flow = value)
	_slider(rows, "熔岩流量", 0.0, 28.0, 0.5, terrain.vent_flow,
		func(value: float) -> void: terrain.vent_flow = value)
	_toggle(rows, "沙量守恒", terrain.conserve_sand,
		func(value: bool) -> void: terrain.conserve_sand = value)
	_toggle(rows, "水流冲蚀", terrain.erosion_enabled,
		func(value: bool) -> void: terrain.erosion_enabled = value)
	rows.add_child(HSeparator.new())
	_button(rows, "释放滚石潮", boulders.spawn_wave)
	_button(rows, "释放洪峰", terrain.flood_surge)
	_button(rows, "重置峡谷", _restart)
	_tuning.hide()


func _card(parent: Control) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.075, 0.09, 0.91)
	style.border_color = Color(0.42, 0.70, 0.74, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 9.0
	style.content_margin_bottom = 9.0
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


func _label(parent: Control, caption: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", INK)
	parent.add_child(label)
	return label


func _slider(rows: VBoxContainer, caption: String, low: float, high: float,
		step: float, initial: float, changed: Callable, units: String = "") -> HSlider:
	var field := VBoxContainer.new()
	rows.add_child(field)
	var label := _label(field, "%s   %.1f%s" % [caption, initial, units], 14)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = initial
	slider.value_changed.connect(func(value: float) -> void:
		label.text = "%s   %.1f%s" % [caption, value, units]
		changed.call(value))
	field.add_child(slider)
	_tuning.visibility_changed.connect(func() -> void:
		label.text = "%s   %.1f%s" % [caption, slider.value, units])
	return slider


func _toggle(rows: VBoxContainer, caption: String, initial: bool, changed: Callable) -> void:
	var toggle := CheckButton.new()
	toggle.text = caption
	toggle.button_pressed = initial
	toggle.toggled.connect(changed)
	rows.add_child(toggle)


func _button(rows: VBoxContainer, caption: String, pressed: Callable) -> void:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 29.0
	button.pressed.connect(pressed)
	rows.add_child(button)
