@tool
class_name SyncPolicy
extends Resource

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.

## Purpose presets for typed entities. Registration freezes the selected policy.
enum Mode { PLAYER_MOTION, SERVER_MOTION, SERVER_STATE }

@export var mode: Mode = Mode.PLAYER_MOTION


static func player_motion() -> SyncPolicy:
	return _for_mode(Mode.PLAYER_MOTION)


static func server_motion() -> SyncPolicy:
	return _for_mode(Mode.SERVER_MOTION)


static func server_state() -> SyncPolicy:
	return _for_mode(Mode.SERVER_STATE)


static func _for_mode(value: Mode) -> SyncPolicy:
	var policy := SyncPolicy.new()
	policy.mode = value
	return policy


func copy() -> SyncPolicy:
	return _for_mode(mode)


func _valid() -> bool:
	return mode in [Mode.PLAYER_MOTION, Mode.SERVER_MOTION, Mode.SERVER_STATE]
