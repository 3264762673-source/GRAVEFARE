extends SceneTree
## Drive the game's real Orders track. CHECK_OUT keeps every review image out of the shipped scene.

const Util = preload("res://tests/doom/check_util.gd")
const MARKER := "CG_KNOCK_RESULT"
const HZ := 240
const FIRST := 53.68
const SECOND := 54.69
const ECHO := 54.74
const SAMPLE_TIMES: Array[float] = [
	53.583,
	53.586,
	FIRST - 0.001,
	FIRST,
	53.739,
	53.91,
	54.555,
	SECOND - 0.001,
	SECOND,
	ECHO,
	55.377,
	55.405,
	55.751,
	56.335,
]
var u: RefCounted
var film: Node
var study: Node3D
var lens: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	u = Util.new(self)
	if DisplayServer.get_name() == "headless":
		study = load("res://game/induction/cg/KnockStudy.tscn").instantiate()
		root.add_child(study)
		_measure()
		study.free()
		u.finish(MARKER)
		return
	await u.enter_main(false)
	var game: Node = u.game_root()
	while game.boot_loading():
		await process_frame
	var previous: StringName = game.graphics.setting
	game.graphics.apply(&"high")
	game.start_induction()
	film = game.level.get_node("Orders")
	study = film.get_node("RailDrama/Defence/KnockStudy")
	lens = film.get_node("Camera")
	for i: int in 600:
		if film.active and not film.preparing and film._skip_age >= film.skip_guard:
			break
		await process_frame
	u.check(film.active and lens.current, "opening camera")
	film.set_process(false)
	_measure()
	_verify_track()
	var hud: CanvasLayer = film.get_node("HudLayer")
	hud.hide()
	for i: int in [
		-8,
		0,
		35,
		72,
		75,
		76,
		77,
		78,
		79,
		84,
		99,
		106,
		107,
		108,
		109,
		110,
		130,
		146,
		154,
	]:
		_pose(51.1 + (i + 0.5) / 30.0)
		await process_frame
		await u.screenshot("pov_%03d" % i)
	study.review_mode(true, false)
	u.check(not study.get_node("Impact").visible, "all contact effects can be bypassed")
	for i: int in [77, 108]:
		_pose(51.1 + (i + 0.5) / 30.0)
		await process_frame
		await u.screenshot("clay_%03d" % i)
	for shot: String in ["Side", "Front"]:
		study.get_node(shot).make_current()
		for i: int in [0, 72, 75, 76, 77, 78, 79, 99, 106, 107, 108, 109, 110, 136, 146]:
			_pose(51.1 + (i + 0.5) / 30.0)
			await process_frame
			await u.screenshot("%s_%03d" % [shot, i])
	lens.make_current()
	study.review_mode(false, true)
	_pose(ECHO)
	var reference: Dictionary = study.contact_snapshot()
	u.check(reference.drops > 0, "spray still in flight at the visor echo")
	var visor: Control = film.get_node("HudLayer/Film/Visor")
	u.check(visor._key == "knockback" and visor._time == ECHO, "visor receives the original time")
	for type: String in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		u.check(study.find_children("*", type, true, false).is_empty(), "silent rig " + type)
	hud.show()
	film.skip()
	u.check(not film.active and game.player.camera.current, "skip returns control")
	u.check(not game.player.locked and not study.visible, "cleared on skip")
	u.check(study.contact_snapshot().drops == 0 and visor._key == "", "skip clears spray and visor")
	game.graphics.apply(&"low")
	film.play_order(0, game.player)
	u.check(film.active and lens.current and not study.visible, "replay starts at time zero")
	_pose(ECHO)
	var replay: Dictionary = study.contact_snapshot()
	u.check(replay.plate_local.is_equal_approx(reference.plate_local), "identical replay contact")
	u.check(replay.drops > 0 and replay.drops <= reference.drops, "quality scales spray")
	u.data["spray_high_low"] = [reference.drops, replay.drops]
	film._front_frame(59.72, false)
	u.check(not study.visible and not study.get_node("Impact").visible, "exit at P16 handoff")
	film.elapsed = film._duration - 0.001
	film._process(0.02)
	u.check(not film.active and game.player.camera.current, "natural finish returns lens")
	u.check(
			not study.get_node("Side").current and not study.get_node("Front").current,
			"no stray cameras"
	)
	film.set_process(true)
	game.graphics.apply(previous)
	game.open_main_menu()
	await u.frames(3)
	u.finish(MARKER)


func _pose(t: float) -> void:
	film.elapsed = t
	film._sample_timeline(t, false)
	u.check(study.is_visible_in_tree(), "visible %.6f" % t)
	if t >= 51.1 and t < 56.0:
		u.check(is_equal_approx(lens.fov, 66.0), "fixed lens %.6f" % t)


func _verify_track() -> void:
	var previous: Transform3D
	var max_step: float = 0.0
	var max_roll: float = 0.0
	var points: Array = []
	for i: int in range(-8, 155):
		var t: float = 51.1 + (i + 0.5) / 30.0
		_pose(t)
		u.check(lens.current and film.active, "camera owner frame %d" % i)
		var snapshot: Dictionary = study.contact_snapshot()
		u.check(is_equal_approx(snapshot.clock_s, t), "one shared clock frame %d" % i)
		if i == 77 or i == 108:
			var xy: Vector2 = (
					lens.unproject_position(snapshot.contact_world)
					/ root.get_visible_rect().size
			)
			points.append([xy.x, xy.y, snapshot.gap_mm])
			u.check(
					absf(snapshot.gap_mm) < 0.01 and snapshot.finger_bone == &"Index3",
					"tap frame %d" % i
			)
			u.check(xy.x > 0.3 and xy.x < 0.7 and xy.y > 0.5 and xy.y < 0.9, "framing %d" % i)
		if i > -8:
			max_step = maxf(max_step, previous.origin.distance_to(lens.global_position))
			(
					max_roll
			) = maxf(
					max_roll,
					previous
					.basis
					.get_rotation_quaternion()
					.angle_to(lens.global_basis.get_rotation_quaternion())
			)
		previous = lens.global_transform
	u.check(max_step < 0.03 and max_roll < 0.035, "continuous camera across both handles")
	u.data["projected_xy_gap_mm"] = points
	u.data["max_camera_step_mm_degrees"] = [1000.0 * max_step, rad_to_deg(max_roll)]


# Include all 30 Hz frame centres plus the exact millisecond edit points.
# A closed hold starts at true contact. A separate open threshold avoids
# counting single-precision noise on a planted curved edge as a new knock.
func _measure() -> void:
	var times: Array[float] = SAMPLE_TIMES.duplicate()
	for i: int in range(-64, 1321):
		times.append(51.1 + float(i) / HZ)
	times.sort()
	var file: FileAccess = FileAccess.open(u.out_dir.path_join("contacts.csv"), FileAccess.WRITE)
	file.store_line(
			"master_s,phase,gap_mm,brace_mm,other_mm,x_mm,z_mm,brace_x_mm,brace_z_mm,vertex,drops"
	)
	var strikes: Array[float] = []
	var splashes: int = 0
	var wet: bool = false
	var down: bool = false
	var worst: float = INF
	var other: float = INF
	var drift: float = 0.0
	var brace_drift: float = 0.0
	var root_point: Vector3
	var brace_point: Vector3
	var supported: bool = false
	var samples: Dictionary = {}
	var collision: bool = false
	var face: MeshInstance3D = study.get_node("Plate/Face")
	var plate: AABB = face.transform * face.mesh.get_aabb()
	u.check(
			absf(plate.end.y) < 0.000001 and plate.size.y > 0.02,
			"physical support at the calibrated plane"
	)
	u.data["plate_mm"] = [1000 * plate.size.x, 1000 * plate.size.y, 1000 * plate.size.z]
	for t: float in times:
		study.sample(t)
		var snap: Dictionary = study.contact_snapshot()
		var finger: Vector3 = snap.plate_local
		var brace: Vector3 = snap.brace_local
		var gap: float = snap.gap_mm
		var edge: float = snap.brace_mm
		file.store_line(
				"%.9f,%s,%.7f,%.7f,%.6f,%.6f,%.6f,%.6f,%.6f,%d,%d"
				% [
					t,
					snap.phase,
					gap,
					edge,
					snap.other_mm,
					finger.x * 1000,
					finger.z * 1000,
					brace.x * 1000,
					brace.z * 1000,
					snap.vertex,
					snap.drops,
				]
		)
		worst = minf(worst, minf(gap, edge))
		other = minf(other, snap.other_mm)
		collision = collision or snap.hardware_overlap
		if t in SAMPLE_TIMES:
			samples["%.3f" % t] = [gap, edge, snap.drops]
		if t < FIRST:
			u.check(
					snap.drops == 0 and study.pitch_response(t) == 0.0,
					"still before contact %.6f" % t
			)
		if gap < 0.001 and not down:
			strikes.append(t)
			down = true
			root_point = finger
			u.check(snap.finger_bone == &"Index3", "index strikes at %.6f" % t)
			u.check(_supported(plate, finger), "on plate at %.6f" % t)
		elif gap > 0.02:
			down = false
		if down:
			drift = maxf(drift, _slide(root_point, finger))
		if edge < 0.001 and not supported:
			brace_point = brace
			supported = true
			u.check(
					t > SECOND and _supported(plate, brace),
					"arm on the physical plate after tap two"
			)
		if t >= 55.377 and t <= 56.335:
			brace_drift = maxf(brace_drift, 1000.0 * brace.distance_to(brace_point))
		if snap.drops > 0 and not wet:
			splashes += 1
		wet = snap.drops > 0
	file.close()
	u.data["samples"] = times.size()
	u.data["strikes"] = strikes
	u.data["sprays"] = splashes
	u.data["marks_gap_brace_mm_drops"] = samples
	u.data["drift_finger_arm_mm"] = [drift, brace_drift]
	u.data["min_all_other_mm"] = [worst, other]
	u.check(worst > -0.001 and other > 0.1 and not collision, "no penetration or competing contact")
	u.check(strikes == [FIRST, SECOND] and splashes == 2, "exactly two taps and two impact bursts")
	u.check(samples["53.679"][0] > 0.1 and samples["54.689"][0] > 0.1, "no early contact")
	u.check(samples["53.910"][0] > 15.0 and samples["55.751"][0] > 3.0, "two visible releases")
	u.check(
			samples["54.740"][0] < 0.001 and samples["54.740"][1] > 1.0,
			"unchanged support at echo"
	)
	u.check(drift < 5.0 and supported and brace_drift < 5.0, "contacts planted")
	for t: float in [FIRST, SECOND]:
		u.check(
				study.pitch_response(t - 0.01) == 0.0 and study.pitch_response(t) == 0.0,
				"no early pitch"
		)
		u.check(
				study.pitch_response(t + 0.041) > 0.0 and study.pitch_response(t + 0.21) == 0.0,
				"brief response"
		)
	study.sample(ECHO)
	study.water_drops = false
	study.sample(ECHO)
	u.check(
			study.contact_snapshot().drops == 0 and study.get_node("Impact/Contact").visible,
			"drops bypass"
	)
	study.water_drops = true
	study.contact_shadows = false
	study.sample(ECHO)
	u.check(
			study.contact_snapshot().drops > 0 and not study.get_node("Impact/Contact").visible,
			"shadow bypass"
	)
	study.contact_shadows = true
	study.reset()
	study.reset()
	u.check(not study.visible and study.contact_snapshot().phase == "off", "reset is idempotent")


func _slide(a: Vector3, b: Vector3) -> float:
	return 1000.0 * Vector2(a.x - b.x, a.z - b.z).length()


func _supported(plate: AABB, p: Vector3) -> bool:
	return plate.has_point(Vector3(p.x, plate.get_center().y, p.z))
