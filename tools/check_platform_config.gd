extends SceneTree

func _initialize() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1 or arguments[0].is_empty():
		push_error("Expected the resolved platform URL")
		quit(1)
		return
	if str(ProjectSettings.get_setting("platform_sdk/base_url", "")) != arguments[0]:
		push_error("Exported platform URL does not match the build target")
		quit(1)
		return
	print("PLATFORM_CONFIG_CHECK passed")
	quit(0)
