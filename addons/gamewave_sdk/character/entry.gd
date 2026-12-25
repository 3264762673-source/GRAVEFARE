## Internal per-Character entry coordinator. The Character generation is the attempt.
class_name CharacterEntry
extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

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
var _started := -1
var _background_at_start := 0
var _entry_clock_id := 0
var _activation_sent := false
var _report_at := 0
var _fallback_started := false
var _confirm_attempts := 0
var _last_confirm_reject := ""

func setup(value: Player3D) -> void:
	actor = value
	enabled = actor.wait_for_entry and MoveSync.instance() != null
	scene_ready = not actor.entry_requires_scene_ready
	if not enabled: phase = Phase.ACTIVE

static func appearance_key(value: CharacterDescription) -> String:
	return JSON.stringify(value.to_wire(false)).sha256_text()

func loaded(value: CharacterDescription) -> void:
	if value == null:
		return
	if is_instance_valid(actor):
		var key := appearance_key(value)
		if actor._appearance_requested and (actor.description == null or key != appearance_key(actor.description)):
			return
		if is_instance_valid(actor._appearance) and actor._appearance._description != null and key != appearance_key(actor._appearance._description):
			return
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

func _background_ms(now: int, bind_clock := true) -> int:
	var server := SessionServerOwner.current
	if not is_instance_valid(server) or not is_instance_valid(server._inactivity_service): return 0
	var clock: RefCounted = server._inactivity_service.entry_clock(MoveSync.peer_of(actor))
	if clock == null: return 0
	var clock_id := clock.get_instance_id()
	if _entry_clock_id == 0:
		if bind_clock: _entry_clock_id = clock_id
	elif _entry_clock_id != clock_id:
		return 0
	return clock.background_ms(now)

func _expired(now: int) -> bool:
	var elapsed := now - _started
	var timeout := int(actor.entry_timeout_seconds * 1000.0)
	if elapsed < timeout: return false
	# A replacement Character can start during an existing pause. Credit only
	# the overlap with this generation, including before the next process step.
	return elapsed - maxi(0, _background_ms(now) - _background_at_start) >= timeout

func _server_step(sync: Node) -> void:
	if phase == Phase.FAILED: return
	var now := Time.get_ticks_msec()
	if _started == -1:
		_started = now
		_background_at_start = _background_ms(now)
	if phase == Phase.LOADING and _expired(now):
		_fail(sync, now)
		return
	if not fallback_allowed and now - _started >= int(actor.appearance_timeout_seconds * 1000.0):
		fallback_allowed = true
		actor._replication.publish()
		if phase == Phase.LOADING:
			_emit_diagnostic(SdkLog.Level.INFO, "fallback_allowed", now)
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
	_confirm_attempts += 1
	if _started == -1:
		_last_confirm_reject = "not_started"
		return
	if _expired(Time.get_ticks_msec()):
		_last_confirm_reject = "expired"
		return
	if fallback:
		if not fallback_allowed:
			_last_confirm_reject = "fallback_not_allowed"
			return
	elif actor.profile_status != "ready":
		_last_confirm_reject = "profile_not_ready"
		return
	elif actor.description == null or key != appearance_key(actor.description):
		_last_confirm_reject = "appearance_key_mismatch"
		return
	_activation_sent = actor._activate_entry_motion()
	_last_confirm_reject = "" if _activation_sent else "activation_rejected"

func _set_phase(value: int) -> void:
	if phase == value or phase == Phase.FAILED: return
	phase = value
	actor._update_entry_visibility()
	actor.entry_state_changed.emit(value)

func _diagnostic_snapshot(event_name: String, now: int) -> Dictionary:
	var elapsed_ms := maxi(0, now - _started) if _started != -1 else 0
	var background_ms := maxi(0, _background_ms(now, false) - _background_at_start) if _started != -1 else 0
	var valid_actor := is_instance_valid(actor)
	return {
		"event": event_name,
		"peer": MoveSync.peer_of(actor) if valid_actor else 0,
		"elapsed_ms": elapsed_ms,
		"background_ms": background_ms,
		"active_elapsed_ms": maxi(0, elapsed_ms - background_ms),
		"appearance_timeout_ms": int(actor.appearance_timeout_seconds * 1000.0) if valid_actor else 0,
		"entry_timeout_ms": int(actor.entry_timeout_seconds * 1000.0) if valid_actor else 0,
		"profile_status": actor.profile_status if valid_actor else "",
		"requires_scene_ready": actor.entry_requires_scene_ready if valid_actor else false,
		"fallback_allowed": fallback_allowed,
		"confirm_attempts": _confirm_attempts,
		"last_confirm_reject": _last_confirm_reject,
		"activation_sent": _activation_sent,
	}

func _emit_diagnostic(level: SdkLog.Level, event_name: String, now: int) -> void:
	if not SdkLog.is_enabled(level, "character_entry"): return
	SdkLog.event(level, "character_entry", _diagnostic_snapshot(event_name, now))

func _fail(sync: Node, now: int = -1) -> void:
	if now < 0:
		now = Time.get_ticks_msec()
	_set_phase(Phase.FAILED)
	actor._replication.publish()
	_emit_diagnostic(SdkLog.Level.WARN, "entry_timeout", now)
	sync.remove_player(MoveSync.peer_of(actor), "CHARACTER_ENTRY_TIMEOUT", "Character content was not ready before the entry deadline")
