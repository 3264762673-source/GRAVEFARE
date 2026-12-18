extends SceneTree
## Offline bridge for harness.py, separate from the runtime scene and importer.
## A little-endian dump of the actual gloved performer avoids re-parsing glTF.

const SOURCE: String = "res://assets/models/V2-MARINE/V2-MARINE.tscn"
const PERFORMER: String = "res://assets/models/FieldRegalia/performer.res"
const TARGET: String = "res://assets/models/SeventhHarness/"
const CUT: float = 0.7276


func _initialize() -> void:
	var out: String = OS.get_environment("CHECK_OUT")
	if out.is_empty():
		push_error("CHECK_OUT must be a disposable folder")
		quit(1)
		return
	if OS.get_cmdline_user_args().has("hand"):
		_hand(out)
	elif OS.get_cmdline_user_args().has("pack"):
		_pack(out.path_join("fittings.bin"))
	else:
		_sample(out.path_join("performer.bin"))


func _sample(path: String) -> void:
	var mesh: ArrayMesh = load(PERFORMER)
	var arrays: Array = mesh.surface_get_arrays(0)
	var io: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	io.store_32(arrays[Mesh.ARRAY_VERTEX].size())
	io.store_32(arrays[Mesh.ARRAY_INDEX].size())
	for field: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
		io.store_buffer(arrays[field].to_byte_array())
	io.close()
	print("HARNESS_SAMPLE_RESULT vertices=", arrays[Mesh.ARRAY_VERTEX].size())
	quit()


func _read_mesh(path: String) -> ArrayMesh:
	var io: FileAccess = FileAccess.open(path, FileAccess.READ)
	var count: int = io.get_32()
	var indices: int = io.get_32()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = io.get_buffer(count * 12).to_vector3_array()
	arrays[Mesh.ARRAY_NORMAL] = io.get_buffer(count * 12).to_vector3_array()
	arrays[Mesh.ARRAY_COLOR] = io.get_buffer(count * 16).to_color_array()
	arrays[Mesh.ARRAY_TEX_UV] = io.get_buffer(count * 8).to_vector2_array()
	arrays[Mesh.ARRAY_BONES] = io.get_buffer(count * 16).to_int32_array()
	arrays[Mesh.ARRAY_WEIGHTS] = io.get_buffer(count * 16).to_float32_array()
	arrays[Mesh.ARRAY_INDEX] = io.get_buffer(indices * 4).to_int32_array()
	if io.get_position() != io.get_length():
		push_error("Malformed harness data")
		return null
	io.close()

	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _pack(path: String) -> void:
	var mesh: ArrayMesh = _read_mesh(path)
	if mesh == null:
		quit(1)
		return
	var count: int = mesh.surface_get_array_len(0)
	var indices: int = mesh.surface_get_array_index_len(0)
	mesh.surface_set_name(0, "Signal crew")
	var actor: Node = load(SOURCE).instantiate()
	var body: MeshInstance3D = actor.get_node("Model/Armature/Skeleton3D/char1")
	var rig: Skin = body.skin.duplicate() as Skin
	actor.free()
	var bind_error: Error = ResourceSaver.save(rig, TARGET + "Marine.res", ResourceSaver.FLAG_COMPRESS)
	var error: Error = ResourceSaver.save(mesh, TARGET + "Fittings.res", ResourceSaver.FLAG_COMPRESS)
	var ok: bool = bind_error == OK and error == OK and mesh.get_surface_count() == 1
	print("HARNESS_PACK_RESULT vertices=", count, " triangles=", indices / 3, " saved=", ok)
	quit(0 if ok else 1)


func _oct_value(bytes: PackedByteArray, offset: int) -> float:
	return minf(1.0, (float(bytes.decode_u16(offset)) + 0.5) / 65535.0)


func _directions(source: ArrayMesh, data: Array) -> bool:
	# Decoded normals are on a quantization edge. Repacking them directly
	# can change one low bit outside the wrist. Use each original cell centre.
	var format: int = source.surface_get_format(0)
	var count: int = source.surface_get_array_len(0)
	var stride: int = RenderingServer.mesh_surface_get_format_normal_tangent_stride(format, count)
	var offset: int = RenderingServer.mesh_surface_get_format_offset(format, count, RenderingServer.ARRAY_NORMAL)
	var packed: Dictionary = RenderingServer.mesh_get_surface(source.get_rid(), 0)
	var bytes: PackedByteArray = packed.vertex_data
	if stride != 8 or bytes.size() < offset + stride * count:
		return false
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = data[Mesh.ARRAY_TANGENT]
	for i: int in count:
		var at: int = offset + stride * i
		var u: float = _oct_value(bytes, at)
		var v: float = _oct_value(bytes, at + 2)
		var n: Vector3 = Vector3.octahedron_decode(Vector2(u, v))
		# Preserve the side of the folded octahedron on its outermost row.
		if n.z < 0.0:
			if u == 1.0:
				n.y = signf(v - 0.5) * 1e-9
			if v == 1.0:
				n.x = signf(u - 0.5) * 1e-9
		normals[i] = n
		var s: float = _oct_value(bytes, at + 4)
		var t: float = _oct_value(bytes, at + 6)
		var tangent: Vector3 = Vector3.octahedron_decode(Vector2(s, absf(t * 2.0 - 1.0)))
		for k: int in 3:
			tangents[i * 4 + k] = tangent[k]
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_TANGENT] = tangents
	return true


func _seal_cuff(data: Array, hand: int) -> bool:
	# The character has a welded wrist. Continue each cut edge into the new
	# glove with a short dark insert. Its outer vertices retain the original
	# forearm/hand blend and the inner row sits beneath the articulated palm.
	var source: ArrayMesh = load(PERFORMER)
	var original: Array = source.surface_get_arrays(0)
	var p: PackedVector3Array = original[Mesh.ARRAY_VERTEX]
	var f: PackedInt32Array = original[Mesh.ARRAY_INDEX]
	var v: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var t: PackedFloat32Array = data[Mesh.ARRAY_TANGENT]
	var c: PackedColorArray = data[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var joints: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var faces: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var added: int = 0
	for i: int in range(0, f.size(), 3):
		var missing: int = -1
		var removed: int = 0
		for k: int in 3:
			if p[f[i + k]].x > CUT:
				removed += 1
				missing = k
		if removed != 1:
			continue
		var at: int = v.size()
		var a: int = f[i + (missing + 1) % 3]
		var b: int = f[i + (missing + 2) % 3]
		for corner: int in 4:
			var ref: int = a if corner == 0 or corner == 3 else b
			var anchor: Vector3 = p[ref]
			var offset: Vector3 = Vector3(0, anchor.y - 1.36, anchor.z - 0.082)
			v.append(anchor if corner < 2 else Vector3(0.743, 1.36, 0.082) + offset * 0.63)
			n.append(offset.normalized())
			t.append_array(PackedFloat32Array([1, 0, 0, 1]))
			c.append(Color(0.089, 0.12, 0.173, 0.74))
			uv.append(Vector2(offset.y, offset.z) * 100.0)
			for slot: int in 4:
				if corner < 2:
					joints.append(original[Mesh.ARRAY_BONES][ref * 4 + slot])
					weights.append(original[Mesh.ARRAY_WEIGHTS][ref * 4 + slot])
				else:
					joints.append(hand if slot == 0 else 0)
					weights.append(1.0 if slot == 0 else 0.0)
		for k: int in [0, 1, 2, 0, 2, 3]:
			faces.append(at + k)
		added += 1
	data[Mesh.ARRAY_VERTEX] = v
	data[Mesh.ARRAY_NORMAL] = n
	data[Mesh.ARRAY_TANGENT] = t
	data[Mesh.ARRAY_COLOR] = c
	data[Mesh.ARRAY_TEX_UV] = uv
	data[Mesh.ARRAY_BONES] = joints
	data[Mesh.ARRAY_WEIGHTS] = weights
	data[Mesh.ARRAY_INDEX] = faces
	return added == 21


func _without_left_palm(source: ArrayMesh, target: String, hand: int) -> bool:
	# At 72.76 cm the cuff is intact. Remove complete distal faces only.
	var data: Array = source.surface_get_arrays(0)
	if not _directions(source, data):
		return false
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var faces: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var remap: PackedInt32Array = PackedInt32Array()
	var kept: int = 0
	for p: Vector3 in points:
		if p.x > CUT:
			remap.append(-1)
		else:
			remap.append(kept)
			kept += 1
	if kept == 0 or kept == points.size() or source.get_surface_count() != 1:
		return false
	var filtered: PackedInt32Array = PackedInt32Array()
	for i: int in range(0, faces.size(), 3):
		var a: int = remap[faces[i]]
		var b: int = remap[faces[i + 1]]
		var c: int = remap[faces[i + 2]]
		if a >= 0 and b >= 0 and c >= 0:
			filtered.append(a)
			filtered.append(b)
			filtered.append(c)
	data[Mesh.ARRAY_INDEX] = filtered
	for field: int in Mesh.ARRAY_INDEX:
		if data[field] == null:
			continue
		var original: Variant = data[field]
		var stride: int = original.size() / points.size()
		var compact: Variant = original.duplicate()
		compact.resize(kept * stride)
		for i: int in points.size():
			if remap[i] >= 0:
				for k: int in stride:
					compact[remap[i] * stride + k] = original[i * stride + k]
		data[field] = compact
	if target == "ReachFittings.res" and not _seal_cuff(data, hand):
		return false
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	mesh.surface_set_name(0, source.surface_get_name(0))
	mesh.surface_set_material(0, source.surface_get_material(0))
	print("HAND_TRIM ", target, " kept=", kept, " removed=", points.size() - kept)
	return ResourceSaver.save(mesh, TARGET + target, ResourceSaver.FLAG_COMPRESS) == OK


func _hand(out: String) -> void:
	var glove: ArrayMesh = _read_mesh(out.path_join("hand.bin"))
	if glove == null:
		quit(1)
		return
	var skin: Skin = load(TARGET + "Marine.res")
	var hand: int = -1
	for i: int in skin.get_bind_count():
		if skin.get_bind_name(i) == &"LeftHand":
			hand = i
	if hand < 0:
		push_error("Missing left wrist")
		quit(1)
		return
	var to_mesh: Transform3D = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.01), Vector3(0.71, 1.36, 0.082))
	var wrist: Transform3D = skin.get_bind_pose(hand) * to_mesh
	var file: FileAccess = FileAccess.open(out.path_join("wrist.bin"), FileAccess.WRITE)
	file.store_buffer(PackedVector3Array([wrist.basis.x, wrist.basis.y, wrist.basis.z, wrist.origin]).to_byte_array())
	file.close()
	var trimmed: bool = _without_left_palm(load(PERFORMER), "ReachBody.res", hand)
	var trimmed_gear: bool = _without_left_palm(load(TARGET + "Fittings.res"), "ReachFittings.res", hand)
	var saved: Error = ResourceSaver.save(glove, TARGET + "Glove.res", ResourceSaver.FLAG_COMPRESS)
	var ok: bool = trimmed and trimmed_gear and saved == OK
	print("HAND_BAKE_RESULT vertices=", glove.surface_get_array_len(0), " triangles=", glove.surface_get_array_index_len(0) / 3, " saved=", ok)
	quit(0 if ok else 1)
