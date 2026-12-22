class_name AudioDirector
extends Node
## Combat sound dispatcher (AUD-01). Subscribes to the CombatEvents autoload and
## plays cues from an SfxLibrary through pooled players on the project buses
## (Master > Music, SFX[Weapons, Impacts, Enemies, UI], Ambience, Voice).
##
## Presentation only: it reads signal arguments and HitInfo fields and never writes
## gameplay state. Sounds start in the same frame the event is emitted.
##
## Pause: world voices inherit this node's process mode (pausable under a paused
## tree), so they pause with the game; UI cues use a separate always-processing pool
## so menu sounds still play while paused.
##
## Hook points for other audio components (AUD-02 music, AUD-03 ambience/voice):
## put their scenes under the MusicSlot / AmbienceSlot / VoiceSlot child nodes of
## AudioDirector.tscn (or call attach_component()). Find the director at runtime
## with get_tree().get_first_node_in_group(&"audio_director").

signal cue_played(cue_id: StringName, position: Vector3, positional: bool)

const GROUP: StringName = &"audio_director"

# Only the field chapters use these alternate sounds. The cue keeps
# its original voice allocation, priority, bus, pitch and spatial behaviour.
@export var field_takes: Dictionary[StringName, Array] = {}
@export var library: SfxLibrary
## 2D voices shared by all non-positional cues.
@export_range(4, 64) var flat_voices: int = 24
## 3D voices shared by all positional cues.
@export_range(4, 64) var spatial_voices: int = 24
## 2D voices for UI-bus cues; these keep playing while the tree is paused.
@export_range(1, 16) var ui_voices: int = 4
@export_group("3D attenuation")
## Distance (m) at which a positional cue plays at its designed volume; beyond it
## the level drops 6 dB per doubling (inverse distance).
@export var unit_size: float = 8.0
@export var max_distance: float = 60.0
## 3D impacts are close, dry combat sounds: slightly tighter than world cues.
@export var impact_unit_size: float = 7.0
@export var impact_max_distance: float = 55.0
## The power-cabinet blast is heard across a room; its tail is short, so it can
## carry farther without washing the next fight.
@export var explosion_unit_size: float = 14.0
@export var explosion_max_distance: float = 90.0
## Positional cues closer than unit_size may exceed their designed volume by at most
## this much, so impacts never overtake the player's gunshot.
@export var close_boost_db: float = 1.0
@export_group("Weapons")
## Rounds left in the magazine at or below which the low-magazine mechanical layer plays.
@export var low_mag_glock: int = 5
@export var low_mag_ak: int = 9
## Concurrent gun tails; more shots retrigger the oldest tail.
@export_range(1, 6) var max_gun_tails: int = 2
## AK burst tail plays when this many shots were fired within the burst window.
@export var ak_burst_min_shots: int = 3
@export var ak_burst_gap_s: float = 0.16
## Each AK shot in a burst gets a small level/pitch push, capped at four steps;
## this is the audible "advance" of automatic fire, not a global volume raise.
@export var ak_burst_rise_db: float = 0.4
@export var ak_burst_pitch_step: float = 0.007
@export var mp133_auto_pump_delay_s: float = 0.32
## MP-133 pump plays automatically after a shot unless gameplay emits reload_step(pump).
@export var mp133_auto_pump: bool = true
@export_group("Player")
## Low-health breathing starts at or below this estimated health.
@export var low_health_threshold: float = 30.0
@export var player_max_health: float = 100.0
## Read-only health source: the first node in this group that has `health_property`
## (the game's FpsPlayer is in group "player" with `health`). Without it the
## director falls back to an estimate built from player_damaged/player_healed.
@export var health_group: StringName = &"player"
@export var health_property: StringName = &"health"
@export_group("Debug")
@export var log_cues: bool = false
## Tests only: start voices even on the Dummy/headless audio driver (call
## stop_all() before quitting so the dummy driver has nothing left to leak).
@export var allow_dummy_driver: bool = false

@onready var music_slot: Node = get_node_or_null(^"MusicSlot")
@onready var ambience_slot: Node = get_node_or_null(^"AmbienceSlot")
@onready var voice_slot: Node = get_node_or_null(^"VoiceSlot")

var _cues: Dictionary = {}
var _flat: Array[AudioStreamPlayer] = []
var _spatial: Array[AudioStreamPlayer3D] = []
var _ui: Array[AudioStreamPlayer] = []
var _flat_next: int = 0
var _spatial_next: int = 0
var _ui_next: int = 0
## cue id -> Array of [player, start_msec]
var _active: Dictionary = {}
var _last_start: Dictionary = {}
var _last_variant: Dictionary = {}
var _field_drawn: Dictionary[StringName, int] = {}
## cue id -> voice cap that overrides SfxCue.max_voices (gun tails).
var _voice_cap: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _inert: bool = false
var _connected: bool = false

# Presentation-side estimates (never written back to gameplay).
var _rounds_since_reload: Dictionary = {}
var _reload_was_empty: Dictionary = {}
var _ak_burst_count: int = 0
var _ak_burst_timer: float = -1.0
var _pump_timer: float = -1.0
var _last_mp133_shot_ms: int = -100000
var _auto_pump_ms: int = -100000
## Set once gameplay emits its own pump step after a shot; auto pump then stays off.
var _gameplay_pumps: bool = false
var _health_estimate: float = 100.0
var _breath_timer: float = 0.0
var _player_dead: bool = false
var _overclock: bool = false
var _occult_connected: OccultSystem

const MAG_SIZE: Dictionary = {&"glock17": 17, &"ak74n": 30, &"mp133": 6, &"revolver": 6, &"dbs": 2, &"chaingun": 120, &"plasma": 40, &"rail": 5, &"rocket": 1, &"grenade": 6}
## D-29 loops (chainsaw idle / cut, chaingun spin): cue id -> [player, wanted].
var _loops: Dictionary = {}
var _arsenal_connected: WeaponSystem


func _ready() -> void:
	add_to_group(GROUP)
	# Headless/dummy audio drivers never reclaim playback objects; stay inert there.
	_inert = not allow_dummy_driver and (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	_rng.randomize()
	if library != null:
		_cues = library.build_index()
	for tail_id: StringName in [&"glock_tail", &"ak_tail", &"mp133_tail"]:
		_voice_cap[tail_id] = max_gun_tails
	_build_pools()
	_register_web_samples()
	_connect_events()
	_connect_occult.call_deferred()
	_connect_arsenal.call_deferred()


func _exit_tree() -> void:
	_disconnect_events()
	if is_instance_valid(_occult_connected) and _occult_connected.attack_triggered.is_connected(_on_occult_attack):
		_occult_connected.attack_triggered.disconnect(_on_occult_attack)


# ------------------------------------------------------------------ public API

## Plays a UI cue: &"move", &"confirm", &"back", &"tally", &"rank" (or a full cue id).
func play_ui(cue_name: StringName) -> void:
	var id: StringName = cue_name if _cues.has(cue_name) else StringName("ui_" + String(cue_name))
	play_cue(id)


## Plays any cue by id. Positional cues use `at`; flat cues ignore it.
## Returns the started player, or null when dropped (rate limit, unknown cue, inert).
func play_cue(id: StringName, at: Vector3 = Vector3.ZERO, volume_offset_db: float = 0.0,
		pitch_scale: float = 1.0) -> Node:
	# Field playback is opt-in. Never fall through to arcade confirmations.
	if _field_player(false) != null and not field_takes.has(id):
		return null
	var cue: SfxCue = _cues.get(id) as SfxCue
	if cue == null:
		push_warning("AudioDirector: unknown cue %s" % id)
		return null
	if cue.streams.is_empty():
		return null
	var now: int = Time.get_ticks_msec()
	if cue.min_interval_ms > 0 and _last_start.has(id) and now - int(_last_start[id]) < cue.min_interval_ms:
		return null
	_last_start[id] = now
	cue_played.emit(id, at, cue.positional)
	if log_cues:
		print("[AudioDirector] cue %s at %s" % [id, at])
	if _inert:
		return null
	var stream: AudioStream = _pick_variant(id, cue)
	var semis: float = _rng.randf_range(-cue.pitch_semitones, cue.pitch_semitones)
	var pitch: float = pitch_scale * pow(2.0, semis / 12.0)
	var player: Node = _claim_voice(id, cue)
	if player == null:
		return null
	if player is AudioStreamPlayer3D:
		var p3: AudioStreamPlayer3D = player
		var attenuation: Dictionary = cue_attenuation(id)
		p3.global_position = at
		p3.stream = stream
		p3.volume_db = cue.volume_db + volume_offset_db
		p3.max_db = cue.volume_db + volume_offset_db + close_boost_db
		p3.unit_size = float(attenuation["unit_size"])
		p3.max_distance = float(attenuation["max_distance"])
		p3.pitch_scale = pitch
		p3.bus = _bus_or_master(cue.bus)
		p3.play()
	else:
		var p2: AudioStreamPlayer = player
		p2.stream = stream
		p2.volume_db = cue.volume_db + volume_offset_db
		p2.pitch_scale = pitch
		p2.bus = _bus_or_master(cue.bus)
		p2.play()
	return player


## Stops every voice of a cue (e.g. breathing when the player heals).
func stop_cue(id: StringName) -> void:
	for entry: Array in _active.get(id, []):
		var player: Node = entry[0]
		if is_instance_valid(player) and player.has_method(&"stop"):
			player.call(&"stop")
	_active.erase(id)


## A story cut ends the preceding combat beat, including any delayed tails.
## Paused players report playing=false, so use the cue ledger directly.
func stop_combat_cues() -> void:
	_ak_burst_count = 0
	_ak_burst_timer = -1.0
	_pump_timer = -1.0
	for id: StringName in _active.keys():
		var cue: SfxCue = _cues[id]
		if cue.bus == &"Weapons" or cue.bus == &"Impacts":
			stop_cue(id)


## Stops every voice the director owns.
func stop_all() -> void:
	for id: StringName in _active.keys():
		stop_cue(id)
	for pool: Array in [_flat, _spatial, _ui]:
		for player: Node in pool:
			player.call(&"stop")


## Parents another audio component (music player, ambience player, voice player)
## under the matching slot: &"music", &"ambience" or &"voice".
func attach_component(slot: StringName, component: Node) -> void:
	var parent: Node = {&"music": music_slot, &"ambience": ambience_slot, &"voice": voice_slot}.get(slot, null)
	if parent == null:
		parent = self
	if component.get_parent() != null:
		component.reparent(parent)
	else:
		parent.add_child(component)


func has_cue(id: StringName) -> bool:
	return _cues.has(id)


## Per-cue 3D attenuation used by play_cue() (also read by aud04_mix_check).
func cue_attenuation(id: StringName) -> Dictionary:
	if id == &"explosion":
		return {"unit_size": explosion_unit_size, "max_distance": explosion_max_distance}
	var cue: SfxCue = _cues.get(id) as SfxCue
	if cue != null and cue.positional and cue.bus == &"Impacts":
		return {"unit_size": impact_unit_size, "max_distance": impact_max_distance}
	return {"unit_size": unit_size, "max_distance": max_distance}


## Clears presentation estimates; call on level restart (also done on level_started).
func reset_state() -> void:
	_field_drawn.clear()
	_rounds_since_reload.clear()
	_reload_was_empty.clear()
	_ak_burst_count = 0
	_ak_burst_timer = -1.0
	_pump_timer = -1.0
	_health_estimate = player_max_health
	_player_dead = false
	_overclock = false
	stop_all()


# ------------------------------------------------------------------ events

func _connect_events() -> void:
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus == null:
		push_warning("AudioDirector: CombatEvents autoload not found; no combat sounds")
		return
	var table: Array = [
		[&"weapon_fired", _on_weapon_fired], [&"dry_fire", _on_dry_fire],
		[&"reload_started", _on_reload_started], [&"reload_step", _on_reload_step],
		[&"reload_finished", _on_reload_finished], [&"weapon_switched", _on_weapon_switched],
		[&"melee_swung", _on_melee_swung], [&"kicked", _on_kicked],
		[&"hit_landed", _on_hit_landed], [&"enemy_killed", _on_enemy_killed],
		[&"execution_started", _on_execution_started], [&"explosion", _on_explosion],
		[&"player_damaged", _on_player_damaged], [&"player_healed", _on_player_healed],
		[&"player_died", _on_player_died], [&"player_footstep", _on_player_footstep],
		[&"player_landed", _on_player_landed], [&"overclock_started", _on_overclock_started],
		[&"overclock_ended", _on_overclock_ended], [&"pickup_collected", _on_pickup_collected],
		[&"door_opened", _on_door_opened], [&"secret_found", _on_secret_found],
		[&"level_started", _on_level_started], [&"level_finished", _on_level_finished],
	]
	for pair: Array in table:
		var signal_name: StringName = pair[0]
		var handler: Callable = pair[1]
		if bus.has_signal(signal_name) and not bus.is_connected(signal_name, handler):
			bus.connect(signal_name, handler)
	_connected = true


func _disconnect_events() -> void:
	if not _connected:
		return
	var bus: Node = get_node_or_null(^"/root/CombatEvents")
	if bus == null:
		return
	for connection: Dictionary in get_incoming_connections():
		var sig: Signal = connection["signal"]
		if sig.get_object() == bus:
			bus.disconnect(sig.get_name(), connection["callable"])
	_connected = false


func _field_player(require_detail: bool = true) -> FpsPlayer:
	var local: FpsPlayer = get_node_or_null(^"../Player") as FpsPlayer
	if local == null or not local.field_mode:
		return null
	if not require_detail:
		return local
	var settings: GameSettings = get_node_or_null(^"../GameSettings") as GameSettings
	return local if settings == null or settings.impact_detail else null


func _on_weapon_fired(weapon_id: StringName, _muzzle: Transform3D) -> void:
	# Overclock has infinite ammo and does not consume the magazine (design.md).
	var fired: int = int(_rounds_since_reload.get(weapon_id, 0))
	if not _overclock:
		fired += 1
		_rounds_since_reload[weapon_id] = fired
	var chamber: int = 0 if bool(_reload_was_empty.get(weapon_id, false)) else 1
	var left: int = int(MAG_SIZE.get(weapon_id, 999)) + chamber - fired
	match weapon_id:
		&"glock17":
			play_cue(&"glock_shot")
			if not _overclock and left <= low_mag_glock:
				play_cue(&"glock_mech_low")
			else:
				play_cue(&"glock_mech")
			play_cue(&"glock_tail")
		&"ak74n":
			var push: float = float(mini(_ak_burst_count, 4))
			play_cue(&"ak_shot", Vector3.ZERO, ak_burst_rise_db * push,
				1.0 + ak_burst_pitch_step * push)
			if not _overclock and left <= low_mag_ak:
				play_cue(&"ak_mech_low")
			play_cue(&"ak_tail")
			_ak_burst_count += 1
			_ak_burst_timer = ak_burst_gap_s
		&"bolter":
			# WeaponSystem emits before incrementing the accepted burst count.
			# Leave the low tail on its first report, with shorter repeats.
			var local: FpsPlayer = _field_player()
			if local != null and local.weapons.burst_shots > 0:
				play_cue(&"dbs_shot", Vector3.ZERO, -5.0, 1.32)
			else:
				play_cue(&"dbs_shot", Vector3.ZERO, -3.0, 1.25)
				play_cue(&"ak_tail", Vector3.ZERO, 0.0, 0.8)
		&"mp133":
			play_cue(&"mp133_shot")
			play_cue(&"mp133_tail")
			_last_mp133_shot_ms = Time.get_ticks_msec()
			if mp133_auto_pump and not _gameplay_pumps:
				_pump_timer = mp133_auto_pump_delay_s
		&"chaingun":
			play_cue(&"chaingun_shot")
			play_cue(&"ak_tail", Vector3.ZERO, -7.0, 0.86)
		&"revolver":
			play_cue(&"revolver_shot")
			play_cue(&"glock_tail", Vector3.ZERO, -2.0, 0.7)
		&"dbs":
			play_cue(&"dbs_shot")
			play_cue(&"mp133_tail", Vector3.ZERO, 1.0, 0.8)
		&"rail":
			play_cue(&"rail_shot")
			play_cue(&"mp133_tail", Vector3.ZERO, -3.0, 0.62)
		&"plasma":
			play_cue(&"plasma_shot")
		&"rocket":
			play_cue(&"rocket_shot")
		&"grenade":
			play_cue(&"grenade_shot")
		_:
			if weapon_id == &"heavy_minigun" and _field_player(false) != null:
				play_cue(&"chaingun_shot", Vector3.ZERO, -4.0, 0.92)
			elif _cues.has(StringName(String(weapon_id) + "_shot")):
				play_cue(StringName(String(weapon_id) + "_shot"))


func _on_dry_fire(weapon_id: StringName) -> void:
	var pitch_scale: float = {&"glock17": 1.12, &"ak74n": 0.9, &"mp133": 0.82, &"revolver": 0.95, &"dbs": 0.78, &"chaingun": 0.85, &"plasma": 1.3, &"rail": 1.4, &"rocket": 0.7, &"grenade": 0.75}.get(weapon_id, 1.0)
	play_cue(&"dry_fire", Vector3.ZERO, 0.0, pitch_scale)


func _on_reload_started(weapon_id: StringName, empty: bool) -> void:
	_reload_was_empty[weapon_id] = empty
	if weapon_id == &"mp133":
		_pump_timer = -1.0
	elif weapon_id == &"axe":
		# Melee R is an energy calibration, not a magazine change: dedicated cue ids keep it
		# tunable in SfxLibrary and stop the axe from sounding like a pistol reload.
		play_cue(&"calibrate_axe_start")
	elif weapon_id == &"laser_axe":
		play_cue(&"calibrate_laser_start")


func _on_reload_step(weapon_id: StringName, step: StringName) -> void:
	if weapon_id == &"axe":
		if step == &"calibrate":
			play_cue(&"calibrate_axe_step")
		return
	if weapon_id == &"laser_axe":
		if step == &"calibrate":
			play_cue(&"calibrate_laser_step", Vector3.ZERO, 0.0, 1.16)
		return
	var prefix: String = {
		&"glock17": "glock", &"ak74n": "ak", &"mp133": "mp133", &"revolver": "glock", &"dbs": "mp133",
		&"chaingun": "ak", &"plasma": "glock", &"rail": "ak", &"rocket": "mp133", &"grenade": "mp133", &"bolter": "ak",
	}.get(weapon_id, String(weapon_id))
	var id := StringName(prefix + "_" + String(step))
	if weapon_id == &"chainsaw":
		return
	if weapon_id == &"mp133" and step == &"pump":
		var now: int = Time.get_ticks_msec()
		if now - _last_mp133_shot_ms < 1000:
			_gameplay_pumps = true
		_pump_timer = -1.0
		if now - _auto_pump_ms < 600:
			return # the automatic pump already covered this cycle
	if step == &"mag_in" or step == &"shell_in":
		_rounds_since_reload[weapon_id] = 0
	if _cues.has(id):
		play_cue(id)


func _on_reload_finished(weapon_id: StringName) -> void:
	if weapon_id == &"axe":
		play_cue(&"calibrate_axe_done")
	elif weapon_id == &"laser_axe":
		play_cue(&"calibrate_laser_done")
	_rounds_since_reload[weapon_id] = 0


func _on_weapon_switched(weapon_id: StringName) -> void:
	if _field_player(false) != null:
		stop_cue(&"chaingun_spin_up")
	if weapon_id == &"laser_axe":
		return
	play_cue(&"weapon_switch")


func _on_melee_swung(weapon_id: StringName) -> void:
	if weapon_id == &"laser_axe":
		play_cue(&"laseraxe_swing")
	elif weapon_id == &"chainsaw":
		return
	elif weapon_id == &"chainsword":
		play_cue(&"axe_swing", Vector3.ZERO, 0.0, 0.8)
		if _field_player() == null:
			play_cue(&"saw_bite", Vector3.ZERO, -8.0, 1.2)
	else:
		play_cue(&"axe_swing")


func _on_kicked(hit: bool) -> void:
	play_cue(&"kick_swing")
	if hit:
		play_cue(&"kick_hit", _listener_position() + _listener_forward() * 1.2)


func _on_hit_landed(info: HitInfo) -> void:
	if info == null:
		return
	var pos: Vector3 = info.position
	# The field mechanism owns marked hard contacts at the actual surface.
	# Leave weak point confirmation intact without doubling a flesh hit.
	if info.attacker != null and info.attacker == _field_player() and info.damage > 0.0:
		if preload("res://game/induction/impact_surface.gd").for_hit(info) != &"flesh":
			if info.is_weakpoint:
				play_cue(&"hit_weakpoint", pos)
			return
	match info.weapon_id:
		&"axe":
			play_cue(&"axe_hit", pos)
		&"laser_axe":
			play_cue(&"laseraxe_hit", pos)
		&"kick":
			play_cue(&"kick_hit", pos)
		&"explosion":
			pass # the explosion cue covers it
		&"plasma":
			play_cue(&"plasma_hit", pos)
			play_cue(&"hit_flesh_light", pos, -4.0)
		&"chainsaw":
			play_cue(&"saw_bite", pos)
			play_cue(&"hit_flesh_heavy", pos, -3.0, 0.8)
		&"chainsword":
			play_cue(&"saw_bite", pos, 2.0)
			play_cue(&"hit_flesh_heavy", pos, -2.0, 0.85)
		&"revolver", &"rail":
			play_cue(&"hit_flesh_heavy", pos)
		&"dbs":
			play_cue(&"hit_flesh_heavy", pos, 1.0, 0.85)
		_:
			if info.is_melee:
				play_cue(&"axe_hit", pos)
			elif info.tier >= HitInfo.TIER_HEAVY:
				play_cue(&"hit_flesh_heavy", pos)
			else:
				play_cue(&"hit_flesh_light", pos)
	if info.is_weakpoint:
		play_cue(&"hit_weakpoint", pos)
	# Melee contact keeps its own short transient layer under the body impact so the hit
	# reads as a physical snap without raising the peak or overlapping the gunshot band.
	if info.is_melee or info.weapon_id in [&"axe", &"laser_axe", &"kick"]:
		var heavy: bool = info.tier >= HitInfo.TIER_HEAVY
		play_cue(&"melee_crack", pos, -1.0 if heavy else 0.0)


func _on_enemy_killed(enemy: Node3D, info: HitInfo) -> void:
	var pos: Vector3 = Vector3.ZERO
	if info != null:
		pos = info.position
	elif is_instance_valid(enemy):
		pos = enemy.global_position
	play_cue(&"kill_confirm")
	play_cue(&"kill_glitch", pos)
	if info != null and (info.overkill or info.tier >= HitInfo.TIER_EXECUTION or _overclock):
		play_cue(&"gib_burst", pos)
	elif info != null and info.is_melee and info.region in [&"arm_l", &"arm_r", &"leg_l", &"leg_r"]:
		play_cue(&"dismember", pos)


func _on_execution_started(_enemy: Node3D) -> void:
	play_cue(&"execution_windup")


func _on_explosion(position: Vector3, radius: float) -> void:
	play_cue(&"explosion", position)
	if radius >= 3.0:
		play_cue(&"blast_big", position)


func _on_player_damaged(amount: float, _from_direction: Vector3, _source_id: StringName) -> void:
	var local: FpsPlayer = _field_player()
	if local != null:
		# The field encounter owns the directional injury mix. Low-health
		# breathing still reads the actual player through _current_health.
		_health_estimate = local.health
		return
	_health_estimate = maxf(0.0, _health_estimate - amount)
	if _player_dead:
		return
	play_cue(&"player_hurt")


func _on_player_healed(amount: float, source: StringName) -> void:
	_health_estimate = minf(player_max_health * 1.5, _health_estimate + amount)
	if _health_estimate > low_health_threshold:
		stop_cue(&"player_breath_low")
	var s: String = String(source)
	if s.begins_with("pickup") or s.begins_with("health") or s.begins_with("medkit") or s.contains("pack"):
		return # pickup_collected plays the pickup sound
	play_cue(&"heal_absorb")


func _on_player_died(_killer_id: StringName) -> void:
	_player_dead = true
	stop_cue(&"player_breath_low")
	play_cue(&"player_death")


func _on_player_footstep(surface: StringName) -> void:
	play_cue(&"footstep_metal" if String(surface).begins_with("metal") else &"footstep_floor")


func _on_player_landed(impact: float) -> void:
	play_cue(&"land", Vector3.ZERO, clampf(linear_to_db(clampf(impact, 0.2, 1.5)), -14.0, 3.0))


func _on_overclock_started() -> void:
	_overclock = true
	play_cue(&"overclock_start")
	play_cue(&"laseraxe_deploy")


func _on_overclock_ended() -> void:
	_overclock = false
	play_cue(&"overclock_end")


func _on_pickup_collected(kind: StringName, _amount: int) -> void:
	var k: String = String(kind)
	if k.begins_with("occult_"):
		play_cue(&"pickup_treasure")
	elif k.begins_with("health") or k.begins_with("medkit") or k.begins_with("blood"):
		play_cue(&"pickup_health")
	elif k.begins_with("token") or k.begins_with("key"):
		play_cue(&"pickup_token")
	elif k.begins_with("treasure") or k.begins_with("loot") or k.begins_with("secret"):
		play_cue(&"pickup_treasure")
	else:
		play_cue(&"pickup_ammo")


## Automatic occult attacks use their own gameplay signal, not weapon_fired: they neither consume
## ammunition nor complete the manual-fire tutorial step. Existing licensed cues provide the layer.
func _connect_occult() -> void:
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player == null:
		return
	_occult_connected = player.get_node_or_null("Occult") as OccultSystem
	if _occult_connected != null:
		_occult_connected.attack_triggered.connect(_on_occult_attack)


func _on_occult_attack(weapon_id: StringName, at: Transform3D) -> void:
	match weapon_id:
		&"garlic_aura":
			play_cue(&"axe_swing", at.origin, -9.0, 1.25)
		&"holy_water":
			play_cue(&"pickup_health", at.origin, -8.0, 0.8)
		&"orbital_tome":
			play_cue(&"calibrate_axe_step", at.origin, -13.0, 1.35)
		&"holy_bolt":
			play_cue(&"laseraxe_swing", at.origin, -12.0, 1.65)


func _on_door_opened(door: Node3D) -> void:
	var pos: Vector3 = door.global_position if is_instance_valid(door) else _listener_position()
	play_cue(&"door_open", pos)


func _on_secret_found(_index: int) -> void:
	play_cue(&"secret_wall")


func _on_level_started(_level_id: StringName, _chapter: int) -> void:
	reset_state()


func _on_level_finished(_stats: Dictionary) -> void:
	play_cue(&"elevator")


# ------------------------------------------------------------------ frame logic

func _process(delta: float) -> void:
	_update_loops()
	if _ak_burst_timer >= 0.0:
		_ak_burst_timer -= delta
		if _ak_burst_timer < 0.0:
			if _ak_burst_count >= ak_burst_min_shots:
				play_cue(&"ak_tail_burst")
			_ak_burst_count = 0
	if _pump_timer >= 0.0:
		_pump_timer -= delta
		if _pump_timer < 0.0:
			play_cue(&"mp133_pump")
			_auto_pump_ms = Time.get_ticks_msec()
	var health: float = _current_health(delta)
	if not _player_dead and health <= low_health_threshold:
		_breath_timer -= delta
		if _breath_timer <= 0.0:
			play_cue(&"player_breath_low")
			_breath_timer = 4.2
	else:
		_breath_timer = 0.0


## D-29: presentation events from the weapon system (loops, launches, flow chain).
func _connect_arsenal() -> void:
	var player := get_tree().get_first_node_in_group(&"player") as FpsPlayer
	if player == null:
		return
	var weapons := player.get_node_or_null("Weapons") as WeaponSystem
	if weapons == null or weapons == _arsenal_connected:
		return
	_arsenal_connected = weapons
	weapons.arsenal_event.connect(_on_arsenal_event)
	weapons.weapon_given.connect(_on_weapon_given)
	var flow := player.get_node_or_null("Flow") as FlowSystem
	if flow != null:
		flow.flow_changed.connect(_on_flow_changed)


func _on_arsenal_event(kind: StringName, weapon_id: StringName, at: Vector3) -> void:
	# The field has a short lift before its first report and a single hand
	# return on release. The later simulation stop must not start a second fall.
	if weapon_id == &"heavy_minigun" and _field_player(false) != null:
		if kind == &"spin_start":
			play_cue(&"chaingun_spin_up", Vector3.ZERO, -7.0, 1.90)
		elif kind == &"spin_stop":
			stop_cue(&"chaingun_spin_up")
		return
	match kind:
		&"saw_start":
			_set_loop(&"saw_cut_loop", true)
			_set_loop(&"saw_idle_loop", false)
		&"saw_stop":
			_set_loop(&"saw_cut_loop", false)
		&"spin_start":
			play_cue(&"chaingun_spin_up")
			_set_loop(&"chaingun_spin_loop", true)
		&"spin_stop":
			_set_loop(&"chaingun_spin_loop", false)
			play_cue(&"chaingun_spin_down")
		&"bounce":
			play_cue(&"grenade_bounce", at)


func _on_weapon_given(_data: WeaponData, is_new: bool) -> void:
	if is_new:
		play_cue(&"weapon_get")


func _on_flow_changed(archetype: StringName, stacks: int) -> void:
	if archetype == &"" or stacks <= 0:
		return
	play_cue(&"flow_max" if stacks >= FlowSystem.MAX_STACKS else &"flow_up", Vector3.ZERO, 0.0, 1.0 + 0.05 * float(stacks))


## Chainsaw idle follows the held weapon; cut and spin loops follow the weapon-system events.
func _update_loops() -> void:
	if _field_player(false) != null:
		for id: StringName in _loops.keys():
			_set_loop(id, false)
		return
	if _arsenal_connected == null or not is_instance_valid(_arsenal_connected):
		return
	var holding_saw: bool = _arsenal_connected.current != null and _arsenal_connected.current.id == &"chainsaw"
	if holding_saw and not _arsenal_connected.cutting:
		_set_loop(&"saw_idle_loop", true)
	elif not holding_saw:
		_set_loop(&"saw_idle_loop", false)
		_set_loop(&"saw_cut_loop", false)
	if _arsenal_connected.current == null or _arsenal_connected.current.id != &"chaingun":
		_set_loop(&"chaingun_spin_loop", false)
	for id: StringName in _loops.keys():
		var entry: Array = _loops[id]
		var player: Node = entry[0]
		if not is_instance_valid(player):
			_loops.erase(id)
			continue
		if bool(entry[1]) and not bool(player.get(&"playing")) and not _inert:
			player.call(&"play")


func _set_loop(id: StringName, wanted: bool) -> void:
	if wanted and _field_player(false) != null:
		return
	var cue: SfxCue = _cues.get(id) as SfxCue
	if cue == null or cue.streams.is_empty() or _inert:
		return
	var entry: Array = _loops.get(id, [])
	if entry.is_empty():
		if not wanted:
			return
		var player := AudioStreamPlayer.new()
		player.stream = cue.streams[0]
		player.volume_db = cue.volume_db
		player.bus = _bus_or_master(cue.bus)
		add_child(player)
		_loops[id] = [player, false]
		entry = _loops[id]
	entry[1] = wanted
	var node: AudioStreamPlayer = entry[0]
	if wanted and not node.playing:
		node.play()
	elif not wanted and node.playing:
		node.stop()


func _current_health(delta: float) -> float:
	var source: Node = get_tree().get_first_node_in_group(health_group) if health_group != &"" else null
	if source != null and health_property in source:
		return float(source.get(health_property))
	# Over-heal above the maximum decays by 1 per second (design.md 规则与状态).
	if _health_estimate > player_max_health:
		_health_estimate = maxf(player_max_health, _health_estimate - delta)
	return _health_estimate


# ------------------------------------------------------------------ pools

func _build_pools() -> void:
	for i: int in flat_voices:
		var p := AudioStreamPlayer.new()
		p.name = "Flat%02d" % i
		add_child(p, false, Node.INTERNAL_MODE_BACK)
		_flat.append(p)
	for i: int in ui_voices:
		var pu := AudioStreamPlayer.new()
		pu.name = "Ui%02d" % i
		pu.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(pu, false, Node.INTERNAL_MODE_BACK)
		_ui.append(pu)
	for i: int in spatial_voices:
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "Spatial%02d" % i
		p3.unit_size = unit_size
		p3.max_distance = max_distance
		p3.max_db = close_boost_db
		p3.attenuation_filter_cutoff_hz = 9000.0
		p3.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p3, false, Node.INTERNAL_MODE_BACK)
		_spatial.append(p3)


## Web export plays through Web Audio samples; registering up front avoids a
## first-play stall on the frame of the event.
func _register_web_samples() -> void:
	if _inert or not OS.has_feature("web"):
		return
	for cue: SfxCue in _cues.values():
		_register_streams(cue.streams)
	for takes: Array in field_takes.values():
		_register_streams(takes)


func _register_streams(streams: Array) -> void:
	for stream: AudioStream in streams:
		if stream != null and stream.can_be_sampled() and not AudioServer.is_stream_registered_as_sample(stream):
			AudioServer.register_stream_as_sample(stream)


func _claim_voice(id: StringName, cue: SfxCue) -> Node:
	var now: int = Time.get_ticks_msec()
	var list: Array = _active.get(id, [])
	var alive: Array = []
	for entry: Array in list:
		var pl: Node = entry[0]
		if is_instance_valid(pl) and bool(pl.get(&"playing")) and pl.get(&"stream") != null:
			alive.append(entry)
	var cap: int = mini(cue.max_voices, int(_voice_cap.get(id, cue.max_voices)))
	if alive.size() >= maxi(1, cap):
		# Reuse this cue's oldest voice (same-cue retrigger).
		var oldest: Array = alive.pop_front()
		var reused: Node = oldest[0]
		alive.append([reused, now])
		_active[id] = alive
		return reused
	var player: Node = _free_player(cue)
	if player == null:
		_active[id] = alive
		return null
	_release_from_others(player)
	alive.append([player, now])
	_active[id] = alive
	return player


func _pool_kind(cue: SfxCue) -> int:
	return 1 if cue.positional else (2 if cue.bus == &"UI" else 0)


func _free_player(cue: SfxCue) -> Node:
	var kind: int = _pool_kind(cue)
	var pool: Array = [_flat, _spatial, _ui][kind]
	var start: int = [_flat_next, _spatial_next, _ui_next][kind]
	for i: int in pool.size():
		var index: int = (start + i) % pool.size()
		var candidate: Node = pool[index]
		if not bool(candidate.get(&"playing")):
			match kind:
				0:
					_flat_next = (index + 1) % pool.size()
				1:
					_spatial_next = (index + 1) % pool.size()
				_:
					_ui_next = (index + 1) % pool.size()
			return candidate
	# Budget exhausted: steal the oldest voice of a lower-or-equal priority cue.
	var victim: Node = null
	var victim_time: int = 1 << 62
	for cue_id: StringName in _active.keys():
		var other: SfxCue = _cues.get(cue_id) as SfxCue
		# Saturated scans see all active voices, but each typed pool accepts
		# only its own player class. A UI voice also owns a separate budget.
		if other == null or other.priority > cue.priority or _pool_kind(other) != kind:
			continue
		for entry: Array in _active[cue_id]:
			if pool.has(entry[0]) and int(entry[1]) < victim_time:
				victim_time = int(entry[1])
				victim = entry[0]
	return victim


func _release_from_others(player: Node) -> void:
	for cue_id: StringName in _active.keys():
		var kept: Array = []
		for entry: Array in _active[cue_id]:
			if entry[0] != player:
				kept.append(entry)
		_active[cue_id] = kept


func _pick_variant(id: StringName, cue: SfxCue) -> AudioStream:
	var streams: Array = cue.streams
	var field: bool = field_takes.has(id) and _field_player(false) != null
	if field:
		streams = field_takes[id]
	var count: int = streams.size()
	if count == 1:
		return streams[0]
	var last: int = int(_last_variant.get(id, -1))
	var index: int = _rng.randi_range(0, count - 1)
	if index == last:
		index = (index + 1 + _rng.randi_range(0, count - 2)) % count
	# Use all three attacks before refilling. The first draw of every
	# group still excludes the preceding tail. No extra voice or RNG call.
	if field and count == 3 and id in [&"dbs_shot", &"chaingun_shot"]:
		var used: int = 0 if last < 0 else int(_field_drawn.get(id, 0))
		for step in count:
			if (used & (1 << index)) == 0:
				break
			index = (index + 1) % count
		used |= 1 << index
		_field_drawn[id] = 0 if used == 7 else used
	_last_variant[id] = index
	return streams[index]


func _bus_or_master(bus_name: StringName) -> StringName:
	return bus_name if AudioServer.get_bus_index(bus_name) >= 0 else &"Master"


func _listener_position() -> Vector3:
	var viewport: Viewport = get_viewport()
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	return camera.global_position if camera != null else Vector3.ZERO


func _listener_forward() -> Vector3:
	var viewport: Viewport = get_viewport()
	var camera: Camera3D = viewport.get_camera_3d() if viewport != null else null
	return -camera.global_basis.z if camera != null else Vector3.FORWARD
