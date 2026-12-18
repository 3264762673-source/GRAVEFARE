@tool
extends EditorExportPlugin

const Tools := preload("catalog_tools.gd")
const EXPORT_ROOT := "res://gamewave_generated/simulation_export_dependencies.tres"
const EXPORT_AUTOLOAD := "autoload/_GameWaveSimulationExportDependencies"
var _failed_export := false
var _owns_export_root := false


func _get_name() -> String:
	return "GameWaveSimulationCatalog"


func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	_failed_export = false
	var catalog := Tools.generate(true)
	if not catalog.valid:
		_reject_export(catalog.error)
		return
	if catalog.kinds.is_empty():
		return
	# Let Godot own resource conversion, import variants, UIDs and class caches.
	# add_file bypasses its dependency selection and can emit duplicate paths.
	# A temporary autoload seeds selected-resource dependency discovery; remove
	# the setting before project.binary is saved, so no runtime Node is added.
	if ProjectSettings.has_setting(EXPORT_AUTOLOAD):
		_reject_export("Reserved simulation export dependency setting already exists")
		return
	var included: Dictionary[String, bool] = {}
	var pending: Array[String] = [SimulationCatalog.PATH]
	var preset := get_export_preset()
	if preset != null and preset.get_export_filter() in [EditorExportPreset.EXPORT_SELECTED_SCENES, EditorExportPreset.EXPORT_SELECTED_RESOURCES]:
		# Selected entry scripts also own static helpers that need the same
		# dependency traversal as catalog models, globals and autoloads.
		for path: String in preset.get_files_to_export(): pending.append(path)
	for declaration: Dictionary in ProjectSettings.get_global_class_list():
		pending.append(str(declaration.path))
	for setting: Dictionary in ProjectSettings.get_property_list():
		if str(setting.name).begins_with("autoload/"):
			pending.append(str(ProjectSettings.get_setting(setting.name)).trim_prefix("*"))
	while not pending.is_empty():
		var resource: String = pending.pop_back()
		if included.has(resource) or not resource.begins_with("res://"):
			continue
		if not FileAccess.file_exists(resource):
			_reject_export("Missing simulation export dependency " + resource)
			return
		included[resource] = true
		for dependency: String in _dependencies(resource):
			pending.append(dependency.get_slice("::", dependency.get_slice_count("::") - 1))
	var paths: Array[String] = included.keys()
	paths.sort()
	var source := "[gd_resource type=\"Resource\" load_steps=%d format=3]\n" % (paths.size() + 1)
	for index: int in paths.size():
		source += "[ext_resource type=\"Resource\" path=%s id=\"%d\"]\n" % [var_to_str(paths[index]), index]
	source += "[resource]\nmetadata/_dependencies = ["
	for index: int in paths.size():
		source += "ExtResource(\"%d\")," % index
	source += "]\n"
	var file := FileAccess.open(EXPORT_ROOT, FileAccess.WRITE)
	if file == null:
		_reject_export("Cannot write simulation export dependency root")
		return
	file.store_string(source)
	file.close()
	EditorInterface.get_resource_filesystem().update_file(EXPORT_ROOT)
	_owns_export_root = true
	ProjectSettings.set_setting(EXPORT_AUTOLOAD, EXPORT_ROOT)


func _begin_customize_resources(_platform: EditorExportPlatform, _features: PackedStringArray) -> bool:
	# Godot 4.7 has collected selected files/autoload dependencies before this
	# callback. Its forced caches and project settings are emitted afterwards.
	_clear_export_autoload()
	return false


func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	if path == EXPORT_ROOT or (_failed_export and path == SimulationCatalog.PATH):
		skip()


func _clear_export_autoload() -> void:
	if _owns_export_root:
		ProjectSettings.set_setting(EXPORT_AUTOLOAD, null)


static func _dependencies(path: String) -> PackedStringArray:
	var paths := ResourceLoader.get_dependencies(path)
	if path.get_extension() == "gd":
		var script := ResourceLoader.load(path) as Script
		if script != null:
			var local_paths: Array[String] = []
			SimulationCatalogBuilder._append_preload_paths(script, local_paths)
			paths.append_array(local_paths)
			for value: Variant in script.get_script_constant_map().values():
				if value is Resource and value.resource_path.begins_with("res://") \
						and not value.resource_path.contains("::"):
					paths.append(value.resource_path)
			var base := script.get_base_script()
			if base != null and not base.resource_path.is_empty(): paths.append(base.resource_path)
	return paths


func _reject_export(message: String) -> void:
	_failed_export = true
	get_export_platform().add_message(EditorExportPlatform.EXPORT_MESSAGE_ERROR,
		"Typed simulation", message)
	# Godot reports export-plugin errors but may still write a PCK. Fence that
	# artifact rather than letting a previous successful catalog escape with new
	# invalid model code. Interactive editors remain open for the author to fix it.
	var invalid := "[gd_resource type=\"Resource\" script_class=\"SimulationCatalog\" load_steps=2 format=3]\n\n"
	invalid += "[ext_resource type=\"Script\" path=\"res://addons/gamewave_sdk/simulation/schema/simulation_catalog.gd\" id=\"1\"]\n\n"
	invalid += "[resource]\nscript = ExtResource(\"1\")\nprotocol_version = -1\nvalid = false\nerror = %s\n" % var_to_str(message)
	add_file(SimulationCatalog.PATH, invalid.to_utf8_buffer(), false)


func _export_end() -> void:
	_clear_export_autoload()
	if _owns_export_root:
		DirAccess.remove_absolute(EXPORT_ROOT)
		EditorInterface.get_resource_filesystem().update_file(EXPORT_ROOT)
		_owns_export_root = false
	if _failed_export and DisplayServer.get_name() == "headless":
		for argument: String in OS.get_cmdline_args():
			if argument in ["--export-pack", "--export-release", "--export-debug"]:
				var loop := Engine.get_main_loop() as SceneTree
				# The exporter resets its exit status after _export_begin. Defer
				# until its final callback has unwound; never close a GUI editor.
				if loop != null: loop.quit.call_deferred(1)
				break
