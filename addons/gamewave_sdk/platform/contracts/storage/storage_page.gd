class_name SdkStoragePage
extends RefCounted

## A live page, not a snapshot. Keep entries to preserve order and revisions.
var entries: Array[SdkStorageListEntry] = []
var next_cursor: String = ""

static func from_wire(raw: Variant, options: Dictionary) -> SdkStoragePage:
	if not raw is Dictionary or not raw.get("entries") is Array or not raw.has("next_cursor"): return null
	if raw.next_cursor != null and (not raw.next_cursor is String or raw.next_cursor.is_empty()): return null
	if raw.entries.size() > options.get("page_size", 50): return null
	var page := SdkStoragePage.new()
	page.next_cursor = raw.next_cursor if raw.next_cursor != null else ""
	var seen: Dictionary[String, bool] = {}
	for item: Variant in raw.entries:
		var entry := SdkStorageListEntry.from_wire(item)
		if entry == null or seen.has(entry.key): return null
		if not entry.key.begins_with(options.get("prefix", "")): return null
		if options.has("value_type") and entry.value_type != options.value_type: return null
		if entry.has_value != options.get("include_values", false): return null
		seen[entry.key] = true
		page.entries.append(entry)
	if page.entries.is_empty() and not page.next_cursor.is_empty(): return null
	return page

## Current page only. Literal suffixes stay flat; nested values are detached.
## Returns null on a prefix/value mismatch instead of silently omitting data.
func to_relative_values(prefix: String) -> Variant:
	var values: Dictionary[String, Variant] = {}
	for entry: SdkStorageListEntry in entries:
		if not entry.has_value or not entry.key.begins_with(prefix): return null
		var suffix := entry.key.substr(prefix.length())
		if values.has(suffix): return null
		values[suffix] = entry.value.duplicate(true) if entry.value is Dictionary or entry.value is Array else entry.value
	return values
