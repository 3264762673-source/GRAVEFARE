class_name SquadBoss
extends SquadEnemy
## Shared boss logic (design.md §5): three phases switched at `phase_thresholds` of max health
## (50% / 20%). A phase shift is a short `phase_shift` state with a full-screen warning
## (SquadEvents.telegraph kind `boss_phase`, radius 0, plus SquadEvents.boss_phase); the boss
## takes no damage while it lasts. Every move telegraphs with the radius its judgment uses.
## Death sends SquadEvents.boss_defeated (CombatRules sends CombatEvents.enemy_killed).
## Subclasses list moves per phase in `_pick_move()` and run them through start_attack().

const STATE_PHASE_SHIFT := &"phase_shift"

## Health fractions where phase 2 and phase 3 start.
@export var phase_thresholds: PackedFloat32Array = PackedFloat32Array([0.5, 0.2])
@export var phase_shift_time: float = 1.6
## Seconds between moves per phase (index 0 = phase 1).
@export var move_gap: PackedFloat32Array = PackedFloat32Array([1.6, 1.3, 0.9])

var phase: int = 1
var _pending_phase: int = 1
var _gap_left: float = 1.0
var _forced_move: StringName = &""


func _ready() -> void:
	control_immune = true
	super._ready()


## Start `move_id` as soon as the boss is free (tests and scripted sequences).
func perform(move_id: StringName) -> void:
	_forced_move = move_id
	_gap_left = 0.0
	if state == STATE_IDLE and target == null:
		_refresh_heroes()
		var nearest: Node3D = _nearest_selectable(INF)
		if nearest != null:
			_set_target(nearest, true)


func phase_for_ratio(ratio: float) -> int:
	var result: int = 1
	for i: int in phase_thresholds.size():
		if ratio <= phase_thresholds[i]:
			result = i + 2
	return result


func _modify_damage(amount: float, _info: HitInfo) -> float:
	if state == STATE_PHASE_SHIFT:
		return 0.0
	return amount


func _after_damage(_amount: float, _info: HitInfo) -> void:
	var next: int = phase_for_ratio(health_ratio())
	if next > phase and state != STATE_PHASE_SHIFT:
		_begin_phase(phase + 1)
	_pending_phase = maxi(_pending_phase, next)


func _begin_phase(next: int) -> void:
	_end_attack()
	phase = next
	_set_state(STATE_PHASE_SHIFT)
	telegraph(&"boss_phase", global_position, 0.0, phase_shift_time)
	SquadEvents.boss_phase.emit(self, phase)
	_on_phase_started(phase)


func _custom_state_step(current: StringName, delta: float) -> Vector3:
	if current == STATE_PHASE_SHIFT:
		if _state_time >= phase_shift_time:
			if _pending_phase > phase:
				_begin_phase(phase + 1)
			else:
				_gap_left = 0.4
				_set_state(STATE_CHASE if target != null else STATE_IDLE)
		return _phase_shift_motion(delta)
	return Vector3.ZERO


func _try_attack(distance: float) -> bool:
	_gap_left -= get_physics_process_delta_time()
	if _gap_left > 0.0:
		return false
	var move: StringName = _forced_move if _forced_move != &"" else _pick_move(distance)
	if move == &"":
		return false
	_forced_move = &""
	if not _start_move(move):
		return false
	set_cooldown(move, _move_cooldown(move))
	var gap_index: int = clampi(phase - 1, 0, maxi(0, move_gap.size() - 1))
	_gap_left = move_gap[gap_index] if move_gap.size() > 0 else 1.0
	return true


func _on_death(info: HitInfo) -> void:
	SquadEvents.boss_defeated.emit(self)
	_on_boss_death(info)


# --- Boss hooks -------------------------------------------------------------------------------

## Next move id for the current phase and distance, or &"" to keep moving.
func _pick_move(_distance: float) -> StringName:
	return &""


## Begin the move through start_attack(); return false when it cannot start now.
func _start_move(_move: StringName) -> bool:
	return false


func _move_cooldown(_move: StringName) -> float:
	return 4.0


func _custom_state_duration(next: StringName) -> float:
	if next == STATE_PHASE_SHIFT:
		return phase_shift_time
	return 0.0


func _on_phase_started(_phase: int) -> void:
	pass


func _phase_shift_motion(_delta: float) -> Vector3:
	return Vector3.ZERO


func _on_boss_death(_info: HitInfo) -> void:
	pass
