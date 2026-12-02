extends "res://scripts/TutorialStage.gd"

const FIRST_PILE := Vector3(0, 0, 4)
const SECOND_PILE := Vector3(0, 0, -7)
const FULL := 0.19
var settle_time := 0.0


func _ready() -> void:
	super()
	sand.apply_brush_raise(FIRST_PILE, 2.7, 0.78)
	hud.set_objective("对准磁化砂堆按右键，让散落的铁砂漫过金色刻度。")
	hud.set_help("R 重新开始     ·     Enter 返回自由探索     ·     Esc 释放鼠标")


func _physics_process(delta: float) -> void:
	super(delta)
	if _scheduled:
		return
	if _step == 0:
		var depth := _loose_depth($FirstGauge)
		_read_gauge($FirstGauge, depth, "进砂")
		if depth >= FULL:
			_step = 1
			sound.play_circuit(true)
			sand.apply_brush_raise(SECOND_PILE, 2.7, 0.78)
			hud.set_objective("第二座砂仓有两个槽。金槽要装满，蓝槽要保持空置。试试缩小笔刷，只松开朝向金槽的一侧。")
	elif _step == 1:
		var gold := _loose_depth($GoldGauge)
		var spill := _loose_depth($BlueGauge)
		_read_gauge($GoldGauge, gold, "金槽")
		_read_gauge($BlueGauge, spill, "溢流")
		if spill >= FULL:
			sand.reset_terrain()
			sand.apply_brush_raise(SECOND_PILE, 2.7, 0.78)
			settle_time = 0.0
			hud.set_objective("蓝槽溢流，第二仓已重新装砂。绕到金槽一侧，用小笔刷对准砂堆外沿消磁。")
		elif gold >= FULL:
			settle_time += delta
			if settle_time >= 1.0:
				_step = 2
				sound.play_circuit(true)
				$ExitSign.visible = true
				hud.set_objective("铸模已装满。穿过尽头的金色出口，返回自由探索。")
		else:
			settle_time = 0.0
	elif player.position.z < -12.5 and player.is_on_floor():
		_finish()


func _loose_depth(gauge: Node3D) -> float:
	var point := gauge.global_position
	if sand.is_magnetized_at_world_pos(point):
		return 0.0
	return sand.get_height_at_world_pos(point)


func _read_gauge(gauge: Node3D, depth: float, title: String) -> void:
	var percent := clampi(roundi(depth / FULL * 100.0), 0, 100)
	var sign_label: Label3D = gauge.get_node("Sign")
	sign_label.text = "%s  %d%%" % [title, percent]
