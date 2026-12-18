extends "res://tests/d54/m1_check.gd"
## Seek each authored performance in the real chapter. Capture each motion
## at its main contact and verify the lens across both ends of the take.
## This uses actual rendered frames, not a headless camera projection.

const MARKS: Dictionary[StringName, float] = {
	&"hitch": 2.69,
	&"mail": 3.62,
	&"locked": 2.71,
	&"address": 2.18,
	&"weight": 2.09,
	&"brass": 3.77,
	&"drawer": 3.58,
	&"code": 3.20,
	&"latch": 3.42,
	&"socket": 3.18,
	&"clock": 3.25,
	&"empty": 2.80,
	&"hear": 2.74,
	&"boarding": 2.67,
	&"answerme": 3.16,
	&"fortyeight": 2.12,
	&"spring": 4.32,
}

var _play: Node3D
var _skeleton: Skeleton3D
var _camera: Camera3D
var _head: Vector3
var _left_glove: Vector3
var _stills: bool
var _sweep: bool
var _marks: Array[Dictionary] = []
var _n: int


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or not u.out_dir.is_absolute_path():
		push_error("Set an isolated CHECK_OUT and use a rendered viewport.")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	_stills = OS.get_cmdline_user_args().has("record")
	_sweep = OS.get_cmdline_user_args().has("sweep")
	await u.enter_main(false)
	game = u.game_root()
	for frame in 1200:
		if not game.boot_loading():
			break
		await process_frame
	game.settings.can_save = false
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	await load("res://tests/seven/night_ticket.gd").open(game)
	root.size = Vector2i(_arg("width", "844").to_int(), _arg("height", "390").to_int())
	var only: int = _arg("chapter", "0").to_int()
	for chapter in [3, 4, 5]:
		if only != 0 and chapter != only:
			continue
		await _chapter(chapter)
	u.data["screens"] = _marks
	u.check(_n == (32 if only == 0 else [0, 0, 0, 10, 10, 12][only]), "all performances visited")
	u.finish(_camera_marker())


func _camera_marker() -> String:
	return "THROUGH_CAMERAS_RESULT"


func _chapter(chapter: int) -> void:
	await game.start_induction(chapter)
	level = game.level
	mission = level.get_node("Mission")
	_play = level.get_node("Orders")
	_camera = _play._camera
	_skeleton = _play._rig
	_skeleton.skeleton_updated.connect(_bones)
	for frame in 300:
		await process_frame
		if _play.active and not _play.preparing and _play.elapsed > 0.24:
			break
	u.check(
			_play.active and not _play.preparing and _camera.current,
			"ready on chapter %d" % chapter
	)
	_play.set_process(false)
	for index in range(chapter * 10, chapter * 10 + 4):
		if index != _play.index:
			if index == 42:
				# This close-up only starts after the recorder leaves its pedestal.
				mission.core.mark_taken()
			_play.play_order(index, game.player)
			if index == 51:
				mission._dial.roll_call(_play)
			if index == 53:
				mission._road.pose(true, true, true, true, true)
				mission._road.roll_call(_play)
		var start: float = 0.0
		for part: RefCounted in _play._story.sequences[index]:
			var key := StringName(part.id)
			var duration: float = part.duration
			var at: float = MARKS.get(key, duration * 0.53)
			if _sweep:
				await _frame(key, start + 0.22, "a")
			await _frame(key, start + at, "b")
			if _sweep:
				await _frame(key, start + duration - 0.24, "c")
			start += duration
			_n += 1
		u.check(absf(start - _play._duration) < 0.01, "cut length %d" % index)
	_skeleton.skeleton_updated.disconnect(_bones)
	game.open_main_menu()
	await u.frames(6)


func _bones() -> void:
	_head = _skeleton.to_global(_skeleton.get_bone_global_pose(_skeleton.find_bone("Head")).origin)
	(
			_left_glove
	) = _skeleton.to_global(_skeleton.get_bone_global_pose(_skeleton.find_bone("LeftHand")).origin)


func _frame(key: StringName, time: float, suffix: String) -> void:
	_play.elapsed = time
	_play._sample_timeline(time, true)
	for i in 3:
		await RenderingServer.frame_post_draw
	var tag: String = "%d_%s_%s" % [_play.index, key, suffix]
	var image: Image = root.get_texture().get_image()
	var size: Vector2 = _camera.get_viewport().get_visible_rect().size
	var head: Vector2 = _camera.unproject_position(_head) / size
	var glove: Vector2 = _camera.unproject_position(_left_glove) / size
	var luminance: float = 0.0
	var dark: int = 0
	var bright: int = 0
	var total: int = 0
	for y in range(int(image.get_height() * 0.14), int(image.get_height() * 0.75), 4):
		for x in range(int(image.get_width() * 0.06), int(image.get_width() * 0.94), 4):
			var light: float = image.get_pixel(x, y).get_luminance()
			luminance += light
			total += 1
			dark += int(light < 0.025)
			bright += int(light > 0.975)
	var average: float = luminance / float(total)
	var black: float = float(dark) / total
	var white: float = float(bright) / total
	_marks.append(
			{
				"tag": tag,
				"head": [head.x, head.y],
				"glove": [glove.x, glove.y],
				"mean": average,
				"black": black,
				"white": white,
			}
	)
	u.check(_play._beat != null and _play._beat.id == String(key), tag + " current line")
	u.check(not _camera.is_position_behind(_head), tag + " actor before lens")
	u.check(
			head.x > 0.09 and head.x < 0.91 and head.y > 0.10 and head.y < 0.72,
			tag + " helmet framed"
	)
	u.check(average > 0.07 and average < 0.79 and black < 0.71 and white < 0.22, tag + " exposure")
	if _stills:
		u.check(image.save_jpg(u.out_dir.path_join(tag + ".jpg"), 0.92) == OK, tag + " capture")
