extends Node3D
## One short, non-colliding continuation of the last pose of a staged
## execution. The spent host remains disabled. Only this display instance
## borrows its skin and uses the two closed halves of the shoulder assembly.

@export_range(0.01, 0.09, 0.001) var release: float = 0.052
@export_range(0.12, 0.22, 0.001) var first_contact: float = 0.148
@export_range(0.02, 0.10, 0.001) var rebound: float = 0.053
@export_range(0.26, 0.52, 0.005) var duration: float = 0.335
@export_range(0.1, 1.2, 0.01) var travel: float = 0.47
@export_range(0.0, 0.14, 0.01) var hop: float = 0.077

var elapsed: float = 0.0
var takes: int = 0
var _frame: int
var _scale: float
var _host: Node3D
var _plate: Transform3D
var _body: Transform3D
var _mask: Transform3D
var _across: Vector3
var _along: Vector3
var _settings: Node
var _director: EffectsDirector

@onready var _coat: MeshInstance3D = $Coat
@onready var _visor: MeshInstance3D = $Visor
@onready var _port: MeshInstance3D = $Port
@onready var _starboard: MeshInstance3D = $Starboard


func _ready() -> void:
	set_process(false)
	_settings = get_node_or_null(^"../../../../GameSettings")
	if _settings != null:
		_settings.changed.connect(_change)
	_director = EffectsDirector.find(self)
	if _director != null:
		_director.cleared.connect(clear)
		_director.register_provider(&"fragment_frame", _fragment_frame)
	CombatEvents.execution_finished.connect(_confirmed)
	CombatEvents.player_died.connect(clear.unbind(1))
	CombatEvents.level_finished.connect(clear.unbind(1))
	CombatEvents.level_started.connect(clear.unbind(2))


func _process(delta: float) -> void:
	if not is_instance_valid(_host) or _host.visible or _host.is_queued_for_deletion():
		clear()
		return
	if Engine.get_process_frames() != _frame:
		elapsed += delta / maxf(_scale, 0.001)
	_scale = Engine.time_scale
	if elapsed >= duration:
		clear()
	else:
		_pose()


func _exit_tree() -> void:
	if is_instance_valid(_director):
		_director.unregister_provider(&"fragment_frame", _fragment_frame)


## The kill event is deferred by the particle pool. Offer its existing
## pieces the last shoulder line only for this confirmed execution. The
## centre of the shoulders, not the actor's old standing capsule, is live.
func _fragment_frame(info: HitInfo) -> Variant:
	if not visible or not is_instance_valid(_host) or info == null or info.target != _host:
		return null
	var front: Vector3 = (_mask.origin - _plate.origin).slide(Vector3.UP).normalized()
	if front.length_squared() < 0.5:
		front = _along
	var across: Vector3 = front.cross(Vector3.UP).normalized()
	var anchor: Vector3 = _plate.origin
	anchor.y = maxf(_host.global_position.y + 0.27, anchor.y)
	return Transform3D(Basis(across, front, Vector3.UP), anchor)


func _change(key: StringName) -> void:
	if key == &"impact_detail" and not _settings.impact_detail:
		clear()


func _confirmed(enemy: Node3D) -> void:
	if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy == _host:
		return
	if (
			_settings == null
			or not _settings.impact_detail
			or not get_node(^"../..").is_ancestor_of(enemy)
	):
		return
	if (
			enemy.get_meta(&"kind", &"") != &"elite"
			or not enemy.has_method(&"is_alive")
			or enemy.call(&"is_alive")
	):
		return
	var mantle: MeshInstance3D = enemy.get_node_or_null(^"Model/MantleAnchor/Mantle")
	var spurs: MeshInstance3D = enemy.get_node_or_null(^"Model/MantleAnchor/Mantle/Breakwater")
	var face: MeshInstance3D = enemy.get_node_or_null(^"Model/PressureMask/Valve")
	var body: MeshInstance3D = enemy.get_node_or_null(^"Model/Model/Armature/Skeleton3D/char1")
	if mantle == null or spurs == null or face == null or body == null or body.skin == null:
		return
	clear()
	_host = enemy
	_host.tree_exiting.connect(clear, CONNECT_ONE_SHOT)
	_frame = Engine.get_process_frames()
	_scale = Engine.time_scale
	elapsed = 0.0
	takes += 1
	_plate = mantle.global_transform
	_body = body.global_transform
	_mask = face.global_transform
	_across = _plate.basis.x.slide(Vector3.UP).normalized()
	if _across.length_squared() < 0.5:
		_across = enemy.global_basis.x.normalized()
	_along = enemy.global_basis.z.normalized()
	for wing: MeshInstance3D in [_port, _starboard]:
		wing.material_override = mantle.material_override
		var ridge: MeshInstance3D = wing.get_node(^"Spurs")
		ridge.material_override = spurs.material_override
	_visor.mesh = face.mesh
	_visor.material_override = face.material_override
	_coat.mesh = body.mesh
	_coat.skin = body.skin
	_coat.skeleton = _coat.get_path_to(body.get_node(body.skeleton))
	_coat.material_override = body.material_override
	_coat.set_surface_override_material(0, body.get_surface_override_material(0))
	_pose()
	show()
	set_process(true)
	# The stage can finish inside its process callback. Other time owners
	# may still settle before the next delta is computed, even without a GPU.
	_settle.call_deferred()


func _settle() -> void:
	if visible:
		_scale = Engine.time_scale


func _pose() -> void:
	# Keep the original volume for a beat before the floor accepts its weight.
	# The shell splits on the first brass click. The two sides land out of phase.
	var collapse: float = smoothstep(release, first_contact + rebound + 0.027, elapsed)
	_coat.global_transform = _body.translated(Vector3.DOWN * (0.91 * collapse))
	_coat.visible = collapse < 1.0
	var roll: float = smoothstep(release, first_contact + rebound, elapsed)
	var drop: float = smoothstep(first_contact * 0.72, duration, elapsed)
	var pitch := Basis(_across, 0.78 * roll)
	_visor.global_transform = Transform3D(
			pitch * _mask.basis,
			_mask.origin + _along * (roll * 0.19) + _across * (0.12 * roll)
			- Vector3.UP * (drop * 0.96)
	)
	_wing(_port, -1.0, 0.0)
	_wing(_starboard, 1.0, 0.019)


func _wing(wing: MeshInstance3D, side: float, lag: float) -> void:
	var local: float = maxf(0.0, elapsed - lag)
	var air: float = clampf((local - release) / (first_contact - release), 0.0, 1.0)
	var bounce: float = clampf((local - first_contact) / rebound, 0.0, 1.0)
	var skid: float = clampf((local - release) / (duration - release), 0.0, 1.0)
	var rise: float = hop * 4.0 * (air * (1.0 - air) + 0.28 * bounce * (1.0 - bounce))
	var sink: float = smoothstep(first_contact + rebound, duration - lag, local)
	var roll: float = 0.71 * air + 0.23 * sin(PI * bounce) + 0.52 * skid
	var turn: Basis = Basis(_along, side * roll) * Basis(Vector3.UP, side * skid * 0.84)
	var lever: Vector3 = _plate.basis * Vector3(side * 0.54, 0.20, 0.0)
	var shift: Vector3 = _across * side * travel * (2.0 - skid) * skid
	shift += _along * (skid * (0.16 + 0.063 * side))
	shift.y = rise - 0.09 * air - 1.26 * sink
	(
			wing.global_transform
	) = Transform3D(turn * _plate.basis, _plate.origin + lever - turn * lever + shift)


func clear() -> void:
	if is_instance_valid(_host) and _host.tree_exiting.is_connected(clear):
		_host.tree_exiting.disconnect(clear)
	_host = null
	hide()
	set_process(false)
	if _coat.mesh != null:
		_coat.set_surface_override_material(0, null)
		_coat.skeleton = NodePath()
		_coat.mesh = null
		_coat.skin = null
	_visor.mesh = null
	for part: MeshInstance3D in [_port, _starboard, $Port/Spurs, $Starboard/Spurs, _visor, _coat]:
		part.material_override = null
