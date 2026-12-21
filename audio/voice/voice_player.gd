class_name VoicePlayer
extends Node
## AUD-03 protagonist voice: short wordless vocals (2D, Voice bus) with a subtitle
## line. Emits `line_started(protagonist, line_id, text)` when a line starts; the HUD
## (IMP-05) finds this node through the group `voice_player` and shows the text
## beside the portrait.
##
## Triggers (CombatEvents, read only): level_started -> start, enemy_killed -> kill
## (chance + cooldown), execution_started -> execution, overclock_started ->
## overclock, player_damaged (heavy) -> hurt, pickup_collected(weapon_*) -> weapon,
## secret_found -> secret, player_died -> death. The set follows
## GameState.protagonist unless `protagonist_override` is set.
## Presentation only: it never writes gameplay state.
##
## AUD-01 already plays a generic hurt grunt and death cry on the same events; the
## hurt and death lines start after `hurt_delay_s` / `death_delay_s` so they follow
## those sounds instead of doubling them.
##
## Subtitle text goes through GameText.text("voice.<line_id>", <English source text>), so
## translations can be added to localization/messages.json under those keys.

signal line_started(protagonist: StringName, line_id: StringName, text: String)
signal line_finished(protagonist: StringName, line_id: StringName)

const GROUP: StringName = &"voice_player"
## Higher interrupts lower; equal or lower waits for its cooldown.
const PRIORITY: Dictionary = {
	&"death": 100, &"overclock": 80, &"execution": 70, &"hurt": 60,
	&"weapon": 50, &"secret": 50, &"start": 40, &"kill": 20,
}

@export var voice_sets: Array[VoiceSet]
## Empty: follow GameState.protagonist. Set (root / sudo) for demos and tests.
@export var protagonist_override: StringName = &""
@export_range(-40.0, 12.0, 0.5) var volume_db: float = -3.0
## Minimum gap after any line before a low-priority line (start, kill) may play (s).
@export var global_gap_s: float = 3.0
## Per-category cooldowns (s).
@export var kill_cooldown_s: float = 9.0
@export var hurt_cooldown_s: float = 12.0
@export var other_cooldown_s: float = 2.0
## Chance that a kill gets a taunt; close (<= close_kill_m), melee or overkill kills add bonus.
@export_range(0.0, 1.0, 0.05) var kill_chance: float = 0.35
@export_range(0.0, 1.0, 0.05) var kill_bonus: float = 0.3
@export var close_kill_m: float = 5.0
## A hit counts as heavy at this damage or when health falls to low_health or less.
@export var heavy_damage: float = 25.0
@export var low_health: float = 30.0
@export var health_group: StringName = &"player"
@export var health_property: StringName = &"health"
@export var start_delay_s: float = 1.2
@export var hurt_delay_s: float = 0.45
## Death line delay after player_died; the death screen appears 1.2 s after death
## (GameRoot.death_screen_delay), so the line starts just before it.
@export var death_delay_s: float = 0.9
@export_group("Debug")
## Tests only: play even on the Dummy/headless audio driver.
@export var allow_dummy_driver: bool = false
@export var log_lines: bool = false

@onready var _player: AudioStreamPlayer = $Line

var current_line: VoiceLine
var current_protagonist: StringName = &""
var _current_priority: int = -1
var _line_end_msec: int = 0
var _last_line_msec: int = -100000
var _category_last: Dictionary = {}
## category -> remaining shuffled line indices (no repeats until all were heard)
var _bags: Dictionary = {}
## Pending delayed line: {"event": StringName, "at": int msec}
var _pending: Dictionary = {}
var _dead: bool = false
var _suppress_kill_until: int = 0
var _rng := RandomNumberGenerator.new()
var _inert: bool = false
var _connected: bool = false
## True in modes without the protagonist voice (V2 marine mission): every line is skipped.
var muted: bool = false


func _ready() -> void:
	add_to_group(GROUP)
	_rng.randomize()
	_inert = not allow_dummy_driver and (DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy")
	# The Line player's bus (Voice) is set in VoicePlayer.tscn; Master only as a fallback.
	if AudioServer.get_bus_index(_player.bus) < 0:
		_player.bus = &"Master"
	_player.finished.connect(_on_finished)
	_register_web_samples()
	_connect_events()


func _exit_tree() -> void:
	_disconnect_events()


# ------------------------------------------------------------------ public API

## Active protagonist id (override, else GameState.protagonist, else root).
func protagonist() -> StringName:
	if protagonist_override != &"":
		return protagonist_override
	var state: Node = get_node_or_null(^"/root/GameState")
	if state != null and "protagonist" in state:
		return StringName(str(state.get("protagonist")))
	return &"root"


func voice_set(id: StringName = &"") -> VoiceSet:
	var who: StringName = id if id != &"" else protagonist()
	for set_: VoiceSet in voice_sets:
		if set_ != null and set_.protagonist == who:
			return set_
	return voice_sets[0] if not voice_sets.is_empty() else null


## Plays a line of `event` now if priority and cooldowns allow. Returns the line or null.
func say(event: StringName, force: bool = false) -> VoiceLine:
	var set_: VoiceSet = voice_set()
	if set_ == null or muted or (_dead and event != &"death"):
		return null
	var now: int = Time.get_ticks_msec()
	var priority: int = int(PRIORITY.get(event, 10))
	if not force:
		var speaking: bool = current_line != null and now < _line_end_msec
		if speaking and priority <= _current_priority:
			return null
		if priority < 50 and now - _last_line_msec < int(global_gap_s * 1000.0):
			return null
		var cooldown: float = kill_cooldown_s if event == &"kill" else (hurt_cooldown_s if event == &"hurt" else other_cooldown_s)
		if _category_last.has(event) and now - int(_category_last[event]) < int(cooldown * 1000.0):
			return null
	var line: VoiceLine = _next_line(set_, event)
	if line == null:
		return null
	var family: AmbienceSound = set_.vocal(line.vocal)
	var stream: AudioStream = family.pick(_rng) if family != null else null
	var length: float = stream.get_length() if stream != null else 1.5
	current_line = line
	current_protagonist = set_.protagonist
	_current_priority = priority
	# Keep the subtitle up for at least the time it takes to read it.
	_line_end_msec = now + int(maxf(length, 0.9 + 0.12 * line.text.length()) * 1000.0)
	_last_line_msec = now
	_category_last[event] = now
	if log_lines:
		print("[VoicePlayer] %s %s %s" % [set_.protagonist, line.id, line.text])
	if not _inert and stream != null:
		_player.stop()
		_player.stream = stream
		_player.volume_db = volume_db + family.volume_db
		_player.pitch_scale = family.random_pitch(_rng)
		_player.play()
	line_started.emit(set_.protagonist, line.id, line_text(line))
	return line


## Subtitle for `line` in the current language (source text is the English line).
static func line_text(line: VoiceLine) -> String:
	return GameText.text("voice." + String(line.id), line.text)


## Re-resolves a subtitle after GameText.language_changed (HUD keeps protagonist + line_id).
func text_for(protagonist_id: StringName, line_id: StringName) -> String:
	var set_: VoiceSet = voice_set(protagonist_id)
	if set_ != null:
		for line: VoiceLine in set_.lines:
			if line != null and line.id == line_id:
				return line_text(line)
	return ""


## Queues `event` after `delay` seconds (replaces a pending lower-priority line).
func say_later(event: StringName, delay: float) -> void:
	if not _pending.is_empty() and int(PRIORITY.get(_pending["event"], 0)) > int(PRIORITY.get(event, 0)):
		return
	_pending = {"event": event, "at": Time.get_ticks_msec() + int(delay * 1000.0)}


func is_speaking() -> bool:
	return current_line != null and Time.get_ticks_msec() < _line_end_msec


func stop_line() -> void:
	_player.stop()
	_pending.clear()
	current_line = null
	_current_priority = -1


func reset_state() -> void:
	stop_line()
	_dead = false
	_category_last.clear()
	_last_line_msec = -100000
	_suppress_kill_until = 0


# ------------------------------------------------------------------ events

func _connect_events() -> void:
	var events: Node = get_node_or_null(^"/root/CombatEvents")
	if events == null:
		push_warning("VoicePlayer: CombatEvents autoload not found; no protagonist lines")
		return
	var table: Array = [
		[&"level_started", _on_level_started], [&"enemy_killed", _on_enemy_killed],
		[&"execution_started", _on_execution_started], [&"overclock_started", _on_overclock_started],
		[&"player_damaged", _on_player_damaged], [&"pickup_collected", _on_pickup_collected],
		[&"secret_found", _on_secret_found], [&"player_died", _on_player_died],
	]
	for pair: Array in table:
		var signal_name: StringName = pair[0]
		var handler: Callable = pair[1]
		if events.has_signal(signal_name) and not events.is_connected(signal_name, handler):
			events.connect(signal_name, handler)
	_connected = true


func _disconnect_events() -> void:
	if not _connected:
		return
	var events: Node = get_node_or_null(^"/root/CombatEvents")
	if events == null:
		return
	for connection: Dictionary in get_incoming_connections():
		var sig: Signal = connection["signal"]
		if sig.get_object() == events:
			events.disconnect(sig.get_name(), connection["callable"])
	_connected = false


func _on_level_started(_level_id: StringName, _chapter: int) -> void:
	reset_state()
	say_later(&"start", start_delay_s)


func _on_enemy_killed(_enemy: Node3D, info: HitInfo) -> void:
	if Time.get_ticks_msec() < _suppress_kill_until:
		return
	var chance: float = kill_chance
	if info != null and (info.is_melee or info.overkill or (info.distance > 0.0 and info.distance <= close_kill_m)):
		chance += kill_bonus
	if _rng.randf() < chance:
		say(&"kill")


func _on_execution_started(_enemy: Node3D) -> void:
	_suppress_kill_until = Time.get_ticks_msec() + 2500
	say(&"execution")


func _on_overclock_started() -> void:
	say(&"overclock")


func _on_player_damaged(amount: float, _from_direction: Vector3, _source_id: StringName) -> void:
	if _dead:
		return
	var heavy: bool = amount >= heavy_damage
	var source: Node = get_tree().get_first_node_in_group(health_group) if health_group != &"" else null
	if source != null and health_property in source:
		var health: float = float(source.get(health_property))
		heavy = heavy or (health > 0.0 and health <= low_health)
	if heavy:
		say_later(&"hurt", hurt_delay_s)


func _on_pickup_collected(kind: StringName, _amount: int) -> void:
	if String(kind).begins_with("weapon_"):
		say(&"weapon")


func _on_secret_found(_index: int) -> void:
	say(&"secret")


func _on_player_died(_killer_id: StringName) -> void:
	stop_line()
	_dead = true
	_pending = {"event": &"death", "at": Time.get_ticks_msec() + int(death_delay_s * 1000.0)}


# ------------------------------------------------------------------ frame logic

func _process(_delta: float) -> void:
	if not _pending.is_empty() and Time.get_ticks_msec() >= int(_pending["at"]):
		var event: StringName = _pending["event"]
		_pending.clear()
		say(event, event == &"death")


func _on_finished() -> void:
	if current_line != null:
		line_finished.emit(current_protagonist, current_line.id)


func _next_line(set_: VoiceSet, event: StringName) -> VoiceLine:
	var options: Array[VoiceLine] = set_.lines_for(event)
	if options.is_empty():
		return null
	var key: String = "%s/%s" % [set_.protagonist, event]
	var bag: Array = _bags.get(key, [])
	if bag.is_empty():
		for i: int in options.size():
			bag.append(i)
		# Shuffle with our RNG so tests can seed it.
		for i: int in range(bag.size() - 1, 0, -1):
			var j: int = _rng.randi_range(0, i)
			var tmp: Variant = bag[i]
			bag[i] = bag[j]
			bag[j] = tmp
	var index: int = int(bag.pop_back())
	_bags[key] = bag
	return options[clampi(index, 0, options.size() - 1)]


func _register_web_samples() -> void:
	if _inert or not OS.has_feature("web"):
		return
	for set_: VoiceSet in voice_sets:
		if set_ == null:
			continue
		for family: AmbienceSound in set_.vocals:
			if family == null:
				continue
			for stream: AudioStream in family.streams:
				if stream != null and stream.can_be_sampled() and not AudioServer.is_stream_registered_as_sample(stream):
					AudioServer.register_stream_as_sample(stream)
