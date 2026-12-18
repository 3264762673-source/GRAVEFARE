extends "res://tests/induction/field_phone.gd"
## Rendered only. Keep the game camera, the HUD, the touch pad and all real
## event subscribers. One tap marks a fresh opponent; a new tap cashes the
## offer. Count presented frames from the actual event, including hitstop.

const DRAWS: Array[int] = [0, 1, 2, 3, 5, 8, 13]

var _edge: Node3D
var _rack: Node3D
var _fan: Node2D
var _contact: int
var _visors: int
var _issued: int
var _confirmed: int
var _record: bool
var _samples: Dictionary = {}
var _measures: Dictionary = {}


func _run() -> void:
	await _enter_phone()
	u.check(DisplayServer.get_name() != "headless", "real framebuffer required")
	if DisplayServer.get_name() == "headless":
		u.finish("SHIFT_EXPOSURE_RESULT")
		return
	mission.set_physics_process(false)
	mission.set_process(false)
	for foe: Node in get_nodes_in_group(&"enemy"):
		foe.queue_free()
	_record = "record" in OS.get_cmdline_user_args()
	game.settings.can_save = false
	var tier := StringName(_arg("tier", "medium"))
	var old: StringName = game.graphics.setting
	game.graphics.apply(tier)
	game.settings.set_value(&"camera_strength", 1.0)
	game.settings.set_value(&"impact_detail", true)
	game.settings.set_value(&"flash_strength", 1.0)
	game.settings.set_value(&"vibration", false)
	_edge = game.get_node("FieldEdge")
	_rack = game.get_node("StrikeRack")
	_fan = level.get_node("FieldHit")
	var events: Node = root.get_node("CombatEvents")
	events.weapon_fired.connect(_shot)
	events.hit_landed.connect(_landed)
	events.execution_started.connect(func(_foe: Node3D) -> void: _executions += 1)
	events.execution_finished.connect(func(_foe: Node3D) -> void: _confirmed += 1)
	await u.frames(10)
	u.check(game.graphics.tier == tier, "tier")
	u.data["tier"] = tier
	u.data["canvas"] = str(root.get_visible_rect().size)
	_face(player.global_position + Vector3(0.0, 1.45, -4.0))
	await u.frames(6)
	await _watch("clear", false, false)
	await _duel("light", &"xeno", 1.0)
	await _duel("plate", &"elite", 1.0)
	await _duel("quarter", &"xeno", 0.25)
	await _duel("muted", &"xeno", 0.0)
	_compare_returns()
	u.data["frames"] = _samples
	u.data["pixels"] = _measures
	game.open_main_menu()
	game.graphics.apply(old)
	await u.frames(6)
	u.check(not _edge._lamp.visible and not _rack.is_processing(), "clear on exit")
	u.finish("SHIFT_EXPOSURE_RESULT")


## The cinematic and first-person returns start on different callbacks.
## At fixed FPS both must lose the same proportion on the next draw.
func _compare_returns() -> void:
	var ratios: Array[float] = []
	for label: String in ["light_end", "plate_end", "quarter_end"]:
		var frames: Array = _samples.get(label, [])
		if frames.size() > 1 and frames[0].lamp > 0.0:
			ratios.append(frames[1].lamp / frames[0].lamp)
	u.data["recovery"] = ratios
	u.check(ratios.size() == 3, "all returns measured")
	if ratios.size() == 3:
		u.check(absf(ratios.max() - ratios.min()) < 0.04, "consistent decay after hitstop")
	for label: String in ["clear_00", "light_00", "plate_00"]:
		if _measures.has(label) and _measures[label].has("tip"):
			var tip: Dictionary = _measures[label].tip
			u.check(tip.warm > 0.15 and tip.white < 0.16, label + " warm shoulder")


func _shot(_id: StringName, _at: Transform3D) -> void:
	_shots += 1
	_issued = Engine.get_frames_drawn()


func _landed(info: RefCounted) -> void:
	if info.attacker == player:
		_contact += 1
		_visors += int(info.is_weakpoint)
		_issued = Engine.get_frames_drawn()


func _duel(label: String, kind: StringName, gain: float) -> void:
	game.settings.set_value(&"flash_strength", gain)
	var at: Vector3 = player.global_position + Vector3.FORWARD * 1.7
	var actor: Node3D = mission._spawn_enemy(at, kind, &"inspection", false)
	if kind == &"elite":
		actor.health = actor.data.max_health * actor.low_health_fraction + 20.0
	# At point-blank range the hunter leans over the torso. A faceplate
	# hit is lethal and cannot exercise the two-tap offer and recovery.
	var drop: float = 0.65 if kind == &"xeno" else 0.25
	_face(actor.aim_point() - Vector3.UP * drop)
	await u.frames(5)
	_visors = 0
	await _watch(label, false, true)
	if kind == &"xeno":
		u.check(_visors == 0 and actor.is_alive(), label + " surviving body contact")
	var offered: bool = (
			player.weapons.fire_execution_target() == actor
			and pad.button(&"fire")._field_status == &"execute"
	)
	u.check(offered, label + " offered on real fire button")
	if offered:
		await _watch(label + "_end", true, true)
	if is_instance_valid(actor):
		actor.queue_free()
	await u.frames(20)


func _watch(label: String, finish: bool, contact: bool) -> void:
	_shots = 0
	_executions = 0
	_confirmed = 0
	_contact = 0
	_issued = -1
	var button: Control = pad.button(&"fire")
	var frames: Array[Dictionary] = []
	var gain: float = game.settings.flash_strength
	var last: float = INF
	var first: int = -1
	var held: bool = true
	var clear: bool = true
	var visible: bool = true
	var before: int = _rack.placements
	# A 13-draw wait at 24 Hz outlasts the small creature's opening.
	# Test the recovery tail after returning control, not before tapping.
	var early_tap: int = 3 if root.get_process_delta_time() > 0.05 else 5
	var last_draw: int = early_tap if contact and not finish else DRAWS.back()
	_press(&"fire")
	for step in 360:
		await RenderingServer.frame_post_draw
		if _issued < 0:
			continue
		if first < 0:
			first = Engine.get_frames_drawn()
			u.check(first == _issued, label + " event reaches current draw")
			u.check(_edge._core.visible == (not finish and gain > 0.0), label + " emitter")
			u.check(_rack.placements - before == int(contact), label + " receiver count")
			if finish:
				var low: bool = game.graphics.tier == &"low"
				u.check(_edge._returning == (gain > 0.0), label + " reflected release")
				u.check(not low or _edge._lamp.light_cull_mask == 2, label + " simple return")
				u.check(_fan.visible == (not low and gain > 0.0), label + " contact fan")
				u.check(not _fan.visible or _fan._gain <= gain, label + " fan follows settings")
		var i: int = Engine.get_frames_drawn() - first
		var energy: float = _edge._lamp.light_energy
		held = held and energy <= last + 0.0001 and energy <= gain * _edge.warmth + 0.0001
		last = energy
		visible = visible and button.is_visible_in_tree()
		if i not in DRAWS:
			continue
		var slot: Node3D = _rack._pool.back()
		var power: float = 0.0
		if slot.event != 0:
			power = slot.temper.get_shader_parameter(&"pulse").z
		if i == 0 and gain <= 0.0:
			u.check(not slot.visible and not _fan.visible, label + " no airborne light")
		frames.append({
			"draw": i, "lamp": energy, "flare": _edge._core.visible,
			"fan": _fan.visible, "receiver": power, "button": button._field_status,
			"mask": _edge._lamp.light_cull_mask, "returning": _edge._returning,
			"scale": Engine.time_scale, "rate": _edge._prior_scale, "age": _edge._age,
		})
		if i < 3 or i == 5:
			clear = _measure(label, i, button, _record) and clear
		if i == last_draw:
			break
	_samples[label] = frames
	u.check(frames.size() == DRAWS.find(last_draw) + 1, label + " sampled")
	u.check(_shots == int(not finish) and _contact == int(contact), label + " one tap")
	u.check(_confirmed == int(finish) and _executions == int(finish), label + " confirmation")
	u.check(held and last == 0.0 and not _edge._core.visible, label + " bounded decay")
	u.check(visible, label + " fire pad visible after response")
	u.check(clear, label + " centre and controls readable")


func _measure(label: String, i: int, button: Control, record: bool) -> bool:
	var image: Image = root.get_texture().get_image()
	var size := Vector2(image.get_size())
	var scale: Vector2 = size / root.get_visible_rect().size
	var button_rect: Rect2 = button.get_global_rect()
	var pad_center: Vector2 = button_rect.get_center() * scale
	var region: Dictionary = _disc(image, size * 0.5, size.y * 0.048)
	var front: Dictionary = _disc(image, size * 0.5, size.y * 0.161)
	var thumb: Dictionary = _disc(image, pad_center, (button_rect.size * scale).x * 0.45)
	thumb["sectors"] = _rim(image, button, scale)
	var key: String = label + "_%02d" % i
	var sample: Dictionary = {"centre": region, "body": front, "button": thumb}
	if _edge._core.visible:
		var tip: Vector2 = player.camera.unproject_position(_edge._core.global_position)
		sample["tip"] = _disc(image, tip * scale, size.y * 0.054)
	_measures[key] = sample
	if record and (i == 0 or (i == 1 and label in ["clear", "plate", "light_end"])):
		u.check(image.save_jpg(u.out_dir.path_join(key + ".jpg"), 0.94) == OK, key + " saved")
	return region.white < 0.12 and front.white < 0.065 and thumb.range > 0.28 and thumb.sectors >= 12


## Repeat the live pad's 16-spoke contrast check at each sampled contact.
func _rim(image: Image, button: Control, scale: Vector2) -> int:
	var sectors: int = 0
	var centre: Vector2 = button.get_global_rect().get_center()
	for i in 16:
		var spoke: Vector2 = Vector2.from_angle(i * TAU / 16.0) * button.circle_radius()
		var low: float = 1.0
		var high: float = 0.0
		for j in 21:
			var point := Vector2i((centre + spoke * (0.60 + 0.02 * j)) * scale)
			var luma: float = image.get_pixelv(point).get_luminance()
			low = minf(low, luma)
			high = maxf(high, luma)
		sectors += int(high - low > 0.10)
	return sectors


## Account for the actual presented, tone-mapped colour, including any HUD.
func _disc(image: Image, point: Vector2, radius: float) -> Dictionary:
	var centre := Vector2i(point)
	var span: int = ceili(radius)
	var count: int = 0
	var white: int = 0
	var warm: int = 0
	var sum: float = 0.0
	var minimum: float = 1.0
	var maximum: float = 0.0
	for y in range(maxi(0, centre.y - span), mini(image.get_height(), centre.y + span)):
		for x in range(maxi(0, centre.x - span), mini(image.get_width(), centre.x + span)):
			if (Vector2i(x, y) - centre).length_squared() > span * span:
				continue
			var c: Color = image.get_pixel(x, y)
			var y_sample: float = c.get_luminance()
			white += int(y_sample > 0.94)
			warm += int(c.r > 0.7 and c.r - c.b > 0.22)
			minimum = minf(minimum, y_sample)
			maximum = maxf(maximum, y_sample)
			sum += y_sample
			count += 1
	var weight: float = 1.0 / maxi(1, count)
	return {
		"mean": sum * weight, "white": white * weight,
		"warm": warm * weight, "range": maximum - minimum,
	}
