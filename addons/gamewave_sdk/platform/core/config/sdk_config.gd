extends Resource

const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")

const GAME_ID_SETTING := "platform_sdk/game_id"

## Release capability names per SDK transport kind, kept local so the config
## layer does not depend on the connection service.
const CAPABILITY_BY_TRANSPORT_KIND := {
	"raw_websocket": ["ws", "wss"],
	"webrtc": ["webrtc"],
	"enet": ["udp"],
}
const TRANSPORT_KIND_BY_SCRIPT_SUFFIX := {
	"/webrtc_transport.gd": "webrtc",
	"/enet_transport.gd": "enet",
}

@export var base_url := "http://127.0.0.1:9900"
@export var telemetry_base_url := ""
## Opt-in anonymous Web pool warming while waiting for the first login.
@export var login_connection_warmup := false
## Optional canonical HTTPS origin of the dedicated lobby H2 gateway.
## Empty keeps the original endpoint; only the Web player socket may opt in.
@export var lobby_gateway_base_url := ""
## Default user installation; unified launch configuration can override it.
## Never discover an executable through PATH.
@export var gamewave_cli_path := default_gamewave_cli_path()
@export var mode := "multiplayer"
@export var region := "local"
## Optional telemetry label. Deployment environment is independent of matchmaking region.
@export var environment := ""
@export var entry_mode := "auto"
@export var room_id := ""
@export var game_session_id := ""
@export var auto_connect_transport := false
@export_range(0.05, 60.0) var transport_connect_timeout := 10.0
@export var transport_script: Script
@export var transport_options: Dictionary = {}
## Optional per-kind transport implementations (transport kind -> Script). It
## lets one client declare several capabilities and still receive the matching
## script for whichever transport the grant selects.
@export var transport_scripts: Dictionary = {}

class GameBinding extends RefCounted:
	var game_id := ""
	var error_code := ""

var _bound_game_id := ""
var _binding_failure := ""

## The project game ID is bound once; runtime input cannot replace it.
var game_id: String:
	get:
		return _bound_game_id

func _init() -> void:
	var project_id := _read_project_game_id()
	if OS.has_feature("web"):
		const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
		if Launch.is_unsupported_host():
			_binding_failure = Launch.unsupported_host_code()
		else:
			var raw: Variant = Launch.context() if Launch.view() != null else _WebHost.call_json("host.snapshot", {})
			var binding := _fixed_binding(project_id, raw)
			_bound_game_id = binding.game_id
			_binding_failure = binding.error_code
	else:
		_bound_game_id = project_id

static func default_gamewave_cli_path() -> String:
	var home := OS.get_environment("USERPROFILE" if OS.get_name() == "Windows" else "HOME")
	if home.is_empty():
		return ""
	var executable := "gamewave_cli.exe" if OS.get_name() == "Windows" else "gamewave_cli"
	return home.path_join(".local/bin").path_join(executable)

static func from_project() -> Resource:
	var config := load("res://addons/gamewave_sdk/platform/core/config/sdk_config.gd").new() as Resource
	for key in [
		"base_url", "telemetry_base_url", "login_connection_warmup", "lobby_gateway_base_url", "gamewave_cli_path", "mode", "region", "environment", "entry_mode", "room_id", "game_session_id",
		"auto_connect_transport", "transport_connect_timeout",
	]:
		config.set(key, ProjectSettings.get_setting("platform_sdk/%s" % key, config.get(key)))
	return config

## Validate launch input against the authoritative project binding.
func validate_binding(context: Dictionary, options: Dictionary) -> SdkDataResult:
	if not _binding_failure.is_empty():
		if _binding_failure == "HOST_ABI_INVALID":
			return _binding_error(_binding_failure, "The GameWave host launch view is invalid.")
		return _binding_error(_binding_failure, "Trusted Web identity is unavailable or conflicts with the artifact")
	if _bound_game_id == "":
		return _binding_error("GAME_ID_NOT_BOUND", "Project setting platform_sdk/game_id is not configured")

	for source in [context, options]:
		var mismatch := _validate_source_binding(source)
		if not mismatch.ok:
			return mismatch
	return SdkDataResult.success({"game_id": _bound_game_id})

func resolve(context: Dictionary, options: Dictionary) -> Dictionary:
	var binding := validate_binding(context, options)
	var resolved := context.duplicate(true)
	resolved.merge(options, true)
	for key in ["game_id", "mode", "region", "entry_mode", "room_id", "game_session_id"]:
		if key == "game_id":
			# Runtime input validates but never replaces the project binding.
			resolved[key] = _bound_game_id
			continue
		if str(resolved.get(key, "")) == "":
			var fallback := str(context.get(key, ""))
			resolved[key] = fallback if fallback != "" else get(key)
	resolved["auto_connect_transport"] = bool(resolved.get("auto_connect_transport", auto_connect_transport))
	resolved["transport_connect_timeout"] = clampf(float(resolved.get("transport_connect_timeout", transport_connect_timeout)), 0.05, 60.0)
	if resolved.get("transport_script", null) == null:
		resolved["transport_script"] = transport_script
	var configured_transport_scripts: Variant = resolved.get("transport_scripts", transport_scripts)
	resolved["transport_scripts"] = configured_transport_scripts.duplicate(true) if configured_transport_scripts is Dictionary else {}
	var configured_transport_options: Variant = resolved.get("transport_options", transport_options)
	resolved["transport_options"] = configured_transport_options.duplicate(true) if configured_transport_options is Dictionary else {}
	var configured_supported_transports: Variant = resolved.get("supported_transports", [])
	if configured_supported_transports is Array and not configured_supported_transports.is_empty():
		resolved["supported_transports"] = _string_array(configured_supported_transports)
	else:
		resolved["supported_transports"] = _infer_supported_transports(resolved)
	if str(resolved.get("entry_mode", "")) in ["", "auto"]:
		var context_entry := str(context.get("entry_mode", ""))
		resolved["entry_mode"] = context_entry if context_entry not in ["", "auto"] else ("room_join" if str(resolved.get("room_id", "")) != "" else "lobby")
	if str(resolved.get("mode", "")) == "":
		resolved["mode"] = "multiplayer"
	resolved["multiplayer"] = resolved.get("entry_mode") != "single"
	resolved["_game_id_binding"] = binding
	return resolved

## Decode only the engine-provided snapshot. URL/query values and ordinary
## caller options can validate a binding, but cannot choose another game.
static func _fixed_binding(project_id: String, context: Variant) -> GameBinding:
	var binding := GameBinding.new()
	if not context is Dictionary or context.get("host_protocol", "") != "gw.host/v2" or context.get("security_level", "") != "hardened-v1":
		binding.error_code = "GAME_CONTEXT_UNAVAILABLE"
		return binding
	var candidate: Variant = context.get("game_id")
	if not candidate is String or candidate in [".", ".."] or RegEx.create_from_string("^[A-Za-z0-9_.:-]{1,128}\\z").search(candidate) == null:
		binding.error_code = "GAME_CONTEXT_UNAVAILABLE"
		return binding
	var fs: Variant = context.get("fs_context")
	if not fs is Dictionary or fs.get("game_id", "") != candidate or str(context.get("release_id", "")).is_empty() or str(context.get("client_instance_id", "")).is_empty() or fs.get("client_instance_id", "") != context.client_instance_id:
		binding.error_code = "GAME_CONTEXT_UNAVAILABLE"
		return binding
	if not project_id.is_empty() and project_id != candidate:
		binding.error_code = "GAME_ID_MISMATCH"
		return binding
	binding.game_id = candidate
	return binding

static func _read_project_game_id() -> String:
	return str(ProjectSettings.get_setting(GAME_ID_SETTING, "")).strip_edges()

func _validate_source_binding(source: Dictionary) -> SdkDataResult:
	for candidate in _candidate_game_ids(source):
		if candidate != _bound_game_id:
			return _binding_error("GAME_ID_MISMATCH", "Runtime game_id does not match the project binding")
	return SdkDataResult.success()

func _candidate_game_ids(source: Dictionary) -> Array:
	var candidates: Array = []
	var direct := _string_value(source.get("game_id", ""))
	if direct != "":
		candidates.append(direct)
	var nested: Variant = source.get("lobby_options", {})
	if nested is Dictionary:
		var nested_game_id := _string_value(nested.get("game_id", ""))
		if nested_game_id != "":
			candidates.append(nested_game_id)
	return candidates

func _string_value(value: Variant) -> String:
	if value == null:
		return ""
	return str(value).strip_edges()

func _binding_error(code: String, message: String) -> SdkDataResult:
	return SdkDataResult.failure(code, message)

static func _infer_supported_transports(config: Dictionary) -> Array:
	var scripts: Variant = config.get("transport_scripts", {})
	if scripts is Dictionary and not scripts.is_empty():
		var declared: Array = []
		for kind in scripts:
			var mapped: Variant = CAPABILITY_BY_TRANSPORT_KIND.get(str(kind), [])
			if mapped is Array:
				for capability in mapped:
					if not declared.has(capability):
						declared.append(capability)
		if not declared.is_empty():
			return declared
	var transport_kind := str(config.get("transport_kind", "")).strip_edges().to_lower()
	if transport_kind == "":
		var script: Variant = config.get("transport_script", null)
		if script is Script:
			transport_kind = _transport_kind_for_script(script)
	if transport_kind in ["enet", "udp"]:
		return ["udp"]
	if transport_kind == "webrtc":
		return ["webrtc"]
	return ["ws", "wss"]

static func _transport_kind_for_script(script: Script) -> String:
	var path := str(script.resource_path).to_lower()
	for suffix in TRANSPORT_KIND_BY_SCRIPT_SUFFIX:
		if path.ends_with(suffix):
			return TRANSPORT_KIND_BY_SCRIPT_SUFFIX[suffix]
	return ""

static func _string_array(value: Variant) -> Array:
	var output: Array = []
	if value is Array:
		for item in value:
			var normalized := str(item).strip_edges().to_lower()
			if normalized != "" and not output.has(normalized):
				output.append(normalized)
	return output
