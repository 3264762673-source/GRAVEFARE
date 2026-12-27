extends RefCounted
## The second chapter now starts on the player's camera. Its three lines play
## over live controls and must finish before the first payment decision.

const INTRO: Array[String] = ["dark", "heat", "two"]


static func verify(tree: SceneTree, game: Node, check: RefCounted, start: int) -> void:
	var orders: Node = game.level.get_node("Orders")
	var radio: Label = orders.transmission
	var dialogue: AudioStreamPlayer = orders.get_node("Dialogue")
	var seen: Array[String] = []
	var heard: Array[String] = []
	var shown: Dictionary = {}
	var first_input := -1.0
	var gaps: Array[float] = []
	var previous := Time.get_ticks_usec()
	var until := previous + 32000000
	var interrupted := 0
	check.check(game.field_chapter() == 2 and orders.index == 20, "Foundry arrival")
	check.check(orders.scene_file_path == "res://game/induction/FieldChannel.tscn", "live field radio scene")
	while Time.get_ticks_usec() < until:
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		gaps.append((now - previous) * 0.001)
		previous = now
		var playable: bool = not tree.paused and game.player.camera.current and not game.player.locked \
				and game.player.alive and game.gameplay_hud_visible() and not game.menus.field_loading
		if playable and first_input < 0.0:
			first_input = (now - start) * 0.001
		if first_input >= 0.0 and (not playable or orders.active or game.ticket.visible):
			interrupted += 1
		var key: String = radio.current_key()
		if key.is_empty() and seen.size() == INTRO.size():
			break
		if key not in INTRO or not radio.is_visible_in_tree() or radio.modulate.a < 0.5:
			continue
		if key not in seen:
			seen.append(key)
		if key not in heard and dialogue.playing and not dialogue.stream_paused \
				and dialogue.stream != null and dialogue.stream.resource_path == "res://audio/rail_english/%s.wav" % key:
			heard.append(key)
		if key in heard and not shown.has(key):
			var box := radio.get_global_rect()
			check.check(not radio.text.is_empty() and box.has_area(), "caption on air " + key)
			check.check(tree.root.get_visible_rect().encloses(box), "caption fits " + key)
			shown[key] = radio.text
			await check.screenshot("arrival_" + key)
	check.check(seen == INTRO, "all three radio lines visible in order")
	check.check(heard == INTRO, "matching voice clips played in order")
	check.check(shown.size() == INTRO.size() and radio.current_key().is_empty(), "arrival radio clears")
	check.check(first_input > 0.0 and interrupted == 0, "arrival keeps the player in control")
	check.check(not game.ticket.visible and game.settings.furnace_first == &"", "no early checkpoint or purchase prompt")
	check.check(not game.has_node("FieldCover") and not game.menus.field_loading, "loading cover retired")
	gaps.sort()
	var summary := {
		"chapter": 2, "tier": String(game.graphics.tier), "viewport": str(tree.root.size),
		"first_play_ms": first_input, "captions": seen, "voice_streams": heard,
		"draws": gaps.size(), "interrupted": interrupted,
	}
	check.data["summary"] = summary
	print("SEVEN_BOOT ", JSON.stringify(summary))
