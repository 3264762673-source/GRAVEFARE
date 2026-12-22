class_name D54LeverSwitch
extends StaticBody3D
## Shared D-54 E-interact lever (bridge gates, sluices, rail switches). M1 owns it; M2-M5 reuse it.
##
## Instance `res://game/d54/common/LeverSwitch.tscn` and connect `pulled`. The player presses E
## while looking at it (ray, group `interactable`) or while standing within `interact_radius` and
## roughly facing it (group `proximity_interactable`, same rule as the V2 relay console).
##
## Interface (other cards rely on it; keep it stable):
##   signal pulled()               emitted once per use, when the arm starts to move.
##   var used: bool                true after a pull (or `mark_used()`); a used lever ignores E.
##   var enabled: bool             false = locked: E does nothing (lamp dark amber); the prompt is
##                                 `locked_prompt_*` (empty by default = no prompt).
##   interact(actor) -> bool       FpsPlayer only; false when used, disabled or not a player.
##   interact_prompt() -> String   localized prompt, "" when it cannot be pulled.
##   aim_point() -> Vector3        where markers / auto-aim should point (the handle).
##   reset_lever()                 back to up / unused, no signal (fresh run or checkpoint before it).
##   mark_used()                   snap to down / used, no signal (checkpoint restore after it).
##   set_enabled(value)            lock or unlock without changing `used`.
## Visuals: the arm swings from `up_angle` to `down_angle` over `pull_seconds`; the lamp goes
## red (ready) -> green (used); a clunk plays on pull. Repeated E after use has no side effect.

signal pulled()

## Prompt text (key + Chinese default). Override per lever, e.g. "d54.m1.prompt.bridge_lever".
@export var prompt_key: String = "d54.common.prompt.lever"
@export var prompt_default: String = "Pull lever"
## Prompt while locked (`enabled == false`), e.g. "clear the room first". Empty = no prompt.
@export var locked_prompt_key: String = ""
@export var locked_prompt_default: String = ""
## Standing this close (metres, flat) and roughly facing the lever is enough for E.
@export var interact_radius: float = 2.6
## Arm swing (degrees about the local X axis) and duration.
@export var up_angle: float = -50.0
@export var down_angle: float = 50.0
@export var pull_seconds: float = 0.45
@export var enabled: bool = true
@export var ready_color: Color = Color(1.0, 0.22, 0.12)
@export var used_color: Color = Color(0.3, 1.0, 0.45)
@export var locked_color: Color = Color(0.35, 0.22, 0.08)

var used: bool = false
var _swing_t: float = -1.0

@onready var _arm: Node3D = get_node_or_null("Arm") as Node3D
@onready var _lamp_mesh: MeshInstance3D = get_node_or_null("Lamp") as MeshInstance3D
@onready var _lamp_light: OmniLight3D = get_node_or_null("LampLight") as OmniLight3D
@onready var _clunk: AudioStreamPlayer3D = get_node_or_null("Clunk") as AudioStreamPlayer3D


func _ready() -> void:
	add_to_group(&"interactable")
	add_to_group(&"proximity_interactable")
	add_to_group(&"d54_lever")
	set_process(false)
	_apply_arm(0.0)
	_refresh()


func interact(actor: Node) -> bool:
	if used or not enabled or not actor is FpsPlayer:
		return false
	used = true
	_swing_t = 0.0
	set_process(true)
	if _clunk != null and _clunk.stream != null and is_inside_tree():
		_clunk.play()
	_refresh()
	pulled.emit()
	return true


func interact_prompt() -> String:
	if used:
		return ""
	if not enabled:
		if locked_prompt_default.is_empty():
			return ""
		return GameText.text(locked_prompt_key, locked_prompt_default, {})
	return GameText.text(prompt_key, prompt_default, {})


func aim_point() -> Vector3:
	if _arm != null:
		return _arm.global_position + global_basis.y * 0.55
	return global_position + Vector3(0, 1.3, 0)


## Fresh lever: arm up, unused. Emits nothing.
func reset_lever() -> void:
	used = false
	_swing_t = -1.0
	set_process(false)
	_apply_arm(0.0)
	_refresh()


## Checkpoint restore after the pull: arm down, used. Emits nothing.
func mark_used() -> void:
	used = true
	_swing_t = -1.0
	set_process(false)
	_apply_arm(1.0)
	_refresh()


func set_enabled(value: bool) -> void:
	enabled = value
	_refresh()


## 0 = up, 1 = down (for checks).
func arm_progress() -> float:
	if _arm == null:
		return 1.0 if used else 0.0
	var span := down_angle - up_angle
	if is_zero_approx(span):
		return 1.0 if used else 0.0
	return clampf((rad_to_deg(_arm.rotation.x) - up_angle) / span, 0.0, 1.0)


func _process(delta: float) -> void:
	if _swing_t < 0.0:
		set_process(false)
		return
	_swing_t += delta
	var t := 1.0 if pull_seconds <= 0.0 else clampf(_swing_t / pull_seconds, 0.0, 1.0)
	_apply_arm(t * t * (3.0 - 2.0 * t))
	if t >= 1.0:
		_swing_t = -1.0
		set_process(false)


func _apply_arm(t: float) -> void:
	if _arm != null:
		_arm.rotation.x = deg_to_rad(lerpf(up_angle, down_angle, t))


func _refresh() -> void:
	if not is_node_ready():
		return
	var color := ready_color
	if used:
		color = used_color
	elif not enabled:
		color = locked_color
	if _lamp_mesh != null:
		var mat := _lamp_mesh.material_override as StandardMaterial3D
		if mat != null:
			mat.albedo_color = color
			mat.emission = color
	if _lamp_light != null:
		_lamp_light.light_color = color
		_lamp_light.light_energy = 0.15 if (not enabled and not used) else 0.9
