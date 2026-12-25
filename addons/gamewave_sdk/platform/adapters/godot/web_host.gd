extends RefCounted
## Internal data-only port for existing fixed hosts and the standard Web ABI.
## Browser permissions and identity remain owned by the selected host boundary.

# Selection is independent of operation success. A configured host that rejects
# identity or is unavailable must never turn into an unmanaged download path.
static func is_configured() -> bool:
	return OS.has_feature("web") and (Engine.has_singleton("GameWaveBridge") \
		or ProjectSettings.get_setting("platform_sdk/web_host_profile", "") == "standard" \
		or ProjectSettings.get_setting("platform_sdk/web_host_adapter", "") == "wasm-imports-v1")

# Stock exports have no environment.status host. Read only their own page.
# A missing answer from a managed host must remain unknown.
static var _standalone_canvas: JavaScriptObject

# startGame can receive a canvas anywhere in the document. Only inspect
# already initialized Emscripten surfaces. Calling getContext would create
# a context on unrelated canvases. Ambiguous ownership cannot admit input.
static func _select_standalone_canvas(canvases: Variant, count: int) -> Variant:
	if count == 1: return canvases[0]
	var selected: Variant = null
	for index in count:
		var canvas: Variant = canvases[index]
		if canvas.GLctxObject == null: continue
		if selected != null: return null
		selected = canvas
	return selected

static func _standalone_document() -> JavaScriptObject:
	if not OS.has_feature("web") or is_configured() or Engine.has_singleton("GameWaveHost"): return null
	return JavaScriptBridge.get_interface("document")

static func standalone_page_status() -> Dictionary:
	var document := _standalone_document()
	if document == null: return {}
	if document.visibilityState != "visible": return {"visibility": document.visibilityState}
	# A loading surface can disappear between samples. Keep only a resolved
	# owner so a later focus change cannot hand input to another canvas.
	if _standalone_canvas == null:
		var canvases: JavaScriptObject = document.querySelectorAll("canvas")
		_standalone_canvas = _select_standalone_canvas(canvases, int(canvases.length))
	return {"visibility": "visible", "canvas_focused": document.hasFocus() and _standalone_canvas != null \
		and _standalone_canvas.isSameNode(document.activeElement)}

# A hidden tab may not get another animation frame. Retain the callback
# until the resident endpoint leaves the tree, including across scene changes.
static func watch_standalone_visibility(changed: Callable) -> Callable:
	var document := _standalone_document()
	if document == null: return Callable()
	var listener := JavaScriptBridge.create_callback(func(_args: Array) -> void: changed.call())
	document.addEventListener("visibilitychange", listener)
	return func() -> void: document.removeEventListener("visibilitychange", listener)

# Only a standalone export owns its page. Controlled hosts expose data
# operations only; host.refresh renews credentials and cannot reload a page.
static func standalone_page_reload() -> Callable:
	if not OS.has_feature("web") or is_configured() or Engine.has_singleton("GameWaveHost"): return Callable()
	var location := JavaScriptBridge.get_interface("location")
	if location == null: return Callable()
	return func() -> void: location.reload()

# Bind the selected data host once. A replacement cannot receive an old owner's
# operations, even when it implements the same protocol and operation names.
static func bind_current() -> Callable:
	if not is_configured(): return Callable()
	var fixed := Engine.has_singleton("GameWaveBridge")
	var selected: Object = Engine.get_singleton("GameWaveBridge") if fixed else null
	return func(operation: String, payload: Dictionary) -> Dictionary:
		if not is_configured() or fixed != Engine.has_singleton("GameWaveBridge") \
			or fixed and (not is_instance_valid(selected) or Engine.get_singleton("GameWaveBridge") != selected):
			return {"status": "UNAVAILABLE", "error": "WEB_HOST_REPLACED"}
		return call_json(operation, payload)

static func call_json(operation: String, payload: Dictionary) -> Dictionary:
	if not is_configured():
		return {"status":"UNSUPPORTED", "error":"WEB_HOST_UNAVAILABLE"}
	if operation.to_utf8_buffer().size() > 64 or JSON.stringify({"protocol":"gw.host/1", "operation":operation, "payload":payload}).to_utf8_buffer().size() > 32768:
		return {"status":"FAILED", "error":"BRIDGE_SIZE"}
	# Select before dispatch. Never retry a failed/denied operation on another host.
	# The fixed host owns its syncfs ticket; only the standard ABI needs force_fs_sync.
	var encoded: Variant
	var fixed := Engine.has_singleton("GameWaveBridge")
	if fixed:
		var bridge := Engine.get_singleton("GameWaveBridge")
		if not bridge.has_method("call_json") or not bridge.has_method("take_bytes"):
			return {"status":"UNSUPPORTED", "error":"WEB_HOST_UNAVAILABLE"}
		encoded = bridge.call_json(operation, JSON.stringify(payload))
	else:
		if operation == "save.flush" and not OS.is_userfs_persistent():
			return {"status":"UNAVAILABLE", "error":"SAVE_NOT_PERSISTENT"}
		# The verified import boundary parses JSON here; it never evaluates source.
		encoded = JavaScriptBridge.eval(JSON.stringify({"protocol":"gw.host/1", "operation":operation, "payload":payload}), false)
	if not encoded is String or encoded.to_utf8_buffer().size() > 32768:
		return {"status":"UNSUPPORTED", "error":"WEB_HOST_UNAVAILABLE"}
	var result: Variant = JSON.parse_string(encoded)
	if not result is Dictionary:
		return {"status":"FAILED", "error":"HOST_ADAPTER_REPLY"}
	if not fixed and operation == "save.flush" and result.get("status") == "ACCEPTED":
		JavaScriptBridge.force_fs_sync()
	return result

static func take_bytes(reference: String) -> PackedByteArray:
	if not is_configured() or reference.to_utf8_buffer().size() > 128:
		return PackedByteArray()
	var result: Variant
	if Engine.has_singleton("GameWaveBridge"):
		var bridge := Engine.get_singleton("GameWaveBridge")
		if not bridge.has_method("call_json") or not bridge.has_method("take_bytes"):
			return PackedByteArray()
		result = bridge.take_bytes(reference)
	else:
		result = JavaScriptBridge.eval(JSON.stringify({"protocol":"gw.host/1", "operation":"cache.take_bytes", "payload":{"reference":reference}}), false)
	return result if result is PackedByteArray and result.size() <= 32 * 1024 * 1024 else PackedByteArray()
