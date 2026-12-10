extends RefCounted

const HOOK_ON_SCULPT := &"on_sculpt"
const HOOK_ON_TRANSMUTE := &"on_magnet_transmute"
const HOOK_ON_SHATTER := &"on_magnet_shatter"
const HOOK_ON_SPEED_TIER := &"on_speed_tier_change"
const HOOK_ON_ENEMY_IMPACT := &"on_enemy_wall_impact"
const HOOK_ON_THROWABLE := &"on_throwable_trigger"
const MAX_CHAIN_DEPTH := 3

var _listeners: Dictionary = {}
var _core: RefCounted


func rebuild_listeners(loadout) -> void:
	_listeners.clear()
	_core = _add_listener(loadout.get_listener_script(loadout.get_active_core_id()))
	for id in loadout.equipped_modifiers:
		_add_listener(loadout.get_listener_script(id))


func _add_listener(script: Script) -> RefCounted:
	if script == null:
		return null
	var listener: RefCounted = script.new()
	for hook in listener.get_hooks():
		if not _listeners.has(hook):
			_listeners[hook] = []
		_listeners[hook].append(listener)
	return listener


func dispatch(hook: StringName, ctx) -> void:
	if ctx.chain_depth > MAX_CHAIN_DEPTH:
		return
	for listener in _listeners.get(hook, []):
		_invoke(listener, hook, ctx, &"on_event")


func dispatch_core_action(action_tag: StringName, ctx) -> void:
	if ctx.chain_depth <= MAX_CHAIN_DEPTH and _core != null and _core.has_method("on_core_action"):
		_invoke(_core, action_tag, ctx, &"on_core_action")


func _invoke(listener: RefCounted, tag: StringName, ctx, method: StringName) -> void:
	if ctx.visited_ids.has(listener.id):
		return
	ctx.visited_ids[listener.id] = true
	ctx.chain_depth += 1
	listener.call(method, tag, ctx)
	ctx.chain_depth -= 1
