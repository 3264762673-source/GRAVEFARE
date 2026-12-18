extends RefCounted

const PlayerIdentity := preload("res://addons/gamewave_sdk/platform/contracts/common/game_player_identity.gd")

## Internal protocol 2 identity projection shared by controlled host consumers.
## Optional launch metadata is neither identity nor a credential source.
const IDENTITY_FIELDS := ["game_id", "client_release_id", "user_id", "client_instance_id"]

static func read(host: Object) -> Dictionary:
	if not is_instance_valid(host) or not host.has_method("get_protocol") or host.get_protocol() != 2 or not host.has_method("get_launch_context"):
		return {}
	var context: Variant = host.get_launch_context()
	if not context is Dictionary or typeof(context.get("bridge_protocol")) not in [TYPE_INT, TYPE_FLOAT] or context.get("bridge_protocol") != 2:
		return {}
	var binding := {"bridge_protocol": 2}
	for key: String in IDENTITY_FIELDS:
		if typeof(context.get(key)) != TYPE_STRING or RegEx.create_from_string("^[A-Za-z0-9_:-]{1,128}$").search(context[key]) == null:
			return {}
		binding[key] = context[key]
	var identity := PlayerIdentity.decode(context)
	if identity == null: return {}
	binding.merge(identity.fields(), true)
	if context.has("player_identity_protocol"): binding["player_identity_protocol"] = context.player_identity_protocol
	return binding

## Compare only a previously validated projection, preserving its required types.
static func matches(host: Object, binding: Dictionary) -> bool:
	if binding.is_empty() or not is_instance_valid(host) or not host.has_method("get_protocol") or host.get_protocol() != 2 or not host.has_method("get_launch_context"):
		return false
	var context: Variant = host.get_launch_context()
	if not context is Dictionary or typeof(context.get("bridge_protocol")) not in [TYPE_INT, TYPE_FLOAT] or context.get("bridge_protocol") != binding.get("bridge_protocol"): return false
	for key: String in IDENTITY_FIELDS:
		if typeof(context.get(key)) != TYPE_STRING or context.get(key) != binding.get(key): return false
	var previous := PlayerIdentity.decode(binding)
	return previous != null and previous.same_binding(PlayerIdentity.decode(context)) and context.get("player_identity_protocol") == binding.get("player_identity_protocol")
