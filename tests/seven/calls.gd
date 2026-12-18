extends SceneTree
## Drive the actual touch target rectangles through the live cutscene and
## the portrait curtain. Hold the headset, replay a previous line, then
## return to the same animation frame and release the scene.

const Util = preload("res://tests/doom/check_util.gd")
var u: RefCounted
var game: Node
var orders: Node
var strip: Control
var score: AudioStreamPlayer
var memory: AudioStreamPlayer
var source: AudioStreamPlayer


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless" or u.out_dir.is_empty():
		u.check(false, "rendered check and CHECK_OUT required")
		u.finish("SEVEN_CALLS_RESULT")
		return
	await u.enter_main(false)
	game = u.game_root()
	while game.boot_loading():
		await process_frame
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 10, 68, 24)
	game.start_induction(1)
	orders = game.level.get_node("Orders")
	score = game.level.get_node("FieldScore")
	strip = orders.get_node("HudLayer/Film/Radio")
	source = orders.get_node("Dialogue")
	memory = strip.get_node("Memory")
	for i: int in 200:
		await process_frame
		if not orders.preparing and orders.elapsed > 0.52:
			break
	u.check(strip.is_visible_in_tree() and orders.active, "spoken scene")
	u.check(strip.automatic and strip._history.size() == 1, "automatic default without spoilers")
	_layout()
	await u.screenshot("opening")
	_cancel("Top/Auto")
	u.check(strip.automatic, "cancel never toggles")
	_tap("Top/Auto")
	u.check(not strip.automatic, "manual play")
	var clock: float = orders.elapsed
	_tap("Top/Record")
	await u.frames(3)
	u.check(
			strip.reviewing() and strip.holding() and orders.elapsed == clock,
			"pause at same instant"
	)
	u.check(score.stream_paused and source.stream_paused, "pause voice and music")
	_tap("Review/Sheet/Takes/First")
	await u.frames(4)
	u.check(memory.playing and memory.stream == source.stream, "replay first call")
	await u.screenshot("first")
	var landscape: Vector2i = root.size
	root.size = Vector2i(390, 844)
	await u.frames(8)
	u.check(orders._rotation_hold and memory.stream_paused, "portrait suspends playback")
	_tap("Review/Sheet/Titlebar/Back")
	u.check(strip.reviewing(), "no touch behind rotation curtain")
	root.size = landscape
	await u.frames(8)
	u.check(not memory.stream_paused and score.stream_paused, "resume only the replay")
	_tap("Review/Sheet/Titlebar/Back")
	await u.frames(5)
	u.check(not memory.playing and not source.stream_paused, "resume the original voice")
	u.check(orders.elapsed > clock and orders.elapsed - clock < 0.22, "continue same line")
	for i: int in 270:
		if strip.waiting:
			break
		await process_frame
	u.check(strip.waiting and score.stream_paused, "manual hold at line end")
	clock = orders.elapsed
	await u.frames(7)
	u.check(orders.elapsed == clock and orders._beat.id == "call", "not advancing without input")
	await u.screenshot("manual")
	_tap("Top/Record")
	_tap("Review/Sheet/Titlebar/Back")
	u.check(strip.waiting and score.stream_paused, "review preserves tap hold")
	await u.frames(17)
	_tap("Advance")
	await u.frames(16)
	u.check(not strip.waiting and orders._beat.id == "flood", "one tap advances one line")
	u.check(not score.stream_paused and source.playing, "next voice and score started")
	_tap("Top/Eye")
	await u.frames(5)
	u.check(strip.clean and not orders._caption.visible and not orders._shade.visible, "clean view")
	await u.screenshot("clean")
	_touch(Vector2(530, 310), true)
	_touch(Vector2(530, 310), false)
	u.check(not strip.clean and orders._caption.visible, "restore on tap")
	await u.frames(17)
	for id: String in ["promise", "route"]:
		_tap("Advance")
		await u.frames(19)
		u.check(orders._beat.id == id, "arrive at " + id)
	_tap("Top/Record")
	await u.frames(5)
	u.check(strip._history.size() == 4 and strip._page == 1, "one page per three calls")
	_tap("Review/Sheet/Pages/Earlier")
	await u.frames(5)
	u.check(strip._page == 0, "review previous page")
	_tap("Review/Sheet/Takes/Second")
	await u.frames(5)
	u.check(memory.stream == strip._history[1].stream and memory.playing, "replay another speaker")
	await u.screenshot("record")
	var pos: Vector2 = strip.get_node("Review/Sheet/Takes/Second").get_global_rect().get_center()
	_touch(pos, true)
	_touch(pos - Vector2(170.0, 5.0), false)
	await u.frames(3)
	u.check(strip._page == 1 and not memory.playing, "swipe pages stops old voice")
	_tap("Review/Sheet/Titlebar/Back")
	_tap("Top/Auto")
	await u.frames(19)
	u.check(strip.automatic, "return to automatic")
	_tap("Advance")
	await u.frames(3)
	u.check(not orders.active and not paused and not strip.visible, "final line releases gameplay")
	u.check(not score.playing and not source.playing and not memory.playing, "all cues cleared")
	u.check(
			game.player.camera.current and not game.player.intent.fire,
			"restore camera without firing"
	)
	u.finish("SEVEN_CALLS_RESULT")


func _layout() -> void:
	var skip: Control = orders.get_node("HudLayer/Film/Skip")
	var bounds: Rect2 = root.get_visible_rect()
	for button: Button in strip.find_children("*", "Button", true, false):
		u.check(button.focus_mode == Control.FOCUS_NONE, "no key capture " + button.name)
		if not button.is_visible_in_tree():
			continue
		u.check(bounds.encloses(button.get_global_rect()), "visible " + button.name)
		u.check(not skip.get_global_rect().intersects(button.get_global_rect()), "skip clearance")
		u.check(button.size.y >= 84, "thumb height " + button.name)
	var line: Rect2 = orders._caption.get_node("Line").get_global_rect()
	u.check(line.end.y <= bounds.size.y - 68, "respect bottom safe area")


func _touch(point: Vector2, pressed: bool, canceled: bool = false) -> void:
	var event: InputEventScreenTouch = InputEventScreenTouch.new()
	event.index = 4
	event.position = point
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)


func _tap(path: String) -> void:
	var rect: Rect2 = strip.get_node(path).get_global_rect()
	_touch(rect.get_center(), true)
	_touch(rect.get_center(), false)


func _cancel(path: String) -> void:
	var center: Vector2 = strip.get_node(path).get_global_rect().get_center()
	_touch(center, true)
	_touch(center, false, true)
