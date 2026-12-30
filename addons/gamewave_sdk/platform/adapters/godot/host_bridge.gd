## Optional host capabilities and service operations for one game instance.
class_name GameWaveHostBridge
extends Node

const Launch := preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")
const _RandomBytes := preload("res://addons/gamewave_sdk/platform/contracts/common/random_bytes.gd")
const _WebHost := preload("res://addons/gamewave_sdk/platform/adapters/godot/web_host.gd")
const _PlayerInput := preload("res://addons/gamewave_sdk/platform/adapters/godot/player_input_runtime.gd")
const _Log := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const _LOCAL_PROVIDER := "res://.godot/gamewave/host_bridge/provider.gd"
const _NETWORK := "telemetry.network"
const _CONNECTION := "game.report_connection"
const _RELAUNCH := "game.report_relaunch_required"
const _EXTENSIONS := "extensions.host_api"
const _HOST_EVENTS := "extensions.host_events"
const _EVENT_POLL := "bridge.events.poll"
const _MAX_PENDING := 16
const _POLL_MS := 100
const _EVENT_POLL_MS := 1000
const _CALL_TIMEOUT_MS := 180000
const _MAX_SAFE_INTEGER := 9007199254740991
const _MAX_OPERATION_VERSION := 2147483647
const _MAX_EXTENSION_REQUEST_BYTES := 16384
const _MAX_EXTENSION_RESPONSE_BYTES := 65536
const _MAX_EXTENSION_EVENTS := 16
const _MAX_EVENT_TOPICS := 16
const _MAX_SUBSCRIPTIONS := 64
const _SUBSCRIPTION_RETRY_MS := 100
const _SUBSCRIPTION_MAX_RETRY_MS := 3000
const _SUBSCRIPTION_RETRY_LIMIT := 6
const _MAX_NOTIFICATIONS := 4
const _MAX_NOTIFICATION_BYTES := 512
const _STATUSES := ["eligible", "cancelled", "pending", "unavailable", "failed"]

## One success per launch, plan and run. The snapshot is separate from the task result.
## The triggering subscription remains cancellable until its signal handlers return.
signal shaders_ready(plan_id: String, snapshot: Dictionary)

## A host extension event emitted before its corresponding call completes.
signal host_event(event_name: String, payload: Dictionary)

## Result of purchase preflight, independent funding or checkpoint policy. Never a payment authorization.
class EntitlementResult extends RefCounted:
	## The preflight, funding or play-policy outcome for the current request.
	var status: String
	## Optional machine-readable reason. Empty when the host omits it.
	var reason: String

	## Creates an outcome from a known status and optional reason.
	func _init(result_status: String, result_reason := "") -> void:
		status = result_status
		reason = result_reason

## Internal result slot. Registration precedes submission so an immediate reply is safe.
class Request extends RefCounted:
	signal completed(result: Variant)
	var operation: String
	var delivering := false
	var handle := ""
	var deadline: int
	var result: Variant

## Internal subscription. Its ID is reserved for one handler for this launch.
class Subscription extends RefCounted:
	var event_name: String
	var event_version: int
	var handler: Callable

## Internal native registration. The game ID survives replacing this native ID.
class CapabilitySubscription extends RefCounted:
	var subscription_id := ""
	var sequence := 0
	var retry_at_ms := -1
	var retry_delay_ms := _SUBSCRIPTION_RETRY_MS
	var retry_attempts := 0
	var recovery_exhausted := false

## Game-side V1 major and compatible host minor, as a detached dictionary.
var version: Dictionary:
	get:
		return {"major": 1, "minor": _minor}

## Capability version by name, as a detached dictionary. Missing keys are unsupported.
var capabilities: Dictionary:
	get:
		return _capabilities.duplicate()

var _managed := false
var _launch_generation: Variant
var _channel: Variant
var _managed_tasks: Array = []
var _managed_subscriptions: Dictionary[int, CapabilitySubscription] = {}
var _managed_subscribing := false
var _managed_snapshot_delivery := false
var _managed_draining := false
var _managed_startup_events: Array[Dictionary] = []
var _managed_overflow := false
var _minor := 0
var _capabilities: Dictionary = {}
var _web_host_events := false
var _native_host: Variant
var _purchase_tasks: Dictionary = {}
var _web_call: Callable
var _pending: Dictionary[String, Request] = {}
var _event_catalog: Dictionary = {}
var _event_catalog_query := 0
var _event_catalog_applied_query := 0
var _event_catalog_known := false
var _event_catalog_refresh := false
var _last_catalog_poll_ms := -3000
var _subscriptions: Dictionary[int, Subscription] = {}
var _next_subscription_id := 1
var _event_poll_in_flight := false
var _last_event_poll_ms := -_EVENT_POLL_MS
var _last_poll_ms := -_POLL_MS
var _connection_sequence := 0
var _relaunch_sequence := 0
var _connection_pending: Array[String] = []
var _connection_sending := false
var _connection_version := -1
var _connection_epoch := -1
var _last_sample_ms := -1
var _closed := false

var _shader_tasks: Dictionary[ShaderWarmupTask, Object] = {}
var _shader_runs: Dictionary[String, String] = {}
var _shader_check_at := 0

## Subscribe to a Host-approved plan without blocking rendering or starting a session.
## With no installed renderer the task immediately reports UNAVAILABLE.
func prepare_shaders(plan_id: String = "entry") -> ShaderWarmupTask:
	var task := ShaderWarmupTask.new()
	if _closed or (_managed and not _shader_current()):
		task._finish("UNAVAILABLE", "INSTANCE_RETIRED")
	elif not _capabilities.has("prepare_shaders"):
		task._finish("UNAVAILABLE", "UNSUPPORTED")
	elif _shader_tasks.size() >= _MAX_PENDING:
		task._finish("FAILED", "BUDGET_EXCEEDED")
	else:
		var source: Variant = _native_host.call("prepare_shaders", plan_id)
		if not source is Object or not is_instance_valid(source) or not source.has_signal("completed") \
				or not source.has_method("is_completed") or not source.has_method("get_result") or not source.has_method("cancel"):
			task._finish("FAILED", "PROVIDER_ERROR")
			return task
		_shader_tasks[task] = source
		task._cancel = _cancel_shader
		task._deadline = Time.get_ticks_msec() + 106000 # Host maximum plus one second for delivery.
		if not _shader_current():
			_cancel_shader(task, "UNAVAILABLE", "INSTANCE_RETIRED")
		elif source.call("is_completed") == true:
			_shader_completed(null, plan_id, task)
		else:
			source.connect("completed", _shader_completed.bind(plan_id, task), CONNECT_ONE_SHOT)
			set_process(true)
	return task

## Check live evidence for the named plan. A partial scene plan never implies entry.
func is_shaders_ready(plan_id: String = "entry") -> bool:
	return not _shader_run(plan_id).is_empty()

func _shader_current() -> bool:
	return _managed and not _closed and is_inside_tree() and not is_queued_for_deletion() \
			and Launch.matches(_native_host, _launch_generation)

func _shader_run(plan_id: String) -> String:
	if not _capabilities.has("prepare_shaders") or not _shader_current():
		return ""
	var run: Variant = _native_host.call("shader_ready_run", plan_id)
	return run if run is String and _shader_current() else ""

func _cancel_shader(task: ShaderWarmupTask, status: String = "CANCELLED", reason: String = "CANCELLED") -> void:
	if not _shader_tasks.has(task):
		return
	var source: Object = _shader_tasks[task]
	_shader_tasks.erase(task)
	if is_instance_valid(source):
		source.call("cancel")
	task._finish(status, reason)

func _shader_completed(_event: Variant, plan_id: String, task: ShaderWarmupTask) -> void:
	if not _shader_tasks.has(task):
		return
	var source: Object = _shader_tasks[task]
	if not _shader_current():
		_shader_tasks.erase(task)
		task._finish("UNAVAILABLE", "INSTANCE_RETIRED")
		return
	var reply: Variant = source.call("get_result") if is_instance_valid(source) else null
	if reply is Dictionary and reply.get("status") == "READY" \
			and ShaderWarmupTask._valid_report(reply.get("snapshot"), plan_id):
		_deliver_shader(plan_id, task, reply.snapshot)
		return
	_shader_tasks.erase(task)
	if reply is Dictionary and reply.get("status") in ["FAILED", "UNAVAILABLE", "CANCELLED"] \
			and reply.get("error") is String:
		task._finish(reply.status, reply.error)
	else:
		task._finish("FAILED", "PROVIDER_ERROR")

func _deliver_shader(plan_id: String, task: ShaderWarmupTask, snapshot: Dictionary) -> void:
	var live := _shader_run(plan_id)
	if live == snapshot.run_id and _shader_runs.get(plan_id) != live:
		# Reserve only the notification. The observer stays cancellable during callbacks.
		_shader_runs[plan_id] = live
		var lifetime := weakref(self)
		shaders_ready.emit(plan_id, snapshot.duplicate(true))
		if lifetime.get_ref() == null or not _shader_tasks.has(task):
			return
		live = _shader_run(plan_id)
	_shader_tasks.erase(task)
	if live == snapshot.run_id:
		task._finish("READY", "", snapshot)
	elif _shader_current():
		task._finish("FAILED", "DEVICE_LOST")
	else:
		task._finish("UNAVAILABLE", "INSTANCE_RETIRED")

func _discover(tree: SceneTree) -> void:
	if Launch.view() != null:
		_managed = true
		_launch_generation = Launch.context().get("generation")
		_configure(Launch.host(), _WebHost.call_json if Launch.context().get("source") == "web" and _WebHost.is_configured() else Callable())
		return
	if _WebHost.is_configured():
		_configure(null, _WebHost.call_json)
	elif Engine.has_singleton("GameWaveHost"):
		_configure(Engine.get_singleton("GameWaveHost"))
	elif OS.has_feature("editor"):
		var provider := tree.root.get_node_or_null("GameWaveLocalHostBridge")
		if provider == null and ResourceLoader.exists(_LOCAL_PROVIDER):
			var provider_script := load(_LOCAL_PROVIDER) as GDScript
			if provider_script != null and provider_script.can_instantiate() and provider_script.get_instance_base_type() == &"Node":
				provider = provider_script.new() as Node
				add_child(provider)
		_configure(provider)

func _configure(native_host: Object, web_call: Callable = Callable()) -> void:
	_native_host = native_host
	_web_call = web_call

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	if _PlayerInput._find_provider() != null:
		_capabilities["input.player"] = 1

	if _managed:
		var methods: Variant = Launch.context().get("capabilities")
		if methods is Dictionary and typeof(methods.get("prepare_shaders")) == TYPE_INT and methods.prepare_shaders == 1 \
				and _shader_current() and _native_host.has_method("prepare_shaders") and _native_host.has_method("shader_ready_run"):
			_capabilities["prepare_shaders"] = 1
		if not _managed_operation_catalog().is_empty(): _capabilities[_EXTENSIONS] = 1
		if not _managed_event_catalog().is_empty(): _capabilities[_HOST_EVENTS] = 1
		if _web_call.is_valid() and (_launch_generation == null or Launch.matches(_native_host, _launch_generation)):
			var web_raw: Variant = _web_call.call("bridge.capabilities", {})
			if web_raw is Dictionary and _is_integer(web_raw.get("major"), 1, 1) \
					and _is_integer(web_raw.get("minor"), 0, _MAX_SAFE_INTEGER) \
					and web_raw.get("capabilities") is Dictionary \
					and _is_integer(web_raw.capabilities.get(_HOST_EVENTS), 1, 1):
				_web_host_events = true
				_capabilities[_HOST_EVENTS] = 1
		var network: Variant = Launch.context().get("event_topics", {}).get("network.observation")
		if network is Dictionary and network.get("version") == 1 and network.get("direction") == "sdk_to_host":
			_capabilities[_NETWORK] = 1
		_channel = _native_host.call("create_event_channel") if is_instance_valid(_native_host) and _native_host.has_method("create_event_channel") else null
		if is_instance_valid(_channel): _channel.connect("event_received", _receive_capability_event)
		return

	var raw: Variant
	if _web_call.is_valid():
		raw = _web_call.call("bridge.capabilities", {})
	elif is_instance_valid(_native_host) and _native_host.has_method(&"host_bridge_capabilities"):
		raw = _native_host.call(&"host_bridge_capabilities")
		# The Native Player publishes the capability map directly.
		if raw is Dictionary and not raw.has("major"):
			raw = {"major": 1, "minor": 0, "capabilities": raw}
	if not raw is Dictionary or not _is_integer(raw.get("major"), 1, 1) \
			or not _is_integer(raw.get("minor"), 0, _MAX_SAFE_INTEGER) or not raw.get("capabilities") is Dictionary:
		return

	_minor = int(raw.minor)
	var advertised: Dictionary = raw.capabilities
	var native_results: bool = is_instance_valid(_native_host) and _native_host.has_signal(&"host_bridge_result")
	if _web_call.is_valid() or (native_results and _native_host.has_method(&"host_bridge_call")):
		for capability: String in [_EXTENSIONS, _HOST_EVENTS, "commerce.product_item"]:
			if _is_integer(advertised.get(capability), 1, 1):
				_capabilities[capability] = 1
	if native_results and (_capabilities.has(_EXTENSIONS) or _capabilities.has(_HOST_EVENTS)):
		_native_host.connect(&"host_bridge_result", _receive_native_result)
	if _is_integer(advertised.get(_NETWORK), 1, 1) and (_web_call.is_valid() \
			or (is_instance_valid(_native_host) and _native_host.has_method(&"host_bridge_report_network"))):
		_capabilities[_NETWORK] = 1
	if _native_host is Node:
		_native_host.tree_exiting.connect(_close)

## Opens independent coin funding for a nonnegative safe integer minimum.
## Eligible means the Host rechecked the actual wallet, never a payment authorization.
func open_cashier(required_coins: Variant) -> EntitlementResult:
	if not _is_integer(required_coins, 0, _MAX_SAFE_INTEGER): return EntitlementResult.new("failed", "INVALID_REQUEST")
	return _entitlement_reply(await call_host("commerce.open_cashier", {"required_coins": required_coins}))

## Internal complete purchase operation. Games keep GameCommerce.purchase(product).
func purchase(request: Dictionary) -> Dictionary:
	var captured := request.duplicate(true)
	var full_item: bool = _capabilities.get("commerce.product_item") == 1
	if _managed and not _web_call.is_valid():
		full_item = Launch.context().get("capabilities", {}).get("commerce_purchase_product_item") == 1
	if _managed and _web_call.is_valid():
		if _closed: return _failure("unavailable", "HOST_CLOSED")
		if not _capabilities.has(_EXTENSIONS): return _failure("unavailable", "UNSUPPORTED")
		var described: Dictionary = await _request("bridge.describe", {})
		if described.get("status") != "ok": return described
		if _closed: return _failure("unavailable", "HOST_CLOSED")
		if not described.data.get("operations") is Dictionary: return _failure("failed", "HOST_ADAPTER_REPLY")
		if not _is_integer(described.data.operations.get("commerce.purchase"), 1, 1): return _failure("unavailable", "UNSUPPORTED")
		full_item = described.data.get("features", {}).get("commerce.product_item") == 1 if described.data.get("features", {}) is Dictionary else false
		return await _call_purchase(captured, full_item, true)
	return await _call_purchase(captured, full_item)

func _call_purchase(request: Dictionary, full_item: bool, managed_web: bool = false) -> Dictionary:
	if not full_item and request.get("product") is Dictionary:
		var quote: Dictionary = {}
		for field: String in ["product_id", "product_version", "current_price_diamonds", "purchasable"]:
			if request.product.has(field): quote[field] = request.product[field]
		request.product = quote
	if managed_web:
		if not _fits_json({"operation": "bridge.invoke", "payload": {"operation": "commerce.purchase", "version": 1, "arguments": request}}, _MAX_EXTENSION_REQUEST_BYTES): return _failure("failed", "INVALID_REQUEST")
		return await _request("bridge.invoke", {"operation": "commerce.purchase", "version": 1, "arguments": request})
	return await call_host("commerce.purchase", request)

func _cancel_purchase(request_id: String) -> void:
	var task: Variant = _purchase_tasks.get(request_id)
	if is_instance_valid(task):
		task.call("cancel")
	elif not _closed:
		# Private compatibility transport cancellation is not an advertised Host method.
		await _request("bridge.invoke", {"operation": "commerce.purchase.cancel", "version": 1, "arguments": {"request_id": request_id}})

## Queries the current checkpoint policy without opening UI or checking purchase funds.
func check_play_access() -> EntitlementResult:
	return _entitlement_reply(await call_host("play.check_access", {"trigger": "checkpoint"}))

## Reads the current Android/iOS Host snapshot without caching or coordinate conversion.
## Success contains status "ok" and data with version, safe_area and device_performance.
## The optional selected_profile identifies the mounted mobile package.
## Supports capability-ABI Hosts and protocol 2 Hosts advertising version 1.
## Web and desktop return UNSUPPORTED_PLATFORM; unsupported Hosts return UNSUPPORTED.
## Subscribe to game.info_changed before reading, and read again on each notification.
func get_mobile_info() -> Dictionary:
	if _closed: return _failure("unavailable", "HOST_CLOSED")
	if not _is_mobile_platform() or _web_call.is_valid() or Launch.context().get("source") == "web":
		return _failure("unavailable", "UNSUPPORTED_PLATFORM")
	var reply := _read_mobile_info(_native_host, _managed, _launch_generation)
	return _failure("unavailable", "HOST_CLOSED") if _closed else reply

# Startup observations can precede bridge readiness. Share the synchronous
# native read without creating a bridge, waiting for a frame or caching data.
static func _read_mobile_info(host: Variant, managed: bool, generation: Variant) -> Dictionary:
	var advertised: Variant
	if managed:
		if not Launch.matches(host, generation): return _failure("unavailable", "HOST_CLOSED")
		var context := Launch.context()
		if context.get("source") == "web": return _failure("unavailable", "UNSUPPORTED_PLATFORM")
		advertised = context.get("capabilities")
	else:
		if not _current_mobile_host(host): return _failure("unavailable", "UNSUPPORTED")
		advertised = host.call("host_bridge_capabilities")
	if not advertised is Dictionary or not _is_integer(advertised.get("get_mobile_info"), 1, 1) \
			or not is_instance_valid(host) or not host.has_method("get_mobile_info"):
		return _failure("unavailable", "UNSUPPORTED")
	var snapshot: Variant = host.call("get_mobile_info")
	if managed:
		if not Launch.matches(host, generation): return _failure("unavailable", "HOST_CLOSED")
	elif not _current_mobile_host(host) or (snapshot is Dictionary and snapshot.is_empty()):
		return _failure("unavailable", "HOST_CLOSED")
	if not snapshot is Dictionary or not _fits_json(snapshot, _MAX_EXTENSION_RESPONSE_BYTES):
		return _failure("failed", "HOST_ADAPTER_REPLY")
	return {"status": "ok", "data": snapshot.duplicate(true)}

static func _current_mobile_host(host: Variant) -> bool:
	if Launch.view() != null or not is_instance_valid(host) or not Engine.has_singleton("GameWaveHost") \
			or Engine.get_singleton("GameWaveHost") != host or not host.has_method("get_protocol") \
			or not host.has_method("host_bridge_capabilities"):
		return false
	return _is_integer(host.call("get_protocol"), 2, 2)

func _is_mobile_platform() -> bool:
	return not OS.has_feature("web") and (OS.has_feature("android") or OS.has_feature("ios"))

func _entitlement_reply(reply: Dictionary) -> EntitlementResult:
	if reply.get("status") != "ok": return EntitlementResult.new(reply.status, str(reply.get("reason", "HOST_ADAPTER_REPLY")))
	var data: Variant = reply.get("data")
	if not data is Dictionary: return EntitlementResult.new("failed", "HOST_ADAPTER_REPLY")
	for key: Variant in data:
		if key not in ["status", "reason"]: return EntitlementResult.new("failed", "HOST_ADAPTER_REPLY")
	if data.get("status") not in _STATUSES or (data.has("reason") and (not data.reason is String or data.reason.length() > 128)): return EntitlementResult.new("failed", "HOST_ADAPTER_REPLY")
	return EntitlementResult.new(data.status, str(data.get("reason", "")))

## Queries the current host for extension operation versions. An unavailable
## catalog returns an empty dictionary.
func list_host_operations() -> Dictionary:
	if _managed: return _managed_operation_catalog()
	return await _list_extension_catalog(_EXTENSIONS, "operations")

## Queries the current host for independently published event versions.
## An unavailable catalog returns an empty dictionary.
func list_host_events() -> Dictionary:
	if _managed:
		if not (_web_call.is_valid() and _web_host_events):
			return _managed_event_catalog()
		if _closed or not Launch.matches(_native_host, _launch_generation):
			return {}
		_event_catalog_query += 1
		var managed_query := _event_catalog_query
		var web_catalog := await _list_extension_catalog(_HOST_EVENTS, "events", managed_query)
		if _closed or not Launch.matches(_native_host, _launch_generation):
			return {}
		var merged := web_catalog.duplicate()
		merged.merge(_managed_event_catalog(), true)
		return merged
	_event_catalog_query += 1
	var query := _event_catalog_query
	return await _list_extension_catalog(_HOST_EVENTS, "events", query)

## Reserve a callback and discover supported events internally when needed.
## A positive ID may await discovery; unsupported events never receive callbacks.
## Returns zero on immediate refusal. Unsubscribe also cancels queued registration.
func subscribe(event_name: String, handler: Callable, event_version: int = 1) -> int:
	if _managed:
		if _managed_event_catalog().get(event_name) == event_version or not (_web_call.is_valid() and _web_host_events):
			return _subscribe_capability(event_name, handler, event_version)
		if not Launch.matches(_native_host, _launch_generation):
			return 0
	if _closed or not _capabilities.has(_HOST_EVENTS) or not _valid_name(event_name) or not _is_integer(event_version, 1, _MAX_OPERATION_VERSION) or not handler.is_valid() or (_event_catalog_known and _event_catalog.get(event_name) != event_version):
		return 0
	_notification_topics()
	var topics: Dictionary = {}
	for id: int in _subscriptions:
		if _managed_subscriptions.has(id): continue
		var registered: Subscription = _subscriptions[id]
		topics[registered.event_name] = registered.event_version
	if _subscriptions.size() >= _MAX_SUBSCRIPTIONS:
		return 0
	if topics.has(event_name):
		if topics[event_name] != event_version:
			return 0
	elif topics.size() >= _MAX_EVENT_TOPICS:
		return 0
	var id := _next_subscription_id
	_next_subscription_id += 1
	var subscription := Subscription.new()
	subscription.event_name = event_name
	subscription.event_version = event_version
	subscription.handler = handler
	_subscriptions[id] = subscription
	set_process(true)
	return id

## Stops a subscription immediately. Returns true when the ID was active.
func unsubscribe(subscription_id: int) -> bool:
	# Revoke before entering native code: unsubscribe may synchronously reenter.
	var removed := _subscriptions.erase(subscription_id)
	if _managed and _managed_subscriptions.has(subscription_id):
		var native_id := _managed_subscriptions[subscription_id].subscription_id
		_managed_subscriptions.erase(subscription_id)
		if not native_id.is_empty() and is_instance_valid(_channel): _channel.call("unsubscribe", native_id)
	return removed

func _list_extension_catalog(capability: String, field: String, query: int = 0) -> Dictionary:
	if _closed or not _capabilities.has(capability):
		return {}
	if _managed and not Launch.matches(_native_host, _launch_generation):
		return {}
	var result: Dictionary = await _request("bridge.describe", {})
	if _managed and not Launch.matches(_native_host, _launch_generation):
		return {}
	if result.status == "unavailable" and result.get("reason") == "UNSUPPORTED":
		if field == "events" and not _closed and query > _event_catalog_applied_query:
			_event_catalog_applied_query = query
			_event_catalog = {}
			_event_catalog_known = true
		return {}
	if result.status != "ok":
		return {}
	var catalog: Dictionary = {}
	var raw_field: Variant = result.data.get(field)
	if raw_field is Dictionary:
		for name: Variant in raw_field:
			var version_number: Variant = raw_field[name]
			if name is String and _valid_name(name) and _is_integer(version_number, 1, _MAX_OPERATION_VERSION):
				catalog[name] = int(version_number)
	if field == "events" and not _closed and query > _event_catalog_applied_query:
		_event_catalog_applied_query = query
		_event_catalog = catalog.duplicate()
		_event_catalog_known = true
	return catalog

## Calls a versioned host extension with a JSON object. The result contains
## status and either data or a machine-readable reason. Use the live catalog
## to select a version supported by both the game and the host.
func call_host(operation: String, arguments: Dictionary = {}, version_number: int = 1) -> Dictionary:
	if _managed:
		# Only older Web bundles need the extension bridge. Never replay a dispatched dialog.
		if operation != "commerce.open_plus_membership" or not _web_call.is_valid() or _managed_operation_catalog().has(operation):
			return await _call_capability(operation, arguments, version_number)
		if not Launch.matches(_native_host, _launch_generation): return _failure("unavailable", "HOST_CLOSED")
		if version_number != 1: return _failure("unavailable", "UNSUPPORTED")
		if not arguments.is_empty(): return _failure("failed", "INVALID_REQUEST")
	if _closed:
		return _failure("unavailable", "HOST_CLOSED")
	if not _capabilities.has(_EXTENSIONS):
		return _failure("unavailable", "UNSUPPORTED")
	var payload := {"operation": operation, "version": version_number, "arguments": arguments}
	if not _valid_name(operation) or not _is_integer(version_number, 1, _MAX_OPERATION_VERSION) \
			or not _fits_json({"operation": "bridge.invoke", "payload": payload}, _MAX_EXTENSION_REQUEST_BYTES):
		return _failure("failed", "INVALID_REQUEST")
	return await _request("bridge.invoke", payload)

func _request(operation: String, payload: Dictionary) -> Variant:
	var busy_reason := "HOST_BUSY"
	if _pending.size() >= _MAX_PENDING:
		return _failure("failed", busy_reason)

	var request_id := _RandomBytes.hex(16)
	if request_id.length() != 32 or _pending.has(request_id):
		return _failure("failed", "HOST_ADAPTER_REPLY")
	var slot := Request.new()
	slot.operation = operation
	slot.deadline = 0 if operation == "bridge.invoke" and _awaits_commerce_ui(str(payload.get("operation", ""))) else Time.get_ticks_msec() + _CALL_TIMEOUT_MS
	_pending[request_id] = slot
	if _web_call.is_valid():
		var response: Dictionary = _web_call.call(operation, payload)
		var handle: Variant = response.get("handle")
		if response.get("status") == "ACCEPTED" and handle is String and not handle.is_empty() and handle.length() <= 128:
			slot.handle = handle
		else:
			_finish_reply(request_id, response)
	elif is_instance_valid(_native_host):
		var error: int = _native_host.call(&"host_bridge_call", request_id, operation, payload)
		match error:
			OK: pass
			ERR_UNAVAILABLE: _complete(request_id, _failure("unavailable", "UNSUPPORTED"))
			ERR_BUSY: _complete(request_id, _failure("failed", busy_reason))
			_: _complete(request_id, _failure("failed", "HOST_ADAPTER_REPLY"))
	else:
		_close()
	if slot.result != null:
		return slot.result
	set_process(true)
	return await slot.completed

# A Web Host qualifies its own launch before the SDK can drop a refused
# generation. A missing or older bridge cannot confirm this request.
func _confirm_world_retry(shard: String, epoch: int) -> bool:
	if _closed or not _web_call.is_valid() or shard.is_empty() or epoch < 1: return false
	if _managed and not Launch.matches(_native_host, _launch_generation): return false
	var description: Dictionary = await _request("bridge.describe", {})
	var operations: Variant = description.get("data", {}).get("operations")
	if _closed or description.get("status") != "ok" or not operations is Dictionary \
			or not _is_integer(operations.get("game.confirm_world_retry"), 1, 1): return false
	if _managed and not Launch.matches(_native_host, _launch_generation): return false
	var response: Dictionary = await _request("bridge.invoke", {"operation": "game.confirm_world_retry", "version": 1,
		"arguments": {"world_shard_id": shard, "expected_runtime_epoch": epoch}})
	return not _closed and (not _managed or Launch.matches(_native_host, _launch_generation)) \
		and response.get("status") == "ok" and response.get("data") == {"allowed": true}

# Re-entry may fail before READY. Use a separate optional notification so
# existing connection consumers keep their exact v1 schema and ordering.
func _report_relaunch_required(current: Callable) -> void:
	if _closed or not current.is_valid() or not current.call(): return
	if _managed:
		if not Launch.matches(_native_host, _launch_generation): return
		var topics: Variant = Launch.context().get("event_topics")
		if topics is Dictionary and topics.has(_RELAUNCH):
			var topic: Variant = topics[_RELAUNCH]
			if topic is Dictionary and topic.get("direction") == "sdk_to_host" and _is_integer(topic.get("version"), 1, 1) \
					and is_instance_valid(_channel) and _channel.has_method("notify"):
				_relaunch_sequence += 1
				_channel.call("notify", _RELAUNCH, {"sequence": _relaunch_sequence})
			return
		if not _web_call.is_valid(): return
	elif not _capabilities.has(_EXTENSIONS): return
	var reply: Dictionary = await _request("bridge.describe", {})
	if _closed or not current.is_valid() or not current.call() or reply.get("status") != "ok": return
	if _managed and not Launch.matches(_native_host, _launch_generation): return
	var operations: Variant = reply.data.get("operations")
	if not operations is Dictionary or not _is_integer(operations.get(_RELAUNCH), 1, 1): return
	_relaunch_sequence += 1
	await _request("bridge.invoke", {"operation": _RELAUNCH, "version": 1, "arguments": {"sequence": _relaunch_sequence}})

# Versioned Host observation, not a gameplay command. No ticket, account,
# endpoint or untrusted error text crosses this boundary.
func _report_connection(state: String) -> void:
	if _closed or state not in ["connected", "reconnecting", "disconnected", "left"]: return
	if _managed:
		if not Launch.matches(_native_host, _launch_generation): return
		var topics: Variant = Launch.context().get("event_topics")
		if topics is Dictionary and topics.has(_CONNECTION):
			var topic: Variant = topics[_CONNECTION]
			if topic is Dictionary and topic.get("direction") == "sdk_to_host" and _is_integer(topic.get("version"), 1, 1) \
					and is_instance_valid(_channel) and _channel.has_method("notify"):
				_connection_sequence += 1
				_channel.call("notify", _CONNECTION, {"sequence": _connection_sequence, "state": state})
			return
		# Web's fixed import already supports private extension operations.
		# Never fall back to deprecated Native methods on a capability launch.
		if not _web_call.is_valid(): return
	elif not _capabilities.has(_EXTENSIONS): return
	if _connection_version == 0: return
	if _connection_pending.size() == 4: _connection_pending.pop_front()
	_connection_pending.append(state)
	if _connection_sending: return
	_connection_sending = true
	await _send_connection()
	_connection_sending = false

# One request in flight and at most four recent transitions, including a
# quick disconnect and rejoin while the initial discovery reply is pending.
func _send_connection() -> void:
	if _connection_version < 0:
		var reply: Dictionary = await _request("bridge.describe", {})
		if reply.get("status") != "ok":
			_connection_pending.clear()
			return
		var operations: Variant = reply.data.get("operations")
		if not operations is Dictionary or not _is_integer(operations.get(_CONNECTION), 1, 1):
			_connection_version = 0
			_connection_pending.clear()
			return
		_connection_version = 1
	while _connection_version == 1 and not _closed and not _connection_pending.is_empty():
		if _managed and not Launch.matches(_native_host, _launch_generation): return
		_connection_sequence += 1
		var snapshot := {"sequence": _connection_sequence, "state": _connection_pending.pop_front()}
		await _request("bridge.invoke", {"operation": _CONNECTION, "version": 1, "arguments": snapshot})

## Offers the latest RTT for the active connection at most once per second.
## The sample uses connection_epoch, source, rtt_ms and sample_age_ms. Invalid,
## stale and unsupported samples are dropped without waiting for the host.
func report_network(sample: Dictionary) -> void:
	if not _can_report_network():
		return
	var epoch: Variant = sample.get("connection_epoch")
	var source: Variant = sample.get("source")
	var rtt: Variant = sample.get("rtt_ms")
	var age: Variant = sample.get("sample_age_ms")
	if not _is_integer(epoch, 0, _MAX_SAFE_INTEGER) or source not in ["enet", "webrtc_probe"] \
			or not (rtt is int or rtt is float) or not is_finite(rtt) or rtt < 0 or rtt > 60000 \
			or not _is_integer(age, 0, 10000):
		return
	var now := Time.get_ticks_msec()
	if epoch < _connection_epoch or (epoch == _connection_epoch and now - _last_sample_ms < 1000):
		return
	_connection_epoch = int(epoch)
	_last_sample_ms = now
	var payload := {"connection_epoch": int(epoch), "source": source, "rtt_ms": rtt, "sample_age_ms": int(age)}
	if _managed:
		if is_instance_valid(_channel) and Launch.matches(_native_host, _launch_generation): _channel.call("notify", "network.observation", payload)
	elif _web_call.is_valid():
		_web_call.call("telemetry.report_network", payload)
	elif is_instance_valid(_native_host):
		_native_host.call(&"host_bridge_report_network", payload)

func _can_report_network() -> bool:
	return not _closed and _capabilities.has(_NETWORK)

func _next_network_epoch() -> int:
	return _connection_epoch + 1

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if not _shader_tasks.is_empty() and now >= _shader_check_at:
		_shader_check_at = now + _POLL_MS
		if not _shader_current():
			_close()
			return
		for task: ShaderWarmupTask in _shader_tasks.keys():
			if now >= task._deadline:
				_cancel_shader(task, "FAILED", "TIMEOUT")
				if not is_instance_valid(self) or _closed:
					return
	var has_retry := _managed and _has_capability_retry()
	if _managed and not has_retry and (not _web_call.is_valid() or (_pending.is_empty() and _subscriptions.size() <= _managed_subscriptions.size())):
		set_process(not _shader_tasks.is_empty())
		return
	if not has_retry and now - _last_poll_ms < _POLL_MS:
		return
	if _managed and _launch_generation != null and not Launch.matches(_native_host, _launch_generation):
		_close()
		return
	if _managed:
		var lifetime := weakref(self)
		_retry_capability_subscriptions(now)
		if lifetime.get_ref() == null: return
		var has_web_subs_after_retry := _subscriptions.size() > _managed_subscriptions.size()
		if not _web_call.is_valid() or (_pending.is_empty() and not has_web_subs_after_retry):
			set_process(not _shader_tasks.is_empty() or _has_capability_retry())
			return
	if now - _last_poll_ms < _POLL_MS:
		return
	_last_poll_ms = now
	if not _web_call.is_valid() and not is_instance_valid(_native_host):
		_close()
		return
	for request_id: String in _pending.keys():
		var slot := _pending.get(request_id) as Request
		if slot == null or slot.delivering:
			continue
		if slot.deadline > 0 and now >= slot.deadline:
			_complete(request_id, _failure("failed", "HOST_TIMEOUT"))
		elif not slot.handle.is_empty():
			var response: Dictionary = _web_call.call("operation.poll", {"handle": slot.handle})
			match response.get("status"):
				"PENDING":
					pass
				"COMPLETED":
					_finish_reply(request_id, response.get("result"))
				_:
					_finish_reply(request_id, response)
	var has_web_subs := _subscriptions.size() > _managed_subscriptions.size()
	if not _closed and (not _managed or (_web_call.is_valid() and _web_host_events)):
		if has_web_subs and not _event_catalog_known and not _event_catalog_refresh and now - _last_catalog_poll_ms >= 3000:
			_refresh_event_catalog()
		if has_web_subs:
			_poll_notifications(now)
	if _pending.is_empty() and (not _has_capability_retry() and not has_web_subs if _managed else _subscriptions.is_empty()):
		set_process(not _shader_tasks.is_empty())

func _refresh_event_catalog() -> void:
	_event_catalog_refresh = true
	_last_catalog_poll_ms = Time.get_ticks_msec()
	await list_host_events()
	_event_catalog_refresh = false

func _notification_topics() -> Dictionary:
	var topics: Dictionary = {}
	for id: int in _subscriptions.keys():
		if _managed_subscriptions.has(id): continue
		var subscription: Subscription = _subscriptions[id]
		if subscription.handler.is_valid():
			if _event_catalog.get(subscription.event_name) == subscription.event_version:
				topics[subscription.event_name] = subscription.event_version
		else:
			_subscriptions.erase(id)
	return topics

func _poll_notifications(now: int) -> void:
	if _subscriptions.size() <= _managed_subscriptions.size() or _event_poll_in_flight or now - _last_event_poll_ms < _EVENT_POLL_MS:
		return
	var topics := _notification_topics()
	if topics.is_empty():
		return
	# A reply can only target subscriptions present when this request started.
	var subscription_ids: Array[int] = []
	for id: int in _subscriptions:
		if _managed_subscriptions.has(id): continue
		var registered: Subscription = _subscriptions[id]
		if topics.get(registered.event_name) == registered.event_version: subscription_ids.append(id)
	_event_poll_in_flight = true
	_last_event_poll_ms = Time.get_ticks_msec()
	var result: Dictionary = await _request(_EVENT_POLL, {"topics": topics})
	if not _closed and (not _managed or Launch.matches(_native_host, _launch_generation)) and result.status == "ok":
		_deliver_notifications(result.data.get("notifications"), subscription_ids)
	_event_poll_in_flight = false

func _deliver_notifications(notifications: Variant, subscription_ids: Array) -> void:
	if not notifications is Array or notifications.size() > _MAX_NOTIFICATIONS:
		return
	for notice: Variant in notifications:
		if not notice is Dictionary or not notice.get("name") is String or not _valid_name(notice.name) \
				or not _is_integer(notice.get("version"), 1, _MAX_OPERATION_VERSION) \
				or not notice.get("payload") is Dictionary or not _fits_json(notice, _MAX_NOTIFICATION_BYTES):
			continue
		for id: int in subscription_ids:
			if _managed_subscriptions.has(id): continue
			var subscription := _subscriptions.get(id) as Subscription
			if subscription != null and subscription.handler.is_valid() \
					and subscription.event_name == notice.name and subscription.event_version == int(notice.version) \
					and _event_catalog.get(subscription.event_name) == subscription.event_version:
				subscription.handler.call(notice.payload.duplicate(true))

func _receive_native_result(message: Dictionary) -> void:
	var request_id: Variant = message.get("request_id")
	if request_id is String:
		_finish_reply(request_id, message.get("result"))

func _finish_reply(request_id: String, raw: Variant) -> void:
	var slot := _pending.get(request_id) as Request
	if slot == null or slot.delivering:
		return
	if _is_closed_reply(raw):
		_close()
		return
	var result := _decode_extension_result(raw)
	if slot.operation == _EVENT_POLL:
		_complete(request_id, result)
		return
	slot.delivering = true
	for event: Dictionary in result.get("events", []):
		if _closed:
			break
		host_event.emit(event.name, event.payload.duplicate(true))
	_complete(request_id, result)

func _complete(request_id: String, result: Variant) -> void:
	var slot := _pending.get(request_id) as Request
	if slot == null:
		return
	_pending.erase(request_id)
	slot.result = result
	slot.completed.emit(result)

func _close() -> void:
	if _closed:
		return
	_closed = true
	_shader_runs.clear()
	for shader: ShaderWarmupTask in _shader_tasks.keys():
		_cancel_shader(shader, "UNAVAILABLE", "INSTANCE_RETIRED")
	_connection_pending.clear()
	for task: Variant in _managed_tasks:
		if is_instance_valid(task): task.call("cancel")
	_managed_tasks.clear()
	_managed_subscriptions.clear()
	_managed_startup_events.clear()
	if is_instance_valid(_channel): _channel.call("close")
	_channel = null
	_capabilities.clear()
	_web_host_events = false
	_event_catalog.clear()
	_event_catalog_applied_query = 0
	_event_catalog_known = false
	_event_catalog_refresh = false
	_event_poll_in_flight = false
	_subscriptions.clear()
	set_process(false)
	if is_instance_valid(_native_host) and _native_host.has_signal(&"host_bridge_result") \
			and _native_host.is_connected(&"host_bridge_result", _receive_native_result):
		_native_host.disconnect(&"host_bridge_result", _receive_native_result)
	for request_id: String in _pending.keys():
		_complete(request_id, _failure("unavailable", "HOST_CLOSED"))

func _exit_tree() -> void:
	_close()

static func _valid_name(name: String) -> bool:
	if name.is_empty() or name.length() > 96:
		return false
	for character: int in name.to_utf8_buffer():
		if not ((character >= 65 and character <= 90) or (character >= 97 and character <= 122) \
				or (character >= 48 and character <= 57) or character in [45, 46, 58, 95]):
			return false
	return true

static func _is_integer(value: Variant, min_value: int, max_value: int) -> bool:
	if value is int:
		return value >= min_value and value <= max_value
	return value is float and is_finite(value) and value >= min_value and value <= max_value and value == floorf(value)

static func _is_closed_reply(raw: Variant) -> bool:
	return raw is Dictionary and (raw.get("reason") in ["INSTANCE_RETIRED", "HOST_CLOSED"] \
			or raw.get("error") in ["INSTANCE_RETIRED", "HOST_CLOSED", "WEB_HOST_UNAVAILABLE"])

static func _failure(status: String, reason: String) -> Dictionary:
	return {"status": status, "reason": reason}

static func _decode_extension_result(raw: Variant) -> Dictionary:
	var invalid := {"status": "failed", "reason": "HOST_ADAPTER_REPLY"}
	if not raw is Dictionary or not _fits_json(raw, _MAX_EXTENSION_RESPONSE_BYTES):
		return invalid
	var status: Variant = raw.get("status")
	if status == "ok" and raw.get("data") is Dictionary:
		var events: Variant = raw.get("events", [])
		if not events is Array or events.size() > _MAX_EXTENSION_EVENTS:
			return invalid
		for event: Variant in events:
			if not event is Dictionary or not event.get("name") is String or not _valid_name(event.name) \
					or not event.get("payload") is Dictionary:
				return invalid
		return raw.duplicate(true)
	if status in ["unavailable", "failed"] and raw.get("reason") is String and _valid_name(raw.reason):
		return {"status": status, "reason": raw.reason}
	if status == "UNSUPPORTED":
		return {"status": "unavailable", "reason": "UNSUPPORTED"}
	return invalid

static func _fits_json(value: Dictionary, byte_limit: int) -> bool:
	# Every value occupies at least one byte. This also bounds traversal of cyclic
	# or deeply nested game-owned containers before calling the JSON serializer.
	var remaining := byte_limit
	var values: Array = [value]
	while not values.is_empty():
		remaining -= 1
		var item: Variant = values.pop_back()
		if item is Dictionary:
			var next_count: int = item.size() + values.size()
			if next_count > remaining:
				return false
			for key: Variant in item:
				if not key is String:
					return false
				remaining -= key.length()
				if next_count > remaining:
					return false
				values.append(item[key])
		elif item is Array:
			if item.size() + values.size() > remaining:
				return false
			values.append_array(item)
		elif item is String:
			remaining -= item.length()
			if remaining < values.size():
				return false
		elif item != null and not (item is int or item is bool or (item is float and is_finite(item))):
			return false
	return JSON.stringify(value).to_utf8_buffer().size() <= byte_limit

# Human interaction is bounded by caller/launch lifetime, not elapsed UI time.
static func _awaits_commerce_ui(operation: String) -> bool:
	return operation in ["commerce.purchase", "commerce.open_cashier", "commerce.open_plus_membership", "play.check_access"]

# Public UI operation names resolve locally to their fixed capability factories.
func _call_capability(operation: String, arguments: Dictionary, version_number: int) -> Dictionary:
	if _closed or not Launch.matches(_native_host, _launch_generation): return _failure("unavailable", "HOST_CLOSED")
	if version_number != 1 or _managed_operation_catalog().get(operation) != 1: return _failure("unavailable", "UNSUPPORTED")
	if _managed_tasks.size() >= _MAX_PENDING: return _failure("failed", "HOST_BUSY")
	var task: Variant = null
	match operation:
		"commerce.open_cashier":
			if arguments.size() != 1 or not _is_integer(arguments.get("required_coins"), 0, _MAX_SAFE_INTEGER): return _failure("failed", "INVALID_REQUEST")
			task = _native_host.call("commerce_open_cashier", arguments.required_coins)
		"commerce.purchase":
			if not _fits_json(arguments, _MAX_EXTENSION_REQUEST_BYTES) or not arguments.get("request_id") is String: return _failure("failed", "INVALID_REQUEST")
			task = _native_host.call("commerce_purchase", arguments.duplicate(true))
		"commerce.open_plus_membership":
			if not arguments.is_empty(): return _failure("failed", "INVALID_REQUEST")
			task = _native_host.call("commerce_open_plus_membership")
		"play.check_access":
			if arguments != {"trigger": "checkpoint"}: return _failure("failed", "INVALID_REQUEST")
			task = _native_host.call("play_check_access")
		_: return _failure("unavailable", "UNSUPPORTED")
	if not is_instance_valid(task) or not task.has_method("is_completed") or not task.has_method("get_result") or not task.has_method("cancel"):
		return _failure("failed", "HOST_ADAPTER_REPLY")
	if operation == "commerce.purchase": _purchase_tasks[arguments.request_id] = task
	_managed_tasks.append(task)
	var deadline := 0 if _awaits_commerce_ui(operation) else Time.get_ticks_msec() + _CALL_TIMEOUT_MS
	while is_instance_valid(task) and not task.call("is_completed") and not _closed and is_inside_tree() and Launch.matches(_native_host, _launch_generation) and (deadline == 0 or Time.get_ticks_msec() < deadline):
		await get_tree().process_frame
	_managed_tasks.erase(task)
	if operation == "commerce.purchase": _purchase_tasks.erase(arguments.request_id)
	if _closed or not Launch.matches(_native_host, _launch_generation):
		if is_instance_valid(task): task.call("cancel")
		return _failure("unavailable", "HOST_CLOSED")
	if not is_instance_valid(task):
		return _failure("unavailable", "HOST_CLOSED")
	if not task.call("is_completed"):
		task.call("cancel")
		return _failure("failed", "HOST_TIMEOUT")
	var reply: Variant = task.call("get_result")
	if reply is Dictionary and reply.get("status") in ["ok", "cancelled", "failed", "unavailable"] and _fits_json(reply, _MAX_EXTENSION_RESPONSE_BYTES):
		return reply.duplicate(true)
	return _failure("failed", "HOST_ADAPTER_REPLY")

func _managed_event_catalog() -> Dictionary:
	var result := {}
	if _closed or not Launch.matches(_native_host, _launch_generation): return result
	var topics: Dictionary = Launch.context().get("event_topics", {})
	for topic: String in topics:
		var metadata: Variant = topics[topic]
		if metadata is Dictionary and metadata.get("direction") == "host_to_sdk" and metadata.get("version") == 1:
			result[topic] = 1
	return result

func _subscribe_capability(topic: String, handler: Callable, event_version: int) -> int:
	if not handler.is_valid() or _managed_event_catalog().get(topic) != event_version or _subscriptions.size() >= _MAX_SUBSCRIPTIONS or not is_instance_valid(_channel): return 0
	if _managed_subscribing: return 0
	var channel: Variant = _channel
	var generation: Variant = _launch_generation
	var lifetime := weakref(self)
	var reply := _begin_capability_subscription(topic, event_version)
	if lifetime.get_ref() == null:
		_release_capability_reply(channel, reply, event_version, generation)
		return 0
	if not _valid_capability_subscription(reply, event_version) or _closed or not Launch.matches(_native_host, _launch_generation):
		_release_capability_reply(channel, reply, event_version, generation)
		_drain_capability_startup()
		return 0
	var id := _next_subscription_id
	_next_subscription_id += 1
	var entry := Subscription.new()
	entry.event_name = topic
	entry.event_version = event_version
	entry.handler = handler
	_subscriptions[id] = entry
	var state := CapabilitySubscription.new()
	state.subscription_id = reply.subscription_id
	state.sequence = int(reply.sequence)
	_managed_subscriptions[id] = state
	_drain_capability_startup()
	return id

func _receive_capability_event(event: Dictionary) -> void:
	if _closed or _managed_overflow or is_queued_for_deletion() or not Launch.matches(_native_host, _launch_generation) or event.get("generation") != _launch_generation or not event.get("payload") is Dictionary: return
	if _managed_subscribing or _managed_snapshot_delivery:
		if _managed_startup_events.size() < 32: _managed_startup_events.append(event.duplicate(true))
		else: _managed_overflow = true
		return
	var lifetime := weakref(self)
	for id: int in _managed_subscriptions.keys():
		var state: CapabilitySubscription = _managed_subscriptions.get(id)
		if state == null or state.subscription_id.is_empty() or _closed or not is_instance_valid(_channel): continue
		var entry: Subscription = _subscriptions.get(id)
		if entry == null or event.get("subscription_id") != state.subscription_id or event.get("topic") != entry.event_name or event.get("version") != entry.event_version or not _is_integer(event.get("sequence"), 0, _MAX_SAFE_INTEGER) or event.sequence <= state.sequence: continue
		if event.sequence != state.sequence + 1:
			var retired := _detach_capability_subscription(entry, state)
			_channel.call("unsubscribe", retired)
			if lifetime.get_ref() == null: return
			continue
		state.sequence = event.sequence
		if entry.handler.is_valid(): entry.handler.call(event.payload.duplicate(true))
		if lifetime.get_ref() == null: return

func _managed_operation_catalog() -> Dictionary:
	var result := {}
	if _closed or not Launch.matches(_native_host, _launch_generation): return result
	var advertised: Dictionary = Launch.context().get("capabilities", {})
	for entry: Array in [["commerce.open_cashier", "commerce_open_cashier"], ["commerce.purchase", "commerce_purchase"], ["play.check_access", "play_check_access"]]:
		if advertised.get(entry[1]) == 1: result[entry[0]] = 1
	if advertised.get("commerce_open_plus_membership") == 1 and _native_host.has_method("commerce_open_plus_membership"):
		result["commerce.open_plus_membership"] = 1
	return result

func _resnapshot_capability_subscriptions() -> void:
	# The buffer is shared. Revoke every affected ID before the first native
	# unsubscribe can synchronously emit an event for a different listener.
	var retired: Array[String] = []
	for id: int in _managed_subscriptions:
		var state: CapabilitySubscription = _managed_subscriptions[id]
		if not state.subscription_id.is_empty():
			retired.append(_detach_capability_subscription(_subscriptions[id], state))
	var lifetime := weakref(self)
	for native_id: String in retired:
		if _closed or not is_instance_valid(_channel): return
		_channel.call("unsubscribe", native_id)
		if lifetime.get_ref() == null: return

func _capability_registration_current(id: int, entry: Subscription, state: CapabilitySubscription) -> bool:
	return not _closed and not is_queued_for_deletion() and Launch.matches(_native_host, _launch_generation) and is_instance_valid(_channel) \
		and _subscriptions.get(id) == entry and _managed_subscriptions.get(id) == state and entry.handler.is_valid()

func _detach_capability_subscription(entry: Subscription, state: CapabilitySubscription) -> String:
	var native_id := state.subscription_id
	state.subscription_id = ""
	if state.retry_attempts > 0:
		# A gap or overflow during replacement consumes this attempt too.
		_back_off_capability_retry(entry, state)
	else:
		state.retry_at_ms = Time.get_ticks_msec()
		set_process(true)
	return native_id

func _has_capability_retry() -> bool:
	for state: CapabilitySubscription in _managed_subscriptions.values():
		if state.retry_at_ms >= 0: return true
	return false

func _retry_capability_subscriptions(now: int) -> void:
	if _managed_subscribing or _managed_snapshot_delivery: return
	# At most one native retry per process callback; each scan is bounded by 64.
	for id: int in _managed_subscriptions.keys():
		var state: CapabilitySubscription = _managed_subscriptions.get(id)
		var entry: Subscription = _subscriptions.get(id)
		if state == null or state.retry_at_ms < 0 or now < state.retry_at_ms: continue
		if entry == null or not entry.handler.is_valid():
			unsubscribe(id)
			continue
		if _capability_registration_current(id, entry, state): _recover_capability_subscription(id, entry, state)
		return

func _recover_capability_subscription(id: int, entry: Subscription, state: CapabilitySubscription) -> void:
	if _managed_subscribing or not _capability_registration_current(id, entry, state): return
	var channel: Variant = _channel
	var generation: Variant = _launch_generation
	var lifetime := weakref(self)
	state.retry_attempts += 1
	var reply := _begin_capability_subscription(entry.event_name, entry.event_version)
	if lifetime.get_ref() == null:
		_release_capability_reply(channel, reply, entry.event_version, generation)
		return
	if not _capability_registration_current(id, entry, state) or not is_instance_valid(channel) or not is_instance_valid(_channel) or _channel != channel:
		_release_capability_reply(channel, reply, entry.event_version, generation)
	elif _valid_capability_subscription(reply, entry.event_version):
		state.subscription_id = reply.subscription_id
		state.sequence = int(reply.sequence)
		state.retry_at_ms = -1
		# A callback may unsubscribe, close, or receive another native event.
		# Keep those events buffered until the fresh baseline has been delivered.
		if not _managed_overflow:
			_managed_snapshot_delivery = true
			entry.handler.call(reply.snapshot.duplicate(true))
			if lifetime.get_ref() == null or is_queued_for_deletion(): return
			_managed_snapshot_delivery = false
	else:
		_back_off_capability_retry(entry, state)
	if lifetime.get_ref() != null: _drain_capability_startup()
	if not state.subscription_id.is_empty():
		state.retry_attempts = 0
		state.retry_delay_ms = _SUBSCRIPTION_RETRY_MS

func _back_off_capability_retry(entry: Subscription, state: CapabilitySubscription) -> void:
	if state.retry_attempts >= _SUBSCRIPTION_RETRY_LIMIT:
		state.retry_at_ms = -1
		state.recovery_exhausted = true
		_Log.event(_Log.Level.WARN, "host", {"event": "gamewave.host_subscription_recovery",
			"stage": "stopped", "reason": "retry_exhausted", "topic": entry.event_name,
			"attempts": state.retry_attempts})
	else:
		state.retry_at_ms = Time.get_ticks_msec() + state.retry_delay_ms
		state.retry_delay_ms = mini(state.retry_delay_ms * 2, _SUBSCRIPTION_MAX_RETRY_MS)

static func _release_capability_reply(channel: Variant, reply: Dictionary, version_number: int, generation: Variant) -> void:
	if is_instance_valid(channel) and _valid_capability_reply(reply, version_number, generation):
		channel.call("unsubscribe", reply.subscription_id)

func _begin_capability_subscription(topic: String, event_version: int) -> Dictionary:
	_managed_subscribing = true
	var lifetime := weakref(self)
	var reply: Variant = _channel.call("subscribe", topic, event_version)
	if lifetime.get_ref() != null: _managed_subscribing = false
	return reply if reply is Dictionary else {}

func _valid_capability_subscription(reply: Dictionary, event_version: int) -> bool:
	return _valid_capability_reply(reply, event_version, _launch_generation)

static func _valid_capability_reply(reply: Dictionary, event_version: int, generation: Variant) -> bool:
	return reply.get("ok") == true and reply.get("generation") == generation and reply.get("version") == event_version and reply.get("subscription_id") is String and not reply.subscription_id.is_empty() and _is_integer(reply.get("sequence"), 0, _MAX_SAFE_INTEGER) and reply.get("snapshot") is Dictionary

func _drain_capability_startup() -> void:
	if _managed_overflow:
		_managed_overflow = false
		_managed_startup_events.clear()
		_resnapshot_capability_subscriptions()
		return
	if _managed_draining or _managed_snapshot_delivery: return
	_managed_draining = true
	var lifetime := weakref(self)
	var early := _managed_startup_events.duplicate()
	_managed_startup_events.clear()
	for event: Dictionary in early:
		_receive_capability_event(event)
		if lifetime.get_ref() == null: return
	_managed_draining = false
	if not _managed_startup_events.is_empty() and not _closed: _drain_capability_startup.call_deferred()
