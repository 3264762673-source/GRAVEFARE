extends "res://tests/seven/field_castings.gd"
## Change only the twelve fixed meshes in the live Belfry. Compare the
## original scene resources in place with the same dressing, then isolate the finish.

const ROOT_PATH: String = "Generated/Navigation/Props/Rims"
const EYES: Dictionary = {
	"west": [Vector3(14.57, 0, 25.83), Vector3(17.85, 0.89, 25.50)],
	"stop": [Vector3(15.88, 0, 24.62), Vector3(17.85, 0.77, 24.76)],
	"south": [Vector3(27.18, 0, 29.35), Vector3(27.10, 0.78, 27.20)],
	"gate": [Vector3(29.16, 0, 28.84), Vector3(28.20, 0.98, 27.20)],
	"north": [Vector3(32.82, 0, 18.65), Vector3(32.9, 0.78, 20.8)],
	"return": [Vector3(30.12, 0, 18.00), Vector3(31.80, 0.95, 20.8)],
}

var _basis: Array[Basis] = []


func _run() -> void:
	await _run_castings(EYES, "DAY_RIMS_RESULT")


func _bind() -> void:
	var source: PackedScene = load(SOURCE_MAP)
	var layout: SceneState = source.get_state()
	var count: int = 0
	var unique: Dictionary[String, int] = {}
	for i: int in layout.get_node_count():
		var path: String = String(layout.get_node_path(i)).trim_prefix("./")
		if not path.begins_with(ROOT_PATH + "/") or not path.ends_with("/Mesh"):
			continue
		var box: BoxMesh
		var stone: StandardMaterial3D
		for j: int in layout.get_node_property_count(i):
			if layout.get_node_property_name(i, j) == &"mesh":
				box = layout.get_node_property_value(i, j)
			elif layout.get_node_property_name(i, j) == &"material_override":
				stone = layout.get_node_property_value(i, j)
		var piece: MeshInstance3D = level.get_node(path)
		u.check(box != null and piece.mesh is ArrayMesh, path + " mesh pair")
		if box == null or piece.mesh == null:
			continue
		var bounds: AABB = piece.transform * piece.get_aabb()
		var finish: StandardMaterial3D = piece.material_override
		var stop: CollisionShape3D = piece.get_node("../Shape")
		var shape: BoxShape3D = stop.shape
		u.check(
				not stop.disabled
				and stop.transform == Transform3D.IDENTITY
				and shape.size.is_equal_approx(box.size),
				path + " original stop"
		)
		var limit: AABB = box.get_aabb()
		if path.contains("/Parapet"):
			# Stop within the abutment. Leave the original static shape
			# and verify the omitted section is completely enclosed.
			var left: bool = path.ends_with("L/Mesh")
			var bank: String = "South" if path.contains("South") else "North"
			var sibling := NodePath(
					ROOT_PATH + "/Abutment" + bank + ("_282" if left else "_318") + "/Mesh"
			)
			var post: MeshInstance3D = level.get_node(sibling)
			var short := AABB(limit.position, Vector3(0.45, limit.size.y, limit.size.z))
			if left:
				short.position.x = limit.end.x - short.size.x
			else:
				limit.position.x += short.size.x
			limit.size.x -= short.size.x
			var inside: AABB = post.global_transform * post.get_aabb()
			u.check(
					inside.grow(
							0.0001
					).encloses(piece.get_parent_node_3d().global_transform * short),
					path + " concealed end"
			)
		u.check(bounds.is_equal_approx(limit), path + " visible bounds")
		u.check(
				finish != null and finish.uv1_triplanar and finish.normal_enabled,
				path + " original finish"
		)
		u.check(piece.mesh.get_surface_count() == 1, path + " single surface")
		var faces: int = piece.mesh.surface_get_array_index_len(0) / 3
		u.check(faces > 12, path + " geometry")
		count += faces
		unique[piece.mesh.resource_path.get_file()] = faces
		_parts.append(piece)
		_before.append(box)
		_after.append(piece.mesh)
		_basis.append(piece.basis)
		_coats.append(finish)
		_inherited.append(stone)
		u.check(
				stone != null
				and finish.albedo_texture == stone.albedo_texture
				and finish.normal_texture == stone.normal_texture,
				path + " inherited maps"
		)
	u.check(_parts.size() == 12 and unique.size() == 4, "four shared castings")
	u.check(count > 144 and count <= 8000, "placed triangle limit")
	u.data["instances"] = [12 * _parts.size(), count]
	u.data["unique"] = unique


func _switch(active: bool) -> void:
	for i in _parts.size():
		_parts[i].mesh = _after[i] if active else _before[i]
		_parts[i].basis = _basis[i] if active else Basis.IDENTITY
		_parts[i].material_override = _coats[i] if active else _inherited[i]


func _pair(label: String, position: Vector3, target: Vector3) -> void:
	await _teleport(position, target)
	await u.frames(12)
	paused = true
	var camera: Transform3D = _lens.global_transform
	u.check(_lens.is_position_in_frustum(target), label + " target in view")
	u.check(player.global_position.distance_to(position) < 0.13, label + " player planted")
	var readings: Array[Dictionary] = []
	if _pictures:
		_switch(false)
		await _picture(label + "_old")
		_switch(true)
		for i in _parts.size():
			_parts[i].material_override = _inherited[i]
		await _picture(label + "_cast")
		_switch(true)
		await _picture(label + "_new")
		var matte := StandardMaterial3D.new()
		matte.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for part in _parts:
			part.material_override = matte
		matte.albedo_color = Color.BLACK
		await _picture(label + "_dark")
		matte.albedo_color = Color.WHITE
		await _picture(label + "_bright")
		for i in _parts.size():
			_parts[i].material_override = _coats[i]
		await _picture(label + "_restore")
	else:
		for active: bool in [false, true, true, false]:
			_switch(active)
			var block: Dictionary = await _batch(active)
			u.check(block.wall_ms.median > 0 and block.calls > 0, label + " timing")
			readings.append(block)
		_switch(true)
		# The stone stops inside each pier. Its smaller bounds can skip
		# a lighting pass. Require repeatability and the full visible mesh delta.
		var rail_delta: int = 2232 - 4 * 12
		var stone_pair: int = 1264 - 2 * 12
		var expected: int = 3 * stone_pair
		if label in ["west", "stop"]:
			expected = rail_delta + 4 * stone_pair
		elif label == "gate":
			expected += rail_delta
		for block: Dictionary in readings:
			var reference: Dictionary = readings[1] if block.active else readings[0]
			u.check(
					block.calls == reference.calls and block.faces == reference.faces,
					label + " repeatable draws"
			)
		u.check(readings[1].calls <= readings[0].calls, label + " no additional draw")
		u.check(readings[1].faces - readings[0].faces == expected, label + " full visible geometry")
	for i in _parts.size():
		u.check(
				_parts[i].mesh == _after[i] and _parts[i].material_override == _coats[i],
				label + " restored"
		)
	u.check(_lens.global_transform.is_equal_approx(camera), label + " fixed eye")
	_budget[label] = { "eye": _xyz(camera.origin), "target": _xyz(target), "blocks": readings }
	paused = false
