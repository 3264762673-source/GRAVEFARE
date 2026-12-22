extends Node3D
## Presentation only. Sample the same clocks as the gauntlet so a swap,
## cancelled reload or camera handoff can restore the closed pose immediately.

@onready var _hinge := get_node_or_null(^"Breech") as Node3D
@onready var _left := get_node_or_null(^"Breech/ShellLeft") as Node3D
@onready var _right := get_node_or_null(^"Breech/ShellRight") as Node3D
@onready var _cylinder := get_node_or_null(^"Cylinder") as Node3D
@onready var _yoke := get_node_or_null(^"Yoke") as Node3D
@onready var _cassette := get_node_or_null(^"Magazine") as Node3D if has_meta(&"crown_loader") else null

var _light: ShaderMaterial
var _last_heat := -1.0
var _cylinder_rest: Vector3
var _shell_rest: float
var _cassette_rest: Vector3
var _loading: bool


func _ready() -> void:
	if _hinge != null:
		_shell_rest = _left.position.z
	if _cylinder != null:
		_cylinder_rest = _cylinder.position
	if _cassette != null:
		_cassette_rest = _cassette.position
	var strip := get_node_or_null(^"HeatStrip") as MeshInstance3D
	if strip == null:
		strip = get_node_or_null(^"GlowSpine") as MeshInstance3D
	if strip != null:
		_light = strip.material_override as ShaderMaterial


func sample_fittings(elapsed: float, duration: float, empty: bool, heat: float) -> void:
	if _light != null and not is_equal_approx(heat, _last_heat):
		_last_heat = heat
		_light.set_shader_parameter(&"heat", heat)
	if elapsed < 0.0 and not _loading:
		return
	_loading = elapsed >= 0.0
	var k := clampf(elapsed / maxf(duration, 0.1), 0.0, 1.0)
	if _hinge != null:
		# The last part of the per-shell clock is the return to the grip.
		var open := smoothstep(0.0, 0.18, k) - smoothstep(0.58, 0.75 if empty else 0.67, k)
		_hinge.rotation.x = -0.56 * open
		_left.position.z = _shell_rest + 0.038 * (smoothstep(0.08, 0.21, k) - smoothstep(0.33, 0.45, k))
		var second := smoothstep(0.14, 0.29, k) - smoothstep(0.51, 0.63, k)
		_right.position.z = _shell_rest + (0.036 * second if empty else 0.0)
	if _cylinder != null:
		# Leave rotation.z to the existing six-step indexing animation.
		var lift := smoothstep(0.03, 0.26, k) - smoothstep(0.65, 0.87, k)
		_yoke.rotation.z = 1.34 * lift
		_cylinder.position = _yoke.position + _yoke.basis * (_cylinder_rest - _yoke.position)
	if _cassette != null:
		var out := smoothstep(0.04, 0.37, k) - smoothstep(0.47, 0.82, k)
		# Turn about the visible brass hinge. The inherited socket itself
		# is near the nose, well forward of the service hatch.
		var pivot := Vector3(0.031, 0.166, -0.084) - _cassette_rest
		_cassette.rotation.z = -1.37 * out
		_cassette.position = _cassette_rest + pivot - _cassette.basis * pivot
