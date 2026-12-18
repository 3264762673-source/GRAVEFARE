extends SceneTree
## Focused presentation regression; no network or visual assets are started.
class PresentationCharacter extends Player3D:
	func network_tickrate() -> float: return 60.0

var failures: Array[String] = []
var checks := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: failures.append(message)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var actor := PresentationCharacter.new()
	actor.definition = CharacterDefinition.new()
	actor._entry = CharacterEntry.new()
	actor._entry.actor = actor
	actor._entry.phase = CharacterEntry.Phase.ACTIVE
	actor.add_child(actor._entry)
	actor.travel_speed = actor.definition.run_animation_threshold + 1.0
	actor._land_until = 120.0
	var sequence: Array[String] = []
	# A moving jump crosses both historical threshold gaps and small velocity
	# corrections; it must have one jump -> fall transition and no gait reset.
	for speed: float in [12.0, .31, .29, .05, 0.0, -.01, .04, -.3, -.99, -1.1, -8.0]:
		actor.vertical_speed = speed
		var motion := actor._select_presentation_motion(100.0)
		check(motion in ["gw:jump", "gw:fall"], "airborne state cannot select gait or land")
		if sequence.is_empty() or sequence.back() != motion: sequence.append(motion)
	check(sequence == ["gw:jump", "gw:fall"], "one apex transition despite zero crossing jitter")
	actor.grounded = true
	check(actor._select_presentation_motion(100.0) == "gw:land", "confirmed landing has priority over running")
	check(actor._select_presentation_motion(121.0) == "gw:run", "landing recovers running after its window")
	actor.travel_speed = actor.definition.run_animation_threshold * 0.5
	check(actor._select_presentation_motion(121.0) == "gw:walk", "grounded walk remains available")
	actor.travel_speed = 0.0
	check(actor._select_presentation_motion(121.0) == "gw:idle", "grounded idle remains available")
	actor.grounded = false
	actor.vertical_speed = 0.0
	check(actor._select_presentation_motion(121.0) == "gw:jump", "a new flight starts without the old fall latch")
	actor.vertical_speed = -.1
	check(actor._select_presentation_motion(121.0) == "gw:fall", "walking off an edge selects falling")
	actor.life_epoch += 1
	actor.vertical_speed = 2.0
	check(actor._select_presentation_motion(121.0) == "gw:jump", "fresh life retires the previous flight phase")
	actor.action_id = "world:mine"
	actor.action_remaining = .4
	actor.vertical_speed = -.05
	check(actor._select_presentation_motion(121.0) == "world:mine", "game action overrides airborne pose")
	actor.action_remaining = 0.0
	actor.vertical_speed = .05
	check(actor._select_presentation_motion(121.0) == "gw:fall", "action completion resumes the latched flight phase")
	actor.dead = true
	actor.action_remaining = .4
	check(actor._select_presentation_motion(121.0) == "gw:death", "death overrides game action and flight")
	actor.grounded = true
	check(actor._select_presentation_motion(100.0) == "gw:death", "landing does not interrupt death")
	# Exercise the actual authoritative grounded-transition deadline. Profile is
	# still loading here, so this fixture creates no renderer or asset request.
	actor.grounded = false
	actor.dead = false
	actor.action_remaining = 0.0
	var raw := {"version":CharacterState.VERSION,"entry_phase":1,"entry_fallback":false,"generation":1,"map_epoch":1,"period":0,"sequence":1,
		"tick":600,"description":actor.description.to_wire(),"revision":"0",
		"profile_status":"loading","grounded":true,"dead":false,"life":actor.life_epoch,
		"action":"gw:idle","action_instance":actor.action_instance,"action_start":0,"duration":0.0}
	actor.accept_state(CharacterState.decode(raw, actor.definition))
	check(is_equal_approx(actor._land_until, 612.0), "landing deadline allows the full 0.20-second settle")
	check(actor._select_presentation_motion(610.8) == "gw:land", "0.18-second rebound completes before gait")
	check(actor._select_presentation_motion(611.9) == "gw:land", "settled landing remains until the deadline")
	check(actor._select_presentation_motion(612.0) == "gw:idle", "grounded gait resumes at the landing deadline")
	actor.free()
	for failure in failures: push_error(failure)
	print("CHARACTER_AIRBORNE_MOTION_PASS %d checks" % checks if failures.is_empty() else "CHARACTER_AIRBORNE_MOTION_FAIL")
	quit(0 if failures.is_empty() else 1)
