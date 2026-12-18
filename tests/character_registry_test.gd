extends SceneTree
## Registry ownership, legacy compatibility, scene animation and load fencing.
const Tank = preload("res://addons/gamewave_sdk/character/appearance/providers/tank.gd")
var stale_result := -999
class ConfigurableVisual extends Node3D:
	var configured: Dictionary
	func configure(parameters: Dictionary) -> Error:
		configured = parameters
		return OK

class DelayedLoader extends CharacterAssetLoader:
	var requested: CharacterDescription
	func fetch(value: CharacterDescription, _definition: CharacterDefinition) -> String:
		requested = value.copy()
		await get_tree().create_timer(0.05).timeout
		last_error = "TEST_FAILURE"
		return ""

func _initialize() -> void:
	# A failed assert or runtime error aborts run(), but does not stop SceneTree.
	create_timer(10.0).timeout.connect(func() -> void:
		push_error("CHARACTER_REGISTRY_TIMEOUT")
		quit(1)
	)
	run.call_deferred()
func select_late(view: Character, descriptor: CharacterDescription) -> void:
	stale_result = await view.load_description(descriptor)
func descriptor(id: String, parameters: Dictionary = {}) -> CharacterDescription:
	return CharacterDescription.from_wire({"kind":"factory", "model_id":id, "parameters":parameters})

func scene_fixture(configurable := false) -> PackedScene:
	var node: Node3D = ConfigurableVisual.new() if configurable else Node3D.new()
	var player := AnimationPlayer.new()
	player.name = "Animations"
	node.add_child(player)
	player.owner = node
	var library := AnimationLibrary.new()
	var wave := Animation.new()
	wave.length = 2.0
	library.add_animation("Wave", wave)
	player.add_animation_library("", library)
	var socket := Marker3D.new()
	socket.name = "Hand"
	node.add_child(socket)
	socket.owner = node
	var packed := PackedScene.new()
	assert(packed.pack(node) == OK)
	node.free()
	return packed

func run() -> void:
	var definition := CharacterDefinition.new()
	assert(definition.appearance_source == CharacterDefinition.AppearanceSource.USER_PROFILE)
	# Movement belongs to the replayed State, independently of appearance policy.
	var motion := PlayerMotion3D.State.new()
	assert(motion.jump_enabled)
	var controls := PlayerMotion3D.Controls.new()
	controls.jump = true
	motion.grounded = true
	PlayerMotion3D.accelerate(motion, controls, 1.0 / 60.0)
	assert(is_equal_approx(motion.velocity.y, motion.jump_speed))
	motion.jump_enabled = false
	motion.jump_held = false
	motion.velocity = Vector3.ZERO
	PlayerMotion3D.accelerate(motion, controls, 1.0 / 60.0)
	assert(motion.velocity.y < 0.0) # Floor contact bias remains active without a jump.
	assert(definition.register_provider("game.tank.v1", Tank) == OK)
	assert(definition.register_provider("game.tank.v1", Tank) == ERR_ALREADY_EXISTS)
	assert(definition.register_provider("gw.tank.v1", Tank) == ERR_ALREADY_EXISTS)
	assert(definition.register_provider(CharacterDescription.DEFAULT_MODEL_ID, Tank) == ERR_ALREADY_EXISTS)
	assert(definition.register_provider("bad/id", Tank) == ERR_INVALID_PARAMETER)
	assert(definition.register_provider("game.bad", null) == ERR_INVALID_PARAMETER)
	assert(not CharacterDefinition.new().appearances.has("game.tank.v1"))
	var scene := scene_fixture()
	var clips := {"gw:wave_forward":"Wave", "gw:walk":"Wave"}
	var sockets := {"hand":"Hand"}
	assert(definition.register_scene("game.person.v1", scene, clips, sockets) == OK)
	clips["gw:wave_forward"] = "Missing"
	sockets["hand"] = "Missing"
	assert(definition.appearance_registration("game.person.v1").animations["gw:wave_forward"] == "Wave")
	var entry := definition.appearance_registration("game.person.v1")
	entry.animations.clear()
	assert(definition.appearance_registration("game.person.v1").animations.size() == 2)
	assert(definition.register_scene("game.tank.v1", scene) == ERR_ALREADY_EXISTS)
	assert(definition.register_scene("game.bad", scene, {"gw:walk":42}) == ERR_INVALID_PARAMETER)
	var view := Character.new()
	view.definition = definition
	root.add_child(view)
	assert(await view.load_description(descriptor("game.tank.v1")) == OK)
	assert(view._view is CharacterProvider)
	assert(await view.load_description(descriptor("gw.tank.v1")) == OK)
	assert(await view.load_description(descriptor("game.person.v1")) == OK)
	assert(view._view is CharacterSceneProvider)
	assert(view.socket("hand") is Marker3D)
	assert("gw:wave_forward" in view.available_actions())
	assert("gw:punch" not in view.available_actions())
	view.play("gw:wave_forward", true)
	view.seek(0.75)
	assert(is_equal_approx(view._view._player.current_animation_position, 0.75))
	view.play("gw:walk", true)
	view.seek(4.75)
	assert(is_equal_approx(view._view._player.current_animation_position, 0.75))
	assert(view._view._player.get_animation("Wave").loop_mode == Animation.LOOP_LINEAR)
	var second := scene.instantiate()
	assert(second.get_node("Animations").get_animation("Wave").loop_mode == Animation.LOOP_NONE)
	second.free()
	assert(await view.load_description(descriptor("game.person.v1", {"color":"red"})) != OK)
	assert(view.last_error == "MODEL_PARAMETERS_INVALID")
	assert(definition.register_scene("game.configured", scene_fixture(true)) == OK)
	var custom := descriptor("game.configured", {"body":{"color":"red"}})
	assert(await view.load_description(custom) == OK)
	custom.parameters.body.color = "blue"
	assert(view._view._scene_root.configured.body.color == "red")
	assert(view.available_actions().is_empty())
	assert(definition.register_scene("game.missing", scene, {"gw:wave_forward":"Absent"}) == OK)
	assert(await view.load_description(descriptor("game.missing")) != OK)
	assert(view.last_error == "MODEL_SCENE_INVALID")
	var glb := {"kind":"glb", "model_id":"original", "asset":{"format":"glb", "url":"https://assets.example/model.glb", "sha256":"a".repeat(64)}, "animation_bindings":{"gw:walk":"Walk"}}
	assert(definition.register_glb("game.robot.v1", glb) == OK)
	glb.asset.url = "https://changed.example/changed.glb"
	assert(definition.appearance_registration("game.robot.v1").glb_description.asset.url == "https://assets.example/model.glb")
	assert(await view.load_description(descriptor("game.robot.v1")) != OK)
	assert(view.last_error == "ASSET_HOST_REJECTED")
	assert(await view.load_description(descriptor("game.robot.v1", {"color":"red"})) != OK)
	assert(view.last_error == "MODEL_PARAMETERS_INVALID")
	# Registered GLBs share the original cancellation generation fence.
	view._loader.queue_free()
	var delayed := DelayedLoader.new()
	view._loader = delayed
	view.add_child(delayed)
	select_late(view, descriptor("game.robot.v1"))
	assert(delayed.requested.kind == "glb" and delayed.requested.model_id == "game.robot.v1")
	# The fake loader fails all downloads. Select a local registration so the
	# late failure races a successful replacement without needing the CDN.
	assert(await view.load_description(descriptor("game.person.v1")) == OK)
	var selected := view._view
	await create_timer(0.1).timeout
	assert(stale_result == ERR_SKIP and view._view == selected and selected is CharacterSceneProvider)
	assert(await view.load_description(descriptor("missing.model")) != OK)
	assert(view.last_error == "MODEL_UNSUPPORTED")
	definition.providers["game.tank.v1"] = Tank
	assert(await view.load_description(descriptor("game.tank.v1")) != OK)
	assert(view.last_error == "MODEL_REGISTRATION_CONFLICT")
	view.queue_free()
	await process_frame
	print("CHARACTER_REGISTRY_PASS registration scene_animation sockets ownership legacy glb_policy cancellation")
	quit()
