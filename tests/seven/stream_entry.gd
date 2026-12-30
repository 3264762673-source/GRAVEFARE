extends SceneTree
## Cold real-caller probe for an isolated streamed PCK. Only the public
## campaign and the first free chapter are started; no session or purchase.

func _initialize() -> void:
	_run.call_deferred()


func _screen(name: String) -> void:
	var dir := OS.get_environment("CHECK_OUT")
	if dir.is_absolute_path():
		root.get_texture().get_image().save_png(dir.path_join(name + ".png"))


func _run() -> void:
	var started := Time.get_ticks_msec()
	var launch: Node = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(launch)
	current_scene = launch
	await RenderingServer.frame_post_draw
	var delivery := launch.get_node_or_null("FieldDelivery")
	if delivery == null:
		quit(2)
		return
	var panel := launch.get_node_or_null("BootVeil/Transfer")
	if panel == null:
		push_error("Missing transfer screen")
		quit(2)
		return
	var click := InputEventMouseButton.new()
	click.position = panel._center()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	panel._gui_input(click)
	if panel._hits != 1:
		quit(2)
		return
	_screen("transfer")
	var offline := "--offline-check" in OS.get_cmdline_user_args()
	for frame in 2400:
		await RenderingServer.frame_post_draw
		if offline and is_instance_valid(panel) and panel.get_node("Row/Retry").visible:
			_screen("offline")
			print("STREAM_RETRY_RESULT ok=", not delivery.mounted("station"), " code=", panel._error)
			quit(0 if not delivery.mounted("station") else 1)
			return
		if launch.has_node("GameRoot") and not launch.get_node("GameRoot").boot_loading():
			break
	var game := launch.get_node_or_null("GameRoot")
	if game == null or game.boot_loading() or not game.menus.v2_menu_visible():
		push_error("No station")
		quit(1)
		return
	print("STREAM_STATION_READY ms=", Time.get_ticks_msec()-started)
	for frame in 24:
		await RenderingServer.frame_post_draw
	_screen("station")
	game.start_induction(1)
	for frame in 2400:
		await RenderingServer.frame_post_draw
		if game.field_chapter() == 1 and not game.has_node("FieldCover"):
			_screen("belfry")
			var ok: bool = not delivery.mounted("map3") and not delivery.mounted("map4") and not delivery.mounted("map5")
			print("STREAM_ENTRY_RESULT ok=", ok, " elapsed_ms=", Time.get_ticks_msec()-started)
			# End the render probe after the optional first transition arrives.
			# Its download must not contribute to the chapter entry timer.
			for tick in 900:
				if not delivery.movie("transit12_tail.ogv").is_empty():
					break
				await process_frame
			print("STREAM_PREFETCH_READY ok=", not delivery.movie("transit12_tail.ogv").is_empty())
			launch.queue_free()
			await process_frame
			await process_frame
			quit(0 if ok else 1)
			return
	push_error("No first chapter")
	quit(1)
