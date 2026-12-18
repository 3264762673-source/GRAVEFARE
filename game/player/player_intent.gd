class_name PlayerIntent
extends RefCounted
## What the player wants to do this tick. Gameplay reads only this object; input layers
## (keyboard and mouse, touch, test scripts) write it. One writer at a time (FpsPlayer.input_owner).

## Strafe (x, right positive) and forward (y, forward positive), length <= 1.
var move: Vector2 = Vector2.ZERO
## Accumulated look delta in radians since the last physics tick: x = yaw left/right, y = pitch.
## Positive x turns right, positive y looks down. The player consumes and clears it every tick.
var look: Vector2 = Vector2.ZERO
var sprint: bool = false
var fire: bool = false
var aim: bool = false
## V2 defence (docs/design_v2.md §16.1): held block (Q). Pressing it opens the parry window.
var block: bool = false

# One-shot requests: the writer sets them, gameplay clears them after handling.
var fire_pressed: bool = false
var jump: bool = false
## V2 defence: dodge request (Space in V2 missions; classic chapters keep Space = jump).
var dodge: bool = false
var reload: bool = false
var melee: bool = false
var kick: bool = false
var interact: bool = false
var overclock: bool = false
## 1..6 selects a weapon slot; 0 means no request.
var weapon_slot: int = 0
## +1 next weapon, -1 previous weapon, 0 no request.
var weapon_cycle: int = 0


## Release everything, used when the controller changes hands or gameplay is blocked.
func clear() -> void:
	move = Vector2.ZERO
	look = Vector2.ZERO
	sprint = false
	fire = false
	aim = false
	block = false
	clear_one_shots()


func clear_one_shots() -> void:
	fire_pressed = false
	jump = false
	dodge = false
	reload = false
	melee = false
	kick = false
	interact = false
	overclock = false
	weapon_slot = 0
	weapon_cycle = 0
