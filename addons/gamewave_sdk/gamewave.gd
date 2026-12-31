## Entry point for optional GameWave capabilities provided by the current game host.
class_name GameWave
extends RefCounted

## Game-owned state for first playable frame and effective playtime measurement.
## No value changes input or simulation.
enum PlayState {
	## The game is running normally. SDK loading and connection checks still apply.
	PLAYING,
	## Entry, loading, retry or a lobby is blocking gameplay.
	WAITING,
	## The game has paused simulation outside SceneTree pause.
	PAUSED,
	## An overlay blocks gameplay input while the game continues running.
	INPUT_BLOCKED,
}

## Set [code]GameWave.PlayState.WAITING[/code] before the first client draw, including
## single-player startup. Calls made in [code]_enter_tree()[/code] before Platform
## initializes are retained until its observer starts; repeating the call in
## [code]_ready()[/code] remains safe for compatibility with older SDK versions.
## Keep it through entry failures and retries. Set
## [code]GameWave.PlayState.PLAYING[/code] when gameplay is visible and accepts input.
## Report later game-owned pauses and blocking overlays when they change.
static func set_play_state(state: PlayState) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var runtime := tree.root.get_node_or_null("Platform") if tree != null and tree.root != null else null
	if is_instance_valid(runtime) and runtime.has_method("_set_client_play_state"):
		runtime.call("_set_client_play_state", state)

## Queues a best-effort client observation on a supported hosted launch.
## Single-player and multiplayer clients use the same call. No player ID,
## session or credentials are game inputs. Success means local admission only.
## Use up to 16 flat properties. Options are category, result, reason_code and
## value. Do not retry failures or use client observations as purchase receipts.
static func record_biz_event(event_name: String, props: Dictionary = {}, options: Dictionary = {}) -> SdkResult:
	var tree := Engine.get_main_loop() as SceneTree
	var runtime := tree.root.get_node_or_null("Platform") if tree != null and tree.root != null else null
	var observer: Node = runtime.get("_playtime") if is_instance_valid(runtime) else null
	if not is_instance_valid(observer) or not observer.is_inside_tree() or not observer.has_method("_record_biz_event"):
		return SdkResult.new(409, SdkError.new("BIZ_EVENT_SESSION_UNAVAILABLE", "An active client launch is required"))
	return observer.call("_record_biz_event", event_name, props, options)

## Call once in the client main scene after safe local setup. Return from
## [code]_ready()[/code] when this returns true. The SDK keeps the scene's
## inherited processing disabled until the host reveals that same instance.
## Pass a zero-argument scene method returning true if it started the game
## or began asynchronous entry. Report PLAYING only when input is usable.
## If entry can be withdrawn before creating a session, pass a zero-argument
## signal on the scene and emit it when the pending start is cancelled.
## For speculative MoveSync loading, optionally supply a synchronous scene
## method that holds reveal-time scripts and returns true when ready. Called
## at most once while frozen, after the ready receipt. Never join from it.
## Ordinary launches return false and never call either method.
static func prepare_preview(scene: Node, on_reveal: Callable, entry_cancelled: Signal = Signal(),
		prepare_reveal: Callable = Callable()) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var gate := tree.root.get_node_or_null(^"Platform/PreviewGate") if tree != null else null
	if gate == null: return false
	if not prepare_reveal.is_valid() or prepare_reveal.get_object() != scene:
		return gate.prepare(scene, on_reveal, Callable(), entry_cancelled)
	var warm := MoveSync._prepare_runtime_resources.bind(Callable(gate, "_check_warm_host"))
	return gate.prepare(scene, on_reveal, warm, entry_cancelled, MoveSync._pause_preview_resources,
		_prepare_preview_ui.bind(prepare_reveal))

static func _prepare_preview_ui(scene: Node, prepare_reveal: Callable) -> bool:
	if not MoveSync._can_prepare_runtime_resources(scene) or not prepare_reveal.is_valid(): return false
	const PlayerInputRuntime := preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
	if PlayerInputRuntime._needs_editor_provider(): return false
	# The chat panel resolves its first SDK text when the HUD enters the tree.
	SdkText._prepare_catalog()
	return prepare_reveal.call() == true

# Session startup can precede even the Platform autoload. Only an absent
# argument is ordinary startup. Invalid or duplicate arguments fail closed.
static func _preview_ids() -> PackedStringArray:
	var binding := ""
	for arg in OS.get_cmdline_user_args():
		if arg != "--gw-preview" and not arg.begins_with("--gw-preview="): continue
		if not binding.is_empty(): return PackedStringArray([""])
		binding = arg
	return PackedStringArray() if binding.is_empty() else binding.trim_prefix("--gw-preview=").split("/")

# Only the active autoload owns the default sink. Leave a manually owned
# observer intact and keep transport dependencies off other launch paths.
static func _start_client_monitoring(runtime: Node) -> Node:
	if not runtime.is_inside_tree() or runtime.get_node_or_null(^"/root/Platform") != runtime: return null
	var metrics := load("res://addons/gamewave_sdk/monitoring/session_metrics.gd")
	if metrics.instance() != null: return null
	return metrics.ensure(runtime, {"_client_only": true})


static var _bridge: GameWaveHostBridge
static var _plus_owner: WeakRef
static var _plus_generation := -1

## Request ordinary window-close departure and return to the native Host (or close
## the standalone process). Existing game close handlers still run; platform shutdown
## joins gameplay departure and bounded saving. This cannot replace a loaded package.
## Embedded Web games use the Host's exit controls; standalone Web can refresh instead.
static func request_exit() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null: return
	var runtime := tree.root.get_node_or_null("Platform")
	tree.root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	if not is_instance_valid(runtime) and tree.auto_accept_quit:
		tree.quit()

## Returns the current game's bridge once its local and host capabilities are known.
## The result remains available with reduced capabilities on older or unmanaged hosts.
static func host_bridge() -> GameWaveHostBridge:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	if not is_instance_valid(_bridge):
		_bridge = GameWaveHostBridge.new()
		_bridge._discover(tree)
		tree.root.add_child.call_deferred(_bridge)
	var bridge := _bridge
	if not bridge.is_node_ready():
		await bridge.ready
	return bridge

## Check the Host play-access checkpoint policy for the current runtime and auth generation.
## Sends only [code]{trigger: "checkpoint"}[/code] without opening UI; returns [code]false[/code]
## when no Host is attached (such as local editor F5), when access is not eligible, or if
## [code]/root/Platform[/code] or [code]auth.generation[/code] changes while awaiting.
## The optional label is retained for source compatibility and never sent to Host.
static func reach_checkpoint(_next_stage_label: String = "") -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var runtime := tree.root.get_node_or_null("Platform") if tree != null and tree.root != null else null
	if not is_instance_valid(runtime) or not runtime.is_inside_tree() or runtime.auth == null:
		return false
	var auth_ref: Object = runtime.auth
	var generation: int = runtime.auth.generation
	if not _session_owner_current(runtime, auth_ref, generation):
		return false
	var bridge := await host_bridge()
	if not _session_owner_current(runtime, auth_ref, generation) or bridge == null:
		return false
	var result := await bridge.check_play_access()
	return _session_owner_current(runtime, auth_ref, generation) and result != null and result.status == "eligible"

static func _session_owner_current(runtime: Node, auth_ref: Object, generation: int) -> bool:
	return is_instance_valid(runtime) and runtime.is_inside_tree() and runtime.get_node_or_null("/root/Platform") == runtime and runtime.get("_shutdown_started") != true and runtime.auth == auth_ref and runtime.auth.generation == generation

## Read membership, check-in and optional game entitlements for the current session.
## Check data.has("is_game_owned") before using both entitlement fields.
## Use data only when status is "ok". Unavailable does not imply non-membership.
static func get_account_info() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var runtime := tree.root.get_node_or_null("Platform") if tree != null and tree.root != null else null
	if not is_instance_valid(runtime) or runtime.auth == null or not runtime.auth.is_game_scoped_session():
		return {"status": "unavailable"}
	var owner: RefCounted = runtime.auth
	var generation: int = owner.generation
	var client: PlatformClient = runtime.client
	if not _session_owner_current(runtime, owner, generation) or not is_instance_valid(client) or not client.has_realtime_auth():
		return {"status": "unavailable"}
	var protocol := preload("res://addons/gamewave_sdk/platform/protocol/clients/multiplayer_client.gd").new(client)
	var result := await protocol.account_info()
	if not _session_owner_current(runtime, owner, generation) or runtime.client != client or not is_instance_valid(client) or not client.has_realtime_auth():
		return {"status": "unavailable"}
	if not result.ok:
		return {"status": "unavailable"}
	var member: Variant = result.data.get("is_plus_member")
	var checkin: Variant = result.data.get("checkin")
	if not member is bool or not checkin is Dictionary or not checkin.get("checked_in_today") is bool:
		return {"status": "unavailable"}
	var days: Variant = checkin.get("streak_days")
	if not (days is int or days is float) or not is_finite(days) or days < 0 or days != int(days):
		return {"status": "unavailable"}
	var data := {"is_plus_member": member, "checkin": {
		"checked_in_today": checkin.checked_in_today, "streak_days": int(days)}}
	# Older servers and failed entitlement reads still supply a usable account snapshot.
	var owned: Variant = result.data.get("is_game_owned")
	var seconds: Variant = result.data.get("ad_play_remaining_seconds")
	if owned is bool and (seconds is int or seconds is float) \
			and is_finite(seconds) and seconds >= 0 and seconds == int(seconds):
		data.is_game_owned = owned
		data.ad_play_remaining_seconds = int(seconds)
	return {"status": "ok", "data": data}

## Ask the Host to check Plus and open its existing subscription dialog when needed.
## Only success and already_member indicate active membership. A pending payment
## must be reconciled before offering another payment.
static func open_plus_subscription_dialog() -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	var runtime := tree.root.get_node_or_null("Platform") if tree != null and tree.root != null else null
	if not is_instance_valid(runtime) or runtime.auth == null:
		return {"status": "unavailable"}
	var owner: Object = runtime.auth
	var generation: int = owner.generation
	if not _session_owner_current(runtime, owner, generation):
		return {"status": "unavailable"}
	if _plus_owner != null and _plus_owner.get_ref() == owner and _plus_generation == generation:
		return {"status": "pending"}
	var ticket: WeakRef = weakref(owner)
	_plus_owner = ticket
	_plus_generation = generation
	var bridge := await host_bridge()
	var reply := {}
	if is_instance_valid(bridge) and _session_owner_current(runtime, owner, generation):
		reply = await bridge.call_host("commerce.open_plus_membership")
	if _plus_owner == ticket:
		_plus_owner = null
	if not _session_owner_current(runtime, owner, generation) or reply.get("status") != "ok":
		return {"status": "unavailable"}
	var data: Variant = reply.get("data")
	if data is Dictionary and data.get("status") in [
		"success", "already_member", "cancelled", "failed", "pending", "unavailable", "country_not_supported",
	]:
		return {"status": data.status}
	return {"status": "unavailable"}
