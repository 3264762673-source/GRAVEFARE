extends Node

## Internal session-owned account preference synchronization. UI and games keep
## using PlayerPreferences; this owner handles activation, batching and replies.
const Channel := preload("./preferences_channel.gd")
const REQUEST_TIMEOUT_MS := 8000
const EDIT_DELAY_MS := 300

var _preferences: PlayerPreferences
var _channel: Node
var _token := ""
var _serial := 0
var _active := false
var _loaded := false
var _busy := false
var _response: Dictionary = {}
var _waiting_serial := 0
var _next_attempt := 0
var _failures := 0
var _generation := 0
var _closed := false

func setup(host: Node, preferences: PlayerPreferences) -> bool:
	_channel = Channel.ensure(host)
	if _channel == null or is_instance_valid(_channel.client): return false
	_preferences = preferences
	_preferences.edited.connect(_edited)
	_channel.client = self
	return true

func activate() -> void:
	var generation := _generation + 1
	deactivate()
	# Clearing status emits a public preferences signal. Its handlers may retire
	# this owner or start a replacement activation before deactivate returns.
	if generation != _generation or not _owner_ready(): return
	_active = true
	_token = Crypto.new().generate_random_bytes(16).hex_encode()
	_serial = 0
	_channel.client = self
	_next_attempt = 0
	_status("PREFERENCES_CONNECTING")

func deactivate() -> void:
	_generation += 1
	_active = false
	_loaded = false
	_token = ""
	_waiting_serial = 0
	_response.clear()
	_busy = false
	_failures = 0
	# A queued old owner may exit after its replacement has published new status.
	if is_instance_valid(_channel) and _channel.client == self:
		_channel.client = null
		if _preferences != null: _status("")

func _edited() -> void:
	if _active:
		_next_attempt = Time.get_ticks_msec() + EDIT_DELAY_MS
		_status("PREFERENCES_PENDING")

func _process(_delta: float) -> void:
	if not _current(_token) or _busy or Time.get_ticks_msec() < _next_attempt: return
	if not _loaded or _preferences._sync_batch() != null: _synchronize()

func _synchronize() -> void:
	var token := _token
	if not _current(token): return
	_busy = true
	if not _loaded:
		var loaded := await _request("read", {})
		if not _current(token): return
		if not _success(loaded):
			_retry(str(loaded.get("code", "PREFERENCES_UNAVAILABLE")))
			return
		var scope: Variant = loaded.get("scope")
		var value: Variant = loaded.get("value")
		var applied: bool = scope is String and scope.length() == 64 and scope.is_valid_hex_number(false) \
				and loaded.get("found") is bool and value is Dictionary \
				and _preferences._sync_load(scope, value, loaded.found)
		if not _current(token): return
		if not applied:
			_retry("PREFERENCES_DATA_INVALID")
			return
		_loaded = true
	var batch := _preferences._sync_batch()
	if batch != null:
		var saved := await _request("write", batch.patch)
		if not _current(token): return
		if not _success(saved):
			_retry(str(saved.get("code", "PREFERENCES_UNAVAILABLE")))
			return
		var confirmed: bool = saved.get("scope") == batch.scope and saved.get("value") is Dictionary \
				and _preferences._sync_confirm(batch, saved.value)
		if not _current(token): return
		if not confirmed:
			_retry("PREFERENCES_DATA_INVALID")
			return
	_busy = false
	_failures = 0
	if _preferences._sync_batch() == null: _status("")
	else: _next_attempt = Time.get_ticks_msec() + EDIT_DELAY_MS

func _request(operation: String, payload: Dictionary) -> Dictionary:
	var token := _token
	if not _current(token): return {}
	_serial += 1
	var serial := _serial
	_waiting_serial = serial
	_response = {}
	_channel.request(token, serial, operation, payload)
	var deadline := Time.get_ticks_msec() + REQUEST_TIMEOUT_MS
	while _current(token) and _response.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if not _current(token): return {}
	var result := _response.duplicate(true)
	_waiting_serial = 0
	_response.clear()
	return result if not result.is_empty() else {"ok": false, "code": "PREFERENCES_TIMEOUT"}

func accept(token: String, serial: int, response: Dictionary) -> void:
	if not _current(token) or serial != _waiting_serial or not _response.is_empty(): return
	if JSON.stringify(response).to_utf8_buffer().size() > 18000: return
	_response = response.duplicate(true)

func _current(token: String) -> bool:
	return _active and not token.is_empty() and token == _token \
			and is_instance_valid(_channel) and _channel.client == self and _owner_ready()

func _owner_ready() -> bool:
	if _closed or not is_inside_tree() or is_queued_for_deletion(): return false
	var session_owner := get_parent()
	return not session_owner is GameSession or (GameSession.instance() == session_owner and session_owner.is_ready() and not session_owner.is_queued_for_deletion())

func _success(response: Dictionary) -> bool:
	return response.get("ok") is bool and response.ok

func _retry(code: String) -> void:
	_busy = false
	_failures += 1
	_next_attempt = Time.get_ticks_msec() + mini(30000, 1000 * (1 << mini(_failures, 5)))
	_status(code)

func _status(code: String) -> void:
	_preferences._set_sync_status(code)

func _exit_tree() -> void:
	_closed = true
	deactivate()
	if _preferences != null and _preferences.edited.is_connected(_edited):
		_preferences.edited.disconnect(_edited)
