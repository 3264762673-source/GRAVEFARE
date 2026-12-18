extends SceneTree
func _initialize()->void:
	run.call_deferred()
	create_timer(10).timeout.connect(func()->void: push_error("Snapshot delay test timed out");quit(3))
func run()->void:
	var driver_script:=load("res://addons/gamewave_sdk/move_sync/move_sync_snapshot.gd")
	var key:="platform_sdk/move_sync/snapshot_min_delay_ticks"
	var previous:Variant=ProjectSettings.get_setting(key,null)
	ProjectSettings.set_setting(key,null)
	var defaults:Node=driver_script.new();root.add_child(defaults);defaults.setup(null)
	assert(defaults._buffer.min_delay_ticks==6.0)
	defaults.free()
	ProjectSettings.set_setting(key,3.0)
	var tuned:Node=driver_script.new();root.add_child(tuned);tuned.setup(null)
	assert(tuned._buffer.min_delay_ticks==3.0)
	assert(is_equal_approx(tuned._buffer.target_tick(100.0,0.0,0.0),97.0))
	tuned.free()
	ProjectSettings.set_setting(key,previous)
	print("SNAPSHOT_DELAY_CONFIG_PASS default_compatible explicit_game_delay")
	quit()
