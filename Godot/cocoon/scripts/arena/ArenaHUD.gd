class_name ArenaHUD
extends CanvasLayer

const Options = preload("res://scripts/GameOptions.gd")
const ArenaHitmarkerScript = preload("res://scripts/arena/ArenaHitmarker.gd")
const UI = preload("res://scripts/CocoonUI.gd")
const SLOT_NAMES: Array[String] = ["磁力枪", "便携电塔", "磁暴炸弹", "磁砂罐", "护盾修复"]
const SLOT_KEYS: Array[String] = ["pylon", "bomb", "canister", "shield"]

signal shop_buy_requested(item_id: String)
signal shop_close_requested
signal restart_requested
signal return_hub_requested
signal continue_endless_requested

const SHOP_EQUIP_CATALOG: Array[Dictionary] = [
	{"id": "buy_pylon", "name": "便携电塔 ×1", "desc": "手持左键放置 · 4.2m电网，使用4次后过载报废", "cost": 40},
	{"id": "buy_bomb", "name": "磁暴炸弹 ×2", "desc": "手持左键扔出 · 爆炸造陷坑并弹飞周围敌人", "cost": 35},
	{"id": "buy_canister", "name": "磁砂补给罐 ×2", "desc": "手持左键扔出 · 瞬间升起高磁化壁垒/斜坡", "cost": 25},
	{"id": "buy_shield", "name": "护盾修复单元 ×1", "desc": "手持左键使用 · 立即恢复 45 点磁力护盾", "cost": 35},
]

const SHOP_UPGRADE_CATALOG: Array[Dictionary] = [
	{"id": "upg_throw", "key": "throw", "name": "磁力抛射增幅", "desc": "切片磁体投掷初速与砸击伤害 +25%", "costs": [60, 100, 150]},
	{"id": "upg_brush", "key": "brush", "name": "磁化笔刷超频", "desc": "抬砂速度与笔刷最大半径提升", "costs": [55, 95, 140]},
	{"id": "upg_hp", "key": "hp", "name": "护盾上限扩容", "desc": "最大护盾值 +30 并立即等量修复", "costs": [70, 110, 160]},
	{"id": "upg_magnet", "key": "magnet", "name": "结晶磁吸力场", "desc": "结晶吸附半径 +3.5m 且掉落收益 +20%", "costs": [50, 85, 130]},
]

var _hitmarker: Control
var _root: Control
var _wave_label: Label
var _score_label: Label
var _kill_feed_label: Label
var _readout_label: Label
var _crystal_label: Label
var _hp_bar: ProgressBar
var _hp_text: Label
var _prompt_label: Label
var _prompt_card: PanelContainer
var _prompt_text: String = ""
var _shop_hint: Label
var _help: Label
var _wave_number: int = 1
var _wave_remaining: int = 0
var _waiting_next: bool = false
var _banner_panel: PanelContainer
var _banner_label: Label
var _banner_timer: float = 0.0

var _slot_panels: Array[PanelContainer] = []
var _slot_labels: Array[Label] = []
var _slot_flash_timers: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
var _selected_slot: int = 1
var _cached_inventory: Dictionary = {"pylon": 0, "bomb": 0, "canister": 0, "shield": 0}

var _shop_dim: ColorRect
var _shop_panel: PanelContainer
var _shop_close: Button
var _shop_crystals_label: Label
var _shop_buttons: Dictionary = {}

var _end_dim: ColorRect
var _end_panel: PanelContainer
var _end_title: Label
var _end_stats: Label
var _end_endless_btn: Button
var _end_restart_btn: Button

var _kill_feed_lines: Array[String] = []
var _cached_crystals: int = 0
var _cached_upgrades: Dictionary = {"throw": 0, "brush": 0, "hp": 0, "magnet": 0}
var _gauge: KineticGauge


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	GameState.input_method_changed.connect(_refresh_input_text)
	_refresh_input_text(GameState.using_controller)


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _banner_panel != null:
			_banner_panel.visible = false

	for i: int in range(5):
		if _slot_flash_timers[i] > 0.0:
			_slot_flash_timers[i] = maxf(_slot_flash_timers[i] - delta, 0.0)
			if i < _slot_panels.size():
				var st: StyleBoxFlat = _slot_panels[i].get_theme_stylebox("panel") as StyleBoxFlat
				if st != null:
					var active_f: float = clampf(_slot_flash_timers[i] / 0.28, 0.0, 1.0)
					var base_border: Color = UI.TEAL if (_selected_slot == i + 1) else UI.EDGE
					st.border_color = base_border.lerp(Color(1.0, 0.88, 0.30, 1.0), active_f)


func _build_ui() -> void:
	_root = UI.root(self)
	UI.reticle(_root)
	_hitmarker = ArenaHitmarkerScript.new()
	_root.add_child(_hitmarker)

	var wave_card := UI.panel()
	_root.add_child(wave_card)
	UI.anchor(wave_card, 0.0, 0.0, 0.0, 0.0, Vector4(26, 24, 286, 24))
	var wave_stack := VBoxContainer.new()
	wave_stack.add_theme_constant_override("separation", 6)
	wave_card.add_child(wave_stack)
	wave_stack.add_child(UI.label("磁砂竞技场", 14, UI.TEAL))
	_wave_label = UI.label("", 24)
	wave_stack.add_child(_wave_label)
	_score_label = UI.label("分数 0", 17, UI.AMBER)
	wave_stack.add_child(_score_label)
	_kill_feed_label = UI.label("", 14, UI.MUTED)
	_kill_feed_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_kill_feed_label.hide()
	wave_stack.add_child(_kill_feed_label)

	var resource_card := UI.panel()
	_root.add_child(resource_card)
	UI.anchor(resource_card, 1.0, 0.0, 1.0, 0.0, Vector4(-258, 24, -26, 24))
	var resources := VBoxContainer.new()
	resources.add_theme_constant_override("separation", 5)
	resource_card.add_child(resources)
	_crystal_label = UI.label("0 结晶", 24, UI.AMBER)
	resources.add_child(_crystal_label)
	_readout_label = UI.label("", 15)
	resources.add_child(_readout_label)
	_shop_hint = UI.label("", 14, UI.MUTED)
	resources.add_child(_shop_hint)

	var hp_panel := UI.panel()
	hp_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(hp_panel)
	UI.anchor(hp_panel, 0.0, 1.0, 0.0, 1.0, Vector4(26, -108, 264, -24))
	var shield := VBoxContainer.new()
	shield.add_theme_constant_override("separation", 6)
	hp_panel.add_child(shield)
	shield.add_child(UI.label("磁力护盾", 14, UI.MUTED))
	_hp_text = UI.label("100 / 100", 21)
	shield.add_child(_hp_text)
	_hp_bar = UI.shield_meter()
	shield.add_child(_hp_bar)

	var equipment := VBoxContainer.new()
	equipment.mouse_filter = Control.MOUSE_FILTER_IGNORE
	equipment.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_root.add_child(equipment)
	UI.anchor(equipment, 0.5, 1.0, 0.5, 1.0, Vector4(-336, -124, 336, -22))
	equipment.add_theme_constant_override("separation", 7)
	equipment.alignment = BoxContainer.ALIGNMENT_END
	var hotbar := HBoxContainer.new()
	hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hotbar.add_theme_constant_override("separation", 7)
	equipment.add_child(hotbar)

	for slot: int in range(SLOT_NAMES.size()):
		var tile := UI.panel(UI.EDGE, 10.0)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.custom_minimum_size.y = 60.0
		hotbar.add_child(tile)
		_slot_panels.append(tile)
		var gear := UI.label("", 15)
		gear.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tile.add_child(gear)
		_slot_labels.append(gear)
	var help_panel := UI.panel(UI.EDGE, 10.0)
	equipment.add_child(help_panel)
	_help = UI.label("", 13, UI.MUTED)
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help_panel.add_child(_help)
	_apply_slot_styles()

	_prompt_card = UI.panel(UI.TEAL)
	_root.add_child(_prompt_card)
	UI.anchor(_prompt_card, 0.27, 0.5, 0.73, 0.5, Vector4(0, 35, 0, 35))
	_prompt_label = UI.label("", 15)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_card.add_child(_prompt_label)
	_prompt_card.hide()

	_banner_panel = UI.panel(UI.AMBER)
	_root.add_child(_banner_panel)
	UI.anchor(_banner_panel, 0.31, 0.0, 0.69, 0.0, Vector4(0, 24, 0, 24))
	_banner_label = UI.label("", 19)
	_banner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_panel.add_child(_banner_label)
	_banner_panel.hide()

	_gauge = KineticGauge.new()
	_root.add_child(_gauge)
	_gauge.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_gauge.offset_left = -280.0
	_gauge.offset_right = 280.0
	_gauge.offset_top = -196.0
	_gauge.offset_bottom = -132.0

	_build_shop_overlay()
	_build_end_overlay()


func _build_shop_overlay() -> void:
	_shop_dim = ColorRect.new()
	_shop_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop_dim.color = UI.SCRIM
	_shop_dim.visible = false
	_root.add_child(_shop_dim)

	var cc: CenterContainer = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop_dim.add_child(cc)

	_shop_panel = UI.panel(UI.TEAL, 24.0)
	_shop_panel.custom_minimum_size.x = 980.0
	cc.add_child(_shop_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_shop_panel.add_child(vb)

	var head_row: HBoxContainer = HBoxContainer.new()
	vb.add_child(head_row)

	var title: Label = UI.label("", 32)
	title.text = "军械库"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(title)

	_shop_crystals_label = UI.label("", 21, UI.AMBER)
	_shop_crystals_label.text = "◆ 0 结晶"
	head_row.add_child(_shop_crystals_label)

	var cols: HBoxContainer = HBoxContainer.new()
	cols.add_theme_constant_override("separation", 18)
	vb.add_child(cols)

	# Left column: Consumable tactical equipment
	var left_col: VBoxContainer = VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 8)
	cols.add_child(left_col)

	var left_hdr: Label = UI.label("", 16, UI.TEAL)
	left_hdr.text = "战术装备补给"
	left_col.add_child(left_hdr)

	for item: Dictionary in SHOP_EQUIP_CATALOG:
		var btn: Button = _make_shop_item_button(item["id"], left_col)
		_shop_buttons[item["id"]] = btn

	# Right column: Permanent upgrades
	var right_col: VBoxContainer = VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	cols.add_child(right_col)

	var right_hdr: Label = UI.label("", 16, UI.TEAL)
	right_hdr.text = "永久强化 · 3 级上限"
	right_col.add_child(right_hdr)

	for item: Dictionary in SHOP_UPGRADE_CATALOG:
		var btn: Button = _make_shop_item_button(item["id"], right_col)
		_shop_buttons[item["id"]] = btn

	_shop_close = UI.button("返回竞技场", true)
	_shop_close.pressed.connect(func() -> void: shop_close_requested.emit())
	vb.add_child(_shop_close)


func _make_shop_item_button(item_id: String, parent_col: Control) -> Button:
	var btn := UI.button("")
	btn.custom_minimum_size.y = 64.0
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.pressed.connect(func() -> void: shop_buy_requested.emit(item_id))
	parent_col.add_child(btn)
	return btn


func _build_end_overlay() -> void:
	_end_dim = ColorRect.new()
	_end_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_dim.color = UI.SCRIM
	_end_dim.visible = false
	_root.add_child(_end_dim)

	var cc: CenterContainer = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_dim.add_child(cc)

	_end_panel = UI.panel(UI.AMBER, 24.0)
	_end_panel.custom_minimum_size.x = 500.0
	cc.add_child(_end_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_end_panel.add_child(vb)

	_end_title = UI.label("", 34, UI.AMBER)
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_end_title)

	_end_stats = UI.label("", 18, UI.MUTED)
	_end_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_end_stats)

	_end_endless_btn = UI.button("继续无尽波次", true)
	_end_endless_btn.pressed.connect(func() -> void: continue_endless_requested.emit())
	vb.add_child(_end_endless_btn)

	_end_restart_btn = UI.button("重新挑战")
	_end_restart_btn.pressed.connect(func() -> void: restart_requested.emit())
	vb.add_child(_end_restart_btn)

	var hub_btn: Button = UI.button("返回自由探索")
	hub_btn.pressed.connect(func() -> void: return_hub_requested.emit())
	vb.add_child(hub_btn)


func set_wave_status(wave_num: int, remaining: int, waiting_next: bool = false) -> void:
	_wave_number = wave_num
	_wave_remaining = remaining
	_waiting_next = waiting_next
	_refresh_wave_text(GameState.using_controller)


func _refresh_wave_text(gamepad: bool) -> void:
	if _waiting_next:
		_wave_label.text = "第 %d 波已清空" % _wave_number
		_shop_hint.text = "按 %s 开始第 %d 波" % [Options.binding_hint("arena_next_wave", gamepad), _wave_number + 1]
	else:
		_wave_label.text = "第 %d 波 · 剩余 %d" % [_wave_number, _wave_remaining]
		_shop_hint.text = "%s 军械库" % Options.binding_hint("arena_shop", gamepad)


var _push_pull_help := false


func enable_push_pull_help() -> void:
	_push_pull_help = true
	_refresh_input_text(GameState.using_controller)


func _refresh_input_text(gamepad: bool) -> void:
	_refresh_wave_text(gamepad)
	_refresh_slot_labels(gamepad)
	var switch_equipment := "%s / %s" % [Options.binding_hint("arena_previous_slot", gamepad), Options.binding_hint("arena_next_slot", gamepad)]
	if not gamepad:
		var slots := PackedStringArray()
		for slot: int in range(1, 6):
			slots.append(Options.binding_hint("arena_slot_%d" % slot, false))
		switch_equipment = "1–5" if slots == PackedStringArray(["1", "2", "3", "4", "5"]) else " / ".join(slots)
	var controls := "左键塑形/使用  ·  右键消磁  ·  Q 霰弹推  ·  E 霰弹吸 (磁墙→不稳态→掰离发射)" if _push_pull_help else "左键使用  ·  右键切回磁力枪  ·  E 抓举  ·  Q 磁切"
	_help.text = "%s 切换装备  ·  %s" % [switch_equipment, UI.controls_for_input(controls, gamepad)]
	_prompt_label.text = UI.controls_for_input(_prompt_text, gamepad)
	_refresh_shop_buttons()


func _refresh_slot_labels(gamepad: bool) -> void:
	for i: int in range(_slot_labels.size()):
		var slot_name := SLOT_NAMES[i] if gamepad else "%s  %s" % [Options.binding_hint("arena_slot_%d" % (i + 1), false), SLOT_NAMES[i]]
		var count := "常驻装备" if i == 0 else "×%d" % int(_cached_inventory.get(SLOT_KEYS[i - 1], 0))
		_slot_labels[i].text = "%s\n%s" % [slot_name, count]


func set_score_and_combo(score: int, combo: int) -> void:
	if combo > 1:
		_score_label.text = "分数 %d   ·   连击 x%d!" % [score, combo]
	else:
		_score_label.text = "分数 %d" % score


func set_crystals(amount: int) -> void:
	_cached_crystals = amount
	_crystal_label.text = "◆ %d 结晶" % amount
	if _shop_crystals_label != null:
		_shop_crystals_label.text = "◆ %d 结晶" % amount
	_refresh_shop_buttons()


func set_hp(current_hp: float, max_hp: float) -> void:
	UI.set_shield_meter(_hp_bar, current_hp, max_hp)
	_hp_text.text = "%d / %d" % [ceili(current_hp), roundi(max_hp)]


func set_inventory(inv: Dictionary, upgrades: Dictionary) -> void:
	_cached_inventory = inv.duplicate()
	_cached_upgrades = upgrades.duplicate()
	_refresh_slot_labels(GameState.using_controller)
	_apply_slot_styles()
	_refresh_shop_buttons()


func set_selected_slot(slot: int) -> void:
	_selected_slot = clampi(slot, 1, 5)
	_apply_slot_styles()


func _apply_slot_styles() -> void:
	for i: int in range(_slot_panels.size()):
		var is_sel: bool = (_selected_slot == i + 1)
		var st: StyleBoxFlat = _slot_panels[i].get_theme_stylebox("panel") as StyleBoxFlat
		if st != null:
			st.bg_color = Color("#21413f") if is_sel else UI.INK
			st.border_color = UI.TEAL if is_sel else UI.EDGE
			st.border_width_top = 3 if is_sel else 1
			st.border_width_bottom = 2 if is_sel else 1
			st.border_width_left = 2 if is_sel else 1
			st.border_width_right = 2 if is_sel else 1
		if i < _slot_labels.size():
			var has_item: bool = true if i == 0 else int(_cached_inventory.get(SLOT_KEYS[i - 1], 0)) > 0
			_slot_labels[i].modulate.a = 1.0 if (is_sel or has_item) else 0.42


func flash_slot(slot_idx: int) -> void:
	if slot_idx >= 0 and slot_idx < 5:
		_slot_flash_timers[slot_idx] = 0.28


func set_readout(speed: float, sliding: bool, brush_radius: float) -> void:
	var sl: String = " · 滑铲" if sliding else ""
	var gs: Node = get_node_or_null("/root/GameState")
	if gs != null and int(gs.get("sculpt_mode")) == 0:
		_readout_label.text = "%.1f m/s%s\n形态 【%s】" % [speed, sl, str(gs.call("get_sculpt_shape_info").get("name", "磁墙"))]
	else:
		_readout_label.text = "%.1f m/s%s\n笔刷半径 %.2f m" % [speed, sl, brush_radius]


func set_target_prompt(prompt: String) -> void:
	_prompt_text = prompt
	_prompt_label.text = UI.controls_for_input(prompt, GameState.using_controller)
	_prompt_card.visible = not prompt.is_empty()


func show_banner(text: String, color: Color = Color(1.0, 0.85, 0.35), duration: float = 2.4) -> void:
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_panel.visible = true
	_banner_timer = duration


func push_kill_feed(entry: String) -> void:
	_kill_feed_lines.append(entry)
	if _kill_feed_lines.size() > 3:
		_kill_feed_lines.pop_front()
	_kill_feed_label.text = "\n".join(_kill_feed_lines)
	_kill_feed_label.show()


func set_kinetic_state(kinetic_ratio: float, charge_ratio: float, is_charging: bool, wave_ready: bool, cooldown_ratio: float, charge_time: float) -> void:
	if _gauge == null:
		return
	_gauge.kinetic = clampf(kinetic_ratio, 0.0, 1.0)
	_gauge.charge = clampf(charge_ratio, 0.0, 1.0)
	_gauge.charging = is_charging
	_gauge.wave_ready = wave_ready
	_gauge.cooldown = clampf(cooldown_ratio, 0.0, 1.0)
	_gauge.charge_time = charge_time
	_gauge.queue_redraw()


func clear_kill_feed() -> void:
	_kill_feed_lines.clear()
	_kill_feed_label.text = ""
	_kill_feed_label.hide()


func set_shop_visible(visible_flag: bool) -> void:
	_shop_dim.visible = visible_flag
	if visible_flag:
		_refresh_shop_buttons()
		_shop_close.grab_focus()


func show_end_screen(victory: bool, wave_reached: int, score_val: int, kills: int, crystals_earned: int) -> void:
	_end_dim.visible = true
	_end_endless_btn.visible = victory
	if victory:
		_end_title.text = "竞技场清场"
		_end_title.add_theme_color_override("font_color", Color(0.32, 0.96, 1.0))
	else:
		_end_title.text = "磁力护盾碎裂"
		_end_title.add_theme_color_override("font_color", Color(1.0, 0.32, 0.24))
	_end_stats.text = "波次  %d     分数  %d\n击杀  %d     获得结晶  %d" % [wave_reached, score_val, kills, crystals_earned]
	if victory:
		_end_endless_btn.grab_focus()
	else:
		_end_restart_btn.grab_focus()


func hide_end_screen() -> void:
	_end_dim.visible = false


func _refresh_shop_buttons() -> void:
	for item: Dictionary in SHOP_EQUIP_CATALOG:
		var btn: Button = _shop_buttons.get(item["id"]) as Button
		if btn == null:
			continue
		var cost: int = int(item["cost"])
		var description: String = UI.controls_for_input(item["desc"], GameState.using_controller)
		btn.text = "%s   [◆ %d]\n%s" % [item["name"], cost, description]
		btn.disabled = _cached_crystals < cost

	for item: Dictionary in SHOP_UPGRADE_CATALOG:
		var btn: Button = _shop_buttons.get(item["id"]) as Button
		if btn == null:
			continue
		var lv: int = int(_cached_upgrades.get(item["key"], 0))
		var costs: Array = item["costs"]
		if lv >= 3:
			btn.text = "%s   [Lv.3 已满级]\n%s" % [item["name"], item["desc"]]
			btn.disabled = true
		else:
			var cost: int = int(costs[lv])
			btn.text = "%s (Lv.%d -> %d)   [◆ %d]\n%s" % [item["name"], lv, lv + 1, cost, item["desc"]]
			btn.disabled = _cached_crystals < cost
	if _shop_dim.visible and get_viewport().gui_get_focus_owner() == null:
		_shop_close.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if _shop_dim.visible and not GameState.is_paused and not (event is InputEventJoypadButton or event is InputEventJoypadMotion) and event.is_action_pressed("arena_shop"):
		get_viewport().set_input_as_handled()
		shop_close_requested.emit()


func trigger_hitmarker(strength: float = 1.0, armored: bool = false, killed: bool = false) -> void:
	if _hitmarker != null:
		_hitmarker.trigger(strength, armored, killed)
