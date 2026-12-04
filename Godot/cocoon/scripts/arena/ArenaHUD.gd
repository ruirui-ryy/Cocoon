class_name ArenaHUD
extends CanvasLayer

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

var _root: Control
var _wave_label: Label
var _score_label: Label
var _kill_feed_label: Label
var _readout_label: Label
var _crystal_label: Label
var _hp_bar: ProgressBar
var _hp_text: Label
var _prompt_label: Label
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
var _shop_crystals_label: Label
var _shop_buttons: Dictionary = {}

var _end_dim: ColorRect
var _end_panel: PanelContainer
var _end_title: Label
var _end_stats: Label
var _end_endless_btn: Button

var _kill_feed_lines: Array[String] = []
var _cached_crystals: int = 0
var _cached_upgrades: Dictionary = {"throw": 0, "brush": 0, "hp": 0, "magnet": 0}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()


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
					var base_border: Color = Color(0.38, 0.96, 1.0, 1.0) if (_selected_slot == i + 1) else Color(0.28, 0.62, 0.70, 0.65)
					st.border_color = base_border.lerp(Color(1.0, 0.88, 0.30, 1.0), active_f)


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# Crosshair
	var ch: ColorRect = ColorRect.new()
	ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch.color = Color(0.84, 0.99, 1.0, 0.9)
	ch.set_anchors_preset(Control.PRESET_CENTER)
	ch.offset_left = -2.5; ch.offset_top = -2.5; ch.offset_right = 2.5; ch.offset_bottom = 2.5
	_root.add_child(ch)

	# Top-Left: Wave, Score/Combo, Kill Feed
	var tl_box: VBoxContainer = VBoxContainer.new()
	tl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_box.position = Vector2(24.0, 18.0)
	tl_box.add_theme_constant_override("separation", 6)
	_root.add_child(tl_box)

	_wave_label = _make_hud_label(24, Color(0.76, 0.97, 1.0))
	_wave_label.text = "第 1 波  ·  准备中"
	tl_box.add_child(_wave_label)

	_score_label = _make_hud_label(18, Color(1.0, 0.84, 0.42))
	_score_label.text = "分数 0"
	tl_box.add_child(_score_label)

	_kill_feed_label = _make_hud_label(14, Color(0.82, 0.92, 0.96))
	_kill_feed_label.text = ""
	tl_box.add_child(_kill_feed_label)

	# Top-Right: Speed/Brush + Crystals + Shop Pill
	var tr_box: VBoxContainer = VBoxContainer.new()
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_box.offset_left = -310.0; tr_box.offset_top = 18.0; tr_box.offset_right = -24.0; tr_box.offset_bottom = 140.0
	tr_box.add_theme_constant_override("separation", 6)
	_root.add_child(tr_box)

	_crystal_label = _make_hud_label(24, Color(0.32, 0.96, 1.0))
	_crystal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_crystal_label.text = "◆ 0 结晶"
	tr_box.add_child(_crystal_label)

	_readout_label = _make_hud_label(16, Color(0.88, 0.94, 0.97))
	_readout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_readout_label.text = "0.0 m/s\n笔刷半径 3.00 m"
	tr_box.add_child(_readout_label)

	var shop_hint: Label = _make_hud_label(15, Color(1.0, 0.80, 0.35))
	shop_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	shop_hint.text = "[B] 军械库商店"
	tr_box.add_child(shop_hint)

	# Bottom-Left: Shield HP Bar
	var hp_panel: PanelContainer = PanelContainer.new()
	hp_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hp_panel.offset_left = 24.0; hp_panel.offset_top = -94.0; hp_panel.offset_right = 284.0; hp_panel.offset_bottom = -28.0
	hp_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.28, 0.85, 0.95, 0.85)))
	_root.add_child(hp_panel)

	var hp_vb: VBoxContainer = VBoxContainer.new()
	hp_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_vb.add_theme_constant_override("separation", 4)
	hp_panel.add_child(hp_vb)

	_hp_text = _make_hud_label(15, Color(0.85, 0.98, 1.0))
	_hp_text.text = "磁力护盾  100 / 100"
	hp_vb.add_child(_hp_text)

	_hp_bar = ProgressBar.new()
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_bar.custom_minimum_size = Vector2(230.0, 16.0)
	_hp_bar.show_percentage = false
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	var fill_sb: StyleBoxFlat = StyleBoxFlat.new()
	fill_sb.bg_color = Color(0.24, 0.88, 1.0, 0.95)
	_hp_bar.add_theme_stylebox_override("fill", fill_sb)
	var bg_sb: StyleBoxFlat = StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.06, 0.09, 0.12, 0.95)
	_hp_bar.add_theme_stylebox_override("background", bg_sb)
	hp_vb.add_child(_hp_bar)

	# Bottom-Center: 4-Slot Equipment Bar + Control Strip
	var bc_vb: VBoxContainer = VBoxContainer.new()
	bc_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bc_vb.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bc_vb.offset_top = -108.0; bc_vb.offset_bottom = -8.0
	bc_vb.alignment = BoxContainer.ALIGNMENT_END
	bc_vb.add_theme_constant_override("separation", 6)
	_root.add_child(bc_vb)

	var hotbar: HBoxContainer = HBoxContainer.new()
	hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hotbar.alignment = BoxContainer.ALIGNMENT_CENTER
	hotbar.add_theme_constant_override("separation", 10)
	bc_vb.add_child(hotbar)

	var slot_titles: Array[String] = ["[1] 磁力枪\n塑形/磁切", "[2] 便携电塔\n×0", "[3] 磁暴炸弹\n×0", "[4] 磁砂罐\n×0", "[5] 护盾修复\n×0"]
	for i: int in range(5):
		var sp: PanelContainer = PanelContainer.new()
		sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sp.custom_minimum_size = Vector2(118.0, 50.0)
		sp.add_theme_stylebox_override("panel", _make_panel_style(Color(0.32, 0.78, 0.86, 0.82)))
		hotbar.add_child(sp)
		_slot_panels.append(sp)

		var lbl: Label = _make_hud_label(14, Color(0.92, 0.98, 1.0))
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.text = slot_titles[i]
		sp.add_child(lbl)
		_slot_labels.append(lbl)

	var help_lbl: Label = _make_hud_label(13, Color(0.80, 0.88, 0.92))
	help_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help_lbl.text = "1 磁力枪 · 2-5 切换道具 · 左键 使用/放置/扔出 · 右键 消磁/切回磁力枪 · E 塑形/抓举 · Q 磁切 · B 商店 · R 重开"
	bc_vb.add_child(help_lbl)
	_apply_slot_styles()

	# Contextual Target Prompt & Top Banner
	_prompt_label = _make_hud_label(16, Color(0.75, 0.97, 1.0))
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.set_anchors_preset(Control.PRESET_CENTER)
	_prompt_label.offset_left = -280.0; _prompt_label.offset_right = 280.0; _prompt_label.offset_top = 34.0; _prompt_label.offset_bottom = 68.0
	_prompt_label.visible = false
	_root.add_child(_prompt_label)

	_banner_panel = PanelContainer.new()
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner_panel.offset_left = -310.0; _banner_panel.offset_right = 310.0; _banner_panel.offset_top = 54.0; _banner_panel.offset_bottom = 104.0
	_banner_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(1.0, 0.72, 0.25, 0.9)))
	_banner_panel.visible = false
	_root.add_child(_banner_panel)

	_banner_label = _make_hud_label(19, Color(1.0, 0.92, 0.72))
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_panel.add_child(_banner_label)

	_build_shop_overlay()
	_build_end_overlay()


func _build_shop_overlay() -> void:
	_shop_dim = ColorRect.new()
	_shop_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop_dim.color = Color(0.02, 0.035, 0.05, 0.78)
	_shop_dim.visible = false
	_root.add_child(_shop_dim)

	var cc: CenterContainer = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop_dim.add_child(cc)

	_shop_panel = PanelContainer.new()
	_shop_panel.custom_minimum_size = Vector2(780.0, 0.0)
	_shop_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.32, 0.88, 0.96, 0.95), 18.0))
	cc.add_child(_shop_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_shop_panel.add_child(vb)

	var head_row: HBoxContainer = HBoxContainer.new()
	vb.add_child(head_row)

	var title: Label = _make_hud_label(24, Color(0.76, 0.97, 1.0))
	title.text = "军械库商店  ·  ARMORY"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(title)

	_shop_crystals_label = _make_hud_label(22, Color(0.32, 0.96, 1.0))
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

	var left_hdr: Label = _make_hud_label(16, Color(1.0, 0.78, 0.30))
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

	var right_hdr: Label = _make_hud_label(16, Color(0.38, 0.94, 1.0))
	right_hdr.text = "永久磁力强化 (最高 Lv.3)"
	right_col.add_child(right_hdr)

	for item: Dictionary in SHOP_UPGRADE_CATALOG:
		var btn: Button = _make_shop_item_button(item["id"], right_col)
		_shop_buttons[item["id"]] = btn

	var close_btn: Button = _make_action_button("关闭商店 [B / Esc]", true)
	close_btn.pressed.connect(func() -> void: shop_close_requested.emit())
	vb.add_child(close_btn)


func _make_shop_item_button(item_id: String, parent_col: Control) -> Button:
	var btn: Button = _make_action_button("", false)
	btn.custom_minimum_size = Vector2(0.0, 62.0)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.pressed.connect(func() -> void: shop_buy_requested.emit(item_id))
	parent_col.add_child(btn)
	return btn


func _build_end_overlay() -> void:
	_end_dim = ColorRect.new()
	_end_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_dim.color = Color(0.02, 0.03, 0.045, 0.80)
	_end_dim.visible = false
	_root.add_child(_end_dim)

	var cc: CenterContainer = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_end_dim.add_child(cc)

	_end_panel = PanelContainer.new()
	_end_panel.custom_minimum_size = Vector2(460.0, 0.0)
	_end_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(1.0, 0.68, 0.24, 0.95), 22.0))
	cc.add_child(_end_panel)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_end_panel.add_child(vb)

	_end_title = _make_hud_label(28, Color(1.0, 0.82, 0.35))
	_end_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_end_title)

	_end_stats = _make_hud_label(18, Color(0.88, 0.96, 1.0))
	_end_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_end_stats)

	_end_endless_btn = _make_action_button("继续无尽波次 (Wave 6+)", true)
	_end_endless_btn.pressed.connect(func() -> void: continue_endless_requested.emit())
	vb.add_child(_end_endless_btn)

	var restart_btn: Button = _make_action_button("重新挑战 [R]", false)
	restart_btn.pressed.connect(func() -> void: restart_requested.emit())
	vb.add_child(restart_btn)

	var hub_btn: Button = _make_action_button("返回自由探索 [Enter]", false)
	hub_btn.pressed.connect(func() -> void: return_hub_requested.emit())
	vb.add_child(hub_btn)


func _make_hud_label(font_size: int, col: Color) -> Label:
	var lbl: Label = Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.06, 1.0))
	lbl.add_theme_constant_override("outline_size", 6)
	return lbl


func _make_panel_style(border_col: Color, pad: float = 10.0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.026, 0.046, 0.064, 0.92)
	sb.border_width_top = 2
	sb.border_width_bottom = 1
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_color = border_col
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.7
	sb.content_margin_bottom = pad * 0.7
	return sb


func _make_action_button(txt: String, accent: bool) -> Button:
	var btn: Button = Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(0.0, 40.0)
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = Color(0.10, 0.28, 0.35, 0.94) if accent else Color(0.055, 0.095, 0.135, 0.94)
	normal.border_width_top = 1; normal.border_width_bottom = 1; normal.border_width_left = 1; normal.border_width_right = 1
	normal.border_color = Color(0.35, 0.90, 0.98, 0.92) if accent else Color(0.24, 0.48, 0.56, 0.75)
	normal.content_margin_left = 12.0; normal.content_margin_right = 12.0
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(0.16, 0.42, 0.50, 0.98)
	hover.border_color = Color(0.55, 0.96, 1.0, 1.0)
	var dis: StyleBoxFlat = normal.duplicate()
	dis.bg_color = Color(0.04, 0.06, 0.08, 0.72)
	dis.border_color = Color(0.18, 0.22, 0.26, 0.45)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("disabled", dis)
	btn.add_theme_font_size_override("font_size", 15)
	return btn


func set_wave_status(wave_num: int, remaining: int, intermission_sec: float = -1.0) -> void:
	if intermission_sec >= 0.0:
		_wave_label.text = "第 %d 波已清空  ·  %.0fs 后开始第 %d 波 ([N] 跳过)" % [wave_num, ceilf(intermission_sec), wave_num + 1]
	else:
		_wave_label.text = "第 %d 波  ·  剩余敌人 %d" % [wave_num, remaining]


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
	_hp_bar.max_value = maxf(max_hp, 1.0)
	_hp_bar.value = clampf(current_hp, 0.0, max_hp)
	_hp_text.text = "磁力护盾  %d / %d" % [int(ceilf(current_hp)), int(round(max_hp))]
	var fill: StyleBoxFlat = _hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fill != null:
		var ratio: float = current_hp / maxf(max_hp, 1.0)
		if ratio > 0.5:
			fill.bg_color = Color(0.24, 0.88, 1.0, 0.95)
		elif ratio > 0.25:
			fill.bg_color = Color(1.0, 0.72, 0.22, 0.95)
		else:
			fill.bg_color = Color(1.0, 0.28, 0.20, 0.95)


func set_inventory(inv: Dictionary, upgrades: Dictionary) -> void:
	_cached_inventory = inv.duplicate()
	_cached_upgrades = upgrades.duplicate()
	if not _slot_labels.is_empty():
		_slot_labels[0].text = "[1] 磁力枪\n常驻塑形"
	var keys: Array[String] = ["pylon", "bomb", "canister", "shield"]
	var names: Array[String] = ["[2] 便携电塔", "[3] 磁暴炸弹", "[4] 磁砂罐", "[5] 护盾修复"]
	for i: int in range(4):
		var cnt: int = int(inv.get(keys[i], 0))
		var idx: int = i + 1
		if idx < _slot_labels.size():
			_slot_labels[idx].text = "%s\n×%d" % [names[i], cnt]
	_apply_slot_styles()
	_refresh_shop_buttons()


func set_selected_slot(slot: int) -> void:
	_selected_slot = clampi(slot, 1, 5)
	_apply_slot_styles()


func _apply_slot_styles() -> void:
	var keys: Array[String] = ["", "pylon", "bomb", "canister", "shield"]
	for i: int in range(_slot_panels.size()):
		var is_sel: bool = (_selected_slot == i + 1)
		var st: StyleBoxFlat = _slot_panels[i].get_theme_stylebox("panel") as StyleBoxFlat
		if st != null:
			st.bg_color = Color(0.08, 0.22, 0.28, 0.96) if is_sel else Color(0.026, 0.046, 0.064, 0.88)
			st.border_color = Color(0.38, 0.96, 1.0, 1.0) if is_sel else Color(0.26, 0.56, 0.64, 0.65)
			st.border_width_top = 3 if is_sel else 1
			st.border_width_bottom = 2 if is_sel else 1
			st.border_width_left = 2 if is_sel else 1
			st.border_width_right = 2 if is_sel else 1
		if i < _slot_labels.size():
			var has_item: bool = true if i == 0 else int(_cached_inventory.get(keys[i], 0)) > 0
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
	_prompt_label.text = prompt
	_prompt_label.visible = not prompt.is_empty()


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


func clear_kill_feed() -> void:
	_kill_feed_lines.clear()
	_kill_feed_label.text = ""


func set_shop_visible(visible_flag: bool) -> void:
	_shop_dim.visible = visible_flag
	if visible_flag:
		_refresh_shop_buttons()


func show_end_screen(victory: bool, wave_reached: int, score_val: int, kills: int, crystals_earned: int) -> void:
	_end_dim.visible = true
	_end_endless_btn.visible = victory
	if victory:
		_end_title.text = "竞技场清场胜利!"
		_end_title.add_theme_color_override("font_color", Color(0.32, 0.96, 1.0))
	else:
		_end_title.text = "磁力护盾碎裂"
		_end_title.add_theme_color_override("font_color", Color(1.0, 0.32, 0.24))
	_end_stats.text = "到达波次：第 %d 波\n总分：%d   ·   地形/综合击杀：%d\n累计获取结晶：◆ %d" % [wave_reached, score_val, kills, crystals_earned]


func hide_end_screen() -> void:
	_end_dim.visible = false


func _refresh_shop_buttons() -> void:
	for item: Dictionary in SHOP_EQUIP_CATALOG:
		var btn: Button = _shop_buttons.get(item["id"]) as Button
		if btn == null:
			continue
		var cost: int = int(item["cost"])
		btn.text = "%s   [◆ %d]\n%s" % [item["name"], cost, item["desc"]]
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
