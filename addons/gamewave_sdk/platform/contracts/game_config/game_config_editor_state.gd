class_name GameConfigEditorState
extends RefCounted

const Fields := preload("res://addons/gamewave_sdk/platform/contracts/common/wire_fields.gd")

class Application extends RefCounted:
	var runtime_id: String
	var runtime_epoch: int
	var revision: String
	var error_code: String
	var observed_at: String

class History extends RefCounted:
	var snapshot: GameConfigSnapshot
	var actor_id: String
	var created_at: String

	func copy() -> History:
		var result := History.new()
		result.snapshot = snapshot.copy()
		result.actor_id = actor_id
		result.created_at = created_at
		return result

var can_edit: bool = false
## Current-game console permission, independently of configuration editability.
## Older servers omit this field and therefore do not grant console access.
var can_use_console: bool = false
var release_id: String = ""
var definition: GameConfigDefinition
var snapshot: GameConfigSnapshot
var applications: Array[Application] = []

static func from_wire(raw: Variant) -> GameConfigEditorState:
	if not raw is Dictionary or not raw.get("can_edit") is bool: return null
	var result := GameConfigEditorState.new()
	result.can_edit = raw.can_edit
	if raw.has("can_use_console"):
		if not raw.can_use_console is bool: return null
		result.can_use_console = raw.can_use_console
	if not result.can_edit and raw.get("definition") == null and raw.get("snapshot") == null:
		return result
	if not raw.get("release_id") is String or raw.release_id.is_empty() or not raw.get("applications") is Array: return null
	result.release_id = raw.release_id
	result.definition = GameConfigDefinition.from_wire(raw.get("definition"))
	result.snapshot = GameConfigSnapshot.from_wire(raw.get("snapshot"), result.definition)
	if result.snapshot == null: return null
	for entry: Variant in raw.applications:
		if not entry is Dictionary or not GameConfigSnapshot.valid_revision(entry.get("revision")): return null
		for key: String in ["runtime_id", "error_code", "observed_at"]:
			if not entry.get(key) is String: return null
		if not Fields.unsigned(entry.get("runtime_epoch"), 1): return null
		var item := Application.new()
		item.runtime_id = entry.runtime_id
		item.runtime_epoch = int(entry.runtime_epoch)
		item.revision = entry.revision
		item.error_code = entry.error_code
		item.observed_at = entry.observed_at
		result.applications.append(item)
	return result

func copy() -> GameConfigEditorState:
	var result := GameConfigEditorState.new()
	result.can_edit = can_edit
	result.can_use_console = can_use_console
	result.release_id = release_id
	result.definition = definition.copy() if definition != null else null
	result.snapshot = snapshot.copy() if snapshot != null else null
	for item: Application in applications:
		var next := Application.new()
		next.runtime_id = item.runtime_id
		next.runtime_epoch = item.runtime_epoch
		next.revision = item.revision
		next.error_code = item.error_code
		next.observed_at = item.observed_at
		result.applications.append(next)
	return result

func to_wire() -> Dictionary:
	var observed: Array[Dictionary] = []
	for item: Application in applications:
		observed.append({"runtime_id":item.runtime_id,"runtime_epoch":item.runtime_epoch,"revision":item.revision,"error_code":item.error_code,"observed_at":item.observed_at})
	return {"can_edit":can_edit,"can_use_console":can_use_console,"release_id":release_id,"definition":definition.to_wire() if definition != null else null,"snapshot":snapshot.to_wire() if snapshot != null else null,"applications":observed}
