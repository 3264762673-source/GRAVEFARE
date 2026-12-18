extends RefCounted

## Internal tool boundary for CLI-authenticated release Web local sessions.
## A CLI bootstrap registers only after validating its one-time host delivery and
## establishing the real platform session. No game option enables this path.
const KEY := &"_gamewave_local_development"
const CapabilityLaunch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const CapabilitySnapshot := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_snapshot.gd")
const WebHostSession := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host_session.gd")

## Internal authorization binding owned by the authenticated Platform instance.
class Lease extends RefCounted:
	var generation: int
	var user: String
	var instance: String
	var session: String
	var nonce: String
	var game: String
	var local: String

## Registers a CLI-validated launch after the real session identity is available.
static func configure(platform: Node, context: Dictionary) -> SdkDataResult:
	var denied := SdkDataResult.failure("DEV_LOCAL_AUTH_INVALID", "Local development authorization does not match this host session")
	if not OS.has_feature("web") or not _explicit_local(): return denied
	if platform == null or platform.auth == null or platform.sdk_config == null: return denied
	var nonce: Variant = context.get("nonce")
	var local: Variant = context.get("local")
	var expires: Variant = context.get("expires_at")
	if not nonce is String or nonce.is_empty() or not local is String: return denied
	if not (local.begins_with("http://127.0.0.1:") or local.begins_with("http://localhost:")): return denied
	if not (expires is float or expires is int) or expires <= Time.get_unix_time_from_system() or expires > Time.get_unix_time_from_system() + 310: return denied
	var managed := CapabilityLaunch.is_configured()
	if managed:
		var trusted := CapabilityLaunch.context()
		for key: String in ["generation", "capability_abi", "game_id", "release_id", "client_instance_id", "realtime_session_id", "nonce", "local", "principal"]:
			if not trusted.has(key) or context.get(key) != trusted[key]: return denied
	for key: String in (["source"] if managed else ["dev_token", "source"]):
		if not context.get(key) is String or context[key].is_empty(): return denied
	if context.get("game_id") != platform.sdk_config.game_id or platform.sdk_config.base_url != local + "/__dev/platform": return denied
	if context.get("release_id") != "r_dev_" + nonce or _argument("session-id") != "local-" + nonce or _argument("room") != nonce: return denied
	var auth: RefCounted = platform.auth
	if not auth.realtime_token_host_supplied or auth.realtime_session_id.is_empty() or not _live(auth): return denied
	if not _host_matches(auth, platform.sdk_config.game_id, local, nonce): return denied
	if context.get("realtime_session_id") != auth.realtime_session_id or context.get("client_instance_id") != auth.client_instance_id: return denied
	var principal: Variant = context.get("principal")
	if not principal is Dictionary or principal.get("user_id", "") == "" or principal.get("user_id") != auth.principal.get("user_id") or principal.get("client_instance_id") != auth.client_instance_id: return denied
	var lease := Lease.new()
	lease.generation = auth.generation
	lease.user = principal.user_id
	lease.instance = auth.client_instance_id
	lease.session = auth.realtime_session_id
	lease.nonce = nonce
	lease.game = platform.sdk_config.game_id
	lease.local = local
	platform.set_meta(KEY, lease)
	return SdkDataResult.success()

## Returns local admission identity only while the registered binding is current.
static func credential(platform: Node) -> Dictionary:
	if not OS.has_feature("web") or not _explicit_local() or platform == null or not platform.has_meta(KEY): return {}
	var lease: Lease = platform.get_meta(KEY, null) as Lease
	if lease == null or platform.auth == null: return {}
	var auth: RefCounted = platform.auth
	if auth.generation != lease.generation or not auth.realtime_token_host_supplied or not _live(auth): return {}
	if auth.realtime_session_id != lease.session or auth.client_instance_id != lease.instance or auth.principal.get("user_id") != lease.user: return {}
	if platform.sdk_config == null or platform.sdk_config.game_id != lease.game or platform.sdk_config.base_url != lease.local + "/__dev/platform": return {}
	if auth.principal.get("client_instance_id") != lease.instance: return {}
	if _argument("session-id") != "local-" + lease.nonce or _argument("room") != lease.nonce: return {}
	if not _host_matches(auth, lease.game, lease.local, lease.nonce): return {}
	return {"local_user_id": lease.user, "local_client_instance_id": lease.instance}

# Read the existing Web Host port synchronously: Auth can remain live between
# browser retirement and WebHostSession's next lifecycle poll.
static func _host_matches(auth: RefCounted, game: String, local: String, nonce: String) -> bool:
	var host: Dictionary
	if CapabilityLaunch.is_configured():
		host = CapabilityLaunch.context()
		var snapshot := CapabilitySnapshot.new("lifecycle.state")
		var state := snapshot.current()
		snapshot.close()
		if state.get("retired", false) or state.get("exit_requested", false): return false
	else:
		var status := WebHostSession._read("host.status")
		if status.get("available") != true or status.get("retired", false) or status.get("exit_requested", false): return false
		host = WebHostSession.read_context()
		var revision: Variant = status.get("revision")
		var observed: Variant = host.get("host_revision")
		if not (revision is int or revision is float) or not (observed is int or observed is float) or observed != revision: return false
	var binding := {"host_protocol": "gw.host/v2", "game_id": game, "release_id": "r_dev_" + nonce,
		"local": local, "nonce": nonce, "base_url": local + "/__dev/platform",
		"realtime_session_id": auth.realtime_session_id, "client_instance_id": auth.client_instance_id}
	for key: String in binding:
		if not host.get(key) is String or host[key] != binding[key]: return false
	var principal: Variant = host.get("principal")
	if not principal is Dictionary or not principal.get("user_id") is String or not principal.get("client_instance_id") is String: return false
	return principal.user_id == auth.principal.get("user_id") and principal.client_instance_id == auth.client_instance_id

static func _live(auth: RefCounted) -> bool:
	if auth.has_method("has_controlled_host") and auth.has_controlled_host():
		return auth.has_controlled_session()
	return auth.seconds_until_expiry() > 0.0

static func _explicit_local() -> bool:
	var args := OS.get_cmdline_user_args()
	return "--local-direct" in args and "--local-platform" in args and "--server" not in args and _argument("transport") == "webrtc"

static func _argument(key: String) -> String:
	var prefix := "--" + key + "="
	for value: String in OS.get_cmdline_user_args():
		if value.begins_with(prefix): return value.substr(prefix.length())
	return ""
