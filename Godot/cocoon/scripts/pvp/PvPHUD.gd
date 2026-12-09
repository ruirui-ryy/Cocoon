extends CanvasLayer

const Rules = preload("res://scripts/pvp/PvPRound.gd")
const Presets = preload("res://scripts/pvp/PvPMapPresets.gd")
const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")

signal host_requested(mode: int, port: int)
signal join_requested(address: String, port: int)
signal leave_requested
signal fill_bots_requested

const TEAM_NAMES := ["青蓝", "赤金"]
const SCULPT_NAMES := ["沙墙", "磁坡", "磁墙", "智能笔刷"]

var _lobby: PanelContainer
var _room: Control
var _message: Label
var _roster: Label
var _score: Label
var _timer: Label
var _notice: Label
var _resources: Label
var _hit: Label
var _boost: Label
var _boost_timer := 0.0
var _crosshair: Label
var _address: LineEdit
var _port: SpinBox
var _join: Button
var _back: Button
var _fill_bots: Button
var _hit_timer := 0.0
var _hit_count := 0


func _ready() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.050, 0.042, 0.049)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	_lobby = PanelContainer.new()
	_lobby.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_lobby.offset_left = -252
	_lobby.offset_right = 252
	_lobby.offset_top = -233
	_lobby.offset_bottom = 233
	_lobby.add_theme_stylebox_override("panel", _panel(20))
	add_child(_lobby)
	_lobby.visibility_changed.connect(func() -> void: backdrop.visible = _lobby.visible)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_lobby.add_child(column)
	_label(column, "联机竞技", 34, false)
	_label(column, "输入房主的 IPv4、IPv6 或域名", 15, false)
	var network := HBoxContainer.new()
	column.add_child(network)
	_address = LineEdit.new()
	_address.text = "127.0.0.1"
	_address.placeholder_text = "房主地址"
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	network.add_child(_address)
	_port = SpinBox.new()
	_port.min_value = 1024
	_port.max_value = 65535
	_port.value = 24707
	_port.tooltip_text = "UDP 端口"
	network.add_child(_port)
	_join = _button(column, "加入 / 重连", _request_join, true)
	_address.text_submitted.connect(func(_value: String) -> void: _request_join())
	column.add_child(HSeparator.new())
	_button(column, "创建 1v1 · 断磁环  /  BO7", _request_host.bind(Presets.RING))
	_button(column, "创建 2v2 · 双极熔炉  /  BO9", _request_host.bind(Presets.FOUNDRY))
	_message = _label(column, "同局玩家使用相同的 UDP 端口。", 15, false)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size.y = 38
	_button(column, "返回主菜单", func() -> void: leave_requested.emit())
	_build_match()


func _build_match() -> void:
	_room = Control.new()
	_room.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_room)
	var top := VBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.offset_left = -300
	top.offset_right = 300
	top.offset_top = 16
	_score = _label(top, "", 25)
	_timer = _label(top, "", 19)
	_notice = _label(top, "", 16)
	_roster = _label(top, "", 15)
	var bottom := VBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.offset_left = -425
	bottom.offset_right = 425
	bottom.offset_top = -105
	_boost = _label(bottom, "", 17)
	_boost.add_theme_color_override("font_color", Color(0.48, 1.0, 0.59))
	_boost.hide()
	_resources = _label(bottom, "", 17)
	_label(bottom, "WASD 移动  ·  Shift/Ctrl 滑铲  ·  空格 跳跃  ·  E 磁牵引  ·  Q 钢化", 15)
	_label(bottom, "0/~ 智能笔刷（点按放墙 / 拖动塑形） · 1 墙 / 2 坡 / 3 磁墙 · F 消磁", 15)
	_label(bottom, "右键蓄力碎墙发射霰弹  ·  高速放磁墙后点右键反跳  ·  Esc 释放鼠标", 13)
	_crosshair = Label.new()
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.text = "+"
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_crosshair.add_theme_font_size_override("font_size", 23)
	_crosshair.add_theme_constant_override("outline_size", 4)
	_room.add_child(_crosshair)
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_crosshair.offset_left = -14
	_crosshair.offset_top = -16
	_crosshair.offset_right = 14
	_crosshair.offset_bottom = 16
	_hit = Label.new()
	_hit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room.add_child(_hit)
	_hit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hit.add_theme_color_override("font_color", Color(1.0, 0.82, 0.37))
	_hit.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_hit.offset_left = -84
	_hit.offset_right = 84
	_hit.offset_top = 18
	_back = _button(_room, "退出房间", func() -> void: leave_requested.emit())
	_back.position = Vector2(20, 20)
	_fill_bots = _button(_room, "添加机器人并开局", func() -> void: fill_bots_requested.emit(), true)
	_fill_bots.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_fill_bots.offset_left = -120
	_fill_bots.offset_right = 120
	_fill_bots.offset_top = -20
	_fill_bots.offset_bottom = 20
	_fill_bots.hide()
	_room.hide()


func _process(delta: float) -> void:
	if _boost_timer > 0.0:
		_boost_timer = maxf(0.0, _boost_timer - delta)
		_boost.visible = _boost_timer > 0.0
	if _hit_timer > 0.0:
		_hit_timer = maxf(0.0, _hit_timer - delta)
		_hit.visible = _hit_timer > 0.0


func show_message(message: String) -> void:
	_message.text = message


func show_room(enabled: bool) -> void:
	_lobby.visible = not enabled
	_room.visible = enabled
	_fill_bots.hide()
	_boost.hide()
	_boost_timer = 0.0
	_hit_timer = 0.0
	_hit.hide()
	_join.disabled = false


func capture_changed(captured: bool) -> void:
	_back.visible = not captured


func notify_boost(gain: float, pad: bool) -> void:
	_boost.text = "%s · +%.1f m/s" % ["加速点" if pad else "铁螨击毁", gain]
	_boost_timer = 1.35
	_boost.show()


func notify_hit(hits: int) -> void:
	if hits <= 0:
		return
	_hit_count = hits if _hit_timer <= 0.0 else _hit_count + hits
	_hit.text = "霰弹命中 × %d" % _hit_count
	_hit_timer = 0.52
	_hit.show()


func update_match(rules: Rules, local: Fighter, humans: int, bots: int, port: int, captured: bool, tool: int, hosting: bool) -> void:
	var waiting := rules.phase == Rules.Phase.WAITING
	var required := rules.preset.team_size * 2
	_score.text = "%s    %d : %d" % [rules.preset.title, rules.score.x, rules.score.y]
	_roster.text = "%d / %d 真人已连接  ·  UDP %d" % [humans, required, port]
	if bots > 0:
		_roster.text += "  ·  %d 机器人" % bots
	_fill_bots.visible = hosting and local != null and waiting and humans < required
	_timer.text = "%02d:%02d" % [int(ceilf(rules.seconds)) / 60, int(ceilf(rules.seconds)) % 60]
	_notice.text = ""
	_timer.visible = not waiting
	match rules.phase:
		Rules.Phase.WAITING:
			_notice.text = "等待玩家 · 房间满员后自动开局"
			if hosting and local != null:
				_notice.text += "，也可用机器人补齐空位"
		Rules.Phase.COUNTDOWN:
			_notice.text = "第 %d 回合准备" % rules.epoch
		Rules.Phase.LIVE:
			if rules.core_active():
				_notice.text = "核心已激活 · 进入环内独占 5 秒"
				if rules.core_team >= 0:
					_notice.text = "%s占领核心 %.1f / 5.0 秒" % [TEAM_NAMES[rules.core_team], rules.core_hold]
		Rules.Phase.INTERMISSION, Rules.Phase.FINISHED:
			var result := "平局" if rules.winner < 0 else "%s获胜" % TEAM_NAMES[rules.winner]
			var scope := "比赛结束" if rules.phase == Rules.Phase.FINISHED else "回合结束"
			_notice.text = "%s · %s · %s" % [scope, result, rules.reason]
	var alive := local != null and local.health > 0
	_crosshair.visible = alive and captured and rules.phase == Rules.Phase.LIVE
	if local == null:
		_resources.text = ""
	elif alive:
		_resources.text = "%s队   生命 %d   护盾 %d/%d   塑形 %s   磁墙 %d/2   动能炮 %d%%   %.0f m/s" % [
			TEAM_NAMES[local.team], local.health, ceili(local.shield), Fighter.MAX_SHIELD, SCULPT_NAMES[tool], local.wall_charges,
			roundi(local.cannon_charge * 100.0), local.velocity.length()]
		if local.shield_break_remaining > 0.0:
			_resources.text += "   破盾减速"
	else:
		_resources.text = "已淘汰 · 观战中"


func _request_join() -> void:
	join_requested.emit(_address.text.strip_edges(), int(_port.value))


func _request_host(mode: int) -> void:
	host_requested.emit(mode, int(_port.value))


func _label(parent: Control, value: String, size: int, centered: bool = true) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color(0.91, 0.96, 0.99))
	label.add_theme_color_override("font_outline_color", Color(0.035, 0.042, 0.06))
	label.add_theme_constant_override("outline_size", 6)
	parent.add_child(label)
	return label


func _button(parent: Control, caption: String, callback: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size.y = 40
	var normal := _panel(8)
	normal.bg_color = Color(0.10, 0.32, 0.38) if primary else Color(0.14, 0.15, 0.19)
	normal.border_color = Color(0.38, 0.76, 0.86) if primary else Color(0.24, 0.31, 0.35)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.14)
	hover.border_color = Color(0.42, 0.84, 0.96)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _panel(padding: float) -> StyleBoxFlat:
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(0.102, 0.092, 0.104)
	panel.border_color = Color(0.25, 0.55, 0.62)
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(10)
	panel.content_margin_left = padding
	panel.content_margin_right = padding
	panel.content_margin_top = padding
	panel.content_margin_bottom = padding
	return panel
