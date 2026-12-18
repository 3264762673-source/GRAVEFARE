@tool
extends EditorPlugin
## Internal SDK registration; custom synchronizers remain explicitly owned.

const KEY := "autoload/NetworkTimeSynchronizer"
const LEGACY := "*res://addons/gamewave_sdk/third_party/netfox/network-time-synchronizer.gd"
const ADAPTER := "*res://addons/gamewave_sdk/move_sync/move_sync_time_synchronizer.gd"
const MOVE_SYNC_CONFIG := "res://addons/gamewave_sdk/move_sync/move_sync_config.gd"

func _enter_tree() -> void:
	# The standalone clock adapter can also be installed without MoveSync.
	if ResourceLoader.exists(MOVE_SYNC_CONFIG):
		load(MOVE_SYNC_CONFIG).register_mobile_update_mode()
	ProjectSettings.settings_changed.connect(_configure_clock_adapter)
	_configure_clock_adapter.call_deferred()

func _exit_tree() -> void:
	if ProjectSettings.settings_changed.is_connected(_configure_clock_adapter):
		ProjectSettings.settings_changed.disconnect(_configure_clock_adapter)

# A vendored editor plugin can re-register its standard path on activation.
# SDK setup selects SDK policy without modifying that vendor plugin.
func _configure_clock_adapter() -> void:
	var selected := str(ProjectSettings.get_setting(KEY, "")).trim_prefix("*")
	if selected.begins_with("uid://"):
		# During editor startup the UID may not yet be in ResourceUID's map.
		var sidecar := LEGACY.trim_prefix("*") + ".uid"
		if FileAccess.file_exists(sidecar) and FileAccess.get_file_as_string(sidecar).strip_edges() == selected:
			selected = LEGACY.trim_prefix("*")
	if selected == LEGACY.trim_prefix("*"):
		ProjectSettings.set_setting(KEY, ADAPTER)
		ProjectSettings.save()
