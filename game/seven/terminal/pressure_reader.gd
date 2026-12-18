extends MeshInstance3D
## A local projection of the physical relay or valve. The machine still owns
## the turn, engagement, pause and checkpoint values. No synthetic fill tween.

enum Indicator {
	STANDBY,
	AVAILABLE,
	STARTED,
}

## Leave empty for the unbound inspection scene. Its shader uniforms stay editable.
@export var mission_path: NodePath
@export var replaced_parts: Array[NodePath] = []
@export_range(0.8, 3.0, 0.01) var sweep_seconds: float = 1.55
@export var enabled: bool = true:
	set(value):
		if value != enabled:
			enabled = value
			if is_node_ready() and not mission_path.is_empty():
				_apply()

var _parts: Dictionary[Node3D, bool] = {}
var _indicator: int = -1
var _progress: float = -1.0
var _sweep: float = 0.0
@onready var _face: ShaderMaterial = material_override as ShaderMaterial
@onready var _mission: Node = null if mission_path.is_empty() else get_node_or_null(mission_path)
@onready var _relay: RelayConsole = get_parent() as RelayConsole
@onready var _valve: FoundryValve = get_parent() as FoundryValve


func _ready() -> void:
	if mission_path.is_empty():
		set_process(false)
		return
	_apply()


func _process(delta: float) -> void:
	var started: bool = _relay.started if _relay != null else (_valve.started or _valve.opened)
	# A mission can start a cut in the very frame it completes a valve.
	# Latch that exact final value, but never advance a sweep under a menu.
	var frozen: bool = get_tree().paused
	if frozen and not started and _indicator != Indicator.STARTED and _indicator >= 0:
		return
	var reading: float = _relay.progress if _relay != null else _valve.progress
	var signal_id: int = Indicator.STANDBY
	if started:
		signal_id = Indicator.STARTED
	elif not frozen and _available():
		signal_id = Indicator.AVAILABLE
	if signal_id != _indicator:
		_indicator = signal_id
		_face.set_shader_parameter(&"indicator", _indicator)
		_sweep = 0.0
		_face.set_shader_parameter(&"convergence", _sweep)
	if signal_id == Indicator.AVAILABLE:
		_sweep = fposmod(_sweep + delta / sweep_seconds, 1.0)
		_face.set_shader_parameter(&"convergence", _sweep)
	var q: float = clampf(reading, 0.0, 1.0) if started else 0.0
	if q != _progress:
		_progress = q
		_face.set_shader_parameter(&"progress", q)


func _exit_tree() -> void:
	_restore()
	request_ready()


func set_enabled(active: bool) -> void:
	enabled = active


func show_mask(mode: int) -> void:
	_face.set_shader_parameter(&"alloy_preview", clampi(mode, 0, 5) if enabled else 0)


func _apply() -> void:
	_restore()
	visible = enabled and _mission != null and (_relay != null or _valve != null)
	set_process(visible)
	if not visible:
		show_mask(0)
		return
	for path: NodePath in replaced_parts:
		var original: Node3D = get_node_or_null(path) as Node3D
		if original != null:
			_parts[original] = original.visible
			original.hide()
	_indicator = -1
	_progress = -1.0
	# Children enter first. The initial process samples after the machine's
	# onready links exist and before its first visible frame.
	if get_parent().is_node_ready():
		_process(0.0)


func _restore() -> void:
	for original: Node3D in _parts:
		if is_instance_valid(original):
			original.visible = _parts[original]
	_parts.clear()


func _available() -> bool:
	var actor: FpsPlayer = _mission.get(&"player") as FpsPlayer
	if not is_instance_valid(actor) or not actor.alive:
		return false
	if _relay != null:
		# The relay itself still offers a prompt before the north bank is clear.
		# Mirror the mission's actual acceptance predicate, including queued waves.
		return (
				_mission.get(&"phase") == &"relay"
				and _relay.in_reach(actor)
				and bool(_mission.call(&"_north_clear"))
		)
	# FieldValve owns the floor and second-route gates. Its hold radius is
	# deliberately larger than its initial interaction radius.
	if not bool(_valve.call(&"_available")):
		return false
	var offset: Vector3 = actor.global_position - _valve.global_position
	return Vector2(offset.x, offset.z).length_squared() <= _valve.interact_radius ** 2
