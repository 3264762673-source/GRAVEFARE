extends "res://tests/seven/keeper.gd"
## The HallCross guide stays live. Only the encounter location, aim and
## next attack are staged. The foe owns charge motion, warnings and contact.

var _hud: Control
var _eye: Camera3D
var _spawn: Transform3D
var _guide: Node3D
var _fighter: Node3D
var _lamp: MeshInstance3D
var _core: Vector3
var _drawn: bool
var _contacts: int


func _run() -> void:
	if await _hall():
		await _reveal()
		await _attack("chest", 0.0, 0.0)
		await _attack("right", -0.54, 0.64)
		await _attack("left", -0.54, -0.64)
		await _attack("legs", -0.90, 0.0)
		await _attack("floor", -1.15, -0.65)
		await _attack("down", -1.65, 0.72)
		u.check(_contacts > 0 and player.alive, "live charge connected")
		u.check(
				_hud.objective.target == _guide and pad._contacts.is_empty(),
				"guide kept on release"
		)
		game.open_main_menu()
		await u.frames(4)
	u.finish("GUARDIAN_TICKET_RESULT")


func _hall() -> bool:
	await _enter_phone()
	game.settings.can_save = false
	await load("res://tests/seven/night_ticket.gd").open(game)
	if not await _arrive(4):
		return false
	_drawn = DisplayServer.get_name() != "headless"
	_hud = game.hud
	_eye = player.camera
	_spawn = player.global_transform
	_guide = _hud.objective.target
	var ready: bool = is_instance_valid(_guide) and _guide.name == &"HallCross"
	u.check(ready, "original hall guide")
	return ready


func _next_view() -> void:
	if _drawn:
		await RenderingServer.frame_post_draw
	else:
		await process_frame


func _ticket_position(state: Dictionary) -> Vector2:
	if not state.has_target:
		return Vector2.INF
	if state.on_screen:
		if not _hud.marker.is_visible_in_tree():
			return Vector2.INF
	elif _drawn:
		# The goal can project under the buttons after an actual contact.
		# The edge arrow then owns the ticket until the goal returns.
		var arrow: Control = _hud.edge_arrow
		if not arrow.is_visible_in_tree() or not arrow.get_meta(&"shown", false):
			return Vector2.INF
		return arrow.get_meta(&"position", Vector2.INF)
	# The target remains in front of the player. A headless run checks
	# placement under the controls. Only drawn runs check edge pixels.
	var kind: StringName = Route.symbol(_guide, _hud.objective.step_id)
	return Route.anchor(_hud, state, state.point, kind)


func _engage(angle: float, fixed: bool) -> void:
	player.global_transform = _spawn
	player.velocity = Vector3.ZERO
	player.add_armor(player.max_armor)
	await u.frames(10)
	var offset: Vector3 = Vector3(3.6, 0.0, 3.0).rotated(Vector3.UP, deg_to_rad(angle))
	_fighter = mission._spawn_enemy(_spawn.origin + offset, &"elite", &"lift", false)
	if fixed:
		_fighter.set_physics_process(false)
	var torso: Area3D = _fighter.get_node("TorsoHitbox")
	_face(torso.global_position)
	await u.frames(3)
	_face(torso.global_position)
	await _next_view()
	var before: Vector2 = _ticket_position(_hud.objective_screen_state())
	u.check(not _bar.visible and before.is_finite(), "guide before contact")
	_press(&"fire")
	for tick in 30:
		await _next_view()
		if _fighter.health < _fighter.data.max_health:
			break
	var after: Vector2 = _ticket_position(_hud.objective_screen_state())
	u.check(_bar.visible and _fighter.health < _fighter.data.max_health, "real revealing shot")
	# The ticket must move by less than half its reserved width.
	var jump: float = after.distance_to(before)
	u.check(after.is_finite() and jump < Route.REACH, "first shot keeps the guide nearby")
	u.data["reveal"] = maxf(jump, u.data.get("reveal", 0.0))


func _reveal() -> void:
	# Nine degrees used to send a stationary guide across the sights on
	# the very first hit and again when the empty gauge disappeared.
	await _engage(9.0, false)
	await u.frames(10)
	_kill(_fighter)
	u.check(_bar.visible and _meter.ratio == 0.0, "visible empty hold")
	var before: Vector2 = _ticket_position(_hud.objective_screen_state())
	var after: Vector2 = before
	for tick in 90:
		before = after
		await _next_view()
		after = _ticket_position(_hud.objective_screen_state())
		if not _bar.visible:
			break
	var jump: float = before.distance_to(after)
	u.check(not _bar.visible and after.is_finite() and jump < Route.REACH, "stable dismissal")
	u.data["dismiss"] = jump
	if is_instance_valid(_fighter):
		_fighter.queue_free()


func _start_charge(side: float) -> Vector2:
	_lamp = _fighter.get_node("Model/PressureMask/Valve")
	_read_lens()
	_fighter.force_attack(&"charge")
	var stick: Vector2 = pad._resting_stick_center()
	var at: Vector2 = stick + Vector2.RIGHT * pad.stick_radius * side
	if side != 0.0:
		_tap(5, stick, true)
		_drag(5, at, at - stick)
	return at


func _attack(tag: String, tilt: float, side: float) -> void:
	await _engage(0.0, false)
	var first: Vector3 = player.global_position
	var armor: float = player.armor
	var at: Vector2 = _start_charge(side)
	var sight := Sight.new()
	for tick in 180:
		if sight.rush == 0:
			_face(_fighter.global_position + Vector3.UP * (1.0 + tilt))
		await _next_view()
		if _fighter.state == &"recover":
			break
		if _fighter.state in [&"charge_windup", &"charge"]:
			_sample_sight(sight)
	if side != 0.0:
		u.check(
				pad._contacts.has(5)
				and pad._stick_index == 5
				and player.global_position.distance_to(first) > 0.3,
				tag + " held through attack"
		)
		u.check(sight.grip >= 0.0 and is_finite(sight.grip), tag + " clears live thumb dial")
		_tap(5, at, false)
	u.check(sight.wind > 0 and sight.rush > 0 and sight.shown >= 6, tag + " real attack")
	u.check(sight.gaps == 0, tag + " continuous ticket")
	# The torso can cross the ray briefly as the charging actor passes.
	u.check(sight.lens * 4 >= sight.shown * 3, tag + " lamp rays reach the original head area")
	u.check(sight.wings > 0 and sight.stripes > 0, tag + " live warnings")
	u.check(sight.blocked == 0, tag + " clear lamp, mask, arcs and stripe")
	u.data[tag] = {
		"wind": sight.wind,
		"run": sight.rush,
		"shown": sight.shown,
		"lens": sight.lens,
		"arcs": sight.wings,
		"stripe": sight.stripes,
		"blocked": sight.blocked,
	}
	_contacts += int(player.armor < armor)
	_fighter.queue_free()
	await u.frames(6)


func _read_lens() -> void:
	# Lockjaw mesh UV 4 is the original lamp, distinct from the cheek inlay.
	var arrays: Array = _lamp.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var count: int = 0
	_core = Vector3.ZERO
	for i in uvs.size():
		if is_equal_approx(uvs[i].x, 4.0) and is_zero_approx(uvs[i].y):
			_core += points[i]
			count += 1
	u.check(count > 0, "authored visor lamp")
	_core /= maxf(count, 1.0)


func _dial_gap(at: Vector2, cap: bool) -> float:
	# Compare the entire pin, pointer and caption against the two real
	# texture rectangles. Do not derive their dimensions from the route.
	var center: Vector2 = pad._stick_origin
	var radius: float = pad.stick_radius
	if cap:
		center += pad._stick_vec * radius
	var separation: Vector2 = (at - center).abs()
	return maxf(separation.x, separation.y) - radius * (0.40 if cap else 1.04) - Route.REACH


func _sample_sight(sight: Sight) -> void:
	sight.wind += int(_fighter.state == &"charge_windup")
	sight.rush += int(_fighter.state == &"charge")
	var state: Dictionary = _hud.objective_screen_state()
	var at: Vector2 = _ticket_position(state)
	if not at.is_finite() or not _bar.visible:
		sight.gaps += 1
		return
	sight.shown += 1
	if pad._stick_index >= 0:
		sight.grip = minf(sight.grip, minf(_dial_gap(at, true), _dial_gap(at, false)))
	var box := Rect2(at, Vector2.ZERO).grow(Route.REACH)
	var lens: Vector3 = _lamp.to_global(_core)
	for point: Vector3 in [lens, _lamp.to_global(_lamp.get_aabb().get_center())]:
		if not _eye.is_position_behind(point):
			sight.blocked += int(box.has_point(_eye.unproject_position(point)))
	var query := PhysicsRayQueryParameters3D.create(
			_eye.global_position,
			lens,
			player.weapons.hit_mask,
			[player.get_rid()]
	)
	query.collide_with_areas = true
	var hit: Dictionary = _fighter.get_world_3d().direct_space_state.intersect_ray(query)
	sight.lens += int(hit.get("collider") == _fighter.get_node("HeadHitbox"))
	_stripe(sight, at)
	var ring: MeshInstance3D = _fighter.get_node("FieldSignal")._ring
	if ring == null or not ring.is_visible_in_tree() or _fighter.telegraph_kind() == &"":
		return
	sight.wings += 1
	var side: Vector3 = (_eye.global_position - ring.global_position).cross(Vector3.UP)
	var radius: float = ring.material_override.get_shader_parameter("radius")
	for offset: float in [-radius, radius]:
		var point: Vector3 = ring.global_position + side.normalized() * offset
		if not _eye.is_position_behind(point):
			sight.blocked += int(box.has_point(_eye.unproject_position(point)))


func _stripe(sight: Sight, at: Vector2) -> void:
	var cue: Node3D = _fighter.warning()
	var line: Dictionary = cue.warning_state()
	if not line.visible or line.shape != &"line":
		return
	sight.stripes += 1
	# A body area can sit in front of visible floor pixels. Check the two
	# edges and the chevron axis against the actual solid ticket interiors.
	var size: Vector2 = line.size
	for i in 12:
		for side: float in [-0.47, 0.0, 0.47]:
			var p: Vector3 = cue.to_global(Vector3(side * size.x, 0, -(i + 0.5) * size.y / 12.0))
			if _eye.is_position_behind(p):
				continue
			var d: Vector2 = _eye.unproject_position(p) - at
			var plate: bool = absf(d.x) < 31 and d.y >= 4 and d.y <= 36
			var head: bool = d.y < 1 and absf(d.x) + absf(d.y + 15.0) < 27.0
			sight.blocked += int(plate or head)


class Sight:
	var grip: float = INF
	var wind: int
	var rush: int
	var shown: int
	var gaps: int
	var lens: int
	var wings: int
	var stripes: int
	var blocked: int
