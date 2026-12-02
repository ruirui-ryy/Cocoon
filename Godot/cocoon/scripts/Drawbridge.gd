extends "res://scripts/TutorialStage.gd"

var bank_point := Vector3.ZERO
var bank_height := 0.0


func _ready() -> void:
	super()
	hud.set_objective("把橙色标柱之间的砂堆高，借砂坡跳上检修台，接通船坞电源。")
	hud.set_help("R 重置船坞     ·     Enter 返回自由探索     ·     Esc 释放鼠标")


func _physics_process(delta: float) -> void:
	super(delta)
	if _scheduled:
		return
	var pos := player.global_position
	match _step:
		0:
			if player.is_on_floor() and absf(pos.y - 3.8) < 0.2 and absf(pos.x) < 4.6 and pos.z < -0.15 and pos.z > -5.5:
				_find_bank()
				if bank_height >= 1.5:
					_step = 1
					sound.play_circuit(true)
					$DeckSign.text = "电源已接通"
					$BankLight.position = bank_point + Vector3.UP * (bank_height + 0.25)
					$BankLight.visible = true
					hud.set_objective("回头看白灯。对刚才的砂坡按住右键，让它塌下来，打开下层船道。")
				else:
					hud.set_objective("检修台需要砂坡支撑。在台前两根橙色标柱之间抬起铁砂。")
		1:
			var height := sand.get_height_at_world_pos(bank_point)
			$BankLight.position.y = height + 0.25
			if not sand.is_magnetized_at_world_pos(bank_point) and height < bank_height - 0.4:
				_step = 2
				sound.play_circuit(true)
				$BankLight.visible = false
				$Shutter.visible = false
				$Shutter.set_deferred("use_collision", false)
				$Hatch.visible = false
				$Hatch.set_deferred("use_collision", false)
				$DoorSign.text = "船道已开"
				hud.set_objective("橙色舱盖已开。从检修台后半段的缺口落入下层船道，走到青色灯带。")
		2:
			if absf(pos.x) < 4.2 and pos.z < -4.3 and pos.z > -5.8 and pos.y < 1.2 and player.is_on_floor():
				_finish()


func _find_bank() -> void:
	bank_height = 0.0
	for x in range(-4, 5):
		for z in range(1, 8):
			var point := Vector3(x * 0.5, 0, z * 0.5)
			var height := sand.get_height_at_world_pos(point)
			if height > bank_height and sand.is_magnetized_at_world_pos(point):
				bank_height = height
				bank_point = point
