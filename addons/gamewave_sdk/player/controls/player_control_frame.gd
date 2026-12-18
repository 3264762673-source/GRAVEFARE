## Device-independent local input; world movement and camera Euler angles in radians.
class_name PlayerControlFrame
extends RefCounted
## World X/Z movement, retaining analog magnitude.
var move := Vector2.ZERO
## Held run intent.
var run := false
## Held jump intent; the motor owns jump edges.
var jump := false
## Camera yaw and pitch (positive pitch looks up).
var look := Vector2.ZERO
## True for a neutral sample submitted while gameplay is blocked.
var blocked := false
## Actual camera position after obstacle avoidance; presentation only.
var aim_origin := Vector3.ZERO
## Camera forward; an intent, never server hit authority.
var aim_direction := Vector3.FORWARD
