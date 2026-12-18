@tool
extends EditorPlugin

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

const AUTOLOAD_NAME := "Platform"
const AUTOLOAD_PATH := "res://addons/gamewave_sdk/platform/platform.gd"
const StartupSettings := preload("./startup_settings.gd")

func _enter_tree() -> void:
	if StartupSettings.install():
		ProjectSettings.save()
	for key in ["base_url", "telemetry_base_url", "game_id"]:
		var setting := "platform_sdk/%s" % key
		if not ProjectSettings.has_setting(setting):
			ProjectSettings.set_setting(setting, "http://127.0.0.1:9900" if key == "base_url" else "")
		# External tooling binds game_id; hide it in the Inspector to prevent runtime edits.
		ProjectSettings.add_property_info({"name": setting, "type": TYPE_STRING})
		ProjectSettings.set_as_internal(setting, key == "game_id")

	for key in ["auto_connect_transport", "transport_connect_timeout"]:
		var setting := "platform_sdk/%s" % key
		if not ProjectSettings.has_setting(setting):
			ProjectSettings.set_setting(setting, false if key == "auto_connect_transport" else 10.0)
		ProjectSettings.add_property_info({"name": setting, "type": TYPE_BOOL if key == "auto_connect_transport" else TYPE_FLOAT})

func _enable_plugin() -> void:
	var existing: String = ProjectSettings.get_setting("autoload/%s" % AUTOLOAD_NAME, "")
	if existing != "" and existing != "*%s" % AUTOLOAD_PATH:
		SdkLog.warn("platform", "Platform Autoload is already registered by another script. Please verify the configuration manually")
		return
	if ProjectSettings.get_setting("autoload/%s" % AUTOLOAD_NAME, "") != "*%s" % AUTOLOAD_PATH:
		ProjectSettings.set_setting("autoload/%s" % AUTOLOAD_NAME, "*%s" % AUTOLOAD_PATH)
		ProjectSettings.save()

func _disable_plugin() -> void:
	if ProjectSettings.get_setting(StartupSettings.KEY, "") == StartupSettings.PATH:
		ProjectSettings.clear(StartupSettings.KEY)
	if ProjectSettings.get_setting("autoload/%s" % AUTOLOAD_NAME, "") == "*%s" % AUTOLOAD_PATH:
		ProjectSettings.clear("autoload/%s" % AUTOLOAD_NAME)
		ProjectSettings.save()
