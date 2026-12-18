extends SceneTree
const Fixture := preload("player_fixture.gd")
func _initialize() -> void: run.call_deferred()
func run() -> void:
	var appearance := Character.new(); root.add_child(appearance)
	var loaded: Array[bool]=[]
	appearance.loaded.connect(func(_d: CharacterDescription) -> void: loaded.append(true))
	appearance.show_loading(false)
	assert(appearance._view is CharacterLoadingView and loaded.is_empty())
	assert(appearance.socket("RightHand")==null and appearance.available_actions().is_empty())
	var placeholder := appearance._view as CharacterLoadingView
	assert(placeholder.supports_motion("walk"))
	appearance.play("gw:walk",true); appearance.set_speed(3)
	assert(appearance._action == "gw:walk")
	appearance.show_loading(); assert(appearance._view==placeholder)
	assert(await appearance.load_description(null)!=OK)
	assert(appearance._view == placeholder and appearance.last_error == "DESCRIPTION_INVALID" and loaded.is_empty())
	assert(await appearance.load_description(CharacterDescription.default_avatar())==OK)
	assert(loaded.size()==1 and not appearance._view is CharacterLoadingView)
	assert_opaque(appearance._view)
	assert(appearance.socket("RightHand")!=null and placeholder.get_parent()==null)
	var real := appearance._view
	appearance.show_loading(); assert(appearance._view==real)
	appearance.show_loading(true); assert(appearance._view==real)
	appearance.queue_free(); await process_frame
	# First client Character stays empty before its selected Profile is ready.
	var client := ENetMultiplayerPeer.new(); assert(client.create_client("127.0.0.1",29999)==OK)
	root.multiplayer.multiplayer_peer=client
	var actor := Fixture.create(); root.add_child(actor)
	assert(actor.profile_status=="loading" and actor._appearance._view == null)
	assert(not actor._appearance_requested)
	assert(actor.appearance_socket("RightHand")==null)
	var completed: Array[bool] = []
	actor.appearance_loaded.connect(func(_d: CharacterDescription) -> void: completed.append(true))
	var state := CharacterState.new()
	state.description = CharacterDescription.default_avatar()
	state.profile_status = "loading"
	actor.accept_state(state)
	assert(actor._appearance._view == null and not actor.is_local_appearance_visible())
	assert(completed.is_empty() and not actor._appearance_requested)
	state.profile_status = "ready"
	actor.accept_state(state)
	await wait_loaded(completed,1)
	assert_opaque(actor._appearance._view)
	assert(not actor._appearance._view is CharacterLoadingView and completed.size() == 1)
	assert(actor.appearance_socket("RightHand") != null)
	actor.queue_free(); await process_frame
	# Fixed scenes/providers/builtins never present an unrelated pending model.
	var scene := PackedScene.new()
	var model := Node3D.new()
	assert(scene.pack(model) == OK)
	model.free()
	for model_id: String in ["test.scene", "gw.tank.v1", CharacterDescription.DEFAULT_MODEL_ID]:
		var fixed := Fixture.create()
		fixed.definition = CharacterDefinition.new()
		assert(fixed.definition.register_scene("test.scene", scene) == OK)
		assert(fixed.definition.use_fixed_appearance(model_id) == OK)
		var fixed_loaded: Array[CharacterDescription] = []
		fixed.appearance_loaded.connect(func(d: CharacterDescription) -> void: fixed_loaded.append(d))
		root.add_child(fixed)
		assert(fixed._appearance._view == null and not fixed._appearance_requested)
		assert(fixed.appearance_socket("RightHand") == null and fixed.available_actions().is_empty())
		# Camera visibility calls must not resurrect the omitted placeholder.
		fixed.set_local_appearance_visible(false)
		fixed.set_local_appearance_visible(true)
		await process_frame
		assert(fixed._appearance._view == null and fixed_loaded.is_empty())
		var baseline := CharacterState.new()
		baseline.description = fixed.description.copy()
		baseline.profile_status = "loading"
		fixed.accept_state(baseline)
		assert(fixed._appearance._view == null and not fixed._appearance_requested)
		baseline.profile_status = "ready"
		fixed.accept_state(baseline)
		await wait_loaded(fixed_loaded,1)
		assert(fixed._appearance._view != null and not fixed._appearance._view is CharacterLoadingView)
		assert(fixed_loaded.size() == 1 and fixed_loaded[0].model_id == model_id)
		var installed := fixed._appearance._view
		fixed.accept_state(baseline)
		assert(fixed._appearance._view == installed and fixed_loaded.size() == 1)
		# A differing server selection remains authoritative.
		baseline.description = CharacterDescription.default_avatar() if model_id != CharacterDescription.DEFAULT_MODEL_ID else CharacterDescription.from_wire({"kind":"factory","model_id":"gw.tank.v1","parameters":{"body_color":"ff0000"}})
		fixed.accept_state(baseline)
		await wait_loaded(fixed_loaded,2)
		assert(fixed_loaded.size() == 2)
		assert(fixed_loaded[1].model_id != fixed_loaded[0].model_id)
		fixed.queue_free()
		await process_frame
	# Configuration failure remains empty until the server fallback deadline.
	var invalid := Fixture.create()
	invalid.definition = CharacterDefinition.new()
	invalid.definition.appearance_source = CharacterDefinition.AppearanceSource.FIXED
	var unavailable: Array[String] = []
	invalid.profile_unavailable.connect(func(error: SdkError) -> void: unavailable.append(error.code))
	root.add_child(invalid)
	assert(invalid._appearance._view == null)
	var failed_state := CharacterState.new()
	failed_state.description = CharacterDescription.default_avatar()
	failed_state.profile_status = "unavailable"
	invalid.accept_state(failed_state)
	assert(unavailable == ["PROFILE_UNAVAILABLE"] and invalid._appearance._view == null)
	invalid.queue_free()
	await process_frame
	# A registered-ID mismatch retains the existing failure signal/fallback.
	var broken := Fixture.create()
	broken.definition = CharacterDefinition.new()
	assert(broken.definition.use_fixed_appearance("gw.tank.v1") == OK)
	var failures: Array[String] = []
	var false_success: Array[bool] = []
	broken.appearance_failed.connect(func(code: String) -> void: failures.append(code))
	broken.appearance_loaded.connect(func(_d: CharacterDescription) -> void: false_success.append(true))
	root.add_child(broken)
	failed_state.description = CharacterDescription.from_wire({"kind":"factory", "model_id":"missing.model", "parameters":{}})
	failed_state.profile_status = "ready"
	broken.accept_state(failed_state)
	assert(failures == ["MODEL_UNSUPPORTED"] and false_success.is_empty())
	assert(broken._appearance._view == null)
	broken.queue_free()
	await process_frame
	client.close(); root.multiplayer.multiplayer_peer=null
	print("CHARACTER_LOADING_PASS translucent_profile bundled_default animation failure replacement sockets fixed_baselines fixed_failure")
	quit()

func assert_opaque(node: Node) -> void:
	if node is MeshInstance3D and node.is_visible_in_tree() and node.mesh != null:
		for surface in node.mesh.get_surface_count():
			var material := node.get_active_material(surface) as BaseMaterial3D
			assert(material != null and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED)
			assert(material.albedo_color.a == 1.0)
	for child: Node in node.get_children(): assert_opaque(child)

func wait_loaded(completions: Array, expected: int) -> void:
	var deadline := Time.get_ticks_msec()+5000
	while completions.size()<expected and Time.get_ticks_msec()<deadline: await process_frame
	assert(completions.size()==expected,"Appearance completion must be bounded")
