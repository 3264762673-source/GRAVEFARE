extends Node
## Brief accents on top of the shared combat mix. The world and player own
## every contact, dodge result, armour award and chapter transition.

signal accent(cue: StringName, pitch: float, source: Vector3)

@export var ceiling: AudioEffectHardLimiter
@export var sfx_ceiling: AudioEffectHardLimiter
@export_range(0.12, 0.5) var impact_interval: float = 0.175
@export_range(0.3, 1.0) var armour_interval: float = 0.46
@export_node_path("Node3D") var enemy_root: NodePath = ^"../Enemies"
@export var impacts: Array[AudioStream]
@export var currents: Array[AudioStream]
@export var release: AudioStream
@export var relief: AudioStream
@export var receipt: AudioStream

@onready var _mission: Node = $"../Mission"
@onready var _enemies: Node3D = get_node(enemy_root) as Node3D
@onready var _orders: Node = $"../Orders"
@onready var _turn: Control = $"../Orders/HudLayer/Turn"
@onready var _servo: AudioStreamPlayer = $Ratchet
@onready var _copper: AudioStreamPlayer = $Copper
@onready var _armour: AudioStreamPlayer = $Armour
@onready var _contact: AudioStreamPlayer = $Contact
@onready var _air: AudioStreamPlayer3D = $Air
@onready var _handwork: Node = $Handwork

var _phase: StringName = &"idle"
var _gained: float = 0.0
var _next_contact: int = 0
var _receipt_left: float = 0.0
var _next_armour: int = 0
var _hit_index: int = -1
var _gust_index: int = -1
var _running: bool = false
var _awarded: bool = false
var _finisher: int = 0
var _resolved: bool = false


func _ready() -> void:
	_handwork.actor = _hand_actor
	_handwork.plate_hit.connect(_on_plate)
	_handwork.plate_suppressed.connect(_on_suppressed)
	CombatEvents.player_damaged.connect(_on_damage)
	CombatEvents.weapon_switched.connect(_cancel_receipt.unbind(1))
	CombatEvents.reload_started.connect(_cancel_receipt.unbind(2))
	# Tame a short combat peak before it can duck the separate radio bus.
	# Both inserts live for this scene only. Player preference gains are downstream.
	if DisplayServer.get_name() != "headless":
		var sfx: int = AudioServer.get_bus_index(&"SFX")
		if sfx >= 0 and sfx_ceiling != null:
			AudioServer.add_bus_effect(sfx, sfx_ceiling)
		if ceiling != null:
			AudioServer.add_bus_effect(0, ceiling)
	_mission.phase_changed.connect(_on_phase)
	_mission.staging.connect(_stage)
	_orders.finished.connect(_silence_mechanisms)
	_orders.dialogue_hold_changed.connect(_hold_mechanisms)
	_turn.visibility_changed.connect(_on_orientation)
	CombatEvents.hit_landed.connect(_on_hit)
	CombatEvents.execution_started.connect(_on_begin)
	CombatEvents.execution_finished.connect(_on_end)
	CombatEvents.player_died.connect(_on_death)
	$Machines.accent.connect(accent.emit)
	set_process(false)


func _exit_tree() -> void:
	_remove_insert(AudioServer.get_bus_index(&"SFX"), sfx_ceiling)
	_remove_insert(0, ceiling)


func _remove_insert(bus: int, insert: AudioEffect) -> void:
	# Other modules may have reordered their inserts since the lesson began.
	if bus < 0 or insert == null:
		return
	for index: int in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, index) == insert:
			AudioServer.remove_bus_effect(bus, index)
			break


func _on_phase(next: StringName) -> void:
	var previous: StringName = _phase
	_phase = next
	if next == &"bell":
		_silence_mechanisms()
	_gained = float(_mission.stats.get("armor_gained", 0.0))
	if next in [&"approach", &"explore"] and not CombatEvents.enemy_killed.is_connected(_on_kill):
		# Bind after the mission's award handler, once the player has been assigned.
		CombatEvents.enemy_killed.connect(_on_kill)
		_mission.player.defence_event.connect(_defence)
		var settings: GameSettings = _mission.player.get_node_or_null(^"../GameSettings") as GameSettings
		if settings != null:
			settings.changed.connect(_on_preference)
	if not _can_play():
		return
	# A checkpoint restore emits the destination phase without the matching
	# transition. Do not replay an already completed mechanism.
	if next == &"bridge" and previous == &"approach":
		_handwork.cancel_hand()
		_servo.play()
	elif next == &"relay" and previous == &"bridge" and _mission.bridge_down:
		_copper.pitch_scale = 0.86
		_copper.play()
	elif next == &"hold" and previous == &"relay":
		_copper.pitch_scale = 1.13
		_copper.play()
	elif next == &"exit" and previous == &"clear":
		_copper.pitch_scale = 0.99
		_copper.play()
	else:
		return
	accent.emit(next, _servo.pitch_scale if next == &"bridge" else _copper.pitch_scale, Vector3.ZERO)
	set_process(true)


func _can_play() -> bool:
	return is_inside_tree() and not get_tree().paused and _phase != &"done" \
			and not _orders.active and not _turn.visible and is_instance_valid(_mission.player) \
			and _mission.player.alive


func _hand_actor() -> FpsPlayer:
	return _mission.player as FpsPlayer if _can_play() else null


func _belongs(target: Node3D) -> bool:
	return is_instance_valid(target) and _enemies.is_ancestor_of(target)


func _on_begin(enemy: Node3D) -> void:
	if not _can_play() or not _belongs(enemy) or _mission.player.execution_target != enemy:
		return
	_cancel_receipt()
	_finisher = enemy.get_instance_id()
	_resolved = false


func _on_end(enemy: Node3D) -> void:
	if not _belongs(enemy) or enemy.get_instance_id() != _finisher:
		return
	_finisher = 0
	if not _resolved or not _can_play():
		return
	# The existing stage owns the swing and impact. This is the armour
	# disengaging on return to control, in the same slot as a heavy contact.
	_resolved = false
	_next_contact = Time.get_ticks_msec() + roundi(1000.0 * impact_interval)
	# A silent confirmation still reaches the other presentation layers.
	if not _release_muted():
		_contact.stream = release
		_contact.pitch_scale = 1.0
		_contact.play()
	accent.emit(&"release", 1.0, Vector3.ZERO)
	set_process(true)


func _release_muted() -> bool:
	for bus: StringName in [&"Master", &"SFX", _contact.bus]:
		var index: int = AudioServer.get_bus_index(bus)
		if index >= 0 and AudioServer.is_bus_mute(index):
			return true
	return false


func _cancel_receipt() -> void:
	if receipt != null and _contact.stream == receipt:
		_contact.stop()


func _on_preference(key: StringName) -> void:
	if key == &"impact_detail" or (key == &"volume" and _release_muted()):
		_cancel_receipt()


func _on_damage(_amount: float, _source: Vector3, _id: StringName) -> void:
	if is_instance_valid(_mission.player) and _mission.player.shell_broken:
		_cancel_receipt()
		_receipt_left = maxf(_receipt_left, 0.16)


func _on_suppressed(info: HitInfo) -> void:
	# Only borrow an idle dry slot. Never claim a spatial hit or trigger another HUD accent.
	if receipt == null or _receipt_left > 0.0 or _contact.playing or _contact.stream_paused:
		return
	if not _belongs(info.target) or not info.target.is_in_group(&"enemy"):
		return
	if not _can_play() or _mission.player.locked or _finisher != 0 or _release_muted():
		return
	_receipt_left = impact_interval
	_contact.stream = receipt
	_contact.pitch_scale = 1.0
	_contact.play()
	set_process(true)


func _on_plate(info: HitInfo, pitch: float) -> void:
	if _belongs(info.target) and info.tier < HitInfo.TIER_EXECUTION:
		_cancel_receipt()
		accent.emit(&"contact", pitch, info.position)


func _on_hit(info: HitInfo) -> void:
	if not _can_play() or info == null or info.attacker != _mission.player:
		return
	if info.damage <= 0.0 or not _belongs(info.target) or info.weapon_id == &"parry":
		return
	if info.tier >= HitInfo.TIER_HEAVY or info.is_weakpoint or info.killed:
		_cancel_receipt()
		_receipt_left = impact_interval
	# Overkill shares the execution tier. Only an actual lethal finisher
	# followed by the matching finish signal can release the mechanism.
	if info.tier == HitInfo.TIER_EXECUTION and info.target.get_instance_id() == _finisher:
		_resolved = info.is_melee and info.killed
		return
	if info.tier < HitInfo.TIER_HEAVY or info.tier >= HitInfo.TIER_EXECUTION:
		return
	if _handwork.hard_contact(info):
		return
	var now: int = Time.get_ticks_msec()
	if now < _next_contact:
		return
	_next_contact = now + roundi(impact_interval * 1000.0)
	_hit_index = (_hit_index + 1) % impacts.size()
	_contact.stream = impacts[_hit_index]
	_contact.pitch_scale = 0.91 if info.is_melee else (1.04 if info.killed else 1.18)
	_contact.play()
	accent.emit(&"contact", _contact.pitch_scale, Vector3.ZERO)
	set_process(true)


func _on_kill(enemy: Node3D, info: HitInfo) -> void:
	if not _belongs(enemy):
		return
	# Observe even a muted award so it cannot be heard on a later kill.
	var total: float = float(_mission.stats.get("armor_gained", 0.0))
	var gain: float = total - _gained
	_gained = total
	if gain <= 0.0 or not _can_play() or info == null or info.attacker != _mission.player or not info.is_melee:
		return
	var now: int = Time.get_ticks_msec()
	if now < _next_armour:
		return
	_next_armour = now + roundi(armour_interval * 1000.0)
	# The armour award remains visual. No second sound on a melee kill.
	accent.emit(&"armour", 1.0, Vector3.ZERO)
	set_process(true)


func _physics_process(_delta: float) -> void:
	if _receipt_left > 0.0:
		_receipt_left = maxf(0.0, _receipt_left - 1.0 / Engine.physics_ticks_per_second)
	if not is_instance_valid(_mission.player):
		return
	var player: FpsPlayer = _mission.player
	var moving: bool = player.is_dodging()
	if moving and not _running and _can_play() and not player.locked:
		_handwork.return_air()
		_gust_index = (_gust_index + 1) % currents.size()
		# Place a brief jet at the departing shoulder. As the listener moves,
		# the fixed source trails behind, including on a lateral dodge.
		var point: Vector3 = player.eye_position() - player.velocity.normalized() * 0.68
		_air.global_position = point
		_air.stream = currents[_gust_index]
		_air.pitch_scale = 0.96 + 0.04 * _gust_index
		_air.play()
		accent.emit(&"dash", _air.pitch_scale, point)
		set_process(true)
	if not moving:
		_awarded = false
	_running = moving


func _defence(result: StringName, attacker: Node3D) -> void:
	if result != &"perfect_dodge" or _awarded or not _can_play() or not _belongs(attacker):
		return
	if not _mission.player.is_dodging():
		return
	_running = true
	_awarded = true
	# Replace the ordinary jet rather than stacking one reward per attacker.
	_handwork.return_air()
	_air.global_position = _mission.player.eye_position() + Vector3.UP * 0.25
	_air.stream = relief
	_air.pitch_scale = 1.0
	_air.play()
	accent.emit(&"perfect", 1.0, _air.global_position)
	set_process(true)


func _hold_mechanisms() -> void:
	# The bridge can still be ringing when the player opens the transcript.
	var hold: bool = _orders.dialogue_held()
	for voice: AudioStreamPlayer in [_servo, _copper]:
		if voice.playing or voice.stream_paused:
			voice.stream_paused = hold
			if not hold:
				set_process(true)


func _silence_mechanisms() -> void:
	_handwork.cancel_hand()
	for voice: AudioStreamPlayer in [_servo, _copper]:
		voice.stop()
		voice.stream_paused = false


func _on_death(_reason: StringName) -> void:
	_finisher = 0
	_resolved = false
	_stage(true)
	_silence_mechanisms()


func _stage(on: bool) -> void:
	if on:
		_receipt_left = 0.0
		_handwork.reset()
		_contact.stop()
		_armour.stop()
		_air.stop()


func _on_orientation() -> void:
	if _turn.visible:
		_stage(true)
		_silence_mechanisms()


func _process(_delta: float) -> void:
	# Dry accents never carry over a cut. Mechanical changes can ring over
	# the start of the matching cut until a skip or orientation change.
	if not _can_play():
		_stage(true)
		if not _orders.active or _turn.visible:
			_silence_mechanisms()
	elif _contact.playing and (_contact.stream == release or _contact.stream == receipt) and _release_muted():
		# Never let unmuting reveal a pending ticket click.
		_contact.stop()
	if not (_contact.playing or _armour.playing or _servo.playing or _copper.playing or _air.playing):
		set_process(false)
