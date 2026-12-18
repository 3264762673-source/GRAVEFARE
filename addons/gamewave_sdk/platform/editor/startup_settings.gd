extends RefCounted

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const KEY := "autoload/PlatformStartup"
const PATH := "*res://addons/gamewave_sdk/platform/core/lifecycle/server_startup.gd"

static func install() -> bool:
	var platform: String = ProjectSettings.get_setting("autoload/Platform", "")
	if not platform.is_empty() and platform != "*res://addons/gamewave_sdk/platform/platform.gd":
		return false
	if ProjectSettings.has_setting(KEY) and ProjectSettings.get_setting(KEY) != PATH:
		SdkLog.warn("platform", "PlatformStartup is reserved by a different Autoload; retaining the original startup path")
		return false
	var changed := not ProjectSettings.has_setting(KEY)
	var first_order := 2147483647
	for property in ProjectSettings.get_property_list():
		var key := str(property.name)
		if key.begins_with("autoload/") and key != KEY:
			first_order = mini(first_order, ProjectSettings.get_order(key))
	ProjectSettings.set_setting(KEY, PATH)
	if first_order != 2147483647 and ProjectSettings.get_order(KEY) >= first_order:
		ProjectSettings.set_order(KEY, first_order - 1)
		changed = true
	return changed
