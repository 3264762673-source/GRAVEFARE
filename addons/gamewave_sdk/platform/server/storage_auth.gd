extends Node

const Result := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")
const DeveloperCredential := preload("res://addons/gamewave_sdk/platform/server/developer_credential.gd")
const HostProxy := preload("res://addons/gamewave_sdk/platform/server/host_proxy_control.gd")
var base_url := ""
var game_id := ""
var kind := ""
var _token := ""
var _developer: DeveloperCredential

func configure_managed(url: String, game_context: Dictionary) -> SdkDataResult:
	if _developer != null:
		_developer.reset()
	base_url = url.strip_edges().trim_suffix("/")
	_token = ""
	game_id = str(game_context.get("game_id", ""))
	kind = "assignment"
	if game_context.has("control_mode"):
		# A proxy runtime never receives or falls back to upstream credentials.
		kind = "host_proxy"
		base_url = ""
		var protocol: Variant = game_context.get("storage_proxy_protocol")
		if game_context.get("control_mode") != HostProxy.MODE or typeof(protocol) not in [TYPE_INT, TYPE_FLOAT] or protocol != 1:
			return Result.failure("STORAGE_UNSUPPORTED", "Host does not support the Storage proxy protocol")
		for field: String in ["game_id", "release_id", "storage_namespace", "local_control_url", "local_control_bearer"]:
			if not game_context.get(field) is String:
				return Result.failure("STORAGE_UNSUPPORTED", "Host Storage binding is malformed")
		if game_id.is_empty():
			return Result.failure("STORAGE_UNSUPPORTED", "Host Storage game binding is missing")
		var binding := RuntimeBinding.from_wire(game_context.get("runtime_binding"))
		var proxy := HostProxy.new()
		if binding == null or not binding.is_complete() or game_context.release_id != binding.release_id or not proxy.configure(game_context):
			return Result.failure("STORAGE_UNSUPPORTED", "Host Storage binding is invalid")
		base_url = game_context.local_control_url + "/local/v1/data"
		var proxy_target := _validate_target(base_url, game_id, true)
		if not proxy_target.ok: return proxy_target
		_token = game_context.local_control_bearer
		return Result.success()
	var target := _validate_target(base_url, game_id, true)
	if not target.ok: return target
	# Reuse the host assignment channel already used by runtime authorization.
	_token = OS.get_environment("GAMEWAVE_RUNTIME_ASSIGNMENT_TOKEN").strip_edges()
	if _token.is_empty():
		return Result.failure("UNAUTHENTICATED", "Host assignment credential is unavailable")
	return Result.success()

func configure_local_development(url: String, id: String, cli_path: String) -> SdkDataResult:
	kind = "developer"
	_token = ""
	base_url = url.strip_edges().trim_suffix("/")
	game_id = id.strip_edges()
	var target := _validate_target(base_url, game_id)
	if not target.ok:
		if _developer != null:
			_developer.reset()
		return target
	if _developer == null:
		_developer = DeveloperCredential.new()
		add_child(_developer)
	var configured := _developer.configure(base_url, cli_path)
	if not configured.ok and configured.error.code == "DEVELOPER_CREDENTIAL_CONFIGURATION_MISSING":
		return Result.failure("STORAGE_CONFIGURATION_MISSING", configured.error.message)
	return configured

static func _validate_target(url: String, id: String, managed_target: bool = false) -> SdkDataResult:
	if id.is_empty(): return Result.failure("STORAGE_CONFIGURATION_MISSING", "Bind platform_sdk/game_id (or managed game context)")
	if url.is_empty(): return Result.failure("STORAGE_CONFIGURATION_MISSING", "Configure the runtime control_plane_url or platform_sdk/base_url")
	if url.contains("@") or url.contains("?") or url.contains("#") or RegEx.create_from_string("\\s").search(url) != null or not ((managed_target and RegEx.create_from_string("^https?://[^/]+(/.*)?$").search(url) != null) or RegEx.create_from_string("^https://[^/]+(/.*)?$").search(url) != null or RegEx.create_from_string("^http://(127\\.0\\.0\\.1|localhost|\\[::1\\])(:[0-9]+)?$").search(url) != null):
		return Result.failure("INVALID_ARGUMENT", "Use a safe platform URL without credentials, query or fragment; local HTTP must be loopback")
	return Result.success()

func credential() -> SdkDataResult:
	if kind in ["assignment", "host_proxy"]:
		if _token.is_empty():
			return Result.failure("UNAUTHENTICATED", "Local Host capability is unavailable" if kind == "host_proxy" else "Assignment credential is unavailable")
		return Result.success({"token": _token, "kind": kind})
	if kind != "developer" or _developer == null:
		return Result.failure("STORAGE_UNSUPPORTED", "Cloud Storage is not configured")
	var result := await _developer.credential()
	return Result.success({"token": result.data.token, "kind": "developer"}) if result.ok else result

func invalidate_local() -> void:
	if kind == "developer" and _developer != null:
		_developer.invalidate()

func _exit_tree() -> void:
	_token = ""
