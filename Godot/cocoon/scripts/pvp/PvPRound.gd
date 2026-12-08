extends RefCounted

const Presets = preload("res://scripts/pvp/PvPMapPresets.gd")
const Fighter = preload("res://scripts/pvp/PvPPlayer.gd")

enum Phase { WAITING, COUNTDOWN, LIVE, INTERMISSION, FINISHED }

const NO_RESULT := -2
const DRAW := -1
const CORE_WINDOW := 20.0
const HOLD_SECONDS := 5.0

var preset: Presets
var phase := Phase.WAITING
var epoch := 0
var score := Vector2i.ZERO
var seconds := 0.0
var core_team := -1
var core_hold := 0.0
var winner := NO_RESULT
var reason := ""


func start_round() -> void:
	epoch += 1
	phase = Phase.COUNTDOWN
	seconds = 3.0
	core_team = -1
	core_hold = 0.0
	winner = NO_RESULT
	reason = ""


func start_live() -> void:
	phase = Phase.LIVE
	seconds = preset.round_seconds


func core_active() -> bool:
	return phase == Phase.LIVE and seconds <= CORE_WINDOW


func step_live(delta: float, fighters: Array[Fighter]) -> void:
	seconds = maxf(0.0, seconds - delta)
	var health := Vector2i.ZERO
	var occupancy := 0
	for fighter in fighters:
		if fighter.health <= 0:
			continue
		health[fighter.team] += fighter.health
		var at := fighter.global_position
		if fighter.connected and absf(at.y) < 2.0 and Vector2(at.x, at.z).length() <= Presets.CORE_RADIUS:
			occupancy |= 1 << fighter.team
	if health.x == 0 or health.y == 0:
		resolve(_leader(health), "全员淘汰")
		return
	if core_active():
		var team := 0 if occupancy == 1 else (1 if occupancy == 2 else -1)
		if team != core_team:
			core_hold = 0.0
		core_team = team
		if core_team >= 0:
			core_hold += delta
			if core_hold + 0.0001 >= HOLD_SECONDS:
				resolve(core_team, "占领核心")
				return
	if seconds <= 0.0:
		resolve(_leader(health), "时间到 · 按全队剩余生命判定")


func resolve(result: int, why: String) -> void:
	winner = result
	reason = why
	if result >= 0:
		score[result] += 1
	phase = Phase.FINISHED if maxi(score.x, score.y) >= preset.wins_needed else Phase.INTERMISSION
	seconds = 0.0 if phase == Phase.FINISHED else 3.5


func forfeit(team: int) -> void:
	winner = team
	reason = "对方队伍重连超时"
	score[team] = preset.wins_needed
	seconds = 0.0
	phase = Phase.FINISHED


func state() -> Array:
	return [phase, epoch, score, seconds, core_team, core_hold, winner, reason]


func apply_state(row: Array) -> void:
	phase = row[0]
	epoch = row[1]
	score = row[2]
	seconds = row[3]
	core_team = row[4]
	core_hold = row[5]
	winner = row[6]
	reason = row[7]


func _leader(health: Vector2i) -> int:
	return DRAW if health.x == health.y else (0 if health.x > health.y else 1)
