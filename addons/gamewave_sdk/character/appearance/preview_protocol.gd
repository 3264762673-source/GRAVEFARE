# Versioned wire protocol for the private character preview renderer.
extends RefCounted

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const VERSION := 1
const MAX_PORT_BYTES := 262144 - 128
const MAX_REQUEST_ID_LENGTH := 64
const COMMANDS := [
	"character.hello", "character.theme", "character.wardrobe_motion", "character.motion",
	"character.view", "character.background", "character.load", "character.load_official", "character.capture",
]
const EVENTS := [
	"character.ready", "character.progress", "character.result", "character.wardrobe_motion_result",
	"character.motion_finished", "character.cover", "character.frame", "character.theme_applied", "character.boot_failed",
]

var _port: Object
var _view: Object
var _generation: Variant
var _receiver: Callable

static func context() -> Dictionary:
	return Launch.context() if _current_port() != null else {}

func open(receiver: Callable) -> bool:
	if not receiver.is_valid():
		return false
	if is_instance_valid(_port):
		return _matches_port() and _receiver == receiver
	var port := _current_port()
	if port == null:
		return false
	_view = Launch.view()
	_generation = Launch.context().get("generation")
	_port = port
	_receiver = receiver
	_port.connect("message_received", _receive)
	return true

func send(message: Dictionary) -> bool:
	if not _matches_port() or not _valid_message(message, EVENTS) or not _within_port_limit(message):
		return false
	var payload := message.duplicate(true)
	payload.erase("version")
	var kind: String = payload.type
	payload.erase("type")
	var result: Variant = _port.call("send_event", kind, payload)
	return result == null or result == OK

func close() -> void:
	var port := _port
	_port = null
	_view = null
	_generation = null
	_receiver = Callable()
	if not is_instance_valid(port):
		return
	if port.is_connected("message_received", _receive):
		port.disconnect("message_received", _receive)
	port.call("close")

static func is_command(value: Variant) -> bool:
	if not value is Dictionary or not _valid_message(value, COMMANDS):
		return false
	if value.type in ["character.load", "character.load_official", "character.capture", "character.wardrobe_motion"]:
		return value.get("request_id") is String and value.request_id.length() <= MAX_REQUEST_ID_LENGTH
	return true

func _receive(message: Dictionary) -> void:
	if _matches_port() and _receiver.is_valid() and is_command(message) and _within_port_limit(message):
		_receiver.call(message.duplicate(true))

func _matches_port() -> bool:
	return is_instance_valid(_port) and Launch.view() == _view \
		and Launch.context().get("generation") == _generation and _current_port() == _port

static func _current_port() -> Object:
	if not Launch.is_configured():
		return null
	var port: Object = Launch.view().get("preview_port") as Object
	if not is_instance_valid(port) or not port.has_signal("message_received") \
			or not port.has_method("send_event") or not port.has_method("close"):
		return null
	return port

static func _valid_message(value: Dictionary, kinds: Array) -> bool:
	return value.get("version") == VERSION and value.get("type") in kinds

static func _within_port_limit(value: Dictionary) -> bool:
	return JSON.stringify(value).to_utf8_buffer().size() <= MAX_PORT_BYTES
