extends Node
## Borrow two existing field voices between mission cues. A bridge or dodge
## can always take its voice back, even halfway through the current sample.

signal accent(kind: StringName, at: Vector3)
signal plate_hit(info: HitInfo, pitch: float)
signal plate_suppressed(info: HitInfo)

const Surface = preload("res://game/induction/impact_surface.gd")
const HEAVY: Array[StringName] = [&"rail", &"heavy_minigun", &"plasma", &"rocket"]
const TUNING: Array[float] = [1.0, 0.956, 1.046]

@export var wind: AudioStream
@export var detent: AudioStream
@export var seat: AudioStream
@export var snap: AudioStream
@export var ring: AudioStream
@export var blade: AudioStream
@export var stone: Array[AudioStream]
@export_range(0.025, 0.15, 0.001) var surface_gap: float = 0.075
## Fraction of the spatial range where the dry confirmation takes over.
@export_range(0.5, 1.0, 0.01) var plate_fade: float = 0.75

var actor: Callable
var _last: StringName
var _age: float
var _closing: bool
var _winding: bool
var _quiet: float
var _take: int = -1
var _local: bool
var _spatial: bool
var _shot_tick: int = -1

@onready var _hand: AudioStreamPlayer = $"../Ratchet"
@onready var _contact: AudioStreamPlayer3D = $"../Air"
@onready var _dry_db: float = _hand.volume_db
@onready var _wet_db: float = _contact.volume_db
@onready var _original: AudioStream = _hand.stream
@onready var _air: AudioStream = _contact.stream


func _ready() -> void:
	CombatEvents.melee_swung.connect(_swing)
	CombatEvents.weapon_fired.connect(_shot)
	CombatEvents.surface_hit.connect(_surface)
	CombatEvents.hit_landed.connect(_hit)
	CombatEvents.weapon_switched.connect(cancel_hand.unbind(1))
	CombatEvents.reload_started.connect(cancel_hand.unbind(2))
	CombatEvents.execution_started.connect(cancel_hand.unbind(1))
	CombatEvents.player_died.connect(reset.unbind(1))
	set_process(false)


func _process(dt: float) -> void:
	var player: FpsPlayer = _player()
	if player == null:
		reset()
		return
	var elapsed: float = minf(dt / maxf(0.001, Engine.time_scale), 0.10)
	_quiet = maxf(_quiet - elapsed, 0.0)
	var kit: WeaponSystem = player.weapons
	if kit.current == null or kit.current.id != _last or player.locked:
		cancel_hand()
	elif _winding:
		var t: float = kit.current.swing_time - kit.swing_left
		if not kit.swinging or t >= kit.current.hit_time:
			cancel_hand()
		else:
			_hand.pitch_scale = lerpf(0.8, 1.32, smoothstep(0.0, kit.current.hit_time, t))
	elif _closing:
		_age += elapsed
		# The count goes to zero on release. A new accepted shot resets
		# the clock. A switch or reload cancels the pending tail entirely.
		var released: bool = not player.intent.fire or not kit.current.automatic
		var heavy: bool = _last in HEAVY
		if released and _age >= (0.145 if heavy else 0.047):
			_closing = false
			_play(&"seat" if heavy else &"snap", seat if heavy else snap, 1.17 if heavy else 1.46)
	if _local and not _hand.playing:
		_return_hand()
	if _spatial and not _contact.playing:
		return_air()
	if not (_closing or _winding or _local or _spatial or _quiet > 0.0):
		set_process(false)


func _player() -> FpsPlayer:
	var player: FpsPlayer = actor.call() as FpsPlayer if actor.is_valid() else null
	if player == null or not player.field_mode:
		return null
	var settings: GameSettings = player.get_node_or_null(^"../GameSettings") as GameSettings
	return player if settings == null or settings.impact_detail else null


func hard_contact(info: HitInfo) -> bool:
	return _player() != null and Surface.for_hit(info) != &"flesh"


func _return_hand() -> void:
	if not _local:
		return
	_local = false
	_hand.stop()
	_hand.stream = _original
	_hand.volume_db = _dry_db
	_hand.pitch_scale = 1.0


func return_air() -> void:
	if not _spatial:
		return
	_spatial = false
	_contact.stop()
	_contact.stream = _air
	_contact.volume_db = _wet_db
	_contact.pitch_scale = 1.0


func cancel_hand() -> void:
	_shot_tick = -1
	_return_hand()
	_last = &""
	_closing = false
	_winding = false


func reset() -> void:
	cancel_hand()
	_quiet = 0.0
	return_air()
	set_process(false)


func _play(kind: StringName, stream: AudioStream, pitch: float) -> void:
	if not _local and _hand.playing:
		return
	_local = true
	_hand.stream = stream
	_hand.volume_db = _dry_db - 6.0
	_hand.pitch_scale = pitch
	_hand.play()
	set_process(true)
	accent.emit(kind, Vector3.ZERO)


func _swing(id: StringName) -> void:
	var player: FpsPlayer = _player()
	if id != &"chainsword" or player == null or not player.weapons.swinging:
		return
	cancel_hand()
	_last = id
	_play(&"wind", wind, 0.8)
	_winding = _local


func _shot(id: StringName, _muzzle: Transform3D) -> void:
	_shot_tick = -1
	if id != &"bolter" and id not in HEAVY:
		return
	var player: FpsPlayer = _player()
	if player == null or player.weapons.current == null or player.weapons.current.id != id:
		return
	_last = id
	if id in [&"bolter", &"rail", &"heavy_minigun"]:
		_shot_tick = Engine.get_physics_frames()
	_winding = false
	_closing = true
	_age = 0.0
	if player.weapons.burst_shots == 0:
		if id in HEAVY:
			_play(&"load", detent, 0.74)
		else:
			_play(&"first", detent, 1.26)
	set_process(true)


func _surface(at: Vector3, _normal: Vector3, id: StringName, collider: Object) -> void:
	if id != &"bolter" and id != &"chainsword" and id not in HEAVY:
		return
	# A piercing trace reports its final wall before resolving its first actor.
	if id == _last and (id != &"rail" or (collider is Node and collider.is_in_group(&"damageable"))):
		_shot_tick = -1
	_strike(at, Surface.read(collider))


func _hit(info: HitInfo) -> void:
	var player: FpsPlayer = _player()
	if player == null or info == null or info.attacker != player:
		return
	# Consume the first resolved actor even if soft, blocked or lethal.
	var direct: bool = _shot_tick == Engine.get_physics_frames() and info.weapon_id == _last
	if direct:
		_shot_tick = -1
	if info.damage <= 0.0 or not is_finite(info.damage):
		return
	if _winding and info.is_melee:
		cancel_hand()
	var kind: StringName = Surface.for_hit(info)
	if kind not in [&"metal", &"stone"]:
		return
	var cut: bool = info.is_melee and info.weapon_id == &"chainsword" and kind == &"metal"
	var heard: bool = _strike(info.position, kind, cut)
	if heard:
		plate_hit.emit(info, _contact.pitch_scale)
	if not direct or info.tier != HitInfo.TIER_LIGHT or info.is_melee \
			or info.killed or info.overkill or info.is_weakpoint:
		return
	# At the outer edge, the distance fade buries the ring under the
	# report. Keep its direction and give the existing delayed latch the
	# same opportunity it gets just beyond the spatial voice's cutoff.
	var outer: float = plate_fade * _contact.max_distance
	if not heard or (kind == &"metal" and player.eye_position().distance_to(info.position) >= outer):
		plate_suppressed.emit(info)


func _strike(at: Vector3, kind: StringName, cut: bool = false) -> bool:
	if _quiet > 0.0 or kind == &"flesh" or (not _spatial and _contact.playing):
		return false
	var player: FpsPlayer = _player()
	if player == null or player.eye_position().distance_to(at) > _contact.max_distance:
		return false
	_quiet = surface_gap
	_spatial = true
	_take = (_take + 1) % TUNING.size()
	_contact.global_position = at
	_contact.volume_db = _wet_db - 6.0
	var metal: AudioStream = blade if cut and blade != null else ring
	_contact.stream = metal if kind == &"metal" else stone[_take]
	_contact.pitch_scale = TUNING[_take] * (1.28 if kind == &"metal" else 0.89)
	_contact.play()
	set_process(true)
	accent.emit(kind, at)
	return true
