extends SceneTree
## Compare two real draws of each shot. Keep the stage lights on, and hide
## only the performer, so a wall in front of the hero fails even when the
## helmet bone is technically on screen.

const Util = preload("res://tests/doom/check_util.gd")
const FRACTIONS: Array[int] = [15, 48, 81]

const GESTURES: Dictionary[String, int] = {
	"promise": 66,
	"window": 76,
	"late": 43,
	"here": 69,
	"ticket": 8,
	"home": 68,
}

var u: RefCounted
var game: Node
var samples: Array[Dictionary] = []
var lowest: float = 1.0
var detailed: bool = false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "requires a renderer and CHECK_OUT")
		u.finish("SEVEN_COVERAGE_RESULT")
		return
	detailed = OS.get_cmdline_user_args().has("all_frames")
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	for chapter: int in [1, 2]:
		game.start_induction(chapter)
		var shot: Node = game.level.get_node("Orders")
		for step: int in 150:
			await process_frame
			if shot.active and not shot.preparing and shot.elapsed > 0.05:
				break
		u.check(shot.active and not shot.preparing, "live opening reached")
		shot.set_process(false)
		var orders: Array = range(0, 13) if chapter == 1 else range(20, 25)
		for order: int in orders:
			shot.play_order(order, game.player)
			if not shot._story.sequences.has(order):
				await _take(shot, "order_%02d" % order, 0.0, shot._duration)
				continue
			var start: float = 0.0
			for beat: RefCounted in shot._story.sequences[order]:
				await _take(shot, beat.id, start, beat.duration)
				start += beat.duration
		shot._finish()
		u.check(not shot._stage.visible and not shot._drama.get_node("Quay").visible, "clear set")
		u.check(shot._stage.scale.is_equal_approx(Vector3.ONE), "restore stage transform")
		game.open_main_menu()
		await u.frames(5)
	u.check(samples.size() == 40 * FRACTIONS.size() + GESTURES.size(), "all shots rendered")
	u.data["frames"] = samples
	u.data["smallest"] = lowest
	print("SEVEN_PERFORMER frames=%d min_changed=%.4f" % [samples.size(), lowest])
	u.finish("SEVEN_COVERAGE_RESULT")


func _take(shot: Node, key: String, start: float, duration: float) -> void:
	var actor: Node3D = shot.get_node("Stage/Marine")
	var helm: Node3D = shot._rig.get_node("Helm")
	var lens: Camera3D = shot.get_node("Camera")
	var count: int = 0
	var fractions: Array[int] = FRACTIONS.duplicate()
	if GESTURES.has(key):
		fractions.append(GESTURES[key])
		fractions.sort()
	for fraction: int in fractions:
		var time: float = start + duration * fraction * 0.01
		shot.elapsed = time
		shot._sample_timeline(time)
		await process_frame
		await RenderingServer.frame_post_draw
		var actual: Image = root.get_texture().get_image()
		var tag: String = "%02d_%s_%02d" % [shot.index, key, fraction]
		if detailed or fraction == 48:
			actual.save_jpg(u.out_dir.path_join(tag + ".jpg"), 0.94)
		var point: Vector2 = (
				lens.unproject_position(helm.global_position)
				/ root.get_visible_rect().size
		)
		var forward: bool = not lens.is_position_behind(helm.global_position)
		u.check(helm.is_visible_in_tree() and forward, "actor on stage " + tag)
		u.check(
				point.x > 0.185 and point.x < 0.925 and point.y > 0.05 and point.y < 0.75,
				"head framing " + tag + " " + str(point)
		)
		actor.hide()
		await RenderingServer.frame_post_draw
		var empty: Image = root.get_texture().get_image()
		actor.show()
		var share: float = _coverage(actual, empty)
		lowest = minf(lowest, share)
		u.check(share > 0.032, "visible silhouette " + tag + " %.4f" % share)
		var row: Dictionary = { "id": key, "frame": tag, "head": [point.x, point.y], "area": share }
		if GESTURES.has(key):
			var fingers: Skeleton3D = shot._rig.get_node("HandAct/Wrist/Fingers")
			for bone: int in [0, 3]:
				var pos: Vector3 = fingers.to_global(fingers.get_bone_global_pose(bone).origin)
				var at: Vector2 = lens.unproject_position(pos) / root.get_visible_rect().size
				row[fingers.get_bone_name(bone)] = [at.x, at.y]
				if fraction == GESTURES[key]:
					var limit: float = 0.8 if key == "home" else 0.7
					u.check(
							fingers.is_visible_in_tree()
							and not lens.is_position_behind(pos)
							and at.x > 0.11
							and at.x < 0.91
							and at.y > 0.12
							and at.y < limit,
							"glove gesture " + tag + " " + str(at)
					)
		samples.append(row)
		count += 1
	u.check(count == fractions.size(), "complete " + key)


func _coverage(actual: Image, empty: Image) -> float:
	var changed: int = 0
	var sampled: int = 0
	for y: int in range(0, actual.get_height(), 4):
		for x: int in range(0, actual.get_width(), 4):
			var diff: Color = actual.get_pixel(x, y) - empty.get_pixel(x, y)
			if absf(diff.r) + absf(diff.g) + absf(diff.b) > 0.12:
				changed += 1
			sampled += 1
	return float(changed) / float(sampled)
