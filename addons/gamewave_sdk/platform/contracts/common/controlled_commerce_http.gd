extends RefCounted
## Internal dedicated HTTP capability. The normal control result never exposes it.

var base_url: String
var access_token: String
var expires_at: String
var game_id: String
var release_id: String
var user_id: String
var client_instance_id: String
var session_id: String

static func decode(raw: Variant, binding: Dictionary, session: String) -> RefCounted:
	if not raw is Dictionary or raw.size() != 8: return null
	for name: String in ["base_url", "access_token", "expires_at", "game_id", "release_id", "user_id", "client_instance_id", "session_id"]:
		if not raw.get(name) is String or raw[name].is_empty(): return null
	if raw.game_id != binding.get("game_id") or raw.release_id != binding.get("client_release_id") or raw.user_id != binding.get("user_id") or raw.client_instance_id != binding.get("client_instance_id") or raw.session_id != session: return null
	if raw.access_token.to_utf8_buffer().size() > 16384: return null
	for byte: int in raw.access_token.to_utf8_buffer():
		if byte < 33 or byte > 126: return null
	if RegEx.create_from_string("^https://[A-Za-z0-9.-]+(:443)?(/[A-Za-z0-9._~-]+)*/?$").search(raw.base_url) == null or "/../" in raw.base_url or raw.base_url.ends_with("/..") or "/./" in raw.base_url: return null
	if not raw.expires_at.ends_with("Z") or Time.get_unix_time_from_datetime_string(raw.expires_at.trim_suffix("Z").get_slice(".", 0)) <= Time.get_unix_time_from_system(): return null
	var result := new()
	result.base_url = raw.base_url.trim_suffix("/")
	result.access_token = raw.access_token
	result.expires_at = raw.expires_at
	result.game_id = raw.game_id
	result.release_id = raw.release_id
	result.user_id = raw.user_id
	result.client_instance_id = raw.client_instance_id
	result.session_id = raw.session_id
	return result
