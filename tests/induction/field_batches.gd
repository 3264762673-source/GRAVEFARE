extends "res://tests/d54/m1_check.gd"
## Compare the same frozen room, camera and renderer. Run in a rendered window
## with --disable-vsync --resolution 844x390 --audio-driver Dummy.

const MARKER: String = "FIELD_BATCHES_RESULT"
const VIEWS: Dictionary = {
	"entry": [Vector3(30, 1.65, 44), Vector3(30, 2.4, 10)],
	"vault": [Vector3(29.5, 1.65, 39), Vector3(30, 5.4, 34)],
	"gallery": [Vector3(11, 1.65, 38), Vector3(10, 1.6, 27)],
	"wet": [Vector3(11, 1.65, 29.5), Vector3(14, 0.2, 25.5)],
	"relay": [Vector3(30, 1.65, 13), Vector3(30, 2, 39)],
}
const SAMPLE_COUNT: int = 21
var _batcher: Node
var _lens: Camera3D


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/batches" + _arg("suffix", "").validate_filename())
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "field_batches requires a rendered window")
		u.finish(MARKER)
		return
	await u.enter_main(false)
	game = u.game_root()
	var deadline: int = Time.get_ticks_msec() + 45000
	while game.boot_loading() and Time.get_ticks_msec() < deadline:
		await process_frame
	if game.boot_loading():
		u.check(false, "boot timed out")
		u.finish(MARKER)
		return
	game.start_induction()
	level = game.level
	var film: Node = level.get_node("Orders")
	# At unlocked refresh rates the tap guard can last much longer than 22 frames.
	var warm_deadline: int = Time.get_ticks_msec() + 12000
	while film.active and Time.get_ticks_msec() < warm_deadline:
		await process_frame
		film.skip()
	u.check(not film.blocks_play(), "frozen room excludes animated cuts")
	await u.frames(5)
	game._set_gameplay_hud_visible(false)
	game._set_gameplay_blocked(true)
	var rig: Node3D = (load("res://tests/induction/field_visual.tscn") as PackedScene).instantiate()
	level.add_child(rig)
	_lens = rig.get_node("Camera") as Camera3D
	_lens.fov = 70.0
	_lens.make_current()
	_batcher = level.get_node("FieldQuality/StaticBatches")
	_check_geometry()
	u.data["resolution"] = [root.size.x, root.size.y]
	u.data["gpu"] = RenderingServer.get_video_adapter_name()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var original: StringName = game.graphics.setting
	paused = true
	for tier: StringName in [&"low", &"medium", &"high"]:
		game.graphics.apply(tier)
		for label: String in VIEWS:
			await _compare(label, tier)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), false)
	paused = false
	game.graphics.apply(original)
	game.open_main_menu()
	await u.frames(4)
	u.finish(MARKER)


func _check_geometry() -> void:
	var cursor: int = 0
	var paths: Dictionary = {}
	var exact: bool = true
	var collision: bool = true
	var grouped: bool = true
	var bounded: bool = true
	var pickups: Array[OmniLight3D] = []
	var protected: bool = true
	for root_path: String in ["Arsenal", "Supplies"]:
		pickups.append_array(level.get_node(root_path).find_children("*", "OmniLight3D", true, false))
	for batch: MultiMeshInstance3D in _batcher.batches:
		var mesh: MultiMesh = batch.multimesh
		var bounds: AABB = batch.get_aabb()
		bounded = bounded and mesh.instance_count >= 2 and mesh.instance_count <= 4
		bounded = bounded and bounds.size.x <= 6.11 and bounds.size.z <= 6.11
		for i: int in mesh.instance_count:
			var source: MeshInstance3D = _batcher.sources[cursor]
			var tile: Node3D = source.get_parent() as Node3D
			var file: String = tile.scene_file_path.get_file()
			paths[file] = int(paths.get(file, 0)) + 1
			var pose: Transform3D = batch.global_transform * mesh.get_instance_transform(i)
			var box: AABB = pose * mesh.mesh.get_aabb()
			for light: OmniLight3D in pickups:
				var closest: Vector3 = light.global_position.clamp(box.position, box.end)
				protected = protected and closest.distance_to(light.global_position) >= light.omni_range
			exact = exact and mesh.mesh == source.mesh and pose.is_equal_approx(source.global_transform)
			exact = exact and not source.visible and batch.visible and batch.layers == source.layers
			exact = exact and batch.cast_shadow == source.cast_shadow
			for surface: int in mesh.mesh.get_surface_count():
				var mat: Material = batch.material_override
				if mat == null:
					mat = mesh.mesh.surface_get_material(surface)
				exact = exact and source.get_active_material(surface) == mat
			var body: StaticBody3D = tile.get_node("Collision") as StaticBody3D
			var shape: CollisionShape3D = body.get_node("CollisionShape3D") as CollisionShape3D
			collision = collision and shape.shape != null and not shape.disabled and body.collision_layer != 0
			grouped = grouped and source.is_in_group(&"scene_ground" if file == "V2Floor.tscn" else &"scene_surface")
			cursor += 1
	u.data["sources"] = paths
	u.data["batch_count"] = _batcher.batches.size()
	# The new glass hall replaces 100 individual opaque vault bays with one
	# shell. Count those removals explicitly, preserving the original scope.
	var replaced: int = 0
	for bay: Node3D in level.get_node("Generated/Ceilings").get_children():
		if not bay.visible and bay.position.y >= 17.0 and bay.scene_file_path.ends_with("V2Vault.tscn"):
			replaced += 1
	u.check(replaced == 100 and level.get_node("GlassHall/Roof").is_visible_in_tree(), "one barrel vault replaces a hundred vault tiles")
	u.check(cursor == _batcher.sources.size() and cursor + replaced > 225, "static coverage")
	u.check(pickups.size() == 15 and protected, "pickup pools keep individual lighting")
	u.check(exact, "transforms, materials, masks and shadows unchanged")
	u.check(bounded, "six-metre cell bounds")
	u.check(grouped and collision, "source group membership and collisions")
	u.check(paths.size() == 4 and paths.has("V2Vault.tscn") and paths.has("V2Floor.tscn")
		and paths.has("V2WallBlind.tscn") and paths.has("V2WallBlindTall.tscn"), "static tile types")
	print("FIELD_BATCHES_COUNT ", paths, " -> ", _batcher.batches.size())


func _compare(label: String, tier: StringName) -> void:
	_lens.global_position = VIEWS[label][0]
	_lens.look_at(VIEWS[label][1])
	var tag: String = "%s_%s" % [tier, label]
	var a: Dictionary = await _sample(false)
	var before: Image = root.get_texture().get_image()
	var b: Dictionary = await _sample(true)
	var after: Image = root.get_texture().get_image()
	before.save_png(u.out_dir.path_join(tag + "_before.png"))
	after.save_png(u.out_dir.path_join(tag + "_after.png"))
	var delta_sum: float = 0.0
	var large: int = 0
	var samples: int = 0
	for y: int in range(0, before.get_height(), 3):
		for x: int in range(0, before.get_width(), 3):
			var change: float = absf(before.get_pixel(x, y).get_luminance() - after.get_pixel(x, y).get_luminance())
			delta_sum += change
			large += int(change > 0.08)
			samples += 1
	var mae: float = delta_sum / samples
	var changed: float = float(large) / samples
	var lights: Array = _lights_in_view(_lens)
	u.data[tag] = {"before": a, "after": b, "luma_mae": mae, "changed": changed, "lights": lights[0]}
	u.check(lights[0] <= 32, tag + " lights")
	u.check(mae < 0.002 and changed < 0.003, tag + " image stability")
	u.check(int(b.calls) < int(a.calls) * 0.9, tag + " visible draw calls down at least ten percent")
	u.check(int(b.primitives) < int(a.primitives) * 1.11, tag + " bounded culling cost")
	print("FIELD_BATCHES_VIEW ", tag, " ", u.data[tag])


func _sample(on: bool) -> Dictionary:
	for source: MeshInstance3D in _batcher.sources:
		source.visible = not on
	for batch: MultiMeshInstance3D in _batcher.batches:
		batch.visible = on
	var calls: Array[int] = []
	var primitives: Array[int] = []
	var clock: Array[float] = []
	var cpu: Array[float] = []
	for frame: int in 7:
		await RenderingServer.frame_post_draw
	var last: int = Time.get_ticks_usec()
	for frame: int in SAMPLE_COUNT:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		clock.append((now - last) / 1000.0)
		last = now
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()))
		calls.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		primitives.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
	calls.sort()
	primitives.sort()
	clock.sort()
	cpu.sort()
	var mid: int = SAMPLE_COUNT >> 1
	return {"calls": calls[mid], "primitives": primitives[mid], "wall_ms": clock[mid], "cpu_ms": cpu[mid]}
