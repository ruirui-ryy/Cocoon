extends RefCounted

const DEFAULTS := {
	"macro_cruise_speed": 29.0,
	"macro_mag_rail_power": 1.0,
	"macro_burst_speed": 36.0,
	"macro_sand_grip": 0.15,
	"enable_gravity_slide": true,
	"enable_natural_launch": true,
	"enable_landing_conversion": true,
	"enable_magnetic_curve": true,
	"enable_wall_parkour": false,
	"enable_banked_turn": false,
	"gravity": 30.0,
	"air_gravity_scale": 0.8,
	"run_speed": 9.5,
	"ground_accel": 42.0,
	"ground_friction": 28.0,
	"overspeed_run_friction": 6.0,
	"slide_friction_loose": 0.15,
	"slide_friction_magnetized": 0.0,
	"slide_air_drag_quad": 0.0045,
	"slide_max_speed_safety": 42.0,
	"slide_min_speed": 1.6,
	"slide_carve_rate": 3.0,
	"slide_carve_scrub": 0.06,
	"slide_entry_boost": 1.4,
	"slide_entry_cooldown": 0.55,
	"normal_smooth_rate": 18.0,
	"jump_velocity": 8.6,
	"landing_redirect_efficiency": 0.35,
	"landing_standing_scrub": 0.35,
	"launch_min_speed": 10.5,
	"launch_curvature_threshold": 0.85,
	"launch_lookahead_time": 0.08,
	"launch_grace_time": 0.12,
	"launch_clearance_margin": 0.04,
	"coyote_time": 0.12,
	"jump_buffer_time": 0.12,
	"air_accel": 12.0,
	"air_drag": 0.12,
	"floor_max_angle_deg": 52.0,
	"mag_curve_max_angle_deg": 80.0,
	"mag_curve_min_speed": 6.0,
	"mag_curve_adhesion": 24.0,
	"mag_curve_gravity_scale": 0.85,
	"mag_curve_camera_roll_deg": 10.0,
	"mag_ramp_uphill_boost": 14.0,
	"mag_ramp_downhill_boost": 11.0,
	"mag_curve_boost": 11.0,
	"mag_boost_soft_cap": 29.0,
}

var enable_gravity_slide: bool = DEFAULTS.enable_gravity_slide
var enable_natural_launch: bool = DEFAULTS.enable_natural_launch
var enable_landing_conversion: bool = DEFAULTS.enable_landing_conversion
var enable_magnetic_curve: bool = DEFAULTS.enable_magnetic_curve
var enable_wall_parkour: bool = DEFAULTS.enable_wall_parkour
var enable_banked_turn: bool = DEFAULTS.enable_banked_turn

var gravity: float = DEFAULTS.gravity
var air_gravity_scale: float = DEFAULTS.air_gravity_scale
var run_speed: float = DEFAULTS.run_speed
var ground_accel: float = DEFAULTS.ground_accel
var ground_friction: float = DEFAULTS.ground_friction
var overspeed_run_friction: float = DEFAULTS.overspeed_run_friction
var slide_friction_loose: float = DEFAULTS.slide_friction_loose
var slide_friction_magnetized: float = DEFAULTS.slide_friction_magnetized
var slide_air_drag_quad: float = DEFAULTS.slide_air_drag_quad
var slide_max_speed_safety: float = DEFAULTS.slide_max_speed_safety
var slide_min_speed: float = DEFAULTS.slide_min_speed
var slide_carve_rate: float = DEFAULTS.slide_carve_rate
var slide_carve_scrub: float = DEFAULTS.slide_carve_scrub
var slide_entry_boost: float = DEFAULTS.slide_entry_boost
var slide_entry_cooldown: float = DEFAULTS.slide_entry_cooldown
var normal_smooth_rate: float = DEFAULTS.normal_smooth_rate
var jump_velocity: float = DEFAULTS.jump_velocity
var landing_redirect_efficiency: float = DEFAULTS.landing_redirect_efficiency
var landing_standing_scrub: float = DEFAULTS.landing_standing_scrub
var launch_min_speed: float = DEFAULTS.launch_min_speed
var launch_curvature_threshold: float = DEFAULTS.launch_curvature_threshold
var launch_lookahead_time: float = DEFAULTS.launch_lookahead_time
var launch_grace_time: float = DEFAULTS.launch_grace_time
var launch_clearance_margin: float = DEFAULTS.launch_clearance_margin
var coyote_time: float = DEFAULTS.coyote_time
var jump_buffer_time: float = DEFAULTS.jump_buffer_time
var air_accel: float = DEFAULTS.air_accel
var air_drag: float = DEFAULTS.air_drag
var floor_max_angle_deg: float = DEFAULTS.floor_max_angle_deg

var mag_curve_max_angle_deg: float = DEFAULTS.mag_curve_max_angle_deg
var mag_curve_min_speed: float = DEFAULTS.mag_curve_min_speed
var mag_curve_adhesion: float = DEFAULTS.mag_curve_adhesion
var mag_curve_gravity_scale: float = DEFAULTS.mag_curve_gravity_scale
var mag_curve_camera_roll_deg: float = DEFAULTS.mag_curve_camera_roll_deg
var mag_ramp_uphill_boost: float = DEFAULTS.mag_ramp_uphill_boost
var mag_ramp_downhill_boost: float = DEFAULTS.mag_ramp_downhill_boost
var mag_curve_boost: float = DEFAULTS.mag_curve_boost
var mag_boost_soft_cap: float = DEFAULTS.mag_boost_soft_cap


var macro_cruise_speed: float = DEFAULTS.macro_cruise_speed
var macro_mag_rail_power: float = DEFAULTS.macro_mag_rail_power
var macro_burst_speed: float = DEFAULTS.macro_burst_speed
var macro_sand_grip: float = DEFAULTS.macro_sand_grip


func reset_defaults() -> void:
	for property: String in DEFAULTS:
		set(property, DEFAULTS[property])

func apply_macro_tuning(apply_arena_weapons: bool = true) -> void:
	mag_boost_soft_cap = macro_cruise_speed
	mag_curve_adhesion = clampf(24.0 * pow(macro_cruise_speed / 29.0, 2.0), 10.0, 48.0)
	slide_air_drag_quad = clampf(0.0045 * pow(29.0 / maxf(macro_cruise_speed, 12.0), 2.0), 0.0015, 0.015)
	mag_ramp_uphill_boost = 14.0 * macro_mag_rail_power
	mag_ramp_downhill_boost = 11.0 * macro_mag_rail_power
	mag_curve_boost = 11.0 * macro_mag_rail_power
	slide_max_speed_safety = maxf(macro_burst_speed + 6.0, 42.0)
	slide_friction_loose = macro_sand_grip
	landing_standing_scrub = clampf(macro_sand_grip * 2.2, 0.10, 0.60)
	if apply_arena_weapons:
		ArenaPhysicsConfig.mag_gun_max_speed = macro_burst_speed
		ArenaPhysicsConfig.mag_gun_pull_accel = clampf(56.0 * (macro_burst_speed / 36.0), 24.0, 90.0)
		ArenaPhysicsConfig.explosion_boost_strength = clampf(12.0 * (macro_burst_speed / 36.0), 6.0, 22.0)


func get_speed_tier(speed: float) -> String:
	if speed < 12.0:
		return "T1 基础"
	if speed < macro_cruise_speed:
		return "T2 巡航"
	if speed < macro_burst_speed:
		return "T3 爆发"
	return "T4 上限"
