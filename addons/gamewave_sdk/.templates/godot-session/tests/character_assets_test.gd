extends SceneTree
var stale_result: int=999
func _initialize()->void:run.call_deferred()
func slow(view: Character, d: CharacterDescription)->void:
	stale_result=await view.load_description(d)
func run()->void:
	var config: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var d:=CharacterDescription.from_wire(config.robot)
	var view:=Character.new();view.definition.allow_local_assets=true;root.add_child(view)
	view.definition.glb_bindings[d.model_id]={"gw:run":"Running"}
	assert(await view.load_description(d)==OK)
	assert(view._view is GWGlbAvatarView)
	assert("gw:run" in view.available_actions())
	view.play("gw:run",true)
	assert(view._view._active_clip=="Running")
	view.play("gw:death",true);view.seek(.7)
	assert(view._view._active_player.current_animation_position>=.69)
	# A stock ID with different rest bones still uses the new GLB's embedded clips.
	var mismatched := d.copy()
	mismatched.model_id = CharacterDescription.DEFAULT_MODEL_ID
	assert(await view.load_description(mismatched) == OK)
	assert(view._view is HeimdallAvatarProvider and "gw:run" in view.available_actions())
	view.play("gw:run", true)
	assert(view._view._player.current_animation == "Walking")
	# Hashed bytes and motion maps are per-instance and per-load.
	var stat:=CharacterDescription.from_wire(config.static_model)
	assert(await view.load_description(stat)==OK)
	assert(view.available_actions().is_empty())
	view.play("gw:death",true)
	# A cancelled download must not publish over a newer builtin selection.
	var delayed:=CharacterDescription.from_wire(config.delayed)
	# A previous run may have completed the same fixture. This case must exercise IO.
	DirAccess.remove_absolute("user://character_cache/"+delayed.asset_sha256+".glb")
	var previous_view:=view._view.get_instance_id()
	slow(view,delayed)
	await create_timer(.1).timeout
	assert(view._view.get_instance_id()==previous_view)
	assert(await view.load_description(CharacterDescription.default_avatar())==OK)
	await create_timer(1).timeout
	assert(stale_result==ERR_SKIP and view._view is HeimdallAvatarProvider)
	var wrong:=d.copy();wrong.asset_sha256="a".repeat(64)
	previous_view=view._view.get_instance_id()
	assert(await view.load_description(wrong)!=OK and view.last_error=="ASSET_INVALID")
	assert(view._view.get_instance_id()==previous_view)
	var first:=Character.new();first.definition.allow_local_assets=true;root.add_child(first)
	var loaded: Array[bool]=[]
	first.loaded.connect(func(_value: CharacterDescription) -> void: loaded.append(true))
	first.show_loading(false)
	DirAccess.remove_absolute("user://character_cache/"+delayed.asset_sha256+".glb")
	slow(first,delayed)
	assert(first._view is CharacterLoadingView and loaded.is_empty())
	var mesh := first._view.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var stock_material := mesh.get_active_material(0) as BaseMaterial3D
	assert(stock_material != null and stock_material.vertex_color_use_as_albedo)
	assert(stock_material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED)
	assert(first.socket("RightHand")==null)
	first.play("gw:run",true)
	await create_timer(.1).timeout
	assert(first._view is CharacterLoadingView and first._action=="gw:run")
	await create_timer(1).timeout
	assert(first._view is GWGlbAvatarView and loaded.size()==1)
	first.queue_free();await process_frame
	first=Character.new();first.definition.allow_local_assets=true;root.add_child(first)
	assert(await first.load_description(wrong) != OK)
	assert(first._view is CharacterLoadingView)
	assert(first.last_error == "ASSET_INVALID")
	assert(first.available_actions().is_empty() and first.socket("RightHand")==null)
	first.queue_free()
	# Fixed direct and registered GLBs have no first-load silhouette, even during IO.
	for registered: bool in [false, true]:
		DirAccess.remove_absolute("user://character_cache/"+delayed.asset_sha256+".glb")
		var fixed := Character.new()
		fixed.definition.allow_local_assets = true
		fixed.definition.appearance_source = CharacterDefinition.AppearanceSource.FIXED
		var requested := delayed
		if registered:
			assert(fixed.definition.register_glb("test.fixed", delayed.to_wire()) == OK)
			assert(fixed.definition.use_fixed_appearance("test.fixed") == OK)
			requested = fixed.definition.description()
		root.add_child(fixed)
		var fixed_loaded: Array[bool] = []
		fixed.loaded.connect(func(_d: CharacterDescription) -> void: fixed_loaded.append(true))
		slow(fixed, requested)
		await create_timer(.1).timeout
		assert(fixed._view == null and fixed_loaded.is_empty())
		assert(fixed.socket("RightHand") == null and fixed.available_actions().is_empty())
		await create_timer(1).timeout
		assert(fixed._view is GWGlbAvatarView and fixed_loaded.size() == 1)
		fixed.queue_free()
		await process_frame
	# A superseded fixed request cannot publish late over a newer selection.
	var fixed := Character.new()
	fixed.definition.allow_local_assets = true
	fixed.definition.appearance_source = CharacterDefinition.AppearanceSource.FIXED
	root.add_child(fixed)
	DirAccess.remove_absolute("user://character_cache/"+delayed.asset_sha256+".glb")
	slow(fixed, delayed)
	assert(fixed._view == null)
	assert(await fixed.load_description(CharacterDescription.default_avatar()) == OK)
	await create_timer(1).timeout
	assert(stale_result == ERR_SKIP and fixed._view is HeimdallAvatarProvider)
	fixed.queue_free()
	await process_frame
	# Hidden pending is not hidden failure; first fixed failure stays diagnosable.
	fixed = Character.new()
	fixed.definition.allow_local_assets = true
	fixed.definition.appearance_source = CharacterDefinition.AppearanceSource.FIXED
	root.add_child(fixed)
	var fixed_failures: Array[String] = []
	var false_success: Array[bool] = []
	fixed.failed.connect(func(code: String) -> void: fixed_failures.append(code))
	fixed.loaded.connect(func(_d: CharacterDescription) -> void: false_success.append(true))
	assert(await fixed.load_description(wrong) != OK)
	assert(fixed_failures == ["ASSET_INVALID"] and false_success.is_empty())
	assert(fixed._view is CharacterLoadingView)
	fixed.queue_free()
	await process_frame
	var missing:=d.copy();missing.asset_url=config.missing_url;missing.asset_sha256="b".repeat(64)
	assert(await view.load_description(missing)!=OK and view.last_error=="ASSET_DOWNLOAD_FAILED")
	var host:=d.copy();host.asset_url="https://invalid.example/robot.glb"
	assert(await view.load_description(host)!=OK and view.last_error=="ASSET_HOST_REJECTED")
	# Character entry policy stays empty, then installs a timeout fallback without
	# cancelling the original HTTP request. Late success replaces that fallback.
	var gated := Character.new()
	gated.definition.allow_local_assets = true
	gated.defer_entry_fallback = true
	root.add_child(gated)
	var gated_loaded: Array[bool] = []
	gated.loaded.connect(func(_d: CharacterDescription) -> void: gated_loaded.append(true))
	DirAccess.remove_absolute("user://character_cache/"+delayed.asset_sha256+".glb")
	slow(gated, delayed)
	await create_timer(.1).timeout
	assert(gated._view == null and gated_loaded.is_empty())
	var generation := gated._generation
	gated.install_entry_fallback()
	assert(gated._view is CharacterLoadingView and gated_loaded.is_empty())
	assert(gated._generation == generation and gated.socket("RightHand") == null)
	await create_timer(1).timeout
	assert(stale_result == OK and gated._view is GWGlbAvatarView and gated_loaded.size() == 1)
	gated.queue_free()
	var shared := CharacterDescription.from_wire(config.shared)
	DirAccess.remove_absolute("user://character_cache/" + shared.asset_sha256 + ".glb")
	var observer := Character.new()
	observer.definition.allow_local_assets = true
	root.add_child(observer)
	var observed: Array[bool] = []
	observer.loaded.connect(func(_d: CharacterDescription) -> void: observed.append(true))
	slow(view, shared)
	observer.load_description(shared)
	await create_timer(.15).timeout
	assert(await view.load_description(stat) == OK)
	await create_timer(1).timeout
	assert(stale_result == ERR_SKIP and observed.size() == 1)
	assert(observer._view is GWGlbAvatarView and observer._view.source_path.ends_with(shared.asset_sha256 + ".glb"))
	assert(view._view.source_path.ends_with(stat.asset_sha256 + ".glb"))
	observer.queue_free()
	view.queue_free();await process_frame
	print("CHARACTER_ASSETS_PASS mapping_override static_model late_cancel hash_failure not_found host_policy fixed_pending fixed_cancel fixed_failure shared_transfer embedded_motion_fallback")
	quit()
