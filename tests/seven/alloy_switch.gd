extends Node
## Exercise the hall signal in isolation from the mission and the renderer.

signal window_changed(active: bool)

var window_enabled: bool = true


func set_window_enabled(active: bool) -> void:
	window_enabled = active
	window_changed.emit(active)
