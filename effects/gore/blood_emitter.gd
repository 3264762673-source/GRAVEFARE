class_name GoreBloodEmitter
extends CPUParticles3D
## One pooled blood emitter slot (one-shot, world space). GoreFX configures it from a
## GoreSprayPreset and fires it; the slot counts as active until its particles end.
## CPUParticles3D is used because it renders in the Compatibility renderer and on Web.

## Monotonic serial of the last fire; GoreFX recycles the lowest (oldest) one.
var serial: int = 0
## Node followed while emitting (wound spurts); cleared when it disappears.
var follow: Node3D = null
var follow_offset: Vector3 = Vector3.ZERO

var _busy_until: float = -1.0
var _clock: float = 0.0
var _base_speed: float = 1.0
var _held: bool = false


func _ready() -> void:
	one_shot = true
	emitting = false
	local_coords = false
	fixed_fps = 0
	_base_speed = speed_scale


func _process(delta: float) -> void:
	if not _held:
		_clock += delta
	if follow != null:
		if is_instance_valid(follow) and follow.is_inside_tree():
			global_position = follow.global_position + follow_offset
		else:
			follow = null
	if _busy_until >= 0.0 and _clock >= _busy_until:
		_busy_until = -1.0
		follow = null
		emitting = false
		visible = false
		set_process(false)


## True while particles of the last trigger may still be visible.
func is_active() -> bool:
	return _busy_until >= 0.0


## Starts the configured emission at the slot's current transform.
func fire(busy_seconds: float, fire_serial: int) -> void:
	serial = fire_serial
	visible = true
	_clock = 0.0
	_busy_until = busy_seconds
	speed_scale = 0.0 if _held else _base_speed
	set_process(true)
	restart()


## Stops the slot immediately and hides any remaining particles.
func kill() -> void:
	_busy_until = -1.0
	follow = null
	emitting = false
	visible = false
	set_process(false)


## Presentation hold (T2 effects freeze): stops particle motion without ending it.
func set_held(value: bool) -> void:
	_held = value
	speed_scale = 0.0 if value else _base_speed
