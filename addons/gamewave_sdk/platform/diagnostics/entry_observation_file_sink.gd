extends RefCounted

## Internal controlled-native side channel. It uses only an explicitly supplied,
## already-created private scratch file; failure retires this sink, never gameplay.
const MAX_LINE_BYTES := 4096
const MAX_EVENTS := 128
const MAX_TOTAL_BYTES := 65536
var _file: FileAccess
var _pending: Array[PackedByteArray] = []
var _accepted := 0
var _accepted_bytes := 0
var _written_bytes := 0
var _scheduled := false
var _closed := true
var _configured := false

func configure(path: String) -> bool:
	if _configured or not _closed or path.is_empty() or path.length() > 1024 or not path.is_absolute_path() \
			or path.simplify_path() != path or 0 in path.to_utf8_buffer() or path.contains("\n") or path.contains("\r") \
			or not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null or file.get_length() != 0:
		return false
	_configured = true
	_file = file
	_closed = false
	return true

func submit(packet: Dictionary) -> bool:
	if _closed: return false
	var line := (JSON.stringify({"pid": OS.get_process_id(), "payload": packet}) + "\n").to_utf8_buffer()
	if line.size() > MAX_LINE_BYTES or _accepted >= MAX_EVENTS or _accepted_bytes + line.size() > MAX_TOTAL_BYTES:
		close()
		return false
	_accepted += 1
	_accepted_bytes += line.size()
	_pending.append(line)
	if not _scheduled:
		_scheduled = true
		_drain.call_deferred()
	return true

func _drain() -> void:
	_scheduled = false
	if _closed or _file == null: return
	# Keep the original open handle; do not follow a replacement path. The host
	# independently validates inode/mode/root/generation and process identity.
	if _file.get_length() != _written_bytes:
		close()
		return
	for line: PackedByteArray in _pending:
		_file.store_buffer(line)
		_file.flush()
		if _file.get_error() != OK or _file.get_position() != _written_bytes + line.size():
			close()
			return
		_written_bytes += line.size()
	_pending.clear()

func close() -> void:
	_closed = true
	_pending.clear()
	_file = null
