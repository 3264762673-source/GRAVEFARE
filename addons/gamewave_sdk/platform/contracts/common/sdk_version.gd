extends RefCounted

## Package identity of this process, never a catalog or another process's version.
static func valid(value: Variant) -> bool:
	return value is String and value.length() <= 64 and RegEx.create_from_string("^[0-9]+\\.[0-9]+\\.[0-9]+([+-][0-9A-Za-z.-]+)*$").search(value) != null

static func installed() -> String:
	const PATH := "res://addons/gamewave_sdk/package.json"
	if not FileAccess.file_exists(PATH): return ""
	var metadata: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if metadata is Dictionary and metadata.get("id") == "gamewave_sdk" and valid(metadata.get("version")):
		return metadata.version
	return ""
