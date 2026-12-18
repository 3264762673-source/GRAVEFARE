extends SceneTree

## Headless build hook; no game-owned registry or kind ID maintenance is needed.
const Tools := preload("catalog_tools.gd")


func _initialize() -> void:
	_generate.call_deferred()


func _generate() -> void:
	var catalog := Tools.generate(true)
	if not catalog.valid:
		printerr("SIMULATION_CATALOG_INVALID ", catalog.error)
		quit(1)
		return
	print("SIMULATION_CATALOG_READY kinds=%d fingerprint=%s" % [catalog.kinds.size(), catalog.fingerprint])
	quit(0)
