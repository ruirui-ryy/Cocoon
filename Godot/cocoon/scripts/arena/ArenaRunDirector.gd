extends RefCounted

enum { ACTIVE, VICTORY, DEFEAT }

const BOSS_SPAWN_TIME := 90.0
const BOSS_BUG_CAP := 14
const MAX_SHIELD := 100.0
const MAX_INTEGRITY := 3
const HIT_INVULN_TIME := 0.45
const OVERLOAD_INVULN_TIME := 1.2
const OVERLOAD_SHIELD_RESTORE := 45.0
const CHAIN_WINDOW := 3.2
const PHASES := [
	{"name": "铁砂热身", "rate_mult": 0.85, "cap_ratio": 0.50, "ratios": [0.70, 0.15, 0.15], "elite_burst": []},
	{"name": "虫潮铺场", "rate_mult": 1.15, "cap_ratio": 0.80, "ratios": [0.55, 0.25, 0.20], "elite_burst": [1, 1, 2]},
	{"name": "巨像降临 · BOSS 决战", "rate_mult": 0.65, "cap_ratio": 1.0, "ratios": [0.55, 0.35, 0.10], "elite_burst": []},
]
const PHYSICS_KILL_TAGS := [
	"动能撞击", "动能反冲", "钢墙处决", "撞磁引爆", "撞击磁墙", "撞墙处决",
	"坠落", "碎磁", "弹片", "折射", "斥力", "电磁",
]

var enabled: bool = true
var state: int = ACTIVE
var elapsed := 0.0
var phase_index := 0
var portal_boss := false
var max_shield := MAX_SHIELD
var shield := MAX_SHIELD
var integrity := MAX_INTEGRITY
var invuln_timer := 0.0
var total_kills := 0
var physics_kills := 0
var chain_count := 0
var max_chain := 0
var chain_timer := 0.0
var peak_speed := 0.0
var overload_count := 0
var boss_spawned := false
var boss_defeated := false
var _boss_requested := false


func reset() -> void:
	state = ACTIVE
	elapsed = 0.0
	phase_index = 0
	shield = max_shield
	integrity = MAX_INTEGRITY
	invuln_timer = 0.0
	total_kills = 0
	physics_kills = 0
	chain_count = 0
	max_chain = 0
	chain_timer = 0.0
	peak_speed = 0.0
	overload_count = 0
	boss_spawned = false
	boss_defeated = false
	_boss_requested = false


func step(delta: float, player_speed: float) -> Dictionary:
	var tick := {"phase_changed": false, "spawn_boss": false, "elite_burst": []}
	if not enabled or state != ACTIVE:
		return tick
	elapsed += delta
	invuln_timer = maxf(0.0, invuln_timer - delta)
	chain_timer = maxf(0.0, chain_timer - delta)
	if chain_timer == 0.0:
		chain_count = 0
	peak_speed = maxf(peak_speed, player_speed)
	if player_speed >= 26.0:
		shield = minf(max_shield, shield + 4.5 * delta)
	if not boss_spawned and (_boss_requested or (not portal_boss and elapsed >= BOSS_SPAWN_TIME)):
		boss_spawned = true
		_boss_requested = false
		tick.spawn_boss = true
	var next_phase := 2 if boss_spawned else int(elapsed >= 45.0)
	if next_phase != phase_index:
		phase_index = next_phase
		tick.phase_changed = true
		tick.elite_burst = get_phase().elite_burst
	return tick


func trigger_boss_now() -> void:
	if enabled and state == ACTIVE and not boss_spawned:
		_boss_requested = true


func register_boss_defeated() -> bool:
	if not boss_spawned or state != ACTIVE:
		return false
	boss_defeated = true
	if not portal_boss:
		state = VICTORY
	return true


static func is_physics_kill_tag(kill_tag: String) -> bool:
	for tag: String in PHYSICS_KILL_TAGS:
		if kill_tag.contains(tag):
			return true
	return false


func register_kill(kill_tag: String) -> Dictionary:
	total_kills += 1
	var is_physics := is_physics_kill_tag(kill_tag)
	var shield_gain := 12.0 if is_physics else 3.0
	if is_physics:
		physics_kills += 1
		chain_count += 1
		max_chain = maxi(max_chain, chain_count)
		chain_timer = CHAIN_WINDOW
	shield = minf(max_shield, shield + shield_gain)
	return {"is_physics": is_physics, "chain": chain_count, "shield_gain": shield_gain}


func register_hardened_bounce() -> float:
	shield = minf(max_shield, shield + 5.0)
	return 5.0


func apply_hit(damage: float) -> Dictionary:
	if not enabled or state != ACTIVE or invuln_timer > 0.0:
		return {"applied": false, "overloaded": false, "defeated": false}
	shield -= maxf(damage, 12.0)
	if shield > 0.0:
		invuln_timer = HIT_INVULN_TIME
		return {"applied": true, "overloaded": false, "defeated": false}
	overload_count += 1
	integrity -= 1
	chain_count = 0
	chain_timer = 0.0
	if integrity <= 0:
		shield = 0.0
		state = DEFEAT
		return {"applied": true, "overloaded": true, "defeated": true}
	shield = OVERLOAD_SHIELD_RESTORE
	invuln_timer = OVERLOAD_INVULN_TIME
	return {"applied": true, "overloaded": true, "defeated": false}


func get_remaining_time() -> float:
	return maxf(0.0, BOSS_SPAWN_TIME - elapsed)


func get_phase() -> Dictionary:
	return PHASES[phase_index]


func get_effective_spawn_rate_mult() -> float:
	return get_phase().rate_mult


func get_effective_max_bugs(base_cap: int) -> int:
	return mini(base_cap, BOSS_BUG_CAP) if boss_spawned else roundi(base_cap * get_phase().cap_ratio)


func get_archetype_ratios() -> Array:
	return get_phase().ratios


func get_summary() -> Dictionary:
	return {
		"elapsed": elapsed,
		"boss_defeated": boss_defeated,
		"total_kills": total_kills,
		"physics_kills": physics_kills,
		"physics_ratio": float(physics_kills) / maxi(1, total_kills),
		"max_chain": max_chain,
		"peak_speed": peak_speed,
		"overload_count": overload_count,
	}
