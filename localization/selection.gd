extends RefCounted
## Language selection is owned by the GameWave host.
## This compatibility shim keeps the shared GameText contract while remaining
## loadable with both the stock SDK catalog and older local project caches.

const OPTIONS := {}
const PREFS := "user://game_language.cfg"
static var preference: String = ""
static var _refresh: Callable


static func initialize(refresh: Callable) -> void:
	_refresh = refresh
	if not i18n.language_changed.is_connected(_changed):
		i18n.language_changed.connect(_changed)


static func select(code: String) -> void:
	# Host overlays and launch context are the only supported selectors. Keep
	# this method for old call sites, but never override the host language.
	return


static func _changed() -> void:
	if _refresh.is_valid():
		_refresh.call()
