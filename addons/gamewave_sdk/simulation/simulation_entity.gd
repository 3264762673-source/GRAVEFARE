class_name SimulationEntity
extends RefCounted

## @experimental: Opt-in typed simulation API. Default games use MoveSync _move_* callbacks.
## Internal canonical entity record. Player identity remains owned by MoveSync.
# Shared admission policy; independent of replay history and queue capacities.
const MAX_INPUT_FUTURE_TICKS := 300

var reference: EntityRef
var model_kind: SimulationKind
var map_name: String
var controller: int = 0
var node: Node
var binding: EntitySync
var state: SimState:
	get: return binding._capture_state() if binding != null else null
	set(value):
		if binding != null: binding._restore_state(value)
var controls: SimInput
# Committed Controls cursor; checkpoints acknowledge only executed input.
var control_sequence: int = 0
var control_tick: int = -1
var control_lease_tick: int = -1
var action_cursor: int = 0
var last_action_received: int = 0
var actions: Array[Action] = []
# Bounded, unique, uncommitted Controls; arrival order need not match sequence.
var control_frames: Array[ControlFrame] = []
# Diagnostic high-water mark, not an admission or checkpoint cursor.
var received_control_sequence: int = 0
var discontinuity: bool = false
var spawn_tick: int = 0

class Action extends RefCounted:
	var sequence: int
	var control_sequence: int
	var proposed_tick: int
	var admitted_tick: int
	# First authority receipt, retained across retries; never taken from JSON.
	var received_tick: int = -1
	var value: SimAction
	# Private, read-only native payload shared by the initial send and retries.
	var outbound_value: Array

class ControlFrame extends RefCounted:
	var sequence: int
	var tick: int
	var value: SimInput
	# A repeat in a committed batch cannot become a new turn after the held value changes.
	var coalesced_hold := false


func detached_state() -> SimState:
	# The getter already returns a validated, detached snapshot.
	return state


func position_3d(value: SimState = null) -> Vector3:
	# This internal projection returns a native value, never a borrowed record.
	var source := value if value != null else (binding._state if binding != null else null)
	if source == null: return Vector3.ZERO
	if source is MotionState3D: return source.position
	if source is MotionState2D: return Vector3(source.position.x, 0.0, source.position.y)
	# A spatial discrete record may declare position without inheriting a motor.
	for property: Dictionary in source.get_property_list():
		if property.name == "position":
			var position: Variant = source.get("position")
			if position is Vector3: return position
			if position is Vector2: return Vector3(position.x, 0.0, position.y)
	return Vector3.ZERO
