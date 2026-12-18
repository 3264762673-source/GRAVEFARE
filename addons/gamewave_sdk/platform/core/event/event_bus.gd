extends RefCounted

const Event := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_event.gd")
signal event_published(event: Dictionary)
var context: Dictionary = {}
var _sequence := 0
var _closed := false

func publish(type: String, properties: Dictionary = {}) -> void:
	if _closed:
		return
	_sequence += 1
	event_published.emit(Event.create(type, properties, context, _sequence))

func close() -> void:
	_closed = true
	for connection in event_published.get_connections():
		event_published.disconnect(connection.callable)
