## A networked 3D player with Typed movement and a configurable character.
## Extend this script on the Player scene to add game rules.
class_name Player3D
extends Node3D

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const _DEFAULT_NETWORK_TICKRATE := 30.0
## Emitted when [member description] changes: on the server after [method set_appearance], on a client after a server baseline with a different description (or the first baseline) is accepted, and on a respawned replacement character that restores the saved description. Passes a copy.
signal appearance_changed(description: CharacterDescription)
## Client only. Emitted when the presentation finished loading [param description]. Sockets from [method appearance_socket] are valid from here.
signal appearance_loaded(description: CharacterDescription)
## Client: the appearance deadline allows entry with a missing appearance.
signal appearance_fallback()
## Replicated entry phase (CharacterEntry.Phase). Games gate combat on is_gameplay_ready().
signal entry_state_changed(phase: int)
## Client only. Emitted when loading the appearance failed; [param code] is the loader error code.
signal appearance_failed(code: String)
## Client-local visual capabilities, not permission to perform server actions.
signal appearance_actions_changed(actions: PackedStringArray)
## Client only. Emitted when the rendered appearance lacks the motion for the requested [param action].
signal action_unsupported(action: String)
## Emitted when the user-profile (or fixed) appearance could not be resolved. Server: after a failed profile read or an invalid fixed description ([param error] code for example [code]APPEARANCE_CONFIG_INVALID[/code]). Client: when the server baseline first reports [code]unavailable[/code] ([code]PROFILE_UNAVAILABLE[/code]).
signal profile_unavailable(error: SdkError)
## Emitted on server and clients when a new action instance starts (see [method play_action]); [param action] is the action ID such as [code]gw:punch[/code]. Clients also get it when a server baseline restarts the action or a new life begins.
signal action_started(action: String)
## Emitted once when the character becomes dead ([method die] on the server, the replicated state on clients).
signal died()
## Emitted when a new life starts after [method respawn] (server, on the replacement character) and on clients that accept a baseline with a new [member life_epoch].
signal respawned()
## Game-owned visual capabilities (actions and appearance source). Duplicated in [code]_ready()[/code]; changes to the original resource afterwards have no effect. A default [CharacterDefinition] is used when null.
@export var definition: CharacterDefinition
## Wait for the owning client's usable appearance before server gameplay activation.
## Disable only when the game supplies its own authoritative entry policy.
@export var wait_for_entry := true
## If true, the local game must call Player3D.set_entry_scene_ready() after its
## scene/collision content and controls are ready. Set before adding the component to the tree.
@export var entry_requires_scene_ready := false
## Server elapsed time before entry can proceed with a missing appearance.
@export_range(0.1, 120.0) var appearance_timeout_seconds := 40.0
## Server time allowed for complete entry, excluding reported background intervals.
## The appearance fallback and inactivity deadlines continue independently.
@export_range(1.0, 180.0) var entry_timeout_seconds := 60.0

## Current appearance description. The server sets it with [method set_appearance]; clients receive it from the server baseline.
var description: CharacterDescription = CharacterDescription.default_avatar()
## Revision string of the profile the current appearance came from; [code]"0"[/code] for fixed or game-owned appearances. Replicated to clients.
var profile_revision := "0"
## One of [code]"loading"[/code], [code]"ready"[/code] or [code]"unavailable"[/code]. Replicated to clients; clients load the selected appearance only when [code]"ready"[/code]. An unavailable first appearance waits for the entry fallback deadline.
var profile_status := "loading"
## Horizontal speed in units per second. Server: from the real velocity after the last movement step. Client: from the interpolated velocity each frame. Presentation use only.
var travel_speed := 0.0
## Vertical velocity in units per second (positive is up), updated together with [member travel_speed].
var vertical_speed := 0.0
## Whether the character stood on the floor after the last authoritative step. Replicated to clients.
var grounded := false
## True between [method die] and the next life. Replicated to clients; a dead character ignores movement input.
var dead := false
## Counter incremented whenever an action starts or the character dies/respawns. Replicated; lets clients restart a repeated action.
var action_instance := 0
## Network tick at which the current action started. Replicated.
var action_start_tick := 0
## Duration in seconds of the current timed action, [code]0.0[/code] when none. Replicated.
var action_duration := 0.0
var _land_until := 0.0
## Counter incremented on each respawn. Replicated; a change makes clients treat the state as a new life.
var life_epoch := 0
## ID of the current action; [code]"gw:idle"[/code] when none, [code]"gw:death"[/code] when dead. Replicated.
var action_id := "gw:idle"
## Seconds left of the current timed action, recomputed every frame from the network clock.
var action_remaining := 0.0
var _idle_motion := "gw:idle"
var _replication: CharacterReplication
var _appearance: Character
var _player: PlayerProfileSource
var _profile_generation := 0
var _visual_action := ""
var _refreshing := false
var _audio: AudioStreamPlayer3D
var _network_clock: Node
var _appearance_requested := false
var _restored_appearance: CharacterDescription
var _airborne_falling := false
var _airborne_life := -1
var _entry: CharacterEntry
var _local_visual_visible := true
var _binding: EntitySync

## Scene used to create the current character. Its root must extend Character.
@export var character_scene: PackedScene = preload("res://addons/gamewave_sdk/character/humanoid.tscn")
## Show this player's admitted roster name above their visible character on clients.
@export var show_nameplate := true:
	set(value):
		show_nameplate = value
		_refresh_nameplate()
var _name_presence: SessionPresence
var _nameplate: Label3D

## Current character instance, available after player setup on both endpoints.
var character: Character:
	get: return _character
var _character: Character

## Display position already interpolated and corrected by typed EntitySync.
func get_presentation_position() -> Vector3:
	return global_position

## Whether the server has activated this Character. Also check dead/health for combat.
func is_gameplay_ready() -> bool:
	return _entry != null and _entry.phase == CharacterEntry.Phase.ACTIVE

## Local owner: finish the optional scene/content gate for this Character incarnation.
## It is monotonic; a visual refresh cannot put an active Character back into protection.
func set_entry_scene_ready() -> void:
	if _entry != null and not multiplayer.is_server() and MoveSync.mine() == self:
		_entry.scene_ready = true

func _update_entry_visibility() -> void:
	if _appearance != null:
		var ready := is_gameplay_ready() and _entry.visual_ready
		if _entry.using_fallback and not is_instance_valid(_appearance._view):
			ready = false
		if _appearance._view is CharacterLoadingView:
			ready = is_gameplay_ready() and _entry.baseline_received and (_entry.using_fallback or _appearance._first_load_failed)
		_appearance.visible = _local_visual_visible and ready and _entry.phase != CharacterEntry.Phase.FAILED

func _shows_remote_loading_view() -> bool:
	var peer := MoveSync.peer_of(self)
	return peer > 0 and peer != multiplayer.get_unique_id()


func _ready() -> void:
	_binding = EntitySync.find_on(self)
	if _binding == null:
		SdkLog.error("player", "Player3D requires an EntitySync child")
		set_process(false)
		return
	_network_clock=get_node_or_null("/root/NetworkTime")
	if _network_clock==null:
		SdkLog.error("character", "Player3D requires the session template NetworkTime autoload")
		set_process(false)
		return
	if definition==null: definition=CharacterDefinition.new()
	else: definition=definition.duplicate(true)
	var override := definition.description()
	if override!=null: description=override
	if not is_finite(appearance_timeout_seconds): appearance_timeout_seconds = 40.0
	appearance_timeout_seconds = clampf(appearance_timeout_seconds, 0.1, 120.0)
	if not is_finite(entry_timeout_seconds): entry_timeout_seconds = 60.0
	entry_timeout_seconds = clampf(entry_timeout_seconds, appearance_timeout_seconds + 1.0, 180.0)
	if character_scene == null or not character_scene.can_instantiate():
		SdkLog.error("player", "Player3D requires a character scene")
		set_process(false)
		return
	var body := character_scene.instantiate()
	_character = body as Character
	if _character == null:
		body.free()
		SdkLog.error("player", "The character scene root must extend Character")
		set_process(false)
		return
	_character._request_action = play_action
	_character.definition = definition
	_character.visible = false
	add_child(_character)
	_entry = CharacterEntry.new()
	_entry.name = "Entry"
	_entry.setup(self)
	add_child(_entry)
	_replication=CharacterReplication.new()
	_replication.name="CharacterState"
	add_child(_replication)
	if not multiplayer.is_server():
		_bind_nameplate.call_deferred()
		_appearance=_character
		_appearance.definition=definition
		_appearance.defer_entry_fallback = true
		_appearance._fallback_installed.connect(_update_entry_visibility)
		_appearance.visible = false
		_appearance.loaded.connect(_appearance_ready)
		_appearance._rig_fallback_installed.connect(_on_rig_fallback_installed)
		_appearance.failed.connect(func(code: String) -> void: appearance_failed.emit(code))
		_appearance.capabilities_changed.connect(func(actions: PackedStringArray) -> void: appearance_actions_changed.emit(actions))
		_appearance.action_unsupported.connect(func(action: String) -> void: action_unsupported.emit(action))
		# The channel survives local map/body replacement, but not the connection.
		# Only a previously confirmed local Profile appearance can be carried over.
		if _uses_profile_appearance() and _replication.channel != null:
			_restored_appearance = _replication.channel.local_appearance(self)
		if _restored_appearance != null:
			_appearance._preparation_priority = 1
			_appearance.load_description(_restored_appearance)

		_audio=AudioStreamPlayer3D.new()
		add_child(_audio)
	if multiplayer.is_server(): _configure_motion.call_deferred()

func _bind_nameplate() -> void:
	if not _active_entity() or MoveSync.peer_of(self) <= 0: return
	_name_presence = get_tree().root.get_node_or_null(SessionPresence.NODE_NAME) as SessionPresence
	if _name_presence != null:
		_name_presence.count_changed.connect(_refresh_nameplate)
		_refresh_nameplate()

func _refresh_nameplate(_count: int = 0) -> void:
	if not is_instance_valid(_name_presence) or not is_instance_valid(_character): return
	var title := _name_presence._display_name_for_peer(MoveSync.peer_of(self)).strip_edges()
	if not show_nameplate or title.is_empty():
		if is_instance_valid(_nameplate): _nameplate.hide()
		return
	if _nameplate == null:
		_nameplate = Label3D.new()
		_nameplate.name = "PlayerName"
		_nameplate.position = _character.nameplate_offset
		_nameplate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_nameplate.font_size = 50
		_nameplate.pixel_size = 0.006
		_nameplate.outline_size = 5
		_nameplate.outline_modulate = Color("17232e")
		_nameplate.visibility_range_end = 35.0
		_nameplate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_character.add_child(_nameplate)
	title = title.replace("\r", " ").replace("\n", " ")
	_nameplate.text = title.left(20) + "…" if title.length() > 21 else title
	_nameplate.show()

## Compatibility setting. Accepts 0 or 10–60 Hz. Current providers use their native animation rate.
func set_animation_update_rate(hz: float) -> Error:
	if not is_finite(hz) or (hz != 0.0 and (hz < 10.0 or hz > 60.0)):
		return ERR_INVALID_PARAMETER
	return OK

## Returns 0 for native animation cadence.
func get_animation_update_rate() -> float:
	return 0.0

## Local presentation only: shows or hides this character's model on this peer. The physics body and replication are unaffected. [PlayerControls] uses it for first person.
func set_local_appearance_visible(value: bool) -> void:
	_local_visual_visible = value
	_update_entry_visibility()

## Returns whether the local model is visible. Returns [code]true[/code] when there is no presentation (dedicated server).
func is_local_appearance_visible() -> bool:
	return _appearance.visible if is_instance_valid(_appearance) else true

## Presentation-only socket for [param slot]. May be null until [signal appearance_loaded], on a dedicated server, or for rigs without that socket. Reacquire after [signal appearance_loaded]: replacing an appearance retires its sockets.
func appearance_socket(slot: String) -> Node3D:
	return _appearance.socket(slot) if is_instance_valid(_appearance) else null

## Actions supported by the currently rendered appearance. Empty before loading
## and on the server. A pending/failed replacement may retain the previous visual.
func available_actions() -> PackedStringArray:
	return _appearance.available_actions() if is_instance_valid(_appearance) else PackedStringArray()

## Server only; [SessionServer] calls it, games do not. Associates the [GamePlayer] whose profile supplies the appearance when [member CharacterDefinition.appearance_source] is [code]USER_PROFILE[/code]. Rebinding to another player retires an in-flight profile read; the profile is loaded on the next deferred call.
func bind_player(player: PlayerProfileSource) -> void:
	if player != _player:
		_profile_generation += 1
		_refreshing = false
	_player=player
	# Spawn configuration (including a saved respawn appearance) completes first.
	_refresh_bound_profile.call_deferred(_profile_generation)
func _refresh_bound_profile(generation: int) -> void:
	# Admission may replace the initial null binding in the same frame. Its old
	# queued dispatch must not read the replacement account a second time.
	if generation == _profile_generation: _load_profile(false)
## Server only; no-op on clients. Re-resolves the appearance according to [member CharacterDefinition.appearance_source]: [code]USER_PROFILE[/code] re-reads the bound player's profile (no-op without a bound player or while a read is pending), [code]FIXED[/code] applies the fixed description, [code]GAME[/code] does nothing. Emits [signal profile_unavailable] on failure. Awaitable.
func refresh_profile() -> void:
	await _load_profile(true)

func _load_profile(refresh: bool) -> void:
	if not _active_entity() or not multiplayer.is_server(): return
	# Changing the source retires an in-flight Profile read immediately. Its late
	# result cannot block or overwrite the game-owned replacement.
	if definition.appearance_source != CharacterDefinition.AppearanceSource.USER_PROFILE:
		_profile_generation += 1
		_refreshing = false
	if definition.appearance_source == CharacterDefinition.AppearanceSource.GAME:
		return # Game code publishes an appearance explicitly; never read Profile.
	if definition.appearance_source == CharacterDefinition.AppearanceSource.FIXED:
		var fixed := definition.description()
		if fixed == null:
			profile_status = "unavailable"
			_replication.publish()
			profile_unavailable.emit(SdkError.new("APPEARANCE_CONFIG_INVALID", "Fixed appearance requires a valid description"))
			return
		profile_revision = "0"
		set_appearance(fixed)
		return
	if _player == null or _refreshing: return
	_refreshing=true
	_profile_generation+=1
	var generation:=_profile_generation
	var player:=_player
	var result:=await player._get_character_profile(refresh, definition.allowed_asset_hosts)
	if not _active_entity() or generation!=_profile_generation or player!=_player: return
	_refreshing=false
	if definition.appearance_source != CharacterDefinition.AppearanceSource.USER_PROFILE: return
	if not result.ok:
		profile_status="unavailable"
		if is_instance_valid(_entry):
			_entry.fallback_allowed = true
		_replication.publish()
		profile_unavailable.emit(result.error.copy())
		return
	profile_status="ready"
	profile_revision=result.profile.revision
	if definition.appearance_override.is_empty(): set_appearance(result.profile.character)
	else: _replication.publish()
## Server only. Sets and replicates the appearance.
## Returns [constant ERR_INVALID_PARAMETER] on a client, for null, or for an invalid description; otherwise [constant OK].
func set_appearance(value: CharacterDescription) -> Error:
	if not multiplayer.is_server() or value==null or value.copy()==null: return ERR_INVALID_PARAMETER
	description=value.copy()
	if definition.appearance_source != CharacterDefinition.AppearanceSource.USER_PROFILE:
		profile_status="ready"
	appearance_changed.emit(description.copy())
	_replication.publish()
	return OK
## Local presentation only: selects the motion used while standing. Explicit actions, death and airborne motion take precedence. Moving upper-body stances are unavailable on the current rig.
## Returns [constant ERR_INVALID_PARAMETER] if [param action] is unsupported or not usable as a moving stance; otherwise [constant OK].
func set_idle_motion(action := "gw:idle", while_moving := false) -> Error:
	if not definition.supports(action): return ERR_INVALID_PARAMETER
	if while_moving: return ERR_INVALID_PARAMETER
	_idle_motion = action
	return OK

## Server only. Starts a timed action and replicates it to observers. The action must be supported by [member definition] and have a duration in [member CharacterDefinition.action_durations] (0 to 30 seconds).
## Returns [constant ERR_UNAVAILABLE] on a client, when dead, or for an unknown/untimed action; [constant ERR_INVALID_PARAMETER] for an invalid duration; otherwise [constant OK]. Emits [signal action_started].
func play_action(action: String) -> Error:
	if not _active_entity() or not multiplayer.is_server() or _in_replay() or not is_gameplay_ready() or dead or not definition.supports(action) or action not in definition.action_durations: return ERR_UNAVAILABLE
	var duration: float=definition.action_durations[action]
	if not is_finite(duration) or duration<=0 or duration>30: return ERR_INVALID_PARAMETER
	action_id=action
	action_remaining=duration
	action_duration=duration
	action_instance+=1
	action_start_tick=network_tick()
	action_started.emit(action)
	_replication.publish()
	return OK
## Server only; no-op on clients or when already dead. Marks the character dead, plays [code]gw:death[/code] and emits [signal died]. Use [method respawn] to start a new life.
func die() -> void:
	if not multiplayer.is_server() or not is_gameplay_ready() or dead or _in_replay(): return
	if not _stop_motion(): return
	dead=true
	action_instance+=1
	action_start_tick=network_tick()
	action_duration=0.0
	action_id="gw:death"
	action_remaining=0.0
	died.emit()
	_replication.publish()
## Server only; ignored on clients or for a non-finite position. Starts a new life at [param at] with zero velocity: when MoveSync is active the entity is replaced via [code]MoveSync.respawn_character[/code] (appearance and profile state carry over), without an active session no replacement is attempted. Emits [signal respawned].
##
## Replaces the MoveSync entity generation.
func respawn(at: Vector3) -> void:
	if not multiplayer.is_server() or _in_replay() or not at.is_finite(): return
	var sync := MoveSync.instance()
	if sync == null:
		return
	var saved := description.copy()
	var revision := profile_revision
	var saved_status := profile_status
	var life := life_epoch+1
	var configure := func(replacement: Node) -> void:
		var lifecycle := replacement as Player3D
		if lifecycle != null:
			lifecycle.life_epoch=life
			lifecycle.profile_revision=revision
			lifecycle.profile_status=saved_status
			# Restore the complete baseline without treating an unresolved GAME
			# appearance as a new, ready game selection.
			lifecycle.description=saved.copy()
			lifecycle.appearance_changed.emit(saved.copy())
			lifecycle._replication.publish()
			lifecycle.respawned.emit()
	sync.respawn_character(MoveSync.peer_of(self),sync.entity_generation(self),_respawn_motion(at),configure)
func _in_replay() -> bool:
	var rollback := get_node_or_null("/root/NetworkRollback")
	return rollback != null and rollback.is_rollback()

func _process(_delta: float) -> void:
	var was_grounded := grounded
	_read_motion()
	var sync:=MoveSync.instance()
	var clock_tick: float=sync.presentation_tick() if sync!=null and not multiplayer.is_server() else float(network_tick())
	if grounded and not was_grounded: _land_until = clock_tick + network_tickrate() * .20
	var elapsed:=maxf(0.0,(clock_tick-action_start_tick)/network_tickrate())
	action_remaining=maxf(0,action_duration-elapsed)
	if action_duration>0 and action_remaining==0 and multiplayer.is_server():
		action_id="gw:idle"
		action_duration=0
		_replication.publish()
	if _appearance==null: return
	_appearance.set_speed(travel_speed)
	var motion := _select_presentation_motion(clock_tick)
	if motion!=_visual_action:
		_visual_action=motion
		_appearance.play(motion)
		if definition.sounds.has(motion):
			_audio.stream=definition.sounds[motion]
			_audio.play()
## Airborne presentation has one apex transition per flight. A zero-speed
## snapshot retains ascent; descending velocity latches fall until landing.
## Update this phase even during an explicit action so its completion resumes
## the current flight instead of briefly restarting locomotion.
func _select_presentation_motion(clock_tick: float) -> String:
	if life_epoch != _airborne_life:
		_airborne_life = life_epoch
		_airborne_falling = false
	if grounded:
		_airborne_falling = false
	elif vertical_speed < 0.0:
		_airborne_falling = true
	if dead: return "gw:death"
	if action_remaining > 0.0: return action_id
	if not grounded: return "gw:fall" if _airborne_falling else "gw:jump"
	if clock_tick < _land_until: return "gw:land"
	if travel_speed > .2:
		return "gw:run" if travel_speed > definition.run_animation_threshold else "gw:walk"
	return _idle_motion

## Client side: applies a replicated [CharacterState] baseline. Called by the SDK replication layer; games do not call it.
func accept_state(state: CharacterState) -> void:
	_entry.accept(state)
	var changed := state.description._has_catalog_assets() != description._has_catalog_assets() \
			or JSON.stringify(state.description.to_wire(false)) != JSON.stringify(description.to_wire(false))
	var fresh_life:=state.life!=life_epoch
	var was_dead:=dead
	var was_grounded:=grounded
	var restart:=state.action_instance!=action_instance or fresh_life
	description=state.description.copy()
	if state.profile_status=="unavailable" and profile_status!="unavailable": profile_unavailable.emit(SdkError.new("PROFILE_UNAVAILABLE","The server could not load this profile"))
	profile_status=state.profile_status
	profile_revision=state.revision
	dead=state.dead
	grounded=state.grounded
	life_epoch=state.life
	action_id=state.action
	action_instance=state.action_instance
	action_start_tick=state.action_start
	action_duration=state.duration
	# Allow the authored 0.18-second landing to settle before grounded gait.
	if grounded and not was_grounded: _land_until=state.tick+network_tickrate()*.20
	# A newly spawned presentation waits for a server-owned appearance baseline.
	# Mark the request before async loading so state updates cannot restart GLB IO.
	if changed: _appearance_requested=false
	var remote_profile := _uses_profile_appearance() and _shows_remote_loading_view()
	if remote_profile and not is_gameplay_ready():
		_appearance._hold_entry_presentation(true)
	if profile_status=="ready" and not _appearance_requested:
		_appearance_requested=true
		# The matching baseline confirms the carried visual without rebuilding it
		# or restarting an already pending GLB load. Changed data still replaces it.
		var restored_matches := _restored_appearance != null and _appearance.last_error.is_empty() \
			and JSON.stringify(_restored_appearance.to_wire(false)) == JSON.stringify(description.to_wire(false))
		_restored_appearance = null
		if not restored_matches:
			_appearance._preparation_priority = int(MoveSync.peer_of(self) == multiplayer.get_unique_id())
			_appearance.load_description(description)
		elif _appearance._view != null and not _appearance._view is CharacterLoadingView:
			_entry.loaded(description)
			_remember_appearance(description)
		appearance_changed.emit(description.copy())
	# Apply the new baseline before releasing the view prepared for this entry.
	if remote_profile and is_gameplay_ready():
		_appearance._hold_entry_presentation(false)
	if restart:
		_visual_action=""
		_appearance.play(action_id,true)
		_seek_action()
		action_started.emit(action_id)
	if dead and not was_dead: died.emit()
	if fresh_life: respawned.emit()
func _seek_action() -> void:
	var sync:=MoveSync.instance()
	if sync!=null and (dead or action_duration>0):
		_appearance.seek(maxf(0,(sync.presentation_tick()-action_start_tick)/network_tickrate()))
func _matches_expected_appearance(value: CharacterDescription) -> bool:
	if value == null:
		return false
	var key := CharacterEntry.appearance_key(value)
	if is_instance_valid(_appearance) and _appearance._description != null:
		if key != CharacterEntry.appearance_key(_appearance._description):
			return false
	if _appearance_requested:
		return description != null and key == CharacterEntry.appearance_key(description)
	return true

func _appearance_ready(value: CharacterDescription) -> void:
	if not _active_entity() or not _matches_expected_appearance(value):
		return
	_entry.loaded(value)
	_remember_appearance(value)
	_seek_action()
	appearance_loaded.emit(value)

func _on_rig_fallback_installed(value: CharacterDescription) -> void:
	if not _active_entity():
		return
	if value != null:
		if not _matches_expected_appearance(value):
			return
		_entry.loaded(value)
		_seek_action()
	_update_entry_visibility()

func _uses_profile_appearance() -> bool:
	return definition.appearance_source == CharacterDefinition.AppearanceSource.USER_PROFILE and definition.appearance_override.is_empty()

func _remember_appearance(value: CharacterDescription) -> void:
	if not _appearance_requested or profile_status != "ready" or not _uses_profile_appearance(): return
	if _replication.channel != null: _replication.channel.remember_local_appearance(self, value)
func _exit_tree() -> void:
	if is_instance_valid(_name_presence):
		_name_presence.count_changed.disconnect(_refresh_nameplate)
		_name_presence = null
	_profile_generation += 1

func _active_entity() -> bool:
	return is_inside_tree() and not is_queued_for_deletion()

# Resolve the opt-in clock at runtime; non-Character SDK clients need no autoload.
## Current tick of the template's [code]NetworkTime[/code] autoload.
func network_tick() -> int:
	if not is_instance_valid(_network_clock):
		return 0
	var raw_tick: Variant = _network_clock.get("tick")
	return int(raw_tick) if raw_tick is int else 0
## Tick rate of the template's [code]NetworkTime[/code] autoload.
func network_tickrate() -> float:
	if is_instance_valid(_network_clock):
		var raw_rate: Variant = _network_clock.get("tickrate")
		if (raw_rate is int or raw_rate is float) and is_finite(float(raw_rate)) and float(raw_rate) > 0.0:
			return float(raw_rate)
	var configured: Variant = ProjectSettings.get_setting(&"netfox/time/tickrate", _DEFAULT_NETWORK_TICKRATE)
	if (configured is int or configured is float) and is_finite(float(configured)) and float(configured) > 0.0:
		return float(configured)
	return _DEFAULT_NETWORK_TICKRATE

func _configure_motion() -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	if not _entry.enabled and not _activate_entry_motion():
		var sync := MoveSync.instance()
		if sync != null: sync._typed_fail("PLAYER_ENTRY_COMMAND_REJECTED", "Player model rejected its entry command")

func _send_motion_command(command: SimCommand) -> bool:
	var sync := MoveSync.instance()
	if sync == null or _binding == null or _binding.reference == null: return false
	var operation: EntityOperation = sync.entity_command(_binding.reference, command)
	if not operation.accepted:
		SdkLog.error("character", "Player lifecycle command rejected")
		return false
	_observe_motion_command(operation)
	return true

func _observe_motion_command(operation: EntityOperation) -> void:
	var result := await operation.wait_for_result()
	if not result.ok and is_inside_tree() and not is_queued_for_deletion():
		SdkLog.error("character", "Player lifecycle command failed: %s" % result.code)

func _stop_motion() -> bool:
	if MoveSync.instance() == null: return true
	return _send_motion_command(PlayerMotion3D.Stop.new())

func _read_motion() -> void:
	if _binding == null: return
	var state := _binding.presented_state() as PlayerMotion3D.State
	if state == null: return
	grounded = state.grounded
	travel_speed = state.velocity.slide(Vector3.UP).length()
	vertical_speed = state.velocity.y

func _respawn_motion(at: Vector3) -> Dictionary:
	return {"position": at, "velocity": Vector3.ZERO, "orientation": Quaternion.IDENTITY,
		"grounded": false, "jump_held": false, "movement_enabled": true, "entry_active": false}

func _activate_entry_motion() -> bool:
	return _send_motion_command(PlayerMotion3D.Enter.new())

func _entry_motion_ready() -> bool:
	return _binding != null and _binding._state is PlayerMotion3D.State and _binding._state.entry_active
