extends SceneTree
## Offline only. Rebuild after changing the performer's UVs or Seven's fittings
## with --script res://tests/seven/contact_bake.gd -- bake_contact.

const BODY: ArrayMesh = preload("res://assets/models/FieldRegalia/performer.res")
const SKIN: Skin = preload("res://assets/models/SeventhHelm/CollarSkin.res")
const OUTPUT: String = "res://effects/seven_contact/SpanwatchShade.res"
const SIZE: int = 512
const RAYS: int = 48
const LENGTH: float = 0.125

var _tree: TriangleMesh = TriangleMesh.new()
var _directions: PackedVector3Array = []
var _image: Image = Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("bake_contact"):
		print("SEVEN_CONTACT_BAKE skipped")
		quit()
		return
	_image.fill(Color(1, 1, 1, 0))
	var faces: PackedVector3Array = BODY.get_faces()
	faces.append_array(_faces("Spanwatch/Head", &"Head"))
	faces.append_array(_faces("Spanwatch/Bridge", &"Spine01"))
	faces.append_array(_faces("Spanwatch/Rivet", &"Spine01"))
	faces.append_array(_faces("Spanwatch/Gorget"))
	faces.append_array(_faces("Spanwatch/Fittings"))
	if not _tree.create_from_faces(faces):
		quit(1)
		return
	# A cosine-weighted hemisphere with a golden-angle increment.
	for i: int in RAYS:
		var area: float = (i + 0.5) / RAYS
		var angle: float = i * 2.39996323
		_directions.append(
				Vector3(cos(angle) * sqrt(area), sin(angle) * sqrt(area), sqrt(1.0 - area))
		)
	var arrays: Array = BODY.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i: int in range(0, indices.size(), 3):
		var a: int = indices[i]
		var b: int = indices[i + 1]
		var c: int = indices[i + 2]
		_triangle(
				uv[a] * SIZE,
				uv[b] * SIZE,
				uv[c] * SIZE,
				points[a],
				points[b],
				points[c],
				normals[a],
				normals[b],
				normals[c]
		)
	# Pad UV seams before reducing. White remains neutral in uncovered islands.
	_image.fix_alpha_edges()
	_image.convert(Image.FORMAT_L8)
	_image.generate_mipmaps()
	var texture: ImageTexture = ImageTexture.create_from_image(_image)
	var error: Error = ResourceSaver.save(texture, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	print("SEVEN_CONTACT_BAKE_RESULT triangles=", faces.size() / 3, " failures=", int(error != OK))
	quit(int(error != OK))


func _faces(path: String, bone: StringName = &"") -> PackedVector3Array:
	var mesh: ArrayMesh = load("res://assets/models/%s.res" % path)
	var faces: PackedVector3Array = mesh.get_faces()
	if bone.is_empty():
		return faces
	for i: int in SKIN.get_bind_count():
		if SKIN.get_bind_name(i) == bone:
			return SKIN.get_bind_pose(i).affine_inverse() * faces
	push_error("Missing contact bake bind " + bone)
	return []


func _triangle(
		a: Vector2,
		b: Vector2,
		c: Vector2,
		pa: Vector3,
		pb: Vector3,
		pc: Vector3,
		na: Vector3,
		nb: Vector3,
		nc: Vector3
) -> void:
	var determinant: float = (b - a).cross(c - a)
	if absf(determinant) < 0.00001:
		return
	var lo := Vector2i(a.min(b).min(c).floor())
	var hi := Vector2i(a.max(b).max(c).ceil())
	for y: int in range(lo.y, hi.y):
		for x: int in range(lo.x, hi.x):
			var d: Vector2 = Vector2(x + 0.5, y + 0.5) - a
			var s: float = d.cross(c - a) / determinant
			var t: float = (b - a).cross(d) / determinant
			if s < 0.0 or t < 0.0 or s + t > 1.0:
				continue
			var p: Vector3 = pa * (1.0 - s - t) + pb * s + pc * t
			var n: Vector3 = na * (1.0 - s - t) + nb * s + nc * t
			var value: float = _visibility(p, n.normalized())
			_image.set_pixel(x, y, Color(value, value, value))


func _visibility(p: Vector3, n: Vector3) -> float:
	# Feather to untouched paint at the belt, elbows and rear of the pack.
	var mask: float = smoothstep(1.08, 1.19, p.y) * (1.0 - smoothstep(0.42, 0.53, absf(p.x)))
	mask *= smoothstep(-0.26, -0.09, p.z)
	if mask == 0.0:
		return 1.0
	var basis := Basis(Quaternion(Vector3.BACK, n))
	var origin: Vector3 = p + n * 0.0015
	var shade: float = 0.0
	for ray: Vector3 in _directions:
		var hit: Dictionary = _tree.intersect_segment(origin, origin + basis * ray * LENGTH)
		if not hit.is_empty():
			shade += 1.0 - smoothstep(0.01, LENGTH, origin.distance_to(hit.position))
	return 1.0 - 0.82 * mask * shade / RAYS
