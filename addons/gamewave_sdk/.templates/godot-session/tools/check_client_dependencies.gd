extends SceneTree

## Observe the actual entry scene in a fresh client process, without editor loads.
const SERVER_IMPLEMENTATIONS: Array[String] = [
	"res://addons/gamewave_sdk/platform/server/server_runtime.gd",
	"res://addons/gamewave_sdk/session/session_server.gd",
	"res://addons/gamewave_sdk/session/game_player.gd",
	"res://addons/gamewave_sdk/chat/chat_service.gd",
	"res://addons/gamewave_sdk/interactions/interaction_service.gd",
	"res://addons/gamewave_sdk/preferences/preferences_service.gd",
]

var _checks := 0
var _failures := 0
var _loaded: Dictionary[String, bool] = {}

func _initialize() -> void:
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	_checks += 1
	if not value:
		_failures += 1
		push_error("CLIENT_DEPENDENCY_CHECK " + label)

func _server_scripts(path: String, scripts: Dictionary[String, bool]) -> void:
	var directory := DirAccess.open(path)
	if directory == null: return
	for file: String in directory.get_files():
		# Exported scripts can be represented by original-path remap files.
		var source := file.trim_suffix(".remap")
		if source.get_extension() in ["gd", "gdc"]:
			scripts[path.path_join(source)] = true
	for folder: String in directory.get_directories():
		_server_scripts(path.path_join(folder), scripts)

func _observe(scripts: Dictionary[String, bool]) -> void:
	for path: String in scripts:
		if ResourceLoader.has_cached(path): _loaded[path] = true

func _run() -> void:
	_check(not OS.has_feature("dedicated_server"), "expected a client build")
	if _failures > 0:
		quit(1)
		return
	var scripts: Dictionary[String, bool] = {}
	for path: String in SERVER_IMPLEMENTATIONS: scripts[path] = true
	_server_scripts("res://server", scripts)
	_observe(scripts)
	var entry := str(ProjectSettings.get_setting("application/run/main_scene", ""))
	var packed := load(entry) as PackedScene if not entry.is_empty() else null
	_check(packed != null, "main scene must load")
	if packed == null:
		quit(1)
		return
	var scene := packed.instantiate()
	_check(scene != null, "main scene must instantiate")
	if scene == null:
		quit(1)
		return
	root.add_child(scene)
	current_scene = scene
	_observe(scripts)
	# Include _ready and queued startup work; do not start a session or press Join.
	for _frame: int in 8:
		await process_frame
		_observe(scripts)
	var leaked: Array[String] = []
	for path: String in scripts:
		if _loaded.has(path): leaked.append(path)
		_check(not _loaded.has(path), "client loaded server implementation " + path)
	# Startup can free the entry or detach it when installing a replacement.
	if is_instance_valid(scene):
		scene.queue_free()
	if is_instance_valid(current_scene) and not current_scene.is_queued_for_deletion():
		current_scene.queue_free()
	await process_frame
	await process_frame
	# A scene handoff can mount the replacement during those cleanup frames.
	if is_instance_valid(current_scene):
		if not current_scene.is_queued_for_deletion():
			current_scene.queue_free()
		await process_frame
	print("CLIENT_DEPENDENCY_RESULT " + JSON.stringify({"checks": _checks, "failures": _failures, "entry": entry, "server_scripts": scripts.keys(), "loaded_server_scripts": leaked}))
	quit(0 if _failures == 0 else 1)
