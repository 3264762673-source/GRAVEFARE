extends RefCounted

## Optional HTTP pool warming in the game's own browser partition.
## Lifecycle owns this handle. No callback can authenticate or gate login.

var _browser: JavaScriptObject
var _base_url := ""
var _lobby_pool := false
var _selection_started := false
var _selected_base_url := ""

func _init(base_url: String, _diagnostics: bool = false, lobby_pool: bool = false) -> void:
	_base_url = base_url.trim_suffix("/")
	_lobby_pool = lobby_pool
	# Optional warmup is disabled until the platform exposes a fixed capability.

## Freeze this owner's choice before the first socket attempt. A late GET can
## never switch an original-route retry to the gateway or revive a retired one.
func select_lobby_base_url() -> String:
	if not _selection_started:
		_selection_started = true
		if _lobby_pool and _browser != null and bool(_browser.select()):
			_selected_base_url = _base_url
	return _selected_base_url

## Synchronous scheduling retirement only; never await or abort a live GET here.
func stop() -> void:
	if _browser != null: _browser.stop()

func close() -> void:
	_selection_started = true
	_selected_base_url = ""
	if _browser != null:
		_browser.close()
		_browser = null
