extends SceneTree
## Render the shared performer under controlled light. No map or network needed.
## Run in a rendered window with CHECK_OUT set to a disposable capture folder.

const Story = preload("res://game/induction/last_train_story.gd")
const Gestures = preload("res://game/seven/performance/gestures.gd")
const RIG: String = "res://tests/seven/harness_rig.tscn"
const TIERS: Array[StringName] = [&"low", &"medium", &"high"]
const BASE_PARTS: Array[String] = ["char1", "Helm/Lantern", "Plate/Belltower"]
const CLIPS: Array[StringName] = [
	&"idle_look", &"walk", &"walk_heavy", &"walk_casual", &"melee_swing",
	&"finisher_sweep", &"finisher_leap", &"finisher_stomp"
]
const LINES: Array[StringName] = [&"here", &"home", &"flood", &"above"]
const FACE_BUDGET: int = 16000
const CONTACT_STEPS: int = 20

var out: String
var checks: int = 0
var errors: int = 0
var camera: Camera3D
var clip: AnimationPlayer
var rig: Skeleton3D
var acting: SkeletonModifier3D
var mesh: MeshInstance3D
var bind_xform: Array[Transform3D] = []
var points: PackedVector3Array
var bones: PackedInt32Array
var weights: PackedFloat32Array
var indices: PackedInt32Array
var max_edge: float = 0.0
var poses: int = 0
var updates: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		print("HARNESS_FAILED ", message)
		errors += 1


func _run() -> void:
	out = OS.get_environment("CHECK_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless":
		print("HARNESS_FAILED requires CHECK_OUT and a rendered window")
		quit(1)
		return
	var booth: Node3D = load(RIG).instantiate()
	root.add_child(booth)
	rig = booth.get_node("Marine/Model/Armature/Skeleton3D")
	acting = rig.get_node("Acting")
	clip = booth.get_node("Marine/AnimationPlayer")
	clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	camera = booth.get_node("Camera")
	mesh = rig.get_node("Harness/Fittings")
	_check_bind()
	if not errors:
		rig.skeleton_updated.connect(_capture_bind)
		await _check_budget(booth.get_node("EffectsDirector"))
		await _check_poses()
		if OS.get_cmdline_user_args().has("contacts"):
			await _record_contacts()
		rig.skeleton_updated.disconnect(_capture_bind)
	booth.queue_free()
	await process_frame
	print("HARNESS_RESULT checks=", checks, " failures=", errors, " poses=", poses, " longest_edge_m=", max_edge)
	quit(1 if errors else 0)


func _check_bind() -> void:
	var performer: MeshInstance3D = rig.get_node("char1")
	_expect(performer.mesh.resource_path.ends_with("performer.res"), "original clothed body")
	_expect(mesh.get_node(mesh.skeleton) == rig, "same rig as body")
	_expect(mesh.skin.get_bind_count() == performer.skin.get_bind_count(), "original joint count")
	_expect(mesh.mesh.get_surface_count() == 1, "one surface")
	_expect(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow pass")
	_expect(mesh.get_parent().get_child_count() == 1, "one visible child")
	for i: int in mesh.skin.get_bind_count():
		_expect(mesh.skin.get_bind_name(i) == performer.skin.get_bind_name(i), "joint %d" % i)
		_expect(mesh.skin.get_bind_pose(i).is_equal_approx(performer.skin.get_bind_pose(i)), "bind %d" % i)
		bind_xform.append(Transform3D.IDENTITY)
	var data: Array = mesh.mesh.surface_get_arrays(0)
	points = data[Mesh.ARRAY_VERTEX]
	bones = data[Mesh.ARRAY_BONES]
	weights = data[Mesh.ARRAY_WEIGHTS]
	indices = data[Mesh.ARRAY_INDEX]
	_expect(indices.size() > 0 and indices.size() <= 3 * FACE_BUDGET, "triangle budget")
	_expect(bones.size() == 4 * points.size() and weights.size() == bones.size(), "four influences")
	var invalid: int = 0
	for i: int in points.size():
		var total: float = 0.0
		for slot: int in 4:
			var k: int = i * 4 + slot
			total += weights[k]
			if bones[k] < 0 or bones[k] >= bind_xform.size():
				invalid += 1
		if absf(total - 1.0) > 0.0001 or not points[i].is_finite():
			invalid += 1
	_expect(invalid == 0, "finite vertices and normalized skin")


func _capture_bind() -> void:
	updates += 1
	for i: int in bind_xform.size():
		var bone: int = rig.find_bone(mesh.skin.get_bind_name(i))
		bind_xform[i] = rig.global_transform * rig.get_bone_global_pose(bone) * mesh.skin.get_bind_pose(i)


func _check_pose(label: StringName) -> void:
	var live: PackedVector3Array = PackedVector3Array()
	live.resize(points.size())
	var invalid: int = 0
	for i: int in points.size():
		var p: Vector3 = Vector3.ZERO
		for slot: int in 4:
			var k: int = i * 4 + slot
			p += (bind_xform[bones[k]] * points[i]) * weights[k]
		if not p.is_finite() or p.length_squared() > 36.0:
			invalid += 1
		live[i] = p
	var edge: float = 0.0
	for i: int in range(0, indices.size(), 3):
		var a: Vector3 = live[indices[i]]
		var b: Vector3 = live[indices[i + 1]]
		var c: Vector3 = live[indices[i + 2]]
		edge = maxf(edge, maxf(a.distance_squared_to(b), maxf(b.distance_squared_to(c), c.distance_squared_to(a))))
	max_edge = maxf(max_edge, sqrt(edge))
	_expect(invalid == 0, "%s vertices remain on stage" % label)
	_expect(edge > 0.0001 and edge < 0.14 * 0.14, "%s no long stretched triangles" % label)
	poses += 1


func _frame(eye: Vector3, target: Vector3) -> void:
	camera.global_position = eye
	camera.look_at(target)
	await process_frame
	await RenderingServer.frame_post_draw


func _capture(name: String) -> void:
	var frame: Image = root.get_texture().get_image()
	_expect(frame.save_png(out.path_join(name + ".png")) == OK, "saved " + name)


func _stats(on: bool) -> Vector2i:
	mesh.visible = on
	for i: int in 3:
		await process_frame
		await RenderingServer.frame_post_draw
	var r: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
		root.get_render_info(r, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		root.get_render_info(r, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)


func _check_budget(director: Node) -> void:
	clip.play(&"idle_look")
	clip.seek(3.71, true)
	await _frame(Vector3(-1.76, 1.46, -3.63), Vector3(0.0, 1.1, -0.09))
	for tier: StringName in TIERS:
		director.call("set_quality", tier)
		_expect(director.get("quality_level") == tier, "actual quality preset")
		var before: Vector2i = await _stats(false)
		for path: String in BASE_PARTS:
			_expect(rig.get_node(path).is_visible_in_tree(), "base remains visible " + path)
		var baseline: Image = root.get_texture().get_image()
		var after: Vector2i = await _stats(true)
		var live: Image = root.get_texture().get_image()
		var changed: int = 0
		for y: int in range(0, live.get_height(), 4):
			for x: int in range(0, live.get_width(), 4):
				if live.get_pixel(x, y) != baseline.get_pixel(x, y):
					changed += 1
		var ratio: float = float(16 * changed) / (live.get_width() * live.get_height())
		_expect(ratio > 0.001 and ratio < 0.2, "visible but local fitting coverage")
		var delta: Vector2i = after - before
		print("HARNESS_BUDGET tier=", tier, " before=", before, " after=", after, " delta=", delta, " changed=", ratio)
		_expect(delta.x == 1, "one additional draw")
		_expect(delta.y == indices.size() / 3, "one visible indexed pass")
	_capture("full")
	rig.hide()
	_expect(not mesh.is_visible_in_tree(), "armour follows stage hide")
	rig.show()
	_expect(mesh.is_visible_in_tree(), "armour follows stage reveal")


func _check_poses() -> void:
	await _frame(Vector3(-1.30, 1.43, -2.12), Vector3(-0.03, 1.50, -0.23))
	_capture("half")
	await _frame(Vector3(-1.37, 1.74, -0.98), Vector3(-0.37, 1.84, -0.06))
	_capture("badge")
	for line: StringName in LINES:
		acting.call("sample_role", line, 0.51, 1.0, 0.51)
		clip.seek(3.71, true)
		await _frame(Vector3(-1.95, 1.78, -1.82), Vector3(-0.07, 1.68, -0.16))
		_capture(line)
		_check_pose(line)
	acting.active = false
	for action: StringName in CLIPS:
		clip.play(action)
		for phase: float in [0.17, 0.5, 0.84]:
			clip.seek(phase * clip.current_animation_length, true)
			await process_frame
			await RenderingServer.frame_post_draw
			_check_pose(action)
	clip.stop()
	rig.reset_bone_poses()
	await _frame(Vector3(-1.31, 2.025, -0.375), Vector3(-0.994, 1.77, -0.114))
	_capture("hand")
	await _frame(Vector3(-0.31, 0.65, -1.88), Vector3(-0.31, 0.61, 0.0))
	_capture("greaves")


func _record_contacts() -> void:
	# Export actual Godot mesh streams and evaluated poses for the offline
	# triangle test. Keep the Python check independent of the CAD generator.
	var io: FileAccess = FileAccess.open(out.path_join("contacts.bin"), FileAccess.WRITE)
	io.store_32(Gestures.HAND.size() * (CONTACT_STEPS + 1))
	io.store_32(bind_xform.size())
	for part: MeshInstance3D in [rig.get_node("char1"), mesh]:
		var data: Array = part.mesh.surface_get_arrays(0)
		io.store_32(data[Mesh.ARRAY_VERTEX].size())
		io.store_32(data[Mesh.ARRAY_INDEX].size())
		for field: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
			io.store_buffer(data[field].to_byte_array())
	var story: Story = Story.new()
	acting.active = true
	clip.play(&"idle_look")
	rig.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	var lines: int = 0
	var recorded: int = 0
	for order: int in story.sequences:
		var start: float = 0.0
		for part: Story.Beat in story.sequences[order]:
			var name: StringName = StringName(part.id)
			if Gestures.HAND.has(name):
				lines += 1
				for step: int in CONTACT_STEPS + 1:
					var t: float = float(step) / CONTACT_STEPS
					var elapsed: float = t * part.duration
					var progress: float = (start + elapsed) / story.length_of(order)
					clip.seek(lerpf(3.5, 3.97, t), true)
					acting.call("sample_role", name, elapsed, part.duration, progress)
					var before: int = updates
					rig.advance(1.0 / 60.0)
					await process_frame
					if updates <= before:
						_expect(false, "missing post-modifier pose")
						io.close()
						return
					io.store_pascal_string("%s@%.2f" % [name, t])
					for pose: Transform3D in bind_xform:
						var matrix: PackedVector3Array = PackedVector3Array(
							[pose.basis.x, pose.basis.y, pose.basis.z, pose.origin]
						)
						io.store_buffer(matrix.to_byte_array())
					recorded += 1
			start += part.duration
	io.close()
	_expect(lines > 0 and lines == Gestures.HAND.size(), "all planted lines recorded")
	print("HARNESS_CONTACT_DATA lines=", lines, " poses=", recorded)
