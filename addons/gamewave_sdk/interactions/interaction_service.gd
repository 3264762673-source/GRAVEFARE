## SessionServer-owned authority for optional interactions. Games supply targets.
class_name InteractionService
extends InteractionAuthority

const CACHE_SIZE := 64
const OFFER_INTERVAL := 0.15

class Receipt extends RefCounted:
	var offer: InteractionOffer
	var fingerprint: PackedByteArray
	var result: SessionResult

class Binding extends RefCounted:
	var player: GamePlayer
	var character: Node3D
	var generation := 0
	var map := ""
	var epoch := 0
	var token := ""
	var lease := ""
	var ready := false
	var serial := 0
	var busy := false
	var recovery_required := false
	var receipts: Dictionary[int, Receipt] = {}
	var last_offer: Dictionary = {}
	var window := 0
	var count := 0

var _server: SessionServer
var _channel: InteractionChannel
var _bindings: Dictionary[int, Binding] = {}
var _targets: Dictionary[int, InteractionTarget3D] = {}
var _elapsed := 0.0

func setup(server: SessionServer) -> bool:
	_server = server
	_channel = InteractionChannel.ensure(server)
	if _channel == null or is_instance_valid(_channel.service): return false
	_channel.service = self
	return true

func _sync() -> Node:
	return _server._sync if is_instance_valid(_server) else null

func _current(peer: int, binding: Binding) -> bool:
	var sync := _sync()
	return binding != null and is_instance_valid(sync) and sync._started and not sync._frozen_for_close \
		and _server.player_for_peer(peer) == binding.player and _server.character(binding.player) == binding.character \
		and is_instance_valid(binding.character) and not binding.character.is_queued_for_deletion() \
		and sync.entity_generation(binding.character) == binding.generation \
		and _server.map_of(binding.player) == binding.map and sync.map_epoch(binding.map) == binding.epoch

func _bind_subscription(peer: int, token: String, generation: int) -> Binding:
	var sync := _sync()
	if not is_instance_valid(sync): return null
	var player := _server.player_for_peer(peer)
	if player == null: return null
	var character := _server.character(player) as Node3D
	if character == null or sync.entity_generation(character) != generation: return null
	var binding: Binding = _bindings.get(peer)
	if not _current(peer, binding):
		binding = Binding.new()
		binding.player = player
		binding.character = character
		binding.generation = generation
		binding.map = _server.map_of(player)
		binding.epoch = sync.map_epoch(binding.map)
		binding.token = token
		binding.lease = Crypto.new().generate_random_bytes(16).hex_encode()
		if not _current(peer, binding): return null
		_bindings[peer] = binding
	# A client cannot reset the receipt ledger within the same live binding.
	return binding if binding.token == token else null

func _prime(peer: int, token: String, generation: int) -> void:
	var binding := _bind_subscription(peer, token, generation)
	if binding != null:
		_channel.publish(peer, token, {"kind": "hello", "version": InteractionChannel.VERSION, "lease": binding.lease, "generation": generation})

func subscribe(peer: int, token: String, generation: int, ready: bool) -> void:
	var binding := _bind_subscription(peer, token, generation)
	if binding == null: return
	binding.ready = ready
	_channel.publish(peer, token, {"kind": "hello", "version": InteractionChannel.VERSION, "lease": binding.lease})
	# A prompt can beat its entity view to the client. Re-advertise on the bounded
	# heartbeat so a rejected early prompt does not stay missing indefinitely.
	_channel.publish(peer, token, {"kind": "offer", "lease": binding.lease, "offer": binding.last_offer})

func receive(peer: int, token: String, lease: String, serial: int, wire: Dictionary) -> void:
	var binding: Binding = _bindings.get(peer)
	if not _current(peer, binding) or binding.token != token or binding.lease != lease: return
	var offer := InteractionOffer._decode(wire)
	if offer == null or serial < 1 or serial > 1000000000: return
	var fingerprint := var_to_bytes([offer._entity_id, offer._generation, offer._map_epoch, offer._period, String(offer.action)])
	if binding.receipts.has(serial):
		var previous := binding.receipts[serial]
		if previous.fingerprint != fingerprint:
			_reply(peer, binding, serial, SessionResult.failure("INTERACTION_REQUEST_MISMATCH"))
		elif previous.result != null: _reply(peer, binding, serial, previous.result)
		return
	if serial <= binding.serial:
		_reply(peer, binding, serial, SessionResult.failure("INTERACTION_RESULT_EXPIRED"))
		return
	if serial != binding.serial + 1 or binding.busy:
		_reply(peer, binding, serial, SessionResult.failure("INTERACTION_SEQUENCE_INVALID"))
		return
	var receipt := Receipt.new()
	receipt.offer = offer
	receipt.fingerprint = fingerprint
	binding.serial = serial
	binding.busy = true
	binding.receipts[serial] = receipt
	if binding.receipts.size() > CACHE_SIZE: binding.receipts.erase(serial - CACHE_SIZE)
	var now := Time.get_ticks_msec()
	if now - binding.window >= 1000:
		binding.window = now
		binding.count = 0
	binding.count += 1
	if binding.recovery_required:
		_finish(peer, binding, serial, receipt, SessionResult.failure("INTERACTION_RECOVERY_REQUIRED"))
	elif binding.count > 10:
		_finish(peer, binding, serial, receipt, SessionResult.failure("INTERACTION_RATE_LIMITED"))
	else:
		# No business callback runs in an RPC handler or rollback replay.
		_execute.call_deferred(peer, binding, serial, receipt)

func _execute(peer: int, binding: Binding, serial: int, receipt: Receipt) -> void:
	if _bindings.get(peer) != binding or not _current(peer, binding): return
	var offer := receipt.offer
	var target := _target(peer, binding, offer)
	var result: SessionResult
	if not binding.ready or not _sync().can_simulate(peer):
		result = SessionResult.failure("INTERACTION_NOT_READY")
	elif target == null:
		result = SessionResult.failure("INTERACTION_TARGET_STALE")
	elif not _in_range(binding.character, target):
		result = SessionResult.failure("INTERACTION_OUT_OF_RANGE")
	else:
		var current := target._get_offer(binding.player, binding.character)
		if current == null or not current._valid() or current.action != offer.action:
			result = SessionResult.failure("INTERACTION_TARGET_UNAVAILABLE")
		elif not current.enabled:
			result = SessionResult.failure(String(current.reason))
		elif not _current(peer, binding) or _target(peer, binding, offer) != target:
			result = SessionResult.failure("INTERACTION_TARGET_STALE")
		else:
			result = target._interact(binding.player, binding.character, offer.action)
	_finish(peer, binding, serial, receipt, result)

func _finish(peer: int, binding: Binding, serial: int, receipt: Receipt, result: SessionResult) -> void:
	# A malformed callback may already have changed game state. Never claim rejection.
	if result == null or not InteractionOffer._bounded(_result_wire(serial, result, binding.lease)):
		result = SessionResult.failure("INTERACTION_OUTCOME_UNKNOWN")
	if result.code == "INTERACTION_OUTCOME_UNKNOWN": binding.recovery_required = true
	receipt.result = result.copy()
	binding.busy = false
	if _bindings.get(peer) == binding and _current(peer, binding): _reply(peer, binding, serial, receipt.result)

func _result_wire(serial: int, result: SessionResult, lease: String) -> Dictionary:
	return {"kind": "result", "lease": lease, "serial": serial, "ok": result.ok, "code": result.code,
		"retryable": result.retryable, "details": result.details.duplicate(true)}

func _reply(peer: int, binding: Binding, serial: int, result: SessionResult) -> void:
	var wire := _result_wire(serial, result, binding.lease)
	_channel.publish(peer, binding.token, wire)

func _target(peer: int, binding: Binding, offer: InteractionOffer) -> InteractionTarget3D:
	var sync := _sync()
	var body := _server.entity(offer._entity_id)
	if not is_instance_valid(body) or body.is_queued_for_deletion() or _target_map(body, offer._entity_id) != binding.map \
		or sync.entity_generation(body) != offer._generation or offer._map_epoch != binding.epoch \
		or _target_period(peer, body, offer._entity_id) != offer._period: return null
	var target: InteractionTarget3D = _targets.get(offer._entity_id)
	return target if is_instance_valid(target) and not target.is_queued_for_deletion() and target.get_parent() == body \
		and target.enabled and target._configuration_valid() else null

static func _in_range(character: Node3D, target: InteractionTarget3D) -> bool:
	return character.global_position.is_finite() and target.global_position.is_finite() \
		and character.global_position.distance_squared_to(target.global_position) < target.max_distance * target.max_distance

# Typed IDs and connection IDs occupy different namespaces. Resolve the canonical
# binding first; never reinterpret a typed subject ID as a Player connection.
func _target_map(body: Node, id: int) -> String:
	var sync := _sync()
	if sync._typed == null: return sync.member_map(id)
	var binding: Node = SessionServer._dep("res://addons/gamewave_sdk/simulation/entity_sync.gd").call("find_on", body)
	if binding == null: return ""
	var reference: EntityRef = binding.reference
	if reference == null: return ""
	var entity: Variant = sync._typed_entities.get(reference._key())
	return entity.map_name if entity != null and entity.controller == 0 and entity.node == body else ""

func _target_period(peer: int, body: Node, id: int) -> int:
	var sync := _sync()
	if sync._typed == null: return sync.view_period(peer, id)
	var map := _target_map(body, id)
	if map.is_empty() or sync.member_map(peer) != map: return -1
	var relation: RefCounted = sync.map_relation(map)
	return relation.subject_period(peer, SessionServer._dep("res://addons/gamewave_sdk/simulation/entity_sync.gd").call("find_on", body).reference) if relation != null else -1

func _scan_targets() -> void:
	_targets.clear()
	var sync := _sync()
	var records: Array = sync._typed_entities.values() if sync._typed != null else sync.entities()
	for entity: Variant in records:
		if not is_instance_valid(entity.node): continue
		var id: int
		if sync._typed != null:
			if entity.controller != 0: continue
			id = entity.reference.id
		else:
			if entity.peer_id >= 0: continue
			id = entity.peer_id
		for child: Node in entity.node.get_children():
			if not child is InteractionTarget3D: continue
			if _targets.has(id) or not child._configuration_valid():
				_server._fail("INTERACTION_TARGET_CONFIG_INVALID", "Use one valid target directly under each server entity")
				return
			_targets[id] = child

func _visible_targets(peer: int) -> PackedInt32Array:
	var sync := _sync()
	if sync._typed == null: return sync.visible_entities(peer)
	var relation: RefCounted = sync.map_relation(sync.member_map(peer))
	var ids := PackedInt32Array()
	if relation != null:
		for key: String in relation.visible_subject_keys(peer):
			var entity: Variant = sync._typed_entities.get(key)
			if entity != null and entity.controller == 0: ids.append(entity.reference.id)
	return ids

func _offer(peer: int, binding: Binding) -> Dictionary:
	if not binding.ready or not _sync().can_simulate(peer): return {}
	var sync := _sync()
	var chosen: InteractionOffer
	var closest := INF
	var chosen_id := 0
	for id: int in _visible_targets(peer):
		var target: InteractionTarget3D = _targets.get(id)
		if not is_instance_valid(target) or not target.enabled or not _in_range(binding.character, target): continue
		var distance := binding.character.global_position.distance_squared_to(target.global_position)
		if distance > closest or (is_equal_approx(distance, closest) and id >= chosen_id): continue
		var offer := target._get_offer(binding.player, binding.character)
		if offer == null or not offer._valid(): continue
		offer = offer.copy()
		offer._entity_id = id
		offer._generation = sync.entity_generation(target.get_parent())
		offer._map_epoch = binding.epoch
		offer._period = _target_period(peer, target.get_parent(), id)
		chosen = offer
		chosen_id = id
		closest = distance
	return chosen._wire() if chosen != null else {}

func _process(delta: float) -> void:
	for peer: int in _bindings.keys():
		if not _current(peer, _bindings[peer]): _bindings.erase(peer)
	_elapsed += delta
	if _elapsed < OFFER_INTERVAL or not is_instance_valid(_sync()): return
	_elapsed = 0.0
	_scan_targets()
	for peer: int in _bindings.keys():
		var binding := _bindings[peer]
		if not _current(peer, binding): continue
		var offer := _offer(peer, binding)
		if offer == binding.last_offer: continue
		binding.last_offer = offer.duplicate(true)
		_channel.publish(peer, binding.token, {"kind": "offer", "lease": binding.lease, "offer": offer})

func shutdown() -> void:
	set_process(false)
	_bindings.clear()
	_targets.clear()
	if is_instance_valid(_channel) and _channel.service == self: _channel.service = null

func _exit_tree() -> void:
	shutdown()
