extends Node

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

# Do not add a class_name: when the script is used as an autoload, a class_name with the same name makes the whole script fail to load
# (Parse Error: Class "X" hides an autoload singleton), and the failure cascades —
# the validator does not start and other code that depends on it hits null pointers. This was hit once in practice.

# netfox's RollbackSynchronizer has **not a single push_warning / push_error**.
# It does no diagnostics, so a misconfiguration looks like "connection fine, no errors, just not synchronized" —
# this kind of silent failure is very expensive to track down: connection, clock and ticks are all normal, only the state does not move.
#
# This node makes the silence loud. It does not change any behavior; it only reports an error when configuration and run-time state contradict each other.
#
# Mounted by the MoveSync runtime at start() as /root/MoveSync/Check.
#
# The position is not chosen casually: its own CHECK_C handshake is also an @rpc and also addressed by node path.
# An earlier version was mounted in the game's scene tree, and when the host roots had different names on the two ends **it was killed by the
# very bug it was supposed to detect** and went completely mute (measured: zero warnings). Mounted under /root/MoveSync,
# agreement on both ends is guaranteed by construction, and the integrator needs to register nothing.
#
# Known not to be detectable (do not expect it to catch these):
#   - Gameplay logic errors. It only checks the platform contract, not hollow gameplay.
#   - Non-determinism the content itself introduces in _rollback_tick (random numbers, local time, the Input singleton).
#   - Scenes with a PeerVisibilityFilter: CHECK_C reports false positives there; exclude them with ignore_paths.

## Check interval (seconds). Too frequent floods the log, too sparse finds problems late.
@export var interval := 3.0

## Path allowlist for CHECK_C: these prefixes do not take part in the comparison between the two ends.
@export var ignore_paths: Array[String] = []

## Number of consecutive mismatching rounds before reporting. 1 would be hit by spawn timing. A round that agrees resets the
## count, so a visibility change in flight between report and comparison (AOI,
## move_sync/README.md, "Area of interest") is not counted towards a later, unrelated round.
@export var strikes := 2

var _miss: Dictionary = {}          # path -> number of consecutive missed rounds
var _reported: Dictionary = {}      # already reported, not repeated
var _t := 0.0
var _check_generation := 0

class PendingAuthorityCheck extends RefCounted:
	var synchronizer: WeakRef
	var generation: int

func _enter_tree() -> void:
	_check_generation += 1

func _exit_tree() -> void:
	_check_generation += 1

func _process(delta: float) -> void:
	_t += delta
	if _t < interval:
		return
	_t = 0.0
	# After the transport disconnects the engine has no real peer, the validator has nothing to validate, so short-circuit.
	#
	# Use MoveSync.has_live_peer() instead of has_multiplayer_peer(): on unbind the engine is restored to an
	# OfflineMultiplayerPeer, for which has_multiplayer_peer() is always true, and whose
	# is_server() is always true and get_unique_id() always 1 — the validator would take that fake identity and
	# report a pile of false warnings.
	if not MoveSync.has_live_peer(multiplayer):
		return
	var syncs := _all_syncs()
	_check_authority_staleness(syncs)
	_check_remote_prediction(syncs)
	if not multiplayer.is_server():
		var runtime := get_parent()
		var epoch: int = runtime.current_map_epoch() if runtime != null and runtime.has_method(&"current_map_epoch") else 0
		if epoch > 0:
			_rpc_report_paths.rpc_id(1, epoch, _local_paths(syncs))

func _all_syncs() -> Array:
	return get_tree().root.find_children("*", "RollbackSynchronizer", true, false)

# ── CHECK_A: authority changed but process_settings() was not run again ─────────────────────
#
# netfox computes "which properties are mine" into the _property_config cache in process_authority().
# After entering the tree, changing the authority **must** be followed by another process_settings() call, otherwise the cache is stale —
# the symptom is inputs that should be sent are not sent and states that should be received are not received, with no error at all.
#
# Instead of guessing whether process_settings was called, this reconciles directly:
# "the properties netfox thinks I own" must always equal "the properties I should own under the current authority".
func _check_authority_staleness(syncs: Array, allow_initialization: bool = true) -> void:
	var me := multiplayer.get_unique_id()
	var pending: Array[PendingAuthorityCheck] = []
	for s in syncs:
		if not is_instance_valid(s) or not s.is_inside_tree() or s.is_queued_for_deletion():
			continue
		var queued := false
		for pair in [["input", s.input_properties, s._input_property_config],
					 ["state", s.state_properties, s._state_property_config]]:
			var cfg = pair[2]
			if cfg == null:
				continue
			# Registration queues process_settings() until the frame boundary.
			# A zero cache with dirty properties is not yet an ownership verdict.
			# Recheck once; a permanently missing initialization still reports.
			if allow_initialization and int(cfg.local_peer_id) == 0 and s._properties_dirty:
				if not queued:
					var sample := PendingAuthorityCheck.new()
					sample.synchronizer = weakref(s)
					sample.generation = s._lifecycle_generation
					pending.append(sample)
					queued = true
				continue
			if int(cfg.local_peer_id) != me:
				_say("%s: %s config holds local_peer_id=%d but this peer is %d \u2014 authority "
					% [_p(s), pair[0], int(cfg.local_peer_id), me]
					+ "changed without a follow-up process_settings()")
				continue
			# Compare counts only, not names: the string form of a PropertyEntry is not guaranteed to match the path format we build,
			# so comparing names would give false reports. A count mismatch is enough to locate the problem.
			var actual: int = cfg.get_owned_properties().size()
			var expected := 0
			var owned_paths := []
			for path in pair[1]:
				var n := _resolve(s, String(path))
				if n != null and n.get_multiplayer_authority() == me:
					expected += 1
					owned_paths.append(String(path))
			if actual != expected:
				_say("%s: %s ownership disagrees with live authority (netfox thinks this peer "
					% [_p(s), pair[0]]
					+ "owns %d, authority says %d %s) \u2014 authority was changed after entering "
					% [actual, expected, owned_paths]
					+ "the tree without calling process_settings()")
	if not pending.is_empty():
		get_tree().process_frame.connect(_recheck_authority.bind(pending, _check_generation), CONNECT_ONE_SHOT)

func _recheck_authority(pending: Array[PendingAuthorityCheck], generation: int) -> void:
	if generation != _check_generation or not is_inside_tree() or is_queued_for_deletion() \
			or not MoveSync.has_live_peer(multiplayer):
		return
	var current: Array = []
	for sample: PendingAuthorityCheck in pending:
		var sync: Variant = sample.synchronizer.get_ref()
		if sync != null and sync.is_inside_tree() and not sync.is_queued_for_deletion() \
				and sync._lifecycle_generation == sample.generation:
			current.append(sync)
	_check_authority_staleness(current, false)

# ── CHECK_B: remote entity has prediction off ────────────────────────────────────────
#
# The common wisdom "local prediction + remote interpolation" is wrong under netfox: with remote prediction off,
# a remote entity only advances when the input for that tick arrives, so a jitter stops it for a frame and then it catches up (measured, see actors.gd).
func _check_remote_prediction(syncs: Array) -> void:
	var me := multiplayer.get_unique_id()
	for s in syncs:
		if s.input_properties.is_empty() or s.enable_prediction:
			continue
		var owner_is_me := false
		for path in s.input_properties:
			var n := _resolve(s, String(path))
			if n != null and n.get_multiplayer_authority() == me:
				owner_is_me = true
				break
		if not owner_is_me:
			_say("%s: remote-owned character has enable_prediction=false \u2014 it will "
				% _p(s) + "stutter between input arrivals")

# ── CHECK_C: node paths differ between the two ends ──────────────────────────────────────
#
# Note: this one is **not** detecting a silent failure. Measured (Godot 4.7.2): when paths do not match
# the engine floods `Node not found` — 16005 lines in one comparison.
# What it solves is another problem: those 16005 lines look identical, do not say which peer,
# and do not say whether "the server has an extra" or "the client is missing one".
#
# Here they are compressed into a dozen diagnostics carrying the peer number and direction. **Noise reduction, not detection.**
# What is truly silent is CHECK_A and CHECK_B — for those the engine says nothing (measured: 0 native errors).
#
# The client reports the synchronizer paths of the map it is in, with that map's
# epoch; the server compares them with its own entities in the same map only.
# The server holds every map, and a client sees one (design section 4), so a
# whole-tree comparison would report every other map's entities as missing.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_report_paths(map_epoch: int, paths: Array) -> void:
	if not multiplayer.is_server():
		return
	var who := multiplayer.get_remote_sender_id()
	var runtime := get_parent()
	if runtime == null or not runtime.has_method(&"member_map"):
		return
	var map_name: String = runtime.member_map(who)
	if map_name.is_empty() or runtime.map_epoch(map_name) != map_epoch:
		return
	var host_prefix := "/root/Maps/%s/" % map_name
	# The client holds only the entities it sees (AOI narrows the map's members;
	# with AOI off that is every entity of the map).
	var seen := {}
	if runtime.has_method(&"visible_entities"):
		for peer: int in runtime.visible_entities(who):
			seen[peer] = true
	var mine := {}
	for s in _all_syncs():
		if s.root == null or not seen.has(int(s.root.get_meta(&"_gamewave_move_sync_peer", 0))):
			continue
		var p := String(s.root.get_path())
		if p.begins_with(host_prefix) and p in _local_paths([s]):
			mine[p] = true
	var theirs := {}
	for p in paths:
		theirs[String(p)] = true

	var struck := {}
	for p in mine.keys():
		if not theirs.has(p):
			struck["srv_only|%d|%s" % [who, p]] = true
			_strike("srv_only|%d|%s" % [who, p],
				"peer %d is missing %s \u2014 node paths differ between the two ends, so "
				% [who, p] + "state sync for this node cannot be addressed")
	for p in theirs.keys():
		if not mine.has(p):
			struck["cli_only|%d|%s" % [who, p]] = true
			_strike("cli_only|%d|%s" % [who, p],
				"peer %d has an extra %s \u2014 the server has no such node, so it will "
				% [who, p] + "never receive state for it")
	var own := "|%d|" % who
	for key: String in _miss.keys():
		if own in key and not struck.has(key):
			_miss.erase(key)

func _local_paths(syncs: Array) -> Array:
	var out := []
	for s in syncs:
		if s.root == null:
			continue
		var p := String(s.root.get_path())
		var skip := false
		for ig in ignore_paths:
			if p.begins_with(ig):
				skip = true
				break
		if not skip:
			out.append(p)
	out.sort()
	return out

# ── Utilities ─────────────────────────────────────────────────────────────

func _strike(key: String, msg: String) -> void:
	_miss[key] = int(_miss.get(key, 0)) + 1
	if int(_miss[key]) >= strikes:
		_say(msg)

func _resolve(s: Node, path: String) -> Node:
	var node_part := path.get_slice(":", 0)
	if s.root == null:
		return null
	return s.root if node_part == "" else s.root.get_node_or_null(NodePath(node_part))

func _p(s: Node) -> String:
	return String(s.root.get_path()) if s.root != null else String(s.get_path())

func _say(msg: String) -> void:
	if _reported.has(msg):
		return
	_reported[msg] = true
	SdkLog.error("sync", "[move_sync/check] " + msg)
