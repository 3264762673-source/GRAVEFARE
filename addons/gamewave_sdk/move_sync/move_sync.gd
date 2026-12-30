## Static entry for movement synchronization (netfox client prediction and server
## re-simulation, or authoritative snapshots), called on both client and server;
## games that use [GameSession] and [SessionServer] do not call it directly.
##
## It synchronizes a player's Character: transform state (`_move_state()`, the
## whitelist in `move_sync_runtime.gd`, interpolated) and movement data
## (`_move_data()`, rolled back, never interpolated). Health, ammunition and
## score are changed by other systems and go through game messages; NPCs and bots
## are not players (README, "Synchronized objects").
class_name MoveSync
extends RefCounted

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## The runtime script is loaded with load() rather than preload(); this is deliberate.
##
## move_sync_runtime.gd references Autoload identifiers such as NetworkTime / NetworkRollback directly,
## so it **does not compile** when the netfox plugin is not enabled. If preload were used here, this facade would be
## dragged down with it, and the consumer would get an "Identifier not found" parse error
## instead of a message saying what is missing and how to install it.
##
## The path is derived from the addon's actual location and does not hardcode `res://addons/gamewave_sdk/...`:
## the addon may be placed in any `res://` subdirectory of a project (for example mounted under `vendor/` as a submodule).
## A runtime `load()` does not accept relative paths, so the base directory is taken from the ConfigScript above,
## which can be preloaded safely and sits in the same directory as the runtime script.
const RUNTIME_FILE := "move_sync_runtime.gd"

## The switch. It does not reference netfox and still loads when a dependency is missing; this is what allows it to sit before the dependency check.
const ConfigScript := preload("./move_sync_config.gd")

## Registered by the netfox plugin's EditorPlugin once it is enabled. The module cannot work if any one is missing.
const REQUIRED_AUTOLOADS := [
	"NetworkTime", "NetworkTimeSynchronizer", "NetworkRollback",
	"NetworkEvents", "NetworkPerformance",
]
const NODE_NAME := "MoveSync"

## `start()` must register a runtime that is not yet in the tree synchronously, before it returns. Otherwise the scene tree cannot see it
## before the deferred `add_child`, and `stop()` and a second `start()` in the same frame both misjudge it as not started.
##
## This variable has no Node type: once the object is freed, GDScript raises an error when it assigns the invalid instance to a typed local
## variable, before `is_instance_valid()` can run. The same rule is used here as in mine().
static var _pending_runtime = null
static var _pending_generation := 0
static var _lifecycle_generation := 0
static var _prepared_runtime_script: Script
static var _runtime_warm_requested := false
static var _runtime_warm_thread: Thread
static var _runtime_warm_tree: SceneTree
static var _preview_stop: Semaphore
static var _preview_take: Semaphore
static var _preview_check: Callable
static var _preview_window: _PreviewWindow

# Each reveal attempt pairs one pause with one wake. A blocked attempt
# can finish and retry while the same dependency is still loading.
class _PreviewWindow:
	var pause := Semaphore.new()
	var resume := Semaphore.new()

	func before_claim(stop: Semaphore) -> bool:
		while pause.try_wait(): resume.wait()
		return not stop.try_wait()

# Break the cold dependency closure into independently cancellable loads.
# Keep these relative to the facade. Each is already a runtime dependency.
const _PREVIEW_STEPS := [
	"move_sync_state_codec.gd", "move_sync_aoi_relation.gd", "move_sync_maps.gd",
	"../simulation/simulation_collision.gd", "move_sync_typed_channel.gd",
	"move_sync_transaction.gd", "../simulation/authority_history.gd",
	"move_sync_clock_recovery.gd", "move_sync_prediction.gd", "move_sync_typed.gd",
	"move_sync_snapshot.gd", "move_sync_transfer.gd", "move_sync_history_transmitter.gd",
]

# The root script of the scene, including inherited scenes that do not set it.
static func _scene_root_script(scene: PackedScene) -> Script:
	var state := scene.get_state() if scene != null else null
	while state != null and state.get_node_count() > 0:
		for index: int in state.get_node_property_count(0):
			if state.get_node_property_name(0, index) == &"script":
				return state.get_node_property_value(0, index) as Script
		state = state.get_base_scene_state()
	return null


static func _can_prepare_runtime_resources(host: Node) -> bool:
	if _prepared_runtime_script != null or _runtime_warm_requested or not ConfigScript.is_enabled(): return false
	if not is_instance_valid(host) or not host.is_inside_tree(): return false
	for autoload: String in REQUIRED_AUTOLOADS:
		if host.get_tree().root.get_node_or_null(NodePath(autoload)) == null: return false
	return true


## Speculate only on SDK resources. No Character is instantiated, no peer is
## installed and no runtime is mounted. The result is independent of any match.
static func _prepare_runtime_resources(host: Node, preview_stop: Semaphore = null, check_owner: Callable = Callable()) -> void:
	if not _can_prepare_runtime_resources(host): return
	var config: Script = ConfigScript
	var path := config.resource_path.get_base_dir().path_join(RUNTIME_FILE)
	# Godot 4.7.2's pooled threaded loader can leak nested preload tokens.
	# A synchronous load on one owned thread avoids that engine path.
	if not OS.has_feature("threads"):
		if preview_stop != null: return
		_prepared_runtime_script = load(path) as Script
		return
	var worker := Thread.new()
	var take := Semaphore.new() if preview_stop != null else null
	var window := _PreviewWindow.new() if preview_stop != null else null
	if worker.start(_load_runtime_resources.bind(path, preview_stop, take, window)) != OK: return
	_preview_window = window
	_preview_take = take
	_preview_stop = preview_stop
	_preview_check = check_owner
	_runtime_warm_thread = worker
	_runtime_warm_requested = true
	# The worker belongs to the tree, not the speculative session/host. Join
	# it even if entry fails or is cancelled before any runtime needs the script.
	_runtime_warm_tree = host.get_tree()
	_runtime_warm_tree.process_frame.connect(_poll_runtime_resources)
	_runtime_warm_tree.root.tree_exiting.connect(_exit_runtime_resources)


static func _poll_runtime_resources() -> void:
	if _runtime_warm_thread == null: return
	if not _runtime_warm_thread.is_alive():
		_collect_runtime_resources()
	elif _preview_check.is_valid():
		# Main thread only, once per frame while this speculative read is live.
		_preview_check.call(_preview_stop)


static func _pause_preview_resources(token: Semaphore) -> Semaphore:
	if token != _preview_stop or _preview_window == null: return null
	_preview_window.pause.post()
	return _preview_window.resume


static func _load_runtime_resources(path: String, stop: Semaphore, take: Semaphore, window: _PreviewWindow) -> Script:
	# Only this worker consumes the stop request. Never inspect a Node or
	# publish a partial runtime from the worker. Hold dependencies until the
	# runtime has taken its own references (Godot caches weakly).
	var retained: Array[Script] = []
	if stop != null:
		for file: String in _PREVIEW_STEPS:
			if not window.before_claim(stop): return null
			# The peer now needs the real runtime. Skip the remaining
			# speculative steps and let its loader resolve them normally.
			if take.try_wait(): break
			var script := load(path.get_base_dir().path_join(file).simplify_path()) as Script
			if script == null: return null
			retained.append(script)
		if not window.before_claim(stop): return null
	return load(path) as Script


static func _exit_runtime_resources() -> void:
	if _preview_stop != null: _preview_stop.post()
	_collect_runtime_resources()


static func _collect_runtime_resources() -> void:
	if not _runtime_warm_requested or _runtime_warm_tree == null: return
	_runtime_warm_tree.process_frame.disconnect(_poll_runtime_resources)
	_runtime_warm_tree.root.tree_exiting.disconnect(_exit_runtime_resources)
	_runtime_warm_tree = null
	_preview_check = Callable()
	# Every started thread needs one join, including failed loads. Waiting for
	# an in-flight load is reserved for actual runtime startup or tree shutdown.
	# Keep requested set during join: reentrant collection must
	# neither start another request nor collect this one a second time.
	# A peer request or tree exit can be nested inside the release callback.
	# Its take/stop signal is already posted. Wake before joining.
	if _preview_window != null: _preview_window.resume.post()
	_prepared_runtime_script = _runtime_warm_thread.wait_to_finish() as Script
	_preview_window = null
	_runtime_warm_thread = null
	_preview_stop = null
	_preview_take = null
	_runtime_warm_requested = false


static func _runtime_script() -> Script:
	if _prepared_runtime_script != null: return _prepared_runtime_script
	var config: Script = ConfigScript
	var path := config.resource_path.get_base_dir().path_join(RUNTIME_FILE)
	if _preview_take != null: _preview_take.post()
	_collect_runtime_resources()
	return _prepared_runtime_script if _prepared_runtime_script != null else load(path) as Script


## Direct API, only for a game that drives MoveSync without `GameSession`: subscribe to
## `peer_installed` before the connection starts and call `start()` from the handler.
## A non-null return means startup was accepted, not that gameplay is ready; connect
## `character_added` at once and check `is_instance_valid()` before later use, or call
## `instance()` again. `stop()` cancels a pending start.
##
## Starts synchronization. **The server and the client make the same call**, after the transport has **installed its peer**.
## Prefer listening to `transport.peer_installed`; the handshake need not be complete (waiting for `transport_connected`
## is already too late on WebRTC: when the server resends existing entities, the client does not yet have a spawner).
##
## Returns the runtime node (signals are on it); returns null when the switch is off or startup fails.
##
## `session_options` is handed to the runtime together with this start and is consumed when it actually starts (the facade
## only queues mounting and start for the next frame). This way the per-session `monitoring`
## decision of `GameSession` is neither lost when the facade returns nor left over for the next session.
## The `entity_scenes` key (Dictionary of entity kind to PackedScene for server entities) is validated synchronously: an invalid set makes this call return null.
##
## The Character defines [code]_move_state()[/code], [code]_move_input()[/code] and
## [code]_move_tick(delta, input)[/code] in its root script; the callbacks are the same in
## both modes and [code]_move_tick[/code] must be deterministic because it can be
## replayed. Node2D supports Vector2 [code]position[/code], [code]scale[/code],
## [code]velocity[/code], float [code]rotation[/code] and Transform2D; Node3D supports
## Vector3 [code]position[/code], [code]scale[/code], [code]velocity[/code],
## [code]rotation[/code], Quaternion, Basis and Transform3D. Continuous fields
## interpolate; a type change snaps that field; NaN/Inf and unusable quaternions are
## removed; singular, reflected or sheared transforms snap. A body that turns past half
## a circle declares [code]quaternion[/code] rather than [code]rotation[/code].
## [code]_move_data()[/code] fields need a static type (bool, int, float, Vector2,
## Vector3 or Vector4, finite), at most 16 fields, no transform property;
## [code]generation[/code] and [code]period[/code] are reserved. Data replicates in whole
## ticks and is never interpolated. Client and server run the same build; a mismatch
## in state, data, input or constraints yields an inert node and an error naming the
## first differing entry.
##
## Modes: rollback (default; netfox prediction and replay on both ends) and snapshot
## (authoritative server simulation, RTT-adaptive interpolation, no client simulation).
## Keys: [code]platform_sdk/move_sync/enabled[/code] / [code]--move-sync=on[/code] and
## [code]platform_sdk/move_sync/mode[/code] / [code]--move-sync-mode=rollback|snapshot[/code].
## Off by default in the SDK; the templates enable it with rollback. Games that use
## GameSession and SessionServer do not call [method start]. Use
## [method has_live_peer] (not [code]has_multiplayer_peer()[/code]) to test for a real peer.
##
## Used the same way as `NetImpairment`: a static entry that takes no Autoload and needs no registration.
##
## [codeblock]
## var sync := MoveSync.start(self, preload("res://player.tscn"))
## sync.character_added.connect(_on_character_added)
## ...
## MoveSync.set_input({"move": stick})
## [/codeblock]
##
## Off by default. Turn it on with `platform_sdk/move_sync/enabled`, the command line `--move-sync=on`
## or `MoveSyncConfig.override(true)`; see `move_sync_config.gd`.
##
## The runtime node is always mounted at `/root/MoveSync`: netfox state synchronization and this module's @rpc
## are both addressed by node path, and a mismatch between the two ends silently breaks them, so the SDK hardcodes
## this name and gives callers no choice.
static func start(host: Node, character: PackedScene, session_options: Dictionary = {}) -> Node:
	if host == null or not is_instance_valid(host) or not host.is_inside_tree():
		SdkLog.error("sync", "[move_sync] start(): host must be a node inside the scene tree")
		return null
	# The switch must be checked **before** the dependency check. Otherwise an existing project that has not enabled netfox
	# would get a "netfox autoloads are not registered" error even when move_sync is off and it merely calls start()
	# unconditionally, which breaks the contract of
	# "off by default, no effect on existing projects when off".
	#
	# ConfigScript references no netfox identifier, so it can be preloaded
	# and is not affected by a missing netfox.
	if not ConfigScript.is_enabled():
		return null
	if not _check_dependencies(host):
		return null

	var observer: Callable = session_options.get("_preparation_observer", Callable())
	var startup_observer: Callable = session_options.get("_startup_observer", Callable())
	session_options = session_options.duplicate(true)
	session_options.erase("_preparation_observer")
	session_options.erase("_startup_observer")
	var script: Script = _runtime_script()
	if observer.is_valid(): observer.call("runtime_script_ready")
	if script == null:
		SdkLog.error("sync", "[move_sync] failed to load runtime script")
		return null
	# Validate the entity scenes synchronously, so that invalid input still returns null immediately
	# instead of surfacing in the log only after the deferred start.
	var prepared = script._prepare_start(character, session_options.get("entity_scenes", {}))
	if prepared == null:
		return null
	if observer.is_valid(): observer.call("character_validation_ready")

	if not _peer_ready(host):
		return null

	if host.multiplayer.is_server() and not script._valid_main_view(character, session_options, prepared):
		SdkLog.warn("sync", "[move_sync] main AOI requires valid distances and a spatial Character")
		return null

	var pending = _current_pending_runtime()
	if pending != null:
		# Repeating start in the same frame is idempotent: the character scene chosen by the first call and its startup continue to apply.
		if startup_observer.is_valid():
			pending._add_startup_observer(startup_observer)
			startup_observer.call("runtime_reused", {"reason": "coalesced"})
		return pending

	var runtime := _find(host)
	if runtime != null:
		if runtime.is_queued_for_deletion():
			# `queue_free()` only removes the node from the tree at the end of the frame. A stop/start in the same frame must not reuse this doomed instance;
			# the new runtime's bootstrap waits for the old node's tree_exited before taking the fixed RPC path.
			runtime = null
		elif runtime.has_method(&"_facade_is_started"):
			if bool(runtime.call(&"_facade_is_started")):
				if startup_observer.is_valid(): startup_observer.call("completed", {"reason": "already_started"})
				return runtime
			# A self-stop caused by transport disconnect keeps the runtime node, but its old child nodes may still be in
			# queue_free. Restarting in place would produce wrong paths such as Characters2 / Spawner2.
			runtime.queue_free()
			runtime = null
		else:
			# Compatibility with a runtime that existed before the upgrade: the old script has no facade state query method.
			_hand_over_session_options(runtime, session_options)
			var err: int = runtime.start(character)
			if startup_observer.is_valid(): startup_observer.call("completed", {"reason": "ok" if err == OK or err == ERR_ALREADY_IN_USE else "failed", "engine_error": err})
			return runtime if err == OK or err == ERR_ALREADY_IN_USE else null

	runtime = script.new()
	runtime._add_startup_observer(startup_observer)
	if observer.is_valid(): observer.call("runtime_created")
	runtime.name = NODE_NAME
	runtime.session_options = session_options.duplicate(true)
	_lifecycle_generation += 1
	_pending_generation = _lifecycle_generation
	_pending_runtime = runtime
	# Mounting and starting are both deferred by one frame, but they must be chained by **one** cancelable bootstrap.
	#
	# Calling add_child directly fails when called from _ready():
	# the root is busy building the tree, and the engine reports "Parent node is busy setting up children". After the failure
	# the runtime is a detached node whose multiplayer is null, and every later step reports errors.
	# And _ready() is exactly the most natural place for a caller to call this.
	#
	# The return value can be used to connect signals before the node enters the tree, so the deferral does not change how callers write code. The bootstrap
	# checks the generation again after add_child; even if stop() is called from a child_entered_tree callback,
	# it will not go on to start a node that is already queued for deletion.
	runtime.call_deferred(
		&"_facade_deferred_start", host.get_tree().root, character, _pending_generation, prepared)
	return runtime


## Stops synchronization on this end: revokes a start that is still pending, stops the runtime and frees it. Safe to call when nothing is running.
static func stop() -> void:
	# First invalidate every bootstrap that is already queued, then release the object. The deferred call may still run,
	# but the generation check makes it exit before add_child/start.
	_lifecycle_generation += 1
	var pending = _pending_runtime
	_pending_runtime = null
	_pending_generation = 0
	if pending != null and is_instance_valid(pending):
		pending._complete_startup("cancelled")
		pending.stop()
		if not pending.is_queued_for_deletion():
			pending.queue_free()

	var runtime := _tree_runtime()
	if runtime == null or runtime == pending:
		return
	runtime.stop()
	if not runtime.is_queued_for_deletion():
		runtime.queue_free()


## Hands this start's session options to the runtime. A runtime from before the upgrade has no such member,
## so it keeps only its original behavior (the old node never created SessionMetrics either).
static func _hand_over_session_options(runtime: Node, session_options: Dictionary) -> void:
	if runtime != null and is_instance_valid(runtime) and "session_options" in runtime:
		runtime.session_options = session_options.duplicate(true)


## The current owned runtime. Available after `start()` returns even while the deferred tree mount is still pending; null if never
## started or when stop has revoked ownership. The signals character_added / character_removed
## are on the runtime.
static func instance() -> Node:
	var pending = _current_pending_runtime()
	if pending != null:
		return pending
	return _tree_runtime()


## The runtime's deferred bootstrap uses these two methods to complete the ownership handover. They are an internal
## protocol, not caller API; they sit on the facade so that stop() can synchronously revoke an object that is not in the tree.
static func _is_pending_runtime(runtime: Node, generation: int) -> bool:
	var pending = _current_pending_runtime()
	return pending == runtime \
		and generation == _pending_generation \
		and generation == _lifecycle_generation


static func _complete_pending_runtime(runtime: Node, generation: int, error: Error, failure_stage := "runtime_mount_failed") -> void:
	# A failed start may already have queued this exact runtime for deletion.
	# Match ownership directly so its real error wins over cancellation cleanup.
	if _pending_runtime != runtime or generation != _pending_generation or generation != _lifecycle_generation:
		return
	_pending_runtime = null
	_pending_generation = 0
	if is_instance_valid(runtime):
		runtime._complete_startup("ok" if error == OK or error == ERR_ALREADY_IN_USE else "failed", error, failure_stage)
	if error != OK and error != ERR_ALREADY_IN_USE \
			and is_instance_valid(runtime) and not runtime.is_queued_for_deletion():
		runtime.queue_free()


static func _current_pending_runtime():
	var runtime = _pending_runtime
	if runtime == null:
		return null
	if not is_instance_valid(runtime) or runtime.is_queued_for_deletion():
		_pending_runtime = null
		_pending_generation = 0
		if is_instance_valid(runtime): runtime._complete_startup("cancelled")
		return null
	return runtime


static func _tree_runtime() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var runtime := (loop as SceneTree).root.get_node_or_null(NodePath(NODE_NAME))
		if runtime != null and is_instance_valid(runtime) and not runtime.is_queued_for_deletion():
			return runtime
	return null


## Supply the local player's input; keys must be declared in the character's
## `_move_input()`. The SDK keeps the last value set and samples it once per
## network tick (30 Hz by default) when NetworkTime starts a tick loop, before
## the game's nodes process that frame, so a key held for one frame can be lost.
## One-shot movement actions use an increasing counter and a cursor in
## `_move_data()` (README, "Movement data and one-shot inputs"). Calls before
## start() are ignored. An undeclared key is skipped and logs
## `set_input() got undeclared field`. Types are bool, int, float, Vector2, Vector3
## or Vector4 with the declared type and finite float components; snapshot mode
## rejects a packet with a missing, extra or invalid field as a whole. While gameplay
## input is blocked (settings panel, chat) send a neutral input: counters keep their
## value and never decrease. The SDK resets pending input to its declared defaults
## when the local Character generation changes, so start a counter from the new
## Character's cursor in `character_added`. Optional `_move_input_constraints()` adds
## scalar `min`/`max` or vector `max_length` per field (1.001 absorbs float error on a
## normalized stick). Game code under GameSession calls `session.set_input()`.
static func set_input(values: Dictionary) -> void:
	var runtime := instance()
	if runtime != null:
		runtime.set_input(values)


## Server: write declared movement data (`_move_data()`) of `peer_id`'s live
## Character inside the simulation (see "When a server data write takes effect"
## in move_sync/README.md). Game code under SessionServer uses `server.set_movement_data()`.
## Call it outside the rollback loop (for example from an `after_tick_loop`
## handler). Returns ERR_UNAVAILABLE on a client, inside
## the rollback loop or without a live Character (for example during a transfer), and
## ERR_INVALID_PARAMETER for an undeclared field or a value of the wrong type
## (`100.0`, not `100`, for a float). Rollback overwrites writes made outside
## `_move_tick` and this call. For a server teleport declare `teleport_to`,
## `teleport_serial` and `teleport_seen` in `_move_data()`; the server writes the target
## and an increased serial, and `_move_tick` applies it once when the serial exceeds
## the cursor and advances the cursor. Never set plain fields such as `position` from
## outside the simulation. Every end interpolates `_move_state()`, so the displayed
## body slides across the jump for about one tick; a same-map `transfer()` shows no
## slide but respawns the Character with a new generation.
static func set_data(peer_id: int, values: Dictionary) -> Error:
	var runtime := instance()
	return runtime.set_data(peer_id, values) if runtime != null else ERR_UNAVAILABLE


## The local player's character; null when not yet spawned. Use it (or compare the
## `peer_id` of [signal character_added] with `multiplayer.get_unique_id()`) to tell
## the local Character from remote ones.
static func mine() -> Node:
	var runtime := instance()
	if runtime == null:
		return null
	# A local variable here **must not** carry a Node type annotation: assigning a freed instance to a typed
	# variable makes the engine report "Trying to assign invalid previously freed
	# instance" at the assignment itself, before is_instance_valid() can decide.
	var node = runtime.mine
	return node if is_instance_valid(node) else null


## The character of [param peer_id], or null if there is none (not spawned yet, already removed or freed).
static func of(peer_id: int) -> Node:
	var runtime := instance()
	return runtime.of(peer_id) if runtime != null else null

## The connection address of an SDK-spawned character, or 0 when absent/invalid.
## Entity node names also contain a generation and are not player identifiers.
## Persistent participant identity belongs to MatchInfo, not this peer address.
static func peer_of(character: Node) -> int:
	if not is_instance_valid(character): return 0
	var peer: Variant = character.get_meta(&"_gamewave_move_sync_peer", 0)
	var generation: Variant = character.get_meta(&"_gamewave_move_sync_generation", 0)
	return peer if peer is int and peer > 0 and generation is int and generation > 0 else 0


## All live characters as a new Dictionary of peer id to character [Node], across every map.
## Server entities are not included. Peer 1 appears only on a server running without the
## Platform autoload. A Character's position equals its global position; filter by map before
## comparing positions (session/README.md, "Server rules over live Characters").
static func all() -> Dictionary:
	var runtime := instance()
	return runtime.all() if runtime != null else {}


## Whether this `MultiplayerAPI` has a **real** peer.
##
## The test has a single criterion: it is not null and not an `OfflineMultiplayerPeer`.
## Anywhere in the module that asks "is the transport still there" goes through here; **do not each write
## `has_multiplayer_peer()`**, because that test is always true for the offline placeholder.
##
## This has bitten before: when the transport unbinds, the engine is restored to an `OfflineMultiplayerPeer` (not null),
## so the runtime's `not has_multiplayer_peer()` self-stop guard could never hold,
## and after a disconnect the runtime kept believing it was running, `is_server()` could flip to true and
## `get_unique_id()` became 1, an error state that raises no error.
static func has_live_peer(api: MultiplayerAPI) -> bool:
	if api == null:
		return false
	var peer := api.multiplayer_peer
	# Weak-network injection (NetImpairment.attach) wraps the engine's peer. The wrapper is not itself an
	# OfflineMultiplayerPeer, and unless it is unwrapped this test is **always true** during weak-network tests,
	# so the self-stop guard is again ineffective, and only when the weak-network layer is attached.
	#
	# NetImpairmentPeer is not referenced: move_sync must not depend on the net_impairment module.
	# Testing for the built-in MultiplayerPeerExtension limits the scope to wrappers written in GDScript.
	# (The transport layer has the same unwrapping logic, `_unwrap_peer()`; both are only three lines,
	#  and sharing across modules would introduce a dependency, so this small duplication is accepted.)
	if peer is MultiplayerPeerExtension and peer.has_method("unwrap"):
		var inner = peer.unwrap()
		if inner is MultiplayerPeer:
			peer = inner
	return peer != null and not peer is OfflineMultiplayerPeer


## Whether the switch is on. Callers need it while wiring to decide `attach_to_engine`, so it is public;
## otherwise every caller would have to preload the internal file `move_sync_config.gd`,
## which would turn an internal path into a public contract.
static func is_enabled() -> bool:
	return ConfigScript.is_enabled()


## A **real** peer must already exist (the transport has taken over), but it **need not be connected yet**.
##
## `multiplayer.has_multiplayer_peer()` alone is not enough: Godot attaches an OfflineMultiplayerPeer by default and
## that test is always true. Calling start() before the transport takes over
## would not fail; it would "succeed" with the offline peer and spawn a character for id 1,
## a silent error state that is harder to trace than a leftover empty shell.
##
## But it also **must not** require CONNECTION_CONNECTED. The client's MultiplayerSpawner has to be in place **before**
## the ENet handshake completes: the server resends existing entities at the moment a peer joins,
## and if the client has not yet built /root/MoveSync/Spawner by then, the resend is lost,
## shown as the client printing `Node not found: "MoveSync/Spawner"` and having no entity at all.
static func _peer_ready(host: Node) -> bool:
	if has_live_peer(host.multiplayer):
		return true
	SdkLog.error("sync", "[move_sync] start() called but this MultiplayerAPI has no real peer "
		+ "(it still holds Godot's default OfflineMultiplayerPeer). Two causes, in "
		+ "order of likelihood: (1) connect_transport() was not given "
		+ "\"attach_to_engine\": true, so the transport keeps the peer to itself and "
		+ "never hands it to SceneMultiplayer — move_sync needs it there; "
		+ "(2) start() ran before the transport installed a peer. "
		+ "Call it from the transport's peer_installed signal.")
	return false


## Gives a clear error when a dependency is missing, instead of making the caller read a parse failure.
static func _check_dependencies(host: Node) -> bool:
	var root := host.get_tree().root
	var missing: Array[String] = []
	for autoload_name: String in REQUIRED_AUTOLOADS:
		if root.get_node_or_null(NodePath(autoload_name)) == null:
			missing.append(autoload_name)
	if missing.is_empty():
		return true
	SdkLog.error("sync", "[move_sync] netfox autoloads are not registered: %s. " % [missing]
		+ "move_sync requires the netfox addon. Enable the \"netfox\" plugin in "
		+ "Project > Project Settings > Plugins; its EditorPlugin registers these "
		+ "autoloads for you. move_sync will not start until then.")
	return false


static func _find(host: Node) -> Node:
	return host.get_tree().root.get_node_or_null(NodePath(NODE_NAME))


## Runtime-local server entity IDs are distinct from positive player peer IDs.
static func is_server_entity(id: int) -> bool:
	return id < 0
