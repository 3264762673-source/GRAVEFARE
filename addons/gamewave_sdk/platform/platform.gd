extends "res://addons/gamewave_sdk/platform/core/sdk.gd"

# Compatibility Autoload facade; extends the runtime to preserve existing properties, signals, and host override points.

## Create a UI-independent managed session entry. The caller owns the returned
## Node and adds it to the tree before starting it. Transport implementations are
## injected by the game runtime; Platform SDK does not import game transports.
func create_session_entry(options: Dictionary = {}) -> PlatformSessionEntry:
	return preload("res://addons/gamewave_sdk/platform/core/lifecycle/session_entry.gd").new(self, options)

func _world_gameplay_connected() -> bool:
	var state := PlatformSessionEntry.current_transport_state(self)
	if state.is_empty():
		return super._world_gameplay_connected()
	return state == "connected" and net_session.session_id == "world:" + world._current_shard_id()

func _world_gameplay_scope(recovering_only := false) -> String:
	return PlatformSessionEntry._world_gameplay_scope(self, recovering_only)

func _world_gameplay_can_degrade() -> bool:
	return PlatformSessionEntry._world_gameplay_snapshots_fresh(self, super._world_gameplay_connected())
