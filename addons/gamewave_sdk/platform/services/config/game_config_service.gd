class_name PlatformGameConfig
extends RefCounted

const Protocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/game_config_client.gd")
const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")

signal changed(state: GameConfigEditorState)
signal draft_changed(values: Dictionary)
signal editor_visibility_changed(open: bool)
signal values_changed(snapshot: GameConfigSnapshot)

class PendingWrite extends RefCounted:
	var game: String
	var release: String
	var revision: String
	var operation: String
	var values: Dictionary
	var definition: GameConfigDefinition

var editor_open: bool = false
var runtime_id: String = ""
var runtime_epoch: int = 0
var saving: bool = false
var _protocol: RefCounted
var _auth: RefCounted
var _state := GameConfigEditorState.new()
var _draft: Dictionary = {}
var _dirty: bool = false
var _draft_revision: String = ""
var _game: String = ""
var _release: String = ""
var _auth_generation: int = -1
var _console_only := false
var _generation: int = 0
var _elapsed: float = 0.0
var _reading: bool = false
var _poll_denied: bool = false
var _pending: PendingWrite
var _values: Node

## Read the runtime's complete snapshot on client and server, never the draft.
## Before delivery, or for an undeclared key, return the supplied default/null.
func get_value(key: String, default_value: Variant = null) -> Variant:
	return _values.get_value(key, default_value) if is_instance_valid(_values) else default_value

func snapshot() -> GameConfigSnapshot:
	return _values.snapshot() if is_instance_valid(_values) else null

func _bind_values(source: Node) -> void:
	if is_instance_valid(_values) and _values.changed.is_connected(_on_values_changed):
		_values.changed.disconnect(_on_values_changed)
	_values = source
	if is_instance_valid(_values): _values.changed.connect(_on_values_changed)

func _on_values_changed(value: GameConfigSnapshot) -> void:
	values_changed.emit(value.copy() if value != null else null)

func _init(client: PlatformClient, auth: RefCounted = null) -> void:
	_protocol = Protocol.new(client)
	_auth = auth

func _scope_current(generation: int) -> bool:
	return generation == _generation and (_auth == null or _auth.generation == _auth_generation)

func state() -> GameConfigEditorState:
	return _state.copy()

func _console_access_allowed(game: String) -> bool:
	return not _game.is_empty() and _game == game and _scope_current(_generation) and _state.can_use_console

func draft() -> Dictionary:
	return _draft.duplicate(true)

func has_pending_write() -> bool:
	return _pending != null

## Lifecycle owns identity/game selection; UI cannot grant itself edit authority.
## Scoped sessions set [param console_only] and accept only a permission-only response.
func update_scope(game: String, release: String, auth_generation: int, authenticated: bool, console_only: bool = false) -> void:
	if not authenticated: game = ""
	if _game == game and _release == release and _auth_generation == auth_generation and _console_only == console_only: return
	_generation += 1
	_game = game
	_release = release
	_auth_generation = auth_generation
	_console_only = console_only
	_reading = false
	_poll_denied = false
	saving = false
	_pending = null
	_state = GameConfigEditorState.new()
	_draft.clear()
	_dirty = false
	_draft_revision = ""
	_elapsed = 30.0
	close_editor()
	changed.emit(state())

func poll(delta: float) -> void:
	if _game.is_empty() or _reading or saving or _poll_denied: return
	_elapsed += delta
	if _elapsed >= (1.0 if editor_open else (5.0 if _state.can_edit else 30.0)):
		_elapsed = 0.0
		refresh()

func refresh() -> SdkGameConfigEditorResult:
	if _game.is_empty(): return SdkGameConfigEditorResult.failure("AUTH_REQUIRED", "Authenticate and bind the game", 401)
	if _reading: return SdkGameConfigEditorResult.failure("GAME_CONFIG_BUSY", "Configuration read is pending", 409)
	_reading = true
	var generation := _generation
	var result: SdkGameConfigEditorResult = await _protocol.editor(_game, _release)
	if not _scope_current(generation): return SdkGameConfigEditorResult.failure("GAME_CONFIG_CANCELLED", "Configuration scope changed", 409)
	_reading = false
	if not result.ok:
		# A temporary/player identity cannot gain editor access by polling again.
		# A new scope or an explicit successful refresh can discover new access.
		if result.status_code == 403: _poll_denied = true
		_state = GameConfigEditorState.new()
		close_editor()
		changed.emit(state())
		return result
	_poll_denied = false
	var next := result.data.copy()
	if _console_only and (next.can_edit or next.definition != null or next.snapshot != null or not next.applications.is_empty()):
		_state = GameConfigEditorState.new()
		close_editor()
		changed.emit(state())
		return SdkGameConfigEditorResult.failure("CONSOLE_PERMISSION_RESPONSE_INVALID", "Scoped console access cannot include configuration authority or data", 502)
	# A background read can finish after a newer save has already been confirmed.
	if next.can_edit and _state.snapshot != null and next.snapshot.contract_version == _state.snapshot.contract_version and GameConfigSnapshot.newer(_state.snapshot.revision, next.snapshot.revision):
		next.snapshot = _state.snapshot.copy()
	_state = next
	result.data = state()
	if not _state.can_edit:
		_draft.clear()
		_dirty = false
		close_editor()
	elif _draft.is_empty() or not _dirty and _pending == null:
		_draft = _state.snapshot.values.duplicate(true)
		_draft_revision = _state.snapshot.revision
		draft_changed.emit(draft())
	changed.emit(state())
	return result

func set_value(key: String, value: Variant) -> void:
	if not _state.can_edit or saving or _pending != null or not _draft.has(key): return
	_draft[key] = value
	_dirty = true

func reset_defaults() -> void:
	if not _state.can_edit or saving or _pending != null: return
	_draft = _state.definition.defaults()
	_draft_revision = _state.snapshot.revision
	_dirty = true
	draft_changed.emit(draft())

func open_editor() -> void:
	if not _state.can_edit or editor_open or not _scope_current(_generation): return
	editor_open = true
	editor_visibility_changed.emit(true)

func close_editor() -> void:
	if not editor_open: return
	editor_open = false
	editor_visibility_changed.emit(false)

func save() -> SdkGameConfigResult:
	if _pending != null: return await resolve_write()
	if not _state.can_edit or _state.snapshot == null: return SdkGameConfigResult.failure("GAME_CONFIG_FORBIDDEN", "Game owner permission is required", 403)
	if not _state.definition.validates(_draft): return SdkGameConfigResult.failure("GAME_CONFIG_VALUE_INVALID", "Check parameter values")
	_pending = PendingWrite.new()
	_pending.game = _game
	_pending.release = _state.release_id
	_pending.revision = _draft_revision
	_pending.operation = _uuid()
	_pending.values = _draft.duplicate(true)
	_pending.definition = _state.definition.copy()
	return await resolve_write()

## A lost response replays the exact logical operation, never a new edit.
func resolve_write() -> SdkGameConfigResult:
	if saving or _pending == null: return SdkGameConfigResult.failure("GAME_CONFIG_BUSY", "No resolvable write is available", 409)
	if not _state.can_edit: return SdkGameConfigResult.failure("GAME_CONFIG_FORBIDDEN", "Game owner permission is required", 403)
	saving = true
	var generation := _generation
	var pending := _pending
	var result: SdkGameConfigResult = await _protocol.save(pending.game, pending.release, pending.revision, pending.operation, pending.values, pending.definition)
	if not _scope_current(generation): return SdkGameConfigResult.failure("GAME_CONFIG_CANCELLED", "Configuration scope changed", 409)
	saving = false
	if not result.ok:
		if result.status_code in [400, 401, 403, 404, 409]: _pending = null
		if result.status_code in [401, 403]:
			_state = GameConfigEditorState.new()
			close_editor()
		changed.emit(state())
		return result
	_pending = null
	if _state.snapshot == null or not GameConfigSnapshot.newer(_state.snapshot.revision, result.data.revision): _state.snapshot = result.data.copy()
	_draft = _state.snapshot.values.duplicate(true)
	_draft_revision = _state.snapshot.revision
	_dirty = false
	draft_changed.emit(draft())
	changed.emit(state())
	_elapsed = 5.0
	return result

func reload() -> SdkGameConfigEditorResult:
	if _pending != null: return SdkGameConfigEditorResult.failure("GAME_CONFIG_WRITE_UNCONFIRMED", "Resolve the pending save first", 409)
	var result := await refresh()
	if result.ok and _state.can_edit:
		_draft = _state.snapshot.values.duplicate(true)
		_draft_revision = _state.snapshot.revision
		_dirty = false
		draft_changed.emit(draft())
	return result

func history() -> SdkGameConfigHistoryResult:
	if not _state.can_edit: return SdkGameConfigHistoryResult.failure("GAME_CONFIG_FORBIDDEN","Game owner permission is required",403)
	var generation := _generation
	var result: SdkGameConfigHistoryResult = await _protocol.history(_game,_state.release_id,_state.definition)
	if not _scope_current(generation): return SdkGameConfigHistoryResult.failure("GAME_CONFIG_CANCELLED","Configuration scope changed",409)
	return result

func stage_history(snapshot: GameConfigSnapshot) -> void:
	if not _state.can_edit or _pending != null or saving or snapshot.contract_version != _state.definition.contract_version or not _state.definition.validates(snapshot.values): return
	_draft = snapshot.values.duplicate(true)
	_draft_revision = _state.snapshot.revision
	_dirty = true
	draft_changed.emit(draft())

static func _uuid() -> String:
	var bytes := _RandomBytes.bytes_or_fallback(16)
	bytes[6] = (bytes[6] & 15) | 64
	bytes[8] = (bytes[8] & 63) | 128
	var value := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [value.substr(0,8),value.substr(8,4),value.substr(12,4),value.substr(16,4),value.substr(20,12)]
