extends SceneTree
const Fixture := preload("player_fixture.gd")
## Appearance sources must not read account data when the game owns the view.
class CountingPlayer extends GamePlayer:
	var reads := 0
	var revision := "4"
	func _get_character_profile(_refresh: bool, _allowed_asset_hosts: PackedStringArray) -> UserProfileResult:
		reads += 1
		var raw := {"schema_version":1,"revision":revision,"updated_at":"","character":CharacterDescription.default_avatar().to_wire()}
		return UserProfileResult.new(UserProfile.from_wire(raw))

class DelayedPlayer extends GamePlayer:
	signal completed(result: UserProfileResult)
	var reads := 0
	func _get_character_profile(_refresh: bool, _allowed_asset_hosts: PackedStringArray) -> UserProfileResult:
		reads += 1
		return await completed

class RespawnRuntime extends Node:
	var configuration: Callable
	func entity_generation(_actor: Node) -> int: return 1
	func entity_audience(_peer: int) -> Array[int]: return []
	func respawn_character(_peer: int, _generation: int, _state: Dictionary, configured: Callable) -> Error:
		configuration = configured
		return OK

func result(revision: String) -> UserProfileResult:
	return UserProfileResult.new(UserProfile.from_wire({"schema_version":1,"revision":revision,"updated_at":"","character":CharacterDescription.default_avatar().to_wire()}))

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var player := CountingPlayer.new()
	var fixed := Fixture.create()
	fixed.definition = CharacterDefinition.new()
	fixed.definition.appearance_source = CharacterDefinition.AppearanceSource.FIXED
	fixed.definition.appearance_override = {"kind":"factory","model_id":"gw.tank.v1","parameters":{}}
	root.add_child(fixed)
	fixed.bind_player(player)
	await process_frame
	assert(player.reads == 0)
	assert(fixed.profile_status == "ready" and fixed.description.model_id == "gw.tank.v1")
	await fixed.refresh_profile()
	assert(player.reads == 0)
	var game := Fixture.create()
	game.definition = CharacterDefinition.new()
	game.definition.appearance_source = CharacterDefinition.AppearanceSource.GAME
	root.add_child(game)
	game.bind_player(player)
	await process_frame
	assert(player.reads == 0 and game.profile_status == "loading")
	assert(game.set_appearance(CharacterDescription.default_avatar()) == OK)
	assert(game.profile_status == "ready")
	await game.refresh_profile()
	assert(player.reads == 0)
	var normal := Fixture.create()
	root.add_child(normal)
	normal.bind_player(player)
	await process_frame
	assert(player.reads == 1 and normal.profile_revision == "4")
	# Preserve the legacy override behavior without silently changing its policy.
	normal.definition.appearance_override = fixed.description.to_wire()
	await normal.refresh_profile()
	assert(player.reads == 2 and normal.description.model_id == CharacterDescription.DEFAULT_MODEL_ID)
	# A fixed description is resolved at initialization; legacy override changes
	# at runtime are not an implicit set_appearance call.
	# Invalid fixed configuration stays explicit and never falls through to Profile.
	var invalid := Fixture.create()
	invalid.definition = CharacterDefinition.new()
	invalid.definition.appearance_source = CharacterDefinition.AppearanceSource.FIXED
	root.add_child(invalid)
	invalid.bind_player(player)
	var failures: Array[String] = []
	invalid.profile_unavailable.connect(func(error: SdkError) -> void: failures.append(error.code))
	await process_frame
	assert(player.reads == 2 and invalid.profile_status == "unavailable")
	assert(failures == ["APPEARANCE_CONFIG_INVALID"])

	# An in-flight read for an old player cannot wedge or overwrite the new one.
	var old_player := DelayedPlayer.new()
	var rebound := Fixture.create()
	root.add_child(rebound)
	rebound.bind_player(old_player)
	await process_frame
	assert(old_player.reads == 1 and rebound._refreshing)
	rebound.bind_player(old_player)
	await process_frame
	assert(old_player.reads == 1)
	var new_player := CountingPlayer.new()
	new_player.revision = "8"
	rebound.bind_player(new_player)
	await process_frame
	assert(new_player.reads == 1 and rebound.profile_revision == "8" and not rebound._refreshing)
	old_player.completed.emit(result("9"))
	assert(rebound.profile_revision == "8" and not rebound._refreshing)
	await rebound.refresh_profile()
	assert(new_player.reads == 2)

	# Game-owned sources do not wait for a slow or failed Profile service.
	var switching_player := DelayedPlayer.new()
	var switching := Fixture.create()
	root.add_child(switching)
	switching.bind_player(switching_player)
	await process_frame
	assert(switching._refreshing)
	switching.definition.appearance_source = CharacterDefinition.AppearanceSource.FIXED
	switching.definition.appearance_override = fixed.description.to_wire()
	await switching.refresh_profile()
	assert(not switching._refreshing and switching.profile_status == "ready")
	assert(switching.description.model_id == "gw.tank.v1")
	switching_player.completed.emit(result("9"))
	assert(switching.profile_revision == "0" and switching.description.model_id == "gw.tank.v1")

	var game_player := DelayedPlayer.new()
	var switching_game := Fixture.create()
	root.add_child(switching_game)
	switching_game.bind_player(game_player)
	await process_frame
	switching_game.definition.appearance_source = CharacterDefinition.AppearanceSource.GAME
	await switching_game.refresh_profile()
	assert(not switching_game._refreshing and switching_game.profile_status == "loading")
	assert(switching_game.set_appearance(fixed.description) == OK)
	game_player.completed.emit(result("10"))
	assert(switching_game.profile_status == "ready" and switching_game.description.model_id == "gw.tank.v1")

	# Failed Profile results remain retryable, and manual USER_PROFILE changes do
	# not manufacture a ready baseline before the authoritative read completes.
	var retry_player := DelayedPlayer.new()
	var retry := Fixture.create()
	root.add_child(retry)
	retry.bind_player(retry_player)
	await process_frame
	assert(retry.set_appearance(fixed.description) == OK and retry.profile_status == "loading")
	retry_player.completed.emit(UserProfileResult.new(null, 503, SdkError.new("UNAVAILABLE", "fixture")))
	assert(retry.profile_status == "unavailable" and not retry._refreshing)
	retry.refresh_profile()
	assert(retry_player.reads == 2)
	retry_player.completed.emit(result("11"))
	assert(retry.profile_status == "ready" and retry.profile_revision == "11")

	var retiring_player := DelayedPlayer.new()
	var retiring := Fixture.create()
	root.add_child(retiring)
	retiring.bind_player(retiring_player)
	await process_frame
	retiring.queue_free()
	retiring_player.completed.emit(result("12"))
	assert(retiring.profile_status == "loading")
	await process_frame

	# Capture the actual respawn callback and check every source preserves the
	# saved readiness state, including a GAME actor still awaiting its first view.
	var runtime := RespawnRuntime.new()
	runtime.name = "MoveSync"
	root.add_child(runtime)
	for source: int in [CharacterDefinition.AppearanceSource.USER_PROFILE, CharacterDefinition.AppearanceSource.FIXED, CharacterDefinition.AppearanceSource.GAME]:
		for status: String in ["loading", "ready", "unavailable"]:
			game.definition.appearance_source = source
			game.profile_status = status
			game.profile_revision = "7"
			game.description = fixed.description.copy()
			game.respawn(Vector3(1, 0, 1))
			var replacement := Fixture.create()
			replacement.definition = game.definition
			root.add_child(replacement)
			runtime.configuration.call(replacement)
			assert(replacement.profile_status == status and replacement.profile_revision == "7")
			assert(replacement.description.model_id == "gw.tank.v1" and replacement.life_epoch == game.life_epoch + 1)
			replacement.queue_free()
	runtime.queue_free()
	await process_frame

	# Jump permission belongs to model State, never an appearance definition.
	var motion := PlayerMotion3D.State.new()
	motion.grounded = true
	motion.jump_enabled = false
	var controls := PlayerMotion3D.Controls.new()
	controls.jump = true
	PlayerMotion3D.accelerate(motion, controls, 1.0 / 30.0)
	assert(motion.velocity.y <= 0.0)
	motion.jump_enabled = true
	controls.jump = false
	PlayerMotion3D.accelerate(motion, controls, 1.0 / 30.0)
	controls.jump = true
	PlayerMotion3D.accelerate(motion, controls, 1.0 / 30.0)
	assert(motion.velocity.y > 0.0)
	for actor: Player3D in [fixed, game, normal, invalid, rebound, switching, switching_game, retry]:
		actor.queue_free()
	await process_frame
	print("CHARACTER_SOURCE_PASS")
	quit()
