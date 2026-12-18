class_name PlatformAssetService
extends RefCounted

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")

func get_manifest(game_id: String) -> SdkDataResult:
	return SdkResultScript.failure("ASSET_MANIFEST_UNSUPPORTED", "The current multiplayer-service does not provide a client asset Manifest API", 501, {"game_id": game_id})

func prefetch(game_id: String, release_id: String, paths: Array = []) -> SdkDataResult:
	return SdkResultScript.failure("ASSET_PREFETCH_UNSUPPORTED", "The current multiplayer-service does not provide a client asset prefetch API", 501, {
		"game_id": game_id,
		"release_id": release_id,
		"paths": paths,
	})
