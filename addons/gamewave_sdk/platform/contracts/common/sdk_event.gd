extends RefCounted

static func public_context(context: Dictionary) -> Dictionary:
	var safe := {}
	# Union of both sides: main's list plus the keys client telemetry needs
	# (`environment`, `session_id`).
	for key in ["source", "game_id", "release_id", "mode", "region", "environment", "entry_mode", "room_id", "game_session_id", "session_id", "player_id", "world_shard_id", "runtime_kind", "channel", "entry_source"]:
		if context.has(key):
			safe[key] = str(context[key])
	if context.has("expected_runtime_epoch"):
		var epoch: Variant = context.expected_runtime_epoch
		var raw_routed: Variant = context.get("map_routing", false)
		var raw_wake: Variant = context.get("wake_if_dormant", false)
		var allow_zero_epoch: bool = (raw_routed is bool and raw_routed) and (raw_wake is bool and not raw_wake)
		var min_epoch := 0 if allow_zero_epoch else 1
		safe["expected_runtime_epoch"] = int(epoch) if (epoch is int or epoch is float) and is_finite(float(epoch)) and epoch >= min_epoch and epoch <= 9007199254740991 and float(epoch) == floor(float(epoch)) else -1
	if context.has("wake_if_dormant"):
		# Retain an invalid sentinel for rejection without copying arbitrary payloads.
		safe["wake_if_dormant"] = context.wake_if_dormant if context.wake_if_dormant is bool else null
	if context.has("map_routing"):
		safe["map_routing"] = context.map_routing if context.map_routing is bool else null
	if context.has("world_rejoin"):
		safe["world_rejoin"] = context.world_rejoin if context.world_rejoin is bool else null
	if context.has("shard_policy"):
		safe["shard_policy"] = str(context.shard_policy)
	for key in ["network_region_id", "directory_version"]:
		if context.has(key): safe[key] = str(context[key])
	if context.has("network_region_protocol_version"):
		safe["network_region_protocol_version"] = context.network_region_protocol_version
	return safe

static func create(type: String, properties: Dictionary, context: Dictionary, sequence: int) -> Dictionary:
	return {"type": type, "properties": properties.duplicate(true), "context": public_context(context), "sequence": sequence}
