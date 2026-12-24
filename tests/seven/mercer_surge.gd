extends "res://tests/induction/field_foundry_checkpoint.gd"
## Render both wheel orders in the real level. The parent drives real valve
## interactions from fixed test stations. An injected answer is never a sale.

var _blast: Node
var _request_frame: int = -1
var _impact_count: int = 0
var _strike_time: float = -1.0
var _markers: Dictionary = {}


func _result_marker() -> String:
	return "MERCER_SURGE_RESULT"


func _mark(tag: String) -> void:
	_markers[tag] = Engine.get_process_frames()


func _impact() -> void:
	_impact_count += 1
	_strike_time = _blast.jets.elapsed
	_mark("impact")


func _journey() -> void:
	var policy: RefCounted = game.ticket.policy
	policy.approved = false
	policy.plus_enabled = true
	player.invulnerable = true
	_blast = level.get_node("PressureRelease")
	_blast.strike.connect(_impact)
	await _skip_cut(20)
	game.touch.force_visible = true
	await u.frames(35)
	await _turn(order[0], false)
	await _check_first_call(21 if order[0] == &"high" else 22)
	u.check(policy.calls.is_empty() and _impact_count == 0, "first wheel free")
	await _cross()
	await _at_valve(order[1])
	await u.frames(12)
	_mark("hands")
	var wheel: Node = mission.valves[order[1]]
	intent.interact = true
	for n: int in 490:
		await process_frame
		if mission.gate_held:
			break
	u.check(wheel.opened and mission.gate_held and paused, "second wheel seals")
	_mark("lock")
	var initial: float = mission.stats.time
	var live: Camera3D = root.get_camera_3d()
	var captured: int = 0
	var marks: Array[float] = [0.06, 0.155, 0.28, 0.4, 0.58, 0.83, 1.15]
	var changed: bool = false
	var maximum: float = 0.0
	for frame: int in 180:
		await process_frame
		if game.ticket.visible:
			_request_frame = Engine.get_process_frames()
			break
		if not policy.calls.is_empty() or not mission.gate_held or mission.core_state != &"hot":
			changed = true
		maximum = maxf(maximum, absf(live.v_offset))
		if captured < marks.size() and _blast.jets.elapsed >= marks[captured]:
			if not OS.get_cmdline_user_args().has("movie"):
				await u.screenshot("release_%02d" % captured)
			captured += 1
	u.check(_request_frame > 0 and not changed, "feedback completes before policy")
	u.check(is_equal_approx(initial, mission.stats.time), "combat clock unchanged")
	u.check(_impact_count == 1 and _strike_time >= 0.119 and _strike_time < 0.16, "one timed impulse")
	u.check(absf(_blast.jets.elapsed - 1.36) <= 0.001, "full release played")
	u.check(maximum > 0.002 and absf(live.v_offset) < 0.0001, "kick settles before ticket")
	u.check(policy.calls.size() == 1 and not mission.core_door.is_open(), "held before door")
	u.check(not mission.fired.has(&"core_wave") and not orders.active and orders.index in [21,22], "held before cooldown radio and wave")
	_mark("gate")
	await u.frames(60)
	await u.screenshot("paywall")
	u.check(game.ticket.plus.visible and not game.ticket.proceed.disabled, "explicit choices")
	u.check(policy.dialogs == 0, "no automatic payment")
	await u.frames(85)
	policy.approved = true
	game.ticket.proceed.pressed.emit()
	await u.frames(4)
	_mark("resume")
	u.check(not game.ticket.visible and not paused and mission.core_state == &"cooling", "host grant resumes")
	u.check(orders.index == 23 and not orders.active and game.gameplay_hud_visible(), "live transmission")
	u.check(mission.fired.has(&"core_wave") and _impact_count == 1, "final wave only on admission")
	# Turn toward the open hall on the restored player camera.
	var target: Vector3 = mission.core_door.global_position + Vector3.UP * 1.8
	var view: Vector3 = live.global_position - live.global_basis.z * 15.0
	for frame: int in 120:
		await physics_frame
		_face(view.lerp(target, smoothstep(0.0, 95.0, frame)))
	for n: int in 500:
		await physics_frame
		if mission.core_door.is_open():
			break
	u.check(mission.core_door.is_open() and mission.exit_zone.is_open(), "door motion completes")
	_mark("open")
	await u.frames(30)
	u.data["markers"] = _markers
	u.data["impact_seconds"] = _strike_time
	u.data["camera_vertical_peak_m"] = maximum
	u.data["order"] = order
	u.data["admissions"] = policy.calls.size()
	await u.screenshot("released")
