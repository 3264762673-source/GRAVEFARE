extends SceneTree
## Use a rendered landscape window. Freeze the film on the moving cushion,
## start a replay, rotate into portrait and back, then skip the last shot.

const Util = preload("res://tests/doom/check_util.gd")

var _orders: Node
var _home: float


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var u: RefCounted = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/seven/foley/orders")
		DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	var game: Node = u.game_root()
	for i: int in 4200:
		if not game.boot_loading():
			break
		await process_frame
	u.check(not game.boot_loading(), "main menu loaded")
	game.touch.force_visible = true
	game.start_induction(2)
	_orders = game.level.get_node("Orders")
	var voice: AudioStreamPlayer = _orders.get_node("Signals/Foley")
	var strip: Control = _orders.get_node("HudLayer/Film/Radio")
	var memory: AudioStreamPlayer = strip.get_node("Memory")
	for i: int in 900:
		if not _orders.preparing and _orders.elapsed > 0.24:
			break
		await process_frame
	u.check(not _orders.preparing and _orders.elapsed > 0.24, "opening ready")
	_orders.play_order(24, game.player)
	_orders.set_process(false)
	_home = _orders._duration - _orders._story.sequences[24].back().duration
	_sample(1.05)
	u.check(not voice.playing, "jump to home does not replay past contacts")
	_sample(1.12)
	u.check(voice.playing and voice.stream.resource_path.ends_with("cushion.wav"), "seat")
	strip.get_node("Top/Record").pressed.emit()
	u.check(strip.reviewing() and voice.stream_paused, "review holds the cushion")
	strip.get_node("Review/Sheet/Takes/First").pressed.emit()
	u.check(memory.playing and voice.stream_paused, "replay only")
	var size: Vector2i = root.size
	root.size = Vector2i(360, 740)
	await u.frames(4)
	_orders._process(0.016)
	u.check(_orders._rotation_hold and memory.stream_paused and voice.stream_paused, "portrait")
	root.size = size
	await u.frames(4)
	_orders._process(0.016)
	u.check(
			not _orders._rotation_hold and not memory.stream_paused and voice.stream_paused,
			"return to review"
	)
	strip.close_log()
	u.check(voice.playing and not voice.stream_paused and not memory.playing, "resume")
	_sample(1.27)
	await u.screenshot("cushion")
	_sample(3.12)
	u.check(not voice.playing, "jump within home drops the old sound")
	_sample(3.18)
	u.check(voice.playing and voice.stream.resource_path.ends_with("rest.wav"), "palm")
	_sample(3.30)
	await u.screenshot("palm")
	_sample(3.84)
	_sample(3.91)
	u.check(voice.playing and voice.stream.resource_path.ends_with("escapement.wav"), "register")
	_sample(4.03)
	await u.screenshot("shutters")
	_orders._skip_age = 1.0
	_orders.skip()
	u.check(not _orders.active and not voice.playing and not voice.stream_paused, "clear on skip")
	game.open_main_menu()
	await u.frames(4)
	u.finish("SEVEN_FOLEY_ORDERS_RESULT")


func _sample(seconds: float) -> void:
	_orders.elapsed = _home + seconds
	_orders._sample_timeline(_orders.elapsed)
