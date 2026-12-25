## Entry point for optional GameWave capabilities provided by the current game host.
class_name GameWave
extends RefCounted

## Game-owned state for optional playtime measurement. No value changes input or simulation.
enum PlayState {
	## The game is running normally. SDK loading and connection checks still apply.
	PLAYING,
	## The game is waiting in a custom lobby or loading screen.
	WAITING,
	## The game has paused simulation outside SceneTree pause.
	PAUSED,
	## An overlay blocks gameplay input while the game continues running.
	INPUT_BLOCKED,
}

## Update the current client launch when a custom lobby, pause or overlay changes.
## Restore [code]GameWave.PlayState.PLAYING[/code] on dismissal. Standard session transitions need no call.
static func set_play_state(state: PlayState) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var runtime := tree.root.get_node_or_null("Platform") if tree != null and tree.root != null else null
	if is_instance_valid(runtime) and runtime.has_method("_set_client_play_state"):
		runtime.call("_set_client_play_state", state)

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

## Read the signed-in player's membership and check-in snapshot from MPS.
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
	return {"status": "ok", "data": {"is_plus_member": member, "checkin": {
		"checked_in_today": checkin.checked_in_today, "streak_days": int(days)}}}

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
