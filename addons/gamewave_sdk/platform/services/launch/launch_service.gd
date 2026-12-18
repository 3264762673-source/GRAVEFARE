class_name PlatformLaunchService
extends RefCounted

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")

func prepare(game_id: String, mode: String = "single", region: String = "local") -> SdkDataResult:
	return SdkResultScript.failure("LAUNCH_UNSUPPORTED", "The current multiplayer-service does not provide a client Launch Prepare API", 501, {
		"game_id": game_id,
		"mode": mode,
		"region": region,
	})
