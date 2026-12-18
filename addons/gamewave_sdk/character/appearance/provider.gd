## Installed game extension. The game validates parameters and owns its assets.
class_name CharacterProvider
extends Node3D
## Called once with the description's parameters before the node enters the tree. Return [constant OK] to accept; any other value rejects the appearance. The base class returns [constant ERR_UNAVAILABLE].
func configure(_parameters: Dictionary) -> Error: return ERR_UNAVAILABLE
## Starts the motion [param _action] (without the [code]gw:[/code] prefix). Only called for motions where [method supports_motion] returned true.
func play_motion(_action: String) -> void: pass
## Receives the current travel speed in units per second.
func set_movement_speed(_speed: float) -> void: pass
## Returns the attachment node for [param _slot], or null.
func get_socket(_slot: String) -> Node3D: return null

## Returns whether [param _action] (without the [code]gw:[/code] prefix) can be played. The base class returns false.
func supports_motion(_action: String) -> bool: return false
## Seeks the current motion to [param _seconds].
func seek_motion(_seconds: float) -> void: pass
