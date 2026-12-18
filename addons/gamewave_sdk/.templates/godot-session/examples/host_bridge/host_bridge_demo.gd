extends CenterContainer

const CONTEXT_OPERATION := "host.context"
const CONTEXT_VERSION := 1
const RENEWAL_EVENT := "host.session_renewed"
const RENEWAL_VERSION := 1

@onready var _read_context_button: Button = %ReadContext
@onready var _context: Label = %Context
@onready var _renewal: Label = %Renewal

var _bridge: GameWaveHostBridge
var _renewal_subscription := 0
var _discovered := false
var _can_read_context := false
var _renewed := false
var _context_result: Dictionary = {}

func _ready() -> void:
	_read_context_button.text = "Read host context"
	_read_context_button.pressed.connect(_read_context)
	_refresh_text()
	_bridge = await GameWave.host_bridge()
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var operations := await _bridge.list_host_operations()
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var events := await _bridge.list_host_events()
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if events.get(RENEWAL_EVENT) == RENEWAL_VERSION:
		_renewal_subscription = _bridge.subscribe(RENEWAL_EVENT, _on_renewal, RENEWAL_VERSION)
	_discovered = true
	_can_read_context = operations.get(CONTEXT_OPERATION) == CONTEXT_VERSION
	_read_context_button.disabled = not _can_read_context
	_refresh_text()

func _read_context() -> void:
	_read_context_button.disabled = true
	var result := await _bridge.call_host(CONTEXT_OPERATION, {}, CONTEXT_VERSION)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_context_result = result
	_read_context_button.disabled = false
	_refresh_text()

func _on_renewal(_payload: Dictionary) -> void:
	_renewed = true
	_refresh_text()

func _refresh_text() -> void:
	if not _discovered:
		_context.text = "Checking host capabilities…"
		return
	match _context_result.get("status", ""):
		"ok":
			var data: Dictionary = _context_result.data
			_context.text = "Game: %s\nRelease: %s" % [data.get("game_id", ""), data.get("release_id", "")]
		"":
			_context.text = "Host context is ready to read." if _can_read_context \
				else "Host context is unavailable."
		_:
			_context.text = "Host context request failed (%s)." % _context_result.reason
	if _renewed:
		_renewal.text = "Host session renewed."
	elif _renewal_subscription > 0:
		_renewal.text = "Listening for host session renewal."
	else:
		_renewal.text = "Host session renewal notifications are unavailable."

func _exit_tree() -> void:
	if _renewal_subscription > 0 and is_instance_valid(_bridge):
		_bridge.unsubscribe(_renewal_subscription)
