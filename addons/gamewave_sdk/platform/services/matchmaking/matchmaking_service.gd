class_name PlatformMatchmakingService
extends RefCounted

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")

func enqueue(party_id: String, game_id: String, mode: String, region: String = "local") -> SdkDataResult:
	return SdkResultScript.failure("MATCHMAKING_UNSUPPORTED", "The current multiplayer-service does not provide client quick match", 501, {
		"party_id": party_id,
		"game_id": game_id,
		"mode": mode,
		"region": region,
	})

func watch(match_id: String) -> SdkDataResult:
	return SdkResultScript.failure("MATCHMAKING_UNSUPPORTED", "The current multiplayer-service does not provide client quick-match lookup", 501, {"match_id": match_id})
