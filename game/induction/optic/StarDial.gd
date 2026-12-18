extends Node3D
## A clockwork constellation. The rig owns recoil and cell travel.
## Reading these animated transforms also handles cancelled reloads.

@export_range(0.0, 1.0) var drift: float = 0.23
@export_range(0.0, 2.0) var impulse_turn: float = 0.83
@export_range(0.0, 0.01) var float_height: float = 0.003
@export_range(0.04, 0.12) var fold_distance: float = 0.096
@export var compact_shift: Vector3 = Vector3(-0.061, -0.041, 0.027)
@export_range(0.5, 1.0) var compact_scale: float = 0.68
@onready var _orbit: MeshInstance3D = $Slide/Orrery
@onready var _star: MeshInstance3D = $Slide/Core
@onready var _cradle: MeshInstance3D = $Reliquary
@onready var _material: ShaderMaterial = _orbit.material_override as ShaderMaterial
@onready var _origin: Vector3 = _star.position
@onready var _home: Vector3 = $Magazine.position
@onready var _ring_pitch: float = _orbit.rotation.x

var _camera: Camera3D
var _angle: float = 0.0
var _drift_cycle: float = 0.0
var _flash: float = 0.0
var _settings: Node
var _pulse: float = 0.0
var _issued: int = -1
var _prior_scale: float = 1.0
var _charge: float = 1.0
var _pivot: Vector3


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	var ancestor: Node = get_parent()
	while ancestor != null and not ancestor is Camera3D:
		ancestor = ancestor.get_parent()
	if ancestor != null and ancestor.has_method(&"aim_amount"):
		_camera = ancestor as Camera3D
	var game: Node = find_parent("GameRoot")
	if game != null:
		_settings = game.get_node_or_null(^"GameSettings")
		if _settings != null:
			_settings.changed.connect(_changed)
	get_viewport().size_changed.connect(_frame_dial)
	_frame_dial()
	get_node("/root/CombatEvents").weapon_fired.connect(_on_discharge)


func _frame_dial() -> void:
	# The near-field ornament floats to the side of its cradle on 16:9.
	# Keep both thumb slots and the line of sight clear on a narrow canvas.
	var size: Vector2 = get_viewport().get_visible_rect().size
	var compact: float = 1.0 - smoothstep(1.78, 2.16, size.aspect())
	_pivot = _origin + compact_shift * compact
	var extent: Vector3 = Vector3.ONE * lerpf(1.0, compact_scale, compact)
	_orbit.scale = extent
	_star.scale = extent


func _on_discharge(weapon: StringName, _location: Transform3D) -> void:
	if weapon == &"rail" and is_visible_in_tree() and not is_queued_for_deletion():
		_flash = 1.0
		_issued = Engine.get_process_frames()
		_prior_scale = Engine.time_scale
		_pulse = _settings.flash_strength if _settings != null else 1.0


func _process(delta: float) -> void:
	# Integrate the impulse analytically, so the turn finishes in the same
	# orientation on a 30 Hz device as it does in a high-refresh viewport.
	var decay: float = exp(-9.0 * delta)
	var distance: float = _home.y - $Magazine.position.y
	_charge = 1.0 - smoothstep(0.002, 0.08, distance)
	_angle = fposmod(_angle + delta * drift * _charge + _flash * (1.0 - decay) * impulse_turn, TAU)
	_flash *= decay
	_drift_cycle = fposmod(_drift_cycle + delta * 2.4, TAU)
	# The physical dial folds into the case as its image fills the HUD. Only
	# decorative meshes move. Keep the original rig's named sockets intact.
	var focus: float = _camera.call(&"aim_amount") if is_instance_valid(_camera) else 0.0
	var folded: float = smoothstep(0.01, 0.72, focus)
	_orbit.rotation.x = _ring_pitch - 1.28 * folded
	_orbit.rotation.z = _angle
	_orbit.position = _pivot.lerp(_origin - Vector3.UP * fold_distance, folded)
	_orbit.visible = folded < 0.998
	_star.visible = _orbit.visible
	_star.position = _orbit.position + Vector3.UP * float_height * _charge * sin(_drift_cycle)
	_star.rotation.y = 0.58 * sin(_drift_cycle) - 0.4 + _flash * 0.31
	_star.rotation.z = -0.16 * sin(_drift_cycle) - _flash
	_cradle.position.y = -0.14 * smoothstep(0.08, 1.0, focus)
	# The cell and dial still follow the mechanical clock, even when muted.
	# Only the luminous impulse uses the preceding display interval.
	if _pulse > 0.0:
		if _issued != Engine.get_process_frames():
			_pulse *= exp(-9.0 * delta / maxf(0.001, _prior_scale))
		_prior_scale = Engine.time_scale
		if _pulse < 0.002 or not _star.is_visible_in_tree() or is_queued_for_deletion():
			_pulse = 0.0
		if _settings != null:
			_pulse = minf(_pulse, _settings.flash_strength)
	_material.set_shader_parameter(&"pulse", _pulse)
	_material.set_shader_parameter(&"charge", _charge)
	_material.set_shader_parameter(&"phase", _drift_cycle / TAU)


func _changed(key: StringName) -> void:
	if key == &"flash_strength":
		_pulse = minf(_pulse, _settings.flash_strength)
		_material.set_shader_parameter(&"pulse", _pulse)


func _notification(what: int) -> void:
	if is_node_ready() and what in [
		NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT,
	]:
		_pulse = 0.0
		_material.set_shader_parameter(&"pulse", 0.0)
