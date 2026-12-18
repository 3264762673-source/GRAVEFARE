extends "res://tests/seven/edge_route.gd"
## Compare identical paused poses. Re-enable one just-drawn surface at a
## time, keeping the camera, sleeve, sight, level and geometry fixed.
## Run rendered only. The route test separately checks actual held input.

var _record: bool


func _report_name() -> String:
	return "FIELD_EDGE_PIXELS_RESULT"


func _exercise() -> void:
	u.check(_draw, "requires a rendered play view")
	if not _draw:
		return
	_record = "record" in OS.get_cmdline_user_args()
	var canvas: int = root.canvas_cull_mask
	root.canvas_cull_mask = 0
	_face(player.global_position + Vector3(0.0, 1.27, -5.15))
	await u.frames(18)
	await _emission("auto")
	await _room_controls()
	var gun: Node = player.weapons
	var heavy: Resource = load("res://game/v2/weapons/heavy_minigun.tres")
	if not gun.catalog.has(heavy):
		gun.catalog.append(heavy)
	gun.give_weapon(&"heavy_minigun", true)
	await u.frames(41)
	await _emission("heavy")
	gun.select_weapon_id(&"chainsword")
	await u.frames(42)
	await _edge("air")
	await _edge("return")
	u.check(u.data["heavy_stamp"].near > 1.20 * u.data["auto_stamp"].near, "broader heavy stamp")
	root.canvas_cull_mask = canvas


func _emission(label: String) -> void:
	var core: MeshInstance3D = _edge_fx._core
	var lamp: OmniLight3D = _edge_fx._lamp
	intent.fire = true
	intent.fire_pressed = true
	for n in 150:
		await RenderingServer.frame_post_draw
		if core.visible:
			break
	intent.clear()
	u.check(core.visible and lamp.visible, "live release " + label)
	var reference: Vector2 = player.camera.unproject_position(core.global_position)
	var gain: float = lamp.light_energy
	var mask: int = lamp.light_cull_mask
	var reach: float = lamp.omni_range
	u.check(mask == 3 and is_equal_approx(reach, _edge_fx.room_reach), "clear room " + label)
	paused = true
	u.check(not core.visible and not lamp.visible and lamp.light_energy == 0.0, "release clear")
	u.check(lamp.light_cull_mask == 2 and lamp.omni_range < reach, "restore sleeve " + label)
	var baseline: Image = await _read(label + "_blank")
	core.show()
	var stamp: Image = await _read(label + "_stamp")
	core.hide()
	lamp.light_energy = gain
	lamp.light_cull_mask = mask
	lamp.omni_range = reach
	lamp.show()
	var warmth: Image = await _read(label + "_warmth")
	_edge_fx.clear()
	_measure(label + "_stamp", reference, baseline, stamp)
	_measure(label + "_warmth", reference, baseline, warmth)
	paused = false
	await u.frames(27)


func _room_controls() -> void:
	var origin: Vector3 = player.global_position
	var eye: Vector3 = player.eye_position()
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var hit: Dictionary = {}
	var nearest: float = 12.0
	for i in 12:
		var direction: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 12.0)
		var ray := PhysicsRayQueryParameters3D.create(eye, eye + direction * nearest, 1)
		var wall: Dictionary = space.intersect_ray(ray)
		if wall.is_empty() or absf(wall.normal.y) > 0.15:
			continue
		nearest = eye.distance_to(wall.position)
		hit = wall
	u.check(not hit.is_empty(), "real wall near entry")
	if hit.is_empty():
		return
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	var detail: bool = game.settings.impact_detail
	# The light socket is on the far side of this wall at contact.
	player.global_position = point + normal * 0.47 - (eye - origin)
	_face(point)
	await u.frames(18)
	await _sleeve("behind wall")
	player.global_position = origin
	_face(origin + Vector3(0.0, 1.27, -5.15))
	game.settings.impact_detail = false
	game.settings.changed.emit(&"impact_detail")
	await u.frames(25)
	await _sleeve("detail off")
	game.settings.impact_detail = detail
	game.settings.changed.emit(&"impact_detail")
	await u.frames(25)


func _sleeve(label: String) -> void:
	var lamp: OmniLight3D = _edge_fx._lamp
	intent.fire = true
	intent.fire_pressed = true
	for n in 90:
		await RenderingServer.frame_post_draw
		if _edge_fx._core.visible:
			break
	intent.clear()
	u.check(lamp.visible and lamp.light_energy > 0.0, "visible sleeve " + label)
	u.check(lamp.light_cull_mask == 2 and lamp.omni_range < _edge_fx.room_reach, label)


func _edge(label: String) -> void:
	var strip: MeshInstance3D = _edge_fx._ink
	var gun: Node = player.weapons
	intent.fire_pressed = true
	for n in 48:
		await RenderingServer.frame_post_draw
		if strip.visible and gun.current.swing_time - gun.swing_left >= 0.204:
			break
	u.check(strip.visible, "live edge " + label)
	var tip: Node3D = player.view_model.weapon_model.get_node("Muzzle")
	var reference: Vector2 = player.camera.unproject_position(tip.global_position)
	paused = true
	u.check(not strip.visible and strip.count == 0, "edge clear")
	var baseline: Image = await _read(label + "_blank")
	strip.show()
	var stroke: Image = await _read(label + "_edge")
	_edge_fx.clear()
	_measure(label + "_edge", reference, baseline, stroke)
	paused = false
	await u.frames(37)


func _read(label: String) -> Image:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	if _record:
		u.check(image.save_png(u.out_dir.path_join(label + ".png")) == OK, "saved " + label)
	return image


func _measure(key: String, socket: Vector2, base: Image, sample: Image) -> void:
	var w: int = base.get_width()
	var h: int = base.get_height()
	socket = socket * Vector2(w, h) / root.get_visible_rect().size
	var bright: int = 0
	var near: int = 0
	var peak: float = 0.0
	var energy: float = 0.0
	var middle: int = 0
	var centre := Vector2(w, h) * 0.5
	var start := Vector2i(w, h)
	var end := Vector2i.ZERO
	for y in h:
		for x in w:
			var diff: float = (
					sample.get_pixel(x, y).get_luminance()
					- base.get_pixel(x, y).get_luminance()
			)
			peak = maxf(peak, diff)
			if diff < 0.045:
				continue
			bright += 1
			energy += diff
			var at := Vector2(x, y)
			near += int(at.distance_to(socket) < 0.085 * h)
			middle += int(at.distance_to(centre) < 0.044 * h)
			start = start.min(Vector2i(x, y))
			end = end.max(Vector2i(x, y))
	var row: Dictionary = {
		"socket": [socket.x, socket.y],
		"bright": bright,
		"near": near,
		"centre": middle,
		"peak": peak,
		"energy": energy,
		"rectangle": [start.x, start.y, end.x, end.y],
	}
	u.data[key] = row
	print("EDGE_PIXELS ", key, " ", JSON.stringify(row))
	var area: int = h * h
	u.check(middle < 0.00008 * area, key + " preserves sight line")
	if key.ends_with("_stamp"):
		u.check(
				near > 0.0008 * area and near < 0.018 * area,
				key + " visible at the emitting socket"
		)
	elif key.ends_with("_edge"):
		u.check(bright > 0.0007 * area and bright < 0.022 * area, key + " visible narrow arc")
	else:
		u.check(bright > 0.002 * area and bright < 0.18 * area, key + " confined reflection")
