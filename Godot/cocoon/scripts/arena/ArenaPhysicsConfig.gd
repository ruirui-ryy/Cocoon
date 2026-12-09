class_name ArenaPhysicsConfig
extends RefCounted

static var hardening_range: float = 52.0
static var hardening_cooldown: float = 0.3
static var mag_gun_range: float = 54.0
static var mag_gun_pull_accel: float = 56.0
static var mag_gun_max_speed: float = 36.0
static var mag_gun_detach_distance: float = 3.2
static var mag_gun_steer_accel: float = 14.0
static var mag_gun_mode: int = 1
static var mag_gun_capped_speed: float = 22.0
static var mag_gun_swing_reel_accel: float = 10.0
static var mag_orb_speed: float = 46.0
static var mag_orb_duration: float = 5.0
static var mag_orb_cooldown: float = 3.5
static var mag_grapple_cooldown: float = 4.5
static var mag_grapple_slingshot_accel: float = 28.0

static var shrapnel_max_bounces: int = 2
static var mag_field_radius: float = 18.0
static var mag_field_pull_force: float = 520.0
static var impact_damage_mult: float = 1.0

static var push_blast_impulse: float = 720.0
static var blast_range: float = 48.0
static var blast_cone_angle_deg: float = 26.0

static var kinetic_min_speed: float = 8.0
static var kinetic_max_speed: float = 22.0
static var kinetic_decay_rate: float = 0.55
static var charge_time_max: float = 0.85
static var charge_time_min: float = 0.04
static var shatter_charge_threshold: float = 0.65
static var sand_wave_charge_threshold: float = 0.75
static var cannon_cooldown: float = 0.45
static var cannon_full_charge_impulse_scale: float = 1.55

static var explosion_boost_enabled: bool = true
static var explosion_boost_strength: float = 12.0
static var explosion_boost_radius: float = 8.0
static var explosion_boost_steer_enabled: bool = true
static var explosion_boost_steer_blend: float = 0.28
static var explosion_boost_control_enabled: bool = true
static var explosion_boost_control_duration: float = 0.40
static var explosion_boost_control_mult: float = 2.2

static var shrapnel_muzzle_ignore_dist: float = 1.35
static var shrapnel_origin_min_clearance: float = 0.55
static var shrapnel_homing_enabled: bool = true
static var shrapnel_homing_cone_deg: float = 70.0
static var shrapnel_homing_turn_deg_per_sec: float = 280.0
static var shrapnel_homing_max_angle_deg: float = 120.0
static var shrapnel_homing_range: float = 60.0
static var shrapnel_lock_range: float = 60.0
static var shrapnel_min_pellets: int = 10
static var shrapnel_max_pellets: int = 16
static var shrapnel_persistent_trails: bool = true
static var shrapnel_dark_smoke_layer: bool = true
static var shrapnel_detonation_beam: bool = true
static var shrapnel_trail_fade_time: float = 0.28
static var shrapnel_trail_max_length: float = 8.5
static var shrapnel_speed: float = 46.0
static var shrapnel_spread_deg: float = 4.0
static var shrapnel_pellet_damage: float = 16.0
static var shrapnel_pellet_impulse: float = 165.0
static var shrapnel_pellet_lifetime: float = 1.65
static var shrapnel_charge_speed_bonus: float = 0.25

static var fodder_mass: float = 22.0
static var fodder_mag: float = 1.15
static var fodder_stiffness: float = 0.75
static var fodder_vulnerability: float = 1.15


static func get_mag_gun_mode_name(mode: int = -1) -> String:
	if mode == -1:
		mode = mag_gun_mode
	match mode:
		1: return "探路者磁力钩爪"
		2: return "原版·火箭牵引"
		_: return "方案1·径向限速变轨"


static func reset_defaults() -> void:
	hardening_range = 52.0
	hardening_cooldown = 0.3
	mag_gun_range = 54.0
	mag_gun_pull_accel = 56.0
	mag_gun_max_speed = 36.0
	mag_gun_detach_distance = 3.2
	mag_gun_steer_accel = 14.0
	mag_gun_mode = 1
	mag_gun_capped_speed = 22.0
	mag_gun_swing_reel_accel = 10.0
	mag_orb_speed = 46.0
	mag_orb_duration = 5.0
	mag_orb_cooldown = 3.5
	mag_grapple_cooldown = 4.5
	mag_grapple_slingshot_accel = 28.0

	shrapnel_max_bounces = 2
	mag_field_radius = 18.0
	mag_field_pull_force = 520.0
	impact_damage_mult = 1.0

	push_blast_impulse = 720.0
	blast_range = 48.0
	blast_cone_angle_deg = 26.0

	kinetic_min_speed = 8.0
	kinetic_max_speed = 22.0
	kinetic_decay_rate = 0.55
	charge_time_max = 0.85
	charge_time_min = 0.04
	shatter_charge_threshold = 0.65
	sand_wave_charge_threshold = 0.75
	cannon_cooldown = 0.45
	cannon_full_charge_impulse_scale = 1.55

	explosion_boost_enabled = true
	explosion_boost_strength = 12.0
	explosion_boost_radius = 8.0
	explosion_boost_steer_enabled = true
	explosion_boost_steer_blend = 0.28
	explosion_boost_control_enabled = true
	explosion_boost_control_duration = 0.40
	explosion_boost_control_mult = 2.2

	shrapnel_muzzle_ignore_dist = 1.35
	shrapnel_origin_min_clearance = 0.55
	shrapnel_homing_enabled = true
	shrapnel_homing_cone_deg = 70.0
	shrapnel_homing_turn_deg_per_sec = 280.0
	shrapnel_homing_max_angle_deg = 120.0
	shrapnel_homing_range = 60.0
	shrapnel_lock_range = 60.0
	shrapnel_min_pellets = 10
	shrapnel_max_pellets = 16
	shrapnel_persistent_trails = true
	shrapnel_dark_smoke_layer = true
	shrapnel_detonation_beam = true
	shrapnel_trail_fade_time = 0.28
	shrapnel_trail_max_length = 8.5
	shrapnel_speed = 46.0
	shrapnel_spread_deg = 4.0
	shrapnel_pellet_damage = 16.0
	shrapnel_pellet_impulse = 165.0
	shrapnel_pellet_lifetime = 1.65
	shrapnel_charge_speed_bonus = 0.25

	fodder_mass = 22.0
	fodder_mag = 1.15
	fodder_stiffness = 0.75
	fodder_vulnerability = 1.15
