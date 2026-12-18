extends Node
## Local combat flight recorder. It never holds an actor reference in its ring.
## A contact is logged from hit_landed only, after the outcome has been applied.
const Surface = preload("res://game/induction/impact_surface.gd")
const LIMIT: int = 192

var _slots: Array[Dictionary] = []
var _next: int = 0
var _sequence: int = 0
var _serial: int = 0
var _attacks: Dictionary[StringName, int] = {}
var _reload: int = 0
var _relay: int = 0
var _swing: int = 0
var _enabled: bool = false

@onready var _player: Node = get_node("../../Player")


func _ready() -> void:
	CombatEvents.level_started.connect(_start)
	CombatEvents.weapon_fired.connect(_shot)
	CombatEvents.melee_swung.connect(_begin_sweep)
	CombatEvents.hit_landed.connect(_arrival)
	CombatEvents.surface_hit.connect(_surface_hit)
	CombatEvents.weapon_switched.connect(_swap)
	CombatEvents.reload_started.connect(_loading)
	CombatEvents.reload_step.connect(_step)
	CombatEvents.reload_finished.connect(_loaded)
	CombatEvents.player_damaged.connect(_damaged)
	CombatEvents.dry_fire.connect(_empty)
	CombatEvents.execution_started.connect(_finisher)


func _start(_level: StringName, _chapter: int) -> void:
	_slots.clear()
	_next = 0
	_attacks.clear()
	_relay = 0
	_reload = 0
	_swing = 0
	_enabled = _player.field_mode


func snapshot() -> Array[Dictionary]:
	if _slots.size() < LIMIT:
		return _slots.duplicate(true)
	var out: Array[Dictionary] = _slots.slice(_next)
	out.append_array(_slots.slice(0, _next))
	return out.duplicate(true)


func _record(
		action: int,
		name_id: StringName,
		phase: StringName,
		at: Vector3,
		direction: Vector3,
		material: StringName = &"",
		result: StringName = &"",
		target: Object = null,
		amount: float = 0.0
) -> void:
	_sequence += 1
	var row: Dictionary = {
		"seq": _sequence,
		"action": action,
		"kind": name_id,
		"phase": phase,
		"frame": Engine.get_physics_frames(),
		"us": Time.get_ticks_usec(),
		"target": target.get_instance_id() if is_instance_valid(target) else 0,
		"position": at,
		"direction": direction,
		"material": material,
		"result": result,
		"amount": amount,
	}
	if _slots.size() < LIMIT:
		_slots.append(row)
	else:
		_slots[_next] = row
	_next = (_next + 1) % LIMIT


func _fresh() -> int:
	_serial += 1
	return _serial


func _begin_sweep(id: StringName) -> void:
	if _enabled:
		_swing = _fresh()
		_attacks[id] = _swing
		_record(_swing, id, &"windup", _player.eye_position(), _player.forward_dir())


func _shot(id: StringName, at: Transform3D) -> void:
	if _enabled:
		_attacks[id] = _fresh()
		_record(
				_attacks[id],
				id,
				&"fired",
				at.origin,
				_player.forward_dir(),
				&"",
				&"rounds",
				null,
				_player.weapons.rounds()
		)


func _empty(id: StringName) -> void:
	if _enabled:
		_record(_fresh(), id, &"empty", _player.eye_position(), _player.forward_dir())


func _arrival(info: HitInfo) -> void:
	if not _enabled or info.attacker != _player:
		return
	var action: int = _attacks.get(info.weapon_id, 0)
	if info.is_melee and _swing != 0:
		action = _swing
	if action == 0:
		action = _fresh()
	_record(
			action,
			info.weapon_id,
			&"contact",
			info.position,
			info.direction,
			Surface.for_hit(info),
			&"kill" if info.killed else &"hit",
			info.target,
			info.damage
	)


func _surface_hit(at: Vector3, normal: Vector3, id: StringName, collider: Object) -> void:
	if _enabled:
		var action: int = _attacks.get(id, 0)
		_record(
				action if action else _fresh(),
				id,
				&"surface",
				at,
				normal,
				Surface.read(collider),
				&"contact",
				collider
		)


func _finisher(enemy: Node3D) -> void:
	if _enabled:
		_swing = _fresh()
		_record(
				_swing,
				&"execution",
				&"windup",
				_player.eye_position(),
				_player.forward_dir(),
				&"",
				&"",
				enemy
		)


func _swap(id: StringName) -> void:
	if _enabled:
		_reload = 0
		_swing = 0
		_record(_fresh(), id, &"equip", _player.eye_position(), _player.forward_dir())


func _loading(id: StringName, _empty_mag: bool) -> void:
	if _enabled:
		_reload = _fresh()
		_step(id, &"reload")


func _step(id: StringName, phase: StringName) -> void:
	if _enabled and _reload:
		_record(
				_reload,
				id,
				phase,
				_player.eye_position(),
				_player.forward_dir(),
				&"",
				&"rounds",
				null,
				_player.weapons.rounds()
		)


func _loaded(id: StringName) -> void:
	if _enabled:
		_step(id, &"ready")
		_reload = 0


func _damaged(_total: float, source: Vector3, id: StringName) -> void:
	if not _enabled:
		return
	var action: int = _fresh()
	if _player.armor_loss > 0.0:
		var result: StringName = &"break" if _player.shell_broken else &"absorbed"
		_record(
				action,
				id,
				&"hurt",
				_player.global_position,
				source,
				&"plate",
				result,
				_player,
				_player.armor_loss
		)
	if _player.health_loss > 0.0:
		_record(
				action,
				id,
				&"hurt",
				_player.global_position,
				source,
				&"body",
				&"health",
				_player,
				_player.health_loss
		)


func relay(
		phase: StringName,
		point: Vector3,
		direction: Vector3,
		material: StringName = &"",
		target: Object = null
) -> void:
	if not _enabled:
		return
	if phase == &"preview":
		_relay = _fresh()
	if _relay == 0:
		return
	_record(_relay, &"relay", phase, point, direction, material, phase, target)
	if phase == &"cancel" or phase == &"pulse":
		_relay = 0
