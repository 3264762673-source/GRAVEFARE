extends InteractionTarget3D
func _get_offer(_player: GamePlayer, _character: Node3D) -> InteractionOffer:
	if get_parent().claims != 0: return null
	return InteractionOffer.available(&"collect", &"pickup.collect", "Collect")

func _interact(_player: GamePlayer, _character: Node3D, action: StringName) -> SessionResult:
	if action != &"collect" or get_parent().claims != 0:
		return SessionResult.failure("GAME_ALREADY_COLLECTED")
	get_parent().claims += 1
	return SessionResult.success({"effect": "collected"})
