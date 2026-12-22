class_name SquadObjectiveState
extends Node
## The single current-objective source of the squad mode (docs/design.md §2; guidance §2).
## HUD objective panel, world marker and off-screen arrow all read `step`, `target`, text() and
## progress from here. Every change emits SquadEvents.objective_changed(step, target).
## A downed teammate inserts a temporary `revive_ally` step that restores the previous one.

const STEP_NONE := &""
const STEP_LANDING := &"landing"
const STEP_FIND := &"find_teleporter"
const STEP_CHARGE := &"charge_teleporter"
const STEP_GUARDIAN := &"defeat_guardian"
const STEP_ENTER := &"enter_teleporter"
const STEP_REVIVE := &"revive_ally"
const STEP_ALGORITHM := &"defeat_algorithm"
const STEP_VICTORY := &"victory"
const STEP_FAILED := &"failed"

## The three teleporter steps shown in the objective panel, in order.
const PANEL_STEPS: Array[StringName] = [STEP_FIND, STEP_CHARGE, STEP_GUARDIAN]

var step: StringName = STEP_NONE
var target: Node3D
## 0..1 for the charge step, else 0.
var progress: float = 0.0
## True while a hero stands inside the charge circle.
var inside: bool = false
## Steps already completed on this map (panel ticks).
var done_steps: Array[StringName] = []
## Step and target restored when the temporary revive step ends.
var _saved_step: StringName = STEP_NONE
var _saved_target: Node3D


func _enter_tree() -> void:
	add_to_group(&"squad_objective")


func set_step(new_step: StringName, new_target: Node3D) -> void:
	if step == STEP_REVIVE and new_step != STEP_REVIVE and new_step != STEP_FAILED and new_step != STEP_VICTORY:
		# Keep the revive prompt on screen; the new main step returns when the revive ends.
		_saved_step = new_step
		_saved_target = new_target
		_mark_done_before(new_step)
		return
	if new_step == step and new_target == target:
		return
	_mark_done_before(new_step)
	step = new_step
	target = new_target
	if step != STEP_CHARGE:
		progress = 0.0
	SquadEvents.objective_changed.emit(step, target)


## New map: clear the panel ticks and any revive insert (the next set_step emits).
func reset_map() -> void:
	done_steps.clear()
	step = STEP_NONE
	target = null
	_saved_step = STEP_NONE
	_saved_target = null
	progress = 0.0
	inside = false


func set_progress(ratio: float, is_inside: bool) -> void:
	progress = clampf(ratio, 0.0, 1.0)
	inside = is_inside


func begin_revive(downed: Node3D) -> void:
	if step == STEP_FAILED or step == STEP_VICTORY:
		return
	if step != STEP_REVIVE:
		_saved_step = step
		_saved_target = target
	step = STEP_REVIVE
	target = downed
	SquadEvents.objective_changed.emit(step, target)


## Ends the revive insert for `hero` (revived, died or teleported). Picks another downed ally if any.
func end_revive(hero: Node3D, next_downed: Node3D = null) -> void:
	if step != STEP_REVIVE or (hero != null and target != hero):
		return
	if next_downed != null:
		target = next_downed
		SquadEvents.objective_changed.emit(step, target)
		return
	step = _saved_step
	target = _saved_target
	_saved_step = STEP_NONE
	_saved_target = null
	SquadEvents.objective_changed.emit(step, target)


## World position the marker and arrow point at (target's live global position).
func target_position() -> Vector3:
	if target != null and is_instance_valid(target) and target.is_inside_tree():
		return target.global_position
	return Vector3.INF


func has_target() -> bool:
	return target != null and is_instance_valid(target) and target.is_inside_tree()


## The step the objective returns to after a revive insert (or the current step).
func main_step() -> StringName:
	return _saved_step if step == STEP_REVIVE else step


func text() -> String:
	return text_for(step, progress)


static func text_for(for_step: StringName, ratio: float = 0.0) -> String:
	match for_step:
		STEP_LANDING:
			return GameText.text("squad.objective.landing", "Dropping in…", {})
		STEP_FIND:
			return GameText.text("squad.objective.find", "Find the teleporter", {})
		STEP_CHARGE:
			return GameText.text("squad.objective.charge", "Defend the teleporter · {percent}%", {"percent": int(floor(ratio * 100.0))})
		STEP_GUARDIAN:
			return GameText.text("squad.objective.guardian", "Defeat the guardian", {})
		STEP_ENTER:
			return GameText.text("squad.objective.enter", "Enter the teleporter", {})
		STEP_REVIVE:
			return GameText.text("squad.objective.revive", "Revive a teammate", {})
		STEP_ALGORITHM:
			return GameText.text("squad.objective.algorithm", "Defeat the Algorithm", {})
		STEP_VICTORY:
			return GameText.text("squad.objective.victory", "Cleanup complete", {})
		STEP_FAILED:
			return GameText.text("squad.objective.failed", "Squad wiped out", {})
	return ""


## Panel label for one of PANEL_STEPS without live progress.
static func panel_text(for_step: StringName) -> String:
	match for_step:
		STEP_FIND:
			return GameText.text("squad.objective.panel_find", "Find the teleporter", {})
		STEP_CHARGE:
			return GameText.text("squad.objective.panel_charge", "Activate and defend", {})
		STEP_GUARDIAN:
			return GameText.text("squad.objective.panel_guardian", "Defeat the guardian", {})
	return text_for(for_step)


func _mark_done_before(new_step: StringName) -> void:
	var index: int = PANEL_STEPS.find(new_step)
	if new_step == STEP_ENTER:
		index = PANEL_STEPS.size()
	for i in maxi(index, 0):
		if not done_steps.has(PANEL_STEPS[i]):
			done_steps.append(PANEL_STEPS[i])
