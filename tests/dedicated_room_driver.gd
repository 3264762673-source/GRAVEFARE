extends "res://tests/room_demo_driver.gd"

## Test-only identity injection. Gameplay uses the same public demo scene.
func _initialize() -> void:
	ProjectSettings.set_setting("platform_sdk/game_id", "room-shard-local")
	super._initialize()

func _start() -> void:
	var path := OS.get_environment("ROOM_RUN_TEST_AUTH")
	if not path.is_empty():
		var wire: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var platform := root.get_node("Platform")
		platform.configure(wire.base_url)
		platform.launch_context = {"game_id": wire.game_id, "release_id": "local"}
		var world := OS.get_environment("ROOM_RUN_TEST_WORLD")
		ProjectSettings.set_setting("session/world_shard_id", world if not world.is_empty() else "a")
		var authenticated: SdkDataResult = platform.auth.configure_realtime_session(wire.access_token, wire.metadata)
		if not authenticated.ok:
			push_error("Fixture identity rejected")
			quit(1)
			return
	super._start()
