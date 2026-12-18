@tool
extends Node
class_name TickInterpolator

## Interpolates between network ticks for smooth motion.
## [br][br]
## @tutorial(TickInterpolator Guide): https://foxssake.github.io/netfox/latest/netfox/nodes/tick-interpolator/

## The root node for resolving node paths in properties.
@export var root: Node

## Toggles interpolation.
@export var enabled: bool = true

## Properties to interpolate.
@export var properties: Array[String]

## Canonical-State adapters may opt position fields into correction smoothing.
## Native consecutive-tick recording keeps its existing behavior by default.
var correction_properties: Array[String] = []
var _correction_offsets: Dictionary[String, Vector3] = {}
var _last_positions: Dictionary[String, Vector3] = {}

## If enabled, takes a snapshot immediately upon instantiation, instead of
## waiting for the first network tick. Useful for objects that start moving
## instantly, like projectiles.
@export var record_first_state: bool = true

## Toggle automatic state recording. When enabled, the node will take a new
## snapshot on every network tick. When disabled, call [member push_state]
## whenever properties are updated.
@export var enable_recording: bool = true

var _state_from: _PropertySnapshot
var _state_to: _PropertySnapshot
var _property_entries: Array[PropertyEntry] = []
var _properties_dirty: bool = false
var _interpolators: Dictionary = {}
var _is_teleporting: bool = false

var _property_cache: PropertyCache

## Process settings.
## [br][br]
## Call this after any change to configuration.
func process_settings():
	_property_cache = PropertyCache.new(root)
	_property_entries.clear()
	_interpolators.clear()

	clear_state()

	for property in properties:
		var property_entry = _property_cache.get_entry(property)
		_property_entries.push_back(property_entry)
		_interpolators[property] = Interpolators.find_for(property_entry.get_value())

## Retire a completed interval without changing its property configuration.
func clear_state() -> void:
	_state_from = _PropertySnapshot.new()
	_state_to = _PropertySnapshot.new()
	_is_teleporting = false
	_correction_offsets.clear()
	_last_positions.clear()

## Add a property to interpolate.
## [br][br]
## Settings will be automatically updated. The [param node] may be a string or
## [NodePath] pointing to a node, or an actual [Node] instance. If the given
## property is already interpolated, this method does nothing.
func add_property(node: Variant, property: String):
	var property_path := PropertyEntry.make_path(root, node, property)
	if not property_path or properties.has(property_path):
		return

	properties.push_back(property_path)
	_properties_dirty = true
	_reprocess_settings.call_deferred()

## Check if interpolation can be done.
## [br][br]
## Even if it's enabled, no interpolation will be done if there are no
## properties to interpolate.
func can_interpolate() -> bool:
	return enabled and not properties.is_empty() and not _is_teleporting

## Record current state for interpolation.
## [br][br]
## Note that this will rotate the states, so the previous target becomes the new
## starting point for the interpolation. This is automatically called if
## [code]enable_recording[/code] is true.
func push_state() -> void:
	set_state_pair(_state_to, _PropertySnapshot.extract(_property_entries))

## Install immutable completed snapshots supplied by a canonical-State adapter.
## Only configured properties are interpolated; other fields stay exact.
func set_state_pair(from: _PropertySnapshot, to: _PropertySnapshot,
		corrected_previous: _PropertySnapshot = null) -> void:
	# Compare the old prediction and its replacement at exactly the same tick.
	# Ordinary movement never becomes a correction or acquires follow latency.
	for property: String in correction_properties:
		if corrected_previous == null or not corrected_previous.has(property) \
				or not _state_to.has(property) or not _last_positions.has(property):
			_correction_offsets.erase(property)
			continue
		var difference := _position3(_state_to.get_value(property)) \
			- _position3(corrected_previous.get_value(property))
		_correction_offsets[property] = _correction_offsets.get(property, Vector3.ZERO) + difference
	_state_from = from
	_state_to = to
	_is_teleporting = false

## Sample a detached view without writing the simulation properties. Adapters
## with separate canonical State and presentation use the same tick sampler.
func sample_state(f: float, correction_weight: float = -1.0) -> _PropertySnapshot:
	var sampled := _sample(_state_from, _state_to, f)
	# The caller owns frame time. Omission preserves pure tick sampling.
	if correction_weight < 0.0 or not can_interpolate(): return sampled
	var values := sampled.as_dictionary()
	for property: String in correction_properties:
		if not sampled.has(property): continue
		var raw: Variant = sampled.get_value(property)
		var target := _position3(raw)
		var offset: Vector3 = _correction_offsets.get(property, Vector3.ZERO)
		var correction := -offset * clampf(correction_weight, 0.0, 1.0)
		# Relative approximate equality can erase small real motion at large
		# world coordinates and incorrectly remove its correction budget.
		var moving := _state_from.has(property) and _position3(_state_from.get_value(property)) != \
			_position3(_state_to.get_value(property))
		if moving and _last_positions.has(property):
			var advance: Vector3 = target + offset - _last_positions[property]
			# Consume at most half the actual frame displacement. This preserves
			# positive progress through a turn and holds through a stalled phase.
			correction = correction.limit_length(advance.length() * 0.5)
		offset += correction
		_correction_offsets[property] = offset
		var shown := target + offset
		values[property] = Vector2(shown.x, shown.y) if raw is Vector2 else shown
		_last_positions[property] = shown
	return _PropertySnapshot.from_dictionary(values)


static func _position3(value: Variant) -> Vector3:
	return Vector3(value.x, value.y, 0.0) if value is Vector2 else value

## Record current state and transition without interpolation.
func teleport() -> void:
	if _is_teleporting:
		return

	_state_from = _PropertySnapshot.extract(_property_entries)
	_state_to = _state_from
	_is_teleporting = true
	_correction_offsets.clear()
	_last_positions.clear()

func _notification(what) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		update_configuration_warnings()

func _get_configuration_warnings() -> PackedStringArray:
	if not root:
		root = get_parent()

	# Explore interpolated properties
	if not root:
		return ["No valid root node found!"]

	return _NetfoxEditorUtils.gather_properties(root, "_get_interpolated_properties",
		func(node, prop):
			add_property(node, prop)
	)

func _connect_signals() -> void:
	NetworkTime.before_tick_loop.connect(_before_tick_loop)
	NetworkTime.after_tick_loop.connect(_after_tick_loop)

func _disconnect_signals() -> void:
	NetworkTime.before_tick_loop.disconnect(_before_tick_loop)
	NetworkTime.after_tick_loop.disconnect(_after_tick_loop)

func _enter_tree() -> void:
	if Engine.is_editor_hint():
		return

	process_settings.call_deferred()
	_connect_signals.call_deferred()

	# Wait a frame for any initial setup before recording first state
	if record_first_state:
		await get_tree().process_frame
		teleport()

func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return

	_disconnect_signals()

func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return

	_interpolate(_state_from, _state_to, NetworkTime.tick_factor)

func _reprocess_settings() -> void:
	if not _properties_dirty or Engine.is_editor_hint():
		return

	_properties_dirty = false
	process_settings()

func _before_tick_loop() -> void:
	_is_teleporting = false
	_state_to.apply(_property_cache)

func _after_tick_loop() -> void:
	if enable_recording and not _is_teleporting:
		push_state()
		_state_from.apply(_property_cache)

func _interpolate(from: _PropertySnapshot, to: _PropertySnapshot, f: float) -> void:
	if not can_interpolate():
		return
	_sample(from, to, f).apply(_property_cache)


func _sample(from: _PropertySnapshot, to: _PropertySnapshot, f: float) -> _PropertySnapshot:
	var values := to.as_dictionary()
	if not can_interpolate(): return _PropertySnapshot.from_dictionary(values)

	for property in properties:
		if not from.has(property) or not to.has(property): continue

		var a := from.get_value(property)
		var b := to.get_value(property)
		var interpolate = _interpolators[property] as Callable
		values[property] = interpolate.call(a, b, f)
	return _PropertySnapshot.from_dictionary(values)
