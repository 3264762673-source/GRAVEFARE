extends "res://tests/d54/m1_check.gd"
## Render authored shots in the real level with the real skeletal modifiers.
## The movie is sampled with game time suspended to make camera faults reproducible.

const MOUNTS: Array[String] = ["Helm/Lantern", "Plate/Belltower"]
var lens: Camera3D
var shot: Node
var skeleton: Skeleton3D
var widest_error: float
var matched: int
var blocked: Array[String] = []
var outside: Array[String] = []
var framing: Array[Dictionary] = []


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/oath/film")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	if DisplayServer.get_name() == "headless":
		u.check(false, "film test requires an actual renderer")
		u.finish("FIELD_FILM_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	for frame in 800:
		if not game.boot_loading():
			break
		await process_frame
	game.touch.force_visible = true
	game.start_induction()
	player = game.player
	level = game.level
	shot = level.get_node("Orders")
	lens = shot.get_node("Camera")
	skeleton = shot.get_node("Stage/Marine/Model/Armature/Skeleton3D")
	skeleton.skeleton_updated.connect(_match_pose)
	shot.set_process(false)
	await u.frames(16)
	var original: MeshInstance3D = skeleton.get_node("char1")
	u.check(original.mesh.resource_path.ends_with("performer.res") and original.skin != null, "closed gloves on original skin")
	await _check_fabric()
	shot.play_order(0, player)
	var poses: Array[Transform3D] = []
	for index in 13:
		if index > 0:
			shot.play_order(index, player)
		for point in [12, 32, 52, 74, 88]:
			var t: float = point * 0.01
			# Seek the same complete cue as playback. _sample alone places
			# the set camera before RailDrama positions the foreground actor.
			shot.elapsed = shot._duration * t
			shot._sample_timeline(shot.elapsed, false)
			await process_frame
			await RenderingServer.frame_post_draw
			var label: String = "%02d_%02d" % [index, point]
			_frame_hero(label)
			poses.append(skeleton.get_node("Helm").global_transform)
			if point in [32, 74] or index in [1, 3, 8, 12]:
				await u.screenshot(label)
	u.check(poses.size() == 65, "all 13 angles sampled, including inserts")
	skeleton.skeleton_updated.disconnect(_match_pose)
	u.check(matched >= poses.size(), "post-modifier frames")
	u.check(widest_error < 0.002, "fittings follow rig")
	u.check(outside.is_empty(), "visor stays within film gate " + str(outside))
	u.check(blocked.is_empty(), "visor in view " + str(blocked))
	u.data["samples"] = poses.size()
	u.data["framing"] = framing
	u.data["occluded"] = blocked
	u.data["outside"] = outside
	u.data["matched"] = matched
	u.data["attachment_error"] = widest_error
	game.open_main_menu()
	await u.frames(5)
	u.finish("FIELD_FILM_RESULT")


func _check_fabric() -> void:
	var flag: Node3D = skeleton.get_node("Plate/Pennant")
	shot.play_order(6, player)
	var spindle: MeshInstance3D = flag.get_node("Hasp")
	var cloth: ShaderMaterial = flag.get_node("Cloth").material_override
	var yarn: Texture2D = cloth.get_shader_parameter(&"twill")
	u.check(spindle.mesh is ArrayMesh and spindle.mesh.get_surface_count() == 1, "single spindle casting")
	u.check(spindle.mesh.get_aabb().has_point(Vector3.ZERO), "pin inside spindle")
	u.check(yarn != null and yarn.get_height() <= 512 and yarn.get_width() > 200, "bounded cloth map")
	var start_count: int = flag.updates
	var drift: float = 0.0
	var max_length: float = 0.0
	var finite: bool = true
	var stretch: float = 0.0
	for i in 75:
		shot._sample(float(i) / 75.0)
		await RenderingServer.frame_post_draw
		var knots: PackedVector3Array = flag._pos
		var pin: Vector3 = flag.global_position
		var tip: Vector3 = knots[12]
		drift = maxf(drift, knots[0].distance_to(pin))
		max_length = maxf(max_length, tip.distance_to(pin))
		stretch = maxf(stretch, (tip - pin).slide(Vector3.UP).length())
		finite = finite and tip.is_finite() and tip.y < pin.y
		if i in [14, 41, 65]:
			await u.screenshot("pennant_%d" % i)
	var advances: int = flag.updates - start_count
	var footing: Node3D = shot.get_node("Stage/Footing")
	u.check(footing.steps > 0 and footing.steps < 8, "landings per walk %d" % footing.steps)
	u.data["landings"] = footing.steps
	u.check(advances == 75, "standard follows all 75 samples (%d)" % advances)
	u.check(drift < 0.002, "pin position %.5f" % drift)
	u.check(finite and max_length < flag.drop * 1.25, "cloth bounded %.3f" % max_length)
	u.check(stretch > 0.08, "visible follow through")
	u.data["fabric"] = {"updates": advances, "pin_error": drift, "span_m": max_length, "sway_m": stretch}


func _match_pose() -> void:
	# Attachments update while the skeletal modifier is applied. A later read
	# of the skeleton (e.g. frame_post_draw) only sees the restored base pose.
	if not skeleton.is_visible_in_tree():
		return
	matched += 1
	for path: String in MOUNTS:
		var mount: BoneAttachment3D = skeleton.get_node(path).get_parent()
		var pose: Vector3 = skeleton.get_bone_global_pose(mount.bone_idx).origin
		widest_error = maxf(widest_error, pose.distance_to(mount.position) * skeleton.global_basis.x.length())


func _frame_hero(label: String) -> void:
	for path: String in MOUNTS:
		var part: MeshInstance3D = skeleton.get_node(path)
		var mount: BoneAttachment3D = part.get_parent()
		u.check(part.is_visible_in_tree() and mount.bone_idx >= 0 and part.mesh != null, label + path)
	var mask: MeshInstance3D = skeleton.get_node(MOUNTS[0])
	var p: Vector3 = mask.to_global(mask.get_aabb().get_center())
	var uv: Vector2 = lens.unproject_position(p) / root.get_visible_rect().size
	if lens.is_position_behind(p) or uv.y < 0.075 or uv.y > 0.925 or uv.x < 0.1 or uv.x > 0.96:
		outside.append(label)
	var query := PhysicsRayQueryParameters3D.create(lens.global_position, p, 1, [player.get_rid()])
	var contact: Dictionary = lens.get_world_3d().direct_space_state.intersect_ray(query)
	if not contact.is_empty():
		blocked.append(label + " " + str(contact.collider.name))
	framing.append({"label": label, "x": uv.x, "y": uv.y})
