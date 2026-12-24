extends RefCounted
## Draw the Grey Line destination as a punched ticket. No duplicate target
## cache or input surface. All positions belong to the existing HUD canvas.

const Dials = preload("res://game/greyline/dials/phone_dial.gd")
const SEALS = preload("res://assets/client/greyline/controls/keeper_seals.png")
const Bearing = preload("res://game/induction/field_bearing.gd")
# Reserve warm gold for the route across the visor and both maps.
const SIGNAL := Color("ffd373")
const OPTION := Color("83c6d2")
const THREAT := Color("ff835e")
const IVORY := Color("fff7df")
const INK := Color("06131b")
const RIM := Color("40717e")
const LETTERS: int = 26
const REACH: float = 62.0
const GUARD: float = 64.0
const SIDE_ROOM: float = 145.0
const REAR_DROP: float = 148.0

# Presentation history. Never retain the mission, target node or actor.
var _frame: int = -1
var _subject: int = 0
var _viewport: Vector2
var _last: Vector2 = Vector2.INF
var _approach: bool = false
var _low: bool = false
var _upper: bool = false
var _under_thumb: bool = false
var _settle: float = 0.0
# A camera cut or a rear bearing resets motion many times within a station.
# Keep only instance IDs for its fixed sign, independently of this motion.
var _station_id: int = 0
var _hall_id: int = 0
var _chevrons_id: int = 0


func reset() -> void:
	_frame = -1
	_subject = 0
	_last = Vector2.INF
	_approach = false
	_low = false
	_upper = false
	_under_thumb = false
	_settle = 0.0


## An objective can keep its id while its destination changes. A pump doorway
## is not a handwheel, and the return trip can lead to the gallery again.
static func symbol(target: Node3D, step: StringName) -> StringName:
	if target.has_method(&"is_alive"):
		return &"threat"
	var kind: StringName = &"track"
	match target.name:
		&"BridgeLever":
			kind = &"lever" if step == &"d54_m1_lever" else &"track"
		&"Bridge", &"DeckFoot", &"DeckHead", &"GalleryRamp", &"LowerRamp":
			kind = &"span"
		&"Relay":
			kind = &"hold" if step == &"d54_m1_hold" else &"relay"
		&"Bell":
			kind = &"bell"
		&"Valve_high", &"Valve_low":
			kind = &"wheel"
		&"CoreDoor", &"BackDoor", &"Exit":
			kind = &"gate"
	return kind


## A waypoint directly behind the player needs a turn-around cue even if
## eye and waypoint are at the same height. Keep the front projection exact.
static func bearing(camera: Camera3D, world: Vector3, direction: Vector2) -> Vector2:
	var local: Vector3 = camera.to_local(world)
	if local.z > 0.0:
		return Vector2(local.x, local.z).normalized()
	return direction


## Defeated actors can remain hidden in the enemy group until a restart.
## Stop at the first living body without allocating an array or retaining it.
static func _rear_exposed(hud: Control, level: Node3D) -> bool:
	if not hud._arcs.is_empty():
		return true
	if not is_instance_valid(level) or not hud.get_tree().has_group(&"enemy"):
		return false
	var actors: Node = level.get_node_or_null(^"Encounters")
	if actors == null:
		actors = level.get_node_or_null(^"Enemies")
	if actors == null:
		return false
	for i in actors.get_child_count():
		var actor: Node = actors.get_child(i)
		if not actor.is_queued_for_deletion() and actor.has_method(&"is_alive") and actor.is_alive():
			return true
	return false


## Reserve thumb buttons even when unavailable, so selecting another item
## or approaching a machine cannot make the destination jump sideways.
static func keep_clear(hud: Control) -> Array[Rect2]:
	var mid: Vector2 = hud.size * 0.5
	var blocks: Array[Rect2] = [Rect2(mid - Vector2.ONE * GUARD, Vector2.ONE * GUARD * 2.0)]
	var bars: Control = hud.get_node(^"../V2Hud")
	var level: Node3D = hud.objective.level
	# Reserve the rear tooth throughout an encounter, even in the
	# gaps between hits. In an empty corridor a U-turn can sit directly
	# behind the sight instead of looking like an instruction to turn left.
	var touch: bool = hud.is_touch_mode()
	if touch:
		var axial: float = Bearing.radius_for(hud.size, PI * 0.5, hud._bearing_clearance)
		var room := Vector2(54.0, axial + 20.0)
		var rear: float = room.y if _rear_exposed(hud, level) else GUARD
		blocks.append(Rect2(mid - room, Vector2(room.x * 2.0, room.y + rear)))
	# The ticket has lower priority than a hit. Keep its entire pointer
	# outside the red tooth and the wider crack made by a broken plate.
	if not hud._arcs.is_empty():
		var eye: Camera3D = hud.get_viewport().get_camera_3d()
		var back: Vector3 = eye.global_basis.z if eye != null else Vector3.BACK
		var right: float = hud._bearing_clearance if hud.is_touch_mode() else INF
		var left: float = hud._stick_clearance if hud.is_touch_mode() else INF
		for arc: Dictionary in hud._arcs:
			var heading: float = Bearing.bearing(back, arc.dir)
			var axis: Vector2 = Vector2.from_angle(heading)
			if touch and absf(axis.x) < 0.125:
				continue
			var range_px: float = Bearing.radius_for(hud.size, heading, right, left)
			var radius: float = minf(range_px, arc.thumb_limit)
			var extent: Vector2 = axis.abs() * 34.0 + axis.orthogonal().abs() * 52.0
			blocks.append(Rect2(mid + axis * radius - extent, 2.0 * extent))
	var guide: Control
	var receiver: Control
	var radio: Control
	var radar: Control
	var keeper: Control = bars.get_node_or_null(^"KeeperBar")
	if keeper != null and keeper.is_visible_in_tree():
		var lens: Camera3D = hud.get_viewport().get_camera_3d()
		if lens != null:
			keeper.reserve_sight(lens, blocks)
	if is_instance_valid(level):
		guide = level.get_node_or_null(^"Orders/HudLayer/Guidance/Bar")
		receiver = level.get_node_or_null(^"Orders/HudLayer/Calibration/Panel/Plate")
		radio = level.get_node_or_null(^"Orders/HudLayer/Transmission")
		radar = level.get_node_or_null(^"Orders/HudLayer/Minimap")
		var id: StringName = hud.objective.step_id
		if id in [&"d54_m2_valves", &"d54_m2_second"]:
			var hall: Node3D = level.get_node_or_null(^"PressureHall")
			var eye: Camera3D = hud.get_viewport().get_camera_3d()
			if hall != null and eye != null:
				hall.reserve_signs(eye, blocks)
		elif id in [&"d54_m1_bridge", &"d54_m1_cross", &"d54_m1_relay"]:
			var back: Node3D = level.get_node_or_null(^"Gallery/Return")
			var eye: Camera3D = hud.get_viewport().get_camera_3d()
			if back != null and back.is_visible_in_tree() and eye != null:
				for board: MeshInstance3D in back.get_children():
					if board.to_local(eye.global_position).z < 1.0:
						continue
					var box := _front_box(eye, board.get_node(^"Turn"))
					if box.has_area() and box.size.y < hud.size.y * 0.42:
						blocks.append(box.grow(6.0))
	for panel: Control in [
		bars.get_node(^"ObjectiveZone"),
		keeper,
		bars.get_node(^"StreakLabel"),
		bars.get_node(^"AmmoZone"),
		bars.get_node(^"VitalsZone"),
		bars.get_node_or_null(^"FlightInstruments/Hull"),
		guide,
		receiver,
		radio,
		radar,
		hud.prompt_label,
		hud.notice_card,
		hud.subtitle,
	]:
		if panel != null and panel.is_visible_in_tree():
			blocks.append(panel.get_global_rect().grow(5.0))
	# The held relay rises between the stick and the sights. Its projection
	# changes with the lens and the wrist pose, including on the first draw.
	var lamp: MeshInstance3D = hud.get_node_or_null(^"../../RelayCast/HandOff/Wrist/Lamp")
	if lamp != null and lamp.is_visible_in_tree():
		var eye: Camera3D = hud.get_viewport().get_camera_3d()
		if eye != null and not eye.is_position_behind(lamp.global_position):
			var bounds: AABB = lamp.get_aabb()
			var glass: Rect2 = Rect2(eye.unproject_position(lamp.global_position), Vector2.ZERO)
			for i: int in 8:
				glass = glass.expand(eye.unproject_position(lamp.to_global(bounds.get_endpoint(i))))
			blocks.append(glass.grow(8.0))
	var pad: Control = hud._field_pad
	if hud.is_touch_mode() and pad != null:
		for slot: StringName in pad.SLOTS:
			blocks.append(pad.button(slot).get_global_rect().grow(7.0))
		blocks.append(pad.pause_button().get_global_rect().grow(6.0))
		if pad._stick_index < 0:
			blocks.append(hud._field_stick.grow(-38.0))
		else:
			# Leave enough room to reverse the thumb without first
			# pushing the instruction out of the way. The cap itself
			# may still extend past this margin on a full push.
			var origin: Vector2 = pad._stick_origin
			var cap: Vector2 = origin + pad._stick_vec * pad.stick_radius
			var rim: float = pad.stick_radius + 34.0
			var thumb: float = pad.stick_radius * Dials.STICK_CAP + 6.0
			blocks.append(Rect2(origin - Vector2.ONE * rim, Vector2.ONE * rim * 2.0))
			blocks.append(Rect2(cap - Vector2.ONE * thumb, Vector2.ONE * thumb * 2.0))
	return blocks


static func _by_x(a: Rect2, b: Rect2) -> bool:
	return a.position.x < b.position.x


## Project the preferred ticket centre onto the closest free space. Its
## nearest y is either the desired y or an obstacle boundary. For each such
## scanline visit only the gaps between the occupied x intervals.
static func place(
		view: Vector2,
		safe: Vector4,
		preferred: Vector2,
		avoid: Array[Rect2],
		bottom_gap: float = 98.0,
		fine: Array[Rect2] = [],
		top_gap: float = 78.0
) -> Vector2:
	var top := Vector2(safe.x + REACH, safe.y + REACH + top_gap)
	var bottom: Vector2 = view - Vector2(safe.z + REACH, safe.w + REACH + bottom_gap)
	if top.x >= bottom.x or top.y >= bottom.y:
		return Vector2.INF
	var point: Vector2 = preferred.clamp(top, bottom)
	var rows := PackedFloat32Array([point.y])
	var limits: Array[Rect2] = []
	var blocked: bool = false
	for box: Rect2 in avoid:
		var bounds: Rect2 = box.grow(REACH)
		limits.append(bounds)
		if bounds.has_point(point):
			blocked = true
		rows.append(bounds.position.y)
		rows.append(bounds.end.y)
	# Precise exclusions are already expanded by the ink bounds.
	for bounds: Rect2 in fine:
		limits.append(bounds)
		if bounds.has_point(point):
			blocked = true
		rows.append(bounds.position.y)
		rows.append(bounds.end.y)
	if not blocked:
		return point
	limits.append(Rect2(bottom.x, top.y - 1.0, 0.0, bottom.y - top.y + 2.0))
	limits.sort_custom(_by_x)
	var best: Vector2 = Vector2.INF
	var score: float = INF
	for y: float in rows:
		if y < top.y or y > bottom.y or (y - preferred.y) * (y - preferred.y) >= score:
			continue
		var left: float = top.x
		for box: Rect2 in limits:
			if y <= box.position.y or y >= box.end.y:
				continue
			if left <= box.position.x:
				var p := Vector2(clampf(point.x, left, box.position.x), y)
				var d: float = p.distance_squared_to(preferred)
				if d < score:
					score = d
					best = p
			left = maxf(left, box.end.x)
			if left >= bottom.x:
				break
	return best


static func anchor(
		hud: Control,
		state: Dictionary,
		requested: Vector2,
		kind: StringName
) -> Vector2:
	var occupied: Array[Rect2] = keep_clear(hud)
	var direct: Vector2 = _direct(hud, state, requested, kind, occupied)
	var motion: RefCounted = hud._field_ticket
	if not direct.is_finite() or kind != &"track" or state.point == Vector2.ZERO or not hud.is_touch_mode():
		motion.reset()
		return direct
	return motion.follow(hud, direct, occupied)


## Ordinary destination without any transient motion. Also used to verify
## that the route settles on exactly the original mark after an interruption.
static func direct_anchor(
		hud: Control,
		state: Dictionary,
		requested: Vector2,
		kind: StringName
) -> Vector2:
	return _direct(hud, state, requested, kind, keep_clear(hud))


static func _direct(
		hud: Control,
		state: Dictionary,
		requested: Vector2,
		kind: StringName,
		occupied: Array[Rect2]
) -> Vector2:
	var mid: Vector2 = hud.size * 0.5
	var goal: Vector2 = state.point
	if state.on_screen:
		occupied.append(Rect2(goal - Vector2.ONE * 13.0, Vector2.ONE * 26.0))
	# At the right edge, a projected goal can still be in front even after
	# the touch controls take over its space. Guide the ticket underneath
	# the sight before handing it to the edge arrow, in either direction.
	if kind == &"track" and hud.is_touch_mode() and goal.x > mid.x + 48.0:
		var aisle: Vector2 = _pass_sight(hud, goal, occupied)
		if aisle.is_finite():
			return aisle
	if state.on_screen:
		var lift: float = 87.0
		if kind == &"threat":
			lift = clampf(860.0 / maxf(1.0, state.distance), 98.0, 176.0)
		requested = goal - Vector2(0.0, lift)
		# Keep the ticket above the reticle through a horizontal pan.
		# Picking the nearest open side alone would flip across the sights.
		var y: float = mid.y - GUARD - REACH
		var weight: float = smoothstep(GUARD + REACH, (GUARD + REACH) * 1.8, absf(mid.x - goal.x))
		requested.y = lerpf(minf(requested.y, y), requested.y, weight)
		# Leave the sights and the right thumb clear as a keeper arrives.
		# The lane is the same before the first shot and after a defeat.
		# Bias only a forward track ticket, never an enemy or control.
		if kind == &"track" and hud.is_touch_mode():
			var span: float = absf(mid.x - goal.x)
			var focus: float = 1.0 - smoothstep(0.4 * mid.x, 0.72 * mid.x, span)
			focus *= 1.0 - smoothstep(0.56 * mid.y, mid.y, goal.y - mid.y)
			var lane: Vector2 = mid.lerp(goal, 0.25) - Vector2(168.0, lift)
			requested = requested.lerp(lane, focus)
		# Leave the winged clock above the station entrance unobstructed.
		if kind == &"gate":
			var close: float = 1.0 - smoothstep(7.0, 14.0, state.distance)
			requested.x -= 190.0 * close
			requested.y = lerpf(requested.y, goal.y - 32.0, close)
	elif state.dir.y > 0.95 and absf(state.dir.x) < 0.05:
		# A directly rear waypoint stays on the centre line through camera bob.
		requested = Vector2(mid.x, mid.y + REAR_DROP)
	elif (
			state.dir.x > 0.0 and hud.is_touch_mode()
			and hud._field_actions.position.x < mid.x + SIDE_ROOM
	):
		# On a narrow layout the buttons split the right margin. A level
		# destination should keep its gap as it passes beside the camera.
		var side: float = maxf(0.0, state.dir.x - 0.05) * GUARD
		if state.dir.x >= -state.dir.y:
			var drop: float = lerpf(GUARD + REACH, REAR_DROP, smoothstep(0.0, 1.0, state.dir.y))
			var lower: Vector2 = place(hud.size, hud._field_safe, mid + Vector2(side, drop), occupied)
			if lower.is_finite() and lower.x > mid.x:
				return lower
		# Keep steep upward bearings above the sight. This gap also takes
		# the return ticket if a prompt closes the lower one.
		var up: float = smoothstep(0.0, 1.0, -state.dir.y - state.dir.x)
		requested = Vector2(mid.x + side, lerpf(mid.y - GUARD - REACH, requested.y, up))
	elif state.dir.x > 0.35:
		# The old touch-side clamp can land to the left of the reticle.
		requested.x = maxf(requested.x, mid.x + 210.0)
	var gallery_turn: bool = (
			kind == &"track" and hud.objective.step_id == &"d54_m1_gallery"
			and not state.on_screen and state.dir.x < -0.35
	)
	var top_gap: float = 78.0
	if gallery_turn and hud.is_touch_mode():
		var ledge: Vector2 = _gallery_ledge(hud, requested, occupied)
		if ledge.y < requested.y:
			requested = ledge
			top_gap = 0.0
	var settled: Vector2 = place(hud.size, hud._field_safe, requested, occupied, 98.0, [], top_gap)
	# A two-line streak can close the upper lane above the controls.
	# Prefer a gap on the correct side instead of pointing through the sight.
	if (
			not state.on_screen and settled.is_finite() and absf(state.dir.x) > 0.5
			and (settled.x - mid.x) * state.dir.x <= 0.0
	):
		var half: Vector4 = hud._field_safe
		if state.dir.x > 0.0:
			half.x = maxf(half.x, mid.x - REACH + 1.0)
		else:
			half.z = maxf(half.z, mid.x - REACH + 1.0)
		var alternate: Vector2 = place(hud.size, half, requested, occupied)
		if alternate.is_finite():
			settled = alternate
	if gallery_turn and settled.x < mid.x:
		return hud._field_ticket.pass_hall(hud, settled, occupied)
	if kind != &"track" or not hud.is_touch_mode() or not state.on_screen:
		return settled
	# Releasing a floating thumb restores the resting dial. When the
	# visor closes the passage above it, prefer its reachable side over
	# marginally nearer space inside the far corner of the screen.
	var pad: Control = hud._field_pad
	var bank: float = hud._field_stick.end.x - 38.0 + REACH
	if pad == null or pad._stick_index >= 0 or requested.x < bank or settled.x >= bank:
		return settled
	var guard: Control = hud.get_node_or_null(^"../V2Hud/KeeperBar")
	if guard == null or not guard.is_visible_in_tree():
		return settled
	var edge: Vector2 = requested + Vector2.DOWN * (REACH * 0.55)
	var side: Vector2 = place(hud.size, hud._field_safe, edge, occupied)
	if side.x >= bank and side.distance_to(requested) < settled.distance_to(requested) + REACH:
		return side
	return settled


## The keeper's visor can close the narrow gap above the resting stick
## against the hull. Climb before that gap vanishes, even for a rear
## bearing where there is no projected goal to track between frames.
static func _gallery_ledge(hud: Control, wanted: Vector2, occupied: Array[Rect2]) -> Vector2:
	var pad: Control = hud._field_pad
	var hull: Control = hud.get_node_or_null(^"../V2Hud/FlightInstruments/Hull")
	if pad == null or pad._stick_index >= 0 or hull == null or not hull.is_visible_in_tree():
		return wanted
	# Match keep_clear's panel margin and resting stick inset.
	var rail: float = hull.get_global_rect().grow(5.0).grow(REACH).end.x
	var deck: float = hud._field_stick.position.y + 38.0 - REACH
	if wanted.x >= rail or wanted.y > deck:
		return wanted
	var ledge: Vector2 = wanted
	for block: Rect2 in occupied:
		var limits: Rect2 = block.grow(REACH)
		if limits.end.x <= rail or limits.position.x >= rail + REACH or limits.end.y <= deck:
			continue
		var top: float = limits.position.y
		if top < hud._field_safe.y + REACH or top >= wanted.y:
			continue
		var open: float = smoothstep(0.0, REACH, limits.position.x - rail)
		ledge = Vector2(rail, minf(ledge.y, lerpf(top, wanted.y, open)))
	return ledge


static func _front_box(eye: Camera3D, item: MeshInstance3D) -> Rect2:
	var bounds: AABB = item.get_aabb()
	var box := Rect2()
	for i in 8:
		var corner: Vector3 = item.to_global(bounds.get_endpoint(i))
		if eye.is_position_behind(corner):
			return Rect2()
		var p: Vector2 = eye.unproject_position(corner)
		box = Rect2(p, Vector2.ZERO) if i == 0 else box.expand(p)
	return box


## Only the first turn sends the edge ticket across the illuminated wall
## sign. Follow its projected lintel while the player can see the front.
## Leave the real bearing and distance alone, even on a mirrored layout.
func pass_hall(hud: Control, at: Vector2, occupied: Array[Rect2]) -> Vector2:
	var station: Node3D = hud.objective.level
	if not is_instance_valid(station):
		return at
	if _station_id != station.get_instance_id():
		_station_id = station.get_instance_id()
		var west: Node = station.get_node_or_null(^"Gallery/Hall/West")
		_hall_id = west.get_parent().get_instance_id() if west != null else 0
		_chevrons_id = west.get_instance_id() if west != null else 0
	if not is_instance_id_valid(_hall_id) or not is_instance_id_valid(_chevrons_id):
		return at
	var frame := instance_from_id(_hall_id) as MeshInstance3D
	var chevrons := instance_from_id(_chevrons_id) as MeshInstance3D
	var eye: Camera3D = hud.get_viewport().get_camera_3d()
	if frame == null or chevrons == null or eye == null or not chevrons.is_visible_in_tree():
		return at
	if frame.to_local(eye.global_position).z < 1.0:
		return at
	var box: Rect2 = _front_box(eye, frame)
	if not box.has_area():
		return at
	box = box.grow(6.0)
	var gap: float = maxf(box.position.x - at.x, at.x - box.end.x)
	var taper: float = 3.5 * REACH
	if gap >= taper or box.size.y > hud.size.y * 0.6:
		return at
	if at.y < box.position.y - REACH or at.y > box.end.y + REACH:
		return at
	var safe: Vector4 = hud._field_safe
	var lift: float = 1.0 - smoothstep(REACH, taper, gap)
	# Compare elevations at the left edge. A side pan changes the apparent
	# height of the sign, but must never swap the upper and lower lanes.
	var ray: Vector3 = eye.project_ray_normal(Vector2(safe.x + REACH, hud.size.y * 0.5))
	ray.y = 0.0
	var origin: Vector3 = eye.global_position
	origin.y = frame.global_position.y
	var sight: Vector3 = origin + ray.normalized() * origin.distance_to(frame.global_position)
	var goal: Vector2
	if eye.unproject_position(sight).y < safe.y + 2.5 * REACH:
		# Looking down lifts the arrows into the top lane. Let the stick
		# limit any extra drop below the trim.
		var below := Vector2(at.x, lerpf(at.y, box.end.y + REACH, lift))
		goal = place(hud.size, safe, below, occupied)
	else:
		# The projected trim has empty corners around the diamond.
		# Reserve a continuous lane above it while the player pans.
		var lintel: float = maxf(safe.y + 2.0 * REACH, box.position.y)
		var above := Vector2(at.x, lerpf(at.y, lintel - REACH, lift))
		goal = place(hud.size, safe, above, occupied, 98.0, [], 0.0)
	# The thumb, caption and charge always take priority over scenery.
	if not goal.is_finite() or goal.x >= hud.size.x * 0.5:
		return at
	if (
			_frame + 1 != Engine.get_process_frames() or _viewport != hud.size
			or not _last.is_finite() or _last.distance_to(goal) <= REACH
	):
		return goal
	# Only a change of ledge needs the projected chevrons. Clear the
	# painted tip on the left and the shorter number plate on the right.
	var ink: Rect2 = _front_box(eye, chevrons).grow_individual(43.0, 43.0, REACH + 3.0, 54.0)
	var side: float = goal.x
	if (
			minf(goal.y, _last.y) < ink.end.y and maxf(goal.y, _last.y) > ink.position.y
			and minf(goal.x, _last.x) < ink.end.x and maxf(goal.x, _last.x) > ink.position.x
	):
		side = ink.end.x
		if _last.x < ink.get_center().x and ink.position.x >= safe.x + REACH:
			side = ink.position.x
	# Spend the step sideways first. A diagonal shortcut clips the corner.
	var step := Vector2(move_toward(_last.x, side, REACH - 2.0), _last.y)
	var room: float = maxf(0.0, REACH - 2.0 - absf(step.x - _last.x))
	step.y = move_toward(_last.y, goal.y, room)
	var next: Vector2 = place(hud.size, safe, step, occupied, 98.0, [], 0.0)
	if next.is_finite() and next.x < hud.size.x * 0.5 and next.distance_to(_last) > 1.0:
		return next
	return goal


## Move only while an actual charge owns the sightline, then ease back to
## ordinary tracking. Reproject each step into free space, never interpolate
## through a control. Both HUD layers can sample in the same display frame.
func follow(hud: Control, direct: Vector2, occupied: Array[Rect2]) -> Vector2:
	var tick: int = Engine.get_process_frames()
	var target_id: int = hud.objective.target.get_instance_id()
	if target_id != _subject or hud.size != _viewport or tick > _frame + 1:
		reset()
		_subject = target_id
		_viewport = hud.size
	if _frame == tick and _last.is_finite() and (_approach or _settle > 0.0):
		return _last
	_frame = tick
	var gauge: Control = hud.get_node_or_null(^"../V2Hud/KeeperBar")
	var cue: Node3D = gauge.live_charge() if gauge != null else null
	var active: bool = is_instance_valid(cue)
	var pad: Control = hud._field_pad
	var held: bool = pad != null and pad._stick_index >= 0
	if held and not active and not _under_thumb and _last.is_finite():
		# A floating stick can begin at the same height as the tag.
		# Clear the thumb's path before it reaches full extension.
		var inset: Vector2 = (_last - pad._stick_origin) / pad.stick_radius
		_under_thumb = inset.x > 0.0 and inset.x < 2.4 and absf(inset.y) < .86
	elif not held or active:
		_under_thumb = false
	if not active and not _under_thumb and not _approach and _settle <= 0.0:
		_last = direct
		return direct
	var fine: Array[Rect2] = []
	var mid: Vector2 = hud.size * 0.5
	if active:
		var lens: Camera3D = hud.get_viewport().get_camera_3d()
		var entry: float = _outline(cue, lens, fine) - mid.y
		if not _approach:
			# A strip entering the bottom of the crosshair can pinch
			# the passage against the thumb. Decide once, not on each bob.
			_low = entry > 28.0 and entry < GUARD + 30.0
			_upper = entry > GUARD + REACH + 18.0
			_approach = true
	else:
		_approach = false
		_low = false
		_upper = false
	var aim: Vector2 = mid + Vector2(-160.0, 194.0) if _low else direct
	if _upper:
		aim = mid - Vector2(340.0, 185.0)
	if _under_thumb:
		aim.y = maxf(aim.y, pad._stick_origin.y + REACH + pad.stick_radius * Dials.STICK_CAP + 8.0)
	var dt: float = minf(hud.get_process_delta_time() / maxf(.001, Engine.time_scale), .05)
	var step: float = (1080.0 if active else 1200.0) * dt
	var want: Vector2 = _last.move_toward(aim, step) if _last.is_finite() else direct
	var header: float = REACH if _upper else 78.0
	var next: Vector2 = place(hud.size, hud._field_safe, want, occupied, REACH, fine, header)
	if not next.is_finite():
		next = direct
	elif _last.is_finite() and next.distance_to(_last) > step * 2.0:
		# A returning visor can sweep across the old anchor. When that
		# happens slide along its closest side instead of crossing a corner.
		var skim: Vector2 = place(hud.size, hud._field_safe, _last, occupied, REACH, fine, header)
		var travel: float = _last.distance_to(skim)
		if travel > 0.1 and travel < _last.distance_to(next):
			next = skim
	# A helmet can still swing back over the goal just after a stun.
	if active or _under_thumb:
		_settle = .70
	elif _settle > dt or next.is_equal_approx(direct):
		_settle = maxf(0.0, _settle - dt)
	_last = next
	return next


## Project both bright rails and the stripe of chevrons. They only need
## clearance for the solid ink of the distance plate and the diamond.
func _outline(cue: Node3D, lens: Camera3D, fine: Array[Rect2]) -> float:
	if lens == null or not cue.is_visible_in_tree():
		return INF
	var state: Dictionary = cue.warning_state()
	if state.shape != &"line":
		return INF
	var extent: Vector2 = state["size"]
	var visible := Rect2(Vector2.ZERO, _viewport).grow(44.0)
	var entry: float = INF
	var steps: int = 12
	for i in range(steps):
		var centre: Vector3 = cue.global_position - cue.global_basis.z * (extent.y * (i + 0.5) / steps)
		for rail: float in [-0.47, 0.0, 0.47]:
			var tip: Vector3 = centre + cue.global_basis.x * (rail * extent.x)
			if lens.is_position_behind(tip):
				continue
			var at: Vector2 = lens.unproject_position(tip)
			if not is_finite(entry):
				entry = at.y
			if visible.has_point(at):
				# Keep the transparent corners free. The plate, main diamond
				# and tapered tip each retain a two-unit margin.
				fine.append(Rect2(at - Vector2(33, 38), Vector2(66, 36)))
				fine.append(Rect2(at - Vector2(29, 3), Vector2(58, 30)))
				fine.append(Rect2(at + Vector2(-19, 23), Vector2(38, 21)))
	return entry


static func _pass_sight(hud: Control, goal: Vector2, occupied: Array[Rect2]) -> Vector2:
	var mid: Vector2 = hud.size * 0.5
	var d: Vector2 = goal - mid
	var deviation: float = absf(d.y)
	if deviation >= mid.y or d.x > 364.0 or hud._field_actions.position.x > mid.x + 295.0:
		return Vector2.INF
	var axial: float = Bearing.radius_for(hud.size, PI * 0.5, hud._bearing_clearance)
	var rail: float = minf(axial + 20.0 + REACH, mid.y - hud._field_safe.w - 2.0 * REACH)
	var approach: Vector2 = mid.lerp(goal, 0.25) - Vector2(168.0, 87.0)
	var climb: float = smoothstep(0.56 * mid.y, mid.y, deviation)
	var destination := Vector2(goal.x, minf(goal.y - 87.0, mid.y - GUARD - REACH))
	approach = approach.lerp(destination, climb)
	var left: Vector2 = mid + Vector2(-GUARD - REACH, rail)
	var right: Vector2 = mid + Vector2(clampf(hud._field_actions.position.x - mid.x, GUARD, 116.0), rail)
	var lane: Vector2 = approach.lerp(left, smoothstep(48.0, 161.0, d.x))
	lane = lane.lerp(right, smoothstep(161.0, 271.0, d.x))
	var bearing: Vector2 = d.normalized()
	var drop: float = lerpf(GUARD + REACH, REAR_DROP, smoothstep(0.0, 1.0, bearing.y))
	# Leave the crossing on its right bank before returning to the
	# ordinary bottom inset. This also holds when a drag is reversed.
	var settle := Vector2(right.x, mid.y + drop)
	var release: float = smoothstep(271.0, 364.0, d.x)
	lane = lane.lerp(settle, release)
	return place(hud.size, hud._field_safe, lane, occupied, lerpf(REACH, 98.0, release))


## The player has arrived while the valve is actually turning. Keep the
## bearing if they turn to face the room. Restore the full ticket on the
## first draw out of range, even before the next machine tick.
static func compact_wheel(hud: Control) -> bool:
	var objective: Node = hud.objective
	if not hud.is_touch_mode() or objective == null or objective.step_id != &"d54_m2_valve":
		return false
	var valve: Node3D = objective.target
	return (
		is_instance_valid(valve) and valve.started and not valve.opened and not valve.paused
		and objective.progress > 0.0 and objective.progress < 1.0
		and is_equal_approx(valve.progress, objective.progress)
		and hud.player.alive and not hud.player.locked and valve.in_hold_range(hud.player)
		and hud.get_node(^"../V2Hud").shows_objective_progress(objective)
	)


static func compact_offer(hud: Control) -> bool:
	return (
		hud.field_execute_folded() and hud.objective != null and hud.objective.progress < 0.0
		and hud.get_node(^"../V2Hud").shows_objective(hud.objective)
	)


## Keep the projection at eye height. When this is an enemy, print the
## actual reach between the two actors, including any change of floor.
static func ticket_metres(hud: Control, state: Dictionary, kind: StringName) -> int:
	if kind == &"threat":
		var body: Node3D = hud.objective.target
		return roundi(hud.player.global_position.distance_to(body.global_position))
	return roundi(state.distance)


static func paint(
		hud: Control,
		layer: Control,
		state: Dictionary,
		requested: Vector2
) -> Vector2:
	var kind: StringName = symbol(hud.objective.target, hud.objective.step_id)
	var at: Vector2 = anchor(hud, state, requested, kind)
	if not at.is_finite():
		return at
	var direction: Vector2 = at.direction_to(state.point) if state.on_screen else state.dir
	var progress: float = hud.objective.progress
	var pulse: float = 0.0
	if progress < 0.0:
		pulse = clampf(hud.objective_pulse_left() / 0.44, 0.0, 1.0) * hud._motion_scale
	var accent: Color = THREAT if kind == &"threat" else SIGNAL
	var seal := Rect2()
	if kind == &"threat":
		var keeper: Control = hud.get_node_or_null(^"../V2Hud/KeeperBar")
		if keeper != null:
			seal = keeper.ticket_seal(hud.objective.target)
	var compact: bool = (kind == &"wheel" and compact_wheel(hud)) or compact_offer(hud)
	_pointer(layer, at, direction, accent, state, compact)
	if compact:
		layer.draw_circle(at, 18.0, INK, true, -1.0, true)
		_glyph(layer, at, kind, accent, seal)
	else:
		_ticket(layer, at, kind, accent, ticket_metres(hud, state, kind), progress, pulse, seal)
	return at


## A pin locates a visible machine. A chevron means the player must turn.
## For a nearly axial rear bearing use a U-turn instead of a second down pin.
static func _pointer(
		layer: Control,
		at: Vector2,
		direction: Vector2,
		accent: Color,
		state: Dictionary,
		compact: bool = false
) -> void:
	if not state.on_screen and state.point == Vector2.ZERO and direction.y > 0.76:
		if compact:
			at.y -= 20.0
		var sign_x: float = -1.0 if direction.x < -0.05 else 1.0
		var loop := PackedVector2Array([at + Vector2(-12.0 * sign_x, 58.0)])
		for i: int in 13:
			var p: Vector2 = Vector2.from_angle(PI + PI * i / 12.0)
			loop.append(at + Vector2(12.0 * sign_x * p.x, 53.0 + p.y * 9.0))
		var arrow: Vector2 = at + Vector2(sign_x * 12.0, 59.0)
		loop.append(arrow)
		var point := PackedVector2Array([arrow + Vector2(-7, -6), arrow, arrow + Vector2(7, -6)])
		for c: Color in [INK, accent]:
			var width: float = 8.0 if c == INK else 4.5
			layer.draw_polyline(loop, c, width, true)
			layer.draw_polyline(point, c, width, true)
		return
	var axis: Vector2 = direction.orthogonal()
	var reach: float = 38.0 / maxf(absf(direction.x), absf(direction.y))
	var tip: Vector2 = at + direction * (36.0 if compact else minf(reach + 19.0, REACH - 2.0))
	var base: Vector2 = tip - direction * (14.0 if state.on_screen else 10.0)
	var pointer := PackedVector2Array([base - axis * 10.0, tip, base + axis * 10.0])
	if state.on_screen:
		layer.draw_colored_polygon(pointer, accent)
		pointer.append(pointer[0])
		layer.draw_polyline(pointer, INK, 2.4, true)
	else:
		layer.draw_polyline(pointer, INK, 9.0, true)
		layer.draw_polyline(pointer, accent, 5.0, true)


static func _ticket(
		layer: Control,
		at: Vector2,
		kind: StringName,
		accent: Color,
		metres: int,
		progress: float,
		pulse: float,
		seal: Rect2
) -> void:
	var head: Vector2 = at - Vector2(0.0, 15.0)
	# The distance strip has opposing notches and a single brass rule.
	var plate := PackedVector2Array(
			[
				at + Vector2(-32, 3),
				at + Vector2(32, 3),
				at + Vector2(38, 9),
				at + Vector2(38, 31),
				at + Vector2(32, 37),
				at + Vector2(-32, 37),
				at + Vector2(-38, 31),
				at + Vector2(-38, 9),
			]
	)
	layer.draw_colored_polygon(plate, INK)
	plate.append(plate[0])
	layer.draw_polyline(plate, RIM, 2.0, true)
	var diamond := PackedVector2Array(
			[
				head - Vector2(28, 0),
				head - Vector2(0, 28),
				head + Vector2(28, 0),
				head + Vector2(11, 17),
				head + Vector2(-11, 17),
			]
	)
	layer.draw_colored_polygon(diamond, INK)
	diamond.append(diamond[0])
	layer.draw_polyline(diamond, INK, 8.0, true)
	if pulse > 0.0:
		layer.draw_polyline(diamond, Color(accent, pulse * 0.34), 16.0 - pulse * 5.0, true)
	layer.draw_polyline(diamond, accent.lerp(IVORY, pulse), 3.0 + pulse, true)
	_glyph(layer, head, kind, accent, seal)
	var font: Font = preload("res://game/greyline/dials/Engraved.tres")
	var caption: String = "%d m" % metres
	var w: float = font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, LETTERS).x
	layer.draw_string(
			font,
			at + Vector2(-w * 0.5, 29.0),
			caption,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			LETTERS,
			IVORY
	)
	var fill: Vector2 = at + Vector2(-29.0, 37.0)
	if progress >= 0.0:
		layer.draw_line(fill, fill + Vector2(58, 0), INK, 6.0)
		layer.draw_line(fill, fill + Vector2(58 * progress, 0), accent, 4.0)
	else:
		layer.draw_line(fill, fill + Vector2(58, 0), SIGNAL, 2.0)


## The power switch echoes the relay. The wheel keeps four spokes and the
## track tapers towards its vanishing point, even without colour or sound.
static func _glyph(
		layer: Control, o: Vector2, kind: StringName, tint: Color, seal: Rect2
) -> void:
	match kind:
		&"threat":
			if seal.has_area():
				layer.draw_texture_rect_region(
						SEALS, Rect2(o - Vector2(13, 13), Vector2(26, 26)), seal,
						Color(1.46, 1.36, 1.17)
				)
			else:
				Dials.stamp(layer, Dials.Glyph.TRIGGER, o, 30.0, tint)
		&"lever":
			layer.draw_line(o + Vector2(-11, 10), o + Vector2(11, 10), tint, 5.0)
			layer.draw_line(o + Vector2(-4, 9), o + Vector2(5, -7), IVORY, 4.0, true)
			layer.draw_circle(o + Vector2(5, -7), 5.8, tint, true, -1.0, true)
		&"relay":
			layer.draw_arc(o, 11.0, -0.95, TAU - 2.19, 20, tint, 4.0, true)
			layer.draw_line(o - Vector2(0, 13), o + Vector2(0, 1), IVORY, 4.0)
		&"wheel":
			layer.draw_arc(o, 12.0, 0.0, TAU, 20, tint, 3.5, true)
			for i: int in 4:
				var d: Vector2 = Vector2.UP.rotated(PI * 0.25 + TAU * i / 4.0)
				layer.draw_line(o, o + d * 12.0, IVORY, 3.0, true)
			layer.draw_circle(o, 4.0, IVORY)
		&"bell":
			layer.draw_circle(o + Vector2(0, 10), 3.4, IVORY)
			layer.draw_circle(o - Vector2(0, 3), 8.3, tint, true, -1.0, true)
			layer.draw_colored_polygon(
					PackedVector2Array(
							[
								o + Vector2(-8, -3),
								o + Vector2(8, -3),
								o + Vector2(12, 6),
								o + Vector2(-12, 6),
							]
					),
					tint
			)
		&"hold":
			layer.draw_colored_polygon(
					PackedVector2Array(
							[
								o + Vector2(0, -12),
								o + Vector2(10, -7),
								o + Vector2(9, 3),
								o + Vector2(0, 12),
								o + Vector2(-9, 3),
								o + Vector2(-10, -7),
							]
					),
					tint
			)
			layer.draw_line(o - Vector2(0, 7), o + Vector2(0, 5), INK, 3.5)
		&"span":
			layer.draw_line(o + Vector2(-14, 3), o + Vector2(14, 3), tint, 3.5)
			for d: float in [-1.0, 1.0]:
				layer.draw_line(o + Vector2(8 * d, -8), o + Vector2(8 * d, 10), IVORY, 3.5)
				layer.draw_line(o + Vector2(8 * d, -7), o + Vector2(0, 3), tint, 3.0, true)
		&"gate":
			layer.draw_arc(o, 9.5, PI, TAU, 14, tint, 3.8, true)
			for d: float in [-1.0, 1.0]:
				layer.draw_line(o + Vector2(9.5 * d, -1), o + Vector2(9.5 * d, 10), tint, 3.8)
			layer.draw_line(o + Vector2(-13, 9), o + Vector2(13, 9), IVORY, 3.0)
			layer.draw_line(o + Vector2(0, -8), o + Vector2(0, 9), IVORY, 3.0)
		_:
			for d: float in [-1.0, 1.0]:
				layer.draw_line(o + Vector2(4 * d, -12), o + Vector2(11 * d, 10), tint, 3.7, true)
			for y: float in [-7.0, 0.0, 7.0]:
				var width: float = 10.8 + y * 0.3
				layer.draw_line(o + Vector2(-width, y), o + Vector2(width, y), IVORY, 3.0)
