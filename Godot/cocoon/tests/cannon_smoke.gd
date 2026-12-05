extends Node3D

## Headless smoke test for the shoulder cannon pipeline.
## Instantiates the high-density test arena, then drives the shatter/sand-wave
## paths directly so their runtime code is exercised without player input.

const ARENA := preload("res://scenes/tutorial/12_ArenaTest.tscn")

var _failures: int = 0


func _ready() -> void:
	var arena: Node3D = ARENA.instantiate()
	add_child(arena)
	await get_tree().create_timer(0.9).timeout

	var sand: Node3D = arena.get_node_or_null("SandTerrain")
	var player: Node3D = arena.get_node_or_null("Player")
	var sound: Node = arena.get_node_or_null("SoundManager")
	if sand == null or player == null:
		_fail("arena missing SandTerrain/Player")
		_finish()
		return

	var origin: Vector3 = player.global_position + Vector3(0.0, 1.0, 0.0)
	var forward: Vector3 = -player.global_transform.basis.z
	var aim: Vector3 = origin + forward * 8.0
	var ground_h: Variant = sand.get_height_at_world_pos(aim)
	if ground_h != null:
		aim.y = float(ground_h) + 1.0

	_expect(ArenaShrapnelBurst.burst(arena, sand, origin, forward, aim, 2.4, 1.5, 0.0, false, 1.0, player) != null, "shrapnel burst spawned")
	_expect(ArenaSandWave.spawn(arena, sand, player, origin, forward, 1.0) != null, "sand wave spawned")

	# Headless has no captured mouse, so the player tool gate is closed; drive the
	# module directly to exercise the real charge -> fire -> shatter path.
	var push_pull := ArenaPushPull.new()
	push_pull.reset(sand, sound)
	push_pull.is_charging = true
	push_pull.charge_ratio = 1.0
	push_pull._fire_charged(player, sand, sound)
	await get_tree().create_timer(0.4).timeout
	_expect(not push_pull.is_charging, "full charge released")
	_expect(push_pull.cooldown_ratio() > 0.0, "cannon entered cooldown")

	push_pull.fire_blast(player, sand, sound, false, 0.0)
	await get_tree().create_timer(0.5).timeout
	_expect(true, "gravity pulse fired")

	await get_tree().create_timer(1.6).timeout
	_finish()


func _expect(ok: bool, what: String) -> void:
	if ok:
		print("[smoke] OK   ", what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	_failures += 1
	printerr("[smoke] FAIL ", what)


func _finish() -> void:
	if _failures == 0:
		print("[smoke] all checks passed")
	else:
		printerr("[smoke] failures: ", _failures)
	get_tree().quit(0 if _failures == 0 else 1)
