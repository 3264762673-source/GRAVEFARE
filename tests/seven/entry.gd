extends SceneTree
## Keep the complete opening, including the first reverse and the return to
## input. Each invocation boots a single chapter from a fresh process.

const Util = preload("res://tests/doom/check_util.gd")
const MARK: String = "SEVEN_ENTRY_RESULT"

var u: RefCounted
var _frames: Array[Array] = []
var _ticks: Dictionary[String, Array] = {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_args().has("--fixed-fps"):
		u.check(false, "use real time and a rendered viewport")
		u.finish(MARK)
		return
	await u.enter_main(false)
	var game: Node = u.game_root()
	while game.boot_loading():
		await process_frame
	game.touch.force_visible = true
	var chapter: int = 2 if OS.get_cmdline_user_args().has("forge") else 1
	var tier: StringName = &"high" if OS.get_cmdline_user_args().has("high") else &"low"
	game.graphics.apply(tier)
	await u.frames(32)
	var t0: int = Time.get_ticks_usec()
	game.start_induction(chapter)
	var last: int = Time.get_ticks_usec()
	var entry: float = (last - t0) * 0.001
	var live: Node = game.level.get_node("Orders")
	var camera: Camera3D = live.get_node("Camera")
	var actor: Node3D = live.get_node("Stage/Marine/Model/Armature/Skeleton3D/Helm")
	var cover: ColorRect = live.get_node("HudLayer/Film/Shutter")
	var score: AudioStreamPlayer = game.level.get_node("FieldScore")
	var voiced: Array[String] = []
	var active: bool = false
	var missing: int = 0
	var hidden: int = 0
	var lead: float = -1.0
	var free: float = -1.0
	for i: int in 2800:
		await RenderingServer.frame_post_draw
		var now: int = Time.get_ticks_usec()
		var gap: float = (now - last) * 0.001
		var wall: float = (now - t0) * 0.001
		last = now
		var label: String = "title"
		if live.active:
			active = true
			if live.preparing:
				if cover.color.a < 0.999 or not paused or not score.stream_paused:
					hidden += 1
			elif live._beat != null and cover.color.a < 0.25:
				if lead < 0.0:
					lead = wall
				label = String(live._beat.id)
				if label not in voiced:
					voiced.append(label)
				if not actor.is_visible_in_tree() or not camera.current:
					missing += 1
		elif active:
			label = "play"
			if free < 0.0:
				free = wall
		var lag: float = score.get_playback_position() - live.elapsed if score.playing else 0.0
		if not _ticks.has(label):
			_ticks[label] = []
		_ticks[label].append(gap)
		_frames.append(
				[
					label,
					snappedf(wall, 0.1),
					snappedf(gap, 0.01),
					snappedf(lag, 0.001),
					snappedf(live.elapsed, 0.001),
					root.get_render_info(
							Viewport.RENDER_INFO_TYPE_VISIBLE,
							Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME
					),
				]
		)
		if free > 0.0 and wall > free + 2.0:
			break
	var names: Array[String] = []
	for part: RefCounted in live._story.sequences[0 if chapter == 1 else 20]:
		names.append(part.id)
	u.check(voiced == names, "every opening line seen in order")
	u.check(missing == 0, "performer and lens present throughout")
	u.check(hidden == 0, "no stage change exposed")
	u.check(free > lead and lead > 0.0, "continuous reveal and hand-off")
	u.check(not paused and game.player.camera.current and game.player.alive, "player in control")
	u.check(not score.playing, "score released")
	var columns: Dictionary = {}
	for key: String in _ticks:
		var frames: Array = _ticks[key]
		frames.sort()
		var n: int = frames.size()
		(
				columns[key]
		) = [n, snappedf(frames[floori((n - 1) * 0.95)], 0.1), snappedf(frames[n - 1], 0.1)]
	u.data["samples"] = _frames
	(
			u.data["summary"]
	) = {
		"chapter": chapter,
		"tier": tier,
		"viewport": str(root.size),
		"call_ms": snappedf(entry, 0.1),
		"first_actor_ms": snappedf(lead, 0.1),
		"first_play_ms": snappedf(free, 0.1),
		"frames_p95_max": columns,
	}
	print("SEVEN_BOOT ", JSON.stringify(u.data["summary"]))
	game.open_main_menu()
	await u.frames(6)
	u.finish(MARK)
