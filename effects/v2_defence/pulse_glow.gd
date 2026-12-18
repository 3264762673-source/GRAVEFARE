extends Node3D
## D40-FX steady state glow (boss back plates): pulses the `Light` and `Glow*` sprite alpha at
## `pulse_hz`, and hides with the owner (dead / hidden enemies leave no glow behind).

@export var pulse_hz: float = 0.8
@export var light_energy: float = 1.6
@export var min_alpha: float = 0.35
@export var max_alpha: float = 0.8

var _time: float = 0.0
var _mats: Array[StandardMaterial3D] = []

@onready var _light: OmniLight3D = get_node_or_null(^"Light") as OmniLight3D


func _ready() -> void:
	for child in get_children():
		var mi := child as MeshInstance3D
		if mi != null and String(mi.name).begins_with("Glow"):
			var mat := mi.get_surface_override_material(0) as StandardMaterial3D
			if mat != null:
				mat = mat.duplicate() as StandardMaterial3D
				mi.set_surface_override_material(0, mat)
				_mats.append(mat)


func _process(delta: float) -> void:
	var parent := get_parent() as Node3D
	if (
			parent == null
			or not parent.is_visible_in_tree()
			or (parent.has_method(&"is_alive") and not bool(parent.call(&"is_alive")))
	):
		visible = false
		return
	visible = true
	_time += delta
	var k := 0.5 + 0.5 * sin(_time * TAU * pulse_hz)
	if _light != null:
		_light.light_energy = light_energy * lerpf(0.6, 1.0, k)
	for mat in _mats:
		mat.albedo_color.a = lerpf(min_alpha, max_alpha, k)
