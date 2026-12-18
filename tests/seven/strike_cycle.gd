extends "res://tests/induction/field_phone.gd"
## Exercise receiver capacity with four real creature rigs. This probe calls
## the presentation subscriber directly and never emits a combat result.

const VARIANTS: Array[StringName] = [&"elite", &"bloater", &"spitter", &"xeno"]
const PARTS: Array[StringName] = [
	&"torso",
	&"head",
	&"arm_l",
	&"arm_r",
	&"leg_l",
	&"leg_r",
	&"backpack",
]
const TIERS: Array[StringName] = [&"low", &"medium", &"high"]

var _seats: Node3D
var _hit_class: Script
var _bodies: Array[Node3D] = []
var _skins: Array[MeshInstance3D] = []
var _tests: int
var _returns: int
var _cut: int
var _rollover: int
var _first: int
var _min_nodes: int
var _max_nodes: int
var _worst_orphans: int
var _base_orphans: int


func _run() -> void:
	await _enter_phone()
	_seats = game.get_node("StrikeRack")
	_hit_class = load("res://game/core/hit_info.gd")
	mission.set_physics_process(false)
	mission.set_process(false)
	_face(player.global_position + Vector3(0, 1.1, -6.3))
	var cycles: int = clampi(int(_arg("cycles", "14")), 1, 4000)
	_first = Time.get_ticks_msec()
	for n: int in 10:
		_bodies.append(null)
		_skins.append(null)
		_place(n, n)
	await u.frames(28)
	_min_nodes = get_node_count()
	_max_nodes = _min_nodes
	_base_orphans = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for n: int in cycles:
		await _cycle(n)
		if n % 12 == 11:
			print("STRIKE_ROTATION ", _status(n + 1))
		if not u.failures.is_empty() or FileAccess.file_exists(u.out_dir.path_join("stop")):
			break
	u.check(_tests == cycles * 10, "all planned outcomes arrived")
	u.check(_worst_orphans <= _base_orphans + 2, "no retained receivers")
	u.check(_max_nodes - _min_nodes <= 38, "bounded actor graph")
	u.data["stress"] = _status(cycles)
	print("RECEIVERS ", JSON.stringify(u.data["stress"]))
	game.open_main_menu()
	await u.frames(12)
	u.finish("STRIKE_ROTATION_RESULT")


func _status(cycles: int) -> Dictionary:
	return {
		"cycles": cycles,
		"attempts": _tests,
		"placements": _seats.placements,
		"resets": _returns,
		"interruptions": _cut,
		"replacements": _rollover,
		"node_min": _min_nodes,
		"node_max": _max_nodes,
		"orphans": _worst_orphans,
		"baseline_orphans": _base_orphans,
		"ms": Time.get_ticks_msec() - _first,
	}


func _place(index: int, species: int) -> void:
	var at: Vector3 = (
			player.global_position
			+ Vector3(
					float(index % 5 - 2) * 1.31,
					0.0,
					-4.5 - float(index / 5) * 2.0
			)
	)
	var kind: StringName = VARIANTS[species % 4]
	var body: Node3D = mission._scene_for(kind).instantiate()
	_bodies[index] = body
	mission.enemies.add_child(body)
	body.global_position = at
	body.look_at(player.global_position)
	body.set_physics_process(false)
	_skins[index] = body.get_node("Model/Model/Armature/Skeleton3D/char1")
	u.check(_skins[index] != null, "skinned " + kind)


func _inspect(index: int, region: StringName, melee: bool) -> void:
	var actor: Node3D = _bodies[index]
	var strike: RefCounted = _hit_class.new()
	strike.attacker = player
	strike.target = actor
	strike.region = region
	strike.is_weakpoint = region == &"head"
	strike.is_melee = melee
	strike.damage = 2.0
	strike.position = actor.aim_point()
	strike.direction = player.eye_position().direction_to(strike.position)
	strike.normal = -strike.direction
	var before: int = _seats.placements
	_seats._strike(strike)
	_seats._strike(strike)
	_tests += 1
	u.check(_seats.placements == before + 1, "exactly one response")
	var live: bool
	for seat: Node3D in _seats._pool:
		if seat.event != strike.get_instance_id():
			continue
		live = true
		u.check(seat._bone >= 0, "bound " + region)
		u.check(seat.temper == _skins[index].material_overlay, "overlay " + region)
		u.check(seat._frame.origin.is_equal_approx(strike.position), "same contact " + region)
	u.check(live, "assigned " + region)


func _cycle(n: int) -> void:
	if n % 11 == 0:
		game.graphics.apply(TIERS[int(n / 11) % 3])
	game.settings.flash_strength = float(n % 5) * 0.25
	var order: int = n % _bodies.size()
	for j: int in 10:
		var index: int = (order + j) % _bodies.size()
		_inspect(index, PARTS[(n + j) % PARTS.size()], n % 2 == 0)
		if j < 9 and n % 3 != 0:
			await u.frames(3 + (n + j) % 9)
	if n % 3 == 0:
		u.check(_skins[order].material_overlay == null, "first evicted")
		u.check(_skins[(order + 1) % 10].material_overlay == null, "second evicted")
	var last: int = (order + 9) % 10
	var actor: Node3D = _bodies[last]
	var old: Transform3D = actor.global_transform
	actor.rotate_y(float(n % 7) * 0.51)
	match n % 7:
		0:
			actor._set_state(&"stagger")
			actor.reset_enemy()
			actor.global_transform = old
			actor.set_physics_process(false)
			_returns += 1
		1:
			actor.hide()
			actor.show()
			_returns += 1
		2:
			actor.queue_free()
			await u.frames(3)
			_place(last, last + int(n / 10) + 1)
			_rollover += 1
		3:
			paused = true
			await process_frame
			paused = false
			u.check(not _seats.is_processing(), "suspended")
			_cut += 1
		4:
			_seats._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
			_cut += 1
		5:
			_seats.enabled = false
			_seats.enabled = true
			_cut += 1
		6:
			actor.global_transform = old
			# Let the last mark expire without any explicit cancellation.
			await u.frames(14)
	u.check(_skins[last].material_overlay == null, "no stale primary")
	await u.frames(17 + n % 18)
	for carrier: MeshInstance3D in _skins:
		u.check(carrier.material_overlay == null, "all carriers clear")
	for seat: Node3D in _seats._pool:
		u.check(seat.event == 0 and not seat.visible and seat._actor == null, "released slot")
	u.check(not _seats.is_processing() and not _seats._floor.visible, "idle budget")
	_min_nodes = mini(_min_nodes, get_node_count())
	_max_nodes = maxi(_max_nodes, get_node_count())
	_worst_orphans = maxi(
			_worst_orphans,
			int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	)
