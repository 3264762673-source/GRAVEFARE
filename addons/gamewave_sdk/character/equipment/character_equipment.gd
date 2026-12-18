## Optional local presentation. Games replicate item IDs and supply trusted factories.
## Factories return fresh, unparented Node3D instances; no asset scripts come from Profile.
##
## Equipment is local presentation: replicate the equipped item ID yourself and call [method set_item] on each client when it changes. Put a [Marker3D] at the real muzzle or tip of each weapon asset; do not guess it from the grip. Factories are called again whenever an appearance loads or replaces its sockets; removing the presenter or its Character from the tree frees the instances but keeps the factories, which are rebuilt on re-entry. Damage numbers, projectile trails and impact effects remain game presentation.
class_name CharacterEquipment
extends Node
## Emitted when the item for [param slot] cannot be built: no socket yet, or the factory did not return a fresh Node3D.
signal unavailable(slot: String)
var _character: Player3D
var _factories: Dictionary[String, Callable] = {}
var _instances: Dictionary[String, Node3D] = {}

## Adds (or returns the existing) equipment presenter to [param character]. Returns null if the character is invalid or outside the tree.
static func attach(character: Player3D) -> CharacterEquipment:
	if not is_instance_valid(character) or not character.is_inside_tree(): return null
	for child in character.get_children():
		if child is CharacterEquipment: return child
	var equipment := CharacterEquipment.new()
	equipment._character = character
	character.add_child(equipment)
	return equipment

## Sets the factory for [param slot] and builds the item on that socket now and after each appearance reload. Returns [constant ERR_INVALID_PARAMETER] for an empty slot or invalid callable; otherwise [constant OK].
##
## While detached nothing is built; repeating the same factory is a no-op only while its instance exists. Clear both slots to unequip dual blades.
func set_item(slot: String, factory: Callable) -> Error:
	if slot.is_empty() or not factory.is_valid(): return ERR_INVALID_PARAMETER
	if _factories.get(slot) == factory and item(slot) != null: return OK
	_clear_instance(slot)
	_factories[slot] = factory
	_build(slot)
	return OK

## Current local instance, or null while the appearance/socket is unavailable.
## Reacquire after appearance_loaded; callers must not keep instances across rebuilds.
func item(slot: String) -> Node3D:
	var value: Variant = _instances.get(slot)
	return value if is_instance_valid(value) and not value.is_queued_for_deletion() else null

## Removes the item and factory for [param slot].
func clear_item(slot: String) -> void:
	_factories.erase(slot)
	_clear_instance(slot)

func _fallback_ready() -> void:
	_rebuild(null)

func _rebuild(_description: CharacterDescription) -> void:
	for slot: String in _factories:
		_clear_instance(slot)
		_build(slot)

func _build(slot: String) -> void:
	if not is_inside_tree() or not is_instance_valid(_character) or not _character.is_inside_tree(): return
	var socket := _character.appearance_socket(slot)
	if not is_instance_valid(socket):
		unavailable.emit(slot)
		return
	var item: Variant = _factories[slot].call()
	if not item is Node3D or item.get_parent() != null:
		if item is Node and item.get_parent() == null: item.free()
		unavailable.emit(slot)
		return
	socket.add_child(item)
	_instances[slot] = item

func _clear_instance(slot: String) -> void:
	var item: Variant = _instances.get(slot)
	if is_instance_valid(item) and not item.is_queued_for_deletion():
		item.get_parent().remove_child(item)
		item.queue_free()
	_instances.erase(slot)

func _enter_tree() -> void:
	if not is_instance_valid(_character): return
	if not _character.appearance_loaded.is_connected(_rebuild):
		_character.appearance_loaded.connect(_rebuild)
	if not _character.appearance_fallback.is_connected(_fallback_ready):
		_character.appearance_fallback.connect(_fallback_ready)
	# Sibling sockets may enter after this presenter when the whole actor returns.
	_restore_items.call_deferred()

func _restore_items() -> void:
	if not is_inside_tree(): return
	for slot: String in _factories:
		if item(slot) == null: _build(slot)

func _exit_tree() -> void:
	if is_instance_valid(_character) and _character.appearance_fallback.is_connected(_fallback_ready):
		_character.appearance_fallback.disconnect(_fallback_ready)
	if is_instance_valid(_character) and _character.appearance_loaded.is_connected(_rebuild):
		_character.appearance_loaded.disconnect(_rebuild)
	for slot: String in _instances.keys(): _clear_instance(slot)
