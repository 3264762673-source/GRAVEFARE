## Internal per-Character entry coordinator. The Character generation is the attempt.
class_name CharacterEntry
extends Node

enum Phase { LOADING, ACTIVE, FAILED }
var phase: int = Phase.LOADING
var fallback_allowed := false
var actor: Player3D
var enabled := true
var scene_ready := true
var visual_ready := false
var visual_key := ""
var using_fallback := false
var baseline_received := false
var _started := 0
var _activation_sent := false
var _report_at := 0
var _fallback_started := false

func setup(value: Player3D) -> void:
	actor = value
	enabled = actor.wait_for_entry and MoveSync.instance() != null
	scene_ready = not actor.entry_requires_scene_ready
	if not enabled: phase = Phase.ACTIVE

static func appearance_key(value: CharacterDescription) -> String:
	return JSON.stringify(value.to_wire(false)).sha256_text()

func loaded(value: CharacterDescription) -> void:
	visual_ready = true
	visual_key = appearance_key(value)
	using_fallback = false
	actor._update_entry_visibility()

func accept(state: CharacterState) -> void:
	baseline_received = true
	fallback_allowed = state.entry_fallback
	if enabled: _set_phase(state.entry_phase)

func _process(_delta: float) -> void:
	if not enabled or not is_instance_valid(actor): return
	var sync := MoveSync.instance()
	if sync == null or MoveSync.of(MoveSync.peer_of(actor)) != actor: return
	if not MoveSync.has_live_peer(multiplayer): return
	if multiplayer.is_server():
		_server_step(sync)
	else:
		_client_step(sync)

func _server_step(sync: Node) -> void:
	if phase == Phase.FAILED: return
	var now := Time.get_ticks_msec()
	if _started == 0: _started = now
	if phase == Phase.LOADING and now - _started >= int(actor.entry_timeout_seconds * 1000.0):
		_fail(sync)
		return
	if not fallback_allowed and now - _started >= int(actor.appearance_timeout_seconds * 1000.0):
		fallback_allowed = true
		actor._replication.publish()
	# The motion owner commits the command/data write at a simulation boundary.
	if phase == Phase.LOADING and _activation_sent and actor._entry_motion_ready():
		_set_phase(Phase.ACTIVE)
		actor._replication.publish()

func _client_step(sync: Node) -> void:
	if phase == Phase.FAILED: return
	if baseline_received and fallback_allowed and not visual_ready and not _fallback_started:
		_fallback_started = true
		if actor._shows_remote_loading_view() or actor._uses_profile_appearance():
			actor._appearance._schedule_remote_loading(actor._update_entry_visibility)
		visual_ready = true
		using_fallback = true
		actor.appearance_fallback.emit()
		actor._update_entry_visibility()
	if phase != Phase.LOADING or not baseline_received or not visual_ready or not scene_ready: return
	var peer := MoveSync.peer_of(actor)
	if peer != multiplayer.get_unique_id(): return
	var session := GameSession.instance()
	if session != null and not session.is_ready(): return
	if not using_fallback and (actor.profile_status != "ready" or visual_key != appearance_key(actor.description)): return
	var now := Time.get_ticks_msec()
	if now < _report_at: return
	_report_at = now + 500
	actor._replication.channel.report_entry(sync.entity_generation(actor), sync.entity_period(peer),
		sync.current_map_epoch(), visual_key, using_fallback)

## Called only after channel ownership/generation/view validation.
func confirm(key: String, fallback: bool) -> void:
	if phase != Phase.LOADING or _activation_sent: return
	if _started == 0: return
	if Time.get_ticks_msec() - _started >= int(actor.entry_timeout_seconds * 1000.0): return
	if fallback:
		if not fallback_allowed: return
	elif actor.profile_status != "ready" or key != appearance_key(actor.description):
		return
	_activation_sent = actor._activate_entry_motion()

func _set_phase(value: int) -> void:
	if phase == value or phase == Phase.FAILED: return
	phase = value
	actor._update_entry_visibility()
	actor.entry_state_changed.emit(value)

func _fail(sync: Node) -> void:
	_set_phase(Phase.FAILED)
	actor._replication.publish()
	sync.remove_player(MoveSync.peer_of(actor), "CHARACTER_ENTRY_TIMEOUT", "Character content was not ready before the entry deadline")
