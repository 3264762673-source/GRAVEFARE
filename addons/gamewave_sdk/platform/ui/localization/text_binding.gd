extends Node
## Lifetime follows the owning control, including exit/re-entry into the tree.
var property := "text"
var renderer: Callable
func _enter_tree() -> void:
	if not i18n.language_changed.is_connected(refresh):
		i18n.language_changed.connect(refresh)
	refresh()
func _exit_tree() -> void:
	if i18n.language_changed.is_connected(refresh):
		i18n.language_changed.disconnect(refresh)
func refresh() -> void:
	if renderer.is_valid() and get_parent() != null:
		get_parent().set(property, renderer.call())
