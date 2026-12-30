# Internal launch attribution wire boundary. Authority is verified by MPS.
extends RefCounted

## Internal detached metadata owned by the telemetry service.
class Snapshot extends RefCounted:
	var trace_id: String
	var launch_id: String
	var payload: Dictionary
	var proof: String

	func to_wire() -> Dictionary:
		return {"version": 1, "trace_id": trace_id, "launch_id": launch_id,
			"payload": payload.duplicate(true), "proof": proof}

# Only scalar launch dimensions belong in the ordinary observation. Keep
# identity, tokens, capabilities and proof material out of this dictionary.
static func identifier(value: Variant) -> bool:
	return value is String and value.length() <= 128 and not value.contains("gwctx_") \
		and RegEx.create_from_string(r"^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}\z").search(value) != null

static func runtime_app(raw: Variant) -> Dictionary:
	var result := {}
	if not raw is Dictionary: return result
	var control := RegEx.create_from_string("[[:cntrl:]]")
	for key: String in ["project_id", "version_id", "game_id", "release_id", "play_attempt_id",
			"start_session_id", "entry_source", "from_tab", "entry_surface", "app_session_id", "device_id", "trace_id"]:
		if identifier(raw.get(key)): result[key] = raw[key]
	for key: String in ["product", "device_hash", "platform", "client_version", "device_type", "device_brand",
			"device_model", "os_version", "channel", "sys_lang", "app_lang", "network_type", "page_name", "source_page"]:
		var text: Variant = raw.get(key)
		if text is String and text.length() <= 128 and text.to_utf8_buffer().size() <= 128 \
				and not text.is_empty() and not text.contains("gwctx_") and not control.search(text):
			result[key] = text
	if raw.get("client_type") in ["web", "pc_client", "mobile_app"]: result.client_type = raw.client_type
	if raw.get("start_type") in ["solo", "leader", "membership"]: result.start_type = raw.start_type
	# Keep the action with its Host attempt. A trigger alone must not freeze an empty launch.
	var trigger: Variant = raw.get("trigger_type")
	if result.has("play_attempt_id") and trigger is String and trigger in [
			"manual", "auto_attribution_popup", "auto_preview_countdown", "follow", "unknown"]:
		result.trigger_type = trigger
	for key: String in ["start_time", "start_click_time"]:
		var value: Variant = raw.get(key)
		if value is float and value > 0 and value < 1e15 and floor(value) == value: value = int(value)
		if value is int and value > 0 and value < 1000000000000000: result[key] = value
		elif value is String and value.length() <= 15 and RegEx.create_from_string("^[1-9][0-9]{0,14}$").search(value) != null:
			result[key] = value
	return result

static func parse(raw: Variant) -> Snapshot:
	if not raw is Dictionary or raw.get("version") != 1:
		return null
	var id_pattern := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$")
	for key: String in ["trace_id", "launch_id"]:
		if not raw.get(key) is String or id_pattern.search(raw[key]) == null:
			return null
	if not raw.get("payload") is Dictionary or JSON.stringify(raw.payload).to_utf8_buffer().size() > 2048:
		return null
	if not raw.get("proof") is String or not raw.proof.begins_with("gwctx_") or raw.proof.length() > 8192:
		return null
	var result := Snapshot.new()
	result.trace_id = raw.trace_id
	result.launch_id = raw.launch_id
	result.payload = raw.payload.duplicate(true)
	result.proof = raw.proof
	return result
