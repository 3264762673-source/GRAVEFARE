class_name GameConfigReader
extends Node

signal changed(snapshot: GameConfigSnapshot)
signal unavailable(error: SdkError)
signal stopped()

var _request: Callable
var _generation: int = 0
var _active: bool = false
var _snapshot: GameConfigSnapshot
var _applied_revision: String = ""
var _apply_error: String = ""

func configure(request: Callable) -> void:
	stop()
	_request = request

func snapshot() -> GameConfigSnapshot:
	return _snapshot.copy() if _snapshot != null else null

func get_value(key: String, default_value: Variant = null) -> Variant:
	return _snapshot.values.get(key, default_value) if _snapshot != null else default_value

## Explicit development defaults have no owner authority or backend Watch.
func configure_local_defaults(definition: GameConfigDefinition) -> void:
	configure(Callable())
	if definition != null:
		_accept(GameConfigSnapshot.from_wire({"contract_version": definition.contract_version,
			"revision": "0", "values": definition.defaults()}, definition))

func start() -> SdkGameConfigResult:
	if not _request.is_valid() and _snapshot != null: return SdkGameConfigResult.new(_snapshot.copy())
	if not _request.is_valid(): return SdkGameConfigResult.failure("GAME_CONFIG_UNAVAILABLE", "Runtime configuration is unavailable", 503)
	if _active and _snapshot != null: return SdkGameConfigResult.new(_snapshot)
	if _active: return SdkGameConfigResult.failure("GAME_CONFIG_BUSY", "Initial configuration read is pending", 409)
	_active = true
	var generation := _generation
	var result := _decode(await _request.call("get", {}))
	if generation != _generation or not _active: return SdkGameConfigResult.failure("GAME_CONFIG_CANCELLED", "Runtime was retired", 409)
	if not result.ok:
		_active = false
		return result
	_accept(result.data)
	if generation != _generation or not _active: return SdkGameConfigResult.failure("GAME_CONFIG_CANCELLED", "Runtime was retired during publication", 409)
	_watch.call_deferred(generation)
	return result

func _watch(generation: int) -> void:
	while _active and generation == _generation and is_inside_tree():
		var result := _decode(await _request.call("watch", {"after_revision": _snapshot.revision}))
		if generation != _generation or not _active: return
		if result.ok:
			_accept(result.data)
			if generation != _generation or not _active: return
			if not _applied_revision.is_empty(): await mark_applied(_applied_revision, _apply_error)
		else:
			unavailable.emit(result.error.copy())
			if result.status_code in [401, 403, 404, 409]:
				_active = false
				return
			await get_tree().create_timer(1.0).timeout

func _accept(value: GameConfigSnapshot) -> void:
	if _snapshot != null and (value.contract_version != _snapshot.contract_version or not GameConfigSnapshot.newer(value.revision, _snapshot.revision)): return
	_snapshot = value.copy()
	changed.emit(value.copy())

func mark_applied(revision: String, error_code: String = "") -> SdkResult:
	if not _active or _snapshot == null or not GameConfigSnapshot.valid_revision(revision) or GameConfigSnapshot.newer(revision, _snapshot.revision): return SdkResult.new(409, SdkError.new("GAME_CONFIG_REVISION_INVALID", "Only received revisions can be applied"))
	if not _applied_revision.is_empty() and GameConfigSnapshot.newer(_applied_revision, revision): return SdkResult.new(409, SdkError.new("GAME_CONFIG_REVISION_INVALID", "Applied revisions cannot move backwards"))
	_applied_revision = revision
	_apply_error = error_code
	var generation := _generation
	var response: SdkDataResult = await _request.call("applied", {"revision":revision, "error_code":error_code})
	if generation != _generation: return SdkResult.new(409, SdkError.new("GAME_CONFIG_CANCELLED", "Runtime was retired"))
	return SdkResult.new(response.status_code, response.error)

func stop() -> void:
	_generation += 1
	_active = false
	_snapshot = null
	_applied_revision = ""
	_apply_error = ""
	stopped.emit()

func _exit_tree() -> void:
	stop()

static func _decode(response: SdkDataResult) -> SdkGameConfigResult:
	if not response.ok: return SdkGameConfigResult.new(null,response.status_code,response.error)
	var definition := GameConfigDefinition.from_wire(response.data.get("definition"))
	return SdkGameConfigResult.new(GameConfigSnapshot.from_wire(response.data.get("snapshot"), definition))
