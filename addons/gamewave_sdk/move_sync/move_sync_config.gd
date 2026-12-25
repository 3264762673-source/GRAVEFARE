extends RefCounted

## The master switch of move_sync. **This is the only source of truth.**
##
## Why the switch must be able to stop the transport layer: turning netfox off is not just "do not spawn characters",
## more importantly it **does not take over the peer**. Once `multiplayer.multiplayer_peer` has been set,
## `SceneMultiplayer` starts taking part in packet reception, which already changes global behavior —
## even if no character is spawned. So an integrator should use the same switch when calling `connect_transport()`
## to decide `attach_to_engine` — see `examples/move_sync/main.gd`.
##
## Priority (high to low):
##   1. runtime override (`MoveSyncConfig.override(true/false)`)
##   2. command line `--move-sync=off` / `--move-sync=on`
##   3. project setting `platform_sdk/move_sync/enabled`
##   4. off by default
##
## Off by default is deliberate: this adds something to someone else's SDK, and an existing project must not have its
## network behavior changed automatically after an upgrade. The integrator turns it on explicitly.

const SETTING := "platform_sdk/move_sync/enabled"
const CMDLINE_PREFIX := "--move-sync="
const MODE_SETTING := "platform_sdk/move_sync/mode"
const INPUT_BROADCAST_SETTING := "platform_sdk/move_sync/input_broadcast"
const SNAPSHOT_PREDICTION_SETTING := "platform_sdk/move_sync/snapshot_prediction"
const ADAPTIVE_INPUT_LEAD_SETTING := "platform_sdk/move_sync/adaptive_input_lead"
const MOBILE_UPDATE_SETTING := "platform_sdk/move_sync/mobile_update_mode"
const LEGACY_MOBILE_SETTING := "platform_sdk/move_sync/adaptive_mobile_updates"
enum MobileUpdateMode { FULL, AUTO, FIXED_25HZ, FIXED_20HZ, FIXED_15HZ, FIXED_10HZ }
const MOBILE_MODES := {
	"full": MobileUpdateMode.FULL,
	"auto": MobileUpdateMode.AUTO,
	"fixed_25hz": MobileUpdateMode.FIXED_25HZ,
	"fixed_20hz": MobileUpdateMode.FIXED_20HZ,
	"fixed_15hz": MobileUpdateMode.FIXED_15HZ,
	"fixed_10hz": MobileUpdateMode.FIXED_10HZ,
}
## Rollback replay checks fail on hard-forbidden APIs instead of only warning. New
## projects write true; a project without the setting keeps warnings only.
const STRICT_REPLAY_CHECKS_SETTING := "platform_sdk/move_sync/strict_replay_checks"
const MODE_PREFIX := "--move-sync-mode="
const SNAPSHOT_PREDICTION_PREFIX := "--move-sync-prediction="
const MODE_ROLLBACK := "rollback"
const MODE_SNAPSHOT := "snapshot"

static var _override: Variant = null


## Forces the switch on or off at run time. Pass null to go back to deciding by command line and project setting.
static func override(value: Variant) -> void:
	_override = value


## Returns whether move_sync is enabled: the runtime override if set, else the command line `--move-sync=on|off` (`1`, `on`, `true`, `yes` mean on), else the project setting `platform_sdk/move_sync/enabled` (default false).
static func is_enabled() -> bool:
	if _override != null:
		return bool(_override)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(CMDLINE_PREFIX):
			var v := argument.trim_prefix(CMDLINE_PREFIX).strip_edges().to_lower()
			return v in ["1", "on", "true", "yes"]
	return bool(ProjectSettings.get_setting(SETTING, false))


## Lets an integrator register this setting in the project settings (optional; it only makes it appear in the editor).
static func register_setting() -> void:
	if _settings_read_only(): return
	register_mobile_update_mode()
	# The two settings are checked separately: with one shared early return, a project that already has enabled but not mode would
	# never get mode registered, and the editor would not show the snapshot/rollback option.
	if not ProjectSettings.has_setting(SETTING):
		_register_enabled()
	if not ProjectSettings.has_setting(MODE_SETTING):
		_register_mode()
	if not ProjectSettings.has_setting(INPUT_BROADCAST_SETTING):
		ProjectSettings.set_setting(INPUT_BROADCAST_SETTING, true)
		ProjectSettings.set_initial_value(INPUT_BROADCAST_SETTING, true)
		ProjectSettings.add_property_info({"name": INPUT_BROADCAST_SETTING, "type": TYPE_BOOL})
	if not ProjectSettings.has_setting(SNAPSHOT_PREDICTION_SETTING):
		ProjectSettings.set_setting(SNAPSHOT_PREDICTION_SETTING, false)
		ProjectSettings.set_initial_value(SNAPSHOT_PREDICTION_SETTING, false)
		ProjectSettings.add_property_info({"name": SNAPSHOT_PREDICTION_SETTING, "type": TYPE_BOOL})
	if not ProjectSettings.has_setting(STRICT_REPLAY_CHECKS_SETTING):
		ProjectSettings.set_setting(STRICT_REPLAY_CHECKS_SETTING, false)
		ProjectSettings.set_initial_value(STRICT_REPLAY_CHECKS_SETTING, false)
		ProjectSettings.add_property_info({"name": STRICT_REPLAY_CHECKS_SETTING, "type": TYPE_BOOL})
	if not ProjectSettings.has_setting(ADAPTIVE_INPUT_LEAD_SETTING):
		ProjectSettings.set_setting(ADAPTIVE_INPUT_LEAD_SETTING, false)
		ProjectSettings.set_initial_value(ADAPTIVE_INPUT_LEAD_SETTING, false)
		ProjectSettings.add_property_info({"name": ADAPTIVE_INPUT_LEAD_SETTING, "type": TYPE_BOOL})


static func _settings_read_only() -> bool:
	return preload("res://addons/gamewave_sdk/platform/contracts/common/capability_launch.gd")._is_isolated_desktop()


static func _mobile_default() -> String:
	return "auto" if is_same(ProjectSettings.get_setting(LEGACY_MOBILE_SETTING, false), true) else "full"


static func register_mobile_update_mode() -> void:
	if _settings_read_only(): return
	var initial := _mobile_default()
	if not ProjectSettings.has_setting(MOBILE_UPDATE_SETTING):
		ProjectSettings.set_setting(MOBILE_UPDATE_SETTING, initial)
	ProjectSettings.set_initial_value(MOBILE_UPDATE_SETTING, initial)
	ProjectSettings.add_property_info({"name": MOBILE_UPDATE_SETTING, "type": TYPE_STRING,
		"hint": PROPERTY_HINT_ENUM, "hint_string": ",".join(MOBILE_MODES.keys())})


static func mobile_update_mode(tickrate: int) -> MobileUpdateMode:
	var setting: Variant = ProjectSettings.get_setting(MOBILE_UPDATE_SETTING, _mobile_default())
	if not setting is String or not MOBILE_MODES.has(setting):
		push_warning("Unknown mobile_update_mode. Keeping full rate.")
		return MobileUpdateMode.FULL
	var mode: MobileUpdateMode = MOBILE_MODES[setting]
	if mode == MobileUpdateMode.AUTO:
		return mode if tickrate >= 30 else MobileUpdateMode.FULL
	if mode != MobileUpdateMode.FULL and tickrate != 30:
		push_warning("mobile_update_mode=%s requires a 30 Hz network clock. Keeping full rate." % setting)
		return MobileUpdateMode.FULL
	return mode


static func _register_enabled() -> void:
	ProjectSettings.set_setting(SETTING, false)
	ProjectSettings.set_initial_value(SETTING, false)
	ProjectSettings.add_property_info({
		"name": SETTING,
		"type": TYPE_BOOL,
		"hint_string": "Enable netfox rollback movement synchronization. Disabled mode does not attach the multiplayer peer.",
	})


static func _register_mode() -> void:
	ProjectSettings.set_setting(MODE_SETTING, MODE_ROLLBACK)
	ProjectSettings.set_initial_value(MODE_SETTING, MODE_ROLLBACK)
	ProjectSettings.add_property_info({
		"name": MODE_SETTING,
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": "%s,%s" % [MODE_ROLLBACK, MODE_SNAPSHOT],
	})


## Deprecated snapshot-only opt-in, to be removed; use rollback for an immediate
## local response. False retains authoritative-only interpolation.
static func snapshot_prediction_enabled() -> bool:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(SNAPSHOT_PREDICTION_PREFIX):
			var value := argument.trim_prefix(SNAPSHOT_PREDICTION_PREFIX).strip_edges().to_lower()
			return value in ["1", "on", "true", "yes"]
	return bool(ProjectSettings.get_setting(SNAPSHOT_PREDICTION_SETTING, false))


## Whether rollback replay checks treat hard-forbidden APIs as failures. Applies
## only in rollback mode; absent means false, so existing projects keep warnings.
static func strict_replay_checks_enabled() -> bool:
	return bool(ProjectSettings.get_setting(STRICT_REPLAY_CHECKS_SETTING, false))


## Returns the drive mode: [constant MODE_ROLLBACK] or [constant MODE_SNAPSHOT]. The command line
## [code]--move-sync-mode=[/code] takes precedence over the project setting
## [code]platform_sdk/move_sync/mode[/code]; any other value falls back to rollback.
##
## [code]rollback[/code]: netfox client prediction and server rollback (default).
## [code]snapshot[/code]: server authority with RTT-adaptive render-delay interpolation; the client
## does not simulate by default; the deprecated [method snapshot_prediction_enabled]
## adds local prediction until it is removed.
##
## Two modes exist so that A/B comparisons can be made on the same game code:
## the character's three callbacks stay exactly the same; only the driver changes.
static func mode() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(MODE_PREFIX):
			var v := argument.trim_prefix(MODE_PREFIX).strip_edges().to_lower()
			return v if v in [MODE_ROLLBACK, MODE_SNAPSHOT] else MODE_ROLLBACK
	var setting := str(ProjectSettings.get_setting(MODE_SETTING, MODE_ROLLBACK)).to_lower()
	return setting if setting in [MODE_ROLLBACK, MODE_SNAPSHOT] else MODE_ROLLBACK
