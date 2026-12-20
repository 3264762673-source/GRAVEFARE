extends SceneTree
## Deterministic presentation fixtures. The full traversal pilots separately
## exercise movement, combat, unlocks and checkpoints.

const Util = preload("res://tests/doom/check_util.gd")

var u: RefCounted
var game: Node
var mission: Node
var lanes: Node
var focus: Node
var channel: Label
var map: Control


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if u.out_dir.is_empty():
		u.out_dir = ProjectSettings.globalize_path("res://tmp/answer/hand_off")
	DirAccess.make_dir_recursive_absolute(u.out_dir)
	await u.enter_main(false)
	game = u.game_root()
	if DisplayServer.get_name() == "headless":
		game.open_main_menu()
	else:
		while game.boot_loading():
			await process_frame
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.size = Vector2i(844, 390)
	game.touch.force_visible = true
	game.touch.safe_insets_override = Vector4(68, 0, 68, 24)
	await load("res://tests/seven/night_ticket.gd").open(game)
	await _yard(true)
	await _yard(false)
	await _lift()
	await _bridge()
	game.open_main_menu()
	await u.frames(20)
	u.finish("ROUTE_HANDOFF_RESULT")


func _enter(chapter: int) -> void:
	await game.start_induction(chapter)
	mission = game.level.get_node("Mission")
	mission.set_physics_process(false)
	lanes = mission.orders.get_node("RouteLights")
	focus = mission.orders.get_node("MissionFocus")
	map = mission.orders.get_node("HudLayer/Minimap")
	channel = mission.orders.transmission
	await u.frames(16)
	u.check(not paused and map.visible and channel.visible, "no takeover on arrival %d" % chapter)
	u.check(root.get_camera_3d() == game.player.camera, "current FPS camera %d" % chapter)
	channel.clear_call()


func _yard(east: bool) -> void:
	await _enter(3)
	mission._lane_wave_m = 0.0
	await u.frames(5)
	u.check(lanes.fork and lanes.stops.has(mission.lever_s1) and lanes.stops.has(mission.lever_s2), "both switches available")
	u.check(not focus.guiding(), "no automatic choice of switch")
	var before := map.get_global_rect()
	if east:
		await u.screenshot("both_points")
		if DisplayServer.get_name() != "headless":
			u.check(map._merged(), "distant shared turn uses one fork marker")
	var first: Node = mission.lever_s2 if east else mission.lever_s1
	var other: Node = mission.lever_s1 if east else mission.lever_s2
	first.set_enabled(true)
	u.check(first.interact(game.player), "switch accepted")
	mission._begin(mission._pending)
	await u.frames(18)
	u.check(not lanes.fork and lanes.stops[0] == other and lanes.stops[1] == null, "lead to the other switch")
	u.check(channel.current_key() == ("field.switch_west" if east else "locked"), "Dean reports the correct side")
	u.check(not map.get_global_rect().intersects(channel.get_global_rect()), "clean radio margin")
	u.check(map.get_global_rect() == before, "changing instruction does not move map")
	await u.screenshot("west_next" if east else "east_next")
	other.set_enabled(true)
	u.check(other.interact(game.player), "second switch accepted")
	mission._begin(mission._pending)
	await u.frames(9)
	u.check(not lanes.fork and lanes.stops[0] == mission.cart and channel.current_key() == "steady", "back to the cart")


func _lift() -> void:
	await _enter(4)
	mission.extract_progress = 0.5
	mission.extract_paused = false
	await u.frames(6)
	u.check(lanes.hold and lanes.trails[0].is_empty(), "no walking line during a hold")
	mission.extract_paused = true
	await u.frames(6)
	u.check(not lanes.hold and lanes.stops[0] == mission.core, "lost contact leads back to the ring")
	mission.stage = &"lift_ready"
	await u.frames(40)
	u.check(channel.current_key() == "field.freight", "car ready call")
	mission.stage = &"lift_up"
	await u.frames(8)
	u.check(lanes.stops[0] == null and channel.current_key().is_empty(), "ride retires stale boarding instructions")
	mission.stage = &"lever"
	await u.frames(40)
	u.check(channel.current_key() == "field.grate", "return lever call")
	mission.lever.mark_used()
	await u.frames(6)
	u.check(channel.current_key().is_empty(), "immediate cancellation on use")


func _bridge() -> void:
	await _enter(5)
	u.check(not lanes.fork and lanes.stops[1] != null, "optional weight distinct from a required fork")
	mission._on_brake()
	await u.frames(5)
	u.check(lanes.stops[1] == null and lanes.trails[1].is_empty(), "release removes side trail")
	mission.core_loaded = true
	mission.lever.set_enabled(false)
	await u.frames(40)
	u.check(channel.current_key().is_empty() and not focus.guiding(), "no lever instructions through guards")
	mission.lever.set_enabled(true)
	await u.frames(40)
	u.check(channel.current_key() == "field.drop_span" and lanes.stops[0] == mission.lever, "same ID, newly unlocked lever")
	mission._on_lever()
	await u.frames(10)
	u.check(channel.current_key() == "left" and not mission.orders.active, "rear-coach call takes priority")
	u.check(game.player.camera.is_current() and not paused, "no cut into the train")
