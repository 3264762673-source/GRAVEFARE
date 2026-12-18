class_name PlatformBenchmarkService
extends RefCounted

const SdkResultScript := preload("res://addons/gamewave_sdk/platform/contracts/common/sdk_data_result.gd")

func mark(name: String, value: float = 1.0, properties: Dictionary = {}) -> SdkDataResult:
	var payload := properties.duplicate(true)
	payload["name"] = name
	payload["value"] = value
	return SdkResultScript.failure("BENCHMARK_UNSUPPORTED", "The current multiplayer-service does not provide a client Benchmark API", 501, payload)
