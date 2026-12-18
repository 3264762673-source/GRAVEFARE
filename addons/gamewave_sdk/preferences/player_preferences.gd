## Optional client-side player settings: keyboard rebinding of gameplay actions and audio bus volume/mute, persisted per game under [code]user://gamewave_preferences[/code]. Client side only; obtain it with [method acquire] after the game has registered its InputMap actions and audio buses. A repeated load never snapshots applied preferences as new defaults.
##
## Register InputMap actions and audio buses before the first [method load_and_apply]. Each editable action needs exactly one unmodified physical keyboard event as primary; mouse, controller and extra keyboard events stay secondary and are not editable. [method acquire] returns the same process-lifetime instance across scene changes. Escape is reserved for exit/cancel and [code]ui_*[/code] actions are never listed.
##
## The file is named from a hash of the game ID: changing the ID creates a new namespace and the old file is not moved. A file with a newer schema version is never overwritten or deleted; edits then last for the current run and [member storage_status] keeps the warning. Without a valid game ID changes stay in memory and [member storage_status] reports that saving is unavailable. On Web, persistence depends on browser data retention. Optional GameSession synchronization reads account settings after admission and keeps per-account local caches. The template placeholder ID [code]gamewave-local[/code] is scoped to the absolute project directory, so moving the local directory starts a new namespace; assign a real stable game ID before release.
class_name PlayerPreferences
extends RefCounted

const SdkLog := preload("res://addons/gamewave_sdk/monitoring/sdk_log.gd")
const _SyncWire := preload("./preferences_wire.gd")

## Emitted after the preferences or a status message changed (load, rebind, volume, mute, reset, or a rejected change).
signal changed()

## Internal signal for a local settings edit; cloud synchronization does not emit it.
signal edited()

## Internal immutable description of one queued synchronization write.
class SyncBatch:
	extends RefCounted
	var patch: Dictionary
	var revisions: Dictionary
	var scope: String
	var epoch: int

## Default level and mute state of an audio bus, captured before overrides are applied.
class AudioDefault:
	extends RefCounted
	## Bus volume in decibels.
	var db: float
	## Whether the bus was muted.
	var muted: bool

	## Captures [param initial_db] and [param initial_muted].
	func _init(initial_db: float, initial_muted: bool) -> void:
		db = initial_db
		muted = initial_muted

## Version of the saved file format.
const SCHEMA_VERSION := 1
## Directory under which per-game preference files are stored.
const DIRECTORY := "user://gamewave_preferences"
static var _shared: PlayerPreferences

## Human-readable cloud synchronization state; local settings remain usable when synchronization is unavailable.
var sync_status: String:
	get:
		if _sync_code.is_empty(): return ""
		var message := SdkText.text("sdk.preferences_account_sync_pending", "Account settings sync pending.")
		return message if _sync_code in ["PREFERENCES_CONNECTING", "PREFERENCES_PENDING"] else message + " (" + _sync_code + ")"
var _sync_code := ""
var _storage_message: Array = ["", ""]
## Human-readable (localized) problem with loading or saving, for example an unreadable file or a missing game ID; empty when there is none.
var storage_status: String:
	get: return SdkText.text(_storage_message[0], _storage_message[1])
	set(value): _storage_message = ["", value]
var _action_message: Array = ["", ""]
## Human-readable (localized) reason for the last rejected key change; empty after a successful one.
var action_status: String:
	get: return SdkText.text(_action_message[0], _action_message[1])
	set(value): _action_message = ["", value]
## Identity the preference file is stored under; empty until [method load_and_apply] resolved a valid one.
var game_key := ""
var _loaded := false
var _read_only := false
var _path := ""
var _default_events: Dictionary[StringName, Array] = {}
var _primary_index: Dictionary[StringName, int] = {}
var _key_overrides: Dictionary[StringName, int] = {}
var _default_audio: Dictionary[StringName, AudioDefault] = {}
var _volume_overrides: Dictionary[StringName, float] = {}
var _mute_overrides: Dictionary[StringName, bool] = {}
var _visible_actions: Array[StringName] = []
var _visible_buses: Array[StringName] = []
var _labels: Dictionary = {}
var _account_scope := ""
var _dirty: Dictionary = {"keys": {}, "volume": {}, "mute": {}}
var _edit_revision := 0
var _sync_epoch := 0
var _retained: Dictionary = {"keys": {}, "volume": {}, "mute": {}}


## Returns the shared instance, creating it on first use.
static func acquire() -> PlayerPreferences:
	if _shared == null:
		_shared = PlayerPreferences.new()
	return _shared


## Reads the saved file and applies stored key and audio overrides. Only the first call has an effect.
## The identity is the project setting [code]platform_sdk/game_id[/code], falling back to [param explicit_game_key]; without a valid identity changes are not saved ([member storage_status]). Actions starting with [code]ui_[/code], without exactly one unmodified physical key, or listed in [param hidden_actions] are not editable. [param labels] maps actions to display names; [param shown_buses] adds buses to [code]Master[/code], [code]Music[/code] and [code]SFX[/code]. Emits [signal changed].
func load_and_apply(explicit_game_key := "", hidden_actions: Array[StringName] = [], labels: Dictionary = {}, shown_buses: Array[StringName] = []) -> void:
	if _loaded:
		return
	_loaded = true
	_labels = labels.duplicate()
	_discover_actions(hidden_actions)
	_discover_buses(shown_buses)
	var identity := str(ProjectSettings.get_setting("platform_sdk/game_id", "")).strip_edges()
	if identity.is_empty():
		identity = explicit_game_key.strip_edges()
	# Template projects share this development placeholder. Give each checkout
	# its own local namespace until a real platform game ID is assigned.
	if identity == "gamewave-local":
		identity = "gamewave-local:" + ProjectSettings.globalize_path("res://").simplify_path()
	if not _valid_identity(identity):
		_storage_message = ["sdk.game_id_is_missing_or_invalid_changes_will_not_be_saved", "Game ID is missing or invalid; changes will not be saved."]
		changed.emit()
		return
	game_key = identity
	_path = DIRECTORY.path_join(identity.sha256_text() + ".cfg")
	var file := ConfigFile.new()
	var loaded := file.load(_path)
	if loaded == ERR_FILE_NOT_FOUND:
		changed.emit()
		return
	if loaded != OK:
		_storage_message = ["sdk.preferences_could_not_be_read_defaults_are_active", "Preferences could not be read; defaults are active."]
		changed.emit()
		return
	var version: Variant = file.get_value("meta", "schema_version", 0)
	if typeof(version) != TYPE_INT or int(version) > SCHEMA_VERSION:
		_read_only = true
		_storage_message = ["sdk.preferences_are_from_a_newer_version_changes_will_not_be_saved", "Preferences are from a newer version; changes will not be saved."]
		changed.emit()
		return
	if int(version) != SCHEMA_VERSION:
		_storage_message = ["sdk.preferences_format_is_invalid_defaults_are_active", "Preferences format is invalid; defaults are active."]
		changed.emit()
		return
	_load_key_overrides(file)
	_load_audio_overrides(file)
	_retain_unavailable(_file_snapshot(file), true)
	_load_sync_metadata(file)
	changed.emit()


## Returns the editable action names (sorted).
func actions() -> Array[StringName]:
	return _visible_actions.duplicate()


## Returns the audio buses exposed for editing.
func buses() -> Array[StringName]:
	return _visible_buses.duplicate()


## Replaces game-owned display labels without changing bindings, defaults or saved preferences. Emits [signal changed]; existing SettingsPanel rows and capture prompts update in place.
func set_action_labels(labels: Dictionary[StringName, String]) -> void:
	_labels = labels.duplicate()
	changed.emit()


## Returns the display label for [param action], derived from its name when none was given.
func label_for(action: StringName) -> String:
	if _labels.has(action):
		return str(_labels[action])
	return str(action).replace("_", " ").capitalize()


## Returns the physical key currently bound to [param action], or [constant KEY_NONE] if it is not editable.
func primary_key(action: StringName) -> Key:
	if not _primary_index.has(action):
		return KEY_NONE
	return _key_overrides.get(action, (_default_events[action][_primary_index[action]] as InputEventKey).physical_keycode)


## Returns the linear volume (0 to 1) of [param bus], or 0 if the bus does not exist.
func volume(bus: StringName) -> float:
	var index := AudioServer.get_bus_index(bus)
	return clampf(db_to_linear(AudioServer.get_bus_volume_db(index)), 0.0, 1.0) if index >= 0 else 0.0


## Returns whether [param bus] is muted; false if it does not exist.
func muted(bus: StringName) -> bool:
	var index := AudioServer.get_bus_index(bus)
	return AudioServer.is_bus_mute(index) if index >= 0 else false


## Binds [param key] as the physical key of [param action] and saves it. Returns false if not loaded, the action is not editable, the key is none or Escape, the action changed since load, or the key is used by another gameplay action ([member action_status] explains). Rebinding to the current key returns true.
func rebind_primary(action: StringName, key: Key) -> bool:
	return _rebind_primary(action, key, false)


func _rebind_primary(action: StringName, key: Key, allow_original_overlap: bool) -> bool:
	if not _loaded or action not in _visible_actions or key == KEY_NONE or key == KEY_ESCAPE:
		return false
	if not _primary_event_exists(action):
		_action_message = ["sdk.this_action_changed_its_primary_key_cannot_be_edited", "This action changed; its primary key cannot be edited."]
		changed.emit()
		return false
	if key == primary_key(action):
		action_status = ""
		if (allow_original_overlap and _key_overrides.has(action)) or _retained.keys.has(str(action)):
			var before := _sync_snapshot()
			_retained.keys.erase(str(action))
			if allow_original_overlap: _key_overrides.erase(action)
			_save_edit(before)
		changed.emit()
		return true
	if _conflict(action, key, {}, allow_original_overlap):
		_action_message = ["sdk.that_key_is_already_used_by_another_gameplay_action", "That key is already used by another gameplay action."]
		changed.emit()
		return false
	action_status = ""
	var before := _sync_snapshot()
	_retained.keys.erase(str(action))
	_set_primary_event(action, key)
	var original: Key = (_default_events[action][_primary_index[action]] as InputEventKey).physical_keycode
	if key == original:
		_key_overrides.erase(action)
	else:
		_key_overrides[action] = key
	_save_edit(before)
	changed.emit()
	return true


## Restores the default key of [param action]. Returns false if the action is not editable or the default is now used by another action.
func reset_action(action: StringName) -> bool:
	if action not in _visible_actions:
		return false
	var original: Key = (_default_events[action][_primary_index[action]] as InputEventKey).physical_keycode
	return _rebind_primary(action, original, true)


## Sets the linear volume of [param bus], clamped to 0 to 1, and saves it. Returns false if not loaded, the bus is not exposed or missing, or [param value] is not finite.
func set_volume(bus: StringName, value: float) -> bool:
	if not _loaded or not _default_audio.has(bus) or not is_finite(value):
		return false
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return false
	var before := _sync_snapshot()
	var normalized := clampf(value, 0.0, 1.0)
	var db := linear_to_db(maxf(normalized, 0.00001))
	AudioServer.set_bus_volume_db(index, db)
	if is_equal_approx(db, _default_audio[bus].db):
		_volume_overrides.erase(bus)
	else:
		_volume_overrides[bus] = normalized
	_save_edit(before)
	changed.emit()
	return true


## Mutes or unmutes [param bus] and saves it. Returns false if not loaded or the bus is not exposed or missing.
func set_muted(bus: StringName, value: bool) -> bool:
	if not _loaded or not _default_audio.has(bus):
		return false
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return false
	var before := _sync_snapshot()
	AudioServer.set_bus_mute(index, value)
	if value == _default_audio[bus].muted:
		_mute_overrides.erase(bus)
	else:
		_mute_overrides[bus] = value
	_save_edit(before)
	changed.emit()
	return true


## Restores default keys, volumes and mute states and saves. Returns false if not loaded, a default key can no longer be applied ([member action_status]), or a registered audio bus is missing ([member storage_status]).
func reset() -> bool:
	if not _loaded:
		return false
	if not _audio_buses_present():
		_storage_message = ["sdk.preferences_audio_bus_missing", "A registered audio bus is missing; settings were not reset."]
		changed.emit()
		return false
	var defaults: Dictionary[StringName, int] = {}
	for action: StringName in _visible_actions:
		if not _primary_event_exists(action):
			_action_message = ["sdk.this_action_changed_its_primary_key_cannot_be_edited", "This action changed; its primary key cannot be edited."]
			changed.emit()
			return false
		defaults[action] = (_default_events[action][_primary_index[action]] as InputEventKey).physical_keycode
	for action: StringName in defaults:
		if _conflict(action, defaults[action], defaults, true):
			_action_message = ["sdk.a_default_key_is_already_used_by_another_gameplay_action", "A default key is already used by another gameplay action."]
			changed.emit()
			return false
	action_status = ""
	if _storage_message[0] == "sdk.preferences_audio_bus_missing": _storage_message = ["", ""]
	var before := _sync_snapshot()
	for action: StringName in _visible_actions:
		_set_primary_event(action, defaults[action])
		_retained.keys.erase(str(action))
	for bus: StringName in _default_audio:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0:
			AudioServer.set_bus_volume_db(index, _default_audio[bus].db)
			AudioServer.set_bus_mute(index, _default_audio[bus].muted)
	_key_overrides.clear()
	_volume_overrides.clear()
	_mute_overrides.clear()
	_save_edit(before)
	changed.emit()
	return true


func _discover_actions(hidden: Array[StringName]) -> void:
	for action: StringName in InputMap.get_actions():
		if str(action).begins_with("ui_"):
			continue
		var events: Array = []
		var primary := -1
		var physical_count := 0
		var primary_unmodified := false
		for event: InputEvent in InputMap.action_get_events(action):
			events.append(event.duplicate())
			if event is InputEventKey and event.physical_keycode != KEY_NONE:
				physical_count += 1
				primary = events.size() - 1
				primary_unmodified = not (event.ctrl_pressed or event.alt_pressed or event.shift_pressed or event.meta_pressed)
		_default_events[action] = events
		if physical_count == 1 and primary_unmodified:
			_primary_index[action] = primary
			if action not in hidden:
				_visible_actions.append(action)
		elif OS.is_debug_build():
			SdkLog.debug("preferences", "PREFERENCES_SKIP action=%s physical_keys=%d" % [action, physical_count])
	_visible_actions.sort()


func _discover_buses(shown: Array[StringName]) -> void:
	for index in AudioServer.get_bus_count():
		var name := AudioServer.get_bus_name(index)
		if name == &"Master" or name == &"Music" or name == &"SFX" or name in shown:
			_visible_buses.append(name)
			_default_audio[name] = AudioDefault.new(AudioServer.get_bus_volume_db(index), AudioServer.is_bus_mute(index))


func _load_key_overrides(file: ConfigFile) -> void:
	var pending: Dictionary[StringName, int] = {}
	if not file.has_section("keys"):
		return
	for raw_action: String in file.get_section_keys("keys"):
		var action := StringName(raw_action)
		var value: Variant = file.get_value("keys", raw_action)
		if action in _visible_actions and typeof(value) == TYPE_INT and int(value) > 0 and int(value) != KEY_ESCAPE:
			pending[action] = int(value)
	var rejected := false
	var revisit := true
	while revisit:
		revisit = false
		var bad: Array[StringName] = []
		for action: StringName in pending:
			if not _primary_event_exists(action) or _conflict(action, pending[action], pending):
				bad.append(action)
		for action: StringName in bad:
			pending.erase(action)
			rejected = true
			revisit = true
	for action: StringName in pending:
		_set_primary_event(action, pending[action])
		_key_overrides[action] = pending[action]
	if rejected:
		_storage_message = ["sdk.conflicting_saved_keys_were_ignored", "Conflicting saved keys were ignored."]


func _load_audio_overrides(file: ConfigFile) -> void:
	for bus: StringName in _default_audio:
		if file.has_section_key("volume", str(bus)):
			var level: Variant = file.get_value("volume", str(bus))
			if (typeof(level) == TYPE_FLOAT or typeof(level) == TYPE_INT) and is_finite(float(level)) and float(level) >= 0.0 and float(level) <= 1.0:
				_volume_overrides[bus] = float(level)
				AudioServer.set_bus_volume_db(AudioServer.get_bus_index(bus), linear_to_db(maxf(float(level), 0.00001)))
		if file.has_section_key("mute", str(bus)):
			var value: Variant = file.get_value("mute", str(bus))
			if typeof(value) == TYPE_BOOL:
				_mute_overrides[bus] = value
				AudioServer.set_bus_mute(AudioServer.get_bus_index(bus), value)


func _conflict(action: StringName, key: Key, overrides: Dictionary[StringName, int], allow_original_overlap := false) -> bool:
	var logical := _logical_key_for_conflict(key)
	for other: StringName in InputMap.get_actions():
		if other == action or str(other).begins_with("ui_"):
			continue
		var events := InputMap.action_get_events(other)
		for index in events.size():
			var event := events[index] as InputEventKey
			if event == null:
				continue
			var overridden: bool = overrides.has(other) and _primary_index.get(other, -1) == index
			var physical: Key = overrides[other] if overridden else event.physical_keycode
			var matches := (physical != KEY_NONE and physical == key) \
				or (not overridden and event.keycode != KEY_NONE and event.keycode == logical)
			if matches:
				if allow_original_overlap and _default_events.has(other) and index < _default_events[other].size():
					var original := _default_events[other][index] as InputEventKey
					if original != null and ((original.physical_keycode != KEY_NONE and original.physical_keycode == key) \
						or (original.keycode != KEY_NONE and original.keycode == logical)):
						continue
				return true
	return false


# Web cannot translate a physical position through the active keyboard layout.
# Keep printable logical and physical bindings in their own key spaces. Special
# keys have layout-independent identities and can still be compared directly.
func _logical_key_for_conflict(key: Key) -> Key:
	if OS.has_feature("web"):
		return _unmapped_logical_key(key)
	return key if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_keycode_from_physical(key)

func _unmapped_logical_key(key: Key) -> Key:
	return key if (int(key) & int(KEY_SPECIAL)) != 0 else KEY_NONE


func _primary_event_exists(action: StringName) -> bool:
	if not _primary_index.has(action) or not InputMap.has_action(action):
		return false
	var events := InputMap.action_get_events(action)
	var index: int = _primary_index[action]
	if index < 0 or index >= events.size() or not events[index] is InputEventKey:
		return false
	var expected: Key = _key_overrides.get(action, (_default_events[action][index] as InputEventKey).physical_keycode)
	return (events[index] as InputEventKey).physical_keycode == expected


func _set_primary_event(action: StringName, key: Key) -> void:
	var events := InputMap.action_get_events(action)
	var index: int = _primary_index[action]
	var event := (events[index] as InputEventKey).duplicate() as InputEventKey
	event.physical_keycode = key
	event.keycode = KEY_NONE
	event.unicode = 0
	event.ctrl_pressed = false
	event.alt_pressed = false
	event.shift_pressed = false
	event.meta_pressed = false
	events[index] = event
	InputMap.action_erase_events(action)
	for item: InputEvent in events:
		InputMap.action_add_event(action, item)


func _save() -> void:
	if _read_only or _path.is_empty():
		return
	var config := ConfigFile.new()
	config.set_value("meta", "schema_version", SCHEMA_VERSION)
	if not _account_scope.is_empty(): config.set_value("meta", "account_scope", _account_scope)
	for section: String in _SyncWire.SECTIONS:
		for name: String in _dirty[section]: config.set_value("sync_" + section, name, _dirty[section][name])
	var snapshot := _sync_snapshot()
	for section: String in _SyncWire.SECTIONS:
		for name: String in snapshot[section]: config.set_value(section, name, snapshot[section][name])
	var directory := ProjectSettings.globalize_path(DIRECTORY)
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error == OK:
		error = config.save(_path)
	if error == OK and not _account_scope.is_empty():
		error = config.save(_account_path(_account_scope))
	_storage_message = ["", ""] if error == OK else ["sdk.preferences_could_not_be_saved", "Preferences could not be saved."]


func _save_edit(before: Dictionary) -> void:
	var after := _sync_snapshot()
	var modified := false
	for section: String in _SyncWire.SECTIONS:
		var names: Dictionary = before[section].duplicate()
		names.merge(after[section])
		for name: String in names:
			if before[section].get(name) == after[section].get(name): continue
			_edit_revision += 1
			_dirty[section][name] = _edit_revision
			modified = true
	if modified:
		_save()
		edited.emit()


func _set_sync_status(code: String) -> void:
	if code == _sync_code: return
	_sync_code = code
	changed.emit()


func _sync_snapshot() -> Dictionary:
	var data := _SyncWire.empty()
	for section: String in _SyncWire.SECTIONS: data[section] = _retained[section].duplicate()
	for action: StringName in _key_overrides: data.keys[str(action)] = _key_overrides[action]
	for bus: StringName in _volume_overrides: data.volume[str(bus)] = _volume_overrides[bus]
	for bus: StringName in _mute_overrides: data.mute[str(bus)] = _mute_overrides[bus]
	return data


func _sync_load(scope: String, value: Dictionary, found: bool) -> bool:
	if not _loaded or _read_only or game_key.is_empty() or not _valid_scope(scope): return false
	_sync_epoch += 1
	var remote := _SyncWire.snapshot(value) if found else _SyncWire.empty()
	if remote.is_empty(): return false
	var local := _sync_snapshot()
	var next_dirty := _dirty.duplicate(true)
	var next_revision := _edit_revision
	if scope != _account_scope:
		var anonymous := _account_scope.is_empty()
		local = local if anonymous else _SyncWire.empty()
		next_dirty = next_dirty if anonymous else {"keys": {}, "volume": {}, "mute": {}}
		var cache := ConfigFile.new()
		var loaded := cache.load(_account_path(scope))
		if loaded not in [OK, ERR_FILE_NOT_FOUND]: return false
		if loaded == OK:
			var version: Variant = cache.get_value("meta", "schema_version", 0)
			if typeof(version) != TYPE_INT or int(version) != SCHEMA_VERSION: return false
			local = _file_snapshot(cache)
			if local.is_empty(): return false
			next_dirty = _read_sync_dirty(cache)
		elif anonymous and not found:
			# Explicit edits already have revisions. Clean legacy device overrides
			# seed only a missing first-account record.
			for section: String in _SyncWire.SECTIONS:
				for name: String in local[section]:
					if next_dirty[section].has(name): continue
					next_revision += 1
					next_dirty[section][name] = next_revision
	for section: String in _SyncWire.SECTIONS:
		for revision: int in next_dirty[section].values(): next_revision = maxi(next_revision, revision)
	var merged := _SyncWire.merge(remote, _patch_for(local, next_dirty))
	# The complete merge is validated before switching accounts or saving. A
	# rejected cloud key set cannot partly install a target account's defaults.
	if not _apply_sync_snapshot(merged): return false
	_account_scope = scope
	_dirty = next_dirty
	_edit_revision = next_revision
	_save()
	changed.emit()
	return true

func _sync_batch() -> SyncBatch:
	if _read_only or _account_scope.is_empty(): return null
	var supported: Dictionary = {"keys": {}, "volume": {}, "mute": {}}
	for section: String in _SyncWire.SECTIONS:
		for name: String in _dirty[section]:
			if section == "keys" and _retained.keys.has(name) and StringName(name) in _visible_actions: continue
			if (section == "keys" and StringName(name) in _visible_actions) or (section != "keys" and _default_audio.has(StringName(name))):
				supported[section][name] = _dirty[section][name]
	if supported.keys.is_empty() and supported.volume.is_empty() and supported.mute.is_empty(): return null
	var batch := SyncBatch.new()
	batch.scope = _account_scope
	batch.epoch = _sync_epoch
	batch.revisions = supported
	batch.patch = _dirty_patch(batch.revisions)
	return batch


func _sync_confirm(batch: SyncBatch, value: Dictionary) -> bool:
	if batch == null or batch.scope != _account_scope or batch.epoch != _sync_epoch or _read_only: return false
	var remote := _SyncWire.snapshot(value)
	if remote.is_empty(): return false
	var remaining := _dirty.duplicate(true)
	for section: String in _SyncWire.SECTIONS:
		for name: String in batch.revisions[section]:
			if remaining[section].get(name) == batch.revisions[section][name]: remaining[section].erase(name)
	if not _apply_sync_snapshot(_SyncWire.merge(remote, _dirty_patch(remaining))): return false
	_dirty = remaining
	_save()
	changed.emit()
	return true


func _dirty_patch(revisions: Dictionary) -> Dictionary:
	return _patch_for(_sync_snapshot(), revisions)


func _patch_for(current: Dictionary, revisions: Dictionary) -> Dictionary:
	var patch: Dictionary = {"keys": {}, "volume": {}, "mute": {}}
	for section: String in _SyncWire.SECTIONS:
		for name: String in revisions[section]: patch[section][name] = current[section].get(name)
	return patch


func _apply_sync_snapshot(data: Dictionary) -> bool:
	if _SyncWire.snapshot(data).is_empty() or not _audio_buses_present(): return false
	var desired: Dictionary[StringName, int] = {}
	for action: StringName in _visible_actions:
		if not _primary_event_exists(action): return false
		var original: Key = (_default_events[action][_primary_index[action]] as InputEventKey).physical_keycode
		desired[action] = data.keys.get(str(action), original)
	for action: StringName in desired:
		var original: Key = (_default_events[action][_primary_index[action]] as InputEventKey).physical_keycode
		if _conflict(action, desired[action], desired, desired[action] == original): return false
	_retain_unavailable(data)
	# Validate the whole key set before changing any InputMap event. Legal swaps
	# therefore do not fail on the temporary overlap of a sequential rebind.
	_key_overrides.clear()
	for action: StringName in desired:
		_set_primary_event(action, desired[action])
		if data.keys.has(str(action)): _key_overrides[action] = desired[action]
	_volume_overrides.clear()
	_mute_overrides.clear()
	for bus: StringName in _default_audio:
		var index := AudioServer.get_bus_index(bus)
		if index < 0: continue
		var volume_value: Variant = data.volume.get(str(bus))
		var mute_value: Variant = data.mute.get(str(bus))
		AudioServer.set_bus_volume_db(index, _default_audio[bus].db if volume_value == null else linear_to_db(maxf(float(volume_value), 0.00001)))
		AudioServer.set_bus_mute(index, _default_audio[bus].muted if mute_value == null else bool(mute_value))
		if volume_value != null: _volume_overrides[bus] = float(volume_value)
		if mute_value != null: _mute_overrides[bus] = bool(mute_value)
	return true


func _audio_buses_present() -> bool:
	for bus: StringName in _default_audio:
		if AudioServer.get_bus_index(bus) < 0: return false
	return true


func _retain_unavailable(data: Dictionary, retain_rejected_keys := false) -> void:
	_retained = {"keys": {}, "volume": {}, "mute": {}}
	if data.is_empty(): return
	for section: String in _SyncWire.SECTIONS:
		for name: String in data[section]:
			var rejected_key: bool = section == "keys" and retain_rejected_keys and _key_overrides.get(StringName(name)) != data[section][name]
			if rejected_key or (section == "keys" and StringName(name) not in _visible_actions) or (section != "keys" and not _default_audio.has(StringName(name))):
				_retained[section][name] = data[section][name]


func _file_snapshot(file: ConfigFile) -> Dictionary:
	var data := _SyncWire.empty()
	for section: String in _SyncWire.SECTIONS:
		if not file.has_section(section): continue
		for name: String in file.get_section_keys(section): data[section][name] = file.get_value(section, name)
	return _SyncWire.snapshot(data)


func _load_sync_metadata(file: ConfigFile) -> void:
	var scope: Variant = file.get_value("meta", "account_scope", "")
	_account_scope = scope if scope is String and _valid_scope(scope) else ""
	_dirty = _read_sync_dirty(file)
	for section: String in _SyncWire.SECTIONS:
		for revision: int in _dirty[section].values(): _edit_revision = maxi(_edit_revision, revision)


func _read_sync_dirty(file: ConfigFile) -> Dictionary:
	var result: Dictionary = {"keys": {}, "volume": {}, "mute": {}}
	for section: String in _SyncWire.SECTIONS:
		if not file.has_section("sync_" + section): continue
		for name: String in file.get_section_keys("sync_" + section):
			var revision: Variant = file.get_value("sync_" + section, name)
			if typeof(revision) == TYPE_INT and revision >= 1: result[section][name] = revision
	return result

func _account_path(scope: String) -> String:
	return _path.get_basename() + "." + scope + ".cfg"


static func _valid_scope(scope: String) -> bool:
	if scope.length() != 64: return false
	for character: String in scope:
		if character not in "0123456789abcdef": return false
	return true


static func _valid_identity(identity: String) -> bool:
	if identity.is_empty():
		return false
	for byte: int in identity.to_utf8_buffer():
		if byte < 32 or byte == 127:
			return false
	return true
