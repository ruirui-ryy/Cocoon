class_name ArenaPhysicsConfig
extends RefCounted

# Shotgun Push / Pull & Wall Launch
static var blast_cooldown: float = 0.60
static var push_blast_impulse: float = 720.0
static var pull_blast_impulse: float = 680.0
static var blast_range: float = 16.5
static var blast_cone_angle_deg: float = 26.0
static var wall_launch_speed: float = 26.0
static var wall_launch_assist_deg: float = 22.0
static var max_range: float = 22.0
static var chunk_peel_radius: float = 2.4

# Left Shoulder Kinetic Cannon & Momentum Compensation
static var kinetic_min_speed: float = 6.8
static var kinetic_max_speed: float = 16.0
static var kinetic_decay_rate: float = 0.55
static var charge_time_max: float = 1.00
static var charge_time_min: float = 0.15
static var sand_wave_charge_threshold: float = 0.75
static var cannon_cooldown: float = 0.75
static var cannon_full_charge_impulse_scale: float = 1.55

# Shrapnel Burst (kinetic shotgun)
static var shrapnel_muzzle_ignore_dist: float = 1.35
static var shrapnel_origin_min_clearance: float = 0.55
static var shrapnel_homing_enabled: bool = true
static var shrapnel_homing_cone_deg: float = 20.0
static var shrapnel_homing_turn_deg_per_sec: float = 135.0
static var shrapnel_homing_max_angle_deg: float = 24.0
static var shrapnel_homing_range: float = 22.0
static var shrapnel_min_pellets: int = 7
static var shrapnel_max_pellets: int = 14
static var shrapnel_persistent_trails: bool = true
static var shrapnel_dark_smoke_layer: bool = true
static var shrapnel_detonation_beam: bool = true
static var shrapnel_trail_fade_time: float = 0.26
static var shrapnel_trail_max_length: float = 7.5
static var shrapnel_speed: float = 36.0
static var shrapnel_spread_deg: float = 11.5
static var shrapnel_pellet_damage: float = 14.0
static var shrapnel_pellet_impulse: float = 165.0
static var shrapnel_pellet_lifetime: float = 1.15
static var shrapnel_assist_cone_deg: float = 18.0
static var shrapnel_assist_ratio: float = 0.45
static var shrapnel_charge_speed_bonus: float = 0.25

# Sand Wave
static var sand_wave_speed: float = 16.0
static var sand_wave_distance: float = 14.5
static var sand_wave_half_width: float = 3.2
static var sand_wave_height: float = 1.15
static var sand_wave_damage: float = 48.0
static var sand_wave_impulse: float = 1150.0
static var sand_wave_duration: float = 0.95

# Unified Collision Damage
static var damage_k: float = 0.014
static var min_impact_speed: float = 4.5
static var ground_min_impact_speed: float = 6.5
static var armor_break_energy: float = 5600.0
static var armor_damage_mult: float = 0.55
static var restitution: float = 0.35
static var pair_cooldown: float = 0.22
static var static_cooldown: float = 0.28

# Masses (kg)
static var fodder_mass: float = 22.0
static var jackal_mass: float = 70.0
static var roller_mass: float = 140.0
static var drone_mass: float = 45.0
static var chunk_min_mass: float = 20.0
static var chunk_max_mass: float = 68.0

# Magnetic Response Multipliers
static var fodder_mag: float = 1.15
static var jackal_mag: float = 1.00
static var roller_mag: float = 0.90
static var drone_mag: float = 1.15
static var chunk_mag: float = 2.10

# Material Stiffness
static var wall_stiffness: float = 1.30
static var mag_sand_stiffness: float = 1.25
static var loose_sand_stiffness: float = 0.55
static var fodder_stiffness: float = 0.75
static var jackal_stiffness: float = 1.15
static var jackal_unarmored_stiffness: float = 0.90
static var roller_stiffness: float = 1.45
static var drone_stiffness: float = 0.85
static var chunk_stiffness: float = 1.35

static var fodder_vulnerability: float = 1.15
static var drone_vulnerability: float = 1.05
static var jackal_vulnerability: float = 0.90
static var roller_vulnerability: float = 0.50

# Gravity Leveling defaults
static var leveling_enabled: bool = true
static var leveling_flow_speed: float = 0.11
static var leveling_slope_threshold_deg: float = 0.15
static var leveling_tick_interval: float = 0.10
static var leveling_collision_threshold: float = 0.04


static func reset_defaults() -> void:
	blast_cooldown = 0.60
	push_blast_impulse = 720.0
	pull_blast_impulse = 680.0
	blast_range = 16.5
	blast_cone_angle_deg = 26.0
	wall_launch_speed = 26.0
	wall_launch_assist_deg = 22.0
	max_range = 22.0
	chunk_peel_radius = 2.4

	kinetic_min_speed = 6.8
	kinetic_max_speed = 16.0
	kinetic_decay_rate = 0.55
	charge_time_max = 1.00
	charge_time_min = 0.15
	sand_wave_charge_threshold = 0.75
	cannon_cooldown = 0.75
	cannon_full_charge_impulse_scale = 1.55

	shrapnel_muzzle_ignore_dist = 1.35
	shrapnel_origin_min_clearance = 0.55
	shrapnel_homing_enabled = true
	shrapnel_homing_cone_deg = 20.0
	shrapnel_homing_turn_deg_per_sec = 135.0
	shrapnel_homing_max_angle_deg = 24.0
	shrapnel_homing_range = 22.0
	shrapnel_min_pellets = 7
	shrapnel_max_pellets = 14
	shrapnel_persistent_trails = true
	shrapnel_dark_smoke_layer = true
	shrapnel_detonation_beam = true
	shrapnel_trail_fade_time = 0.26
	shrapnel_trail_max_length = 7.5
	shrapnel_speed = 36.0
	shrapnel_spread_deg = 11.5
	shrapnel_pellet_damage = 14.0
	shrapnel_pellet_impulse = 165.0
	shrapnel_pellet_lifetime = 1.15
	shrapnel_assist_cone_deg = 18.0
	shrapnel_assist_ratio = 0.45
	shrapnel_charge_speed_bonus = 0.25

	sand_wave_speed = 16.0
	sand_wave_distance = 14.5
	sand_wave_half_width = 3.2
	sand_wave_height = 1.15
	sand_wave_damage = 48.0
	sand_wave_impulse = 1150.0
	sand_wave_duration = 0.95

	damage_k = 0.014
	min_impact_speed = 4.5
	ground_min_impact_speed = 6.5
	armor_break_energy = 5600.0
	armor_damage_mult = 0.55
	restitution = 0.35
	pair_cooldown = 0.22
	static_cooldown = 0.28

	fodder_mass = 22.0
	jackal_mass = 70.0
	roller_mass = 140.0
	drone_mass = 45.0
	chunk_min_mass = 20.0
	chunk_max_mass = 68.0

	fodder_mag = 1.15
	jackal_mag = 1.00
	roller_mag = 0.90
	drone_mag = 1.15
	chunk_mag = 2.10

	wall_stiffness = 1.30
	mag_sand_stiffness = 1.25
	loose_sand_stiffness = 0.55
	fodder_stiffness = 0.75
	jackal_stiffness = 1.15
	jackal_unarmored_stiffness = 0.90
	roller_stiffness = 1.45
	drone_stiffness = 0.85
	chunk_stiffness = 1.35

	fodder_vulnerability = 1.15
	drone_vulnerability = 1.05
	jackal_vulnerability = 0.90
	roller_vulnerability = 0.50

	leveling_enabled = true
	leveling_flow_speed = 0.11
	leveling_slope_threshold_deg = 0.15
	leveling_tick_interval = 0.10
	leveling_collision_threshold = 0.04
