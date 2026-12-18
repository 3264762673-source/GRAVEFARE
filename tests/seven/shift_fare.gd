extends "res://tests/induction/field_phone.gd"
## Exercise the coach as it is framed in Foundry. The bench and the hand
## are on two different planes. Compare them in the final camera projection.

var _seat: MeshInstance3D
var _held: MeshInstance3D
var _fingers: Skeleton3D
var _view: Camera3D
var _starts: Dictionary[StringName, float] = {}
var _worst: float
var _smallest: float = INF
var _widest: float


func _run() -> void:
	await _enter_phone()
	u.check(u.data["chapter"] == 2, "Foundry")
	game.settings.can_save = false
	game.settings.set_value(&"vibration", false)
	mission.set_physics_process(false)
	mission.set_process(false)
	player.invulnerable = true
	for actor: Node in get_nodes_in_group(&"enemy"):
		actor.queue_free()
	await u.frames(8)
	await _quiet_opening()
	mission.staging.emit(true)
	film.play_order(24, player)
	film.set_process(false)
	film._skip_age = film.skip_guard
	_view = film._camera
	_seat = film._station.get_node("Ticket")
	_held = film._rig.get_node("HandAct/Wrist/Fare")
	_fingers = film._rig.get_node("HandAct/Wrist/Fingers")
	var start: float = 0.0
	for part: RefCounted in film._story.sequences[24]:
		_starts[part.id] = start
		start += part.duration
	await _take(&"late", 2.4)
	u.check(not _held.is_visible_in_tree() and not _seat.is_visible_in_tree(), "late arrival")
	await _take(&"here", 2.11)
	u.check(_seat.is_visible_in_tree() and not _held.visible, "the satchel reveals the fare")
	await _catch()
	await _carry()
	await _take(&"home", 1.62)
	var grip: Transform3D = _held.global_transform
	var lens: Transform3D = _view.global_transform
	await _take(&"here", 1.62)
	u.check(_seat.visible and not _held.visible, "seeking back returns the ticket")
	await _take(&"home", 1.62)
	u.check(grip.is_equal_approx(_held.global_transform), "repeatable grip on a reverse seek")
	u.check(lens.is_equal_approx(_view.global_transform), "repeatable camera after a reverse seek")
	film.skip()
	film.set_process(true)
	await u.frames(5)
	u.check(not film.active and player.camera.current, "camera on skip")
	u.check(not _seat.is_visible_in_tree() and not _held.visible, "no receipt after skip")
	u.check(_held.mesh == null and _held.material_override == null, "coach resources released")
	u.data["transfer_pixels"] = _worst
	u.data["pinch"] = [_smallest, _widest]
	game.open_main_menu()
	await u.frames(4)
	u.finish("SHIFT_FARE_RESULT")


func _quiet_opening() -> void:
	# MonsterPrewarm draws a disabled copy of this effect. Its disposal
	# must be silent. A live instance should still signal a splash.
	var fx: Node = get_first_node_in_group(&"v2_defence_fx")
	var scene: PackedScene = load("res://game/v2/enemies/XenoAcid.tscn")
	for disabled: bool in [true, false]:
		var before: int = fx.handled.get(&"acid_splash", 0)
		var copy: Node3D = scene.instantiate()
		if disabled:
			copy.process_mode = Node.PROCESS_MODE_DISABLED
		level.add_child(copy)
		copy.global_position = Vector3(20, -40, 30)
		level.remove_child(copy)
		copy.free()
		var total: int = fx.handled.get(&"acid_splash", 0)
		u.check(total - before == int(not disabled), "only the live copy gives a splash")
	await u.frames(4)


func _take(id: StringName, seconds: float) -> void:
	film.elapsed = _starts[id] + seconds
	film._sample_timeline(film.elapsed, false)
	await process_frame
	await process_frame


func _points(node: MeshInstance3D) -> PackedVector2Array:
	var scale: Vector2 = Vector2(root.size) / root.get_visible_rect().size
	var points: PackedVector2Array = []
	for pin: Vector3 in [Vector3(0.058, 0, 0), Vector3(-0.078, 0.042, 0), Vector3.ZERO]:
		points.append(_view.unproject_position(node.to_global(pin)) * scale)
	return points


func _catch() -> void:
	await _take(&"here", 2.789)
	var rest: PackedVector2Array = _points(_seat)
	u.check(_seat.visible and not _held.visible, "uncut on the seat")
	await _take(&"here", 2.791)
	var moving: PackedVector2Array = _points(_held)
	u.check(not _seat.visible and _held.is_visible_in_tree(), "one copy at pickup")
	u.check(
			_held.mesh == _seat.mesh and _held.material_override == _seat.material_override,
			"brass"
	)
	for i: int in rest.size():
		_worst = maxf(_worst, rest[i].distance_to(moving[i]))
	u.check(_worst < root.size.y * 0.005, "projected seam below half a percent of height")


func _carry() -> void:
	var end: Transform3D
	for id: StringName in [&"here", &"ticket", &"home"]:
		var span: float = 4.1 if id == &"here" else (4.5 if id == &"ticket" else 5.2)
		var start: float = 2.8 if id == &"here" else 0.0
		for tick: int in range(25):
			var seconds: float = lerpf(start, span - 0.00001, float(tick) / 24.0)
			await _take(id, seconds)
			u.check(_held.is_visible_in_tree() and not _seat.visible, "one token " + id)
			var thumb: Vector3 = _fingers.get_bone_global_pose(15) * Vector3(2.0, 0, 0)
			var tip: Vector3 = _fingers.get_bone_global_pose(3) * Vector3(2.0, 0, 0)
			var die: Vector3 = _fingers.to_local(_held.to_global(Vector3(0.058, 0, 0)))
			var gap: float = tip.distance_to(thumb)
			_smallest = minf(_smallest, gap)
			_widest = maxf(_widest, gap)
			u.check(absf(die.distance_to(thumb) - 1.63) < 0.05, "thumb stays on die")
			var plane: Transform3D = (
					_fingers.global_transform.affine_inverse()
					* _held.global_transform
			)
			var pad_gap: float = (thumb - tip).dot(plane.basis.z.normalized())
			u.check(gap <= 3.80 and pad_gap >= 2.50, "pinch " + String(id) + str(tick))
			if tick == 0 and id != &"here":
				u.check(end.is_equal_approx(_held.transform), "grip across the cut " + id)
		end = _held.transform
