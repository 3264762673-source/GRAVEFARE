extends RefCounted

const Model := preload("player_model.gd")
const LEFT: StringName = &"simulation_left"
const RIGHT: StringName = &"simulation_right"
const FORWARD: StringName = &"simulation_forward"
const BACKWARD: StringName = &"simulation_back"
const SPRINT: StringName = &"simulation_sprint"
const JUMP: StringName = &"simulation_jump"
const FIRE: StringName = &"simulation_fire"

static func configuration_error() -> String:
	for action: StringName in [LEFT, RIGHT, FORWARD, BACKWARD, SPRINT, JUMP, FIRE]:
		if not InputMap.has_action(action):
			return "Missing input action '%s'. Restore it in Project Settings > Input Map, then join again." % action
	return ""

static func input_error(error: Error) -> String:
	if error == ERR_INVALID_DATA:
		return "Input rejected (ERR_INVALID_DATA): check model field types and @export_range values."
	if error == ERR_OUT_OF_MEMORY:
		return "Input queue full (ERR_OUT_OF_MEMORY): wait for pending actions; do not retry a press."
	return "Input rejected: %d" % error

static func read_into(controls: Model.Controls, blocked: bool = false) -> void:
	var stick := Vector2.ZERO if blocked else Input.get_vector(LEFT, RIGHT, FORWARD, BACKWARD)
	controls.strafe = stick.x
	controls.forward = -stick.y
	controls.gait = Model.Gait.SPRINT if not blocked and Input.is_action_pressed(SPRINT) else Model.Gait.WALK

static func fire() -> Model.Fire:
	var action := Model.Fire.new()
	# The fixed example camera faces world -Z; capture aim at the press edge.
	action.aim = Vector3.FORWARD
	return action
