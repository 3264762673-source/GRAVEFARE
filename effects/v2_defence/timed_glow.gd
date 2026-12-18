extends Node3D
## D40-FX state glow attached to a moving node: the bloater's swelling core (grows and pulses
## faster over `seconds`) and the winged xeno's dive streak (emits while the owner keeps diving).
## Frees itself when the time is up, when the owner hides (death) or leaves the tree.

## &"swell" or &"streak".
@export var mode: StringName = &"swell"
@export var tail: float = 0.35

var _seconds: float = 0.8
var _age: float = 0.0
var _owner_enemy: Node3D
var _base_scale: Vector3 = Vector3.ONE

@onready var _core: MeshInstance3D = get_node_or_null(^"Core") as MeshInstance3D
@onready var _light: OmniLight3D = get_node_or_null(^"Light") as OmniLight3D
@onready var _trail: CPUParticles3D = get_node_or_null(^"Trail") as CPUParticles3D


func _ready() -> void:
	if _core != null:
		_base_scale = _core.scale
		var mat := _core.get_surface_override_material(0)
		if mat != null:
			_core.set_surface_override_material(0, mat.duplicate())
	set_process(false)


## Swell: `arg` = seconds until the burst. Streak: `arg` = the diving enemy.
func play(arg: Variant) -> void:
	if mode == &"swell":
		_seconds = float(arg)
	else:
		_owner_enemy = arg as Node3D
		_seconds = 1.6
		if _trail != null:
			_trail.emitting = true
	_age = 0.0
	set_process(true)


func _process(delta: float) -> void:
	_age += delta
	var parent := get_parent() as Node3D
	if parent == null or not parent.is_visible_in_tree():
		queue_free()
		return
	if mode == &"swell":
		var t := clampf(_age / maxf(_seconds, 0.05), 0.0, 1.0)
		var pulse := 0.5 + 0.5 * sin(_age * lerpf(10.0, 38.0, t))
		if _core != null:
			_core.scale = _base_scale * lerpf(0.5, 1.5, t) * (0.9 + 0.2 * pulse)
			var mat := _core.get_surface_override_material(0) as StandardMaterial3D
			if mat != null:
				mat.albedo_color.a = lerpf(0.35, 0.9, t) * (0.7 + 0.3 * pulse)
		if _light != null:
			_light.light_energy = lerpf(0.6, 3.5, t) * (0.7 + 0.3 * pulse)
		if _age >= _seconds + 0.1:
			queue_free()
		return
	var diving := (
			_owner_enemy != null
			and is_instance_valid(_owner_enemy)
			and &"state" in _owner_enemy
			and StringName(str(_owner_enemy.get(&"state"))) in [&"lunge", &"attack"]
	)
	if _trail != null and _trail.emitting and (not diving or _age > _seconds):
		_trail.emitting = false
		_age = maxf(_age, _seconds)
	if _trail != null and not _trail.emitting and _age > _seconds + tail:
		queue_free()
