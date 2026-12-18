## Optional session-owned interaction entry. Inputs and presentation belong to games.
class_name InteractionClient
extends Node

signal offer_changed(offer: InteractionOffer)

## Detached view, or null. Sending it never bypasses server validation.
var current_offer: InteractionOffer:
	get: return _offer.copy() if _offer != null else null

var _session: GameSession
var _channel: InteractionChannel
var _offer: InteractionOffer
var _token := ""
var _lease := ""
var _admission_token := ""
var _admission_lease := ""
var _admission_generation := 0
var _generation := 0
var _serial := 0
var _operation: SessionOperation
var _sent: InteractionOffer
var _started := 0
var _next_retry := 0
var _hello_started := 0
var _next_hello := 0
var _recovery_required := false
var _negotiating := false
var _transferring := false
var _unavailable := false

func setup(session: GameSession) -> bool:
	_session = session
	_channel = InteractionChannel.ensure(session)
	if _channel == null or is_instance_valid(_channel.client): return false
	_channel.client = self
	var protocol := get_node_or_null("/root/Platform/RuntimeProtocol")
	if protocol != null and protocol.has_signal("admission_preparing"):
		protocol.connect("admission_preparing", _prepare_admission)
	return true

func _prepare_admission(_peer: MultiplayerPeer, options: Dictionary) -> void:
	if not is_instance_valid(_session) or _session.is_terminal(): return
	deactivate()
	_admission_token = Crypto.new().generate_random_bytes(16).hex_encode()
	options["interactions"] = _admission_token

## True while awaiting confirmation, including after local cancellation or UNKNOWN.
func is_busy() -> bool:
	return _operation != null or _recovery_required

## Send this exact offered target. The operation may reject synchronously.
## Cancellation stops waiting, not the server effect. Success is not a save receipt.
func request(offer: InteractionOffer) -> SessionOperation:
	var operation := SessionOperation.create("interact")
	if is_busy():
		operation.reject("INTERACTION_RECOVERY_REQUIRED" if _recovery_required else "INTERACTION_BUSY")
		return operation
	if _unavailable:
		operation.reject("INTERACTION_PROTOCOL_MISMATCH")
		return operation
	if not _session.is_ready() or not _presentation_ready() or _lease.is_empty():
		operation.reject("INTERACTION_NOT_READY")
		return operation
	if offer == null or not offer._valid() or not offer.enabled or offer._token != _token or offer._lease != _lease or not _live_offer(offer):
		operation.reject("INTERACTION_TARGET_STALE")
		return operation
	_serial += 1
	_operation = operation
	_operation.accepted = true
	_sent = offer.copy()
	_started = Time.get_ticks_msec()
	_next_retry = _started + 1000
	_channel.send(_token, _lease, _serial, _sent._wire())
	return operation

func prepare() -> void:
	if _negotiating or _unavailable or _transferring or not is_instance_valid(_session._sync) or not is_instance_valid(_session._sync.mine): return
	_generation = _session._sync.entity_generation(_session._sync.mine)
	if _generation <= 0: return
	_token = _admission_token if not _admission_token.is_empty() else Crypto.new().generate_random_bytes(16).hex_encode()
	if _admission_generation == _generation: _lease = _admission_lease
	_admission_token = ""
	_admission_lease = ""
	_admission_generation = 0
	_negotiating = true
	_hello_started = Time.get_ticks_msec()
	_next_hello = 0

func protocol_ready() -> bool:
	return not _lease.is_empty()

func _presentation_ready() -> bool:
	var sync: Node = _session._sync
	if not is_instance_valid(sync) or not is_instance_valid(sync.mine): return false
	var character: Node = sync.mine
	if sync.entity_generation(character) != _generation: return false
	var lifecycle := (character as Player3D)
	if lifecycle != null:
		# This gate only authorizes interactions, not movement or incoming damage.
		# A loading placeholder is not a loaded appearance. A real fallback is.
		var appearance: Character = lifecycle._appearance
		return lifecycle.profile_status in ["ready", "unavailable"] and is_instance_valid(appearance) \
			and is_instance_valid(appearance._view) and not appearance._view is CharacterLoadingView
	return true

func _live_offer(offer: InteractionOffer) -> bool:
	var sync: Node = _session._sync
	if not is_instance_valid(sync) or sync.current_map_epoch() != offer._map_epoch: return false
	if sync._typed == null: return sync.live_view(offer._entity_id, offer._generation, offer._period)
	var body: Node = sync.entity_node(offer._entity_id)
	var binding := EntitySync.find_on(body) if is_instance_valid(body) else null
	if binding == null: return false
	var reference := binding.reference
	return reference != null and reference.generation == offer._generation \
		and sync._typed.live_view(reference, offer._period)

func accept(token: String, value: Dictionary) -> void:
	if not InteractionOffer._bounded(value): return
	if not _negotiating:
		if _admission_token.is_empty() or token != _admission_token or not _valid_hello(value): return
		var generation: Variant = value.get("generation")
		if generation is int and generation > 0:
			_admission_generation = generation
			_admission_lease = value.lease
		return
	if token != _token: return
	if value.get("kind") == "unsupported":
		_protocol_failed()
		return
	if value.get("kind") == "hello":
		if not _valid_hello(value):
			_protocol_failed()
			return
		if value.has("generation") and value.generation != _generation: return
		if not _lease.is_empty() and _lease != value.lease:
			_protocol_failed()
			return
		_lease = value.lease
		return
	if _lease.is_empty() or value.get("lease") != _lease: return
	if value.get("kind") == "offer":
		if not value.get("offer") is Dictionary: return
		var offer := InteractionOffer._decode(value.offer) if not value.offer.is_empty() else null
		if offer != null:
			offer._token = _token
			offer._lease = _lease
			if not _live_offer(offer): offer = null
		_set_offer(offer)
	elif value.get("kind") == "result" and _operation != null and value.get("serial") is int and value.serial == _serial:
		if not value.get("ok") is bool or not value.get("code") is String or not value.get("retryable") is bool or not value.get("details") is Dictionary: return
		var result := SessionResult.success(value.details) if value.ok else SessionResult.failure(value.code, "", value.retryable, value.details)
		var operation := _operation
		_operation = null
		_sent = null
		_recovery_required = result.code in ["INTERACTION_OUTCOME_UNKNOWN", "INTERACTION_RECOVERY_REQUIRED", "INTERACTION_RESULT_EXPIRED", "INTERACTION_REQUEST_MISMATCH", "INTERACTION_SEQUENCE_INVALID"]
		operation.complete(result)

static func _valid_hello(value: Dictionary) -> bool:
	return value.get("kind") == "hello" and value.get("version") == InteractionChannel.VERSION \
		and value.get("lease") is String and not value.lease.is_empty() and value.lease.length() <= 128

func _set_offer(offer: InteractionOffer) -> void:
	_offer = offer.copy() if offer != null else null
	offer_changed.emit(current_offer)

func _process(_delta: float) -> void:
	if not is_instance_valid(_session) or _session.is_terminal():
		deactivate()
		return
	if not _negotiating:
		if _session.is_ready() and not _transferring: prepare()
		return
	var sync: Node = _session._sync
	if not is_instance_valid(sync) or not is_instance_valid(sync.mine) or sync.entity_generation(sync.mine) != _generation:
		deactivate()
		return
	var now := Time.get_ticks_msec()
	if now >= _next_hello:
		_next_hello = now + 500
		_channel.hello(_token, _generation, _session.is_ready() and _presentation_ready())
	if _lease.is_empty() and now - _hello_started >= 10000:
		_protocol_failed()
		return
	if _offer != null and (not _session.is_ready() or not _presentation_ready() or not _live_offer(_offer)): _set_offer(null)
	if _operation == null: return
	if now - _started >= 5000 and not _operation.is_done():
		_operation.complete(SessionResult.failure("INTERACTION_OUTCOME_UNKNOWN"))
	if now - _started >= 15000:
		_recovery_required = true
		_operation = null
		_sent = null
	elif now >= _next_retry:
		_next_retry = now + 1000
		_channel.send(_token, _lease, _serial, _sent._wire())

func deactivate(preserve_pending_admission := false) -> void:
	_negotiating = false
	_token = ""
	_lease = ""
	if not preserve_pending_admission:
		_admission_token = ""
		_admission_lease = ""
		_admission_generation = 0
	_unavailable = false
	_generation = 0
	_serial = 0
	_recovery_required = false
	var operation := _operation
	_operation = null
	_sent = null
	if operation != null: operation.cancel()
	if _offer != null: _set_offer(null)

func _protocol_failed() -> void:
	deactivate()
	_unavailable = true

func _exit_tree() -> void:
	_retire()

func _retire() -> void:
	# Logical session closure precedes deferred node deletion and public callbacks.
	set_process(false)
	if is_instance_valid(_channel) and _channel.client == self: _channel.client = null
	deactivate()

func _begin_transfer() -> void:
	# The first scene can start loading between admission and the first entity.
	# Only that unconsumed handshake carries across scene installation.
	deactivate(true)
	_transferring = true

func _end_transfer() -> void:
	_transferring = false
	# GameSession prepares after managed arrival, or _process after a local transfer.
	# Starting the negotiation timer before admission creates a circular wait.
