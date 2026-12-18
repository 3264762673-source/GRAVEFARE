extends SceneTree
## Seek across the cab cut, the launch and the matching reflection in the flood.
## Use a rendered viewport for draw calls and direct image comparisons.

const RIG: String = "res://tests/induction/field_visual.tscn"
const TRAIN: String = "res://game/induction/last_train/LastTrain.tscn"

var checks: int = 0
var failures: int = 0
var peak: int = 0
var triangles: int = 0


func _initialize() -> void:
	call_deferred(&"_run")


func _check(value: bool, note: String) -> void:
	checks += 1
	if not value:
		printerr("FIELD_DRIVER_FAIL ", note)
		failures += 1


func _run() -> void:
	var rig: Node3D = (load(RIG) as PackedScene).instantiate()
	root.add_child(rig)
	var lens: Camera3D = rig.get_node("Camera")
	lens.make_current()
	var train: Node3D = (load(TRAIN) as PackedScene).instantiate()
	train.position = Vector3(-230, -90, 210)
	root.add_child(train)
	var coach: MeshInstance3D = train.get_node("Coach")
	var water: MeshInstance3D = train.get_node("Water")
	var mirror: MeshInstance3D = coach.get_node("Mirror")
	var skin: ShaderMaterial = coach.material_override
	var silver: ShaderMaterial = mirror.material_override
	_check(mirror.mesh == coach.mesh, "one coach reflected in the water")
	_check(coach.mesh.get_surface_count() == 1, "batched cab and body")
	var ids: PackedVector2Array = coach.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var parts: Dictionary[int, int] = {}
	for id: Vector2 in ids:
		var part: int = roundi(id.x)
		parts[part] = parts.get(part, 0) + 1
	for part: int in [6, 10, 11, 12, 13, 14, 15, 16]:
		_check(parts.get(part, 0) >= 24, "missing coach geometry %d" % part)
	var screen: bool = DisplayServer.get_name() != "headless"
	var out: String = OS.get_environment("CHECK_OUT")
	var road: float = -0.001
	var line: float = -0.001
	var now: float = -0.001
	for shot: int in [0, 5, 9, 12]:
		var aperture: float = 0.0
		for frame: int in [0, 16, 42, 53, 54, 69, 83, 100]:
			var pos: float = float(frame) * 0.01
			train.call(&"frame", lens, shot, pos)
			var state: float = skin.get_shader_parameter(&"clock")
			var mouth: float = skin.get_shader_parameter(&"jaw")
			aperture = maxf(aperture, mouth)
			_check(is_equal_approx(mouth, silver.get_shader_parameter(&"jaw")), "jaw mirrored")
			if frame == 0 or frame == 100:
				_check(is_zero_approx(mouth), "mouth at rest outside voice")
			_check(is_equal_approx(state, silver.get_shader_parameter(&"clock")), "reflection time")
			_check(state >= now - 0.0001, "time ordering")
			_check(water.position.y >= line - 0.0001, "flood height")
			_check(coach.position.z >= road - 0.0001, "forward travel")
			_check(lens.current and lens.global_transform.is_finite(), "camera retained")
			if shot == 0:
				_check((lens.fov < 30.0) == (frame >= 54), "cut in on second phrase")
			road = coach.position.z
			line = water.position.y
			now = state
			if not screen:
				continue
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var picture: Image = root.get_texture().get_image()
			if not out.is_empty():
				var path: String = out.path_join("cab_%02d_%03d.png" % [shot, frame])
				_check(picture.save_png(path) == OK, "still saved")
			var channel: int = Viewport.RENDER_INFO_TYPE_VISIBLE
			peak = maxi(peak, root.get_render_info(channel, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
			triangles = maxi(triangles, root.get_render_info(channel, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
			if frame == 69:
				var original: Transform3D = lens.global_transform
				train.call(&"frame", lens, 0, 0.0)
				await RenderingServer.frame_post_draw
				train.call(&"frame", lens, shot, pos)
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				_check(lens.global_transform.is_equal_approx(original), "seek lens")
				_check(is_equal_approx(skin.get_shader_parameter(&"clock"), state), "seek driver")
				var replay: Image = root.get_texture().get_image()
				var error: float = _delta(replay.get_data(), picture.get_data())
				_check(error < 0.001, "replay error %f" % error)
		_check(aperture > 0.35 if shot in [0, 9] else aperture == 0.0, "driver speaks on cue")
	_check(is_equal_approx(road, train.initial_travel + train.exit_travel), "travel distance")
	if screen:
		_check(peak > 0 and peak < 24, "draw budget")
	var totals: Array[int] = [checks, failures, peak, triangles]
	print("FIELD_DRIVER_RESULT checks=%d failures=%d draws=%d triangles=%d" % totals)
	quit(0 if failures == 0 else 1)


func _delta(first: PackedByteArray, second: PackedByteArray) -> float:
	if first == second:
		return 0.0
	if first.size() != second.size():
		return 1.0
	var total: float = 0.0
	for i: int in first.size():
		total += absi(first[i] - second[i])
	return total / first.size()
