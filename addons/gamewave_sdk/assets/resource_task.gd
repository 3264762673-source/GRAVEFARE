# Bounded byte reads and cleanup for the ResourceLease owned by one task result.
extends RefCounted

static func is_task(task: Variant) -> bool:
	return is_instance_valid(task) and task.has_method("is_completed") and task.has_method("get_result") \
		and task.has_method("cancel") and task.has_signal("completed")

static func result(task: Variant) -> Dictionary:
	if not is_instance_valid(task): return {}
	var value: Variant = task.call("get_result")
	return value if value is Dictionary else {}

static func lease_path(value: Dictionary) -> String:
	var lease: Variant = value.get("lease")
	if value.get("status") != "READY" or not is_instance_valid(lease) \
			or not lease.has_method("get_path") or not lease.has_method("release"):
		return ""
	var path: Variant = lease.call("get_path")
	return path if path is String else ""

static func read_and_release(value: Dictionary, limit: int) -> PackedByteArray:
	var lease: Variant = value.get("lease")
	if not is_instance_valid(lease) or not lease.has_method("release"):
		return PackedByteArray()
	var bytes := PackedByteArray()
	if value.get("status") == "READY" and lease.has_method("get_path") and lease.has_method("get_bytes"):
		var path: Variant = lease.call("get_path")
		if path is String and not path.is_empty():
			var file := FileAccess.open(path, FileAccess.READ)
			if file != null and file.get_length() <= limit:
				bytes = file.get_buffer(file.get_length())
				file.close()
		else:
			var data: Variant = lease.call("get_bytes")
			if data is PackedByteArray and data.size() <= limit:
				bytes = data.duplicate()
	lease.call("release")
	return bytes

static func release_result(value: Dictionary) -> void:
	var lease: Variant = value.get("lease")
	if is_instance_valid(lease) and lease.has_method("release"):
		lease.call("release")

static func cancel(task: Variant) -> void:
	if not is_task(task):
		return
	if task.call("is_completed"):
		release_result(result(task))
	else:
		# A defensive late completion still has one owner after the consumer exits.
		task.connect("completed", release_result, CONNECT_ONE_SHOT)
		task.call("cancel")
