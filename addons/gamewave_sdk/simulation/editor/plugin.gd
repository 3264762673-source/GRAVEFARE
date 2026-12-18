@tool
extends EditorPlugin
## Gameplay schema catalog import/export owner; platform remains independent.

const SimulationTools := preload("res://addons/gamewave_sdk/simulation/editor/catalog_tools.gd")
const SimulationExport := preload("res://addons/gamewave_sdk/simulation/editor/export_plugin.gd")
var _simulation_export: EditorExportPlugin
var _simulation_generation_pending := false
var _simulation_cache := SimulationTools.EditorCache.new()


func _enter_tree() -> void:
	_simulation_export = SimulationExport.new()
	add_export_plugin(_simulation_export)
	add_tool_menu_item("Repair duplicated simulation scene", _repair_simulation_scene)
	get_editor_interface().get_resource_filesystem().filesystem_changed.connect(_queue_simulation_generation)
	get_editor_interface().get_resource_filesystem().resources_reimported.connect(_simulation_resources_reimported)
	_queue_simulation_generation()

func _exit_tree() -> void:
	_simulation_cache = SimulationTools.EditorCache.new()
	var filesystem := get_editor_interface().get_resource_filesystem()
	if filesystem.filesystem_changed.is_connected(_queue_simulation_generation):
		filesystem.filesystem_changed.disconnect(_queue_simulation_generation)
	if filesystem.resources_reimported.is_connected(_simulation_resources_reimported):
		filesystem.resources_reimported.disconnect(_simulation_resources_reimported)
	remove_tool_menu_item("Repair duplicated simulation scene")
	if _simulation_export != null:
		remove_export_plugin(_simulation_export)
		_simulation_export = null


func _build() -> bool:
	var catalog := SimulationTools.generate(true)
	if not catalog.valid:
		push_error("[simulation] " + catalog.error)
	return catalog.valid


func _queue_simulation_generation() -> void:
	if _simulation_generation_pending:
		return
	_simulation_generation_pending = true
	_generate_simulation_catalog.call_deferred()


func _generate_simulation_catalog() -> void:
	_simulation_generation_pending = false
	if not is_inside_tree():
		return
	var filesystem := get_editor_interface().get_resource_filesystem()
	if filesystem.is_scanning() or filesystem.is_importing():
		_simulation_generation_pending = true
		get_tree().create_timer(0.1).timeout.connect(_generate_simulation_catalog, CONNECT_ONE_SHOT)
		return
	var catalog := _simulation_cache.generate(filesystem)
	if not catalog.valid:
		push_error("[simulation] " + catalog.error)


func _simulation_resources_reimported(resources: PackedStringArray) -> void:
	_simulation_cache.invalidate(resources)
	_queue_simulation_generation()


func _repair_simulation_scene() -> void:
	var scene := get_editor_interface().get_edited_scene_root()
	if scene == null or scene.scene_file_path.is_empty() or EntitySync.find_on(scene) == null:
		push_error("[simulation] Open the duplicated entity scene, save it, then run this repair")
		return
	var identity := SimulationCatalogBuilder._new_identity()
	if not SimulationCatalogBuilder._write_identity(scene.scene_file_path, identity):
		push_error("[simulation] Could not save a fresh identity for " + scene.scene_file_path)
		return
	scene.set_meta(SimulationCatalogBuilder.KIND_METADATA, identity)
	get_editor_interface().get_resource_filesystem().scan()
