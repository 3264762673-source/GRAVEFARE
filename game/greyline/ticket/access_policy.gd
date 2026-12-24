extends RefCounted
## All chapters use the same platform decision. A bookmark, a subscription
## response and a local preview are never proof of hosted play access.


func check(_stage: String) -> bool:
	return await GameWave.reach_checkpoint()


func rehearsal() -> bool:
	return false


func offers_plus() -> bool:
	# Only the paid client edition opts into this additional Host capability.
	# The World authoring project uses an older SDK without this public method.
	var sdk: Script = GameWave
	return (
			ProjectSettings.get_setting("gamewave/offer_platform_plus", false) == true
			and sdk.has_method(&"open_plus_subscription_dialog")
	)


func request_plus() -> String:
	if not offers_plus():
		return "unavailable"
	# This must be called directly by a player's button press. Platform pricing
	# and confirmation stay inside the Host. Never retry a payment here.
	var sdk: Script = GameWave
	var reply: Dictionary = await sdk.call(&"open_plus_subscription_dialog")
	return str(reply.get("status", "unavailable"))
