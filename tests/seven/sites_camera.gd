extends "res://tests/seven/gate_camera.gd"
## site=1|2|4 selects a chapter. Use variant=all gate=all for the full set.
## The live pilots reached a cinematic execution at pump, reserve and express.
## The other views move along the same walking lines or pair the actors at
## the guard's last position when the pilot finished the fight at range.

const VIEWS := {
	1: {
		"aisle": [Vector3(29.957, 0, 25.57), Vector3(29.92, 0, 27.46)],
		"relay": [Vector3(29.957, 0, 13.424), Vector3(29.93, 0, 15.33)],
	},
	2: {
		"pump": [Vector3(10.06895, 0, 7.404953), Vector3(11.64286, 0, 5.920247)],
		"approach": [Vector3(9.498485, 0, 6.108435), Vector3(11.84634, 0, 5.716599)],
		"gallery": [Vector3(29.24, 5, 12.95), Vector3(30.96007, 5, 14.11181)],
		# A 30 cm sidestep brings the opposite handrail into view.
		"gallery_side": [Vector3(29.07208, 5, 13.1986), Vector3(30.96007, 5, 14.11181)],
	},
	4: {
		"reserve": [Vector3(-0.848938, -5, 9.358728), Vector3(-0.642316, -5, 10.38768)],
		"express": [Vector3(0.932114, -5, 10.32793), Vector3(0.779733, -5, 11.33678)],
		"reserve_step": [Vector3(-1.05, -5, 8.57), Vector3(-0.642316, -5, 10.38768)],
		"reserve_side": [Vector3(-0.55481, -5, 9.299665), Vector3(-0.642316, -5, 10.38768)],
		"express_step": [Vector3(1.04, -5, 9.44), Vector3(0.779733, -5, 11.33678)],
	},
}

# Sample the actual cast surfaces. A bounding box around a whole merged
# arch or pipe network would fill the doorway even at a clear camera angle.
const SURFACES := {
	1: [
		"Sanctum/Hoist",
		"Sanctum/Rails",
		"Belfry/Bridge/Deck",
		"Belfry/Bridge/CurbL",
		"Belfry/Bridge/CurbR",
		"Generated/Navigation/Props/BellFrame/Beam",
	],
	2: [
		"Pipes/Low/Seg_2",
		"Generated/Navigation/Structure/M_v2_iron_crimson/RailCatS",
		"Generated/Navigation/Structure/M_v2_iron_crimson/RailCatN_1",
		"Machines/Valve_high/Trim/Union",
		"PressureHall/Branches",
		"PressureHall/Pump",
		"PressureHall/RoofPump",
		"PressureHall/Gallery",
		"PressureHall/Catwalk",
	],
	4: [
		"ArchiveVault/Ironwork/Landing",
		"ArchiveVault/WellGuides/Rails",
		"Machines/LiftCar/Beam_-1",
		"Machines/LiftCar/Beam_1",
		"Machines/LiftCar/Header",
		"Machines/LiftCar/ArchiveCage/Rails",
	],
}

const EPSILON_M: float = 0.002

var _site: int
var _expected: Vector3


func _run() -> void:
	_site = _arg("site", "4").to_int()
	if not VIEWS.has(_site):
		push_error("Choose site=1, 2 or 4")
		quit(2)
		return
	await _exercise(_site, VIEWS[_site], "SITES_CAMERA_RESULT")


func _scan_room() -> void:
	# Run both movers to their stops on the physics clock. Putting the
	# mesh at its endpoint does not prove the carriage can carry the pair.
	if _site == 1:
		# The lever starts the phase that couples the brass caps to the deck.
		mission.lever.set_enabled(true)
		u.check(
				mission.lever.interact(player) and mission.phase == &"bridge",
				"lever starts travel"
		)
		for frame in 1500:
			await process_frame
			if mission.bridge_down:
				break
		u.check(mission.bridge_down and mission.phase == &"relay", "bridge reaches relay")
		var rails: Node3D = level.get_node("Sanctum/Rails")
		u.check(
				rails.is_visible_in_tree()
				and rails.global_position.distance_to(mission.bridge.global_position) < 0.002
				and rails.global_basis.is_equal_approx(mission.bridge.global_basis),
				"brass caps travel with bridge"
		)
	elif _site == 4:
		var gate: Node = level.get_node("LandingGate")
		mission.stage = &"lift_down"
		mission.lift.move_to_open(0.8)
		for frame in 360:
			await process_frame
			if gate.docked and not gate.is_physics_processing():
				break
		u.check(mission.lift.is_open() and gate.docked, "lift docked")
	await u.frames(12)
	var faces := PackedVector3Array()
	for path: String in SURFACES[_site]:
		var part: MeshInstance3D = level.get_node(path)
		faces.append_array(part.global_transform * part.mesh.get_faces())
	u.check(_trim.create_from_faces(faces), "structural faces in world space")


func _take(tag: String, start: Vector3, end: Vector3) -> void:
	_expected = end
	match _site:
		1:
			_guard_segment = &"hold"
		2:
			(
					_guard_segment
			) = &"second_guard_high" if tag.begins_with("gallery") else &"second_guard_low"
		4:
			_guard_segment = &"lift"
	await super._take(tag, start, end)


func _measure(stage: Node3D, t: Take) -> void:
	if t.frames == 0:
		var drift: float = stage.target.global_position.distance_to(_expected)
		u.check(drift < 0.08, t.tag + " guard on walking surface")
	super._measure(stage, t)


func _contact(stage: Node3D, t: Take) -> void:
	if is_instance_valid(_burst):
		_trace(
				t,
				stage.camera,
				"hit%d" % t.hits,
				stage.camera.global_position,
				_burst.global_position
		)
	super._contact(stage, t)


func _trace(t: Take, eye: Camera3D, path: String, start: Vector3, end: Vector3) -> void:
	if start.distance_to(end) > EPSILON_M * 2.0:
		var inset: Vector3 = start.direction_to(end) * EPSILON_M
		super._trace(t, eye, path, start + inset, end - inset)


func _review(t: Take) -> void:
	super._review(t)
	u.check(t.tip_hidden == 0, t.tag + " shoulder crest clear of fittings")
