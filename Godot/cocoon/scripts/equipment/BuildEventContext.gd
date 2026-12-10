extends RefCounted

var player: Node
var sand: Node
var sound: Node
var pos := Vector3.ZERO
var normal := Vector3.UP
var closest_surface_pos := Vector3.INF
var closest_surface_dist := INF
var velocity := Vector3.ZERO
var speed_tier := ""
var magnet_body: Node
var magnet_state := 0
var prev_magnet_state := 0
var enemy: Node
var charge := 0.0
var result: Dictionary = {}
var chain_depth := 0
var visited_ids: Dictionary = {}
var set_magnet_state_cb: Callable
var apply_impulse_cb: Callable
var spawn_shrapnel_cb: Callable
var modify_cooldown_cb: Callable
