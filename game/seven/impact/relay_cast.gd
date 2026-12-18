extends Node
## One local input owner for the two field chapters. Releasing hands off to
## a pooled world actor. Menu transitions clear only uncommitted input.
signal released(at: Vector3)
signal reflected(at: Vector3, material: StringName, weight: float)
signal scanned(at: Vector3, targets: Array[Node3D])

@export_range(2.0, 10.0, 0.25) var recharge_seconds: float = 5.0
@export var enabled: bool = true
var cooldown: float = 0.0
var _owner: StringName = &""
var _forbidden: bool = false
var _available: bool = false
var _in_field: bool = false

@onready var hand: Node3D = $HandOff
@onready var lamp: CharacterBody3D = $Lumen
@onready var ledger: Node = $Log
@onready var _game: Node = get_parent()
@onready var _wearer: Node = get_node("../Player")
@onready var _pad: Control = get_node("../HudLayer/TouchControls")
@onready var _settings: Node = get_node("../GameSettings")


func _ready() -> void:
	_settings.changed.connect(_signal_setting)
	_pad.capsule_hold.connect(_hold.bind(&"pad"))
	lamp.lit.connect(_pulse)
	lamp.bounced.connect(_bounce)
	CombatEvents.level_started.connect(_begin)
	CombatEvents.player_died.connect(_dismiss)
	CombatEvents.weapon_switched.connect(_dismiss)
	CombatEvents.execution_started.connect(_execution)
	get_viewport().size_changed.connect(cancel)
	set_process(false)
	set_process_unhandled_input(false)


func _signal_strength() -> float:
	return clampf(_settings.flash_strength, 0.0, 1.0) if _settings.impact_detail else 0.0


func _signal_setting(key: StringName) -> void:
	if key == &"flash_strength" or key == &"impact_detail":
		lamp.reduce_signal(_signal_strength())
		hand.reduce_signal(_signal_strength())


func _process(delta: float) -> void:
	var prior: float = cooldown
	cooldown = maxf(0.0, cooldown - delta)
	var ready_now: bool = cooldown <= 0.0 and not lamp.airborne and _allowed()
	if not ready_now and _owner != &"":
		cancel()
	if ready_now != _available or cooldown != prior:
		_available = ready_now
		_pad.set_capsule_ready(_available, cooldown, recharge_seconds)


func _begin(_id: StringName, _chapter: int) -> void:
	cancel()
	hand.clear()
	lamp.clear()
	cooldown = 0.0
	_in_field = _wearer.field_mode
	set_process(_in_field)
	set_process_unhandled_input(_in_field)
	_available = false
	_pad.set_capsule_ready(false)


func _dismiss(_id: StringName) -> void:
	cancel()


func _execution(_target: Node3D) -> void:
	cancel()


func cancel() -> void:
	if _owner == &"":
		return
	_owner = &""
	_forbidden = false
	ledger.relay(&"cancel", _wearer.eye_position(), _wearer.forward_dir())
	hand.clear()


func _notification(what: int) -> void:
	if (
			what
			in [
				NOTIFICATION_APPLICATION_FOCUS_OUT,
				NOTIFICATION_WM_WINDOW_FOCUS_OUT,
				NOTIFICATION_PAUSED,
				NOTIFICATION_APPLICATION_PAUSED,
			]
			and is_node_ready()
	):
		cancel()
		hand.clear()


func _allowed() -> bool:
	if not _in_field or not enabled or get_tree().paused or not _wearer.alive or _wearer.locked:
		return false
	if _game.desktop_input.blocked or not _game.gameplay_hud_visible():
		return false
	var entry: Node = get_tree().current_scene
	return (
			entry == null
			or not entry.has_method(&"gameplay_input_blocked")
			or not entry.call(&"gameplay_input_blocked")
	)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo() or not event.is_action(&"capsule"):
		return
	if _allowed() or _owner == &"key":
		_hold(event.is_pressed(), event.is_canceled(), &"key")
		get_viewport().set_input_as_handled()


func _hold(active: bool, abort: bool, source: StringName) -> void:
	if _owner != &"" and _owner != source:
		return
	if not _allowed() or cooldown > 0.0 or lamp.airborne:
		cancel()
		return
	if active:
		if _owner == &"":
			_owner = source
			ledger.relay(&"preview", _wearer.eye_position(), _wearer.forward_dir())
		_forbidden = abort
		hand.grip(_wearer, abort, _signal_strength())
	elif _owner == source:
		if abort or _forbidden:
			cancel()
		else:
			_release()


func _release() -> void:
	_owner = &""
	var start: Transform3D = hand.let_go()
	var direction: Vector3 = -_wearer.head.global_basis.z
	lamp.release(start, _wearer.eye_position(), direction, hand.signal_strength)
	ledger.relay(&"released", lamp.global_position, direction)
	cooldown = recharge_seconds
	_available = false
	_pad.set_capsule_ready(false, cooldown, recharge_seconds)
	_pad.pulse_feedback(14, 0.25, 1)
	_wearer.camera.field_pulse.request(Vector2.UP, 0.11, 0.11)
	released.emit(lamp.global_position)


func _bounce(
		at: Vector3,
		normal: Vector3,
		material: StringName,
		weight: float,
		other: Object
) -> void:
	ledger.relay(&"bounce", at, normal, material, other)
	reflected.emit(at, material, weight)


func _pulse(at: Vector3) -> void:
	var targets: Array[Node3D] = []
	var space: PhysicsDirectSpaceState3D = lamp.get_world_3d().direct_space_state
	var reach: float = lamp.reveal_radius
	for enemy: Node in get_tree().get_nodes_in_group(&"enemy"):
		if not enemy is Node3D or not enemy.has_method(&"is_hittable") or not enemy.is_hittable():
			continue
		var aim: Vector3 = enemy.aim_point()
		if at.distance_squared_to(aim) > reach * reach:
			continue
		var query := PhysicsRayQueryParameters3D.create(at, aim, 1)
		if space.intersect_ray(query).is_empty():
			targets.append(enemy)
			ledger.relay(&"mark", aim, at.direction_to(aim), &"", enemy)
	ledger.relay(&"pulse", at, _wearer.eye_position().direction_to(at))
	scanned.emit(at, targets)
	if _wearer.eye_position().distance_squared_to(at) < 36.0:
		_pad.pulse_feedback(42, 0.68, 6)
	var blast: Node = _game.level.get_node_or_null("GreyBlast")
	if blast != null and _game.settings.impact_detail:
		blast.prime_pulse(at, _game.settings.flash_strength)
	CombatEvents.explosion.emit(at, reach)
