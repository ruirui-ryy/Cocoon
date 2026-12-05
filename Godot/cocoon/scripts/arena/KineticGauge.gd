class_name KineticGauge
extends Control

## Bottom-centre combat readout: the momentum-compensation meter (which shortens
## the shoulder cannon charge time) plus the charge bar with the sand-wave
## threshold notch. Drawn directly so it can animate the gradient cheaply.

const CYAN := Color(0.30, 0.88, 1.0)
const AMBER := Color(1.0, 0.68, 0.28)
const GOLD := Color(1.0, 0.86, 0.42)
const TRACK := Color(0.035, 0.05, 0.07)
const FRAME := Color(0.34, 0.78, 0.86, 0.35)
const BURST_ZONE := 0.62

var kinetic := 0.0
var charge := 0.0
var charging := false
var wave_ready := false
var cooldown := 0.0
var charge_time := 1.0


func _wave_threshold() -> float:
	return clampf(ArenaPhysicsConfig.sand_wave_charge_threshold, 0.05, 1.0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(560.0, 64.0)


func _process(_delta: float) -> void:
	if charging or charge > 0.001 or cooldown > 0.001 or kinetic > 0.001:
		queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(-8.0, -6.0, w + 16.0, 62.0), Color(0.0, 0.0, 0.0, 0.34))
	draw_rect(Rect2(-8.0, -6.0, w + 16.0, 62.0), FRAME, false, 1.0)

	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
	var charge_active: bool = charging or charge > 0.001

	# Charge bar.
	draw_rect(Rect2(0.0, 14.0, w, 9.0), TRACK)
	if charge_active:
		var fill_color: Color = CYAN.lerp(AMBER, clampf(charge / _wave_threshold(), 0.0, 1.0))
		if wave_ready:
			fill_color = GOLD.lerp(Color(1.0, 0.96, 0.82), pulse)
		draw_rect(Rect2(0.0, 14.0, w * charge, 9.0), fill_color)
		draw_rect(Rect2(0.0, 14.0, w * charge, 2.0), Color(1.0, 1.0, 1.0, 0.55))
	for i: int in range(1, 20):
		var x: float = w * float(i) / 20.0
		draw_line(Vector2(x, 14.0), Vector2(x, 23.0), Color(0.0, 0.0, 0.0, 0.38), 1.0)
	var notch_x: float = w * _wave_threshold()
	draw_line(Vector2(notch_x, 11.0), Vector2(notch_x, 26.0), GOLD, 2.0)
	draw_line(Vector2(0.0, 14.0), Vector2(w, 14.0), Color(1.0, 1.0, 1.0, 0.10), 1.0)

	draw_string(font, Vector2(0.0, 11.0), "动能炮", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color(0.62, 0.80, 0.86))
	var status: String
	if cooldown > 0.001 and not charging:
		status = "冷却 %.2fs" % (cooldown * ArenaPhysicsConfig.cannon_cooldown)
	elif charging and wave_ready:
		status = "沙浪就绪 %d%% · 松手释放" % int(round(charge * 100.0))
	elif charging:
		status = "蓄力 %d%% · %.2fs" % [int(round(charge * 100.0)), charge_time * (1.0 - charge)]
	else:
		status = "Q 按住蓄力"
	var status_color: Color = GOLD if wave_ready else Color(0.62, 0.80, 0.86)
	draw_string(font, Vector2(0.0, 11.0), status, HORIZONTAL_ALIGNMENT_RIGHT, w, 12, status_color)

	# Kinetic compensation meter.
	var kin_rect := Rect2(0.0, 40.0, w, 11.0)
	draw_rect(kin_rect, TRACK)
	var slices: int = 48
	var fill_w: float = w * kinetic
	for i: int in range(slices):
		var t0: float = float(i) / float(slices)
		var x0: float = w * t0
		if x0 >= fill_w:
			break
		var x1: float = minf(w * float(i + 1) / float(slices), fill_w)
		var c: Color = CYAN.lerp(AMBER, pow(t0, 0.85))
		if kinetic > 0.85:
			c = c.lerp(GOLD, (kinetic - 0.85) / 0.15 * 0.5)
		draw_rect(Rect2(x0, 40.0, maxf(x1 - x0, 0.6), 11.0), c)
	for i: int in range(1, 10):
		var x: float = w * float(i) / 10.0
		draw_line(Vector2(x, 40.0), Vector2(x, 51.0), Color(0.0, 0.0, 0.0, 0.34), 1.0)
	draw_rect(kin_rect, Color(1.0, 1.0, 1.0, 0.12), false, 1.0)
	draw_string(font, Vector2(0.0, 38.0), "动能代偿 %d%%" % int(round(kinetic * 100.0)), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, Color(0.62, 0.80, 0.86))
	var burst_hint: String = "瞬发区" if kinetic >= BURST_ZONE else "滑铲蓄速"
	draw_string(font, Vector2(0.0, 38.0), burst_hint, HORIZONTAL_ALIGNMENT_RIGHT, w, 12, Color(0.45, 0.62, 0.68))
	draw_string(font, Vector2(0.0, 60.0), "Q 松手发射 · 满蓄沙浪 · E 引力拉回", HORIZONTAL_ALIGNMENT_CENTER, w, 11, Color(0.40, 0.56, 0.62))
