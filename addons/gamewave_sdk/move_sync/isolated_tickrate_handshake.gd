extends "res://addons/gamewave_sdk/third_party/netfox/time/network-tickrate-handshake.gd"
## Internal adapter for the isolated Native runtime's immutable project settings.

func _handle_tickrate_mismatch(peer: int, tickrate: int) -> void:
	if mismatch_action != ADJUST or multiplayer.is_server():
		super._handle_tickrate_mismatch(peer, tickrate)
		return
	_logger.info("Local tickrate %dtps differs from tickrate of host at %dtps! Adjusting.", [
		NetworkTime.tickrate, tickrate
	])
	NetworkTime._tickrate = tickrate
