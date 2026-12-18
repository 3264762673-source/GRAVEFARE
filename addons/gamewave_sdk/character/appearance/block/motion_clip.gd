## Portable keyframe data. Rotations are local Euler degrees; playback uses quaternion slerp.
##
## Portable pose data for game-authored providers with these bone names.
class_name GWBlockMotionClip
extends Resource

const BONES := ["Root", "Torso", "Head", "LeftArm", "RightArm", "LeftLeg", "RightLeg", "Pelvis", "LeftForearm", "RightForearm", "LeftHand", "RightHand", "LeftShin", "RightShin", "LeftFoot", "RightFoot", "LeftShoulder", "RightShoulder"]

## Clip length in seconds, 0.2 to 30.
@export var duration: float = 2.8
@export var loop: bool = true
## Optional closed hands for boxing; the default preserves the existing avatar hand.
##
## [code]fists[/code], [code]left_fist[/code] and [code]right_fist[/code] close the hands (single-hand options let a sword keep its gripping hand while the free hand forms a relaxed fist); [code]left_palm[/code] and [code]palms[/code] open the fingers (the left palm for spell casting).
@export_enum("default", "fists", "left_fist", "right_fist", "left_palm", "palms") var hand_pose: String = "default"
## Keep the authored upper body while travel drives the lower-body gait.
##
## Combat attacks and stances opt in so the legs keep walking; dodge and hit clips keep their authored legs; stationary clips use their planted stance. [method Player3D.set_idle_motion] with a moving stance needs a looping clip with this enabled.
@export var locomotion_legs: bool = false
@export var frames: Array[Dictionary] = []

## Returns whether duration, hand pose and frames satisfy the constraints above.
func is_valid() -> bool:
	if hand_pose not in ["default","fists","left_fist","right_fist","left_palm","palms"]: return false
	if not is_finite(duration) or duration < .2 or duration > 30 or frames.size() < 2: return false
	var previous := -1.0
	for frame in frames:
		if not frame.has("time") or not frame.has("pose") or not frame.pose is Dictionary: return false
		if not (frame.time is float or frame.time is int): return false
		var t := float(frame.time)
		if not is_finite(t) or t < 0 or t > 1 or t <= previous: return false
		previous = t
		for bone in frame.pose:
			if bone not in BONES or bone == "Root": return false
			var v = frame.pose[bone]
			if not v is Vector3 or not v.is_finite(): return false
			if maxf(absf(v.x),maxf(absf(v.y),absf(v.z))) > 180: return false
	return is_zero_approx(float(frames[0].time)) and is_equal_approx(float(frames[-1].time),1.0)

## Returns bone name to Quaternion at [param seconds], interpolating between frames.
func sample(seconds: float) -> Dictionary:
	var t := fposmod(seconds / duration,1.0) if loop else clampf(seconds / duration,0,1)
	var a: Dictionary = frames[0]
	var b: Dictionary = frames[-1]
	for i in frames.size()-1:
		if t >= float(frames[i].time) and t <= float(frames[i+1].time):
			a = frames[i]
			b = frames[i+1]
			break
	var weight := smoothstep(0,1,(t-float(a.time))/(float(b.time)-float(a.time)))
	var result := {}
	for bone in BONES:
		var start: Vector3 = a.pose.get(bone,Vector3.ZERO) * PI / 180.0
		var finish: Vector3 = b.pose.get(bone,Vector3.ZERO) * PI / 180.0
		result[bone] = Quaternion.from_euler(start).slerp(Quaternion.from_euler(finish),weight)
	return result

## Returns a built-in shrug clip.
static func shrug() -> GWBlockMotionClip:
	var clip := GWBlockMotionClip.new()
	var neutral := {"LeftArm":Vector3(0,0,-6),"RightArm":Vector3(0,0,6),"LeftForearm":Vector3(-8,0,0),"RightForearm":Vector3(-8,0,0)}
	clip.frames = [{"time":0.0,"pose":neutral.duplicate(true)}, {"time":.45,"pose":{
		"Torso":Vector3(-3,0,2),"Head":Vector3(-5,0,-7),
		"LeftArm":Vector3(-12,-12,-24),"RightArm":Vector3(-12,12,24),
		"LeftForearm":Vector3(-78,-25,-8),"RightForearm":Vector3(-78,25,8),
		"LeftHand":Vector3(0,-60,-15),"RightHand":Vector3(0,60,15)}},
		{"time":1.0,"pose":neutral.duplicate(true)}]
	return clip
