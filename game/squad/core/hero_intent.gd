class_name HeroIntent
extends RefCounted
## What a squad hero wants to do this tick. SquadHero reads only this object; input layers
## (keyboard and mouse, touch, BotBrain, test scripts) write it. One writer at a time:
## SquadHero.input_owner names it. Players and AI teammates use the same class and rules.

## Strafe (x, right positive) and forward (y, forward positive), relative to the hero's
## camera_basis. Length is clamped to 1 by the hero.
var move: Vector2 = Vector2.ZERO
## Accumulated look delta in radians since the last physics tick: x > 0 turns right, y > 0 looks
## down. The hero consumes it into view_yaw / view_pitch and zeroes it every tick.
var look: Vector2 = Vector2.ZERO
## World point under the crosshair (camera ray hit). AI writes it directly. Vector3.ZERO means
## "not set": the hero then aims along its view direction.
var aim_point: Vector3 = Vector3.ZERO
## Primary attack, held (auto-fire / combo while held).
var primary: bool = false
## Interact held (reviving a downed ally needs 3 s of holding).
var interact: bool = false

# One-shot requests: the writer sets them, the hero clears them after each physics tick.
var secondary_pressed: bool = false
var mobility_pressed: bool = false
var utility_pressed: bool = false
var burst_pressed: bool = false
var jump_pressed: bool = false
var interact_pressed: bool = false


## Release everything; used when the controller changes hands or gameplay input is blocked.
func clear() -> void:
	move = Vector2.ZERO
	look = Vector2.ZERO
	primary = false
	interact = false
	clear_one_shots()


func clear_one_shots() -> void:
	secondary_pressed = false
	mobility_pressed = false
	utility_pressed = false
	burst_pressed = false
	jump_pressed = false
	interact_pressed = false
