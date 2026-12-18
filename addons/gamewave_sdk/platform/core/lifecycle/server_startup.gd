extends Node

## Tiny first Autoload. It does not preload Platform or game transport classes.
const SocketOwner := preload("res://addons/gamewave_sdk/platform/transport/websocket/startup_socket.gd")
var _owner: RefCounted
var _args: Dictionary[String, String] = {}

func _init() -> void:
	if Engine.is_editor_hint() or OS.has_feature("web") or not "--server" in OS.get_cmdline_user_args():
		return
	if not bool(ProjectSettings.get_setting("platform_sdk/server_startup_wss", true)):
		return
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--") and "=" in argument:
			var pair := argument.substr(2).split("=", true, 1)
			if _args.has(pair[0]): return
			_args[pair[0]] = pair[1]
	if _args.get("deployment-mode", "") != "agones" or _args.get("runtime-lifecycle", "") != "host-managed":
		return
	if not _adopter_supported(): return
	var capability := _read_document(_args.get("server-signaling-capability-file", ""))
	var context := _read_document(_args.get("game-context-file", ""))
	var url := _bound_url(capability, context)
	if url.is_empty(): return
	var certificate := X509Certificate.new()
	var override := str(ProjectSettings.get_setting("network/tls/certificate_bundle_override", ""))
	var roots := OS.get_system_ca_certificates() if override.is_empty() else ""
	if override.is_empty() and roots.is_empty(): return
	var error := certificate.load(override) if not override.is_empty() else certificate.load_from_string(roots)
	# When the OS has no roots, Godot later uses its built-in bundle. Leave
	# that unchanged instead of guessing another early trust store.
	if error != OK: return
	var previous := SocketOwner.current()
	if previous != null: previous.retire()
	_owner = SocketOwner.new()
	Engine.set_meta(SocketOwner.REGISTRY_KEY, _owner)
	_owner.start(url, TLSOptions.client(certificate), _refresh_capability, str(capability.socket_ticket).sha256_text())

func _process(_delta: float) -> void:
	if _owner != null: _owner.reap()

func _exit_tree() -> void:
	if _owner != null:
		_owner.shutdown()
		if SocketOwner.current() == _owner:
			Engine.remove_meta(SocketOwner.REGISTRY_KEY)

func _read_document(path: String) -> Dictionary:
	if path.is_empty(): return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 1048576: return {}
	var value: Variant = JSON.parse_string(file.get_as_text())
	return value if value is Dictionary else {}

func _adopter_supported() -> bool:
	# Build tooling supplies a data resource, not a reverse dependency on a
	# gameplay transport class. An older/downgraded transport has no marker.
	var path := str(ProjectSettings.get_setting("platform_sdk/server_startup_wss_adopter", ""))
	if path.is_empty() or not ResourceLoader.exists(path): return false
	var declaration := ResourceLoader.load(path)
	return declaration != null and declaration.get_meta("platform_startup_socket_protocol", 0) == 1

func _bound_url(capability: Dictionary, context: Dictionary) -> String:
	if capability.get("socket_ticket_single_use") != true or capability.get("role") != "game_server": return ""
	for key in ["game_session_id", "runtime_id", "runtime_generation", "socket_ticket", "signaling_token", "connection_attempt_id", "connection_grant_id", "signaling_version"]:
		if not capability.get(key) is String or str(capability[key]).is_empty(): return ""
	for pair in [["game_session_id", "game-session-id"], ["runtime_id", "runtime-id"], ["runtime_generation", "runtime-generation"]]:
		if capability[pair[0]] != _args.get(pair[1], ""): return ""
	if not context.get("runtime_binding") is Dictionary: return ""
	var binding: Dictionary = context.runtime_binding
	for pair in [["game_session_id", "game-session-id"], ["runtime_id", "runtime-id"], ["provider_allocation_generation", "runtime-generation"]]:
		if str(binding.get(pair[0], "")) != _args.get(pair[1], ""): return ""
	var epoch: Variant = binding.get("runtime_epoch")
	if not (epoch is int or epoch is float) or float(epoch) < 1.0 or float(epoch) != floorf(float(epoch)) \
		or str(int(epoch)) != _args.get("runtime-epoch", ""): return ""
	for key in ["allocation_id", "hosting_runtime_id", "allocation_attempt_id", "release_id", "release_seal_id", "release_seal_digest"]:
		if not binding.get(key) is String or str(binding[key]).is_empty(): return ""
	if str(context.get("assignment_digest", "")) != _args.get("assignment-digest", "") or _args.get("assignment-digest", "").is_empty(): return ""
	var project_id := str(ProjectSettings.get_setting("platform_sdk/game_id", ""))
	if project_id.is_empty() or context.get("game_id") != project_id: return ""
	var base := str(_args.get("control-plane-url", "")).strip_edges().trim_suffix("/")
	if not base.begins_with("https://"): return ""
	return "wss://%s/v1/ws?format=json&ticket=%s" % [base.trim_prefix("https://"), str(capability.socket_ticket).uri_encode()]

func _refresh_capability(timeout: float) -> Dictionary:
	var platform := get_node_or_null("/root/Platform")
	if platform == null or platform.get("runtime_server") == null:
		return {"ok": false, "error": {"code": "RUNTIME_UNAVAILABLE", "message": "Runtime is unavailable"}}
	var runtime: Node = platform.runtime_server
	for pair in [["game_session_id", "game-session-id"], ["runtime_id", "runtime-id"]]:
		if str(runtime.context.get(pair[0], "")) != _args.get(pair[1], ""):
			return {"ok": false, "error": {"code": "RUNTIME_BINDING_CHANGED", "message": "Runtime changed during startup"}}
	if runtime.context.get("game_context_file") != _args.get("game-context-file", ""):
		return {"ok": false, "error": {"code": "RUNTIME_BINDING_CHANGED", "message": "Runtime context file changed"}}
	var result: RefCounted = await runtime.refresh_server_signaling_capability(timeout)
	return result.to_wire()
