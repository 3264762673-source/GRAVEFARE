extends RefCounted
const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")

## Internal, single-use socket owner. Worker code never touches a Node or packet.
const REGISTRY_KEY := &"platform_sdk_server_startup_socket"
const BUFFER_BYTES := 262144
const HEARTBEAT_SECONDS := 15.0

class Transfer extends RefCounted:
	var peer: WebSocketPeer
	var error: Error = OK

class Worker extends RefCounted:
	var url := ""
	var tls: TLSOptions
	var peer: WebSocketPeer
	var error: Error = OK
	var started_us := 0
	var opened_us := 0
	var polls := 0
	var _request := 0
	var _mutex := Mutex.new()

	func request(handoff: bool) -> void:
		_mutex.lock()
		_request = maxi(_request, 1 if handoff else 2)
		_mutex.unlock()

	func run() -> void:
		_mutex.lock()
		var cancelled := _request == 2
		_mutex.unlock()
		if cancelled:
			url = ""
			return
		peer = WebSocketPeer.new()
		peer.inbound_buffer_size = BUFFER_BYTES
		peer.outbound_buffer_size = BUFFER_BYTES
		peer.set_heartbeat_interval(HEARTBEAT_SECONDS)
		error = peer.connect_to_url(url, tls)
		url = ""
		if error != OK:
			return
		while true:
			_mutex.lock()
			var requested := _request
			_mutex.unlock()
			if requested != 0:
				if requested == 2:
					peer.close(-1)
				return
			peer.poll()
			polls += 1
			if peer.get_ready_state() == WebSocketPeer.STATE_OPEN and opened_us == 0:
				opened_us = Time.get_ticks_usec()
			if peer.get_ready_state() == WebSocketPeer.STATE_CLOSED:
				error = ERR_CONNECTION_ERROR
				return
			# This is a resource lifetime, not the adapter's connection deadline.
			# A retired/failed warm attempt always requires a fresh capability.
			if Time.get_ticks_usec() - started_us > 60000000:
				error = ERR_TIMEOUT
				peer.close(-1)
				return
			OS.delay_msec(2)

var refresh_capability: Callable
var _worker := Worker.new()
var _thread := Thread.new()
var _url_hash := ""
var _credential_hash := ""
var _claimed := false
var _retired := false
var _finished := false
var _taken := false
var _reap_scheduled := false

static func current() -> RefCounted:
	return Engine.get_meta(REGISTRY_KEY) if Engine.has_meta(REGISTRY_KEY) else null

func start(url: String, tls: TLSOptions, refresher: Callable, credential_hash: String = "") -> void:
	_url_hash = url.sha256_text()
	_credential_hash = credential_hash
	_worker.url = url
	_worker.tls = tls
	_worker.started_us = Time.get_ticks_usec()
	refresh_capability = refresher
	var start_error := _thread.start(_worker.run)
	if start_error != OK: _worker.error = start_error
	observe("started")

func matches(url: String) -> bool:
	return _url_hash == url.sha256_text()

func matches_credential(fingerprint: String) -> bool:
	return not _credential_hash.is_empty() and _credential_hash == fingerprint

func claim() -> bool:
	if _claimed or _retired:
		return false
	_claimed = true
	_worker.request(true)
	return true

func completed() -> bool:
	return not _thread.is_started() or not _thread.is_alive()

func reap() -> void:
	if _thread.is_started() and not _thread.is_alive():
		# This call is only made after completion; the main thread never joins
		# an in-flight DNS/TLS/poll operation.
		_thread.wait_to_finish()
		if not _finished:
			_finished = true
			observe("worker_finished")
	if _retired and not _thread.is_started() and _worker.peer != null:
		_worker.peer.close(-1)
		_worker.peer = null

func compatible(options: Dictionary) -> bool:
	return maxi(16384, int(options.get("inbound_buffer_size", BUFFER_BYTES))) == BUFFER_BYTES \
		and maxi(16384, int(options.get("outbound_buffer_size", BUFFER_BYTES))) == BUFFER_BYTES \
		and clampf(float(options.get("heartbeat_interval", HEARTBEAT_SECONDS)), 1.0, 60.0) == HEARTBEAT_SECONDS

func take(options: Dictionary, allow_transfer: bool = true) -> Transfer:
	var result := Transfer.new()
	if _taken:
		result.error = ERR_ALREADY_IN_USE
		return result
	if not _claimed or _retired or not completed():
		result.error = ERR_BUSY
		return result
	reap()
	_taken = true
	result.error = _worker.error
	if not allow_transfer or not compatible(options):
		result.error = ERR_UNAVAILABLE
	if result.error == OK:
		result.peer = _worker.peer
		_worker.peer = null
	else:
		retire()
	observe("adopted" if result.peer != null else "fresh_capability_required")
	return result

func retire() -> void:
	_retired = true
	_worker.request(false)
	reap()
	_schedule_reap()

func _schedule_reap() -> void:
	if not _thread.is_started() or _reap_scheduled: return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null: return
	_reap_scheduled = true
	tree.process_frame.connect(_reap_next_frame, CONNECT_ONE_SHOT)

func _reap_next_frame() -> void:
	_reap_scheduled = false
	reap()
	_schedule_reap()

## Only final engine teardown joins a canceled thread. Normal adapter stop and
## handoff stay nonblocking. Keeping the join here prevents a native transport
## from outliving engine TLS/OS destruction; Host retains its process deadline.
func shutdown() -> void:
	retire()
	if _thread.is_started(): _thread.wait_to_finish()
	if not _finished:
		_finished = true
		observe("worker_finished")
	if _worker.peer != null:
		_worker.peer.close(-1)
		_worker.peer = null

func observe(stage: String) -> void:
	SdkLog.event(SdkLog.Level.DEBUG, "entry", {"event": "server_startup_wss", "stage": stage,
		"monotonic_us": Time.get_ticks_usec(), "started_us": _worker.started_us,
		"opened_us": _worker.opened_us if _finished else 0,
		"polls": _worker.polls if _finished else 0})
