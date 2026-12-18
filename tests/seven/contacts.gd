extends "res://tests/induction/field_hands_dusk.gd"

## The inherited test also covers draw, held trigger, quick return and
## finishers. Replace its pair of enemies with a single six-way sweep.
const Surface = preload("res://game/induction/impact_surface.gd")

var _reports: Array[Dictionary] = []
var _bursts: int
var _sweeps: int
var _first_contact_ms: int
var _sample_ms: int
var _powers: Array[float] = []
var _metal: Array[Vector3] = []
var _contact_ticks: Array[int] = []
var _victims: Dictionary = {}
var _plate: Array[Dictionary] = []
var _heavy: Node3D
var _optical_peak: float
var _pressure: bool
var _windows: int


func _sweep() -> void:
	var original: float = game.settings.camera_strength
	var quiet: bool = OS.get_cmdline_user_args().has("quiet")
	if quiet:
		game.settings.camera_strength = 0.0
		game.settings.changed.emit(&"camera_strength")
	await _armour()
	player.weapons.select_weapon_id(&"chainsword")
	await u.frames(35)
	var targets: Array[Node3D] = []
	for i in 6:
		var angle: float = deg_to_rad(-44.0 + float(i) * 17.6)
		var at: Vector3 = (
				player.global_position
				+ Vector3(sin(angle), 0.0, -cos(angle)) * (1.88 + 0.09 * i)
		)
		var target: Node3D = mission._spawn_enemy(at, &"xeno", &"test", false)
		target.set_physics_process(false)
		targets.append(target)
	_face(player.global_position + Vector3(0, 1, -1.9))
	await u.frames(6)
	game.feedback.reset()
	var pulse: RefCounted = game.player.camera.field_pulse
	pulse.clear()
	var initial: int = pulse.bursts
	_begin("sweep_six")
	var events: Node = root.get_node("CombatEvents")
	events.hit_landed.connect(_report)
	events.melee_swung.connect(_new_swing)
	_rig.skeleton_updated.connect(_collect)
	intent.fire_pressed = true
	await u.frames(60)
	events.hit_landed.disconnect(_report)
	events.melee_swung.disconnect(_new_swing)
	_rig.skeleton_updated.disconnect(_collect)
	var delta: int = pulse.bursts - initial
	u.check(delta == 1, "one camera pulse for a six-way sweep")
	u.check(_contacts == 6 and _finishes == 0, "six confirmed contacts on one sweep")
	u.check(_victims.size() == 6 and _reports.size() == 6, "one outcome per distinct victim")
	u.check(_bursts == 1 and _sweeps == 1, "one swing and one feedback burst")
	u.check(_peak > 0.5 and _peak < 1.0, "sweep capped below the execution contact")
	u.check(_motion.motion_state().contact == 0.0, "sweep response has ended")
	u.check(_windows == 1, "only one wrist check on the first contact")
	u.check(_optical_peak <= 0.601, "combined field camera cap")
	if quiet:
		u.check(_optical_peak < 0.0001, "camera strength zero preserves only hand motion")
		game.settings.camera_strength = original
		game.settings.changed.emit(&"camera_strength")
	var report: Dictionary = {
		"hits": _contacts,
		"peak": _peak,
		"bursts": _bursts,
		"camera": delta,
		"angle_degrees": _optical_peak,
		"resistance_windows": _windows,
		"swings": _sweeps,
		"events": _reports,
		"powers": _powers,
		"first_pose_wall_ms": _sample_ms - _first_contact_ms,
	}
	u.data[_label] = report
	print("SIX_CONTACTS ", JSON.stringify(report))
	for target: Node3D in targets:
		if is_instance_valid(target):
			target.queue_free()
	await u.frames(8)


func _armour() -> void:
	_begin("armour")
	var mark: Vector3 = player.global_position + Vector3.FORWARD * 3.5
	_heavy = mission._spawn_enemy(mark, &"elite", &"test", false)
	_heavy.set_physics_process(false)
	_heavy.look_at(player.global_position)
	await u.frames(16)
	# Let the skeleton seat the visor and chest before aiming. The generic
	# aim point can fall inside the moving visor on a standing elite.
	var chest: Area3D = _heavy.get_node(^"TorsoHitbox")
	var visor: Area3D = _heavy.get_node(^"HeadHitbox")
	_face(chest.global_position)
	var events: Node = root.get_node("CombatEvents")
	var layers: Node = level.get_node("FieldSound/Handwork")
	events.hit_landed.connect(_record_plate)
	layers.accent.connect(_heard_plate)
	u.check(player.weapons.current.id == &"bolter", "normal report against an elite")
	intent.fire_pressed = true
	intent.fire = true
	await u.frames(14)
	intent.clear()
	await u.frames(12)
	var body_hits: int = _plate.size()
	var rings: int = _metal.size()
	u.check(body_hits >= 2, "held fire reaches the moving chest twice")
	for hit: Dictionary in _plate:
		u.check(hit.region == &"torso" and hit.material == &"metal", "resolved chest plate")
	_face(visor.global_position)
	intent.fire_pressed = true
	intent.fire = true
	await u.frames(2)
	intent.clear()
	await u.frames(12)
	events.hit_landed.disconnect(_record_plate)
	layers.accent.disconnect(_heard_plate)
	u.check(
			_plate.size() == body_hits + 1 and _plate[-1].region == &"head"
			and _plate[-1].material == &"flesh",
			"the exposed visor takes one real weak-point hit"
	)
	u.check(_metal.size() == rings, "the visor does not borrow an armour ring")
	u.check(not _plate.is_empty() and not _metal.is_empty(), "armour rings on actual contact")
	var match_count: int = 0
	for hit: Dictionary in _plate:
		for index in _metal.size():
			if (
					hit.material == &"metal"
					and _metal[index] == hit.at
					and _contact_ticks[index] == hit.tick
			):
				match_count += 1
				break
	u.check(match_count > 0, "ring originates at a resolved metal hit")
	var probe: RefCounted = load("res://game/core/hit_info.gd").new()
	probe.target = _heavy
	for region: StringName in [&"torso", &"backpack", &"arm_l", &"arm_r"]:
		probe.region = region
		u.check(Surface.for_hit(probe) == &"metal", "elite plate " + region)
		probe.is_weakpoint = true
		u.check(Surface.for_hit(probe) == &"flesh", "exposed weak point")
		probe.is_weakpoint = false
	probe.region = &"head"
	u.check(Surface.for_hit(probe) == &"flesh", "uncovered head")
	u.data["armour"] = { "points": _metal, "ticks": _contact_ticks, "hits": _plate }
	_heavy.queue_free()
	await u.frames(12)


func _record_plate(info: RefCounted) -> void:
	if info.target == _heavy and info.attacker == player:
		u.screenshot("armour_%02d_%s" % [_plate.size() + 1, info.region])
		_plate.append(
				{
					"at": info.position,
					"region": info.region,
					"material": Surface.for_hit(info),
					"tick": Engine.get_physics_frames(),
				}
		)


func _heard_plate(kind: StringName, at: Vector3) -> void:
	if kind == &"metal":
		_metal.append(at)
		_contact_ticks.append(Engine.get_physics_frames())


func _new_swing(_id: StringName) -> void:
	_sweeps += 1


func _collect() -> void:
	var resisting: bool = _motion.motion_state().resistance > 0.0
	if resisting and not _pressure:
		_windows += 1
	_pressure = resisting
	_optical_peak = maxf(_optical_peak, rad_to_deg(player.camera.rotation.length()))
	if _motion.motion_state().contact > 0.0:
		if _powers.is_empty():
			_sample_ms = Time.get_ticks_msec()
		_powers.append(_motion.motion_state().contact)


func _report(hit: RefCounted) -> void:
	if not hit.is_melee or hit.attacker != player or hit.damage <= 0.0:
		return
	if _reports.is_empty():
		_first_contact_ms = Time.get_ticks_msec()
	_victims[hit.target.get_instance_id()] = true
	var fx: Node = game.feedback
	_bursts += int(fx.last_hit_feel.burst)
	_reports.append(
			{
				"id": _sweeps,
				"phase": _motion.action,
				"target": hit.target.name,
				"position": hit.position,
				"direction": hit.direction,
				"material": Surface.for_hit(hit),
				"distance": hit.distance,
				"damage": hit.damage,
				"tier": hit.tier,
				"defeated": hit.killed,
				"burst": fx.last_hit_feel.burst,
				"frame": Engine.get_physics_frames(),
			}
	)
