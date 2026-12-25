extends RefCounted
## Use gamewave test with two clients, once clean and once with bad-wifi.
## The launcher replaces itself. Follow the current root after that switch.


func run(test) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if (
			not await test.wait_until(
					func() -> bool:
						var current := tree.current_scene
						return (
								current != null
								and current.scene_file_path == "res://scenes/Main.tscn"
								and current.has_node("SessionProgress")
						),
					"Launch reaches the World scene with the shared save node",
					25.0
			)
	):
		return
	var world := tree.current_scene
	if test.role == "server":
		await _check_authority(test, world)
	else:
		await _check_client(test, world)


func _check_authority(test, world: Node) -> void:
	var authority := world.get_node_or_null("GameSessionServer")
	if not test.check(authority != null, "Public session authority"):
		return
	if (
			not await test.wait_until(
					func() -> bool: return authority.players().size() == 2,
					"Two players admitted by the authority",
					30.0
			)
	):
		return
	for role: String in ["client1", "client2"]:
		if not await test.wait_mark("input_ready", role, 30.0):
			return
	test.check(authority.players().size() == 2, "Both players remain after submitting input")


func _check_client(test, world: Node) -> void:
	if (
			not await test.wait_until(
					func() -> bool: return world.session != null and world.session.is_ready(),
					"Gameplay READY",
					30.0
			)
	):
		return
	if (
			not await test.wait_until(
					func() -> bool: return world.session.online_count == 2,
					"Both clients see the admitted roster",
					30.0
			)
	):
		return
	if (
			not test.check(
					world.submit_input(world.neutral_input()) == OK,
					"Submit one neutral input after readiness"
			)
	):
		return
	if (
			not test.check(
					not ResourceLoader.has_cached(
							"res://addons/gamewave_sdk/platform/server/game_config_reader.gd"
					),
					"No dedicated reader in the client after joining"
			)
	):
		return
	test.mark("input_ready", true)
