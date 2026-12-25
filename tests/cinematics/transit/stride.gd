extends "res://tests/cinematics/transit/rig.gd"
## Absolute continuation of coach/crossing.gd. Both feet are evaluated
## from integer plant IDs. The camera never owns the actor or his velocity.

const CADENCE := 0.514
const SPACING := 0.391
const FALL := 0.115
const SURVEY = preload("res://tests/cinematics/transit/contact.gd")

var probe := SURVEY.new()
var trace: FileAccess
var worst := PackedFloat64Array([0, 0, 0, 0, 0, 0, 0])
var anchors: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var plant_ids: Array[int] = [-100, -100]
var contacts: Array[int] = [-1, -1]
var clearance := INF
var step_id := 0.0
var load_phase := 0.0
var track_origin: Vector3
var tread_y: float
var rack: float


func start(stage: Node3D, where: Vector3, heading: float, path: String) -> void:
	place(stage, where)
	track_origin = where
	tread_y = where.y
	basis = Basis(Vector3.UP, heading)
	ward.transform = Transform3D(basis, origin)
	pose.stop()
	pose.active = false
	var model: MeshInstance3D = gun.get_node("Model").find_children(
			"*",
			"MeshInstance3D",
			true,
			false
	)[0]
	var into := gun.global_transform.affine_inverse() * model.global_transform
	probe.gun_faces = into * model.mesh.get_faces()
	trace = FileAccess.open(path, FileAccess.WRITE)
	trace.store_line(
			"f,root_x,root_y,root_z,head_y,right_y,left_y,rack,step,plantR,plantL,"
			+ "rx,ry,rz,lx,ly,lz,ground_mm,plant_mm,palm_mm,palm_drift_mm,"
			+ "grip_mm,grip_drift_mm,shoulder_mm,muzzle_mm,wrist_r_mm,wrist_l_mm"
	)


func _plant(side: int, step: float) -> void:
	var span := fposmod(step - side, 2.0)
	var plant := roundi(step - span)
	var part := clampf((span - 1.07) / 0.93, 0.0, 1.0)
	var forward := plant + 0.51 + 2.0 * smoothstep(0.0, 1.0, part)
	var out := 1.0 if side == 0 else -1.0
	var lift := sin(PI * part)
	var point := (
			track_origin
			+ basis
			* Vector3(
					0.171 * out,
					ANKLES[side] + FALL * lift,
					-SPACING * forward
			)
	)
	var axis := rig.global_basis.inverse() * basis
	var pole := (axis * Vector3(0.09 * out, 0.0, -1.0)).normalized() * 100.0
	var leg: Limbs.Chain = links[side + 3]
	leg.solve(rig, rig.to_local(point), pole, 1.0)
	var foot := rig.get_bone_global_rest(leg.end).basis.orthonormalized()
	var parent := rig.get_bone_global_pose(leg.hinge).basis.orthonormalized()
	var incline := Basis(Vector3.RIGHT, -0.22 * lift * (1.0 - part))
	rig.set_bone_pose_rotation(
			leg.end,
			(parent.inverse() * incline * foot).get_rotation_quaternion()
	)
	rig.reset_bone_pose(rig.find_bone(&"RightToeBase" if side == 0 else &"LeftToeBase"))
	contacts[side] = plant if part == 0.0 else -100


func walk(seconds: float, phase_bias: float = 0.0) -> void:
	rig.reset_bone_poses()
	step_id = seconds / CADENCE + phase_bias
	load_phase = (step_id - 0.16) * PI
	origin = track_origin - basis.z * SPACING * step_id
	ward.transform = Transform3D(basis, origin)
	var weight := Vector3(
			0.034 * cos(load_phase),
			-0.047 - 0.024 * cos(load_phase * 2.0) + 0.002 * sin(seconds * 2.85),
			0.0
	)
	var hips := rig.find_bone(&"Hips")
	var delta := rig.global_basis.inverse() * (ward.global_basis * weight)
	rig.set_bone_pose_position(hips, rig.get_bone_pose_position(hips) + delta)
	for side: int in 2:
		_plant(side, step_id)
	# Shoulders take the load at 0.16 of each step. The rack follows the
	# thoracic spine, pitching a fraction later. No detached attachments.
	var twist := -0.858 - 0.044 * cos(load_phase + 0.2)
	rack = 0.029 * cos(load_phase * 2.0 - 1.15)
	_carry(seconds, twist, -0.433 + 0.014 * sin(load_phase * 2.0 - 0.71), 0.036)


func _carry(seconds: float, twist: float, pitch: float, breathe: float) -> void:
	var upper := rig.find_bone(&"Spine01")
	var chest := rig.get_bone_global_pose(upper)
	var roll := 0.021 * sin(load_phase - 0.29)
	chest.basis = Basis.from_euler(Vector3(rack, twist, roll)) * chest.basis
	rig.set_bone_global_pose(upper, chest)
	var head := rig.find_bone(&"Head")
	var neck := rig.get_bone_global_pose(head)
	var nod := breathe * (0.65 + 0.35 * cos(load_phase * 2.0 - 0.66))
	neck.basis = Basis(Vector3.RIGHT, nod) * rig.get_bone_global_rest(head).basis
	rig.set_bone_global_pose(head, neck)
	var shoulder := rig.find_bone(&"LeftShoulder")
	rig.set_bone_pose_rotation(
			shoulder,
			rig.get_bone_pose_rotation(shoulder) * Quaternion(Vector3.UP, -0.482)
	)
	var axis := basis * Basis(Vector3.UP, twist + 1.24) * Basis(Vector3.RIGHT, pitch)
	var target := ward.global_position + Vector3.UP * 1.61 - axis.z * 25.0
	hands.call(&"aim", gun, rig, links, target, 0.0)
	hands.call(&"perform", 0.0, 10.0, true)
	rig.get_node("Plate/Pennant").call(&"run", seconds + 1.8, load_phase)
	plate.evaluate(gun)
	stock = plate.at(Hands.SHOULDER_SEAM)


func _touch(p: Vector3) -> Vector2:
	var i := probe.current.size()
	if i >= probe.start.size():
		probe.start.append(p)
		probe.near.append(probe._within(p, 0.072))
	var drift := p.distance_to(probe.start[i])
	var gap := probe._surface(p, probe.near[i])
	if drift + gap >= 0.072:
		gap = probe._surface(p, probe.gun_faces)
	probe.current.append(gap)
	return Vector2(gap, drift) * gun.global_basis.get_scale().x * 1000.0


func _hand(source: March.SkinProbe, ids: Array) -> Vector2:
	var largest := Vector2.ZERO
	source.evaluate(gun)
	for id: int in ids:
		largest = largest.max(_touch(source.at(id)))
	return largest


func record(stage: Node3D, frame: int) -> void:
	var m := measure(stage)
	var limits := PackedFloat64Array([0, 0, 0, 0, 0, 0, 0])
	for side: int in 2:
		if contacts[side] == -100:
			continue
		var i := side * 4
		var average := Vector3(m[i], m[i + 1], m[i + 2])
		if plant_ids[side] != contacts[side]:
			plant_ids[side] = contacts[side]
			anchors[side] = average
		limits[0] = maxf(limits[0], absf(m[i + 3]) * 1000.0)
		limits[1] = maxf(limits[1], anchors[side].distance_to(average) * 1000.0)
	probe.current.clear()
	var palm := _hand(grip_probe, SURVEY.FRONT)
	# The right index is deliberately clear of the trigger.
	var rear := _hand(pointer, [951, 2431, 2732, 3745, 4468])
	limits[2] = palm.x
	limits[3] = palm.y
	limits[4] = rear.x
	limits[5] = rear.y
	limits[6] = _touch(stock).x
	for k: int in worst.size():
		worst[k] = maxf(worst[k], limits[k])
	var front: float = gun.get_node("Muzzle").position.z
	var forward := INF
	for p: March.SkinProbe in [grip_probe, pointer]:
		for j: int in p.points.size():
			forward = minf(forward, p.at(j).z - front)
	var distance := forward * 1000.0 * gun.global_basis.get_scale().x
	clearance = minf(clearance, distance)
	var center := joint(&"Hips")
	var values := PackedStringArray([str(frame)])
	for value: float in [
		center.x,
		center.y,
		center.z,
		joint(&"Head").y,
		joint(&"RightArm").y,
		joint(&"LeftArm").y,
		rack,
		step_id,
		float(contacts[0]),
		float(contacts[1]),
		m[0],
		m[1],
		m[2],
		m[4],
		m[5],
		m[6],
		limits[0],
		limits[1],
		limits[2],
		limits[3],
		limits[4],
		limits[5],
		limits[6],
		distance,
		m[8] * 1000.0,
		m[9] * 1000.0,
	]:
		values.append("%.6f" % value)
	trace.store_line(",".join(values))


func finish() -> Dictionary:
	trace.close()
	return { "limits_mm": Array(worst), "muzzle_mm": clearance }
