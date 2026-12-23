extends RefCounted
## The movie writer captures a real stereo mix through Godot's Dummy device.
## Only that explicit capture session should opt into playback on this driver.
## Normal tests and player preferences keep their original audio policy.


static func enter(tree: SceneTree, helper: RefCounted) -> void:
	var capture: bool = OS.get_cmdline_user_args().has("film_audio=on")
	if capture:
		tree.node_added.connect(_before_ready)
	await helper.enter_main(false)
	if capture:
		tree.node_added.disconnect(_before_ready)
		var counts: int = 0
		var game: Node = helper.game_root()
		var sound: Node = game.get_node("AudioDirector")
		for node: Node in [sound] + sound.find_children("*", "Node", true, false):
			if "allow_dummy_driver" in node and node.get("allow_dummy_driver"):
				counts += 1
		var feel: Node = tree.get_first_node_in_group(&"v2_feel")
		if feel != null:
			feel.set("d48_audio_active", true)
		print("FIELD_MOVIE_AUDIO nodes=", counts, " driver=", AudioServer.get_driver_name())
		helper.check(counts >= 4 and feel != null and not sound.has_node("MusicSlot"), "movie mix includes action and ambience")


static func _before_ready(node: Node) -> void:
	if "allow_dummy_driver" in node:
		node.set("allow_dummy_driver", true)


static func release_mix(tree: SceneTree) -> void:
	# With --fixed-fps two simulated frames can finish before the Dummy
	# mixer has consumed even one stop. Allow its final buffers to retire.
	var deadline := Time.get_ticks_msec() + 100
	await tree.process_frame
	await tree.process_frame
	while AudioServer.get_driver_name() == "Dummy" and Time.get_ticks_msec() < deadline:
		await tree.process_frame
