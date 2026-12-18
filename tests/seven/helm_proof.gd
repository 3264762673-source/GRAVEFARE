extends SceneTree
## Repeatable renders of the same real actor, bind, timings and lights.
## CHECK_OUT should point to an existing disposable directory.

const BOX: PackedScene = preload("res://tests/seven/helm_lightbox.tscn")
const MOVES: Array[Vector4] = [
	Vector4(0.0, 5.0, 1.0, 0.48),
	Vector4(46.0, -4.0, 0.79, 0.20),
	Vector4(-58.0, 18.0, 0.66, 0.04),
	Vector4(-12.0, 32.0, 0.62, 0.13),
	Vector4(-5.0, -1.0, 0.77, 0.83),
	Vector4(165.0, 60.0, 0.87, 0.08),
	Vector4(0.0, -12.0, 1.93, 0.72),
]
const VIEWS: Array[String] = ["full", "key", "ear", "high", "dial", "nape", "wide"]

const MOTIONS: Dictionary[StringName, float] = {
	&"idle_look": 0.16,
	&"walk_heavy": 0.36,
	&"stance": 0.70,
	&"melee_swing": 0.31,
	&"finisher_combo": 0.64,
	&"execution": 0.48,
	&"finisher_leap": 0.7,
	&"finisher_stomp": 0.38,
}

var out: String
var checks: int = 0
var errors: int = 0
var triangles: int = 0
var draws: int = 0


func _initialize() -> void:
	_walk.call_deferred()


func _expect(value: bool, note: String) -> void:
	checks += 1
	if not value:
		print("CHECK FAILED: ", note)
		errors += 1


func _walk() -> void:
	out = OS.get_environment("CHECK_OUT")
	if out.is_empty() or DisplayServer.get_name() == "headless":
		print("CHECK FAILED: Supply a rendered window and CHECK_OUT")
		quit(1)
		return
	var booth: Node3D = BOX.instantiate()
	root.add_child(booth)
	var camera: Camera3D = booth.get_node("Camera")
	var rig: Skeleton3D = booth.get_node("Marine/Model/Armature/Skeleton3D")
	var clip: AnimationPlayer = booth.get_node("Marine/AnimationPlayer")
	var old: bool = OS.get_cmdline_user_args().has("baseline")
	var helmet: MeshInstance3D = rig.get_node("Helm/Lantern")
	var badge: MeshInstance3D = rig.get_node("Plate/Belltower")
	if not old:
		_attach(rig.get_node("Helm"), "Head")
		_attach(rig.get_node("Plate"), "Chest")
		if not OS.get_cmdline_user_args().has("bare"):
			_attach(rig, "Gorget")
	clip.play(&"idle_look")
	clip.seek(3.71, true)
	clip.pause()
	await process_frame
	await process_frame
	var head: Vector3 = helmet.to_global(helmet.get_aabb().get_center())
	var chest: Vector3 = badge.to_global(badge.get_aabb().get_center())
	print("HELM_FIXTURE head=", head, " chest=", chest)
	for i: int in MOVES.size():
		var view: Vector4 = MOVES[i]
		var target: Vector3 = head.lerp(chest, view.w)
		var delta: Vector3 = Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(view.y))
		(
				await _capture(
						camera,
						target,
						view.z * delta.rotated(Vector3.UP, deg_to_rad(view.x)),
						VIEWS[i]
				)
		)
	if OS.get_cmdline_user_args().has("motions"):
		for name: StringName in MOTIONS:
			clip.play(name)
			clip.seek(clip.current_animation_length * MOTIONS[name], true)
			clip.pause()
			await process_frame
			await process_frame
			head = helmet.to_global(helmet.get_aabb().get_center())
			chest = badge.to_global(badge.get_aabb().get_center())
			var face: Vector3 = helmet.global_basis.orthonormalized() * Vector3.BACK
			_expect(head.is_finite() and chest.is_finite(), "finite anchors " + name)
			_expect(
					helmet.is_visible_in_tree() and badge.is_visible_in_tree(),
					"original livery " + name
			)
			await _capture(camera, head.lerp(chest, 0.40), 1.29 * face, name)
	_expect(triangles < 20000 and draws <= 3, "closeup geometry budget")
	var result: FileAccess = FileAccess.open(out.path_join("result.json"), FileAccess.WRITE)
	result.store_string(
			JSON.stringify(
					{
						"ok": errors == 0,
						"data": {
							"checks": checks,
							"failures": errors,
							"triangles": triangles,
							"surfaces": draws,
						},
					}
			)
	)
	result.close()
	print("HELM_BUDGET triangles=%d opaque_surfaces=%d" % [triangles, draws])
	print("HELM_PROOF_RESULT checks=%d failures=%d" % [checks, errors])
	quit(1 if errors else 0)


func _capture(camera: Camera3D, target: Vector3, offset: Vector3, label: String) -> void:
	camera.global_position = target + offset
	camera.look_at(target)
	_expect(camera.is_position_in_frustum(target), label)
	await process_frame
	await RenderingServer.frame_post_draw
	var frame: Image = root.get_texture().get_image()
	_expect(frame.save_png(out.path_join(label + ".png")) == OK, "save " + label)


func _attach(parent: Node3D, id: String) -> void:
	var scene: PackedScene = load("res://game/seven/helm/%s.tscn" % id)
	var attachment: Node3D = scene.instantiate()
	parent.add_child(attachment)
	var instances: Array[Node] = attachment.find_children("*", "MeshInstance3D", true, false)
	_expect(instances.size() == 1, "one draw per fitting")
	for mesh: MeshInstance3D in instances:
		_expect(mesh.get_surface_override_material_count() == 1, "one opaque surface")
		_expect(mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow draw")
		var data: Array = mesh.mesh.surface_get_arrays(0)
		var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var positions: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
		_expect(not positions.is_empty() and positions.size() == normals.size(), "indexed geometry")
		_expect(data[Mesh.ARRAY_COLOR].size() == positions.size(), "paint channels")
		_expect(data[Mesh.ARRAY_TEX_UV2].size() == positions.size(), "lens response")
		_expect(mesh.material_override is ShaderMaterial, "signal shader")
		var errors_at_vertices: int = 0
		for i: int in positions.size():
			if not positions[i].is_finite() or absf(normals[i].length() - 1.0) > 0.001:
				errors_at_vertices += 1
		_expect(errors_at_vertices == 0, "finite unit normals across " + id)
		if id == "Gorget":
			_expect(mesh.get_node(mesh.skeleton) == parent, "collar follows original skeleton")
			var bindings: PackedInt32Array = data[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
			_expect(
					bindings.size() == weights.size() and weights.size() == 4 * positions.size(),
					"four weights per vertex"
			)
			var invalid: int = 0
			for i: int in positions.size():
				var total: float = 0.0
				for j: int in 4:
					var key: int = bindings[i * 4 + j]
					if (parent as Skeleton3D).find_bone(mesh.skin.get_bind_name(key)) == -1:
						invalid += 1
					total += weights[i * 4 + j]
				if absf(total - 1.0) > 0.001:
					invalid += 1
			_expect(invalid == 0, "normalized skin and existing bones")
		@warning_ignore("integer_division")
		triangles += indices.size() / 3
		draws += mesh.mesh.get_surface_count()
		print("HELM_SAMPLE ", id, " size=", mesh.get_aabb().size)
