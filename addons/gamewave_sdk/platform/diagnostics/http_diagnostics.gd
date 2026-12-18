extends RefCounted
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
## Explicit SDK configuration for HTTP diagnostics, independent of recovery.

static func is_enabled() -> bool:
	return bool(ProjectSettings.get_setting("platform_sdk/http_diagnostics", false)) or OS.get_environment("GAMEWAVE_HTTP_DIAGNOSTICS") == "1" \
		or SdkLog.is_enabled(SdkLog.Level.TRACE, "http")
