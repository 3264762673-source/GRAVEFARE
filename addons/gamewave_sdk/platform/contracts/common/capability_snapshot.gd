# A consumer's current snapshot of one closed EventChannel topic.
extends RefCounted

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const VERSION := 1
const MAX_STARTUP_EVENTS := 32
const SUBSCRIPTION_RETRY_MSEC := 500

var _host: Object
var _generation: Variant
var _channel: Object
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
	if host != _host or generation != _generation:
		close()
		_host = host
		_generation = generation
		_snapshot = Launch.initial_state(_topic)
		_needs_snapshot = true
		_next_subscription_msec = 0
	if _needs_snapshot and not _subscribing and Time.get_ticks_msec() >= _next_subscription_msec \
			and is_instance_valid(host) and host.has_method("create_event_channel"):
		_subscribe()
	# A failed or throttled refresh cannot confirm a current observation.
	if require_fresh and (_needs_snapshot or _subscribing): return {}
	return _snapshot.duplicate(true)

func request_snapshot() -> void:
	_needs_snapshot = true

func close() -> void:
	var channel := _channel
	var subscription := _subscription
	_channel = null
	_subscription = ""
	_sequence = -1
	_snapshot = {}
	_subscribing = false
	_startup_events.clear()
	_needs_snapshot = true
	if not is_instance_valid(channel):
		return
	if channel.is_connected("event_received", _on_event):
		channel.disconnect("event_received", _on_event)
	if not subscription.is_empty():
		channel.call("unsubscribe", subscription)
	channel.call("close")

func _subscribe() -> void:
	var old_snapshot := _snapshot
	var host := _host
	var generation: Variant = _generation
	close()
	_snapshot = old_snapshot
	var channel: Object = host.call("create_event_channel") as Object
	_next_subscription_msec = Time.get_ticks_msec() + SUBSCRIPTION_RETRY_MSEC
	if not is_instance_valid(channel) or not channel.has_signal("event_received") \
			or not channel.has_method("subscribe") or not channel.has_method("unsubscribe") or not channel.has_method("close"):
		return
	if not Launch.matches(host, generation) or _host != host or _generation != generation:
		channel.call("close")
		return
	_channel = channel
	_channel.connect("event_received", _on_event)
	_subscribing = true
	_needs_snapshot = false
	var reply: Variant = _channel.call("subscribe", _topic, VERSION)
	if channel != _channel:
		return
	_subscribing = false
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

func _on_event(event: Dictionary) -> void:
	if event.get("topic") != _topic or event.get("version") != VERSION or event.get("generation") != _generation:
		return
	if not Launch.matches(_host, _generation):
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
	if sequence != _sequence + 1 or not event.get("payload") is Dictionary:
		_needs_snapshot = true
		return
	if not _needs_snapshot:
		_sequence = sequence
		_snapshot = event.payload.duplicate(true)

static func _valid_sequence(value: Variant) -> bool:
	return value is int and value >= 0 or value is float and value >= 0.0 and value <= 9007199254740991.0 and floorf(value) == value
