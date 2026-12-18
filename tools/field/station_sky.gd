extends SceneTree
## Sample the permanent station architecture. Read the actual triangulation,
## including the instance transforms. Never bake carts, enemies, drops, gates,
## steam, signs, light cards, or lifts into a receiving floor.

## Run via python3 tools/field/station_sky.py in an imported project.
const MAPS: Array[String] = [
	"res://game/induction/FieldBelfry.tscn",
	"res://game/greyline/foundry/FieldFoundry.tscn",
	"res://game/greyline/yard/FieldRailyard.tscn",
	"res://game/greyline/archive/FieldReliquary.tscn",
	"res://game/greyline/dawn/FieldDawn.tscn",
]
const NAMES: Array[String] = ["Belfry", "Furnace", "Mail", "Register", "FirstLight"]
const RECT: Array[Rect2i] = [
	Rect2i(2, 2, 56, 50),
	Rect2i(-7, -1, 40, 52),
	Rect2i(-30, -44, 60, 124),
	Rect2i(-16, -11, 28, 40),
	Rect2i(-23, -23, 46, 46),
]
const DENSITY: Array[int] = [12, 14, 10, 18, 18]
const PERMANENT: Array[Array] = [
	["Walls/", "Props/", "Gallery/", "GlassHall/Ironwork/", "Sanctum/", "Belfry/BridgeLever/"],
	["Structure/", "PressureHall/", "Pipes/Low/", "WorksIron/", "Machines/Valve_"],
	[
		"Walls/",
		"Cover/",
		"Shed/",
		"Platforms/",
		"Track/Bed/",
		"Switches/",
		"NightStation/",
		"LiftRoom/",
		"YardDoor/",
		"Track/Points",
	],
	["Structure/", "Landmark/", "ArchiveVault/", "Machines/GateLever/"],
	[
		"Walls/",
		"Cover/",
		"Platform/",
		"Overlook/",
		"Track/Bed/",
		"DepartureRoad/",
		"SignalHouse/",
		"Interact/",
	],
]
const MOVES: Array[String] = [
	"/Door",
	"Door/",
	"/Glass",
	"Movable",
	"GateArm",
	"Steam",
	"Warning",
	"Tag/",
	"/Shaft",
	"/Air",
	"Vent",
	"Glow",
	"/Mist",
	"Light/",
	"LightPool",
	"/Flame",
	"Bloom",
	"/TrimLight",
	"LiftCar",
	"/Latch",
	"/Drop",
	"Piston",
	"Beacon",
	"Reticle",
	"Veil",
	"/Cart",
	"/Barrel",
	"/LeverArm",
	"/Arm/",
	"/Grip",
	"/Rod",
	"/Dial",
	"PlatformLift",
	"Shadow",
	"CoreDoor",
	"/Lift",
	"Bubble",
	"SleeperGlow",
	"StakeCut",
	"WallLamp",
	"/Floor",
	"/Roof",
	"PressureHall/Upper",
	"/Wheel",
	"Candle",
	"/Lamp",
	"/Paper",
	"Hologram",
]

var _chapter: int
var _level: Node3D
var _folder: String
var _triangles: FileAccess
var _samples: int
var _faces: int
var _copies: int
var _failures: int
var _checks: int


func _initialize() -> void:
	_main.call_deferred()


func _main() -> void:
	_folder = OS.get_environment("CHECK_OUT")
	if not _folder.is_absolute_path() or not DirAccess.dir_exists_absolute(_folder):
		push_error("CHECK_OUT must be an existing absolute scratch directory")
		quit(2)
		return
	if DisplayServer.get_name() == "headless":
		push_error("The dummy renderer does not supply MultiMesh transforms")
		quit(2)
		return
	if OS.get_cmdline_user_args().has("pack"):
		_encode()
		return
	# Initialize the renderer and the project theme as in a local launch.
	var err: Error = change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	if err != OK:
		push_error("Cannot open station client")
		quit(1)
		return
	while current_scene == null:
		await process_frame
	for warm in range(12):
		await process_frame
	for chapter in range(5):
		_chapter = chapter
		await _collect()
		for drain in range(5):
			await process_frame
	for flush in range(12):
		await process_frame
	print("FLOOR_CAPTURE_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(_failures)


func _collect() -> void:
	var packed: PackedScene = load(MAPS[_chapter])
	if packed == null:
		_failures += 1
		return
	var field: Rect2i = RECT[_chapter]
	var name: String = NAMES[_chapter]
	_level = packed.instantiate()
	# Some texture uploads resolve deferred. Drain them before freeing
	# this off-tree scene, even though we only read geometry.
	for ready in range(4):
		await process_frame
	_samples = 0
	_faces = 0
	_copies = 0
	_triangles = FileAccess.open(_folder.path_join(name + ".tri"), FileAccess.WRITE)
	if _triangles == null:
		_level.free()
		_failures += 1
		return
	for value: int in [
		_chapter + 1,
		field.position.x,
		field.position.y,
		field.size.x,
		field.size.y,
		DENSITY[_chapter],
	]:
		_triangles.store_32(value)
	_walk(_level, Transform3D.IDENTITY)
	_triangles.close()
	_level.free()
	print("FLOOR_MAP %s batches=%d placements=%d faces=%d" % [name, _samples, _copies, _faces])
	_checks += 1
	if _faces < 20000 or _samples < 30 or (_chapter >= 3 and _copies < 400):
		_failures += 1


func _walk(node: Node, frame: Transform3D) -> void:
	if not node is Node3D or not node.visible or node is AnimatableBody3D:
		return
	var pose: Transform3D = frame * node.transform
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		var path: String = str(_level.get_path_to(node))
		path = path.trim_prefix("Generated/Navigation/").trim_prefix("Geometry/")
		if _include(path):
			_capture(node, pose)
	for child: Node in node.get_children():
		_walk(child, pose)


func _include(path: String) -> bool:
	for segment: String in MOVES:
		if path.contains(segment):
			return false
	var zones: Array = PERMANENT[_chapter]
	for j in range(zones.size()):
		var prefix: String = zones[j]
		if path.begins_with(prefix):
			return true
	return false


func _capture(node: GeometryInstance3D, pose: Transform3D) -> void:
	var multi: MultiMesh
	var mesh: Mesh
	if node is MeshInstance3D:
		mesh = node.mesh
	elif node is MultiMeshInstance3D:
		multi = node.multimesh
		if multi != null:
			mesh = multi.mesh
	if mesh == null or mesh is QuadMesh or mesh is PlaneMesh:
		return
	var box: AABB = pose * node.get_aabb()
	var low: float = -5.0 if _chapter == 3 else 0.0
	if box.position.y > 4.4 or box.end.y < low + 0.02:
		return
	var plan := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
	if not plan.intersects(Rect2(RECT[_chapter]).grow(4.4)):
		return
	var local: PackedVector3Array = mesh.get_faces()
	if local.is_empty():
		return
	var count: int = 1
	if multi != null:
		count = multi.instance_count
		if multi.visible_instance_count >= 0:
			count = mini(count, multi.visible_instance_count)
	for copy in range(count):
		var world_frame: Transform3D = pose
		if multi != null:
			world_frame = pose * multi.get_instance_transform(copy)
		var bounds: AABB = world_frame * mesh.get_aabb()
		if bounds.position.y > 4.4 or bounds.end.y < low + 0.02:
			continue
		var world_vertices: PackedVector3Array = world_frame * local
		_triangles.store_buffer(world_vertices.to_byte_array())
		_copies += 1
		_faces += local.size() / 3
	_samples += 1


func _encode() -> void:
	var verify: bool = OS.get_cmdline_user_args().has("compare")
	for index in range(NAMES.size()):
		if not _pack(index, verify):
			push_error("Bad sky resource: " + NAMES[index])
			_failures += 1
		_checks += 1
	print("COVER_MAP_RESULT checks=%d failures=%d" % [_checks, _failures])
	quit(_failures)


func _pack(index: int, verify: bool) -> bool:
	var key: String = NAMES[index]
	var size: Vector2i = RECT[index].size * DENSITY[index]
	var pixels: PackedByteArray = FileAccess.get_file_as_bytes(_folder.path_join(key + ".r8"))
	if pixels.size() != size.x * size.y:
		return false
	var surface: Image = Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, pixels)
	if surface.generate_mipmaps() != OK:
		return false
	var path: String = _folder.path_join(key + ".res")
	if verify:
		path = "res://assets/client/greyline/lighting/" + key + ".res"
	else:
		var plate := PortableCompressedTexture2D.new()
		plate.keep_compressed_buffer = true
		plate.create_from_image(surface, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
		if ResourceSaver.save(plate, path, ResourceSaver.FLAG_COMPRESS) != OK:
			return false
	var restored: Texture2D = ResourceLoader.load(
			path,
			"Texture2D",
			ResourceLoader.CACHE_MODE_IGNORE
	)
	if restored == null or Vector2i(restored.get_size()) != size:
		return false
	var stored: Image = restored.get_image()
	if stored == null or stored.get_mipmap_count() != surface.get_mipmap_count():
		return false
	# Compare red, including every mip. A renderer may expand L8 on upload.
	if stored.get_format() != Image.FORMAT_L8:
		stored.convert(Image.FORMAT_R8)
	print("COVER_PLATE ", key, " ", restored.get_size(), " levels=", stored.get_mipmap_count() + 1)
	return stored.get_data() == surface.get_data()
