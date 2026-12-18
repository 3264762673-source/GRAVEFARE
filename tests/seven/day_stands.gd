extends "res://tests/seven/field_castings.gd"
## Check the entry displays at the bridge turn with the same projection,
## range and three-metre falloff. Change only the fade origin within a pair.

const EYES: Dictionary = {
	"close": [Vector3(26.2, 0.0, 42.5), Vector3(25.5, 0.54, 40.5)],
	"aisle": [Vector3(28.5, 0.0, 31.5), Vector3(28.5, 0.70, 40.5)],
	"turn": [Vector3(29.01, 0.0, 29.0), Vector3(28.5, 0.70, 40.5)],
}
const BEFORE: float = 10.0
const AFTER: float = 8.75
var _lamps: Array[OmniLight3D] = []


func _run() -> void:
	if not OS.get_cmdline_user_args().has("images"):
		# The editor host consumes --fixed-fps before exposing script arguments.
		# Sample the actual clock before loading the test map.
		await process_frame
		var first: float = root.get_process_delta_time()
		var varied: bool = false
		for frame in 12:
			await process_frame
			if root.get_process_delta_time() != first:
				varied = true
				break
		if not varied:
			push_error("Use the live clock for stand timings.")
			quit(2)
			return
	await _run_castings(EYES, "DAY_STANDS_RESULT")


func _bind() -> void:
	for stand: Node in level.get_node("Arsenal").get_children():
		var lamp: OmniLight3D = stand.get_node("Pad/Glow")
		_lamps.append(lamp)
		u.check(
				lamp.distance_fade_enabled
				and lamp.distance_fade_begin == AFTER
				and lamp.distance_fade_length == 3.0
				and lamp.omni_range == 2.5,
				stand.name + " display envelope"
		)
		u.check(
				stand.has_node("Pad/Meridian") and is_equal_approx(lamp.light_energy, 0.44),
				stand.name + " field projection"
		)
	u.check(_lamps.size() == 10, "all ten in the gallery")
	u.check(
			level.get_node("Supplies/HealthBridge/Model/Glow").distance_fade_begin == BEFORE,
			"unchanged health signal"
	)


func _select_fade(current: bool) -> Array[String]:
	var live: Array[String] = []
	var planes: Array[Plane] = _lens.get_frustum()
	for lamp: OmniLight3D in _lamps:
		lamp.distance_fade_begin = AFTER if current else BEFORE
		var distance: float = lamp.global_position.distance_to(_lens.global_position)
		if distance > lamp.distance_fade_begin + lamp.distance_fade_length:
			continue
		var inside: bool = lamp.is_visible_in_tree() and lamp.light_energy > 0.0
		for plane: Plane in planes:
			if plane.distance_to(lamp.global_position) > lamp.omni_range:
				inside = false
				break
		if inside:
			live.append(lamp.get_parent().get_parent().name)
	return live


func _pair(label: String, position: Vector3, target: Vector3) -> void:
	await _teleport(position, target)
	await u.frames(12)
	paused = true
	var camera: Transform3D = _lens.global_transform
	u.check(_lens.is_position_in_frustum(target), label + " displays in view")
	u.check(player.global_position.distance_to(position) < 0.13, label + " grounded")
	var before: Array[String] = _select_fade(false)
	var after: Array[String] = _select_fade(true)
	var readings: Array[Dictionary] = []
	if _pictures:
		var speed: float = Engine.time_scale
		Engine.time_scale = 0.0
		_select_fade(false)
		await _picture(label + "_old")
		_select_fade(true)
		await _picture(label + "_new")
		for lamp: OmniLight3D in _lamps:
			lamp.light_energy = 0.0
		await _picture(label + "_off")
		for lamp: OmniLight3D in _lamps:
			lamp.light_energy = 0.44
		_select_fade(false)
		await _picture(label + "_repeat")
		Engine.time_scale = speed
	else:
		for active: bool in [false, true, true, false]:
			_select_fade(active)
			readings.append(await _batch(active))
		for block: Dictionary in readings:
			u.check(
					block.wall_ms.median > 0.0
					and block.faces > 0
					and block.calls == readings[0].calls
					and block.faces == readings[0].faces,
					label + " unchanged geometry"
			)
	u.check(_select_fade(true) == after and after.size() <= before.size(), label + " restored")
	if label == "turn":
		for key: String in ["Pickup_glock17", "Pickup_axe", "Pickup_mp133"]:
			u.check(key in before and key not in after, "reserve a slot at " + key)
	if label == "close":
		u.check("Pickup_glock17" in after and "Pickup_ak74n" in after, "both near lamps")
	u.check(_lens.global_transform.is_equal_approx(camera), label + " fixed camera")
	_budget[label] = {
		"eye": _xyz(camera.origin),
		"target": _xyz(target),
		"before": before,
		"after": after,
		"blocks": readings,
	}
	paused = false
