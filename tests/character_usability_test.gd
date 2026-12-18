extends SceneTree
const Fixture := preload("player_fixture.gd")
## Public fixed selection and model-aware action UI, without renderer internals.
class CountingPlayer extends GamePlayer:
	var reads := 0
	func get_profile(_refresh := false) -> UserProfileResult:
		reads += 1
		return UserProfileResult.new()

class IdleVisual extends CharacterProvider:
	func configure(_parameters: Dictionary) -> Error: return OK
	func supports_motion(action: String) -> bool: return action == "idle"

var checks := 0
var failed_checks := 0
var changes: Array[PackedStringArray] = []
var unsupported: Array[String] = []
var loaded := 0
var failed: Array[String] = []

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failed_checks += 1
		push_error(label)
		quit(1)

func _initialize() -> void: run.call_deferred()

func run() -> void:
	var definition := CharacterDefinition.new()
	definition.appearance_source = CharacterDefinition.AppearanceSource.GAME
	check(definition.use_fixed_appearance("missing") == ERR_DOES_NOT_EXIST, "failed selection from GAME")
	check(definition.appearance_source == CharacterDefinition.AppearanceSource.GAME, "failure preserves source policy")
	check(definition.use_fixed_appearance() == OK, "default fixed selection")
	check(definition.description().model_id == CharacterDescription.DEFAULT_MODEL_ID, "free default without wire construction")
	check(definition.appearance_source == CharacterDefinition.AppearanceSource.FIXED, "explicit fixed source")
	check(definition.use_fixed_appearance("gw.tank.v1", {"body_color": "123456"}) == OK, "fixed custom parameters")
	check(definition.description().parameters.body_color == "123456", "override supplied field")
	var saved := definition.appearance_override.duplicate(true)
	check(definition.use_fixed_appearance("gw.block.v1") == ERR_DOES_NOT_EXIST, "retired model unavailable for new selections")
	check(definition.appearance_override == saved, "retired selection preserves current appearance")
	definition.appearance_override = {"kind": "factory", "model_id": "gw.block.v1", "parameters": {"top": "hoodie"}}
	check(definition.description().to_wire() == CharacterDescription.default_avatar().to_wire(), "old fixed outfit uses the new default")
	definition.appearance_override = saved.duplicate(true)
	check(definition.use_fixed_appearance("test.unregistered") == ERR_DOES_NOT_EXIST, "unknown model rejected")
	check(definition.appearance_override == saved, "failure preserves previous configuration")
	check(definition.register_provider("test.idle", IdleVisual) == OK, "register installed provider")
	var parameters := {"nested": {"color": "red"}}
	check(definition.use_fixed_appearance("test.idle", parameters) == OK, "select registered provider")
	parameters.nested.color = "blue"
	check(definition.description().parameters.nested.color == "red", "selection detaches parameters")
	definition.providers["test.idle"] = IdleVisual
	check(definition.use_fixed_appearance("test.idle") == ERR_ALREADY_EXISTS, "ambiguous registry rejected")
	definition.providers.erase("test.idle")
	var glb := {"kind": "glb", "model_id": "source", "asset": {"format": "glb", "url": "https://assets.example/robot.glb", "sha256": "a".repeat(64)}}
	check(definition.register_glb("test.glb", glb) == OK, "register GLB")
	check(definition.use_fixed_appearance("test.glb", {"unsupported": true}) == ERR_INVALID_PARAMETER, "registered GLB rejects parameters")
	check(definition.use_fixed_appearance("test.glb") == OK, "select registered GLB")
	check(definition.description().kind == "factory", "wire route unchanged")

	# Use the helper on a real server-side Character: it must not read Profile.
	var authority := Fixture.create()
	authority.definition = CharacterDefinition.new()
	check(authority.definition.use_fixed_appearance() == OK, "server fixed selection")
	root.add_child(authority)
	var player := CountingPlayer.new()
	authority.bind_player(player)
	await process_frame
	check(player.reads == 0 and authority.profile_status == "ready", "fixed actor ready without Profile IO")
	check(authority.available_actions().is_empty(), "server does not invent visual capabilities")
	authority.free()

	# A client API allows the real Player3D._ready signal wiring to run.
	var peer := ENetMultiplayerPeer.new()
	check(peer.create_client("127.0.0.1", 1) == OK, "client fixture")
	root.multiplayer.multiplayer_peer = peer
	var actor := Fixture.create()
	actor.definition = definition
	actor.definition.action_durations["game:no_clip"] = 1.0
	actor.definition.motion_library = AnimationLibrary.new()
	var clips := load("res://addons/gamewave_sdk/character/appearance/heimdall/default_actions.res") as AnimationLibrary
	actor.definition.motion_library.add_animation(&"shrug", clips.get_animation(&"wave_forward"))
	actor.definition.motion_library.add_animation(&"bad_clip", Animation.new())
	actor.definition.motion_bindings["game:shrug"] = "shrug"
	actor.definition.motion_bindings["game:bad_clip"] = "bad_clip"
	actor.definition.action_durations["game:shrug"] = 2.0
	actor.definition.action_durations["game:bad_clip"] = 1.0
	root.add_child(actor)
	actor.set_process(false)
	actor.appearance_actions_changed.connect(func(actions: PackedStringArray) -> void: changes.append(actions))
	actor.action_unsupported.connect(func(action: String) -> void: unsupported.append(action))
	actor.appearance_loaded.connect(func(_description: CharacterDescription) -> void: loaded += 1)
	actor.appearance_failed.connect(func(code: String) -> void: failed.append(code))
	check(actor.available_actions().is_empty(), "before first visual")
	var state := CharacterState.new()
	state.profile_status = "ready"
	state.revision = "0"
	state.grounded = true
	state.action = "gw:idle"
	state.description = CharacterDescription.default_avatar()
	actor.accept_state(state)
	var deadline := Time.get_ticks_msec()+5000
	while loaded<1 and Time.get_ticks_msec()<deadline: await process_frame
	check(loaded == 1 and changes.size() == 1, "public load and capabilities signals")
	check("gw:wave_forward" in actor.available_actions(), "default supports wave")
	check("game:no_clip" not in actor.available_actions(), "action permission alone does not create a clip")
	check("game:shrug" in actor.available_actions(), "game clip is a visual capability")
	check("game:bad_clip" not in actor.available_actions(), "invalid clip not advertised")
	var actions := actor.available_actions()
	actions.clear()
	check(not actor.available_actions().is_empty(), "query returns detached result")
	state.action = "game:no_clip"
	state.action_instance += 1
	actor.accept_state(state)
	check(unsupported == ["game:no_clip"], "missing clip observable")

	state.action = "gw:idle"
	state.description = CharacterDescription.from_wire({"kind": "factory", "model_id": "test.idle", "parameters": {}})
	actor.accept_state(state)
	check(actor.available_actions() == PackedStringArray(["gw:idle"]), "custom provider has only its actual capability")
	state.action = "gw:wave_forward"
	state.action_instance += 1
	actor.accept_state(state)
	check(unsupported.back() == "gw:wave_forward", "custom provider unsupported action forwarded")

	var before := changes.size()
	state.description = CharacterDescription.from_wire(glb)
	actor.accept_state(state)
	check(failed.back() == "ASSET_HOST_REJECTED", "failed GLB load visible")
	check(changes.size() == before and actor.available_actions() == PackedStringArray(["gw:idle"]), "failed replacement retains visible model capabilities")
	state.description = CharacterDescription.from_wire({"kind": "factory", "model_id": "missing", "parameters": {}})
	actor.accept_state(state)
	check(failed.back() == "MODEL_UNSUPPORTED", "fallback remains a failure")
	check(changes.size() == before and actor.available_actions() == PackedStringArray(["gw:idle"]), "failed replacement retains prior capabilities")
	check("game:shrug" not in actor.available_actions(), "failed replacement cannot invent capabilities")
	check(loaded == 2, "fallback is not a successful requested-model load")
	actor.free()
	peer.close()
	root.multiplayer.multiplayer_peer = null
	if failed_checks == 0:
		print("CHARACTER_USABILITY_PASS checks=", checks)
	quit(1 if failed_checks else 0)
