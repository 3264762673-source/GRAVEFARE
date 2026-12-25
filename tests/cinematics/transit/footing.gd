extends "res://tests/cinematics/transit/stride.gd"
## A single weight transfer, then a separate view of the planted stance.
## Launch rotates the foot around the measured forward sole group.

var toe_ref: Vector3
var heel_ref: Vector3
var forward_id: int = -1
var rear_id: int = -1
var foot_angle: float
var toe: Vector3
var heel: Vector3
var release_log: FileAccess
var worst_toe := 0.0
var loaded := true
var pin: Vector3


func on_track(stage: Node3D, heel_at: Vector3, folder: String) -> void:
	pin = heel_at
	start(stage, heel_at - Vector3(0.171, 0.0, 0.0), 0.0, folder.path_join("push.csv"))
	release_log = FileAccess.open(folder.path_join("toe.csv"), FileAccess.WRITE)
	release_log.store_line(
			"f,pitch_deg,heel_x,heel_y,heel_z,toe_x,toe_y,toe_z,sole_y,plant_error_mm"
	)
	push(stage, 0)
	sole.evaluate(stage)
	for j: int in floor_group[0]:
		if forward_id < 0 or sole.at(j).z < sole.at(forward_id).z:
			forward_id = j
		if rear_id < 0 or sole.at(j).z > sole.at(rear_id).z:
			rear_id = j
	toe_ref = sole.at(forward_id)
	heel_ref = sole.at(rear_id)
	toe = toe_ref
	heel = heel_ref


func _align(side: int, ankle: Vector3, pitch: float) -> void:
	var leg: Limbs.Chain = links[side + 3]
	var facing := rig.global_basis.inverse() * basis
	var pole: Vector3 = (facing * Vector3(0.079 if side == 0 else -0.079, 0.0, -1.0)).normalized()
	leg.solve(rig, rig.to_local(ankle), pole * 100.0, 1.0)
	var rest := rig.get_bone_global_rest(leg.end).basis.orthonormalized()
	var inclined := facing * Basis(Vector3.RIGHT, pitch) * facing.inverse()
	var parent := rig.get_bone_global_pose(leg.hinge).basis.orthonormalized()
	rig.set_bone_pose_rotation(
			leg.end,
			(parent.inverse() * inclined * rest).get_rotation_quaternion()
	)
	rig.reset_bone_pose(rig.find_bone(&"RightToeBase" if side == 0 else &"LeftToeBase"))


func push(stage: Node3D, frame: int) -> void:
	rig.reset_bone_poses()
	var f := minf(frame, 45)
	var tilt := smoothstep(15.0, 26.0, f)
	var leave := smoothstep(25.0, 45.0, f)
	foot_angle = tilt * (-0.521 + 0.41 * leave)
	var ankle := pin + Vector3.UP * ANKLES[0]
	if forward_id >= 0:
		ankle = toe_ref + Basis(Vector3.RIGHT, foot_angle) * (ankle - toe_ref)
	ankle += Vector3(0.02 * leave, 0.155 * sin(PI * leave * 0.87), -0.927 * leave)
	var shift := smoothstep(0.0, 31.0, f)
	origin = track_origin - Vector3.BACK * (0.331 + 0.327 * shift + 0.204 * leave)
	ward.transform = Transform3D(basis, origin)
	var mass := origin + Vector3(0.014 - 0.058 * shift, 1.094 + 0.048 * tilt - 0.04 * leave, 0.0)
	var hips := rig.find_bone(&"Hips")
	var delta := rig.to_local(mass) - rig.get_bone_global_pose(hips).origin
	rig.set_bone_pose_position(hips, rig.get_bone_pose_position(hips) + delta)
	_align(0, ankle, foot_angle)
	_align(1, pin + Vector3(-0.342, ANKLES[1], -0.917), 0.0)
	contacts[0] = 0 if f <= 15 else -100
	contacts[1] = 1
	step_id = f / 30.0
	load_phase = shift * 0.83 + 0.41 * leave
	rack = 0.009 * sin(1.9 * load_phase)
	_carry(step_id, -0.841, -0.433, 0.035)
	if forward_id >= 0:
		sole.evaluate(stage)
		toe = sole.at(forward_id)
		heel = sole.at(rear_id)
	loaded = f <= 25


func settle_deck(frame: int) -> void:
	rig.reset_bone_poses()
	var f := float(frame)
	var drop := smoothstep(2.0, 32.0, f)
	var recovery := smoothstep(28.0, 54.0, f)
	var late := smoothstep(11.0, 42.0, f)
	step_id = drop
	load_phase = late * 0.126
	rack = 0.028 - 0.043 * late + 0.013 * smoothstep(39.0, 60.0, f)
	_braced(0.0, 0.009 + 0.046 * drop - 0.011 * recovery, 0.012 * drop, 0.0, 0.019)
	contacts[0] = 0
	contacts[1] = 1
	_carry(0.34 * late, -0.351, -0.434, 0.026)


func record(stage: Node3D, frame: int) -> void:
	super(stage, frame)
	if release_log == null:
		return
	var floor_y := INF
	for j: int in floor_group[0]:
		floor_y = minf(floor_y, sole.at(j).y)
	var drift := toe.distance_to(toe_ref) * 1000.0 if loaded else 0.0
	if loaded:
		worst_toe = maxf(worst_toe, maxf(drift, absf(toe.y - pin.y) * 1000.0))
	release_log.store_line(
			"%d,%.4f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f"
			% [
				frame,
				rad_to_deg(foot_angle),
				heel.x,
				heel.y,
				heel.z,
				toe.x,
				toe.y,
				toe.z,
				floor_y,
				drift,
			]
	)


func finish() -> Dictionary:
	var result := super()
	if release_log != null:
		release_log.close()
		result["toe_id"] = forward_id
		result["heel_id"] = rear_id
		result["toe_mm"] = worst_toe
		result["push_pin"] = str(toe_ref)
	return result
