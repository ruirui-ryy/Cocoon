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
