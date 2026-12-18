extends SceneTree
## Compare every retained vertex, face and material, then run the staged wrist
## through all six dialogue lines. The fixtures are local to this test.

const Story = preload("res://game/induction/last_train_story.gd")
const BOOTH: String = "res://tests/seven/harness_hand_rig.tscn"
const ATTACHMENTS: Array[String] = [
	"Helm/Lantern", "Helm/Head/Enamel", "Plate/Belltower", "Plate/Chest/Enamel"
]
const CUT: float = 0.7276
const SAMPLE: Dictionary[StringName, int] = {
	&"promise": 13, &"window": 15, &"late": 9, &"here": 14, &"ticket": 7, &"home": 4
}

var out: String
var checks: int = 0
var errors: int = 0
var samples: int = 0
var camera: Camera3D
var rig: Skeleton3D
var clip: AnimationPlayer
var acting: SkeletonModifier3D
var body: MeshInstance3D
var gear: MeshInstance3D
var hand: Node3D
var fingers: Skeleton3D
var glove: MeshInstance3D
var ride: SkeletonModifier3D
var collar: MeshInstance3D
var old_body: ArrayMesh
var old_gear: ArrayMesh
var wrist: int
var wrist_error: float = 0.0
var last: Array[Transform3D] = []


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		print("HAND_FAILED ", message)


func _run() -> void:
	out = OS.get_environment("CHECK_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless":
		print("HAND_FAILED requires CHECK_OUT and a rendered window")
		quit(1)
		return
	var booth: Node3D = load(BOOTH).instantiate()
	root.add_child(booth)
	camera = booth.get_node("Camera")
	rig = booth.get_node("Marine/Model/Armature/Skeleton3D")
	clip = booth.get_node("Marine/AnimationPlayer")
	clip.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	acting = rig.get_node("Acting")
	body = rig.get_node("char1")
	gear = rig.get_node("Harness/Fittings")
	old_body = body.mesh
	old_gear = gear.mesh
	hand = rig.get_node("HandAct")
	ride = rig.get_node("Ride")
	collar = rig.get_node("Gorget/Enamel")
	fingers = hand.get_node("Wrist/Fingers")
	glove = fingers.get_node("Glove")
	wrist = rig.find_bone("LeftHand")
	last.resize(body.skin.get_bind_count())
	rig.skeleton_updated.connect(_record)
	_expect(rig.get_bone_count() == 24 and wrist >= 0, "untouched source skeleton")
	_expect(fingers.get_bone_count() == 16, "palm and fifteen articulated links")
	_restored("initial")
	_validate_trim(old_body, hand.get("reach_body"))
	_validate_trim(old_gear, hand.get("reach_fittings"), true)
	await _transitions()
	if not errors:
		await _sample_lines()
	hand.call("reset")
	_restored("dialogue ended")
	hand.call("frame", &"promise", 0.64)
	rig.remove_child(hand)
	_restored("scene detached")
	hand.free()
	rig.skeleton_updated.disconnect(_record)
	booth.queue_free()
	await process_frame
	print("HAND_RESULT checks=", checks, " failures=", errors, " poses=", samples, " wrist_error_m=", wrist_error)
	quit(1 if errors else 0)


func _validate_trim(original: ArrayMesh, trimmed: ArrayMesh, has_cuff: bool = false) -> void:
	var source: Array = original.surface_get_arrays(0)
	var dest: Array = trimmed.surface_get_arrays(0)
	var remap: PackedInt32Array = PackedInt32Array()
	var kept: int = 0
	for p: Vector3 in source[Mesh.ARRAY_VERTEX]:
		if p.x > CUT:
			remap.append(-1)
		else:
			remap.append(kept)
			kept += 1
	_expect(kept > 0 and kept < remap.size(), "left palm removed")
	_expect(kept + (84 if has_cuff else 0) == dest[Mesh.ARRAY_VERTEX].size(), "exact retained vertex count")
	for field: int in Mesh.ARRAY_INDEX:
		if source[field] == null:
			_expect(dest[field] == null, "no replacement attribute")
			continue
		var stride: int = source[field].size() / remap.size()
		var changed: int = 0
		for i: int in remap.size():
			if remap[i] >= 0:
				for k: int in stride:
					if source[field][i * stride + k] != dest[field][remap[i] * stride + k]:
						changed += 1
		_expect(changed == 0, "retained attribute %d changed %d" % [field, changed])
	var before: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	var after: PackedInt32Array = dest[Mesh.ARRAY_INDEX]
	var expected: PackedInt32Array = PackedInt32Array()
	for i: int in range(0, before.size(), 3):
		var a: int = remap[before[i]]
		var b: int = remap[before[i + 1]]
		var c: int = remap[before[i + 2]]
		if a >= 0 and b >= 0 and c >= 0:
			expected.append(a)
			expected.append(b)
			expected.append(c)
	_expect(after.slice(0, expected.size()) == expected, "unchanged right hand and body triangles")
	_expect(after.size() - expected.size() == (126 if has_cuff else 0), "only the wrist seam is new")
	if has_cuff:
		var added: PackedVector3Array = dest[Mesh.ARRAY_VERTEX].slice(kept)
		var wrong: int = 0
		for p: Vector3 in added:
			if p.x < 0.70 or p.x > 0.744 or p.y < 1.30 or p.y > 1.41:
				wrong += 1
		_expect(wrong == 0, "gasket stays inside the joint")
	var material: Material = original.surface_get_material(0)
	var retained: Material = trimmed.surface_get_material(0)
	if material == null:
		_expect(retained == null, "preserved material override")
	else:
		for property: Dictionary in material.get_property_list():
			if (property.usage & PROPERTY_USAGE_STORAGE) != 0:
				_expect(material.get(property.name) == retained.get(property.name), property.name)
	print("HAND_TRIM ", trimmed.resource_path, " kept=", kept, " removed_faces=", (before.size() - expected.size()) / 3)


func _restored(label: String) -> void:
	_expect(not hand.visible and body.mesh == old_body and gear.mesh == old_gear, label)


func _stats() -> Vector2i:
	for i: int in 3:
		await process_frame
		await RenderingServer.frame_post_draw
	var channel: int = Viewport.RENDER_INFO_TYPE_VISIBLE
	return Vector2i(
		root.get_render_info(channel, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		root.get_render_info(channel, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	)


func _links() -> PackedVector4Array:
	var saved: PackedVector4Array = PackedVector4Array()
	for i: int in fingers.get_bone_count():
		var q: Quaternion = fingers.get_bone_pose_rotation(i)
		saved.append(Vector4(q.x, q.y, q.z, q.w))
	return saved


func _transitions() -> void:
	clip.play(&"idle_look")
	clip.seek(3.71, true)
	camera.position = Vector3(-1.87, 1.53, -3.63)
	camera.look_at(Vector3(0, 1.1, -0.09))
	var before: Vector2i = await _stats()
	hand.call("frame", &"here", 0.70)
	var opened: PackedVector4Array = _links()
	var after: Vector2i = await _stats()
	print("HAND_COST before=", before, " after=", after, " delta=", after - before)
	_expect(after.x == before.x + 1, "one extra draw")
	_expect(after.y > before.y and after.y - before.y <= 5200, "triangle increment")
	_expect(glove.layers == body.layers and glove.is_visible_in_tree(), "wrist is visible")
	hand.call("frame", &"home", 0.0)
	var moved: int = 0
	var closed: PackedVector4Array = _links()
	for i: int in range(1, closed.size()):
		if closed[i].distance_to(opened[i]) > 0.05:
			moved += 1
	_expect(moved == 15, "all digit joints move")
	hand.call("frame", &"here", 0.70)
	_expect(_links() == opened, "backward seeks are deterministic")
	for pair: Array in [[&"here", &"ticket"], [&"ticket", &"home"]]:
		hand.call("frame", pair[0], 1.0)
		var end: PackedVector4Array = _links()
		hand.call("frame", pair[1], 0.0)
		_expect(_links() == end, "matching terminal poses")
	hand.call("frame", &"flood", 0.7)
	_restored("non-dialogue hand stays original")
	hand.call("frame", &"ticket", 0.08)
	hand.call("frame", &"ticket", NAN)
	_restored("invalid frame clears the gesture")
	hand.call("frame", &"ticket", 0.08)
	hand.set("enabled", false)
	_restored("disabled mid-take")
	hand.call("frame", &"ticket", 0.08)
	_restored("disabled hand ignores frames")
	hand.set("enabled", true)
	hand.call("frame", &"window", 0.22)
	hand.call("reset")
	hand.call("reset")
	_restored("skip and repeated reset")


func _record() -> void:
	for i: int in last.size():
		var index: int = rig.find_bone(body.skin.get_bind_name(i))
		last[i] = rig.global_transform * rig.get_bone_global_pose(index) * body.skin.get_bind_pose(i)


func _write_pose(io: FileAccess, t: Transform3D) -> void:
	var data: PackedVector3Array = PackedVector3Array([t.basis.x, t.basis.y, t.basis.z, t.origin])
	io.store_buffer(data.to_byte_array())


func _write_mesh(io: FileAccess, part: MeshInstance3D) -> void:
	var data: Array = part.mesh.surface_get_arrays(0)
	var count: int = data[Mesh.ARRAY_VERTEX].size()
	var indices: PackedInt32Array = PackedInt32Array()
	if data[Mesh.ARRAY_INDEX] == null:
		for i: int in count:
			indices.append(i)
	else:
		indices = data[Mesh.ARRAY_INDEX]
	io.store_pascal_string(String(rig.get_path_to(part)))
	io.store_32(count)
	io.store_32(indices.size())
	io.store_buffer(data[Mesh.ARRAY_VERTEX].to_byte_array())
	if part.skin != null:
		io.store_buffer(data[Mesh.ARRAY_BONES].to_byte_array())
		io.store_buffer(data[Mesh.ARRAY_WEIGHTS].to_byte_array())
	else:
		var bones: PackedInt32Array = PackedInt32Array()
		var weights: PackedFloat32Array = PackedFloat32Array()
		bones.resize(count * 4)
		weights.resize(count * 4)
		for i: int in count:
			weights[i * 4] = 1.0
		io.store_buffer(bones.to_byte_array())
		io.store_buffer(weights.to_byte_array())
	io.store_buffer(indices.to_byte_array())


func _sample_lines() -> void:
	hand.call("frame", &"promise", 0.0)
	var steps: int = 160 if OS.get_cmdline_user_args().has("dense") else 20
	var io: FileAccess = FileAccess.open(out.path_join("hand.bin"), FileAccess.WRITE)
	io.store_32(SAMPLE.size() * (steps + 1))
	io.store_32(last.size())
	io.store_32(fingers.get_bone_count())
	io.store_32(ATTACHMENTS.size())
	for part: MeshInstance3D in [body, glove, gear, collar]:
		_write_mesh(io, part)
	for path: String in ATTACHMENTS:
		_write_mesh(io, rig.get_node(path))
	for i: int in last.size():
		_expect(collar.skin.get_bind_name(i) == body.skin.get_bind_name(i), "matching collar skin")
		_expect(collar.skin.get_bind_pose(i) == body.skin.get_bind_pose(i), "matching collar transform")
	var story: Story = Story.new()
	for order: int in story.sequences:
		var start: float = 0.0
		for part: Story.Beat in story.sequences[order]:
			var name: StringName = StringName(part.id)
			if SAMPLE.has(name):
				for step: int in steps + 1:
					var t: float = float(step) / steps
					var elapsed: float = t * part.duration
					var progress: float = (start + elapsed) / story.length_of(order)
					clip.seek(lerpf(3.5, 3.97, t), true)
					acting.call("sample_role", name, elapsed, part.duration, progress)
					ride.call("pose", name == &"home", t)
					hand.call("frame", name, t)
					await process_frame
					await RenderingServer.frame_post_draw
					_sample(io, name, t)
					if step * 20 == SAMPLE[name] * steps:
						await _shoot(name)
			start += part.duration
	io.close()
	_expect(samples == SAMPLE.size() * (steps + 1), "all six lines sampled")
	_expect(wrist_error < 0.0001, "glove follows the live wrist on the same frame")


func _sample(io: FileAccess, name: StringName, t: float) -> void:
	_expect(glove.is_visible_in_tree() and body.mesh != old_body and gear.mesh != old_gear, "one left palm")
	var wrist_pose: Transform3D = last[wrist] * body.skin.get_bind_pose(wrist).affine_inverse()
	var link: Transform3D = hand.get_node("Wrist").global_transform
	wrist_error = maxf(wrist_error, wrist_pose.origin.distance_to(link.origin))
	_expect(wrist_pose.basis.is_equal_approx(link.basis), "wrist orientation")
	io.store_pascal_string("%s@%.5f" % [name, t])
	for pose: Transform3D in last:
		_write_pose(io, pose)
	for i: int in fingers.get_bone_count():
		var live: Transform3D = fingers.global_transform * fingers.get_bone_global_pose(i)
		_write_pose(io, live * glove.skin.get_bind_pose(i))
	for path: String in ATTACHMENTS:
		_write_pose(io, rig.get_node(path).global_transform)
	samples += 1


func _shoot(name: StringName) -> void:
	var center: Vector3 = fingers.to_global(Vector3(8, 1.5, 0.5))
	camera.global_position = center + Vector3(-0.48, 0.15, -0.59)
	camera.look_at(center)
	await process_frame
	await RenderingServer.frame_post_draw
	var path: String = out.path_join(name + ".png")
	_expect(root.get_texture().get_image().save_png(path) == OK, "saved " + name)
