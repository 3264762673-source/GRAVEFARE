extends "res://tests/seven/archive_route.gd"
## Inspect the physical clearance, instantaneous readout and normal eased
## motion in the real shaft. ArchivePilot covers the full ride with combat.

const CHASE: Array[String] = ["Rack", "Wheel", "Pinion", "Needle"]

var _drive: Node3D
var _car: AnimatableBody3D
var _glass: ShaderMaterial
var _photos: bool


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/archive_drive")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_photos = OS.get_cmdline_user_args().has("images") and DisplayServer.get_name() != "headless"
	await _enter_registry()
	if u.failures.is_empty():
		_drive = level.get_node(^"ArchiveDrive")
		_car = mission.lift
		_glass = _car.get_node(^"ArchiveCage/Glass").material_override
		_examine()
		await _positions()
		game.open_main_menu()
		await u.frames(6)
	u.finish("ARCHIVE_DRIVE_RESULT")


func _examine() -> void:
	var triangles: int = 0
	var deck: MeshInstance3D = _car.get_node(^"Deck")
	var edge: float = _car.global_position.z + deck.get_aabb().end.z
	for name: String in CHASE:
		var panel: MeshInstance3D = _drive.get_node(name)
		var room: AABB = panel.global_transform * panel.get_aabb()
		u.check(room.position.z > edge + 0.003, name + " clears back of deck")
		u.check(room.end.y < 0.0, name + " clears upper floor")
		u.check(room.position.x > -1.6 and room.end.x < 1.6, name + " between gate posts")
		triangles += _batch_cost(panel)
	for side: String in ["Rails", "Glass"]:
		var fixture: MeshInstance3D = _car.get_node("ArchiveCage/" + side)
		var slab: AABB = fixture.get_aabb()
		u.check(slab.position.z > -1.05 and slab.end.z < 1.05, side + " within gate")
		u.check(slab.position.x > -1.6 and slab.end.x < 1.6, side + " within car")
		triangles += _batch_cost(fixture)
	u.check(triangles < 29000, "combined carriage cost")
	u.check(_glass.resource_local_to_scene, "independent light strip")
	u.data["triangles"] = triangles


func _batch_cost(part: MeshInstance3D) -> int:
	u.check(part.mesh.get_surface_count() == 1, part.name + " one surface")
	u.check(
			part.visibility_range_end <= 16.0 and part.visibility_range_end > 9.0,
			part.name + " fade"
	)
	u.check(
			part.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			part.name + " no shadows"
	)
	var faces: PackedInt32Array = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	return floori(faces.size() / 3.0)


func _aligned() -> bool:
	var height: float = _car.global_position.y + 5.0
	var turn: float = height / 0.45
	var wheel: Node3D = _drive.get_node(^"Wheel")
	var pinion: Node3D = _drive.get_node(^"Pinion")
	var needle: Node3D = _drive.get_node(^"Needle")
	var fraction: float = _glass.get_shader_parameter(&"fraction")
	var angle: float = deg_to_rad(116.0 - 232.4 * height / 5.0)
	return (
			absf(angle_difference(turn, wheel.rotation.z)) < 0.0002
			and absf(angle_difference(-turn * 2.0, pinion.rotation.z)) < 0.0002
			and absf(needle.rotation.z - angle) < 0.0002
			and absf(fraction - height / 5.0) < 0.0001
	)


func _positions() -> void:
	_car.snap_closed()
	await u.frames(4)
	u.check(_aligned(), "restored to the upper landing")
	_car.move_to_open(1.4)
	var reads: int = 0
	var errors: int = 0
	for frame: int in 110:
		await process_frame
		if not _car.is_moving() or _car.progress() > 0.91:
			break
		if _photos:
			await RenderingServer.frame_post_draw
		else:
			await create_timer(0.0).timeout
		reads += 1
		errors += int(not _aligned())
		if _photos and reads == 17:
			await _photograph("moving")
	u.data["moving_samples"] = reads
	u.data["errors"] = errors
	u.check(reads > 10 and errors == 0, "wheel, pinion, needle and lights track easing")
	_car.snap_open()
	await u.frames(4)
	u.check(_aligned(), "lower landing")
	if _photos:
		await _photograph("lower")
	_car.snap_closed()
	await u.frames(4)
	u.check(_aligned(), "reverse seek after the floor change")


func _photograph(prefix: String) -> void:
	var camera: Camera3D = player.camera
	var original: Transform3D = camera.global_transform
	var fov: float = camera.fov
	var height: float = _car.global_position.y
	var seat := Vector3(0.118, height + 1.62, 11.522)
	var views: Dictionary[String, Vector3] = {
		"train": Vector3(-0.554, 0.0, 0.833),
		"dial": Vector3(0.65, 0.1, 1.0),
		"rail": Vector3(-1.0, -0.48, 0.06),
		"header": Vector3(0.11, 1.0, 0.64),
	}
	paused = true
	camera.fov = 63.0
	for label: String in views:
		camera.look_at_from_position(seat, seat + views[label])
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var path: String = u.out_dir.path_join(prefix + "_" + label + ".jpg")
		u.check(root.get_texture().get_image().save_jpg(path, 0.95) == OK, label + " captured")
	camera.global_transform = original
	camera.fov = fov
	paused = false
