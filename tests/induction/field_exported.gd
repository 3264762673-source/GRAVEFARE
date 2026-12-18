extends SceneTree
## External test for the actual client PCK. No res://tests/ scripts exist in
## the pack. Exercise the public entry and inspect what is really displayed.

const SHELLS := {
	&"xeno": "Model/CombMount/BoneCombs",
	&"spitter": "Model/GillMount/GillFans",
	&"bloater": "Model/CoreBone/RibCage",
	&"elite": "Model/MantleAnchor/Mantle",
}

var _checks: int = 0
var _errors: Array[String] = []
var _rendered: bool
var _out: String


func _initialize() -> void:
	_run.call_deferred()


func _verify(ok: bool, label: String) -> bool:
	_checks += 1
	if not ok:
		_errors.append(label)
		printerr("FIELD_EXPORT_FAILURE ", label)
	return ok


func _frames(n: int) -> void:
	for i: int in n:
		await physics_frame


func _picture(name: String) -> void:
	if not _rendered or _out.is_empty():
		return
	await RenderingServer.frame_post_draw
	var picture: Image = root.get_texture().get_image()
	_verify(picture.save_png(_out.path_join(name + ".png")) == OK, "frame " + name)


func _inspect(player: Node, id: StringName, field: bool) -> void:
	var view: Node = player.view_model
	var hands: Node3D = view.hands
	var grip: Node3D = hands.find_child("GripR", true, false) as Node3D
	_verify(hands.find_child("GripL", true, false) != null, "left grip")
	_verify(grip != null, "right grip")
	_verify(player.weapons.current.id == id, "selected " + String(id))
	var model: Node3D = view.weapon_model
	if not _verify(is_instance_valid(model), "visible prop " + String(id)):
		return
	_verify(model.get_parent() == grip and model.is_visible_in_tree(), "mount " + String(id))
	_verify(model.has_node("Wing") == (field and id == &"bolter"), "correct relief")
	_verify(model.find_children("*", "MeshInstance3D", true, false).size() > 0, "mesh retained")
	if field and id == &"bolter":
		var point: Vector3 = view.muzzle_transform().origin
		_verify(
				player.camera.global_position.distance_to(point) > 0.25,
				"effect anchor clear of lens"
		)
		_verify(not player.camera.is_position_behind(point), "effect in front")
		if model.has_node("Wing"):
			_verify(model.get_node("Wing").mesh != null, "relief mesh retained")
	_verify(hands.has_node("Model/Skeleton3D/Performance") == field, "correct motion rig")


func _run() -> void:
	_rendered = DisplayServer.get_name() != "headless"
	_out = OS.get_environment("CHECK_OUT")
	if not _out.is_empty():
		DirAccess.make_dir_recursive_absolute(_out)
	root.size = Vector2i(844, 390)
	_verify(
			not FileAccess.file_exists("res://tests/induction/field_exported.gd"),
			"release excludes checks"
	)
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	while current_scene == null:
		await process_frame
	await _frames(5)
	var game: Node = current_scene.get_node("GameRoot")
	if _rendered:
		while game.boot_loading():
			await process_frame
	else:
		game.open_main_menu()
	game.touch.force_visible = true
	game.start_induction()
	var film: Node = game.level.get_node("Orders")
	await _frames(28)
	_verify(film.active and paused, "in lesson")
	_verify(film.has_node("CutFoley") and film.has_node("Camera/SurfaceProof/Seal"), "movie assets")
	film.skip()
	var player: Node = game.player
	player.set_input_owner(&"script")
	await _frames(28)
	_verify(player.field_mode and not paused and player.camera.current, "restored camera")
	_inspect(player, &"bolter", true)
	await _picture("ready")
	player.intent.fire_pressed = true
	player.intent.fire = true
	await _frames(1)
	await _picture("trigger")
	player.intent.fire = false
	await _frames(15)
	_verify(player.weapons.rounds() == 23, "one action")
	for id: StringName in [&"rail", &"chainsword", &"bolter"]:
		player.intent.weapon_cycle = 1
		await _frames(38)
		_inspect(player, id, true)
		await _picture(String(id))
	var mission: Node = game.level.get_node("Mission")
	for kind: StringName in SHELLS:
		var scene: PackedScene = mission.call(&"_scene_for", kind)
		var enemy: Node = scene.instantiate()
		var shell: MeshInstance3D = enemy.get_node_or_null(SHELLS[kind]) as MeshInstance3D
		_verify(shell != null and shell.mesh != null, "carapace " + String(kind))
		_verify(enemy.find_child("FieldMotion", true, false) != null, "animated " + String(kind))
		_verify(enemy.find_child("FieldSignal", true, false) != null, "marked " + String(kind))
		enemy.free()
	var victory: PackedScene = load("res://game/induction/epilogue/FieldEpilogue.tscn")
	_verify(victory != null and victory.can_instantiate(), "victory screen")
	game.start_campaign_mission(0)
	await _frames(30)
	_verify(not player.field_mode, "old campaign")
	_inspect(player, &"bolter", false)
	game.open_main_menu()
	await _frames(8)
	print("FIELD_EXPORT_RESULT checks=%d failures=%d" % [_checks, _errors.size()])
	quit(0 if _errors.is_empty() else 1)
