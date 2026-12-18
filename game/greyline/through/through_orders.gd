extends "res://game/induction/orders.gd"
## The last three chapters play their reverses on the actual level. In the
## yard the same two cameras travel to opposite ends if the points are swapped.

const MailRun = preload("res://game/greyline/through/mail_run.gd")

# Angles from Seven's eyeline and focal distances in metres. Crossing the
# shoulder puts the hands and the object they are reaching for in one shot.
const LENS: Dictionary[StringName, Vector4] = {
	&"hitch": Vector4(-136, -150, 3.7, 2.4),
	&"mail": Vector4(77, 94, 3.58, 2.92),
	&"crayon": Vector4(72, 51, 2.94, 2.32),
	&"points": Vector4(-125, -138, 3.24, 2.90),
	&"locked": Vector4(-114, -128, 2.8, 2.3),
	&"steady": Vector4(50, 36, 2.34, 1.85),
	&"address": Vector4(-62, -54, 2.6, 2.02),
	&"below": Vector4(30, 10, 1.98, 2.54),
	&"river": Vector4(-139, -158, 3.08, 2.35),
	&"weight": Vector4(55, 31, 2.8, 2.12),
	&"clerk": Vector4(157, 142, 3.44, 2.45),
	&"brass": Vector4(-55, -43, 3.83, 2.37),
	&"lastday": Vector4(27, 16, 2.1, 1.76),
	&"drawer": Vector4(-131, -118, 3.4, 2.43),
	&"glint": Vector4(53, 34, 2.49, 2.1),
	&"code": Vector4(-76, -52, 2.95, 2.45),
	&"latch": Vector4(35, 13, 2.74, 2.30),
	&"takeit": Vector4(-32, -43, 1.85, 2.5),
	&"socket": Vector4(141, 155, 3.09, 2.28),
	&"wake": Vector4(-41, -20, 2.46, 1.83),
	&"clock": Vector4(-155, -166, 3.3, 2.45),
	&"empty": Vector4(42, 26, 2.48, 2.03),
	&"mine": Vector4(-19, -36, 1.75, 2.4),
	&"waking": Vector4(144, 159, 3.12, 2.56),
	&"hear": Vector4(-52, -31, 2.52, 2.06),
	&"paint": Vector4(53, 28, 2.7, 1.87),
	&"promiseback": Vector4(-36, -21, 2.15, 1.81),
	&"boarding": Vector4(-139, -157, 2.84, 3.21),
	&"lastcall": Vector4(132, 147, 3.67, 2.73),
	&"answerme": Vector4(43, 16, 2.88, 2.38),
	&"fortyeight": Vector4(30, 12, 2.40, 2.10),
	&"spring": Vector4(-115, -156, 2.46, 5.5),
}


var _extra: StringName
var _take: StringName
var _local_seconds: float
@onready var _parcel: Node3D = $Stage/Parcel


func _ready() -> void:
	_story.sequences.merge(MailRun.new().sequences)
	super._ready()


# The live objective follows its target. Keep the lower strip free unless
# there is a choice or timing constraint the marker alone cannot explain.
func _allow_guidance() -> bool:
	_extra = &""
	if _result != &"":
		return true
	if _game.get_node(^"HudLayer/Hud").prompt_label.visible:
		return false
	if _touch.visible and _touch.button(&"interact").visible:
		return false
	var goal: ObjectiveState = _game.get_node(^"ObjectiveState")
	var mission: Node = get_node(^"../Mission")
	match goal.step_id:
		&"m3_switch1", &"m3_switch2":
			if not mission.s1_thrown and not mission.s2_thrown and goal.target != mission.cart:
				if goal.target == mission.lever_s1 or goal.target == mission.lever_s2:
					_extra = &"choice"
		&"d54_m4_power":
			var gate: StaticBody3D = get_node(^"../LandingGate")
			if not gate.docked and gate.global_position.distance_squared_to(_player.global_position) < 16.0:
				_extra = &"gate"
		&"m5_board":
			if mission.bridge_down and not mission.departed and not mission.is_aboard():
				_extra = &"board"
	return _extra != &""


func _update_forge_guide(force: bool) -> void:
	if _extra == &"" or (not force and _extra == _last_action):
		return
	_last_action = _extra
	_guide.point_to(&"")
	%Hint.modulate = Color.WHITE
	match _extra:
		&"choice":
			%Hint.text = i18n.text("mail.route.choice", "You can set either switch first", {})
		&"gate":
			%Hint.text = i18n.text("mail.route.gate", "Wait for the striped gate to drop", {})
		&"board":
			%Hint.text = i18n.text("mail.route.board", "Leave the swarm behind. You can board now.", {})
	_fit_guide()


func _finish() -> void:
	_take = &""
	_parcel.sample(_take, 0.0, 0.0)
	super._finish()


func _sample_timeline(at: float, sound: bool = true) -> void:
	_take = &""
	super._sample_timeline(at, sound)
	# Glove articulation and the camera both sample the same beat first.
	var light: float = _game.settings.flash_strength if _game != null else 1.0
	_parcel.sample(_take, _local_seconds, light)


func _opening_frame() -> void:
	_frame_speaker(0.0, 0.0, _story.sequences[index][0])


func _mark_for_order() -> Node3D:
	if index < 40:
		return get_node("../Waypoints/Yard%d" % index)
	if index < 50:
		return get_node("../ArchiveMarks/Order%d" % index)
	return get_node("../DawnMarks/Order%d" % index)


func _frame_speaker(t: float, k: float, part: Story.Beat) -> void:
	var mark: Node3D = _mark_for_order()
	var key := StringName(part.id)
	var walking: bool = part.view == &"walk"
	var seconds: float = t * part.duration
	_take = key
	_local_seconds = seconds
	var travel: float = (
			_acting.call(&"travel_distance", &"walk_heavy", t, part.duration) if walking
			else 0.0
	)
	# The walking take has root travel. Start on the outer sleeper so the
	# fingertips and the loose edge of the page clear the brass grab.
	if key == &"mail":
		travel -= 0.565
	_stage.global_transform = mark.global_transform.translated_local(Vector3.FORWARD * travel)
	_pose.seek(minf(seconds, 3.99) if walking else lerpf(3.5, 3.97, t), true)
	_pennant.seek(seconds)
	_footing.cue(index, walking, seconds)
	var lens: Vector4 = LENS[key]
	var reverse: bool = absf(lens.x) > 93.0
	var radius: float = lerpf(lens.z, lens.w, k)
	var angle: float = deg_to_rad(lerpf(lens.x, lens.y, k))
	var high: bool = key == &"drawer" or key == &"river"
	var low: bool = key in [&"clock", &"waking", &"spring"]
	var height: float = lerpf(1.25, 1.74, k)
	var target: float = 1.77 if not walking else 1.67
	if reverse:
		height = lerpf(2.7, 2.18, k)
		target = 1.48
	if key == &"fortyeight":
		target = 1.83
	if high:
		height = lerpf(3.85, 2.89, k)
		target = 1.12
	elif low:
		height = lerpf(1.14, 1.37, k)
		target = 1.96 if key != &"spring" else 1.72
	elif key == &"code":
		height = lerpf(1.75, 1.31, k)
		target = 1.7
	var eye: Vector3 = Vector3(0.0, height, -radius).rotated(Vector3.UP, angle)
	var focus := Vector3(0.0, target, -0.72 if reverse else -0.13)
	if key in [&"crayon", &"address", &"paint", &"promiseback", &"answerme", &"latch"]:
		focus.z = -0.42
		focus.y = 1.70
	if key == &"code":
		focus.z = -0.58
	if key in [&"paint", &"promiseback"]:
		focus.y += lerpf(0.076, 0.130, k)
	if key == &"paint":
		# The paper swings lower midway through the lift. Follow the glove
		# without changing either editorial endpoint.
		focus.y -= 0.112 * sin(k * PI)
	if key == &"below":
		focus.y -= 0.10
	_camera.global_position = _stage.to_global(eye)
	_camera.look_at(_stage.to_global(focus))
	var narrow: float = (
			1.0
			- smoothstep(1.25, 1.95, get_viewport().get_visible_rect().size.aspect())
	)
	var pan: float = lerpf(0.17, 0.065, narrow)
	# Hold the entire letter and helmet inside the safe frame in both
	# reverse shots, including tablet and narrow window aspect ratios.
	if key in [&"address", &"promiseback"]:
		pan -= lerpf(0.197, 0.251, narrow)
	_camera.rotate_object_local(Vector3.UP, pan)
	_camera.fov = lerpf(54.0 if reverse else 47.0, 47.0 if reverse else 41.5, k) + narrow * 5.0
