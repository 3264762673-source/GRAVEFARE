class_name EffectsDirector
extends Node
## Central dispatcher for presentation effects (owner: FX-01).
##
## Connects once to every signal declared on the CombatEvents autoload and relays
## the unchanged arguments to registered presentation handlers (gore, glitch,
## weapon and screen effects). It keeps presentation state only (chapter,
## overclock flag, quality budget) and never writes gameplay state.
## Interface contract: docs/execution/FX-01.md, section "结果".
##
## Typical module setup (in the module's _ready()):
##     var director := EffectsDirector.find(self)
##     if director != null:
##         director.register_handler(&"hit_landed", _on_hit_landed)
##         director.register_handler(&"enemy_killed", _on_enemy_killed)

## Emitted after the chapter changes (from level_started or set_chapter()).
signal chapter_changed(chapter: int)
## Emitted when the effect quality level changes; effect budgets scale with budget_scale.
signal quality_changed(level: StringName, budget_scale: float)
## Emitted when residue (decals, gibs, pooled emitters) must be dropped.
signal cleared()
## Emitted by hold(): presentation effects freeze for this many real-time seconds.
signal hold_requested(seconds: float)

const GROUP := &"effects_director"
const MODULE_GROUP := &"effects_module"
const TRANSIENT_GROUP := &"effects_transient"
const BUS_PATH := ^"/root/CombatEvents"

## Budget multiplier applied by modules at the "high" quality level.
@export_range(0.1, 1.0, 0.05) var budget_scale_high: float = 1.0
## Budget multiplier applied by modules at the "medium" quality level.
@export_range(0.1, 1.0, 0.05) var budget_scale_medium: float = 0.75
## Budget multiplier applied by modules at the "low" quality level (design: halve budgets).
@export_range(0.1, 1.0, 0.05) var budget_scale_low: float = 0.5
## Quality level used until set_quality() is called.
@export_enum("high", "medium", "low") var initial_quality: String = "high"
## GRAVEFARE uses the authored contact profile throughout its route.
## Progression still follows the station on CombatEvents and GameState.
@export_range(1, 9) var field_profile: int = 4
## Chapter used until the first level_started arrives.
@export_range(1, 4) var default_chapter: int = 1
## Drop residue (blood decals, gibs) whenever a level starts or restarts.
@export var clear_on_level_started: bool = true
## Warn when a handler is registered for a name that CombatEvents does not declare.
@export var warn_unknown_events: bool = true

## Presentation profile (1 = neon dark web, 2 = CRT terminal, 4 = field).
var chapter: int = 1
## True between overclock_started and overclock_ended.
var overclock_active: bool = false
## Current quality level: &"high", &"medium" or &"low".
var quality_level: StringName = &"high"
## Multiplier for every effect budget (1.0 high, 0.75 medium, 0.5 low by default).
var budget_scale: float = 1.0
## Shared parent for world-space instances (identity transform). Instances added
## with spawn_world(..., true) are freed on clear().
var world_root: Node3D = null

static var _instance: EffectsDirector = null

var _handlers: Dictionary = {} ## StringName -> Array of {callable, order, seq}
var _providers: Dictionary = {} ## StringName -> Callable
var _known_events: Dictionary = {} ## StringName -> argument count
var _seq: int = 0
var _bus_connected: bool = false
var _state_initialized: bool = false


## Returns the active director, or null when none is in the tree.
static func find(from: Node = null) -> EffectsDirector:
	if is_instance_valid(_instance) and _instance.is_inside_tree():
		return _instance
	if from != null and from.is_inside_tree():
		var node: Node = from.get_tree().get_first_node_in_group(GROUP)
		if node is EffectsDirector:
			return node as EffectsDirector
	return null


func _enter_tree() -> void:
	if not is_instance_valid(_instance) or not _instance.is_inside_tree():
		_instance = self
	add_to_group(GROUP)
	if world_root == null:
		world_root = get_node_or_null(^"World") as Node3D
	if not _state_initialized:
		_state_initialized = true
		chapter = default_chapter
		_apply_quality(StringName(initial_quality), false)


func _exit_tree() -> void:
	if _instance == self:
		_instance = null


func _ready() -> void:
	_connect_bus()
	_check_registered_names()
	# Late binding for modules that became ready before this director entered the tree.
	for node: Node in get_tree().get_nodes_in_group(MODULE_GROUP):
		if node.has_method(&"effects_director_ready"):
			node.call(&"effects_director_ready", self)


# ---------------------------------------------------------------- handlers

## Registers a presentation handler for a CombatEvents signal name. The handler
## receives exactly that signal's arguments (bound arguments are appended).
## Lower order runs first; equal orders run in registration order. Registering
## the same callable twice for one event is ignored. Handlers whose object was
## freed are dropped automatically.
func register_handler(event: StringName, handler: Callable, order: int = 0) -> void:
	if not handler.is_valid():
		push_warning("EffectsDirector: invalid handler for %s" % event)
		return
	if _bus_connected and warn_unknown_events and not _known_events.has(event):
		push_warning("EffectsDirector: CombatEvents has no signal '%s'" % event)
	var list: Array = _handlers.get(event, [])
	for entry: Dictionary in list:
		if entry["callable"] == handler:
			return
	_seq += 1
	list.append({"callable": handler, "order": order, "seq": _seq})
	list.sort_custom(_entry_before)
	_handlers[event] = list


## Removes one handler from one event.
func unregister_handler(event: StringName, handler: Callable) -> void:
	var list: Array = _handlers.get(event, [])
	for i: int in range(list.size() - 1, -1, -1):
		if (list[i] as Dictionary)["callable"] == handler:
			list.remove_at(i)
	_handlers[event] = list


## Loading-time prewarm (V2 intro shot): runs the registered presentation handlers of `event`
## with `args` exactly as a real CombatEvents emission would, but without emitting on the bus,
## so gameplay, audio, HUD and feedback listeners never see it. Callers clear() afterwards.
func prewarm_event(event: StringName, args: Array) -> void:
	if not _handlers.has(event):
		return
	for entry: Dictionary in (_handlers[event] as Array).duplicate():
		var handler: Callable = entry["callable"]
		if handler.is_valid():
			handler.callv(args)


## Removes every handler and provider whose callable targets the given object.
func unregister_owner(owner_object: Object) -> void:
	for event: StringName in _handlers.keys():
		var list: Array = _handlers[event]
		for i: int in range(list.size() - 1, -1, -1):
			var c: Callable = (list[i] as Dictionary)["callable"]
			if not c.is_valid() or c.get_object() == owner_object:
				list.remove_at(i)
	for name: StringName in _providers.keys():
		var p: Callable = _providers[name]
		if not p.is_valid() or p.get_object() == owner_object:
			_providers.erase(name)


## Number of live handlers for an event (diagnostics and checks).
func handler_count(event: StringName) -> int:
	var count: int = 0
	for entry: Dictionary in _handlers.get(event, []):
		if (entry["callable"] as Callable).is_valid():
			count += 1
	return count


# ---------------------------------------------------------------- providers

## Publishes a named presentation service other modules may call, e.g.
## &"glitch_shards" (FX-02) or &"blood_splat" (FX-01). A later registration
## replaces an earlier one.
func register_provider(provider_name: StringName, provider: Callable) -> void:
	if not provider.is_valid():
		push_warning("EffectsDirector: invalid provider %s" % provider_name)
		return
	_providers[provider_name] = provider


## Removes a provider (only when it still matches, if one is given).
func unregister_provider(provider_name: StringName, provider: Callable = Callable()) -> void:
	if not _providers.has(provider_name):
		return
	if provider.is_valid() and _providers[provider_name] != provider:
		return
	_providers.erase(provider_name)


func has_provider(provider_name: StringName) -> bool:
	if not _providers.has(provider_name):
		return false
	var p: Callable = _providers[provider_name]
	if not p.is_valid():
		_providers.erase(provider_name)
		return false
	return true


## Calls a provider with the given arguments; returns null when it is missing.
func call_provider(provider_name: StringName, args: Array = []) -> Variant:
	if not has_provider(provider_name):
		return null
	var p: Callable = _providers[provider_name]
	return p.callv(args)


# ---------------------------------------------------------------- shared state

## Sets the effect quality level (&"high", &"medium", &"low").
func set_quality(level: StringName) -> void:
	_apply_quality(level, true)


## Sets the chapter explicitly (level_started does this automatically).
func set_chapter(value: int) -> void:
	var clamped: int = maxi(1, value)
	if clamped == chapter:
		return
	chapter = clamped
	chapter_changed.emit(chapter)


## Asks every module to drop residue and frees transient world instances.
func clear() -> void:
	cleared.emit()
	if world_root != null:
		for child: Node in world_root.get_children():
			if child.is_in_group(TRANSIENT_GROUP):
				child.queue_free()


## Freezes presentation effects for real-time seconds (T2 "effects freeze";
## called by the feedback layer). Modules listen to hold_requested.
func hold(seconds: float) -> void:
	if seconds > 0.0:
		hold_requested.emit(seconds)


## The camera that currently renders the game view.
func get_camera() -> Camera3D:
	var viewport: Viewport = get_viewport()
	return viewport.get_camera_3d() if viewport != null else null


## Instantiates a scene under world_root with a global transform. With
## transient = true the instance is freed by clear(); otherwise its owner frees it.
func spawn_world(scene: PackedScene, xform: Transform3D, transient: bool = true) -> Node3D:
	if scene == null:
		return null
	var node: Node3D = scene.instantiate() as Node3D
	if node == null:
		return null
	if transient:
		node.add_to_group(TRANSIENT_GROUP)
	var parent: Node = world_root if world_root != null else self
	parent.add_child(node)
	node.global_transform = xform
	return node


# ---------------------------------------------------------------- internals

func _apply_quality(level: StringName, notify: bool) -> void:
	var scale: float = budget_scale_high
	var resolved: StringName = &"high"
	match level:
		&"medium":
			scale = budget_scale_medium
			resolved = &"medium"
		&"low":
			scale = budget_scale_low
			resolved = &"low"
	var changed: bool = resolved != quality_level or not is_equal_approx(scale, budget_scale)
	quality_level = resolved
	budget_scale = scale
	if changed and notify:
		quality_changed.emit(quality_level, budget_scale)


func _connect_bus() -> void:
	if _bus_connected:
		return
	var bus: Node = get_node_or_null(BUS_PATH)
	if bus == null or bus.get_script() == null:
		push_warning("EffectsDirector: CombatEvents autoload not found; effects stay idle.")
		return
	var script: Script = bus.get_script()
	for sig: Dictionary in script.get_script_signal_list():
		var event: StringName = StringName(sig["name"])
		var argc: int = (sig["args"] as Array).size()
		var relay: Callable
		match argc:
			0:
				relay = _relay0.bind(event)
			1:
				relay = _relay1.bind(event)
			2:
				relay = _relay2.bind(event)
			3:
				relay = _relay3.bind(event)
			4:
				relay = _relay4.bind(event)
			_:
				push_warning("EffectsDirector: signal %s has %d args; not relayed" % [event, argc])
				continue
		_known_events[event] = argc
		bus.connect(event, relay)
	_bus_connected = true


func _check_registered_names() -> void:
	if not warn_unknown_events or not _bus_connected:
		return
	for event: StringName in _handlers.keys():
		if not _known_events.has(event):
			push_warning("EffectsDirector: CombatEvents has no signal '%s'" % event)


func _relay0(event: StringName) -> void:
	_dispatch(event, [])


func _relay1(a: Variant, event: StringName) -> void:
	_dispatch(event, [a])


func _relay2(a: Variant, b: Variant, event: StringName) -> void:
	_dispatch(event, [a, b])


func _relay3(a: Variant, b: Variant, c: Variant, event: StringName) -> void:
	_dispatch(event, [a, b, c])


func _relay4(a: Variant, b: Variant, c: Variant, d: Variant, event: StringName) -> void:
	_dispatch(event, [a, b, c, d])


func _dispatch(event: StringName, args: Array) -> void:
	_update_state(event, args)
	if not _handlers.has(event):
		return
	var list: Array = _handlers[event]
	var stale: bool = false
	for entry: Dictionary in list.duplicate():
		var handler: Callable = entry["callable"]
		if not handler.is_valid():
			stale = true
			continue
		handler.callv(args)
	if stale:
		var kept: Array = []
		for entry: Dictionary in list:
			if (entry["callable"] as Callable).is_valid():
				kept.append(entry)
		_handlers[event] = kept


func _update_state(event: StringName, args: Array) -> void:
	match event:
		&"level_started":
			if clear_on_level_started:
				clear()
			if args.size() >= 2:
				var game: Node = get_parent()
				var field: bool = game != null and game.has_method(&"is_field_level") and game.is_field_level()
				set_chapter(field_profile if field else int(args[1]))
		&"overclock_started":
			overclock_active = true
		&"overclock_ended":
			overclock_active = false


static func _entry_before(a: Dictionary, b: Dictionary) -> bool:
	var oa: int = a["order"]
	var ob: int = b["order"]
	if oa != ob:
		return oa < ob
	var sa: int = a["seq"]
	var sb: int = b["seq"]
	return sa < sb
