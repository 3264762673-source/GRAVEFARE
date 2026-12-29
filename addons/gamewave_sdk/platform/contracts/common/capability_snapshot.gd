# A consumer's current snapshot of one closed EventChannel topic.
extends RefCounted

signal changed

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const VERSION := 1
const MAX_STARTUP_EVENTS := 32
const SUBSCRIPTION_RETRY_MSEC := 500

var _host: Variant
var _generation: Variant
var _channel: Variant
var _channel_id := 0
var _channel_listener: Callable
var _topic := ""
var _subscription := ""
var _sequence := -1
var _snapshot: Dictionary
var _subscribing := false
var _needs_snapshot := false
var _next_subscription_msec := 0
var _startup_events: Array[Dictionary] = []

func _init(topic: String) -> void:
	_topic = topic

func current(require_fresh: bool = false) -> Dictionary:
	if require_fresh: request_snapshot()
	var host := Launch.host()
	var data := Launch.context()
	var generation: Variant = data.get("generation")
	var same_host: bool = (typeof(_host) == TYPE_NIL and host == null) or (is_instance_valid(_host) and host == _host)
	if not same_host or generation != _generation:
		close()
		_host = host
		_generation = generation
		_snapshot = Launch.initial_state(_topic)
		_needs_snapshot = true
		_next_subscription_msec = 0
	elif not _subscribing and _channel_id != 0 and not is_instance_valid(_channel):
		close()
		_next_subscription_msec = 0
	if _needs_snapshot and not _subscribing and Time.get_ticks_msec() >= _next_subscription_msec \
			and is_instance_valid(host) and host.has_method("create_event_channel"):
		_subscribe()
	# A failed or throttled refresh cannot confirm a current observation.
	if require_fresh and (_needs_snapshot or _subscribing): return {}
	return cached()

# Read the last accepted payload without calling the host or resubscribing.
# The caller must already have checked the launch binding.
func cached() -> Dictionary:
	return _snapshot.duplicate(true)

# A gap retains the last payload for readers that tolerate stale state.
# Admission requires an uninterrupted subscription to this launch.
func is_current(host: Object, generation: Variant) -> bool:
	return is_instance_valid(host) and is_same(host, _host) and generation == _generation \
		and not _needs_snapshot and not _subscribing and not _subscription.is_empty() \
		and is_instance_valid(_channel) and _channel.get_instance_id() == _channel_id \
		and _channel.is_connected("event_received", _channel_listener)

func request_snapshot() -> void:
	_needs_snapshot = true

func close() -> void:
	var channel: Variant = _channel
	var listener := _channel_listener
	var subscription := _subscription
	_channel = null
	_channel_id = 0
	_channel_listener = Callable()
	_subscription = ""
	_sequence = -1
	_snapshot = {}
	_subscribing = false
	_startup_events.clear()
	_needs_snapshot = true
	if not is_instance_valid(channel):
		return
	if listener.is_valid() and channel.is_connected("event_received", listener):
		channel.disconnect("event_received", listener)
	if not subscription.is_empty():
		channel.call("unsubscribe", subscription)
	channel.call("close")

func _subscribe() -> void:
	var old_snapshot := _snapshot
	var host: Variant = _host
	var generation: Variant = _generation
	close()
	_snapshot = old_snapshot
	if not is_instance_valid(host) or not host.has_method("create_event_channel"):
		return
	var channel: Variant = host.call("create_event_channel")
	_next_subscription_msec = Time.get_ticks_msec() + SUBSCRIPTION_RETRY_MSEC
	if not is_instance_valid(channel) or not channel.has_signal("event_received") \
			or not channel.has_method("subscribe") or not channel.has_method("unsubscribe") or not channel.has_method("close"):
		if is_same(_host, host) and _generation == generation and not Launch.matches(host, generation):
			close()
		return
	var same_binding: bool = is_same(_host, host) and _generation == generation
	if not Launch.matches(host, generation) or not same_binding:
		channel.call("close")
		if same_binding:
			close()
		return
	var channel_id: int = channel.get_instance_id()
	_channel = channel
	_channel_id = channel_id
	_channel_listener = _on_channel_event.bind(channel_id)
	_channel.connect("event_received", _channel_listener)
	_subscribing = true
	_needs_snapshot = false
	var reply: Variant = _call_subscribe(channel)
	if _channel_id != channel_id:
		return
	_subscribing = false
	if not is_instance_valid(channel):
		close()
		return
	if not Launch.matches(host, generation):
		close()
		return
	if not reply is Dictionary or reply.get("ok") != true or reply.get("version") != VERSION \
			or reply.get("generation") != _generation or not reply.get("subscription_id") is String \
			or reply.subscription_id.is_empty() or not _valid_sequence(reply.get("sequence")) \
			or not reply.get("snapshot") is Dictionary:
		close()
		_snapshot = old_snapshot
		return
	_next_subscription_msec = 0
	_subscription = reply.subscription_id
	_sequence = int(reply.sequence)
	_snapshot = reply.snapshot.duplicate(true)
	var pending := _startup_events.duplicate()
	_startup_events.clear()
	for event in pending:
		_on_event(event)

func _call_subscribe(channel: Variant) -> Variant:
	return channel.call("subscribe", _topic, VERSION)

func _on_channel_event(event: Dictionary, source_channel_id: int) -> void:
	if source_channel_id == 0 or source_channel_id != _channel_id or not is_instance_valid(_channel):
		return
	_on_event(event, true)

func _on_event(event: Dictionary, live := false) -> void:
	if event.get("topic") != _topic or event.get("version") != VERSION or event.get("generation") != _generation:
		return
	if not is_instance_valid(_channel) or not Launch.matches(_host, _generation):
		return
	if _subscribing:
		if _startup_events.size() < MAX_STARTUP_EVENTS:
			_startup_events.append(event.duplicate(true))
		else:
			_needs_snapshot = true
		return
	if event.get("subscription_id") != _subscription or not _valid_sequence(event.get("sequence")):
		return
	var sequence := int(event.sequence)
	if sequence <= _sequence:
		return
	if _needs_snapshot: return
	if sequence != _sequence + 1 or not event.get("payload") is Dictionary:
		_needs_snapshot = true
	else:
		_sequence = sequence
		_snapshot = event.payload.duplicate(true)
	# Wake once on the first gap. Never recursively refresh while replaying
	# events buffered by subscribe(), even if a new snapshot also has a gap.
	if live and changed.has_connections(): changed.emit()

static func _valid_sequence(value: Variant) -> bool:
	return value is int and value >= 0 or value is float and value >= 0.0 and value <= 9007199254740991.0 and floorf(value) == value
