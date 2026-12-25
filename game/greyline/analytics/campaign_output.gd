extends RefCounted
## The local trail and the SDK share only finite game facts. Never forward a
## journal row, its launch nonce, an attempt number or a save to the SDK.

const FOLDER := "user://field_review"
const KEEP := 8
const MAX_BYTES := 512 * 1024
const TRACK_LIMIT := 4
const INTERVAL_MS := 10000
const WINDOW_MS := 60000
const READY := "field_ready_v1"
const OUTCOME := "field_outcome_v1"
const GATE := "field_gate_v1"

var channel := "test"
var written: int = 0
var admitted: int = 0
var declined: int = 0
var limited: int = 0
var _stream: FileAccess
var _monitor: Node
var _launch: String
var _origin: int
var _begun := false
var _recent: Array[int] = []
var _last: Dictionary = {}


func begin(host: Node) -> void:
	if _begun:
		return
	_begun = true
	_origin = Time.get_ticks_msec()
	if not OS.get_environment("CHECK_OUT").is_empty() or OS.has_feature("gamewave_internal_test"):
		channel = "test"
	elif OS.has_feature("editor") or OS.is_debug_build():
		channel = "preview"
	else:
		channel = "release"
	if (
			"--no-field-review" in OS.get_cmdline_user_args()
			or FileAccess.file_exists(FOLDER + "/disabled")
	):
		return
	if not ProjectSettings.get_setting("gamewave_sdk/monitoring", true):
		return
	if channel == "release" and SessionMetrics.is_enabled():
		SessionMetrics.ensure(host)
		var observer: Object = SessionMetrics.instance()
		if is_instance_valid(observer):
			_monitor = observer.monitoring()
	_open(FOLDER)


func _open(folder: String) -> void:
	if FileAccess.file_exists(folder) or DirAccess.make_dir_recursive_absolute(folder) != OK:
		return
	var directory := DirAccess.open(folder)
	if directory == null:
		return
	# A fixed number of slots, no directory scans, no names from the game.
	for slot in range(KEEP - 1, 0, -1):
		var old := "run%d.jsonl" % (slot - 1)
		if directory.file_exists(old) and directory.rename(old, "run%d.jsonl" % slot) != OK:
			return
	_stream = FileAccess.open(folder.path_join("run0.jsonl"), FileAccess.WRITE)
	if _stream != null:
		# Independent entropy, never consume a draw from the game's RNG.
		_launch = Crypto.new().generate_random_bytes(12).hex_encode()


func close() -> void:
	if _stream != null:
		_stream.close()
		_stream = null
	_monitor = null


func record(event: String, context: Dictionary, values: Dictionary = {}) -> void:
	if _stream == null:
		return
	var row := {
		"version": 1,
		"channel": channel,
		"run": _launch,
		"seq": written + 1,
		"tick": int((Time.get_ticks_msec() - _origin) / 100.0),
		"event": event,
	}
	row.merge(context)
	row.merge(values)
	var line := JSON.stringify(row, "", false)
	# Reserve a final small row so a full journal is distinguishable from a
	# broken export. All game-owned fields in this format are ASCII.
	if _stream.get_position() + line.length() + 1 > MAX_BYTES - 256:
		row = {
			"version": 1,
			"channel": channel,
			"run": _launch,
			"seq": written + 1,
			"tick": row.tick,
			"event": "limit",
		}
		_stream.store_line(JSON.stringify(row, "", false))
		_stream.close()
		_stream = null
		written += 1
		return
	_stream.store_line(line)
	_stream.flush()
	if _stream.get_error() != OK:
		_stream.close()
		_stream = null
		return
	written += 1


## Bounded, lossy samples. Reserve room for the SDK's own session snapshots.
## The local result indicates admission only. Never retry, flush or attach a sink.
func sample(event: String, context: Dictionary, fields: Dictionary) -> String:
	if not is_instance_valid(_monitor):
		return "off"
	var now := Time.get_ticks_msec()
	while not _recent.is_empty() and now - _recent.front() >= WINDOW_MS:
		_recent.pop_front()
	if _recent.size() >= TRACK_LIMIT or now - int(_last.get(event, -INTERVAL_MS)) < INTERVAL_MS:
		limited += 1
		return "limited"
	_recent.append(now)
	_last[event] = now
	var properties := {
		"chapter": int(context.chapter),
		"route": String(context.source),
		"prior_loss": mini(255, limited + declined),
	}
	properties.merge(fields)
	if _monitor.track(event, properties):
		admitted += 1
		return "admitted"
	declined += 1
	return "declined"
