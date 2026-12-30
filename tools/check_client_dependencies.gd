extends SceneTree

## External source/PCK probe. Do not preload the scripts under observation.
const SERVER_IMPLEMENTATIONS: Array[String] = [
	"res://addons/gamewave_sdk/platform/server/server_runtime.gd",
	"res://addons/gamewave_sdk/platform/server/game_config_reader.gd",
	"res://addons/gamewave_sdk/session/session_server.gd",
	"res://addons/gamewave_sdk/session/game_player.gd",
	"res://addons/gamewave_sdk/chat/chat_service.gd",
	"res://addons/gamewave_sdk/interactions/interaction_service.gd",
	"res://addons/gamewave_sdk/preferences/preferences_service.gd",
	"res://addons/gamewave_sdk/transport/multi_transport_server.gd",
	"res://game/progress_adapter.gd",
	"res://game/player_progress.gd",
]
const PROGRESS_RPC: String = "res://addons/gamewave_sdk/session/world_persistence.gd"
const OBSERVATION_FRAMES: int = 8

var _checks: int = 0
var _failures: int = 0
var _candidates: Dictionary[String, bool] = {}
var _loaded: Dictionary[String, String] = {}


func _initialize() -> void:
	_run.call_deferred()


func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CLIENT_DEPENDENCY_CHECK " + label)


func _server_scripts(path: String, server_only: bool = false) -> void:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return
	for file: String in directory.get_files():
		# Both source-path remaps and compiled scripts occur in exported packs.
		var source: String = file.trim_suffix(".remap")
		if source.get_extension() not in ["gd", "gdc"]:
			continue
		if server_only or source.get_basename().ends_with("_server"):
			_candidates[path.path_join(source.get_basename() + ".gd")] = true
	for folder: String in directory.get_directories():
		if folder.begins_with(".") or directory.is_link(folder):
			continue
		if path == "res://" and folder in [
			"addons", "docs", "examples", "export", "release", "tests", "tmp", "tools"
		]:
			continue
		_server_scripts(path.path_join(folder), server_only or folder == "server")


func _cached(path: String) -> bool:
	return ResourceLoader.has_cached(path) or ResourceLoader.has_cached(path + "c")


func _observe(phase: String) -> void:
	for path: String in _candidates:
		if not _loaded.has(path) and _cached(path):
			_loaded[path] = phase


func _has_script(node: Node, path: String) -> bool:
	if node == null:
		return false
	var script: Script = node.get_script() as Script
	return script != null and script.resource_path in [path, path + "c"]


func _has_session_hud(scene: Node) -> bool:
	var layer: Node = scene.get_node_or_null("HudLayer")
	if layer != null:
		for child: Node in layer.get_children():
			if _has_script(child, "res://client/session_hud.gd"):
				return true
	return false


# Check the actual paths selected by GameRoot only after measuring startup.
# A menu can load even when a nested scene refers to an excluded texture.
func _check_chapters(root_node: Node) -> Array[String]:
	var paths: Array[String] = []
	for field: String in ["induction_path", "foundry_path", "mail_path", "registry_path", "dawn_path"]:
		var path: String = str(root_node.get(field))
		var packs := root_node.get_parent().get_node_or_null("FieldDelivery")
		if packs != null:
			var mounted: bool = await packs.require_groups(["field", "map%d" % (paths.size() + 1)], null, false)
			if not mounted:
				push_error("Chapter pack failed " + path)
				return paths
		var packed: PackedScene = load(path) as PackedScene
		var valid: bool = not paths.has(path) and packed != null and packed.can_instantiate()
		_check(valid, "cannot load unique chapter " + field + " from " + path)
		_observe("chapter-" + field)
		if valid:
			paths.append(path)
	return paths


func _run() -> void:
	_check(not OS.has_feature("dedicated_server"), "expected a client build")
	if _failures > 0:
		quit(1)
		return
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var paid: bool = "--dependency-client-only" in args
	var session: bool = "--session" in args
	var route: String = "client_only" if paid else ("session" if session else "campaign")
	for path: String in SERVER_IMPLEMENTATIONS:
		_candidates[path] = true
	_server_scripts("res://")
	_server_scripts("res://addons/gamewave_sdk/platform/server", true)
	_observe("autoload")

	# Normal scene switching makes current_scene valid in Main._ready(). Manually
	# adding Main first would silently select the session menu in the campaign test.
	var entry: String = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	var error: Error = change_scene_to_file(entry)
	_check(error == OK, "main scene must load")
	if error != OK:
		quit(1)
		return
	_observe("load")
	for _pending: int in 20:
		if current_scene != null:
			break
		await process_frame
		_observe("enter")
	var scene: Node = current_scene
	_check(scene != null and scene.is_inside_tree(), "main scene must enter the tree")
	if scene == null:
		quit(1)
		return
	# Also observe every download frame when this is a split release.
	if not session and scene.has_node("FieldDelivery"):
		var deadline := Time.get_ticks_msec() + 45000
		while not scene.has_node("GameRoot") and Time.get_ticks_msec() < deadline:
			await process_frame
			_observe("streaming")
	# Include queued startup work. Never press Join or start a hosted session.
	for frame: int in OBSERVATION_FRAMES:
		await process_frame
		_observe("frame-%d" % (frame + 1))
	var game_root: Node = scene.get_node_or_null("GameRoot")
	var campaign_loaded: bool = _has_script(game_root, "res://game/game_root.gd")
	var session_loaded: bool = _has_session_hud(scene)
	var world_entry := _has_script(scene, "res://client/session_root.gd")
	var session_player := ResourceLoader.has_cached("res://game/Player.tscn")
	var progress: Node = scene.get_node_or_null("SessionProgress")
	var rpc_loaded: bool = _cached(PROGRESS_RPC)
	_check(current_scene == scene, "main scene changed during observation")
	_check(game_root == null if session else campaign_loaded, "wrong campaign branch")
	_check(session_loaded == session, "wrong session menu branch")
	_check(world_entry == session, "wrong World entry after routing")
	_check(session_player == session, "2D session Player loaded on the wrong branch")
	_check(rpc_loaded == (not paid), "unexpected shared WorldPersistence RPC cache state")
	var rpc_bound: bool = (
		_has_script(progress, PROGRESS_RPC)
		and progress.has_signal("progress_changed")
		and progress.has_method("request_progress")
		and progress.has_method("clear_progress")
	)
	_check(progress == null if paid else rpc_bound, "unexpected SessionProgress binding")
	var chapters: Array[String] = []
	if campaign_loaded and not session:
		chapters = await _check_chapters(game_root)
	for path: String in _candidates:
		_check(not _loaded.has(path), "client loaded server implementation " + path)
	var receipt: Dictionary = {
		"checks": _checks,
		"failures": _failures,
		"entry": entry,
		"route": route,
		"frames": OBSERVATION_FRAMES,
		"chapters": chapters,
		"game_root": campaign_loaded,
		"session_hud": session_loaded,
		"world_entry": world_entry,
		"session_player": session_player,
		"progress_bound": rpc_bound,
		"rpc_loaded": rpc_loaded,
		"server_scripts": _candidates.keys(),
		"loaded_server_scripts": _loaded.keys(),
		"first_seen": _loaded,
	}
	scene.queue_free()
	await process_frame
	await process_frame
	print("CLIENT_DEPENDENCY_RESULT " + JSON.stringify(receipt))
	quit(0 if _failures == 0 else 1)
