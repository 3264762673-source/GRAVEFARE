extends SceneTree

func _initialize() -> void:
	var expected := "--internal-test" in OS.get_cmdline_user_args()
	var actual := OS.has_feature("gamewave_internal_test")
	if expected != actual or (actual and OS.has_feature("dedicated_server")):
		push_error("Internal console build channel does not match the requested release.")
		quit(1)
		return
	print("CONSOLE_BUILD_CHECK passed internal_test=%s" % actual)
	quit()
