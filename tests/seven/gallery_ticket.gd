extends "res://tests/seven/keeper.gd"
## The first live encounter has three simultaneous navigation cues. Check
## their actual canvas footprints through a turn and a phone interruption.

var _visor: Control
var _panel: MeshInstance3D
var _glass: Camera3D
var _readings: Dictionary = {}


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The ticket check requires a rendered game viewport.")
		quit(2)
		return
	await _enter_phone()
	game.settings.can_save = false
	if await _arrive(1):
		_visor = game.hud
		_panel = level.get_node("Gallery/Hall")
		_glass = root.get_camera_3d()
		u.check(_visor.objective.step_id == &"d54_m1_gallery", "entrance destination")
		await _crossing()
		u.data["poses"] = _readings
		u.data["language"] = GameText.language()
		u.data["tier"] = game.graphics.tier
		game.open_main_menu()
		await u.frames(4)
	u.finish("GALLERY_TICKET_RESULT")


func _crossing() -> void:
	# Use road_signal's real touch hit and the original entrance viewpoint.
	var point: Vector3 = player.global_position + Vector3.FORWARD * 4.7
	var guard: Node3D = mission._spawn_enemy(point, &"elite", &"hold", false)
	guard.set_physics_process(false)
	var aim: Vector3 = guard.get_node("TorsoHitbox").global_position
	_face(aim)
	await u.frames(4)
	_press(&"fire")
	for tick in 45:
		await process_frame
		if _bar.is_visible_in_tree():
			break
	u.check(_bar.is_visible_in_tree() and _meter.ratio < 1.0, "live guardian")
	player.take_damage(18.0, guard.global_position, &"probe")
	await u.frames(3)
	await create_timer(0.8, true, false, true).timeout
	await u.frames(8)
	await RenderingServer.frame_post_draw
	var fresh: Vector2 = _inspect("contact")
	var dial: Rect2 = _bar.get_global_rect()
	var title: Control = game.v2_hud.get_node("ObjectiveZone")
	var top: Rect2 = title.get_global_rect()
	_visor.subtitle.show_line(_visor.objective.text)
	var stick: Vector2 = pad._resting_stick_center()
	_tap(5, stick, true)
	await u.frames(3)
	await RenderingServer.frame_post_draw
	var captioned: Vector2 = _inspect("caption")
	u.check(
			_visor.subtitle.is_visible_in_tree() and pad._stick_index == 5,
			"active subtitle and stick"
	)
	u.check(dial == _bar.get_global_rect() and top == title.get_global_rect(), "fixed header pair")
	u.check(captioned.distance_to(fresh) < Route.REACH, "steady on touch")
	_tap(5, stick, false)
	await u.frames(4)
	await _pan(aim, "pan")
	await _pan(aim - Vector3.UP * 0.78, "belt")
	_face(aim)
	await u.frames(4)
	await _tilt_sign(aim)
	guard.queue_free()
	await u.frames(3)
	var wide: Vector2i = root.size
	root.size = Vector2i(wide.y, wide.x)
	await u.frames(5)
	u.check(paused, "portrait pauses")
	root.size = wide
	await u.frames(7)
	await RenderingServer.frame_post_draw
	u.check(not paused and pad.visible, "landscape restores input")
	var back: Vector2 = _inspect("return")
	u.check(back.distance_to(fresh) < Route.REACH, "restored bearing")


func _project(item: MeshInstance3D) -> Rect2:
	var bounds: AABB = item.get_aabb()
	var frame := Rect2(_glass.unproject_position(item.global_position), Vector2.ZERO)
	for i in 8:
		frame = frame.expand(_glass.unproject_position(item.to_global(bounds.get_endpoint(i))))
	return frame


func _read_ticket() -> Vector2:
	var state: Dictionary = _visor.objective_screen_state()
	if state.on_screen and _visor.marker.is_visible_in_tree():
		return Route.anchor(_visor, state, state.point, &"track")
	var edge: Control = _visor.edge_arrow
	if not edge.is_visible_in_tree() or not edge.get_meta(&"shown", false):
		return Vector2.INF
	return edge.get_meta(&"position")


func _ticket_safe(at: Vector2) -> bool:
	var plate := Rect2(at, Vector2.ZERO).grow(Route.REACH - 1.0)
	if not at.is_finite() or not pad._grip.safe.encloses(plate):
		return false
	for item: Rect2 in Route.keep_clear(_visor):
		if item.intersects(plate):
			return false
	for panel: Control in [_bar, game.v2_hud.get_node("ObjectiveZone"), _visor.subtitle]:
		if panel.is_visible_in_tree() and panel.get_global_rect().intersects(plate):
			return false
	return true


func _inspect(tag: String) -> Vector2:
	var at: Vector2 = _read_ticket()
	var sign_rect: Rect2 = _project(_panel)
	var plate := Rect2(at, Vector2.ZERO).grow(Route.REACH)
	var axis: Vector2 = _visor.edge_arrow.get_meta(&"direction", Vector2.ZERO)
	var view: Dictionary = _visor.objective_screen_state()
	u.check(at.is_finite() and _ticket_safe(at), tag + " safe ink")
	u.check(not plate.intersects(sign_rect), tag + " visible casting")
	u.check(axis.dot(view.dir) > 0.999 and axis.x < -0.8, tag + " left turn")
	u.check(roundi(view.distance) == 14, tag + " real distance")
	_readings[tag] = { "ticket": str(at), "frame": str(sign_rect), "axis": str(axis) }
	if OS.get_cmdline_user_args().has("images"):
		var image: Image = root.get_texture().get_image()
		image.save_jpg(u.out_dir.path_join(tag + ".jpg"), 0.97)
	return at


func _pan(aim: Vector3, tag: String) -> void:
	var prior: Vector2 = _read_ticket()
	var pivot: Vector3 = player.eye_position()
	var direction: Vector3 = aim - pivot
	var peak: float = 0.0
	var lost: int = 0
	var hidden: int = 0
	var turns: int = 0
	var inside: bool = false
	var samples: Array[Array] = []
	var glyph: MeshInstance3D = _panel.get_node("West")
	# Cross into the screen marker, then return along the very same arc.
	for angle in range(-19, 38) + range(36, -20, -1):
		_face(pivot + direction.rotated(Vector3.UP, deg_to_rad(angle)))
		await RenderingServer.frame_post_draw
		var at: Vector2 = _read_ticket()
		if not _ticket_safe(at):
			lost += 1
			continue
		var view: Dictionary = _visor.objective_screen_state()
		if view.on_screen != inside:
			turns += 1
			inside = view.on_screen
		if not samples.is_empty():
			peak = maxf(peak, prior.distance_to(at))
		var face: Rect2 = _project(glyph)
		hidden += int(face.intersects(Rect2(at, Vector2.ZERO).grow(Route.REACH - 1.0)))
		if angle == 0 and samples.size() < 20 and OS.get_cmdline_user_args().has("images"):
			var image: Image = root.get_texture().get_image()
			image.save_jpg(u.out_dir.path_join(tag + ".jpg"), 0.97)
		samples.append([angle, at.round(), face.get_center().round()])
		prior = at
	u.data[tag] = { "peak": peak, "lost": lost, "covered": hidden, "sweep": samples }
	u.check(lost == 0 and samples.size() == 113, tag + " no loss or UI overlaps")
	u.check(turns == 2, tag + " both sides of the transition")
	u.check(hidden == 0, tag + " left chevrons readable throughout")
	u.check(peak < 80.0, tag + " no jump over a whole label")


func _tilt_sign(aim: Vector3) -> void:
	var glyph: MeshInstance3D = _panel.get_node("West")
	var start: Vector2 = _read_ticket()
	var prior: Vector2 = start
	var peak: float = 0.0
	var travel: float = 0.0
	var lost: int = 0
	var hidden: int = 0
	var samples: Array[Array] = []
	for i in range(1, 37) + range(35, -1, -1):
		_face(aim - Vector3.UP * (0.78 * i / 36.0))
		await RenderingServer.frame_post_draw
		var at: Vector2 = _read_ticket()
		if not _ticket_safe(at):
			lost += 1
			continue
		# The pointer faces left during this pass. Include the entire
		# number plate, diamond, chevron and their outside strokes.
		var ink := Rect2(at - Vector2(62.0, 51.0), Vector2(102.0, 91.0))
		var sign_rect: Rect2 = _project(glyph)
		hidden += int(sign_rect.intersects(ink))
		peak = maxf(peak, prior.distance_to(at))
		travel = maxf(travel, at.y - start.y)
		samples.append([i, at.round(), sign_rect.get_center().round()])
		prior = at
	u.data["pitch"] = { "peak": peak, "lost": lost, "covered": hidden, "sweep": samples }
	u.check(lost == 0 and samples.size() == 72, "safe throughout pitch change")
	u.check(hidden == 0, "painted arrows clear on both vertical passes")
	u.check(peak < 80.0 and travel > 135.0, "smooth transfer between both ledges")
	u.check(prior.distance_to(start) < 4.0, "restored original marker")
