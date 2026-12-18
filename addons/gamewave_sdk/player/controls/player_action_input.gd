## Frozen local action edge. Server acceptance uses the game's existing action channel.
class_name PlayerActionInput
extends RefCounted
## Action edge; cancellation must never commit a release-to-fire action.
enum Phase {
	## A fresh admitted press.
	PRESSED,
	## All sources released normally.
	RELEASED,
	## Focus, binding or Character lifetime invalidated the press.
	CANCELED,
}
## InputMap name, independent of animation names.
var action: StringName
## Edge being delivered.
var phase: Phase
## Camera yaw/pitch at this edge.
var look := Vector2.ZERO
## Presentation ray origin, untrusted by the server.
var aim_origin := Vector3.ZERO
## Presentation ray direction, untrusted by the server.
var aim_direction := Vector3.FORWARD
