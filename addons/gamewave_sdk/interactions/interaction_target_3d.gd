## Optional primary interaction, directly under a legacy server entity root.
## The SDK registers and retires it with that entity. Games own rules and effects.
class_name InteractionTarget3D
extends Node3D

## Disabled targets neither offer nor execute an action.
@export var enabled := true
## Strict maximum distance from the authoritative Character to this world-space anchor.
@export var max_distance := 2.0

## Server only, synchronous and side-effect free. Null hides the target for this player.
func _get_offer(_player: GamePlayer, _character: Node3D) -> InteractionOffer:
	return InteractionOffer.available(&"use", &"interaction.use", "Use")

## Server only, outside rollback replay. Recheck business eligibility before mutating.
## Do not await, perform storage I/O or announce an asynchronous task as completed.
## Success confirms a synchronous game effect, not durable saving.
func _interact(_player: GamePlayer, _character: Node3D, _action: StringName) -> SessionResult:
	return SessionResult.failure("INTERACTION_NOT_IMPLEMENTED")

func _configuration_valid() -> bool:
	return is_finite(max_distance) and max_distance > 0.0 and max_distance <= 1000.0
