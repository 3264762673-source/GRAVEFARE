class_name GameSettings
extends Node
## Player settings (design.md 暂停: volume per bus, mouse and touch sensitivity, camera feedback
## strength 0-1, graphics tier, easy auto-fire). Stored on this device only in
## user://brainrot_settings.cfg, separate from any game save (graphics-quality.md §3). The file is
## versioned; unknown keys are kept and a newer version is never overwritten.
## The single place that applies settings to other nodes: systems read values here.

signal changed(key: StringName)

const PATH := "user://brainrot_settings.cfg"
const VERSION := 1
const RouteLog = preload("res://game/greyline/through/route_log.gd")
var route_stamps: int = 0
## D-40b: the V2 campaign has five missions; `campaign_unlocked` is clamped to 1..this (old files
## with 1–3 stay valid).
const CAMPAIGN_MISSIONS := 5
## D-40b power-armour stages Mk.I–Mk.V (docs/design_v2.md §18.2); `armor_tier` is clamped to 1..this.
const ARMOR_TIERS := 5
const BUSES: Array[StringName] = [&"Master", &"Music", &"SFX", &"Ambience", &"Voice"]
const QUALITY_LEVELS: Array[StringName] = [&"auto", &"high", &"medium", &"low"]
const GYRO_MODES: Array[StringName] = [&"off", &"ads", &"always"]
const DEFAULT_FOV := 63.0
const FOV_MIN := 55.0
const FOV_MAX := 80.0

var volume: Dictionary = {&"Master": 1.0, &"Music": 0.8, &"SFX": 1.0, &"Ambience": 0.8, &"Voice": 1.0}
var mouse_sensitivity: float = 1.0
var touch_sensitivity: float = 1.0
var aim_toggle: bool = true
var gyro_mode: StringName = &"off"
var gyro_sensitivity: float = 1.0
var gyro_invert_y: bool = false
var camera_strength: float = 1.0
var flash_strength: float = 1.0
var ui_scale: float = 1.20
var impact_detail: bool = true
var vibration: bool = true
var touch_layout: Dictionary = {}
## D54-FEEL: world camera vertical FOV in degrees (`[video] fov`, 55-80; 63 ≈ 95 horizontal at 16:9).
var fov: float = DEFAULT_FOV
var quality: StringName = &"auto"
var easy_fire: bool = false
## D-38: the recruit training room was finished or skipped once on this device (main menu stops
## recommending it). Stored under [progress]; files without the key read as false.
var training_done: bool = false
## D-40: highest unlocked V2 campaign mission, 1-based (docs/design_v2.md §15.2). Stored under
## [progress]; files without the key read as 1. Only grows during play (record_campaign_win).
## D-54 migration (docs/plan.md "D-54 技术方案"): the number carries over unchanged to the new
## five-mission campaign, so a player who had unlocked n old missions has n new missions unlocked.
var campaign_unlocked: int = 1
## D-40: best completion time in seconds per campaign mission id (String keys). Files without the
## key read as {}; entries that are not numbers are skipped with a warning (and left untouched in
## the file), never rejecting the whole record.
## D-54: the new missions have new ids (d54_*). Old ids (v2_hall … v2_spire) are kept as they are and
## written back on every save, so an older build still reads its times; new wins add new keys.
var campaign_best: Dictionary = {}
## D-40b: highest unlocked power-armour stage, 1..ARMOR_TIERS. Stored under [progress]; files
## without the key read as 1. Only grows (record_campaign_win / unlock_armor_tier).
var armor_tier: int = 1
## D-40b: highest stage whose upgrade card was already shown (the card appears once per stage).
## Stored under [progress]; files without the key read as 1.
var armor_tier_seen: int = 1
## A device-local map bookmark, like the training recommendation. It identifies
## the first valve and cannot grant access or affect campaign progression.
var furnace_first: StringName = &""
## Settings file. Checks point this at an isolated fixture before the node enters the tree.
var path: String = PATH
## False when the file on disk comes from a newer game version: edits stay in memory only.
var can_save: bool = true
var _file := ConfigFile.new()


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	# ConfigFile.load merges keys. Parse into a fresh object so an isolated
	# profile without progress cannot inherit unlocks from the previous file.
	furnace_first = &""
	route_stamps = 0
	var incoming := ConfigFile.new()
	var err: Error = incoming.load(path)
	if err != OK:
		can_save = err == ERR_FILE_NOT_FOUND
		_apply_all()
		return
	_file = incoming
	var version: int = int(_file.get_value("meta", "version", 0))
	can_save = version <= VERSION
	if version > VERSION:
		push_warning("GameSettings: settings file version %d is newer than %d; changes will not be saved" % [version, VERSION])
	for bus in BUSES:
		volume[bus] = clampf(float(_file.get_value("audio", String(bus), volume[bus])), 0.0, 1.0)
	mouse_sensitivity = clampf(float(_file.get_value("input", "mouse_sensitivity", mouse_sensitivity)), 0.1, 3.0)
	touch_sensitivity = clampf(float(_file.get_value("input", "touch_sensitivity", touch_sensitivity)), 0.1, 3.0)
	var saved_aim: Variant = _file.get_value("input", "aim_toggle", true)
	aim_toggle = saved_aim if saved_aim is bool else true
	gyro_mode = _read_gyro_mode(_file.get_value("input", "gyro_mode", "off"))
	gyro_sensitivity = _read_gyro_gain(_file.get_value("input", "gyro_sensitivity", 1.0))
	var saved_invert: Variant = _file.get_value("input", "gyro_invert_y", false)
	gyro_invert_y = saved_invert if saved_invert is bool else false
	camera_strength = clampf(float(_file.get_value("feedback", "camera_strength", camera_strength)), 0.0, 1.0)
	ui_scale = clampf(float(_file.get_value("graphics", "ui_scale", 1.2)), 1.0, 1.35)
	flash_strength = clampf(float(_file.get_value("feedback", "flash_strength", 1.0)), 0.0, 1.0)
	impact_detail = bool(_file.get_value("feedback", "impact_detail", true))
	vibration = bool(_file.get_value("feedback", "vibration", true))
	var layout: Variant = _file.get_value("input", "touch_layout", {})
	touch_layout = layout if layout is Dictionary else {}
	fov = _read_fov(_file.get_value("video", "fov", DEFAULT_FOV))
	var q := StringName(String(_file.get_value("graphics", "quality", String(quality))))
	quality = q if QUALITY_LEVELS.has(q) else &"auto"
	easy_fire = bool(_file.get_value("input", "easy_fire", easy_fire))
	training_done = bool(_file.get_value("progress", "training_done", false))
	var marks: Variant = _file.get_value("progress", "greyline_v1", 0)
	if marks is int and RouteLog.valid(marks):
		route_stamps = marks
	var wheel: Variant = _file.get_value("progress", "furnace_first", "")
	if wheel is String and wheel in ["high", "low"]:
		furnace_first = StringName(wheel)
	campaign_unlocked = clampi(int(_file.get_value("progress", "campaign_unlocked", 1)), 1, CAMPAIGN_MISSIONS)
	campaign_best = _read_campaign_best(_file.get_value("progress", "campaign_best", {}))
	armor_tier = clampi(int(_file.get_value("progress", "armor_tier", 1)), 1, ARMOR_TIERS)
	armor_tier_seen = clampi(int(_file.get_value("progress", "armor_tier_seen", 1)), 1, ARMOR_TIERS)
	_apply_all()


static func _read_gyro_mode(raw: Variant) -> StringName:
	if raw is String or raw is StringName:
		var mode := StringName(raw)
		if GYRO_MODES.has(mode):
			return mode
	return &"off"


static func _read_gyro_gain(raw: Variant) -> float:
	if (raw is int or raw is float) and is_finite(float(raw)):
		return clampf(float(raw), 0.1, 3.0)
	return 1.0


## A stored FOV value clamped to 55-80; anything that is not a number reads as the default.
static func _read_fov(raw: Variant) -> float:
	if not (raw is int or raw is float):
		return DEFAULT_FOV
	return clampf(float(raw), FOV_MIN, FOV_MAX)


## Valid `mission id -> seconds` entries of a stored campaign_best value.
static func _read_campaign_best(raw: Variant) -> Dictionary:
	var result: Dictionary = {}
	if raw == null:
		return result
	if not raw is Dictionary:
		push_warning("GameSettings: [progress] campaign_best is not a Dictionary; ignored")
		return result
	var stored: Dictionary = raw
	for key: Variant in stored:
		var value: Variant = stored[key]
		if (value is int or value is float) and float(value) > 0.0:
			result[String(str(key))] = float(value)
		else:
			push_warning("GameSettings: campaign_best entry %s is not a positive number; skipped" % str(key))
	return result


func mark_furnace(first: StringName) -> void:
	if first not in [&"", &"high", &"low"] or first == furnace_first:
		return
	furnace_first = first
	_changed(&"furnace_first")


func record_stop(chapter: int, stats: Dictionary, shutter: bool) -> void:
	var updated: int = RouteLog.finish(route_stamps, chapter, stats, shutter)
	if updated == route_stamps:
		return
	route_stamps = updated
	_changed(&"route_stamps")


## A local in-progress valve choice always wins. Never reinstate a stale
## bookmark on a device that already completed the Foundry.
func merge_route(code: String) -> Error:
	var packed: int = RouteLog.decode(code)
	if packed < 0:
		return ERR_INVALID_DATA
	if not can_save:
		return ERR_UNAVAILABLE
	var before: int = route_stamps
	var wheel: StringName = furnace_first
	if wheel == &"" and RouteLog.stamp(before, 2) == 0:
		furnace_first = RouteLog.WHEELS[packed % 3]
	@warning_ignore("integer_division")
	route_stamps |= packed / 3
	var err: Error = save_settings()
	if err != OK:
		route_stamps = before
		furnace_first = wheel
		return err
	changed.emit(&"route_stamps")
	return OK


func save_settings() -> Error:
	if not can_save:
		return ERR_UNAVAILABLE
	_file.set_value("progress", "greyline_v1", route_stamps)
	_file.set_value("meta", "version", VERSION)
	for bus in BUSES:
		_file.set_value("audio", String(bus), volume[bus])
	_file.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	_file.set_value("input", "touch_sensitivity", touch_sensitivity)
	_file.set_value("input", "aim_toggle", aim_toggle)
	_file.set_value("input", "gyro_mode", String(gyro_mode))
	_file.set_value("input", "gyro_sensitivity", gyro_sensitivity)
	_file.set_value("input", "gyro_invert_y", gyro_invert_y)
	_file.set_value("input", "easy_fire", easy_fire)
	_file.set_value("feedback", "camera_strength", camera_strength)
	_file.set_value("feedback", "flash_strength", flash_strength)
	_file.set_value("feedback", "impact_detail", impact_detail)
	_file.set_value("feedback", "vibration", vibration)
	_file.set_value("input", "touch_layout", touch_layout)
	_file.set_value("video", "fov", fov)
	_file.set_value("graphics", "ui_scale", ui_scale)
	_file.set_value("graphics", "quality", String(quality))
	_file.set_value("progress", "training_done", training_done)
	if furnace_first != &"":
		_file.set_value("progress", "furnace_first", String(furnace_first))
	elif _file.has_section_key("progress", "furnace_first"):
		_file.erase_section_key("progress", "furnace_first")
	_file.set_value("progress", "campaign_unlocked", campaign_unlocked)
	_file.set_value("progress", "armor_tier", armor_tier)
	_file.set_value("progress", "armor_tier_seen", armor_tier_seen)
	# Keep stored entries this version could not read (invalid or unknown) untouched.
	var stored: Variant = _file.get_value("progress", "campaign_best", {})
	var best: Dictionary = (stored as Dictionary).duplicate() if stored is Dictionary else {}
	for key: String in campaign_best:
		best[key] = campaign_best[key]
	_file.set_value("progress", "campaign_best", best)
	var err := _file.save(path)
	if err != OK:
		push_warning("GameSettings: could not save settings (%d)" % err)
	return err


## D-40: a campaign mission was won. Unlocks up to `unlocked_after` (never lowers the unlock) and
## keeps the smaller completion time. Returns true when `time` is a new best for the mission.
func record_campaign_win(mission_id: StringName, unlocked_after: int, time: float) -> bool:
	campaign_unlocked = clampi(maxi(campaign_unlocked, unlocked_after), 1, CAMPAIGN_MISSIONS)
	var key := String(mission_id)
	var new_best := time > 0.0 and (not campaign_best.has(key) or time < float(campaign_best[key]))
	if new_best:
		campaign_best[key] = time
	_changed(&"campaign")
	return new_best


## D-40b: raise the armour stage to `tier` (never lowers it). Returns true when it went up.
## Callers that also record a campaign win call this first, so one save writes both keys.
func unlock_armor_tier(tier: int, save: bool = true) -> bool:
	var next := clampi(maxi(armor_tier, tier), 1, ARMOR_TIERS)
	if next == armor_tier:
		return false
	armor_tier = next
	if save:
		_changed(&"armor_tier")
	return true


## D-40b: the upgrade card for stage `tier` was shown (never lowers the record).
func mark_armor_tier_seen(tier: int) -> void:
	var next := clampi(maxi(armor_tier_seen, tier), 1, ARMOR_TIERS)
	if next == armor_tier_seen:
		return
	armor_tier_seen = next
	_changed(&"armor_tier_seen")


## Best time of a campaign mission in seconds; -1 when it was never completed on this device.
func campaign_best_time(mission_id: StringName) -> float:
	return float(campaign_best.get(String(mission_id), -1.0))


func set_volume(bus: StringName, value: float) -> void:
	volume[bus] = clampf(value, 0.0, 1.0)
	_apply_volume(bus)
	_changed(&"volume")


func set_value(key: StringName, value: Variant) -> void:
	match key:
		&"mouse_sensitivity":
			mouse_sensitivity = clampf(float(value), 0.1, 3.0)
		&"touch_sensitivity":
			touch_sensitivity = clampf(float(value), 0.1, 3.0)
		&"aim_toggle":
			aim_toggle = bool(value)
		&"gyro_mode":
			gyro_mode = _read_gyro_mode(value)
		&"gyro_sensitivity":
			gyro_sensitivity = _read_gyro_gain(value)
		&"gyro_invert_y":
			gyro_invert_y = bool(value)
		&"camera_strength":
			camera_strength = clampf(float(value), 0.0, 1.0)
		&"ui_scale":
			ui_scale = clampf(float(value), 1.0, 1.35)
		&"flash_strength":
			flash_strength = clampf(float(value), 0.0, 1.0)
		&"impact_detail":
			impact_detail = bool(value)
		&"vibration":
			vibration = bool(value)
		&"touch_layout":
			touch_layout = value.duplicate(true) if value is Dictionary else {}
		&"fov":
			fov = _read_fov(value)
		&"quality":
			var q := StringName(String(value))
			quality = q if QUALITY_LEVELS.has(q) else &"auto"
		&"easy_fire":
			easy_fire = bool(value)
		&"training_done":
			training_done = bool(value)
		&"campaign_unlocked":
			campaign_unlocked = clampi(int(value), 1, CAMPAIGN_MISSIONS)
		&"campaign_best":
			campaign_best = _read_campaign_best(value)
		&"armor_tier":
			armor_tier = clampi(int(value), 1, ARMOR_TIERS)
		&"armor_tier_seen":
			armor_tier_seen = clampi(int(value), 1, ARMOR_TIERS)
	_changed(key)


func _changed(key: StringName) -> void:
	save_settings()
	changed.emit(key)


func _apply_all() -> void:
	for bus in BUSES:
		_apply_volume(bus)
	for key in [&"mouse_sensitivity", &"touch_sensitivity", &"camera_strength", &"flash_strength",
			&"aim_toggle", &"gyro_mode", &"gyro_sensitivity", &"gyro_invert_y",
			&"impact_detail", &"vibration", &"touch_layout", &"fov", &"quality", &"ui_scale", &"easy_fire"]:
		changed.emit(key)


func _apply_volume(bus: StringName) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	var v: float = volume[bus]
	AudioServer.set_bus_mute(index, v <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(v, 0.001)))
