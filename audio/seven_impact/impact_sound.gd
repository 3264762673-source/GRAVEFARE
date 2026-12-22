extends Node
## One crack bus voice and two transient pairs. Playback
## uses settled player state and a source near the corresponding ear.

const RELAY_RECOVERY_DB_PER_SECOND: float = 75.0  # 6 dB over 80 ms.

@export_range(0.0, 0.12, 0.005) var contact_window: float = 0.075
@export_range(0.0, 12.0, 0.5) var relay_duck_db: float = 6.0
@export_range(0.0, 12.0, 0.5) var scan_duck_db: float = 9.0
@export var unanswered: AudioStream

var breaks: int
## Cue opportunities only. No breath or reserve recording is assigned.
var breaths: int
var warnings: int
# Count real contacts even when the corresponding onset is already playing.
var shells_heard: int
var bodies_heard: int
var _low: bool = false
var _muted: bool
var _priority_left: float
var _air_left: float
var _relay_trim_db: float

@onready var relay: Node = get_parent()
@onready var settings: Node = get_node("../../GameSettings")
@onready var wearer: Node = get_node("../../Player")
@onready var pad: Control = get_node("../../HudLayer/TouchControls")
@onready var shells: ContactPair = ContactPair.new($PlateA, $PlateB)
@onready var bodies: ContactPair = ContactPair.new($BodyA, $BodyB)
@onready var crack: AudioStreamPlayer3D = $Fracture
@onready var breath: AudioStreamPlayer = $Breath
@onready var reserve: AudioStreamPlayer = $Reserve
@onready var answer: AudioStreamPlayer3D = $Beacon
@onready var _marked: AudioStream = answer.stream
@onready var _scan_level: float = answer.volume_db
@onready var _scan_ceiling: float = answer.max_db
@onready var launch: AudioStreamPlayer = $Catch
@onready var slab: AudioStreamPlayer3D = $Floor
@onready var rail: AudioStreamPlayer3D = $Rail


func _ready() -> void:
	CombatEvents.level_started.connect(_reset)
	CombatEvents.player_damaged.connect(_impact)
	wearer.health_changed.connect(_health)
	relay.released.connect(_release)
	relay.reflected.connect(_floor)
	relay.scanned.connect(_scan)
	settings.changed.connect(_preference)
	_preference(&"volume")
	set_physics_process(false)


func _physics_process(_delta: float) -> void:
	# A hit can change time_scale after the tick's delta was sampled.
	# The contact and breath windows follow the unscaled physics clock.
	var dt: float = 1.0 / Engine.physics_ticks_per_second
	if _relay_trim_db < 0.0 and _priority_left < dt:
		# Only the part of this tick after the priority window counts.
		var step: float = (dt - _priority_left) * RELAY_RECOVERY_DB_PER_SECOND
		_set_relay_trim(move_toward(_relay_trim_db, 0.0, step))
	_priority_left = maxf(0.0, _priority_left - dt)
	_air_left = maxf(0.0, _air_left - dt)
	shells.remaining = maxf(0.0, shells.remaining - dt)
	bodies.remaining = maxf(0.0, bodies.remaining - dt)
	var remaining: float = _priority_left + _air_left + shells.remaining + bodies.remaining
	if _relay_trim_db == 0.0 and remaining <= 0.0:
		set_physics_process(false)


func _preference(key: StringName) -> void:
	if key != &"volume" and key != &"impact_detail":
		return
	# Profile loads apply bus values before broadcasting feedback settings.
	var effects: int = AudioServer.get_bus_index(&"SFX")
	_muted = AudioServer.is_bus_mute(0) or (effects >= 0 and AudioServer.is_bus_mute(effects))
	if _muted or not settings.impact_detail:
		_silence(_muted)


func _silence(all: bool) -> void:
	for voice: Node in get_children():
		if not all and (voice == launch or voice == slab or voice == rail):
			continue
		voice.stop()
	shells.clear()
	bodies.clear()
	_set_relay_trim(0.0)
	_set_scan_priority(false)
	_priority_left = 0.0
	_air_left = 0.0
	set_physics_process(false)


func stop_combat_cues() -> void:
	_silence(true)


func _reset(_id: StringName, _part: int) -> void:
	stop_combat_cues()
	# A low-health checkpoint resumes in the existing warning state.
	_low = wearer.health > 0.0 and wearer.health <= wearer.balance.max_health * 0.30
	shells_heard = 0
	bodies_heard = 0
	breaks = 0
	breaths = 0
	warnings = 0


func _ear(to_source: Vector3) -> Vector3:
	var camera: Camera3D = wearer.camera
	var heading: Vector3 = to_source if not to_source.is_zero_approx() else -camera.global_basis.z
	return camera.global_position + heading.normalized() * 0.94


func _impact(_amount: float, source: Vector3, _id: StringName) -> void:
	if not wearer.field_mode:
		return
	if wearer.shell_broken:
		pad.pulse_feedback(66, 1.0, 10)
	if _muted or not settings.impact_detail:
		return
	var position: Vector3 = _ear(source)
	if wearer.shell_broken:
		breaks += 1
		_priority_left = 0.16
		crack.global_position = position
		crack.play()
		shells.duck(-13.0)
		bodies.duck(-9.0)
		_set_relay_trim(-relay_duck_db)
		if answer.playing:
			_set_scan_priority(true)
	elif wearer.armor_loss > 0.0:
		shells_heard += 1
		shells.play(position, source, -13.0 if _priority_left > 0.0 else -4.0, contact_window)
	if wearer.health_loss > 0.0:
		bodies_heard += 1
		bodies.play(position, source, -9.0 if _priority_left > 0.0 else -3.0, contact_window)
		if _air_left <= 0.0 and wearer.health > 0.0:
			breaths += 1
			# No fabricated low-health breath.
			_air_left = 0.51
	set_physics_process(true)


func _health(hp: float, capacity: float) -> void:
	if not wearer.field_mode:
		return
	var low: bool = hp > 0.0 and hp <= 0.30 * capacity
	if low and not _low and not _muted and settings.impact_detail:
		warnings += 1
		# Keep the visual warning only.
	elif not low:
		reserve.stop()
	_low = low


func _set_relay_trim(db: float) -> void:
	# Preserve the scene's launch gain and each in-flight bounce's own weight.
	# A second break refreshes the window without stacking attenuation.
	var change: float = db - _relay_trim_db
	if change == 0.0:
		return
	launch.volume_db += change
	slab.volume_db += change
	rail.volume_db += change
	# Near the listener both contacts can already reach the 3D gain ceiling.
	# Move that ceiling by the same amount so the trim survives at close range.
	slab.max_db += change
	rail.max_db += change
	_relay_trim_db = db


func _release(_at: Vector3) -> void:
	if not _muted:
		launch.play()


func _floor(at: Vector3, material: StringName, weight: float) -> void:
	if _muted:
		return
	var sound: AudioStreamPlayer3D = rail if material == &"metal" else slab
	sound.global_position = at
	sound.volume_db = linear_to_db(maxf(0.04, weight)) - 3.0 + _relay_trim_db
	sound.pitch_scale = 0.97 + 0.13 * (1.0 - weight)
	sound.play()


# A close scan may already be limited by its positional gain ceiling.
# Apply one absolute trim per onset, keeping the tail quiet through recovery.
func _set_scan_priority(duck: bool) -> void:
	var trim: float = scan_duck_db if duck else 0.0
	answer.volume_db = _scan_level - trim
	answer.max_db = _scan_ceiling - trim


func _scan(at: Vector3, targets: Array[Node3D]) -> void:
	if _muted or not settings.impact_detail:
		return
	# The call is identical for both outcomes. Only a resolved mark earns
	# the ticket punch. Keep both attacks on the same positional voice.
	var clip: AudioStream = unanswered if targets.is_empty() else _marked
	if answer.stream != clip:
		answer.stream = clip
	_set_scan_priority(_priority_left > 0.0)
	answer.global_position = at
	answer.play()


## A second bearing can answer the first. Repeats cannot move the first
## source, restart either onset or extend the window into the next beat.
class ContactPair:
	const SECOND_DB := -6.0
	var remaining: float
	var _voices: Array[AudioStreamPlayer3D]
	var _next: int
	var _lead: int
	var _origin: Vector3
	var _second: bool

	func _init(a: AudioStreamPlayer3D, b: AudioStreamPlayer3D) -> void:
		_voices = [a, b]

	func clear() -> void:
		remaining = 0.0
		_next = 0

	func play(at: Vector3, source: Vector3, gain: float, window: float) -> void:
		if remaining > 0.0:
			# player_damaged supplies a unit world direction or zero.
			if _second or source.is_zero_approx() or _origin.dot(source) > 0.5:
				return
			_second = true
			gain += SECOND_DB
		else:
			_origin = source
			_lead = _next
			_second = false
			remaining = window
		var voice: AudioStreamPlayer3D = _voices[_next]
		_next = 1 - _next
		voice.global_position = at
		voice.volume_db = gain
		voice.play()

	func duck(gain: float) -> void:
		for i: int in _voices.size():
			var limit: float = gain if i == _lead else gain + SECOND_DB
			_voices[i].volume_db = minf(_voices[i].volume_db, limit)
