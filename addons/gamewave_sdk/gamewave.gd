## Entry point for optional GameWave capabilities provided by the current game host.
class_name GameWave
extends RefCounted

static var _bridge: GameWaveHostBridge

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
	return await _reach_checkpoint_for(runtime, runtime.auth, runtime.auth.generation)

static func _reach_checkpoint_for(runtime: Node, auth_ref: Object, generation: int) -> bool:
	if not _checkpoint_owner_current(runtime, auth_ref, generation):
		return false
	var bridge := await host_bridge()
	if not _checkpoint_owner_current(runtime, auth_ref, generation) or bridge == null:
		return false
	var result := await bridge.check_play_access()
	return _checkpoint_owner_current(runtime, auth_ref, generation) and result != null and result.status == "eligible"

static func _checkpoint_owner_current(runtime: Node, auth_ref: Object, generation: int) -> bool:
	return is_instance_valid(runtime) and runtime.is_inside_tree() and runtime.get_node_or_null("/root/Platform") == runtime and runtime.get("_shutdown_started") != true and runtime.auth == auth_ref and runtime.auth.generation == generation
