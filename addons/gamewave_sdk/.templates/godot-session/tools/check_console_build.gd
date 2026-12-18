extends SceneTree

func _initialize() -> void:
	var expected := "--internal-test" in OS.get_cmdline_user_args()
	var actual := OS.has_feature("gamewave_internal_test")
	var server := OS.has_feature("dedicated_server")
	var diagnostics := OS.has_feature("gamewave_console")
	if expected != actual or diagnostics != (not server) or (actual and server):
		push_error("Console build channel does not match the requested release.")
		quit(1)
		return
	print("CONSOLE_BUILD_CHECK passed internal_test=%s diagnostics=%s" % [actual, diagnostics])
	quit()
